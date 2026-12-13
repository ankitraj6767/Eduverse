part of 'school_directory.dart';

typedef _StaffHostelScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);
typedef _ExactHostelRoom = (String building, String room);

class StaffHostelBuilding {
  const StaffHostelBuilding._(this._scope, this._key, this.code, this.label);
  final _StaffHostelScope _scope;
  final String _key;
  final String code;
  final String label;

  static StaffHostelBuilding _parse(
    _StaffHostelScope scope,
    Map<String, Object?> json,
  ) {
    _parseActiveHostelInventory(json);
    return StaffHostelBuilding._(
      scope,
      _id(json),
      _hostelStaffCode(json, 'code'),
      _hostelStaffLabel(json, 'label', 120),
    );
  }
}

class StaffHostelRoom {
  const StaffHostelRoom._(
    this._scope,
    this._room,
    this.code,
    this.label,
    this.floorLabel,
  );
  final _StaffHostelScope _scope;
  final _ExactHostelRoom _room;
  final String code;
  final String label;
  final String floorLabel;

  static StaffHostelRoom _parse(
    _StaffHostelScope scope,
    String building,
    Map<String, Object?> json,
  ) {
    _parseActiveHostelInventory(json);
    final capacity = json['capacity'];
    final parent = _id(json, 'buildingId');
    if (parent != building ||
        capacity is! int ||
        capacity < 1 ||
        capacity > 30) {
      throw _invalid;
    }
    return StaffHostelRoom._(
      scope,
      (parent, _id(json)),
      _hostelStaffCode(json, 'code'),
      _hostelStaffLabel(json, 'label', 120),
      _hostelStaffLabel(json, 'floorLabel', 40),
    );
  }
}

void _parseActiveHostelInventory(Map<String, Object?> json) {
  final revision = json['revision'];
  if (json['active'] != true ||
      revision is! int ||
      revision < 0 ||
      revision > 9007199254740991) {
    throw _invalid;
  }
}

final _staffHostelControl = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\u202a-\u202e\u2066-\u2069]',
);

String _hostelStaffLabel(Map<String, Object?> json, String key, int limit) {
  final label = _field(json, key, limit);
  if (_staffHostelControl.hasMatch(label)) throw _invalid;
  return label;
}

String _hostelStaffCode(Map<String, Object?> json, String key) {
  final code = _field(json, key, 32);
  if (_hostelBedCode.stringMatch(code) != code) throw _invalid;
  return code;
}

class StaffHostelInventoryCursor {
  const StaffHostelInventoryCursor._(this._scope, this._building, this._last);
  final _StaffHostelScope _scope;
  final String? _building;
  final String _last;
}

class StaffHostelInventoryPage<T> {
  const StaffHostelInventoryPage._(this.rows, this.next);
  final List<T> rows;
  final StaffHostelInventoryCursor? next;
}

class StaffHostelAttendanceWindow {
  const StaffHostelAttendanceWindow._(
    this.room,
    this.schoolToday,
    this.earliestDay,
    this.timezone,
  );
  final StaffHostelRoom room;
  final DateTime schoolToday;
  final DateTime earliestDay;
  final String timezone;

  bool _contains(DateTime day) =>
      day.isUtc && !day.isBefore(earliestDay) && !day.isAfter(schoolToday);

  bool _sameClock(StaffHostelAttendanceWindow other) =>
      schoolToday == other.schoolToday &&
      earliestDay == other.earliestDay &&
      timezone == other.timezone;
}

enum StaffHostelRollCallStatus {
  unmarked('Not marked'),
  present('Present'),
  absent('Absent'),
  markedElsewhere('Already marked on another allocation');

  const StaffHostelRollCallStatus(this.label);
  final String label;
}

class StaffHostelAttendanceEntry {
  const StaffHostelAttendanceEntry._(
    this._allocation,
    this.bedCode,
    this.status,
  );
  final String _allocation;
  final String bedCode;
  final StaffHostelRollCallStatus status;

  static StaffHostelAttendanceEntry _parse(
    Map<String, Object?> json,
    DateTime? history,
  ) {
    // Reject shape expansion here: these routes must never become a side
    // channel for student names, student IDs, prior rooms or prior marks.
    if (history == null) {
      if (json.length != 3) throw _invalid;
    } else {
      if (json.length != 6 || _date(json, 'attendanceDay') != history) {
        throw _invalid;
      }
      _id(json);
      _directoryInstant(json, 'recordedAt');
    }
    final status = switch (json['status']) {
      'PRESENT' => StaffHostelRollCallStatus.present,
      'ABSENT' => StaffHostelRollCallStatus.absent,
      'UNMARKED' when history == null => StaffHostelRollCallStatus.unmarked,
      'MARKED_ELSEWHERE' when history == null =>
        StaffHostelRollCallStatus.markedElsewhere,
      _ => throw _invalid,
    };
    return StaffHostelAttendanceEntry._(
      _id(json, 'allocationId'),
      _hostelStaffCode(json, 'bedCode'),
      status,
    );
  }
}

