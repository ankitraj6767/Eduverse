part of 'school_directory.dart';

typedef _StockScope = (Object authority, String school, int account, int epoch);

class SchoolStockAccess {
  const SchoolStockAccess._(this._scope);
  final _StockScope _scope;
}

class StockItemsCursor {
  const StockItemsCursor._(this._scope, this._last);
  final _StockScope _scope;
  final String _last;
}

class StockMovementsCursor {
  const StockMovementsCursor._(
    this._scope,
    this._item,
    this._revision,
    this._balance,
  );
  final _StockScope _scope;
  final String _item;
  final int _revision;
  final int _balance;
}

class StockItemsPage {
  const StockItemsPage._(this.items, this.next);
  final List<SchoolStockItem> items;
  final StockItemsCursor? next;
}

class StockMovementsPage {
  const StockMovementsPage._(
    this.item,
    this.movements,
    this.next,
    this.sourceCursor,
  );
  final SchoolStockItem item;
  final List<SchoolStockMovement> movements;
  final StockMovementsCursor? next;
  final StockMovementsCursor? sourceCursor;

  StockMovementSelection? select(SchoolStockMovement movement) =>
      movements.contains(movement)
      ? StockMovementSelection._(item, movement)
      : null;
}

class StockMovementSelection {
  const StockMovementSelection._(this._item, this._movement);
  final SchoolStockItem _item;
  final SchoolStockMovement _movement;
}

typedef RecordedStockMovement = ({
  SchoolStockItem item,
  SchoolStockMovement? movement,
});

final _stockCode = RegExp(r'^[A-Z0-9][A-Z0-9._-]{0,39}$');
final _stockControl = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\u202a-\u202e\u2066-\u2069]',
);
const _stockMaxQuantity = 1000000000;
const _stockMaxRevision = 9007199254740991;

String _stockLabel(Map<String, Object?> json, String key, int limit) {
  final value = _field(json, key, limit);
  if (_stockControl.hasMatch(value)) throw _invalid;
  return value;
}

int _stockInteger(Map<String, Object?> json, String key, int min, int max) {
  final value = json[key];
  if (value is! int || value < min || value > max) throw _invalid;
  return value;
}

class SchoolStockItem {
  const SchoolStockItem._(
    this._scope,
    this._itemId,
    this.code,
    this.label,
    this.unitLabel,
    this.quantity,
    this.active,
    this._revision,
  );
  final _StockScope _scope;
  final String _itemId;
  final String code;
  final String label;
  final String unitLabel;
  final int quantity;
  final bool active;
  final int _revision;

  static SchoolStockItem _parse(_StockScope scope, Map<String, Object?> json) {
    final code = _field(json, 'code', 40);
    final active = json['active'];
    final quantity = _stockInteger(json, 'quantity', 0, _stockMaxQuantity);
    final revision = _stockInteger(json, 'revision', 0, _stockMaxRevision);
    if (_stockCode.stringMatch(code) != code ||
        active is! bool ||
        (!active && quantity != 0) ||
        (revision == 0 && (!active || quantity != 0))) {
      throw _invalid;
    }
    return SchoolStockItem._(
      scope,
      _id(json),
      code,
      _stockLabel(json, 'label', 120),
      _stockLabel(json, 'unitLabel', 32),
      quantity,
      active,
      revision,
    );
  }
}

enum SchoolStockDirection {
  receipt('Received'),
  used('Used');

  const SchoolStockDirection(this.label);
  final String label;
}

class SchoolStockMovement {
  const SchoolStockMovement._(
    this._entryId,
    this._revision,
    this.direction,
    this.amount,
    this.previousQuantity,
    this.resultingQuantity,
    this.schoolDay,
    this._recordedAt,
  );
  final String _entryId;
  final int _revision;
  final SchoolStockDirection direction;
  final int amount;
  final int previousQuantity;
  final int resultingQuantity;
  final DateTime schoolDay;
  final DateTime _recordedAt;

  bool _sameRecord(SchoolStockMovement other) =>
      _entryId == other._entryId &&
      _revision == other._revision &&
      direction == other.direction &&
      amount == other.amount &&
      previousQuantity == other.previousQuantity &&
      resultingQuantity == other.resultingQuantity &&
      schoolDay == other.schoolDay &&
      _recordedAt == other._recordedAt;

