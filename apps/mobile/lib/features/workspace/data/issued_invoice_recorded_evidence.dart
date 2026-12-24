part of 'school_directory.dart';

typedef _IssuedInvoiceEvidenceScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);
final _issuedInvoiceEvidenceAuthority = Expando<Object>();

class IssuedInvoiceReferenceMatch {
  const IssuedInvoiceReferenceMatch._(
    this._scope,
    this._invoice,
    this.issuedAt,
  );
  final _IssuedInvoiceEvidenceScope _scope;
  final String _invoice;
  final DateTime issuedAt;
}

class IssuedInvoiceRecordedEvidence {
  const IssuedInvoiceRecordedEvidence._(
    this.schoolToday,
    this._summary, {
    this.discrepancyMessages = const [],
  });
  final DateTime schoolToday;
  final List<String> discrepancyMessages;
  final ({
    String currency,
    int digits,
    BigInt invoice,
    BigInt scheduledThroughSchoolDate,
    BigInt active,
    BigInt reversed,
    BigInt remaining,
    String status,
  })?
  _summary;
  bool get needsReview => _summary == null;

  String get status => switch (_summary?.status) {
    'UNRECORDED' => 'No active internal receipts recorded',
    'PARTIALLY_RECORDED' => 'Partially recorded internally',
    'FULLY_RECORDED' => 'Fully recorded internally',
    _ => 'Needs review',
  };

  List<(String, String)> get amounts {
    final summary = _summary;
    if (summary == null) return const [];
    String format(BigInt amount) {
      final text = amount.toString().padLeft(summary.digits + 1, '0');
      final cut = text.length - summary.digits;
      return summary.digits == 0
          ? '${summary.currency} $text'
          : '${summary.currency} ${text.substring(0, cut)}.${text.substring(cut)}';
    }

    return [
      ('Issued invoice total', format(summary.invoice)),
      ('Active internally recorded', format(summary.active)),
      ('Internally reversed', format(summary.reversed)),
      (
        'Invoice remainder after active internal records',
        format(summary.remaining),
      ),
      (
        'Scheduled through school date',
        format(summary.scheduledThroughSchoolDate),
      ),
    ];
  }
}

const _issuedInvoiceDiscrepancies = {
  'MISSING_ISSUED_LINES': 'The issued invoice is missing its lines.',
  'INVALID_LINE_SEQUENCE': 'The issued invoice line order is inconsistent.',
  'INVALID_LINE_SCHEDULE': 'The issued due-date schedule is invalid.',
  'UNSUPPORTED_CURRENCY': 'The invoice currency precision is unavailable.',
  'RECEIPT_PARTITION_MISMATCH':
      'Active and reversed receipts do not match the internal recorded total.',
  'RECEIPT_EXCEEDS_INVOICE': 'One internal receipt exceeds the invoice total.',
  'ACTIVE_EXCEEDS_INVOICE':
      'Active internal receipts exceed the invoice total.',
};
final _issuedInvoiceWholeMinor = RegExp(r'^(0|[1-9][0-9]{0,35})$');
final _issuedInvoiceCurrencyCode = RegExp(r'^[A-Z]{3}$');

Object _parseNullableEvidence(_StaffCategoryWire wire, Object Function() read) {
  wire._space();
  if (wire._wire.startsWith('null', wire._at)) {
    wire._at += 4;
    return const _EvidenceNull();
  }
  return read();
}

class _EvidenceNull {
  const _EvidenceNull();
}

List<String> _parseEvidenceDiscrepancies(_StaffCategoryWire wire) {
  final flags = <String>[];
  wire._require(0x5b);
  if (wire._take(0x5d)) return flags;
  do {
    if (flags.length == _issuedInvoiceDiscrepancies.length) throw _invalid;
    final flag = wire._string();
    if (!_issuedInvoiceDiscrepancies.containsKey(flag) ||
        flags.contains(flag)) {
      throw _invalid;
    }
    flags.add(flag);
  } while (wire._take(0x2c));
  wire._require(0x5d);
  return flags;
}

