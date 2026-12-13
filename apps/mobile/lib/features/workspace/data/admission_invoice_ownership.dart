part of 'school_directory.dart';

extension AdmissionInvoiceOwnershipDirectory on SchoolDirectory {
  /// Checks one voluntarily supplied issued reference against this exact
  /// recorded enrollment. The existing locator POST performs no mutation.
  /// Never returns an invoice, identifier, line, amount or payment status.
  Future<void> verifyAdmissionIssuedInvoiceOwnership(
    SchoolMembership school,
    ConfirmedAdmissionEnrollment enrolled,
    String reference, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final selection = enrolled._selection;
    final normalized = normalizeIssuedInvoiceReference(reference);
    if (normalized == null) throw _invalid;
    _requireEnrollmentScope(school, selection, request);
    if (!enrolled.canCheckIssuedInvoice ||
        !school.canLookupIssuedInvoiceReference) {
      throw _forbidden;
    }

    Future<void> proveCurrentCase() async {
      final membership = await _proveEnrollmentMembership(
        school,
        selection,
        request,
      );
      if (!membership.canLookupIssuedInvoiceReference) throw _forbidden;
      await _proveAdmittedCase(school, selection, request);
      await _proveSameAdmissionEnrollment(school, enrolled, request);
    }

    await proveCurrentCase();
    final invoice = await readIssuedInvoiceReference(
      school,
      normalized,
      cancel: request,
    );
    _requireEnrollmentScope(school, selection, request);
    if (invoice._scope != _invoiceEvidenceScope(school)) throw _forbidden;
    final belongs = await _read(
      '/api/v1/schools/${school.id}/fee-invoices/${invoice._invoice}',
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 32 * 1024,
      parse: (raw) =>
          _issuedInvoiceOwnership(raw, invoice, enrolled, normalized),
    );
    if (!belongs) throw _invalid;

    // No result can outlive either the exact case/enrollment or the current
    // independent school grants. Public applicant status provides no authority.
    await _proveSameAdmissionEnrollment(school, enrolled, request);
    await _proveAdmittedCase(school, selection, request);
    final current = await _proveEnrollmentMembership(
      school,
      selection,
      request,
    );
    if (!current.canLookupIssuedInvoiceReference ||
        invoice._scope != _invoiceEvidenceScope(school)) {
      throw _forbidden;
    }
  });
}

// Decode native exact FeeDraft strictly, without constructing or returning a
// detail/learner model. Private line text and numbers are validation only.
bool _issuedInvoiceOwnership(
  Object? raw,
  IssuedInvoiceReferenceMatch receipt,
  ConfirmedAdmissionEnrollment enrollment,
  String expectedReference,
) {
  if (raw is! String) throw _invalid;
  final wire = _StaffCategoryWire(raw);
  final root = wire._object(
    3,
    (name) => switch (name) {
      'invoice' => wire._object(
        10,
        (key) => switch (key) {
          'id' ||
          'planId' ||
          'studentId' ||
          'reference' ||
          'currency' ||
          'state' ||
          'createdAt' ||
          'issuedAt' => wire._string(),
          'revision' || 'currencyMinorDigits' => wire._revision(),
          _ => throw _invalid,
        },
      ),
      'lines' => _readIssuedInvoiceOwnershipLineTotal(wire),
      'totalMinor' => wire._revision(),
      _ => throw _invalid,
    },
  );
  wire._end();
  final summary = root['invoice']! as Map<String, Object?>;
  final total = root['totalMinor']! as int;
  final reference = _field(summary, 'reference', 36);
  final currency = _field(summary, 'currency', 3);
  final digits = summary['currencyMinorDigits']! as int;
  _id(summary, 'planId');
  _directoryInstant(summary, 'createdAt');
  if (summary['state'] != 'ISSUED' ||
      _issuedInvoiceCurrencyCode.stringMatch(currency) != currency ||
      digits > 3 ||
      total < 1 ||
      total > 200000000000 ||
      total != root['lines']) {
    throw _invalid;
  }
  return _id(summary) == receipt._invoice &&
      _id(summary, 'studentId') == enrollment._studentId &&
      reference == expectedReference &&
      _issuedInvoiceStoredInstant(summary).isAtSameMomentAs(receipt.issuedAt);
}

int _readIssuedInvoiceOwnershipLineTotal(_StaffCategoryWire wire) {
  wire._require(0x5b);
  var total = 0;
  var count = 0;
  do {
    if (++count > 20) throw _invalid;
    final line = wire._object(
      3,
      (key) => switch (key) {
        'label' || 'dueOn' => wire._string(),
        'amountMinor' => wire._revision(),
        _ => throw _invalid,
      },
    );
    _field(line, 'label', 100);
    _date(line, 'dueOn');
    final amount = line['amountMinor']! as int;
    if (amount < 1 || amount > 10000000000) throw _invalid;
    total += amount;
  } while (wire._take(0x2c));
  wire._require(0x5d);
  return total;
}
