part of 'school_directory.dart';

typedef _StaffTimeScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);

class StaffTimeWindow {
  const StaffTimeWindow._(this._scope, this.schoolToday, this.timezone);
  final _StaffTimeScope _scope;
  final DateTime schoolToday;
  final String timezone;
  DateTime get earliest => schoolToday.subtract(const Duration(days: 30));
  String get todayInput => _schoolDatePath(schoolToday);

  bool _contains(DateTime date) =>
      !date.isBefore(earliest) && !date.isAfter(schoolToday);

  bool _same(StaffTimeWindow other) =>
      _scope == other._scope &&
      schoolToday == other.schoolToday &&
      timezone == other.timezone;
}

class StaffTimeDate {
  const StaffTimeDate._(this._window, this.day);
  final StaffTimeWindow _window;
  StaffTimeWindow get window => _window;
  final DateTime day;
  bool get isToday => day == _window.schoolToday;

  static StaffTimeDate today(StaffTimeWindow window) =>
      StaffTimeDate._(window, window.schoolToday);

  static StaffTimeDate? review(StaffTimeWindow window, String raw) {
    try {
      final day = _date({'day': raw.trim()}, 'day');
      return window._contains(day) ? StaffTimeDate._(window, day) : null;
    } on DirectoryFailure {
      return null;
    }
  }
}

String _staffTimeZone(Map<String, Object?> row) {
  final zone = _field(row, 'timezone', 64);
  if (_transportZoneLabel.stringMatch(zone) != zone) throw _invalid;
  return zone;
}

List<StaffTimeDate> _parseRecordedStaffTimeDays(
  Object? raw,
  StaffTimeWindow window,
) {
  if (raw is! String) throw _invalid;
  final keys = <String>{};
  var previous = '';
  var depth = 0;
  for (final match in releasedResultJsonToken.allMatches(raw)) {
    final token = match[0]!;
    if (token == '{' || token == '[') {
      if (++depth > 2) throw _invalid;
    } else if (token == '}' || token == ']') {
      if (--depth < 0) throw _invalid;
    } else if (token == ':') {
      if (depth != 1 ||
          !previous.startsWith('"') ||
          !keys.add(jsonDecode(previous) as String)) {
        throw _invalid;
      }
    }
    previous = token;
  }
  if (depth != 0 || keys.length != 2) throw _invalid;
  final value = jsonDecode(raw);
  if (value is! Map<String, Object?> ||
      value.length != 2 ||
      _date(value, 'schoolToday') != window.schoolToday ||
      value['days'] is! List<Object?>) {
    throw _invalid;
  }
  final recorded = value['days']! as List<Object?>;
  if (recorded.length > 31) throw _invalid;
  final dates = <StaffTimeDate>[];
  for (final rawDay in recorded) {
    final day = _date({'day': rawDay}, 'day');
    if (!window._contains(day) ||
        (dates.isNotEmpty && !day.isBefore(dates.last.day))) {
      throw _invalid;
    }
    dates.add(StaffTimeDate._(window, day));
  }
  return List.unmodifiable(dates);
}

class StaffTimeEntry {
  const StaffTimeEntry._(
    this._key,
    this.timezone,
    this.checkedInAt,
    this.checkedOutAt,
  );

  final String _key;
  final String timezone;
  final DateTime checkedInAt;
  final DateTime? checkedOutAt;
  bool get closed => checkedOutAt != null;

  static StaffTimeEntry _parse(StaffTimeDate date, Map<String, Object?> row) {
    if (row.length != 6 ||
        !row.containsKey('checkedOutAt') ||
        _date(row, 'day') != date.day) {
      throw _invalid;
    }
    final start = _directoryInstant(row, 'checkedInAt').toUtc();
    final end = row['checkedOutAt'] == null
        ? null
        : _directoryInstant(row, 'checkedOutAt').toUtc();
    // Reject an instant impossible for this day in any valid offset,
    // without pretending to know the historical zone's rules.
    final earliest = date.day.subtract(const Duration(hours: 18));
    final latest = date.day.add(const Duration(days: 1, hours: 18));
    bool possible(DateTime instant) =>
        !instant.isBefore(earliest) && instant.isBefore(latest);
    if (row['state'] != (end == null ? 'OPEN' : 'CLOSED') ||
        !possible(start) ||
        (end != null && (!possible(end) || end.isBefore(start)))) {
      throw _invalid;
    }
    return StaffTimeEntry._(_id(row), _staffTimeZone(row), start, end);
  }

