part of 'school_directory.dart';

typedef _StudentHomeworkScope = (
  Object authority,
  String school,
  int account,
  int foreground,
);

class MyStudentAccess {
  const MyStudentAccess._(this._scope, this.displayName);
  final _StudentHomeworkScope _scope;
  final String displayName;
}

class StudentHomework {
  const StudentHomework._(this._scope, this.assignment, this._listedRevision);
  final _StudentHomeworkScope _scope;
  final FamilyHomework assignment;
  final int? _listedRevision;
  bool get wasSubmitted => _listedRevision != null;

  static StudentHomework _parse(
    _StudentHomeworkScope scope,
    Map<String, Object?> json,
  ) {
    if (!json.containsKey('submissionRevision')) throw _invalid;
    final revision = json['submissionRevision'];
    return StudentHomework._(
      scope,
      FamilyHomework._parse(json),
      revision == null ? null : _homeworkRevision(revision),
    );
  }
}

class StudentHomeworkCursor {
  const StudentHomeworkCursor._(this._scope, this._lastId);
  final _StudentHomeworkScope _scope;
  final String _lastId;
}

class StudentHomeworkPage {
  const StudentHomeworkPage._(this.tasks, this.next);

  final List<StudentHomework> tasks;
  final StudentHomeworkCursor? next;
}

const _maxHomeworkRevision = 9007199254740991;

int _homeworkRevision(Object? raw) {
  if (raw is! int || raw < 1 || raw > _maxHomeworkRevision) throw _invalid;
  return raw;
}

class StudentHomeworkAnswer {
  const StudentHomeworkAnswer._(
    this._scope,
    this._assignmentId,
    this.answer,
    this.revision,
    this.submittedAt,
  );

  final _StudentHomeworkScope _scope;
  final String _assignmentId;
  final String answer;
  final int revision;
  final DateTime submittedAt;
  bool get canReplace => revision < _maxHomeworkRevision;

  static StudentHomeworkAnswer _parse(
    StudentHomework task,
    Map<String, Object?> json,
  ) {
    final revision = _homeworkRevision(json['revision']);
    if (revision < (task._listedRevision ?? 1)) throw _invalid;
    return StudentHomeworkAnswer._(
      task._scope,
      task.assignment._homeworkId,
      _field(json, 'answer', 4000),
      revision,
      _directoryInstant(json, 'submittedAt'),
    );
  }
}

class HomeworkSubmitFailure implements Exception {
  const HomeworkSubmitFailure(this.kind);
  final HomeworkSubmitFailureKind kind;
}

bool isWrittenHomeworkAnswer(String answer) =>
    answer.length <= 4000 && answer.trim().isNotEmpty;

