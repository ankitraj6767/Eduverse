part of 'school_directory.dart';

class SchoolCalendarRange {
  const SchoolCalendarRange._(this.from, this.to);

  final DateTime from;
  final DateTime to;

  /// Calendar dates, not instants. The API permits dates up to 366 days apart.
  static SchoolCalendarRange? tryParse(String from, String to) {
    try {
      final start = _date({'date': from.trim()}, 'date');
      final end = _date({'date': to.trim()}, 'date');
      if (end.isBefore(start) || end.difference(start).inDays > 366) {
        return null;
      }
      return SchoolCalendarRange._(start, end);
    } on DirectoryFailure {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is SchoolCalendarRange && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);
}

enum PublishedCalendarKind {
  event('Event'),
  closure('Closure');

  const PublishedCalendarKind(this.label);
  final String label;
}

class PublishedCalendarEvent {
  const PublishedCalendarEvent._(
    this._eventId,
    this._registration,
    this._closure,
    this.title,
    this.kind,
    this.startsOn,
    this.endsOn,
    this.classLabel,
    this.section,
  );

  final String _eventId;
  final _CalendarEventProvenance? _registration;
  final _CalendarEventProvenance? _closure;
  final String title;
  final PublishedCalendarKind kind;
  final DateTime startsOn;
  final DateTime endsOn;
  final String? classLabel;
  final String? section;

  /// Opaque origin for returning to this event's verified calendar page.
  SchoolCalendarCursor? get sourcePageCursor => _registration?.before;

  static PublishedCalendarEvent _parse(
    SchoolCalendarRange range,
    Map<String, Object?> data,
    _CalendarEventProvenance provenance,
  ) {
    final kind = switch (data['kind']) {
      'EVENT' => PublishedCalendarKind.event,
      'CLOSURE' => PublishedCalendarKind.closure,
      _ => throw _invalid,
    };
    final start = _date(data, 'startsOn');
    final end = _date(data, 'endsOn');
    if (end.isBefore(start) ||
        end.difference(start).inDays > 366 ||
        end.isBefore(range.from) ||
        start.isAfter(range.to) ||
        !data.containsKey('classLabel') ||
        !data.containsKey('section') ||
        ((data['classLabel'] == null) != (data['section'] == null)) ||
        (data.containsKey('state') && data['state'] != 'PUBLISHED')) {
      throw _invalid;
    }
    final classLabel = data['classLabel'] == null
        ? null
        : _field(data, 'classLabel', 100);
    final section = data['section'] == null
        ? null
        : _field(data, 'section', 80);
    return PublishedCalendarEvent._(
      _id(data),
      kind == PublishedCalendarKind.event ? provenance : null,
      kind == PublishedCalendarKind.closure && classLabel == null
          ? provenance
          : null,
      _field(data, 'title', 120),
      kind,
      start,
      end,
      classLabel,
      section,
    );
  }
}

typedef _SchoolCalendarScope = (
  Object authority,
  String school,
  int account,
  int foreground,
  SchoolCalendarRange range,
);

class SchoolCalendarCursor {
  const SchoolCalendarCursor._(this._scope, this._last);
  final _SchoolCalendarScope _scope;
  final String _last;
}

class SchoolCalendarPage {
  const SchoolCalendarPage._(
    this.events,
    this.next,
    this._ownStudent,
    this._load,
    this._closureProofIsCurrent,
  );
  final List<PublishedCalendarEvent> events;
  final SchoolCalendarCursor? next;
  final MyStudentAccess? _ownStudent;
  final CancelToken? _load;
  final bool Function()? _closureProofIsCurrent;

  bool canCheckOwnSchoolWideClosure(PublishedCalendarEvent event) =>
      !(_load?.isCancelled ?? false) &&
      _ownStudent != null &&
      (_closureProofIsCurrent?.call() ?? false) &&
      event._closure != null &&
      events.any((listed) => identical(listed, event));
}

extension SchoolCalendarDirectory on SchoolDirectory {
  _SchoolCalendarScope _calendarScope(
    SchoolMembership school,
    SchoolCalendarRange range,
  ) => (
    _schoolCalendarAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
    range,
  );

  Future<SchoolCalendarPage> myCalendar(
    SchoolMembership school,
    SchoolCalendarRange range, {
    SchoolCalendarCursor? after,
    CancelToken? cancel,
    bool includeOwnSchoolWideClosureCheck = false,
  }) async {
    final scope = _calendarScope(school, range);
    if (after != null && after._scope != scope) throw _forbidden;
    final active = await memberships(cancel: cancel);
    if (scope != _calendarScope(school, range) ||
        !active.any((record) => record.id == school.id)) {
      throw _forbidden;
    }
    final rows = await _get(
      '/api/v1/schools/${school.id}/my-calendar',
      query: {
        'from': _schoolDatePath(range.from),
        'to': _schoolDatePath(range.to),
        'limit': SchoolDirectory.pageSize,
        'after': ?after?._last,
      },
      cancel: cancel,
      badRequest: _invalidDate,
      // A truncated keyset page cannot prove the published rows or its end,
      // including when reused as the exact event registration readback.
      requireCompleteResponse: true,
      parse: (item) => PublishedCalendarEvent._parse(
        range,
        item,
        _CalendarEventProvenance(scope, after),
      ),
    );
    if (scope != _calendarScope(school, range)) throw _forbidden;
    if (rows.length > SchoolDirectory.pageSize) throw _invalid;
    var previous = after?._last;
    for (final row in rows) {
      if (previous != null && row._eventId.compareTo(previous) <= 0) {
        throw _invalid;
      }
      previous = row._eventId;
    }
    final events = rows.toList()
      ..sort((a, b) {
        final date = a.startsOn.compareTo(b.startsOn);
        return date == 0 ? a._eventId.compareTo(b._eventId) : date;
      });
    // The ordinary calendar combines staff, learner and guardian visibility.
    // Do not derive own-student authority from a calendar row or school role.
    MyStudentAccess? ownStudent;
    if (includeOwnSchoolWideClosureCheck &&
        events.any((event) => event._closure != null)) {
      try {
        ownStudent = await _currentStudentForClosure(school, cancel: cancel);
      } on DirectoryFailure {
        // A denied/unavailable optional check must not hide the calendar.
      }
      _requireClosureScope(school, range, scope, cancel);
    }
    return SchoolCalendarPage._(
      List.unmodifiable(events),
      rows.length == SchoolDirectory.pageSize
          ? SchoolCalendarCursor._(scope, rows.last._eventId)
          : null,
      ownStudent,
      cancel,
      ownStudent == null
          ? null
          : () =>
                scope == _calendarScope(school, range) &&
                !_session.protectedReadsSuspended,
    );
  }

