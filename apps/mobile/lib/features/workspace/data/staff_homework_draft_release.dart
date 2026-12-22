part of 'school_directory.dart';

const _staffHomeworkPageSize = 12;
const _staffHomeworkMaxRevision = 9007199254740991;

extension StaffHomeworkDraftGrant on SchoolMembership {
  bool get canEditPrivateHomeworkDraft =>
      (permissions.contains('academics.assignments.read') ||
          permissions.contains('academics.assignments.manage')) &&
      permissions.contains('academics.submissions.read') &&
      permissions.contains('academics.submissions.grade');
}

final class StaffHomeworkTask {
  const StaffHomeworkTask._(
    this._assigned,
    this._id,
    this._revision,
    this._termId,
    this._subjectId,
    this.title,
    this.subject,
    this.dueOn,
  );
  final AssignedClass _assigned;
  final String _id;
  final int _revision;
  final String _termId, _subjectId;
  final String title;
  final String subject;
  final DateTime dueOn;
}

final class StaffHomeworkAnswerChoice {
  const StaffHomeworkAnswerChoice._(
    this._task,
    this._id,
    this._after,
    this._revision,
    this._submittedAt,
    this.name,
  );
  final StaffHomeworkTask _task;
  final String _id;
  final String? _after;
  final int _revision;
  final DateTime _submittedAt;
  final String name;
}

final class StaffHomeworkCursor {
  const StaffHomeworkCursor._(this._owner, this._id);
  final Object _owner;
  final String _id;
}

typedef StaffHomeworkTaskPage = ({
  List<StaffHomeworkTask> items,
  StaffHomeworkCursor? next,
});
typedef StaffHomeworkAnswerPage = ({
  List<StaffHomeworkAnswerChoice> items,
  StaffHomeworkCursor? next,
});

final class StaffHomeworkDraftReview {
  const StaffHomeworkDraftReview._(this._choice, this._answer, this._feedback);
  final StaffHomeworkAnswerChoice _choice;
  final _StaffHomeworkAnswer _answer;
  final _StaffHomeworkFeedback _feedback;

  String get answer => _answer.text;
  DateTime get submittedAt => _answer.at;
  int get score => _feedback.score;
  int get maxScore => _feedback.maxScore;
  String get comment => _feedback.comment;
  bool get published => _feedback.published;
}

final class StaffHomeworkSavedDraft {
  const StaffHomeworkSavedDraft._(this.review);
  final StaffHomeworkDraftReview review;
}

enum StaffHomeworkMutationIssue { stale, alreadyAttempted, unconfirmed }

final class StaffHomeworkMutationFailure implements Exception {
  const StaffHomeworkMutationFailure(this.issue);
  final StaffHomeworkMutationIssue issue;
}

typedef _StaffHomeworkAttempt = (String, String, String, String, String, int);
final _hwDraftAttempts = Expando<_StaffHomeworkAttempts>();

class _StaffHomeworkAttempts {
  _StaffHomeworkAttempts(this.generation);
  final int generation;
  final blocked = <_StaffHomeworkAttempt>{};
  final sent = <(_StaffHomeworkAttempt, bool, int)>{};
}

typedef _StaffHomeworkAnswer = ({
  String id,
  String name,
  String text,
  int revision,
  DateTime at,
});
typedef _StaffHomeworkFeedback = ({
  int submissionRevision,
  int score,
  int maxScore,
  String comment,
  bool published,
  int revision,
  DateTime gradedAt,
});

extension StaffHomeworkDraftDirectory on SchoolDirectory {
  void _requireHwScope(
    SchoolMembership school,
    AssignedClass assigned,
    CancelToken cancel,
  ) {
    if (!school.canEditPrivateHomeworkDraft) throw _forbidden;
    _assignedPath(school, assigned);
    if (cancel.isCancelled ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended) {
      throw _signedOut;
    }
  }

