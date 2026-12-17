part of 'school_directory.dart';

typedef _FacilityScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);
typedef _FacilityId = (String category, String facility);

class FacilityCatalogueCursor {
  const FacilityCatalogueCursor._(this._scope, this._category, this._last);
  final _FacilityScope _scope;
  final String? _category;
  final String _last;
}

class FacilityCataloguePage<T> {
  const FacilityCataloguePage._(this.rows, this.next);
  final List<T> rows;
  final FacilityCatalogueCursor? next;
}

class FacilityCategory {
  const FacilityCategory._(
    this._scope,
    this._key,
    this.code,
    this.label,
    this.enabled,
  );
  final _FacilityScope _scope;
  final String _key;
  final String code;
  final String label;
  final bool enabled;

  static FacilityCategory _parse(
    _FacilityScope scope,
    Map<String, Object?> json,
  ) {
    final code = _field(json, 'code', 32);
    final enabled = json['enabled'];
    _assetRevision(json, 'revision', 0);
    if (json.length != 5 ||
        enabled is! bool ||
        _assetCode.stringMatch(code) != code) {
      throw _invalid;
    }
    return FacilityCategory._(
      scope,
      _id(json),
      code,
      _assetLabel(json, 'label'),
      enabled,
    );
  }
}

enum FacilityState {
  available('Available'),
  unavailable('Unavailable'),
  retired('Retired');

  const FacilityState(this.label);
  final String label;
}

class PrivateFacility {
  const PrivateFacility._(
    this._scope,
    this._exact,
    this.code,
    this.label,
    this.capacity,
    this.state,
    this._revision,
  );
  final _FacilityScope _scope;
  final _FacilityId _exact;
  final String code;
  final String label;
  final int capacity;
  final FacilityState state;
  final int _revision;

  static PrivateFacility _parse(
    _FacilityScope scope,
    String category,
    Map<String, Object?> json,
  ) {
    final code = _field(json, 'code', 40);
    final parent = _id(json, 'categoryId');
    final capacity = json['capacity'];
    final state = switch (json['state']) {
      'AVAILABLE' => FacilityState.available,
      'UNAVAILABLE' => FacilityState.unavailable,
      'RETIRED' => FacilityState.retired,
      _ => throw _invalid,
    };
    final revision = _assetRevision(json, 'revision', 0);
    if (json.length != 7 ||
        parent != category ||
        _assetTag.stringMatch(code) != code ||
        capacity is! int ||
        capacity < 1 ||
        capacity > 10000 ||
        (revision == 0 && state != FacilityState.available) ||
        (revision < 2 && state == FacilityState.retired)) {
      throw _invalid;
    }
    return PrivateFacility._(
      scope,
      (parent, _id(json)),
      code,
      _assetLabel(json, 'label'),
      capacity,
      state,
      revision,
    );
  }
}

typedef _FacilityClock = ({DateTime schoolToday, String timezone});

class FacilityDetail {
  const FacilityDetail._(this.record, this.schedule, this.canReviewOwnUpcoming);
  final PrivateFacility record;
  final FacilityScheduleProof? schedule;
  final bool canReviewOwnUpcoming;
}

class FacilityScheduleProof {
  const FacilityScheduleProof._(this.record, this._clock);
  final PrivateFacility record;
  final _FacilityClock _clock;
  DateTime get schoolToday => _clock.schoolToday;
  String get timezone => _clock.timezone;
  DateTime get earliest => schoolToday.subtract(const Duration(days: 30));
  DateTime get latest => schoolToday.add(const Duration(days: 90));

  bool _allows(DateTime start, DateTime end) =>
      !start.isBefore(earliest) &&
      !end.isAfter(latest) &&
      !end.isBefore(start) &&
      end.difference(start).inDays <= 30;
}

class FacilityScheduleSelection {
  const FacilityScheduleSelection._(this._proof, this.from, this.to);
  final FacilityScheduleProof _proof;
  final DateTime from;
  final DateTime to;
  String get timezone => _proof.timezone;

