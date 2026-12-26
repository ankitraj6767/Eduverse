part of 'school_directory.dart';

enum ReviewedAssetLabelOutcome { notSent, uncertain, recorded, observed }

bool _assetLabelAuthorityLost(Object error) =>
    error is DirectoryFailure&&(error.kind==DirectoryFailureKind.forbidden||
        error.kind==DirectoryFailureKind.signInRequired)||
    error is DioException&&const {401,403,404}.contains(error.response?.statusCode);

final _assetLabelForbidden = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\p{Cf}\p{Zl}\p{Zp}]',
  unicode: true,
);

/// Keep meaningful Unicode text and normalize ordinary surrounding spaces.
String? reviewAssetLabel(String raw) {
  if (raw.length > 120 || _assetLabelForbidden.hasMatch(raw)) {
    return null;
  }
  for (var i=0;i<raw.length;i++) {
    final unit=raw.codeUnitAt(i);
    if(unit>=0xd800&&unit<=0xdbff) {
      if(++i>=raw.length||raw.codeUnitAt(i)<0xdc00||raw.codeUnitAt(i)>0xdfff) {
        return null;
      }
    } else if(unit>=0xdc00&&unit<=0xdfff) {
      return null;
    }
  }
  final value = raw.replaceFirst(RegExp(r'^ +'), '').replaceFirst(RegExp(r' +$'), '');
  if (value.isEmpty || value.trim() != value) {
    return null;
  }
  return value;
}

class _AssetLabelAttempts {
  _AssetLabelAttempts(this.generation);
  final int generation;
  final salt = Object();
  final keys = <int>{};
  bool available(int key) => keys.length < 2048 && !keys.contains(key);
  bool claim(int key) => available(key) && keys.add(key);
}
final _assetLabelAttempts = Expando<_AssetLabelAttempts>();

final class ReviewedAssetLabelCorrection {
  ReviewedAssetLabelCorrection._(this._directory, this._school, this._before,
    this._lease, this._target, this._fence, this._claim);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  SchoolAssetRecord? _before;
  AccessLease? _lease;
  String? _target;
  final _AssetLabelAttempts _fence;
  final int _claim;
  CancelToken? _operation;
  void Function()? _unregister, _detachLifetime;
  bool _started = false, _sent = false, _receipt = false, _contradiction = false, _settled = false;

  bool get isCurrent {
    final lease = _lease;
    if (lease == null || !_directory._session.isCurrentBearer(lease)) {
      forget();
    }
    return _lease != null && _before != null && _target != null && _school != null;
  }

  String? get currentLabel => isCurrent ? _before!.label : null;
  String? get targetLabel => isCurrent ? _target : null;
  bool get canObserve => isCurrent && _sent && !_contradiction && !_settled;
  bool get mayHaveSent => _sent;

  void forget() {
    _lease = null;
    _school = null;
    _before = null;
    _target = null;
    _receipt = false;
    _operation?.cancel();
    _operation = null;
    _unregister?.call();
    _unregister = null;
    _detachLifetime?.call();
    _detachLifetime = null;
  }
}

extension ReviewedAssetLabelCorrectionDirectory on SchoolDirectory {
  bool canReviewAssetLabelCorrection(SchoolMembership school, SchoolAssetRecord selected) =>
    school.canReviewAssetOutOfService && _session.phase == SessionPhase.signedIn &&
    !_session.protectedReadsSuspended && selected._scope == _assetScope(school) &&
    selected.state != SchoolAssetState.retired && selected._revision < _assetMaxRevision;

  _AssetLabelAttempts _labelAttempts() {
    var fence = _assetLabelAttempts[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _AssetLabelAttempts(_session.generation);
      _assetLabelAttempts[this] = fence;
    }
    return fence;
  }

  bool _sameAssetLabelBasis(SchoolAssetRecord a, SchoolAssetRecord b) =>
      a._scope == b._scope && a._exact == b._exact && a.tag == b.tag &&
      a.registeredCategoryLabel == b.registeredCategoryLabel &&
      a.registeredOn == b.registeredOn && a.state == b.state;

  bool _sameAssetLabelRecord(SchoolAssetRecord a, SchoolAssetRecord b) =>
      _sameAssetLabelBasis(a,b) && a.label == b.label && a._revision == b._revision;

  bool _labelReviewCurrent(SchoolMembership school, ReviewedAssetLabelCorrection review) =>
      identical(review._directory,this) && review.isCurrent && identical(review._school,school) &&
      identical(review._fence,_labelAttempts()) && canReviewAssetLabelCorrection(school,review._before!);