extension StudentHomeworkDirectory on SchoolDirectory {
  _StudentHomeworkScope _studentHomeworkScope(SchoolMembership school) => (
    _ownHomeworkAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<MyStudentAccess> myStudent(
    SchoolMembership school, {
    CancelToken? cancel,
  }) async =>
      await _readMyStudent(school, cancel: cancel) ?? (throw _forbidden);

  Future<MyStudentAccess?> _readMyStudent(
    SchoolMembership school, {
    CancelToken? cancel,
    bool allowUnlinked = false,
    bool requireCompleteResponse = false,
  }) {
    final scope = _studentHomeworkScope(school);
    return _read<MyStudentAccess?>(
      '/api/v1/schools/${school.id}/my-student',
      cancel: cancel,
      onNotFound: allowUnlinked ? () => null : null,
      requireCompleteResponse: requireCompleteResponse,
      parse: (json) {
        if (json is! Map<String, Object?>) throw _invalid;
        return MyStudentAccess._(scope, _field(json, 'displayName', 160));
      },
    );
  }

  Future<StudentHomeworkPage> myStudentHomework(
    SchoolMembership school,
    MyStudentAccess student, {
    StudentHomeworkCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _studentHomeworkScope(school);
    if (student._scope != scope || (after != null && after._scope != scope)) {
      throw _forbidden;
    }
    final rows = await _get(
      '/api/v1/schools/${school.id}/my-student-homework',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._lastId},
      cancel: cancel,
      parse: (json) => StudentHomework._parse(scope, json),
    );
    if (rows.length > SchoolDirectory.pageSize) throw _invalid;
    var previous = after?._lastId;
    for (final row in rows) {
      final id = row.assignment._homeworkId;
      if (previous != null && id.compareTo(previous) <= 0) throw _invalid;
      previous = id;
    }
    return StudentHomeworkPage._(
      rows,
      rows.length == SchoolDirectory.pageSize
          ? StudentHomeworkCursor._(scope, rows.last.assignment._homeworkId)
          : null,
    );
  }

  String _ownHomeworkPath(
    SchoolMembership school,
    MyStudentAccess student,
    StudentHomework task,
  ) {
    final scope = _studentHomeworkScope(school);
    if (student._scope != scope || task._scope != scope) throw _forbidden;
    return '/api/v1/schools/${school.id}/my-student-homework/'
        '${task.assignment._homeworkId}';
  }

  /// Check an already-selected own assignment without reading its answer.
  /// The list key is its immutable UUID, in ascending PostgreSQL byte order.
  Future<bool> recheckOwnHomeworkRecordedStatus(
    SchoolMembership school,
    MyStudentAccess student,
    StudentHomework task, {
    required CancelToken cancel,
  }) async {
    _ownHomeworkPath(school, student, task);
    final scope = _studentHomeworkScope(school);
    Future<void> proveOwnAccount() async {
      final verified = await myStudent(school, cancel: cancel);
      if (verified._scope != scope || scope != _studentHomeworkScope(school)) {
        throw _forbidden;
      }
    }

    await proveOwnAccount();
    final expected = task.assignment._homeworkId;
    final rows = await _get(
      '/api/v1/schools/${school.id}/my-student-homework',
      query: {'limit': 1, 'after': ?_ownHomeworkPredecessor(expected)},
      cancel: cancel,
      requireCompleteResponse: true,
      parse: (json) => StudentHomework._parse(scope, json),
    );
    if (rows.length > 1) throw _invalid;
    final current = rows.firstOrNull;
    if (current == null || current.assignment._homeworkId != expected) {
      // A missing/successor row is not evidence about this assignment.
      throw _forbidden;
    }
    await proveOwnAccount();
    if (cancel.isCancelled) throw _unavailable;
    return current.wasSubmitted;
  }

  Future<StudentHomeworkAnswer> myHomeworkAnswer(
    SchoolMembership school,
    MyStudentAccess student,
    StudentHomework task, {
    CancelToken? cancel,
  }) async => _read(
    '${_ownHomeworkPath(school, student, task)}/submission',
    cancel: cancel,
    requireCompleteResponse: true,
    parse: (json) {
      if (json is! Map<String, Object?>) throw _invalid;
      return StudentHomeworkAnswer._parse(task, json);
    },
  );

  /// One attempt only; even a 401 or network timeout must not replay a write.
  Future<StudentHomeworkAnswer> submitWrittenHomework(
    SchoolMembership school,
    MyStudentAccess student,
    StudentHomework task,
    String answer, {
    StudentHomeworkAnswer? replacing,
    required CancelToken cancel,
  }) async {
    const signIn = HomeworkSubmitFailure(
      HomeworkSubmitFailureKind.signInRequired,
    );
    const denied = HomeworkSubmitFailure(HomeworkSubmitFailureKind.denied);
    const unconfirmed = HomeworkSubmitFailure(
      HomeworkSubmitFailureKind.unconfirmed,
    );
    if (!isWrittenHomeworkAnswer(answer)) {
      throw const HomeworkSubmitFailure(HomeworkSubmitFailureKind.invalidInput);
    }
    final String path;
    try {
      path = '${_ownHomeworkPath(school, student, task)}/submission';
    } on DirectoryFailure {
      throw denied;
    }
    if ((replacing == null && task._listedRevision != null) ||
        (replacing != null &&
            (replacing._scope != task._scope ||
                replacing._assignmentId != task.assignment._homeworkId ||
                !replacing.canReplace))) {
      throw denied;
    }
    final expected = replacing?.revision ?? 0;
    if (cancel.isCancelled) throw signIn;
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw signIn;
    } catch (_) {
      throw unconfirmed;
    }
    bool current() => _session.isCurrent(lease) && !cancel.isCancelled;
    if (!current()) throw signIn;

    final normalized = answer.trim();
    try {
      final response = await _dio.put<Object?>(
        path,
        data: {'answer': normalized, 'expectedRevision': expected},
        cancelToken: cancel,
        options: Options(
          followRedirects: false,
          validateStatus: (status) => status == 200,
          contentType: Headers.jsonContentType,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      if (!current()) throw signIn;
      if (response.headers.map.keys.any(
        (header) => header.toLowerCase() == 'content-range',
      )) {
        throw unconfirmed;
      }
      final body = response.data;
      if (body is! Map<String, Object?>) throw unconfirmed;
      final saved = StudentHomeworkAnswer._parse(task, body);
      if (saved.revision != expected + 1 || saved.answer != normalized) {
        throw unconfirmed;
      }
      return saved;
    } on DioException catch (error) {
      // Dio's error holds request data. Only expose a sanitized error kind.
      if (!current()) throw signIn;
      throw HomeworkSubmitFailure(switch (error.response?.statusCode) {
        400 => HomeworkSubmitFailureKind.invalidInput,
        401 => HomeworkSubmitFailureKind.signInRequired,
        403 || 404 => HomeworkSubmitFailureKind.denied,
        409 => HomeworkSubmitFailureKind.conflict,
        422 => HomeworkSubmitFailureKind.deadline,
        _ => HomeworkSubmitFailureKind.unconfirmed,
      });
    } on HomeworkSubmitFailure {
      rethrow;
    } catch (_) {
      if (!current()) throw signIn;
      throw unconfirmed;
    }
  }
}

String? _ownHomeworkPredecessor(String id) {
  final value = BigInt.parse(id.replaceAll('-', ''), radix: 16);
  if (value == BigInt.zero) return null;
  final hex = (value - BigInt.one).toRadixString(16).padLeft(32, '0');
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
