part of 'school_directory.dart';

typedef HistoricalClassActivityDay = ({
  DateTime day,
  List<String> labels,
});

class HistoricalClassActivity {
  const HistoricalClassActivity._(this.timezone, this.days);

  final String timezone;
  final List<HistoricalClassActivityDay> days;
}

/// Validate only civil date syntax and the exact selected academic year.
/// The endpoint, not the device clock, decides which school days are past.
({DateTime from, DateTime to})? classActivityHistoryRange(
    AssignedClass assigned, String fromText, String toText) {
  final from = _parseLeaveDay(fromText), to = _parseLeaveDay(toText);
  if (from == null || to == null || from.year < 1900 ||
      to.isBefore(from) || from.isBefore(assigned.startsOn) ||
      to.isAfter(assigned.endsOn) || to.difference(from).inDays > 30) {
    return null;
  }
  return (from: from, to: to);
}

extension HistoricalClassActivityDirectory on SchoolDirectory {
  Future<HistoricalClassActivity> readAssignedClassActivityHistory(
      SchoolMembership school, AssignedClass assigned, String from, String to,
      {required CancelToken cancel}) async {
    final path = _assignedPath(school, assigned);
    if (!school.canReadClassActivity) throw _forbidden;
    _comparisonId(school.id);
    _comparisonId(assigned.yearId);
    _comparisonId(assigned.classId);
    final range = classActivityHistoryRange(assigned, from, to);
    if (range == null) throw _invalidDate;

    return _withStaffFollowupTransport(cancel, (request) async {
      final AccessLease lease;
      try {
        lease = await _session.access();
      } on NoWorkspaceSession {
        throw _signedOut;
      }
      void current() {
        if (cancel.isCancelled || request.isCancelled ||
            !_session.isCurrent(lease)) {
          throw _signedOut;
        }
        if (!school.canReadClassActivity || _assignedPath(school, assigned) != path) {
          throw _forbidden;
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
          retryUnauthorized: false, requireCompleteResponse: true,
          exactPrivateJson: true);
        await live();
        final exact = memberships.where((m) => m.id == school.id);
        if (memberships.map((m) => m.id).toSet().length != memberships.length ||
            exact.length != 1 || !exact.single.canReadClassActivity ||
            exact.single.displayName != school.displayName) {
          throw _forbidden;
        }
        final assignments = await _readAssignedClasses(exact.single,
          cancel: request, exactReviewProof: true, retryUnauthorized: false);
        await live();
        final matches = assignments.where((r) => r.yearId == assigned.yearId &&
            r.classId == assigned.classId);
        if (matches.length != 1 || matches.single.yearLabel != assigned.yearLabel ||
            matches.single.label != assigned.label ||
            matches.single.section != assigned.section ||
            matches.single.startsOn != assigned.startsOn ||
            matches.single.endsOn != assigned.endsOn) {
          throw _forbidden;
        }
      }

      await prove();
      ResponseBody? unconsumed;
      final String raw;
      try {
        await live();
        final reply = await _dio.get<ResponseBody>('$path/activity-history',
          queryParameters: {'from': from, 'to': to}, cancelToken: request,
          options: Options(responseType: ResponseType.stream,
            followRedirects: false, receiveDataWhenStatusError: false,
            validateStatus: (code) => code == 200, headers: {
              'Authorization': 'Bearer ${lease.token}',
              'Accept': 'application/json', 'Cache-Control': 'no-store',
            }));
        unconsumed = reply.data;
        await live();
        final body = unconsumed;
        final declared = _activityHistoryEnvelope(reply.headers);
        if (body == null) throw _invalid;
        unconsumed = null;
        raw = await readBoundedUtf8Body(body.stream, maxBytes: _activityHistoryByteLimit,
          ensureCurrent: current, abort: request.cancel);
        if (declared.identity && declared.length != null &&
            utf8.encode(raw).length != declared.length) {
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
      final row = wire._object(7, (key) => switch (key) {
        'schoolId' || 'yearId' || 'classId' || 'from' || 'to' ||
            'timezone' => wire._string(),
        'days' => wire._comparisonArray(31, wire._historicalClassActivityDay),
        _ => throw _invalid,
      });
      wire._end();
      if (row['schoolId'] != school.id || row['yearId'] != assigned.yearId ||
          row['classId'] != assigned.classId || row['from'] != from ||
          row['to'] != to) {
        throw _invalid;
      }
      final days = row['days'] as List<HistoricalClassActivityDay>;
      DateTime? previous;
      for (final day in days) {
        if (day.day.isBefore(range.from) || day.day.isAfter(range.to) ||
            (previous != null && !day.day.isAfter(previous))) {
          throw _invalid;
        }
        previous = day.day;
      }
      final result = HistoricalClassActivity._(_managedConferenceZone(row), days);
      await prove();
      await live();
      return result;
    });
  }
}

const _activityHistoryByteLimit = 16384;
({bool identity, int? length}) _activityHistoryEnvelope(Headers headers) {
  List<String> values(String key) => headers.map.entries
      .where((entry) => entry.key.toLowerCase() == key)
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
        (RegExp(r'^(0|[1-9][0-9]{0,5})$').stringMatch(length) != length ||
          int.parse(length) > _activityHistoryByteLimit))) {
    throw _invalid;
  }
  return (identity: encoding == null || encoding == 'identity',
    length: length == null ? null : int.parse(length));
}

extension _HistoricalActivityWire on _StaffCategoryWire {
  HistoricalClassActivityDay _historicalClassActivityDay() {
    final row = _object(2, (key) => switch (key) {
      'day' => _string(),
      'categories' => _parseClassActivityLabels(this),
      _ => throw _invalid,
    });
    final day = _parseLeaveDay(row['day']);
    final labels = row['categories'] as List<String>;
    // A missing day is omitted, never materialized as an invented empty day.
    if (day == null || labels.isEmpty) throw _invalid;
    return (day: day, labels: labels);
  }
}
