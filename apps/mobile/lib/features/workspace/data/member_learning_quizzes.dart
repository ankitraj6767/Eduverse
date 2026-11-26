part of 'school_directory.dart';

class LearningQuizCursor {
  const LearningQuizCursor._(
    this._scope,
    this._course,
    this._child,
    this._last,
  );
  final _LearningScope _scope;
  final String _course;
  final String? _child;
  final String _last;
}

class LearningQuizLink {
  const LearningQuizLink._(
    this._scope,
    this._course,
    this._id,
    this._revision,
    this.title,
  );

  final _LearningScope _scope;
  final String _course;
  final String _id;
  final int _revision;
  final String title;
}

class LearningQuizzesPage {
  const LearningQuizzesPage._(this.quizzes, this.next);
  final List<LearningQuizLink> quizzes;
  final LearningQuizCursor? next;
}

class LearnerQuizQuestion {
  const LearnerQuizQuestion._(
    this._id,
    this.position,
    this.prompt,
    this.choices,
  );

  final String _id;
  final int position;
  final String prompt;
  final List<String> choices;
}

class LearnerQuizPaper {
  const LearnerQuizPaper._(this._quiz, this.questions);
  final LearningQuizLink _quiz;
  final List<LearnerQuizQuestion> questions;

  String get title => _quiz.title;

  bool _samePaper(LearnerQuizPaper other) {
    if (_quiz._id != other._quiz._id ||
        _quiz._revision != other._quiz._revision ||
        _quiz.title != other._quiz.title ||
        questions.length != other.questions.length) {
      return false;
    }
    for (var index = 0; index < questions.length; index++) {
      final a = questions[index];
      final b = other.questions[index];
      if (a._id != b._id ||
          a.position != b.position ||
          a.prompt != b.prompt ||
          a.choices.length != b.choices.length) {
        return false;
      }
      for (var choice = 0; choice < a.choices.length; choice++) {
        if (a.choices[choice] != b.choices[choice]) return false;
      }
    }
    return true;
  }

  /// The exact reviewed answer set is copied and sealed before any request.
  /// The operation ID is never exposed, logged or written to disk.
  ReviewedQuizSubmission? review(Map<LearnerQuizQuestion, int> selections) {
    if (selections.length != questions.length ||
        questions.any((question) {
          final choice = selections[question];
          return choice == null ||
              choice < 0 ||
              choice >= question.choices.length;
        })) {
      return null;
    }
    final rng = Random.secure();
    final bytes = List.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    final op =
        '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
    return ReviewedQuizSubmission._(
      this,
      op,
      Map.unmodifiable({
        for (final question in questions) question: selections[question]!,
      }),
    );
  }
}

class ReviewedQuizSubmission {
  const ReviewedQuizSubmission._(
    this._paper,
    this._operation,
    this._selections,
  );
  final LearnerQuizPaper _paper;
  final String _operation;
  final Map<LearnerQuizQuestion, int> _selections;

  List<LearnerQuizQuestion> get questions => _paper.questions;
  String get title => _paper.title;
  String selectedChoice(LearnerQuizQuestion question) =>
      question.choices[_selections[question]!];
}

class LearningQuizScore {
  const LearningQuizScore._(this.score, this.total);
  final int score;
  final int total;

  static LearningQuizScore _parse(Map<String, Object?> row) {
    final score = row['score'];
    final total = row['total'];
    if (score is! int ||
        total is! int ||
        total < 1 ||
        total > 50 ||
        score < 0 ||
        score > total) {
      throw _invalid;
    }
    return LearningQuizScore._(score, total);
  }
}

class GuardianQuizScore {
  const GuardianQuizScore._(this._id, this.title, this.result);
  final String _id;
  final String title;
  final LearningQuizScore result;
}

class GuardianQuizScoresPage {
  const GuardianQuizScoresPage._(
    this.verifiedChildName,
    this.scores,
    this.next,
  );
  final String verifiedChildName;
  final List<GuardianQuizScore> scores;
  final LearningQuizCursor? next;
}

typedef LearnerQuizState = ({
  LearnerQuizPaper? paper,
  LearningQuizScore? score,
});

enum QuizSubmitIssue {
  denied,
  signedOut,
  notSent,
  stalePaper,
  priorAttempt,
  unconfirmed,
}

class QuizSubmitFailure implements Exception {
  const QuizSubmitFailure(this.issue);
  final QuizSubmitIssue issue;
}

extension MemberLearningQuizzesDirectory on SchoolDirectory {
  String _ownQuizRoot(
    SchoolMembership school,
    PublishedLearningCourse course,
  ) => '${_learningPath(school, null)}/${course._courseId}/quizzes';

