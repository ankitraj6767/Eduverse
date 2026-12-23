part of 'school_directory.dart';

extension ManagedTimetableGrant on SchoolMembership {
  // The manager-specific catalogue is separate from assignment-only reading.
  // Timetable's existing regular catalogue has no independent module toggle.
  bool get canReadManagedTimetable => canReadAcademics &&
      permissions.contains('academics.manage');
}

final class ManagedTimetableTerm {
  const ManagedTimetableTerm._(
    this._year, this._course, this._id, this.label, this.startsOn, this.endsOn,
  );
  final AcademicYear _year;
  final AcademicClass _course;
  final String _id, label;
  final DateTime startsOn, endsOn;
  String get yearLabel => _year.label;
  String get classLabel => _course.label;
  String get section => _course.section;
}

typedef ManagedTimetablePeriod = ({
  String subjectCode, String subjectLabel, int weekday,
  String startsAt, String endsAt, String? room,
});

final _managedTimetableUnsafe = RegExp(r'[\p{Cc}\p{Cs}\p{Cf}]', unicode: true);

String _managedTimetableText(Object? value, int max) {
  if (value is! String || value.isEmpty || value.trim() != value ||
      value.length > max || _managedTimetableUnsafe.hasMatch(value)) {
    throw _invalid;
  }
  return value;
}

extension ManagedTimetableDirectory on SchoolDirectory {
  Future<T> _managedTimetableRead<T>(
    SchoolMembership school, CancelToken cancel, String path,
    T Function(_StaffCategoryWire) parse, {
    AcademicYear? year, AcademicClass? course,
  }) async {
    final scope = _academicDiscoveryScope(school);
    _comparisonId(school.id);
    if (year != null) _comparisonId(year.id);
    if (course != null) _comparisonId(course.id);
    void selected() {
      if (!school.canReadManagedTimetable ||
          scope != _academicDiscoveryScope(school) ||
          (year != null && (year._discoveryScope != scope ||
            year._schoolId != school.id)) ||
          (course != null && (year == null ||
            !_matchesClass(school, year, course) ||
            !identical(course._selectedYear, year)))) {
        throw _forbidden;
      }
      if (cancel.isCancelled || _session.protectedReadsSuspended ||
          _session.phase != SessionPhase.signedIn) {
        throw _signedOut;
      }
    }
    selected();
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    Future<void> live() async {
      selected();
      try {
        if (!_session.isCurrent(lease) ||
            (await _session.access()).token != lease.token) {
          throw _signedOut;
        }
      } on NoWorkspaceSession {
        throw _signedOut;
      }
      selected();
      if (!_session.isCurrent(lease)) throw _signedOut;
    }
    Future<void> prove() async {
      await live();
      final members = await _readMemberships(cancel: cancel,
        retryUnauthorized: false, requireCompleteResponse: true,
        exactPrivateJson: true);
      await live();
      final exact = members.where((m) => m.id == school.id);
      if (members.map((m) => m.id).toSet().length != members.length ||
          exact.length != 1 || !exact.single.canReadManagedTimetable) {
        throw _forbidden;
      }
    }
    await prove();
    final String raw;
    ResponseBody? remaining;
    try {
      final reply = await _dio.get<ResponseBody>(path, cancelToken: cancel,
        options: Options(responseType: ResponseType.stream,
          followRedirects: false, receiveDataWhenStatusError: false,
          validateStatus: (status) => status == 200,
          headers: {'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json', 'Cache-Control': 'no-store'}));
      remaining = reply.data;
      await live();
      final body = remaining;
      if (body == null || !_staffFollowupPrivateReceipt(reply.headers)) {
        throw _invalid;
      }
      List<String> values(String name) => reply.headers.map.entries
          .where((entry) => entry.key.toLowerCase() == name)
          .expand((entry) => entry.value).toList();
      final cache = values('cache-control').expand((v) => v.split(','))
          .map((v) => v.trim().toLowerCase()).toList();
      final age = values('age'), encoding = values('content-encoding'),
          lengths = values('content-length');
      final length = lengths.length == 1 ? lengths.single.trim() : null;
      final coding = encoding.length == 1 ? encoding.single.trim().toLowerCase() : null;
      const max = 1024 * 1024;
      if (cache.toSet().length != cache.length ||
          age.length > 1 || (age.isNotEmpty && age.single.trim() != '0') ||
          encoding.length > 1 || (coding != null && !['identity', 'gzip'].contains(coding)) ||
          lengths.length > 1 || (length != null &&
              (RegExp(r'^(0|[1-9][0-9]{0,6})$').stringMatch(length) != length ||
                  int.parse(length) > max))) {
        throw _invalid;
      }
      remaining = null;
      raw = await readBoundedUtf8Body(body.stream, maxBytes: max,
        ensureCurrent: () {
          selected();
          if (!_session.isCurrent(lease)) throw _signedOut;
        }, abort: cancel.cancel);
      if ((coding == null || coding == 'identity') && length != null &&
          int.parse(length) != utf8.encode(raw).length) {
        throw _invalid;
      }
      await live();
    } on DioException catch (error) {
      await live();
      throw switch (error.response?.statusCode) {
        401 => _signedOut,
        403 || 404 => _forbidden,
        _ => _unavailable,
      };
    } on FormatException {
      throw _invalid;
    } finally {
      final body = remaining;
      if (body != null) {
        await body.stream.listen((_) {}).cancel();
      }
    }
    final T result;
    try {
      final wire = _StaffCategoryWire(raw);
      result = parse(wire);
      wire._end();
    } on FormatException {
      throw _invalid;
    }
    await prove();
    await live();
    return result;
  }

