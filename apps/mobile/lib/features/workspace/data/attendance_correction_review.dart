part of 'school_directory.dart';

const _reviewCorrectionPageSize = 15;
final _reviewCorrectionNull = Object();

/// A civil school day bound to the already selected own assignment and epoch.
final class AttendanceCorrectionReviewDay {
  const AttendanceCorrectionReviewDay._(this._proof);
  final AttendanceCorrectionDay _proof;
  DateTime get date => _proof.date;
}

final class AttendanceCorrectionReviewRow {
  const AttendanceCorrectionReviewRow._(
    this._day,
    this._record,
    this.canReviewDecision,
  );
  final AttendanceCorrectionReviewDay _day;
  final AttendanceCorrection _record;

  /// The server's current row-level decision eligibility, not write authority.
  final bool canReviewDecision;

  String? get studentName => _record.studentName;
  AttendanceStatus get original => _record.original;
  AttendanceStatus get requested => _record.requested;
  AttendanceCorrectionState get state => _record.state;
  String get reason => _record.reason;
  String? get decisionReason => _record.decisionReason;

  bool sameCorrection(AttendanceCorrectionReviewRow other) =>
      _day._proof._scope == other._day._proof._scope &&
      _day.date == other._day.date &&
      _record._recordId == other._record._recordId;

  _AttendanceDecisionFenceKey get _decisionFence => (
    _day._proof._scope.$2,
    _day._proof._scope.$3,
    _day._proof._scope.$4,
    _day.date,
    _record._recordId,
  );

  ReviewedAttendanceCorrectionDecision? reviewDecision(
    AttendanceReviewDecision decision,
    String reason,
  ) {
    if (!canReviewDecision ||
        state != AttendanceCorrectionState.pending ||
        studentName == null ||
        !validAttendanceCorrectionReason(reason)) {
      return null;
    }
    return ReviewedAttendanceCorrectionDecision._(this, decision, reason.trim());
  }
}

/// School/year/class/date/opaque correction identity; no learner or reason.
typedef _AttendanceDecisionFenceKey = (
  String school,
  String year,
  String course,
  DateTime date,
  String id,
);

enum AttendanceReviewDecision { approve, reject }

enum AttendanceReviewDecisionIssue { denied, stale, notSent, unconfirmed }

final class ReviewedAttendanceCorrectionDecision {
  ReviewedAttendanceCorrectionDecision._(this._row, this.decision, this.reason);

  final AttendanceCorrectionReviewRow _row;
  final AttendanceReviewDecision decision;
  final String reason;
  bool _used = false;
}

final class AttendanceCorrectionReviewCursor {
  const AttendanceCorrectionReviewCursor._(this._day, this._after);
  final AttendanceCorrectionReviewDay _day;
  final String _after;
}

final class AttendanceCorrectionReviewPage {
  const AttendanceCorrectionReviewPage._(this.rows, this.next);
  final List<AttendanceCorrectionReviewRow> rows;
  final AttendanceCorrectionReviewCursor? next;
}

extension AttendanceCorrectionReviewDirectory on SchoolDirectory {
  void _syncAttendanceDecisionFences() {
    final generation = _session.generation;
    if (_attendanceDecisionFenceGeneration != generation) {
      _attendanceDecisionFences.clear();
      _attendanceDecisionFenceGeneration = generation;
    }
  }

  /// An in-memory account-generation fence survives route disposal and
  /// foreground lock/unlock. It is never a receipt or write permission.
  bool hasAttemptedCorrectionDecision(AttendanceCorrectionReviewRow row) {
    _syncAttendanceDecisionFences();
    final scope = row._day._proof._scope;
    return scope.$1 == _attendanceCorrectionAuthority &&
        scope.$5 == _session.generation &&
        _attendanceDecisionFences.contains(row._decisionFence);
  }

  bool canReviewAssignedCorrections(
    SchoolMembership school,
    AssignedClass assigned,
  ) =>
      assigned.attendanceAvailable &&
      school.permissions.contains('attendance.corrections.decide');