  _LearningScope _validateQuizScope(
    SchoolMembership school,
    LearningAccess access,
    PublishedLearningCourse course, {
    LearningChild? child,
    LearningQuizCursor? after,
    LearningQuizLink? quiz,
  }) {
    final scope = _learningScope(school);
    if (access._scope != scope ||
        course._scope != scope ||
        course._child != child?._id ||
        (child != null && child._scope != scope) ||
        (after != null &&
            (after._scope != scope ||
                after._child != child?._id ||
                after._course != course._courseId)) ||
        (quiz != null &&
            (child != null ||
                quiz._scope != scope ||
                quiz._course != course._courseId))) {
      throw _forbidden;
    }
    return scope;
  }

  LearningQuizLink _readQuizHeader(
    _LearningScope scope,
    PublishedLearningCourse course,
    Map<String, Object?> row,
  ) {
    final revision = row['revision'];
    if (row['state'] != 'PUBLISHED' ||
        revision is! int ||
        revision < 0 ||
        revision > 9007199254740991) {
      throw _invalid;
    }
    return LearningQuizLink._(
      scope,
      course._courseId,
      _id(row),
      revision,
      _learningText(row, 'title', 140),
    );
  }

  void _validateQuizOrder<T>(
    List<T> rows,
    LearningQuizCursor? after,
    String Function(T) key,
  ) {
    if (rows.length > SchoolDirectory.pageSize) throw _invalid;
    var previous = after?._last;
    for (final row in rows) {
      final current = key(row);
      if (previous != null && current.compareTo(previous) <= 0) throw _invalid;
      previous = current;
    }
  }

