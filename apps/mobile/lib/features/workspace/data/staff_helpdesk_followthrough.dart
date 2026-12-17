part of 'school_directory.dart';

enum StaffHelpdeskFollowthroughState {
  inProgress('IN_PROGRESS', 'In progress'),
  resolved('RESOLVED', 'Resolved'),
  cancelled('CANCELLED', 'Cancelled'),
  open('OPEN', 'Open');

  const StaffHelpdeskFollowthroughState(this._wire, this.label);
  final String _wire;
  final String label;

  static StaffHelpdeskFollowthroughState _parse(String wire) =>
      values.where((state) => state._wire == wire).firstOrNull ??
      (throw _invalid);
}

final class StaffHelpdeskFollowthroughRecord {
  const StaffHelpdeskFollowthroughRecord._(
    this._scope,
    this._id,
    this._category,
    this._revision,
    this.category,
    this.state,
    this.created,
  );

  final _StaffClaimScope _scope;
  final String _id, _category;
  final int _revision;
  final String category;
  final StaffHelpdeskFollowthroughState state;
  final DateTime created;

  static StaffHelpdeskFollowthroughRecord _redact(StaffHelpdeskQueueItem item) =>
      StaffHelpdeskFollowthroughRecord._(
        item._scope,
        item._id,
        item._category,
        item.revision,
        item.category,
        StaffHelpdeskFollowthroughState._parse(item._state),
        item._createdAt.toUtc(),
      );
}

final class StaffHelpdeskFollowthroughCursor {
  const StaffHelpdeskFollowthroughCursor._(this._scope, this._state, this._last);
  final _StaffClaimScope _scope;
  final StaffHelpdeskFollowthroughState _state;
  final String _last;
}

typedef StaffHelpdeskFollowthroughPage = ({
  List<StaffHelpdeskFollowthroughRecord> rows,
  StaffHelpdeskFollowthroughCursor? next,
});

extension ExactStaffHelpdeskFollowthrough on SchoolDirectory {
  Future<StaffHelpdeskFollowthroughPage> staffHelpdeskFollowthrough(
    SchoolMembership school,
    StaffHelpdeskFollowthroughState state, {
    StaffHelpdeskFollowthroughCursor? after,
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final scope = _staffClaimScope(school);
    if (state == StaffHelpdeskFollowthroughState.open ||
        (after != null && (after._scope != scope || after._state != state))) {
      throw _forbidden;
    }
    await _proveStaffClaim(school, scope, request);
    final rows = await _staffClaimWire(
      school,
      scope,
      request,
      '${_staffClaimRoot(school)}/queue',
      query: {
        'state': state._wire,
        'limit': _staffHelpdeskPageSize,
        'after': ?after?._last,
      },
      bound: 400 * 1024,
      parse: (raw) {
        final wire = _StaffCategoryWire(raw);
        final rows = <StaffHelpdeskFollowthroughRecord>[];
        var previous = after?._last;
        wire._require(0x5b);
        if (!wire._take(0x5d)) {
          do {
            if (rows.length == _staffHelpdeskPageSize) throw _invalid;
            final row = StaffHelpdeskFollowthroughRecord._redact(
              wire._staffQueueRow(scope),
            );
            if (row.state != state ||
                (previous != null && row._id.compareTo(previous) <= 0)) {
              throw _invalid;
            }
            previous = row._id;
            rows.add(row);
          } while (wire._take(0x2c));
          wire._require(0x5d);
        }
        wire._end();
        return List<StaffHelpdeskFollowthroughRecord>.unmodifiable(rows);
      },
    );
    await _proveStaffClaim(school, scope, request);
    _requireStaffClaimScope(school, scope, request);
    return (
      rows: rows,
      next: rows.length == _staffHelpdeskPageSize
          ? StaffHelpdeskFollowthroughCursor._(scope, state, rows.last._id)
          : null,
    );
  });

  Future<StaffHelpdeskFollowthroughRecord> exactStaffHelpdeskFollowthrough(
    SchoolMembership school,
    StaffHelpdeskFollowthroughRecord selected, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final scope = _staffClaimScope(school);
    if (selected._scope != scope) throw _forbidden;
    await _proveStaffClaim(school, scope, request);
    final row = await _staffClaimWire(
      school,
      scope,
      request,
      '${_staffClaimRoot(school)}/queue/${selected._id}',
      bound: 50 * 1024,
      parse: (raw) {
        final wire = _StaffCategoryWire(raw);
        final row = StaffHelpdeskFollowthroughRecord._redact(
          wire._staffQueueRow(scope),
        );
        wire._end();
        return row;
      },
    );
    if (row._id != selected._id ||
        row._category != selected._category ||
        row.category != selected.category ||
        row.created != selected.created) {
      throw _forbidden;
    }
    final terminal = selected.state == StaffHelpdeskFollowthroughState.resolved ||
        selected.state == StaffHelpdeskFollowthroughState.cancelled;
    if (row._revision < selected._revision ||
        ((terminal || row._revision == selected._revision) &&
            row.state != selected.state)) {
      throw _invalid;
    }
    await _proveStaffClaim(school, scope, request);
    _requireStaffClaimScope(school, scope, request);
    return row;
  });
}
