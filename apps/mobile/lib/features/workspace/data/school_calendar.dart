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
    this.title,
    this.kind,
    this.startsOn,
    this.endsOn,
    this.classLabel,
    this.section,
  );

  final String _eventId;
  final _CalendarEventProvenance? _registration;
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
  const SchoolCalendarPage._(this.events, this.next);
  final List<PublishedCalendarEvent> events;
  final SchoolCalendarCursor? next;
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
    return SchoolCalendarPage._(
      List.unmodifiable(events),
      rows.length == SchoolDirectory.pageSize
          ? SchoolCalendarCursor._(scope, rows.last._eventId)
          : null,
    );
  }
}
