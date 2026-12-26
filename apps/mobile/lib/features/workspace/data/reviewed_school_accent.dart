part of 'school_directory.dart';

const _accentGrant = 'schools.brand.configure';
const _accentWireBound = 16384;
const _accentMaxRevision = 9007199254740991;

bool reviewedSchoolAccentColor(String value) =>
    _workspaceAccent.stringMatch(value) == value;

typedef _AccentState = ({
  String schoolId, String slug, String displayName, String brandColor,
  String timezone, String locale, bool publicEnabled, int revision,
});
typedef _AccentScope = (SchoolMembership, int, int);

final class ReviewedSchoolAccentBasis {
  const ReviewedSchoolAccentBasis._(
    this._scope,this._state,this._bearer,this._key,this._dispatchEpoch);
  final _AccentScope _scope;
  final _AccentState _state;
  final String _bearer,_key;
  final Object _dispatchEpoch;
  String get currentColor => _state.brandColor;
  int get revision => _state.revision;
  bool get publicEnabled => _state.publicEnabled;
}

final class ReviewedSchoolAccentIntent {
  ReviewedSchoolAccentIntent._(this._basis,this.targetColor);
  ReviewedSchoolAccentBasis? _basis;
  final String targetColor;
  bool _used = false, _laterSeen = false;
  Object? _owner;
  String get currentColor => _basis?.currentColor ?? '';
  int get revision => _basis?.revision ?? 0;
  bool get publicEnabled => _basis?.publicEnabled ?? false;
  void forget() { _basis = null; }
}

enum ReviewedSchoolAccentOutcome { notSent, uncertain, recorded, observed }

