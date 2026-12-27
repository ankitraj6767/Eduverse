part of 'workspace_screen.dart';

class _DraftSurveyField {
  _DraftSurveyField(this.value);
  String value;
}

class _DraftSurveyQuestionFields {
  _DraftSurveyQuestionFields(String prompt, Iterable<String> choices)
    : prompt = _DraftSurveyField(prompt),
      choices = [for (final text in choices) _DraftSurveyField(text)];
  final _DraftSurveyField prompt;
  final List<_DraftSurveyField> choices;
}

class _StaffSurveyDraftEditorView extends StatefulWidget {
  const _StaffSurveyDraftEditorView({
    required this.school,
    required this.runtime,
    super.key,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffSurveyDraftEditorView> createState() =>
      _StaffSurveyDraftEditorState();
}

class _StaffSurveyDraftEditorState extends State<_StaffSurveyDraftEditorView> {
  late final _session = widget.runtime.session;
  late final _generation = _session.generation,
      _epoch = _session.protectedReadEpoch;
  CancelToken? _request;
  StaffSurveyDraftList? _list;
  StaffSurveyDraftDefinition? _definition;
  _DraftSurveyField? _title;
  List<_DraftSurveyQuestionFields> _questions = [];
  StaffSurveyDraftEditReview? _review, _readback;
  String? _status;
  bool _showClosure = false;
  bool _showClosedDefinitions = false;
  int _draftListGeneration = 0;
  bool _creating = false;
  final _creationChild = GlobalKey<_StaffSurveyCreationPaneState>();

  bool get _scopeCurrent =>
      mounted &&
      identical(widget.runtime.session, _session) &&
      widget.school.canEditStaffSurveyDrafts &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  bool get _current => _scopeCurrent && !_showClosedDefinitions;

  bool _accept(CancelToken request) => _current && identical(request, _request);

  @override
  void initState() {
    super.initState();
    _session.addListener(_stateChanged);
  }

  void _hideDraft() {
    _definition = null;
    _title = null;
    _questions = [];
    _review = null;
    _readback = null;
  }

  void _forget() {
    _draftListGeneration++;
    _creationChild.currentState?._erase();
    _creating = false;
    _request?.cancel();
    _request = null;
    _list = null;
    _hideDraft();
    _status = null;
    _showClosure = false;
    _showClosedDefinitions = false;
  }

  void _stateChanged() {
    if (mounted && !_scopeCurrent) setState(_forget);
  }

  @override
  void didUpdateWidget(covariant _StaffSurveyDraftEditorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_scopeCurrent ||
        !identical(oldWidget.school, widget.school) ||
        !identical(oldWidget.runtime, widget.runtime)) {
      _forget();
    }
  }

  @override
  void dispose() {
    _session.removeListener(_stateChanged);
    _forget();
    super.dispose();
  }

  Future<void> _load([StaffSurveyDraftList? next]) async {
    if (!_current || _creating || _showClosure || _request != null ||
        (next != null && !identical(next, _list))) {
      return;
    }
    final request = CancelToken();
    setState(() {
      _draftListGeneration++;
      _request = request;
      _list = null;
      _hideDraft();
      _status = null;
    });
    StaffSurveyDraftList? list;
    try {
      list = await widget.runtime.directory.staffSurveyDraftsForEdit(
        widget.school,
        nextFrom: next,
        cancel: request,
      );
    } catch (_) {
      // Unavailable or denied must not be shown as an empty draft list.
    }
    if (!_accept(request)) return;
    setState(() {
      _request = null;
      _list = list;
      if (list == null) {
        _status = 'The private draft list could not be verified.';
      }
    });
  }

  Future<void> _select(StaffSurveyDraftListEntry entry) async {
    if (!_current ||
        _creating || _showClosure || _request != null ||
        !(_list?.drafts.contains(entry) ?? false)) {
      return;
    }
    final request = CancelToken();
    setState(() {
      _draftListGeneration++;
      _request = request;
      _list = null;
      _status = null;
    });
    StaffSurveyDraftDefinition? definition;
    try {
      definition = await widget.runtime.directory.openStaffSurveyDraftEditor(
        widget.school,
        entry,
        cancel: request,
      );
    } catch (_) {
      // No definition may be displayed until it is verified.
    }
    if (!_accept(request)) return;
    setState(() {
      _request = null;
      _definition = definition;
      if (definition == null) {
        _status = 'This exact unpublished draft could not be verified.';
      } else {
        _title = _DraftSurveyField(definition.title);
        _questions = [
          for (final q in definition.questions)
            _DraftSurveyQuestionFields(q.prompt, q.choices),
        ];
      }
    });
  }

  void _prepare(StaffSurveyDraftDefinition definition) {
    if (!_editing(definition)) return;
    try {
      final review = widget.runtime.directory.reviewStaffSurveyDraftEdit(
        widget.school,
        definition,
        _title!.value,
        [
          for (final q in _questions)
            (
              prompt: q.prompt.value,
              choices: [for (final choice in q.choices) choice.value],
            ),
        ],
      );
      setState(() {
        _review = review;
        _status = null;
      });
    } on DirectoryFailure {
      setState(() {
        _status =
            'Review the title, questions, and distinct choices. Make at least one valid change before reviewing.';
      });
    }
  }

  Future<void> _submit(StaffSurveyDraftEditReview review) async {
    if (!_current || _request != null || !identical(_review, review)) return;
    final request = CancelToken();
    setState(() {
      _hideDraft();
      _request = request;
      _status = null;
    });
    final result = await widget.runtime.directory
        .saveReviewedStaffSurveyDraftEdit(
          widget.school,
          review,
          cancel: request,
        );
    if (!_accept(request)) return;
    setState(() {
      _request = null;
      _readback = result == StaffSurveyDraftEditResult.uncertain
          ? review
          : null;
      _status = switch (result) {
        StaffSurveyDraftEditResult.recorded =>
          'The next private draft revision matches the reviewed questions. It is not open for responses.',
        StaffSurveyDraftEditResult.uncertain =>
          'The update could not be confirmed. Check this exact draft without resending.',
        _ =>
          'No update was sent from this review. Open the current draft again before editing.',
      };
    });
  }

  Future<void> _check(StaffSurveyDraftEditReview review) async {
    if (!_current || _request != null || !identical(_readback, review)) return;
    final request = CancelToken();
    setState(() {
      _request = request;
      _status = null;
    });
    final result = await widget.runtime.directory
        .checkReviewedStaffSurveyDraftEdit(
          widget.school,
          review,
          cancel: request,
        );
    if (!_accept(request)) return;
    setState(() {
      _request = null;
      if (result == StaffSurveyDraftEditResult.observed) _readback = null;
      _status = result == StaffSurveyDraftEditResult.observed
          ? 'The current private draft matches the reviewed next revision. This check cannot tell which request changed it.'
          : 'The reviewed draft update could not be verified. No update was resent.';
    });
  }

  bool _editing(StaffSurveyDraftDefinition definition) =>
      _current && !_creating && !_showClosure && _request == null &&
      _review == null && _readback == null && identical(_definition, definition);

  bool _ownsQuestion(StaffSurveyDraftDefinition definition,
      _DraftSurveyQuestionFields question) =>
      _editing(definition) && _questions.any((row) => identical(row, question));

  bool _ownsQuestionAt(StaffSurveyDraftDefinition definition,
      _DraftSurveyQuestionFields question, int index) =>
      _ownsQuestion(definition, question) && index >= 0 &&
      index < _questions.length && identical(_questions[index], question);

  bool _ownsChoiceAt(StaffSurveyDraftDefinition definition,
      _DraftSurveyQuestionFields question, _DraftSurveyField choice, int index) =>
      _ownsQuestion(definition, question) && index >= 0 &&
      index < question.choices.length && identical(question.choices[index], choice);

  bool _ownsField(StaffSurveyDraftDefinition definition, _DraftSurveyField field) =>
      _editing(definition) && (identical(_title, field) ||
        _questions.any((question) => identical(question.prompt, field) ||
          question.choices.any((choice) => identical(choice, field))));

  void _move<T>(List<T> fields, int index, int by) {
    if (index < 0 || index >= fields.length ||
        index + by < 0 || index + by >= fields.length) {
      return;
    }
    setState(() => fields.insert(index + by, fields.removeAt(index)));
  }

  Widget _field(StaffSurveyDraftDefinition definition,
      _DraftSurveyField field, String label, int max) =>
      TextFormField(
        key: ObjectKey(field),
        initialValue: field.value,
        maxLength: max,
        decoration: InputDecoration(labelText: label),
        onChanged: (value) {
          if (_ownsField(definition, field)) field.value = value;
        },
      );

  Widget _editableQuestion(StaffSurveyDraftDefinition definition,
      _DraftSurveyQuestionFields q, int index) => Card(
    key: ObjectKey(q),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _field(definition, q.prompt, 'Question ${index + 1}', 200),
          for (final (i, choice) in q.choices.indexed)
            Column(
              key: ObjectKey(choice),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _field(definition, choice, 'Question ${index + 1}, choice ${i + 1}', 80),
                Wrap(
                  children: [
                    TextButton(
                      onPressed: i == 0 ? null : () {
                        if (_ownsChoiceAt(definition, q, choice, i)) {
                          _move(q.choices, i, -1);
                        }
                      },
                      child: Text('Move choice ${i + 1} up'),
                    ),
                    TextButton(
                      onPressed: i == q.choices.length - 1
                          ? null
                          : () {
                            if (_ownsChoiceAt(definition, q, choice, i)) {
                              _move(q.choices, i, 1);
                            }
                          },
                      child: Text('Move choice ${i + 1} down'),
                    ),
                    TextButton(
                      onPressed: q.choices.length <= 2
                          ? null
                          : () {
                            if (_ownsChoiceAt(definition, q, choice, i) &&
                                q.choices.length > 2) {
                              setState(() => q.choices.removeAt(i));
                            }
                          },
                      child: Text('Remove choice ${i + 1}'),
                    ),
                  ],
                ),
              ],
            ),
          Wrap(
            children: [
              TextButton(
                onPressed: q.choices.length >= 5
                    ? null
                    : () {
                      if (_ownsQuestionAt(definition, q, index) &&
                          q.choices.length < 5) {
                        setState(() => q.choices.add(_DraftSurveyField('')));
                      }
                    },
                child: Text('Add choice to question ${index + 1}'),
              ),
              TextButton(
                onPressed: index == 0
                    ? null
                    : () {
                      if (_ownsQuestionAt(definition, q, index)) {
                        _move(_questions, index, -1);
                      }
                    },
                child: Text('Move question ${index + 1} up'),
              ),
              TextButton(
                onPressed: index == _questions.length - 1
                    ? null
                    : () {
                      if (_ownsQuestionAt(definition, q, index)) {
                        _move(_questions, index, 1);
                      }
                    },
                child: Text('Move question ${index + 1} down'),
              ),
              TextButton(
                onPressed: _questions.length <= 1
                    ? null
                    : () {
                      if (_ownsQuestionAt(definition, q, index) &&
                          _questions.length > 1) {
                        setState(() => _questions.removeAt(index));
                      }
                    },
                child: Text('Remove question ${index + 1}'),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (!_scopeCurrent) return const SizedBox.shrink();
    if (_showClosedDefinitions) {
      return _ClosedStaffSurveyPane(
        school: widget.school,
        runtime: widget.runtime,
        exit: () {
          if (mounted && _showClosedDefinitions) setState(_forget);
        },
      );
    }
    if (_creating) {
      return _StaffSurveyCreationPane(
        key: _creationChild, school: widget.school, runtime: widget.runtime,
        close: () { if (mounted) setState(_forget); },
      );
    }
    if (_showClosure) {
      return _StaffSurveyClosurePane(
        school: widget.school,
        runtime: widget.runtime,
        exit: () => setState(() => _showClosure = false),
      );
    }
    final list = _list, definition = _definition, listIssued = _draftListGeneration;
    final review = _review, readback = _readback;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _Heading('Edit staff survey drafts', widget.school.displayName),
        const Text(
          'Only existing unpublished staff surveys can be revised here. This neither opens a ballot nor displays responses.',
        ),
        if (_status case final status?)
          Semantics(liveRegion: true, child: Text(status)),
        if (_request != null)
          const LinearProgressIndicator(
            semanticsLabel: 'Checking private survey draft',
          )
        else if (readback != null)
          OutlinedButton(
            onPressed: () => _check(readback),
            child: const Text('Check this exact draft'),
          )
        else if (review != null) ...[
          Text('Review changes from revision ${review.expectedRevision}'),
          Text(review.title),
          Text(review.guidance),
          for (final (i, q) in review.questions.indexed) ...[
            Text('${i + 1}. ${q.prompt}'),
            for (final (j, label) in q.choices.indexed)
              Text('${j + 1}. $label'),
          ],
          FilledButton(
            onPressed: () => _submit(review),
            child: const Text('Confirm exact draft edit'),
          ),
          TextButton(
            onPressed: () {
              if (_current && identical(_review, review)) {
                setState(() => _review = null);
              }
            },
            child: const Text('Return to draft edits'),
          ),
        ] else if (definition != null) ...[
          Text(definition.guidance),
          _field(definition, _title!, 'Draft title', 120),
          for (final (i, q) in _questions.indexed) _editableQuestion(definition, q, i),
          OutlinedButton(
            onPressed: _questions.length >= 8
                ? null
                : () {
                  if (_editing(definition) && _questions.length < 8) {
                    setState(() => _questions.add(
                      _DraftSurveyQuestionFields('', ['', '']),
                    ));
                  }
                },
            child: const Text('Add question'),
          ),
          FilledButton(
            onPressed: () => _prepare(definition),
            child: const Text('Review draft edits'),
          ),
          TextButton(
            onPressed: () {
              if (_editing(definition)) _load();
            },
            child: const Text('Discard edits and return to draft list'),
          ),
        ] else ...[
          if (widget.runtime.directory.canReviewStaffSurveyCreation(widget.school))
            OutlinedButton(onPressed: () {
              if (!_current || listIssued != _draftListGeneration || _creating ||
                  _request != null || _definition != null || _review != null || _readback != null) {
                return;
              }
              setState(() { _forget(); _creating = true; });
            }, child: const Text('Review new private staff survey')),
          TextButton(
            onPressed: () {
              if (_current && listIssued == _draftListGeneration &&
                  _request == null && !_creating) {
                setState(() => _showClosure = true);
              }
            },
            child: const Text('Manage open staff surveys'),
          ),
          OutlinedButton(
            onPressed: () {
              if (!_current || listIssued != _draftListGeneration || _request != null ||
                  _creating || _showClosure || _definition != null || _review != null || _readback != null) {
                return;
              }
              setState(() {
                _forget();
                _showClosedDefinitions = true;
              });
            },
            child: const Text('View closed survey definitions'),
          ),
          OutlinedButton(
            onPressed: () {
              if (_current && listIssued == _draftListGeneration &&
                  identical(_list, list) && _definition == null &&
                  _review == null && _readback == null) {
                _load();
              }
            },
            child: Text(
              list == null ? 'Load private drafts' : 'Refresh private drafts',
            ),
          ),
          if (list != null) ...[
            if (list.drafts.isEmpty)
              const Text('No editable unpublished staff drafts on this page.'),
            for (final entry in list.drafts)
              OutlinedButton(
                onPressed: () => _select(entry),
                child: Text(
                  'Edit draft: ${entry.title} · Revision ${entry.revision}',
                ),
              ),
            if (list.hasNext)
              OutlinedButton(
                onPressed: () {
                  if (_current && listIssued == _draftListGeneration && identical(_list, list)) {
                    _load(list);
                  }
                },
                child: const Text('Next staff survey drafts'),
              ),
          ],
        ],
      ],
    );
  }
}


// Deliberate creation is separate from editing, publication and voting.
class _SurveyCreationQuestion {
  final prompt = TextEditingController();
  final choices = [TextEditingController(), TextEditingController()];
  void clear() {
    prompt.clear();
    for (final choice in choices) { choice.clear(); }
  }
  void dispose() {
    prompt.dispose();
    for (final choice in choices) { choice.dispose(); }
  }
}

class _StaffSurveyCreationPane extends StatefulWidget {
  const _StaffSurveyCreationPane({required super.key, required this.school,
    required this.runtime, required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback close;
  @override
  State<_StaffSurveyCreationPane> createState() => _StaffSurveyCreationPaneState();
}

class _StaffSurveyCreationPaneState extends State<_StaffSurveyCreationPane> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation, _epoch = _session.protectedReadEpoch;
  final _title = TextEditingController();
  final _questions = <_SurveyCreationQuestion>[_SurveyCreationQuestion()];
  AccessLease? _lease;
  VoidCallback? _unregister;
  Timer? _expiry;
  CancelToken? _request;
  ReviewedStaffSurveyCreation? _review;
  StaffSurveyCreationOutcome? _outcome;
  bool _retired = false, _confirmed = false, _attempted = false, _invalid = false;

  bool get _scope => mounted && !_retired && identical(widget.school, _school) &&
    identical(widget.runtime, _runtime) && _generation == _session.generation &&
    _epoch == _session.protectedReadEpoch &&
    _runtime.directory.canReviewStaffSurveyCreation(_school);
  bool get _current => _scope && _lease != null && _session.isCurrentBearer(_lease!);
  bool _accept(CancelToken request) => _current && identical(_request, request) && !request.isCancelled;

  @override
  void initState() {
    super.initState();
    _session.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    if (!_scope) return;
    try {
      final lease = await _session.access();
      if (!_scope || !_session.isCurrentBearer(lease)) throw const NoWorkspaceSession();
      _lease = lease;
      _unregister = _session.registerAccessCleanup(lease, () {
        if (mounted && !_retired) setState(_erase);
      });
      _expiry = Timer.periodic(const Duration(milliseconds: 250), (_) => _changed());
      if (_current) setState(() {});
    } catch (_) {
      if (mounted && !_retired) setState(_erase);
    }
  }

  void _clearText() {
    _title.clear();
    for (final question in _questions) { question.clear(); }
    _confirmed = false;
    _invalid = false;
  }

  void _erase() {
    if (_retired) return;
    _retired = true;
    _unregister?.call(); _unregister = null;
    _expiry?.cancel(); _expiry = null;
    _request?.cancel(); _request = null;
    _review?.forget(); _review = null;
    _lease = null; _outcome = null;
    _clearText();
  }

  void _changed() {
    if (mounted && !_retired && (!_scope || (_lease != null && !_current))) {
      setState(_erase);
    }
  }

  @override
  void didUpdateWidget(covariant _StaffSurveyCreationPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_scope) _erase();
  }

