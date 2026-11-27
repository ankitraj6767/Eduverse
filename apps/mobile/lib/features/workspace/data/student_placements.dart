part of 'school_directory.dart';

typedef _PlacementScope = (
  Object authority,
  String school,
  int account,
  int foreground,
);

class StudentPlacementLink {
  const StudentPlacementLink._(
    this._scope,
    this._studentId,
    this.displayName,
    this.studentNumber,
  );

  final _PlacementScope _scope;
  final String _studentId;
  final String displayName;
  final String studentNumber;
}

class StudentPlacement {
  const StudentPlacement._(
    this._student,
    this._yearId,
    this._classId,
    this.yearLabel,
    this.startsOn,
    this.endsOn,
    this.classLabel,
    this.section,
  );

  final StudentPlacementLink _student;
  final String _yearId;
  final String _classId;
  final String yearLabel;
  final DateTime startsOn;
  final DateTime endsOn;
  final String classLabel;
  final String section;

  static StudentPlacement _parse(
    StudentPlacementLink student,
    Map<String, Object?> data,
  ) {
    final startsOn = _date(data, 'startsOn');
    final endsOn = _date(data, 'endsOn');
    if (endsOn.isBefore(startsOn)) throw _invalid;
    return StudentPlacement._(
      student,
      _id(data, 'yearId'),
      _id(data, 'classId'),
      _field(data, 'yearLabel', 100),
      startsOn,
      endsOn,
      _field(data, 'classLabel', 100),
      _field(data, 'section', 80),
    );
  }
}

extension StudentPlacementsDirectory on SchoolDirectory {
  _PlacementScope _placementScope(SchoolMembership school) {
    if (!school.canReadPlacements) throw _forbidden;
    return (
      _placementsAuthority,
      school.id,
      _session.generation,
      _session.protectedReadEpoch,
    );
  }

  Future<List<StudentPlacement>> studentPlacements(
    SchoolMembership school,
    StudentPlacementLink student, {
    CancelToken? cancel,
  }) async {
    if (student._scope != _placementScope(school)) throw _forbidden;
    final rows = await _get(
      '/api/v1/schools/${school.id}/students/${student._studentId}/placements',
      cancel: cancel,
      parse: (data) => StudentPlacement._parse(student, data),
    );
    if (rows.length > 100) throw _invalid;
    final years = <String>{};
    StudentPlacement? previous;
    for (final row in rows) {
      if (!years.add(row._yearId) ||
          (previous != null &&
              (row.startsOn.isAfter(previous.startsOn) ||
                  (row.startsOn == previous.startsOn &&
                      row._yearId.compareTo(previous._yearId) <= 0)))) {
        throw _invalid;
      }
      previous = row;
    }
    return rows;
  }
}