  AttendanceCorrectionReviewDay? selectAssignedCorrectionReviewDay(
    SchoolMembership school,
    AssignedClass assigned,
    String input,
  ) {
    if (!canReviewAssignedCorrections(school, assigned)) return null;
    try {
      final prefix = _assignedPath(school, assigned);
      final day = _date({'day': input.trim()}, 'day');
      if (day.isBefore(assigned.startsOn) || day.isAfter(assigned.endsOn)) {
        return null;
      }
      return AttendanceCorrectionReviewDay._(
        AttendanceCorrectionDay._(
          _correctionScope(school, assigned),
          day,
          '$prefix/attendance/${_schoolDatePath(day)}/corrections',
        ),
      );
    } on DirectoryFailure {
      return null;
    }
  }

  void _requireCorrectionReviewScope(
    SchoolMembership school,
    AssignedClass assigned,
    AttendanceCorrectionReviewDay day,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled) throw _unavailable;
    if (_session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        !canReviewAssignedCorrections(school, assigned) ||
        day._proof._scope != _correctionScope(school, assigned) ||
        day._proof._path !=
            '${_assignedPath(school, assigned)}'
                '/attendance/${_schoolDatePath(day.date)}/corrections') {
      throw _forbidden;
    }
  }

  Future<void> _proveAssignedCorrectionReview(
    SchoolMembership school,
    AssignedClass assigned,
    AttendanceCorrectionReviewDay day,
    CancelToken cancel,
  ) async {
    _requireCorrectionReviewScope(school, assigned, day, cancel);
    final memberships = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    );
    _requireCorrectionReviewScope(school, assigned, day, cancel);
    if (!memberships.any(
      (row) =>
          row.id == school.id && canReviewAssignedCorrections(row, assigned),
    )) {
      throw _forbidden;
    }

    final assignments = await _readAssignedClasses(
      school,
      cancel: cancel,
      exactReviewProof: true,
    );
    _requireCorrectionReviewScope(school, assigned, day, cancel);
    final current = assignments
        .where(
          (row) =>
              row.yearId == assigned.yearId && row.classId == assigned.classId,
        )
        .firstOrNull;
    if (current == null ||
        !current.attendanceAvailable ||
        current.label != assigned.label ||
        current.section != assigned.section ||
        current.yearLabel != assigned.yearLabel) {
      throw _forbidden;
    }
    if (day.date.isBefore(current.startsOn) ||
        day.date.isAfter(current.endsOn)) {
      throw _invalidDate;
    }

    // This existing capability endpoint also validates the school's civil day.
    // A positive reviewer capability is checked, not row-level decision power.
    await _read<void>(
      '${day._proof._path}/capabilities',
      badRequest: _invalidDate,
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 4096,
      parse: (wire) {
        if (wire is! String) throw _invalid;
        final reader = _StaffCategoryWire(wire);
        final fields = reader._object(
          6,
          (name) => switch (name) {
            'classLabel' || 'section' || 'yearLabel' => reader._string(),
            'canRequest' ||
            'canDecide' ||
            'requiresApprovalForExisting' => reader._boolean(),
            _ => throw _invalid,
          },
        );
        reader._end();
        if (fields['canDecide'] != true ||
            fields['classLabel'] != current.label ||
            fields['section'] != current.section ||
            fields['yearLabel'] != current.yearLabel) {
          throw _forbidden;
        }
      },
    );
    _requireCorrectionReviewScope(school, assigned, day, cancel);
  }

  Future<AttendanceCorrectionReviewPage> assignedCorrectionReviewPage(
    SchoolMembership school,
    AssignedClass assigned,
    AttendanceCorrectionReviewDay day, {
    AttendanceCorrectionReviewCursor? after,
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    _requireCorrectionReviewScope(school, assigned, day, request);
    if (after != null && !identical(after._day, day)) throw _forbidden;
    await _proveAssignedCorrectionReview(school, assigned, day, request);
    final raw = await _read(
      day._proof._path,
      query: {'limit': _reviewCorrectionPageSize + 1, 'after': ?after?._after},
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 128 * 1024,
      badRequest: _invalidDate,
      parse: (wire) =>
          _parseCorrectionReviewPage(wire, day, after?._after),
    );
    _requireCorrectionReviewScope(school, assigned, day, request);
    await _proveAssignedCorrectionReview(school, assigned, day, request);
    _requireCorrectionReviewScope(school, assigned, day, request);
    final visible = raw.take(_reviewCorrectionPageSize).toList(growable: false);
    return AttendanceCorrectionReviewPage._(
      List.unmodifiable(visible),
      raw.length > _reviewCorrectionPageSize
          ? AttendanceCorrectionReviewCursor._(
              day,
              visible.last._record._recordId,
            )
          : null,
    );
  });

  /// Explicit exact row read. The UUID predecessor is only a paging cursor;
  /// the next returned row must be the previously selected correction.
  Future<AttendanceCorrectionReviewRow> exactAssignedCorrectionReview(
    SchoolMembership school,
    AssignedClass assigned,
    AttendanceCorrectionReviewDay day,
    AttendanceCorrectionReviewRow selected, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    _requireCorrectionReviewScope(school, assigned, day, request);
    if (!identical(selected._day, day)) throw _forbidden;
    await _proveAssignedCorrectionReview(school, assigned, day, request);
    final prior = selected._record;
    final after = _reviewCorrectionPredecessor(prior._recordId);
    final rows = await _read(
      day._proof._path,
      query: {'limit': 1, 'after': ?after},
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 16 * 1024,
      badRequest: _invalidDate,
      parse: (wire) => _parseCorrectionReviewPage(wire, day, after),
    );
    _requireCorrectionReviewScope(school, assigned, day, request);
    if (rows.length != 1) throw _invalid;
    final current = rows.single;
    final record = current._record;
    if (record._recordId != prior._recordId ||
        record.studentId != prior.studentId ||
        record.original != prior.original ||
        record.requested != prior.requested ||
        record._originalRevision != prior._originalRevision ||
        record.reason != prior.reason ||
        (prior.state != AttendanceCorrectionState.pending &&
            (record.state != prior.state ||
                record.decisionReason != prior.decisionReason))) {
      throw _invalid;
    }
    await _proveAssignedCorrectionReview(school, assigned, day, request);
    _requireCorrectionReviewScope(school, assigned, day, request);
    return current;
  });

  Future<AttendanceCorrectionReviewRow> decideAssignedCorrection(
    SchoolMembership school,
    AssignedClass assigned,
    AttendanceCorrectionReviewDay day,
    ReviewedAttendanceCorrectionDecision review, {
    required CancelToken cancel,
  }) async {
    final selected = review._row;
    bool current() =>
        !cancel.isCancelled &&
        _session.phase == SessionPhase.signedIn &&
        !_session.protectedReadsSuspended &&
        canReviewAssignedCorrections(school, assigned) &&
        identical(selected._day, day) &&
        day._proof._scope == _correctionScope(school, assigned);
    if (!current()) throw AttendanceReviewDecisionIssue.denied;
    if (review._used || hasAttemptedCorrectionDecision(selected)) {
      throw AttendanceReviewDecisionIssue.unconfirmed;
    }
    // Synchronously claim the exact key before any awaited preflight. A
    // second review object, route, or foreground epoch cannot race a choice.
    review._used = true;
    _attendanceDecisionFences.add(selected._decisionFence);
    final AccessLease lease;
    try {
      final fresh = await exactAssignedCorrectionReview(
        school,
        assigned,
        day,
        selected,
        cancel: cancel,
      );
      if (fresh.state != AttendanceCorrectionState.pending ||
          !fresh.canReviewDecision ||
          fresh.studentName != selected.studentName) {
        throw AttendanceReviewDecisionIssue.stale;
      }
      lease = await _session.access();
      if (!current() || !_session.isCurrent(lease)) {
        throw AttendanceReviewDecisionIssue.denied;
      }
    } on AttendanceReviewDecisionIssue {
      rethrow;
    } catch (error) {
      if (!current() ||
          error is NoWorkspaceSession ||
          error is DirectoryFailure &&
              (error.kind == DirectoryFailureKind.signInRequired ||
                  error.kind == DirectoryFailureKind.forbidden)) {
        throw AttendanceReviewDecisionIssue.denied;
      }
      throw AttendanceReviewDecisionIssue.notSent;
    }

    final targetState = review.decision == AttendanceReviewDecision.approve
        ? AttendanceCorrectionState.approved
        : AttendanceCorrectionState.rejected;
    bool matches(AttendanceCorrectionReviewRow row) =>
        row.sameCorrection(selected) &&
        row._record.studentId == selected._record.studentId &&
        row.original == selected.original &&
        row.requested == selected.requested &&
        row._record._originalRevision == selected._record._originalRevision &&
        row.reason == selected.reason &&
        row.state == targetState &&
        row.decisionReason == review.reason &&
        !row.canReviewDecision;

    try {
      final receipt = await _withStaffFollowupTransport(cancel, (
        request,
      ) async {
        void ensureCurrent() {
          if (!current() ||
              !_session.isCurrent(lease) ||
              request.isCancelled) {
            throw _signedOut;
          }
        }
        ensureCurrent();
        final response = await _dio.put<ResponseBody>(
          '${day._proof._path}/${selected._record._recordId}/decision',
          data: {
            'expectedRevision': 0,
            'decision': review.decision.name.toUpperCase(),
            'reason': review.reason,
          },
          cancelToken: request,
          options: Options(
            followRedirects: false,
            responseType: ResponseType.stream,
            receiveDataWhenStatusError: false,
            validateStatus: (code) => code == 200,
            contentType: Headers.jsonContentType,
            headers: {
              'Authorization': 'Bearer ${lease.token}',
              'Accept': 'application/json',
              'Cache-Control': 'no-store',
            },
          ),
        );
        ensureCurrent();
        final body = response.data;
        if (body == null || !_staffFollowupPrivateReceipt(response.headers)) {
          throw _invalid;
        }
        final wire = await readBoundedUtf8Body(
          body.stream,
          maxBytes: 16 * 1024,
          ensureCurrent: ensureCurrent,
          abort: () => request.cancel(),
        );
        final length = response.headers.value('content-length');
        if (length != null &&
            response.headers.value('content-encoding') == null &&
            (int.tryParse(length) != utf8.encode(wire).length)) {
          throw _invalid;
        }
        final rows = _parseCorrectionReviewPage('[$wire]', day, null);
        if (rows.length != 1 || !matches(rows.single)) throw _invalid;
        return rows.single;
      });
      // This read re-proves exact membership, assignment and date both before
      // and after retrieving the immutable terminal row.
      final exact = await exactAssignedCorrectionReview(
        school,
        assigned,
        day,
        receipt,
        cancel: cancel,
      );
      if (!current() || !_session.isCurrent(lease) || !matches(exact)) {
        throw _invalid;
      }
      return exact;
    } catch (_) {
      // Once the send might have happened, never retry or claim a result from
      // response status alone. A separate, explicit GET is the recovery path.
      throw AttendanceReviewDecisionIssue.unconfirmed;
    }
  }
}

