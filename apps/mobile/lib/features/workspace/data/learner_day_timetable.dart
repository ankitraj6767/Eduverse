part of 'school_directory.dart';

extension LearnerDayTimetableDirectory on SchoolDirectory {
  /// The learner-only workspace entry rechecks the exact own student link on
  /// tap, without loading the timetable before a separate date selection.
  Future<MyStudentAccess> proveLearnerDayTimetableAccess(
    SchoolMembership school, {
    required CancelToken cancel,
  }) => _reproveLearnerDay(school, _studentHomeworkScope(school), cancel);

  bool _learnerDayCurrent(
    SchoolMembership school,
    _StudentHomeworkScope scope,
    CancelToken cancel,
  ) =>
      !cancel.isCancelled &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      scope == _studentHomeworkScope(school);

  Future<MyStudentAccess> _reproveLearnerDay(
    SchoolMembership school,
    _StudentHomeworkScope scope,
    CancelToken cancel,
  ) async {
    if (!_learnerDayCurrent(school, scope, cancel)) throw _forbidden;
    final proof = await _readMyStudent(
      school,
      cancel: cancel,
      requireCompleteResponse: true,
    );
    if (proof == null ||
        !_learnerDayCurrent(school, scope, cancel) ||
        proof._scope != scope) {
      throw _forbidden;
    }
    return proof;
  }

  /// Runs only for one explicitly selected school/date. Missing or lost scope
  /// cannot become an empty timetable or a different-date fallback.
  Future<LearnerRecordedDay?> learnerRecordedRegularPeriods(
    SchoolMembership school,
    String on, {
    required CancelToken cancel,
  }) async {
    if (!_uuid.hasMatch(school.id) || !isCanonicalLearnerTimetableDay(on)) {
      throw _invalid;
    }
    final scope = _studentHomeworkScope(school);
    bool current() => _learnerDayCurrent(school, scope, cancel);

    await _reproveLearnerDay(school, scope, cancel);
    final result = await _read<LearnerRecordedDay?>(
      '/api/v1/schools/${school.id}/my-timetable/day',
      query: {'on': on},
      cancel: cancel,
      onNotFound: () => null,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireJsonMediaType: true,
      rawJsonByteLimit: maxLearnerDayTimetableWireBytes,
      parse: (body) {
        if (body is! String) throw _invalid;
        return parseLearnerRecordedDay(body, schoolId: school.id, on: on);
      },
    );
    if (!current()) throw _forbidden;
    if (result == null) return null;
    await _reproveLearnerDay(school, scope, cancel);
    if (!current()) throw _forbidden;
    return result;
  }
}