  @override
  void dispose() {
    _session.removeListener(_changed);
    _erase();
    _title.dispose();
    for (final question in _questions) { question.dispose(); }
    super.dispose();
  }

  void _close() {
    if (!mounted) return;
    _erase();
    widget.close();
  }

  Future<void> _prepare() async {
    if (!_current || _request != null || _review != null || _attempted) return;
    final proposal = StaffSurveyCreationProposal.prepare(_title.text, [
      for (final q in _questions) (prompt: q.prompt.text, choices: [for (final c in q.choices) c.text]),
    ]);
    if (proposal == null) { setState(() => _invalid = true); return; }
    FocusScope.of(context).unfocus();
    final request = CancelToken();
    setState(() { _request = request; _clearText(); });
    try {
      final review = await _runtime.directory.reviewStaffSurveyCreation(_school, proposal, cancel: request);
      if (!_accept(request)) { review.forget(); return; }
      setState(() { _request = null; _review = review; });
    } catch (_) {
      if (_accept(request)) setState(_erase);
    }
  }

  Future<void> _finish({required bool check}) async {
    if (!_current || _request != null) return;
    final review = _review;
    if (review == null ||
        (check ? (_outcome != StaffSurveyCreationOutcome.uncertain || !review.mayCheck) :
          (_attempted || !_confirmed || !_runtime.directory.canConfirmStaffSurveyCreation(_school, review)))) {
      return;
    }
    final request = CancelToken();
    setState(() { _request = request; _attempted = true; _clearText(); });
    final result = check
      ? await _runtime.directory.checkStaffSurveyCreation(_school, review, cancel: request)
      : await _runtime.directory.confirmStaffSurveyCreation(_school, review, confirmed: true, cancel: request);
    if (!_accept(request)) return;
    setState(() {
      _request = null; _outcome = result;
      if (result != StaffSurveyCreationOutcome.uncertain || !review.mayCheck) {
        review.forget(); _review = null;
      }
    });
  }