  Future<void> _proveHwStaff(
    SchoolMembership school,
    AssignedClass assigned,
    CancelToken cancel,
  ) async {
    _requireHwScope(school, assigned, cancel);
    final members = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
    );
    if (!members.any(
      (row) =>
          row.id == school.id &&
          row.displayName == school.displayName &&
          row.canEditPrivateHomeworkDraft,
    )) {
      throw _forbidden;
    }
    final rows = await _readAssignedClasses(
      school,
      cancel: cancel,
      requireCompleteResponse: true,
    );
    if (!rows.any(
      (row) =>
          row.yearId == assigned.yearId &&
          row.classId == assigned.classId &&
          row.yearLabel == assigned.yearLabel &&
          row.label == assigned.label &&
          row.section == assigned.section,
    )) {
      throw _forbidden;
    }
    _requireHwScope(school, assigned, cancel);
  }

  String _hwTasks(SchoolMembership school, AssignedClass assigned) =>
      '${_assignedPath(school, assigned)}/homework';

  String _hwAnswers(SchoolMembership school, StaffHomeworkTask task) =>
      '${_hwTasks(school, task._assigned)}/${task._id}/submissions';

  Future<Object?> _hwWire(
    SchoolMembership school,
    AssignedClass assigned,
    String path,
    CancelToken cancel, {
    Map<String, Object>? query,
    Map<String, Object>? body,
    required int limitBytes,
    bool rejectEnvelopePromptly = false,
    bool exactTask = false,
    void Function()? reserve,
  }) async {
    _requireHwScope(school, assigned, cancel);
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    }

    void check() {
      _requireHwScope(school, assigned, cancel);
      if (!_session.isCurrent(lease)) throw _signedOut;
    }

    check();
    reserve?.call();
    final options = Options(
      followRedirects: false,
      receiveDataWhenStatusError: false,
      responseType: ResponseType.stream,
      validateStatus: (code) => code == 200,
      contentType: body == null ? null : Headers.jsonContentType,
      headers: {
        'Authorization': 'Bearer ${lease.token}',
        'Accept': 'application/json',
        'Cache-Control': 'no-store',
      },
    );
    try {
      final response = body == null
          ? await _dio.get<ResponseBody>(
              path,
              queryParameters: query,
              options: options,
              cancelToken: cancel,
            )
          : await _dio.put<ResponseBody>(
              path,
              data: body,
              options: options,
              cancelToken: cancel,
            );
      check();
      if (!_privateWholeHomeworkJson(response) || response.data == null ||
          (exactTask && !_exactPrivateHomeworkTaskHeaders(response.headers))) {
        if (rejectEnvelopePromptly || exactTask) {
          // An invalid envelope is terminal. Never let a stalled response
          // pipe keep the exact read in a loading state while it cancels.
          if (response.data case final body?) {
            unawaited(_discardInvalidHomeworkEnvelope(body));
          }
          if (!cancel.isCancelled) cancel.cancel();
        } else {
          await response.data?.stream.listen((_) {}).cancel();
        }
        throw _invalid;
      }
      final raw = await readBoundedUtf8Body(
        response.data!.stream,
        maxBytes: limitBytes,
        ensureCurrent: check,
        abort: () {
          if (!cancel.isCancelled) cancel.cancel();
        },
      );
      check();
      if (exactTask) {
        final length = response.headers.value('content-length');
        final encoding = response.headers.value('content-encoding')?.trim().toLowerCase();
        if (length != null && (encoding == null || encoding == 'identity') &&
            int.tryParse(length.trim()) != utf8.encode(raw).length) {
          throw _invalid;
        }
        return raw;
      }
      return jsonDecode(raw);
    } on DioException catch (err) {
      check();
      final status = err.response?.statusCode;
      if (status == 401) throw _signedOut;
      if (status == 403 || status == 404) throw _forbidden;
      if (body != null && status == 409) {
        throw const StaffHomeworkMutationFailure(
          StaffHomeworkMutationIssue.stale,
        );
      }
      throw _unavailable;
    } on FormatException {
      throw _invalid;
    }
  }

  Future<StaffHomeworkTaskPage> staffHomeworkDraftTasks(
    SchoolMembership school,
    AssignedClass assigned, {
    StaffHomeworkCursor? after,
    required CancelToken cancel,
  }) async {
    if (after != null && !identical(after._owner, assigned)) throw _forbidden;
    await _proveHwStaff(school, assigned, cancel);
    final raw = await _hwWire(
      school,
      assigned,
      _hwTasks(school, assigned),
      cancel,
      query: {'limit': _staffHomeworkPageSize, 'after': ?after?._id},
      limitBytes: 320 * 1024,
    );
    if (raw is! List<Object?> || raw.length > _staffHomeworkPageSize) {
      throw _invalid;
    }
    var prior = after?._id;
    final items = <StaffHomeworkTask>[];
    for (final item in raw) {
      final row = _staffHwTaskRow(item);
      if (prior != null && row.id.compareTo(prior) <= 0) throw _invalid;
      if (row.published) {
        items.add(
          StaffHomeworkTask._(
            assigned,
            row.id,
            row.revision,
            row.termId,
            row.subjectId,
            row.title,
            row.subject,
            row.due,
          ),
        );
      }
      prior = row.id;
    }
    await _proveHwStaff(school, assigned, cancel);
    return (
      items: List<StaffHomeworkTask>.unmodifiable(items),
      next: raw.length == _staffHomeworkPageSize
          ? StaffHomeworkCursor._(assigned, prior!)
          : null,
    );
  }


  Future<_PublishedHomeworkWire> _stillPublishedHw(
    SchoolMembership school,
    StaffHomeworkTask task,
    CancelToken cancel, {
    bool instructionsRead = false,
  }) async {
    final raw = await _hwWire(
      school,
      task._assigned,
      '${_hwTasks(school, task._assigned)}/${task._id}',
      cancel,
      limitBytes: 28 * 1024,
      exactTask: true,
      rejectEnvelopePromptly: true,
    );
    final unconfirmed = instructionsRead ? _invalid : _forbidden;
    if (raw is! String) throw unconfirmed;
    final _PublishedHomeworkWire row;
    try {
      final wire = _StaffCategoryWire(raw);
      row = _staffHwTaskRow(wire._object(9, (key) => switch (key) {
        'id' || 'termId' || 'subjectId' || 'subjectLabel' || 'title' || 'instructions' || 'dueOn' => wire._string(),
        'published' => wire._boolean(),
        'revision' => wire._revision(),
        _ => throw _invalid,
      }));
      wire._end();
    } on FormatException {
      throw _invalid;
    }
    if (row.id != task._id ||
        !row.published ||
        row.revision != task._revision ||
        row.termId != task._termId ||
        row.subjectId != task._subjectId ||
        row.title != task.title ||
        row.subject != task.subject ||
        row.due != task.dueOn) {
      throw unconfirmed;
    }
    return row;
  }

  Future<String> readStaffPublishedHomeworkInstructions(
    SchoolMembership school,
    StaffHomeworkTask task, {
    required CancelToken cancel,
  }) async {
    final assigned = task._assigned;
    await _proveHwStaff(school, assigned, cancel);
    final exact = await _stillPublishedHw(
      school,
      task,
      cancel,
      instructionsRead: true,
    );
    if (exact.termId != task._termId ||
        exact.subjectId != task._subjectId ||
        _staffHwUnsafeText.hasMatch(exact.instructions)) {
      throw _invalid;
    }
    await _proveHwStaff(school, assigned, cancel);
    return exact.instructions;
  }

  Future<StaffHomeworkAnswerPage> staffHomeworkSubmittedAnswers(
    SchoolMembership school,
    StaffHomeworkTask task, {
    StaffHomeworkCursor? after,
    required CancelToken cancel,
  }) async {
    if (after != null && !identical(after._owner, task)) throw _forbidden;
    final assigned = task._assigned;
    await _proveHwStaff(school, assigned, cancel);
    await _stillPublishedHw(school, task, cancel);
    final raw = await _hwWire(
      school,
      assigned,
      _hwAnswers(school, task),
      cancel,
      query: {'limit': _staffHomeworkPageSize, 'after': ?after?._id},
      limitBytes: 320 * 1024,
    );
    if (raw is! List<Object?> || raw.length > _staffHomeworkPageSize) {
      throw _invalid;
    }
    var prior = after?._id;
    final choices = <StaffHomeworkAnswerChoice>[];
    for (final item in raw) {
      final row = _staffHwAnswer(item);
      if (prior != null && row.id.compareTo(prior) <= 0) throw _invalid;
      choices.add(
        StaffHomeworkAnswerChoice._(
          task,
          row.id,
          prior,
          row.revision,
          row.at,
          row.name,
        ),
      );
      prior = row.id;
    }
    await _stillPublishedHw(school, task, cancel);
    await _proveHwStaff(school, assigned, cancel);
    return (
      items: List<StaffHomeworkAnswerChoice>.unmodifiable(choices),
      next: raw.length == _staffHomeworkPageSize
          ? StaffHomeworkCursor._(task, prior!)
          : null,
    );
  }

  Future<_StaffHomeworkAnswer> _exactHwAnswer(
    SchoolMembership school,
    StaffHomeworkAnswerChoice selected,
    CancelToken cancel,
  ) async {
    final task = selected._task;
    // The native API lists by student UUID rather than offering a staff exact
    // answer route. Use the last server-proven predecessor, never scan buffers.
    final raw = await _hwWire(
      school,
      task._assigned,
      _hwAnswers(school, task),
      cancel,
      query: {'limit': 1, 'after': ?selected._after},
      limitBytes: 28 * 1024,
    );
    if (raw is! List<Object?> ||
        raw.length != 1 ||
        raw.single is! Map<String, Object?> ||
        (raw.single as Map<String, Object?>)['studentId'] != selected._id) {
      throw _forbidden;
    }
    final answer = _staffHwAnswer(raw.single);
    if (answer.name != selected.name) throw _forbidden;
    return answer;
  }

  /// Read one previously selected submission without using its feedback.
  Future<String> readStaffSubmittedHomeworkAnswer(
    SchoolMembership school,
    StaffHomeworkAnswerChoice selected, {
    required CancelToken cancel,
  }) async {
    final task = selected._task;
    final assigned = task._assigned;
    await _proveHwStaff(school, assigned, cancel);
    bool exactTask(_PublishedHomeworkWire row) =>
        row.termId == task._termId && row.subjectId == task._subjectId;
    if (!exactTask(await _stillPublishedHw(school, task, cancel))) {
      throw _forbidden;
    }
    final answer = await _exactHwAnswer(school, selected, cancel);
    if (answer.revision != selected._revision ||
        answer.at != selected._submittedAt) {
      throw _forbidden;
    }
    if (!exactTask(await _stillPublishedHw(school, task, cancel))) {
      throw _forbidden;
    }
    await _proveHwStaff(school, assigned, cancel);
    return answer.text;
  }

  String _hwFeedbackPath(
    SchoolMembership school,
    StaffHomeworkAnswerChoice selected,
  ) => '${_hwAnswers(school, selected._task)}/${selected._id}/feedback';

  Future<StaffHomeworkDraftReview> checkStaffHomeworkDraft(
    SchoolMembership school,
    StaffHomeworkAnswerChoice selected, {
    required CancelToken cancel,
  }) async {
    final task = selected._task, assigned = selected._task._assigned;
    await _proveHwStaff(school, assigned, cancel);
    await _stillPublishedHw(school, task, cancel);
    final before = await _exactHwAnswer(school, selected, cancel);
    final feedback = _staffHwFeedback(
      await _hwWire(
        school,
        assigned,
        _hwFeedbackPath(school, selected),
        cancel,
        limitBytes: 14 * 1024,
      ),
    );
    // 404 was not captured as an empty draft: the native wire intentionally
    // conflates a missing draft with changed access. Never create from it.
    final after = await _exactHwAnswer(school, selected, cancel);
    if (after != before ||
        feedback.submissionRevision != after.revision ||
        feedback.gradedAt.isBefore(after.at)) {
      throw _forbidden;
    }
    await _stillPublishedHw(school, task, cancel);
    await _proveHwStaff(school, assigned, cancel);
    return StaffHomeworkDraftReview._(selected, after, feedback);
  }

  _StaffHomeworkAttempt _hwAttempt(
    SchoolMembership school,
    StaffHomeworkDraftReview draft,
  ) {
    final choice = draft._choice;
    final task = choice._task;
    return (
      school.id,
      task._assigned.yearId,
      task._assigned.classId,
      task._id,
      choice._id,
      draft._answer.revision,
    );
  }

  bool canOfferExistingHomeworkWrite(
    SchoolMembership school,
    StaffHomeworkDraftReview draft, {
    bool release = false,
  }) {
    if (!school.canEditPrivateHomeworkDraft ||
        draft.published ||
        draft._feedback.revision >= _staffHomeworkMaxRevision ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended) {
      return false;
    }
    try {
      _assignedPath(school, draft._choice._task._assigned);
    } on DirectoryFailure {
      return false;
    }
    final history = _hwDraftAttempts[this];
    final key = _hwAttempt(school, draft);
    return history == null ||
        history.generation != _session.generation ||
        (!history.blocked.contains(key) &&
            !history.sent.contains((key, release, draft._feedback.revision)));
  }

  Future<StaffHomeworkSavedDraft> saveExistingStaffHomeworkDraft(
    SchoolMembership school,
    StaffHomeworkDraftReview exact, {
    required int score,
    required int maxScore,
    required String comment,
    required CancelToken cancel,
  }) async {
    final normalized = comment.trim();
    if (score < 0 ||
        maxScore < 1 ||
        maxScore > 1000 ||
        score > maxScore ||
        comment.length > 2000 ||
        _staffHwUnsafeText.hasMatch(normalized)) {
      throw _invalid;
    }
    final saved = await _changeExistingStaffHomeworkDraft(
      school,
      exact,
      cancel,
      release: false,
      score: score,
      maxScore: maxScore,
      comment: normalized,
    );
    return StaffHomeworkSavedDraft._(saved);
  }

  Future<StaffHomeworkDraftReview> releaseSavedStaffHomeworkDraft(
    SchoolMembership school,
    StaffHomeworkSavedDraft saved, {
    required CancelToken cancel,
  }) => _changeExistingStaffHomeworkDraft(
    school,
    saved.review,
    cancel,
    release: true,
    score: saved.review.score,
    maxScore: saved.review.maxScore,
    comment: saved.review.comment,
  );

  Future<StaffHomeworkDraftReview> _changeExistingStaffHomeworkDraft(
    SchoolMembership school,
    StaffHomeworkDraftReview exact,
    CancelToken cancel, {
    required bool release,
    required int score,
    required int maxScore,
    required String comment,
  }) async {
    final selected = exact._choice, assigned = exact._choice._task._assigned;
    _requireHwScope(school, assigned, cancel);
    const attempted = StaffHomeworkMutationFailure(
      StaffHomeworkMutationIssue.alreadyAttempted,
    );
    const stale = StaffHomeworkMutationFailure(
      StaffHomeworkMutationIssue.stale,
    );
    const unconfirmed = StaffHomeworkMutationFailure(
      StaffHomeworkMutationIssue.unconfirmed,
    );
    if (!canOfferExistingHomeworkWrite(school, exact, release: release)) {
      throw attempted;
    }
    final before = await checkStaffHomeworkDraft(
      school,
      selected,
      cancel: cancel,
    );
    if (before._answer != exact._answer ||
        before._feedback != exact._feedback ||
        before.published ||
        before._feedback.revision <= 0) {
      throw stale;
    }
    final revision = before._feedback.revision;
    final path = _hwFeedbackPath(school, selected);
    final key = _hwAttempt(school, exact);
    _StaffHomeworkAttempts? handedOff;
    try {
      final result = _staffHwFeedback(
        await _hwWire(
          school,
          assigned,
          release ? '$path/publication' : path,
          cancel,
          body: release
              ? {'published': true, 'expectedRevision': revision}
              : {
                  'submissionRevision': before._answer.revision,
                  'expectedRevision': revision,
                  'score': score,
                  'maxScore': maxScore,
                  'comment': comment,
                },
          reserve: () {
            var history = _hwDraftAttempts[this];
            if (history == null || history.generation != _session.generation) {
              history = _StaffHomeworkAttempts(_session.generation);
              _hwDraftAttempts[this] = history;
            }
            if (history.blocked.contains(key) ||
                !history.sent.add((key, release, revision))) {
              throw attempted;
            }
            handedOff = history;
          },
          limitBytes: 14 * 1024,
        ),
      );
      if (result.revision != revision + 1 ||
          result.published != release ||
          result.score != score ||
          result.maxScore != maxScore ||
          result.comment != comment ||
          result.submissionRevision != before._answer.revision ||
          result.gradedAt.isBefore(before._answer.at) ||
          (release && result.gradedAt != before._feedback.gradedAt)) {
        throw unconfirmed;
      }
      final current = await checkStaffHomeworkDraft(
        school,
        selected,
        cancel: cancel,
      );
      if (current._answer != before._answer || current._feedback != result) {
        throw unconfirmed;
      }
      return current;
    } catch (error) {
      final attemptedBy = handedOff;
      if (attemptedBy != null &&
          !(error is StaffHomeworkMutationFailure &&
              error.issue == StaffHomeworkMutationIssue.stale)) {
        attemptedBy.blocked.add(key);
        throw unconfirmed;
      }
      rethrow;
    }
  }
}