final class _SchoolAccentFence {
  _SchoolAccentFence(this.generation);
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
final _schoolAccentFences = Expando<_SchoolAccentFence>();

extension ReviewedSchoolAccentDirectory on SchoolDirectory {
  _SchoolAccentFence _accentFence() {
    var fence = _schoolAccentFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _SchoolAccentFence(_session.generation);
      _schoolAccentFences[this] = fence;
    }
    return fence;
  }
  _AccentScope _accentScope(SchoolMembership school) =>
      (school,_session.generation,_session.protectedReadEpoch);
  String _accentBearer(AccessLease lease) => sha256.convert(utf8.encode(lease.token)).toString();
  void _accentCurrent(SchoolMembership school,_AccentScope scope,CancelToken request) {
    if (request.isCancelled || _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended) {
      throw _signedOut;
    }
    if (!school.permissions.contains(_accentGrant) || scope != _accentScope(school)) throw _forbidden;
  }
  Future<void> _accentLive(SchoolMembership school,_AccentScope scope,
      AccessLease lease,CancelToken request) async {
    _accentCurrent(school,scope,request);
    if (!_session.isCurrent(lease)) throw _signedOut;
    try {
      if ((await _session.access()).token != lease.token) throw _signedOut;
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    _accentCurrent(school,scope,request);
    if (!_session.isCurrent(lease)) throw _signedOut;
  }
  Future<void> _proveAccent(SchoolMembership school,_AccentScope scope,
      AccessLease lease,CancelToken request) async {
    await _accentLive(school,scope,lease,request);
    final rows = await _readMemberships(cancel:request,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await _accentLive(school,scope,lease,request);
    final exact = rows.where((row) => row.id == school.id);
    if (rows.map((row) => row.id).toSet().length != rows.length || exact.length != 1 ||
        exact.single.slug.value != school.slug.value || exact.single.displayName != school.displayName ||
        !exact.single.permissions.contains(_accentGrant)) {
      throw _forbidden;
    }
  }
  Future<_AccentState> _accentWire(SchoolMembership school,_AccentScope scope,
      AccessLease lease,CancelToken request,{Map<String,Object?>? body,void Function()? beforeSend}) async {
    ResponseBody? unconsumed;
    try {
      await _accentLive(school,scope,lease,request);
      beforeSend?.call();
      final reply = await _dio.request<ResponseBody>('/api/v1/schools/${school.id}/branding/accent',
        data:body,cancelToken:request,options:Options(method:body==null?'GET':'PUT',
          responseType:ResponseType.stream,receiveDataWhenStatusError:false,followRedirects:false,
          validateStatus:(code)=>code==200,contentType:Headers.jsonContentType,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      unconsumed = reply.data;
      await _accentLive(school,scope,lease,request);
      final received = unconsumed,envelope = _schoolAccentEnvelope(reply.headers);
      if (received == null) throw _invalid;
      unconsumed = null;
      final raw = await readBoundedUtf8Body(received.stream,maxBytes:_accentWireBound,
        ensureCurrent:(){
          _accentCurrent(school,scope,request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        },abort:request.cancel);
      if (envelope.identity && envelope.length != null && utf8.encode(raw).length != envelope.length) {
        throw _invalid;
      }
      await _accentLive(school,scope,lease,request);
      final wire = _StaffCategoryWire(raw);
      final row = wire._object(8,(key)=>switch(key){
        'schoolId'||'slug'||'displayName'||'brandColor'||'timezone'||'locale'=>wire._string(),
        'publicEnabled'=>wire._boolean(),
        'brandRevision'=>wire._revision(),
        _=>throw _invalid,
      });
      wire._end();
      final id = _comparisonId(row['schoolId']),slug = _field(row,'slug',63),
          name = _field(row,'displayName',160),color = _field(row,'brandColor',7),
          timezone = _field(row,'timezone',64),locale = _field(row,'locale',35);
      final revision = row['brandRevision'] as int;
      if (id != school.id || slug != school.slug.value || name != school.displayName ||
          !reviewedSchoolAccentColor(color) || revision > _accentMaxRevision) {
        throw _invalid;
      }
      return (schoolId:id,slug:slug,displayName:name,brandColor:color,
        timezone:timezone,locale:locale,publicEnabled:row['publicEnabled'] as bool,revision:revision);
    } on DioException catch(error) {
      await _accentLive(school,scope,lease,request);
      throw switch(error.response?.statusCode){
        401=>_signedOut,403||404=>_forbidden,_=>_unavailable,
      };
    } on FormatException {
      throw _invalid;
    } finally {
      final remaining = unconsumed;
      if (remaining != null) await remaining.stream.listen((_) {}).cancel();
    }
  }
  Future<ReviewedSchoolAccentBasis> reviewSchoolAccent(SchoolMembership school,
      {required CancelToken cancel}) async {
    final scope = _accentScope(school);
    _accentCurrent(school,scope,cancel);
    _comparisonId(school.id);
    final fence = _accentFence(),key = fence.key(school.id),epoch = fence.epoch(key);
    if (epoch == null || !fence.mayReview(key)) throw _forbidden;
    return _withStaffFollowupTransport(cancel,(request)async{
      final AccessLease lease;
      try {
        lease = await _session.access();
      } on NoWorkspaceSession {
        throw _signedOut;
      }
      await _proveAccent(school,scope,lease,request);
      final state = await _accentWire(school,scope,lease,request);
      await _proveAccent(school,scope,lease,request);
      await _accentLive(school,scope,lease,request);
      if (state.revision >= _accentMaxRevision || !identical(fence,_accentFence()) ||
          !fence.mayReview(key) || !identical(fence.epoch(key),epoch)) {
        throw _forbidden;
      }
      return ReviewedSchoolAccentBasis._(scope,state,_accentBearer(lease),key,epoch);
    });
  }
  ReviewedSchoolAccentIntent? prepareSchoolAccent(SchoolMembership school,
      ReviewedSchoolAccentBasis basis,String target) {
    final fence = _accentFence();
    if (!school.permissions.contains(_accentGrant) || _session.protectedReadsSuspended ||
        _session.phase != SessionPhase.signedIn || basis._scope != _accentScope(school) ||
        !reviewedSchoolAccentColor(target) || target.toLowerCase() == basis.currentColor.toLowerCase() ||
        basis._key != fence.key(school.id) || !fence.mayReview(basis._key) ||
        !identical(fence.epoch(basis._key),basis._dispatchEpoch)) {
      return null;
    }
    return ReviewedSchoolAccentIntent._(basis,target);
  }
  bool _observeAccent(ReviewedSchoolAccentIntent intent,ReviewedSchoolAccentBasis basis,_AccentState current) {
    final before = basis._state;
    if (current.revision > before.revision + 1) intent._laterSeen = true;
    return !intent._laterSeen && current == (
      schoolId:before.schoolId,slug:before.slug,displayName:before.displayName,
      brandColor:intent.targetColor,timezone:before.timezone,locale:before.locale,
      publicEnabled:before.publicEnabled,revision:before.revision+1);
  }
  Future<ReviewedSchoolAccentOutcome> confirmSchoolAccent(SchoolMembership school,
      ReviewedSchoolAccentIntent intent,{required CancelToken cancel}) async {
    final basis = intent._basis;
    if (basis == null || intent._used) return ReviewedSchoolAccentOutcome.notSent;
    var sent = false;
    try {
      final scope = basis._scope,fence = _accentFence(),key = basis._key;
      _accentCurrent(school,scope,cancel);
      return await _withStaffFollowupTransport(cancel,(request)async{
        final lease = await _session.access();
        if (_accentBearer(lease) != basis._bearer) return ReviewedSchoolAccentOutcome.notSent;
        await _proveAccent(school,scope,lease,request);
        if (await _accentWire(school,scope,lease,request) != basis._state) {
          return ReviewedSchoolAccentOutcome.notSent;
        }
        await _proveAccent(school,scope,lease,request);
        final before = basis._state;
        final receipt = await _accentWire(school,scope,lease,request,
          body:{'expectedSlug':before.slug,'expectedColor':before.brandColor,
            'expectedRevision':before.revision,'expectedPublicEnabled':before.publicEnabled,
            'brandColor':intent.targetColor},beforeSend:(){
              _accentCurrent(school,scope,cancel);
              if (intent._used || !identical(intent._basis,basis) ||
                  !identical(fence,_accentFence()) || key != fence.key(school.id)) {
                throw _forbidden;
              }
              final owner = fence.claim(key,basis._dispatchEpoch);
              if (owner == null) throw _forbidden;
              intent._owner = owner;
              intent._used = true;
              sent = true;
            });
        if (!_observeAccent(intent,basis,receipt)) throw _invalid;
        await _proveAccent(school,scope,lease,request);
        final current = await _accentWire(school,scope,lease,request);
        if (!_observeAccent(intent,basis,current)) throw _invalid;
        await _proveAccent(school,scope,lease,request);
        await _accentLive(school,scope,lease,request);
        if (!identical(intent._basis,basis) || cancel.isCancelled) throw _signedOut;
        fence.finish(key,intent._owner!);
        return ReviewedSchoolAccentOutcome.recorded;
      });
    } catch(_) {
      return sent?ReviewedSchoolAccentOutcome.uncertain:ReviewedSchoolAccentOutcome.notSent;
    }
  }
  Future<ReviewedSchoolAccentOutcome> checkSchoolAccent(SchoolMembership school,
      ReviewedSchoolAccentIntent intent,{required CancelToken cancel}) async {
    final basis = intent._basis,owner = intent._owner;
    if (basis == null || owner == null) return ReviewedSchoolAccentOutcome.uncertain;
    try {
      final scope = basis._scope,fence = _accentFence();
      _accentCurrent(school,scope,cancel);
      return await _withStaffFollowupTransport(cancel,(request)async{
        final lease = await _session.access();
        if (_accentBearer(lease) != basis._bearer || basis._key != fence.key(school.id) ||
            !identical(fence._pending[basis._key],owner)) {
          return ReviewedSchoolAccentOutcome.uncertain;
        }
        await _proveAccent(school,scope,lease,request);
        final observed = await _accentWire(school,scope,lease,request);
        if (!_observeAccent(intent,basis,observed)) return ReviewedSchoolAccentOutcome.uncertain;
        await _proveAccent(school,scope,lease,request);
        await _accentLive(school,scope,lease,request);
        if (!identical(intent._basis,basis) || cancel.isCancelled) throw _signedOut;
        fence.finish(basis._key,owner);
        return ReviewedSchoolAccentOutcome.observed;
      });
    } catch(_) {
      return ReviewedSchoolAccentOutcome.uncertain;
    }
  }
}

({bool identity,int? length}) _schoolAccentEnvelope(Headers headers) {
  List<String> values(String name)=>headers.map.entries
    .where((entry)=>entry.key.toLowerCase()==name).expand((entry)=>entry.value).toList();
  final directives=values('cache-control').expand((v)=>v.split(','))
    .map((v)=>v.trim().toLowerCase()).toList();
  final ages=values('age'),lengths=values('content-length'),encodings=values('content-encoding');
  final length=lengths.length==1?lengths.single.trim():null;
  final encoding=encodings.length==1?encodings.single.trim().toLowerCase():null;
  if (!_staffFollowupPrivateReceipt(headers)||directives.toSet().length!=directives.length||
      ages.length>1||(ages.isNotEmpty&&ages.single.trim()!='0')||
      encodings.length>1||(encoding!=null&&!['identity','gzip'].contains(encoding))||
      lengths.length>1||(length!=null&&
        (RegExp(r'^(0|[1-9][0-9]{0,4})$').stringMatch(length)!=length||int.parse(length)>_accentWireBound))) {
    throw _invalid;
  }
  return (identity:encoding==null||encoding=='identity',length:length==null?null:int.parse(length));
}


/// Exact read-only school branding facts. These values never imply delivery.
typedef SchoolBrandingMetadata = ({
  String color,String timezone,String locale,bool publicEnabled,int revision,
});

final class CurrentSchoolBrandingMetadata {
  CurrentSchoolBrandingMetadata._(this._session,this._lease,this._state);
  final WorkspaceSession _session;
  AccessLease? _lease;
  SchoolBrandingMetadata? _state;
  void Function()? _cleanup;
  SchoolBrandingMetadata? get current{
    final lease=_lease;
    if(lease==null||!_session.isCurrentBearer(lease)){forget();}
    return _state;
  }
  void forget(){
    _lease=null;_state=null;_cleanup?.call();_cleanup=null;
  }
}

extension CurrentSchoolBrandingMetadataDirectory on SchoolDirectory {
  /// Independent observation only; no access to the accent mutation fence.
  Future<CurrentSchoolBrandingMetadata> readCurrentSchoolBrandingMetadata(
    SchoolMembership school,AccessLease lease,{required CancelToken cancel,
  })async{
    final scope=_accentScope(school);
    _comparisonId(school.id);
    bool current()=>!cancel.isCancelled&&_session.phase==SessionPhase.signedIn&&
      !_session.protectedReadsSuspended&&_session.isCurrentBearer(lease)&&
      school.permissions.contains(_accentGrant)&&scope==_accentScope(school);
    if(!current())throw _forbidden;
    final request=CancelToken();
    CancelToken? forward=request;
    unawaited(cancel.whenCancel.then<void>((_)=>forward?.cancel()));
    void Function()? unregister;
    void requireCurrent(){
      if(request.isCancelled||!current())throw _forbidden;
    }
    Future<String> read(String path,int bound)async{
      ResponseBody? remaining;
      try{
        requireCurrent();
        final reply=await _dio.get<ResponseBody>(path,cancelToken:request,
          options:Options(responseType:ResponseType.stream,followRedirects:false,
            receiveDataWhenStatusError:false,validateStatus:(status)=>status==200,
            headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
        remaining=reply.data;requireCurrent();
        final body=remaining,envelope=_classCreationEnvelope(reply.headers,bound);
        if(body==null||reply.statusCode!=200)throw _invalid;
        if(path!='/api/v1/me/schools')_schoolAccentEnvelope(reply.headers);
        remaining=null;
        final raw=await readBoundedUtf8Body(body.stream,maxBytes:bound,ensureCurrent:requireCurrent,
          abort:request.cancel,cancellation:request.whenCancel);
        if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
        requireCurrent();return raw;
      }on DioException catch(error){
        if(!current())throw _forbidden;
        throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
      }on FormatException{throw _invalid;}
      finally{
        if(remaining case final body?){
          if(!request.isCancelled)request.cancel();
          unawaited(_detachClassNoticeCreationBody(body));
        }
      }
    }
    Future<void> member()async{
      final wire=_StaffCategoryWire(await read('/api/v1/me/schools',1024*1024));
      final rows=<SchoolMembership>[];
      wire._require(0x5b);
      if(!wire._take(0x5d)){
        do{
          if(rows.length>=400)throw _invalid;
          rows.add(SchoolMembership.fromJson(wire._object(4,(name)=>switch(name){
            'id'||'slug'||'displayName'=>wire._string(),
            'permissions'=>(() {
              final values=<String>{};wire._require(0x5b);
              if(!wire._take(0x5d)){
                do{if(values.length>=512||!values.add(wire._string()))throw _invalid;}
                while(wire._take(0x2c));
                wire._require(0x5d);
              }
              return values.toList();
            })(),_=>throw _invalid,
          })));
        }while(wire._take(0x2c));
        wire._require(0x5d);
      }
      wire._end();
      final exact=rows.where((row)=>row.id==school.id);
      if(rows.map((row)=>_comparisonId(row.id)).toSet().length!=rows.length||
        exact.length!=1||exact.single.slug.value!=school.slug.value||
        exact.single.displayName!=school.displayName||!exact.single.permissions.contains(_accentGrant)){
        throw _forbidden;
      }
      requireCurrent();
    }
    Future<SchoolBrandingMetadata> fetch()async{
      await member();
      final wire=_StaffCategoryWire(await read('/api/v1/schools/${school.id}/branding/accent',_accentWireBound));
      final row=wire._object(8,(name)=>switch(name){
        'schoolId'||'slug'||'displayName'||'brandColor'||'timezone'||'locale'=>wire._string(),
        'publicEnabled'=>wire._boolean(),'brandRevision'=>wire._revision(),_=>throw _invalid,
      });
      wire._end();
      final color=_field(row,'brandColor',7),revision=row['brandRevision'] as int;
      if(row['schoolId']!=school.id||_comparisonId(row['schoolId'])!=school.id||
        _field(row,'slug',63)!=school.slug.value||_field(row,'displayName',160)!=school.displayName||
        !reviewedSchoolAccentColor(color)||revision>_accentMaxRevision){
        throw _invalid;
      }
      final result=(color:color,timezone:_field(row,'timezone',64),locale:_field(row,'locale',35),
        publicEnabled:row['publicEnabled'] as bool,revision:revision);
      await member();requireCurrent();
      return result;
    }
    try{
      unregister=_session.registerAccessCleanup(lease,request.cancel);
      final result=await Future.any<SchoolBrandingMetadata>([
        fetch(),request.whenCancel.then<SchoolBrandingMetadata>((_)=>throw _unavailable),
      ]).timeout(const Duration(seconds:30),onTimeout:(){request.cancel();throw _unavailable;});
      requireCurrent();
      final metadata=CurrentSchoolBrandingMetadata._(_session,lease,result);
      try{
        metadata._cleanup=_session.registerAccessCleanup(lease,metadata.forget);
        requireCurrent();
        return metadata;
      }catch(_){metadata.forget();rethrow;}
    }finally{forward=null;unregister?.call();}
  }
}