  Widget _field(TextEditingController controller, String label, int max) => TextField(
    controller: controller, maxLength: max, autocorrect: false, enableSuggestions: false,
    decoration: InputDecoration(labelText: label),
    onChanged: (_) { if (!_current && !_retired) setState(_erase); },
  );

  @override
  Widget build(BuildContext context) {
    if (_lease != null && !_current) _erase();
    if (_retired) {
      return _Notice('Private survey creation unavailable',
        'The exact current review was cleared. A dispatched creation may have been recorded. Nothing will be sent again.',
        actions: [('Return to private drafts', _close)]);
    }
    if (!_current) return const _Busy();
    final busy = _request != null, review = _review, outcome = _outcome;
    final proposal = review?.proposal;
    return ListView(padding: const EdgeInsets.all(16), children: [
      OutlinedButton(onPressed: _close, child: const Text('Return to private drafts')),
      _Heading('Create one private staff survey', _school.displayName),
      const Text('Draft only. This does not publish, open a ballot, show responses or notify staff. Ask about school work only; do not include personal information.'),
      if (busy) const LinearProgressIndicator(semanticsLabel: 'Checking private survey creation'),
      if (!busy && review == null && outcome == null && !_attempted) ...[
        _field(_title, 'New survey title', 120),
        for (final (i, question) in _questions.indexed) ...[
          _field(question.prompt, 'New question ${i + 1}', 200),
          for (final (j, choice) in question.choices.indexed) ...[
            _field(choice, 'New question ${i + 1}, choice ${j + 1}', 80),
            if (question.choices.length > 2)
              TextButton(onPressed: () {
                if (!_current) return;
                final removed = question.choices.removeAt(j);
                removed.clear(); setState(() {});
                WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
              }, child: Text('Remove new choice ${j + 1}')),
          ],
          if (question.choices.length < 5)
            OutlinedButton(onPressed: () {
              if (_current) setState(() => question.choices.add(TextEditingController()));
            }, child: Text('Add choice to new question ${i + 1}')),
          if (_questions.length > 1)
            TextButton(onPressed: () {
              if (!_current) return;
              final removed = _questions.removeAt(i);
              removed.clear(); setState(() {});
              WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
            }, child: Text('Remove new question ${i + 1}')),
        ],
        if (_questions.length < 8)
          OutlinedButton(onPressed: () {
            if (_current) setState(() => _questions.add(_SurveyCreationQuestion()));
          }, child: const Text('Add new question')),
        if (_invalid) const Text('Check the title, question and distinct choices within the displayed limits.'),
        FilledButton(onPressed: _prepare, child: const Text('Review exact new survey')),
      ],
      if (!busy && review != null && proposal != null && outcome == null && !_attempted) ...[
        const Text('Exact reviewed unpublished survey'),
        Text(proposal.title),
        Text(review.guidance),
        Text(review.privacyNotice),
        for (final (i, question) in proposal.questions.indexed) ...[
          Text('${i + 1}. ${question.prompt}'),
          for (final (j, choice) in question.choices.indexed) Text('${j + 1}. $choice'),
        ],
        CheckboxListTile(value: _confirmed, onChanged: (value) {
          if (_current) setState(() => _confirmed = value == true);
        }, title: const Text('I confirm creating this exact private draft once.')),
        FilledButton(onPressed: _confirmed && _runtime.directory.canConfirmStaffSurveyCreation(_school, review)
          ? () => _finish(check: false) : null, child: const Text('Create reviewed private survey')),
        OutlinedButton(onPressed: _close, child: const Text('Discard reviewed new survey')),
      ],
      if (!busy && outcome != null) ...[
        Semantics(liveRegion: true, child: Text(switch (outcome) {
          StaffSurveyCreationOutcome.recorded => 'Exact private survey draft confirmed by receipt and read-back. Not open for responses.',
          StaffSurveyCreationOutcome.observed => 'Matching private draft observed by its known reference. This does not prove which request created it.',
          StaffSurveyCreationOutcome.notSent => 'No creation request was sent from this confirmation. Return for a fresh review.',
          StaffSurveyCreationOutcome.uncertain => 'Survey creation could not be verified. Do not resend or search by title.',
        })),
        if (outcome == StaffSurveyCreationOutcome.uncertain && review?.mayCheck == true)
          OutlinedButton(onPressed: () => _finish(check: true), child: const Text('Check exact known survey draft only')),
      ],
    ]);
  }
}


/// Read-only isolated archive; no draft, closure or results action is present.
class _ClosedStaffSurveyPane extends StatefulWidget {
  const _ClosedStaffSurveyPane({
    required this.school, required this.runtime, required this.exit,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback exit;

  @override
  State<_ClosedStaffSurveyPane> createState() => _ClosedStaffSurveyPaneState();
}

class _ClosedStaffSurveyPaneState extends State<_ClosedStaffSurveyPane> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation, _epoch = _session.protectedReadEpoch;
  AccessLease? _lease;
  VoidCallback? _cleanup;
  Timer? _expiry;
  CancelToken? _request;
  ClosedStaffSurveyPage? _page;
  ClosedStaffSurveyDefinition? _definition;
  bool _retired = false, _unavailable = false;
  int _controlGeneration = 0;

  bool get _scope => mounted && !_retired &&
      identical(_school, widget.school) && identical(_runtime, widget.runtime) &&
      _school.canEditStaffSurveyDrafts &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      _session.generation == _generation && _session.protectedReadEpoch == _epoch;
  bool get _current => _scope && _lease != null && _session.isCurrentBearer(_lease!);

  void _clear() {
    _controlGeneration++;
    _request?.cancel();
    _request = null;
    _page = null;
    _definition = null;
    _unavailable = false;
  }
  void _retire() {
    if (_retired) return;
    _retired = true;
    _clear();
    _cleanup?.call();
    _cleanup = null;
    _expiry?.cancel();
    _expiry = null;
    _lease = null;
  }
  void _changed() {
    if (mounted && !_retired && (!_scope || (_lease != null && !_current))) {
      setState(_retire);
    }
  }
  @override
  void initState() {
    super.initState();
    _session.addListener(_changed);
  }
  @override
  void didUpdateWidget(covariant _ClosedStaffSurveyPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_scope) _retire();
  }
  @override
  void dispose() {
    _session.removeListener(_changed);
    _retire();
    super.dispose();
  }

