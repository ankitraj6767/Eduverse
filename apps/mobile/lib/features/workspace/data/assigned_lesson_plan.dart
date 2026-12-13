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
  const AssignedLessonRead._(
    this._selection,
    this.schoolTimezone,
    this.closed,
    this.plan,
  );

  final AssignedLessonDate _selection;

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
        selection,
        verified.context.zone,
        verified.context.closed,
        verified.plan,
      );
    } on AssignedLessonContextChanged {
      throw _unavailable;
    }
  }
}

extension AssignedLessonCurriculumDirectory on SchoolDirectory {
  Future<T> _lessonObjectivesGet<T>(
    String path,
    CancelToken request,
    T Function(_StaffCategoryWire) parse, {
    Map<String, Object>? query,
    T Function()? onNotFound,
  }) => _read(
    path,
    cancel: request,
    query: query,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: 32 * 1024,
    onNotFound: onNotFound,
    parse: (raw) {
      if (raw is! String) throw _invalid;
      final wire = _StaffCategoryWire(raw);
      final result = parse(wire);
      wire._end();
      return result;
    },
  );

  Future<PublishedCurriculumObjectives?> assignedLessonPublishedObjectives(
    SchoolMembership school,
    AssignedClass assigned,
    AssignedLessonDate selection,
    AssignedLessonRead opened, {
    required CancelToken cancel,
  }) async {
    final term = selection.term;
    final period = selection.period;
    final base = _assignedPath(school, assigned);
    final scope = _timetableScope(school, assigned);
    void live(CancelToken request) {
      if (cancel.isCancelled || request.isCancelled) throw _unavailable;
      if (!school.canReadAssignedLessonPlans ||
          !school.canReadCurriculumObjectives ||
          opened.closed ||
          opened.plan == null ||
          !identical(opened._selection, selection) ||
          !identical(period._term, term) ||
          term._scope != scope ||
          _session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          _timetableScope(school, assigned) != scope) {
        throw _forbidden;
      }
    }

    live(cancel);
    return _withStaffFollowupTransport(cancel, (request) async {
      final curriculum =
          '/api/v1/schools/${school.id}'
          '/academic-years/${assigned.yearId}/terms/${term._entityId}'
          '/classes/${assigned.classId}/subjects/${period._subjectId}'
          '/curriculum-objectives';
      final occurrence =
          '$base/terms/${term._entityId}'
          '/timetable/${period._entityId}'
          '/lesson-plans/${_schoolDatePath(selection.day)}/context';

      Future<void> proveGrants() async {
        live(request);
        final matching = (await _readMemberships(
          cancel: request,
          retryUnauthorized: false,
          requireCompleteResponse: true,
          exactPrivateJson: true,
        )).where((member) => member.id == school.id);
        if (matching.length != 1 ||
            !matching.single.canReadAssignedLessonPlans ||
            !matching.single.canReadCurriculumObjectives) {
          throw _forbidden;
        }
        final allow = await _lessonObjectivesGet(
          '/api/v1/schools/${school.id}/curriculum-objectives/capabilities',
          request,
          (wire) => wire._object(
            3,
            (key) => switch (key) {
              'canRead' || 'canDraft' || 'canPublish' => wire._boolean(),
              _ => throw _invalid,
            },
          ),
        );
        live(request);
        if (allow['canRead'] != true) throw _forbidden;
      }

      Future<void> proveOccurrence() async {
        live(request);
        final row = await _lessonObjectivesGet(
          occurrence,
          request,
          (wire) => wire._object(
            9,
            (key) => switch (key) {
              'closed' || 'canDraft' => wire._boolean(),
              'lessonOn' ||
              'startsAt' ||
              'endsAt' ||
              'timezone' ||
              'schoolToday' ||
              'classLabel' ||
              'subjectLabel' => wire._string(),
              _ => throw _invalid,
            },
          ),
          query: const {'originalAssignmentOnly': 'true'},
        );
        if (_date(row, 'lessonOn') != selection.day ||
            row['startsAt'] != period.startsAt ||
            row['endsAt'] != period.endsAt ||
            row['classLabel'] != assigned.label ||
            row['subjectLabel'] != period.subjectLabel ||
            row['closed'] != false ||
            _lessonPlanZone(row, 'timezone') != opened.schoolTimezone) {
          throw _forbidden;
        }
        _date(row, 'schoolToday');
        live(request);
      }

      Future<void> proveCurriculumScope() async {
        live(request);
        final row = await _lessonObjectivesGet(
          '$curriculum/context',
          request,
          (wire) => wire._object(
            6,
            (key) => switch (key) {
              'academicYearLabel' ||
              'termLabel' ||
              'classLabel' ||
              'section' ||
              'subjectCode' ||
              'subjectLabel' => wire._string(),
              _ => throw _invalid,
            },
          ),
        );
        live(request);
        if (row['academicYearLabel'] != assigned.yearLabel ||
            row['termLabel'] != term.label ||
            row['classLabel'] != assigned.label ||
            row['section'] != assigned.section ||
            row['subjectCode'] != period.subjectCode ||
            row['subjectLabel'] != period.subjectLabel) {
          throw _forbidden;
        }
      }

      await proveGrants();
      await proveOccurrence();
      await proveCurriculumScope();
      final snapshot =
          await _lessonObjectivesGet<PublishedCurriculumObjectives?>(
            '$curriculum/published',
            request,
            (wire) => PublishedCurriculumObjectives._parse(
              wire._object(
                2,
                (key) => switch (key) {
                  'snapshotId' => wire._string(),
                  'objectives' => _readExactLessonObjectiveList(wire),
                  _ => throw _invalid,
                },
              ),
            ),
            onNotFound: () => null,
          );
      await proveCurriculumScope();
      await proveOccurrence();
      await proveGrants();
      live(request);
      return snapshot;
    });
  }

  List<String> _readExactLessonObjectiveList(_StaffCategoryWire wire) {
    wire._require(0x5b);
    final lines = <String>[];
    if (!wire._take(0x5d)) {
      do {
        if (lines.length >= 12) throw _invalid;
        lines.add(wire._string());
      } while (wire._take(0x2c));
      wire._require(0x5d);
    }
    return lines;
  }
}