  static FacilityScheduleSelection? review(
    FacilityScheduleProof proof,
    String start,
    String end,
  ) {
    try {
      final from = _date({'date': start.trim()}, 'date');
      final to = _date({'date': end.trim()}, 'date');
      return proof._allows(from, to)
          ? FacilityScheduleSelection._(proof, from, to)
          : null;
    } on DirectoryFailure {
      return null;
    }
  }
}

enum FacilityReservationState {
  booked('Booked'),
  cancelled('Cancelled');

  const FacilityReservationState(this.label);
  final String label;
}

final _facilityBookingWire = RegExp(
  r'^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:00(?:Z|[+-][0-9]{2}:[0-9]{2})$',
);

/// An endpoint's original booking-time wall clock with its explicit offset.
/// [schoolDay] is a date-only carrier, not a conversion from [instant].
class FacilityBookingTime {
  const FacilityBookingTime._(
    this.schoolDay,
    this.hour,
    this.minute,
    this.offset,
    this.instant,
  );
  final DateTime schoolDay;
  final int hour;
  final int minute;
  final String offset;
  final DateTime instant;

  static FacilityBookingTime _parse(Map<String, Object?> json, String key) {
    final raw = _field(json, key, 25);
    if (_facilityBookingWire.stringMatch(raw) != raw) throw _invalid;
    final instant = _directoryInstant(json, key).toUtc();
    final date = _date({'day': raw.substring(0, 10)}, 'day');
    return FacilityBookingTime._(
      date,
      int.parse(raw.substring(11, 13)),
      int.parse(raw.substring(14, 16)),
      raw.endsWith('Z') ? 'UTC' : 'UTC${raw.substring(19)}',
      instant,
    );
  }
}

class FacilityReservation {
  const FacilityReservation._(
    this._key,
    this.starts,
    this.ends,
    this.bookingTimezone,
    this.state,
  );
  final String _key;
  final FacilityBookingTime starts;
  final FacilityBookingTime ends;
  final String bookingTimezone;
  final FacilityReservationState state;

  static FacilityReservation _parse(
    FacilityScheduleSelection selection,
    Map<String, Object?> json,
  ) {
    // Only the bounded schedule projection is allowed: no booking-owner or
    // personnel fields can be present on a private mobile page.
    if (json.length != 6) throw _invalid;
    final start = FacilityBookingTime._parse(json, 'startsAt');
    final end = FacilityBookingTime._parse(json, 'endsAt');
    final zone = _facilityZone(json);
    final state = switch (json['state']) {
      'BOOKED' => FacilityReservationState.booked,
      'CANCELLED' => FacilityReservationState.cancelled,
      _ => throw _invalid,
    };
    final revision = _assetRevision(json, 'revision', 0);
    final duration = end.instant.difference(start.instant);
    // An exact local overlap is decided by the server's current IANA zone.
    // This generous bound only rejects times impossible in any valid offset.
    final possibleStart = selection.from.subtract(const Duration(hours: 18));
    final possibleEnd = selection.to.add(const Duration(days: 1, hours: 18));
    final sameBookingDay =
        start.schoolDay == end.schoolDay ||
        (end.schoolDay == start.schoolDay.add(const Duration(days: 1)) &&
            end.hour == 0 &&
            end.minute == 0);
    if (revision != (state == FacilityReservationState.booked ? 0 : 1) ||
        !sameBookingDay ||
        duration < const Duration(minutes: 15) ||
        duration > const Duration(hours: 8) ||
        !end.instant.isAfter(possibleStart) ||
        !start.instant.isBefore(possibleEnd)) {
      throw _invalid;
    }
    return FacilityReservation._(_id(json), start, end, zone, state);
  }
}