  bool _same(StaffTimeEntry other) =>
      _key == other._key &&
      timezone == other.timezone &&
      checkedInAt == other.checkedInAt &&
      checkedOutAt == other.checkedOutAt;
}

class OwnStaffTimeView {
  const OwnStaffTimeView._(this.date, this.entry);
  final StaffTimeDate date;
  final StaffTimeEntry? entry;
  String get currentZone => date._window.timezone;

  bool get canCheckIn => date.isToday && entry == null;
  bool get canCheckOut =>
      date.isToday &&
      entry != null &&
      !entry!.closed &&
      entry!.timezone == currentZone;

  bool _same(OwnStaffTimeView other) =>
      date._window._same(other.date._window) &&
      date.day == other.date.day &&
      (entry == null
          ? other.entry == null
          : other.entry != null && entry!._same(other.entry!));
}

enum StaffTimeAction {
  checkIn('check-in', 'CHECK_IN', 'check in'),
  checkOut('check-out', 'CHECK_OUT', 'check out');

  const StaffTimeAction(this._path, this._wire, this.label);
  final String _path;
  final String _wire;
  final String label;
}

class ReviewedStaffTime {
  ReviewedStaffTime._(this.view, this.action, this._operation);
  final OwnStaffTimeView view;
  final StaffTimeAction action;
  final String _operation;
  bool _claimed = false;

  static ReviewedStaffTime? review(
    OwnStaffTimeView view,
    StaffTimeAction action,
  ) {
    if (action == StaffTimeAction.checkIn
        ? !view.canCheckIn
        : !view.canCheckOut) {
      return null;
    }
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return ReviewedStaffTime._(
      view,
      action,
      '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}',
    );
  }
}

class _StaffTimeReceipt {
  const _StaffTimeReceipt(this.key, this.when);
  final String key;
  final DateTime when;
}

enum StaffTimeIssue implements Exception { stale, denied, notSent, unconfirmed }

class StaffTimeUnconfirmed implements Exception {
  StaffTimeUnconfirmed._(this._review);
  final ReviewedStaffTime _review;
  bool _resolved = false;
}

class StaffTimeRetry {
  StaffTimeRetry._(this._review);
  final ReviewedStaffTime _review;
  StaffTimeAction get action => _review.action;
  StaffTimeDate get date => _review.view.date;
  bool _claimed = false;
}

class StaffTimeRecheck {
  const StaffTimeRecheck._(this.current, this.retry);
  final OwnStaffTimeView current;
  final StaffTimeRetry? retry;
}

