part of 'school_directory.dart';

extension ReviewedRolloverApplyGrant on SchoolMembership {
  bool get canApplyReviewedLearnerRollover => canPreviewAcademicRollover &&
      permissions.contains('academic_rollover.apply');
}

final class ReviewedLearnerRolloverApply {
  ReviewedLearnerRolloverApply._(
    this._scope, this._placement, this._selection, this._snapshot,
  );
  final _RolloverScope _scope;
  final StudentPlacement _placement;
  final RolloverSelection _selection;
  _RolloverApplySnapshot? _snapshot;
  bool _used = false;

  String? get learnerName => _snapshot == null ? null : _placement._student.displayName;
  String? get learnerNumber => _snapshot == null ? null : _placement._student.studentNumber;
  DateTime? get schoolDay => _snapshot?.day;
  String? get timezone => _snapshot?.zone;
  bool get targetAlreadyRecorded => _snapshot?.existingTarget == true;
  void forget() { _snapshot = null; }
}

typedef _RolloverApplySnapshot = ({
  String fingerprint, DateTime day, String zone, bool existingTarget,
});
final class _RolloverApplyFence {
  _RolloverApplyFence(this.generation)
    : _salt = (Random.secure().nextInt(1 << 30), Random.secure().nextInt(1 << 30));
  final int generation;
  final (int, int) _salt;
  final attempted = <int>{};
  // In-memory, session-salted opaque fence only. A hash collision fails
  // closed for another operation; no learner identifier is retained.
  int key(String school, String student, String sourceYear) =>
      Object.hash(_salt, school, student, sourceYear);
}
final _rolloverApplyFences = Expando<_RolloverApplyFence>();

enum ReviewedLearnerRolloverOutcome { notSent, uncertain, recorded }

final _reviewedRolloverUuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);
bool _validRolloverApplyId(String id) =>
    id.length == 36 && _reviewedRolloverUuid.stringMatch(id) == id &&
    id != '00000000-0000-0000-0000-000000000000';

