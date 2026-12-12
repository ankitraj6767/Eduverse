part of 'school_directory.dart';

const _facilityTriagePageSize = 12;
typedef _FacilityTriageAttempt = (String, _FacilityId, String, int);

extension StaffFacilityTriageGrant on SchoolMembership {
  bool get canReadStaffFacilityTriage =>
      canReadFacilityCatalogue &&
      permissions.contains('facilities.maintenance.read');

  bool get canManageStaffFacilityTriage =>
      canReadStaffFacilityTriage &&
      permissions.contains('facilities.maintenance.manage');
}

final class StaffFacilityTriageItem {
  const StaffFacilityTriageItem._(
    this._scope,
    this._room,
    this._id,
    this.kind,
    this.state,
    this._revision,
    this.reportedAt,
    this.changedAt,
  );

  final _FacilityScope _scope;
  final _FacilityId _room;
  final String _id;
  final FacilityMaintenanceKind kind;
  final FacilityMaintenanceState state;
  final int _revision;
  final DateTime reportedAt, changedAt;

  bool get _open => state == FacilityMaintenanceState.open && _revision == 0;

  bool _sameItem(StaffFacilityTriageItem other) =>
      _scope == other._scope &&
      _room == other._room &&
      _id == other._id &&
      kind == other.kind &&
      reportedAt == other.reportedAt;
}

final class StaffFacilityTriageCursor {
  const StaffFacilityTriageCursor._(this._scope, this._room, this._last);
  final _FacilityScope _scope;
  final _FacilityId _room;
  final String _last;
}

final class StaffFacilityTriagePage {
  const StaffFacilityTriagePage._(this.items, this.next, this.canReview);
  final List<StaffFacilityTriageItem> items;
  final StaffFacilityTriageCursor? next;
  final bool canReview;
}

final class StaffFacilityTriageReview {
  const StaffFacilityTriageReview._(this.item);
  final StaffFacilityTriageItem item;
}

enum StaffFacilityTriageIssue { stale, attempted, unconfirmed }

final class StaffFacilityTriageFailure implements Exception {
  const StaffFacilityTriageFailure(this.issue);
  final StaffFacilityTriageIssue issue;
}

final class _FacilityTriageLedger {
  _FacilityTriageLedger(this.generation);
  final int generation;
  final attempts = <_FacilityTriageAttempt>{};
}

final _facilityTriageLedgers = Expando<_FacilityTriageLedger>();

extension StaffFacilityTriageDirectory on SchoolDirectory {
  void _requireFacilityTriage(
    SchoolMembership school,
    PrivateFacility room,
    CancelToken cancel, {
    bool manage = false,
  }) {
    if (!school.canReadStaffFacilityTriage ||
        (manage && !school.canManageStaffFacilityTriage) ||
        room._scope != _facilityScope(school)) {
      throw _forbidden;
    }
    if (cancel.isCancelled ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended) {
      throw _signedOut;
    }
  }

  String _facilityTriageQueue(SchoolMembership school, PrivateFacility room) =>
      '${_facilityPath(school, room._exact)}/maintenance/requests';

  Future<T> _facilityTriageWire<T>(
    SchoolMembership school,
    PrivateFacility room,
    String path,
    CancelToken cancel, {
    required int maxBytes,
    required T Function(_StaffCategoryWire) parse,
    Map<String, Object>? query,
    bool strictStatusRead = false,
    int? expectedRevision,
    void Function()? reserve,
  }) async {
    final writing = expectedRevision != null;
    _requireFacilityTriage(school, room, cancel, manage: writing);
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    void check() {
      _requireFacilityTriage(school, room, cancel, manage: writing);
      if (!_session.isCurrent(lease)) throw _signedOut;
    }

    check();
    final options = Options(
      followRedirects: false,
      receiveDataWhenStatusError: false,
      responseType: ResponseType.stream,
      validateStatus: (status) => status == 200,
      contentType: writing ? Headers.jsonContentType : null,
      headers: {
        'Authorization': 'Bearer ${lease.token}',
        'Accept': 'application/json',
        'Cache-Control': 'no-store',
      },
    );
    reserve?.call();
    try {
      final response = writing
          ? await _dio.put<ResponseBody>(
              path,
              data: {'state': 'TRIAGED', 'expectedRevision': expectedRevision},
              options: options,
              cancelToken: cancel,
            )
          : await _dio.get<ResponseBody>(
              path,
              queryParameters: query,
              options: options,
              cancelToken: cancel,
            );
      final body = response.data;
      if (body == null ||
          !(strictStatusRead
              ? _staffFollowupPrivateReceipt(response.headers)
              : _wholeStaffClaim(response))) {
        if (strictStatusRead) {
          // Status reads own a child token. A rejected envelope must not
          // await cancellation of a stream which the UI will never consume.
          cancel.cancel();
        } else if (body != null) {
          await body.stream.listen((_) {}).cancel();
        }
        throw _invalid;
      }
      final source = await readBoundedUtf8Body(
        body.stream,
        maxBytes: maxBytes,
        ensureCurrent: check,
        abort: () {
          if (!cancel.isCancelled) cancel.cancel();
        },
      );
      check();
      final decoder = _StaffCategoryWire(source);
      final value = parse(decoder);
      decoder._end();
      check();
      return value;
    } on FormatException {
      throw _invalid;
    } on DioException catch (error) {
      check();
      throw switch (error.response?.statusCode) {
        401 => _signedOut,
        403 || 404 => _forbidden,
        _ => _unavailable,
      };
    }
  }

