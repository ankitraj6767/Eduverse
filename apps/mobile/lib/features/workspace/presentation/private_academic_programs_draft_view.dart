part of 'workspace_screen.dart';

class _PrivateAcademicProgramsDraftView extends StatefulWidget {
  const _PrivateAcademicProgramsDraftView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_PrivateAcademicProgramsDraftView> createState() =>
      _PrivateAcademicProgramsDraftViewState();
}

class _PrivateAcademicProgramsDraftViewState
    extends State<_PrivateAcademicProgramsDraftView> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  CancelToken? _pending;
  PrivateAcademicProgramsDraft? _draft;
  String? _error;
  bool _authoring = false;

  bool get _current =>
      mounted &&
      identical(_school, widget.school) &&
      identical(_runtime, widget.runtime) &&
      _school.canReadPrivateAcademicProgramsDraft &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_privacyChanged);
  }

  void _privacyChanged() {
    if (mounted && !_current) setState(_forget);
  }

  void _forget() {
    _pending?.cancel();
    _pending = null;
    _draft = null;
    _error = null;
    _authoring = false;
  }

  @override
  void didUpdateWidget(covariant _PrivateAcademicProgramsDraftView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _forget();
  }

  @override
  void dispose() {
    _session.removeListener(_privacyChanged);
    _forget();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_current || _pending != null) return;
    final token = CancelToken();
    setState(() {
      _forget();
      _pending = token;
    });
    bool stillCurrent() =>
        _current && identical(_pending, token) && !token.isCancelled;
    try {
      final draft = await _runtime.directory.readPrivateAcademicProgramsDraft(
        _school,
        cancel: token,
      );
      if (!stillCurrent()) return;
      setState(() {
        _pending = null;
        _draft = draft;
      });
    } catch (_) {
      if (!stillCurrent()) return;
      setState(() {
        _pending = null;
        _error =
            'The saved Academic Programs draft could not be verified. '
            'No draft content is shown.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    if (_authoring) {
      return _PrivateProgramsAuthorView(school: _school, runtime: _runtime,
        close: () => setState(_forget));
    }
    final draft = _draft;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _Heading('Private Academic Programs draft', _school.displayName),
        const Text(
          'Read the current saved draft. This is not a public preview and '
          'does not edit or publish anything.',
        ),
        if (_pending == null)
          OutlinedButton(onPressed: () => setState(() {
            _forget();
            _authoring = true;
          }), child: const Text('Review private Academic Programs authoring')),
        if (_pending != null)
          const LinearProgressIndicator(semanticsLabel: 'Checking saved draft')
        else ...[
          if (_error case final message?)
            Semantics(liveRegion: true, child: Text(message)),
          OutlinedButton(
            onPressed: _load,
            child: Text(
              _error != null
                  ? 'Check this same draft again'
                  : draft == null
                  ? 'Load saved draft'
                  : 'Recheck saved draft',
            ),
          ),
          if (draft != null)
            if (draft.title case final title?) ...[
              Text('Saved draft revision ${draft.revision}'),
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              for (final block in draft.blocks) ...[
                Text(
                  block.heading,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (block.body case final body?) Text(body),
                for (final item in block.items) ...[
                  Text(item.title),
                  Text(item.summary),
                ],
              ],
            ] else
              const Text('There is no saved Academic Programs draft.'),
        ],
      ],
    );
  }
}

class _PrivateProgramsPublisherView extends StatefulWidget {
  const _PrivateProgramsPublisherView({super.key, required this.school, required this.runtime});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  @override
  State<_PrivateProgramsPublisherView> createState() => _PrivateProgramsPublisherViewState();
}