  void _requireClosureScope(
    SchoolMembership school,
    SchoolCalendarRange range,
    _SchoolCalendarScope scope,
    CancelToken? cancel,
  ) {
    if (scope != _calendarScope(school, range) ||
        _session.protectedReadsSuspended) {
      throw _forbidden;
    }
    if (cancel?.isCancelled ?? false) throw _unavailable;
  }

  Future<MyStudentAccess> _currentStudentForClosure(
    SchoolMembership school, {
    CancelToken? cancel,
  }) async {
    final own = await _readMyStudent(
      school,
      cancel: cancel,
      allowUnlinked: true,
      requireCompleteResponse: true,
    );
    if (own == null || own._scope != _studentHomeworkScope(school)) {
      throw _forbidden;
    }
    return own;
  }

  /// Confirms an exact selected school-wide row, not school status for today.
  /// This never looks up a class closure or a guardian's linked child.
  Future<void> checkOwnSchoolWideClosure(
    SchoolMembership school,
    SchoolCalendarRange range,
    SchoolCalendarPage page,
    PublishedCalendarEvent event, {
    CancelToken? cancel,
  }) async {
    final origin = event._closure;
    if (origin == null ||
        !page.canCheckOwnSchoolWideClosure(event) ||
        page._ownStudent?._scope != _studentHomeworkScope(school)) {
      throw _forbidden;
    }
    void requireCurrent() {
      _requireClosureScope(school, range, origin.scope, cancel);
      if (page._load?.isCancelled ?? false) throw _unavailable;
    }

    requireCurrent();
    await _currentStudentForClosure(school, cancel: cancel);
    requireCurrent();

    // Repeat the selected page and cursor rather than looking up a row whose
    // title/date/scope may have changed since the calendar was opened.
    final fresh = await myCalendar(
      school,
      range,
      after: origin.before,
      cancel: cancel,
    );
    requireCurrent();
    if (!fresh.events.any(
      (row) =>
          row._closure != null &&
          row._eventId == event._eventId &&
          row.startsOn == event.startsOn &&
          row.endsOn == event.endsOn &&
          row.title == event.title,
    )) {
      throw _forbidden;
    }

    try {
      await _read<void>(
        '/api/v1/schools/${school.id}/my-calendar/closures/${event._eventId}',
        cancel: cancel,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        requirePrivateNoStore: true,
        requireJsonMediaType: true,
        rawJsonByteLimit: 1024,
        parse: (raw) => _verifyOwnSchoolWideClosure(raw, event),
      );
    } on DirectoryFailure {
      rethrow;
    } catch (_) {
      throw _unavailable;
    }
    requireCurrent();
    await _currentStudentForClosure(school, cancel: cancel);
    requireCurrent();
  }
}

// The native record is exactly four simple strings. Validate raw tokens so
// duplicates, escaped alias keys and extra fields cannot collapse into a map.
final _closureKeyValue = RegExp(
  r'[ \t\n\r]*"(id|startsOn|endsOn|scope)"[ \t\n\r]*:[ \t\n\r]*"([a-zA-Z0-9_-]+)"[ \t\n\r]*',
);
final _closureLeadingSpace = RegExp(r'^[ \t\n\r]*');

void _verifyOwnSchoolWideClosure(Object? raw, PublishedCalendarEvent event) {
  if (raw is! String) throw _invalid;
  var at = _closureLeadingSpace.firstMatch(raw)!.end;
  if (at >= raw.length || raw[at++] != '{') throw _invalid;
  final values = <String, Object?>{};
  for (var field = 0; field < 4; field++) {
    if (field != 0 && (at >= raw.length || raw[at++] != ',')) throw _invalid;
    final match = _closureKeyValue.matchAsPrefix(raw, at);
    if (match == null || values.containsKey(match[1])) throw _invalid;
    values[match[1]!] = match[2]!;
    at = match.end;
  }
  if (at >= raw.length ||
      raw[at++] != '}' ||
      _closureLeadingSpace.firstMatch(raw.substring(at))!.end !=
          raw.length - at ||
      _id(values) != event._eventId ||
      _date(values, 'startsOn') != event.startsOn ||
      _date(values, 'endsOn') != event.endsOn ||
      values['scope'] != 'SCHOOL_WIDE') {
    throw _invalid;
  }
}