  Future<LearningQuizzesPage> learnerQuizzes(
    SchoolMembership school,
    LearningAccess access,
    PublishedLearningCourse course, {
    LearningQuizCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _validateQuizScope(school, access, course, after: after);
    await _verifyLearningAudience(school, scope, null, cancel);
    final rows = await _get(
      _ownQuizRoot(school, course),
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      cancel: cancel,
      parse: (row) => _readQuizHeader(scope, course, row),
    );
    if (scope != _learningScope(school)) throw _forbidden;
    _validateQuizOrder(rows, after, (row) => row._id);
    return LearningQuizzesPage._(
      List.unmodifiable(rows),
      rows.length == SchoolDirectory.pageSize
          ? LearningQuizCursor._(scope, course._courseId, null, rows.last._id)
          : null,
    );
  }

  Future<GuardianQuizScoresPage> guardianQuizScores(
    SchoolMembership school,
    LearningAccess access,
    PublishedLearningCourse course,
    LearningChild child, {
    LearningQuizCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _validateQuizScope(
      school,
      access,
      course,
      child: child,
      after: after,
    );
    final name = await _verifyLearningAudience(school, scope, child, cancel);
    if (name == null) throw _forbidden;
    final rows = await _get(
      '${_learningPath(school, child)}/${course._courseId}/quiz-scores',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      cancel: cancel,
      parse: (row) => GuardianQuizScore._(
        _id(row),
        _learningText(row, 'title', 140),
        LearningQuizScore._parse(row),
      ),
    );
    if (scope != _learningScope(school)) throw _forbidden;
    _validateQuizOrder(rows, after, (row) => row._id);
    return GuardianQuizScoresPage._(
      name,
      List.unmodifiable(rows),
      rows.length == SchoolDirectory.pageSize
          ? LearningQuizCursor._(
              scope,
              course._courseId,
              child._id,
              rows.last._id,
            )
          : null,
    );
  }

  Future<LearnerQuizPaper> _learnerQuizPaper(
    SchoolMembership school,
    _LearningScope scope,
    PublishedLearningCourse course,
    LearningQuizLink quiz,
    CancelToken? cancel,
  ) => _getObject(
    '${_ownQuizRoot(school, course)}/${quiz._id}',
    cancel: cancel,
    parse: (wire) {
      final header = wire['quiz'];
      final raw = wire['questions'];
      if (wire.length != 2 ||
          header is! Map<String, Object?> ||
          header.length != 4 ||
          raw is! List ||
          raw.isEmpty ||
          raw.length > 50) {
        throw _invalid;
      }
      final exact = _readQuizHeader(scope, course, header);
      if (exact._id != quiz._id ||
          exact.title != quiz.title ||
          exact._revision != quiz._revision) {
        throw _forbidden;
      }
      final questions = <LearnerQuizQuestion>[];
      final ids = <String>{};
      for (final row in raw) {
        if (row is! Map<String, Object?> ||
            row.length != 4 ||
            row['position'] is! int ||
            row['position'] != questions.length + 1) {
          throw _invalid;
        }
        final id = _id(row);
        if (!ids.add(id)) throw _invalid;
        final prompt = _learningText(row, 'prompt', 1000);
        final options = row['choices'];
        if (options is! List || options.length < 2 || options.length > 6) {
          throw _invalid;
        }
        final choices = <String>[];
        final unique = <String>{};
        for (final option in options) {
          final value = _learningText({'choice': option}, 'choice', 280);
          if (!unique.add(value.trim().toLowerCase())) throw _invalid;
          choices.add(value);
        }
        questions.add(
          LearnerQuizQuestion._(
            id,
            questions.length + 1,
            prompt,
            List.unmodifiable(choices),
          ),
        );
      }
      return LearnerQuizPaper._(exact, List.unmodifiable(questions));
    },
  );

  /// A missing attempt alone is ambiguous (not submitted or no longer visible).
  /// The exact current paper must independently authorize before it is shown.
  Future<LearnerQuizState> readLearnerQuiz(
    SchoolMembership school,
    LearningAccess access,
    PublishedLearningCourse course,
    LearningQuizLink quiz, {
    CancelToken? cancel,
  }) async {
    final scope = _validateQuizScope(school, access, course, quiz: quiz);
    await _verifyLearningAudience(school, scope, null, cancel);
    final score = await _read<LearningQuizScore?>(
      '${_ownQuizRoot(school, course)}/${quiz._id}/attempt',
      cancel: cancel,
      onNotFound: () => null,
      parse: (row) {
        if (row is! Map<String, Object?> || row.length != 2) throw _invalid;
        return LearningQuizScore._parse(row);
      },
    );
    final paper = score == null
        ? await _learnerQuizPaper(school, scope, course, quiz, cancel)
        : null;
    if (scope != _learningScope(school)) throw _forbidden;
    return (paper: paper, score: score);
  }

  Future<LearnerQuizState> verifyReviewedQuizOutcome(
    SchoolMembership school,
    LearningAccess access,
    PublishedLearningCourse course,
    ReviewedQuizSubmission reviewed, {
    CancelToken? cancel,
  }) async {
    final result = await readLearnerQuiz(
      school,
      access,
      course,
      reviewed._paper._quiz,
      cancel: cancel,
    );
    if ((result.paper != null && !result.paper!._samePaper(reviewed._paper)) ||
        (result.score != null &&
            result.score!.total != reviewed.questions.length)) {
      throw _forbidden;
    }
    return result;
  }

  Future<LearningQuizScore> submitReviewedLearnerQuiz(
    SchoolMembership school,
    LearningAccess access,
    PublishedLearningCourse course,
    ReviewedQuizSubmission reviewed, {
    required CancelToken cancel,
  }) async {
    final quiz = reviewed._paper._quiz;
    const denied = QuizSubmitFailure(QuizSubmitIssue.denied);
    const signedOut = QuizSubmitFailure(QuizSubmitIssue.signedOut);
    const stale = QuizSubmitFailure(QuizSubmitIssue.stalePaper);
    const notSent = QuizSubmitFailure(QuizSubmitIssue.notSent);
    const unknown = QuizSubmitFailure(QuizSubmitIssue.unconfirmed);
    final _LearningScope scope;
    final AccessLease lease;
    final LearnerQuizPaper exact;
    try {
      scope = _validateQuizScope(school, access, course, quiz: quiz);
      await _verifyLearningAudience(school, scope, null, cancel);
      exact = await _learnerQuizPaper(school, scope, course, quiz, cancel);
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw signedOut;
    } on DirectoryFailure catch (failure) {
      throw switch (failure.kind) {
        DirectoryFailureKind.signInRequired => signedOut,
        DirectoryFailureKind.forbidden => denied,
        _ => notSent,
      };
    } catch (_) {
      throw notSent;
    }
    bool active() =>
        !cancel.isCancelled &&
        _session.isCurrent(lease) &&
        scope == _learningScope(school);
    if (!active()) throw signedOut;
    if (!exact._samePaper(reviewed._paper)) throw stale;
    try {
      final response = await _dio.post<Object?>(
        '${_ownQuizRoot(school, course)}/${quiz._id}/attempt',
        data: {
          'operationId': reviewed._operation,
          'answers': [
            for (final item in reviewed._selections.entries)
              {'questionId': item.key._id, 'choiceIndex': item.value},
          ],
        },
        cancelToken: cancel,
        options: Options(
          validateStatus: (status) => status == 200 || status == 201,
          contentType: Headers.jsonContentType,
          followRedirects: false,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      if (!active()) throw signedOut;
      final row = response.data;
      if (row is! Map<String, Object?> || row.length != 2) throw unknown;
      final score = LearningQuizScore._parse(row);
      if (score.total != reviewed.questions.length) throw unknown;
      return score;
    } on DioException catch (error) {
      if (!active()) throw signedOut;
      throw switch (error.response?.statusCode) {
        400 => stale,
        401 => signedOut,
        403 || 404 => denied,
        409 => const QuizSubmitFailure(QuizSubmitIssue.priorAttempt),
        _ => unknown,
      };
    } on QuizSubmitFailure {
      rethrow;
    } catch (_) {
      if (!active()) throw signedOut;
      throw unknown;
    }
  }
}
