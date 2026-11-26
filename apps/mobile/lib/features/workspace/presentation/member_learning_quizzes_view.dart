part of 'workspace_screen.dart';

class _CourseQuizzesView extends StatefulWidget {
  const _CourseQuizzesView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.course,
    required this.child,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final LearningAccess access;
  final PublishedLearningCourse course;
  final LearningChild? child;

  @override
  State<_CourseQuizzesView> createState() => _CourseQuizzesViewState();
}

class _CourseQuizzesViewState extends State<_CourseQuizzesView> {
  LearningQuizLink? _selected;
  final _paper = GlobalKey<_LearnerQuizViewState>();

  bool _back() {
    if (_selected == null) return false;
    if (_paper.currentState?._back() ?? false) return true;
    setState(() => _selected = null);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final access = widget.access;
    final course = widget.course;
    final child = widget.child;
    if (child != null) {
      return _GuardianQuizScoresView(
        school: school,
        runtime: runtime,
        access: access,
        course: course,
        child: child,
      );
    }
    final quiz = _selected;
    if (quiz != null) {
      return _LearnerQuizView(
        key: _paper,
        school: school,
        runtime: runtime,
        access: access,
        course: course,
        quiz: quiz,
      );
    }
    return _WorkspacePager<LearningQuizzesPage, LearningQuizCursor>(
      load: (after, cancel) => runtime.directory.learnerQuizzes(
        school,
        access,
        course,
        after: after,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Course quizzes could not be loaded',
      content: (data, page, first, next) => _List(
        count: data.quizzes.length + 3,
        item: (_, index) {
          if (index == 0) return _Heading('Course quizzes', course.title);
          if (index == 1) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh quizzes',
            );
          }
          if (index == data.quizzes.length + 2) {
            return _WorkspacePageEnd(
              page: page,
              empty: data.quizzes.isEmpty
                  ? (page == 1
                        ? 'No published quizzes are available.'
                        : 'No more published quizzes were found.')
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          }
          final choice = data.quizzes[index - 2];
          return Card(
            child: ListTile(
              title: Text(choice.title),
              subtitle: const Text('Open quiz or saved score'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() => _selected = choice),
            ),
          );
        },
      ),
    );
  }
}

class _GuardianQuizScoresView extends StatelessWidget {
  const _GuardianQuizScoresView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.course,
    required this.child,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final LearningAccess access;
  final PublishedLearningCourse course;
  final LearningChild child;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<GuardianQuizScoresPage, LearningQuizCursor>(
        load: (after, cancel) => runtime.directory.guardianQuizScores(
          school,
          access,
          course,
          child,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Quiz scores could not be loaded',
        content: (data, page, first, next) => _List(
          count: data.scores.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Linked child’s quiz scores',
                '${course.title} · ${data.verifiedChildName}',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh quiz scores',
              );
            }
            if (index == data.scores.length + 2) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.scores.isEmpty
                    ? (page == 1
                          ? 'No submitted quiz scores are available.'
                          : 'No more quiz scores were found.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final item = data.scores[index - 2];
            return Card(
              child: ListTile(
                title: Text(item.title),
                subtitle: Text(
                  'Score: ${item.result.score} of ${item.result.total}',
                ),
              ),
            );
          },
        ),
      );
}

class _LearnerQuizView extends StatefulWidget {
  const _LearnerQuizView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.course,
    required this.quiz,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final LearningAccess access;
  final PublishedLearningCourse course;
  final LearningQuizLink quiz;

  @override
  State<_LearnerQuizView> createState() => _LearnerQuizViewState();
}

class _LearnerQuizViewState extends State<_LearnerQuizView> {
  CancelToken? _inFlight;
  LearnerQuizPaper? _paper;
  LearningQuizScore? _score;
  Map<LearnerQuizQuestion, int> _draft = {};
  ReviewedQuizSubmission? _review;
  bool _lockedReview = false;
  Object? _readError;
  QuizSubmitIssue? _writeIssue;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void dispose() {
    _inFlight?.cancel();
    _paper = null;
    _draft = {};
    _review = null;
    _score = null;
    super.dispose();
  }

