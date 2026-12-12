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
