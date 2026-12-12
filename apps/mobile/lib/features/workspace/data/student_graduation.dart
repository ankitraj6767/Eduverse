part of 'school_directory.dart';

final _graduationControls = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\p{Cf}\p{Zl}\p{Zp}]',
  unicode: true,
);

String _graduationLabel(Object? value, int maximum, {bool optional = false}) {
  if (value is! String ||
      (!optional && value.trim().isEmpty) ||
      value.length > maximum ||
      _graduationControls.hasMatch(value)) {
    throw _invalid;
  }
  return value;
}

class StudentGraduationRecord {
  const StudentGraduationRecord._(
    this._recordId,
    this._year,
    this._course,
    this._selectedStudent,
    this.academicYearLabel,
    this.classLabel,
    this.section,
    this.draftedOn,
    this.releasedOn,
  );

  final String _recordId, _year, _course;
  final StudentPlacementLink? _selectedStudent;
  final String academicYearLabel;
  final String classLabel;
  final String section;
  final DateTime draftedOn;
  final DateTime? releasedOn;
  bool get released => releasedOn != null;

  static StudentGraduationRecord _parse(
    Map<String, Object?> row, {
    StudentPlacementLink? selectedStudent,
  }) {
    if (row.length != 10 || !row.containsKey('releasedOn')) throw _invalid;
    final id = _id(row);
    final year = _id(row, 'academicYearId');
    final course = _id(row, 'classId');
    final drafted = _date(row, 'draftedOn');
    final released = row['releasedOn'] == null
        ? null
        : _date(row, 'releasedOn');
    final revision = row['revision'];
    // The CURRENT endpoint must never return a cancelled record. No way to
    // guess or enumerate past IDs exists in this client.
    if (revision is! int ||
        row['state'] != (released == null ? 'DRAFT' : 'RELEASED') ||
        revision != (released == null ? 1 : 2) ||
        (released != null && released.isBefore(drafted))) {
      throw _invalid;
    }
    return StudentGraduationRecord._(
      id,
      year,
      course,
      selectedStudent,
      _graduationLabel(row['academicYearLabel'], 100),
      _graduationLabel(row['classLabel'], 100),
      _graduationLabel(row['section'], 80, optional: true),
      drafted,
      released,
    );
  }
}

extension KnownStudentGraduationDirectory on SchoolDirectory {
  Future<void> _proveStudentGraduation(
    SchoolMembership school,
    StudentPlacementLink student,
    CancelToken? cancel,
  ) async {
    if (!school.canReadKnownStudentGraduation ||
        student._scope != _placementScope(school)) {
      throw _forbidden;
    }
    final current = (await memberships(
      cancel: cancel,
    )).where((membership) => membership.id == school.id).firstOrNull;
    if (current == null ||
        !current.canReadKnownStudentGraduation ||
        student._scope != _placementScope(school)) {
      throw _forbidden;
    }
    await _read(
      '/api/v1/schools/${school.id}/graduation/capabilities',
      cancel: cancel,
      retryUnauthorized: false,
      parse: (data) {
        if (data is! Map<String, Object?> ||
            data.length != 4 ||
            data['canRead'] is! bool ||
            data['canDraft'] is! bool ||
            data['canRelease'] is! bool) {
          throw _invalid;
        }
        if (data['canRead'] != true) throw _forbidden;
        _date(data, 'schoolToday');
        return true;
      },
    );
    if (student._scope != _placementScope(school)) throw _forbidden;
  }

  Future<StudentGraduationRecord?> graduationForKnownStudent(
    SchoolMembership school,
    StudentPlacementLink student, {
    CancelToken? cancel,
  }) async {
    await _proveStudentGraduation(school, student, cancel);
    final record = await _read<StudentGraduationRecord?>(
      '/api/v1/schools/${school.id}/students/${student._studentId}/graduation',
      cancel: cancel,
      retryUnauthorized: false,
      onNotFound: () => null,
      parse: (data) {
        if (data is! Map<String, Object?>) throw _invalid;
        return StudentGraduationRecord._parse(data, selectedStudent: student);
      },
    );
    await _proveStudentGraduation(school, student, cancel);
    return record;
  }
}
