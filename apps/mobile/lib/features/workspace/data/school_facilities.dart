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
    this._revision,
    this._origin,
  );
  final _FacilityScope _scope;
  final String _key;
  final String code;
  final String label;
  final bool enabled;
  final int _revision;
  final FacilityCatalogueCursor? _origin;

  static FacilityCategory _parse(
    _FacilityScope scope,
    Map<String, Object?> json, {
    FacilityCatalogueCursor? origin,
  }) {
    final code = _field(json, 'code', 32);
    final enabled = json['enabled'];
    final revision = _assetRevision(json, 'revision', 0);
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
      revision,
      origin,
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
  PrivateFacility record,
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
    (scope, row) => FacilityCategory._parse(scope, row, origin: after),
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
            record: selected,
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

typedef _FacilityMoveInterval = (String, String, String);
enum FacilityMoveOutcome { notSent, uncertain, recorded, observed }

final class ReviewedOwnFacilityMove {
  ReviewedOwnFacilityMove._(this._room, this._row, this._source, this._target, this._fingerprint, this._token, this._epochs);
  PrivateFacility? _room;
  FacilityReservation? _row;
  _FacilityMoveInterval? _source, _target;
  String? _fingerprint, _token;
  final (Object, Object) _epochs;
  Object? _owner;
  bool _used = false;
  String get sourceStart => _source?.$1 ?? '';
  String get sourceEnd => _source?.$2 ?? '';
  String get sourceZone => _source?.$3 ?? '';
  String get targetStart => _target?.$1 ?? '';
  String get targetEnd => _target?.$2 ?? '';
  String get targetZone => _target?.$3 ?? '';
  void forget() { _room = null; _row = null; _source = null; _target = null; _fingerprint = null; _token = null; }
}
final class _FacilityMoveFence {
  _FacilityMoveFence(this.generation);
  final int generation;
  final salt = (Random.secure().nextInt(1 << 30), Random.secure().nextInt(1 << 30));
  final epochs = <int, Object>{};
  final pending = <int, Object>{};
  (int, int) keys(PrivateFacility room, FacilityReservation row, _FacilityMoveInterval target) => (
    Object.hash(salt, 'source', room._scope.$2, room._exact, row._key),
    Object.hash(salt, 'target', room._scope.$2, room._exact,
        DateTime.parse(target.$1).toUtc(), DateTime.parse(target.$2).toUtc()),
  );
  Object? _epoch(int key) {
    if (epochs.containsKey(key)) return epochs[key];
    if (epochs.length >= 2048) return null;
    return epochs[key] = Object();
  }
  (Object, Object)? review((int, int) keys) {
    if (keys.$1 == keys.$2 || pending.containsKey(keys.$1) || pending.containsKey(keys.$2)) return null;
    final a = _epoch(keys.$1), b = _epoch(keys.$2);
    return a == null || b == null ? null : (a, b);
  }
  Object? claim((int, int) keys, (Object, Object) prior) {
    if (review(keys) != prior) return null;
    final owner = Object();
    for (final key in [keys.$1, keys.$2]) {
      pending[key] = owner;
      epochs[key] = Object();
    }
    return owner;
  }
  void finish((int, int) keys, Object owner) {
    for (final key in [keys.$1, keys.$2]) {
      if (identical(pending[key], owner)) pending.remove(key);
    }
  }
}
final _facilityMoveFences = Expando<_FacilityMoveFence>();
final _facilityMoveFingerprint = RegExp(r'^[a-f0-9]{64}$');
String _facilityMoveOffset(String value) => value.endsWith('Z') ? '${value.substring(0, value.length - 1)}+00:00' : value;
String _facilityOriginalClock(FacilityBookingTime time) =>
    '${_schoolDatePath(time.schoolDay)}T${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}:00${time.offset == 'UTC' ? '+00:00' : time.offset.substring(3)}';
_FacilityMoveInterval _facilityOriginalInterval(FacilityReservation row) =>
    (_facilityOriginalClock(row.starts), _facilityOriginalClock(row.ends), row.bookingTimezone);
_FacilityMoveInterval _facilityMoveInterval(String start, String end, String zone) {
  final a = _facilityMoveOffset(start), b = _facilityMoveOffset(end);
  final fields = {'startsAt': a, 'endsAt': b, 'timezone': zone};
  final first = FacilityBookingTime._parse(fields, 'startsAt'), last = FacilityBookingTime._parse(fields, 'endsAt');
  final duration = last.instant.difference(first.instant);
  if (duration < const Duration(minutes: 15) || duration > const Duration(hours: 8) ||
      (first.schoolDay != last.schoolDay &&
          !(last.schoolDay == first.schoolDay.add(const Duration(days: 1)) && last.hour == 0 && last.minute == 0))) {
    throw _invalid;
  }
  return (a, b, _facilityZone(fields));
}
_FacilityMoveInterval _readFacilityMoveInterval(_StaffCategoryWire wire) {
  final json = wire._object(3, (_) => wire._string());
  return _facilityMoveInterval(_field(json, 'startsAt', 25), _field(json, 'endsAt', 25), _field(json, 'timezone', 64));
}
String _facilityMoveDestination(String fingerprint) {
  final bytes = sha256.convert(ascii.encode('eduverse-facility-move-reservation-v1:$fingerprint')).bytes.take(16).toList();
  bytes[6] = (bytes[6] & 15) | 128;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
bool _facilityMovePrivate(Headers headers) {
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

extension ReviewedOwnFacilityMoveDirectory on SchoolDirectory {
  _FacilityMoveFence _facilityMoveFence() {
    var fence = _facilityMoveFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _FacilityMoveFence(_session.generation);
      _facilityMoveFences[this] = fence;
    }
    return fence;
  }
  void _requireFacilityMove(SchoolMembership school, PrivateFacility room, CancelToken cancel) {
    if (cancel.isCancelled) throw _unavailable;
    if (!school.canReadOwnUpcomingFacilities || room._scope != _facilityScope(school) ||
        _session.phase != SessionPhase.signedIn || _session.protectedReadsSuspended) {
      throw _forbidden;
    }
  }
  Future<AccessLease> _facilityMoveLease(SchoolMembership school, PrivateFacility room, String token, CancelToken cancel) async {
    _requireFacilityMove(school, room, cancel);
    final lease = await _session.access();
    _requireFacilityMove(school, room, cancel);
    if (!_session.isCurrent(lease) || lease.token != token) throw _signedOut;
    return lease;
  }
  Future<_FacilityClock> _proveFacilityMove(SchoolMembership school, PrivateFacility room, String token, CancelToken cancel) async {
    await _facilityMoveLease(school, room, token, cancel);
    final rows = await _readMemberships(cancel: cancel, retryUnauthorized: false, requireCompleteResponse: true, exactPrivateJson: true);
    final exact = rows.where((member) => member.id == school.id);
    if (exact.length != 1 || !exact.single.canReadOwnUpcomingFacilities) throw _forbidden;
    final capability = await _facilityCapability(school, room._scope, cancel, exactPrivate: true);
    await _facilityMoveLease(school, room, token, cancel);
    if (!capability.book) throw _forbidden;
    return capability.clock;
  }
  bool canReviewOwnFacilityMove(SchoolMembership school, OwnUpcomingFacilities page, FacilityReservation row) =>
      school.canReadOwnUpcomingFacilities && page.record._scope == _facilityScope(school) &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      row.state == FacilityReservationState.booked && page.reservations.any((candidate) => identical(candidate, row));
  Future<String> _facilityMoveRequest(SchoolMembership school, PrivateFacility room, String token, CancelToken request,
      String path, {Map<String, Object?>? query, Map<String, Object?>? body, void Function()? onSend}) async {
    final lease = await _facilityMoveLease(school, room, token, request);
    void live() {
      _requireFacilityMove(school, room, request);
      if (!_session.isCurrent(lease)) throw _signedOut;
    }
    live();
    onSend?.call();
    final response = await _dio.request<ResponseBody>(path, queryParameters: query, data: body, cancelToken: request,
      options: Options(method: body == null ? 'GET' : 'POST', followRedirects: false,
        responseType: ResponseType.stream, receiveDataWhenStatusError: false,
        validateStatus: (status) => status == 200 || (body != null && status == 201),
        contentType: body == null ? null : Headers.jsonContentType,
        headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json', 'Cache-Control': 'no-store'}));
    live();
    final reply = response.data;
    if (reply == null || !_facilityMovePrivate(response.headers)) {
      request.cancel();
      throw _invalid;
    }
    final raw = await readBoundedUtf8Body(reply.stream, maxBytes: 4096, ensureCurrent: live, abort: request.cancel);
    final length = response.headers.value('content-length'), encoding = response.headers.value('content-encoding')?.trim().toLowerCase();
    if (length != null && (encoding == null || encoding == 'identity') && int.tryParse(length.trim()) != utf8.encode(raw).length) {
      throw _invalid;
    }
    await _facilityMoveLease(school, room, token, request);
    if (body != null && response.statusCode == 201) {
      // A new successful replacement cannot already be recorded as cancelled in its creation receipt.
      final wire = _StaffCategoryWire(raw);
      final record = wire._object(5, (key) => switch (key) {
        'source' || 'target' => _readFacilityMoveInterval(wire),
        'destinationCancelled' => wire._boolean(),
        _ => wire._string(),
      });
      wire._end();
      if (record['destinationCancelled'] != false) throw _invalid;
    }
    return raw;
  }
  String _facilityMoveRoot(SchoolMembership school, PrivateFacility room, FacilityReservation row) =>
      '${_facilityPath(school, room._exact)}/reservations/${row._key}';
  Future<String> _exactFacilityMoveReview(SchoolMembership school, PrivateFacility room, FacilityReservation row,
      _FacilityMoveInterval source, _FacilityMoveInterval target, String token, CancelToken request) async {
    final clock = await _proveFacilityMove(school, room, token, request);
    if (clock.timezone != target.$3) throw _forbidden;
    final raw = await _facilityMoveRequest(school, room, token, request, '${_facilityMoveRoot(school, room, row)}/reschedule-review',
      query: {'startsAt': target.$1, 'endsAt': target.$2});
    final wire = _StaffCategoryWire(raw);
    final result = wire._object(5, (key) => switch (key) {
      'source' || 'target' => _readFacilityMoveInterval(wire),
      'reviewedOriginalRevision' => wire._revision(),
      'originalReservationId' || 'fingerprint' => wire._string(),
      _ => throw _invalid,
    });
    wire._end();
    final fp = result['fingerprint'];
    if (result['originalReservationId'] != row._key || result['reviewedOriginalRevision'] != 0 ||
        result['source'] != source || result['target'] != target || fp is! String || _facilityMoveFingerprint.stringMatch(fp) != fp) {
      throw _invalid;
    }
    if ((await _proveFacilityMove(school, room, token, request)).timezone != target.$3) throw _forbidden;
    return fp;
  }
  Future<ReviewedOwnFacilityMove> prepareOwnFacilityMove(SchoolMembership school, OwnUpcomingFacilities page,
      FacilityReservation row, String starts, String ends, {required CancelToken cancel}) async {
    if (!canReviewOwnFacilityMove(school, page, row)) throw _forbidden;
    final room = page.record, source = _facilityOriginalInterval(row), target = _facilityMoveInterval(starts, ends, page.windowTimezone);
    if (source == target) throw _invalid;
    final lease = await _session.access();
    final token = lease.token, fence = _facilityMoveFence(), keys = fence.keys(room, row, target), epochs = fence.review(keys);
    if (epochs == null) throw _forbidden;
    final fp = await _withStaffFollowupTransport(cancel,
        (request) => _exactFacilityMoveReview(school, room, row, source, target, token, request));
    await _facilityMoveLease(school, room, token, cancel);
    if (fence.review(keys) != epochs) throw _forbidden;
    return ReviewedOwnFacilityMove._(room, row, source, target, fp, token, epochs);
  }
  bool _parseFacilityMoveReceipt(String raw, FacilityReservation row, _FacilityMoveInterval source,
      _FacilityMoveInterval target, String fp) {
    final wire = _StaffCategoryWire(raw);
    final result = wire._object(5, (key) => switch (key) {
      'source' || 'target' => _readFacilityMoveInterval(wire),
      'destinationCancelled' => wire._boolean(),
      'originalReservationId' || 'destinationReservationId' => wire._string(),
      _ => throw _invalid,
    });
    wire._end();
    if (result['originalReservationId'] != row._key || result['destinationReservationId'] != _facilityMoveDestination(fp) ||
        result['destinationReservationId'] == row._key || result['source'] != source || result['target'] != target) {
      throw _invalid;
    }
    return result['destinationCancelled']! as bool;
  }
  Future<bool> _facilityMoveReceipt(SchoolMembership school, PrivateFacility room, FacilityReservation row,
      _FacilityMoveInterval source, _FacilityMoveInterval target, String fp, String token, CancelToken request) async {
    await _proveFacilityMove(school, room, token, request);
    final raw = await _facilityMoveRequest(school, room, token, request, '${_facilityMoveRoot(school, room, row)}/reschedule-receipt',
      query: {'startsAt': target.$1, 'endsAt': target.$2, 'timezone': target.$3, 'expectedFingerprint': fp});
    final cancelled = _parseFacilityMoveReceipt(raw, row, source, target, fp);
    await _proveFacilityMove(school, room, token, request);
    return cancelled;
  }
  Future<FacilityMoveOutcome> confirmOwnFacilityMove(SchoolMembership school, ReviewedOwnFacilityMove review,
      {required CancelToken cancel}) async {
    final room = review._room, row = review._row, source = review._source, target = review._target, fp = review._fingerprint, token = review._token;
    if (room == null || row == null || source == null || target == null || fp == null || token == null || review._used) {
      return FacilityMoveOutcome.notSent;
    }
    var sent = false;
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        if (await _exactFacilityMoveReview(school, room, row, source, target, token, request) != fp) {
          return FacilityMoveOutcome.notSent;
        }
        final fence = _facilityMoveFence(), keys = fence.keys(room, row, target);
        final raw = await _facilityMoveRequest(school, room, token, request, '${_facilityMoveRoot(school, room, row)}/reschedule',
          body: {'startsAt': target.$1, 'endsAt': target.$2, 'timezone': target.$3, 'expectedFingerprint': fp},
          onSend: () {
            _requireFacilityMove(school, room, cancel);
            if (review._used || review._fingerprint != fp) throw _forbidden;
            final owner = fence.claim(keys, review._epochs);
            if (owner == null) throw _forbidden;
            review._owner = owner;
            review._used = true;
            sent = true;
          });
        final recordedCancelled = _parseFacilityMoveReceipt(raw, row, source, target, fp);
        final observedCancelled = await _facilityMoveReceipt(school, room, row, source, target, fp, token, request);
        await _facilityMoveLease(school, room, token, cancel);
        if (recordedCancelled && !observedCancelled) throw _invalid;
        fence.finish(keys, review._owner!);
        return FacilityMoveOutcome.recorded;
      });
    } catch (_) {
      return sent ? FacilityMoveOutcome.uncertain : FacilityMoveOutcome.notSent;
    }
  }
  Future<FacilityMoveOutcome> checkOwnFacilityMove(SchoolMembership school, ReviewedOwnFacilityMove review,
      {required CancelToken cancel}) async {
    final room = review._room, row = review._row, source = review._source, target = review._target, fp = review._fingerprint,
      token = review._token, owner = review._owner;
    if (room == null || row == null || source == null || target == null || fp == null || token == null || owner == null) {
      return FacilityMoveOutcome.uncertain;
    }
    try {
      await _withStaffFollowupTransport(cancel, (request) => _facilityMoveReceipt(school, room, row, source, target, fp, token, request));
      await _facilityMoveLease(school, room, token, cancel);
      if (review._fingerprint != fp) return FacilityMoveOutcome.uncertain;
      final fence = _facilityMoveFence();
      fence.finish(fence.keys(room, row, target), owner);
      return FacilityMoveOutcome.observed;
    } catch (_) {
      return FacilityMoveOutcome.uncertain;
    }
  }
}


enum FacilityRoomCreationOutcome { recorded, uncertain, notSent }

final class FacilityRoomCreationReview {
  FacilityRoomCreationReview._(this.category, this.code, this.label, this.capacity);
  final FacilityCategory category;
  final String code, label;
  final int capacity;
  bool _started = false;
  bool _sent = false;
}

final _facilityRoomCreationAttempts = Expando<(int, Set<(String, String, String)>)>();

extension FacilityRoomCreationDirectory on SchoolDirectory {
  bool canCreateFacilityRoom(SchoolMembership school, FacilityCategory category) =>
      school.canReviewFacilityUnavailable && category.enabled &&
      category._scope == _facilityScope(school) &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended;

  void _requireFacilityRoomCreation(SchoolMembership school, FacilityCategory category,
      CancelToken request) {
    if (request.isCancelled || !canCreateFacilityRoom(school, category)) {
      throw _forbidden;
    }
  }

  Future<void> _proveFacilityRoomCreation(SchoolMembership school, FacilityCategory category,
      CancelToken request) async {
    _requireFacilityRoomCreation(school, category, request);
    final members = await _readMemberships(cancel: request, retryUnauthorized: false,
        requireCompleteResponse: true, exactPrivateJson: true);
    _requireFacilityRoomCreation(school, category, request);
    final exact = members.where((row) => row.id == school.id).toList();
    if (exact.length != 1 || exact.single.slug != school.slug ||
        !exact.single.canReviewFacilityUnavailable) {
      throw _forbidden;
    }
    final enabled = await _readUnavailableWire(
      '${_facilityRoot(school)}/capabilities', request, parse: (wire) {
        final fields = wire._object(7, (name) => switch (name) {
          'canReadCatalogue' || 'canManageCatalogue' || 'canReadReservations' ||
          'canBook' || 'canManageReservations' => wire._boolean(),
          'schoolToday' || 'timezone' => wire._string(),
          _ => throw _invalid,
        });
        _date(fields, 'schoolToday');
        _facilityZone(fields);
        return fields['canReadCatalogue'] == true && fields['canManageCatalogue'] == true;
      });
    _requireFacilityRoomCreation(school, category, request);
    if (!enabled) throw _forbidden;
  }

  Future<void> _proveExactFacilityCategory(SchoolMembership school, FacilityCategory category,
      CancelToken request) async {
    await _proveFacilityRoomCreation(school, category, request);
    final origin = category._origin;
    if (origin != null && (origin._scope != category._scope || origin._category != null)) {
      throw _forbidden;
    }
    final rows = await _read<List<FacilityCategory>>(
      '${_facilityRoot(school)}/categories',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?origin?._last},
      cancel: request, retryUnauthorized: false, requireCompleteResponse: true,
      requirePrivateNoStore: true, requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 65536, parse: (raw) {
        if (raw is! String) throw _invalid;
        final wire = _StaffCategoryWire(raw);
        final result = <FacilityCategory>[];
        wire._require(0x5b);
        if (!wire._take(0x5d)) {
          do {
            if (result.length == SchoolDirectory.pageSize) throw _invalid;
            final fields = wire._object(5, (name) => switch (name) {
              'id' || 'code' || 'label' => wire._string(),
              'enabled' => wire._boolean(),
              'revision' => wire._revision(),
              _ => throw _invalid,
            });
            result.add(FacilityCategory._parse(category._scope, fields, origin: origin));
          } while (wire._take(0x2c));
          wire._require(0x5d);
        }
        wire._end();
        return result;
      });
    _validateFacilityOrder(rows, origin?._last, (row) => row._key);
    final exact = rows.where((row) => row._key == category._key).toList();
    if (exact.length != 1 || !exact.single.enabled || exact.single.code != category.code ||
        exact.single.label != category.label || exact.single._revision != category._revision) {
      throw _invalid;
    }
    await _proveFacilityRoomCreation(school, category, request);
  }

  Future<FacilityRoomCreationReview> reviewFacilityRoomCreation(
      SchoolMembership school, FacilityCategory category, String code, String label,
      int capacity, {required CancelToken cancel}) async {
    if (code.length > 40 || _assetTag.stringMatch(code) != code ||
        label.trim().isEmpty || label.length > 120 ||
        _appendJavaStrip(label) != label || !_wellFormedCurriculumAuthorUnicode(label) ||
        _assetControls.hasMatch(label) ||
        capacity < 1 || capacity > 10000) {
      throw _invalid;
    }
    await _proveExactFacilityCategory(school, category, cancel);
    return FacilityRoomCreationReview._(category, code, label, capacity);
  }

  Future<FacilityRoomCreationOutcome> confirmFacilityRoomCreation(
      SchoolMembership school, FacilityRoomCreationReview review,
      {required CancelToken cancel}) async {
    if (review._started) return FacilityRoomCreationOutcome.notSent;
    review._started = true;
    final category = review.category;
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        await _proveExactFacilityCategory(school, category, request);
        final lease = await _session.access();
        void current() {
          _requireFacilityRoomCreation(school, category, request);
          if (!_session.isCurrentBearer(lease)) throw _signedOut;
        }
        current();
        var attempts = _facilityRoomCreationAttempts[this];
        if (attempts == null || attempts.$1 != _session.generation) {
          attempts = (_session.generation, <(String, String, String)>{});
          _facilityRoomCreationAttempts[this] = attempts;
        }
        if (!attempts.$2.add((school.id, category._key, review.code))) {
          return FacilityRoomCreationOutcome.notSent;
        }
        review._sent = true;
        final response = await _dio.post<ResponseBody>(
          '${_facilityRoot(school)}/categories/${category._key}/items',
          data: {'code': review.code, 'label': review.label, 'capacity': review.capacity},
          cancelToken: request,
          options: Options(
            contentType: Headers.jsonContentType,
            responseType: ResponseType.stream, validateStatus: (status) => status == 201,
            receiveDataWhenStatusError: false, followRedirects: false,
            headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json',
              'Cache-Control': 'no-store'},
          ),
        );
        current();
        final body = response.data;
        if (body == null || response.statusCode != 201 ||
            !_staffFollowupPrivateReceipt(response.headers)) {
          request.cancel();
          return FacilityRoomCreationOutcome.uncertain;
        }
        final raw = await readBoundedUtf8Body(body.stream, maxBytes: 512,
            ensureCurrent: current, abort: request.cancel);
        final wire = _StaffCategoryWire(raw);
        final receipt = wire._object(2, (name) => switch (name) {
          'id' => wire._string(), 'revision' => wire._revision(), _ => throw _invalid,
        });
        wire._end();
        final id = _id(receipt);
        if (receipt['revision'] != 0) throw _invalid;
        await _proveFacilityRoomCreation(school, category, request);
        current();
        final exact = await _readUnavailableWire(_facilityPath(school, (category._key, id)),
          request, parse: (wire) => PrivateFacility._parse(category._scope, category._key,
            wire._object(7, (name) => switch (name) {
              'id' || 'categoryId' || 'code' || 'label' || 'state' => wire._string(),
              'capacity' || 'revision' => wire._revision(),
              _ => throw _invalid,
            })));
        current();
        if (exact._exact.$2 != id || exact.code != review.code || exact.label != review.label ||
            exact.capacity != review.capacity || exact.state != FacilityState.available ||
            exact._revision != 0) {
          throw _invalid;
        }
        await _proveFacilityRoomCreation(school, category, request);
        current();
        return FacilityRoomCreationOutcome.recorded;
      });
    } on DioException {
      return review._sent ? FacilityRoomCreationOutcome.uncertain : FacilityRoomCreationOutcome.notSent;
    } on DirectoryFailure {
      return review._sent ? FacilityRoomCreationOutcome.uncertain : FacilityRoomCreationOutcome.notSent;
    } on NoWorkspaceSession {
      return review._sent ? FacilityRoomCreationOutcome.uncertain : FacilityRoomCreationOutcome.notSent;
    } on FormatException {
      return review._sent ? FacilityRoomCreationOutcome.uncertain : FacilityRoomCreationOutcome.notSent;
    }
  }
}