String? _reviewCorrectionPredecessor(String id) {
  if (!_uuid.hasMatch(id)) throw _invalid;
  final number = BigInt.parse(id.replaceAll('-', ''), radix: 16);
  if (number == BigInt.zero) return null;
  final hex = (number - BigInt.one).toRadixString(16).padLeft(32, '0');
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
      '${hex.substring(20)}';
}

Object _correctionReviewNullableString(_StaffCategoryWire reader) {
  reader._space();
  if (!reader._wire.startsWith('null', reader._at)) return reader._string();
  reader._at += 4;
  return _reviewCorrectionNull;
}

List<AttendanceCorrectionReviewRow> _parseCorrectionReviewPage(
  Object? raw,
  AttendanceCorrectionReviewDay day,
  String? after,
) {
  if (raw is! String) throw _invalid;
  final reader = _StaffCategoryWire(raw);
  reader._require(0x5b);
  final rows = <AttendanceCorrectionReviewRow>[];
  var previous = after;
  if (!reader._take(0x5d)) {
    do {
      if (rows.length > _reviewCorrectionPageSize) throw _invalid;
      final fields = reader._object(
        11,
        (name) => switch (name) {
          'id' ||
          'studentId' ||
          'originalStatus' ||
          'requestedStatus' ||
          'state' ||
          'reason' => reader._string(),
          'studentName' ||
          'decisionReason' => _correctionReviewNullableString(reader),
          'revision' || 'originalRevision' => reader._revision(),
          'canDecide' => reader._boolean(),
          _ => throw _invalid,
        },
      );
      for (final key in ['studentName', 'decisionReason']) {
        if (identical(fields[key], _reviewCorrectionNull)) fields[key] = null;
      }
      final row = AttendanceCorrection._parse(fields);
      if ((row.state != AttendanceCorrectionState.pending &&
              fields['canDecide'] != false) ||
          (previous != null && row._recordId.compareTo(previous) <= 0)) {
        throw _invalid;
      }
      previous = row._recordId;
      rows.add(
        AttendanceCorrectionReviewRow._(
          day,
          row,
          fields['canDecide'] == true,
        ),
      );
    } while (reader._take(0x2c));
    reader._require(0x5d);
  }
  reader._end();
  return rows;
}

