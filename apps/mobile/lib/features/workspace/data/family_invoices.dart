part of 'school_directory.dart';

class FamilyInvoiceLink {
  const FamilyInvoiceLink._(
    this._scope,
    this._id,
    this._reference,
    this._currency,
    this._issuedAt,
    this._totalMinor,
  );

  final _FamilyScope _scope;
  final String _id;
  final String _reference;
  final FeeCurrency _currency;
  final DateTime _issuedAt;
  final int _totalMinor;
}

class FamilyInvoice {
  const FamilyInvoice._(this.link, this.studentName);

  final FamilyInvoiceLink link;
  final String studentName;

  String get reference => link._reference;
  DateTime get issuedAt => link._issuedAt;
  String get formattedTotal => link._currency.formatMinor(link._totalMinor);

  static FamilyInvoice _parse(_FamilyScope scope, Map<String, Object?> data) {
    final currency = FeeCurrency.tryParse(
      data['currency'],
      data['currencyMinorDigits'],
    );
    final total = data['totalMinor'];
    if (currency == null ||
        total is! int ||
        total < 1 ||
        total > 200000000000 ||
        (data.containsKey('state') && data['state'] != 'ISSUED')) {
      throw _invalid;
    }
    return FamilyInvoice._(
      FamilyInvoiceLink._(
        scope,
        _id(data),
        _field(data, 'reference', 40),
        currency,
        _directoryInstant(data, 'issuedAt'),
        total,
      ),
      _field(data, 'studentName', 160),
    );
  }
}

class FamilyInvoiceCursor {
  const FamilyInvoiceCursor._(this._scope, this._lastId);
  final _FamilyScope _scope;
  final String _lastId;
}

class FamilyInvoicesPage {
  const FamilyInvoicesPage._(this.invoices, this.next);
  final List<FamilyInvoice> invoices;
  final FamilyInvoiceCursor? next;
}

class FamilyInvoiceDetail {
  const FamilyInvoiceDetail._(this.invoice, this.lines);
  final FamilyInvoice invoice;
  final List<FeePlanLine> lines;

  String formattedAmount(FeePlanLine line) =>
      invoice.link._currency.formatMinor(line._amountMinor);
}

extension FamilyInvoicesDirectory on SchoolDirectory {
  Future<FamilyInvoicesPage> myFeeInvoices(
    SchoolMembership school,
    FamilyAccess family, {
    FamilyInvoiceCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _familyScope(school);
    if (family._scope != scope || (after != null && after._scope != scope)) {
      throw _forbidden;
    }
    final rows = await _get(
      '/api/v1/schools/${school.id}/my-fee-invoices',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._lastId},
      cancel: cancel,
      // A partial empty page proves neither absence nor access.
      requireCompleteResponse: true,
      requireJsonMediaType: true,
      parse: (data) => FamilyInvoice._parse(scope, data),
    );
    if (rows.length > SchoolDirectory.pageSize ||
        !issuedInvoicePageHasCoherentIdentity(
          rows.map((row) => (id: row.link._id, reference: row.reference)),
          afterId: after?._lastId,
        )) {
      throw _invalid;
    }
    return FamilyInvoicesPage._(
      rows,
      rows.length == SchoolDirectory.pageSize
          ? FamilyInvoiceCursor._(scope, rows.last.link._id)
          : null,
    );
  }

  Future<FamilyInvoiceDetail> readMyFeeInvoice(
    SchoolMembership school,
    FamilyAccess family,
    FamilyInvoiceLink invoice, {
    CancelToken? cancel,
  }) async {
    final scope = _familyScope(school);
    if (family._scope != scope || invoice._scope != scope) throw _forbidden;
    // The exact issued detail also proves access before reading receipts.
    // A parseable partial response is not a complete invoice or that proof.
    return _read<FamilyInvoiceDetail>(
      '/api/v1/schools/${school.id}/my-fee-invoices/${invoice._id}',
      cancel: cancel,
      requireCompleteResponse: true,
      requireJsonMediaType: true,
      parse: (data) {
        if (data is! Map<String, Object?>) throw _invalid;
        final header = data['invoice'];
        final items = data['lines'];
        if (header is! Map<String, Object?> ||
            items is! List ||
            items.isEmpty ||
            items.length > 20) {
          throw _invalid;
        }
        final summary = FamilyInvoice._parse(scope, header);
        final link = summary.link;
        if (link._id != invoice._id ||
            link._reference != invoice._reference ||
            link._currency.code != invoice._currency.code ||
            link._currency.minorDigits != invoice._currency.minorDigits ||
            !link._issuedAt.isAtSameMomentAs(invoice._issuedAt) ||
            link._totalMinor != invoice._totalMinor) {
          throw _invalid;
        }
        final lines = <FeePlanLine>[];
        var total = 0;
        for (final item in items) {
          if (item is! Map<String, Object?>) throw _invalid;
          final line = FeePlanLine._parse(item);
          lines.add(line);
          total += line._amountMinor;
        }
        if (total != link._totalMinor) throw _invalid;
        return FamilyInvoiceDetail._(summary, List.unmodifiable(lines));
      },
    );
  }
}