extension ReviewedLearnerRolloverApplyDirectory on SchoolDirectory {
  _RolloverApplyFence _applyFence() {
    var fence = _rolloverApplyFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _RolloverApplyFence(_session.generation);
      _rolloverApplyFences[this] = fence;
    }
    return fence;
  }

  int _rolloverApplyKey(SchoolMembership school, StudentPlacement placement) =>
      _applyFence().key(school.id, placement._student._studentId, placement._yearId);

  void _requireRolloverApply(
    SchoolMembership school, StudentPlacement placement,
    RolloverSelection selection, _RolloverScope scope, CancelToken cancel,
  ) {
    _requireLearnerRollover(school, placement, scope, cancel);
    if (!school.canApplyReviewedLearnerRollover ||
        !_sameRolloverSource(placement, selection.source) ||
        selection.source.year._scope != scope ||
        selection.target.year._scope != scope ||
        !selection.target.year.startsOn.isAfter(selection.source.year.endsOn) ||
        ![school.id, placement._student._studentId, placement._yearId,
          placement._classId, selection.target.year._year.id, selection.target._course.id]
          .every(_validRolloverApplyId)) {
      throw _forbidden;
    }
  }

  Future<void> _proveRolloverApplyGrant(
    SchoolMembership school, StudentPlacement placement,
    RolloverSelection selection, _RolloverScope scope, CancelToken request,
  ) async {
    _requireRolloverApply(school, placement, selection, scope, request);
    final members = await _readMemberships(
      cancel:request, retryUnauthorized:false,
      requireCompleteResponse:true, exactPrivateJson:true,
    );
    _requireRolloverApply(school, placement, selection, scope, request);
    final exact = members.where((row) => row.id == school.id);
    if (exact.length != 1 || !exact.single.canApplyReviewedLearnerRollover) {
      throw _forbidden;
    }
  }

  String _exactRolloverApplyPath(
    SchoolMembership school, StudentPlacement placement, RolloverSelection selection,
  ) => '/api/v1/schools/${school.id}/academic-years/${selection.source.year._year.id}'
      '/classes/${selection.source._course.id}/rollover-review'
      '/students/${placement._student._studentId}';

  Future<_RolloverApplySnapshot> _readRolloverApplySnapshot(
    SchoolMembership school, StudentPlacement placement, RolloverSelection selection,
    _RolloverScope scope, CancelToken request,
  ) async {
    await _proveRolloverApplyGrant(school, placement, selection, scope, request);
    await _proveExactReadyRolloverSelection(school, placement, selection, scope, request);
    final snapshot = await _read<_RolloverApplySnapshot>(
      _exactRolloverApplyPath(school, placement, selection),
      query:{'targetYearId':selection.target.year._year.id,
        'targetClassId':selection.target._course.id},
      cancel:request,retryUnauthorized:false,requireCompleteResponse:true,
      requirePrivateNoStore:true,requireExactUtf8JsonMediaType:true,rawJsonByteLimit:2048,
      parse:(raw) {
        if (raw is! String) throw _invalid;
        final wire = _StaffCategoryWire(raw);
        final row = wire._object(5, (key) => switch (key) {
          'fingerprint' || 'schoolDay' || 'schoolTimezone' || 'reason' => wire._string(),
          'applyAvailable' => wire._boolean(),
          _ => throw _invalid,
        });
        wire._end();
        final fingerprint = _field(row,'fingerprint',64);
        if (row['applyAvailable'] != true ||
            _rolloverSnapshot.stringMatch(fingerprint) != fingerprint) {
          throw _forbidden;
        }
        final existing = switch (row['reason']) {
          'READY_NEW_PLACEMENT' => false,
          'READY_EXISTING_TARGET_PLACEMENT' => true,
          _ => throw _invalid,
        };
        return (fingerprint:fingerprint, day:_date(row,'schoolDay'),
            zone:_staffTimeZone({'timezone':row['schoolTimezone']}), existingTarget:existing);
      },
    );
    await _proveExactReadyRolloverSelection(school, placement, selection, scope, request);
    await _proveRolloverApplyGrant(school, placement, selection, scope, request);
    return snapshot;
  }

  Future<ReviewedLearnerRolloverApply> prepareReviewedLearnerRolloverApply(
    SchoolMembership school, StudentPlacement placement, RolloverSelection selection,
    {required CancelToken cancel}
  ) => _withStaffFollowupTransport(cancel, (request) async {
    final scope = _rolloverScope(school);
    _requireRolloverApply(school, placement, selection, scope, request);
    final key = _rolloverApplyKey(school, placement);
    if (_applyFence().attempted.contains(key)) throw _forbidden;
    final snapshot = await _readRolloverApplySnapshot(school, placement, selection, scope, request);
    _requireRolloverApply(school, placement, selection, scope, request);
    if (_applyFence().attempted.contains(key)) throw _forbidden;
    return ReviewedLearnerRolloverApply._(scope,placement,selection,snapshot);
  });

  Future<void> _verifyRolloverApplyHistory(
    SchoolMembership school, StudentPlacement placement, RolloverSelection selection,
    _RolloverScope scope, CancelToken request,
  ) async {
    await _proveRolloverApplyGrant(school, placement, selection, scope, request);
    // Existing exact known-learner placement history, not cohort preview.
    final rows = await _read<List<Map<String,Object?>>>(
      '/api/v1/schools/${school.id}/students/${placement._student._studentId}/placements',
      cancel:request,retryUnauthorized:false,requireCompleteResponse:true,
      requirePrivateNoStore:true,requireExactUtf8JsonMediaType:true,rawJsonByteLimit:256*1024,
      parse:(raw) => _privateRolloverCatalogueRows(raw,100,
        const {'yearId','yearLabel','startsOn','endsOn','classId','classLabel','section'}),
    );
    final ids = <String>{};
    for (final row in rows) {
      final year = _id(row,'yearId'), clazz = _id(row,'classId');
      if (!_validRolloverApplyId(year) || !_validRolloverApplyId(clazz) ||
          !ids.add(year) || _date(row,'endsOn').isBefore(_date(row,'startsOn'))) {
        throw _invalid;
      }
      _rolloverLabel(row['yearLabel'],100);
      _rolloverLabel(row['classLabel'],100);
      _rolloverLabel(row['section'],80,optional:true);
    }
    for (final exact in [selection.source,selection.target]) {
      final matches = rows.where((row) => row['yearId'] == exact.year._year.id);
      if (matches.length != 1) throw _invalid;
      final row = matches.single;
      if (row['classId'] != exact._course.id ||
          row['yearLabel'] != exact.year.label || row['classLabel'] != exact.label ||
          row['section'] != exact.section || _date(row,'startsOn') != exact.year.startsOn ||
          _date(row,'endsOn') != exact.year.endsOn) {
        throw _invalid;
      }
    }
    await _proveRolloverApplyGrant(school, placement, selection, scope, request);
  }

  Future<ReviewedLearnerRolloverOutcome> applyReviewedLearnerRollover(
    SchoolMembership school, ReviewedLearnerRolloverApply review,
    {required CancelToken cancel}
  ) async {
    final snapshot = review._snapshot;
    if (snapshot == null || review._used) return ReviewedLearnerRolloverOutcome.notSent;
    review._used = true;
    review.forget();
    final scope = review._scope, placement = review._placement, selection = review._selection;
    var sent = false;
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        _requireRolloverApply(school,placement,selection,scope,request);
        final key = _rolloverApplyKey(school,placement);
        if (_applyFence().attempted.contains(key)) return ReviewedLearnerRolloverOutcome.notSent;
        final fresh = await _readRolloverApplySnapshot(school,placement,selection,scope,request);
        if (fresh != snapshot) return ReviewedLearnerRolloverOutcome.notSent;
        final lease = await _session.access();
        void current() {
          _requireRolloverApply(school,placement,selection,scope,request);
          if (cancel.isCancelled || !_session.isCurrent(lease)) throw _signedOut;
        }
        current();
        if (!_applyFence().attempted.add(key)) return ReviewedLearnerRolloverOutcome.notSent;
        sent = true;
        final reply = await _dio.post<ResponseBody>(
          '${_exactRolloverApplyPath(school,placement,selection)}/apply',
          data:{'targetYearId':selection.target.year._year.id,
            'targetClassId':selection.target._course.id,'fingerprint':snapshot.fingerprint,
            'confirmed':true},
          cancelToken:request,
          options:Options(
            followRedirects:false,responseType:ResponseType.stream,
            receiveDataWhenStatusError:false,validateStatus:(code)=>code==201,
            contentType:Headers.jsonContentType,
            headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json',
              'Cache-Control':'no-store'},
          ),
        );
        current();
        final body=reply.data;
        if(reply.statusCode!=201 || body==null || !_staffFollowupPrivateReceipt(reply.headers)){
          request.cancel();
          throw _invalid;
        }
        final raw=await readBoundedUtf8Body(
          body.stream,maxBytes:4096,ensureCurrent:current,abort:request.cancel,
        );
        final length=reply.headers.value('content-length');
        if(length!=null && reply.headers.value('content-encoding')==null &&
            int.tryParse(length)!=utf8.encode(raw).length) {
          throw _invalid;
        }
        final wire = _StaffCategoryWire(raw);
        final row = wire._object(7,(key)=>switch(key){
          'schoolId' || 'studentId' || 'sourceYearId' || 'sourceClassId' ||
          'targetYearId' || 'targetClassId' || 'promotedAt' => wire._string(),
          _ => throw _invalid,
        });
        wire._end();
        if(row['schoolId']!=school.id || row['studentId']!=placement._student._studentId ||
            row['sourceYearId']!=placement._yearId || row['sourceClassId']!=placement._classId ||
            row['targetYearId']!=selection.target.year._year.id ||
            row['targetClassId']!=selection.target._course.id) {
          throw _invalid;
        }
        _directoryInstant(row,'promotedAt');
        await _verifyRolloverApplyHistory(school,placement,selection,scope,request);
        current();
        return ReviewedLearnerRolloverOutcome.recorded;
      });
    } catch (_) {
      // No automatic retry after any dispatched request, including errors.
      return sent ? ReviewedLearnerRolloverOutcome.uncertain : ReviewedLearnerRolloverOutcome.notSent;
    }
  }
}
