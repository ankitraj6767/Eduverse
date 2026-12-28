part of 'school_directory.dart';

const _transportRouteDraftManage = 'transport.routes.manage';
final _transportRouteDraftUuidV4 = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

typedef TransportRouteDraftCreationText = ({String code, String label});

/// Accept exact canonical text only; no hidden normalization.
TransportRouteDraftCreationText? reviewTransportRouteDraftCreationText(String code,String label){
  if(_assignedRouteCode.stringMatch(code)!=code||
      !_wellFormedCurriculumAuthorUnicode(label)||label.isEmpty||label.length>120||
      _appendJavaStrip(label)!=label||label.trim().isEmpty||_transportLabelControls.hasMatch(label)){return null;}
  return (code:code,label:label);
}

extension TransportRouteDraftCreationGrant on SchoolMembership {
  bool get canCreateTransportRouteDraft =>
      permissions.contains(_transportRouteDraftManage);
}

enum TransportRouteDraftCreationOutcome { notSent, uncertain, recorded, observed }

final class ReviewedTransportRouteDraftCreation {
  ReviewedTransportRouteDraftCreation._(
    this._directory, this._school, this._scope, this._lease, this._fence,
    this._key, this._epoch, this._text,this._transportRouteDraftZone,this._transportRouteDraftReviewCancel,
  );
  final SchoolDirectory _directory;
  final SchoolMembership _school;
  final _TransportRouteDraftScope _scope;
  final AccessLease _lease;
  final _LessonDraftFences _fence;
  final int _key, _epoch;
  TransportRouteDraftCreationText? _text;
  void Function()? _unregister;
  bool _attempted = false, _busy = false, _retained = false;
  CancelToken? _transportRouteDraftRequest,_transportRouteDraftReviewCancel;
  void Function()? _transportRouteDraftDetachLifetime;
  String? _transportRouteDraftReceipt,_transportRouteDraftZone;
  TransportRouteDraftCreationText? get text {
    if (_transportRouteDraftReviewCancel?.isCancelled != false || !_directory._session.isCurrentBearer(_lease)) {
      forget();
    }
    return _text;
  }
  void forget() {
    _unregister?.call();
    _unregister = null;
    _transportRouteDraftDetachLifetime?.call();_transportRouteDraftDetachLifetime=null;
    _transportRouteDraftReviewCancel=null;
    _text = null;
    _retained = false;
    _transportRouteDraftReceipt=null;_transportRouteDraftZone=null;
    _transportRouteDraftRequest?.cancel();
    _transportRouteDraftRequest = null;
  }
}

// Never release an attempted code-intent fence in the current session.
typedef _TransportRouteDraftScope = (String,int,int);
final _transportRouteDraftCreationFences = Expando<_LessonDraftFences>();

