part of 'school_directory.dart';

class FamilyReceiptCursor {
  const FamilyReceiptCursor._(this._scope, this._invoice, this._lastId);

  final _FamilyScope _scope;
  final String _invoice;
  final String _lastId;
}

enum RecordedFeeMethod {
  cash('Cash'),
  transfer('Bank transfer'),
  cheque('Cheque'),
  other('Other');

  const RecordedFeeMethod(this.label);
  final String label;
}

class FamilyFeeReceipt {
  const FamilyFeeReceipt._(
    this._scope,
    this._invoiceId,
    this._receiptId,
    this.reference,
    this.method,
    this.receivedOn,
    this._amount,
    this.reversedAt,
  );

  final _FamilyScope _scope;
  final String _invoiceId;
  final String _receiptId;
  final String reference;
  final RecordedFeeMethod method;
  final DateTime receivedOn;
  final BigInt _amount;

  /// The instant when the school recorded the reversal, not a refund or a
  /// school calendar date. It never depends on the device time zone.
  final DateTime? reversedAt;

  bool get reversed => reversedAt != null;

  static FamilyFeeReceipt _parse(
    Map<String, Object?> row,
    FamilyInvoiceLink invoice,
    BigInt invoiceTotal,
  ) {
    final receiptId = _id(row);
    final reference = _field(row, 'receiptReference', 37);
    final amount = _recordedMinor(row['amountMinor'], invoiceTotal);
    if (!recordedFeeReceiptReferenceMatches(receiptId, reference) ||
        amount <= BigInt.zero) {
      throw _invalid;
    }
    final reversedAt = recordedFeeReversalAt(
      row,
      () => _directoryInstant(row, 'reversedAt'),
    );
    return FamilyFeeReceipt._(
      invoice._scope,
      invoice._id,
      receiptId,
      reference,
      switch (row['method']) {
        'CASH' => RecordedFeeMethod.cash,
        'BANK_TRANSFER' => RecordedFeeMethod.transfer,
        'CHEQUE' => RecordedFeeMethod.cheque,
        'OTHER' => RecordedFeeMethod.other,
        _ => throw _invalid,
      },
      _date(row, 'receivedOn'),
      amount,
      reversedAt,
    );
  }
}

class ExactFamilyFeeReceipt {
  const ExactFamilyFeeReceipt._(this.receipt, this.formattedAmount);
  final FamilyFeeReceipt receipt;
  final String formattedAmount;
}

class FamilyRecordedFeesPage {
  const FamilyRecordedFeesPage._(
    this.invoiceReference,
    this._currency,
    this._invoiceTotal,
    this._recordedTotal,
    this._remaining,
    this.receipts,
    this.next,
  );

  final String invoiceReference;
  final FeeCurrency _currency;
  final BigInt _invoiceTotal;
  final BigInt _recordedTotal;
  final BigInt _remaining;
  final List<FamilyFeeReceipt> receipts;
  final FamilyReceiptCursor? next;

  String get formattedInvoiceTotal => _currency.formatBigMinor(_invoiceTotal);
  String get formattedRecordedTotal => _currency.formatBigMinor(_recordedTotal);
  String get formattedRemaining => _currency.formatBigMinor(_remaining);
  String formattedReceipt(FamilyFeeReceipt receipt) =>
      _currency.formatBigMinor(receipt._amount);
}

BigInt _recordedMinor(Object? wire, BigInt max) {
  // The existing invoice contract bounds total to 200 billion minor units.
  // Any ledger amount is bounded to that verified total, well inside the
  // exact JSON integer range. Convert before arithmetic or formatting.
  if (wire is! int || wire < 0 || wire > 200000000000) throw _invalid;
  final exact = BigInt.from(wire);
  if (exact > max) throw _invalid;
  return exact;
}

extension FamilyRecordedFeesDirectory on SchoolDirectory {
  Future<FamilyRecordedFeesPage> myRecordedFeeReceipts(
    SchoolMembership school,
    FamilyAccess family,
    FamilyInvoiceLink invoice, {
    FamilyReceiptCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _familyScope(school);
    if (scope != family._scope ||
        invoice._scope != scope ||
        (after != null &&
            (after._scope != scope || after._invoice != invoice._id))) {
      throw _forbidden;
    }
    // This exact private detail rechecks both the issued invoice and its
    // active guardian relationship. Never fetch a ledger on failed proof.
    await readMyFeeInvoice(school, family, invoice, cancel: cancel);
    if (_familyScope(school) != scope) throw _forbidden;
    return _read(
      '/api/v1/schools/${school.id}/my-fee-invoices/${invoice._id}/recorded-payments',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._lastId},
      cancel: cancel,
      parse: (wire) => _parseFamilyRecordedFeePage(
        wire,
        invoice,
        limit: SchoolDirectory.pageSize,
        afterId: after?._lastId,
      ),
    );
  }