  Future<bool> _proveFacilityTriage(
    SchoolMembership school,
    PrivateFacility selected,
    CancelToken cancel, {
    bool manage = false,
    bool strictStatusRead = false,
  }) async {
    _requireFacilityTriage(school, selected, cancel, manage: manage);
    final memberships = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: strictStatusRead,
    );
    _requireFacilityTriage(school, selected, cancel, manage: manage);
    SchoolMembership? live;
    for (final member in memberships) {
      if (member.id != school.id) continue;
      if (live != null) throw _invalid;
      live = member;
    }
    if (live == null ||
        !live.canReadStaffFacilityTriage ||
        (manage && !live.canManageStaffFacilityTriage)) {
      throw _forbidden;
    }
    final root = _facilityRoot(school);
    final canCatalogue = await _facilityTriageWire(
      school,
      selected,
      '$root/capabilities',
      cancel,
      maxBytes: 2048,
      strictStatusRead: strictStatusRead,
      parse: (wire) => wire._triageCatalogue(),
    );
    if (!canCatalogue) throw _forbidden;
    final flags = await _facilityTriageWire(
      school,
      selected,
      '$root/maintenance/capabilities',
      cancel,
      maxBytes: 1024,
      strictStatusRead: strictStatusRead,
      parse: (wire) => wire._triageFlags(),
    );
    if (!flags.read || (manage && !flags.manage)) throw _forbidden;

