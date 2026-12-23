part of 'school_directory.dart';

/// The native observation is authoritative for past school dates and currency.
/// Local validation only bounds explicit civil-date inputs.
({DateTime from, DateTime to})? recordedFeeReceiptRange(String from, String to) {
  final first = _parseLeaveDay(from), last = _parseLeaveDay(to);
  if (first == null || last == null || first.year < 1900 ||
      last.isBefore(first) || last.difference(first).inDays > 30) {
    return null;
  }
  return (from: first, to: last);
}

bool recordedFeeReceiptCurrency(String currency) =>
    RegExp(r'^[A-Z]{3}$').stringMatch(currency) == currency;

typedef RecordedFeeReceiptDay = ({
  String receivedOn,
  int grossCount, BigInt grossMinor,
  int currentlyReversedCount, BigInt currentlyReversedMinor,
  int currentlyActiveCount, BigInt currentlyActiveMinor,
});

typedef RecordedFeeReceiptSummary = ({
  String from, String to, String schoolToday, String timezone,
  FeeCurrency currency, List<RecordedFeeReceiptDay> days,
});

const _feeReceiptSummaryBytes = 32768;
const _feeReceiptSummaryCap = 10000;

extension RecordedFeeReceiptSummaryDirectory on SchoolDirectory {
  Future<RecordedFeeReceiptSummary> recordedFeeReceiptSummary(
      SchoolMembership school, String from, String to, String currency,
      {required CancelToken cancel}) async {
    if (!school.permissions.contains('fees.read')) throw _forbidden;
    _comparisonId(school.id);
    final range = recordedFeeReceiptRange(from, to);
    if (range == null || !recordedFeeReceiptCurrency(currency)) throw _invalidDate;
    final generation = _session.generation, epoch = _session.protectedReadEpoch;
    return _boundedStaffQuizStatus(cancel, (request) async {
      final AccessLease lease;
      try {
        lease = await _session.access();
      } on NoWorkspaceSession {
        throw _signedOut;
      }
      void current() {
        if (request.isCancelled || cancel.isCancelled || !_session.isCurrent(lease) ||
            generation != _session.generation || epoch != _session.protectedReadEpoch) {
          throw _signedOut;
        }
      }
      Future<void> live() async {
        current();
        try {
          if ((await _session.access()).token != lease.token) throw _signedOut;
        } on NoWorkspaceSession {
          throw _signedOut;
        }
        current();
      }
      Future<void> prove() async {
        await live();
        final memberships = await _readMemberships(cancel: request,
          retryUnauthorized: false, requireCompleteResponse: true, exactPrivateJson: true);
        await live();
        final exact = memberships.where((row) => row.id == school.id);
        if (memberships.map((row) => row.id).toSet().length != memberships.length ||
            exact.length != 1 || exact.single.displayName != school.displayName ||
            !exact.single.permissions.contains('fees.read')) {
          throw _forbidden;
        }
      }
      await prove();
      ResponseBody? unconsumed;
      final String raw;
      try {
        await live();
        final reply = await _dio.get<ResponseBody>(
          '/api/v1/schools/${school.id}/fee-recorded-receipt-summary',
          queryParameters: {'from': from, 'to': to, 'currency': currency},
          cancelToken: request,
          options: Options(responseType: ResponseType.stream,
            followRedirects: false, receiveDataWhenStatusError: false,
            validateStatus: (code) => code == 200,
            headers: {'Authorization': 'Bearer ${lease.token}',
              'Accept': 'application/json', 'Cache-Control': 'no-store'}));
        unconsumed = reply.data;
        await live();
        final body = unconsumed, envelope = _feeReceiptSummaryEnvelope(reply.headers);
        if (body == null) throw _invalid;
        unconsumed = null;
        raw = await readBoundedUtf8Body(body.stream, maxBytes: _feeReceiptSummaryBytes,
          ensureCurrent: current, abort: request.cancel);
        if (envelope.identity && envelope.length != null &&
            utf8.encode(raw).length != envelope.length) {
          throw _invalid;
        }
        await live();
      } on DioException catch (error) {
        await live();
        throw switch (error.response?.statusCode) {
          401 => _signedOut,
          403 || 404 => _forbidden,
          400 => _invalidDate,
          _ => _unavailable,
        };
      } on FormatException {
        throw _invalid;
      } finally {
        final remaining = unconsumed;
        if (remaining != null) await remaining.stream.listen((_) {}).cancel();
      }
      final wire = _StaffCategoryWire(raw);
      final row = wire._object(8, (key) => switch(key) {
        'schoolId' || 'currency' || 'from' || 'to' || 'schoolToday' || 'timezone' =>
          wire._string(),
        'currencyMinorDigits' => wire._revision(),
        'days' => wire._comparisonArray(31, wire._feeReceiptSummaryDay),
        _ => throw _invalid,
      });
      wire._end();
      final exactCurrency = FeeCurrency.tryParse(row['currency'], row['currencyMinorDigits']);
      final today = _parseLeaveDay(row['schoolToday']);
      final zone = _field(row, 'timezone', 64);
      if (row['schoolId'] != school.id || row['currency'] != currency ||
          exactCurrency == null || row['from'] != from || row['to'] != to ||
          today == null || !range.to.isBefore(today) ||
          RegExp(r'^[A-Za-z0-9_+:/.-]{1,64}$').stringMatch(zone) != zone) {
        throw _invalid;
      }
      final days = row['days'] as List<RecordedFeeReceiptDay>;
      var count = 0;
      DateTime? previous;
      for (final day in days) {
        final date = _parseLeaveDay(day.receivedOn);
        count += day.grossCount;
        if (date == null || date.isBefore(range.from) || date.isAfter(range.to) ||
            (previous != null && !date.isAfter(previous)) || count > _feeReceiptSummaryCap) {
          throw _invalid;
        }
        previous = date;
      }
      await prove();
      await live();
      return (from: from, to: to, schoolToday: row['schoolToday'] as String,
        timezone: zone, currency: exactCurrency,
        days: List<RecordedFeeReceiptDay>.unmodifiable(days));
    });
  }
}

