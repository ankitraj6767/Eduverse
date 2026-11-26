part of 'school_directory.dart';

typedef _OperationsScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);

final _operationsZone = RegExp(
  r'^[A-Za-z][A-Za-z0-9_+-]*(?:/[A-Za-z][A-Za-z0-9_+-]*)*$',
);

class OperationsAttendanceWindow {
  const OperationsAttendanceWindow._(
    this.schoolToday,
    this.earliestAttendanceDay,
    this.timezone,
  );

  final DateTime schoolToday;
  final DateTime earliestAttendanceDay;
  final String timezone;

  bool contains(DateTime date) =>
      date.isUtc &&
      date == DateTime.utc(date.year, date.month, date.day) &&
      !date.isBefore(earliestAttendanceDay) &&
      !date.isAfter(schoolToday);

  static OperationsAttendanceWindow _parse(Map<String, Object?> row) {
    final today = _date(row, 'schoolToday');
    final earliest = _date(row, 'earliestAttendanceDay');
    final zone = _field(row, 'timezone', 64);
    if (earliest.isAfter(today) ||
        today.difference(earliest).inDays > 30 ||
        _operationsZone.stringMatch(zone) != zone) {
      throw _invalid;
    }
    return OperationsAttendanceWindow._(today, earliest, zone);
  }
}

class SchoolOperationsAccess {
  const SchoolOperationsAccess._(this._scope, this.window);

  final _OperationsScope _scope;
  final OperationsAttendanceWindow window;

  DateTime? parseAttendanceDay(String input) {
    try {
      final day = _date({'date': input.trim()}, 'date');
      return window.contains(day) ? day : null;
    } on DirectoryFailure {
      return null;
    }
  }
}

enum OperationsArea {
  learners('Learners'),
  attendance('Attendance'),
  admissions('Admissions'),
  libraryInventory('Library inventory'),
  circulation('Library circulation'),
  transport('Transport'),
  hostel('Hostel');

  const OperationsArea(this.label);
  final String label;
}

class OperationsMetric {
  const OperationsMetric._(this.label, this.count);

  final String label;
  final int count;
}

class OperationsSection {
  const OperationsSection._(this.area, this.metrics);
  final OperationsArea area;

  /// Absent values are not available to the current staff account.
  final List<OperationsMetric>? metrics;
}

class SchoolOperationsOverview {
  const SchoolOperationsOverview._(
    this.window,
    this.attendanceDay,
    this.sections,
  );

  final OperationsAttendanceWindow window;
  final DateTime attendanceDay;
  final List<OperationsSection> sections;

  static SchoolOperationsOverview _parse(
    DateTime chosen,
    Map<String, Object?> row,
  ) {
    final window = OperationsAttendanceWindow._parse(row);
    final attendance = _date(row, 'attendanceDay');
    if (attendance != chosen || !window.contains(attendance)) throw _invalid;

    OperationsSection section(
      String name,
      OperationsArea area,
      List<(String, String)> projection, {
      bool Function(List<int>)? consistent,
    }) {
      if (!row.containsKey(name)) throw _invalid;
      final raw = row[name];
      if (raw == null) return OperationsSection._(area, null);
      if (raw is! Map<String, Object?>) throw _invalid;
      final metrics = <OperationsMetric>[];
      for (final (key, caption) in projection) {
        final count = raw[key];
        if (count is! int || count < 0 || count > 9007199254740991) {
          throw _invalid;
        }
        metrics.add(OperationsMetric._(caption, count));
      }
      if (consistent != null &&
          !consistent(metrics.map((metric) => metric.count).toList())) {
        throw _invalid;
      }
      return OperationsSection._(area, List.unmodifiable(metrics));
    }

    return SchoolOperationsOverview._(
      window,
      attendance,
      List.unmodifiable([
        section('learners', OperationsArea.learners, [
          ('rostered', 'Student records'),
          ('placedToday', 'Students placed today'),
        ], consistent: (values) => values[1] <= values[0]),
        section(
          'attendance',
          OperationsArea.attendance,
          [
            ('marked', 'Marks recorded'),
            ('present', 'Present'),
            ('late', 'Late'),
            ('absent', 'Absent'),
            ('excused', 'Excused'),
          ],
          consistent: (values) =>
              BigInt.from(values[0]) ==
              values
                  .skip(1)
                  .fold(BigInt.zero, (sum, count) => sum + BigInt.from(count)),
        ),
        section('admissions', OperationsArea.admissions, [
          ('cases', 'Admission cases'),
        ]),
        section('libraryInventory', OperationsArea.libraryInventory, [
          ('publishedTitles', 'Published titles'),
          ('physicalCopies', 'Active copies of published titles'),
        ]),
        section('circulation', OperationsArea.circulation, [
          ('openLoans', 'Open loans'),
          ('overdueToday', 'Overdue on the school date'),
        ], consistent: (values) => values[1] <= values[0]),
        section('transport', OperationsArea.transport, [
          ('publishedRoutes', 'Published routes'),
        ]),
        section('hostel', OperationsArea.hostel, [
          ('activeBeds', 'Active beds'),
        ]),
      ]),
    );
  }
}

extension SchoolOperationsDirectory on SchoolDirectory {
  _OperationsScope _operationsScope(SchoolMembership school) => (
    _operationsAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  String _operationsPath(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/operations';

  Future<SchoolOperationsAccess> operationsAccess(
    SchoolMembership school, {
    CancelToken? cancel,
  }) async {
    if (!school.canReadOperations) throw _forbidden;
    final scope = _operationsScope(school);
    final access = await _getObject(
      '${_operationsPath(school)}/capabilities',
      cancel: cancel,
      parse: (row) {
        final flag = row['enabled'];
        if (flag is! bool) throw _invalid;
        if (!flag) throw _forbidden;
        return SchoolOperationsAccess._(
          scope,
          OperationsAttendanceWindow._parse(row),
        );
      },
    );
    if (scope != _operationsScope(school)) throw _forbidden;
    return access;
  }

  Future<SchoolOperationsOverview> schoolOperations(
    SchoolMembership school,
    SchoolOperationsAccess access,
    DateTime day, {
    CancelToken? cancel,
  }) async {
    final scope = _operationsScope(school);
    if (access._scope != scope || !school.canReadOperations) throw _forbidden;
    if (!day.isUtc ||
        day != DateTime.utc(day.year, day.month, day.day) ||
        day.year < 1900 ||
        day.year > 9999 ||
        !access.window.contains(day)) {
      throw _invalidDate;
    }

    final current = await operationsAccess(school, cancel: cancel);
    if (current._scope != scope || scope != _operationsScope(school)) {
      throw _forbidden;
    }
    if (!current.window.contains(day)) throw _invalidDate;
    final snapshot = await _read(
      '${_operationsPath(school)}/overview',
      query: {'day': _schoolDatePath(day)},
      cancel: cancel,
      badRequest: _invalidDate,
      parse: (wire) {
        if (wire is! Map<String, Object?>) throw _invalid;
        return SchoolOperationsOverview._parse(day, wire);
      },
    );
    if (scope != _operationsScope(school)) throw _forbidden;
    return snapshot;
  }
}
