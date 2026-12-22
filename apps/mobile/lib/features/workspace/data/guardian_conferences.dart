part of 'school_directory.dart';

typedef _ConferenceScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);

class GuardianConferenceAccess {
  const GuardianConferenceAccess._(this._scope);
  final _ConferenceScope _scope;
}

class ConferenceChild {
  const ConferenceChild._(
    this._scope,
    this._student,
    this._previous,
    this.displayName,
  );
  final _ConferenceScope _scope;
  final String _student;
  final LinkedChildCursor? _previous;
  final String displayName;
}

class ConferenceChildCursor {
  const ConferenceChildCursor._(this._scope, this._next);
  final _ConferenceScope _scope;
  final LinkedChildCursor _next;
}

class ConferenceChildPage {
  const ConferenceChildPage._(this.children, this.next);
  final List<ConferenceChild> children;
  final ConferenceChildCursor? next;
}

enum ConferenceLane {
  slots('slots'),
  reservations('reservations');

  const ConferenceLane(this._segment);
  final String _segment;
}

class ConferenceCursor {
  const ConferenceCursor._(this._scope, this._child, this._lane, this._last);
  final _ConferenceScope _scope;
  final String _child;
  final ConferenceLane _lane;
  final String _last;
}

final _conferenceLabelControls = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\p{Cf}]',
  unicode: true,
);

class ConferenceSchedule {
  const ConferenceSchedule._(
    this.label,
    this.facilitator,
    this.serviceOn,
    this.localStart,
    this.localEnd,
    this.timezone,
    this.utcOffsetLabel,
    this._starts,
    this._ends,
  );

  final String label;
  final String facilitator;
  final DateTime serviceOn;
  final String localStart;
  final String localEnd;
  final String timezone;
  final String utcOffsetLabel;
  final DateTime _starts;
  final DateTime _ends;

  static ConferenceSchedule _parse(Map<String, Object?> row) {
    final label = _field(row, 'label', 120);
    final facilitator = _field(row, 'facilitatorLabel', 120);
    final zone = _field(row, 'timezone', 64);
    final from = _field(row, 'localStart', 5);
    final to = _field(row, 'localEnd', 5);
    final start = _directoryInstant(row, 'startsAt');
    final end = _directoryInstant(row, 'endsAt');
    final day = _date(row, 'serviceOn');
    final startOffset = conferenceUtcOffsetMinutes(day, from, start);
    final endOffset = conferenceUtcOffsetMinutes(day, to, end);
    final duration = end.difference(start);
    if (_conferenceLabelControls.hasMatch(label) ||
        _conferenceLabelControls.hasMatch(facilitator) ||
        _transportZoneLabel.stringMatch(zone) != zone ||
        startOffset == null ||
        endOffset == null ||
        duration < const Duration(minutes: 10) ||
        duration > const Duration(minutes: 60)) {
      throw _invalid;
    }
    return ConferenceSchedule._(
      label,
      facilitator,
      day,
      from,
      to,
      zone,
      conferenceUtcOffsetLabel(startOffset, endOffset),
      start,
      end,
    );
  }

  bool _sameAs(ConferenceSchedule other) =>
      label == other.label &&
      facilitator == other.facilitator &&
      serviceOn == other.serviceOn &&
      localStart == other.localStart &&
      localEnd == other.localEnd &&
      timezone == other.timezone &&
      _starts.isAtSameMomentAs(other._starts) &&
      _ends.isAtSameMomentAs(other._ends);
}

class ConferenceChoice {
  const ConferenceChoice._(
    this._scope,
    this._child,
    this._lane,
    this._before,
    this._id,
    this.schedule,
    this.canCancel,
  );

  final _ConferenceScope _scope;
  final String _child;
  final ConferenceLane _lane;
  final ConferenceCursor? _before;
  final String _id;
  final ConferenceSchedule schedule;
  final bool canCancel;