bool _exactPrivateHomeworkTaskHeaders(Headers headers) {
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
          RegExp(r'^(0|[1-9][0-9]{0,15})$').stringMatch(length.single.trim()) == length.single.trim()));
}

bool _privateWholeHomeworkJson(Response<Object?> reply) {
  if (reply.statusCode != 200 ||
      reply.headers.map.keys.any(
        (name) => name.toLowerCase() == 'content-range',
      )) {
    return false;
  }
  List<String> values(String header) => reply.headers.map.entries
      .where((row) => row.key.toLowerCase() == header)
      .expand((row) => row.value)
      .toList(growable: false);
  final media = values('content-type');
  final hints = values('cache-control')
      .expand((row) => row.split(','))
      .map((item) => item.trim().toLowerCase())
      .toSet();
  const allowed = {
    'private',
    'no-store',
    'no-cache',
    'max-age=0',
    'must-revalidate',
  };
  return media.length == 1 &&
      media.single.split(';').first.trim().toLowerCase() ==
          Headers.jsonContentType &&
      hints.contains('no-store') &&
      hints.every(allowed.contains);
}

Future<void> _discardInvalidHomeworkEnvelope(ResponseBody body) async {
  try {
    await body.stream.listen((_) {}, onError: (Object _) {}).cancel();
  } catch (_) {
    // The invalid response is already rejected; cleanup cannot replace it.
  }
}

