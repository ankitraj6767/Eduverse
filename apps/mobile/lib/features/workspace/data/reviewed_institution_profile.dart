part of 'school_directory.dart';

const _profileGrant = 'schools.profile.configure';
const _profileWireBound = 2048;
const _profileMaxRevision = 9007199254740991;
const institutionCategories = {'PRESCHOOL','PRIMARY','SECONDARY','HIGHER_SECONDARY','K12','INTERNATIONAL','RESIDENTIAL','BOARDING','COACHING_TRAINING','OTHER'};
const curriculumFrameworks = {'CBSE','ICSE','STATE_BOARD','IB','CAMBRIDGE','CUSTOM_INTERNATIONAL','ACTIVITY_BASED','COMPETENCY_BASED','INSTITUTION_DEFINED','OTHER'};
typedef InstitutionProfilePair = ({String? category,String? framework});
bool validInstitutionProfilePair(InstitutionProfilePair pair) =>
    (pair.category==null&&pair.framework==null) ||
    (institutionCategories.contains(pair.category)&&curriculumFrameworks.contains(pair.framework));
typedef _ProfileState = ({String schoolId,int revision,InstitutionProfilePair pair});
typedef _ProfileScope = (SchoolMembership, int, int);

final class ReviewedInstitutionProfileBasis {
  ReviewedInstitutionProfileBasis._(
    this._scope,this._state,this._lease,this._key,this._dispatchEpoch,this._session);
  _ProfileScope? _scope;
  _ProfileState? _state;
  AccessLease? _lease;
  final WorkspaceSession _session;
  final String _key;
  final Object _dispatchEpoch;
  void Function()? _cleanup;
  bool get _live {
    final lease=_lease;
    if(lease==null||!_session.isCurrentBearer(lease)){forget();return false;}
    return true;
  }
  InstitutionProfilePair? get current => _live?_state?.pair:null;
  int? get revision => _live?_state?.revision:null;
  void forget(){
    _cleanup?.call();_cleanup=null;_state=null;_lease=null;_scope=null;
  }
}

final class ReviewedInstitutionProfileIntent {
  ReviewedInstitutionProfileIntent._(this._basis,this._target);
  ReviewedInstitutionProfileBasis? _basis;
  InstitutionProfilePair? _target;
  void Function()? _cleanup;
  bool _used = false, _laterSeen = false, _receiptKnown=false;
  Object? _owner;
  InstitutionProfilePair? get target {
    if(!(_basis?._live??false)){forget();return null;}
    return _target;
  }
  InstitutionProfilePair? get current => _basis?.current;
  int? get revision => _basis?.revision;
  void forget() { _cleanup?.call();_cleanup=null;_basis = null;_target=null; }
}

enum ReviewedInstitutionProfileOutcome { notSent, uncertain, recorded, observed }

final class _InstitutionProfileFence {
  _InstitutionProfileFence(this.generation);
  final int generation;
  final _salt = List.generate(4, (_) => Random.secure().nextInt(1 << 30)).join(':');
  final _epochs = <String,Object>{};
  final _pending = <String,Object>{};
  String key(String school) => sha256.convert(utf8.encode('$_salt:$school')).toString();
  Object? epoch(String key) {
    if (_epochs.containsKey(key)) return _epochs[key];
    if (_epochs.length >= 256) return null;
    return _epochs[key] = Object();
  }
  bool mayReview(String key) => !_pending.containsKey(key);
  Object? claim(String key,Object expected) {
    if (!mayReview(key) || !identical(_epochs[key],expected)) return null;
    final owner = Object();
    _pending[key] = owner;
    _epochs[key] = Object();
    return owner;
  }
  void finish(String key,Object owner) {
    if (identical(_pending[key],owner)) _pending.remove(key);
  }
}
final _institutionProfileFences = Expando<_InstitutionProfileFence>();

