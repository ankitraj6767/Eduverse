part of 'school_directory.dart';

/// Explicit civil-date selection within this exact assigned term and year.
/// No date is inferred from the device clock or a publication status.
DateTime? ownTeacherDayTimetableDate(
    AssignedClass assigned, AssignedTimetableTerm term, String text) {
  final day = _parseLeaveDay(text);
  if (day == null || day.year < 1900 ||
      day.isBefore(term.startsOn) || day.isAfter(term.endsOn) ||
      day.isBefore(assigned.startsOn) || day.isAfter(assigned.endsOn)) {
    return null;
  }
  return day;
}

const _ownTeacherDayByteLimit = 512 * 1024;

typedef OwnTeacherRecordedToday = ({String on,List<OwnRegularTimetablePeriod> periods});

extension OwnTeacherDayTimetableDirectory on SchoolDirectory {
  Future<List<OwnRegularTimetablePeriod>> currentOwnTeacherDayTimetable(
      SchoolMembership school, AssignedClass assigned, AssignedTimetableTerm term,
      String on, {required CancelToken cancel}) async =>
    (await _currentOwnTeacherDay(school,assigned,term,on,cancel:cancel)).periods;

  /// An explicit server-clock read for the already-selected class and term.
  /// No device date, guessed term, or dated/weekly fallback.
  Future<OwnTeacherRecordedToday> currentOwnTeacherDayTimetableToday(
      SchoolMembership school, AssignedClass assigned, AssignedTimetableTerm term,
      {required CancelToken cancel}) =>
    _currentOwnTeacherDay(school,assigned,term,null,cancel:cancel);