  void _assetLabelCurrent(SchoolMembership school, SchoolAssetRecord selected, AccessLease lease,
      CancelToken operation) {
    if (operation.isCancelled || !_session.isCurrentBearer(lease) ||
        !canReviewAssetLabelCorrection(school,selected)) {
      throw _forbidden;
    }
  }

  Future<T> _assetLabelWire<T>(SchoolMembership school, SchoolAssetRecord selected,
      AccessLease lease, CancelToken operation, String path, T Function(_StaffCategoryWire) parse,
      {int maxBytes = 4096, Map<String,Object>? labelCommand}) async {
    void current() => _assetLabelCurrent(school,selected,lease,operation);
    current();
    ResponseBody? remaining;
    try {
      final options = Options(responseType: ResponseType.stream, followRedirects: false,
        receiveDataWhenStatusError: false, validateStatus: (status) => status == 200,
        contentType: labelCommand == null ? null : Headers.jsonContentType,
        headers: {'Authorization':'Bearer ${lease.token}', 'Accept':'application/json', 'Cache-Control':'no-store'});
      final reply = labelCommand == null
        ? await _dio.get<ResponseBody>(path,cancelToken:operation,options:options)
        : await _dio.put<ResponseBody>(path,data:labelCommand,cancelToken:operation,options:options);
      remaining = reply.data;
      current();
      final body = remaining, envelope = _classCreationEnvelope(reply.headers,maxBytes);
      if (reply.statusCode != 200 || body == null) {
        throw _invalid;
      }
      remaining = null;
      final raw = await readBoundedUtf8Body(body.stream,maxBytes:maxBytes,ensureCurrent:current,
        abort:operation.cancel,cancellation:operation.whenCancel);
      current();
      if (envelope.identity && envelope.length != null && utf8.encode(raw).length != envelope.length) {
        throw _invalid;
      }
      final wire = _StaffCategoryWire(raw);
      final result = parse(wire);
      wire._end();
      current();
      return result;
    } finally {
      if (remaining case final body?) {
        if (!operation.isCancelled) {
          operation.cancel();
        }
        unawaited(_detachQuizCreationBody(body));
      }
    }
  }

  Future<void> _proveAssetLabelEdit(SchoolMembership school,SchoolAssetRecord selected,
      AccessLease lease,CancelToken operation) async {
    Future<void> membership() async {
      await _assetLabelWire(school,selected,lease,operation,'/api/v1/me/schools',(wire) {
        final rows=<SchoolMembership>[];
        wire._require(0x5b);
        if (!wire._take(0x5d)) {
          do {
            if (rows.length >= 400) {
              throw _invalid;
            }
            final fields=wire._object(4,(key)=>switch(key){
              'id'||'slug'||'displayName'=>wire._string(),
              'permissions'=>(() {
                final values=<String>{};
                wire._require(0x5b);
                if (!wire._take(0x5d)) {
                  do {
                    if(values.length>=512||!values.add(wire._string())) {
                      throw _invalid;
                    }
                  } while(wire._take(0x2c));
                  wire._require(0x5d);
                }
                return values.toList();
              })(),
              _=>throw _invalid,
            });
            rows.add(SchoolMembership.fromJson(fields));
          } while(wire._take(0x2c));
          wire._require(0x5d);
        }
        final exact=rows.where((row)=>row.id==school.id);
        if(rows.map((row)=>_comparisonId(row.id)).toSet().length!=rows.length||
            exact.length!=1||exact.single.slug.value!=school.slug.value||
            exact.single.displayName!=school.displayName||!exact.single.canReviewAssetOutOfService) {
          throw _forbidden;
        }
        return true;
      },maxBytes:1024*1024);
    }
    await membership();
    await _assetLabelWire(school,selected,lease,operation,'${_assetsRoot(school)}/capabilities',(wire){
      final flags=wire._object(2,(key)=>switch(key){
        'canRead'||'canManage'=>wire._boolean(),_=>throw _invalid,
      });
      if(flags['canRead']!=true||flags['canManage']!=true) {
        throw _forbidden;
      }
      return true;
    },maxBytes:512);
    await membership();
  }

