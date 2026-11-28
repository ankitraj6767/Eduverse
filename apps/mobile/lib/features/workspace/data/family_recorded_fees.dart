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
    this._receiptId,
    this.reference,
    this.method,
    this.receivedOn,
    this._amount,
    this.reversedAt,
  );

  final String _receiptId;
  final String reference;
  final RecordedFeeMethod method;
  final DateTime receivedOn;
  final BigInt _amount;

  /// The instant when the school recorded the reversal, not a refund or a
  /// school calendar date. It never depends on the device time zone.
  final DateTime? reversedAt;

  bool get reversed => reversedAt != null;

  static final _receiptReference = RegExp(r'^RCPT-[A-F0-9]{32}$');

  static FamilyFeeReceipt _parse(
    Map<String, Object?> row,
    BigInt invoiceTotal,
  ) {
    final reference = _field(row, 'receiptReference', 37);
    final amount = _recordedMinor(row['amountMinor'], invoiceTotal);
    if (!_receiptReference.hasMatch(reference) || amount <= BigInt.zero) {
      throw _invalid;
    }
    final reversedAt = recordedFeeReversalAt(
      row,
      () => _directoryInstant(row, 'reversedAt'),
    );
    return FamilyFeeReceipt._(
      _id(row),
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
    final invoiceTotal = BigInt.from(invoice._totalMinor);
    return _read(
      '/api/v1/schools/${school.id}/my-fee-invoices/${invoice._id}/recorded-payments',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._lastId},
      cancel: cancel,
      parse: (wire) {
        if (wire is! Map<String, Object?>) throw _invalid;
        final balance = wire['balance'];
        final payments = wire['payments'];
        if (balance is! Map<String, Object?> ||
            payments is! List ||
            payments.length > SchoolDirectory.pageSize) {
          throw _invalid;
        }
        final currency = FeeCurrency.tryParse(
          balance['currency'],
          balance['currencyMinorDigits'],
        );
        final charged = _recordedMinor(balance['invoiceMinor'], invoiceTotal);
        final paid = _recordedMinor(balance['recordedMinor'], invoiceTotal);
        final remaining = _recordedMinor(
          balance['remainingMinor'],
          invoiceTotal,
        );
        if (currency == null ||
            currency.code != invoice._currency.code ||
            currency.minorDigits != invoice._currency.minorDigits ||
            charged != invoiceTotal ||
            paid + remaining != charged) {
          throw _invalid;
        }
        final receipts = <FamilyFeeReceipt>[];
        var previous = after?._lastId;
        for (final raw in payments) {
          if (raw is! Map<String, Object?>) throw _invalid;
          final receipt = FamilyFeeReceipt._parse(raw, invoiceTotal);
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
              after == null && receipts.length < SchoolDirectory.pageSize,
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
          receipts.length == SchoolDirectory.pageSize
              ? FamilyReceiptCursor._(
                  scope,
                  invoice._id,
                  receipts.last._receiptId,
                )
              : null,
        );
      },
    );
  }
}
