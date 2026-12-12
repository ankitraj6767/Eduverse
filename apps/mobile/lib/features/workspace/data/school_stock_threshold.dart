part of 'school_directory.dart';

const _thresholdManage = 'inventory.stock.alerts.manage';

class StockThresholdReview {
  StockThresholdReview._(this.item, this.cutoff, this._revision);
  final SchoolStockItem item;
  final int? cutoff;
  final int _revision;

  bool get canChange => _revision < _stockMaxRevision;
}

enum StockThresholdOutcome { recorded, observed, notSent, uncertain, denied }

final class StockThresholdChange {
  StockThresholdChange(StockThresholdReview review, int? cutoff)
    : _review = review,
      _target = cutoff {
    if (!review.canChange ||
        cutoff == review.cutoff ||
        (cutoff != null && (cutoff < 0 || cutoff > _stockMaxQuantity))) {
      throw _invalid;
    }
  }
  final StockThresholdReview _review;
  final int? _target;
  bool _started = false, _sent = false;
  bool get mayHaveSent => _sent;
}

enum _ThresholdWireNull { disabled }

typedef _ThresholdRecord = (String, int?, int);
final _thresholdAttempts = Expando<(int, Set<(String, String, int)>)>();

extension SchoolStockThresholdDirectory on SchoolDirectory {
  void _currentThreshold(
    SchoolMembership school,
    _StockScope scope,
    CancelToken request,
  ) {
    _checkStockCodeScope(school, scope, request);
    if (!school.canReviewStockThreshold) throw _forbidden;
  }