IssuedInvoiceRecordedEvidence _parseRecordedInvoiceEvidence(String input) {
  final wire = _StaffCategoryWire(input);
  final fields = wire._object(
    11,
    (key) => switch (key) {
      'currency' ||
      'schoolToday' ||
      'invoiceMinor' ||
      'grossRecordedMinor' ||
      'reversedMinor' ||
      'activeRecordedMinor' ||
      'status' => wire._string(),
      'currencyMinorDigits' => _parseNullableEvidence(wire, wire._revision),
      'scheduledThroughTodayMinor' ||
      'remainingMinor' => _parseNullableEvidence(wire, wire._string),
      'discrepancies' => _parseEvidenceDiscrepancies(wire),
      _ => throw _invalid,
    },
  );
  wire._end();
  final dates = _date(fields, 'schoolToday');
  final currency = fields['currency']! as String;
  if (_issuedInvoiceCurrencyCode.stringMatch(currency) != currency) {
    throw _invalid;
  }
  final digits = switch (fields['currencyMinorDigits']) {
    _EvidenceNull() => null,
    int n when n <= 3 => n,
    _ => throw _invalid,
  };

  BigInt minor(String key) {
    final raw = fields[key] as String?;
    if (raw == null || _issuedInvoiceWholeMinor.stringMatch(raw) != raw) {
      throw _invalid;
    }
    return BigInt.parse(raw);
  }

  BigInt? nullableMinor(String key) =>
      fields[key] is _EvidenceNull ? null : minor(key);

  final invoice = minor('invoiceMinor');
  final gross = minor('grossRecordedMinor');
  final reversed = minor('reversedMinor');
  final active = minor('activeRecordedMinor');
  final scheduled = nullableMinor('scheduledThroughTodayMinor');
  final remaining = nullableMinor('remainingMinor');
  final status = fields['status']! as String;
  final issues = fields['discrepancies']! as List<String>;
  final scheduleUnverified = issues.any(
    const {
      'MISSING_ISSUED_LINES',
      'INVALID_LINE_SEQUENCE',
      'INVALID_LINE_SCHEDULE',
    }.contains,
  );
  if ((scheduled == null) != scheduleUnverified ||
      (digits == null) != issues.contains('UNSUPPORTED_CURRENCY') ||
      (gross != active + reversed) !=
          issues.contains('RECEIPT_PARTITION_MISMATCH') ||
      (active > invoice) != issues.contains('ACTIVE_EXCEEDS_INVOICE')) {
    throw _invalid;
  }
  if (issues.isNotEmpty) {
    if (status != 'NEEDS_REVIEW' || remaining != null) throw _invalid;
    // Keep only the native comparison's fixed, already-authorized labels.
    // Suspect amounts, identifiers, and raw flags never reach the view.
    return IssuedInvoiceRecordedEvidence._(
      dates,
      null,
      discrepancyMessages: List<String>.unmodifiable(
        issues.map((issue) => _issuedInvoiceDiscrepancies[issue]!),
      ),
    );
  }
  final expected = active == BigInt.zero
      ? 'UNRECORDED'
      : active == invoice
      ? 'FULLY_RECORDED'
      : 'PARTIALLY_RECORDED';
  if (status != expected ||
      digits == null ||
      scheduled == null ||
      invoice <= BigInt.zero ||
      scheduled > invoice ||
      remaining == null ||
      remaining != invoice - active) {
    throw _invalid;
  }
  return IssuedInvoiceRecordedEvidence._(dates, (
    currency: currency,
    digits: digits,
    invoice: invoice,
    scheduledThroughSchoolDate: scheduled,
    active: active,
    reversed: reversed,
    remaining: remaining,
    status: status,
  ));
}

