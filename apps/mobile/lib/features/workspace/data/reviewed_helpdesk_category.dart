part of 'school_directory.dart';

const _reviewedCategoryGrant = 'helpdesk.categories.manage';
const _reviewedCategoryLimit = 32768;
const _reviewedCategoryMaxRevision = 9007199254740991;

typedef _ReviewedCategoryState = ({
  String id, String code, String label, bool enabled, int revision,
});
typedef _ReviewedCategoryScope = (Object, SchoolMembership, int, int);

/// The current Java API strips Character.isWhitespace at the ends and rejects
/// ISO controls. Require already-canonical input, preserving other Unicode.
bool reviewedHelpdeskCategoryLabel(String value) {
  if (value.isEmpty || value.length > 120) return false;
  final units = value.codeUnits;
  for (var i=0;i<units.length;i++) {
    final c=units[i];
    if (c<=0x1f || (c>=0x7f && c<=0x9f)) return false;
    if (c>=0xd800 && c<=0xdbff) {
      if (++i>=units.length || units[i]<0xdc00 || units[i]>0xdfff) {
        return false;
      }
    } else if (c>=0xdc00 && c<=0xdfff) {
      return false;
    }
  }
  bool edgeSpace(int c) => c==0x20 || c==0x1680 ||
    (c>=0x2000 && c<=0x2006) || (c>=0x2008 && c<=0x200a) ||
    c==0x2028 || c==0x2029 || c==0x205f || c==0x3000;
  return !edgeSpace(units.first) && !edgeSpace(units.last);
}

final class ReviewedHelpdeskCategoryChoice {
  const ReviewedHelpdeskCategoryChoice._(this._scope,this._bearer,this._state);
  final _ReviewedCategoryScope _scope;
  final String _bearer;
  final _ReviewedCategoryState _state;
  String get code => _state.code;
  String get label => _state.label;
  bool get enabled => _state.enabled;
  int get revision => _state.revision;
}
final class ReviewedHelpdeskCategoryPage {
  const ReviewedHelpdeskCategoryPage._(this.rows,this.next);
  final List<ReviewedHelpdeskCategoryChoice> rows;
  final ReviewedHelpdeskCategoryChoice? next;
}
final class ReviewedHelpdeskCategoryBasis {
  const ReviewedHelpdeskCategoryBasis._(this._choice,this._key,this._epoch);
  final ReviewedHelpdeskCategoryChoice _choice;
  final String _key;
  final Object _epoch;
  String get code => _choice.code;
  String get label => _choice.label;
  bool get enabled => _choice.enabled;
  int get revision => _choice.revision;
}
final class ReviewedHelpdeskCategoryIntent {
  ReviewedHelpdeskCategoryIntent._(this._basis,this.label,this.enabled);
  ReviewedHelpdeskCategoryBasis? _basis;
  final String label;
  final bool enabled;
  bool _used=false,_contradiction=false;
  Object? _owner;
  bool get mayCheck => _basis!=null&&_owner!=null&&!_contradiction;
  void forget() { _basis=null; }
}
enum ReviewedHelpdeskCategoryOutcome { notSent, uncertain, recorded, observed }

final class _ReviewedCategoryFence {
  _ReviewedCategoryFence(this.generation);
  final int generation;
  final _salt=List.generate(4,(_)=>Random.secure().nextInt(1<<30)).join(':');
  final _epochs=<String,Object>{},_pending=<String,Object>{};
  String key(String school,String category) => sha256.convert(utf8.encode('$_salt:$school:$category')).toString();
  Object? epoch(String key) {
    if (_epochs.containsKey(key)) return _epochs[key];
    if (_epochs.length>=256) return null;
    return _epochs[key]=Object();
  }
  bool available(String key) => !_pending.containsKey(key);
  Object? claim(String key,Object epoch) {
    if (!available(key)||!identical(_epochs[key],epoch)) return null;
    final owner=Object();
    _pending[key]=owner;
    _epochs[key]=Object();
    return owner;
  }
  void finish(String key,Object owner) {
    if (identical(_pending[key],owner)) _pending.remove(key);
  }
}
final _reviewedCategoryFences=Expando<_ReviewedCategoryFence>();