Map<String, Object?> _staffHwObject(Object? raw, Set<String> keys) {
  if (raw is! Map<String, Object?> ||
      raw.length != keys.length ||
      !keys.every(raw.containsKey)) {
    throw _invalid;
  }
  return raw;
}

int _staffHwVersion(Object? value, {int minimum = 1}) {
  if (value is! int || value < minimum || value > _staffHomeworkMaxRevision) {
    throw _invalid;
  }
  return value;
}

typedef _PublishedHomeworkWire = ({
  String id,
  String termId,
  String subjectId,
  String title,
  String subject,
  String instructions,
  DateTime due,
  bool published,
  int revision,
});

_PublishedHomeworkWire _staffHwTaskRow(Object? raw) {
  final row = _staffHwObject(raw, const {
    'id',
    'termId',
    'subjectId',
    'subjectLabel',
    'title',
    'instructions',
    'dueOn',
    'published',
    'revision',
  });
  final termId = _id(row, 'termId');
  final subjectId = _id(row, 'subjectId');
  final instructions = _field(row, 'instructions', 4000);
  final published = row['published'];
  if (published is! bool) throw _invalid;
  return (
    id: _id(row),
    termId: termId,
    subjectId: subjectId,
    title: _field(row, 'title', 140),
    subject: _field(row, 'subjectLabel', 100),
    instructions: instructions,
    due: _date(row, 'dueOn'),
    published: published,
    revision: _staffHwVersion(row['revision'], minimum: 0),
  );
}

