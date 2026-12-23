part of 'school_directory.dart';

final class ManagedPlacementSubject {
  const ManagedPlacementSubject._(this._term, this._id, this.code, this.label);
  final ManagedTimetableTerm _term;
  final String _id, code, label;
}

final class ManagedPlacementProposal {
  const ManagedPlacementProposal._(
    this.subject, this.weekday, this.startsAt, this.endsAt, this.room,
  );
  final ManagedPlacementSubject subject;
  final int weekday;
  final String startsAt, endsAt;
  final String? room;

  static ManagedPlacementProposal? review(ManagedTimetableTerm term,
      ManagedPlacementSubject subject, int weekday, String startsAt,
      String endsAt, String roomText) {
    if (!identical(subject._term, term) || weekday < 1 || weekday > 7 ||
        (weekday + 7 - term.startsOn.weekday) % 7 >
          term.endsOn.difference(term.startsOn).inDays ||
        _schoolClock.stringMatch(startsAt) != startsAt ||
        _schoolClock.stringMatch(endsAt) != endsAt ||
        startsAt.compareTo(endsAt) >= 0 || roomText.length > 100 ||
        _managedTimetableUnsafe.hasMatch(roomText) ||
        roomText.trim() != roomText) {
      return null;
    }
    return ManagedPlacementProposal._(subject, weekday, startsAt, endsAt,
      roomText.isEmpty ? null : roomText);
  }
}

enum ManagedPlacementObservation { clash, noRecordedClash }

extension ManagedPlacementPreviewDirectory on SchoolDirectory {
  Future<List<ManagedPlacementSubject>> managedPlacementSubjects(
    SchoolMembership school, ManagedTimetableTerm term,
    {required CancelToken cancel,}
  ) => _managedTimetableRead(school, cancel,
    '/api/v1/schools/${school.id}/academic-years/${term._year.id}/subjects',
    (wire) {
      final ids = <String>{}, codes = <String>{};
      return wire._comparisonArray(399, () {
        final row = wire._object(3, (key) => switch (key) {
          'id' || 'code' || 'label' => wire._string(), _ => throw _invalid,
        });
        final id = _comparisonId(row['id']);
        final code = _managedTimetableText(row['code'], 24);
        if (!ids.add(id) || !codes.add(code) || !_subjectCode.hasMatch(code)) {
          throw _invalid;
        }
        return ManagedPlacementSubject._(term, id, code,
          _managedTimetableText(row['label'],100));
      });
    }, year: term._year, course: term._course);

