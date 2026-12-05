part of 'workspace_screen.dart';

typedef _StudentWorkSelection = (MyStudentAccess, StudentHomework);
typedef _StudentHomeworkReturnPage = ({
  StudentHomeworkCursor after,
  int page,
  String schoolId,
  int account,
  int epoch,
});
typedef _VerifiedHomeworkPage = ({
  MyStudentAccess student,
  StudentHomeworkPage result,
  StudentHomeworkCursor? after,
  int account,
  int epoch,
});

class _StudentHomeworkView extends StatelessWidget {
  const _StudentHomeworkView({
    required this.school,
    required this.runtime,
    required this.returnPage,
    required this.openRegularPeriods,
    required this.select,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final _StudentHomeworkReturnPage? returnPage;
  final void Function(int account, int epoch) openRegularPeriods;
  final void Function(_StudentWorkSelection, _StudentHomeworkReturnPage?)
  select;

  bool _scopeCurrent(int account, int epoch) {
    final session = runtime.session;
    return session.phase == SessionPhase.signedIn &&
        session.generation == account &&
        session.protectedReadEpoch == epoch &&
        !session.protectedReadsSuspended;
  }

  bool _positionCurrent(_StudentHomeworkReturnPage position) =>
      position.schoolId == school.id &&
      _scopeCurrent(position.account, position.epoch);

  Future<_VerifiedHomeworkPage> _load(
    StudentHomeworkCursor? after,
    CancelToken cancel,
  ) async {
    final session = runtime.session;
    final account = session.generation;
    final epoch = session.protectedReadEpoch;
    final returning = returnPage;
    if (!_scopeCurrent(account, epoch) ||
        (after != null && returning != null && !_positionCurrent(returning))) {
      throw const DirectoryFailure(DirectoryFailureKind.forbidden);
    }
    final student = await runtime.directory.proveLearnerDayTimetableAccess(
      school,
      cancel: cancel,
    );
    final page = await runtime.directory.myStudentHomework(
      school,
      student,
      after: after,
      cancel: cancel,
    );
    if (!_scopeCurrent(account, epoch) || cancel.isCancelled) {
      throw const DirectoryFailure(DirectoryFailureKind.forbidden);
    }
    return (
      student: student,
      result: page,
      after: after,
      account: account,
      epoch: epoch,
    );
  }

  @override
  Widget build(BuildContext context) {
    final returning = returnPage;
    if (returning != null && !_positionCurrent(returning)) {
      return const _Notice(
        'Homework page could not be verified',
        'Return to school tools and reopen My homework to start a new check.',
      );
    }
    return _pager(returning);
  }

  Widget _pager(_StudentHomeworkReturnPage? returning) =>
      _WorkspacePager<_VerifiedHomeworkPage, StudentHomeworkCursor>(
        initialPosition: returning == null
            ? null
            : (after: returning.after, page: returning.page),
        load: _load,
        signOut: runtime.session.signOut,
        errorTitle: 'Student homework could not be loaded',
        content: (data, page, first, next) {
          final (:student, :result, :after, :account, :epoch) = data;
          final origin = after == null
              ? null
              : (
                  after: after,
                  page: page,
                  schoolId: school.id,
                  account: account,
                  epoch: epoch,
                );
          return _List(
            count: result.tasks.length + 4,
            item: (context, index) {
              if (index == 0) {
                return _Heading(
                  'My homework',
                  '${student.displayName} · ${school.displayName}',
                );
              }
              if (index == 1) {
                return _WorkspacePageStart(
                  page: page,
                  first: first,
                  label: 'Refresh my homework',
                );
              }
              if (index == 2) {
                if (!_scopeCurrent(account, epoch)) {
                  return const SizedBox.shrink();
                }
                return LearnerDayTimetableEntry(
                  key: ValueKey((school.id, account, epoch)),
                  school: school,
                  runtime: runtime,
                  open: () {
                    if (_scopeCurrent(account, epoch)) {
                      openRegularPeriods(account, epoch);
                    }
                  },
                );
              }
              if (index == result.tasks.length + 3) {
                return _WorkspacePageEnd(
                  page: page,
                  empty: result.tasks.isEmpty
                      ? (page == 1
                            ? 'No published homework is assigned to you.'
                            : 'No more homework was found.')
                      : null,
                  onNext: result.next == null ? null : () => next(result.next!),
                );
              }
              final task = result.tasks[index - 3];
              final info = task.assignment;
              final due = MaterialLocalizations.of(
                context,
              ).formatFullDate(info.dueOn);
              return Card(
                child: ListTile(
                  title: Text(info.title),
                  subtitle: Text(
                    '${info.subjectLabel} · School due date: $due\n'
                    '${task.wasSubmitted ? 'Submitted' : 'Not submitted'}',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    if (_scopeCurrent(account, epoch)) {
                      select((student, task), origin);
                    }
                  },
                ),
              );
            },
          );
        },
      );
}

class _StudentHomeworkSubmissionView extends StatefulWidget {
  const _StudentHomeworkSubmissionView({
    required this.school,
    required this.runtime,
    required this.selection,
    required this.returnToTasks,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final _StudentWorkSelection selection;
  final VoidCallback returnToTasks;

  @override
  State<_StudentHomeworkSubmissionView> createState() =>
      _StudentHomeworkSubmissionViewState();
}

class _StudentHomeworkSubmissionViewState
    extends State<_StudentHomeworkSubmissionView> {
  final _draft = TextEditingController();
  final _form = GlobalKey<FormState>();
  final _feedbackPanel = GlobalKey<_StudentFeedbackPanelState>();
  late final AppLifecycleListener _lifecycle;
  late final int _generation;
  late final int _epoch;
  CancelToken? _request;
  StudentHomeworkAnswer? _saved;
  Object? _readError;
  String? _status;
  bool _locked = false;
  bool _editing = false;
  bool _confirming = false;
  bool _deadline = false;
  bool _unconfirmed = false;
  bool _verifiedRecordedAnswer = false;
  bool? _recordedOnCheck;

  WorkspaceSession get _session => widget.runtime.session;

  @override
  void initState() {
    super.initState();
    _generation = _session.generation;
    _epoch = _session.protectedReadEpoch;
    _session.addListener(_onSession);
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed) _forget();
      },
    );
    if (widget.selection.$2.wasSubmitted) _read();
  }

  void _onSession() {
    if (!_sameSession) _forget();
  }

  bool get _sameSession =>
      _session.phase == SessionPhase.signedIn &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch &&
      !_session.protectedReadsSuspended;

  bool _current(CancelToken token) =>
      mounted &&
      !_locked &&
      _sameSession &&
      identical(token, _request) &&
      !token.isCancelled;

  bool get _mayWrite =>
      !_locked &&
      _sameSession &&
      _request == null &&
      _readError == null &&
      !_deadline &&
      !_unconfirmed &&
      _recordedOnCheck != true &&
      (_saved?.canReplace ?? !widget.selection.$2.wasSubmitted);

  bool get _mayCheckCurrentStatus =>
      !_locked &&
      _sameSession &&
      _request == null &&
      _readError == null &&
      !_editing &&
      !_deadline &&
      !_unconfirmed &&
      !widget.selection.$2.wasSubmitted &&
      _saved == null &&
      _recordedOnCheck != true;

  Future<void> _checkCurrentStatus() async {
    if (!_mayCheckCurrentStatus) return;
    final (student, task) = widget.selection;
    final request = CancelToken();
    setState(() => _request = request);
    try {
      final recorded = await widget.runtime.directory
          .recheckOwnHomeworkRecordedStatus(
            widget.school,
            student,
            task,
            cancel: request,
          );
      if (!_current(request)) return;
      setState(() {
        _request = null;
        _recordedOnCheck = recorded;
      });
    } on DirectoryFailure catch (error) {
      if (!_current(request)) return;
      setState(() {
        _request = null;
        _readError = error;
      });
    }
  }

  void _forget() {
    _locked = true;
    _feedbackPanel.currentState?._forget();
    _request?.cancel();
    _request = null;
    _saved = null;
    _recordedOnCheck = null;
    _draft.clear();
  }

  @override
  void dispose() {
    _session.removeListener(_onSession);
    _lifecycle.dispose();
    _request?.cancel();
    _draft.dispose();
    super.dispose();
  }

  Future<void> _read({bool conflict = false}) async {
    final (student, task) = widget.selection;
    _request?.cancel();
    final request = CancelToken();
    setState(() {
      _readError = null;
      _saved = null;
      _request = request;
    });
    try {
      final answer = await widget.runtime.directory.myHomeworkAnswer(
        widget.school,
        student,
        task,
        cancel: request,
      );
      if (!_current(request)) return;
      setState(() {
        _saved = answer;
        _request = null;
        if (conflict) {
          _status =
              'The answer changed elsewhere. The latest submitted answer is shown below. Nothing was sent again.';
        }
      });
    } catch (error) {
      if (!_current(request)) return;
      setState(() {
        _readError = error;
        _request = null;
      });
    }
  }

  Future<void> _checkRecordedAnswer() async {
    if (!_unconfirmed ||
        _verifiedRecordedAnswer ||
        _locked ||
        !_sameSession ||
        _request != null ||
        _readError != null) {
      return;
    }
    final (student, task) = widget.selection;
    final request = CancelToken();
    setState(() {
      _request = request;
      _status = null;
    });
    try {
      final found = await verifyUnconfirmedHomeworkPresence(
        isCurrent: () => _current(request),
        readExactAnswer: () async {
          await widget.runtime.directory.myHomeworkAnswer(
            widget.school,
            student,
            task,
            cancel: request,
          );
        },
      );
      if (!found || !_current(request)) return;
      setState(() {
        _request = null;
        _verifiedRecordedAnswer = true;
        _status =
            'The school has a recorded answer. This does not confirm which attempt was saved. Return to My homework to review it.';
      });
    } catch (error) {
      if (!_current(request)) return;
      setState(() {
        _request = null;
        if (error is DirectoryFailure &&
            (error.kind == DirectoryFailureKind.forbidden ||
                error.kind == DirectoryFailureKind.signInRequired)) {
          _readError = error;
        } else {
          _status =
              'A recorded answer could not be verified. Nothing was sent again.';
        }
      });
    }
  }

  void _openEditor() {
    if (!_mayWrite) return;
    _feedbackPanel.currentState?._forget();
    _draft.text = _saved?.answer ?? '';
    setState(() {
      _editing = true;
      _confirming = false;
      _status = null;
    });
  }

  void _review() {
    if (!_mayWrite || !_editing || !(_form.currentState?.validate() ?? false)) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _confirming = true;
      _status = null;
    });
  }

  void _discardEdit() {
    FocusScope.of(context).unfocus();
    _draft.clear();
    setState(() {
      _editing = false;
      _confirming = false;
      _status = null;
    });
  }

  Future<void> _submit() async {
    if (!_mayWrite ||
        !_editing ||
        !_confirming ||
        !isWrittenHomeworkAnswer(_draft.text)) {
      return;
    }
    final (student, task) = widget.selection;
    final answer = _draft.text;
    final request = CancelToken();
    final previous = _saved;
    _draft.clear();
    setState(() {
      _editing = false;
      _confirming = false;
      _request = request;
      _status = null;
    });
    try {
      final saved = await widget.runtime.directory.submitWrittenHomework(
        widget.school,
        student,
        task,
        answer,
        replacing: previous,
        cancel: request,
      );
      if (!_current(request)) return;
      setState(() {
        _saved = saved;
        _request = null;
        _status = 'Your answer was submitted.';
      });
    } on HomeworkSubmitFailure catch (error) {
      final current = _current(request);
      if (!current) return;
      if (error.kind == HomeworkSubmitFailureKind.conflict) {
        await _read(conflict: true);
        return;
      }
      setState(() {
        _request = null;
        switch (error.kind) {
          case HomeworkSubmitFailureKind.deadline:
            _deadline = true;
            _status =
                'The school’s submission deadline has passed. Your edit was not submitted.';
          case HomeworkSubmitFailureKind.signInRequired:
            _saved = null;
            _readError = const DirectoryFailure(
              DirectoryFailureKind.signInRequired,
            );
          case HomeworkSubmitFailureKind.denied:
            _saved = null;
            _readError = const DirectoryFailure(DirectoryFailureKind.forbidden);
          case HomeworkSubmitFailureKind.invalidInput:
            final correction = homeworkCorrectionDraft(
              failure: error.kind,
              currentAttempt: current,
              attemptedText: answer,
            );
            _status = 'The answer was not accepted.';
            if (correction != null) {
              _draft.value = TextEditingValue(
                text: correction,
                selection: TextSelection.collapsed(offset: correction.length),
              );
              _editing = true;
              _status =
                  'The answer was not accepted. Your draft is still here. Edit and review it before submitting again.';
            }
          case HomeworkSubmitFailureKind.unconfirmed:
          case HomeworkSubmitFailureKind.conflict:
            _saved = null;
            _unconfirmed = true;
            _status =
                'The submission could not be confirmed. Check whether an answer is recorded. This won’t resend your answer.';
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_locked || _request != null) return const _Busy();
    final error = _readError;
    if (error != null) {
      return Semantics(
        liveRegion: true,
        child: _ErrorNotice(
          error,
          retry: widget.returnToTasks,
          signOut: _session.signOut,
          unavailableTitle: 'Submitted answer could not be loaded',
        ),
      );
    }
    final (student, task) = widget.selection;
    final info = task.assignment;
    final locale = MaterialLocalizations.of(context);
    final due = locale.formatFullDate(info.dueOn);
    final saved = _saved;
    final status = _status;
    return _List(
      count: saved != null && !_editing ? 5 : 4,
      item: (_, index) => switch (index) {
        0 => _Heading(
          info.title,
          '${info.subjectLabel} · ${info.classLabel} · Section ${info.section}\n'
          '${student.displayName} · School calendar due date: $due',
        ),
        1 => _homeworkCard('Instructions', info.instructions),
        2 => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            if (status != null)
              Semantics(liveRegion: true, child: Text(status)),
            if (saved != null && !_editing)
              _homeworkCard('Your submitted answer', saved.answer),
            if (saved != null && !_editing)
              Text(
                'Submitted date (device time): '
                '${locale.formatFullDate(saved.submittedAt.toLocal())}',
              ),
            if (saved == null && !_editing && !_unconfirmed && !_deadline)
              Semantics(
                liveRegion: true,
                child: Text(switch (_recordedOnCheck) {
                  true =>
                    'A submitted answer is recorded. Return to My homework to open it.',
                  false => 'No submitted answer was recorded at the last check.',
                  null =>
                    'No submitted answer was listed. Check the current status to confirm.',
                }),
              ),
          ],
        ),
        3 => _actions(saved),
        _ => _StudentFeedbackPanel(
          key: _feedbackPanel,
          school: widget.school,
          runtime: widget.runtime,
          selection: widget.selection,
          saved: saved!,
          onChangedAnswer: (latest) => setState(() {
            _saved = latest;
            _status =
                'The submitted answer changed elsewhere. Review the current answer before checking feedback again.';
          }),
          onAccessLost: (error) => setState(() {
            _saved = null;
            _readError = error;
          }),
        ),
      },
    );
  }

  Widget _actions(StudentHomeworkAnswer? saved) {
    if (_editing && _confirming) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          const _Heading(
            'Confirm submission',
            'This sends your written answer to the school. The school checks the deadline when you submit.',
          ),
          _homeworkCard('Answer to submit', _draft.text.trim()),
          FilledButton(
            onPressed: _mayWrite ? _submit : null,
            child: const Text('Submit answer'),
          ),
          OutlinedButton(
            onPressed: () => setState(() => _confirming = false),
            child: const Text('Keep editing'),
          ),
        ],
      );
    }
    if (_editing) {
      return Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            TextFormField(
              controller: _draft,
              decoration: const InputDecoration(
                labelText: 'Written answer',
                helperText: 'Plain text only. Drafts are not saved.',
              ),
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              minLines: 4,
              maxLines: 8,
              maxLength: 4000,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              autofillHints: null,
              validator: (value) => isWrittenHomeworkAnswer(value ?? '')
                  ? null
                  : 'Enter a nonblank answer of up to 4,000 characters.',
            ),
            FilledButton(
              onPressed: _mayWrite ? _review : null,
              child: const Text('Review answer'),
            ),
            TextButton(
              onPressed: _discardEdit,
              child: const Text('Discard draft'),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        if (_mayWrite)
          FilledButton(
            onPressed: _openEditor,
            child: Text(saved == null ? 'Write answer' : 'Revise answer'),
          ),
        if (_mayCheckCurrentStatus)
          OutlinedButton(
            onPressed: _checkCurrentStatus,
            child: const Text('Check current submission status'),
          ),
        if (_unconfirmed && !_verifiedRecordedAnswer)
          OutlinedButton(
            onPressed: _checkRecordedAnswer,
            child: const Text('Check whether an answer is recorded'),
          ),
        OutlinedButton(
          onPressed: widget.returnToTasks,
          child: const Text('Return to my homework'),
        ),
      ],
    );
  }

  Widget _homeworkCard(String label, String value) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Semantics(
            header: true,
            child: Text(label, style: Theme.of(context).textTheme.titleMedium),
          ),
          Text(value),
        ],
      ),
    ),
  );
}
