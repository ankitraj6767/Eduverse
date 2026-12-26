part of 'school_directory.dart';

class StudentHomeworkFeedback {
  const StudentHomeworkFeedback._({
    required this.score,
    required this.maxScore,
    required this.comment,
    required this.gradedAt,
  });

  final int score;
  final int maxScore;
  final String comment;
  final DateTime gradedAt;

  static StudentHomeworkFeedback _parse(
    Map<String, Object?> body,
    StudentHomeworkAnswer answer,
  ) {
    final revision = _homeworkRevision(body['submissionRevision']);
    _homeworkRevision(body['revision']);
    final score = body['score'];
    final max = body['maxScore'];
    final comment = body['comment'];
    if (body['published'] != true ||
        revision != answer.revision ||
        score is! int ||
        max is! int ||
        max < 1 ||
        max > 1000 ||
        score < 0 ||
        score > max ||
        comment is! String ||
        comment.length > 2000) {
      throw _invalid;
    }
    return StudentHomeworkFeedback._(
      score: score,
      maxScore: max,
      comment: comment,
      gradedAt: _directoryInstant(body, 'gradedAt'),
    );
  }
}

/// Private owner for one explicit answer/feedback/answer review. Its
/// transport and any displayed result are retired with the exact bearer.
final class StudentHomeworkFeedbackRead {
  StudentHomeworkFeedbackRead._(this._session, this._scope, this._student,
      this._task, this._shown, this._onRetired)
      : _generation = _session.generation, _epoch = _session.protectedReadEpoch;
  final WorkspaceSession _session;
  final _StudentHomeworkScope _scope;
  final MyStudentAccess _student;
  final StudentHomework _task;
  final StudentHomeworkAnswer _shown;
  final int _generation, _epoch;
  void Function()? _onRetired;
  final CancelToken _transport = CancelToken();
  AccessLease? _lease;
  void Function()? _cleanup;
  bool _retired = false, _started = false, _reading = false;
  int _step = 0;
  StudentHomeworkAnswer? _firstAnswer;

  bool get current {
    final lease = _lease;
    if (!_retired && (_transport.isCancelled ||
        _session.phase != SessionPhase.signedIn || _session.protectedReadsSuspended ||
        _session.generation != _generation || _session.protectedReadEpoch != _epoch ||
        (lease != null && !_session.isCurrentBearer(lease)))) {
      forget();
    }
    return !_retired;
  }

  void forget() {
    if (_retired) {
      return;
    }
    _retired = true;
    _step = -1;
    _lease = null;
    _firstAnswer = null;
    _cleanup?.call();
    _cleanup = null;
    final callback = _onRetired;
    _onRetired = null;
    callback?.call();
    if (!_transport.isCancelled) {
      _transport.cancel();
    }
  }
}

bool _studentFeedbackNoStore(Headers headers) {
  final directives = headers.map.entries
      .where((entry) => entry.key.toLowerCase() == 'cache-control')
      .expand((entry) => entry.value)
      .expand((value) => value.split(','))
      .map((value) => value.trim().toLowerCase())
      .toList();
  const allowed = {'no-store', 'private', 'no-cache', 'max-age=0', 'must-revalidate'};
  return directives.contains('no-store') && directives.every(allowed.contains) &&
      !headers.map.keys.any((key) => key.toLowerCase() == 'content-range');
}

extension StudentHomeworkFeedbackDirectory on SchoolDirectory {
  StudentHomeworkFeedbackRead prepareStudentHomeworkFeedbackRead(
    SchoolMembership school, MyStudentAccess student, StudentHomework task,
    StudentHomeworkAnswer answer, {required void Function() onRetired,}
  ) {
    _ownHomeworkPath(school, student, task);
    if (answer._scope != task._scope ||
        answer._assignmentId != task.assignment._homeworkId ||
        _session.phase != SessionPhase.signedIn || _session.protectedReadsSuspended) {
      throw _forbidden;
    }
    return StudentHomeworkFeedbackRead._(_session, task._scope, student, task, answer, onRetired);
  }

  void _requireStudentFeedbackOwner(SchoolMembership school, StudentHomeworkFeedbackRead owner) {
    if (!identical(owner._session, _session) || !owner.current ||
        owner._scope != _studentHomeworkScope(school)) {
      throw _forbidden;
    }
    _ownHomeworkPath(school, owner._student, owner._task);
  }

  Future<void> startStudentHomeworkFeedbackRead(
    SchoolMembership school, StudentHomeworkFeedbackRead owner,
  ) async {
    _requireStudentFeedbackOwner(school, owner);
    if (owner._started) {
      throw _forbidden;
    }
    owner._started = true;
    try {
      final lease = await _session.access();
      _requireStudentFeedbackOwner(school, owner);
      owner._lease = lease;
      owner._cleanup = _session.registerAccessCleanup(lease, owner.forget);
      _requireStudentFeedbackOwner(school, owner);
    } on NoWorkspaceSession {
      owner.forget();
      throw _signedOut;
    } on DirectoryFailure {
      rethrow;
    } catch (_) {
      throw _unavailable;
    }
  }