class StaffHostelAttendanceCursor {
  const StaffHostelAttendanceCursor._(
    this._scope,
    this._room,
    this._todayMode,
    this._day,
    this._zone,
    this._last,
  );
  final _StaffHostelScope _scope;
  final _ExactHostelRoom _room;
  final bool _todayMode;
  final DateTime _day;
  final String _zone;
  final String _last;
}

class StaffHostelAttendancePage {
  const StaffHostelAttendancePage._(
    this.window,
    this.chosenDay,
    this.entries,
    this.next,
  );
  final StaffHostelAttendanceWindow window;
  final DateTime chosenDay;
  final List<StaffHostelAttendanceEntry> entries;
  final StaffHostelAttendanceCursor? next;
}

extension StaffHostelAttendanceDirectory on SchoolDirectory {
  _StaffHostelScope _staffHostelScope(SchoolMembership school) => (
    _staffHostelAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  String _staffHostelRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/hostel';

  String _staffHostelRoomPath(SchoolMembership school, _ExactHostelRoom room) =>
      '${_staffHostelRoot(school)}/buildings/${room.$1}/rooms/${room.$2}';

  Future<StaffHostelInventoryPage<StaffHostelBuilding>> staffHostelBuildings(
    SchoolMembership school, {
    StaffHostelInventoryCursor? after,
    CancelToken? cancel,
  }) => _staffHostelInventoryPage(
    school,
    null,
    after,
    cancel,
    StaffHostelBuilding._parse,
    (row) => row._key,
  );

  Future<StaffHostelInventoryPage<StaffHostelRoom>> staffHostelRooms(
    SchoolMembership school,
    StaffHostelBuilding building, {
    StaffHostelInventoryCursor? after,
    CancelToken? cancel,
  }) {
    if (building._scope != _staffHostelScope(school)) {
      return Future.error(_forbidden);
    }
    return _staffHostelInventoryPage(
      school,
      building._key,
      after,
      cancel,
      (scope, json) => StaffHostelRoom._parse(scope, building._key, json),
      (row) => row._room.$2,
    );
  }

  Future<StaffHostelInventoryPage<T>> _staffHostelInventoryPage<T>(
    SchoolMembership school,
    String? building,
    StaffHostelInventoryCursor? after,
    CancelToken? cancel,
    T Function(_StaffHostelScope, Map<String, Object?>) parse,
    String Function(T) id,
  ) async {
    final scope = _staffHostelScope(school);
    if (!school.canBrowseHostelAttendance ||
        (after != null &&
            (after._scope != scope || after._building != building))) {
      throw _forbidden;
    }
    final root = _staffHostelRoot(school);
    final allowed = await _getObject(
      '$root/inventory-capabilities',
      cancel: cancel,
      parse: (json) {
        final read = json['canRead'];
        if (read is! bool || json.length != 2 || json['canManage'] is! bool) {
          throw _invalid;
        }
        return read;
      },
    );
    if (!allowed || scope != _staffHostelScope(school)) throw _forbidden;
    final rows = await _get(
      building == null ? '$root/buildings' : '$root/buildings/$building/rooms',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      cancel: cancel,
      parse: (json) => parse(scope, json),
    );
    if (scope != _staffHostelScope(school)) throw _forbidden;
    _validateStaffHostelPage(rows, after?._last, id);
    return StaffHostelInventoryPage._(
      List.unmodifiable(rows),
      rows.length == SchoolDirectory.pageSize
          ? StaffHostelInventoryCursor._(scope, building, id(rows.last))
          : null,
    );
  }

  Future<StaffHostelAttendanceWindow> staffHostelAttendanceWindow(
    SchoolMembership school,
    StaffHostelRoom selected, {
    CancelToken? cancel,
    bool fromVerifiedInventory = false,
  }) async {
    final scope = _staffHostelScope(school);
    if (!school.canBrowseHostelAttendance || selected._scope != scope) {
      throw _forbidden;
    }
    // The exact inventory room proof independently checks inventory.read and
    // active room + building. No free-form identifiers or direct route exist.
    final room = await _getObject(
      _staffHostelRoomPath(school, selected._room),
      cancel: cancel,
      exactPrivateResponse: fromVerifiedInventory,
      parse: (json) => StaffHostelRoom._parse(scope, selected._room.$1, json),
    );
    if (scope != _staffHostelScope(school) ||
        room._room != selected._room ||
        room.code != selected.code) {
      throw _forbidden;
    }
    return _staffHostelClock(
      school,
      room,
      cancel,
      exactPrivateResponse: fromVerifiedInventory,
    );
  }

  Future<StaffHostelAttendanceWindow> _staffHostelClock(
    SchoolMembership school,
    StaffHostelRoom room,
    CancelToken? cancel, {
    bool exactPrivateResponse = false,
  }) async {
    final scope = _staffHostelScope(school);
    if (room._scope != scope) throw _forbidden;
    final (canRead, window) = await _getObject(
      '${_staffHostelRoomPath(school, room._room)}/attendance/capabilities',
      cancel: cancel,
      exactPrivateResponse: exactPrivateResponse,
      parse: (json) {
        final read = json['canRead'];
        final today = _date(json, 'schoolToday');
        final earliest = _date(json, 'earliestDay');
        final zone = _field(json, 'timezone', 64);
        if (json.length != 5 ||
            read is! bool ||
            json['canManage'] is! bool ||
            today.difference(earliest).inDays != 30 ||
            _transportZoneLabel.stringMatch(zone) != zone) {
          throw _invalid;
        }
        return (
          read,
          StaffHostelAttendanceWindow._(room, today, earliest, zone),
        );
      },
    );
    if (!canRead || scope != _staffHostelScope(school)) throw _forbidden;
    return window;
  }

  Future<StaffHostelAttendancePage> staffHostelAttendance(
    SchoolMembership school,
    StaffHostelRoom room, {
    DateTime? historyDay,
    StaffHostelAttendanceCursor? after,
    CancelToken? cancel,
    bool fromVerifiedInventory = false,
  }) async {
    final scope = _staffHostelScope(school);
    final todayMode = historyDay == null;
    if (!school.canBrowseHostelAttendance ||
        room._scope != scope ||
        (after != null &&
            (after._scope != scope ||
                after._room != room._room ||
                after._todayMode != todayMode ||
                (!todayMode && after._day != historyDay)))) {
      throw _forbidden;
    }
    final window = await staffHostelAttendanceWindow(
      school,
      room,
      cancel: cancel,
      fromVerifiedInventory: fromVerifiedInventory,
    );
    final day = historyDay ?? window.schoolToday;
    if (!window._contains(day) ||
        (after != null &&
            (after._day != day || after._zone != window.timezone))) {
      throw _invalidDate;
    }
    final historyName = historyDay == null ? null : _schoolDatePath(historyDay);
    if (historyName != null &&
        _date({'day': historyName}, 'day') != historyDay) {
      throw _invalidDate;
    }
    final root = '${_staffHostelRoomPath(school, room._room)}/attendance';
    final rows = await _get(
      todayMode ? '$root/roster' : root,
      query: {
        'limit': SchoolDirectory.pageSize,
        'day': ?historyName,
        'after': ?after?._last,
      },
      cancel: cancel,
      badRequest: _invalidDate,
      retryUnauthorized: !fromVerifiedInventory,
      requireCompleteResponse: fromVerifiedInventory,
      exactPrivateJson: fromVerifiedInventory,
      parse: (json) => StaffHostelAttendanceEntry._parse(json, historyDay),
    );
    if (scope != _staffHostelScope(school)) throw _forbidden;
    _validateStaffHostelPage(rows, after?._last, (row) => row._allocation);
    if (todayMode || fromVerifiedInventory) {
      // Roster rows have no date. Inventory handoff also needs the exact
      // active room and attendance grant to remain current after either read.
      final afterRead = fromVerifiedInventory
          ? await staffHostelAttendanceWindow(
              school,
              room,
              cancel: cancel,
              fromVerifiedInventory: true,
            )
          : await _staffHostelClock(school, window.room, cancel);
      if (!window._sameClock(afterRead)) throw _invalidDate;
    }
    return StaffHostelAttendancePage._(
      window,
      day,
      List.unmodifiable(rows),
      rows.length == SchoolDirectory.pageSize
          ? StaffHostelAttendanceCursor._(
              scope,
              room._room,
              todayMode,
              day,
              window.timezone,
              rows.last._allocation,
            )
          : null,
    );
  }
}

void _validateStaffHostelPage<T>(
  List<T> rows,
  String? after,
  String Function(T) id,
) {
  if (rows.length > SchoolDirectory.pageSize) throw _invalid;
  var last = after;
  for (final row in rows) {
    final next = id(row);
    if (last != null && next.compareTo(last) <= 0) throw _invalid;
    last = next;
  }
}