({bool identity, int? length}) _feeReceiptSummaryEnvelope(Headers headers) {
  List<String> values(String name) => headers.map.entries
      .where((entry) => entry.key.toLowerCase() == name)
      .expand((entry) => entry.value).toList();
  final directives = values('cache-control').expand((v) => v.split(','))
      .map((v) => v.trim().toLowerCase()).toList();
  final ages = values('age'), lengths = values('content-length'),
      encodings = values('content-encoding');
  final length = lengths.length == 1 ? lengths.single.trim() : null;
  final encoding = encodings.length == 1 ? encodings.single.trim().toLowerCase() : null;
  if (!_staffFollowupPrivateReceipt(headers) ||
      directives.toSet().length != directives.length ||
      ages.length > 1 || (ages.isNotEmpty && ages.single.trim() != '0') ||
      encodings.length > 1 || (encoding != null && !['identity','gzip'].contains(encoding)) ||
      lengths.length > 1 || (length != null &&
        (RegExp(r'^(0|[1-9][0-9]{0,4})$').stringMatch(length) != length ||
          int.parse(length) > _feeReceiptSummaryBytes))) {
    throw _invalid;
  }
  return (identity: encoding == null || encoding == 'identity',
    length: length == null ? null : int.parse(length));
}

extension _RecordedFeeReceiptSummaryWire on _StaffCategoryWire {
  RecordedFeeReceiptDay _feeReceiptSummaryDay() {
    final row = _object(7, (key) => switch(key) {
      'receivedOn' || 'grossMinor' || 'currentlyReversedMinor' || 'currentlyActiveMinor' =>
        _string(),
      'grossCount' || 'currentlyReversedCount' || 'currentlyActiveCount' => _revision(),
      _ => throw _invalid,
    });
    BigInt amount(String key) {
      final text = row[key] as String;
      if (RegExp(r'^(0|[1-9][0-9]{0,35})$').stringMatch(text) != text) throw _invalid;
      return BigInt.parse(text);
    }
    final gross = row['grossCount'] as int, reversed = row['currentlyReversedCount'] as int,
        active = row['currentlyActiveCount'] as int;
    final grossMinor = amount('grossMinor'), reversedMinor = amount('currentlyReversedMinor'),
        activeMinor = amount('currentlyActiveMinor');
    if (gross < 1 || gross > _feeReceiptSummaryCap ||
        reversed > _feeReceiptSummaryCap || active > _feeReceiptSummaryCap ||
        gross != reversed + active || grossMinor != reversedMinor + activeMinor ||
        (reversed == 0) != (reversedMinor == BigInt.zero) ||
        (active == 0) != (activeMinor == BigInt.zero) ||
        reversedMinor < BigInt.from(reversed) || activeMinor < BigInt.from(active)) {
      throw _invalid;
    }
    return (receivedOn: row['receivedOn'] as String, grossCount: gross, grossMinor: grossMinor,
      currentlyReversedCount: reversed, currentlyReversedMinor: reversedMinor,
      currentlyActiveCount: active, currentlyActiveMinor: activeMinor);
  }
}