extension OwnStaffTimeDirectory on SchoolDirectory {
  _StaffTimeScope _staffTimeScope(SchoolMembership school) => (
    _staffTimeAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  String _staffTimeRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/my-staff-time';

  String _staffTimeDay(SchoolMembership school, StaffTimeDate date) =>
      '${_staffTimeRoot(school)}/days/${_schoolDatePath(date.day)}';

  Future<StaffTimeWindow> staffTimeWindow(
    SchoolMembership school, {
    CancelToken? cancel,
  }) async {
    if (!school.canReadOwnStaffTime) throw _forbidden;
    final scope = _staffTimeScope(school);
    final window = await _getObject(
      '${_staffTimeRoot(school)}/capabilities',
      cancel: cancel,
      parse: (row) {
        if (row.length != 3 || row['enabled'] != true) throw _invalid;
        return StaffTimeWindow._(
          scope,
          _date(row, 'schoolToday'),
          _staffTimeZone(row),
        );
      },
    );
    if (scope != _staffTimeScope(school)) throw _forbidden;
    return window;
  }

  Future<List<StaffTimeDate>> recordedStaffTimeDays(
    SchoolMembership school,
    StaffTimeWindow window, {
    required CancelToken cancel,
  }) async {
    if (!school.canReadOwnStaffTime) throw _forbidden;
    void ensureCurrent() {
      if (window._scope != _staffTimeScope(school) ||
          _session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended) {
        throw _signedOut;
      }
      if (cancel.isCancelled) throw _unavailable;
    }

    ensureCurrent();
    final request = CancelToken();
    CancelToken? forward = request;
    unawaited(cancel.whenCancel.then<void>((_) => forward?.cancel()));

    Future<List<StaffTimeDate>> read() async {
      final dates = await _read<List<StaffTimeDate>>(
        '${_staffTimeRoot(school)}/recorded-days',
        cancel: request,
        retryUnauthorized: false,
        rawJsonByteLimit: 1024,
        requireCompleteResponse: true,
        requirePrivateNoStore: true,
        requireExactUtf8JsonMediaType: true,
        parse: (raw) => _parseRecordedStaffTimeDays(raw, window),
      );
      ensureCurrent();
      // The exact list has no timezone field. Recheck the same native
      // capabilities (effective grant, date and zone) before showing it.
      await _reproveStaffTimeDate(school, StaffTimeDate.today(window), request);
      ensureCurrent();
      return dates;
    }

    try {
      return await read().timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          request.cancel();
          throw _unavailable;
        },
      );
    } finally {
      forward = null;
      if (!request.isCancelled) request.cancel();
    }
  }

  Future<void> _reproveStaffTimeDate(
    SchoolMembership school,
    StaffTimeDate date,
    CancelToken? cancel,
  ) async {
    final before = date._window;
    if (before._scope != _staffTimeScope(school)) throw _forbidden;
    final fresh = await staffTimeWindow(school, cancel: cancel);
    if (!before._same(fresh) || !fresh._contains(date.day)) throw _invalidDate;
  }

  Future<OwnStaffTimeView> ownStaffTime(
    SchoolMembership school,
    StaffTimeDate date, {
    CancelToken? cancel,
  }) async {
    await _reproveStaffTimeDate(school, date, cancel);
    final day = await _read<StaffTimeEntry?>(
      _staffTimeDay(school, date),
      cancel: cancel,
      onNotFound: () => null,
      parse: (data) {
        if (data is! Map<String, Object?>) throw _invalid;
        return StaffTimeEntry._parse(date, data);
      },
    );
    await _reproveStaffTimeDate(school, date, cancel);
    return OwnStaffTimeView._(date, day);
  }

  Future<OwnStaffTimeView> sendStaffTime(
    SchoolMembership school,
    ReviewedStaffTime review, {
    required CancelToken cancel,
  }) {
    if (review._claimed) return Future.error(StaffTimeIssue.denied);
    review._claimed = true;
    return _dispatchStaffTime(school, review, cancel, initial: true);
  }

  Future<StaffTimeRecheck> recheckStaffTime(
    SchoolMembership school,
    StaffTimeUnconfirmed uncertain, {
    required CancelToken cancel,
  }) async {
    if (uncertain._resolved) throw _forbidden;
    final review = uncertain._review;
    final current = await ownStaffTime(
      school,
      review.view.date,
      cancel: cancel,
    );
    if (uncertain._resolved) throw _forbidden;
    uncertain._resolved = true;
    return StaffTimeRecheck._(
      current,
      current._same(review.view) ? StaffTimeRetry._(review) : null,
    );
  }

  Future<OwnStaffTimeView> retryStaffTime(
    SchoolMembership school,
    StaffTimeRetry retry, {
    required CancelToken cancel,
  }) {
    if (retry._claimed) return Future.error(StaffTimeIssue.denied);
    retry._claimed = true;
    return _dispatchStaffTime(school, retry._review, cancel, initial: false);
  }

  Future<OwnStaffTimeView> _dispatchStaffTime(
    SchoolMembership school,
    ReviewedStaffTime review,
    CancelToken cancel, {
    required bool initial,
  }) async {
    final prior = review.view;
    final date = prior.date;
    final scope = date._window._scope;
    if (!date.isToday || scope != _staffTimeScope(school)) {
      throw StaffTimeIssue.denied;
    }

    final OwnStaffTimeView fresh;
    final AccessLease lease;
    try {
      fresh = await ownStaffTime(school, date, cancel: cancel);
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw StaffTimeIssue.denied;
    } on DirectoryFailure catch (error) {
      throw switch (error.kind) {
        DirectoryFailureKind.forbidden ||
        DirectoryFailureKind.signInRequired => StaffTimeIssue.denied,
        DirectoryFailureKind.invalidDate => StaffTimeIssue.stale,
        _ => StaffTimeIssue.notSent,
      };
    } catch (_) {
      throw StaffTimeIssue.notSent;
    }

    bool current() =>
        !cancel.isCancelled &&
        scope == _staffTimeScope(school) &&
        _session.isCurrent(lease);
    if (!current()) throw StaffTimeIssue.denied;
    if (!fresh._same(prior) ||
        (review.action == StaffTimeAction.checkIn
            ? !fresh.canCheckIn
            : !fresh.canCheckOut)) {
      throw StaffTimeIssue.stale;
    }

    final _StaffTimeReceipt receipt;
    final ambiguous = initial
        ? StaffTimeUnconfirmed._(review)
        : StaffTimeIssue.unconfirmed;
    try {
      final response = await _dio.put<Object?>(
        '${_staffTimeDay(school, date)}/${review.action._path}',
        data: {'operationId': review._operation},
        cancelToken: cancel,
        options: Options(
          followRedirects: false,
          contentType: Headers.jsonContentType,
          validateStatus: (code) => code == 200 || code == 201,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      if (!current()) throw StaffTimeIssue.denied;
      final row = response.data;
      if (row is! Map<String, Object?> ||
          row.length != 5 ||
          _id(row, 'operationId') != review._operation ||
          _date(row, 'day') != date.day ||
          row['action'] != review.action._wire) {
        throw _invalid;
      }
      final key = _id(row);
      final when = _directoryInstant(row, 'occurredAt').toUtc();
      if (review.action == StaffTimeAction.checkOut &&
          (prior.entry!._key != key ||
              when.isBefore(prior.entry!.checkedInAt))) {
        throw _invalid;
      }
      receipt = _StaffTimeReceipt(key, when);
    } on DioException catch (error) {
      if (!current()) throw StaffTimeIssue.denied;
      throw switch (error.response?.statusCode) {
        400 || 409 => StaffTimeIssue.stale,
        401 || 403 || 404 => StaffTimeIssue.denied,
        _ => ambiguous,
      };
    } catch (_) {
      if (!current()) throw StaffTimeIssue.denied;
      throw ambiguous;
    }

    // A receipt confirms a historical punch, but display only the separate exact
    // current entry. Once a receipt is valid we never offer a duplicate send.
    try {
      final updated = await ownStaffTime(school, date, cancel: cancel);
      final row = updated.entry;
      if (!current() ||
          row == null ||
          row._key != receipt.key ||
          row.timezone != prior.currentZone ||
          (review.action == StaffTimeAction.checkIn
              ? row.checkedInAt != receipt.when
              : row.checkedOutAt != receipt.when ||
                    row.checkedInAt != prior.entry!.checkedInAt)) {
        throw _invalid;
      }
      return updated;
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        throw StaffTimeIssue.denied;
      }
      throw StaffTimeIssue.unconfirmed;
    } catch (_) {
      throw StaffTimeIssue.unconfirmed;
    }
  }
}