/// Separate school-wide read-only observation. The day carries the exact
/// discovered year and class and never represents an assigned teacher.
final class ManagedCorrectionObservationDay {
  const ManagedCorrectionObservationDay._(this._year, this._course, this._day);
  final AcademicYear _year;
  final AcademicClass _course;
  final AttendanceCorrectionReviewDay _day;
  DateTime get date => _day.date;
}

extension ManagedCorrectionObservationGrant on SchoolMembership {
  bool get canObserveManagedCorrections =>
      canReadClassAttendance &&
      permissions.contains('attendance.manage') &&
      permissions.contains('attendance.corrections.decide');
}

extension ManagedCorrectionObservationDirectory on SchoolDirectory {
  _CorrectionScope _managedCorrectionScope(
    SchoolMembership school, AcademicYear year, AcademicClass course,
  ) => (
    _academicDiscoveryAuthority, school.id, year.id, course.id,
    _session.generation, _session.protectedReadEpoch,
  );

  void _requireManagedCorrectionSelection(
    SchoolMembership school, AcademicYear year, AcademicClass course,
  ) {
    if (_session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        !school.canObserveManagedCorrections ||
        !_matchesClass(school, year, course) ||
        year._discoveryScope != _academicDiscoveryScope(school) ||
        !identical(course._selectedYear, year)) {
      throw _forbidden;
    }
  }