  Future<OwnTeacherRecordedToday> _currentOwnTeacherDay(
      SchoolMembership school, AssignedClass assigned, AssignedTimetableTerm term,
      String? on, {required CancelToken cancel}) async {
    final today=on==null;
    final path = _assignedPath(school, assigned);
    final scope = _timetableScope(school, assigned);
    if (term._scope != scope) throw _forbidden;
    for (final id in [school.id, assigned.yearId, assigned.classId, term._entityId]) {
      _comparisonId(id);
    }
    if(on!=null&&ownTeacherDayTimetableDate(assigned,term,on)==null) throw _invalidDate;

    // The current assigned-class native read requires no new role or broad
    // academic grant. Do not fall back to a class-wide/weekly/learner read.
    return _boundedStaffQuizStatus(cancel, (request) async {
      final AccessLease lease;
      try {
        lease = await _session.access();
      } on NoWorkspaceSession {
        throw _signedOut;
      }
      void current() {
        if (cancel.isCancelled || request.isCancelled || !_session.isCurrent(lease)) {
          throw _signedOut;
        }
        if (scope != _timetableScope(school, assigned) ||
            term._scope != scope || _assignedPath(school, assigned) != path) {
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
          retryUnauthorized: false, requireCompleteResponse: true, exactPrivateJson: true);
        await live();
        final exact = memberships.where((row) => row.id == school.id);
        if (memberships.map((row) => row.id).toSet().length != memberships.length ||
            exact.length != 1 || exact.single.displayName != school.displayName ||
            (today&&(exact.single.slug.value!=school.slug.value||
              memberships.map((row)=>_comparisonId(row.id)).toSet().length!=memberships.length))) {
          throw _forbidden;
        }
        final assignments = await _readAssignedClasses(exact.single,
          cancel: request, exactReviewProof: true, retryUnauthorized: false);
        await live();
        final matches = assignments.where((row) =>
            row.yearId == assigned.yearId && row.classId == assigned.classId);
        if (matches.length != 1 || matches.single.yearLabel != assigned.yearLabel ||
            matches.single.label != assigned.label || matches.single.section != assigned.section ||
            matches.single.startsOn != assigned.startsOn || matches.single.endsOn != assigned.endsOn) {
          throw _forbidden;
        }
      }

      await prove();
      ResponseBody? unconsumed;
      final String raw;
      try {
        await live();
        final reply = await _dio.get<ResponseBody>(
          '$path/terms/${term._entityId}/my-regular-timetable/day${today?'/today':''}',
          queryParameters: today?null:{'on': on}, cancelToken: request,
          options: Options(responseType: ResponseType.stream,
            followRedirects: false, receiveDataWhenStatusError: false,
            validateStatus: (code) => code == 200,
            headers: {'Authorization': 'Bearer ${lease.token}',
              'Accept': 'application/json', 'Cache-Control': 'no-store'}));
        unconsumed = reply.data;
        await live();
        final body = unconsumed, envelope = _ownTeacherDayEnvelope(reply.headers);
        if (body == null) throw _invalid;
        unconsumed = null;
        raw = await readBoundedUtf8Body(body.stream, maxBytes: _ownTeacherDayByteLimit,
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
      final row = wire._object(8, (key) => switch (key) {
        'schoolId' || 'yearId' || 'classId' || 'termId' || 'on' ||
            'termStartsOn' || 'termEndsOn' => wire._string(),
        'regularPeriods' => wire._comparisonArray(_nativeTimetablePeriodLimit,
          wire._ownTeacherDayPeriod),
        _ => throw _invalid,
      });
      wire._end();
      if (row['schoolId'] != school.id || row['yearId'] != assigned.yearId ||
          row['classId'] != assigned.classId || row['termId'] != term._entityId ||
          (!today&&row['on'] != on) || _date(row, 'termStartsOn') != term.startsOn ||
          _date(row, 'termEndsOn') != term.endsOn) {
        throw _invalid;
      }
      final selectedDay=row['on'] as String;
      final date=ownTeacherDayTimetableDate(assigned,term,selectedDay);
      if(date==null) throw _invalid;
      final entries = row['regularPeriods'] as List<(String,OwnRegularTimetablePeriod)>;
      final ids = <String>{}, labels = <String,String>{};
      final periods = <OwnRegularTimetablePeriod>[];
      String? previous;
      for (final (id, period) in entries) {
        // Native ordering is starts_minute, ends_minute, id (not a promise
        // that overlapping recurring periods are delivered independently).
        final order = '${period.startsAt}${period.endsAt}$id';
        if (period.weekday != date.weekday || !ids.add(id) ||
            (previous != null && order.compareTo(previous) <= 0) ||
            labels.putIfAbsent(period.subjectCode, () => period.subjectLabel) != period.subjectLabel) {
          throw _invalid;
        }
        previous = order;
        periods.add(period);
      }
      await prove();
      await live();
      return (on:selectedDay,periods:List<OwnRegularTimetablePeriod>.unmodifiable(periods));
    });
  }
}

({bool identity, int? length}) _ownTeacherDayEnvelope(Headers headers) {
  List<String> values(String key) => headers.map.entries
      .where((entry) => entry.key.toLowerCase() == key)
      .expand((entry) => entry.value).toList();
  final directives = values('cache-control').expand((value) => value.split(','))
      .map((value) => value.trim().toLowerCase()).toList();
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
          int.parse(length) > _ownTeacherDayByteLimit))) {
    throw _invalid;
  }
  return (identity: encoding == null || encoding == 'identity',
    length: length == null ? null : int.parse(length));
}

extension _OwnTeacherDayWire on _StaffCategoryWire {
  (String,OwnRegularTimetablePeriod) _ownTeacherDayPeriod() {
    final row = _object(6, (key) => switch(key) {
      'id' || 'subjectCode' || 'subjectLabel' || 'startsAt' || 'endsAt' => _string(),
      'weekday' => _revision(),
      _ => throw _invalid,
    });
    final id = _comparisonId(row['id']), code = _field(row,'subjectCode',24),
        label = _field(row,'subjectLabel',120);
    final day = row['weekday'] as int;
    final start = _clock(row,'startsAt'), end = _clock(row,'endsAt');
    if (_subjectCode.stringMatch(code) != code || day < 1 || day > 7 ||
        start.compareTo(end) >= 0) {
      throw _invalid;
    }
    return (id,(subjectCode: code, subjectLabel: label, weekday: day,
      startsAt: start, endsAt: end));
  }
}
