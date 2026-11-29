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
      parse: (json) => AssignedTimetableTerm._parse(scope, assigned, json),
    );
    if (terms.length > 100 ||
        terms.map((entry) => entry._entityId).toSet().length != terms.length) {
      throw _invalid;
    }
    return terms;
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
      parse: (row) => TimetablePeriod._parse(term, row),
    );
    if (periods.length > 500 ||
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