  Future<void> _proveThreshold(
    SchoolMembership school,
    _StockScope scope,
    CancelToken request,
  ) async {
    _currentThreshold(school, scope, request);
    final memberships = await _readMemberships(
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    );
    _currentThreshold(school, scope, request);
    final matches = memberships.where((m) => m.id == school.id).toList();
    if (matches.length != 1 ||
        matches.single.slug != school.slug ||
        !matches.single.canReviewStockThreshold) {
      throw _forbidden;
    }
    final allowed = await _read<bool>(
      '${_stockEndpoint(school)}/low-stock/capabilities',
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 256,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        final wire = _StaffCategoryWire(raw);
        final claims = wire._object(
          2,
          (name) => switch (name) {
            'canRead' || 'canManage' => wire._boolean(),
            _ => throw _invalid,
          },
        );
        wire._end();
        return claims['canManage'] == true;
      },
    );
    _currentThreshold(school, scope, request);
    if (!allowed) throw _forbidden;
  }

  String _thresholdPath(SchoolMembership school, SchoolStockItem item) =>
      '${_stockEndpoint(school)}/items/${item._itemId}/low-stock-threshold';

  _ThresholdRecord _parseThreshold(Object? raw, SchoolStockItem item) {
    if (raw is! String) throw _invalid;
    final wire = _StaffCategoryWire(raw);
    Object threshold() {
      wire._space();
      if (wire._wire.startsWith('null', wire._at)) {
        wire._at += 4;
        return _ThresholdWireNull.disabled;
      }
      return wire._revision();
    }

    final fields = wire._object(
      3,
      (name) => switch (name) {
        'itemId' => wire._string(),
        'threshold' => threshold(),
        'revision' => wire._revision(),
        _ => throw _invalid,
      },
    );
    wire._end();
    final id = _id(fields, 'itemId');
    final encoded = fields['threshold'];
    final cutoff = encoded is int ? encoded : null;
    final revision = fields['revision']! as int;
    if (id != item._itemId ||
        (cutoff != null && (cutoff > _stockMaxQuantity || revision == 0))) {
      throw _invalid;
    }
    return (id, cutoff, revision);
  }

  Future<_ThresholdRecord> _readThreshold(
    SchoolMembership school,
    SchoolStockItem item,
    CancelToken request,
  ) => _read(
    _thresholdPath(school, item),
    cancel: request,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: 512,
    parse: (raw) => _parseThreshold(raw, item),
  );

  Future<StockThresholdReview> stockThresholdReview(
    SchoolMembership school,
    SchoolStockItem selected, {
    required CancelToken cancel,
  }) async {
    final scope = _stockScope(school);
    if (selected._scope != scope || !selected.active) throw _forbidden;
    await _proveThreshold(school, scope, cancel);
    final item = await _independentStockItemRead(
      school,
      scope,
      selected,
      cancel,
    );
    if (!item.active) throw _forbidden;
    final read = await _readThreshold(school, item, cancel);
    // Native cutoff GET can legitimately return configuration for an item
    // that retired during this independent read. Keep this view active-only.
    final current = await _independentStockItemRead(
      school,
      scope,
      item,
      cancel,
    );
    if (!current.active) throw _forbidden;
    await _proveThreshold(school, scope, cancel);
    return StockThresholdReview._(current, read.$2, read.$3);
  }

  Future<StockThresholdOutcome> settleStockThreshold(
    SchoolMembership school,
    StockThresholdChange change, {
    required CancelToken cancel,
    bool observe = false,
  }) async {
    if (observe ? !change._sent : change._started) {
      return StockThresholdOutcome.notSent;
    }
    final review = change._review;
    final scope = _stockScope(school);
    if (review.item._scope != scope) return StockThresholdOutcome.denied;
    if (!observe) change._started = true;
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        final prior = await stockThresholdReview(
          school,
          review.item,
          cancel: request,
        );
        final target = change._target;
        if (observe) {
          return prior._revision == review._revision + 1 &&
                  prior.cutoff == target
              ? StockThresholdOutcome.observed
              : StockThresholdOutcome.uncertain;
        }
        if (prior._revision != review._revision ||
            prior.cutoff != review.cutoff ||
            prior.item.label != review.item.label) {
          return StockThresholdOutcome.notSent;
        }
        final AccessLease lease;
        try {
          lease = await _session.access();
        } on NoWorkspaceSession {
          throw _signedOut;
        } catch (_) {
          throw _unavailable;
        }
        void current() {
          _currentThreshold(school, scope, request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        }

        current();
        var attempts = _thresholdAttempts[this];
        if (attempts == null || attempts.$1 != _session.generation) {
          attempts = (_session.generation, <(String, String, int)>{});
          _thresholdAttempts[this] = attempts;
        }
        if (!attempts.$2.add((
          school.id,
          review.item._itemId,
          review._revision,
        ))) {
          return StockThresholdOutcome.notSent;
        }
        change._sent = true;
        try {
          final response = await _dio.put<ResponseBody>(
            _thresholdPath(school, review.item),
            data: {'threshold': target, 'expectedRevision': review._revision},
            cancelToken: request,
            options: Options(
              contentType: Headers.jsonContentType,
              responseType: ResponseType.stream,
              validateStatus: (status) => status == 200,
              receiveDataWhenStatusError: false,
              followRedirects: false,
              headers: {
                'Authorization': 'Bearer ${lease.token}',
                'Accept': 'application/json',
                'Cache-Control': 'no-store',
              },
            ),
          );
          current();
          final body = response.data;
          if (body == null ||
              response.statusCode != 200 ||
              !_staffFollowupPrivateReceipt(response.headers)) {
            request.cancel();
            return StockThresholdOutcome.uncertain;
          }
          final receipt = _parseThreshold(
            await readBoundedUtf8Body(
              body.stream,
              maxBytes: 512,
              ensureCurrent: current,
              abort: request.cancel,
            ),
            review.item,
          );
          if (receipt.$2 != target || receipt.$3 != review._revision + 1) {
            return StockThresholdOutcome.uncertain;
          }
          current();
          final checked = await stockThresholdReview(
            school,
            review.item,
            cancel: request,
          );
          return checked._revision == receipt.$3 && checked.cutoff == target
              ? StockThresholdOutcome.recorded
              : StockThresholdOutcome.uncertain;
        } on DioException catch (error) {
          if (error.response?.statusCode == 401 ||
              error.response?.statusCode == 403 ||
              error.response?.statusCode == 404) {
            return StockThresholdOutcome.denied;
          }
          return StockThresholdOutcome.uncertain;
        }
      });
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        return StockThresholdOutcome.denied;
      }
      return change._sent
          ? StockThresholdOutcome.uncertain
          : StockThresholdOutcome.notSent;
    } on FormatException {
      return change._sent
          ? StockThresholdOutcome.uncertain
          : StockThresholdOutcome.notSent;
    }
  }
}