  static SchoolStockMovement _parse(Map<String, Object?> json) {
    final direction = switch (json['direction']) {
      'RECEIPT' => SchoolStockDirection.receipt,
      'USED' => SchoolStockDirection.used,
      _ => throw _invalid,
    };
    final amount = _stockInteger(json, 'amount', 1, 1000000);
    final before = _stockInteger(
      json,
      'previousQuantity',
      0,
      _stockMaxQuantity,
    );
    final after = _stockInteger(
      json,
      'resultingQuantity',
      0,
      _stockMaxQuantity,
    );
    final signed = direction == SchoolStockDirection.receipt ? amount : -amount;
    if (before + signed != after) throw _invalid;
    // Validate the wire clock, but display the server-captured school-local day.
    // Device timezone or the UTC day is not a substitute for it.
    final recordedAt = _directoryInstant(json, 'movedAt');
    return SchoolStockMovement._(
      _id(json),
      _stockInteger(json, 'itemRevision', 1, _stockMaxRevision),
      direction,
      amount,
      before,
      after,
      _date(json, 'movedOn'),
      recordedAt,
    );
  }
}

extension SchoolStockDirectory on SchoolDirectory {
  _StockScope _stockScope(SchoolMembership school) => (
    _stockAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  String _stockEndpoint(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/inventory/stock';

  Future<SchoolStockAccess> schoolStockAccess(
    SchoolMembership school, {
    CancelToken? cancel,
  }) async {
    final scope = _stockScope(school);
    if (!school.canReadStock) throw _forbidden;
    final allowed = await _getObject(
      '${_stockEndpoint(school)}/capabilities',
      cancel: cancel,
      parse: (row) {
        final canRead = row['canRead'];
        if (canRead is! bool || row['canManage'] is! bool) throw _invalid;
        return canRead;
      },
    );
    if (!allowed || scope != _stockScope(school)) throw _forbidden;
    return SchoolStockAccess._(scope);
  }

  Future<void> _recheckStock(
    SchoolMembership school,
    _StockScope scope,
    CancelToken? cancel,
  ) async {
    final refreshed = await schoolStockAccess(school, cancel: cancel);
    if (refreshed._scope != scope || scope != _stockScope(school)) {
      throw _forbidden;
    }
  }

  Future<StockItemsPage> schoolStockItems(
    SchoolMembership school,
    SchoolStockAccess access, {
    StockItemsCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _stockScope(school);
    if (access._scope != scope || (after != null && after._scope != scope)) {
      throw _forbidden;
    }
    await _recheckStock(school, scope, cancel);
    final items = await _get(
      '${_stockEndpoint(school)}/items',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      cancel: cancel,
      parse: (row) => SchoolStockItem._parse(scope, row),
    );
    if (scope != _stockScope(school)) throw _forbidden;
    if (items.length > SchoolDirectory.pageSize) throw _invalid;
    var last = after?._last;
    for (final item in items) {
      if (last != null && item._itemId.compareTo(last) <= 0) throw _invalid;
      last = item._itemId;
    }
    return StockItemsPage._(
      List.unmodifiable(items),
      items.length == SchoolDirectory.pageSize
          ? StockItemsCursor._(scope, items.last._itemId)
          : null,
    );
  }

  Future<SchoolStockItem> schoolStockItem(
    SchoolMembership school,
    SchoolStockAccess access,
    SchoolStockItem selected, {
    CancelToken? cancel,
  }) async {
    final scope = _stockScope(school);
    if (access._scope != scope || selected._scope != scope) throw _forbidden;
    await _recheckStock(school, scope, cancel);
    final exact = await _getObject(
      '${_stockEndpoint(school)}/items/${selected._itemId}',
      cancel: cancel,
      parse: (row) => SchoolStockItem._parse(scope, row),
    );
    if (scope != _stockScope(school) ||
        exact._itemId != selected._itemId ||
        exact.code != selected.code ||
        exact.unitLabel != selected.unitLabel) {
      throw _forbidden;
    }
    if (exact._revision < selected._revision ||
        (!selected.active && exact.active)) {
      throw _invalid;
    }
    return exact;
  }

  Future<StockMovementsPage> schoolStockMovements(
    SchoolMembership school,
    SchoolStockAccess access,
    SchoolStockItem selected, {
    StockMovementsCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _stockScope(school);
    if (access._scope != scope ||
        selected._scope != scope ||
        (after != null &&
            (after._scope != scope || after._item != selected._itemId))) {
      throw _forbidden;
    }
    final item = await schoolStockItem(
      school,
      access,
      selected,
      cancel: cancel,
    );
    final rows = await _get(
      '${_stockEndpoint(school)}/items/${item._itemId}/movements',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._revision},
      cancel: cancel,
      parse: SchoolStockMovement._parse,
    );
    if (scope != _stockScope(school)) throw _forbidden;
    if (rows.length > SchoolDirectory.pageSize) throw _invalid;
    var revision = after?._revision ?? 0;
    // Stock items open at zero and all subsequent balance changes appear in this
    // append-only ledger. Rename and retirement can consume revisions, not units.
    var balance = after?._balance ?? 0;
    final seen = <String>{};
    for (final row in rows) {
      if (row._revision <= revision ||
          row.previousQuantity != balance ||
          !seen.add(row._entryId)) {
        throw _invalid;
      }
      revision = row._revision;
      balance = row.resultingQuantity;
    }
    return StockMovementsPage._(
      item,
      List.unmodifiable(rows),
      rows.length == SchoolDirectory.pageSize && revision < _stockMaxRevision
          ? StockMovementsCursor._(scope, item._itemId, revision, balance)
          : null,
      after,
    );
  }

  /// A bounded read of the selected historical movement, not current stock.
  Future<RecordedStockMovement> schoolStockMovementRecord(
    SchoolMembership school,
    SchoolStockAccess access,
    StockMovementSelection selected, {
    required CancelToken cancel,
  }) async {
    final scope = _stockScope(school);
    if (access._scope != scope || selected._item._scope != scope) {
      throw _forbidden;
    }
    final item = await schoolStockItem(
      school,
      access,
      selected._item,
      cancel: cancel,
    );
    final expected = selected._movement;
    final movement = await _read<SchoolStockMovement?>(
      '${_stockEndpoint(school)}/items/${item._itemId}/movements',
      query: {'limit': 1, 'after': expected._revision - 1},
      cancel: cancel,
      requireCompleteResponse: true,
      retryUnauthorized: false,
      rawJsonByteLimit: 8192,
      parse: (body) {
        if (body is! String) throw _invalid;
        final wire = jsonDecode(body);
        if (wire is! List<Object?> || wire.length > 1) throw _invalid;
        if (wire.isEmpty) return null;
        final row = wire.single;
        if (row is! Map<String, Object?>) throw _invalid;
        final found = SchoolStockMovement._parse(row);
        if (found._revision < expected._revision ||
            (found._revision != expected._revision &&
                found._entryId == expected._entryId)) {
          throw _invalid;
        }
        if (found._revision > expected._revision) return null;
        if (!found._sameRecord(expected)) throw _invalid;
        return found;
      },
    );
    await _recheckStock(school, scope, cancel);
    if (cancel.isCancelled) throw _unavailable;
    return (item: item, movement: movement);
  }
}

typedef RecordedStockDaySummary = ({
  DateTime day, int receiptCount, int receivedQuantity, int usedCount, int usedQuantity,
});

({DateTime from, DateTime to})? recordedStockSummaryRange(String fromText, String toText) {
  final from = _parseLeaveDay(fromText), to = _parseLeaveDay(toText);
  if (from == null || to == null || to.isBefore(from) || to.difference(from).inDays > 30) {
    return null;
  }
  return (from: from, to: to);
}

extension RecordedStockSummaryDirectory on SchoolDirectory {
  Future<List<RecordedStockDaySummary>> recordedStockSummary(
      SchoolMembership school, SchoolStockAccess access, SchoolStockItem item,
      String from, String to, {required CancelToken cancel}) async {
    final scope = _stockScope(school);
    void selected() {
      if (!school.canReadStock || access._scope != scope || item._scope != scope ||
          scope != _stockScope(school)) {
        throw _forbidden;
      }
      if (cancel.isCancelled || _session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended) {
        throw _signedOut;
      }
    }
    selected();
    _comparisonId(school.id);
    _comparisonId(item._itemId);
    final range = recordedStockSummaryRange(from, to);
    if (range == null) throw _invalidDate;
    final lease = await _session.access();
    Future<void> live() async {
      selected();
      if (!_session.isCurrent(lease) || (await _session.access()).token != lease.token) {
        throw _signedOut;
      }
      selected();
      if (!_session.isCurrent(lease)) throw _signedOut;
    }
    Future<String> readWire(String path, int bound, {Map<String, String>? query}) async {
      await live();
      try {
        final reply = await _dio.get<ResponseBody>(path,
          queryParameters: query, cancelToken: cancel,
          options: Options(responseType: ResponseType.stream, followRedirects: false,
            receiveDataWhenStatusError: false, validateStatus: (code) => code == 200,
            headers: {'Authorization': 'Bearer ${lease.token}',
              'Accept': 'application/json', 'Cache-Control': 'no-store'}));
        await live();
        final body = reply.data, headers = reply.headers;
        List<String> values(String name) => headers.map.entries
            .where((entry) => entry.key.toLowerCase() == name)
            .expand((entry) => entry.value).toList();
        final cache = values('cache-control').expand((v) => v.split(','))
            .map((v) => v.trim().toLowerCase()).toList();
        final age = values('age'), encodings = values('content-encoding'),
            lengths = values('content-length');
        final encoding = encodings.length == 1 ? encodings.single.trim().toLowerCase() : null;
        final length = lengths.length == 1 ? lengths.single.trim() : null;
        if (body == null || !_staffFollowupPrivateReceipt(headers) ||
            cache.toSet().length != cache.length || age.length > 1 ||
            (age.isNotEmpty && age.single.trim() != '0') ||
            encodings.length > 1 ||
            (encoding != null && !['identity', 'gzip'].contains(encoding)) ||
            lengths.length > 1 || (length != null &&
              (RegExp(r'^(0|[1-9][0-9]{0,5})$').stringMatch(length) != length ||
               int.parse(length) > bound))) {
          if (body != null) await body.stream.listen((_) {}).cancel();
          throw _invalid;
        }
        final raw = await readBoundedUtf8Body(body.stream, maxBytes: bound,
          ensureCurrent: () {
            selected();
            if (!_session.isCurrent(lease)) throw _signedOut;
          }, abort: cancel.cancel);
        if ((encoding == null || encoding == 'identity') && length != null &&
            int.parse(length) != utf8.encode(raw).length) {
          throw _invalid;
        }
        await live();
        return raw;
      } on DioException catch (error) {
        await live();
        throw switch (error.response?.statusCode) {
          401 => _signedOut,
          403 || 404 => _forbidden,
          400 => _invalidDate,
          _ => _unavailable,
        };
      } on FormatException {
        throw _invalid;
      }
    }
    Future<void> prove() async {
      await live();
      final memberships = await _readMemberships(cancel: cancel,
        retryUnauthorized: false, requireCompleteResponse: true, exactPrivateJson: true);
      await live();
      final exact = memberships.where((row) => row.id == school.id);
      if (memberships.map((row) => row.id).toSet().length != memberships.length ||
          exact.length != 1 || !exact.single.canReadStock) {
        throw _forbidden;
      }
      final raw = await readWire('${_stockEndpoint(school)}/capabilities', 1024);
      final wire = _StaffCategoryWire(raw);
      final capability = wire._object(2, (key) => switch (key) {
        'canRead' || 'canManage' => wire._boolean(),
        _ => throw _invalid,
      });
      wire._end();
      final allowed = capability['canRead'] == true;
      await live();
      if (!allowed) throw _forbidden;
    }
    await prove();
    final raw = await readWire(
      '${_stockEndpoint(school)}/items/${item._itemId}/movement-summary', 16384,
      query: {'from': from, 'to': to});
        final wire = _StaffCategoryWire(raw);
        final row = wire._object(6, (key) => switch (key) {
          'schoolId' || 'itemId' || 'unitLabel' || 'from' || 'to' => wire._string(),
          'days' => wire._comparisonArray(31, wire._recordedStockSummaryDay),
          _ => throw _invalid,
        });
        wire._end();
        if (row['schoolId'] != school.id || row['itemId'] != item._itemId ||
            row['unitLabel'] != item.unitLabel || row['from'] != from || row['to'] != to) {
          throw _invalid;
        }
        final days = row['days'] as List<RecordedStockDaySummary>;
        DateTime? previous;
        for (final day in days) {
          if (day.day.isBefore(range.from) || day.day.isAfter(range.to) ||
              (previous != null && !day.day.isAfter(previous))) {
            throw _invalid;
          }
          previous = day.day;
        }
        final reply = List<RecordedStockDaySummary>.unmodifiable(days);
    await live();
    await prove();
    return reply;
  }
}

extension _RecordedStockSummaryWire on _StaffCategoryWire {
  RecordedStockDaySummary _recordedStockSummaryDay() {
    final row = _object(5, (key) => switch (key) {
      'day' => _string(),
      'receiptCount' || 'receivedQuantity' || 'usedCount' || 'usedQuantity' => _revision(),
      _ => throw _invalid,
    });
    final day = _parseLeaveDay(row['day']);
    final receipts = row['receiptCount'] as int, received = row['receivedQuantity'] as int,
        uses = row['usedCount'] as int, used = row['usedQuantity'] as int;
    if (day == null || (receipts == 0 && uses == 0) ||
        (receipts == 0) != (received == 0) || (uses == 0) != (used == 0) ||
        received < receipts || used < uses) {
      throw _invalid;
    }
    return (day: day, receiptCount: receipts, receivedQuantity: received,
      usedCount: uses, usedQuantity: used);
  }
}
