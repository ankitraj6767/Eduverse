part of 'school_directory.dart';

/// The trip control is never a shortcut into the general dispatch role.
// Held integration: these dedicated assigned-only native endpoints must exist
// and be qualified before publishing this card. Generic dispatch paths cannot
// express the same atomic branch or safely support an older-server fallback.
extension AssignedTripClosureMembership on SchoolMembership {
  bool get canCloseAssignedTransportTrip =>
      permissions.contains('transport.trips.assigned') &&
      !permissions.contains('transport.trips.manage');
}

typedef _AssignedTripScope = (SchoolDirectory, String, int, int);
typedef _AssignedTripDay = ({String day, String zone});
typedef _AssignedTripKey = (String, String, String, int);
typedef _AssignedTripWire = ({
  String id,
  String day,
  String direction,
  String state,
  int revision,
});

const _assignedTripRouteLimit = 20;
const _assignedTripRevisionLimit = 9007199254740990;
final _tripEndAttempts =
    Expando<({int generation, Set<_AssignedTripKey> keys})>();

final class AssignedTripClosureRoute {
  const AssignedTripClosureRoute._(
    this._scope,
    this._day,
    this._id,
    this.code,
    this.label,
  );
  final _AssignedTripScope _scope;
  final _AssignedTripDay _day;
  final String _id;
  final String code;
  final String label;
}

final class AssignedTripClosureCursor {
  const AssignedTripClosureCursor._(this._scope, this._day, this._last);
  final _AssignedTripScope _scope;
  final _AssignedTripDay _day;
  final String _last;
}

typedef AssignedTripClosureRoutes = ({
  String schoolDay,
  String timezone,
  List<AssignedTripClosureRoute> routes,
  AssignedTripClosureCursor? next,
});

final class AssignedTripClosureChoice {
  const AssignedTripClosureChoice._(this.route, this._trip);
  final AssignedTripClosureRoute route;
  final _AssignedTripWire _trip;

  String get schoolDay => _trip.day;
  RecordedTransportDirection get direction => _trip.direction == 'PICKUP'
      ? RecordedTransportDirection.pickup
      : RecordedTransportDirection.dropOff;
}

final class AssignedTripClosureReview {
  const AssignedTripClosureReview._(this.choice);
  final AssignedTripClosureChoice choice;
}

enum AssignedTripClosureStatus { endRecorded, stillStarted, unconfirmed }

extension AssignedTripClosureDirectory on SchoolDirectory {
  _AssignedTripScope _tripClosureScope(SchoolMembership school) =>
      (this, school.id, _session.generation, _session.protectedReadEpoch);

  String _tripClosureRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/transport';

