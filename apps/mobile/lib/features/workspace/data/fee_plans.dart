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
      parse: (json) => _parseFeePlanDetail(link, json),
    );
  }
}

FeePlanDetails _parseFeePlanDetail(FeePlanLink link, Map<String, Object?> json) {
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

}

enum FeePublicationOutcome { notSent, uncertain, recorded, observed }

final class ReviewedFeePublication {
  ReviewedFeePublication._(this._basis, this._epoch);
  FeePlanDetails? _basis;
  final Object _epoch;
  Object? _owner;
  bool _used = false;
  bool _laterSeen = false;
  bool get targetPublished => !(_basis?.plan.published ?? false);
  String get label => _basis?.plan.label ?? '';
  int get revision => _basis?.plan.link._revision ?? 0;
  String get formattedTotal => _basis?.formattedTotal ?? '';
  void forget() { _basis = null; }
}

final class _FeePublicationFence {
  _FeePublicationFence(this.generation);
  final int generation;
  final salt = (Random.secure().nextInt(1 << 30), Random.secure().nextInt(1 << 30));
  final epochs = <int, Object>{};
  final pending = <int, Object>{};
  int key(FeePlanLink link) => Object.hash(salt, link._scope.$2, link._id);
  Object? epoch(int key) {
    if (epochs.containsKey(key)) return epochs[key];
    if (epochs.length >= 2048) return null;
    return epochs[key] = Object();
  }
  Object? claim(int key, Object before) {
    if (!identical(epochs[key], before) || pending.containsKey(key)) return null;
    final owner = Object();
    pending[key] = owner;
    epochs[key] = Object();
    return owner;
  }
  void finish(int key, Object owner) {
    if (identical(pending[key], owner)) pending.remove(key);
  }
}
final _feePublicationFences = Expando<_FeePublicationFence>();

FeePlanDetails _feePublicationWire(FeePlanLink link, String raw) {
  final wire = _StaffCategoryWire(raw);
  final nullClass = Object();
  final json = wire._object(3, (name) => switch (name) {
    'plan' => wire._object(8, (key) => switch (key) {
      'id' || 'yearId' || 'label' || 'currency' => wire._string(),
      'classId' => (() {
        wire._space();
        if (wire._wire.startsWith('null', wire._at)) {
          wire._at += 4;
          return nullClass;
        }
        return wire._string();
      })(),
      'published' => wire._boolean(),
      'revision' || 'currencyMinorDigits' => wire._revision(),
      _ => throw _invalid,
    }),
    'lines' => (() {
      wire._require(0x5b);
      final lines = <Map<String, Object?>>[];
      if (!wire._take(0x5d)) {
        do {
          if (lines.length >= 20) throw _invalid;
          lines.add(wire._object(3, (key) => switch (key) {
            'label' || 'dueOn' => wire._string(),
            'amountMinor' => wire._revision(),
            _ => throw _invalid,
          }));
        } while (wire._take(0x2c));
        wire._require(0x5d);
      }
      return lines;
    })(),
    'totalMinor' => wire._revision(),
    _ => throw _invalid,
  });
  wire._end();
  final summary = json['plan']! as Map<String, Object?>;
  if (identical(summary['classId'], nullClass)) summary['classId'] = null;
  return _parseFeePlanDetail(link, json);
}

bool _sameFeePlanContent(FeePlanDetails a, FeePlanDetails b) {
  final x = a.plan.link, y = b.plan.link;
  if (x._scope != y._scope || x._id != y._id || x._year != y._year ||
      x._classId != y._classId || x._currency.code != y._currency.code ||
      x._currency.minorDigits != y._currency.minorDigits || a.plan.label != b.plan.label ||
      a._totalMinor != b._totalMinor || a.lines.length != b.lines.length) {
    return false;
  }
  for (var i = 0; i < a.lines.length; i++) {
    final left = a.lines[i], right = b.lines[i];
    if (left.label != right.label || left.dueOn != right.dueOn || left._amountMinor != right._amountMinor) return false;
  }
  return true;
}

bool _sameFeePublicationBasis(FeePlanDetails a, FeePlanDetails b) =>
    _sameFeePlanContent(a, b) && a.plan.link._revision == b.plan.link._revision &&
    a.plan.published == b.plan.published;
