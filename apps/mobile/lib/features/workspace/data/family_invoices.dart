part of 'school_directory.dart';

typedef _FamilyInvoiceScope = (
  Object authority,
  String school,
  int account,
  int foreground,
);

/// Authorizes navigation from an in-session, server-returned linked child list.
/// The server must still recheck the guardian relationship for every read.
class FamilyFeeAccess {
  const FamilyFeeAccess._(this._scope);
  final _FamilyInvoiceScope _scope;
}

class FamilyInvoiceLink {
  const FamilyInvoiceLink._(
    this._scope,
    this._id,
    this._reference,
    this._currency,
    this._issuedAt,
    this._totalMinor,
  );

  final _FamilyInvoiceScope _scope;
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

  static FamilyInvoice _parse(
    _FamilyInvoiceScope scope,
    Map<String, Object?> data,
  ) {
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
  final _FamilyInvoiceScope _scope;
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
  _FamilyInvoiceScope _familyInvoiceScope(SchoolMembership school) => (
    _familyInvoiceAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<FamilyInvoicesPage> myFeeInvoices(
    SchoolMembership school,
    FamilyFeeAccess family, {
    FamilyInvoiceCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _familyInvoiceScope(school);
    if (family._scope != scope || (after != null && after._scope != scope)) {
      throw _forbidden;
    }
    final rows = await _get(
      '/api/v1/schools/${school.id}/my-fee-invoices',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._lastId},
      cancel: cancel,
      parse: (data) => FamilyInvoice._parse(scope, data),
    );
    if (rows.length > SchoolDirectory.pageSize) throw _invalid;
    var previous = after?._lastId;
    for (final row in rows) {
      final id = row.link._id;
      if (previous != null && id.compareTo(previous) <= 0) throw _invalid;
      previous = id;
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
    FamilyFeeAccess family,
    FamilyInvoiceLink invoice, {
    CancelToken? cancel,
  }) async {
    final scope = _familyInvoiceScope(school);
    if (family._scope != scope || invoice._scope != scope) throw _forbidden;
    return _getObject(
      '/api/v1/schools/${school.id}/my-fee-invoices/${invoice._id}',
      cancel: cancel,
      parse: (data) {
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