  void _guardAssignedTripClosure(
    SchoolMembership school,
    _AssignedTripScope scope,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        !school.canCloseAssignedTransportTrip ||
        _tripClosureScope(school) != scope) {
      throw _forbidden;
    }
  }

  Future<String> _assignedTripWireRead(
    SchoolMembership school,
    _AssignedTripScope scope,
    String path,
    CancelToken cancel, {
    Map<String, Object>? query,
    required int bytes,
  }) async {
    _guardAssignedTripClosure(school, scope, cancel);
    final body = await _read(
      path,
      query: query,
      cancel: cancel,
      retryUnauthorized: false,
      rawJsonByteLimit: bytes,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireJsonMediaType: true,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        return raw;
      },
    );
    _guardAssignedTripClosure(school, scope, cancel);
    return body;
  }

  Future<_AssignedTripDay> _proveAssignedTripClosure(
    SchoolMembership school,
    _AssignedTripScope scope,
    CancelToken cancel,
  ) async {
    _guardAssignedTripClosure(school, scope, cancel);
    final live = (await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
    )).where((row) => row.id == school.id).firstOrNull;
    _guardAssignedTripClosure(school, scope, cancel);
    if (live?.canCloseAssignedTransportTrip != true) throw _forbidden;
    final raw = await _assignedTripWireRead(
      school,
      scope,
      '${_tripClosureRoot(school)}/assigned-trip-capabilities',
      cancel,
      bytes: 1024,
    );
    final shape = _FlatAssignedTripJson.object(raw);
    if (!_assignedTripKeys(shape, const {
          'canRead',
          'canPlan',
          'schoolToday',
          'timezone',
        }) ||
        shape['canRead'] != true ||
        shape['canPlan'] != false) {
      throw _forbidden;
    }
    _date(shape, 'schoolToday');
    return (day: shape['schoolToday']! as String, zone: _staffTimeZone(shape));
  }

  Future<void> _assertAssignedTripDay(
    SchoolMembership school,
    AssignedTripClosureRoute route,
    CancelToken cancel,
  ) async {
    if (await _proveAssignedTripClosure(school, route._scope, cancel) !=
        route._day) {
      throw _forbidden;
    }
  }

  Future<AssignedTripClosureRoutes> assignedTripClosureRoutes(
    SchoolMembership school, {
    AssignedTripClosureCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _tripClosureScope(school);
    if (after != null && after._scope != scope) throw _forbidden;
    final day = await _proveAssignedTripClosure(school, scope, cancel);
    if (after != null && after._day != day) throw _forbidden;
    final path = '${_tripClosureRoot(school)}/assigned-trip-routes';
    final raw = await _assignedTripWireRead(
      school,
      scope,
      path,
      cancel,
      bytes: 18 * 1024,
      query: {'limit': _assignedTripRouteLimit, 'after': ?after?._last},
    );
    final rows = _FlatAssignedTripJson.list(raw, _assignedTripRouteLimit);
    final entries = <AssignedTripClosureRoute>[];
    var previous = after?._last;
    for (final row in rows) {
      if (!_assignedTripKeys(row, const {'id', 'code', 'label', 'state'}) ||
          row['state'] != 'PUBLISHED') {
        throw _invalid;
      }
      final key = _id(row);
      final code = _field(row, 'code', 30);
      if ((previous != null && key.compareTo(previous) <= 0) ||
          _assignedRouteCode.stringMatch(code) != code) {
        throw _invalid;
      }
      previous = key;
      entries.add(
        AssignedTripClosureRoute._(
          scope,
          day,
          key,
          code,
          _assignedRouteLabel(row),
        ),
      );
    }
    if (await _proveAssignedTripClosure(school, scope, cancel) != day) {
      throw _forbidden;
    }
    return (
      schoolDay: day.day,
      timezone: day.zone,
      routes: List<AssignedTripClosureRoute>.unmodifiable(entries),
      next: entries.length == _assignedTripRouteLimit
          ? AssignedTripClosureCursor._(scope, day, entries.last._id)
          : null,
    );
  }

  String _assignedTripRoutePath(
    SchoolMembership school,
    AssignedTripClosureRoute route,
  ) => '${_tripClosureRoot(school)}/assigned-routes/${route._id}/trips';

  String _assignedTripExactPath(
    SchoolMembership school,
    AssignedTripClosureChoice choice,
  ) => '${_assignedTripRoutePath(school, choice.route)}/${choice._trip.id}';

  Future<List<AssignedTripClosureChoice>> startedAssignedTrips(
    SchoolMembership school,
    AssignedTripClosureRoute route, {
    required CancelToken cancel,
  }) async {
    await _assertAssignedTripDay(school, route, cancel);
    final raw = await _assignedTripWireRead(
      school,
      route._scope,
      _assignedTripRoutePath(school, route),
      cancel,
      // V52 allows at most one trip per direction for the exact route/day.
      // Ask for an extra row so an invalid larger reply cannot be hidden.
      query: {'from': route._day.day, 'to': route._day.day, 'limit': 3},
      bytes: 4096,
    );
    final rows = _FlatAssignedTripJson.list(raw, 2);
    final directions = <String>{};
    final result = <AssignedTripClosureChoice>[];
    String? previous;
    for (final row in rows) {
      final trip = _parseAssignedTrip(row, route._day.day);
      if ((previous != null && trip.id.compareTo(previous) <= 0) ||
          !directions.add(trip.direction)) {
        throw _invalid;
      }
      previous = trip.id;
      if (trip.state == 'STARTED') {
        result.add(AssignedTripClosureChoice._(route, trip));
      }
    }
    await _assertAssignedTripDay(school, route, cancel);
    return List<AssignedTripClosureChoice>.unmodifiable(result);
  }

  Future<_AssignedTripWire> _exactAssignedTripClosureRow(
    SchoolMembership school,
    AssignedTripClosureChoice choice,
    CancelToken cancel,
  ) async {
    await _assertAssignedTripDay(school, choice.route, cancel);
    final raw = await _assignedTripWireRead(
      school,
      choice.route._scope,
      _assignedTripExactPath(school, choice),
      cancel,
      bytes: 1024,
    );
    final row = _parseAssignedTrip(
      _FlatAssignedTripJson.object(raw),
      choice.schoolDay,
    );
    if (row.id != choice._trip.id || row.direction != choice._trip.direction) {
      throw _forbidden;
    }
    await _assertAssignedTripDay(school, choice.route, cancel);
    return row;
  }

  Future<AssignedTripClosureReview> reviewAssignedTripClosure(
    SchoolMembership school,
    AssignedTripClosureChoice choice, {
    required CancelToken cancel,
  }) async {
    if (choice._trip.state != 'STARTED' ||
        await _exactAssignedTripClosureRow(school, choice, cancel) !=
            choice._trip) {
      throw _forbidden;
    }
    return AssignedTripClosureReview._(choice);
  }

  _AssignedTripKey _assignedTripClosureKey(
    SchoolMembership school,
    AssignedTripClosureChoice choice,
  ) => (school.id, choice.route._id, choice._trip.id, choice._trip.revision);

  bool wasAssignedTripClosureAttempted(
    SchoolMembership school,
    AssignedTripClosureChoice choice,
  ) {
    final previous = _tripEndAttempts[this];
    return previous?.generation == _session.generation &&
        previous!.keys.contains(_assignedTripClosureKey(school, choice));
  }

  Future<AssignedTripClosureStatus> endReviewedAssignedTrip(
    SchoolMembership school,
    AssignedTripClosureReview reviewed, {
    required CancelToken cancel,
  }) async {
    final choice = reviewed.choice;
    if (wasAssignedTripClosureAttempted(school, choice)) {
      return AssignedTripClosureStatus.unconfirmed;
    }
    // Independent exact GET and current narrow capability, even after the UI
    // exposed a valid confirmation. Never update the selected revision here.
    await reviewAssignedTripClosure(school, choice, cancel: cancel);
    _guardAssignedTripClosure(school, choice.route._scope, cancel);
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    void stillCurrent() {
      _guardAssignedTripClosure(school, choice.route._scope, cancel);
      if (!_session.isCurrent(lease)) throw _signedOut;
    }

    stillCurrent();
    final history = _tripEndAttempts[this];
    final keys = history?.generation == _session.generation
        ? history!.keys
        : <_AssignedTripKey>{};
    // Synchronous reservation before transport. A partial, rejected or lost
    // response does not release this operation in the same account session.
    if (!keys.add(_assignedTripClosureKey(school, choice))) {
      return AssignedTripClosureStatus.unconfirmed;
    }
    _tripEndAttempts[this] = (generation: _session.generation, keys: keys);
    try {
      final response = await _dio.put<ResponseBody>(
        '${_assignedTripExactPath(school, choice)}/end',
        data: {'expectedRevision': choice._trip.revision},
        cancelToken: cancel,
        options: Options(
          followRedirects: false,
          receiveDataWhenStatusError: false,
          responseType: ResponseType.stream,
          contentType: Headers.jsonContentType,
          validateStatus: (status) => status == 200,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': Headers.jsonContentType,
            'Cache-Control': 'no-store',
          },
        ),
      );
      final data = response.data;
      if (!_wholeAssignedTripJson(response) || data == null) {
        await data?.stream.listen((_) {}).cancel();
        return AssignedTripClosureStatus.unconfirmed;
      }
      final raw = await readBoundedUtf8Body(
        data.stream,
        maxBytes: 1024,
        ensureCurrent: stillCurrent,
        abort: () {
          if (!cancel.isCancelled) cancel.cancel();
        },
      );
      stillCurrent();
      final receipt = _parseAssignedTrip(
        _FlatAssignedTripJson.object(raw),
        choice.schoolDay,
      );
      if (!_isExactAssignedTripEnd(receipt, choice)) {
        return AssignedTripClosureStatus.unconfirmed;
      }
      final independent = await _exactAssignedTripClosureRow(
        school,
        choice,
        cancel,
      );
      stillCurrent();
      return independent == receipt
          ? AssignedTripClosureStatus.endRecorded
          : AssignedTripClosureStatus.unconfirmed;
    } catch (_) {
      // Do not use the transport error to infer whether the record changed.
      return AssignedTripClosureStatus.unconfirmed;
    }
  }

  Future<AssignedTripClosureStatus> checkAttemptedAssignedTripClosure(
    SchoolMembership school,
    AssignedTripClosureChoice choice, {
    required CancelToken cancel,
  }) async {
    _guardAssignedTripClosure(school, choice.route._scope, cancel);
    if (!wasAssignedTripClosureAttempted(school, choice)) throw _forbidden;
    final row = await _exactAssignedTripClosureRow(school, choice, cancel);
    if (_isExactAssignedTripEnd(row, choice)) {
      return AssignedTripClosureStatus.endRecorded;
    }
    return row == choice._trip
        ? AssignedTripClosureStatus.stillStarted
        : AssignedTripClosureStatus.unconfirmed;
  }
}

