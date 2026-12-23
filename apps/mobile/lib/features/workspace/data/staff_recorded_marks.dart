part of 'school_directory.dart';

const _recordedMarkPageSize = 15;
final _nilMark = Object();
typedef _RecordedMarkScope = (Object, SchoolMembership, int, int);

final class StaffMarkExam {
  const StaffMarkExam._(
    this._scope,
    this._id,
    this._after,
    this.title,
    this.classLabel,
    this.section,
    this.subject,
    this.day,
    this.state,
    this._maximum,
  );
  final _RecordedMarkScope _scope;
  final String _id;
  final String? _after;
  final String title, classLabel, section, subject;
  final DateTime day;
  final StaffExamScheduleState state;
  final int? _maximum;
  bool get hasPolicy => _maximum != null;
}

final class StaffMarkStudent {
  const StaffMarkStudent._(this._exam, this._id, this._after, this.name, this._mode);
  final String _mode;
  final StaffMarkExam _exam;
  final String _id;
  final String? _after;
  final String name;
}

final class StaffRecordedMarkCursor {
  const StaffRecordedMarkCursor._(this._scope, this._exam, this._last, [this._mode]);
  final String? _mode;
  final _RecordedMarkScope _scope;
  final String? _exam;
  final String _last;
}

final class StaffRecordedMarkPage<T> {
  const StaffRecordedMarkPage._(this.rows, this.next, [this.recordedOnly = false]);
  final bool recordedOnly;
  final List<T> rows;
  final StaffRecordedMarkCursor? next;
}

enum StaffRecordedMarkStatus {
  scored('Scored'),
  absent('Absent'),
  exempt('Exempt');

  const StaffRecordedMarkStatus(this.label);
  final String label;
}

final class StaffRecordedMark {
  const StaffRecordedMark._(
    this.exam,
    this.studentName,
    this.version,
    this.approved,
    this.releasedVersion,
    this.status,
    this.points,
    this.maximum,
  );
  final StaffMarkExam exam;
  final String studentName;
  final int version;
  final bool approved;
  final int? releasedVersion;
  final StaffRecordedMarkStatus status;
  final String? points;
  final String maximum;
}

extension StaffRecordedMarksDirectory on SchoolDirectory {
  _RecordedMarkScope _recordedMarkScope(SchoolMembership school) => (
    _staffRecordedMarkAuthority,
    school,
    _session.generation,
    _session.protectedReadEpoch,
  );