List<FacilityReservation> _parseOwnUpcomingFacilities(
  _StaffCategoryWire wire,
  FacilityScheduleSelection selection,
) {
  wire._require(0x5b);
  final rows = <FacilityReservation>[];
  final ids = <String>{};
  if (!wire._take(0x5d)) {
    do {
      if (rows.length >= 100) throw _invalid;
      final row = FacilityReservation._parse(
        selection,
        wire._object(
          6,
          (key) => switch (key) {
            'id' || 'startsAt' || 'endsAt' || 'timezone' || 'state' =>
              wire._string(),
            'revision' => wire._revision(),
            _ => throw _invalid,
          },
        ),
      );
      final previous = rows.lastOrNull;
      final order = previous?.starts.instant.compareTo(row.starts.instant);
      if (row.state != FacilityReservationState.booked ||
          !ids.add(row._key) ||
          (order != null &&
              (order > 0 || (order == 0 && previous!._key.compareTo(row._key) >= 0)))) {
        throw _invalid;
      }
      rows.add(row);
    } while (wire._take(0x2c));
    wire._require(0x5d);
  }
  return List.unmodifiable(rows);
}

String _facilityZone(Map<String, Object?> json) {
  final zone = _field(json, 'timezone', 64);
  if (_transportZoneLabel.stringMatch(zone) != zone) throw _invalid;
  return zone;
}

class FacilityScheduleCursor {
  const FacilityScheduleCursor._(
    this._scope,
    this._exact,
    this._clock,
    this._from,
    this._to,
    this._last,
  );
  final _FacilityScope _scope;
  final _FacilityId _exact;
  final _FacilityClock _clock;
  final DateTime _from;
  final DateTime _to;
  final String _last;
}

class FacilitySchedulePage {
  const FacilitySchedulePage._(this.record, this.reservations, this.next);
  final PrivateFacility record;
  final List<FacilityReservation> reservations;
  final FacilityScheduleCursor? next;
}

extension OwnUpcomingFacilityGrant on SchoolMembership {
  bool get canReadOwnUpcomingFacilities =>
      canReadFacilityCatalogue &&
      permissions.contains('facilities.reservations.book');
}

typedef OwnUpcomingFacilities = ({
  DateTime from,
  DateTime to,
  String windowTimezone,
  List<FacilityReservation> reservations,
});

extension OwnFacilityCancellationGrant on SchoolMembership {
  bool get canCheckOwnFacilityCancellation =>
      canReadFacilityCatalogue &&
      canReadFacilitySchedule &&
      permissions.contains('facilities.reservations.book');
}