class _PrivateProgramsPublisherViewState extends State<_PrivateProgramsPublisherView> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  CancelToken? _pending;
  PrivateProgramsPublication? _basis;
  ReviewedProgramsPublication? _review;
  ProgramsPublicationOutcome? _outcome;
  bool _failed = false;

  bool get _current => mounted && identical(_school, widget.school) && identical(_runtime, widget.runtime) &&
      _school.canReviewPrivateProgramsPublication && _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended && _session.generation == _generation && _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_privacyChanged);
  }
  void _forget() {
    _pending?.cancel();
    _pending = null;
    _basis = null;
    _review?.forget();
    _review = null;
    _outcome = null;
    _failed = false;
  }
  void _privacyChanged() {
    if (mounted && !_current) setState(_forget);
  }
  @override
  void didUpdateWidget(covariant _PrivateProgramsPublisherView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _forget();
  }
  @override
  void dispose() {
    _session.removeListener(_privacyChanged);
    _forget();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_current || _pending != null) return;
    final request = CancelToken();
    setState(() { _forget(); _pending = request; });
    PrivateProgramsPublication? basis;
    try {
      basis = await _runtime.directory.readPrivateProgramsPublication(_school, cancel: request);
    } catch (_) {
      // No current publication basis, no review content.
    }
    if (!_current || !identical(_pending, request)) return;
    setState(() { _pending = null; _basis = basis; _failed = basis == null; });
  }
  Future<void> _prepare(bool publish) async {
    final basis = _basis;
    if (!_current || _pending != null || basis == null || _review != null ||
        !_runtime.directory.canPrepareProgramsPublication(_school, basis, publish: publish)) {
      return;
    }
    final request = CancelToken();
    setState(() => _pending = request);
    ReviewedProgramsPublication? review;
    try {
      review = await _runtime.directory.prepareProgramsPublication(_school, basis, publish: publish, cancel: request);
    } catch (_) {
      // Stale draft/pointer, changed actor authority, no action.
    }
    if (!_current || !identical(_pending, request)) {
      review?.forget();
      return;
    }
    setState(() {
      _pending = null;
      _review = review;
      if (review == null) {
        _basis = null;
        _failed = true;
      }
    });
  }
  Future<void> _confirm({bool checkOnly = false}) async {
    final review = _review;
    if (!_current || _pending != null || review == null ||
        (checkOnly ? _outcome != ProgramsPublicationOutcome.uncertain : _outcome != null)) {
      return;
    }
    final request = CancelToken();
    setState(() => _pending = request);
    final outcome = checkOnly
        ? await _runtime.directory.checkProgramsPublication(_school, review, cancel: request)
        : await _runtime.directory.confirmProgramsPublication(_school, review, cancel: request);
    if (!_current || !identical(_pending, request)) return;
    setState(() {
      _pending = null;
      _basis = null;
      _outcome = outcome;
      if (outcome != ProgramsPublicationOutcome.uncertain) {
        review.forget();
        _review = null;
      }
    });
  }
  List<Widget> _draftRows(PrivateAcademicProgramsDraft? draft) => [
    if (draft != null) ...[
      Text('Latest private draft revision ${draft.revision}'),
      Text(draft.title ?? '', style: Theme.of(context).textTheme.titleLarge),
      for (final block in draft.blocks) ...[
        Text(block.heading, style: Theme.of(context).textTheme.titleMedium),
        if (block.body case final body?) Text(body),
        for (final item in block.items) ...[
          Text(item.title), Text(item.summary),
        ],
      ],
    ] else
      const Text('There is no saved Academic Programs draft.'),
  ];

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final basis = _basis, review = _review, outcome = _outcome;
    return ListView(padding: const EdgeInsets.all(16), children: [
      _Heading('Academic Programs publication review', _school.displayName),
      const Text('Separate publication authority only. The private latest draft is not necessarily public. '
          'No author editing, school branding or access grants are changed here.'),
      if (_pending != null)
        const LinearProgressIndicator(semanticsLabel: 'Checking publication review')
      else if (outcome != null) ...[
        Semantics(liveRegion: true, child: Text(switch (outcome) {
          ProgramsPublicationOutcome.recorded => 'The exact publication pointer change was recorded and verified.',
          ProgramsPublicationOutcome.observed => 'The exact publication pointer change was observed. This check does not prove which attempt recorded it.',
          ProgramsPublicationOutcome.notSent => 'The exact current publication review could not be verified. No change was sent.',
          ProgramsPublicationOutcome.uncertain => 'The pointer change could not be confirmed. It may already be recorded. Check the exact pointer only; do not resend.',
        })),
        if (outcome == ProgramsPublicationOutcome.uncertain)
          OutlinedButton(onPressed: () => _confirm(checkOnly: true), child: const Text('Check recorded Programs pointer only'))
        else ...[
          if (outcome != ProgramsPublicationOutcome.notSent)
            const Text('Recorded pointer evidence is not proof of current public delivery or website availability.'),
          OutlinedButton(onPressed: _load, child: const Text('Recheck publication review')),
        ],
      ] else if (basis != null && review != null) ...[
        Text('Reviewed publication revision ${basis.publicationRevision}'),
        Text(review.publish ? 'Publish exact draft revision ${review.draftRevision}' :
            'Withdraw exact published draft pointer ${review.draftRevision}'),
        if (review.publish) ..._draftRows(basis.draft),
        const Text('Confirm only this exact pointer change; a newer revision requires its own review.'),
        FilledButton(onPressed: _confirm, child: const Text('Confirm exact Programs pointer change')),
        OutlinedButton(onPressed: _load, child: const Text('Cancel and recheck publication')),
      ] else ...[
        if (_failed)
          const Text('The exact publication review could not be verified. No private draft or action is shown.'),
        OutlinedButton(onPressed: _load, child: Text(basis == null ? 'Load publication review' : 'Recheck publication review')),
        if (basis != null) ...[
          Text('Publication revision ${basis.publicationRevision}'),
          Text(basis.publishedDraftRevision == null ? 'No published draft pointer recorded' :
              'Published draft pointer revision ${basis.publishedDraftRevision}'),
          ..._draftRows(basis.draft),
          if (_runtime.directory.canPrepareProgramsPublication(_school, basis, publish: true))
            OutlinedButton(onPressed: () => _prepare(true), child: const Text('Review exact Programs publication')),
          if (_runtime.directory.canPrepareProgramsPublication(_school, basis, publish: false))
            OutlinedButton(onPressed: () => _prepare(false), child: const Text('Review exact Programs withdrawal')),
        ],
      ],
    ]);
  }
}

