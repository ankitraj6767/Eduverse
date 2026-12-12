part of 'school_directory.dart';

class ActiveHostelBuildingPage {
  const ActiveHostelBuildingPage._(this.rows, this.next);
  final List<StaffHostelBuilding> rows;
  final ActiveHostelInventoryCursor? next;
}

class ActiveHostelRoomPage {
  const ActiveHostelRoomPage._(this.rows, this.next);
  final List<StaffHostelRoom> rows;
  final ActiveHostelInventoryCursor? next;
}

class ActiveHostelInventoryCursor {
  const ActiveHostelInventoryCursor._(this._scope, this._building, this._after);
  final _StaffHostelScope _scope;
  final String? _building;
  final String _after;
}

class ActiveHostelRoomInventory {
  const ActiveHostelRoomInventory._(
    this.room,
    this.configuredCapacity,
    this.bedCodes,
  );
  final StaffHostelRoom room;
  final int configuredCapacity;
  final List<String> bedCodes;
}

extension ActiveHostelInventoryDirectory on SchoolDirectory {
  static const _inventorySchoolGrant = 'hostel.inventory.read';

  String _activeHostelRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/hostel';

  void _assertActiveInventory(
    SchoolMembership school,
    _StaffHostelScope scope,
    CancelToken request,
  ) {
    if (request.isCancelled) throw _unavailable;
    if (_session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        scope != _staffHostelScope(school) ||
        !school.canReadActiveHostelInventory) {
      throw _forbidden;
    }
  }

  Future<T> _readActiveHostelWire<T>(
    String path,
    CancelToken request, {
    Map<String, Object>? query,
    int maxBytes = 2048,
    required T Function(_StaffCategoryWire) parse,
  }) => _read<T>(
    path,
    query: query,
    cancel: request,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: maxBytes,
    parse: (raw) {
      if (raw is! String) throw _invalid;
      final wire = _StaffCategoryWire(raw);
      final result = parse(wire);
      wire._end();
      return result;
    },
  );

  Future<void> _proveActiveInventory(
    SchoolMembership school,
    _StaffHostelScope scope,
    CancelToken request,
  ) async {
    _assertActiveInventory(school, scope, request);
    final schools = await _readMemberships(
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    );
    _assertActiveInventory(school, scope, request);
    if (schools
            .where(
              (row) =>
                  row.id == school.id &&
                  row.slug == school.slug &&
                  row.permissions.contains(_inventorySchoolGrant),
            )
            .length !=
        1) {
      throw _forbidden;
    }
    final canRead = await _readActiveHostelWire(
      '${_activeHostelRoot(school)}/inventory-capabilities',
      request,
      parse: (wire) =>
          wire._object(
            2,
            (name) => switch (name) {
              'canRead' || 'canManage' => wire._boolean(),
              _ => throw _invalid,
            },
          )['canRead'] ==
          true,
    );
    _assertActiveInventory(school, scope, request);
    if (!canRead) throw _forbidden;
  }

  Map<String, Object?> _activeBuildingWire(_StaffCategoryWire wire) =>
      wire._object(
        5,
        (name) => switch (name) {
          'id' || 'code' || 'label' => wire._string(),
          'active' => wire._boolean(),
          'revision' => wire._revision(),
          _ => throw _invalid,
        },
      );

  Map<String, Object?> _activeRoomWire(_StaffCategoryWire wire) => wire._object(
    8,
    (name) => switch (name) {
      'id' ||
      'buildingId' ||
      'code' ||
      'label' ||
      'floorLabel' => wire._string(),
      'active' => wire._boolean(),
      'capacity' || 'revision' => wire._revision(),
      _ => throw _invalid,
    },
  );

  List<T> _inventoryRows<T>(
    _StaffCategoryWire wire,
    int maximum,
    String? previous,
    (String, T) Function() parse,
  ) {
    final rows = <T>[];
    wire._require(0x5b);
    if (!wire._take(0x5d)) {
      do {
        if (rows.length >= maximum) throw _invalid;
        final (id, row) = parse();
        if (previous != null && previous.compareTo(id) >= 0) throw _invalid;
        previous = id;
        rows.add(row);
      } while (wire._take(0x2c));
      wire._require(0x5d);
    }
    return List.unmodifiable(rows);
  }

  Future<ActiveHostelBuildingPage> activeHostelInventoryBuildings(
    SchoolMembership school, {
    ActiveHostelInventoryCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _staffHostelScope(school);
    if (after != null && (after._scope != scope || after._building != null)) {
      throw _forbidden;
    }
    await _proveActiveInventory(school, scope, cancel);
    final rows = await _readActiveHostelWire(
      '${_activeHostelRoot(school)}/buildings',
      cancel,
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._after},
      maxBytes: 65536,
      parse: (wire) =>
          _inventoryRows(wire, SchoolDirectory.pageSize, after?._after, () {
            final row = StaffHostelBuilding._parse(
              scope,
              _activeBuildingWire(wire),
            );
            return (row._key, row);
          }),
    );
    await _proveActiveInventory(school, scope, cancel);
    return ActiveHostelBuildingPage._(
      rows,
      rows.length == SchoolDirectory.pageSize
          ? ActiveHostelInventoryCursor._(scope, null, rows.last._key)
          : null,
    );
  }

