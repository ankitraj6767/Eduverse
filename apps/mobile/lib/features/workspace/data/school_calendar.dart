part of 'school_directory.dart';

enum SchoolCalendarWindow { day, sevenDays, month }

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

  /// Uses the selected school date, not the device timezone or today.
  static SchoolCalendarRange? tryFromAnchor(
    String anchor,
    SchoolCalendarWindow window,
  ) {
    final base = tryParse(anchor, anchor)?.from;
    if (base == null) return null;
    final (start, end) = switch (window) {
      SchoolCalendarWindow.day => (base, base),
      SchoolCalendarWindow.sevenDays => (
        base,
        base.add(const Duration(days: 6)),
      ),
      SchoolCalendarWindow.month => (
        DateTime.utc(base.year, base.month),
        DateTime.utc(base.year, base.month + 1, 0),
      ),
    };
    return tryParse(_schoolDatePath(start), _schoolDatePath(end));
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
    this._linkedClosure,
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
  final _CalendarEventProvenance? _linkedClosure;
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
      kind == PublishedCalendarKind.closure ? provenance : null,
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

class LinkedClosureChildrenPage {
  const LinkedClosureChildrenPage._(this._event, this._source, this._load);

  final PublishedCalendarEvent _event;
  final LinkedChildPage _source;
  final CancelToken _load;

  List<LinkedChild> get children => List.unmodifiable(_source.children);
  LinkedChildCursor? get next => _source.next;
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

  bool canChooseLinkedClosureChild(PublishedCalendarEvent event) =>
      !(_load?.isCancelled ?? false) &&
      event._linkedClosure != null &&
      events.any((listed) => identical(listed, event));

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

  void _requireLinkedClosureSelection(
    SchoolMembership school,
    SchoolCalendarRange range,
    SchoolCalendarPage page,
    PublishedCalendarEvent event,
    CancelToken cancel,
  ) {
    final origin = event._linkedClosure;
    if (origin == null || !page.canChooseLinkedClosureChild(event)) {
      throw _forbidden;
    }
    _requireClosureScope(school, range, origin.scope, cancel);
  }

  Future<LinkedClosureChildrenPage> linkedClosureChildren(
    SchoolMembership school,
    SchoolCalendarRange range,
    SchoolCalendarPage page,
    PublishedCalendarEvent event, {
    LinkedChildCursor? after,
    required CancelToken cancel,
  }) async {
    _requireLinkedClosureSelection(school, range, page, event, cancel);
    final source = await _readLinkedChildren(
      school,
      after: after,
      cancel: cancel,
      requireCompleteResponse: true,
    );
    _requireLinkedClosureSelection(school, range, page, event, cancel);
    return LinkedClosureChildrenPage._(event, source, cancel);
  }

  /// Checks one recorded closure for the explicitly chosen linked child.
  /// A neutral failure does not establish that school is open.
  Future<bool> checkLinkedCalendarClosure(
    SchoolMembership school,
    SchoolCalendarRange range,
    SchoolCalendarPage page,
    PublishedCalendarEvent event,
    LinkedClosureChildrenPage selection,
    LinkedChild child, {
    required CancelToken cancel,
  }) async {
    void requireCurrent() {
      _requireLinkedClosureSelection(school, range, page, event, cancel);
      if (selection._load.isCancelled ||
          !identical(selection._event, event) ||
          selection._source.familyAccess?._scope != _familyScope(school) ||
          !selection._source.children.any((row) => identical(row, child))) {
        throw _forbidden;
      }
    }

    Future<bool> currentlyLinked() async {
      final fresh = await _readLinkedChildren(
        school,
        after: selection._source._after,
        cancel: cancel,
        requireCompleteResponse: true,
      );
      requireCurrent();
      return fresh.familyAccess?._scope == _familyScope(school) &&
          fresh.children.any((row) => row._studentId == child._studentId);
    }

    requireCurrent();
    if (!await currentlyLinked()) return false;
    final fresh = await myCalendar(
      school,
      range,
      after: event._linkedClosure!.before,
      cancel: cancel,
    );
    requireCurrent();
    if (!fresh.events.any(
      (row) =>
          row._linkedClosure != null &&
          row._eventId == event._eventId &&
          row.startsOn == event.startsOn &&
          row.endsOn == event.endsOn &&
          row.classLabel == event.classLabel &&
          row.section == event.section &&
          row.title == event.title,
    )) {
      return false;
    }

    final link = child._studentId;
    final verified = await _read<bool>(
      '/api/v1/schools/${school.id}/my-calendar/children/$link/closures/${event._eventId}',
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireJsonMediaType: true,
      rawJsonByteLimit: 1024,
      onNotFound: () => false,
      parse: (raw) {
        _verifyCalendarClosure(
          raw,
          event,
          expectedScope: event.classLabel == null
              ? 'SCHOOL_WIDE'
              : 'RECORDED_CLASS',
        );
        return true;
      },
    );
    requireCurrent();
    return verified && await currentlyLinked();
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
        parse: (raw) =>
            _verifyCalendarClosure(raw, event, expectedScope: 'SCHOOL_WIDE'),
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

void _verifyCalendarClosure(
  Object? raw,
  PublishedCalendarEvent event, {
  required String expectedScope,
}) {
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
      values['scope'] != expectedScope) {
    throw _invalid;
  }
}

extension StaffSchoolCalendarRegisterAccess on SchoolMembership {
  bool get canReadStaffCalendarRegister => _hasStaffCalendar;
}

enum StaffCalendarRegisterState {
  draft('Draft'),
  published('Published'),
  cancelled('Cancelled');

  const StaffCalendarRegisterState(this.label);
  final String label;
}

class StaffCalendarRegisterItem {
  const StaffCalendarRegisterItem._(
    this.title,
    this.kind,
    this.state,
    this.startsOn,
    this.endsOn,
    this._replacement,
    this._point,
  );

  final _CalendarDraftReplacementSelection? _replacement;
  final _StaffCalendarEventSelection? _point;
  final String title;
  final PublishedCalendarKind kind;
  final StaffCalendarRegisterState state;
  final DateTime startsOn;
  final DateTime endsOn;
}

class StaffCalendarRegisterCursor {
  const StaffCalendarRegisterCursor._(this._scope, this._after);
  final _SchoolCalendarScope _scope;
  final String _after;
}

class StaffCalendarRegisterPage {
  const StaffCalendarRegisterPage._(this.events, this.next);
  final List<StaffCalendarRegisterItem> events;
  final StaffCalendarRegisterCursor? next;
}

extension StaffSchoolCalendarRegister on SchoolDirectory {
  Future<StaffCalendarRegisterPage> staffCalendarMonth(
    SchoolMembership school,
    SchoolCalendarRange month, {
    StaffCalendarRegisterCursor? after,
    bool includeDraftReplacement = false,
    required CancelToken cancel,
  }) async {
    final scope = _calendarScope(school, month);
    bool current() =>
        _session.phase == SessionPhase.signedIn &&
        !_session.protectedReadsSuspended &&
        !cancel.isCancelled &&
        scope == _calendarScope(school, month);
    if (!school.canReadStaffCalendarRegister ||
        (includeDraftReplacement && !school.permissions.contains('calendar.manage')) ||
        !current() ||
        (after != null && after._scope != scope)) {
      throw _forbidden;
    }
    if (month.from.year < 1900 ||
        month.from.day != 1 ||
        month.to != DateTime.utc(month.from.year, month.from.month + 1, 0)) {
      throw _invalidDate;
    }
    Future<void> prove() async {
      final active = await _readMemberships(
        cancel: cancel,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      );
      if (!current() ||
          !active.any(
            (record) =>
                record.id == school.id && record.canReadStaffCalendarRegister &&
                (!includeDraftReplacement || record.permissions.contains('calendar.manage')),
          )) {
        throw _forbidden;
      }
    }

    await prove();
    const pageSize = 24;
    final result = await _read<StaffCalendarRegisterPage>(
      '/api/v1/schools/${school.id}/calendar-events',
      query: {
        'from': _schoolDatePath(month.from),
        'to': _schoolDatePath(month.to),
        'limit': pageSize + 1,
        'after': ?after?._after,
      },
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 72 * 1024,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        final payload = includeDraftReplacement ? _calendarReplacementRows(raw, pageSize + 1) : jsonDecode(raw);
        if (payload is! List || payload.length > pageSize + 1) throw _invalid;
        // Ordinary pages retain their existing tolerant projection. Only a
        // separately closed, duplicate-free native row may become a point choice.
        List<Map<String,Object?>>? exactRows;
        try {
          exactRows = _calendarReplacementRows(raw,pageSize + 1);
          if (exactRows.length != payload.length) exactRows = null;
        } on DirectoryFailure {
          exactRows = null;
        } on FormatException {
          exactRows = null;
        }
        final visible = <StaffCalendarRegisterItem>[];
        String? lastVisible;
        var previous = after?._after;
        for (var index = 0; index < payload.length; index++) {
          final row = payload[index];
          if (row is! Map<String, Object?>) throw _invalid;
          final id = _id(row);
          if (previous != null && id.compareTo(previous) <= 0) throw _invalid;
          previous = id;
          final kind = switch (row['kind']) {
            'EVENT' => PublishedCalendarKind.event,
            'CLOSURE' => PublishedCalendarKind.closure,
            _ => throw _invalid,
          };
          final state = switch (row['state']) {
            'DRAFT' => StaffCalendarRegisterState.draft,
            'PUBLISHED' => StaffCalendarRegisterState.published,
            'CANCELLED' => StaffCalendarRegisterState.cancelled,
            _ => throw _invalid,
          };
          final starts = _date(row, 'startsOn');
          final ends = _date(row, 'endsOn');
          final title = _curriculumLabel(row['title'], 120);
          if (starts.isAfter(month.to) ||
              ends.isBefore(month.from) ||
              ends.isBefore(starts) ||
              ends.difference(starts).inDays > 366) {
            throw _invalid;
          }
          if (visible.length < pageSize) {
            lastVisible = id;
            visible.add(
              StaffCalendarRegisterItem._(title, kind, state, starts, ends,
                includeDraftReplacement ? _calendarReplacementSelection(scope, row, id, title, kind, state, starts, ends) : null,
                _tryStaffCalendarEventSelection(scope,exactRows?[index])),
            );
          }
        }
        return StaffCalendarRegisterPage._(
          List.unmodifiable(visible),
          lastVisible != null && payload.length > pageSize
              ? StaffCalendarRegisterCursor._(scope, lastVisible)
              : null,
        );
      },
    );
    if (!current()) throw _forbidden;
    await prove();
    if (!current()) throw _forbidden;
    return result;
  }
}

final class _CalendarDraftReplacementSelection {
  const _CalendarDraftReplacementSelection(this.scope, this.id, this.year, this.cls, this.title, this.yearLabel,
      this.classLabel, this.section, this.source);
  final _SchoolCalendarScope scope;
  final String id, year, cls, title, yearLabel, classLabel, section;
  final (String, String) source;
}

List<Map<String, Object?>> _calendarReplacementRows(String raw, int limit) {
  final wire = _StaffCategoryWire(raw);
  wire._require(0x5b);
  final rows = <Map<String, Object?>>[];
  if (!wire._take(0x5d)) {
    do {
      if (rows.length >= limit) throw _invalid;
      final row = wire._object(12, (key) => switch (key) {
        'id' || 'yearId' || 'title' || 'kind' || 'startsOn' || 'endsOn' || 'state' || 'yearLabel' => wire._string(),
        'classId' || 'classLabel' || 'section' => wire._staffClaimOptionalString(),
        'revision' => wire._revision(),
        _ => throw _invalid,
      });
      for (final field in ['classId', 'classLabel', 'section']) {
        if (identical(row[field], _staffClaimNull)) row[field] = null;
      }
      rows.add(row);
    } while (wire._take(0x2c));
    wire._require(0x5d);
  }
  wire._end();
  return rows;
}
_CalendarDraftReplacementSelection? _calendarReplacementSelection(_SchoolCalendarScope scope,
    Map<String, Object?> row, String id, String title, PublishedCalendarKind kind,
    StaffCalendarRegisterState state, DateTime start, DateTime end) {
  final year = _id(row, 'yearId'), yearLabel = _field(row, 'yearLabel', 100);
  final cls = row['classId'] == null ? null : _id(row, 'classId');
  final classLabel = row['classLabel'] == null ? null : _field(row, 'classLabel', 100);
  final section = row['section'] == null ? null : _field(row, 'section', 80);
  if ((cls == null) != (classLabel == null) || (cls == null) != (section == null)) throw _invalid;
  if (cls == null || classLabel == null || section == null || kind != PublishedCalendarKind.event ||
      state != StaffCalendarRegisterState.draft || row['revision'] != 0) {
    return null;
  }
  // Only the explicitly opened manager lane retains exact original provenance.
  return _CalendarDraftReplacementSelection(scope, id, year, cls, title, yearLabel, classLabel, section,
      (_schoolDatePath(start), _schoolDatePath(end)));
}

typedef _CalendarReplacementInterval = (String, String);
typedef _CalendarReplacementProof = ({String school, String original, String year, String cls, String title,
  _CalendarReplacementInterval source, _CalendarReplacementInterval target, String zone, String day,
  String fingerprint, String operation});
typedef _CalendarReplacementReceipt = ({_CalendarReplacementProof proof, String replacement});
enum CalendarDraftReplacementOutcome { notSent, uncertain, recorded, observed }

final class ReviewedCalendarDraftReplacement {
  ReviewedCalendarDraftReplacement._(this._selection, this._proof, this._token, this._epoch);
  _CalendarDraftReplacementSelection? _selection;
  _CalendarReplacementProof? _proof;
  String? _token;
  final Object _epoch;
  Object? _owner;
  bool _used = false;
  String get title => _proof?.title ?? '';
  String get classLabel => _selection?.classLabel ?? '';
  String get section => _selection?.section ?? '';
  String get yearLabel => _selection?.yearLabel ?? '';
  String get sourceStart => _proof?.source.$1 ?? '';
  String get sourceEnd => _proof?.source.$2 ?? '';
  String get targetStart => _proof?.target.$1 ?? '';
  String get targetEnd => _proof?.target.$2 ?? '';
  String get reviewedSchoolDay => _proof?.day ?? '';
  String get timezone => _proof?.zone ?? '';
  void forget() { _selection = null; _proof = null; _token = null; }
}

final class _CalendarReplacementFence {
  _CalendarReplacementFence(this.generation);
  final int generation;
  final salt = (Random.secure().nextInt(1 << 30), Random.secure().nextInt(1 << 30));
  final epochs = <int, Object>{};
  final pending = <int, Object>{};
  int key(_CalendarDraftReplacementSelection source) => Object.hash(salt, source.scope.$2, source.id);
  Object? epoch(int key) {
    if (epochs.containsKey(key)) return epochs[key];
    if (epochs.length >= 2048) return null;
    return epochs[key] = Object();
  }
  Object? claim(int key, Object before) {
    if (!identical(epochs[key], before) || pending.containsKey(key)) return null;
    final owner = Object();
    pending[key] = owner;
    epochs[key] = Object();
    return owner;
  }
  void finish(int key, Object owner) {
    if (identical(pending[key], owner)) pending.remove(key);
  }
}
final _calendarReplacementFences = Expando<_CalendarReplacementFence>();
final _calendarReplacementUuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-8[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
final _calendarReplacementFp = RegExp(r'^[0-9a-f]{64}$');

_CalendarReplacementInterval _calendarReplacementDates(String starts, String ends) {
  final from = _date({'date': starts}, 'date'), to = _date({'date': ends}, 'date');
  if (to.isBefore(from) || to.difference(from).inDays > 366) throw _invalidDate;
  return (_schoolDatePath(from), _schoolDatePath(to));
}
_CalendarReplacementInterval _readCalendarReplacementDates(_StaffCategoryWire wire) {
  final row = wire._object(2, (_) => wire._string());
  return _calendarReplacementDates(_field(row, 'startsOn', 10), _field(row, 'endsOn', 10));
}
_CalendarReplacementReceipt _calendarReplacementWire(String raw, {required bool receipt}) {
  final wire = _StaffCategoryWire(raw);
  final row = wire._object(receipt ? 10 : 9, (key) => switch (key) {
    'scope' => wire._object(4, (_) => wire._string()),
    'source' || 'target' => _readCalendarReplacementDates(wire),
    'schoolId' || 'originalId' || 'reviewedTimezone' || 'reviewedSchoolDay' || 'fingerprint' || 'operationId' => wire._string(),
    'replacementId' when receipt => wire._string(),
    _ => throw _invalid,
  });
  wire._end();
  final scope = row['scope'];
  if (scope is! Map<String, Object?> || scope['kind'] != 'EVENT') throw _invalid;
  final source = row['source'], target = row['target'];
  if (source is! _CalendarReplacementInterval || target is! _CalendarReplacementInterval) throw _invalid;
  final zone = _field(row, 'reviewedTimezone', 64), fp = _field(row, 'fingerprint', 64), operation = _id(row, 'operationId');
  final day = _schoolDatePath(_date(row, 'reviewedSchoolDay'));
  final replacement = receipt ? _id(row, 'replacementId') : '';
  if (_transportZoneLabel.stringMatch(zone) != zone || _calendarReplacementFp.stringMatch(fp) != fp ||
      _calendarReplacementUuid.stringMatch(operation) != operation ||
      (receipt && _calendarReplacementUuid.stringMatch(replacement) != replacement) ||
      source.$1.compareTo(day) <= 0 || target.$1.compareTo(day) <= 0 || source == target) {
    throw _invalid;
  }
  return (proof: (school: _id(row, 'schoolId'), original: _id(row, 'originalId'),
      year: _id(scope, 'yearId'), cls: _id(scope, 'classId'), title: _field(scope, 'title', 120),
      source: source, target: target, zone: zone, day: day, fingerprint: fp, operation: operation),
    replacement: replacement);
}
bool _calendarReplacementPrivate(Headers headers) {
  if (!_staffFollowupPrivateReceipt(headers)) return false;
  List<String> values(String name) => headers.map.entries.where((e) => e.key.toLowerCase() == name)
      .expand((e) => e.value).toList(growable: false);
  final directives = values('cache-control').expand((v) => v.split(',')).map((v) => v.trim().toLowerCase()).toList(growable: false);
  final age = values('age'), encoding = values('content-encoding'), length = values('content-length');
  return values('cache-control').length == 1 && directives.toSet().length == directives.length &&
      (age.isEmpty || (age.length == 1 && age.single.trim() == '0')) &&
      (encoding.isEmpty || (encoding.length == 1 && const {'identity', 'gzip'}.contains(encoding.single.trim().toLowerCase()))) &&
      (length.isEmpty || (length.length == 1 && RegExp(r'^(0|[1-9][0-9]{0,15})$').hasMatch(length.single.trim())));
}

extension ReviewedCalendarDraftReplacementDirectory on SchoolDirectory {
  _CalendarReplacementFence _calendarReplacementFence() {
    var fence = _calendarReplacementFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _CalendarReplacementFence(_session.generation);
      _calendarReplacementFences[this] = fence;
    }
    return fence;
  }
  void _requireCalendarReplacement(SchoolMembership school, _CalendarDraftReplacementSelection selection, CancelToken cancel) {
    if (cancel.isCancelled) throw _unavailable;
    if (!school.permissions.contains('calendar.manage') || _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended || selection.scope != _calendarScope(school, selection.scope.$5)) {
      throw _forbidden;
    }
  }
  Future<AccessLease> _calendarReplacementLease(SchoolMembership school, _CalendarDraftReplacementSelection selection,
      String token, CancelToken cancel) async {
    _requireCalendarReplacement(school, selection, cancel);
    final lease = await _session.access();
    _requireCalendarReplacement(school, selection, cancel);
    if (!_session.isCurrent(lease) || lease.token != token) throw _signedOut;
    return lease;
  }
  Future<void> _proveCalendarReplacement(SchoolMembership school, _CalendarDraftReplacementSelection selection,
      String token, CancelToken cancel) async {
    await _calendarReplacementLease(school, selection, token, cancel);
    final members = await _readMemberships(cancel: cancel, retryUnauthorized: false,
        requireCompleteResponse: true, exactPrivateJson: true);
    await _calendarReplacementLease(school, selection, token, cancel);
    final exact = members.where((m) => m.id == school.id);
    if (exact.length != 1 || !exact.single.permissions.contains('calendar.manage')) throw _forbidden;
  }
  bool canReviewCalendarDraftReplacement(SchoolMembership school, StaffCalendarRegisterItem row) {
    final selection = row._replacement;
    if (selection == null || !school.permissions.contains('calendar.manage') || _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended || selection.scope != _calendarScope(school, selection.scope.$5)) {
      return false;
    }
    final fence = _calendarReplacementFence();
    return !fence.pending.containsKey(fence.key(selection));
  }
  String _calendarReplacementRoot(SchoolMembership school, _CalendarDraftReplacementSelection selection) =>
      '/api/v1/schools/${school.id}/calendar-events/${selection.id}';
  Future<String> _calendarReplacementRequest(SchoolMembership school, _CalendarDraftReplacementSelection selection,
      String token, CancelToken request, String path, {Map<String, Object?>? query, Map<String, Object?>? body,
      bool permitCreated = false, void Function()? onSend}) async {
    final lease = await _calendarReplacementLease(school, selection, token, request);
    void live() {
      _requireCalendarReplacement(school, selection, request);
      if (!_session.isCurrent(lease)) throw _signedOut;
    }
    live();
    onSend?.call();
    final Response<ResponseBody> response;
    try {
      response = await _dio.request<ResponseBody>(path, queryParameters: query, data: body, cancelToken: request,
        options: Options(method: body == null ? 'GET' : 'POST', followRedirects: false,
          responseType: ResponseType.stream, receiveDataWhenStatusError: false,
          validateStatus: (status) => status == 200 || (permitCreated && status == 201),
          contentType: body == null ? null : Headers.jsonContentType,
          headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json', 'Cache-Control': 'no-store'}));
    } on DioException catch (error) {
      live();
      throw switch (error.response?.statusCode) { 401 => _signedOut, 403 || 404 => _forbidden, _ => _unavailable };
    }
    live();
    final reply = response.data;
    if (reply == null || !_calendarReplacementPrivate(response.headers)) {
      request.cancel();
      throw _invalid;
    }
    final raw = await readBoundedUtf8Body(reply.stream, maxBytes: 8192, ensureCurrent: live, abort: request.cancel);
    final length = response.headers.value('content-length'), encoding = response.headers.value('content-encoding')?.trim().toLowerCase();
    if (length != null && (encoding == null || encoding == 'identity') && int.tryParse(length.trim()) != utf8.encode(raw).length) {
      throw _invalid;
    }
    await _calendarReplacementLease(school, selection, token, request);
    return raw;
  }
  Future<_CalendarReplacementProof> _reviewCalendarReplacement(SchoolMembership school, _CalendarDraftReplacementSelection selection,
      _CalendarReplacementInterval target, String token, CancelToken request) async {
    await _proveCalendarReplacement(school, selection, token, request);
    final raw = await _calendarReplacementRequest(school, selection, token, request,
      '${_calendarReplacementRoot(school, selection)}/replacement-review',
      body: {'targetStartsOn': target.$1, 'targetEndsOn': target.$2});
    final proof = _calendarReplacementWire(raw, receipt: false).proof;
    if (proof.school != school.id || proof.original != selection.id || proof.year != selection.year ||
        proof.cls != selection.cls || proof.title != selection.title || proof.source != selection.source || proof.target != target) {
      throw _invalid;
    }
    await _proveCalendarReplacement(school, selection, token, request);
    return proof;
  }
  Future<ReviewedCalendarDraftReplacement> prepareCalendarDraftReplacement(SchoolMembership school, StaffCalendarRegisterItem row,
      String targetStart, String targetEnd, {required CancelToken cancel}) async {
    final selection = row._replacement;
    if (selection == null || !canReviewCalendarDraftReplacement(school, row)) throw _forbidden;
    final target = _calendarReplacementDates(targetStart, targetEnd);
    if (target == selection.source) throw _invalidDate;
    final lease = await _session.access(), fence = _calendarReplacementFence(), key = fence.key(selection), epoch = fence.epoch(key);
    if (epoch == null || fence.pending.containsKey(key)) throw _forbidden;
    final proof = await _withStaffFollowupTransport(cancel,
        (request) => _reviewCalendarReplacement(school, selection, target, lease.token, request));
    await _calendarReplacementLease(school, selection, lease.token, cancel);
    if (!identical(fence.epoch(key), epoch) || fence.pending.containsKey(key)) throw _forbidden;
    return ReviewedCalendarDraftReplacement._(selection, proof, lease.token, epoch);
  }
  Map<String, Object?> _calendarReplacementInput(_CalendarReplacementProof proof, {required bool receipt}) => {
    'targetStartsOn': proof.target.$1, 'targetEndsOn': proof.target.$2, 'reviewedTimezone': proof.zone,
    'reviewedSchoolDay': proof.day, 'expectedFingerprint': proof.fingerprint,
    if (!receipt) 'operationId': proof.operation,
  };
  String _validateCalendarReplacementReceipt(String raw, _CalendarReplacementProof proof) {
    final receipt = _calendarReplacementWire(raw, receipt: true);
    if (receipt.proof != proof || receipt.replacement == proof.original || receipt.replacement == proof.operation) throw _invalid;
    return receipt.replacement;
  }
  Future<String> _exactCalendarReplacementReceipt(SchoolMembership school, _CalendarDraftReplacementSelection selection,
      _CalendarReplacementProof proof, String token, CancelToken request) async {
    await _proveCalendarReplacement(school, selection, token, request);
    final raw = await _calendarReplacementRequest(school, selection, token, request,
      '${_calendarReplacementRoot(school, selection)}/replacement-receipt/${proof.operation}',
      query: _calendarReplacementInput(proof, receipt: true));
    final replacement = _validateCalendarReplacementReceipt(raw, proof);
    await _proveCalendarReplacement(school, selection, token, request);
    return replacement;
  }
  Future<CalendarDraftReplacementOutcome> confirmCalendarDraftReplacement(SchoolMembership school,
      ReviewedCalendarDraftReplacement review, {required CancelToken cancel}) async {
    final selection = review._selection, proof = review._proof, token = review._token;
    if (selection == null || proof == null || token == null || review._used) return CalendarDraftReplacementOutcome.notSent;
    var sent = false;
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        if (await _reviewCalendarReplacement(school, selection, proof.target, token, request) != proof) {
          return CalendarDraftReplacementOutcome.notSent;
        }
        final fence = _calendarReplacementFence(), key = fence.key(selection);
        final raw = await _calendarReplacementRequest(school, selection, token, request,
          '${_calendarReplacementRoot(school, selection)}/reviewed-replacement',
          body: _calendarReplacementInput(proof, receipt: false), permitCreated: true, onSend: () {
            _requireCalendarReplacement(school, selection, cancel);
            if (review._used || review._proof != proof) throw _forbidden;
            final owner = fence.claim(key, review._epoch);
            if (owner == null) throw _forbidden;
            review._owner = owner;
            review._used = true;
            sent = true;
          });
        final replacement = _validateCalendarReplacementReceipt(raw, proof);
        final fresh = await _exactCalendarReplacementReceipt(school, selection, proof, token, request);
        await _calendarReplacementLease(school, selection, token, cancel);
        if (fresh != replacement) throw _invalid;
        fence.finish(key, review._owner!);
        return CalendarDraftReplacementOutcome.recorded;
      });
    } catch (_) {
      return sent ? CalendarDraftReplacementOutcome.uncertain : CalendarDraftReplacementOutcome.notSent;
    }
  }
  Future<CalendarDraftReplacementOutcome> checkCalendarDraftReplacement(SchoolMembership school,
      ReviewedCalendarDraftReplacement review, {required CancelToken cancel}) async {
    final selection = review._selection, proof = review._proof, token = review._token, owner = review._owner;
    if (selection == null || proof == null || token == null || owner == null) return CalendarDraftReplacementOutcome.uncertain;
    try {
      await _withStaffFollowupTransport(cancel, (request) => _exactCalendarReplacementReceipt(school, selection, proof, token, request));
      await _calendarReplacementLease(school, selection, token, cancel);
      if (review._proof != proof) return CalendarDraftReplacementOutcome.uncertain;
      final fence = _calendarReplacementFence();
      fence.finish(fence.key(selection), owner);
      return CalendarDraftReplacementOutcome.observed;
    } catch (_) {
      return CalendarDraftReplacementOutcome.uncertain;
    }
  }
}