bool _isExactAssignedTripEnd(
  _AssignedTripWire row,
  AssignedTripClosureChoice choice,
) =>
    row.id == choice._trip.id &&
    row.day == choice._trip.day &&
    row.direction == choice._trip.direction &&
    row.state == 'ENDED' &&
    row.revision == choice._trip.revision + 1;

_AssignedTripWire _parseAssignedTrip(Map<String, Object?> row, String day) {
  if (!_assignedTripKeys(row, const {
    'id',
    'serviceOn',
    'direction',
    'state',
    'revision',
  })) {
    throw _invalid;
  }
  _date(row, 'serviceOn');
  final direction = row['direction'];
  final state = row['state'];
  final revision = row['revision'];
  if (row['serviceOn'] != day ||
      (direction != 'PICKUP' && direction != 'DROP_OFF') ||
      (state != 'READY' &&
          state != 'STARTED' &&
          state != 'ENDED' &&
          state != 'CANCELLED') ||
      revision is! int ||
      revision < 0 ||
      revision > _assignedTripRevisionLimit + 1 ||
      (state == 'STARTED' &&
          (revision < 1 || revision > _assignedTripRevisionLimit))) {
    throw _invalid;
  }
  return (
    id: _id(row),
    day: day,
    direction: direction! as String,
    state: state! as String,
    revision: revision,
  );
}