  ManagedCorrectionObservationDay? selectManagedCorrectionObservationDay(
    SchoolMembership school, AcademicYear year, AcademicClass course,
    String input,
  ) {
    try {
      _requireManagedCorrectionSelection(school, year, course);
      final date = _date({'day': input.trim()}, 'day');
      if (date.isBefore(year.startsOn) || date.isAfter(year.endsOn)) return null;
      return ManagedCorrectionObservationDay._(
        year, course, AttendanceCorrectionReviewDay._(AttendanceCorrectionDay._(
          _managedCorrectionScope(school, year, course), date,
          '/api/v1/schools/${school.id}/academic-years/${year.id}/classes/${course.id}'
          '/attendance/${_schoolDatePath(date)}/corrections',
        )),
      );
    } on DirectoryFailure {
      return null;
    }
  }

  Future<T> _managedCorrectionObservation<T>(
    SchoolMembership school, ManagedCorrectionObservationDay access,
    CancelToken lifetime, Future<T> Function(CancelToken) read,
  ) => _withStaffFollowupTransport(lifetime, (request) async {
    final year = access._year, course = access._course;
    final lease = await _session.access();
    void current() {
      _requireManagedCorrectionSelection(school, year, course);
      if (lifetime.isCancelled || request.isCancelled ||
          !_session.isCurrentBearer(lease) ||
          access._day._proof._scope != _managedCorrectionScope(school, year, course)) {
        throw _signedOut;
      }
    }

    Future<void> prove() async {
      current();
      final memberships = await _readMemberships(
        cancel: request, retryUnauthorized: false,
        requireCompleteResponse: true, exactPrivateJson: true,
      );
      current();
      final exact = memberships.where((row) => row.id == school.id);
      if (memberships.map((row) => row.id).toSet().length != memberships.length ||
          exact.length != 1 || !exact.single.canObserveManagedCorrections ||
          exact.single.slug.value != school.slug.value ||
          exact.single.displayName != school.displayName) {
        throw _forbidden;
      }
      // Current native capability also verifies school, academic year,
      // exact class and civil date; compare the selected catalogue labels.
      await _read<void>(
        '${access._day._proof._path}/capabilities',
        cancel: request, retryUnauthorized: false,
        requireCompleteResponse: true, requirePrivateNoStore: true,
        requireExactUtf8JsonMediaType: true, rawJsonByteLimit: 4096,
        badRequest: _invalidDate,
        parse: (wire) {
          if (wire is! String) throw _invalid;
          final reader = _StaffCategoryWire(wire);
          final fields = reader._object(6, (name) => switch (name) {
            'classLabel' || 'section' || 'yearLabel' => reader._string(),
            'canRequest' || 'canDecide' || 'requiresApprovalForExisting' =>
                reader._boolean(),
            _ => throw _invalid,
          });
          reader._end();
          if (fields['canDecide'] != true || fields['classLabel'] != course.label ||
              fields['section'] != course.section || fields['yearLabel'] != year.label) {
            throw _forbidden;
          }
        },
      );
      current();
    }

    // Reject stale selection before any protected correction read.
    current();
    await prove();
    final result = await read(request);
    current();
    await prove();
    current();
    return result;
  });

