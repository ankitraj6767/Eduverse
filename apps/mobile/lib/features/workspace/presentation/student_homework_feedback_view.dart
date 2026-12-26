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
  StudentHomeworkFeedbackRead? _owner;
  Timer? _expiryTimer;
  StudentHomeworkFeedback? _feedback;
  bool _busy = false, _checked = false, _failed = false;

  void _forget() {
    _expiryTimer?.cancel();
    _expiryTimer = null;
    final owner = _owner;
    _owner = null;
    owner?.forget();
    _feedback = null;
    _busy = false;
    _checked = false;
    _failed = false;
  }

  bool _watchOwner() {
    final owner = _owner;
    if (owner == null || owner.current) {
      return false;
    }
    _forget();
    _failed = true;
    return true;
  }

  @override
  void didUpdateWidget(covariant _StudentFeedbackPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.saved, widget.saved) ||
        oldWidget.selection != widget.selection ||
        !identical(oldWidget.school, widget.school) ||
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
    if (_busy) {
      return;
    }
    _forget();
    final saved = widget.saved;
    final selection = widget.selection;
    final (student, task) = selection;
    final runtime = widget.runtime;
    final directory = runtime.directory;
    final school = widget.school;
    late final StudentHomeworkFeedbackRead owner;
    try {
      owner = directory.prepareStudentHomeworkFeedbackRead(
        school, student, task, saved, onRetired: () {
          if (!mounted || !identical(_owner, owner)) {
            return;
          }
          // Forget immediately. Schedule the redraw outside the synchronous
          // session cleanup/build stack, only for this still-current owner.
          _feedback = null;
          _checked = false;
          _busy = false;
          _failed = true;
          unawaited(Future<void>.microtask(() {
            if (mounted && identical(_owner, owner)) {
              setState(() { _watchOwner(); });
            }
          }));
        });
    } on DirectoryFailure catch (error) {
      setState(_forget);
      widget.onAccessLost(error);
      return;
    }
    bool current() => mounted && identical(owner, _owner) &&
        identical(saved, widget.saved) && selection == widget.selection &&
        identical(runtime, widget.runtime) && identical(school, widget.school) && owner.current;
    setState(() {
      _owner = owner;
      _busy = true;
      _feedback = null;
      _checked = false;
      _failed = false;
    });
    _expiryTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted && _watchOwner()) {
        setState(() {});
      }
    });
    try {
      await directory.startStudentHomeworkFeedbackRead(school, owner);
      final result = await readBoundHomeworkFeedback(
        shown: saved,
        stamp: (answer) => (
          revision: answer.revision,
          answer: answer.answer,
          submittedAt: answer.submittedAt,
        ),
        readAnswer: () => directory.readStudentFeedbackOwnerAnswer(school, owner),
        readFeedback: (answer) => directory.readStudentFeedbackOwnerGrade(school, owner, answer),
        isCurrent: current,
      );
      if (result == null || !current()) {
        return;
      }
      if (result.changedAnswer case final latest?) {
        setState(_forget);
        widget.onChangedAnswer(latest);
        return;
      }
      setState(() {
        _busy = false;
        _feedback = result.feedback;
        _checked = true;
      });
    } catch (error) {
      if (error is! DirectoryFailure &&
          error is! HomeworkFeedbackSubmissionInconsistent) {
        rethrow;
      }
      if (!current()) {
        return;
      }
      if (error is DirectoryFailure &&
          (error.kind == DirectoryFailureKind.forbidden ||
              error.kind == DirectoryFailureKind.signInRequired)) {
        setState(_forget);
        widget.onAccessLost(error);
        return;
      }
      setState(() {
        _forget();
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    _watchOwner();
    final feedback = _feedback;
    final busy = _busy;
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