  Future<SchoolAssetRecord> _assetLabelPoint(SchoolMembership school,SchoolAssetRecord selected,
      AccessLease lease,CancelToken operation) async {
    await _proveAssetLabelEdit(school,selected,lease,operation);
    final point=await _assetLabelWire(school,selected,lease,operation,_exactAssetPath(school,selected._exact),(wire){
      final fields=wire._object(8,(key)=>switch(key){
        'id'||'categoryId'||'tag'||'label'||'categoryLabel'||'state'||'registeredOn'=>wire._string(),
        'revision'=>wire._revision(),_=>throw _invalid,
      });
      return SchoolAssetRecord._parse(selected._scope,_id(fields,'categoryId'),fields);
    });
    await _proveAssetLabelEdit(school,selected,lease,operation);
    return point;
  }

  Future<T> _assetLabelTimed<T>(CancelToken operation,Future<T> Function() body) =>
      Future.any<T>([
        body().timeout(const Duration(seconds:30),onTimeout:(){
          operation.cancel();
          throw _unavailable;
        }),
        operation.whenCancel.then<T>((_)=>throw _unavailable),
      ]);

  /// Verify the selected record and exact current bearer before revealing
  /// anything in the separate editor. The presentation owns the same lease
  /// until it closes, and the reviewed proposal independently reproves it.
  Future<void> verifyAssetLabelCorrectionAccess(SchoolMembership school,
      SchoolAssetRecord selected,AccessLease lease,{required CancelToken cancel}) async {
    if(cancel.isCancelled||!canReviewAssetLabelCorrection(school,selected)||
        !_session.isCurrentBearer(lease)) {
      throw _forbidden;
    }
    final operation=CancelToken();
    CancelToken? forward=operation;
    unawaited(cancel.whenCancel.then<void>((_)=>forward?.cancel()));
    void Function()? unregister;
    try {
      unregister=_session.registerAccessCleanup(lease,operation.cancel);
      final point=await _assetLabelTimed(operation,()=>_assetLabelPoint(school,selected,lease,operation));
      _assetLabelCurrent(school,selected,lease,operation);
      if(cancel.isCancelled||!_sameAssetLabelRecord(point,selected)) {
        throw _forbidden;
      }
    } finally {
      forward=null;
      unregister?.call();
    }
  }

  Future<ReviewedAssetLabelCorrection> reviewAssetLabelCorrection(SchoolMembership school,
      SchoolAssetRecord selected,AccessLease lease,String raw,{required CancelToken cancel}) async {
    final target=reviewAssetLabel(raw);
    if(target==null||target==selected.label||cancel.isCancelled||
        !_session.isCurrentBearer(lease)||!canReviewAssetLabelCorrection(school,selected)) {
      throw _forbidden;
    }
    final fence=_labelAttempts(),claim=Object.hash(fence.salt,school.id,selected._exact,selected._revision);
    if(!fence.available(claim)) {
      throw _forbidden;
    }
    final operation=CancelToken();
    CancelToken? forward=operation;
    unawaited(cancel.whenCancel.then<void>((_)=>forward?.cancel()));
    void Function()? unregister;
    try {
      unregister=_session.registerAccessCleanup(lease,operation.cancel);
      final point=await _assetLabelTimed(operation,()=>_assetLabelPoint(school,selected,lease,operation));
      _assetLabelCurrent(school,selected,lease,operation);
      if(cancel.isCancelled||!_sameAssetLabelRecord(point,selected)||!fence.available(claim)) {
        throw _forbidden;
      }
    } finally {
      forward=null;
      unregister?.call();
    }
    final review=ReviewedAssetLabelCorrection._(this,school,selected,lease,target,fence,claim);
    try {
      review._unregister=_session.registerAccessCleanup(lease,review.forget);
      ReviewedAssetLabelCorrection? lifetime=review;
      review._detachLifetime=()=>lifetime=null;
      unawaited(cancel.whenCancel.then<void>((_)=>lifetime?.forget()));
      if(cancel.isCancelled||!_labelReviewCurrent(school,review)) {
        throw _forbidden;
      }
      return review;
    } catch (_) {
      review.forget();
      rethrow;
    }
  }

  bool canConfirmAssetLabelCorrection(SchoolMembership school,ReviewedAssetLabelCorrection review) =>
      _labelReviewCurrent(school,review)&&!review._started&&review._fence.available(review._claim);

