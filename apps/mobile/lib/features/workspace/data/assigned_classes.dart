part of 'school_directory.dart';

/// A scoped selection minted only from the authenticated member's assignment
/// list, not from URLs, free text, or membership-wide role claims.
class AssignedClass {
  const AssignedClass._(
    this._authority,
    this._schoolId,
    this._sessionGeneration,
    this._privacyEpoch, {
    required this.yearId,
    required this.yearLabel,
    required this.startsOn,
    required this.endsOn,
    required this.classId,
    required this.label,
    required this.section,
    required this.attendanceAvailable,
    required this.canMarkAttendance,
  });

  final Object _authority;
  final String _schoolId;
  final int _sessionGeneration;
  final int _privacyEpoch;
  final String yearId;
  final String yearLabel;
  final DateTime startsOn;
  final DateTime endsOn;
  final String classId;
  final String label;
  final String section;
  final bool attendanceAvailable;
  final bool canMarkAttendance;

  static AssignedClass _parse(
    Object authority,
    String schoolId,
    int generation,
    int privacyEpoch,
    Map<String, Object?> json,
  ) {
    final starts = _date(json, 'startsOn');
    final ends = _date(json, 'endsOn');
    final attendance = json['attendanceAvailable'];
    final marking = json['canMarkAttendance'];
    if (ends.isBefore(starts) ||
        attendance is! bool ||
        marking is! bool ||
        (marking && !attendance)) {
      throw _invalid;
    }
    return AssignedClass._(
      authority,
      schoolId,
      generation,
      privacyEpoch,
      yearId: _id(json, 'yearId'),
      yearLabel: _field(json, 'yearLabel', 100),
      startsOn: starts,
      endsOn: ends,
      classId: _id(json, 'classId'),
      label: _field(json, 'label', 100),
      section: _field(json, 'section', 80),
      attendanceAvailable: attendance,
      canMarkAttendance: marking,
    );
  }
}

extension AssignedClassDirectory on SchoolDirectory {
  Future<List<AssignedClass>> myClasses(
    SchoolMembership school, {
    CancelToken? cancel,
  }) => _readAssignedClasses(school, cancel: cancel);

  Future<List<AssignedClass>> _readAssignedClasses(
    SchoolMembership school, {
    CancelToken? cancel,
    bool requireCompleteResponse = false,
    bool exactReviewProof = false,
    bool retryUnauthorized = true,
  }) async {
    final generation = _session.generation;
    final epoch = _session.protectedReadEpoch;
    final records = await _get(
      '/api/v1/schools/${school.id}/my-classes',
      cancel: cancel,
      requireCompleteResponse: requireCompleteResponse || exactReviewProof,
      exactPrivateJson: exactReviewProof,
      retryUnauthorized: retryUnauthorized && !exactReviewProof,
      parse: (item) => AssignedClass._parse(
        _assignmentAuthority,
        school.id,
        generation,
        epoch,
        item,
      ),
    );
    if (records.length > 400) throw _invalid;
    final scope = <(String, String)>{};
    final years = <String, (String, DateTime, DateTime)>{};
    for (final record in records) {
      if (!scope.add((record.yearId, record.classId))) throw _invalid;
      final year = (record.yearLabel, record.startsOn, record.endsOn);
      if (years.putIfAbsent(record.yearId, () => year) != year) throw _invalid;
    }
    return records;
  }

  String _assignedPath(SchoolMembership school, AssignedClass assigned) {
    if (!identical(assigned._authority, _assignmentAuthority) ||
        assigned._schoolId != school.id ||
        assigned._sessionGeneration != _session.generation ||
        assigned._privacyEpoch != _session.protectedReadEpoch) {
      throw _forbidden;
    }
    return '/api/v1/schools/${school.id}/academic-years/${assigned.yearId}/classes/${assigned.classId}';
  }

  Future<StudentPage> assignedClassRoster(
    SchoolMembership school,
    AssignedClass assigned, {
    String? after,
    CancelToken? cancel,
  }) async {
    final path = _assignedPath(school, assigned);
    return _studentPage('$path/students', after: after, cancel: cancel);
  }

  /// The My Classes read must not fall back to a broader school-wide roster
  /// grant when the member no longer has this exact class assignment.
  Future<AttendancePage> currentAssignedClassAttendance(
    SchoolMembership school,
    AssignedClass assigned,
    DateTime date, {
    String? after,
    CancelToken? cancel,
  }) async {
    _assignedPath(school, assigned);
    if (!assigned.attendanceAvailable) throw _forbidden;
    final day = DateTime.utc(date.year, date.month, date.day);
    if (day.isBefore(assigned.startsOn) || day.isAfter(assigned.endsOn)) {
      throw _invalidDate;
    }
    if (after != null && !_studentNumber.hasMatch(after)) throw _invalid;

    final assignments = await _readAssignedClasses(
      school,
      cancel: cancel,
      requireCompleteResponse: true,
    );
    _assignedPath(school, assigned);
    final current = assignments
        .where(
          (row) =>
              row.yearId == assigned.yearId && row.classId == assigned.classId,
        )
        .firstOrNull;
    if (current == null || !current.attendanceAvailable) throw _forbidden;
    final page = await assignedClassAttendance(
      school,
      current,
      day,
      after: after,
      cancel: cancel,
    );
    _assignedPath(school, assigned);
    if (cancel?.isCancelled ?? false) throw _unavailable;
    return page;
  }

  /// Explicit read-only return after a confirmed save lost its protected
  /// scope. The old assignment is a locator, not current authority.
  Future<({AssignedClass assignment,AttendancePage page})> recoverInterruptedAssignedAttendance(
    SchoolMembership school,AssignedClass old,DateTime date,AccessLease lease,
    {required CancelToken cancel}
  )async{
    void current(){
      if(cancel.isCancelled||!_session.isCurrentBearer(lease)||
          !identical(old._authority,_assignmentAuthority)||old._schoolId!=school.id||
          old._sessionGeneration!=_session.generation||old._privacyEpoch==_session.protectedReadEpoch){
        throw _forbidden;
      }
    }
    current();
    final day=DateTime.utc(date.year,date.month,date.day);
    if(!old.attendanceAvailable||day.isBefore(old.startsOn)||day.isAfter(old.endsOn))throw _forbidden;
    final rows=await _readAssignedClasses(school,cancel:cancel,requireCompleteResponse:true,retryUnauthorized:false);
    current();
    final fresh=rows.where((row)=>row.yearId==old.yearId&&row.classId==old.classId).singleOrNull;
    if(fresh==null||!fresh.attendanceAvailable||fresh.startsOn!=old.startsOn||fresh.endsOn!=old.endsOn||
        fresh.label!=old.label||fresh.section!=old.section||fresh.yearLabel!=old.yearLabel){
      throw _forbidden;
    }
    final page=await assignedClassAttendance(school,fresh,day,cancel:cancel);
    current();_assignedPath(school,fresh);
    return (assignment:fresh,page:page);
  }

  Future<AttendancePage> assignedClassAttendance(
    SchoolMembership school,
    AssignedClass assigned,
    DateTime date, {
    String? after,
    CancelToken? cancel,
  }) async {
    if (!assigned.attendanceAvailable) throw _forbidden;
    final path = _assignedPath(school, assigned);
    return _readClassAttendance(
      this,
      path,
      assigned.startsOn,
      assigned.endsOn,
      date,
      after: after,
      cancel: cancel,
      correctionScope: canRequestAssignedCorrection(school, assigned)
          ? _correctionScope(school, assigned)
          : null,
    );
  }
}
