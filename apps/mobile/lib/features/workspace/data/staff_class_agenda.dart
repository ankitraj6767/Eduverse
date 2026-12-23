part of 'school_directory.dart';

typedef _AcademicDiscoveryScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);

class StaffClassAgendaAccess {
  const StaffClassAgendaAccess._(this._scope, this._year, this._course);
  final _AcademicDiscoveryScope _scope;
  final AcademicYear _year;
  final AcademicClass _course;
  String get yearLabel => _year.label;
  String get classLabel => _course.label;
  String get section => _course.section;
  DateTime get startsOn => _year.startsOn;
  DateTime get endsOn => _year.endsOn;
}

class StaffClassAgendaRange {
  const StaffClassAgendaRange._(this._access, this.from, this.to);
  final StaffClassAgendaAccess _access;
  final DateTime from;
  final DateTime to;

  static StaffClassAgendaRange? review(
    StaffClassAgendaAccess access,
    String fromText,
    String toText,
  ) {
    try {
      final from = _date({'day': fromText.trim()}, 'day');
      final to = _date({'day': toText.trim()}, 'day');
      return from.isBefore(access.startsOn) ||
              to.isAfter(access.endsOn) ||
              to.isBefore(from) ||
              to.difference(from).inDays >= 31
          ? null
          : StaffClassAgendaRange._(access, from, to);
    } on DirectoryFailure {
      return null;
    }
  }

  /// One deliberately selected civil school date in this exact academic year.
  static StaffClassAgendaRange? reviewDay(
    StaffClassAgendaAccess access,
    String dayText,
  ) => review(access, dayText, dayText);

  /// Up to seven civil school dates, ending no later than this academic year.
  static StaffClassAgendaRange? reviewWeek(
    StaffClassAgendaAccess access,
    String fromText,
  ) {
    final firstDay = reviewDay(access, fromText);
    if (firstDay == null) return null;
    final from = firstDay.from;
    // Existing civil date parsing encodes midnight UTC but no event is an instant.
    final to = DateTime.utc(from.year, from.month, from.day + 6);
    return StaffClassAgendaRange._(
      access,
      from,
      to.isAfter(access.endsOn) ? access.endsOn : to,
    );
  }
}

class StaffAgendaCalendarItem {
  const StaffAgendaCalendarItem._(
    this.title,
    this.closure,
    this.start,
    this.end,
  );
  final String title;
  final bool closure;
  final DateTime start;
  final DateTime end;
}

class StaffAgendaExamItem {
  const StaffAgendaExamItem._(this.title, this.day, this.startsAt, this.endsAt);
  final String title;
  final DateTime day;
  final String startsAt;
  final String endsAt;
}

class StaffAgendaSource<T> {
  const StaffAgendaSource._(this.items, this.truncated);
  final List<T> items;
  final bool truncated;
}

class StaffClassAgenda {
  const StaffClassAgenda._(this.timezone, this.calendar, this.exams);
  final String timezone;
  final StaffAgendaSource<StaffAgendaCalendarItem>? calendar;
  final StaffAgendaSource<StaffAgendaExamItem>? exams;
}

StaffAgendaSource<T>? _agendaSource<T>(
  Object? raw,
  (String, List<String>, T) Function(Map<String, Object?>) parse,
) {
  if (raw == null) return null;
  if (raw is! Map<String, Object?> || raw.length != 2) throw _invalid;
  final items = raw['items'];
  final truncated = raw['truncated'];
  if (items is! List ||
      items.length > 50 ||
      truncated is! bool ||
      (truncated && items.length != 50)) {
    throw _invalid;
  }
  final ids = <String>{};
  List<String>? previous;
  final result = <T>[];
  for (final row in items) {
    if (row is! Map<String, Object?>) throw _invalid;
    final (id, order, item) = parse(row);
    if (!ids.add(id) ||
        (previous != null && _compareAgendaOrder(previous, order) >= 0)) {
      throw _invalid;
    }
    previous = order;
    result.add(item);
  }
  return StaffAgendaSource._(List.unmodifiable(result), truncated);
}

int _compareAgendaOrder(List<String> a, List<String> b) {
  for (var i = 0; i < a.length; i++) {
    final comparison = a[i].compareTo(b[i]);
    if (comparison != 0) return comparison;
  }
  return 0;
}