  Future<ReviewedAssetLabelOutcome> confirmAssetLabelCorrection(SchoolMembership school,
      ReviewedAssetLabelCorrection review,{required bool confirmed,required CancelToken cancel}) async {
    if(!confirmed||cancel.isCancelled||!canConfirmAssetLabelCorrection(school,review)) {
      return review._sent?ReviewedAssetLabelOutcome.uncertain:ReviewedAssetLabelOutcome.notSent;
    }
    review._started=true;
    final selected=review._before!,lease=review._lease!,target=review._target!;
    final operation=CancelToken();
    review._operation=operation;
    CancelToken? forward=operation;
    unawaited(cancel.whenCancel.then<void>((_)=>forward?.cancel()));
    try {
      final outcome=await _assetLabelTimed(operation,() async {
        final before=await _assetLabelPoint(school,selected,lease,operation);
        if(!_labelReviewCurrent(school,review)||cancel.isCancelled||operation.isCancelled||
            !_sameAssetLabelRecord(before,selected)||!review._fence.claim(review._claim)) {
          return ReviewedAssetLabelOutcome.notSent;
        }
        review._sent=true;
        await _assetLabelWire(school,selected,lease,operation,'${_exactAssetPath(school,selected._exact)}/label',(wire){
          // This callback is reached only for a complete authenticated
          // private 200 body. A contradictory receipt cannot be repaired by
          // a later different observation, even of the desired successor.
          try {
            final receipt=wire._object(2,(key)=>switch(key){
              'id'=>wire._string(),'revision'=>wire._revision(),_=>throw _invalid,
            });
            wire._end();
            if(_id(receipt)!=selected._exact.$2||receipt['revision']!=selected._revision+1) {
              throw _invalid;
            }
            return true;
          } catch (_) {
            review._contradiction=true;
            rethrow;
          }
        },maxBytes:512,labelCommand:{'label':target,'expectedRevision':selected._revision});
        if(!_labelReviewCurrent(school,review)||cancel.isCancelled||operation.isCancelled) {
          return ReviewedAssetLabelOutcome.uncertain;
        }
        review._receipt=true;
        return _observeAssetLabel(school,review,selected,lease,target,operation);
      });
      return !cancel.isCancelled&&_labelReviewCurrent(school,review)
        ?outcome:review._sent?ReviewedAssetLabelOutcome.uncertain:ReviewedAssetLabelOutcome.notSent;
    } catch (error) {
      if(_assetLabelAuthorityLost(error)) {
        review.forget();
      }
      return review._sent?ReviewedAssetLabelOutcome.uncertain:ReviewedAssetLabelOutcome.notSent;
    } finally {
      forward=null;
      if(identical(review._operation,operation)) {
        review._operation=null;
      }
    }
  }

  Future<ReviewedAssetLabelOutcome> _observeAssetLabel(SchoolMembership school,ReviewedAssetLabelCorrection review,
      SchoolAssetRecord selected,AccessLease lease,String target,CancelToken operation) async {
    final point=await _assetLabelPoint(school,selected,lease,operation);
    if(!_labelReviewCurrent(school,review)||operation.isCancelled) {
      return ReviewedAssetLabelOutcome.uncertain;
    }
    if(_sameAssetLabelBasis(point,selected)&&point.label==target&&point._revision==selected._revision+1) {
      review._settled=true;
      return review._receipt?ReviewedAssetLabelOutcome.recorded:ReviewedAssetLabelOutcome.observed;
    }
    // Authenticated receipt cannot agree with unchanged predecessor; any
    // changed identity/metadata/revision other than the exact successor is
    // sticky contradiction. Only an unknown unchanged read may be checked again.
    if(review._receipt||!_sameAssetLabelRecord(point,selected)) {
      review._contradiction=true;
    }
    return ReviewedAssetLabelOutcome.uncertain;
  }

  Future<ReviewedAssetLabelOutcome> checkAssetLabelCorrection(SchoolMembership school,
      ReviewedAssetLabelCorrection review,{required CancelToken cancel}) async {
    if(cancel.isCancelled||!_labelReviewCurrent(school,review)||!review.canObserve||review._operation!=null) {
      return ReviewedAssetLabelOutcome.uncertain;
    }
    final selected=review._before!,lease=review._lease!,target=review._target!;
    final operation=CancelToken();
    review._operation=operation;
    CancelToken? forward=operation;
    unawaited(cancel.whenCancel.then<void>((_)=>forward?.cancel()));
    try {
      final outcome=await _assetLabelTimed(operation,()=>_observeAssetLabel(school,review,selected,lease,target,operation));
      return !cancel.isCancelled&&_labelReviewCurrent(school,review)
        ?outcome:ReviewedAssetLabelOutcome.uncertain;
    } catch (error) {
      if(_assetLabelAuthorityLost(error)) {
        review.forget();
      }
      return ReviewedAssetLabelOutcome.uncertain;
    } finally {
      forward=null;
      if(identical(review._operation,operation)) {
        review._operation=null;
      }
    }
  }
}
