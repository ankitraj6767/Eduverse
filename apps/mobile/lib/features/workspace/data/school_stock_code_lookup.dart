part of 'school_directory.dart';

final _enteredStockCode = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$');
// Java String.strip(), which the existing exact native body lookup uses.
final _stockCodeEdgeWhitespace = RegExp(
  r'^[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+|[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+(?![\s\S])',
);

String? normalizeKnownStockCode(String raw) {
  if (raw.length > 40) return null;
  final code = raw.replaceAll(_stockCodeEdgeWhitespace, '');
  return _enteredStockCode.stringMatch(code) == code
      ? code.toUpperCase()
      : null;
}

extension SchoolStockCodeLookupDirectory on SchoolDirectory {
  void _checkStockCodeScope(
    SchoolMembership school,
    _StockScope scope,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled) throw _unavailable;
    if (_session.protectedReadsSuspended ||
        _session.phase != SessionPhase.signedIn ||
        !school.canReadStock ||
        scope != _stockScope(school)) {
      throw _forbidden;
    }
  }

  Future<void> _proveStockCodeAccess(
    SchoolMembership school,
    _StockScope scope,
    CancelToken cancel,
  ) async {
    _checkStockCodeScope(school, scope, cancel);
    final members = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    );
    _checkStockCodeScope(school, scope, cancel);
    if (!members.any((row) => row.id == school.id && row.canReadStock)) {
      throw _forbidden;
    }
    final canRead = await _read<bool>(
      '${_stockEndpoint(school)}/capabilities',
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 256,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        final wire = _StaffCategoryWire(raw);
        final fields = wire._object(
          2,
          (name) => switch (name) {
            'canRead' || 'canManage' => wire._boolean(),
            _ => throw _invalid,
          },
        );
        wire._end();
        return fields['canRead'] == true;
      },
    );
    _checkStockCodeScope(school, scope, cancel);
    if (!canRead) throw _forbidden;
  }

  SchoolStockItem _parseExactStockCodeItem(_StockScope scope, Object? raw) {
    if (raw is! String) throw _invalid;
    final wire = _StaffCategoryWire(raw);
    final row = wire._object(
      7,
      (name) => switch (name) {
        'id' || 'code' || 'label' || 'unitLabel' => wire._string(),
        'quantity' || 'revision' => wire._revision(),
        'active' => wire._boolean(),
        _ => throw _invalid,
      },
    );
    wire._end();
    return SchoolStockItem._parse(scope, row);
  }

  Future<SchoolStockItem> _independentStockItemRead(
    SchoolMembership school,
    _StockScope scope,
    SchoolStockItem selected,
    CancelToken cancel,
  ) => _read(
    '${_stockEndpoint(school)}/items/${selected._itemId}',
    cancel: cancel,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: 2048,
    parse: (raw) {
      final item = _parseExactStockCodeItem(scope, raw);
      if (item._itemId != selected._itemId ||
          item.code != selected.code ||
          item.unitLabel != selected.unitLabel ||
          item._revision < selected._revision ||
          (!selected.active && item.active)) {
        throw _invalid;
      }
      return item;
    },
  );

  /// An explicitly requested exact read. The existing native POST is read-only,
  /// and the stock code is used only in its one-field body, never in a URL.
  Future<SchoolStockItem> findStockItemByCode(
    SchoolMembership school,
    SchoolStockAccess access,
    String input, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final code = normalizeKnownStockCode(input);
    if (code == null) throw _invalid;
    final scope = _stockScope(school);
    if (access._scope != scope) throw _forbidden;

    await _proveStockCodeAccess(school, scope, request);
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    } catch (_) {
      throw _unavailable;
    }

    void current() {
      _checkStockCodeScope(school, scope, request);
      if (!_session.isCurrent(lease)) throw _signedOut;
    }

    final SchoolStockItem hint;
    try {
      current();
      final response = await _dio.post<ResponseBody>(
        '${_stockEndpoint(school)}/code-lookup',
        data: {'code': code},
        cancelToken: request,
        options: Options(
          contentType: Headers.jsonContentType,
          responseType: ResponseType.stream,
          receiveDataWhenStatusError: false,
          followRedirects: false,
          validateStatus: (status) => status == 200,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      current();
      final body = response.data;
      if (response.statusCode != 200 ||
          body == null ||
          !_staffFollowupPrivateReceipt(response.headers)) {
        request.cancel();
        throw _invalid;
      }
      final raw = await readBoundedUtf8Body(
        body.stream,
        maxBytes: 2048,
        ensureCurrent: current,
        abort: request.cancel,
      );
      hint = _parseExactStockCodeItem(scope, raw);
      if (hint.code != code) throw _invalid;
    } on DioException catch (error) {
      current();
      throw switch (error.response?.statusCode) {
        401 => _signedOut,
        403 => _forbidden,
        // Do not distinguish an absent code from one in another school.
        _ => _unavailable,
      };
    } on FormatException {
      throw _invalid;
    }
    current();
    final exact = await _independentStockItemRead(school, scope, hint, request);
    if (exact._revision != hint._revision ||
        exact.active != hint.active ||
        exact.quantity != hint.quantity ||
        exact.label != hint.label) {
      throw _invalid;
    }
    current();
    await _proveStockCodeAccess(school, scope, request);
    current();
    return exact;
  });

  /// A later explicit view from a verified code lookup checks the exact same
  /// item again, allowing a new current revision, never another matched item.
  Future<SchoolStockItem> stockItemOpenedFromCode(
    SchoolMembership school,
    SchoolStockAccess access,
    SchoolStockItem selected, {
    required CancelToken cancel,
  }) async {
    final scope = _stockScope(school);
    if (access._scope != scope || selected._scope != scope) throw _forbidden;
    await _proveStockCodeAccess(school, scope, cancel);
    final item = await _independentStockItemRead(
      school,
      scope,
      selected,
      cancel,
    );
    await _proveStockCodeAccess(school, scope, cancel);
    return item;
  }
}
