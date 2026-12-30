part of 'school_directory.dart';

typedef _AssignedTransportScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);

const _assignedRoutePageSize = 24;
const _assignedStopLimit = 80;
const _assignedOnlyRouteQuery = {'assignedOnly': 'true'};
final _assignedRouteCode = RegExp(r'^[A-Z0-9][A-Z0-9_-]{0,29}$');

class AssignedTransportRoute {
  const AssignedTransportRoute._(
    this._scope,
    this._key,
    this.code,
    this.label,
    this._revision,
  );
  final _AssignedTransportScope _scope;
  final String _key;
  final String code;
  final String label;
  final int _revision;

  static AssignedTransportRoute _parse(
    _AssignedTransportScope scope,
    Map<String, Object?> row,
  ) {
    if (row.length != 5 || row['state'] != 'PUBLISHED') throw _invalid;
    final code = _field(row, 'code', 30);
    final revision = row['revision'];
    if (_assignedRouteCode.stringMatch(code) != code ||
        revision is! int ||
        revision < 0 ||
        revision > 9007199254740991) {
      throw _invalid;
    }
    return AssignedTransportRoute._(
      scope,
      _id(row),
      code,
      _assignedRouteLabel(row),
      revision,
    );
  }
}

String _assignedRouteLabel(Map<String, Object?> row) {
  final label = _field(row, 'label', 120);
  if (_transportLabelControls.hasMatch(label) || label.trim() != label) {
    throw _invalid;
  }
  return label;
}

class AssignedTransportStop {
  const AssignedTransportStop._(this.label, this.pickup, this.dropOff);
  final String label;
  final String? pickup;
  final String? dropOff;
}

class AssignedTransportRouteDetail {
  const AssignedTransportRouteDetail._(this.route, this.timezone, this.stops);
  final AssignedTransportRoute route;
  final String timezone;
  final List<AssignedTransportStop> stops;
}

class AssignedTransportRouteCursor {
  const AssignedTransportRouteCursor._(this._scope, this._last);
  final _AssignedTransportScope _scope;
  final String _last;
}

class AssignedTransportRoutesPage {
  const AssignedTransportRoutesPage._(this.routes, this.next);
  final List<AssignedTransportRoute> routes;
  final AssignedTransportRouteCursor? next;
}

typedef AssignedTransportDayRecord = ({String direction, String state});
typedef AssignedTransportDay = ({
  String date,
  String timezone,
  List<AssignedTransportDayRecord> records,
});