bool _matchesFeePublication(FeePlanDetails a, FeePlanDetails b) =>
    _sameFeePlanContent(a, b) && b.plan.link._revision == a.plan.link._revision + 1 &&
    a.plan.published != b.plan.published;

bool _feePublicationPrivateReceipt(Headers headers) {
  if (!_staffFollowupPrivateReceipt(headers)) return false;
  List<String> values(String name) => headers.map.entries
      .where((entry) => entry.key.toLowerCase() == name)
      .expand((entry) => entry.value).toList(growable: false);
  final directives = values('cache-control').expand((value) => value.split(','))
      .map((value) => value.trim().toLowerCase()).toList(growable: false);
  final age = values('age'), encoding = values('content-encoding'), length = values('content-length');
  return values('cache-control').length == 1 &&
      directives.toSet().length == directives.length &&
      (age.isEmpty || (age.length == 1 && age.single.trim() == '0')) &&
      (encoding.isEmpty || (encoding.length == 1 &&
          const {'identity', 'gzip'}.contains(encoding.single.trim().toLowerCase()))) &&
      (length.isEmpty || (length.length == 1 &&
          RegExp(r'^(0|[1-9][0-9]{0,15})$').hasMatch(length.single.trim())));
}

extension ReviewedFeePublicationDirectory on SchoolDirectory {
  _FeePublicationFence _feePublicationFence() {
    var fence = _feePublicationFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _FeePublicationFence(_session.generation);
      _feePublicationFences[this] = fence;
    }
    return fence;
  }
  void _requireFeePublication(SchoolMembership school, FeePlanLink link, CancelToken cancel) {
    if (cancel.isCancelled) throw _unavailable;
    if (!school.permissions.contains('fees.manage') || _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended || link._scope != _feeScope(school)) {
      throw _forbidden;
    }
  }
  Future<void> _proveFeePublication(SchoolMembership school, FeePlanLink link, CancelToken cancel) async {
    _requireFeePublication(school, link, cancel);
    final rows = await _readMemberships(cancel: cancel, retryUnauthorized: false,
      requireCompleteResponse: true, exactPrivateJson: true);
    _requireFeePublication(school, link, cancel);
    final exact = rows.where((row) => row.id == school.id);
    if (exact.length != 1 || !exact.single.permissions.contains('fees.manage')) throw _forbidden;
  }
  bool canReviewFeePublication(SchoolMembership school, FeePlanDetails basis) {
    final link = basis.plan.link;
    if (!school.permissions.contains('fees.manage') || _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended || link._scope != _feeScope(school) ||
        link._revision >= 9007199254740991) {
      return false;
    }
    final fence = _feePublicationFence();
    return !fence.pending.containsKey(fence.key(link));
  }
  String _feePublicationPath(SchoolMembership school, FeePlanLink link) =>
      '/api/v1/schools/${school.id}/fee-plans/${link._id}';
  Future<FeePlanDetails> _exactFeePublicationRead(SchoolMembership school, FeePlanLink link, CancelToken cancel) =>
    _read<FeePlanDetails>(_feePublicationPath(school, link), cancel: cancel, retryUnauthorized: false,
      requireCompleteResponse: true, requirePrivateNoStore: true, requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 32768, parse: (raw) {
        if (raw is! String) throw _invalid;
        return _feePublicationWire(link, raw);
      });

  Future<void> _reproveFeePublicationBasis(SchoolMembership school, FeePlanDetails basis, CancelToken cancel) async {
    final link = basis.plan.link;
    await _proveFeePublication(school, link, cancel);
    if (!_sameFeePublicationBasis(basis, await _exactFeePublicationRead(school, link, cancel))) throw _forbidden;
    await _proveFeePublication(school, link, cancel);
    _requireFeePublication(school, link, cancel);
  }
  Future<ReviewedFeePublication> prepareFeePublication(SchoolMembership school, FeePlanDetails basis,
      {required CancelToken cancel}) async {
    if (!canReviewFeePublication(school, basis)) throw _forbidden;
    final link = basis.plan.link, fence = _feePublicationFence(), key = fence.key(link), epoch = fence.epoch(key);
    if (epoch == null) throw _forbidden;
    await _reproveFeePublicationBasis(school, basis, cancel);
    _requireFeePublication(school, link, cancel);
    if (!identical(fence.epoch(key), epoch) || fence.pending.containsKey(key)) throw _forbidden;
    return ReviewedFeePublication._(basis, epoch);
  }
  bool _observeExactFeePublication(ReviewedFeePublication review, FeePlanDetails basis, FeePlanDetails current) {
    if (current.plan.link._revision > basis.plan.link._revision + 1) {
      review._laterSeen = true;
    }
    return !review._laterSeen && _matchesFeePublication(basis, current);
  }
  Future<void> _readFeePublicationEvidence(SchoolMembership school, ReviewedFeePublication review,
      FeePlanDetails basis, CancelToken cancel) async {
    final link = basis.plan.link;
    await _proveFeePublication(school, link, cancel);
    final current = await _exactFeePublicationRead(school, link, cancel);
    if (!_observeExactFeePublication(review, basis, current)) throw _invalid;
    await _proveFeePublication(school, link, cancel);
    _requireFeePublication(school, link, cancel);
  }
  Future<FeePublicationOutcome> confirmFeePublication(SchoolMembership school, ReviewedFeePublication review,
      {required CancelToken cancel}) async {
    final basis = review._basis;
    if (basis == null || review._used) return FeePublicationOutcome.notSent;
    var sent = false;
    try {
      if (!canReviewFeePublication(school, basis)) return FeePublicationOutcome.notSent;
      final link = basis.plan.link, fence = _feePublicationFence(), key = fence.key(link);
      return await _withStaffFollowupTransport(cancel, (request) async {
        await _reproveFeePublicationBasis(school, basis, request);
        final lease = await _session.access();
        void live() {
          _requireFeePublication(school, link, request);
          _requireFeePublication(school, link, cancel);
          if (!_session.isCurrent(lease) || !identical(review._basis, basis)) throw _signedOut;
        }
        live();
        if (review._used) return FeePublicationOutcome.notSent;
        final owner = fence.claim(key, review._epoch);
        if (owner == null) return FeePublicationOutcome.notSent;
        review._owner = owner;
        review._used = true;
        sent = true;
        final response = await _dio.put<ResponseBody>('${_feePublicationPath(school, link)}/publication',
          data: {'published': !basis.plan.published, 'expectedRevision': link._revision}, cancelToken: request,
          options: Options(followRedirects: false, responseType: ResponseType.stream, receiveDataWhenStatusError: false,
            validateStatus: (status) => status == 200, contentType: Headers.jsonContentType,
            headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json', 'Cache-Control': 'no-store'}));
        live();
        final body = response.data;
        if (response.statusCode != 200 || body == null || !_feePublicationPrivateReceipt(response.headers)) {
          request.cancel();
          throw _invalid;
        }
        final raw = await readBoundedUtf8Body(body.stream, maxBytes: 32768, ensureCurrent: live, abort: request.cancel);
        final length = response.headers.value('content-length');
        final encoding = response.headers.value('content-encoding')?.trim().toLowerCase();
        if (length != null && (encoding == null || encoding == 'identity') &&
            int.tryParse(length.trim()) != utf8.encode(raw).length) {
          throw _invalid;
        }
        if (!_observeExactFeePublication(review, basis, _feePublicationWire(link, raw))) throw _invalid;
        await _readFeePublicationEvidence(school, review, basis, request);
        live();
        fence.finish(key, owner);
        return FeePublicationOutcome.recorded;
      });
    } catch (_) {
      return sent ? FeePublicationOutcome.uncertain : FeePublicationOutcome.notSent;
    }
  }
  Future<FeePublicationOutcome> checkFeePublication(SchoolMembership school, ReviewedFeePublication review,
      {required CancelToken cancel}) async {
    final basis = review._basis, owner = review._owner;
    if (basis == null || owner == null) return FeePublicationOutcome.uncertain;
    try {
      final link = basis.plan.link;
      await _readFeePublicationEvidence(school, review, basis, cancel);
      _requireFeePublication(school, link, cancel);
      if (!identical(review._basis, basis)) return FeePublicationOutcome.uncertain;
      final fence = _feePublicationFence();
      fence.finish(fence.key(link), owner);
      return FeePublicationOutcome.observed;
    } catch (_) {
      return FeePublicationOutcome.uncertain;
    }
  }
}
