part of 'school_directory.dart';

typedef _StaffFollowupScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);
const _followupPageSize = 30;

enum StaffFollowupKind {
  equipment('CHECK_SHARED_EQUIPMENT', 'Check shared equipment'),
  materials('PREPARE_SHARED_MATERIALS', 'Prepare shared materials'),
  room('REVIEW_ROOM_SETUP', 'Review room setup'),
  supplies('REVIEW_SUPPLY_LEVEL', 'Review supply level'),
  returned('CHECK_RESOURCE_RETURN', 'Check resource return');

  const StaffFollowupKind(this._wire, this.label);
  final String _wire;
  final String label;

  static StaffFollowupKind _parse(Object? raw) =>
      values.where((entry) => entry._wire == raw).firstOrNull ??
      (throw _invalid);
}

enum StaffFollowupState {
  open('OPEN', 'Open', 1),
  completed('COMPLETED', 'Completed', 2),
  dismissed('DISMISSED', 'Dismissed', 2);

  const StaffFollowupState(this._wire, this.label, this._revision);
  final String _wire;
  final String label;
  final int _revision;

  static StaffFollowupState _parse(Object? raw) =>
      values.where((entry) => entry._wire == raw).firstOrNull ??
      (throw _invalid);
}

enum StaffFollowupPriority {
  normal('Normal'),
  high('High');

  const StaffFollowupPriority(this.label);
  final String label;

  static StaffFollowupPriority _parse(Object? raw) => switch (raw) {
    'NORMAL' => normal,
    'HIGH' => high,
    _ => throw _invalid,
  };
}

class StaffFollowupRecord {
  const StaffFollowupRecord._(
    this._scope,
    this._key,
    this.kind,
    this.priority,
    this.dueOn,
    this.recordedZone,
    this.state,
  );
  final _StaffFollowupScope _scope;
  final String _key;
  final StaffFollowupKind kind;
  final StaffFollowupPriority priority;
  final DateTime dueOn;
  final String recordedZone;
  final StaffFollowupState state;

  static StaffFollowupRecord _parse(
    _StaffFollowupScope scope,
    Map<String, Object?> json,
  ) {
    if (json.length != 7) throw _invalid;
    final state = StaffFollowupState._parse(json['state']);
    if (json['revision'] is! int || json['revision'] != state._revision) {
      throw _invalid;
    }
    return StaffFollowupRecord._(
      scope,
      _id(json),
      StaffFollowupKind._parse(json['kind']),
      StaffFollowupPriority._parse(json['priority']),
      _date(json, 'dueOn'),
      _staffTimeZone(json),
      state,
    );
  }
}

class StaffFollowupCursor {
  const StaffFollowupCursor._(this._scope, this._filter, this._day, this._key);

  final _StaffFollowupScope _scope;
  final StaffFollowupState? _filter;
  final DateTime _day;
  final String _key;
}

class StaffFollowupPage {
  const StaffFollowupPage._(this.records, this.next);
  final List<StaffFollowupRecord> records;
  final StaffFollowupCursor? next;
}

/// Current school-local limits, bound to one workspace and pane lifetime.
final class StaffFollowupCreateWindow {
  const StaffFollowupCreateWindow._(
    this._scope,
    this._lifetime,
    this.schoolToday,
    this.latestDueOn,
    this.timezone,
  );
  final _StaffFollowupScope _scope;
  final CancelToken _lifetime;
  final DateTime schoolToday;
  final DateTime latestDueOn;
  final String timezone;

  bool _sameClock(StaffFollowupCreateWindow actual) =>
      schoolToday == actual.schoolToday &&
      latestDueOn == actual.latestDueOn &&
      timezone == actual.timezone;
}

enum _StaffFollowupSendStage { reviewed, busy, unknown, known, consumed }

/// An opaque, in-memory review. The original destination and request are
/// immutable. Only the attempt stage and an unconfirmed exact candidate vary.
final class ReviewedStaffFollowupCreate {
  ReviewedStaffFollowupCreate._(
    this.window,
    this.kind,
    this.priority,
    this.dueOn,
  ) : _operation = _newReviewedOperation() {
    final pending = WeakReference(this);
    window._lifetime.whenCancel.then<void>((_) => pending.target?._consume());
  }

  final StaffFollowupCreateWindow window;
  final StaffFollowupKind kind;
  final StaffFollowupPriority priority;
  final DateTime dueOn;
  final String _operation;
  var _stage = _StaffFollowupSendStage.reviewed;
  _StaffFollowupCreateCandidate? _candidate;