extension AssignedTransportDirectory on SchoolDirectory {
  _AssignedTransportScope _assignedTransportScope(SchoolMembership school) => (
    _assignedTransportAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  String _assignedTransportRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/transport';

  Future<String> _proveAssignedTransport(
    SchoolMembership school,
    _AssignedTransportScope scope,
    CancelToken cancel, {
    bool wholePlan = false,
  }) async {
    bool validScope() =>
        !cancel.isCancelled &&
        !_session.protectedReadsSuspended &&
        school.canReadAssignedTransportRoutes &&
        scope == _assignedTransportScope(school);
    if (!validScope()) throw _forbidden;
    final memberships = wholePlan
        ? await _readMemberships(
            cancel: cancel,
            retryUnauthorized: false,
            requireCompleteResponse: true,
          )
        : await this.memberships(cancel: cancel);
    final member = memberships.where((row) => row.id == school.id).firstOrNull;
    if (!validScope() || member?.canReadAssignedTransportRoutes != true) {
      throw _forbidden;
    }
    final timezone = await _read(
      '${_assignedTransportRoot(school)}/route-capabilities',
      query: _assignedOnlyRouteQuery,
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: wholePlan,
      requirePrivateNoStore: wholePlan,
      requireJsonMediaType: wholePlan,
      parse: (raw) {
        if (raw is! Map<String, Object?> ||
            raw.length != 3 ||
            raw['canRead'] is! bool ||
            raw['canManage'] is! bool) {
          throw _invalid;
        }
        if (raw['canRead'] != true || raw['canManage'] != false) {
          throw _forbidden;
        }
        return _staffTimeZone(raw);
      },
    );
    if (!validScope()) throw _forbidden;
    return timezone;
  }

  Future<AssignedTransportRoutesPage> assignedTransportRoutes(
    SchoolMembership school, {
    AssignedTransportRouteCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _assignedTransportScope(school);
    if (after != null && after._scope != scope) throw _forbidden;
    await _proveAssignedTransport(school, scope, cancel);
    final rows = await _read<List<AssignedTransportRoute>>(
      '${_assignedTransportRoot(school)}/routes',
      query: {
        ..._assignedOnlyRouteQuery,
        'limit': _assignedRoutePageSize,
        'after': ?after?._last,
      },
      cancel: cancel,
      retryUnauthorized: false,
      parse: (raw) {
        if (raw is! List || raw.length > _assignedRoutePageSize) throw _invalid;
        final visible = <AssignedTransportRoute>[];
        final codes = <String>{};
        var previous = after?._last;
        for (final entry in raw) {
          if (entry is! Map<String, Object?>) throw _invalid;
          final route = AssignedTransportRoute._parse(scope, entry);
          if ((previous != null && route._key.compareTo(previous) <= 0) ||
              !codes.add(route.code)) {
            throw _invalid;
          }
          previous = route._key;
          visible.add(route);
        }
        return List<AssignedTransportRoute>.unmodifiable(visible);
      },
    );
    await _proveAssignedTransport(school, scope, cancel);
    return AssignedTransportRoutesPage._(
      rows,
      rows.length == _assignedRoutePageSize
          ? AssignedTransportRouteCursor._(scope, rows.last._key)
          : null,
    );
  }

  Future<AssignedTransportRouteDetail> assignedTransportRouteDetail(
    SchoolMembership school,
    AssignedTransportRoute selected, {
    required CancelToken cancel,
    bool requireCompletePlan = false,
  }) => _assignedTransportRouteDetail(
    school,
    selected,
    cancel,
    wholePlan: requireCompletePlan,
  );

  Future<AssignedTransportRouteDetail> _assignedTransportRouteDetail(
    SchoolMembership school,
    AssignedTransportRoute selected,
    CancelToken cancel, {
    bool wholePlan = false,
  }) async {
    final scope = selected._scope;
    final timezone = await _proveAssignedTransport(
      school,
      scope,
      cancel,
      wholePlan: wholePlan,
    );
    final detail = await _read(
      '${_assignedTransportRoot(school)}/routes/${selected._key}',
      query: _assignedOnlyRouteQuery,
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: wholePlan,
      requirePrivateNoStore: wholePlan,
      requireJsonMediaType: wholePlan,
      parse: (raw) {
        if (raw is! Map<String, Object?> ||
            raw.length != 2 ||
            raw['route'] is! Map<String, Object?> ||
            raw['stops'] is! List) {
          throw _invalid;
        }
        final route = AssignedTransportRoute._parse(
          scope,
          raw['route'] as Map<String, Object?>,
        );
        if (route._key != selected._key ||
            route.code != selected.code ||
            route.label != selected.label ||
            route._revision != selected._revision) {
          throw _forbidden;
        }
        final stops = raw['stops'] as List;
        if (stops.length > _assignedStopLimit) throw _invalid;
        final result = <AssignedTransportStop>[];
        final ids = <String>{};
        String? clock(Object? value) {
          if (value == null) return null;
          if (value is! String || _transportClock.stringMatch(value) != value) {
            throw _invalid;
          }
          return value;
        }

        for (final stop in stops) {
          if (stop is! Map<String, Object?> ||
              stop.length != 5 ||
              !stop.containsKey('pickup') ||
              !stop.containsKey('dropOff') ||
              stop['position'] is! int ||
              stop['position'] != result.length + 1 ||
              !ids.add(_id(stop))) {
            throw _invalid;
          }
          final pickup = clock(stop['pickup']);
          final dropOff = clock(stop['dropOff']);
          if (pickup == null && dropOff == null) throw _invalid;
          result.add(
            AssignedTransportStop._(_assignedRouteLabel(stop), pickup, dropOff),
          );
        }
        return AssignedTransportRouteDetail._(
          route,
          timezone,
          List.unmodifiable(result),
        );
      },
    );
    if (await _proveAssignedTransport(
          school,
          scope,
          cancel,
          wholePlan: wholePlan,
        ) !=
        timezone) {
      throw _forbidden;
    }
    return detail;
  }

  Future<AssignedTransportDay> readAssignedTransportDay(
    SchoolMembership school,
    AssignedTransportRouteDetail plan, {
    required CancelToken cancel,
  }) async {
    final route = plan.route;
    final routeScope = route._scope;
    final tripScope = _tripClosureScope(school);
    // The two existing grants are independent: access to a published plan
    // does not imply the supervisor can read trip records for today's route.
    if (await _proveAssignedTransport(
          school,
          routeScope,
          cancel,
          wholePlan: true,
        ) !=
        plan.timezone) {
      throw _forbidden;
    }
    final day = await _proveAssignedTripClosure(school, tripScope, cancel);
    if (day.zone != plan.timezone) throw _forbidden;
    final raw = await _assignedTripWireRead(
      school,
      tripScope,
      '${_assignedTransportRoot(school)}/assigned-routes/${route._key}/trips',
      cancel,
      // The native exact-day key permits at most one record per direction.
      // An extra desired row lets the parser reject drift, not truncate it.
      query: {'from': day.day, 'to': day.day, 'limit': 3},
      bytes: 4096,
    );
    final records = <AssignedTransportDayRecord>[];
    final directions = <String>{};
    String? previous;
    for (final row in _FlatAssignedTripJson.list(raw, 2)) {
      final trip = _parseAssignedTrip(row, day.day);
      if ((previous != null && trip.id.compareTo(previous) <= 0) ||
          !directions.add(trip.direction)) {
        throw _invalid;
      }
      previous = trip.id;
      records.add((direction: trip.direction, state: trip.state));
    }
    final current = await _assignedTransportRouteDetail(
      school,
      route,
      cancel,
      wholePlan: true,
    );
    if (current.timezone != day.zone ||
        await _proveAssignedTripClosure(school, tripScope, cancel) != day) {
      throw _forbidden;
    }
    return (
      date: day.day,
      timezone: day.zone,
      records: List<AssignedTransportDayRecord>.unmodifiable(records),
    );
  }
}

typedef _ManagerArchiveScope = (SchoolDirectory, String, int, int);
const _archivedRoutePageSize = 20;

class ManagerArchivedRouteCursor {
  const ManagerArchivedRouteCursor._(this._scope, this._last);
  final _ManagerArchiveScope _scope;
  final String _last;
}

class ManagerArchivedRoute {
  const ManagerArchivedRoute._(this._scope, this._id, this.label, this._after);
  final _ManagerArchiveScope _scope;
  final String _id;
  final String label;
  final ManagerArchivedRouteCursor? _after;
}

typedef ManagerArchivedRoutePage = ({
  List<ManagerArchivedRoute> routes,
  ManagerArchivedRouteCursor? next,
});

typedef ManagerArchivedTripDay = ({
  String currentZone,
  String day,
  List<({String direction, String state})> records,
});

extension ManagerArchivedTransportDirectory on SchoolDirectory {
  _ManagerArchiveScope _managerArchiveScope(SchoolMembership school) =>
      (this, school.id, _session.generation, _session.protectedReadEpoch);

  String _managerArchiveRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/transport';

  void _requireManagerArchive(
    SchoolMembership school,
    _ManagerArchiveScope scope,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled) throw _unavailable;
    if (_session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        !school.canReadManagerTransportArchive ||
        scope != _managerArchiveScope(school)) {
      throw _forbidden;
    }
  }

  Future<void> _proveManagerArchive(
    SchoolMembership school,
    _ManagerArchiveScope scope,
    CancelToken cancel,
  ) async {
    _requireManagerArchive(school, scope, cancel);
    final membership = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    );
    _requireManagerArchive(school, scope, cancel);
    if (!membership.any(
      (member) =>
          member.id == school.id && member.canReadManagerTransportArchive,
    )) {
      throw _forbidden;
    }
  }