    final actual = await _facilityTriageWire(
      school,
      selected,
      _facilityPath(school, selected._exact),
      cancel,
      maxBytes: 4096,
      strictStatusRead: strictStatusRead,
      parse: (wire) => wire._triageRoom(selected),
    );
    _requireFacilityTriage(school, selected, cancel, manage: manage);
    if (actual._exact != selected._exact ||
        actual._revision != selected._revision ||
        actual.label != selected.label ||
        actual.code != selected.code ||
        actual.capacity != selected.capacity ||
        actual.state != selected.state) {
      throw _forbidden;
    }
    return live.canManageStaffFacilityTriage &&
        school.canManageStaffFacilityTriage &&
        flags.manage;
  }

  Future<StaffFacilityTriagePage> staffFacilityTriageQueue(
    SchoolMembership school,
    PrivateFacility room, {
    StaffFacilityTriageCursor? after,
    required CancelToken cancel,
  }) async {
    _requireFacilityTriage(school, room, cancel);
    if (after != null &&
        (after._room != room._exact || after._scope != room._scope)) {
      throw _forbidden;
    }
    await _proveFacilityTriage(school, room, cancel);
    final items = await _facilityTriageWire(
      school,
      room,
      _facilityTriageQueue(school, room),
      cancel,
      maxBytes: 20 * 1024,
      query: {'limit': _facilityTriagePageSize, 'after': ?after?._last},
      parse: (wire) => wire._triagePage(room),
    );
    _validateFacilityOrder(items, after?._last, (row) => row._id);
    final canReview = await _proveFacilityTriage(school, room, cancel);
    return StaffFacilityTriagePage._(
      List.unmodifiable(items),
      items.length == _facilityTriagePageSize
          ? StaffFacilityTriageCursor._(
              room._scope,
              room._exact,
              items.last._id,
            )
          : null,
      canReview,
    );
  }

  _FacilityTriageAttempt _triageKey(
    SchoolMembership school,
    StaffFacilityTriageItem item,
  ) => (school.id, item._room, item._id, item._revision);

  bool canOfferStaffFacilityTriage(
    SchoolMembership school,
    PrivateFacility room,
    StaffFacilityTriageItem item,
  ) {
    if (!school.canManageStaffFacilityTriage ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        room._scope != _facilityScope(school) ||
        item._scope != room._scope ||
        item._room != room._exact ||
        !item._open) {
      return false;
    }
    final ledger = _facilityTriageLedgers[this];
    return ledger == null ||
        ledger.generation != _session.generation ||
        !ledger.attempts.contains(_triageKey(school, item));
  }

  Future<StaffFacilityTriageItem> _readExactFacilityTriage(
    SchoolMembership school,
    PrivateFacility room,
    StaffFacilityTriageItem selected,
    CancelToken cancel, {
    bool manage = false,
    bool strictStatusRead = false,
  }) async {
    if (selected._scope != room._scope || selected._room != room._exact) {
      throw _forbidden;
    }
    await _proveFacilityTriage(
      school,
      room,
      cancel,
      manage: manage,
      strictStatusRead: strictStatusRead,
    );
    final exact = await _facilityTriageWire(
      school,
      room,
      '${_facilityTriageQueue(school, room)}/${selected._id}',
      cancel,
      maxBytes: 4096,
      strictStatusRead: strictStatusRead,
      parse: (wire) => wire._triageRow(room),
    );
    if (!exact._sameItem(selected) ||
        exact._revision < selected._revision ||
        exact.changedAt.isBefore(selected.changedAt) ||
        (exact._revision == selected._revision &&
            (exact.state != selected.state ||
                exact.changedAt != selected.changedAt))) {
      throw _invalid;
    }
    await _proveFacilityTriage(
      school,
      room,
      cancel,
      manage: manage,
      strictStatusRead: strictStatusRead,
    );
    return exact;
  }

  /// Rechecks a selected queue row under the current reader grant. No
  /// mutation, request summary or triage permission is needed for this read.
  Future<StaffFacilityTriageItem> readStaffFacilityMaintenanceStatus(
    SchoolMembership school,
    PrivateFacility room,
    StaffFacilityTriageItem selected, {
    required CancelToken cancel,
  }) async {
    final exact = await _withStaffFollowupTransport(
      cancel,
      (request) => _readExactFacilityTriage(
        school,
        room,
        selected,
        request,
        strictStatusRead: true,
      ),
    );
    _requireFacilityTriage(school, room, cancel);
    return exact;
  }

  Future<StaffFacilityTriageReview> reviewStaffFacilityTriage(
    SchoolMembership school,
    PrivateFacility room,
    StaffFacilityTriageItem selected, {
    required CancelToken cancel,
  }) async {
    const stale = StaffFacilityTriageFailure(StaffFacilityTriageIssue.stale);
    if (!canOfferStaffFacilityTriage(school, room, selected)) throw stale;
    final live = await _readExactFacilityTriage(
      school,
      room,
      selected,
      cancel,
      manage: true,
    );
    if (!live._open) throw stale;
    return StaffFacilityTriageReview._(live);
  }

  Future<FacilityMaintenanceState> checkStaffFacilityTriage(
    SchoolMembership school,
    PrivateFacility room,
    StaffFacilityTriageReview review, {
    required CancelToken cancel,
  }) async {
    final exact = await _readExactFacilityTriage(
      school,
      room,
      review.item,
      cancel,
    );
    return exact.state;
  }

  Future<void> triageReviewedStaffFacilityMaintenance(
    SchoolMembership school,
    PrivateFacility room,
    StaffFacilityTriageReview review, {
    required CancelToken cancel,
  }) async {
    final item = review.item;
    await reviewStaffFacilityTriage(school, room, item, cancel: cancel);
    const repeated = StaffFacilityTriageFailure(
      StaffFacilityTriageIssue.attempted,
    );
    const unknown = StaffFacilityTriageFailure(
      StaffFacilityTriageIssue.unconfirmed,
    );
    var sent = false;
    try {
      final receipt = await _facilityTriageWire(
        school,
        room,
        '${_facilityTriageQueue(school, room)}/${item._id}/state',
        cancel,
        maxBytes: 1024,
        expectedRevision: item._revision,
        reserve: () {
          var ledger = _facilityTriageLedgers[this];
          if (ledger == null || ledger.generation != _session.generation) {
            ledger = _FacilityTriageLedger(_session.generation);
            _facilityTriageLedgers[this] = ledger;
          }
          if (!ledger.attempts.add(_triageKey(school, item))) throw repeated;
          sent = true;
        },
        parse: (wire) => wire._triageReceipt(),
      );
      if (receipt.id != item._id || receipt.revision != item._revision + 1) {
        throw unknown;
      }
      final now = await _readExactFacilityTriage(
        school,
        room,
        item,
        cancel,
        manage: true,
      );
      if (now._revision != receipt.revision ||
          now.state != FacilityMaintenanceState.triaged) {
        throw unknown;
      }
    } catch (_) {
      if (sent) throw unknown;
      rethrow;
    }
  }
}