extension SchoolFacilityDirectory on SchoolDirectory {
  _FacilityScope _facilityScope(SchoolMembership school) => (
    _facilitiesAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  String _facilityRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/facilities';

  String _facilityPath(SchoolMembership school, _FacilityId exact) =>
      '${_facilityRoot(school)}/categories/${exact.$1}/items/${exact.$2}';

  Future<({bool schedule, bool book, _FacilityClock clock})>
  _facilityCapability(
    SchoolMembership school,
    _FacilityScope scope,
    CancelToken? cancel, {
    bool exactPrivate = false,
  }) async {
    if (!school.canReadFacilityCatalogue || scope != _facilityScope(school)) {
      throw _forbidden;
    }
    final (catalogue, calendar, book, clock) = await _read(
      '${_facilityRoot(school)}/capabilities',
      cancel: cancel,
      retryUnauthorized: !exactPrivate,
      requireCompleteResponse: exactPrivate,
      requirePrivateNoStore: exactPrivate,
      requireExactUtf8JsonMediaType: exactPrivate,
      rawJsonByteLimit: exactPrivate ? 1024 : null,
      parse: (raw) {
        final Object? json;
        if (exactPrivate) {
          if (raw is! String) throw _invalid;
          final wire = _StaffCategoryWire(raw);
          json = wire._object(
            7,
            (key) => switch (key) {
              'canReadCatalogue' ||
              'canManageCatalogue' ||
              'canReadReservations' ||
              'canBook' ||
              'canManageReservations' => wire._boolean(),
              'schoolToday' || 'timezone' => wire._string(),
              _ => throw _invalid,
            },
          );
          wire._end();
        } else {
          json = raw;
        }
        if (json is! Map<String, Object?>) throw _invalid;
        final catalogue = json['canReadCatalogue'];
        final calendar = json['canReadReservations'];
        final book = json['canBook'];
        if (json.length != 7 ||
            catalogue is! bool ||
            calendar is! bool ||
            json['canManageCatalogue'] is! bool ||
            book is! bool ||
            json['canManageReservations'] is! bool) {
          throw _invalid;
        }
        return (
          catalogue,
          calendar,
          book,
          (
            schoolToday: _date(json, 'schoolToday'),
            timezone: _facilityZone(json),
          ),
        );
      },
    );
    if (!catalogue || scope != _facilityScope(school)) throw _forbidden;
    return (
      schedule: calendar && school.canReadFacilitySchedule,
      book: book,
      clock: clock,
    );
  }

  Future<FacilityCataloguePage<FacilityCategory>> facilityCategories(
    SchoolMembership school, {
    FacilityCatalogueCursor? after,
    CancelToken? cancel,
  }) => _browseFacilities(
    school,
    null,
    after,
    cancel,
    FacilityCategory._parse,
    (row) => row._key,
  );

  Future<FacilityCataloguePage<PrivateFacility>> categoryFacilities(
    SchoolMembership school,
    FacilityCategory category, {
    FacilityCatalogueCursor? after,
    CancelToken? cancel,
  }) {
    if (category._scope != _facilityScope(school)) {
      return Future.error(_forbidden);
    }
    return _browseFacilities(
      school,
      category._key,
      after,
      cancel,
      (scope, row) => PrivateFacility._parse(scope, category._key, row),
      (row) => row._exact.$2,
    );
  }

  Future<FacilityCataloguePage<T>> _browseFacilities<T>(
    SchoolMembership school,
    String? category,
    FacilityCatalogueCursor? after,
    CancelToken? cancel,
    T Function(_FacilityScope, Map<String, Object?>) parse,
    String Function(T) key,
  ) async {
    final scope = _facilityScope(school);
    if (after != null &&
        (after._scope != scope || after._category != category)) {
      throw _forbidden;
    }
    await _facilityCapability(school, scope, cancel);
    final root = '${_facilityRoot(school)}/categories';
    final rows = await _get(
      category == null ? root : '$root/$category/items',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      cancel: cancel,
      parse: (row) => parse(scope, row),
    );
    if (scope != _facilityScope(school)) throw _forbidden;
    _validateFacilityOrder(rows, after?._last, key);
    return FacilityCataloguePage._(
      List.unmodifiable(rows),
      rows.length == SchoolDirectory.pageSize
          ? FacilityCatalogueCursor._(scope, category, key(rows.last))
          : null,
    );
  }

  Future<FacilityDetail> facilityDetail(
    SchoolMembership school,
    PrivateFacility selected, {
    CancelToken? cancel,
  }) async {
    final scope = _facilityScope(school);
    if (selected._scope != scope) throw _forbidden;
    final permitted = await _facilityCapability(school, scope, cancel);
    final exact = await _getObject(
      _facilityPath(school, selected._exact),
      cancel: cancel,
      parse: (row) => PrivateFacility._parse(scope, selected._exact.$1, row),
    );
    if (scope != _facilityScope(school) ||
        exact._exact != selected._exact ||
        exact.code != selected.code) {
      throw _forbidden;
    }
    final unchanged = exact._revision == selected._revision;
    if (exact._revision < selected._revision ||
        (unchanged &&
            (exact.label != selected.label ||
                exact.capacity != selected.capacity ||
                exact.state != selected.state)) ||
        (!unchanged && selected.state == FacilityState.retired)) {
      throw _invalid;
    }
    return FacilityDetail._(
      exact,
      permitted.schedule
          ? FacilityScheduleProof._(exact, permitted.clock)
          : null,
      school.canReadOwnUpcomingFacilities && permitted.book,
    );
  }

  Future<FacilitySchedulePage> facilitySchedule(
    SchoolMembership school,
    FacilityScheduleSelection selection, {
    FacilityScheduleCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _facilityScope(school);
    final proof = selection._proof;
    final selected = proof.record;
    if (selected._scope != scope ||
        !school.canReadFacilitySchedule ||
        (after != null &&
            (after._scope != scope ||
                after._exact != selected._exact ||
                after._clock != proof._clock ||
                after._from != selection.from ||
                after._to != selection.to))) {
      throw _forbidden;
    }
    final current = await facilityDetail(school, selected, cancel: cancel);
    final window = current.schedule;
    if (window == null) throw _forbidden;
    if (window._clock != proof._clock ||
        !window._allows(selection.from, selection.to)) {
      throw _invalidDate;
    }
    final rows = await _get(
      '${_facilityPath(school, selected._exact)}/reservations',
      query: {
        'from': _schoolDatePath(selection.from),
        'to': _schoolDatePath(selection.to),
        'limit': SchoolDirectory.pageSize,
        'after': ?after?._last,
      },
      cancel: cancel,
      badRequest: _invalidDate,
      parse: (row) => FacilityReservation._parse(selection, row),
    );
    if (scope != _facilityScope(school)) throw _forbidden;
    _validateFacilityOrder(rows, after?._last, (row) => row._key);
    // The dates are interpreted in the current school zone, independently of
    // each booking's stored zone. Don't publish rows from a drifting window.
    final afterRead = await _facilityCapability(school, scope, cancel);
    if (!afterRead.schedule) throw _forbidden;
    if (afterRead.clock != proof._clock) throw _invalidDate;
    return FacilitySchedulePage._(
      current.record,
      List.unmodifiable(rows),
      rows.length == SchoolDirectory.pageSize
          ? FacilityScheduleCursor._(
              scope,
              selected._exact,
              proof._clock,
              selection.from,
              selection.to,
              rows.last._key,
            )
          : null,
    );
  }

  /// Read only this member's future bookings in one already verified room.
  Future<OwnUpcomingFacilities> ownUpcomingFacilityReservations(
    SchoolMembership school,
    PrivateFacility selected, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(
    cancel,
    (request) async {
      final scope = selected._scope;
      void assertCurrent() {
        if (cancel.isCancelled ||
            request.isCancelled ||
            _session.phase != SessionPhase.signedIn ||
            _session.protectedReadsSuspended ||
            !school.canReadOwnUpcomingFacilities ||
            scope != _facilityScope(school)) {
          throw _forbidden;
        }
      }

      Future<_FacilityClock> prove() async {
        assertCurrent();
        final matching = (await _readMemberships(
          cancel: request,
          retryUnauthorized: false,
          requireCompleteResponse: true,
          exactPrivateJson: true,
        )).where((member) => member.id == school.id);
        if (matching.length != 1 ||
            !matching.single.canReadOwnUpcomingFacilities) {
          throw _forbidden;
        }
        final access = await _facilityCapability(
          school, scope, request, exactPrivate: true,
        );
        assertCurrent();
        if (!access.book) throw _forbidden;
        return access.clock;
      }

      final clock = await prove();
      final from = clock.schoolToday;
      final to = from.add(const Duration(days: 6));
      final proof = FacilityScheduleProof._(selected, clock);
      final selection = FacilityScheduleSelection._(proof, from, to);
      final result = await _read<OwnUpcomingFacilities>(
        '${_facilityPath(school, selected._exact)}/reservations/mine/upcoming',
        query: {'from': _schoolDatePath(from), 'to': _schoolDatePath(to)},
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        requirePrivateNoStore: true,
        requireExactUtf8JsonMediaType: true,
        rawJsonByteLimit: 65536,
        parse: (raw) {
          if (raw is! String) throw _invalid;
          final wire = _StaffCategoryWire(raw);
          final envelope = wire._object(
            7,
            (key) => switch (key) {
              'schoolId' || 'categoryId' || 'facilityId' ||
              'from' || 'to' || 'windowTimezone' => wire._string(),
              'reservations' => _parseOwnUpcomingFacilities(wire, selection),
              _ => throw _invalid,
            },
          );
          wire._end();
          if (_id(envelope, 'schoolId') != school.id ||
              _id(envelope, 'categoryId') != selected._exact.$1 ||
              _id(envelope, 'facilityId') != selected._exact.$2 ||
              _date(envelope, 'from') != from ||
              _date(envelope, 'to') != to ||
              envelope['windowTimezone'] != clock.timezone) {
            throw _forbidden;
          }
          return (
            from: from,
            to: to,
            windowTimezone: clock.timezone,
            reservations: envelope['reservations']! as List<FacilityReservation>,
          );
        },
      );
      if (await prove() != clock) throw _invalid;
      assertCurrent();
      return result;
    },
  );

  /// Check only the already selected cancelled row, not anyone's booking history.
  Future<bool> checkOwnFacilityCancellation(
    SchoolMembership school,
    FacilitySchedulePage page,
    FacilityReservation row, {
    required CancelToken cancel,
  }) async {
    final room = page.record;
    final scope = room._scope;
    void current() {
      if (cancel.isCancelled ||
          _session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          scope != _facilityScope(school) ||
          !school.canCheckOwnFacilityCancellation ||
          row.state != FacilityReservationState.cancelled ||
          !page.reservations.any((candidate) => identical(candidate, row))) {
        throw _forbidden;
      }
    }

    Future<void> proveAuthority() async {
      current();
      final memberships = await _readMemberships(
        cancel: cancel,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      );
      current();
      final matching = memberships.where((member) => member.id == school.id);
      if (matching.length != 1 ||
          !matching.single.canCheckOwnFacilityCancellation) {
        throw _forbidden;
      }
      final allowed = await _facilityCapability(
        school,
        scope,
        cancel,
        exactPrivate: true,
      );
      current();
      if (!allowed.schedule || !allowed.book) throw _forbidden;
    }

    Future<bool> verify() async {
      await proveAuthority();
      final recorded = await _read<bool>(
        '${_facilityPath(school, room._exact)}/reservations/${row._key}/own-cancellation',
        cancel: cancel,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        requirePrivateNoStore: true,
        requireExactUtf8JsonMediaType: true,
        rawJsonByteLimit: 512,
        parse: (raw) {
          if (raw is! String) throw _invalid;
          final wire = _StaffCategoryWire(raw);
          final exact = wire._object(
            3,
            (key) => switch (key) {
              'id' || 'state' => wire._string(),
              'revision' => wire._revision(),
              _ => throw _invalid,
            },
          );
          wire._end();
          if (_id(exact) != row._key ||
              exact['state'] != 'CANCELLED' ||
              exact['revision'] != 1) {
            throw _invalid;
          }
          return true;
        },
      );
      await proveAuthority();
      return recorded;
    }

    // A response can stop sending chunks without closing. Do not keep the
    // row busy or await transport cleanup past this one explicit observation.
    return verify().timeout(
      const Duration(seconds: 15),
      onTimeout: () {
        if (!cancel.isCancelled) cancel.cancel();
        throw _unavailable;
      },
    );
  }
}

void _validateFacilityOrder<T>(
  List<T> rows,
  String? after,
  String Function(T) key,
) {
  if (rows.length > SchoolDirectory.pageSize) throw _invalid;
  var last = after;
  for (final row in rows) {
    final id = key(row);
    if (last != null && id.compareTo(last) <= 0) throw _invalid;
    last = id;
  }
}