  Future<AttendanceCorrectionReviewPage> managedCorrectionObservationPage(
    SchoolMembership school, ManagedCorrectionObservationDay access, {
    AttendanceCorrectionReviewCursor? after, required CancelToken cancel,
  }) => _managedCorrectionObservation(school, access, cancel, (request) async {
    final day = access._day;
    if (after != null && !identical(after._day, day)) throw _forbidden;
    final raw = await _read<List<AttendanceCorrectionReviewRow>>(
      day._proof._path,
      query: {'limit': _reviewCorrectionPageSize + 1, 'after': ?after?._after},
      cancel: request, retryUnauthorized: false, requireCompleteResponse: true,
      requirePrivateNoStore: true, requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 128 * 1024, badRequest: _invalidDate,
      parse: (wire) => _parseCorrectionReviewPage(wire, day, after?._after),
    );
    final visible = raw.take(_reviewCorrectionPageSize)
        .map((row) => AttendanceCorrectionReviewRow._(day, row._record, false))
        .toList(growable: false);
    return AttendanceCorrectionReviewPage._(
      List.unmodifiable(visible),
      raw.length > _reviewCorrectionPageSize
          ? AttendanceCorrectionReviewCursor._(day, visible.last._record._recordId)
          : null,
    );
  });

  Future<AttendanceCorrectionReviewRow> exactManagedCorrectionObservation(
    SchoolMembership school, ManagedCorrectionObservationDay access,
    AttendanceCorrectionReviewRow selected, {required CancelToken cancel}
  ) => _managedCorrectionObservation(school, access, cancel, (request) async {
    final day = access._day;
    if (!identical(selected._day, day) || selected.canReviewDecision) throw _forbidden;
    final prior = selected._record;
    final after = _reviewCorrectionPredecessor(prior._recordId);
    final rows = await _read<List<AttendanceCorrectionReviewRow>>(
      day._proof._path, query: {'limit': 1, 'after': ?after},
      cancel: request, retryUnauthorized: false, requireCompleteResponse: true,
      requirePrivateNoStore: true, requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 16 * 1024, badRequest: _invalidDate,
      parse: (wire) => _parseCorrectionReviewPage(wire, day, after),
    );
    if (rows.length != 1) throw _invalid;
    final record = rows.single._record;
    if (record._recordId != prior._recordId || record.studentId != prior.studentId ||
        record.original != prior.original || record.requested != prior.requested ||
        record._originalRevision != prior._originalRevision || record.reason != prior.reason ||
        (prior.state != AttendanceCorrectionState.pending &&
          (record.state != prior.state || record.decisionReason != prior.decisionReason))) {
      throw _invalid;
    }
    return AttendanceCorrectionReviewRow._(day, record, false);
  });
}
