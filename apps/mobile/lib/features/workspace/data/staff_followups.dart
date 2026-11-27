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