  Future<ActiveHostelRoomPage> activeHostelInventoryRooms(
    SchoolMembership school,
    StaffHostelBuilding building, {
    ActiveHostelInventoryCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _staffHostelScope(school);
    if (building._scope != scope ||
        (after != null &&
            (after._scope != scope || after._building != building._key))) {
      throw _forbidden;
    }
    await _proveActiveInventory(school, scope, cancel);
    final base = '${_activeHostelRoot(school)}/buildings/${building._key}';
    final currentBuilding = await _readActiveHostelWire(
      base,
      cancel,
      parse: (wire) =>
          StaffHostelBuilding._parse(scope, _activeBuildingWire(wire)),
    );
    if (currentBuilding._key != building._key ||
        currentBuilding.code != building.code) {
      throw _invalid;
    }
    _assertActiveInventory(school, scope, cancel);
    final rows = await _readActiveHostelWire(
      '$base/rooms',
      cancel,
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._after},
      maxBytes: 65536,
      parse: (wire) =>
          _inventoryRows(wire, SchoolDirectory.pageSize, after?._after, () {
            final row = StaffHostelRoom._parse(
              scope,
              building._key,
              _activeRoomWire(wire),
            );
            return (row._room.$2, row);
          }),
    );
    await _proveActiveInventory(school, scope, cancel);
    return ActiveHostelRoomPage._(
      rows,
      rows.length == SchoolDirectory.pageSize
          ? ActiveHostelInventoryCursor._(
              scope,
              building._key,
              rows.last._room.$2,
            )
          : null,
    );
  }

  Future<ActiveHostelRoomInventory> activeHostelRoomInventory(
    SchoolMembership school,
    StaffHostelBuilding building,
    StaffHostelRoom selected, {
    required CancelToken cancel,
  }) async {
    final scope = _staffHostelScope(school);
    if (building._scope != scope ||
        selected._scope != scope ||
        selected._room.$1 != building._key) {
      throw _forbidden;
    }
    await _proveActiveInventory(school, scope, cancel);
    final path = _staffHostelRoomPath(school, selected._room);
    final first = await _readActiveHostelWire(
      path,
      cancel,
      parse: (wire) {
        final fields = _activeRoomWire(wire);
        final row = StaffHostelRoom._parse(scope, building._key, fields);
        if (row._room != selected._room || row.code != selected.code) {
          throw _invalid;
        }
        return (
          row: row,
          capacity: fields['capacity']! as int,
          revision: fields['revision']! as int,
        );
      },
    );
    _assertActiveInventory(school, scope, cancel);
    final bedCodes = await _readActiveHostelWire(
      '$path/beds',
      cancel,
      // The native active bed count is bounded by the maximum room capacity.
      // Ask for one extra to detect an inconsistent or truncated projection.
      query: {'limit': 31},
      maxBytes: 16384,
      parse: (wire) => _inventoryRows(wire, 30, null, () {
        final fields = wire._object(
          6,
          (name) => switch (name) {
            'id' || 'buildingId' || 'roomId' || 'code' => wire._string(),
            'active' => wire._boolean(),
            'revision' => wire._revision(),
            _ => throw _invalid,
          },
        );
        _parseActiveHostelInventory(fields);
        if (_id(fields, 'buildingId') != building._key ||
            _id(fields, 'roomId') != selected._room.$2) {
          throw _invalid;
        }
        return (_id(fields), _hostelStaffCode(fields, 'code'));
      }),
    );
    if (bedCodes.toSet().length != bedCodes.length ||
        bedCodes.length > first.capacity) {
      throw _invalid;
    }
    _assertActiveInventory(school, scope, cancel);
    // Reprove the selected room after fetching the bed inventory. A changed
    // room revision cannot be merged with the earlier observation.
    await _readActiveHostelWire(
      path,
      cancel,
      parse: (wire) {
        final fields = _activeRoomWire(wire);
        final current = StaffHostelRoom._parse(scope, building._key, fields);
        if (current._room != first.row._room ||
            current.code != first.row.code ||
            current.label != first.row.label ||
            current.floorLabel != first.row.floorLabel ||
            fields['capacity'] != first.capacity ||
            fields['revision'] != first.revision) {
          throw _invalid;
        }
        return true;
      },
    );
    await _proveActiveInventory(school, scope, cancel);
    return ActiveHostelRoomInventory._(first.row, first.capacity, bedCodes);
  }
}