  bool _accept(CancelToken request) =>
      _current && identical(request, _request) && !request.isCancelled;

  Future<AccessLease> _openLease(CancelToken request) async {
    final existing = _lease;
    if (existing != null) {
      if (!_accept(request)) throw const NoWorkspaceSession();
      return existing;
    }
    final lease = await _session.access();
    if (!_scope || !identical(request, _request) || request.isCancelled ||
        !_session.isCurrentBearer(lease)) {
      throw const NoWorkspaceSession();
    }
    _lease = lease;
    _cleanup = _session.registerAccessCleanup(lease, () {
      if (mounted && !_retired) setState(_retire);
    });
    _expiry = Timer.periodic(const Duration(milliseconds: 250), (_) => _changed());
    return lease;
  }

  void _fail(CancelToken request) {
    if (!mounted || !identical(request, _request)) return;
    if (!_scope || (_lease != null && !_current)) {
      setState(_retire);
      return;
    }
    setState(() {
      _clear();
      _unavailable = true;
    });
  }

  Future<void> _load({required int issued, ClosedStaffSurveyPage? expected, bool next = false}) async {
    if (!_scope || issued != _controlGeneration || _request != null || _definition != null ||
        !identical(expected, _page) || (next && !(expected?.hasNext ?? false))) {
      return;
    }
    final request = CancelToken();
    setState(() {
      _clear();
      _request = request;
    });
    try {
      final lease = await _openLease(request);
      final page = await _runtime.directory.readClosedStaffSurveyPage(
        _school, lease, after: next ? expected : null, cancel: request,
      );
      if (!_accept(request)) return;
      setState(() {
        _request = null;
        _page = page;
      });
    } catch (_) {
      _fail(request);
    }
  }