class _PrivateProgramsAuthorView extends StatefulWidget {
  const _PrivateProgramsAuthorView({required this.school, required this.runtime, required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback close;
  @override
  State<_PrivateProgramsAuthorView> createState() => _PrivateProgramsAuthorViewState();
}

class _PrivateProgramsAuthorViewState extends State<_PrivateProgramsAuthorView> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation, _epoch = _session.protectedReadEpoch;
  final _life = CancelToken();
  final _fields = <TextEditingController>[];
  AccessLease? _lease;
  ReviewedProgramsAuthor? _owner;
  VoidCallback? _unregister;
  Timer? _watch;
  CancelToken? _sendToken;
  ProgramsAuthorOutcome? _outcome;
  bool _closed = false, _possible = false, _opening = false, _invalid = false;
  bool get _scope => mounted && !_closed && identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) && _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch && _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended && _school.canReadPrivateAcademicProgramsDraft &&
      (_lease == null || _session.isCurrentBearer(_lease!));

  @override
  void initState() {
    super.initState();
    _session.addListener(_changed);
  }

  void _clearFields() {
    for (final field in _fields) {
      field.clear();
    }
  }

  void _retire() {
    if (_closed) {
      return;
    }
    _possible = _owner?.mayHaveSent == true;
    _closed = true;
    _owner?.forget();
    _owner = null;
    _life.cancel();
    _sendToken?.cancel();
    _sendToken = null;
    _lease = null;
    _unregister?.call();
    _unregister = null;
    _watch?.cancel();
    _watch = null;
    _clearFields();
    _outcome = null;
  }

  void _changed() {
    if (!_scope && !_closed) {
      setState(_retire);
    }
  }