  Future<String> _managerArchiveWire(
    SchoolMembership school,
    _ManagerArchiveScope scope,
    String path,
    CancelToken cancel, {
    Map<String, Object>? query,
    required int bytes,
  }) async {
    _requireManagerArchive(school, scope, cancel);
    final raw = await _read<String>(
      '${_managerArchiveRoot(school)}/$path',
      query: query,
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: bytes,
      parse: (body) => body is String ? body : throw _invalid,
    );
    _requireManagerArchive(school, scope, cancel);
    return raw;
  }

  Future<ManagerArchivedRoutePage> _managerArchivePage(
    SchoolMembership school,
    _ManagerArchiveScope scope,
    ManagerArchivedRouteCursor? after,
    CancelToken cancel,
  ) async {
    if (after != null && after._scope != scope) throw _forbidden;
    final wire = await _managerArchiveWire(
      school,
      scope,
      'archived-trip-routes',
      cancel,
      query: {'limit': _archivedRoutePageSize, 'after': ?after?._last},
      bytes: 20 * 1024,
    );
    var previous = after?._last;
    final routes = <ManagerArchivedRoute>[];
    for (final row in _FlatAssignedTripJson.list(
      wire,
      _archivedRoutePageSize,
    )) {
      if (!_assignedTripKeys(row, const {'id', 'label'})) throw _invalid;
      final id = _id(row);
      if (previous != null && id.compareTo(previous) <= 0) throw _invalid;
      previous = id;
      routes.add(
        ManagerArchivedRoute._(scope, id, _assignedRouteLabel(row), after),
      );
    }
    return (
      routes: List<ManagerArchivedRoute>.unmodifiable(routes),
      next: routes.length == _archivedRoutePageSize
          ? ManagerArchivedRouteCursor._(scope, routes.last._id)
          : null,
    );
  }