  void _requireRecordedMarkScope(
    SchoolMembership school,
    _RecordedMarkScope scope,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled) throw _unavailable;
    if (_session.protectedReadsSuspended ||
        _session.phase != SessionPhase.signedIn ||
        !school.canReadStaffRecordedMarks ||
        scope != _recordedMarkScope(school)) {
      throw _forbidden;
    }
  }

  Future<void> _proveRecordedMarkMembership(
    SchoolMembership school,
    _RecordedMarkScope scope,
    CancelToken cancel,
  ) async {
    _requireRecordedMarkScope(school, scope, cancel);
    final rows = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    );
    _requireRecordedMarkScope(school, scope, cancel);
    final exact = rows.where((row) => row.id == school.id);
    if (rows.map((row) => _comparisonId(row.id)).toSet().length != rows.length ||
        exact.length != 1 || !exact.single.canReadStaffRecordedMarks ||
        exact.single.slug.value != school.slug.value ||
        exact.single.displayName != school.displayName) {
      throw _forbidden;
    }
  }

  Future<T> _loadRecordedMark<T>(
    SchoolMembership school,
    _RecordedMarkScope scope,
    String suffix,
    CancelToken cancel,
    T Function(_StaffCategoryWire) parse, {
    Map<String, Object>? query,
    int max = 48 * 1024,
    bool exactDetail = false,
  }) async {
    _requireRecordedMarkScope(school, scope, cancel);
    final answer = await _withStaffFollowupTransport(
      cancel,
      (request) => _read<T>(
        '/api/v1/schools/${school.id}/$suffix',
        query: query,
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        requirePrivateNoStore: true,
        onNotFound: exactDetail ? () => throw _unavailable : null,
        requireExactUtf8JsonMediaType: true,
        rawJsonByteLimit: max,
        parse: (raw) {
          if (raw is! String) throw _invalid;
          final reader = _StaffCategoryWire(raw);
          final result = parse(reader);
          reader._end();
          return result;
        },
      ),
    );
    _requireRecordedMarkScope(school, scope, cancel);
    return answer;
  }

  Future<StaffRecordedMarkPage<StaffMarkExam>> _recordedMarkSessions(
    SchoolMembership school,
    _RecordedMarkScope scope,
    String? after,
    CancelToken cancel,
  ) => _loadRecordedMark(
    school,
    scope,
    'exam-mark-sessions',
    cancel,
    (wire) => _readRecordedMarkPage(
      wire,
      scope,
      null,
      after,
      (reader) => _readRecordedMarkExam(reader, scope, after),
      (row) => row._id,
    ),
    query: {'limit': _recordedMarkPageSize + 1, 'after': ?after},
  );

  Future<StaffRecordedMarkPage<StaffMarkExam>> staffMarkExams(
    SchoolMembership school, {
    StaffRecordedMarkCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _recordedMarkScope(school);
    if (after != null && (after._scope != scope || after._exam != null)) {
      throw _forbidden;
    }
    await _proveRecordedMarkMembership(school, scope, cancel);
    final page = await _recordedMarkSessions(
      school,
      scope,
      after?._last,
      cancel,
    );
    await _proveRecordedMarkMembership(school, scope, cancel);
    return page;
  }

  Future<AccessLease> _recordedMarkLease(
    SchoolMembership school,
    _RecordedMarkScope scope,
    CancelToken cancel, [
    AccessLease? pinned,
  ]) async {
    _requireRecordedMarkScope(school, scope, cancel);
    final AccessLease current;
    try {
      current = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    _requireRecordedMarkScope(school, scope, cancel);
    if (!_session.isCurrent(current) ||
        (pinned != null && (!_session.isCurrent(pinned) || current.token != pinned.token))) {
      throw _signedOut;
    }
    return pinned ?? current;
  }

  Future<StaffMarkExam> _reproveMarkExam(
    SchoolMembership school,
    StaffMarkExam selected,
    AccessLease lease,
    CancelToken cancel,
  ) => _withStaffFollowupTransport(cancel, (request) async {
    final scope = selected._scope;
    if (!selected.hasPolicy) throw _forbidden;
    final id = _comparisonId(selected._id);
    void current() {
      _requireRecordedMarkScope(school, scope, cancel);
      if (request.isCancelled || !_session.isCurrent(lease)) throw _signedOut;
    }
    Future<void> live() async {
      current();
      await _recordedMarkLease(school, scope, cancel, lease);
      current();
    }
    ResponseBody? remaining;
    final String raw;
    try {
      await live();
      final response = await _dio.get<ResponseBody>(
        '/api/v1/schools/${school.id}/exam-mark-sessions/$id',
        cancelToken: request,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          receiveDataWhenStatusError: false,
          validateStatus: (status) => status == 200,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      remaining = response.data;
      await live();
      final body = remaining;
      final envelope = _managedPlacementEnvelope(response.headers);
      if (body == null || response.statusCode != 200) throw _invalid;
      remaining = null;
      raw = await readBoundedUtf8Body(body.stream, maxBytes: 4096,
        ensureCurrent: current, abort: request.cancel);
      if (envelope.identity && envelope.length != null &&
          utf8.encode(raw).length != envelope.length) {
        throw _invalid;
      }
      await live();
    } on DioException catch (error) {
      await live();
      throw switch (error.response?.statusCode) {
        401 => _signedOut, 403 || 404 => _forbidden, _ => _unavailable,
      };
    } on FormatException {
      throw _invalid;
    } finally {
      final body = remaining;
      if (body != null) {
        await body.stream.listen((_) {}).cancel();
      }
    }
    final StaffMarkExam row;
    try {
      final wire = _StaffCategoryWire(raw);
      row = _readRecordedMarkExam(wire, scope, selected._after);
      wire._end();
    } on FormatException {
      throw _invalid;
    }
    // The exact metadata read cannot itself authorize a roster or marks.
    // A changed selection requires a fresh explicit list selection.
    if (row._id != id || row._maximum != selected._maximum ||
        row.title != selected.title || row.classLabel != selected.classLabel ||
        row.section != selected.section || row.subject != selected.subject ||
        row.day != selected.day || row.state != selected.state) {
      throw _forbidden;
    }
    await live();
    return row;
  });

  // An unavailable mode is never interpreted as a legacy roster.
  Future<String> _markRosterMode(
    SchoolMembership school,
    StaffMarkExam exam,
    CancelToken cancel,
  ) => _loadRecordedMark(
    school,
    exam._scope,
    'exam-sessions/${exam._id}/mark-roster-mode',
    cancel,
    (wire) {
      final row = wire._object(5, (key) => switch (key) {
        'schoolId' || 'examId' || 'mode' => wire._string(),
        'firstAvailable' || 'recordedAvailable' => wire._boolean(),
        _ => throw _invalid,
      });
      if (_id(row, 'schoolId') != school.id || _id(row, 'examId') != exam._id) {
        throw _invalid;
      }
      return switch (row['mode']) {
        'LEGACY' when row['firstAvailable'] == false &&
            row['recordedAvailable'] == false => 'LEGACY',
        'SPLIT' when row['recordedAvailable'] == true => 'SPLIT',
        _ => throw _invalid,
      };
    },
    max: 1024,
    exactDetail: true,
  );

  Future<StaffRecordedMarkPage<StaffMarkStudent>> _recordedMarkRoster(
    SchoolMembership school,
    StaffMarkExam exam,
    String? after,
    CancelToken cancel, {
    String? expectedMode,
  }) async {
    final mode = await _markRosterMode(school, exam, cancel);
    if (expectedMode != null && mode != expectedMode) {
      throw _forbidden;
    }
    final route = mode == 'LEGACY' ? 'mark-roster' : 'recorded-mark-roster';
    final page = await _loadRecordedMark(
      school,
      exam._scope,
      'exam-sessions/${exam._id}/$route',
      cancel,
      (wire) => _readRecordedMarkPage(wire, exam._scope, exam._id, after, (reader) {
        final row = reader._object(2, (key) => switch (key) {
          'studentId' || 'studentName' => reader._string(),
          _ => throw _invalid,
        });
        return StaffMarkStudent._(
          exam,
          _id(row, 'studentId'),
          after,
          _field(row, 'studentName', 160),
          mode,
        );
      }, (row) => row._id, mode: mode),
      query: {'limit': _recordedMarkPageSize + 1, 'after': ?after},
    );
    if (await _markRosterMode(school, exam, cancel) != mode) {
      throw _forbidden;
    }
    return page;
  }

  Future<StaffRecordedMarkPage<StaffMarkStudent>> staffMarkRoster(
    SchoolMembership school,
    StaffMarkExam exam, {
    StaffRecordedMarkCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = exam._scope;
    if (!exam.hasPolicy ||
        (after != null && (after._scope != scope || after._exam != exam._id))) {
      throw _forbidden;
    }
    final lease = await _recordedMarkLease(school, scope, cancel);
    await _proveRecordedMarkMembership(school, scope, cancel);
    final currentExam = await _reproveMarkExam(school, exam, lease, cancel);
    final page = await _recordedMarkRoster(
      school,
      currentExam,
      after?._last,
      cancel,
      expectedMode: after?._mode,
    );
    await _reproveMarkExam(school, exam, lease, cancel);
    await _proveRecordedMarkMembership(school, scope, cancel);
    await _recordedMarkLease(school, scope, cancel, lease);
    return page;
  }

  Future<StaffMarkStudent> _reproveMarkStudent(
    SchoolMembership school,
    StaffMarkExam exam,
    StaffMarkStudent selected,
    CancelToken cancel,
  ) async {
    final page = await _recordedMarkRoster(
      school,
      exam,
      selected._after,
      cancel,
      expectedMode: selected._mode,
    );
    for (final row in page.rows) {
      if (row._id == selected._id) return row;
    }
    throw _forbidden;
  }

  Future<StaffRecordedMark> staffRecordedMark(
    SchoolMembership school,
    StaffMarkStudent selected, {
    required CancelToken cancel,
  }) async {
    final exam = selected._exam;
    final scope = exam._scope;
    final lease = await _recordedMarkLease(school, scope, cancel);
    await _proveRecordedMarkMembership(school, scope, cancel);
    await _reproveMarkStudent(
      school,
      await _reproveMarkExam(school, exam, lease, cancel),
      selected,
      cancel,
    );
    await _recordedMarkLease(school, scope, cancel, lease);
    final saved = await _loadRecordedMark(
      school,
      scope,
      'exam-sessions/${exam._id}/students/${selected._id}/mark',
      cancel,
      (wire) => _readExactRecordedMark(wire, exam._maximum!),
      max: 4096,
      exactDetail: true,
    );
    final currentExam = await _reproveMarkExam(school, exam, lease, cancel);
    final student = await _reproveMarkStudent(
      school,
      currentExam,
      selected,
      cancel,
    );
    await _proveRecordedMarkMembership(school, scope, cancel);
    await _recordedMarkLease(school, scope, cancel, lease);
    return StaffRecordedMark._(
      currentExam,
      student.name,
      saved.version,
      saved.approved,
      saved.released,
      saved.status,
      saved.points == null ? null : _displayMarkPoints(saved.points!),
      _displayMarkPoints(currentExam._maximum!),
    );
  }
}

StaffRecordedMarkPage<T> _readRecordedMarkPage<T>(
  _StaffCategoryWire wire,
  _RecordedMarkScope scope,
  String? exam,
  String? after,
  T Function(_StaffCategoryWire) row,
  String Function(T) key, {
  String? mode,
}) {
  wire._require(0x5b);
  final rows = <T>[];
  var last = after;
  if (!wire._take(0x5d)) {
    do {
      if (rows.length > _recordedMarkPageSize) throw _invalid;
      final item = row(wire);
      final id = key(item);
      if (last != null && id.compareTo(last) <= 0) throw _invalid;
      last = id;
      rows.add(item);
    } while (wire._take(0x2c));
    wire._require(0x5d);
  }
  final visible = rows.take(_recordedMarkPageSize).toList(growable: false);
  return StaffRecordedMarkPage._(
    List.unmodifiable(visible),
    rows.length > _recordedMarkPageSize
        ? StaffRecordedMarkCursor._(scope, exam, key(visible.last), mode)
        : null,
    mode == 'SPLIT',
  );
}

Object _nullableMarkField(_StaffCategoryWire wire, Object Function() read) {
  wire._space();
  if (!wire._wire.startsWith('null', wire._at)) return read();
  wire._at += 4;
  return _nilMark;
}

final _recordedPointsPattern = RegExp(
  r'(?:0|[1-9][0-9]{0,5})(?:\.[0-9]{1,2})?',
);
int _readMarkPoints(_StaffCategoryWire wire) {
  wire._space();
  final text = _recordedPointsPattern
      .matchAsPrefix(wire._wire, wire._at)
      ?.group(0);
  if (text == null) throw _invalid;
  wire._at += text.length;
  final pieces = text.split('.');
  return int.parse(pieces.first) * 100 +
      (pieces.length == 1 ? 0 : int.parse(pieces.last.padRight(2, '0')));
}

String _displayMarkPoints(int value) {
  final whole = value ~/ 100;
  final rest = value % 100;
  if (rest == 0) return '$whole';
  return '$whole.${rest % 10 == 0 ? rest ~/ 10 : rest.toString().padLeft(2, '0')}';
}

StaffMarkExam _readRecordedMarkExam(
  _StaffCategoryWire wire,
  _RecordedMarkScope scope,
  String? after,
) {
  final row = wire._object(
    8,
    (key) => switch (key) {
      'id' ||
      'title' ||
      'examOn' ||
      'classLabel' ||
      'section' ||
      'subjectLabel' ||
      'state' => wire._string(),
      'maximumPoints' => _nullableMarkField(wire, () => _readMarkPoints(wire)),
      _ => throw _invalid,
    },
  );
  final maximum = row['maximumPoints'];
  if (maximum == 0) throw _invalid;
  return StaffMarkExam._(
    scope,
    _id(row),
    after,
    _field(row, 'title', 140),
    _field(row, 'classLabel', 100),
    _field(row, 'section', 80),
    _field(row, 'subjectLabel', 100),
    _date(row, 'examOn'),
    switch (row['state']) {
      'DRAFT' => StaffExamScheduleState.draft,
      'PUBLISHED' => StaffExamScheduleState.published,
      'CANCELLED' => StaffExamScheduleState.cancelled,
      _ => throw _invalid,
    },
    maximum is int ? maximum : null,
  );
}

({
  int version,
  bool approved,
  int? released,
  StaffRecordedMarkStatus status,
  int? points,
})
_readExactRecordedMark(_StaffCategoryWire wire, int maximum) {
  final row = wire._object(
    8,
    (key) => switch (key) {
      'revision' || 'version' => wire._revision(),
      'approvedVersion' ||
      'releasedVersion' => _nullableMarkField(wire, wire._revision),
      'points' => _nullableMarkField(wire, () => _readMarkPoints(wire)),
      'maximumPoints' => _readMarkPoints(wire),
      'gradeLabel' => _nullableMarkField(wire, wire._string),
      'status' => wire._string(),
      _ => throw _invalid,
    },
  );
  final revision = row['revision']! as int;
  final version = row['version']! as int;
  final approved = row['approvedVersion'];
  final released = row['releasedVersion'];
  final points = row['points'] is int ? row['points']! as int : null;
  final status = switch (row['status']) {
    'SCORED' => StaffRecordedMarkStatus.scored,
    'ABSENT' => StaffRecordedMarkStatus.absent,
    'EXEMPT' => StaffRecordedMarkStatus.exempt,
    _ => throw _invalid,
  };
  final grade = row['gradeLabel'];
  if (version < 1 ||
      revision < version ||
      row['maximumPoints'] != maximum ||
      (approved is int && approved != version) ||
      (released is int &&
          (released < 1 ||
              released > version ||
              (released == version && approved != version))) ||
      ((status == StaffRecordedMarkStatus.scored) != (points != null)) ||
      (points != null && points > maximum) ||
      (grade is String &&
          (points == null || grade.trim().isEmpty || grade.length > 24))) {
    throw _invalid;
  }
  return (
    version: version,
    approved: approved == version,
    released: released is int ? released : null,
    status: status,
    points: points,
  );
}
