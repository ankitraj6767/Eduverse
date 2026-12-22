part of 'school_directory.dart';

extension RecordedClassAttendanceGrant on SchoolMembership {
  bool get canReadRecordedClassAttendance =>
      canReadAcademics && permissions.contains('attendance.read');
}

typedef RecordedClassAttendanceDay = ({
  DateTime day, int recorded, int present, int absent, int lateCount, int excused,
});

({DateTime from, DateTime to})? recordedClassAttendanceRange(
    String fromText, String toText, DateTime startsOn, DateTime endsOn) {
  final from = _parseLeaveDay(fromText), to = _parseLeaveDay(toText);
  if (from == null || to == null || from.isBefore(startsOn) ||
      to.isAfter(endsOn) || to.isBefore(from) || to.difference(from).inDays > 30) {
    return null;
  }
  return (from: from, to: to);
}

extension RecordedClassAttendanceDirectory on SchoolDirectory {
  Future<List<RecordedClassAttendanceDay>> recordedClassAttendance(
      SchoolMembership school, AcademicYear year, AcademicClass course,
      String from, String to, {required CancelToken cancel}) async {
    void selected() {
      if (!school.canReadRecordedClassAttendance ||
          !_matchesClass(school, year, course) ||
          year._discoveryScope != _academicDiscoveryScope(school) ||
          !identical(course._selectedYear, year)) {
        throw _forbidden;
      }
    }
    selected();
    return _recordedAttendanceSummary(school, year.id, course.id,
      year.startsOn, year.endsOn, from, to, cancel, selected,
      (current) async {
        if (!current.canReadRecordedClassAttendance) throw _forbidden;
      });
  }

  Future<List<RecordedClassAttendanceDay>> recordedAssignedClassAttendance(
      SchoolMembership school, AssignedClass assigned, String from, String to,
      {required CancelToken cancel}) async {
    void selected() {
      _assignedPath(school, assigned);
      if (!assigned.attendanceAvailable) throw _forbidden;
    }
    selected();
    return _recordedAttendanceSummary(school, assigned.yearId, assigned.classId,
      assigned.startsOn, assigned.endsOn, from, to, cancel, selected,
      (_) async {
        final items = await _readAssignedClasses(school, cancel: cancel,
          exactReviewProof: true, retryUnauthorized: false);
        final current = items.where((r) => r.yearId == assigned.yearId &&
            r.classId == assigned.classId);
        if (current.length != 1 || !current.single.attendanceAvailable ||
            current.single.startsOn != assigned.startsOn ||
            current.single.endsOn != assigned.endsOn) {
          throw _forbidden;
        }
      });
  }

  Future<List<RecordedClassAttendanceDay>> _recordedAttendanceSummary(
      SchoolMembership school, String year, String cls, DateTime starts,
      DateTime ends, String from, String to, CancelToken cancel,
      void Function() selected,
      Future<void> Function(SchoolMembership) proveRoute) async {
    _comparisonId(school.id);
    _comparisonId(year);
    _comparisonId(cls);
    final range = recordedClassAttendanceRange(from, to, starts, ends);
    if (range == null) throw _invalidDate;
    final lease = await _session.access();
    Future<void> live() async {
      selected();
      if (cancel.isCancelled || !_session.isCurrent(lease) ||
          (await _session.access()).token != lease.token) {
        throw _signedOut;
      }
      selected();
      if (!_session.isCurrent(lease) || cancel.isCancelled) throw _signedOut;
    }
    Future<void> prove() async {
      await live();
      final memberships = await _readMemberships(cancel: cancel,
        retryUnauthorized: false, requireCompleteResponse: true,
        exactPrivateJson: true);
      await live();
      final matches = memberships.where((r) => r.id == school.id);
      if (memberships.map((r) => r.id).toSet().length != memberships.length ||
          matches.length != 1) {
        throw _forbidden;
      }
      await proveRoute(matches.single);
      await live();
    }
    await prove();
    final result = await _read<List<RecordedClassAttendanceDay>>(
      '/api/v1/schools/${school.id}/academic-years/$year/classes/$cls/attendance-summary',
      query: {'from': from, 'to': to}, cancel: cancel, retryUnauthorized: false,
      requireCompleteResponse: true, requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true, rawJsonByteLimit: 16384,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        final wire = _StaffCategoryWire(raw);
        final row = wire._object(6, (key) => switch (key) {
          'schoolId' || 'yearId' || 'classId' || 'from' || 'to' => wire._string(),
          'days' => wire._comparisonArray(31, () => wire._recordedSummaryDay()),
          _ => throw _invalid,
        });
        wire._end();
        if (row['schoolId'] != school.id || row['yearId'] != year ||
            row['classId'] != cls || row['from'] != from || row['to'] != to) {
          throw _invalid;
        }
        final days = row['days'] as List<RecordedClassAttendanceDay>;
        DateTime? previous;
        for (final day in days) {
          if (day.day.isBefore(range.from) || day.day.isAfter(range.to) ||
              (previous != null && !day.day.isAfter(previous))) {
            throw _invalid;
          }
          previous = day.day;
        }
        return List<RecordedClassAttendanceDay>.unmodifiable(days);
      });
    await live();
    await prove();
    return result;
  }
}

extension _RecordedAttendanceSummaryWire on _StaffCategoryWire {
  RecordedClassAttendanceDay _recordedSummaryDay() {
    final row = _object(6, (key) => switch (key) {
      'day' => _string(),
      'recordedCount' || 'presentCount' || 'absentCount' || 'lateCount' ||
          'excusedCount' => _revision(),
      _ => throw _invalid,
    });
    final day = _parseLeaveDay(row['day']);
    final recorded = row['recordedCount'] as int,
        present = row['presentCount'] as int, absent = row['absentCount'] as int,
        lateCount = row['lateCount'] as int, excused = row['excusedCount'] as int;
    final counts = [present, absent, lateCount, excused];
    if (day == null || recorded < 1 || counts.any((value) => value > recorded) ||
        counts.fold<BigInt>(BigInt.zero, (sum, value) => sum + BigInt.from(value)) !=
            BigInt.from(recorded)) {
      throw _invalid;
    }
    return (day: day, recorded: recorded, present: present, absent: absent,
      lateCount: lateCount, excused: excused);
  }
}