  Future<String?> _readStudentFeedbackOwnerWire(
    SchoolMembership school, StudentHomeworkFeedbackRead owner,
    String suffix, {required bool absentAllowed,}
  ) async {
    _requireStudentFeedbackOwner(school, owner);
    final lease = owner._lease;
    if (!owner._started || lease == null) {
      throw _forbidden;
    }
    final path = '${_ownHomeworkPath(school, owner._student, owner._task)}/$suffix';
    void current() => _requireStudentFeedbackOwner(school, owner);
    Future<String?> read() async {
      ResponseBody? remaining;
      try {
        current();
        final reply = await _dio.get<ResponseBody>(path,
          cancelToken: owner._transport,
          options: Options(responseType: ResponseType.stream, followRedirects: false,
            receiveDataWhenStatusError: false, validateStatus: (status) => status == 200,
            headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json',
              'Cache-Control': 'no-store'}));
        remaining = reply.data;
        current();
        final body = remaining, envelope = _classCreationEnvelope(reply.headers, 32 * 1024);
        if (body == null || reply.statusCode != 200 ||
            !_staffFollowupPrivateReceipt(reply.headers)) {
          throw _invalid;
        }
        remaining = null;
        final raw = await readBoundedUtf8Body(body.stream, maxBytes: 32 * 1024,
          ensureCurrent: current, abort: owner._transport.cancel,
          cancellation: owner._transport.whenCancel);
        if (envelope.identity && envelope.length != null &&
            utf8.encode(raw).length != envelope.length) {
          throw _invalid;
        }
        current();
        return raw;
      } on DioException catch (error) {
        current();
        final response = error.response;
        if (response?.statusCode == 404 && absentAllowed) {
          // This is not a feedback result until the exact answer is rechecked.
          if (!_studentFeedbackNoStore(response!.headers)) {
            throw _invalid;
          }
          return null;
        }
        throw switch (response?.statusCode) {
          401 => _signedOut,
          403 || 404 => _forbidden,
          _ => _unavailable,
        };
      } on DirectoryFailure {
        rethrow;
      } on FormatException {
        throw _invalid;
      } catch (_) {
        throw _unavailable;
      } finally {
        if (remaining case final body?) {
          if (!owner._transport.isCancelled) {
            owner._transport.cancel();
          }
          unawaited(_detachClassNoticeCreationBody(body));
        }
      }
    }

    return Future.any<String?>([
      read(), owner._transport.whenCancel.then<String?>((_) => throw _unavailable),
    ]).timeout(const Duration(seconds: 30), onTimeout: () {
      owner.forget();
      throw _unavailable;
    });
  }

  Future<StudentHomeworkAnswer> readStudentFeedbackOwnerAnswer(
    SchoolMembership school, StudentHomeworkFeedbackRead owner,
  ) async {
    _requireStudentFeedbackOwner(school, owner);
    if (owner._lease == null || owner._reading ||
        (owner._step != 0 && owner._step != 2)) {
      throw _forbidden;
    }
    final step = owner._step;
    owner._reading = true;
    try {
      final raw = await _readStudentFeedbackOwnerWire(school, owner, 'submission', absentAllowed: false);
      if (raw == null) {
        throw _invalid;
      }
      final wire = _StaffCategoryWire(raw);
      final fields = wire._object(3, (name) => switch (name) {
        'answer' || 'submittedAt' => wire._string(),
        'revision' => wire._revision(),
        _ => throw _invalid,
      });
      wire._end();
      _requireStudentFeedbackOwner(school, owner);
      final answer = StudentHomeworkAnswer._parse(owner._task, fields);
      owner._firstAnswer = step == 0 ? answer : null;
      owner._step = step + 1;
      return answer;
    } on FormatException {
      owner._step = -1;
      throw _invalid;
    } catch (_) {
      owner._step = -1;
      rethrow;
    } finally {
      owner._reading = false;
    }
  }

  Future<StudentHomeworkFeedback?> readStudentFeedbackOwnerGrade(
    SchoolMembership school, StudentHomeworkFeedbackRead owner, StudentHomeworkAnswer answer,
  ) async {
    _requireStudentFeedbackOwner(school, owner);
    if (owner._lease == null || owner._reading || owner._step != 1 ||
        !identical(answer, owner._firstAnswer) ||
        answer._scope != owner._shown._scope ||
        answer._assignmentId != owner._shown._assignmentId) {
      throw _forbidden;
    }
    owner._reading = true;
    try {
      final raw = await _readStudentFeedbackOwnerWire(school, owner, 'feedback', absentAllowed: true);
      _requireStudentFeedbackOwner(school, owner);
      if (raw == null) {
        owner._step = 2;
        return null;
      }
      final wire = _StaffCategoryWire(raw);
      final fields = wire._object(7, (name) => switch (name) {
        'comment' || 'gradedAt' => wire._string(),
        'submissionRevision' || 'revision' || 'score' || 'maxScore' => wire._revision(),
        'published' => wire._boolean(),
        _ => throw _invalid,
      });
      wire._end();
      _requireStudentFeedbackOwner(school, owner);
      final feedback = StudentHomeworkFeedback._parse(fields, answer);
      owner._step = 2;
      return feedback;
    } on FormatException {
      owner._step = -1;
      throw _invalid;
    } catch (_) {
      owner._step = -1;
      rethrow;
    } finally {
      owner._reading = false;
    }
  }

  Future<StudentHomeworkFeedback?> myHomeworkFeedback(
    SchoolMembership school,
    MyStudentAccess student,
    StudentHomework task,
    StudentHomeworkAnswer answer, {
    CancelToken? cancel,
  }) async {
    final path = _ownHomeworkPath(school, student, task);
    if (answer._scope != task._scope ||
        answer._assignmentId != task.assignment._homeworkId) {
      throw _forbidden;
    }
    return _read<StudentHomeworkFeedback?>(
      '$path/feedback',
      cancel: cancel,
      requireCompleteResponse: true,
      onNotFound: () => null,
      parse: (body) {
        if (body is! Map<String, Object?>) throw _invalid;
        return StudentHomeworkFeedback._parse(body, answer);
      },
    );
  }
}
