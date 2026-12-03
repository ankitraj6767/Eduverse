part of 'school_directory.dart';

typedef _StockAlertScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);

class SchoolStockAlertCursor {
  const SchoolStockAlertCursor._(this._scope, this._last);
  final _StockAlertScope _scope;
  final String _last;
}

class SchoolLowStockAlert {
  const SchoolLowStockAlert._(
    this._item,
    this.code,
    this.label,
    this.unitLabel,
    this.quantity,
    this.threshold,
  );
  final String _item;
  final String code;
  final String label;
  final String unitLabel;
  final int quantity;
  final int threshold;

  static SchoolLowStockAlert _parse(Map<String, Object?> json) {
    // The dedicated projection never contains names, costs or configuration
    // controls. Keep it distinct from the ordinary stock item schema.
    if (json.length != 6) throw _invalid;
    final code = _field(json, 'code', 40);
    final quantity = _stockInteger(json, 'quantity', 0, _stockMaxQuantity);
    final threshold = _stockInteger(json, 'threshold', 0, _stockMaxQuantity);
    if (_stockCode.stringMatch(code) != code || quantity > threshold) {
      throw _invalid;
    }
    return SchoolLowStockAlert._(
      _id(json, 'itemId'),
      code,
      _stockLabel(json, 'label', 120),
      _stockLabel(json, 'unitLabel', 32),
      quantity,
      threshold,
    );
  }
}

class SchoolStockAlertPage {
  const SchoolStockAlertPage._(this.alerts, this.next);
  final List<SchoolLowStockAlert> alerts;
  final SchoolStockAlertCursor? next;
}

extension SchoolStockAlertsDirectory on SchoolDirectory {
  _StockAlertScope _stockAlertScope(SchoolMembership school) => (
    _stockAlertsAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<SchoolStockAlertPage> schoolLowStockAlerts(
    SchoolMembership school, {
    SchoolStockAlertCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _stockAlertScope(school);
    if (!school.canReadStockAlerts ||
        (after != null && after._scope != scope)) {
      throw _forbidden;
    }
    final root = '/api/v1/schools/${school.id}/inventory/stock/low-stock';
    Future<void> proveCurrentRead() async {
      if (scope != _stockAlertScope(school)) throw _forbidden;
      if (cancel?.isCancelled ?? false) throw _unavailable;
      final allowed = await _read<bool>(
        '$root/capabilities',
        cancel: cancel,
        requireCompleteResponse: true,
        parse: (json) {
          if (json is! Map<String, Object?>) throw _invalid;
          final read = json['canRead'];
          if (json.length != 2 || read is! bool || json['canManage'] is! bool) {
            throw _invalid;
          }
          return read;
        },
      );
      if (!allowed || scope != _stockAlertScope(school)) throw _forbidden;
    }

    await proveCurrentRead();
    final rows = await _get(
      root,
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      cancel: cancel,
      requireCompleteResponse: true,
      parse: SchoolLowStockAlert._parse,
    );
    if (scope != _stockAlertScope(school)) throw _forbidden;
    if (rows.length > SchoolDirectory.pageSize) throw _invalid;
    var last = after?._last;
    for (final row in rows) {
      if (last != null && row._item.compareTo(last) <= 0) throw _invalid;
      last = row._item;
    }
    // A queue page is an observation, not a lease on the read grant.
    await proveCurrentRead();
    if (scope != _stockAlertScope(school)) throw _forbidden;
    if (cancel?.isCancelled ?? false) throw _unavailable;
    return SchoolStockAlertPage._(
      List.unmodifiable(rows),
      rows.length == SchoolDirectory.pageSize
          ? SchoolStockAlertCursor._(scope, rows.last._item)
          : null,
    );
  }
}
