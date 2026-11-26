part of 'workspace_screen.dart';

class _LearningCourseDetailView extends StatefulWidget {
  const _LearningCourseDetailView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.child,
    required this.course,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final LearningAccess access;
  final LearningChild? child;
  final PublishedLearningCourse course;

  @override
  State<_LearningCourseDetailView> createState() =>
      _LearningCourseDetailViewState();
}

class _LearningCourseDetailViewState extends State<_LearningCourseDetailView> {
  CancelToken? _save;
  bool _showQuizzes = false;
  final _quizzes = GlobalKey<_CourseQuizzesViewState>();

  bool _closeQuizzes() {
    if (!_showQuizzes) return false;
    if (_quizzes.currentState?._back() ?? false) return true;
    setState(() => _showQuizzes = false);
    return true;
  }

  int _readCycle = 0;
  LearningCompletionIssue? _error;

  @override
  void dispose() {
    _save?.cancel();
    super.dispose();
  }

  void _refresh() => setState(() {
    _error = null;
    _readCycle++;
  });

  Future<void> _markComplete(
    LearningCourseDetail detail,
    PublishedLearningLesson lesson,
  ) async {
    if (widget.child != null || _save != null || _error != null) return;
    final session = widget.runtime.session;
    final epoch = session.protectedReadEpoch;
    final generation = session.generation;
    final token = CancelToken();
    setState(() => _save = token);
    bool active() =>
        mounted &&
        identical(token, _save) &&
        !token.isCancelled &&
        session.generation == generation &&
        session.protectedReadEpoch == epoch &&
        !session.protectedReadsSuspended;
    try {
      await widget.runtime.directory.completeLearningLesson(
        widget.school,
        widget.access,
        detail,
        lesson,
        cancel: token,
      );
      if (!active()) return;
      _save = null;
      // A successful mutation does not edit local progress. Re-read the
      // released course and the school’s authoritative completion snapshot.
      _refresh();
    } on LearningCompletionFailure catch (failure) {
      if (!active()) return;
      setState(() {
        _save = null;
        _error = failure.issue;
      });
    } catch (_) {
      if (!active()) return;
      setState(() {
        _save = null;
        _error = LearningCompletionIssue.unconfirmed;
      });
    }
  }

  Widget _saveFailure(LearningCompletionIssue issue) {
    final (String title, String message) = switch (issue) {
      LearningCompletionIssue.denied => (
        'Access no longer available',
        'The school no longer allows completion for this lesson.',
      ),
      LearningCompletionIssue.signedOut => (
        'Your session is no longer accepted',
        'Sign in again to see course progress.',
      ),
      LearningCompletionIssue.preflightUnavailable => (
        'Lesson access could not be verified',
        'No completion was sent. Refresh the course to check access.',
      ),
      LearningCompletionIssue.unconfirmed => (
        'Lesson completion could not be confirmed',
        'Refresh the course to check the school’s records before trying again.',
      ),
    };
    return Semantics(
      liveRegion: true,
      child: _Notice(
        title,
        message,
        actions: [
          if (issue == LearningCompletionIssue.signedOut)
            ('Sign out', widget.runtime.session.signOut)
          else
            ('Refresh course', _refresh),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_showQuizzes) {
      return _CourseQuizzesView(
        key: _quizzes,
        school: widget.school,
        runtime: widget.runtime,
        access: widget.access,
        course: widget.course,
        child: widget.child,
      );
    }
    if (_save != null) return const _Busy();
    if (_error case final issue?) return _saveFailure(issue);
    final runtime = widget.runtime;
    return KeyedSubtree(
      key: ValueKey(_readCycle),
      child: _WorkspacePager<(LearningCourseDetail, LearningProgress), Never>(
        load: (_, cancel) async {
          final detail = await runtime.directory.learningCourseDetail(
            widget.school,
            widget.access,
            widget.course,
            child: widget.child,
            cancel: cancel,
          );
          final progress = await runtime.directory.learningProgress(
            widget.school,
            widget.access,
            detail,
            child: widget.child,
            cancel: cancel,
          );
          return (detail, progress);
        },
        signOut: runtime.session.signOut,
        errorTitle: 'Course lessons and progress could not be loaded',
        content: (data, page, first, _) {
          final (detail, progress) = data;
          return _List(
            count: detail.lessons.length + 5,
            item: (context, index) {
              if (index == 0) {
                final name = detail.verifiedChildName;
                final subject = detail.course.subjectLabel;
                return _Heading(
                  detail.course.title,
                  name == null ? subject : '$subject · $name',
                );
              }
              if (index == 1) {
                return _WorkspacePageStart(
                  page: page,
                  first: first,
                  label: 'Refresh course',
                );
              }
              if (index == 2) {
                return Semantics(
                  liveRegion: true,
                  child: Text(
                    '${progress.completedCount} of ${progress.lessonCount} lessons completed',
                  ),
                );
              }
              if (index == 3) {
                return Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(detail.course.summary),
                );
              }
              if (index == 4) {
                return Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton(
                    onPressed: () => setState(() => _showQuizzes = true),
                    child: Text(
                      widget.child == null
                          ? 'View course quizzes'
                          : 'View quiz scores',
                    ),
                  ),
                );
              }
              final lesson = detail.lessons[index - 5];
              final completedOn = progress.completedOn(lesson);
              final status = completedOn == null
                  ? 'Not completed'
                  : 'Completed: ${MaterialLocalizations.of(context).formatFullDate(completedOn)} (school date)';
              return Card(
                child: ExpansionTile(
                  title: Text('Lesson ${lesson.position}: ${lesson.title}'),
                  subtitle: Text(status),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  childrenPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(lesson.body),
                    ),
                    if (completedOn == null && widget.child == null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: OutlinedButton(
                          onPressed: () => _markComplete(detail, lesson),
                          child: const Text('Mark lesson complete'),
                        ),
                      ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
