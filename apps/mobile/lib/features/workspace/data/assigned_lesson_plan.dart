part of 'school_directory.dart';

class AssignedLessonDate {
  const AssignedLessonDate._(this.term, this.period, this.day);
  final AssignedTimetableTerm term;
  final TimetablePeriod period;
  final DateTime day;

  static AssignedLessonDays? matchingDays(
    AssignedTimetableTerm term,
    TimetablePeriod period,
  ) => identical(period._term, term)
      ? AssignedLessonDays.within(term.startsOn, term.endsOn, period.weekday)
      : null;

  static AssignedLessonDate? review(
    AssignedTimetableTerm term,
    TimetablePeriod period,
    String input,
  ) {
    final days = matchingDays(term, period);
    if (days == null) return null;
    try {
      final day = _date({'day': input.trim()}, 'day');
      return days.indexOf(day) == null
          ? null
          : AssignedLessonDate._(term, period, day);
    } on DirectoryFailure {
      return null;
    }
  }
}

String _lessonPlanZone(Map<String, Object?> row, String key) {
  final zone = _field(row, key, 64);
  if (_transportZoneLabel.stringMatch(zone) != zone) throw _invalid;
  return zone;
}

String _lessonLine(Object? field) {
  if (field is! String ||
      field.isEmpty ||
      field.trim() != field ||
      field.length > 480 ||
      field.runes.length > 240 ||
      _curriculumControls.hasMatch(field) ||
      _unrenderableObjective.hasMatch(field)) {
    throw _invalid;
  }
  return field;
}

class AssignedLessonPlan {
  const AssignedLessonPlan._(
    this.plannedTimezone,
    this.objective,
    this.activities,
    this.wrapUp,
  );

  final String plannedTimezone;
  final String objective;
  final List<String> activities;
  final String? wrapUp;

  static AssignedLessonPlan _parse(
    AssignedLessonDate date,
    Map<String, Object?> row,
  ) {
    final revision = row['revision'];
    final activities = row['activities'];
    if (row.length != 7 ||
        _date(row, 'lessonOn') != date.day ||
        revision is! int ||
        revision < 1 ||
        revision > 9007199254740991 ||
        activities is! List ||
        activities.isEmpty ||
        activities.length > 8 ||
        !row.containsKey('wrapUp')) {
      throw _invalid;
    }
    _id(row, 'snapshotId');
    return AssignedLessonPlan._(
      _lessonPlanZone(row, 'plannedTimezone'),
      _lessonLine(row['objective']),
      List.unmodifiable(activities.map(_lessonLine)),
      row['wrapUp'] == null ? null : _lessonLine(row['wrapUp']),
    );
  }
}

class AssignedLessonRead {
  const AssignedLessonRead._(this.schoolTimezone, this.closed, this.plan);

  final String schoolTimezone;
  final bool closed;
  final AssignedLessonPlan? plan;
}

extension AssignedLessonPlanDirectory on SchoolDirectory {
  static const _originalLessonScope = <String, Object>{
    'originalAssignmentOnly': 'true',
  };

  Future<AssignedLessonRead> assignedLessonPlan(
    SchoolMembership school,
    AssignedClass assigned,
    AssignedLessonDate selection, {
    CancelToken? cancel,
  }) async {
    final term = selection.term;
    final slot = selection.period;
    final path = _assignedPath(school, assigned);
    final scope = _timetableScope(school, assigned);
    if (!school.canReadAssignedLessonPlans ||
        term._scope != scope ||
        !identical(slot._term, term)) {
      throw _forbidden;
    }
    final endpoint =
        '$path/terms/${term._entityId}/timetable/${slot._entityId}'
        '/lesson-plans/${_schoolDatePath(selection.day)}';
    Future<AssignedLessonContext> context() => _read(
      '$endpoint/context',
      query: _originalLessonScope,
      cancel: cancel,
      badRequest: _invalidDate,
      parse: (data) {
        if (data is! Map<String, Object?> ||
            data.length != 9 ||
            data['closed'] is! bool ||
            data['canDraft'] is! bool) {
          throw _invalid;
        }
        if (_date(data, 'lessonOn') != selection.day ||
            data['startsAt'] != slot.startsAt ||
            data['endsAt'] != slot.endsAt ||
            data['classLabel'] != assigned.label ||
            data['subjectLabel'] != slot.subjectLabel) {
          throw _forbidden;
        }
        _date(data, 'schoolToday');
        return (
          zone: _lessonPlanZone(data, 'timezone'),
          closed: data['closed'] as bool,
        );
      },
    );
    void ensureCurrent() {
      if (scope != _timetableScope(school, assigned)) throw _forbidden;
      if (cancel?.isCancelled ?? false) throw _unavailable;
    }

    try {
      final verified = await readStableAssignedLesson<AssignedLessonPlan?>(
        readContext: context,
        ensureCurrent: ensureCurrent,
        readPlan: () => _read<AssignedLessonPlan?>(
          endpoint,
          query: _originalLessonScope,
          cancel: cancel,
          badRequest: _invalidDate,
          onNotFound: () => null,
          parse: (data) {
            if (data is! Map<String, Object?>) throw _invalid;
            return AssignedLessonPlan._parse(selection, data);
          },
        ),
      );
      ensureCurrent();
      return AssignedLessonRead._(
        verified.context.zone,
        verified.context.closed,
        verified.plan,
      );
    } on AssignedLessonContextChanged {
      throw _unavailable;
    }
  }
}