  bool _back() {
    if (_review == null || _lockedReview || _inFlight != null) return false;
    setState(() => _review = null);
    return true;
  }

  bool Function() _stillCurrent(CancelToken token) {
    final session = widget.runtime.session;
    final account = session.generation;
    final epoch = session.protectedReadEpoch;
    return () =>
        mounted &&
        identical(token, _inFlight) &&
        !token.isCancelled &&
        session.generation == account &&
        session.protectedReadEpoch == epoch &&
        !session.protectedReadsSuspended;
  }

  Future<void> _read({bool recover = false}) async {
    if (_inFlight != null) return;
    final oldReview = _review;
    final token = CancelToken();
    final current = _stillCurrent(token);
    setState(() {
      _inFlight = token;
      _readError = null;
      _paper = null;
      _score = null;
      _draft = {};
    });
    try {
      final directory = widget.runtime.directory;
      final result = recover && oldReview != null
          ? await directory.verifyReviewedQuizOutcome(
              widget.school,
              widget.access,
              widget.course,
              oldReview,
              cancel: token,
            )
          : await directory.readLearnerQuiz(
              widget.school,
              widget.access,
              widget.course,
              widget.quiz,
              cancel: token,
            );
      if (!current()) return;
      setState(() {
        _inFlight = null;
        if (result.score case final score?) {
          _score = score;
          _review = null;
          _writeIssue = null;
        } else if (!recover) {
          _paper = result.paper;
          _writeIssue = null;
        } else if (oldReview != null) {
          // An ambiguous submission may only be retried with the same
          // immutable checked content and operation ID, never editable.
          _review = oldReview;
          _writeIssue = null;
        }
        // If there was a 409 and no score is visible yet, keep the view
        // read-only. Never start a second operation because lookup was empty.
      });
    } catch (error) {
      if (!current()) return;
      setState(() {
        _inFlight = null;
        _readError = error;
        if (error is DirectoryFailure &&
            (error.kind == DirectoryFailureKind.forbidden ||
                error.kind == DirectoryFailureKind.signInRequired)) {
          _review = null;
          _writeIssue = null;
        }
      });
    }
  }

  void _reviewDraft(LearnerQuizPaper paper) {
    final reviewed = paper.review(_draft);
    if (reviewed == null) return;
    setState(() => _review = reviewed);
  }

  Future<void> _confirm() async {
    final reviewed = _review;
    if (_inFlight != null || reviewed == null || _writeIssue != null) return;
    final token = CancelToken();
    final current = _stillCurrent(token);
    setState(() {
      _inFlight = token;
      _lockedReview = true;
      _draft = {};
      _paper = null;
    });
    try {
      final score = await widget.runtime.directory.submitReviewedLearnerQuiz(
        widget.school,
        widget.access,
        widget.course,
        reviewed,
        cancel: token,
      );
      if (!current()) return;
      setState(() {
        _inFlight = null;
        _review = null;
        _score = score;
      });
    } on QuizSubmitFailure catch (failure) {
      if (!current()) return;
      _failed(failure.issue);
    } catch (_) {
      if (!current()) return;
      _failed(QuizSubmitIssue.unconfirmed);
    }
  }