bool _wholeAssignedTripJson(Response<Object?> response) {
  if (response.statusCode != 200 ||
      response.headers.map.keys.any(
        (key) => key.toLowerCase() == 'content-range',
      )) {
    return false;
  }
  List<String> header(String name) => response.headers.map.entries
      .where((entry) => entry.key.toLowerCase() == name)
      .expand((entry) => entry.value)
      .toList();
  final media = header('content-type');
  final cache = header('cache-control')
      .expand((value) => value.split(','))
      .map((value) => value.trim().toLowerCase())
      .toSet();
  const allowed = {
    'private',
    'no-store',
    'no-cache',
    'max-age=0',
    'must-revalidate',
  };
  return media.length == 1 &&
      media.single.split(';').first.trim().toLowerCase() ==
          Headers.jsonContentType &&
      cache.contains('no-store') &&
      cache.every(allowed.contains);
}

bool _assignedTripKeys(Map<String, Object?> row, Set<String> keys) =>
    row.length == keys.length && keys.every(row.containsKey);

// The narrow native DTOs are flat primitive objects or arrays of them. Decode
// each quoted token separately, before map creation, to reject escaped
// duplicates, extra content and nested data rather than silently decaying it.
final class _FlatAssignedTripJson {
  _FlatAssignedTripJson(this.source);
  static final _space = RegExp(r'[ \t\r\n]*');
  static final _primitive = RegExp(
    r'"(?:[^"\\\u0000-\u001f]|\\(?:["\\/bfnrt]|u[0-9a-fA-F]{4}))*"|true|false|0|[1-9][0-9]*',
  );
  final String source;
  int _at = 0;

  static Map<String, Object?> object(String raw) {
    final reader = _FlatAssignedTripJson(raw);
    final value = reader._object();
    reader._end();
    return value;
  }

  static List<Map<String, Object?>> list(String raw, int limit) {
    final reader = _FlatAssignedTripJson(raw);
    reader._expect('[');
    final rows = <Map<String, Object?>>[];
    if (!reader._take(']')) {
      do {
        if (rows.length >= limit) throw _invalid;
        rows.add(reader._object());
      } while (reader._take(','));
      reader._expect(']');
    }
    reader._end();
    return rows;
  }

  Map<String, Object?> _object() {
    _expect('{');
    final fields = <String, Object?>{};
    if (_take('}')) return fields;
    do {
      final key = _token();
      if (key is! String || fields.containsKey(key) || fields.length >= 5) {
        throw _invalid;
      }
      _expect(':');
      fields[key] = _token();
    } while (_take(','));
    _expect('}');
    return fields;
  }

  Object? _token() {
    _skip();
    final token = _primitive.matchAsPrefix(source, _at);
    if (token == null) throw _invalid;
    _at = token.end;
    try {
      return jsonDecode(token[0]!);
    } on FormatException {
      throw _invalid;
    }
  }

  void _skip() => _at = _space.matchAsPrefix(source, _at)!.end;

  bool _take(String value) {
    _skip();
    if (!source.startsWith(value, _at)) return false;
    _at += value.length;
    return true;
  }

  void _expect(String value) {
    if (!_take(value)) throw _invalid;
  }

  void _end() {
    _skip();
    if (_at != source.length) throw _invalid;
  }
}