  /// Return navigation is opaque and still reauthorizes the original lane.
  ConferenceCursor? get previousPage => _before;
}

class ConferencePage {
  const ConferencePage._(this.verifiedChildName, this.choices, this.next);
  final String verifiedChildName;
  final List<ConferenceChoice> choices;
  final ConferenceCursor? next;
}

typedef GuardianConferenceReservationStatus = ({
  String verifiedChildName,
  ConferenceSchedule? schedule,
  bool canCancel,
});

enum ConferenceActionIssue { denied, signedOut, stale, notSent, unconfirmed }

class ConferenceActionFailure implements Exception {
  const ConferenceActionFailure(this.issue);
  final ConferenceActionIssue issue;
}

extension GuardianConferenceDirectory on SchoolDirectory {
  _ConferenceScope _conferenceScope(SchoolMembership school) => (
    _conferenceAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  String _conferenceRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/my-conferences';

  Future<GuardianConferenceAccess> conferenceAccess(
    SchoolMembership school, {
    CancelToken? cancel,
    bool exactPrivateResponse = false,
  }) async {
    final scope = _conferenceScope(school);
    final enabled = await _getObject(
      '${_conferenceRoot(school)}/capabilities',
      cancel: cancel,
      exactPrivateResponse: exactPrivateResponse,
      parse: (body) {
        final flag = body['enabled'];
        if (flag is! bool) throw _invalid;
        return flag;
      },
    );
    if (!enabled || scope != _conferenceScope(school)) throw _forbidden;
    return GuardianConferenceAccess._(scope);
  }

  Future<void> _recheckConferences(
    SchoolMembership school,
    _ConferenceScope scope,
    CancelToken? cancel,
  ) async {
    final feature = await conferenceAccess(school, cancel: cancel);
    if (feature._scope != scope || scope != _conferenceScope(school)) {
      throw _forbidden;
    }
  }

  Future<ConferenceChildPage> conferenceChildren(
    SchoolMembership school,
    GuardianConferenceAccess access, {
    ConferenceChildCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _conferenceScope(school);
    if (access._scope != scope || (after != null && after._scope != scope)) {
      throw _forbidden;
    }
    await _recheckConferences(school, scope, cancel);
    final links = await myChildren(school, after: after?._next, cancel: cancel);
    if (scope != _conferenceScope(school)) throw _forbidden;
    return ConferenceChildPage._(
      List.unmodifiable(
        links.children.map(
          (row) => ConferenceChild._(
            scope,
            row._studentId,
            after?._next,
            row.displayName,
          ),
        ),
      ),
      links.next == null ? null : ConferenceChildCursor._(scope, links.next!),
    );
  }

  Future<ConferencePage> guardianConferencePage(
    SchoolMembership school,
    GuardianConferenceAccess access,
    ConferenceChild child,
    ConferenceLane lane, {
    ConferenceCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _conferenceScope(school);
    if (access._scope != scope ||
        child._scope != scope ||
        (after != null &&
            (after._scope != scope ||
                after._child != child._student ||
                after._lane != lane))) {
      throw _forbidden;
    }
    await _recheckConferences(school, scope, cancel);
    final links = await myChildren(
      school,
      after: child._previous,
      cancel: cancel,
    );
    final exact = links.children
        .where((row) => row._studentId == child._student)
        .firstOrNull;
    if (scope != _conferenceScope(school) ||
        links.familyAccess?._scope != _familyScope(school) ||
        exact == null) {
      throw _forbidden;
    }
    final path =
        '${_conferenceRoot(school)}/children/${child._student}/${lane._segment}';
    final rows = await _get(
      path,
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      cancel: cancel,
      parse: (row) {
        final cancelable = row['canCancel'];
        if (lane == ConferenceLane.reservations &&
            (row['active'] != true || cancelable is! bool)) {
          throw _invalid;
        }
        return ConferenceChoice._(
          scope,
          child._student,
          lane,
          after,
          _id(row),
          ConferenceSchedule._parse(row),
          lane == ConferenceLane.reservations && cancelable == true,
        );
      },
    );
    if (scope != _conferenceScope(school)) throw _forbidden;
    if (rows.length > SchoolDirectory.pageSize) throw _invalid;
    var last = after?._last;
    for (final row in rows) {
      if (last != null && row._id.compareTo(last) <= 0) throw _invalid;
      last = row._id;
    }
    return ConferencePage._(
      exact.displayName,
      List.unmodifiable(rows),
      rows.length == SchoolDirectory.pageSize
          ? ConferenceCursor._(scope, child._student, lane, rows.last._id)
          : null,
    );
  }

  Future<GuardianConferenceReservationStatus> checkGuardianConferenceReservation(
    SchoolMembership school,
    GuardianConferenceAccess access,
    ConferenceChild child,
    ConferenceChoice selected, {
    required CancelToken cancel,
  }) async {
    final scope = _conferenceScope(school);
    if (access._scope != scope ||
        child._scope != scope ||
        selected._scope != scope ||
        selected._child != child._student ||
        selected._lane != ConferenceLane.reservations) {
      throw _forbidden;
    }

    void current() {
      if (cancel.isCancelled || scope != _conferenceScope(school)) {
        throw _forbidden;
      }
    }

    Future<LinkedChild> prove() async {
      current();
      final fresh = await conferenceAccess(
        school,
        cancel: cancel,
        exactPrivateResponse: true,
      );
      if (fresh._scope != scope) throw _forbidden;
      final links = await _readLinkedChildren(
        school,
        after: child._previous,
        cancel: cancel,
        requireCompleteResponse: true,
      );
      current();
      final linked = links.children
          .where((row) => row._studentId == child._student)
          .firstOrNull;
      if (links.familyAccess?._scope != _familyScope(school) ||
          linked == null) {
        throw _forbidden;
      }
      return linked;
    }

    await prove();
    final after = _guardianConferencePredecessor(selected._id);
    final detail = await _read<({ConferenceSchedule schedule, bool canCancel})?>(
      '${_conferenceRoot(school)}/children/${child._student}/reservations',
      query: {'limit': 1, 'after': ?after},
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireJsonMediaType: true,
      parse: (body) {
        if (body is! List || body.length > 1) throw _invalid;
        if (body.isEmpty) return null;
        final row = body.single;
        if (row is! Map<String, Object?>) throw _invalid;
        // A later UUID can occupy the bounded slot after a removal. Never
        // display it or interpret a missing match as cancellation.
        if (_id(row) != selected._id) return null;
        final canCancel = row['canCancel'];
        if (row['active'] != true || canCancel is! bool) throw _invalid;
        return (schedule: ConferenceSchedule._parse(row), canCancel: canCancel);
      },
    );
    final linked = await prove();
    return (
      verifiedChildName: linked.displayName,
      schedule: detail?.schedule,
      canCancel: detail?.canCancel ?? false,
    );
  }

  Future<void> applyGuardianConferenceAction(
    SchoolMembership school,
    GuardianConferenceAccess access,
    ConferenceChild child,
    ConferenceChoice reviewed, {
    required CancelToken cancel,
  }) async {
    final scope = _conferenceScope(school);
    final booking = reviewed._lane == ConferenceLane.slots;
    const denied = ConferenceActionFailure(ConferenceActionIssue.denied);
    const signedOut = ConferenceActionFailure(ConferenceActionIssue.signedOut);
    const stale = ConferenceActionFailure(ConferenceActionIssue.stale);
    const notSent = ConferenceActionFailure(ConferenceActionIssue.notSent);
    const unconfirmed = ConferenceActionFailure(
      ConferenceActionIssue.unconfirmed,
    );
    if (access._scope != scope ||
        child._scope != scope ||
        reviewed._scope != scope ||
        child._student != reviewed._child ||
        (!booking && !reviewed.canCancel)) {
      throw denied;
    }

    if (guardianConferenceMoveBlocksAction(school, child, reviewed)) throw notSent;

    final ConferencePage page;
    final AccessLease lease;
    try {
      page = await guardianConferencePage(
        school,
        access,
        child,
        reviewed._lane,
        after: reviewed._before,
        cancel: cancel,
      );
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw signedOut;
    } on DirectoryFailure catch (error) {
      throw switch (error.kind) {
        DirectoryFailureKind.signInRequired => signedOut,
        DirectoryFailureKind.forbidden => denied,
        _ => notSent,
      };
    } catch (_) {
      throw notSent;
    }
    bool current() =>
        !cancel.isCancelled &&
        _session.isCurrent(lease) &&
        scope == _conferenceScope(school);
    if (!current()) throw signedOut;

    final next = page.choices
        .where((row) => row._id == reviewed._id)
        .firstOrNull;
    if (next == null ||
        !next.schedule._sameAs(reviewed.schedule) ||
        (!booking && !next.canCancel)) {
      throw stale;
    }
    if (guardianConferenceMoveBlocksAction(school, child, reviewed)) throw notSent;
    final path = '${_conferenceRoot(school)}/children/${child._student}';
    try {
      final response = await _dio.request<Object?>(
        booking
            ? '$path/slots/${reviewed._id}/reservation'
            : '$path/reservations/${reviewed._id}/cancel',
        cancelToken: cancel,
        options: Options(
          method: booking ? 'POST' : 'PUT',
          followRedirects: false,
          validateStatus: (status) =>
              status == 200 || (booking && status == 201),
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      if (!current()) throw signedOut;
      final row = response.data;
      if (row is! Map<String, Object?> ||
          row['active'] != booking ||
          row['canCancel'] is! bool ||
          (!booking && row['canCancel'] != false) ||
          (!booking && _id(row) != reviewed._id) ||
          !ConferenceSchedule._parse(row)._sameAs(reviewed.schedule)) {
        throw unconfirmed;
      }
      _id(row);
    } on DioException catch (error) {
      if (!current()) throw signedOut;
      throw switch (error.response?.statusCode) {
        401 => signedOut,
        403 => denied,
        400 || 404 || 409 => stale,
        _ => unconfirmed,
      };
    } on ConferenceActionFailure {
      rethrow;
    } catch (_) {
      if (!current()) throw signedOut;
      throw unconfirmed;
    }
  }
}

String? _guardianConferencePredecessor(String id) {
  // PostgreSQL compares UUIDs by unsigned bytes. A nil ID sorts first.
  final value = BigInt.parse(id.replaceAll('-', ''), radix: 16);
  if (value == BigInt.zero) return null;
  final hex = (value - BigInt.one).toRadixString(16).padLeft(32, '0');
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
      '${hex.substring(20)}';
}

typedef _ConferenceMoveSlot = ({String id, ConferenceSchedule schedule});
typedef _ConferenceMoveReceipt = ({
  String original, String destination, _ConferenceMoveSlot source,
  _ConferenceMoveSlot target, bool cancelled,
});
typedef _ConferenceMoveSnapshot = ({
  String original, _ConferenceMoveSlot source, _ConferenceMoveSlot target,
  String fingerprint, _ConferenceMoveReceipt? receipt,
});

enum ReviewedConferenceMoveOutcome { notSent, uncertain, recorded, observed }

final class ReviewedConferenceMove {
  ReviewedConferenceMove._(this._access,this._child,this._source,this._target,
      this._snapshot,this._sourceEpoch,this._targetEpoch,this.canConfirm);
  final GuardianConferenceAccess _access;
  final ConferenceChild _child;
  final ConferenceChoice _source, _target;
  _ConferenceMoveSnapshot? _snapshot;
  final Object? _sourceEpoch, _targetEpoch;
  final bool canConfirm;
  Object? _attempt;
  bool _used=false;
  ConferenceSchedule? get sourceSchedule=>_snapshot?.source.schedule;
  ConferenceSchedule? get targetSchedule=>_snapshot?.target.schedule;
  bool get recorded=>_snapshot?.receipt!=null;
  bool? get destinationCancelled=>_snapshot?.receipt?.cancelled;
  void forget(){_snapshot=null;}
}

final class ReviewedConferenceMoveResult {
  const ReviewedConferenceMoveResult._(this.outcome,[this.destinationCancelled]);
  final ReviewedConferenceMoveOutcome outcome;
  final bool? destinationCancelled;
}

final class _ConferenceMoveFence {
  _ConferenceMoveFence(this.generation):salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final int generation;
  final (int,int) salt;
  final epochs=<int,Object>{};
  final pending=<int,Object>{};
  int key(ConferenceChild child,ConferenceChoice choice)=>Object.hash(salt,
      child._scope.$2,child._student,choice._lane,choice._id);
  Object? epoch(int key){
    final previous=epochs[key];
    if(previous!=null)return previous;
    if(epochs.length>=2048)return null;
    return epochs[key]=Object();
  }
  Object? claim(int source,int target,Object? sourceEpoch,Object? targetEpoch){
    if(source==target||sourceEpoch==null||targetEpoch==null||
        !identical(epochs[source],sourceEpoch)||!identical(epochs[target],targetEpoch)||
        pending.containsKey(source)||pending.containsKey(target)){
      return null;
    }
    final attempt=Object();
    pending[source]=attempt;pending[target]=attempt;
    epochs[source]=Object();epochs[target]=Object();
    return attempt;
  }
  void finish(int source,int target,Object? attempt){
    if(attempt!=null&&identical(pending[source],attempt)&&identical(pending[target],attempt)){
      pending.remove(source);pending.remove(target);
    }
  }
}
final _conferenceMoveFences=Expando<_ConferenceMoveFence>();
final _conferenceMoveNull=Object();
final _conferenceMoveFingerprint=RegExp(r'^[0-9a-f]{64}$');
bool _conferenceMoveId(String id)=>id.length==36&&_uuid.stringMatch(id)==id&&
    id!='00000000-0000-0000-0000-000000000000';
bool _sameConferenceMoveSlot(_ConferenceMoveSlot a,_ConferenceMoveSlot b)=>
    a.id==b.id&&a.schedule._sameAs(b.schedule);
bool _sameConferenceMoveBasis(_ConferenceMoveSnapshot a,_ConferenceMoveSnapshot b)=>
    a.original==b.original&&a.fingerprint==b.fingerprint&&
    _sameConferenceMoveSlot(a.source,b.source)&&_sameConferenceMoveSlot(a.target,b.target);
bool _sameConferenceMoveReceipt(_ConferenceMoveReceipt a,_ConferenceMoveReceipt b)=>
    a.original==b.original&&a.destination==b.destination&&a.cancelled==b.cancelled&&
    _sameConferenceMoveSlot(a.source,b.source)&&_sameConferenceMoveSlot(a.target,b.target);

extension _ConferenceMoveWire on _StaffCategoryWire {
  _ConferenceMoveSlot _conferenceMoveSlot(){
    final row=_object(9,(key)=>switch(key){
      'id'||'label'||'facilitatorLabel'||'startsAt'||'endsAt'||'timezone'||
      'serviceOn'||'localStart'||'localEnd'=>_string(), _=>throw _invalid,
    });
    final id=_id(row);
    if(!_conferenceMoveId(id))throw _invalid;
    return(id:id,schedule:ConferenceSchedule._parse(row));
  }
  _ConferenceMoveReceipt _conferenceMoveReceipt(){
    final row=_object(5,(key)=>switch(key){
      'originalBookingId'||'destinationBookingId'=>_string(),
      'source'||'target'=>_conferenceMoveSlot(),
      'destinationCancelled'=>_boolean(),_=>throw _invalid,
    });
    final original=_id(row,'originalBookingId'),destination=_id(row,'destinationBookingId');
    final source=row['source'] as _ConferenceMoveSlot,target=row['target'] as _ConferenceMoveSlot;
    if(!_conferenceMoveId(original)||!_conferenceMoveId(destination)||original==destination||
        source.id==target.id){
      throw _invalid;
    }
    return(original:original,destination:destination,source:source,target:target,
        cancelled:row['destinationCancelled']! as bool);
  }
  Object _nullableConferenceMoveReceipt(){
    _space();
    if(_wire.startsWith('null',_at)){_at+=4;return _conferenceMoveNull;}
    return _conferenceMoveReceipt();
  }
  _ConferenceMoveSnapshot _conferenceMoveReview(){
    final row=_object(5,(key)=>switch(key){
      'originalBookingId'||'fingerprint'=>_string(),
      'source'||'target'=>_conferenceMoveSlot(),
      'recordedReceipt'=>_nullableConferenceMoveReceipt(),_=>throw _invalid,
    });
    final original=_id(row,'originalBookingId'),fingerprint=_field(row,'fingerprint',64);
    final source=row['source'] as _ConferenceMoveSlot,target=row['target'] as _ConferenceMoveSlot;
    final receipt=row['recordedReceipt']==_conferenceMoveNull?null:row['recordedReceipt'] as _ConferenceMoveReceipt;
    if(!_conferenceMoveId(original)||source.id==target.id||
        fingerprint.length!=64||_conferenceMoveFingerprint.stringMatch(fingerprint)!=fingerprint||
        (receipt!=null&&(receipt.original!=original||!_sameConferenceMoveSlot(source,receipt.source)||
            !_sameConferenceMoveSlot(target,receipt.target)))){
      throw _invalid;
    }
    return(original:original,source:source,target:target,fingerprint:fingerprint,receipt:receipt);
  }
}

extension ReviewedGuardianConferenceMoveDirectory on SchoolDirectory {
  _ConferenceMoveFence _conferenceMoveFence(){
    var fence=_conferenceMoveFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_ConferenceMoveFence(_session.generation);_conferenceMoveFences[this]=fence;
    }
    return fence;
  }
  bool guardianConferenceMoveBlocksAction(SchoolMembership school,ConferenceChild child,ConferenceChoice choice){
    if(child._scope!=_conferenceScope(school)||choice._scope!=child._scope||choice._child!=child._student)return true;
    final fence=_conferenceMoveFence();
    return fence.pending.containsKey(fence.key(child,choice));
  }
  void _assertConferenceMove(SchoolMembership school,GuardianConferenceAccess access,ConferenceChild child,
      ConferenceChoice source,ConferenceChoice target,CancelToken cancel){
    final scope=_conferenceScope(school);
    if(cancel.isCancelled||_session.phase!=SessionPhase.signedIn||_session.protectedReadsSuspended||
        access._scope!=scope||child._scope!=scope||source._scope!=scope||target._scope!=scope||
        source._child!=child._student||target._child!=child._student||
        source._lane!=ConferenceLane.reservations||!source.canCancel||target._lane!=ConferenceLane.slots||
        ![school.id,child._student,source._id,target._id].every(_conferenceMoveId)){
      throw _forbidden;
    }
  }
  Future<void> _proveConferenceMove(SchoolMembership school,GuardianConferenceAccess access,ConferenceChild child,
      ConferenceChoice source,ConferenceChoice target,CancelToken cancel)async{
    _assertConferenceMove(school,access,child,source,target,cancel);
    final enabled=await _read<bool>('${_conferenceRoot(school)}/capabilities',
        cancel:cancel,retryUnauthorized:false,requireCompleteResponse:true,requirePrivateNoStore:true,
        requireExactUtf8JsonMediaType:true,rawJsonByteLimit:1024,parse:(raw){
          if(raw is! String)throw _invalid;
          final wire=_StaffCategoryWire(raw);
          final row=wire._object(1,(key)=>key=='enabled'?wire._boolean():throw _invalid);
          wire._end();return row['enabled']==true;
        });
    if(!enabled)throw _forbidden;
    final links=await _readLinkedChildren(school,after:child._previous,cancel:cancel,
        requireCompleteResponse:true,exactPrivateJson:true);
    _assertConferenceMove(school,access,child,source,target,cancel);
    if(links.familyAccess?._scope!=_familyScope(school)||
        links.children.where((row)=>row._studentId==child._student).length!=1){
      throw _forbidden;
    }
  }
  String _conferenceMovePath(SchoolMembership school,ConferenceChild child,ConferenceChoice source,
      ConferenceChoice target)=>'${_conferenceRoot(school)}/children/${child._student}/reservations/'
      '${source._id}/reschedule/${target._id}';
  Future<_ConferenceMoveSnapshot> _readConferenceMove(SchoolMembership school,GuardianConferenceAccess access,
      ConferenceChild child,ConferenceChoice source,ConferenceChoice target,CancelToken cancel)async{
    await _proveConferenceMove(school,access,child,source,target,cancel);
    final snapshot=await _read<_ConferenceMoveSnapshot>(_conferenceMovePath(school,child,source,target),
        cancel:cancel,retryUnauthorized:false,requireCompleteResponse:true,requirePrivateNoStore:true,
        requireExactUtf8JsonMediaType:true,rawJsonByteLimit:8192,parse:(raw){
          if(raw is! String)throw _invalid;
          final wire=_StaffCategoryWire(raw),value=wire._conferenceMoveReview();wire._end();return value;
        });
    if(snapshot.original!=source._id||snapshot.target.id!=target._id||
        !snapshot.source.schedule._sameAs(source.schedule)||!snapshot.target.schedule._sameAs(target.schedule)){
      throw _invalid;
    }
    await _proveConferenceMove(school,access,child,source,target,cancel);
    return snapshot;
  }
  Future<ReviewedConferenceMove> prepareGuardianConferenceMove(SchoolMembership school,GuardianConferenceAccess access,
      ConferenceChild child,ConferenceChoice source,ConferenceChoice target,{required CancelToken cancel})async{
    _assertConferenceMove(school,access,child,source,target,cancel);
    final fence=_conferenceMoveFence(),sourceKey=fence.key(child,source),targetKey=fence.key(child,target);
    final sourceEpoch=fence.epoch(sourceKey),targetEpoch=fence.epoch(targetKey);
    final snapshot=await _readConferenceMove(school,access,child,source,target,cancel);
    final canConfirm=snapshot.receipt==null&&sourceEpoch!=null&&targetEpoch!=null&&
        identical(fence.epoch(sourceKey),sourceEpoch)&&identical(fence.epoch(targetKey),targetEpoch)&&
        !fence.pending.containsKey(sourceKey)&&!fence.pending.containsKey(targetKey)&&sourceKey!=targetKey;
    return ReviewedConferenceMove._(access,child,source,target,snapshot,sourceEpoch,targetEpoch,canConfirm);
  }
  Future<ReviewedConferenceMoveResult> applyReviewedGuardianConferenceMove(SchoolMembership school,
      ReviewedConferenceMove review,{required CancelToken cancel})async{
    const notSent=ReviewedConferenceMoveResult._(ReviewedConferenceMoveOutcome.notSent);
    const uncertain=ReviewedConferenceMoveResult._(ReviewedConferenceMoveOutcome.uncertain);
    final snapshot=review._snapshot;
    if(snapshot==null||!review.canConfirm||review._used)return notSent;
    final access=review._access,child=review._child,source=review._source,target=review._target;
    var sent=false;
    try{
      _assertConferenceMove(school,access,child,source,target,cancel);
      final fence=_conferenceMoveFence(),sourceKey=fence.key(child,source),targetKey=fence.key(child,target);
      if(fence.pending.containsKey(sourceKey)||fence.pending.containsKey(targetKey))return notSent;
      final fresh=await _readConferenceMove(school,access,child,source,target,cancel);
      if(!_sameConferenceMoveBasis(snapshot,fresh))return notSent;
      if(fresh.receipt case final receipt?){
        return ReviewedConferenceMoveResult._(ReviewedConferenceMoveOutcome.observed,receipt.cancelled);
      }
      return await _withStaffFollowupTransport(cancel,(request)async{
        final lease=await _session.access();
        void current(){
          _assertConferenceMove(school,access,child,source,target,request);
          if(cancel.isCancelled||!_session.isCurrent(lease))throw _signedOut;
        }
        current();
        if(review._used)return notSent;
        final attempt=fence.claim(sourceKey,targetKey,review._sourceEpoch,review._targetEpoch);
        if(attempt==null)return notSent;
        review._used=true;review._attempt=attempt;sent=true;
        final reply=await _dio.post<ResponseBody>(_conferenceMovePath(school,child,source,target),
          data:{'expectedFingerprint':snapshot.fingerprint},cancelToken:request,
          options:Options(followRedirects:false,responseType:ResponseType.stream,
            receiveDataWhenStatusError:false,validateStatus:(code)=>code==200||code==201,
            contentType:Headers.jsonContentType,
            headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
        current();final body=reply.data;
        if((reply.statusCode!=200&&reply.statusCode!=201)||body==null||!_staffFollowupPrivateReceipt(reply.headers)){
          request.cancel();throw _invalid;
        }
        final raw=await readBoundedUtf8Body(body.stream,maxBytes:4096,
            ensureCurrent:current,abort:request.cancel);
        final length=reply.headers.value('content-length');
        if(length!=null&&reply.headers.value('content-encoding')==null&&int.tryParse(length)!=utf8.encode(raw).length){
          throw _invalid;
        }
        final wire=_StaffCategoryWire(raw),receipt=wire._conferenceMoveReceipt();wire._end();
        if(receipt.original!=source._id||!_sameConferenceMoveSlot(receipt.source,snapshot.source)||
            !_sameConferenceMoveSlot(receipt.target,snapshot.target)){
          throw _invalid;
        }
        final after=await _readConferenceMove(school,access,child,source,target,request);
        current();
        final recorded=after.receipt;
        if(!_sameConferenceMoveBasis(snapshot,after)||recorded==null||!_sameConferenceMoveReceipt(receipt,recorded)){
          throw _invalid;
        }
        fence.finish(sourceKey,targetKey,attempt);
        return ReviewedConferenceMoveResult._(ReviewedConferenceMoveOutcome.recorded,recorded.cancelled);
      });
    }catch(_){return sent?uncertain:notSent;}
  }
  Future<ReviewedConferenceMoveResult> checkReviewedGuardianConferenceMove(SchoolMembership school,
      ReviewedConferenceMove review,{required CancelToken cancel})async{
    const uncertain=ReviewedConferenceMoveResult._(ReviewedConferenceMoveOutcome.uncertain);
    final prior=review._snapshot,attempt=review._attempt;
    if(prior==null||attempt==null)return uncertain;
    final child=review._child,source=review._source,target=review._target;
    try{
      final after=await _readConferenceMove(school,review._access,child,source,target,cancel);
      final receipt=after.receipt;
      if(receipt==null||!_sameConferenceMoveBasis(prior,after))return uncertain;
      final fence=_conferenceMoveFence();
      fence.finish(fence.key(child,source),fence.key(child,target),attempt);
      return ReviewedConferenceMoveResult._(ReviewedConferenceMoveOutcome.observed,receipt.cancelled);
    }catch(_){return uncertain;}
  }
}
