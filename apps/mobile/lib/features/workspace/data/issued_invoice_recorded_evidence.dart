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
  const IssuedInvoiceRecordedEvidence._(this.schoolToday, this._summary);
  final DateTime schoolToday;
  final ({
    String currency,
    int digits,
    BigInt invoice,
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
    ];
  }
}

const _issuedInvoiceDiscrepancies = {
  'MISSING_ISSUED_LINES',
  'INVALID_LINE_SEQUENCE',
  'INVALID_LINE_SCHEDULE',
  'UNSUPPORTED_CURRENCY',
  'RECEIPT_PARTITION_MISMATCH',
  'RECEIPT_EXCEEDS_INVOICE',
  'ACTIVE_EXCEEDS_INVOICE',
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
    if (!_issuedInvoiceDiscrepancies.contains(flag) || flags.contains(flag)) {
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
    // Suspect aggregates never enter the presentation object.
    return IssuedInvoiceRecordedEvidence._(dates, null);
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
    active: active,
    reversed: reversed,
    remaining: remaining,
    status: status,
  ));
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
  }) => _withStaffFollowupTransport(cancel, (request) async {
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
    final evidence = await _read(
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
    await prove();
    return evidence;
  });
}