extension ReviewedInstitutionProfileDirectory on SchoolDirectory {
  _InstitutionProfileFence _profileFence() {
    var fence = _institutionProfileFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _InstitutionProfileFence(_session.generation);
      _institutionProfileFences[this] = fence;
    }
    return fence;
  }
  _ProfileScope _profileScope(SchoolMembership school) =>
      (school,_session.generation,_session.protectedReadEpoch);
  void _profileCurrent(SchoolMembership school,_ProfileScope scope,CancelToken request) {
    if (request.isCancelled || _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended) {
      throw _signedOut;
    }
    if (!school.permissions.contains(_profileGrant) || scope != _profileScope(school)) throw _forbidden;
  }
  Future<void> _profileLive(SchoolMembership school,_ProfileScope scope,
      AccessLease lease,CancelToken request) async {
    _profileCurrent(school,scope,request);
    if (!_session.isCurrentBearer(lease)) throw _signedOut;
    try {
      if ((await _session.access()).token != lease.token) throw _signedOut;
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    _profileCurrent(school,scope,request);
    if (!_session.isCurrentBearer(lease)) throw _signedOut;
  }
  Future<void> _proveProfile(SchoolMembership school,_ProfileScope scope,
      AccessLease lease,CancelToken request) async {
    await _profileLive(school,scope,lease,request);
    final rows = await _profileMembershipWire(school,scope,lease,request);
    await _profileLive(school,scope,lease,request);
    final exact = rows.where((row) => row.id == school.id);
    if (rows.map((row) => _comparisonId(row.id)).toSet().length != rows.length || exact.length != 1 ||
        exact.single.slug.value != school.slug.value || exact.single.displayName != school.displayName ||
        !exact.single.permissions.contains(_profileGrant)) {
      throw _forbidden;
    }
  }
  Future<List<SchoolMembership>> _profileMembershipWire(
    SchoolMembership school,_ProfileScope scope,AccessLease lease,CancelToken request
  )async{
    ResponseBody? remaining;
    final release=_session.registerAccessCleanup(lease,request.cancel);
    try{
      final response=await _dio.get<ResponseBody>('/api/v1/me/schools',
        cancelToken:request,options:Options(responseType:ResponseType.stream,
          receiveDataWhenStatusError:false,followRedirects:false,validateStatus:(code)=>code==200,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=response.data;
      await _profileLive(school,scope,lease,request);
      final envelope=_profileMembershipEnvelope(response.headers);
      final body=remaining;
      if(body==null||response.statusCode!=200)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:524288,
        ensureCurrent:(){
          _profileCurrent(school,scope,request);
          if(!_session.isCurrentBearer(lease))throw _signedOut;
        },abort:request.cancel,cancellation:request.whenCancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      await _profileLive(school,scope,lease,request);
      final wire=_StaffCategoryWire(raw),rows=<SchoolMembership>[];
      wire._require(0x5b);
      if(!wire._take(0x5d)){
        do{
          if(rows.length>=400)throw _invalid;
          final row=wire._object(4,(key)=>switch(key){
            'id'||'slug'||'displayName'=>wire._string(),
            'permissions'=>(() {
              final permissions=<String>{};
              wire._require(0x5b);
              if(!wire._take(0x5d)){
                do{
                  if(permissions.length>=512||!permissions.add(wire._string()))throw _invalid;
                }while(wire._take(0x2c));
                wire._require(0x5d);
              }
              return permissions.toList();
            })(),_=>throw _invalid,
          });
          rows.add(SchoolMembership.fromJson(row));
        }while(wire._take(0x2c));
        wire._require(0x5d);
      }
      wire._end();
      return rows;
    }on DioException catch(error){
      await _profileLive(school,scope,lease,request);
      throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    }finally{
      release();
      if(remaining!=null){
        request.cancel();
        unawaited(_detachProfileBody(remaining));
      }
    }
  }

  Future<_ProfileState> _profileWire(SchoolMembership school,_ProfileScope scope,
      AccessLease lease,CancelToken request,{Map<String,Object?>? body,void Function()? beforeSend}) async {
    ResponseBody? unconsumed;
    final release=_session.registerAccessCleanup(lease,request.cancel);
    try {
      await _profileLive(school,scope,lease,request);
      beforeSend?.call();
      final reply = await _dio.request<ResponseBody>('/api/v1/schools/${school.id}/institution-profile',
        data:body,cancelToken:request,options:Options(method:body==null?'GET':'PUT',
          responseType:ResponseType.stream,receiveDataWhenStatusError:false,followRedirects:false,
          validateStatus:(code)=>code==200,contentType:Headers.jsonContentType,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      unconsumed = reply.data;
      await _profileLive(school,scope,lease,request);
      final received = unconsumed,envelope = _schoolAccentEnvelope(reply.headers);
      if (received == null || reply.statusCode!=200 || (envelope.length??0)>_profileWireBound) throw _invalid;
      unconsumed = null;
      final raw = await readBoundedUtf8Body(received.stream,maxBytes:_profileWireBound,
        ensureCurrent:(){
          _profileCurrent(school,scope,request);
          if (!_session.isCurrentBearer(lease)) throw _signedOut;
        },abort:request.cancel,cancellation:request.whenCancel);
      if (envelope.identity && envelope.length != null && utf8.encode(raw).length != envelope.length) {
        throw _invalid;
      }
      await _profileLive(school,scope,lease,request);
      final wire = _StaffCategoryWire(raw), absent=Object();
      final row = wire._object(4,(key)=>switch(key){
        'schoolId'=>wire._string(),
        'revision'=>wire._revision(),
        'institutionCategory'||'curriculumFramework'=>(() {
          wire._space();
          if(wire._wire.startsWith('null',wire._at)){wire._at+=4;return absent;}
          return wire._string();
        })(),
        _=>throw _invalid,
      });
      wire._end();
      final id=_comparisonId(row['schoolId']),revision=row['revision'] as int;
      String? optional(String key)=>identical(row[key],absent)?null:row[key] as String;
      final pair=(category:optional('institutionCategory'),framework:optional('curriculumFramework'));
      if(id!=school.id||row['schoolId']!=id||!validInstitutionProfilePair(pair)||
          revision>_profileMaxRevision||(revision==0&&pair.category!=null)){
        throw _invalid;
      }
      return (schoolId:id,revision:revision,pair:pair);
    } on DioException catch(error) {
      await _profileLive(school,scope,lease,request);
      throw switch(error.response?.statusCode){
        401=>_signedOut,403||404=>_forbidden,_=>_unavailable,
      };
    } on FormatException {
      throw _invalid;
    } finally {
      release();
      final remaining = unconsumed;
      if (remaining != null) {
        request.cancel();
        unawaited(_detachProfileBody(remaining));
      }
    }
  }
  Future<ReviewedInstitutionProfileBasis> reviewInstitutionProfile(SchoolMembership school,
      {required CancelToken cancel}) async {
    final scope = _profileScope(school);
    _profileCurrent(school,scope,cancel);
    _comparisonId(school.id);
    final fence = _profileFence(),key = fence.key(school.id),epoch = fence.epoch(key);
    if (epoch == null || !fence.mayReview(key)) throw _forbidden;
    return _withStaffFollowupTransport(cancel,(request)async{
      final AccessLease lease;
      try {
        lease = await _session.access();
      } on NoWorkspaceSession {
        throw _signedOut;
      }
      await _proveProfile(school,scope,lease,request);
      final state = await _profileWire(school,scope,lease,request);
      await _proveProfile(school,scope,lease,request);
      await _profileLive(school,scope,lease,request);
      if (state.revision >= _profileMaxRevision || !identical(fence,_profileFence()) ||
          !fence.mayReview(key) || !identical(fence.epoch(key),epoch)) {
        throw _forbidden;
      }
      final basis=ReviewedInstitutionProfileBasis._(scope,state,lease,key,epoch,_session);
      basis._cleanup=_session.registerAccessCleanup(lease,basis.forget);
      return basis;
    });
  }
  ReviewedInstitutionProfileIntent? prepareInstitutionProfile(SchoolMembership school,
      ReviewedInstitutionProfileBasis basis,InstitutionProfilePair target) {
    final fence = _profileFence();
    if (!school.permissions.contains(_profileGrant) || _session.protectedReadsSuspended ||
        _session.phase != SessionPhase.signedIn || basis._scope != _profileScope(school) ||
        !validInstitutionProfilePair(target) || target == basis.current || !basis._live ||
        basis._key != fence.key(school.id) || !fence.mayReview(basis._key) ||
        !identical(fence.epoch(basis._key),basis._dispatchEpoch)) {
      return null;
    }
    final intent=ReviewedInstitutionProfileIntent._(basis,target);
    intent._cleanup=_session.registerAccessCleanup(basis._lease!,intent.forget);
    return intent;
  }
  bool _observeProfile(ReviewedInstitutionProfileIntent intent,ReviewedInstitutionProfileBasis basis,_ProfileState current) {
    final before=basis._state,target=intent.target;
    if(before==null||target==null)return false;
    final exact=current==(schoolId:before.schoolId,revision:before.revision+1,pair:target);
    if(!exact&&(current.revision!=before.revision||current!=before||intent._receiptKnown)){
      intent._laterSeen=true;
    }
    return !intent._laterSeen&&exact;
  }
  Future<ReviewedInstitutionProfileOutcome> confirmInstitutionProfile(SchoolMembership school,
      ReviewedInstitutionProfileIntent intent,{required CancelToken cancel}) async {
    final basis = intent._basis;
    if (basis == null || !basis._live || intent._used || intent.target==null) return ReviewedInstitutionProfileOutcome.notSent;
    var sent = false;
    try {
      final scope = basis._scope,fence = _profileFence(),key = basis._key;
      if(scope==null)return ReviewedInstitutionProfileOutcome.notSent;
      _profileCurrent(school,scope,cancel);
      return await _withStaffFollowupTransport(cancel,(request)async{
        final lease = await _session.access();
        if (!basis._live||!identical(intent._basis,basis)) return ReviewedInstitutionProfileOutcome.notSent;
        await _proveProfile(school,scope,lease,request);
        if (await _profileWire(school,scope,lease,request) != basis._state) {
          return ReviewedInstitutionProfileOutcome.notSent;
        }
        await _proveProfile(school,scope,lease,request);
        final before = basis._state,target=intent.target;
        if(before==null||target==null)throw _signedOut;
        final receipt = await _profileWire(school,scope,lease,request,
          body:{'expectedRevision':before.revision,'expectedInstitutionCategory':before.pair.category,
            'expectedCurriculumFramework':before.pair.framework,'institutionCategory':target.category,
            'curriculumFramework':target.framework},beforeSend:(){
              _profileCurrent(school,scope,cancel);
              if (intent._used || !identical(intent._basis,basis) ||
                  !identical(fence,_profileFence()) || key != fence.key(school.id)) {
                throw _forbidden;
              }
              final owner = fence.claim(key,basis._dispatchEpoch);
              if (owner == null) throw _forbidden;
              intent._owner = owner;
              intent._used = true;
              sent = true;
            });
        intent._receiptKnown=true;
        if (!_observeProfile(intent,basis,receipt)) throw _invalid;
        await _proveProfile(school,scope,lease,request);
        final current = await _profileWire(school,scope,lease,request);
        if (!_observeProfile(intent,basis,current)) throw _invalid;
        await _proveProfile(school,scope,lease,request);
        await _profileLive(school,scope,lease,request);
        if (!identical(intent._basis,basis) || cancel.isCancelled) throw _signedOut;
        fence.finish(key,intent._owner!);
        return ReviewedInstitutionProfileOutcome.recorded;
      });
    } catch(_) {
      return sent?ReviewedInstitutionProfileOutcome.uncertain:ReviewedInstitutionProfileOutcome.notSent;
    }
  }
  Future<ReviewedInstitutionProfileOutcome> checkInstitutionProfile(SchoolMembership school,
      ReviewedInstitutionProfileIntent intent,{required CancelToken cancel}) async {
    final basis = intent._basis,owner = intent._owner;
    if (basis == null || !basis._live || owner == null || intent._laterSeen) return ReviewedInstitutionProfileOutcome.uncertain;
    try {
      final scope = basis._scope,fence = _profileFence();
      if(scope==null)return ReviewedInstitutionProfileOutcome.uncertain;
      _profileCurrent(school,scope,cancel);
      return await _withStaffFollowupTransport(cancel,(request)async{
        final lease = await _session.access();
        if (!basis._live || basis._key != fence.key(school.id) ||
            !identical(fence._pending[basis._key],owner)) {
          return ReviewedInstitutionProfileOutcome.uncertain;
        }
        await _proveProfile(school,scope,lease,request);
        final observed = await _profileWire(school,scope,lease,request);
        if (!_observeProfile(intent,basis,observed)) return ReviewedInstitutionProfileOutcome.uncertain;
        await _proveProfile(school,scope,lease,request);
        await _profileLive(school,scope,lease,request);
        if (!identical(intent._basis,basis) || cancel.isCancelled) throw _signedOut;
        fence.finish(basis._key,owner);
        return ReviewedInstitutionProfileOutcome.observed;
      });
    } catch(_) {
      return ReviewedInstitutionProfileOutcome.uncertain;
    }
  }
}

({bool identity,int? length}) _profileMembershipEnvelope(Headers headers){
  List<String> values(String name)=>headers.map.entries
    .where((entry)=>entry.key.toLowerCase()==name).expand((entry)=>entry.value).toList();
  final directives=values('cache-control').expand((v)=>v.split(',')).map((v)=>v.trim().toLowerCase()).toList();
  final ages=values('age'),lengths=values('content-length'),encodings=values('content-encoding');
  final length=lengths.length==1?lengths.single.trim():null;
  final encoding=encodings.length==1?encodings.single.trim().toLowerCase():null;
  if(!_staffFollowupPrivateReceipt(headers)||directives.toSet().length!=directives.length||
      ages.length>1||(ages.isNotEmpty&&ages.single.trim()!='0')||
      encodings.length>1||(encoding!=null&&!['identity','gzip'].contains(encoding))||
      lengths.length>1||(length!=null&&(RegExp(r'^(0|[1-9][0-9]{0,5})$').stringMatch(length)!=length||
        int.parse(length)>524288))){
    throw _invalid;
  }
  return (identity:encoding==null||encoding=='identity',length:length==null?null:int.parse(length));
}

Future<void> _detachProfileBody(ResponseBody body)async{
  try{
    await body.stream.listen((_) {},onError:(Object _,StackTrace _) {}).cancel();
  }catch(_){
    // Transport was already cancelled; a downstream pipe error must not
    // escape or replace the original protected response failure.
  }
}
