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
  bool _showOwnCourseExams = false;
  OwnCourseExam? _ownCourseExamSelection;
  ({OwnCourseExamSchedule schedule, OwnCourseExam exam})? _ownCourseResult;
  final _quizzes = GlobalKey<_CourseQuizzesViewState>();

  bool _closeQuizzes() {
    if (!_showQuizzes) return false;
    if (_quizzes.currentState?._back() ?? false) return true;
    setState(() => _showQuizzes = false);
    return true;
  }

  int _readCycle = 0;
  bool _readOwnLessonsOnly = false;
  int? _focusedPublishedPosition;
  bool _findingNextLesson = false;
  LearningCompletionIssue? _error;

  @override
  void didUpdateWidget(covariant _LearningCourseDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.school, widget.school) ||
        !identical(oldWidget.runtime, widget.runtime) ||
        !identical(oldWidget.access, widget.access) ||
        !identical(oldWidget.child, widget.child) ||
        !identical(oldWidget.course, widget.course)) {
      _ownCourseExamSelection = null;
      _ownCourseResult = null;
      _showOwnCourseExams = false;
    }
  }

  @override
  void dispose() {
    _save?.cancel();
    super.dispose();
  }

  void _refresh() => setState(() {
    _error = null;
    _readCycle++;
  });

  void _setReadMode({required bool lessonsOnly}) => setState(() {
    _readOwnLessonsOnly = lessonsOnly;
    _focusedPublishedPosition = null;
    _readCycle++;
  });

  bool _backInsideCourse() {
    if (_showOwnCourseExams) {
      if (_ownCourseResult != null) {
        setState(() => _ownCourseResult = null);
        return true;
      }
      if (_ownCourseExamSelection != null) {
        setState(() => _ownCourseExamSelection = null);
        return true;
      }
      setState(() {
        _showOwnCourseExams = false;
        _readCycle++;
      });
      return true;
    }
    if (_findingNextLesson) {
      setState(() {
        _findingNextLesson = false;
        _readCycle++;
      });
      return true;
    }
    if (_focusedPublishedPosition == null) return _closeQuizzes();
    setState(() {
      _focusedPublishedPosition = null;
      _readCycle++;
    });
    return true;
  }

  void _focusPublishedLesson(int position) {
    if (widget.child != null || position < 1) return;
    setState(() {
      _focusedPublishedPosition = position;
      _readCycle++;
    });
  }

  void _findNextLesson() {
    if (widget.child != null || _readOwnLessonsOnly) return;
    setState(() {
      _findingNextLesson = true;
      _readCycle++;
    });
  }

  Widget _ownCourseResultReader(
    ({OwnCourseExamSchedule schedule, OwnCourseExam exam}) selected,
  ) {
    final runtime = widget.runtime;
    return _WorkspacePager<
      ({bool verified, ReleasedExamResult? result}),
      Never
    >(
      key: ValueKey((widget.school.id, widget.course, selected)),
      load: (_, cancel) async {
        try {
          return (
            verified: true,
            result: await runtime.directory.readOwnCourseExamResult(
              widget.school,
              widget.access,
              widget.course,
              selected.schedule,
              selected.exam,
              cancel: cancel,
            ),
          );
        } on DirectoryFailure catch (failure) {
          if (failure.kind == DirectoryFailureKind.signInRequired) rethrow;
          return (verified: false, result: null);
        }
      },
      signOut: runtime.session.signOut,
      errorTitle: 'Released result could not be checked',
      content: (data, _, retry, _) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _Heading(
            'Released result for this course exam',
            widget.school.displayName,
            announceTitle: true,
          ),
          if (data.verified && data.result != null) ...[
            Text(selected.exam.title),
            _ReleasedExamDetails(data.result),
          ] else
            Semantics(
              liveRegion: true,
              child: Text(
                data.verified
                    ? 'No released result was available when checked.'
                    : 'The released result could not be verified. '
                          'No result is shown.',
              ),
            ),
          const Text(
            'This check is limited to the current course schedule. '
            'Use the Exam calendar for older releases.',
          ),
          OutlinedButton(
            onPressed: retry,
            child: const Text('Check this exact result again'),
          ),
          OutlinedButton(
            onPressed: _backInsideCourse,
            child: const Text('Back to the selected exam schedule'),
          ),
        ],
      ),
    );
  }

  Widget _ownCourseExamReader() {
    final runtime = widget.runtime;
    final selection = _ownCourseExamSelection;
    return _WorkspacePager<({OwnCourseExamSchedule? schedule}), Never>(
      key: ValueKey((widget.school.id, widget.course, selection)),
      load: (_, cancel) async {
        try {
          return (
            schedule: await runtime.directory.ownCourseExamSchedule(
              widget.school,
              widget.access,
              widget.course,
              cancel: cancel,
            ),
          );
        } on DirectoryFailure catch (failure) {
          if (failure.kind == DirectoryFailureKind.signInRequired) rethrow;
          // Access loss, an incomplete response and an unavailable selection
          // never become a confirmed empty schedule or stale exam details.
          return (schedule: null);
        }
      },
      signOut: runtime.session.signOut,
      errorTitle: 'Published examinations could not be loaded',
      content: (data, _, retry, _) {
        final schedule = data.schedule;
        if (selection != null) {
          final exam = schedule?.currentMatchFor(selection);
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _Heading(
                'Selected exam schedule check',
                widget.school.displayName,
                announceTitle: true,
              ),
              if (schedule != null && exam != null) ...[
                Text(exam.title),
                Text('${exam.examOn} · ${exam.startsAt}–${exam.endsAt}'),
                const Text(
                  'This exam is shown in the current published schedule. '
                  'Times are local to the school.',
                ),
                OutlinedButton(
                  onPressed: () => setState(() {
                    _ownCourseResult = (schedule: schedule, exam: exam);
                  }),
                  child: const Text('Check my released result for this exam'),
                ),
              ] else
                Semantics(
                  liveRegion: true,
                  child: Text(
                    schedule == null
                        ? 'The selected exam could not be verified. '
                              'No exam details are shown.'
                        : schedule.truncated
                        ? 'This exam is not shown among the first 30 published '
                              'examinations returned for this course. '
                              'This does not confirm cancellation.'
                        : 'This exam is not shown in the current published '
                              'schedule for this course. '
                              'This does not confirm cancellation.',
                  ),
                ),
              OutlinedButton(
                onPressed: retry,
                child: const Text('Check this exact exam again'),
              ),
              OutlinedButton(
                onPressed: _backInsideCourse,
                child: const Text('Back to this course’s published exams'),
              ),
            ],
          );
        }
        if (schedule == null) {
          return Semantics(
            liveRegion: true,
            child: _Notice(
              'Published examinations could not be verified',
              'Try the same course again or return to the course.',
              actions: [
                ('Retry published examinations', retry),
                ('Back to course', _backInsideCourse),
              ],
            ),
          );
        }
        return _List(
          count: schedule.exams.length + 3,
          item: (context, index) {
            if (index == 0) {
              return _Heading(
                'Published examinations for this class and subject',
                '${widget.school.displayName} · ${widget.course.subjectLabel}',
                announceTitle: true,
              );
            }
            if (index == 1) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'From ${schedule.fromSchoolDay} (school date). '
                    'Times are local to the school. '
                    'This does not confirm exam attendance or results.',
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: retry,
                        child: const Text('Refresh published examinations'),
                      ),
                      OutlinedButton(
                        onPressed: _backInsideCourse,
                        child: const Text('Back to course'),
                      ),
                    ],
                  ),
                ],
              );
            }
            if (index == schedule.exams.length + 2) {
              return Semantics(
                liveRegion: true,
                child: Text(
                  schedule.truncated
                      ? 'Only the first 30 published entries are shown.'
                      : schedule.exams.isEmpty
                      ? 'No published examinations were returned in this schedule.'
                      : 'End of schedule',
                ),
              );
            }
            final exam = schedule.exams[index - 2];
            return Card(
              child: ListTile(
                title: Text(exam.title),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${exam.examOn} · ${exam.startsAt}–${exam.endsAt}'),
                    OutlinedButton(
                      onPressed: () =>
                          setState(() => _ownCourseExamSelection = exam),
                      child: Text(
                        'Check published exam ${index - 1}: ${exam.title}, '
                        '${exam.examOn}, ${exam.startsAt}–${exam.endsAt}',
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _nextLessonReader() {
    final runtime = widget.runtime;
    return Column(
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            onPressed: _backInsideCourse,
            child: const Text('Back to course progress'),
          ),
        ),
        Expanded(
          child: _WorkspacePager<({PublishedLearningLesson? lesson}), Never>(
            load: (_, cancel) async => (
              lesson: await runtime.directory.firstUnmarkedLearningLesson(
                widget.school,
                widget.access,
                widget.course,
                cancel: cancel,
              ),
            ),
            signOut: runtime.session.signOut,
            errorTitle: 'Next lesson could not be verified',
            content: (data, _, _, _) {
              final lesson = data.lesson;
              if (lesson == null) {
                return const _Notice(
                  'All lessons are marked complete',
                  'The school has recorded a completion mark for every lesson in this course.',
                );
              }
              return _List(
                count: 2,
                item: (context, index) => index == 0
                    ? _Heading(
                        'Lesson ${lesson.position}: ${lesson.title}',
                        'First lesson not marked complete. Reading does not change completion.',
                        announceTitle: true,
                      )
                    : Padding(
                        padding: const EdgeInsets.all(10),
                        child: Text(lesson.body),
                      ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _publishedLessonReader(int position) {
    final runtime = widget.runtime;
    final backLabel = _readOwnLessonsOnly
        ? 'Back to published lessons'
        : 'Back to course progress';
    return KeyedSubtree(
      key: ValueKey(_readCycle),
      child: _WorkspacePager<(PublishedLearningLesson?, int?, int?), Never>(
        load: (_, cancel) async {
          // The exact release is immutable. Reauthorize on each deliberate
          // navigation, then give the reader one body and only neighbor positions.
          final detail = await runtime.directory.learningCourseDetail(
            widget.school,
            widget.access,
            widget.course,
            cancel: cancel,
            readOwnLessonsOnly: true,
          );
          if (position < 1 || position > detail.lessons.length) {
            return (null, null, null);
          }
          return (
            detail.lessons[position - 1],
            position > 1 ? position - 1 : null,
            position < detail.lessons.length ? position + 1 : null,
          );
        },
        signOut: runtime.session.signOut,
        errorTitle: 'Published lesson could not be verified',
        content: (data, _, _, _) {
          final (lesson, previous, next) = data;
          if (lesson == null) {
            return _Notice(
              'Published lesson could not be verified',
              'Return to the lessons to check what the school has published.',
              actions: [(backLabel, _backInsideCourse)],
            );
          }
          return _List(
            count: 3,
            item: (context, index) {
              if (index == 0) {
                return _Heading(
                  'Lesson ${lesson.position}: ${lesson.title}',
                  _readOwnLessonsOnly
                      ? 'Read-only lesson. Completion status is unknown.'
                      : 'Read-only lesson. Reading does not change completion.',
                  announceTitle: true,
                );
              }
              if (index == 1) {
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: _backInsideCourse,
                      child: Text(backLabel),
                    ),
                    if (previous != null)
                      OutlinedButton(
                        onPressed: () => _focusPublishedLesson(previous),
                        child: const Text('Previous lesson'),
                      ),
                    if (next != null)
                      OutlinedButton(
                        onPressed: () => _focusPublishedLesson(next),
                        child: const Text('Next lesson'),
                      ),
                  ],
                );
              }
              return Padding(
                padding: const EdgeInsets.all(10),
                child: Text(lesson.body),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _markComplete(
    LearningCourseDetail detail,
    PublishedLearningLesson lesson,
  ) async {
    if (widget.child != null ||
        _readOwnLessonsOnly ||
        _save != null ||
        _error != null) {
      return;
    }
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
    if (_showOwnCourseExams && widget.child == null) {
      final selected = _ownCourseResult;
      return selected == null
          ? _ownCourseExamReader()
          : _ownCourseResultReader(selected);
    }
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
    if (widget.child == null && _findingNextLesson) return _nextLessonReader();
    final position = _focusedPublishedPosition;
    if (widget.child == null && position != null) {
      return _publishedLessonReader(position);
    }
    final runtime = widget.runtime;
    final lessonsOnly = _readOwnLessonsOnly;
    final session = runtime.session;
    return KeyedSubtree(
      key: ValueKey(_readCycle),
      child: _WorkspacePager<(LearningCourseDetail?, LearningProgress?), Never>(
        load: (_, cancel) async {
          final epoch = session.protectedReadEpoch;
          final generation = session.generation;
          final detail = await runtime.directory.learningCourseDetail(
            widget.school,
            widget.access,
            widget.course,
            child: widget.child,
            cancel: cancel,
            readOwnLessonsOnly: lessonsOnly,
          );
          if (lessonsOnly) return (detail, null);
          try {
            final progress = await runtime.directory.learningProgress(
              widget.school,
              widget.access,
              detail,
              child: widget.child,
              cancel: cancel,
            );
            return (detail, progress);
          } on DirectoryFailure catch (failure) {
            if (widget.child != null ||
                failure.kind != DirectoryFailureKind.unavailable ||
                cancel.isCancelled ||
                session.generation != generation ||
                session.protectedReadEpoch != epoch ||
                session.protectedReadsSuspended) {
              rethrow;
            }
            // Do not keep the first read's private lesson body for recovery.
            return (null, null);
          }
        },
        signOut: runtime.session.signOut,
        errorTitle: lessonsOnly
            ? 'Published lessons could not be verified'
            : 'Course lessons and progress could not be loaded',
        content: (data, page, first, _) {
          final (detail, progress) = data;
          if (detail == null) {
            return _Notice(
              'Course progress is unavailable',
              'Read the currently published lessons without viewing or changing progress.',
              actions: [
                (
                  'Read published lessons',
                  () => _setReadMode(lessonsOnly: true),
                ),
                ('Retry course progress', first),
              ],
            );
          }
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
                  label: lessonsOnly
                      ? 'Refresh published lessons'
                      : 'Refresh course',
                );
              }
              if (index == 2) {
                return Semantics(
                  liveRegion: true,
                  child: Text(
                    progress == null
                        ? 'Read-only lessons. Completion status is unknown.'
                        : '${progress.completedCount} of ${progress.lessonCount} lessons completed',
                  ),
                );
              }
              if (index == 3) {
                return Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(detail.course.summary),
                );
              }
              if (index == 4 && widget.child == null) {
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (lessonsOnly)
                      OutlinedButton(
                        onPressed: () => _setReadMode(lessonsOnly: false),
                        child: const Text('Return to course progress'),
                      )
                    else ...[
                      OutlinedButton(
                        onPressed: _findNextLesson,
                        child: const Text('Find next lesson'),
                      ),
                      OutlinedButton(
                        onPressed: () => setState(() => _showQuizzes = true),
                        child: const Text('View course quizzes'),
                      ),
                    ],
                    OutlinedButton(
                      onPressed: () =>
                          setState(() => _showOwnCourseExams = true),
                      child: const Text('Check class and subject exams'),
                    ),
                  ],
                );
              }
              if (index == 4) {
                return Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton(
                    onPressed: lessonsOnly
                        ? () => _setReadMode(lessonsOnly: false)
                        : () => setState(() => _showQuizzes = true),
                    child: Text(
                      lessonsOnly
                          ? 'Return to course progress'
                          : widget.child == null
                          ? 'View course quizzes'
                          : 'View quiz scores',
                    ),
                  ),
                );
              }
              final lesson = detail.lessons[index - 5];
              final completedOn = progress?.completedOn(lesson);
              final status = progress == null
                  ? null
                  : completedOn == null
                  ? 'Not completed'
                  : 'Completed: ${MaterialLocalizations.of(context).formatFullDate(completedOn)} (school date)';
              return Card(
                child: ExpansionTile(
                  title: Text('Lesson ${lesson.position}: ${lesson.title}'),
                  subtitle: status == null ? null : Text(status),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  childrenPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  children: [
                    if (widget.child == null)
                      OutlinedButton(
                        onPressed: () => _focusPublishedLesson(lesson.position),
                        child: const Text('Open focused lesson reader'),
                      ),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(lesson.body),
                    ),
                    if (progress != null &&
                        completedOn == null &&
                        widget.child == null)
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