  void _failed(QuizSubmitIssue issue) {
    setState(() {
      _inFlight = null;
      _writeIssue = issue;
      if (issue != QuizSubmitIssue.unconfirmed &&
          issue != QuizSubmitIssue.notSent) {
        _review = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_inFlight != null) return const _Busy();
    if (_readError case final error?) {
      return _ErrorNotice(
        error,
        retry: () => _read(recover: _lockedReview),
        signOut: widget.runtime.session.signOut,
        unavailableTitle: 'Quiz could not be loaded',
      );
    }
    if (_writeIssue case final issue?) return _failure(issue);
    if (_score case final score?) {
      return _List(
        count: 2,
        item: (_, index) => index == 0
            ? _Heading(widget.quiz.title, 'Saved quiz score')
            : Semantics(
                liveRegion: true,
                child: Text('Score: ${score.score} of ${score.total}'),
              ),
      );
    }
    if (_review case final review?) return _reviewPage(review);
    if (_paper case final paper?) return _paperPage(paper);
    return const _Notice(
      'Quiz not available',
      'Return to the course quiz list.',
    );
  }

  Widget _paperPage(LearnerQuizPaper paper) => _List(
    count: paper.questions.length + 2,
    item: (_, index) {
      if (index == 0) {
        return _Heading(
          paper.title,
          'One answer per question. Nothing is sent until you confirm.',
        );
      }
      if (index == 1) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                'Answered ${_draft.length} of ${paper.questions.length} questions',
              ),
            ),
            FilledButton(
              onPressed: _draft.length == paper.questions.length
                  ? () => _reviewDraft(paper)
                  : null,
              child: const Text('Review quiz answers'),
            ),
          ],
        );
      }
      final question = paper.questions[index - 2];
      return _QuizTextCard(
        question: question,
        children: [
          for (var choice = 0; choice < question.choices.length; choice++)
            Semantics(
              selected: _draft[question] == choice,
              child: OutlinedButton(
                onPressed: () => setState(() => _draft[question] = choice),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    '${_draft[question] == choice ? 'Selected: ' : ''}${question.choices[choice]}',
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );

  Widget _reviewPage(ReviewedQuizSubmission reviewed) => _List(
    count: reviewed.questions.length + 3,
    item: (_, index) {
      if (index == 0) {
        return _Heading(
          _lockedReview
              ? 'Review unchanged quiz answers'
              : 'Review quiz answers',
          reviewed.title,
        );
      }
      if (index == 1) {
        return Text(
          _lockedReview
              ? 'No saved score was visible. You can retry the same submission without changing its answers.'
              : 'This is your one attempt. Check all ${reviewed.questions.length} answers before confirming.',
        );
      }
      if (index == reviewed.questions.length + 2) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FilledButton(
              onPressed: _confirm,
              child: Text(
                _lockedReview
                    ? 'Retry same submission'
                    : 'Confirm quiz submission',
              ),
            ),
            if (!_lockedReview)
              TextButton(
                onPressed: _back,
                child: const Text('Edit my answers'),
              ),
          ],
        );
      }
      final question = reviewed.questions[index - 2];
      return _QuizTextCard(
        question: question,
        children: [Text('Your choice: ${reviewed.selectedChoice(question)}')],
      );
    },
  );

  Widget _failure(QuizSubmitIssue issue) {
    final (title, message) = switch (issue) {
      QuizSubmitIssue.denied => (
        'Access no longer available',
        'The school no longer allows this quiz attempt.',
      ),
      QuizSubmitIssue.signedOut => (
        'Your session is no longer accepted',
        'Sign in again to check for a saved score.',
      ),
      QuizSubmitIssue.stalePaper => (
        'This quiz has changed',
        'No new attempt was confirmed. Return to the quiz list to see what is available.',
      ),
      QuizSubmitIssue.notSent => (
        'Quiz could not be verified',
        'No request was sent. Check for a saved score before deciding whether to retry these answers.',
      ),
      QuizSubmitIssue.priorAttempt => (
        'A quiz attempt may already exist',
        'Check the saved score. Do not begin a second attempt.',
      ),
      QuizSubmitIssue.unconfirmed => (
        'Quiz submission could not be confirmed',
        'The school may have received these answers. Check for a saved score before trying again.',
      ),
    };
    return Semantics(
      liveRegion: true,
      child: _Notice(
        title,
        message,
        actions: [
          if (issue == QuizSubmitIssue.signedOut)
            ('Sign out', widget.runtime.session.signOut)
          else if (issue == QuizSubmitIssue.unconfirmed ||
              issue == QuizSubmitIssue.notSent ||
              issue == QuizSubmitIssue.priorAttempt)
            ('Check saved quiz score', () => _read(recover: true)),
        ],
      ),
    );
  }
}

class _QuizTextCard extends StatelessWidget {
  const _QuizTextCard({required this.question, required this.children});
  final LearnerQuizQuestion question;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Semantics(
            header: true,
            child: Text(
              '${question.position}. ${question.prompt}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          ...children,
        ],
      ),
    ),
  );
}
