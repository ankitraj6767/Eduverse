part of 'school_directory.dart';

typedef _TimetableScope = (
  Object issuer,
  String school,
  String year,
  String course,
  int session,
  int privacy,
);

class AssignedTimetableTerm {
  const AssignedTimetableTerm._(
    this._scope,
    this._entityId,
    this.label,
    this.startsOn,
    this.endsOn,
  );

  final _TimetableScope _scope;
  final String _entityId;
  final String label;
  final DateTime startsOn;
  final DateTime endsOn;

  /// Checks a civil date within this exact term, not whether school is open.
  DateTime? weeklyPlanDate(String text) {
    final day = SchoolCalendarRange.tryParse(text, text)?.from;
    if (day == null || day.isBefore(startsOn) || day.isAfter(endsOn)) {
      return null;
    }
    return day;
  }

  static AssignedTimetableTerm _parse(
    _TimetableScope scope,
    AssignedClass assigned,
    Map<String, Object?> json,
  ) {
    final start = _date(json, 'startsOn');
    final end = _date(json, 'endsOn');
    if (start.isBefore(assigned.startsOn) ||
        end.isAfter(assigned.endsOn) ||
        end.isBefore(start)) {
      throw _invalid;
    }
    return AssignedTimetableTerm._(
      scope,
      _id(json),
      _field(json, 'label', 100),
      start,
      end,
    );
  }
}

const _nativeTimetablePeriodLimit = 500;
final _subjectCode = RegExp(r'^[A-Z0-9][A-Z0-9_-]{0,23}$');
final _schoolClock = RegExp(r'^(?:[01][0-9]|2[0-3]):[0-5][0-9]$');

String _clock(Map<String, Object?> json, String field) {
  final value = _field(json, field, 5);
  if (!_schoolClock.hasMatch(value)) throw _invalid;
  return value;
}

class TimetablePeriod {
  const TimetablePeriod._(
    this._term,
    this._entityId,
    this._subjectId,
    this.subjectCode,
    this.subjectLabel,
    this.weekday,
    this.startsAt,
    this.endsAt,
    this.room,
  );

  final String _entityId;
  final String _subjectId;
  final AssignedTimetableTerm _term;
  final String subjectCode;
  final String subjectLabel;
  final int weekday;
  final String startsAt;
  final String endsAt;
  final String? room;

  static TimetablePeriod _parse(
    AssignedTimetableTerm term,
    Map<String, Object?> json,
  ) {
    final subjectId = _id(json, 'subjectId');
    final code = _field(json, 'subjectCode', 24);
    final day = json['weekday'];
    final start = _clock(json, 'startsAt');
    final end = _clock(json, 'endsAt');
    final room = json['room'];
    if (!_subjectCode.hasMatch(code) ||
        day is! int ||
        day < 1 ||
        day > 7 ||
        start.compareTo(end) >= 0 ||
        !json.containsKey('room') ||
        (room != null &&
            (room is! String || room.trim().isEmpty || room.length > 100))) {
      throw _invalid;
    }
    return TimetablePeriod._(
      term,
      _id(json),
      subjectId,
      code,
      _field(json, 'subjectLabel', 100),
      day,
      start,
      end,
      room as String?,
    );
  }
}

typedef OwnRegularTimetablePeriod = ({
  String subjectCode,
  String subjectLabel,
  int weekday,
  String startsAt,
  String endsAt,
});