/// A selected staff calendar row can be checked without scanning a page or
/// exposing a raw event ID. A changed row is not returned as the old selection.
typedef _StaffCalendarEventBasis = ({
  String id,String year,String? cls,String title,PublishedCalendarKind kind,
  StaffCalendarRegisterState state,DateTime starts,DateTime ends,int revision,
  String yearLabel,String? classLabel,String? section,
});
final class _StaffCalendarEventSelection {
  const _StaffCalendarEventSelection(this.scope,this.basis);
  final _SchoolCalendarScope scope;
  final _StaffCalendarEventBasis basis;
}
final class StaffCalendarEventObservation {
  StaffCalendarEventObservation._(_StaffCalendarEventBasis row)
    :title=row.title,kind=row.kind,state=row.state,startsOn=row.starts,endsOn=row.ends,
     revision=row.revision,yearLabel=row.yearLabel,classLabel=row.classLabel,section=row.section;
  final String title,yearLabel;
  final PublishedCalendarKind kind;
  final StaffCalendarRegisterState state;
  final DateTime startsOn,endsOn;
  final int revision;
  final String? classLabel,section;
}
_StaffCalendarEventBasis _staffCalendarEventBasis(Map<String,Object?> row) {
  final id=_comparisonId(row['id']),year=_comparisonId(row['yearId']);
  final cls=row['classId']==null?null:_comparisonId(row['classId']);
  final title=_managedTimetableText(row['title'],120),yearLabel=_managedTimetableText(row['yearLabel'],100);
  final classLabel=row['classLabel']==null?null:_managedTimetableText(row['classLabel'],100);
  final section=row['section']==null?null:_managedTimetableText(row['section'],80);
  if((cls==null)!=(classLabel==null)||(cls==null)!=(section==null)) throw _invalid;
  final starts=_date(row,'startsOn'),ends=_date(row,'endsOn');
  if(row['startsOn']!=_schoolDatePath(starts)||row['endsOn']!=_schoolDatePath(ends)||
      starts.year<1900||ends.isBefore(starts)||ends.difference(starts).inDays>366) {
    throw _invalid;
  }
  final revision=row['revision'];
  if(revision is! int||revision<0||revision>9007199254740991) throw _invalid;
  final kind=switch(row['kind']){
    'EVENT'=>PublishedCalendarKind.event,'CLOSURE'=>PublishedCalendarKind.closure,_=>throw _invalid,
  };
  final state=switch(row['state']){
    'DRAFT'=>StaffCalendarRegisterState.draft,'PUBLISHED'=>StaffCalendarRegisterState.published,
    'CANCELLED'=>StaffCalendarRegisterState.cancelled,_=>throw _invalid,
  };
  return (id:id,year:year,cls:cls,title:title,kind:kind,state:state,starts:starts,ends:ends,
    revision:revision,yearLabel:yearLabel,classLabel:classLabel,section:section);
}
_StaffCalendarEventSelection? _tryStaffCalendarEventSelection(_SchoolCalendarScope scope,
    Map<String,Object?>? row) {
  if(row==null) return null;
  try{return _StaffCalendarEventSelection(scope,_staffCalendarEventBasis(row));}
  on DirectoryFailure{return null;}
  on FormatException{return null;}
}
_StaffCalendarEventBasis _staffCalendarPointWire(String raw) {
  final wire=_StaffCategoryWire(raw);
  final row=wire._object(12,(key)=>switch(key){
    'id'||'yearId'||'title'||'kind'||'startsOn'||'endsOn'||'state'||'yearLabel'=>wire._string(),
    'classId'||'classLabel'||'section'=>wire._staffClaimOptionalString(),
    'revision'=>wire._revision(),_=>throw _invalid,
  });
  wire._end();
  for(final field in ['classId','classLabel','section']){
    if(identical(row[field],_staffClaimNull)) row[field]=null;
  }
  return _staffCalendarEventBasis(row);
}