  Future<ManagedPlacementObservation> checkManagedPlacement(
      SchoolMembership school, ManagedTimetableTerm term,
      ManagedPlacementProposal proposal, {required CancelToken cancel}) async {
    final scope = _academicDiscoveryScope(school);
    if (ManagedPlacementProposal.review(term, proposal.subject, proposal.weekday,
          proposal.startsAt, proposal.endsAt, proposal.room ?? '') == null ||
        !school.canReadManagedTimetable ||
        term._year._discoveryScope != scope ||
        !_matchesClass(school, term._year, term._course) ||
        !identical(term._course._selectedYear, term._year)) {
      throw _forbidden;
    }
    _comparisonId(school.id);
    _comparisonId(term._year.id);
    _comparisonId(term._course.id);
    _comparisonId(term._id);
    _comparisonId(proposal.subject._id);
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    void current() {
      if (cancel.isCancelled || !_session.isCurrent(lease)) {
        throw _signedOut;
      }
      if (!school.canReadManagedTimetable || scope != _academicDiscoveryScope(school)) {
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
      final terms = await managedTimetableTerms(school, term._year, term._course,
        cancel: cancel);
      await live();
      final fresh = terms.where((item) => item._id == term._id);
      if (fresh.length != 1 || fresh.single.label != term.label ||
          fresh.single.startsOn != term.startsOn || fresh.single.endsOn != term.endsOn) {
        throw _forbidden;
      }
      final subjects = await managedPlacementSubjects(school, term, cancel: cancel);
      await live();
      final selected = subjects.where((item) => item._id == proposal.subject._id);
      if (selected.length != 1 || selected.single.code != proposal.subject.code ||
          selected.single.label != proposal.subject.label) {
        throw _forbidden;
      }
    }
    await prove();
    final path = '/api/v1/schools/${school.id}/academic-years/${term._year.id}'
        '/classes/${term._course.id}/terms/${term._id}/timetable/placement-preview';
    ResponseBody? remaining;
    final String raw;
    try {
      await live();
      final reply = await _dio.post<ResponseBody>(path,
        data: {'subjectId': proposal.subject._id, 'weekday': proposal.weekday,
          'startsAt': proposal.startsAt, 'endsAt': proposal.endsAt,
          'room': proposal.room, 'teacherSubject':null},
        cancelToken: cancel, options: Options(responseType: ResponseType.stream,
          contentType: Headers.jsonContentType, followRedirects: false,
          receiveDataWhenStatusError: false, validateStatus: (status) => status == 200,
          headers: {'Authorization':'Bearer ${lease.token}', 'Accept':'application/json',
            'Cache-Control':'no-store'}));
      remaining = reply.data;
      await live();
      final body = remaining;
      final envelope = _managedPlacementEnvelope(reply.headers);
      if (body == null) throw _invalid;
      remaining = null;
      raw = await readBoundedUtf8Body(body.stream, maxBytes: 4096,
        ensureCurrent: current, abort: cancel.cancel);
      if (envelope.identity && envelope.length != null &&
          utf8.encode(raw).length != envelope.length) {
        throw _invalid;
      }
      await live();
    } on DioException catch (error) {
      await live();
      throw switch (error.response?.statusCode) {
        401 => _signedOut, 403 || 404 => _forbidden, 400 => _invalidDate,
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
    final ManagedPlacementObservation result;
    try {
      final wire = _StaffCategoryWire(raw);
      final row = wire._object(5, (key) => switch (key) {
        'schoolId' || 'yearId' || 'classId' || 'termId' || 'observation' => wire._string(),
        _ => throw _invalid,
      });
      wire._end();
      if (row['schoolId'] != school.id || row['yearId'] != term._year.id ||
          row['classId'] != term._course.id || row['termId'] != term._id) {
        throw _invalid;
      }
      result = switch (row['observation']) {
        'CLASH' => ManagedPlacementObservation.clash,
        'NO_RECORDED_CLASH' => ManagedPlacementObservation.noRecordedClash,
        _ => throw _invalid,
      };
    } on FormatException {
      throw _invalid;
    }
    await prove();
    await live();
    return result;
  }
}

({bool identity, int? length}) _managedPlacementEnvelope(Headers headers) {
  List<String> values(String name) => headers.map.entries
      .where((entry) => entry.key.toLowerCase() == name)
      .expand((entry) => entry.value).toList();
  final cache = values('cache-control').expand((v) => v.split(','))
      .map((v) => v.trim().toLowerCase()).toList();
  final age = values('age'), encodings = values('content-encoding'),
      lengths = values('content-length');
  final coding = encodings.length == 1 ? encodings.single.trim().toLowerCase() : null;
  final length = lengths.length == 1 ? lengths.single.trim() : null;
  if (!_staffFollowupPrivateReceipt(headers) || cache.toSet().length != cache.length ||
      age.length > 1 || (age.isNotEmpty && age.single.trim() != '0') ||
      encodings.length > 1 || (coding != null && !['identity','gzip'].contains(coding)) ||
      lengths.length > 1 || (length != null &&
        (RegExp(r'^(0|[1-9][0-9]{0,3})$').stringMatch(length) != length ||
            int.parse(length) > 4096))) {
    throw _invalid;
  }
  return (identity: coding == null || coding == 'identity',
    length: length == null ? null : int.parse(length));
}
