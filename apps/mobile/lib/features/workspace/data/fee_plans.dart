part of 'school_directory.dart';

typedef _FeesScope = (
  Object authority,
  String school,
  int account,
  int foreground,
);

class FeePlanLink {
  const FeePlanLink._(
    this._scope,
    this._id,
    this._year,
    this._classId,
    this._currency,
    this._revision,
    this._publishedAtRevision,
  );

  final _FeesScope _scope;
  final String _id;
  final String _year;
  final String? _classId;
  final FeeCurrency _currency;
  final int _revision;
  final bool _publishedAtRevision;
}

class FeePlanSummary {
  const FeePlanSummary._(this.link, this.label, this.published);

  final FeePlanLink link;
  final String label;
  final bool published;
  String get status => published ? 'Published' : 'Draft / unpublished';
  String get academicScope => link._classId == null
      ? 'Academic-year plan without a class restriction'
      : 'Class-specific plan';

  static FeePlanSummary _parse(_FeesScope scope, Map<String, Object?> json) {
    final published = json['published'];
    final revision = json['revision'];
    final currency = FeeCurrency.tryParse(
      json['currency'],
      json['currencyMinorDigits'],
    );
    if (published is! bool ||
        revision is! int ||
        revision < 0 ||
        revision > 9007199254740991 ||
        currency == null ||
        !json.containsKey('classId')) {
      throw _invalid;
    }
    return FeePlanSummary._(
      FeePlanLink._(
        scope,
        _id(json),
        _id(json, 'yearId'),
        json['classId'] == null ? null : _id(json, 'classId'),
        currency,
        revision,
        published,
      ),
      _field(json, 'label', 100),
      published,
    );
  }
}

class FeePlanCursor {
  const FeePlanCursor._(this._scope, this._lastId);

  final _FeesScope _scope;
  final String _lastId;
}

class FeePlansPage {
  const FeePlansPage._(this.plans, this.next);

  final List<FeePlanSummary> plans;
  final FeePlanCursor? next;
}

class FeePlanLine {
  const FeePlanLine._(this.label, this.dueOn, this._amountMinor);

  final String label;
  final DateTime dueOn;
  final int _amountMinor;

  static FeePlanLine _parse(Map<String, Object?> json) {
    final amount = json['amountMinor'];
    if (amount is! int || amount < 1 || amount > 10000000000) throw _invalid;
    return FeePlanLine._(
      _field(json, 'label', 100),
      _date(json, 'dueOn'),
      amount,
    );
  }
}

class FeePlanDetails {
  const FeePlanDetails._(this.plan, this.lines, this._totalMinor);

  final FeePlanSummary plan;
  final List<FeePlanLine> lines;
  final int _totalMinor;

  String get formattedTotal => plan.link._currency.formatMinor(_totalMinor);
  String formattedAmount(FeePlanLine line) =>
      plan.link._currency.formatMinor(line._amountMinor);
}

extension FeesDirectory on SchoolDirectory {
  _FeesScope _feeScope(SchoolMembership school) {
    if (!school.canReadFees) throw _forbidden;
    return (
      _feeAuthority,
      school.id,
      _session.generation,
      _session.protectedReadEpoch,
    );
  }

  Future<FeePlansPage> feePlans(
    SchoolMembership school, {
    FeePlanCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _feeScope(school);
    if (after != null && after._scope != scope) throw _forbidden;
    final rows = await _get(
      '/api/v1/schools/${school.id}/fee-plans',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._lastId},
      cancel: cancel,
      parse: (json) => FeePlanSummary._parse(scope, json),
    );
    if (rows.length > SchoolDirectory.pageSize) throw _invalid;
    var previous = after?._lastId;
    for (final row in rows) {
      final id = row.link._id;
      if (previous != null && id.compareTo(previous) <= 0) throw _invalid;
      previous = id;
    }
    return FeePlansPage._(
      rows,
      rows.length == SchoolDirectory.pageSize
          ? FeePlanCursor._(scope, rows.last.link._id)
          : null,
    );
  }

  Future<FeePlanDetails> readFeePlan(
    SchoolMembership school,
    FeePlanLink link, {
    CancelToken? cancel,
  }) async {
    if (link._scope != _feeScope(school)) throw _forbidden;
    return _getObject(
      '/api/v1/schools/${school.id}/fee-plans/${link._id}',
      cancel: cancel,
      parse: (json) {
        final summary = json['plan'];
        final items = json['lines'];
        final total = json['totalMinor'];
        if (summary is! Map<String, Object?> ||
            items is! List ||
            items.isEmpty ||
            items.length > 20 ||
            total is! int ||
            total < 1 ||
            total > 200000000000) {
          throw _invalid;
        }
        final plan = FeePlanSummary._parse(link._scope, summary);
        final id = plan.link;
        if (id._id != link._id ||
            id._year != link._year ||
            id._classId != link._classId ||
            id._currency.code != link._currency.code ||
            id._currency.minorDigits != link._currency.minorDigits ||
            id._revision < link._revision ||
            (id._revision == link._revision &&
                plan.published != link._publishedAtRevision)) {
          throw _invalid;
        }
        final lines = <FeePlanLine>[];
        var sum = 0;
        for (final item in items) {
          if (item is! Map<String, Object?>) throw _invalid;
          final line = FeePlanLine._parse(item);
          lines.add(line);
          sum += line._amountMinor;
        }
        if (sum != total) throw _invalid;
        return FeePlanDetails._(plan, List.unmodifiable(lines), total);
      },
    );
  }
}