  Future<List<AcademicYear>> managedTimetableYears(
    SchoolMembership school, {required CancelToken cancel,}
  ) => _managedTimetableRead(school, cancel,
    '/api/v1/schools/${school.id}/academic-years', (wire) {
      final ids = <String>{};
      return wire._comparisonArray(199, () {
        final row = wire._object(4, (key) => switch (key) {
          'id' || 'label' || 'startsOn' || 'endsOn' => wire._string(),
          _ => throw _invalid,
        });
        if (!ids.add(_comparisonId(row['id']))) throw _invalid;
        return AcademicYear._parse(_academicDiscoveryScope(school), school.id, row);
      });
    });

  Future<List<AcademicClass>> managedTimetableClasses(
    SchoolMembership school, AcademicYear year, {required CancelToken cancel,}
  ) => _managedTimetableRead(school, cancel,
    '/api/v1/schools/${school.id}/academic-years/${year.id}/classes', (wire) {
      final ids = <String>{};
      return wire._comparisonArray(399, () {
        final row = wire._object(4, (key) => switch (key) {
          'id' || 'yearId' || 'label' || 'section' => wire._string(),
          _ => throw _invalid,
        });
        if (!ids.add(_comparisonId(row['id']))) throw _invalid;
        return AcademicClass._parse(year, row);
      });
    }, year: year);

  Future<List<ManagedTimetableTerm>> managedTimetableTerms(
    SchoolMembership school, AcademicYear year, AcademicClass course,
    {required CancelToken cancel,}
  ) => _managedTimetableRead(school, cancel,
    '/api/v1/schools/${school.id}/academic-years/${year.id}/classes/${course.id}/timetable-terms',
    (wire) {
      final ids = <String>{};
      String? previous;
      return wire._comparisonArray(99, () {
        final row = wire._object(4, (key) => switch (key) {
          'id' || 'label' || 'startsOn' || 'endsOn' => wire._string(),
          _ => throw _invalid,
        });
        final id = _comparisonId(row['id']);
        final start = _date(row, 'startsOn'), end = _date(row, 'endsOn');
        final order = '${_schoolDatePath(start)}$id';
        final prior = previous;
        if (!ids.add(id) || end.isBefore(start) ||
            start.isBefore(year.startsOn) || end.isAfter(year.endsOn) ||
            (prior != null && order.compareTo(prior) <= 0)) {
          throw _invalid;
        }
        previous = order;
        return ManagedTimetableTerm._(year, course, id,
          _managedTimetableText(row['label'], 100), start, end);
      });
    }, year: year, course: course);

  Future<List<ManagedTimetablePeriod>> managedTimetablePeriods(
    SchoolMembership school, ManagedTimetableTerm term,
    {required CancelToken cancel,}
  ) => _managedTimetableRead(school, cancel,
    '/api/v1/schools/${school.id}/academic-years/${term._year.id}/classes/${term._course.id}/terms/${term._id}/timetable',
    (wire) {
      final ids = <String>{};
      final subjects = <({String id, String code, String label})>[];
      String? previous;
      final result = wire._comparisonArray(499, () {
        final row = wire._object(8, (key) => switch (key) {
          'id' || 'subjectId' || 'subjectCode' || 'subjectLabel' ||
            'startsAt' || 'endsAt' => wire._string(),
          'weekday' => wire._revision(),
          'room' => (value: wire._comparisonNullableString()),
          _ => throw _invalid,
        });
        final id = _comparisonId(row['id']);
        final subject = _comparisonId(row['subjectId']);
        final code = _managedTimetableText(row['subjectCode'], 24);
        final label = _managedTimetableText(row['subjectLabel'], 100);
        final weekday = row['weekday'] as int;
        final startsAt = _clock(row, 'startsAt'), endsAt = _clock(row, 'endsAt');
        final room = (row['room'] as ({String? value})).value;
        final order = '$weekday$startsAt$id';
        final prior = previous;
        if (!ids.add(id) || !_subjectCode.hasMatch(code) ||
            weekday < 1 || weekday > 7 || startsAt.compareTo(endsAt) >= 0 ||
            (weekday + 7 - term.startsOn.weekday) % 7 >
                term.endsOn.difference(term.startsOn).inDays ||
            (prior != null && order.compareTo(prior) <= 0)) {
          throw _invalid;
        }
        previous = order;
        subjects.add((id: subject, code: code, label: label));
        return (subjectCode: code, subjectLabel: label, weekday: weekday,
          startsAt: startsAt, endsAt: endsAt,
          room: room == null ? null : _managedTimetableText(room, 100));
      });
      if (!timetableSubjectIdentityIsCoherent(subjects)) throw _invalid;
      return result;
    }, year: term._year, course: term._course);
}