extension ReviewedTransportRouteDraftCreationDirectory on SchoolDirectory {
  _TransportRouteDraftScope _transportRouteDraftScope(SchoolMembership school)=>(school.id,_session.generation,_session.protectedReadEpoch);
  String _transportRouteDraftRoot(SchoolMembership school)=>'/api/v1/schools/${_comparisonId(school.id)}/transport/routes';
  _LessonDraftFences _transportRouteDraftCreationFence() {
    var fence = _transportRouteDraftCreationFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _LessonDraftFences(_session.generation);
      _transportRouteDraftCreationFences[this] = fence;
    }
    return fence;
  }

  bool _transportRouteDraftCreationCurrent(
    SchoolMembership school, ReviewedTransportRouteDraftCreation review,
  ) => identical(review._directory, this) && identical(review._school, school) &&
      school.canCreateTransportRouteDraft &&
      review._scope == _transportRouteDraftScope(school) &&
      _session.isCurrentBearer(review._lease) &&
      identical(review._fence, _transportRouteDraftCreationFence()) && review.text != null;

  Future<ReviewedTransportRouteDraftCreation> reviewTransportRouteDraftCreation(
    SchoolMembership school, String code, String label, {
    required CancelToken cancel,
  }) async {
    final text = reviewTransportRouteDraftCreationText(code, label);
    if (text == null || !school.canCreateTransportRouteDraft ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended || cancel.isCancelled) {
      throw _forbidden;
    }
    final scope = _transportRouteDraftScope(school), fence = _transportRouteDraftCreationFence();
    final key = fence.key('${_transportRouteDraftRoot(school)}/${text.code}');
    final epoch = fence.epoch(key);
    if (!fence.mayReview(key)) throw _forbidden;
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    final review = await _withTransportRouteDraftRequest(cancel, (request) async {
      final reader = _TransportRouteDraftCreationReader(this, school, scope, lease, request);
      final zone=await reader.prove();
      if (!identical(fence, _transportRouteDraftCreationFence()) ||
          !fence.mayReview(key) || fence.epoch(key) != epoch) {
        throw _forbidden;
      }
      return ReviewedTransportRouteDraftCreation._(
        this, school, scope, lease, fence, key, epoch, text,zone,cancel,
      );
    });
    try {
      if(cancel.isCancelled){review.forget();throw _signedOut;}
      review._unregister = _session.registerAccessCleanup(lease, review.forget);
      ReviewedTransportRouteDraftCreation? lifetime=review;
      review._transportRouteDraftDetachLifetime=()=>lifetime=null;
      unawaited(cancel.whenCancel.then<void>((_)=>lifetime?.forget()));
      if (cancel.isCancelled || !canConfirmTransportRouteDraftCreation(school, review)) {
        review.forget();
        throw _forbidden;
      }
      return review;
    } on NoWorkspaceSession {
      review.forget();
      throw _signedOut;
    }
  }

  /// Gate a fresh management pane before any protected child or inputs exist.
  Future<void> verifyTransportRouteDraftCreationAccess(
    SchoolMembership school, AccessLease lease, {
    required CancelToken cancel,
  }) async {
    final scope = _transportRouteDraftScope(school);
    await _withTransportRouteDraftRequest(cancel, (request) async {
      final reader = _TransportRouteDraftCreationReader(this, school, scope, lease, request);
      await reader.prove();
    });
    if (cancel.isCancelled || scope != _transportRouteDraftScope(school) ||
        !_session.isCurrentBearer(lease)) {
      throw _forbidden;
    }
  }

  bool canConfirmTransportRouteDraftCreation(
    SchoolMembership school, ReviewedTransportRouteDraftCreation review,
  ) => !review._attempted && !review._busy &&
      _transportRouteDraftCreationCurrent(school, review) &&
      review._fence.mayReview(review._key) &&
      review._fence.epoch(review._key) == review._epoch;

  Future<TransportRouteDraftCreationOutcome> confirmTransportRouteDraftCreation(
    SchoolMembership school, ReviewedTransportRouteDraftCreation review, {
    required bool confirmed, required CancelToken cancel,
  }) async {
    final text = review.text;
    if (!confirmed || text == null ||
        !canConfirmTransportRouteDraftCreation(school, review)) {
      return TransportRouteDraftCreationOutcome.notSent;
    }
    review._busy=true;
    try{
      await _withTransportRouteDraftRequest(cancel,(request)async{
        review._transportRouteDraftRequest=request;
        final reader=_TransportRouteDraftCreationReader(this,school,review._scope,review._lease,request);
        final zone=await reader.prove();
        if(zone!=review._transportRouteDraftZone)throw _invalid;
        final raw=await reader.wire(_transportRouteDraftRoot(school),body:{'code':text.code,'label':text.label},
          beforeSend:(){
            reader.current();
            if(review._attempted||review.text!=text||!_transportRouteDraftCreationCurrent(school,review)||
                !review._fence.reserve(review._key,review._epoch)) {
              throw _forbidden;
            }
            review._attempted=true;
          });
        final wire=_StaffCategoryWire(raw),row=_transportDraftRouteWire(wire);
        wire._end();
        final id=_id(row);
        if(_transportRouteDraftUuidV4.stringMatch(id)!=id||!_matchesTransportDraftRoute(row,id,text))throw _invalid;
        if(!_transportRouteDraftCreationCurrent(school,review))throw _signedOut;
        review._transportRouteDraftReceipt=id;review._transportRouteDraftZone=zone;
        await reader.observe(id,text,zone);
      });
      if(cancel.isCancelled||!_transportRouteDraftCreationCurrent(school,review))return TransportRouteDraftCreationOutcome.uncertain;
      return TransportRouteDraftCreationOutcome.recorded;
    }on DirectoryFailure catch(error){
      review._retained=error.kind==DirectoryFailureKind.unavailable&&review._transportRouteDraftReceipt!=null&&
          !cancel.isCancelled&&_transportRouteDraftCreationCurrent(school,review);
      return review._attempted?TransportRouteDraftCreationOutcome.uncertain:TransportRouteDraftCreationOutcome.notSent;
    }catch(_){
      return review._attempted?TransportRouteDraftCreationOutcome.uncertain:TransportRouteDraftCreationOutcome.notSent;
    }finally{
      review._transportRouteDraftRequest=null;
      review._busy=false;
      if(!review._retained)review.forget();
    }
  }
  bool canObserveTransportRouteDraftCreation(SchoolMembership school,ReviewedTransportRouteDraftCreation review)=>
    review._attempted&&review._retained&&!review._busy&&review._transportRouteDraftReceipt!=null&&
      _transportRouteDraftCreationCurrent(school,review);
  Future<TransportRouteDraftCreationOutcome> observeTransportRouteDraftCreation(
    SchoolMembership school,ReviewedTransportRouteDraftCreation review,{required CancelToken cancel})async{
    final text=review.text,id=review._transportRouteDraftReceipt,zone=review._transportRouteDraftZone;
    if(text==null||id==null||zone==null||cancel.isCancelled||!canObserveTransportRouteDraftCreation(school,review)){
      return TransportRouteDraftCreationOutcome.uncertain;
    }
    review._busy=true;
    try{
      await _withTransportRouteDraftRequest(cancel,(request)async{
        review._transportRouteDraftRequest=request;
        final reader=_TransportRouteDraftCreationReader(this,school,review._scope,review._lease,request);
        await reader.observe(id,text,zone);
      });
      return !cancel.isCancelled&&_transportRouteDraftCreationCurrent(school,review)?
          TransportRouteDraftCreationOutcome.observed:TransportRouteDraftCreationOutcome.uncertain;
    }catch(_){return TransportRouteDraftCreationOutcome.uncertain;}
    finally{review._transportRouteDraftRequest=null;review._busy=false;review.forget();}
  }
}