// Reuse the bounded, duplicate-key-rejecting private JSON reader shared by the
// staff workspace. Native maintenance text is decoded for shape only and never
// retained in the UI-safe queue item.
extension _StaffFacilityTriageDecoder on _StaffCategoryWire {
  bool _triageCatalogue() {
    final map = _object(
      7,
      (key) => switch (key) {
        'canReadCatalogue' ||
        'canManageCatalogue' ||
        'canReadReservations' ||
        'canBook' ||
        'canManageReservations' => _boolean(),
        'schoolToday' || 'timezone' => _string(),
        _ => throw _invalid,
      },
    );
    _date(map, 'schoolToday');
    _facilityZone(map);
    return map['canReadCatalogue'] == true;
  }

  ({bool read, bool manage}) _triageFlags() {
    final map = _object(
      3,
      (key) => switch (key) {
        'canReport' || 'canRead' || 'canManage' => _boolean(),
        _ => throw _invalid,
      },
    );
    return (read: map['canRead'] == true, manage: map['canManage'] == true);
  }

  PrivateFacility _triageRoom(PrivateFacility room) {
    final map = _object(
      7,
      (key) => switch (key) {
        'id' || 'categoryId' || 'code' || 'label' || 'state' => _string(),
        'capacity' || 'revision' => _revision(),
        _ => throw _invalid,
      },
    );
    return PrivateFacility._parse(room._scope, room._exact.$1, map);
  }

  StaffFacilityTriageItem _triageRow(PrivateFacility room) {
    final map = _object(
      7,
      (key) => switch (key) {
        'id' ||
        'kind' ||
        'summary' ||
        'state' ||
        'reportedAt' ||
        'changedAt' => _string(),
        'revision' => _revision(),
        _ => throw _invalid,
      },
    );
    final kind = FacilityMaintenanceKind.values
        .where((kind) => kind._wire == map['kind'])
        .firstOrNull;
    final state = FacilityMaintenanceState.values
        .where((state) => state._wire == map['state'])
        .firstOrNull;
    final revision = map['revision']! as int;
    final reported = _directoryInstant(map, 'reportedAt').toUtc();
    final changed = _directoryInstant(map, 'changedAt').toUtc();
    if (kind == null ||
        state == null ||
        !state._accepts(revision) ||
        !_isMaintenancePlain(_field(map, 'summary', 120)) ||
        changed.isBefore(reported) ||
        (revision == 0 && changed != reported)) {
      throw _invalid;
    }
    return StaffFacilityTriageItem._(
      room._scope,
      room._exact,
      _id(map),
      kind,
      state,
      revision,
      reported,
      changed,
    );
  }

  List<StaffFacilityTriageItem> _triagePage(PrivateFacility room) {
    _require(0x5b);
    final result = <StaffFacilityTriageItem>[];
    if (!_take(0x5d)) {
      do {
        if (result.length == _facilityTriagePageSize) throw _invalid;
        result.add(_triageRow(room));
      } while (_take(0x2c));
      _require(0x5d);
    }
    return result;
  }

  ({String id, int revision}) _triageReceipt() {
    final map = _object(
      3,
      (key) => switch (key) {
        'id' || 'state' => _string(),
        'revision' => _revision(),
        _ => throw _invalid,
      },
    );
    if (map['state'] != 'TRIAGED') throw _invalid;
    return (id: _id(map), revision: map['revision']! as int);
  }
}