  Future<ExactFamilyFeeReceipt?> recheckMyRecordedReceipt(
    SchoolMembership school,
    FamilyAccess family,
    FamilyInvoiceLink invoice,
    FamilyFeeReceipt selected, {
    CancelToken? cancel,
  }) => _readMyRecordedReceipt(
    school,
    family,
    invoice,
    receiptId: selected._receiptId,
    reference: selected.reference,
    selected: selected,
    cancel: cancel,
  );

  Future<ExactFamilyFeeReceipt?> checkMyRecordedReceiptReference(
    SchoolMembership school,
    FamilyAccess family,
    FamilyInvoiceLink invoice,
    String reference, {
    CancelToken? cancel,
  }) async {
    final receiptId = _familyReceiptIdFromReference(reference);
    if (receiptId == null) throw _invalid;
    return _readMyRecordedReceipt(
      school,
      family,
      invoice,
      receiptId: receiptId,
      reference: reference,
      cancel: cancel,
    );
  }

  Future<ExactFamilyFeeReceipt?> _readMyRecordedReceipt(
    SchoolMembership school,
    FamilyAccess family,
    FamilyInvoiceLink invoice, {
    required String receiptId,
    required String reference,
    FamilyFeeReceipt? selected,
    CancelToken? cancel,
  }) async {
    final scope = _familyScope(school);
    if (family._scope != scope ||
        invoice._scope != scope ||
        (selected != null &&
            (selected._scope != scope || selected._invoiceId != invoice._id))) {
      throw _forbidden;
    }
    final request = cancel ?? CancelToken();
    await readMyFeeInvoice(school, family, invoice, cancel: request);
    if (_familyScope(school) != scope) throw _forbidden;
    if (request.isCancelled) throw _unavailable;

    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    } catch (_) {
      throw _unavailable;
    }

    void ensureCurrent() {
      if (!_session.isCurrent(lease) || _familyScope(school) != scope) {
        throw _signedOut;
      }
      if (request.isCancelled) throw _unavailable;
    }