  void _consume() {
    _candidate = null;
    _stage = _StaffFollowupSendStage.consumed;
  }

  static ReviewedStaffFollowupCreate? review(
    StaffFollowupCreateWindow window, {
    required StaffFollowupKind kind,
    required StaffFollowupPriority priority,
    required String dueOn,
  }) {
    if (window._lifetime.isCancelled) return null;
    try {
      final day = _date({'day': dueOn}, 'day');
      if (dueOn != _schoolDatePath(day) ||
          day.isBefore(window.schoolToday) ||
          day.isAfter(window.latestDueOn)) {
        return null;
      }
      return ReviewedStaffFollowupCreate._(window, kind, priority, day);
    } on DirectoryFailure {
      return null;
    }
  }
}

enum StaffFollowupCreateIssue implements Exception {
  denied,
  stale,
  notSent,
  retrySameRequest,
  checkExactFollowup,
  unconfirmed,
}

enum StaffFollowupCreateDisposition { recorded, previouslyRecorded }

/// Returned only after a separate exact own GET and final current authority.
final class StaffFollowupCreateResult {
  const StaffFollowupCreateResult._(this.disposition, this.record);
  final StaffFollowupCreateDisposition disposition;
  final StaffFollowupRecord record;
}

typedef _StaffFollowupCreateCandidate = (
  StaffFollowupCreateDisposition disposition,
  StaffFollowupRecord record,
);
const _staffFollowupActionMaxBytes = 8192;

Future<T> _withStaffFollowupTransport<T>(
  CancelToken lifetime,
  Future<T> Function(CancelToken) run,
) async {
  if (lifetime.isCancelled) throw _signedOut;
  final transport = CancelToken();
  CancelToken? forward = transport;
  lifetime.whenCancel.then<void>((_) => forward?.cancel());
  try {
    return await run(transport);
  } catch (_) {
    if (!transport.isCancelled) transport.cancel();
    rethrow;
  } finally {
    forward = null;
  }
}

extension _StaffFollowupCreateWire on _StaffCategoryWire {
  StaffFollowupCreateWindow _followupCreateWindow(
    _StaffFollowupScope scope,
    CancelToken lifetime,
  ) {
    final map = _object(
      3,
      (name) => switch (name) {
        'schoolToday' || 'latestDueOn' || 'timezone' => _string(),
        _ => throw _invalid,
      },
    );
    _end();
    final today = _date(map, 'schoolToday');
    final latest = _date(map, 'latestDueOn');
    if (latest.difference(today).inDays != 90) throw _invalid;
    return StaffFollowupCreateWindow._(
      scope,
      lifetime,
      today,
      latest,
      _staffTimeZone(map),
    );
  }

  StaffFollowupRecord _followupExactRecord(_StaffFollowupScope scope) {
    final map = _object(
      7,
      (name) => switch (name) {
        'id' ||
        'kind' ||
        'priority' ||
        'dueOn' ||
        'timezone' ||
        'state' => _string(),
        'revision' => _revision(),
        _ => throw _invalid,
      },
    );
    _end();
    return StaffFollowupRecord._parse(scope, map);
  }
}

bool _staffFollowupPrivateReceipt(Headers headers) {
  Iterable<String> values(String name) => headers.map.entries
      .where((entry) => entry.key.toLowerCase() == name)
      .expand((entry) => entry.value);
  final media = values('content-type').toList(growable: false);
  final directives = values('cache-control')
      .expand((value) => value.split(','))
      .map((part) => part.trim().toLowerCase())
      .toList(growable: false);
  const privateDirectives = {
    'no-store',
    'private',
    'no-cache',
    'max-age=0',
    'must-revalidate',
  };
  return media.length == 1 &&
      _exactUtf8JsonMedia.hasMatch(media.single.trim()) &&
      !headers.map.keys.any((name) => name.toLowerCase() == 'content-range') &&
      directives.contains('no-store') &&
      directives.every(privateDirectives.contains);
}