  Future<void> _select(int issued, ClosedStaffSurveyPage page, ClosedStaffSurveyChoice row) async {
    if (!_current || issued != _controlGeneration || _request != null || !identical(page, _page) ||
        !page.surveys.any((choice) => identical(choice, row))) {
      return;
    }
    final request = CancelToken();
    final lease = _lease!;
    setState(() {
      _clear();
      _request = request;
    });
    try {
      final found = await _runtime.directory.readExactClosedStaffSurvey(
        _school, page, row, lease, cancel: request,
      );
      if (!_accept(request)) return;
      setState(() {
        _request = null;
        _definition = found;
      });
    } catch (_) {
      _fail(request);
    }
  }

  void _exit() {
    if (!mounted) return;
    _retire();
    widget.exit();
  }

  @override
  Widget build(BuildContext context) {
    if (!_retired && (!_scope || (_lease != null && !_current))) _retire();
    final page = _page, definition = _definition, issued = _controlGeneration;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const _Heading('Closed survey definitions', 'Read only'),
        const Text('These are the recorded questions and choices, not responses, turnout or aggregate results.'),
        if (_retired)
          const Text('The exact survey view is no longer available. Return for a fresh selection.')
        else if (_request != null)
          const LinearProgressIndicator(semanticsLabel: 'Checking private survey definition')
        else if (definition != null) ...[
          Text(definition.title),
          Text('Closed · Revision ${definition.revision}'),
          for (final (index, question) in definition.questions.indexed) ...[
            Text('${index + 1}. ${question.prompt}'),
            for (final (option, label) in question.choices.indexed)
              Text('${option + 1}. $label'),
          ],
          OutlinedButton(
            onPressed: () {
              if (!_current || issued != _controlGeneration ||
                  !identical(definition, _definition)) {
                return;
              }
              setState(_clear);
            },
            child: const Text('Back to closed definitions'),
          ),
        ] else ...[
          if (_unavailable)
            Semantics(liveRegion: true,
              child: const Text('This private survey observation could not be verified. No status was inferred.')),
          OutlinedButton(
            onPressed: () => _load(issued: issued, expected: page),
            child: Text(page == null ? 'Load closed definitions' : 'Refresh closed definitions'),
          ),
          if (page != null) ...[
            if (page.surveys.isEmpty)
              const Text('No closed definitions on this page.'),
            for (final row in page.surveys)
              OutlinedButton(
                onPressed: () => _select(issued, page, row),
                child: Text('View closed definition: ${row.title} · Revision ${row.revision}'),
              ),
            if (page.hasNext)
              OutlinedButton(
                onPressed: () => _load(issued: issued, expected: page, next: true),
                child: const Text('Next closed definitions page'),
              ),
          ],
        ],
        TextButton(onPressed: _exit, child: const Text('Return to survey drafts')),
      ],
    );
  }
}