  Future<ManagerArchivedRoutePage> managerArchivedRoutes(
    SchoolMembership school, {
    ManagerArchivedRouteCursor? after,
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final scope = _managerArchiveScope(school);
    if (after != null && after._scope != scope) throw _forbidden;
    await _proveManagerArchive(school, scope, request);
    final page = await _managerArchivePage(school, scope, after, request);
    await _proveManagerArchive(school, scope, request);
    return page;
  });

  Future<({String today, String zone})> _managerArchiveClock(
    SchoolMembership school,
    _ManagerArchiveScope scope,
    CancelToken cancel,
  ) async {
    final wire = await _managerArchiveWire(
      school,
      scope,
      'trip-capabilities',
      cancel,
      bytes: 1024,
    );
    final row = _FlatAssignedTripJson.object(wire);
    if (!_assignedTripKeys(row, const {
          'canRead',
          'canPlan',
          'schoolToday',
          'timezone',
        }) ||
        row['canRead'] is! bool ||
        row['canPlan'] is! bool) {
      throw _invalid;
    }
    if (row['canRead'] != true || row['canPlan'] != true) throw _forbidden;
    final today = _date(row, 'schoolToday');
    return (today: _schoolDatePath(today), zone: _staffTimeZone(row));
  }

  Future<void> _proveArchivedRoute(
    SchoolMembership school,
    ManagerArchivedRoute selected,
    CancelToken cancel,
  ) async {
    await _proveManagerArchive(school, selected._scope, cancel);
    final page = await _managerArchivePage(
      school,
      selected._scope,
      selected._after,
      cancel,
    );
    if (!page.routes.any(
      (route) => route._id == selected._id && route.label == selected.label,
    )) {
      throw _forbidden;
    }
  }