StaffClassAgenda _parseStaffClassAgenda(
  StaffClassAgendaRange range,
  Object? data, {
  required bool readCalendar,
  required bool readExams,
}) {
  if (data is! Map<String, Object?> ||
      data.length != 5 ||
      !data.containsKey('calendar') ||
      !data.containsKey('exams') ||
      _date(data, 'from') != range.from ||
      _date(data, 'to') != range.to) {
    throw _invalid;
  }
  final timezone = _lessonPlanZone(data, 'timezone');
  final calendar = readCalendar
      ? _agendaSource<StaffAgendaCalendarItem>(data['calendar'], (row) {
          final kind = row['kind'];
          if (row.length != 5 || (kind != 'EVENT' && kind != 'CLOSURE')) {
            throw _invalid;
          }
          final id = _id(row);
          final start = _date(row, 'startsOn');
          final end = _date(row, 'endsOn');
          if (end.isBefore(start) ||
              start.isAfter(range.to) ||
              end.isBefore(range.from)) {
            throw _invalid;
          }
          return (
            id,
            [
              _schoolDatePath(start.isBefore(range.from) ? range.from : start),
              _schoolDatePath(start),
              _schoolDatePath(end),
              id,
            ],
            StaffAgendaCalendarItem._(
              _curriculumLabel(row['title'], 120),
              kind == 'CLOSURE',
              start,
              end,
            ),
          );
        })
      : null;
  final exams = readExams
      ? _agendaSource<StaffAgendaExamItem>(data['exams'], (row) {
          if (row.length != 5) throw _invalid;
          final id = _id(row);
          final day = _date(row, 'examOn');
          final start = _field(row, 'startsAt', 5);
          final end = _field(row, 'endsAt', 5);
          if (day.isBefore(range.from) ||
              day.isAfter(range.to) ||
              _transportClock.stringMatch(start) != start ||
              _transportClock.stringMatch(end) != end ||
              end.compareTo(start) <= 0) {
            throw _invalid;
          }
          return (
            id,
            [_schoolDatePath(day), start, id],
            StaffAgendaExamItem._(
              _curriculumLabel(row['title'], 140),
              day,
              start,
              end,
            ),
          );
        })
      : null;
  return StaffClassAgenda._(timezone, calendar, exams);
}

