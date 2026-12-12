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

  bool get _current =>
      mounted &&
      identical(widget.runtime.session, _session) &&
      widget.school.canEditStaffSurveyDrafts &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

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
    _request?.cancel();
    _request = null;
    _list = null;
    _hideDraft();
    _status = null;
    _showClosure = false;
  }

  void _stateChanged() {
    if (mounted && !_current) setState(_forget);
  }

  @override
  void didUpdateWidget(covariant _StaffSurveyDraftEditorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current ||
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
    if (!_current || _request != null) return;
    final request = CancelToken();
    setState(() {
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
        _request != null ||
        !(_list?.drafts.contains(entry) ?? false)) {
      return;
    }
    final request = CancelToken();
    setState(() {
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
    if (!_current || _request != null || !identical(_definition, definition)) {
      return;
    }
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

  void _move<T>(List<T> fields, int index, int by) {
    if (index + by < 0 || index + by >= fields.length) return;
    setState(() => fields.insert(index + by, fields.removeAt(index)));
  }

  Widget _field(_DraftSurveyField field, String label, int max) =>
      TextFormField(
        key: ObjectKey(field),
        initialValue: field.value,
        maxLength: max,
        decoration: InputDecoration(labelText: label),
        onChanged: (value) => field.value = value,
      );

  Widget _editableQuestion(_DraftSurveyQuestionFields q, int index) => Card(
    key: ObjectKey(q),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _field(q.prompt, 'Question ${index + 1}', 200),
          for (final (i, choice) in q.choices.indexed)
            Column(
              key: ObjectKey(choice),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _field(choice, 'Question ${index + 1}, choice ${i + 1}', 80),
                Wrap(
                  children: [
                    TextButton(
                      onPressed: i == 0 ? null : () => _move(q.choices, i, -1),
                      child: Text('Move choice ${i + 1} up'),
                    ),
                    TextButton(
                      onPressed: i == q.choices.length - 1
                          ? null
                          : () => _move(q.choices, i, 1),
                      child: Text('Move choice ${i + 1} down'),
                    ),
                    TextButton(
                      onPressed: q.choices.length <= 2
                          ? null
                          : () => setState(() => q.choices.removeAt(i)),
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
                    : () =>
                          setState(() => q.choices.add(_DraftSurveyField(''))),
                child: Text('Add choice to question ${index + 1}'),
              ),
              TextButton(
                onPressed: index == 0
                    ? null
                    : () => _move(_questions, index, -1),
                child: Text('Move question ${index + 1} up'),
              ),
              TextButton(
                onPressed: index == _questions.length - 1
                    ? null
                    : () => _move(_questions, index, 1),
                child: Text('Move question ${index + 1} down'),
              ),
              TextButton(
                onPressed: _questions.length <= 1
                    ? null
                    : () => setState(() => _questions.removeAt(index)),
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
    if (!_current) return const SizedBox.shrink();
    if (_showClosure) {
      return _StaffSurveyClosurePane(
        school: widget.school,
        runtime: widget.runtime,
        exit: () => setState(() => _showClosure = false),
      );
    }
    final list = _list, definition = _definition;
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
            onPressed: () => setState(() => _review = null),
            child: const Text('Return to draft edits'),
          ),
        ] else if (definition != null) ...[
          Text(definition.guidance),
          _field(_title!, 'Draft title', 120),
          for (final (i, q) in _questions.indexed) _editableQuestion(q, i),
          OutlinedButton(
            onPressed: _questions.length >= 8
                ? null
                : () => setState(
                    () => _questions.add(
                      _DraftSurveyQuestionFields('', ['', '']),
                    ),
                  ),
            child: const Text('Add question'),
          ),
          FilledButton(
            onPressed: () => _prepare(definition),
            child: const Text('Review draft edits'),
          ),
          TextButton(
            onPressed: () => _load(),
            child: const Text('Discard edits and return to draft list'),
          ),
        ] else ...[
          TextButton(
            onPressed: () => setState(() => _showClosure = true),
            child: const Text('Manage open staff surveys'),
          ),
          OutlinedButton(
            onPressed: () => _load(),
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
                onPressed: () => _load(list),
                child: const Text('Next staff survey drafts'),
              ),
          ],
        ],
      ],
    );
  }
}