Map<String,Object?> _transportDraftRouteWire(_StaffCategoryWire wire)=>wire._object(5,(key)=>switch(key){
  'id'||'code'||'label'||'state'=>wire._string(),
  'revision'=>wire._revision(),_=>throw _invalid,
});
bool _matchesTransportDraftRoute(Map<String,Object?> row,String id,TransportRouteDraftCreationText text)=>
  _id(row)==id&&row['code']==text.code&&row['label']==text.label&&row['state']=='DRAFT'&&row['revision']==0;

Future<T> _withTransportRouteDraftRequest<T>(CancelToken caller,Future<T> Function(CancelToken) run)async{
  if(caller.isCancelled)throw _signedOut;
  final request=CancelToken();CancelToken? forward=request;
  unawaited(caller.whenCancel.then<void>((_)=>forward?.cancel()));
  try{
    return await Future.any<T>([run(request),request.whenCancel.then<T>((_)=>throw _signedOut)])
      .timeout(const Duration(seconds:30),onTimeout:(){request.cancel();throw _unavailable;});
  }catch(_){if(!request.isCancelled)request.cancel();rethrow;}
  finally{forward=null;}
}

final class _TransportRouteDraftCreationReader {
  _TransportRouteDraftCreationReader(this.directory, this.school, this.scope, this.lease, this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final _TransportRouteDraftScope scope;
  final AccessLease lease;
  final CancelToken request;

  void current() {
    if (request.isCancelled || !school.canCreateTransportRouteDraft ||
        scope != directory._transportRouteDraftScope(school) ||
        directory._session.phase != SessionPhase.signedIn ||
        directory._session.protectedReadsSuspended ||
        !directory._session.isCurrentBearer(lease)) {
      throw _forbidden;
    }
    _comparisonId(school.id);
  }

  Future<void> live() async {
    current();
    try {
      if ((await directory._session.access()).token != lease.token) throw _signedOut;
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    current();
  }

  Future<void> membership() async {
    await live();
    final rows = await directory._readMemberships(
      cancel: request, retryUnauthorized: false,
      requireCompleteResponse: true, exactPrivateJson: true,
    );
    await live();
    final ids = rows.map((row) => _comparisonId(row.id)).toSet();
    final exact = rows.where((row) => row.id == school.id);
    if (ids.length != rows.length || exact.length != 1 ||
        exact.single.slug.value != school.slug.value ||
        exact.single.displayName != school.displayName ||
        !exact.single.canCreateTransportRouteDraft) {
      throw _forbidden;
    }
  }

  Future<String> prove()async{
    await membership();
    final decoder=_StaffCategoryWire(await wire('/api/v1/schools/${_comparisonId(school.id)}/transport/route-capabilities'));
    final cap=decoder._object(3,(key)=>switch(key){
      'canRead'||'canManage'=>decoder._boolean(),'timezone'=>decoder._string(),_=>throw _invalid,
    });
    decoder._end();
    if(cap['canRead']!=true||cap['canManage']!=true)throw _forbidden;
    final zone=_staffTimeZone(cap);
    await membership();
    await live();
    return zone;
  }
  Future<void> observe(String id,TransportRouteDraftCreationText text,String zone)async{
    if(await prove()!=zone)throw _invalid;
    final wireReader=_StaffCategoryWire(await wire('${directory._transportRouteDraftRoot(school)}/$id'));
    final detail=wireReader._object(2,(key)=>switch(key){
      'route'=>_transportDraftRouteWire(wireReader),
      'stops'=>_emptyStops(wireReader),_=>throw _invalid,
    });
    wireReader._end();
    if(!_matchesTransportDraftRoute(detail['route'] as Map<String,Object?>,id,text))throw _invalid;
    if(await prove()!=zone)throw _invalid;
  }
  bool _emptyStops(_StaffCategoryWire wire){wire._require(0x5b);wire._require(0x5d);return true;}

  Future<String> wire(String path, {
    Map<String, Object?>? body, void Function()? beforeSend,
  }) async {
    ResponseBody? remaining;
    try {
      await live();
      if (body != null) {
        if (beforeSend == null) throw _invalid;
        beforeSend();
      }
      final response = await directory._dio.request<ResponseBody>(
        path, data: body, cancelToken: request, options: Options(
          method: body == null ? 'GET' : 'POST',
          responseType: ResponseType.stream,
          followRedirects: false,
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
      await live();
      final received = remaining, envelope = _libraryTitleEnvelope(response.headers);
      if (received == null) throw _invalid;
      remaining = null;
      final raw = await readBoundedUtf8Body(
        received.stream, maxBytes: 2048, ensureCurrent: current,
        abort: request.cancel,
        cancellation: request.whenCancel,
      );
      if (envelope.identity && envelope.length != null &&
          utf8.encode(raw).length != envelope.length) {
        throw _invalid;
      }
      await live();
      return raw;
    } on DioException catch (error) {
      await live();
      throw switch (error.response?.statusCode) {
        401 => _signedOut,
        403 || 404 => _forbidden,
        503 => _unavailable,
        _ => _invalid,
      };
    } on FormatException {
      throw _invalid;
    } finally {
      final body = remaining;
      if (body != null) {
        if (!request.isCancelled) request.cancel();
        unawaited(_detachClassNoticeCreationBody(body));
      }
    }
  }
}
