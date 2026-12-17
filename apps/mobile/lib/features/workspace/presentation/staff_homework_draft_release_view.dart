part of 'workspace_screen.dart';

class _StaffHomeworkDraftReleaseView extends StatefulWidget {
  const _StaffHomeworkDraftReleaseView({
    super.key,
    required this.school,
    required this.assigned,
    required this.runtime,
  });
  final SchoolMembership school;
  final AssignedClass assigned;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffHomeworkDraftReleaseView> createState() =>
      _StaffHomeworkDraftReleaseViewState();
}

class _StaffHomeworkDraftReleaseViewState
    extends State<_StaffHomeworkDraftReleaseView> {
  late final int _epoch = widget.runtime.session.protectedReadEpoch;
  late final int _generation = widget.runtime.session.generation;
  final _score = TextEditingController();
  final _max = TextEditingController();
  final _comment = TextEditingController();

  StaffHomeworkTask? _task;
  StaffHomeworkTask? _instructionsTask;
  ({StaffHomeworkCursor after, int page})? _taskPage;
  ({StaffHomeworkCursor after, int page})? _answerPage;
  StaffHomeworkAnswerChoice? _answerPreview;
  StaffHomeworkAnswerChoice? _selected;
  StaffHomeworkDraftReview? _draft;
  StaffHomeworkSavedDraft? _saved;
  CancelToken? _request;
  String? _status;
  bool _busy = false;
  bool _saveConfirmed = false;
  bool _releaseConfirmed = false;

  bool get _current =>
      mounted &&
      widget.school.canEditPrivateHomeworkDraft &&
      widget.runtime.session.generation == _generation &&
      widget.runtime.session.protectedReadEpoch == _epoch &&
      widget.runtime.session.phase == SessionPhase.signedIn &&
      !widget.runtime.session.protectedReadsSuspended;

  void _wipeDraft() {
    _draft = null;
    _saved = null;
    _saveConfirmed = false;
    _releaseConfirmed = false;
    _score.clear();
    _max.clear();
    _comment.clear();
  }

  bool _back() {
    if (_answerPreview != null) {
      setState(() => _answerPreview = null);
      return true;
    }
    if (_instructionsTask != null) {
      setState(() => _instructionsTask = null);
      return true;
    }
    if (_selected == null && _task == null) return false;
    _request?.cancel();
    setState(() {
      _request = null;
      _status = null;
      _busy = false;
      if (_selected != null) {
        _selected = null;
        _wipeDraft();
      } else {
        _task = null;
        _answerPage = null;
      }
    });
    return true;
  }

  @override
  void dispose() {
    _request?.cancel();
    _score.dispose();
    _max.dispose();
    _comment.dispose();
    super.dispose();
  }

  Future<void> _check(StaffHomeworkAnswerChoice choice) async {
    if (!_current || _busy) return;
    _request?.cancel();
    final cancel = _request = CancelToken();
    setState(() {
      _selected = choice;
      _answerPage = null;
      _wipeDraft();
      _status = null;
      _busy = true;
    });
    StaffHomeworkDraftReview? draft;
    try {
      draft = await widget.runtime.directory.checkStaffHomeworkDraft(
        widget.school,
        choice,
        cancel: cancel,
      );
    } catch (_) {
      // Missing feedback and lost access deliberately have one neutral result.
    }
    if (!_current || !identical(_request, cancel)) return;
    setState(() {
      _draft = draft;
      _busy = false;
      if (draft != null && !draft.published) {
        _score.text = draft.score.toString();
        _max.text = draft.maxScore.toString();
        _comment.text = draft.comment;
      }
      if (draft == null) {
        _status = 'An existing current feedback draft could not be verified.';
      }
    });
  }

  (int, int)? get _points {
    final a = _score.text, b = _max.text;
    final digits = RegExp(r'^[0-9]{1,4}$');
    if (!digits.hasMatch(a) || !digits.hasMatch(b)) return null;
    final score = int.parse(a), max = int.parse(b);
    return max < 1 || max > 1000 || score > max ? null : (score, max);
  }

  String _message(Object error) => switch (error) {
    StaffHomeworkMutationFailure(issue: StaffHomeworkMutationIssue.stale) =>
      'The approved information changed. Check this exact draft again.',
    StaffHomeworkMutationFailure(
      issue: StaffHomeworkMutationIssue.alreadyAttempted,
    ) =>
      'This version cannot be sent again. Check the exact current draft.',
    StaffHomeworkMutationFailure(
      issue: StaffHomeworkMutationIssue.unconfirmed,
    ) =>
      'The change could not be confirmed. Check the current status without sending it again.',
    _ => 'This change could not be verified with current access.',
  };

  Future<void> _save(StaffHomeworkDraftReview draft) async {
    final points = _points;
    if (!_current ||
        _busy ||
        !_saveConfirmed ||
        _saved != null ||
        !identical(_draft, draft) ||
        points == null) {
      return;
    }
    final comment = _comment.text;
    _request?.cancel();
    final cancel = _request = CancelToken();
    setState(() {
      _wipeDraft();
      _status = null;
      _busy = true;
    });
    StaffHomeworkSavedDraft? accepted;
    String status;
    try {
      accepted = await widget.runtime.directory.saveExistingStaffHomeworkDraft(
        widget.school,
        draft,
        score: points.$1,
        maxScore: points.$2,
        comment: comment,
        cancel: cancel,
      );
      status =
          'Saved as a private draft. The learner cannot see this version yet.';
    } catch (error) {
      status = _message(error);
    }
    if (!_current || !identical(_request, cancel)) return;
    setState(() {
      _saved = accepted;
      _draft = accepted?.review;
      _busy = false;
      _status = status;
    });
  }

  Future<void> _release(StaffHomeworkSavedDraft saved) async {
    if (!_current || _busy || !_releaseConfirmed || !identical(_saved, saved)) {
      return;
    }
    _request?.cancel();
    final cancel = _request = CancelToken();
    setState(() {
      _wipeDraft();
      _status = null;
      _busy = true;
    });
    StaffHomeworkDraftReview? accepted;
    String status;
    try {
      accepted = await widget.runtime.directory.releaseSavedStaffHomeworkDraft(
        widget.school,
        saved,
        cancel: cancel,
      );
      status = 'Released in Eduverse for this learner and submitted answer.';
    } catch (error) {
      status = _message(error);
    }
    if (!_current || !identical(_request, cancel)) return;
    setState(() {
      _draft = accepted;
      _busy = false;
      _status = status;
    });
  }

  Widget _page(List<Widget> rows) =>
      _List(count: rows.length, item: (_, index) => rows[index]);

  void _edited(String _) => setState(() => _saveConfirmed = false);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.runtime.session,
    builder: (context, _) {
      if (!_current) {
        return const _Notice(
          'Homework feedback review closed',
          'Return to My classes to verify your current school and class access.',
        );
      }
      final school = widget.school;
      final directory = widget.runtime.directory;
      final assigned = widget.assigned;
      final title =
          '${assigned.label} · Section ${assigned.section} · ${assigned.yearLabel}';
      if (_instructionsTask case final task?) {
        return _WorkspacePager<String, Never>(
          key: ObjectKey(task),
          load: (_, cancel) => directory.readStaffPublishedHomeworkInstructions(
            school,
            task,
            cancel: cancel,
          ),
          signOut: widget.runtime.session.signOut,
          errorTitle: 'Published homework instructions could not be verified',
          content: (instructions, _, refresh, _) => _page([
            _Heading('Published homework instructions', task.title),
            Text(task.subject),
            Text(
              'Due ${MaterialLocalizations.of(context).formatFullDate(task.dueOn)} (school date).',
            ),
            Text(instructions),
            OutlinedButton(
              onPressed: refresh,
              child: const Text('Recheck published instructions'),
            ),
            OutlinedButton(
              onPressed: _back,
              child: const Text('Back to published homework'),
            ),
          ]),
        );
      }
      final task = _task;
      if (task == null) {
        return _WorkspacePager<StaffHomeworkTaskPage, StaffHomeworkCursor>(
          initialPosition: _taskPage,
          load: (after, cancel) => directory.staffHomeworkDraftTasks(
            school,
            assigned,
            after: after,
            cancel: cancel,
          ),
          signOut: widget.runtime.session.signOut,
          errorTitle: 'Published homework could not be verified',
          content: (page, number, first, next) => _page([
            _Heading('Review existing homework feedback drafts', title),
            const Text(
              'Choose published homework with a submitted written answer.',
            ),
            for (final row in page.items)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ListTile(
                    title: Text(row.title),
                    subtitle: Text(row.subject),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => setState(() {
                      _taskPage = null;
                      _task = row;
                    }),
                  ),
                  OutlinedButton(
                    onPressed: () => setState(() => _instructionsTask = row),
                    child: Text(
                      'Check published instructions for ${row.title}',
                    ),
                  ),
                ],
              ),
            _WorkspacePageStart(
              page: number,
              first: () {
                _taskPage = null;
                first();
              },
              label: 'Refresh homework',
            ),
            _WorkspacePageEnd(
              page: number,
              empty: page.items.isEmpty
                  ? 'No published homework on this page.'
                  : null,
              onNext: page.next == null
                  ? null
                  : () {
                      _taskPage = (after: page.next!, page: number + 1);
                      next(page.next!);
                    },
            ),
          ]),
        );
      }
      if (_answerPreview case final choice?) {
        return _WorkspacePager<String, Never>(
          key: ObjectKey(choice),
          load: (_, cancel) => directory.readStaffSubmittedHomeworkAnswer(
            school,
            choice,
            cancel: cancel,
          ),
          signOut: widget.runtime.session.signOut,
          errorTitle: 'This submitted answer could not be verified',
          content: (answer, _, refresh, _) => _page([
            _Heading('Read submitted answer', task.title),
            const Text('Read only. Feedback has not been checked or changed.'),
            Text(answer),
            OutlinedButton(
              onPressed: refresh,
              child: const Text('Check the same submitted answer again'),
            ),
            OutlinedButton(
              onPressed: _back,
              child: const Text('Back to submitted answers'),
            ),
          ]),
        );
      }
      final selected = _selected;
      if (selected == null) {
        return _WorkspacePager<StaffHomeworkAnswerPage, StaffHomeworkCursor>(
          initialPosition: _answerPage,
          load: (after, cancel) => directory.staffHomeworkSubmittedAnswers(
            school,
            task,
            after: after,
            cancel: cancel,
          ),
          signOut: widget.runtime.session.signOut,
          errorTitle: 'Submitted answers could not be verified',
          content: (page, number, first, next) => _page([
            _Heading('Submitted written homework', task.title),
            for (final row in page.items)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ListTile(
                    title: Text(row.name),
                    subtitle: const Text('Check existing feedback'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _check(row),
                  ),
                  OutlinedButton(
                    onPressed: () {
                      if (!_current ||
                          !identical(_task, task) ||
                          _selected != null ||
                          _answerPreview != null ||
                          _busy) {
                        return;
                      }
                      setState(() => _answerPreview = row);
                    },
                    child: Text('Read submitted answer for ${row.name}'),
                  ),
                ],
              ),
            _WorkspacePageStart(
              page: number,
              first: () {
                _answerPage = null;
                first();
              },
              label: 'Refresh submitted answers',
            ),
            _WorkspacePageEnd(
              page: number,
              empty: page.items.isEmpty
                  ? 'No submitted answers on this page.'
                  : null,
              onNext: page.next == null
                  ? null
                  : () {
                      _answerPage = (after: page.next!, page: number + 1);
                      next(page.next!);
                    },
            ),
          ]),
        );
      }
      if (_busy) return const _Busy();
      final draft = _draft, saved = _saved;
      final status = _status;
      final editable =
          draft != null &&
          saved == null &&
          directory.canOfferExistingHomeworkWrite(school, draft);
      return _page([
        _Heading('Review homework feedback', task.title),
        if (status != null) Semantics(liveRegion: true, child: Text(status)),
        if (draft != null) ...[
          Text(selected.name, style: Theme.of(context).textTheme.titleLarge),
          const Text('Current submitted answer'),
          Text(draft.answer),
          Text(
            draft.published
                ? 'Current feedback: released (read only)'
                : 'Current feedback: private draft',
          ),
          Text('Stored points: ${draft.score} / ${draft.maxScore}'),
          if (draft.comment.isNotEmpty) Text(draft.comment),
          if (editable) ...[
            TextField(
              controller: _score,
              onChanged: _edited,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Score in whole points',
              ),
            ),
            TextField(
              controller: _max,
              onChanged: _edited,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Maximum whole points',
              ),
            ),
            TextField(
              controller: _comment,
              onChanged: _edited,
              maxLength: 2000,
              minLines: 2,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'Private feedback comment',
              ),
            ),
            FilterChip(
              label: const Text(
                'I reviewed this exact answer and proposed draft.',
              ),
              selected: _saveConfirmed,
              onSelected: _points == null
                  ? null
                  : (value) => setState(() => _saveConfirmed = value),
            ),
            FilledButton(
              onPressed: _saveConfirmed && _points != null
                  ? () => _save(draft)
                  : null,
              child: const Text('Save private feedback draft'),
            ),
          ],
          if (saved != null &&
              directory.canOfferExistingHomeworkWrite(
                school,
                saved.review,
                release: true,
              )) ...[
            const Text(
              'Release is separate from saving. Review the confirmed score and comment above before continuing.',
            ),
            FilterChip(
              label: const Text(
                'I reviewed the saved draft and want to release it to this learner.',
              ),
              selected: _releaseConfirmed,
              onSelected: (value) => setState(() => _releaseConfirmed = value),
            ),
            FilledButton(
              onPressed: _releaseConfirmed ? () => _release(saved) : null,
              child: const Text('Release feedback to this learner'),
            ),
          ],
        ],
        OutlinedButton(
          onPressed: () => _check(selected),
          child: const Text('Check current feedback without sending'),
        ),
      ]);
    },
  );
}