/// Minimal staff observation, not settlement, payment or reversal authority.
enum RecordedStaffReceiptStatus { recorded, reversed }

typedef _KnownStaffReceiptRow = ({
  String id, String reference, String method, String receivedOn,
  int amountMinor, DateTime createdAt, DateTime? reversedAt,
});

RecordedStaffReceiptStatus? _parseStaffReceiptPoint(
  String input, {
  required String receiptId,
  required String reference,
  required String after,
  required String currency,
  required int digits,
  required BigInt total,
}) {
  final row = _parseStaffReceiptPointRow(input, receiptId: receiptId,
    reference: reference, after: after, currency: currency, digits: digits, total: total);
  if (row == null) return null;
  return row.reversedAt == null
    ? RecordedStaffReceiptStatus.recorded : RecordedStaffReceiptStatus.reversed;
}

_KnownStaffReceiptRow? _parseStaffReceiptPointRow(
  String input, {
  required String receiptId,
  required String reference,
  required String after,
  required String currency,
  required int digits,
  required BigInt total,
}) {
  final wire = _StaffCategoryWire(input);
  final envelope = wire._object(
    2,
    (key) => switch (key) {
      'balance' => wire._object(
        5,
        (field) => switch (field) {
          'currency' => wire._string(),
          'currencyMinorDigits' ||
          'invoiceMinor' ||
          'recordedMinor' ||
          'remainingMinor' => wire._revision(),
          _ => throw _invalid,
        },
      ),
      'payments' => _parseOneStaffReceipt(wire),
      _ => throw _invalid,
    },
  );
  wire._end();
  final balance = envelope['balance']! as Map<String, Object?>;
  final row = envelope['payments']! as Map<String, Object?>;
  final invoiceMinor = balance['invoiceMinor']! as int;
  final recorded = balance['recordedMinor']! as int;
  final remaining = balance['remainingMinor']! as int;
  if (balance['currency'] != currency ||
      balance['currencyMinorDigits'] != digits ||
      BigInt.from(invoiceMinor) != total ||
      invoiceMinor <= 0 ||
      recorded > invoiceMinor ||
      invoiceMinor - recorded != remaining) {
    throw _invalid;
  }
  if (row.isEmpty) return null;
  final id = _id(row);
  final receiptReference = _field(row, 'receiptReference', 37);
  final reversedAt = recordedFeeReversalAt(
    row,
    () => _directoryInstant(row, 'reversedAt'),
  );
  final amount = row['amountMinor']! as int;
  if (!recordedFeeReceiptReferenceMatches(id, receiptReference) ||
      id.compareTo(after) <= 0 ||
      amount <= 0 ||
      amount > invoiceMinor ||
      (reversedAt == null && amount > recorded) ||
      !const {
        'CASH',
        'BANK_TRANSFER',
        'CHEQUE',
        'OTHER',
      }.contains(row['method'])) {
    throw _invalid;
  }
  _date(row, 'receivedOn');
  final createdAt = _directoryInstant(row, 'createdAt');
  // A bounded keyset read can return the next row if the exact ID is absent.
  // Never project that row's status, reference, or any financial metadata.
  if (id != receiptId || receiptReference != reference) return null;
  return (id:id, reference:receiptReference, method:row['method'] as String,
    receivedOn:row['receivedOn'] as String, amountMinor:amount, createdAt:createdAt, reversedAt:reversedAt);
}

Map<String, Object?> _parseOneStaffReceipt(_StaffCategoryWire wire) {
  wire._require(0x5b);
  if (wire._take(0x5d)) return const {};
  final row = wire._object(
    8,
    (field) => switch (field) {
      'id' ||
      'receiptReference' ||
      'method' ||
      'receivedOn' ||
      'createdAt' => wire._string(),
      'amountMinor' => wire._revision(),
      'reversed' => wire._boolean(),
      'reversedAt' => _parseNullableEvidence(wire, wire._string),
      _ => throw _invalid,
    },
  );
  wire._require(0x5d);
  if (row['reversedAt'] is _EvidenceNull) row['reversedAt'] = null;
  return row;
}