    ensureCurrent();
    final after = _familyReceiptBefore(receiptId);
    final FamilyRecordedFeesPage page;
    try {
      final response = await _dio.get<ResponseBody>(
        '/api/v1/schools/${school.id}/my-fee-invoices/${invoice._id}/recorded-payments',
        queryParameters: {'limit': 1, 'after': ?after},
        cancelToken: request,
        options: Options(
          followRedirects: false,
          responseType: ResponseType.stream,
          receiveDataWhenStatusError: false,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      ensureCurrent();
      final media = response.headers[Headers.contentTypeHeader];
      final cache = response.headers['cache-control'];
      final stream = response.data?.stream;
      if (response.statusCode != 200 ||
          response.headers.map.keys.any(
            (name) => name.toLowerCase() == 'content-range',
          ) ||
          media == null ||
          media.length != 1 ||
          !RegExp(r'^application/json(?:\s*;|$)', caseSensitive: false)
              .hasMatch(media.single) ||
          cache == null ||
          cache.any((value) => value.contains('"')) ||
          !cache.expand((value) => value.split(',')).any(
            (value) => value.trim().toLowerCase() == 'no-store',
          ) ||
          stream == null) {
        request.cancel();
        throw _invalid;
      }
      final raw = await readBoundedUtf8Body(
        stream,
        maxBytes: 4096,
        ensureCurrent: ensureCurrent,
        abort: () {
          if (!request.isCancelled) request.cancel();
        },
      );
      ensureCurrent();
      page = _parseFamilyRecordedFeePage(
        jsonDecode(raw),
        invoice,
        limit: 1,
        afterId: after,
        point: true,
      );
    } on DioException catch (error) {
      if (!_session.isCurrent(lease)) throw _signedOut;
      final status = error.response?.statusCode;
      if (status == 401) throw _signedOut;
      if (status == 403 || status == 404) throw _forbidden;
      throw _unavailable;
    } on FormatException {
      throw _invalid;
    }
    final current = page.receipts.firstOrNull;
    if (current != null && current._receiptId.compareTo(receiptId) < 0) {
      throw _invalid;
    }
    if (current != null && current._receiptId == receiptId) {
      if (current.reference != reference ||
          (selected != null &&
              (current.method != selected.method ||
                  current.receivedOn != selected.receivedOn ||
                  current._amount != selected._amount ||
                  (selected.reversed &&
                      current.reversedAt != selected.reversedAt)))) {
        throw _invalid;
      }
    }
    await readMyFeeInvoice(school, family, invoice, cancel: request);
    ensureCurrent();
    if (current == null || current._receiptId != receiptId) {
      return null;
    }
    return ExactFamilyFeeReceipt._(current, page.formattedReceipt(current));
  }
}

final _fullFamilyReceiptReference = RegExp(r'^RCPT-[0-9A-F]{32}$');

bool isFamilyReceiptReference(String value) =>
    _familyReceiptIdFromReference(value) != null;

String? _familyReceiptIdFromReference(String reference) {
  if (reference.length != 37 ||
      !_fullFamilyReceiptReference.hasMatch(reference)) {
    return null;
  }
  final hex = reference.substring(5).toLowerCase();
  if (BigInt.parse(hex, radix: 16) == BigInt.zero) return null;
  return _familyReceiptUuid(hex);
}

// Exact point window on the existing unsigned PostgreSQL UUID order, not a
// search or scan. Nil already sorts first, so it needs no predecessor.
String? _familyReceiptBefore(String id) {
  final value = BigInt.parse(id.replaceAll('-', ''), radix: 16);
  if (value == BigInt.zero) return null;
  final hex = (value - BigInt.one).toRadixString(16).padLeft(32, '0');
  return _familyReceiptUuid(hex);
}

String _familyReceiptUuid(String hex) {
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

FamilyRecordedFeesPage _parseFamilyRecordedFeePage(
  Object? wire,
  FamilyInvoiceLink invoice, {
  required int limit,
  String? afterId,
  bool point = false,
}) {
  final invoiceTotal = BigInt.from(invoice._totalMinor);
  if (wire is! Map<String, Object?>) throw _invalid;
  final balance = wire['balance'];
  final payments = wire['payments'];
  if (balance is! Map<String, Object?> ||
      payments is! List ||
      payments.length > limit) {
    throw _invalid;
  }
  final currency = FeeCurrency.tryParse(
    balance['currency'],
    balance['currencyMinorDigits'],
  );
  final charged = _recordedMinor(balance['invoiceMinor'], invoiceTotal);
  final paid = _recordedMinor(balance['recordedMinor'], invoiceTotal);
  final remaining = _recordedMinor(balance['remainingMinor'], invoiceTotal);
  if (currency == null ||
      currency.code != invoice._currency.code ||
      currency.minorDigits != invoice._currency.minorDigits ||
      charged != invoiceTotal ||
      paid + remaining != charged) {
    throw _invalid;
  }
  final receipts = <FamilyFeeReceipt>[];
  var previous = afterId;
  for (final raw in payments) {
    if (raw is! Map<String, Object?>) throw _invalid;
    final receipt = FamilyFeeReceipt._parse(raw, invoice, invoiceTotal);
    if (previous != null && receipt._receiptId.compareTo(previous) <= 0) {
      throw _invalid;
    }
    receipts.add(receipt);
    previous = receipt._receiptId;
  }
  // A complete first page contains every record. Other pages may show
  // only part of the ledger, but cannot show more active fees than paid.
  if (!recordedFeePageMatchesBalance(
    recordedTotal: paid,
    receipts: receipts.map(
      (receipt) =>
          (amountMinor: receipt._amount, reversed: receipt.reversed),
    ),
    completeFirstPage:
        !point && afterId == null && receipts.length < limit,
  )) {
    throw _invalid;
  }
  return FamilyRecordedFeesPage._(
    invoice._reference,
    currency,
    charged,
    paid,
    remaining,
    List.unmodifiable(receipts),
    !point && receipts.length == limit
        ? FamilyReceiptCursor._(
            invoice._scope,
            invoice._id,
            receipts.last._receiptId,
          )
        : null,
  );
}