extension StaffClassAgendaDirectory on SchoolDirectory {
  _AcademicDiscoveryScope _academicDiscoveryScope(SchoolMembership school) => (
    _academicDiscoveryAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  StaffClassAgendaAccess staffClassAgendaAccess(
    SchoolMembership school,
    AcademicYear year,
    AcademicClass course,
  ) {
    final scope = _academicDiscoveryScope(school);
    if ((!school.canReadStaffClassAgenda && !school.canReadStaffHomeworkAgenda) ||
        !_matchesClass(school, year, course) ||
        year._discoveryScope != scope ||
        !identical(course._selectedYear, year)) {
      throw _forbidden;
    }
    return StaffClassAgendaAccess._(scope, year, course);
  }

  Future<StaffClassAgenda> staffClassAgenda(
    SchoolMembership school,
    StaffClassAgendaRange range, {
    CancelToken? cancel,
  }) async {
    final access = range._access;
    if (!school.canReadStaffClassAgenda) throw _forbidden;
    Future<SchoolMembership> current() async {
      if (access._scope != _academicDiscoveryScope(school)) throw _forbidden;
      final schools = await memberships(cancel: cancel);
      if (access._scope != _academicDiscoveryScope(school)) throw _forbidden;
      for (final membership in schools) {
        if (membership.id == school.id && membership.canReadAcademics) {
          return membership;
        }
      }
      throw _forbidden;
    }

    final before = await current();
    final calendar = school._hasStaffCalendar && before._hasStaffCalendar;
    final exams = school._hasStaffExams && before._hasStaffExams;
    if (!calendar && !exams) throw _forbidden;
    final result = await _read(
      '/api/v1/schools/${school.id}/academic-years/${access._year.id}'
      '/classes/${access._course.id}/agenda',
      query: {
        'from': _schoolDatePath(range.from),
        'to': _schoolDatePath(range.to),
      },
      cancel: cancel,
      badRequest: _invalidDate,
      retryUnauthorized: false,
      parse: (data) => _parseStaffClassAgenda(
        range,
        data,
        readCalendar: calendar,
        readExams: exams,
      ),
    );
    final after = await current();
    return StaffClassAgenda._(
      result.timezone,
      after._hasStaffCalendar ? result.calendar : null,
      after._hasStaffExams ? result.exams : null,
    );
  }
}

extension StaffHomeworkAgendaGrant on SchoolMembership {
  bool get canReadStaffHomeworkAgenda => canReadAcademics &&
      (permissions.contains('academics.assignments.read') ||
          permissions.contains('academics.assignments.manage'));
}

typedef StaffHomeworkAgendaItem = ({String title, DateTime dueOn});
typedef StaffHomeworkAgenda = ({
  String timezone, List<StaffHomeworkAgendaItem> items, bool truncated,
});

extension StaffHomeworkAgendaDirectory on SchoolDirectory {
  Future<StaffHomeworkAgenda> staffHomeworkAgenda(
      SchoolMembership school, StaffClassAgendaRange range,
      {required CancelToken cancel}) async {
    final access = range._access;
    void selected() {
      if (!school.canReadStaffHomeworkAgenda ||
          access._scope != _academicDiscoveryScope(school) ||
          !_matchesClass(school, access._year, access._course) ||
          !identical(access._course._selectedYear, access._year)) {
        throw _forbidden;
      }
      if (cancel.isCancelled || _session.protectedReadsSuspended ||
          _session.phase != SessionPhase.signedIn) {
        throw _signedOut;
      }
    }
    selected();
    _comparisonId(school.id);
    _comparisonId(access._year.id);
    _comparisonId(access._course.id);
    if (range.from.year < 1900 || range.to.year > 9999 ||
        range.from.isBefore(access.startsOn) || range.to.isAfter(access.endsOn) ||
        range.to.isBefore(range.from) || range.to.difference(range.from).inDays > 30) {
      throw _invalidDate;
    }
    final lease = await _session.access();
    Future<void> live() async {
      selected();
      if (!_session.isCurrent(lease) || (await _session.access()).token != lease.token) {
        throw _signedOut;
      }
      selected();
      if (!_session.isCurrent(lease)) throw _signedOut;
    }
    Future<void> prove() async {
      await live();
      final members = await _readMemberships(cancel: cancel,
        retryUnauthorized: false, requireCompleteResponse: true, exactPrivateJson: true);
      await live();
      final exact = members.where((row) => row.id == school.id);
      if (members.map((row) => row.id).toSet().length != members.length ||
          exact.length != 1 || !exact.single.canReadStaffHomeworkAgenda) {
        throw _forbidden;
      }
    }
    await prove();
    final from = _schoolDatePath(range.from), to = _schoolDatePath(range.to);
    final String raw;
    try {
      await live();
      final reply = await _dio.get<ResponseBody>(
        '/api/v1/schools/${school.id}/academic-years/${access._year.id}/classes/${access._course.id}/agenda/homework',
        queryParameters: {'from': from, 'to': to}, cancelToken: cancel,
        options: Options(responseType: ResponseType.stream, followRedirects: false,
          receiveDataWhenStatusError: false, validateStatus: (code) => code == 200,
          headers: {'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json', 'Cache-Control': 'no-store'}),
      );
      await live();
      final body = reply.data;
      final headers = reply.headers;
      List<String> values(String name) => headers.map.entries
          .where((entry) => entry.key.toLowerCase() == name)
          .expand((entry) => entry.value).toList();
      final directives = values('cache-control').expand((v) => v.split(','))
          .map((v) => v.trim().toLowerCase()).toList();
      final age = values('age'), encodings = values('content-encoding'),
          lengths = values('content-length');
      final encoding = encodings.length == 1 ? encodings.single.trim().toLowerCase() : null;
      final length = lengths.length == 1 ? lengths.single.trim() : null;
      if (body == null || !_staffFollowupPrivateReceipt(headers) ||
          directives.toSet().length != directives.length ||
          age.length > 1 || (age.isNotEmpty && age.single.trim() != '0') ||
          encodings.length > 1 || (encoding != null && !['identity', 'gzip'].contains(encoding)) ||
          lengths.length > 1 || (length != null &&
            (RegExp(r'^(0|[1-9][0-9]{0,5})$').stringMatch(length) != length ||
             int.parse(length) > 65536))) {
        if (body != null) await body.stream.listen((_) {}).cancel();
        throw _invalid;
      }
      raw = await readBoundedUtf8Body(body.stream, maxBytes: 65536,
        ensureCurrent: () {
          selected();
          if (!_session.isCurrent(lease)) throw _signedOut;
        }, abort: cancel.cancel);
      if ((encoding == null || encoding == 'identity') && length != null &&
          int.parse(length) != utf8.encode(raw).length) {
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
    }
        final wire = _StaffCategoryWire(raw);
        final row = wire._object(8, (key) => switch (key) {
          'schoolId' || 'yearId' || 'classId' || 'from' || 'to' || 'timezone' => wire._string(),
          'truncated' => wire._boolean(),
          'items' => wire._comparisonArray(50, wire._staffHomeworkAgendaItem),
          _ => throw _invalid,
        });
        wire._end();
        if (row['schoolId'] != school.id || row['yearId'] != access._year.id ||
            row['classId'] != access._course.id || row['from'] != from || row['to'] != to) {
          throw _invalid;
        }
        final items = row['items'] as List<({String id, StaffHomeworkAgendaItem item})>;
        final truncated = row['truncated'] as bool;
        if (truncated && items.length != 50) throw _invalid;
        final seen = <String>{};
        List<String>? previous;
        for (final entry in items) {
          final due = entry.item.dueOn;
          final order = [_schoolDatePath(due), entry.id];
          if (!seen.add(entry.id) || due.isBefore(range.from) || due.isAfter(range.to) ||
              (previous != null && _compareAgendaOrder(previous, order) >= 0)) {
            throw _invalid;
          }
          previous = order;
        }
        final result = (timezone: _lessonPlanZone(row, 'timezone'),
          items: List<StaffHomeworkAgendaItem>.unmodifiable(items.map((entry) => entry.item)),
          truncated: truncated);
    await live();
    await prove();
    return result;
  }
}

extension _StaffHomeworkAgendaWire on _StaffCategoryWire {
  ({String id, StaffHomeworkAgendaItem item}) _staffHomeworkAgendaItem() {
    final row = _object(3, (key) => switch (key) {
      'id' || 'title' || 'dueOn' => _string(),
      _ => throw _invalid,
    });
    return (id: _comparisonId(row['id']), item: (
      title: _curriculumLabel(row['title'], 140), dueOn: _date(row, 'dueOn'),
    ));
  }
}
