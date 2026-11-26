part of 'school_directory.dart';

enum AttendanceStatus {
  present('Present'),
  absent('Absent'),
  late('Late'),
  excused('Excused');

  const AttendanceStatus(this.label);
  final String label;
}

class AttendanceEntry {
  const AttendanceEntry._(
    this.studentId,
    this.studentNumber,
    this.displayName,
    this.status,
    this._recordedRevision,
    this.correctionMark,
  );

  final String studentId;
  final String studentNumber;
  final String displayName;
  final AttendanceStatus? status;
  final int? _recordedRevision;
  final AttendanceCorrectionMark? correctionMark;

  static AttendanceEntry _parse(
    Map<String, Object?> json, {
    AttendanceCorrectionDay? corrections,
  }) {
    if (!json.containsKey('status') || !json.containsKey('revision')) {
      throw _invalid;
    }
    final status = switch (json['status']) {
      'PRESENT' => AttendanceStatus.present,
      'ABSENT' => AttendanceStatus.absent,
      'LATE' => AttendanceStatus.late,
      'EXCUSED' => AttendanceStatus.excused,
      null => null,
      _ => throw _invalid,
    };
    final revision = json['revision'];
    if (status == null ? revision != null : revision is! int || revision < 1) {
      throw _invalid;
    }
    final number = _field(json, 'studentNumber', 40);
    if (!_studentNumber.hasMatch(number)) throw _invalid;
    final student = _id(json, 'studentId');
    return AttendanceEntry._(
      student,
      number,
      _field(json, 'displayName', 160),
      status,
      revision as int?,
      corrections != null &&
              status != null &&
              revision is int &&
              revision <= _maxCorrectionMarkRevision
          ? AttendanceCorrectionMark._(corrections, student, status, revision)
          : null,
    );
  }
}

class AttendancePage {
  const AttendancePage(this.entries, this.next, [this.correctionDay]);
  final List<AttendanceEntry> entries;
  final String? next;
  final AttendanceCorrectionDay? correctionDay;
}

extension ClassAttendanceDirectory on SchoolDirectory {
  Future<AttendancePage> classAttendance(
    SchoolMembership school,
    AcademicYear year,
    AcademicClass course,
    DateTime date, {
    String? after,
    CancelToken? cancel,
  }) async {
    if (!school.canReadClassAttendance ||
        !_matchesClass(school, year, course)) {
      throw _forbidden;
    }
    return _readClassAttendance(
      this,
      '/api/v1/schools/${school.id}/academic-years/${year.id}/classes/${course.id}',
      year.startsOn,
      year.endsOn,
      date,
      after: after,
      cancel: cancel,
    );
  }
}

String _schoolDatePath(DateTime day) =>
    "${day.year.toString().padLeft(4, '0')}-"
    "${day.month.toString().padLeft(2, '0')}-"
    "${day.day.toString().padLeft(2, '0')}";

Future<AttendancePage> _readClassAttendance(
  SchoolDirectory directory,
  String path,
  DateTime startsOn,
  DateTime endsOn,
  DateTime date, {
  String? after,
  CancelToken? cancel,
  _CorrectionScope? correctionScope,
}) async {
  final day = DateTime.utc(date.year, date.month, date.day);
  if (day.isBefore(startsOn) || day.isAfter(endsOn)) {
    throw _invalidDate;
  }
  if (after != null && !_studentNumber.hasMatch(after)) throw _invalid;
  final datePath = _schoolDatePath(day);
  final correctionDay = correctionScope == null
      ? null
      : AttendanceCorrectionDay._(
          correctionScope,
          day,
          '$path/attendance/$datePath/corrections',
        );
  final entries = await directory._get(
    '$path/attendance/$datePath/roster',
    query: {'limit': SchoolDirectory.pageSize, 'after': ?after},
    cancel: cancel,
    badRequest: _invalidDate,
    parse: (json) => AttendanceEntry._parse(json, corrections: correctionDay),
  );
  if (entries.length > SchoolDirectory.pageSize ||
      entries.any((entry) => entry.studentNumber == after) ||
      entries.map((entry) => entry.studentId).toSet().length !=
          entries.length ||
      entries.map((entry) => entry.studentNumber).toSet().length !=
          entries.length) {
    throw _invalid;
  }
  return AttendancePage(
    entries,
    entries.length == SchoolDirectory.pageSize
        ? entries.last.studentNumber
        : null,
    correctionDay,
  );
}