  Future<ManagerArchivedTripDay> managerArchivedTripDay(
    SchoolMembership school,
    ManagerArchivedRoute selected,
    String day, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final scope = selected._scope;
    final date = _date({'day': day}, 'day');
    if (_schoolDatePath(date) != day) throw _invalidDate;
    await _proveArchivedRoute(school, selected, request);
    final before = await _managerArchiveClock(school, scope, request);
    if (day.compareTo(before.today) > 0) throw _invalidDate;
    // The native persisted key permits one record per direction on this exact day.
    // Request both possible rows plus an overflow detector, never follow a cursor.
    final wire = await _managerArchiveWire(
      school,
      scope,
      'routes/${selected._id}/trips',
      request,
      query: {'from': day, 'to': day, 'limit': 3},
      bytes: 4096,
    );
    String? previous;
    final directions = <String>{};
    final records = <({String direction, String state})>[];
    for (final row in _FlatAssignedTripJson.list(wire, 2)) {
      final trip = _parseAssignedTrip(row, day);
      if ((trip.state != 'ENDED' && trip.state != 'CANCELLED') ||
          (previous != null && trip.id.compareTo(previous) <= 0) ||
          !directions.add(trip.direction)) {
        throw _invalid;
      }
      previous = trip.id;
      records.add((direction: trip.direction, state: trip.state));
    }
    await _proveArchivedRoute(school, selected, request);
    final after = await _managerArchiveClock(school, scope, request);
    if (before != after) throw _unavailable;
    await _proveManagerArchive(school, scope, request);
    return (
      currentZone: after.zone,
      day: day,
      records: List<({String direction, String state})>.unmodifiable(records),
    );
  });
}

/// Read-only manager route catalogue. Independent of the assigned-only lane.
typedef _ManagerRouteScope = (SchoolDirectory, SchoolMembership, AccessLease, int, int);

class ManagerRouteCursor {
  const ManagerRouteCursor._(this._scope, this._last);
  final _ManagerRouteScope _scope;
  final String _last;
}

class ManagerRoute {
  const ManagerRoute._(this._scope, this._id, this.code, this.label,
      this.state, this._revision);
  final _ManagerRouteScope _scope;
  final String _id;
  final String code, label, state;
  final int _revision;

  bool _same(ManagerRoute other) =>
      _scope == other._scope && _id == other._id && code == other.code &&
      label == other.label && state == other.state && _revision == other._revision;
}

typedef ManagerRoutePage = ({
  List<ManagerRoute> routes,
  ManagerRouteCursor? next,
});

typedef ManagerRouteDetail = ({
  ManagerRoute route,
  String timezone,
  List<AssignedTransportStop> stops,
});

ManagerRoute _parseManagerRoute(_ManagerRouteScope scope, _StaffCategoryWire wire) {
  final row = _transportDraftRouteWire(wire);
  final code = _field(row, 'code', 30);
  final state = _field(row, 'state', 10);
  final label = _assignedRouteLabel(row);
  if (_assignedRouteCode.stringMatch(code) != code ||
      !const {'DRAFT', 'PUBLISHED', 'ARCHIVED'}.contains(state) ||
      !_wellFormedCurriculumAuthorUnicode(label) || _appendJavaStrip(label) != label) {
    throw _invalid;
  }
  return ManagerRoute._(scope, _comparisonId(_id(row)), code, label, state,
      row['revision']! as int);
}

List<AssignedTransportStop> _parseManagerStops(_StaffCategoryWire wire) {
  final stops = <AssignedTransportStop>[];
  final ids = <String>{};
  final nil = Object();
  Object nullableClock() {
    wire._space();
    if (wire._wire.startsWith('null', wire._at)) {
      wire._at += 4;
      return nil;
    }
    final value = wire._string();
    if (_transportClock.stringMatch(value) != value) throw _invalid;
    return value;
  }
  wire._require(0x5b);
  if (!wire._take(0x5d)) {
    do {
      if (stops.length >= _assignedStopLimit) throw _invalid;
      final row = wire._object(5, (key) => switch (key) {
        'id' || 'label' => wire._string(),
        'position' => wire._revision(),
        'pickup' || 'dropOff' => nullableClock(),
        _ => throw _invalid,
      });
      if (row['position'] != stops.length + 1 ||
          !ids.add(_comparisonId(_id(row)))) {
        throw _invalid;
      }
      final label = _assignedRouteLabel(row);
      if (!_wellFormedCurriculumAuthorUnicode(label) || _appendJavaStrip(label) != label) {
        throw _invalid;
      }
      String? clock(String key) {
        if (!row.containsKey(key)) throw _invalid;
        return identical(row[key], nil) ? null : row[key]! as String;
      }
      final pickup = clock('pickup'), dropOff = clock('dropOff');
      if (pickup == null && dropOff == null) throw _invalid;
      stops.add(AssignedTransportStop._(label, pickup, dropOff));
    } while (wire._take(0x2c));
    wire._require(0x5d);
  }
  return List.unmodifiable(stops);
}