extension IssuedInvoiceRecordedEvidenceDirectory on SchoolDirectory {
  _IssuedInvoiceEvidenceScope _invoiceEvidenceScope(SchoolMembership school) =>
      (
        _issuedInvoiceEvidenceAuthority[this] ??= Object(),
        school.id,
        _session.generation,
        _session.protectedReadEpoch,
      );

  Future<IssuedInvoiceRecordedEvidence> readIssuedInvoiceRecordedEvidence(
    SchoolMembership school,
    IssuedInvoiceReferenceMatch match, {
    required CancelToken cancel,
  }) => _withCurrentIssuedInvoiceRead(
    school,
    match,
    cancel,
    (request, _) => _readIssuedInvoiceIntegrity(school, match, request),
  );

  /// One known receipt on the already verified issued invoice; never list.
  Future<RecordedStaffReceiptStatus?> readKnownStaffReceiptStatus(
    SchoolMembership school,
    IssuedInvoiceReferenceMatch match,
    String reference, {
    required CancelToken cancel,
  }) async {
    final id = _familyReceiptIdFromReference(reference);
    if (id == null) throw _invalid;
    final after = _familyReceiptBefore(id);
    // A point check must never degrade to reading the first ledger row.
    if (after == null) throw _invalid;
    return _withCurrentIssuedInvoiceRead(school, match, cancel, (
      request,
      current,
    ) async {
      // Compare immutable invoice basis to an independent, freshly
      // verified, PII-free snapshot. Never fetch full invoice detail.
      final evidence = await _readIssuedInvoiceIntegrity(
        school,
        match,
        request,
      );
      current();
      final basis = evidence._summary;
      if (basis == null) throw _invalid;
      return _read(
        '/api/v1/schools/${school.id}/fee-invoices/${match._invoice}/recorded-payments',
        query: {'limit': 1, 'after': after},
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        requirePrivateNoStore: true,
        requireExactUtf8JsonMediaType: true,
        rawJsonByteLimit: 4096,
        parse: (raw) {
          if (raw is! String) throw _invalid;
          return _parseStaffReceiptPoint(
            raw,
            receiptId: id,
            reference: reference,
            after: after,
            currency: basis.currency,
            digits: basis.digits,
            total: basis.invoice,
          );
        },
      );
    });
  }

  Future<IssuedInvoiceRecordedEvidence> _readIssuedInvoiceIntegrity(
    SchoolMembership school,
    IssuedInvoiceReferenceMatch match,
    CancelToken request,
  ) => _read(
    '/api/v1/schools/${school.id}/fee-invoices/${match._invoice}/recorded-payments/integrity',
    cancel: request,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: 3072,
    parse: (raw) {
      if (raw is! String) throw _invalid;
      return _parseRecordedInvoiceEvidence(raw);
    },
  );

  Future<T> _withCurrentIssuedInvoiceRead<T>(
    SchoolMembership school,
    IssuedInvoiceReferenceMatch match,
    CancelToken cancel,
    Future<T> Function(CancelToken, void Function()) read,
  ) => _withStaffFollowupTransport(cancel, (request) async {
    void current() {
      if (cancel.isCancelled || request.isCancelled) throw _unavailable;
      if (_session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          match._scope != _invoiceEvidenceScope(school) ||
          !school.canLookupIssuedInvoiceReference) {
        throw _forbidden;
      }
    }

    Future<void> prove() async {
      current();
      final memberships = (await _readMemberships(
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      )).where((row) => row.id == school.id);
      current();
      if (memberships.length != 1 ||
          !memberships.single.canLookupIssuedInvoiceReference) {
        throw _forbidden;
      }
    }

    await prove();
    final value = await read(request, current);
    await prove();
    return value;
  });
}