extension AssignedTimetableDirectory on SchoolDirectory {
  _TimetableScope _timetableScope(
    SchoolMembership school,
    AssignedClass assigned,
  ) => (
    _assignmentAuthority,
    school.id,
    assigned.yearId,
    assigned.classId,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<List<AssignedTimetableTerm>> assignedTimetableTerms(
    SchoolMembership school,
    AssignedClass assigned, {
    CancelToken? cancel,
  }) async {
    final path = _assignedPath(school, assigned);
    final scope = _timetableScope(school, assigned);
    final terms = await _get(
      '$path/timetable-terms',
      cancel: cancel,
      requireCompleteResponse: true,
      parse: (json) => AssignedTimetableTerm._parse(scope, assigned, json),
    );
    if (terms.length > 100 ||
        terms.map((entry) => entry._entityId).toSet().length != terms.length) {
      throw _invalid;
    }
    return terms;
  }

  Future<List<AssignedTimetableTerm>> currentAssignedTimetableTerms(
    SchoolMembership school,
    AssignedClass assigned, {
    required CancelToken cancel,
  }) => _withCurrentTimetableAssignment(
    school,
    assigned,
    cancel,
    () => assignedTimetableTerms(school, assigned, cancel: cancel),
  );

  Future<List<OwnRegularTimetablePeriod>> currentOwnRegularTimetable(
    SchoolMembership school,
    AssignedClass assigned,
    AssignedTimetableTerm term, {
    required CancelToken cancel,
  }) async {
    final path = _assignedPath(school, assigned);
    if (term._scope != _timetableScope(school, assigned)) throw _forbidden;
    return _withCurrentTimetableAssignment<List<OwnRegularTimetablePeriod>>(
      school,
      assigned,
      cancel,
      () => _read<List<OwnRegularTimetablePeriod>>(
        '$path/terms/${term._entityId}/my-regular-timetable',
        cancel: cancel,
        retryUnauthorized: false,
        rawJsonByteLimit: 512 * 1024,
        requireCompleteResponse: true,
        requirePrivateNoStore: true,
        requireExactUtf8JsonMediaType: true,
        parse: (data) {
          if (data is! String) throw _invalid;
          final body = jsonDecode(data);
          if (body is! Map<String, Object?> ||
              body.length != 7 ||
              body['schoolId'] != school.id ||
              body['yearId'] != assigned.yearId ||
              body['classId'] != assigned.classId ||
              body['termId'] != term._entityId ||
              _date(body, 'termStartsOn') != term.startsOn ||
              _date(body, 'termEndsOn') != term.endsOn) {
            throw _invalid;
          }
          final rows = body['periods'];
          if (rows is! List<Object?> ||
              rows.length > _nativeTimetablePeriodLimit) {
            throw _invalid;
          }
          final ids = <String>{};
          final result = <OwnRegularTimetablePeriod>[];
          String? previous;
          for (final row in rows) {
            if (row is! Map<String, Object?> || row.length != 6) throw _invalid;
            final id = _id(row);
            final code = _field(row, 'subjectCode', 24);
            final label = _field(row, 'subjectLabel', 120);
            final day = row['weekday'];
            final start = _clock(row, 'startsAt');
            final end = _clock(row, 'endsAt');
            if (!_subjectCode.hasMatch(code) ||
                day is! int ||
                day < 1 ||
                day > 7 ||
                start.compareTo(end) >= 0 ||
                !ids.add(id)) {
              throw _invalid;
            }
            final order = '$day$start$id';
            if (previous != null && order.compareTo(previous) <= 0) {
              throw _invalid;
            }
            previous = order;
            result.add((
              subjectCode: code,
              subjectLabel: label,
              weekday: day,
              startsAt: start,
              endsAt: end,
            ));
          }
          return List<OwnRegularTimetablePeriod>.unmodifiable(result);
        },
      ),
    );
  }

  /// My Classes may use only a currently listed assignment, not a separate
  /// school-wide grant. This is a pre/post display guard, not an atomic lease.
  Future<List<TimetablePeriod>> currentAssignedWeeklyTimetable(
    SchoolMembership school,
    AssignedClass assigned,
    AssignedTimetableTerm term, {
    DateTime? weeklyPlanDay,
    required CancelToken cancel,
  }) async {
    _assignedPath(school, assigned);
    if (term._scope != _timetableScope(school, assigned)) throw _forbidden;
    final day = weeklyPlanDay == null
        ? null
        : DateTime.utc(
            weeklyPlanDay.year,
            weeklyPlanDay.month,
            weeklyPlanDay.day,
          );
    if (day != null &&
        (day.isBefore(term.startsOn) || day.isAfter(term.endsOn))) {
      throw _invalidDate;
    }
    return _withCurrentTimetableAssignment(
      school,
      assigned,
      cancel,
      () async {
        final periods = await assignedWeeklyTimetable(
          school,
          assigned,
          term,
          cancel: cancel,
        );
        if (day == null) return periods;
        // The API can silently truncate a weekly list at the native cap.
        if (periods.length == _nativeTimetablePeriodLimit) throw _invalid;
        return List<TimetablePeriod>.unmodifiable(
          periods.where((period) => period.weekday == day.weekday),
        );
      },
    );
  }

  Future<T> _withCurrentTimetableAssignment<T>(
    SchoolMembership school,
    AssignedClass assigned,
    CancelToken cancel,
    Future<T> Function() read,
  ) async {
    Future<void> proveAssignment() async {
      _assignedPath(school, assigned);
      if (cancel.isCancelled) throw _unavailable;
      final records = await _readAssignedClasses(
        school,
        cancel: cancel,
        requireCompleteResponse: true,
      );
      _assignedPath(school, assigned);
      if (cancel.isCancelled) throw _unavailable;
      if (!records.any(
        (row) =>
            row.yearId == assigned.yearId && row.classId == assigned.classId,
      )) {
        // An absent row in the bounded listing is not fresh assignment proof.
        throw _forbidden;
      }
    }

    await proveAssignment();
    final result = await read();
    await proveAssignment();
    _assignedPath(school, assigned);
    if (cancel.isCancelled) throw _unavailable;
    return result;
  }

  Future<List<TimetablePeriod>> assignedWeeklyTimetable(
    SchoolMembership school,
    AssignedClass assigned,
    AssignedTimetableTerm term, {
    CancelToken? cancel,
  }) async {
    final path = _assignedPath(school, assigned);
    if (term._scope != _timetableScope(school, assigned)) throw _forbidden;
    final periods = await _get(
      '$path/terms/${term._entityId}/timetable',
      cancel: cancel,
      requireCompleteResponse: true,
      parse: (row) => TimetablePeriod._parse(term, row),
    );
    if (periods.length > _nativeTimetablePeriodLimit ||
        !timetableSubjectIdentityIsCoherent(
          periods.map(
            (period) => (
              id: period._subjectId,
              code: period.subjectCode,
              label: period.subjectLabel,
            ),
          ),
        )) {
      throw _invalid;
    }
    final ids = <String>{};
    TimetablePeriod? previous;
    for (final period in periods) {
      if (!ids.add(period._entityId) ||
          (previous != null &&
              (period.weekday < previous.weekday ||
                  (period.weekday == previous.weekday &&
                      period.startsAt.compareTo(previous.endsAt) < 0)))) {
        throw _invalid;
      }
      previous = period;
    }
    return periods;
  }
}