Future<T> _withManagerRouteRead<T>(CancelToken cancel,
    Future<T> Function(CancelToken) run) async {
  try {
    return await _withTransportRouteDraftRequest(cancel, run);
  } on FormatException {
    throw _invalid;
  }
}

extension ManagerRouteCatalogueDirectory on SchoolDirectory {
  _ManagerRouteScope _managerRouteScope(SchoolMembership school, AccessLease lease) =>
      (this, school, lease, _session.generation, _session.protectedReadEpoch);

  Future<String> _readManagerRouteWire(_TransportRouteDraftCreationReader reader,
      String path, {Map<String, Object>? query, required int bytes}) async {
    await reader.live();
    final raw = await _read<String>(
      '${_transportRouteDraftRoot(reader.school)}$path',
      query: query, cancel: reader.request, retryUnauthorized: false,
      requireCompleteResponse: true, requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true, rawJsonByteLimit: bytes,
      parse: (body) => body is String ? body : throw _invalid,
    );
    await reader.live();
    return raw;
  }

  Future<ManagerRoutePage> managerRouteCatalogue(
    SchoolMembership school, AccessLease lease, {
    ManagerRouteCursor? after, required CancelToken cancel,
  }) => _withManagerRouteRead(cancel, (request) async {
    final scope = _managerRouteScope(school, lease);
    if (after != null && after._scope != scope) throw _forbidden;
    final reader = _TransportRouteDraftCreationReader(this, school,
        _transportRouteDraftScope(school), lease, request);
    final zone = await reader.prove();
    final wire = _StaffCategoryWire(await _readManagerRouteWire(reader, '',
        query: {'limit': _assignedRoutePageSize, 'after': ?after?._last},
        bytes: 32 * 1024));
    wire._require(0x5b);
    final routes = <ManagerRoute>[];
    final codes = <String>{};
    var previous = after?._last;
    if (!wire._take(0x5d)) {
      do {
        if (routes.length >= _assignedRoutePageSize) throw _invalid;
        final route = _parseManagerRoute(scope, wire);
        if ((previous != null && route._id.compareTo(previous) <= 0) ||
            !codes.add(route.code)) {
          throw _invalid;
        }
        routes.add(route);
        previous = route._id;
      } while (wire._take(0x2c));
      wire._require(0x5d);
    }
    wire._end();
    if (await reader.prove() != zone || scope != _managerRouteScope(school, lease)) {
      throw _forbidden;
    }
    return (
      routes: List<ManagerRoute>.unmodifiable(routes),
      next: routes.length == _assignedRoutePageSize
          ? ManagerRouteCursor._(scope, routes.last._id) : null,
    );
  });

  Future<ManagerRouteDetail> managerRouteDetail(
    SchoolMembership school, AccessLease lease, ManagerRoute selected, {
    required CancelToken cancel,
  }) => _withManagerRouteRead(cancel, (request) async {
    final scope = _managerRouteScope(school, lease);
    if (selected._scope != scope) throw _forbidden;
    final reader = _TransportRouteDraftCreationReader(this, school,
        _transportRouteDraftScope(school), lease, request);
    final zone = await reader.prove();
    final wire = _StaffCategoryWire(await _readManagerRouteWire(reader,
        '/${selected._id}', bytes: 96 * 1024));
    final body = wire._object(2, (name) => switch (name) {
      'route' => _parseManagerRoute(scope, wire),
      'stops' => _parseManagerStops(wire),
      _ => throw _invalid,
    });
    wire._end();
    final route = body['route']! as ManagerRoute;
    final stops = body['stops']! as List<AssignedTransportStop>;
    if (!route._same(selected) ||
        await reader.prove() != zone || scope != _managerRouteScope(school, lease)) {
      throw _forbidden;
    }
    return (route: route, timezone: zone, stops: stops);
  });
}