extension StaffCalendarEventPointDirectory on SchoolDirectory {
  bool canCheckStaffCalendarEvent(SchoolMembership school,StaffCalendarRegisterItem item) {
    final selected=item._point;
    return selected!=null&&school.canReadStaffCalendarRegister&&
      _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
      selected.scope==_calendarScope(school,selected.scope.$5);
  }
  Future<StaffCalendarEventObservation> checkStaffCalendarEvent(SchoolMembership school,
      StaffCalendarRegisterItem item,{required CancelToken cancel}) =>
    _withStaffFollowupTransport(cancel,(request)async{
      final selected=item._point;
      if(selected==null||!canCheckStaffCalendarEvent(school,item)) throw _forbidden;
      final AccessLease lease;
      try{lease=await _session.access();}
      on NoWorkspaceSession {throw _signedOut;}
      void current(){
        if(cancel.isCancelled||request.isCancelled||!_session.isCurrent(lease)) throw _signedOut;
        if(!canCheckStaffCalendarEvent(school,item)||!identical(item._point,selected)) throw _forbidden;
      }
      Future<void> live()async{
        current();
        try{if((await _session.access()).token!=lease.token)throw _signedOut;}
        on NoWorkspaceSession {throw _signedOut;}
        current();
      }
      Future<void> prove()async{
        await live();
        final members=await _readMemberships(cancel:request,retryUnauthorized:false,
          requireCompleteResponse:true,exactPrivateJson:true);
        await live();
        final exact=members.where((m)=>m.id==school.id);
        if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
            exact.length!=1||!exact.single.canReadStaffCalendarRegister||
            exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName) {
          throw _forbidden;
        }
      }
      await prove();
      ResponseBody? remaining;
      final String raw;
      try{
        await live();
        // The exact native point checks current enabled calendar module and
        // current existing calendar.read OR manage before and after its row read.
        final reply=await _dio.get<ResponseBody>(
          '/api/v1/schools/${school.id}/calendar-events/${selected.basis.id}',
          cancelToken:request,options:Options(responseType:ResponseType.stream,
            followRedirects:false,receiveDataWhenStatusError:false,validateStatus:(status)=>status==200,
            headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
        remaining=reply.data;
        await live();
        final body=remaining,envelope=_managedPlacementEnvelope(reply.headers);
        if(body==null||reply.statusCode!=200) throw _invalid;
        remaining=null;
        raw=await readBoundedUtf8Body(body.stream,maxBytes:4096,ensureCurrent:current,abort:request.cancel);
        if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length) {
          throw _invalid;
        }
        await live();
      }on DioException catch(error){
        await live();
        throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
      }on FormatException {throw _invalid;}
      finally {
        final body=remaining;
        if(body!=null) {await body.stream.listen((_){}).cancel();}
      }
      final _StaffCalendarEventBasis observed;
      try {observed=_staffCalendarPointWire(raw);}
      on FormatException {throw _invalid;}
      await prove();
      await live();
      if(observed!=selected.basis) throw _forbidden;
      return StaffCalendarEventObservation._(observed);
    });
}