final _staffHwUnsafeText = RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]');

_StaffHomeworkAnswer _staffHwAnswer(Object? raw) {
  final row = _staffHwObject(raw, const {
    'studentId',
    'studentName',
    'answer',
    'revision',
    'submittedAt',
  });
  final answer = _field(row, 'answer', 4000);
  if (_staffHwUnsafeText.hasMatch(answer)) throw _invalid;
  return (
    id: _id(row, 'studentId'),
    name: _field(row, 'studentName', 160),
    text: answer,
    revision: _staffHwVersion(row['revision']),
    at: _directoryInstant(row, 'submittedAt'),
  );
}

_StaffHomeworkFeedback _staffHwFeedback(Object? raw) {
  final row = _staffHwObject(raw, const {
    'submissionRevision',
    'score',
    'maxScore',
    'comment',
    'published',
    'revision',
    'gradedAt',
  });
  final score = row['score'],
      max = row['maxScore'],
      comment = row['comment'],
      published = row['published'];
  if (score is! int ||
      max is! int ||
      score < 0 ||
      max < 1 ||
      max > 1000 ||
      score > max ||
      comment is! String ||
      comment.length > 2000 ||
      _staffHwUnsafeText.hasMatch(comment) ||
      published is! bool) {
    throw _invalid;
  }
  return (
    submissionRevision: _staffHwVersion(row['submissionRevision']),
    score: score,
    maxScore: max,
    comment: comment,
    published: published,
    revision: _staffHwVersion(row['revision']),
    gradedAt: _directoryInstant(row, 'gradedAt'),
  );
}