extension ReviewedHelpdeskCategoryDirectory on SchoolDirectory {
  _ReviewedCategoryFence _categoryEditFence() {
    var fence=_reviewedCategoryFences[this];
    if (fence==null || fence.generation!=_session.generation) {
      fence=_ReviewedCategoryFence(_session.generation);
      _reviewedCategoryFences[this]=fence;
    }
    return fence;
  }
  _ReviewedCategoryScope _categoryEditScope(SchoolMembership school)=>
    (_staffHelpdeskCategoryAuthority,school,_session.generation,_session.protectedReadEpoch);
  String _categoryEditBearer(AccessLease lease)=>sha256.convert(utf8.encode(lease.token)).toString();
  void _categoryEditCurrent(SchoolMembership school,_ReviewedCategoryScope scope,CancelToken request) {
    if (request.isCancelled || _session.phase!=SessionPhase.signedIn ||
        _session.protectedReadsSuspended) {
      throw _signedOut;
    }
    if (!school.permissions.contains(_reviewedCategoryGrant) || scope!=_categoryEditScope(school)) {
      throw _forbidden;
    }
  }
  Future<void> _categoryEditLive(SchoolMembership school,_ReviewedCategoryScope scope,
      AccessLease lease,CancelToken request) async {
    _categoryEditCurrent(school,scope,request);
    if (!_session.isCurrent(lease)) throw _signedOut;
    try {
      if ((await _session.access()).token!=lease.token) throw _signedOut;
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    _categoryEditCurrent(school,scope,request);
    if (!_session.isCurrent(lease)) throw _signedOut;
  }
  Future<AccessLease> _categoryEditAccess() async {
    try {
      return await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    } catch (_) {
      throw _unavailable;
    }
  }
  String _categoryEditRoot(SchoolMembership school) => '/api/v1/schools/${school.id}/helpdesk';
  Future<void> _proveCategoryEdit(SchoolMembership school,_ReviewedCategoryScope scope,
      AccessLease lease,CancelToken request) async {
    await _categoryEditLive(school,scope,lease,request);
    final rows=await _readMemberships(cancel:request,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await _categoryEditLive(school,scope,lease,request);
    final ids=rows.map((row)=>_comparisonId(row.id)).toSet();
    final exact=rows.where((row)=>row.id==school.id);
    if (ids.length!=rows.length||exact.length!=1||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName||
        !exact.single.permissions.contains(_reviewedCategoryGrant)) {
      throw _forbidden;
    }
    final capability=await _categoryEditWire('${_categoryEditRoot(school)}/capabilities',
      school,scope,lease,request,parse:(raw)=>_StaffCategoryWire(raw).capability());
    if (!capability) throw _forbidden;
    await _categoryEditLive(school,scope,lease,request);
  }
  Future<T> _categoryEditWire<T>(String path,SchoolMembership school,_ReviewedCategoryScope scope,
      AccessLease lease,CancelToken request,{required T Function(String) parse,
      Map<String,Object?>? body,Map<String,Object?>? query,void Function()? beforeSend}) async {
    ResponseBody? unconsumed;
    try {
      await _categoryEditLive(school,scope,lease,request);
      beforeSend?.call();
      final reply=await _dio.request<ResponseBody>(path,data:body,queryParameters:query,
        cancelToken:request,options:Options(method:body==null?'GET':'PUT',
          responseType:ResponseType.stream,receiveDataWhenStatusError:false,followRedirects:false,
          validateStatus:(code)=>code==200,contentType:Headers.jsonContentType,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      unconsumed=reply.data;
      await _categoryEditLive(school,scope,lease,request);
      final received=unconsumed,envelope=_reviewedCategoryEnvelope(reply.headers);
      if (received==null) throw _invalid;
      unconsumed=null;
      final raw=await readBoundedUtf8Body(received.stream,maxBytes:_reviewedCategoryLimit,
        ensureCurrent:(){
          _categoryEditCurrent(school,scope,request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        },abort:request.cancel);
      if (envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length) {
        throw _invalid;
      }
      await _categoryEditLive(school,scope,lease,request);
      return parse(raw);
    } on DioException catch(error) {
      await _categoryEditLive(school,scope,lease,request);
      throw switch(error.response?.statusCode){
        401=>_signedOut,403||404=>_forbidden,_=>_unavailable,
      };
    } on FormatException {
      throw _invalid;
    } finally {
      final remaining=unconsumed;
      if (remaining!=null) await remaining.stream.listen((_){}).cancel();
    }
  }
  Future<ReviewedHelpdeskCategoryPage> reviewedHelpdeskCategoryPage(SchoolMembership school,
      {ReviewedHelpdeskCategoryChoice? after,required CancelToken cancel}) async {
    final scope=_categoryEditScope(school);
    _categoryEditCurrent(school,scope,cancel);
    _comparisonId(school.id);
    return _withStaffFollowupTransport(cancel,(request)async{
      final lease=await _categoryEditAccess(),bearer=_categoryEditBearer(lease);
      if (after!=null && (after._scope!=scope||after._bearer!=bearer)) throw _forbidden;
      await _proveCategoryEdit(school,scope,lease,request);
      final rows=await _categoryEditWire('${_categoryEditRoot(school)}/categories',
        school,scope,lease,request,query:{'limit':_categoryPageSize,'after':?after?._state.id},
        parse:_reviewedCategoryPageWire);
      await _proveCategoryEdit(school,scope,lease,request);
      await _categoryEditLive(school,scope,lease,request);
      String? previous=after?._state.id;
      final codes=<String>{},choices=<ReviewedHelpdeskCategoryChoice>[];
      for (final row in rows) {
        if ((previous!=null&&row.id.compareTo(previous)<=0)||!codes.add(row.code)) throw _invalid;
        previous=row.id;
        choices.add(ReviewedHelpdeskCategoryChoice._(scope,bearer,row));
      }
      return ReviewedHelpdeskCategoryPage._(List.unmodifiable(choices),
        choices.length==_categoryPageSize?choices.last:null);
    });
  }
  Future<_ReviewedCategoryState> _categoryEditPoint(SchoolMembership school,_ReviewedCategoryScope scope,
      AccessLease lease,CancelToken request,_ReviewedCategoryState basis,
      {Map<String,Object?>? body,void Function()? beforeSend}) async {
    final result=await _categoryEditWire('${_categoryEditRoot(school)}/categories/${basis.id}',
      school,scope,lease,request,body:body,beforeSend:beforeSend,parse:_reviewedCategoryPointWire);
    if (result.id!=basis.id||result.code!=basis.code) throw _invalid;
    return result;
  }
  Future<ReviewedHelpdeskCategoryBasis> reviewHelpdeskCategory(SchoolMembership school,
      ReviewedHelpdeskCategoryChoice choice,{required CancelToken cancel}) async {
    final scope=choice._scope;
    _categoryEditCurrent(school,scope,cancel);
    final fence=_categoryEditFence(),key=fence.key(school.id,choice._state.id),epoch=fence.epoch(key);
    if (epoch==null||!fence.available(key)) throw _forbidden;
    return _withStaffFollowupTransport(cancel,(request)async{
      final lease=await _categoryEditAccess();
      if (_categoryEditBearer(lease)!=choice._bearer) throw _forbidden;
      await _proveCategoryEdit(school,scope,lease,request);
      final current=await _categoryEditPoint(school,scope,lease,request,choice._state);
      await _proveCategoryEdit(school,scope,lease,request);
      await _categoryEditLive(school,scope,lease,request);
      if (current!=choice._state||current.revision>=_reviewedCategoryMaxRevision||
          !identical(fence,_categoryEditFence())||!fence.available(key)||!identical(epoch,fence.epoch(key))) {
        throw _forbidden;
      }
      return ReviewedHelpdeskCategoryBasis._(choice,key,epoch);
    });
  }
  ReviewedHelpdeskCategoryIntent? prepareHelpdeskCategory(SchoolMembership school,
      ReviewedHelpdeskCategoryBasis basis,String label,bool enabled) {
    final choice=basis._choice,fence=_categoryEditFence();
    if (_session.protectedReadsSuspended||_session.phase!=SessionPhase.signedIn||
        !school.permissions.contains(_reviewedCategoryGrant)||choice._scope!=_categoryEditScope(school)||
        !reviewedHelpdeskCategoryLabel(label)||(label==basis.label&&enabled==basis.enabled)||
        basis._key!=fence.key(school.id,choice._state.id)||!fence.available(basis._key)||
        !identical(fence.epoch(basis._key),basis._epoch)) {
      return null;
    }
    return ReviewedHelpdeskCategoryIntent._(basis,label,enabled);
  }
  bool _categoryEditMatches(ReviewedHelpdeskCategoryIntent intent,ReviewedHelpdeskCategoryBasis basis,
      _ReviewedCategoryState observed) {
    final before=basis._choice._state;
    final matches=observed==(id:before.id,code:before.code,label:intent.label,
      enabled:intent.enabled,revision:before.revision+1);
    if (observed.revision>before.revision+1||
        (observed.revision==before.revision+1&&!matches)) {
      intent._contradiction=true;
    }
    return matches&&!intent._contradiction;
  }
  Future<ReviewedHelpdeskCategoryOutcome> confirmHelpdeskCategory(SchoolMembership school,
      ReviewedHelpdeskCategoryIntent intent,{required CancelToken cancel}) async {
    final basis=intent._basis;
    if (basis==null||intent._used) return ReviewedHelpdeskCategoryOutcome.notSent;
    var sent=false;
    try {
      final choice=basis._choice,scope=basis._choice._scope,fence=_categoryEditFence();
      _categoryEditCurrent(school,scope,cancel);
      return await _withStaffFollowupTransport(cancel,(request)async{
        final lease=await _session.access();
        if (_categoryEditBearer(lease)!=choice._bearer) return ReviewedHelpdeskCategoryOutcome.notSent;
        await _proveCategoryEdit(school,scope,lease,request);
        if (await _categoryEditPoint(school,scope,lease,request,choice._state)!=choice._state) {
          return ReviewedHelpdeskCategoryOutcome.notSent;
        }
        await _proveCategoryEdit(school,scope,lease,request);
        final receipt=await _categoryEditPoint(school,scope,lease,request,choice._state,
          body:{'label':intent.label,'enabled':intent.enabled,'expectedRevision':basis.revision},
          beforeSend:(){
            _categoryEditCurrent(school,scope,cancel);
            if (intent._used||!identical(intent._basis,basis)||!identical(fence,_categoryEditFence())||
                basis._key!=fence.key(school.id,choice._state.id)) {
              throw _forbidden;
            }
            final owner=fence.claim(basis._key,basis._epoch);
            if (owner==null) throw _forbidden;
            intent._owner=owner;intent._used=true;sent=true;
          });
        // A malformed receipt can be recovered by an authoritative point read.
        // Only an authenticated current GET contradiction latches uncertainty.
        final before=choice._state;
        if (receipt!=(id:before.id,code:before.code,label:intent.label,
            enabled:intent.enabled,revision:before.revision+1)) {
          throw _invalid;
        }
        await _proveCategoryEdit(school,scope,lease,request);
        final observed=await _categoryEditPoint(school,scope,lease,request,choice._state);
        await _proveCategoryEdit(school,scope,lease,request);
        await _categoryEditLive(school,scope,lease,request);
        if (!identical(intent._basis,basis)||cancel.isCancelled) throw _signedOut;
        if (!_categoryEditMatches(intent,basis,observed)) throw _invalid;
        fence.finish(basis._key,intent._owner!);
        return ReviewedHelpdeskCategoryOutcome.recorded;
      });
    } catch(_) {
      return sent?ReviewedHelpdeskCategoryOutcome.uncertain:ReviewedHelpdeskCategoryOutcome.notSent;
    }
  }
  Future<ReviewedHelpdeskCategoryOutcome> checkHelpdeskCategory(SchoolMembership school,
      ReviewedHelpdeskCategoryIntent intent,{required CancelToken cancel}) async {
    final basis=intent._basis,owner=intent._owner;
    if (basis==null||owner==null||intent._contradiction) return ReviewedHelpdeskCategoryOutcome.uncertain;
    try {
      final choice=basis._choice,scope=basis._choice._scope,fence=_categoryEditFence();
      _categoryEditCurrent(school,scope,cancel);
      return await _withStaffFollowupTransport(cancel,(request)async{
        final lease=await _session.access();
        if (_categoryEditBearer(lease)!=choice._bearer||basis._key!=fence.key(school.id,choice._state.id)||
            !identical(fence._pending[basis._key],owner)) {
          return ReviewedHelpdeskCategoryOutcome.uncertain;
        }
        await _proveCategoryEdit(school,scope,lease,request);
        final observed=await _categoryEditPoint(school,scope,lease,request,choice._state);
        await _proveCategoryEdit(school,scope,lease,request);
        await _categoryEditLive(school,scope,lease,request);
        if (!identical(intent._basis,basis)||cancel.isCancelled) throw _signedOut;
        if (!_categoryEditMatches(intent,basis,observed)) return ReviewedHelpdeskCategoryOutcome.uncertain;
        fence.finish(basis._key,owner);
        return ReviewedHelpdeskCategoryOutcome.observed;
      });
    } catch(_) {
      return ReviewedHelpdeskCategoryOutcome.uncertain;
    }
  }
}

_ReviewedCategoryState _reviewedCategoryRow(_StaffCategoryWire wire) {
  final row=wire._object(5,(key)=>switch(key){
    'id'||'code'||'label'=>wire._string(),
    'enabled'=>wire._boolean(),
    'revision'=>wire._revision(),
    _=>throw _invalid,
  });
  final id=_comparisonId(row['id']),code=_field(row,'code',32),label=row['label'] as String;
  if (_helpdeskCode.stringMatch(code)!=code||!reviewedHelpdeskCategoryLabel(label)) throw _invalid;
  return (id:id,code:code,label:label,enabled:row['enabled'] as bool,revision:row['revision'] as int);
}
_ReviewedCategoryState _reviewedCategoryPointWire(String raw) {
  final wire=_StaffCategoryWire(raw),row=_reviewedCategoryRow(wire);
  wire._end();
  return row;
}
List<_ReviewedCategoryState> _reviewedCategoryPageWire(String raw) {
  final wire=_StaffCategoryWire(raw),rows=<_ReviewedCategoryState>[];
  wire._require(0x5b);
  if (!wire._take(0x5d)) {
    do {
      if (rows.length==_categoryPageSize) throw _invalid;
      rows.add(_reviewedCategoryRow(wire));
    } while (wire._take(0x2c));
    wire._require(0x5d);
  }
  wire._end();
  return rows;
}

({bool identity,int? length}) _reviewedCategoryEnvelope(Headers headers) {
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
        (RegExp(r'^(0|[1-9][0-9]{0,4})$').stringMatch(length)!=length||int.parse(length)>_reviewedCategoryLimit))) {
    throw _invalid;
  }
  return (identity:encoding==null||encoding=='identity',length:length==null?null:int.parse(length));
}

// Creation is deliberately separate from editing a known category revision.
typedef HelpdeskCategoryCreationText = ({String code, String label});
enum HelpdeskCategoryCreationOutcome { notSent, uncertain, recorded, observed }

HelpdeskCategoryCreationText? reviewHelpdeskCategoryCreationText(String code, String label) {
  // Match native raw UTF-16 Bean Validation bounds and Java strip. The label
  // rejects ISO controls before strip, unlike the separate code normalization.
  if (code.length > 32 || label.length > 120 ||
      !_wellFormedCurriculumAuthorUnicode(code) ||
      !_wellFormedCurriculumAuthorUnicode(label) ||
      RegExp(r'[\x00-\x1f\x7f-\x9f]').hasMatch(label)) {
    return null;
  }
  final rawCode = _appendJavaStrip(code), canonicalLabel = _appendJavaStrip(label);
  if (RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,31}$').stringMatch(rawCode) != rawCode ||
      !reviewedHelpdeskCategoryLabel(canonicalLabel)) {
    return null;
  }
  return (code: rawCode.toUpperCase(), label: canonicalLabel);
}

final _helpdeskCategoryCreationFences = Expando<_LessonDraftFences>();
final _helpdeskCategoryCreationId = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

final class ReviewedHelpdeskCategoryCreation {
  ReviewedHelpdeskCategoryCreation._(
    this._directory, this._school, this._scope, this._lease, this._fence,
    this._key, this._epoch, this._text,
  );
  final SchoolDirectory _directory;
  final SchoolMembership _school;
  final _ReviewedCategoryScope _scope;
  final AccessLease _lease;
  final _LessonDraftFences _fence;
  final int _key, _epoch;
  HelpdeskCategoryCreationText? _text;
  _ReviewedCategoryState? _receipt;
  void Function()? _unregister;
  CancelToken? _transport;
  bool _attempted = false, _busy = false, _finished = false, _contradiction = false;
  HelpdeskCategoryCreationText? get text => _text;
  bool get mayCheck => _attempted && !_busy && !_finished && !_contradiction &&
      _text != null && _receipt != null;
  void forget() {
    _transport?.cancel();
    _transport = null;
    _unregister?.call();
    _unregister = null;
    _text = null;
    _receipt = null;
  }
}

extension ReviewedHelpdeskCategoryCreationDirectory on SchoolDirectory {
  _LessonDraftFences _helpdeskCategoryCreationFence() {
    var fence = _helpdeskCategoryCreationFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _LessonDraftFences(_session.generation);
      _helpdeskCategoryCreationFences[this] = fence;
    }
    return fence;
  }

  bool _currentHelpdeskCategoryCreation(
    SchoolMembership school, ReviewedHelpdeskCategoryCreation review,
  ) => identical(this, review._directory) && identical(school, review._school) &&
      school.canViewHelpdeskConfiguration &&
      review._scope == _categoryEditScope(school) &&
      _session.isCurrentBearer(review._lease) &&
      identical(review._fence, _helpdeskCategoryCreationFence()) && review.text != null;

  Future<ReviewedHelpdeskCategoryCreation> reviewHelpdeskCategoryCreation(
    SchoolMembership school, String code, String label, {
      required CancelToken cancel,
    }) async {
    final text = reviewHelpdeskCategoryCreationText(code, label);
    if (text == null || !school.canViewHelpdeskConfiguration ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended || cancel.isCancelled) {
      throw _forbidden;
    }
    final scope = _categoryEditScope(school), fence = _helpdeskCategoryCreationFence();
    final key = fence.key('${_categoryEditRoot(school)}/categories/${text.code}');
    final epoch = fence.epoch(key);
    if (!fence.mayReview(key)) throw _forbidden;
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    final review = await _withStaffFollowupTransport(cancel, (request) async {
      final reader = _HelpdeskCategoryCreationReader(this, school, scope, lease, request);
      await reader.prove();
      if (!identical(fence, _helpdeskCategoryCreationFence()) ||
          !fence.mayReview(key) || fence.epoch(key) != epoch) {
        throw _forbidden;
      }
      return ReviewedHelpdeskCategoryCreation._(
        this, school, scope, lease, fence, key, epoch, text,
      );
    });
    try {
      review._unregister = _session.registerAccessCleanup(lease, review.forget);
      if (cancel.isCancelled || !canConfirmHelpdeskCategoryCreation(school, review)) {
        review.forget();
        throw _forbidden;
      }
      return review;
    } on NoWorkspaceSession {
      review.forget();
      throw _signedOut;
    }
  }

  /// Gate a separate creation pane before any user input or review is shown.
  Future<void> verifyHelpdeskCategoryCreationAccess(
    SchoolMembership school, AccessLease lease, {
      required CancelToken cancel,
    }) async {
    final scope = _categoryEditScope(school);
    await _withStaffFollowupTransport(cancel, (request) async {
      final reader = _HelpdeskCategoryCreationReader(this, school, scope, lease, request);
      await reader.prove();
    });
    if (cancel.isCancelled || scope != _categoryEditScope(school) ||
        !_session.isCurrentBearer(lease)) {
      throw _forbidden;
    }
  }

  bool canConfirmHelpdeskCategoryCreation(
    SchoolMembership school, ReviewedHelpdeskCategoryCreation review,
  ) => !review._attempted && !review._busy && !review._finished &&
      !review._contradiction && _currentHelpdeskCategoryCreation(school, review) &&
      review._fence.mayReview(review._key) &&
      review._fence.epoch(review._key) == review._epoch;

  Future<HelpdeskCategoryCreationOutcome> confirmHelpdeskCategoryCreation(
    SchoolMembership school, ReviewedHelpdeskCategoryCreation review, {
      required bool confirmed, required CancelToken cancel,
    }) async {
    final text = review.text;
    if (!confirmed || text == null || !canConfirmHelpdeskCategoryCreation(school, review)) {
      return HelpdeskCategoryCreationOutcome.notSent;
    }
    review._busy = true;
    try {
      final result = await _withStaffFollowupTransport(cancel, (request) async {
        review._transport = request;
        final reader = _HelpdeskCategoryCreationReader(
          this, school, review._scope, review._lease, request,
        );
        await reader.prove();
        final raw = await reader.wire(reader.base,
          body: {'code': text.code, 'label': text.label}, beforeSend: () {
            reader.current();
            if (review._attempted || review.text != text ||
                !_currentHelpdeskCategoryCreation(school, review) ||
                !review._fence.reserve(review._key, review._epoch)) {
              throw _forbidden;
            }
            // A code is reserved by native uniqueness even after disabling.
            // A local attempted code is never released, including on success.
            review._attempted = true;
          },
        );
        final receipt = _reviewedCategoryPointWire(raw);
        if (_helpdeskCategoryCreationId.stringMatch(receipt.id) != receipt.id ||
            receipt.code != text.code || receipt.label != text.label ||
            !receipt.enabled || receipt.revision != 0) {
          review._contradiction = true;
          throw _invalid;
        }
        if (review.text != text || !_currentHelpdeskCategoryCreation(school, review)) {
          throw _forbidden;
        }
        review._receipt = receipt;
        await _observeHelpdeskCategoryCreation(reader, review, receipt);
        return HelpdeskCategoryCreationOutcome.recorded;
      });
      if (result == HelpdeskCategoryCreationOutcome.recorded &&
          !cancel.isCancelled && _currentHelpdeskCategoryCreation(school, review) &&
          !review._contradiction) {
        review._finished = true;
        review.forget();
        return result;
      }
      return review._attempted ? HelpdeskCategoryCreationOutcome.uncertain : result;
    } catch (_) {
      return review._attempted
          ? HelpdeskCategoryCreationOutcome.uncertain
          : HelpdeskCategoryCreationOutcome.notSent;
    } finally {
      review._transport = null;
      review._busy = false;
      if (review._attempted && !review.mayCheck) review.forget();
    }
  }

  Future<void> _observeHelpdeskCategoryCreation(
    _HelpdeskCategoryCreationReader reader, ReviewedHelpdeskCategoryCreation review,
    _ReviewedCategoryState receipt,
  ) async {
    await reader.prove();
    final row = _reviewedCategoryPointWire(await reader.wire('${reader.base}/${receipt.id}'));
    await reader.prove();
    if (row != receipt) {
      review._contradiction = true;
      throw _invalid;
    }
    reader.current();
  }

  Future<HelpdeskCategoryCreationOutcome> checkHelpdeskCategoryCreation(
    SchoolMembership school, ReviewedHelpdeskCategoryCreation review, {
      required CancelToken cancel,
    }) async {
    final receipt = review._receipt;
    if (receipt == null || !review.mayCheck ||
        !_currentHelpdeskCategoryCreation(school, review)) {
      return HelpdeskCategoryCreationOutcome.uncertain;
    }
    review._busy = true;
    try {
      await _withStaffFollowupTransport(cancel, (request) async {
        review._transport = request;
        final reader = _HelpdeskCategoryCreationReader(
          this, school, review._scope, review._lease, request,
        );
        await _observeHelpdeskCategoryCreation(reader, review, receipt);
      });
      if (cancel.isCancelled || !_currentHelpdeskCategoryCreation(school, review) ||
          review._contradiction) {
        return HelpdeskCategoryCreationOutcome.uncertain;
      }
      review._finished = true;
      review.forget();
      return HelpdeskCategoryCreationOutcome.observed;
    } catch (_) {
      return HelpdeskCategoryCreationOutcome.uncertain;
    } finally {
      review._transport = null;
      review._busy = false;
      if (review._contradiction) review.forget();
    }
  }
}

// Neither the older category pager nor the edit transport is authority: this
// creation slice keeps its own exact owned bearer from review through receipt.
final class _HelpdeskCategoryCreationReader {
  _HelpdeskCategoryCreationReader(this.directory, this.school, this.scope, this.lease, this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final _ReviewedCategoryScope scope;
  final AccessLease lease;
  final CancelToken request;
  String get base => '${directory._categoryEditRoot(school)}/categories';

  void current() {
    directory._categoryEditCurrent(school, scope, request);
    if (!directory._session.isCurrentBearer(lease)) throw _signedOut;
    _comparisonId(school.id);
  }

  Future<void> membership() async {
    current();
    final rows = await directory._readMemberships(
      cancel: request, retryUnauthorized: false,
      requireCompleteResponse: true, exactPrivateJson: true,
    );
    current();
    final ids = rows.map((row) => _comparisonId(row.id)).toSet();
    final exact = rows.where((row) => row.id == school.id);
    if (ids.length != rows.length || exact.length != 1 ||
        exact.single.slug.value != school.slug.value ||
        exact.single.displayName != school.displayName ||
        !exact.single.canViewHelpdeskConfiguration) {
      throw _forbidden;
    }
  }

  Future<void> prove() async {
    await membership();
    final raw = await wire('${directory._categoryEditRoot(school)}/capabilities');
    if (!_StaffCategoryWire(raw).capability()) throw _forbidden;
    await membership();
    current();
  }

  Future<String> wire(String path, {
    Map<String, Object?>? body, void Function()? beforeSend,
  }) async {
    ResponseBody? remaining;
    try {
      current();
      if (body != null) {
        if (beforeSend == null || path != base) throw _invalid;
        beforeSend();
      }
      final response = await directory._dio.request<ResponseBody>(
        path, data: body, cancelToken: request, options: Options(
          method: body == null ? 'GET' : 'POST',
          responseType: ResponseType.stream, followRedirects: false,
          receiveDataWhenStatusError: false,
          validateStatus: (code) => code == (body == null ? 200 : 201),
          contentType: body == null ? null : Headers.jsonContentType,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json', 'Cache-Control': 'no-store',
          },
        ),
      );
      remaining = response.data;
      current();
      final received = remaining, envelope = _reviewedCategoryEnvelope(response.headers);
      if (received == null || response.statusCode != (body == null ? 200 : 201)) {
        throw _invalid;
      }
      remaining = null;
      final raw = await readBoundedUtf8Body(
        received.stream, maxBytes: _reviewedCategoryLimit,
        ensureCurrent: current, abort: request.cancel,
      );
      if (envelope.identity && envelope.length != null &&
          utf8.encode(raw).length != envelope.length) {
        throw _invalid;
      }
      current();
      return raw;
    } on DioException catch (error) {
      current();
      throw switch (error.response?.statusCode) {
        401 => _signedOut,
        403 || 404 || 409 => _forbidden,
        _ => _unavailable,
      };
    } on FormatException {
      throw _invalid;
    } finally {
      final body = remaining;
      if (body != null) await body.stream.listen((_) {}).cancel();
    }
  }
}