extension StaffFollowupsDirectory on SchoolDirectory {
  _StaffFollowupScope _staffFollowupScope(SchoolMembership school) => (
    _staffFollowupAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  String _staffFollowupRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/staff-followups';

  Future<void> _proveOwnStaffFollowups(
    SchoolMembership school,
    _StaffFollowupScope scope,
    CancelToken? cancel,
  ) async {
    if (!school.canReadOwnStaffFollowups ||
        _session.protectedReadsSuspended ||
        scope != _staffFollowupScope(school)) {
      throw _forbidden;
    }
    await _read(
      '${_staffFollowupRoot(school)}/capabilities',
      cancel: cancel,
      retryUnauthorized: false,
      parse: (raw) {
        if (raw is! Map<String, Object?> || raw.length != 3) throw _invalid;
        final day = _date(raw, 'schoolToday');
        final latest = _date(raw, 'latestDueOn');
        _staffTimeZone(raw);
        if (latest.difference(day).inDays != 90) throw _invalid;
        return true;
      },
    );
    if (_session.protectedReadsSuspended ||
        scope != _staffFollowupScope(school)) {
      throw _forbidden;
    }
  }

  bool _staffFollowupActionCurrent(
    SchoolMembership school,
    _StaffFollowupScope scope,
    CancelToken lifetime,
  ) =>
      !lifetime.isCancelled &&
      school.canReadOwnStaffFollowups &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      scope == _staffFollowupScope(school);

  Future<T> _readProtectedStaffFollowup<T>(
    SchoolMembership school,
    _StaffFollowupScope scope,
    CancelToken lifetime,
    String relativePath,
    T Function(_StaffCategoryWire) parse,
  ) async {
    if (!_staffFollowupActionCurrent(school, scope, lifetime)) throw _forbidden;
    final value = await _withStaffFollowupTransport(
      lifetime,
      (request) => _read<T>(
        '${_staffFollowupRoot(school)}/$relativePath',
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        requirePrivateNoStore: true,
        requireExactUtf8JsonMediaType: true,
        rawJsonByteLimit: _staffFollowupActionMaxBytes,
        parse: (raw) {
          if (raw is! String) throw _invalid;
          return parse(_StaffCategoryWire(raw));
        },
      ),
    );
    if (!_staffFollowupActionCurrent(school, scope, lifetime)) throw _forbidden;
    return value;
  }

  Future<StaffFollowupCreateWindow> _readStaffFollowupCreateWindow(
    SchoolMembership school,
    _StaffFollowupScope scope,
    CancelToken lifetime,
  ) => _readProtectedStaffFollowup(
    school,
    scope,
    lifetime,
    'capabilities',
    (wire) => wire._followupCreateWindow(scope, lifetime),
  );

  Future<StaffFollowupCreateWindow> prepareOwnStaffFollowupCreate(
    SchoolMembership school, {
    required CancelToken lifetime,
  }) => _readStaffFollowupCreateWindow(
    school,
    _staffFollowupScope(school),
    lifetime,
  );

  Future<StaffFollowupCreateResult> createReviewedOwnStaffFollowup(
    SchoolMembership school,
    ReviewedStaffFollowupCreate review,
  ) => _postReviewedStaffFollowup(school, review, replay: false);

  /// A deliberate same-operation POST, never an automatic retry or a read.
  Future<StaffFollowupCreateResult> retryReviewedOwnStaffFollowup(
    SchoolMembership school,
    ReviewedStaffFollowupCreate review,
  ) => _postReviewedStaffFollowup(school, review, replay: true);

  /// Rechecks only the exact own record from an already parsed receipt.
  Future<StaffFollowupCreateResult> checkReviewedOwnStaffFollowup(
    SchoolMembership school,
    ReviewedStaffFollowupCreate review,
  ) async {
    _claimStaffFollowupCreate(school, review, _StaffFollowupSendStage.known);
    return _verifyStaffFollowupCreate(school, review);
  }

  void _claimStaffFollowupCreate(
    SchoolMembership school,
    ReviewedStaffFollowupCreate review,
    _StaffFollowupSendStage requiredStage,
  ) {
    if (!_staffFollowupActionCurrent(
      school,
      review.window._scope,
      review.window._lifetime,
    )) {
      // A different caller cannot invalidate another directory/school's
      // active attempt. The owning pane's cancellation invalidates its handle.
      if (review.window._scope.$1 == _staffFollowupAuthority &&
          review.window._scope.$2 == school.id) {
        review._consume();
      }
      throw StaffFollowupCreateIssue.denied;
    }
    if (review._stage != requiredStage) {
      throw StaffFollowupCreateIssue.unconfirmed;
    }
    // Synchronously consume the selected action before the first await.
    review._stage = _StaffFollowupSendStage.busy;
  }

  bool _matchesStaffFollowupReview(
    StaffFollowupRecord row,
    ReviewedStaffFollowupCreate review,
  ) =>
      row.kind == review.kind &&
      row.priority == review.priority &&
      row.dueOn == review.dueOn &&
      row.recordedZone == review.window.timezone;

  bool _staffFollowupActionDenied(Object error) =>
      error is NoWorkspaceSession ||
      error is DirectoryFailure &&
          (error.kind == DirectoryFailureKind.signInRequired ||
              error.kind == DirectoryFailureKind.forbidden) ||
      error is DioException &&
          const {401, 403, 404}.contains(error.response?.statusCode);

  Future<StaffFollowupCreateResult> _postReviewedStaffFollowup(
    SchoolMembership school,
    ReviewedStaffFollowupCreate review, {
    required bool replay,
  }) async {
    _claimStaffFollowupCreate(
      school,
      review,
      replay
          ? _StaffFollowupSendStage.unknown
          : _StaffFollowupSendStage.reviewed,
    );
    final window = review.window;
    bool current() =>
        _staffFollowupActionCurrent(school, window._scope, window._lifetime);
    final StaffFollowupCreateWindow fresh;
    final AccessLease lease;
    try {
      fresh = await _readStaffFollowupCreateWindow(
        school,
        window._scope,
        window._lifetime,
      );
      lease = await _session.access();
    } catch (error) {
      review._consume();
      if (!current() || _staffFollowupActionDenied(error)) {
        throw StaffFollowupCreateIssue.denied;
      }
      throw replay
          ? StaffFollowupCreateIssue.unconfirmed
          : StaffFollowupCreateIssue.notSent;
    }
    if (!current() || !_session.isCurrent(lease)) {
      review._consume();
      throw StaffFollowupCreateIssue.denied;
    }
    // Native dedupe compares the original body before validating today's clock.
    // A rejected same-operation replay cannot disprove the earlier submission.
    if (!replay && !window._sameClock(fresh)) {
      review._consume();
      throw StaffFollowupCreateIssue.stale;
    }

    try {
      review._candidate = await _withStaffFollowupTransport(window._lifetime, (
        request,
      ) async {
        void ensureCurrent() {
          if (!current() || !_session.isCurrent(lease) || request.isCancelled) {
            throw _signedOut;
          }
        }

        ensureCurrent();
        final res = await _dio.post<ResponseBody>(
          '${_staffFollowupRoot(school)}/mine',
          data: {
            'operationId': review._operation,
            'kind': review.kind._wire,
            'priority': review.priority.name.toUpperCase(),
            'dueOn': _schoolDatePath(review.dueOn),
            'expectedSchoolDay': _schoolDatePath(window.schoolToday),
            'expectedTimezone': window.timezone,
          },
          cancelToken: request,
          options: Options(
            followRedirects: false,
            responseType: ResponseType.stream,
            receiveDataWhenStatusError: false,
            validateStatus: (code) => code == 200 || code == 201,
            contentType: Headers.jsonContentType,
            headers: {
              'Authorization': 'Bearer ${lease.token}',
              'Accept': 'application/json',
              'Cache-Control': 'no-store',
            },
          ),
        );
        ensureCurrent();
        final body = res.data;
        if (body == null || !_staffFollowupPrivateReceipt(res.headers)) {
          throw _invalid;
        }
        final wire = await readBoundedUtf8Body(
          body.stream,
          maxBytes: _staffFollowupActionMaxBytes,
          ensureCurrent: ensureCurrent,
          abort: () => request.cancel(),
        );
        final row = _StaffCategoryWire(
          wire,
        )._followupExactRecord(window._scope);
        if (!_matchesStaffFollowupReview(row, review) ||
            res.statusCode == 201 && row.state != StaffFollowupState.open) {
          throw _invalid;
        }
        return (
          res.statusCode == 201
              ? StaffFollowupCreateDisposition.recorded
              : StaffFollowupCreateDisposition.previouslyRecorded,
          row,
        );
      });
    } catch (error) {
      if (!current() || _staffFollowupActionDenied(error)) {
        review._consume();
        throw StaffFollowupCreateIssue.denied;
      }
      if (!replay &&
          error is DioException &&
          const {400, 409}.contains(error.response?.statusCode)) {
        review._consume();
        throw StaffFollowupCreateIssue.stale;
      }
      if (!replay) {
        review._stage = _StaffFollowupSendStage.unknown;
        throw StaffFollowupCreateIssue.retrySameRequest;
      }
      review._consume();
      throw StaffFollowupCreateIssue.unconfirmed;
    }

    return _verifyStaffFollowupCreate(school, review);
  }

  Future<StaffFollowupCreateResult> _verifyStaffFollowupCreate(
    SchoolMembership school,
    ReviewedStaffFollowupCreate review,
  ) async {
    final window = review.window;
    final (disposition, candidate) = review._candidate!;
    final StaffFollowupRecord exact;
    try {
      exact = await _readProtectedStaffFollowup(
        school,
        window._scope,
        window._lifetime,
        'mine/${candidate._key}',
        (wire) => wire._followupExactRecord(window._scope),
      );
      if (exact._key != candidate._key ||
          !_matchesStaffFollowupReview(exact, review) ||
          candidate.state != StaffFollowupState.open &&
              exact.state != candidate.state) {
        review._consume();
        throw StaffFollowupCreateIssue.unconfirmed;
      }
      await _readStaffFollowupCreateWindow(
        school,
        window._scope,
        window._lifetime,
      );
      if (!_staffFollowupActionCurrent(
        school,
        window._scope,
        window._lifetime,
      )) {
        throw _forbidden;
      }
    } catch (error) {
      if (!_staffFollowupActionCurrent(
            school,
            window._scope,
            window._lifetime,
          ) ||
          _staffFollowupActionDenied(error)) {
        review._consume();
        throw StaffFollowupCreateIssue.denied;
      }
      if (error == StaffFollowupCreateIssue.unconfirmed) rethrow;
      review._stage = _StaffFollowupSendStage.known;
      throw StaffFollowupCreateIssue.checkExactFollowup;
    }
    review._consume();
    return StaffFollowupCreateResult._(disposition, exact);
  }

  Future<StaffFollowupPage> ownStaffFollowups(
    SchoolMembership school, {
    StaffFollowupState? state,
    StaffFollowupCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _staffFollowupScope(school);
    if (after != null && (after._scope != scope || after._filter != state)) {
      throw _forbidden;
    }
    await _proveOwnStaffFollowups(school, scope, cancel);
    final rows = await _read<List<StaffFollowupRecord>>(
      '${_staffFollowupRoot(school)}/mine',
      query: {
        'limit': _followupPageSize,
        'state': ?state?._wire,
        'afterDueOn': ?(after == null ? null : _schoolDatePath(after._day)),
        'afterId': ?after?._key,
      },
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireJsonMediaType: true,
      parse: (raw) {
        if (raw is! List || raw.length > _followupPageSize) throw _invalid;
        final result = <StaffFollowupRecord>[];
        var previousDay = after?._day;
        var previousId = after?._key;
        final ids = <String>{?previousId};
        for (final json in raw) {
          if (json is! Map<String, Object?>) throw _invalid;
          final row = StaffFollowupRecord._parse(scope, json);
          if ((state != null && row.state != state) ||
              !ids.add(row._key) ||
              (previousDay != null &&
                  (row.dueOn.isBefore(previousDay) ||
                      (row.dueOn == previousDay &&
                          row._key.compareTo(previousId!) <= 0)))) {
            throw _invalid;
          }
          previousDay = row.dueOn;
          previousId = row._key;
          result.add(row);
        }
        return List<StaffFollowupRecord>.unmodifiable(result);
      },
    );
    await _proveOwnStaffFollowups(school, scope, cancel);
    return StaffFollowupPage._(
      rows,
      rows.length == _followupPageSize
          ? StaffFollowupCursor._(scope, state, rows.last.dueOn, rows.last._key)
          : null,
    );
  }

  Future<StaffFollowupRecord> readOwnStaffFollowup(
    SchoolMembership school,
    StaffFollowupRecord selected, {
    CancelToken? cancel,
  }) async {
    final scope = selected._scope;
    await _proveOwnStaffFollowups(school, scope, cancel);
    final row = await _read(
      '${_staffFollowupRoot(school)}/mine/${selected._key}',
      cancel: cancel,
      retryUnauthorized: false,
      parse: (raw) {
        if (raw is! Map<String, Object?>) throw _invalid;
        return StaffFollowupRecord._parse(scope, raw);
      },
    );
    if (row._key != selected._key ||
        row.kind != selected.kind ||
        row.priority != selected.priority ||
        row.dueOn != selected.dueOn ||
        row.recordedZone != selected.recordedZone ||
        (selected.state != StaffFollowupState.open &&
            row.state != selected.state)) {
      throw _invalid;
    }
    await _proveOwnStaffFollowups(school, scope, cancel);
    return row;
  }
}
