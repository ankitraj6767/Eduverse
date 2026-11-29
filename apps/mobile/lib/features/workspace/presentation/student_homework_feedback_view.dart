part of 'workspace_screen.dart';

class _StudentFeedbackPanel extends StatefulWidget {
  const _StudentFeedbackPanel({
    required this.school,
    required this.runtime,
    required this.selection,
    required this.saved,
    required this.onChangedAnswer,
    required this.onAccessLost,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final _StudentWorkSelection selection;
  final StudentHomeworkAnswer saved;
  final ValueChanged<StudentHomeworkAnswer> onChangedAnswer;
  final ValueChanged<DirectoryFailure> onAccessLost;

  @override
  State<_StudentFeedbackPanel> createState() => _StudentFeedbackPanelState();
}

class _StudentFeedbackPanelState extends State<_StudentFeedbackPanel> {
  CancelToken? _request;
  StudentHomeworkFeedback? _feedback;
  bool _checked = false;
  bool _failed = false;

  void _forget() {
    _request?.cancel();
    _request = null;
    _feedback = null;
    _checked = false;
    _failed = false;
  }

  @override
  void didUpdateWidget(covariant _StudentFeedbackPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.saved, widget.saved) ||
        oldWidget.selection != widget.selection ||
        oldWidget.school.id != widget.school.id ||
        oldWidget.runtime != widget.runtime) {
      _forget();
    }
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  Future<void> _check() async {
    if (_request != null) return;
    final session = widget.runtime.session;
    final generation = session.generation;
    final epoch = session.protectedReadEpoch;
    final saved = widget.saved;
    final (student, task) = widget.selection;
    final directory = widget.runtime.directory;
    final school = widget.school;
    final request = CancelToken();
    bool current() =>
        mounted &&
        identical(request, _request) &&
        identical(saved, widget.saved) &&
        !request.isCancelled &&
        session.phase == SessionPhase.signedIn &&
        session.generation == generation &&
        session.protectedReadEpoch == epoch &&
        !session.protectedReadsSuspended;
    setState(() {
      _request = request;
      _feedback = null;
      _checked = false;
      _failed = false;
    });
    try {
      final result = await readBoundHomeworkFeedback(
        shown: saved,
        stamp: (answer) => (
          revision: answer.revision,
          answer: answer.answer,
          submittedAt: answer.submittedAt,
        ),
        readAnswer: () =>
            directory.myHomeworkAnswer(school, student, task, cancel: request),
        readFeedback: (answer) => directory.myHomeworkFeedback(
          school,
          student,
          task,
          answer,
          cancel: request,
        ),
        isCurrent: current,
      );
      if (result == null || !current()) return;
      if (result.changedAnswer case final latest?) {
        setState(_forget);
        widget.onChangedAnswer(latest);
        return;
      }
      setState(() {
        _request = null;
        _feedback = result.feedback;
        _checked = true;
      });
    } catch (error) {
      if (error is! DirectoryFailure &&
          error is! HomeworkFeedbackSubmissionInconsistent) {
        rethrow;
      }
      if (!current()) return;
      if (error is DirectoryFailure &&
          (error.kind == DirectoryFailureKind.forbidden ||
              error.kind == DirectoryFailureKind.signInRequired)) {
        setState(_forget);
        widget.onAccessLost(error);
        return;
      }
      setState(() {
        _request = null;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final feedback = _feedback;
    final busy = _request != null;
    return Column(
      spacing: 8,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Released feedback',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        if (busy)
          const LinearProgressIndicator(semanticsLabel: 'Checking feedback')
        else
          OutlinedButton(
            onPressed: _check,
            child: Text(
              _checked || _failed ? 'Refresh feedback' : 'Check feedback',
            ),
          ),
        if (_failed)
          Semantics(
            liveRegion: true,
            child: const Text('Feedback could not be verified. Try again.'),
          )
        else if (_checked && feedback == null)
          Semantics(
            liveRegion: true,
            child: const Text(
              'No released feedback is available for this submission.',
            ),
          )
        else if (feedback != null)
          Semantics(
            liveRegion: true,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Text(
                      'Score: ${feedback.score} out of ${feedback.maxScore}',
                    ),
                    Text(
                      'Graded date (device time): '
                      '${MaterialLocalizations.of(context).formatFullDate(feedback.gradedAt.toLocal())}',
                    ),
                    if (feedback.comment.trim().isNotEmpty)
                      Text(feedback.comment),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