  @override
  void didUpdateWidget(covariant _PrivateProgramsAuthorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_scope) {
      _retire();
    }
  }

  @override
  void dispose() {
    _retire();
    _session.removeListener(_changed);
    for (final field in _fields) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _open() async {
    if (!_scope || _opening || _owner != null) {
      return;
    }
    setState(() => _opening = true);
    _watch = Timer.periodic(const Duration(milliseconds: 250), (_) => _changed());
    try {
      final lease = await _session.access();
      if (!_scope || !_session.isCurrentBearer(lease)) {
        throw StateError('Unavailable');
      }
      _lease = lease;
      _unregister = _session.registerAccessCleanup(lease, () {
        if (mounted && !_closed) {
          _retire();
          unawaited(Future<void>.microtask(() {
            if (mounted && _closed) {
              setState(() {});
            }
          }));
        }
      });
      final owner = await _runtime.directory.openProgramsAuthor(_school, lease, lifetime: _life);
      if (!_scope || !owner.current) {
        owner.forget();
        return;
      }
      setState(() {
        _owner = owner;
        _opening = false;
        for (final text in owner.fields) {
          _fields.add(TextEditingController(text: text));
        }
      });
    } catch (_) {
      if (mounted && !_closed) {
        setState(_retire);
      }
    }
  }

  Future<void> _review() async {
    final owner = _owner;
    if (!_scope || owner == null || _sendToken != null || _outcome != null) {
      return;
    }
    FocusScope.of(context).unfocus();
    final request = CancelToken();
    setState(() {
      _sendToken = request;
      _invalid = false;
    });
    final reviewed = await owner.review([for (final field in _fields) field.text], cancel: request);
    if (!_scope || !identical(_sendToken, request)) {
      return;
    }
    setState(() {
      _sendToken = null;
      if (!owner.current) {
        _retire();
      } else {
        _invalid = !reviewed;
      }
    });
  }

  Future<void> _save() async {
    final owner = _owner;
    if (!_scope || owner == null || owner.proposed == null || _sendToken != null || _outcome != null) {
      return;
    }
    final request = CancelToken();
    setState(() {
      _sendToken = request;
      _clearFields();
    });
    final outcome = await _runtime.directory.confirmProgramsAuthor(_school, owner, confirmed: true, cancel: request);
    if (!_scope || !identical(_sendToken, request)) {
      return;
    }
    setState(() {
      _sendToken = null;
      _outcome = outcome;
      _owner = null;
      _watch?.cancel();
      _watch = null;
    });
  }

  List<({String label, int max})> _labels(ProgramsAuthorDocument before) => [
    (label: 'Page title', max: 100),
    if (before.revision == 0) ...[
      (label: 'Programs heading', max: 100), (label: 'Program 1 title', max: 100),
      (label: 'Program 1 summary', max: 250),
    ] else
      for (var i = 0; i < before.blocks.length; i++) ...[
        (label: '${before.kinds[i]} heading', max: 100),
        if (before.blocks[i].body != null)
          (label: '${before.kinds[i]} text', max: 480)
        else
          for (var j = 0; j < before.blocks[i].items.length; j++) ...[
            (label: 'Program ${j + 1} title', max: 100),
            (label: 'Program ${j + 1} summary', max: 250),
          ],
      ],
  ];

  @override
  Widget build(BuildContext context) {
    if (!_scope) {
      _retire();
    }
    final owner = _owner;
    final before = _closed ? null : owner?.before;
    final proposed = _closed ? null : owner?.proposed;
    return ListView(padding: const EdgeInsets.all(16), children: [
      _Heading('Private Academic Programs authoring', _school.displayName),
      const Text('Save one reviewed private revision only. No publication, website activation or public delivery. Use neutral plain text, no personal details or links.'),
      if (_closed)
        Text(_possible ? 'Draft may have been recorded. Do not resend. Reopen the read-only draft to observe current content.' :
            'Private authoring view closed. No draft content is available.')
      else if (_outcome case final outcome?) ...[
        Semantics(liveRegion: true, child: Text(switch (outcome) {
          ProgramsAuthorOutcome.recorded => 'The confirmed draft receipt and matching current revision were verified.',
          ProgramsAuthorOutcome.uncertain => 'The draft could not be confirmed. It may be recorded. Do not resend. Reopen the read-only draft to observe current content; observation does not prove which attempt saved it.',
          ProgramsAuthorOutcome.notSent => 'The exact current draft could not be verified. No change was sent.',
        })),
      ] else if (_sendToken != null)
        const LinearProgressIndicator(semanticsLabel: 'Checking private proposal or confirmed save')
      else if (before == null) ...[
        if (_opening)
          const LinearProgressIndicator(semanticsLabel: 'Checking exact author draft')
        else
          FilledButton(onPressed: _open, child: const Text('Load exact draft for authoring')),
      ] else if (proposed != null) ...[
        Text('Review private revision ${proposed.revision}'),
        const Text('Canonical private proposal only. Not yet saved.'),
        Text(proposed.title!),
        for (var i = 0; i < proposed.blocks.length; i++) ...[
          Text(proposed.kinds[i]),
          Text(proposed.blocks[i].heading),
          if (proposed.blocks[i].body case final body?) Text(body),
          for (final item in proposed.blocks[i].items) ...[Text(item.title), Text(item.summary)],
        ],
        FilledButton(onPressed: _save, child: const Text('Confirm save exact private Programs draft')),
        OutlinedButton(onPressed: () => setState(owner!.discard), child: const Text('Keep editing private draft')),
      ] else ...[
        Text(before.revision == 0 ? 'First private draft, revision 0' : 'Editing exact private draft revision ${before.revision}'),
        for (final (index, spec) in _labels(before).indexed)
          TextField(key: ValueKey('program-author-field-$index'), controller: _fields[index],
            maxLength: spec.max, autocorrect: false, enableSuggestions: false,
            decoration: InputDecoration(labelText: spec.label)),
        if (_invalid) const Text('Enter changed, bounded neutral plain text with distinct program titles and no links.'),
        FilledButton(onPressed: _review, child: const Text('Review exact private Programs draft')),
      ],
      OutlinedButton(onPressed: widget.close, child: const Text('Close private Programs authoring')),
    ]);
  }
}
