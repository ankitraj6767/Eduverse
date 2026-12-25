part of 'workspace_screen.dart';

class _StaffGradeScalesView extends StatefulWidget {
  const _StaffGradeScalesView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffGradeScalesView> createState() => _StaffGradeScalesViewState();
}

class _StaffGradeScalesViewState extends State<_StaffGradeScalesView> {
  StaffGradeScale? _selection;
  StaffGradeScale? _creationBasis;
  bool _creationOpen = false;

  void _openCreation(StaffGradeScale? basis) {
    if (!widget.runtime.directory.canReviewStaffGradeScaleVersion(widget.school)) {
      return;
    }
    setState(() {
      _selection = null;
      _creationBasis = basis;
      _creationOpen = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final selected = _selection;
    if (_creationOpen) {
      return _StaffGradeVersionEditor(
        school: school,
        runtime: runtime,
        initialBasis: () => _creationBasis,
        onForgetBasis: () => _creationBasis = null,
        onExit: () => setState(() {
          _creationBasis = null;
          _creationOpen = false;
        }),
      );
    }
    if (selected == null) {
      return _WorkspacePager<StaffGradeScalesPage, StaffGradeScalesCursor>(
        load: (after, cancel) => runtime.directory.staffGradeScales(
          school,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Exam grading scales could not be loaded',
        content: (data, page, first, next) => _List(
          count: data.rows.length + 3,
          item: (_, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Heading(
                    'Exam grading scales',
                    '${school.displayName} · Latest configured versions · Read only',
                  ),
                  OutlinedButton(
                    onPressed: () => _openCreation(null),
                    child: const Text('Review an initial grading scale version'),
                  ),
                ],
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh grading scales',
              );
            }
            if (index == data.rows.length + 2) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.rows.isEmpty
                    ? (page == 1
                          ? 'No grading scales were found.'
                          : 'No more grading scales were found.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final row = data.rows[index - 2];
            return Card(
              child: ListTile(
                title: Text(row.label),
                subtitle: Text('Version ${row.version}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() => _selection = row),
              ),
            );
          },
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
          child: TextButton(
            onPressed: () => setState(() => _selection = null),
            child: const Text('Back to grading scales'),
          ),
        ),
        Expanded(
          child: _WorkspacePager<List<StaffGradeBand>, Never>(
            load: (_, cancel) => runtime.directory.staffGradeScaleBands(
              school,
              selected,
              cancel: cancel,
            ),
            signOut: runtime.session.signOut,
            errorTitle: 'Grading thresholds could not be loaded',
            content: (bands, page, first, _) => _List(
              count: bands.length + 3,
              item: (_, index) {
                if (index == 0) {
                  return _Heading(
                    selected.label,
                    'Version ${selected.version} · Read only\n'
                    'These are grading thresholds, not student results.',
                  );
                }
                if (index == 1) {
                  return _WorkspacePageStart(
                    page: page,
                    first: first,
                    label: 'Refresh thresholds',
                  );
                }
                if (index == 2) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      OutlinedButton(
                        onPressed: () => _openCreation(selected),
                        child: const Text('Review a next grading scale version'),
                      ),
                      _StaffGradeExample(
                        // A refreshed list has a new proof identity.
                        key: ObjectKey(bands),
                        bands: bands,
                      ),
                    ],
                  );
                }
                final band = bands[index - 3];
                return Card(
                  child: ListTile(
                    title: Text(band.label),
                    subtitle: Text('Minimum: ${band.minimumPercent}'),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _StaffGradeExample extends StatefulWidget {
  const _StaffGradeExample({required this.bands, super.key});

  final List<StaffGradeBand> bands;

  @override
  State<_StaffGradeExample> createState() => _StaffGradeExampleState();
}

class _StaffGradeExampleState extends State<_StaffGradeExample> {
  final _earned = TextEditingController();
  final _maximum = TextEditingController();
  bool _open = false;
  bool _invalid = false;
  StaffGradeBand? _matched;

  @override
  void dispose() {
    _earned.dispose();
    _maximum.dispose();
    super.dispose();
  }

  void _clear() {
    if (_matched == null && !_invalid) return;
    setState(() {
      _matched = null;
      _invalid = false;
    });
  }

  void _check() {
    final matched = previewStaffGradeBand(
      widget.bands,
      _earned.text,
      _maximum.text,
    );
    setState(() {
      _invalid = matched == null;
      _matched = matched;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_open) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton(
          onPressed: () => setState(() => _open = true),
          child: const Text('Preview an example grade'),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            const Text(
              'Example only for this scale version. Not an official result or '
              'a student record. Nothing is saved or sent.',
            ),
            TextField(
              controller: _earned,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Example points earned',
              ),
              onChanged: (_) => _clear(),
            ),
            TextField(
              controller: _maximum,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Example maximum points',
              ),
              onChanged: (_) => _clear(),
            ),
            FilledButton(
              onPressed: _check,
              child: const Text('Check example grade'),
            ),
            if (_invalid)
              Semantics(
                liveRegion: true,
                child: const Text(
                  'Enter 0 to 999999.99 with up to two decimal places. '
                  'Maximum points must be positive and at least the points earned.',
                ),
              ),
            if (_matched case final matched?)
              Semantics(
                liveRegion: true,
                child: Text('Example grade: ${matched.label}'),
              ),
          ],
        ),
      ),
    );
  }
}

class _GradeVersionFields {
  final minimum = TextEditingController();
  final label = TextEditingController();

  void clear() {
    minimum.clear();
    label.clear();
  }

  void dispose() {
    minimum.dispose();
    label.dispose();
  }
}

class _StaffGradeVersionEditor extends StatefulWidget {
  const _StaffGradeVersionEditor({
    required this.school,
    required this.runtime,
    required this.initialBasis,
    required this.onForgetBasis,
    required this.onExit,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StaffGradeScale? Function() initialBasis;
  final VoidCallback onForgetBasis;
  final VoidCallback onExit;

  @override
  State<_StaffGradeVersionEditor> createState() => _StaffGradeVersionEditorState();
}

class _StaffGradeVersionEditorState extends State<_StaffGradeVersionEditor> {
  final _key = TextEditingController();
  final _label = TextEditingController();
  final _bands = <_GradeVersionFields>[_GradeVersionFields()];
  final _lifetime = CancelToken();
  StaffGradeScale? _basis;
  AccessLease? _lease;
  VoidCallback? _cleanup;
  Timer? _expiry;
  ReviewedStaffGradeScaleVersion? _review;
  StaffGradeScaleVersionOutcome? _outcome;
  bool _loading = true;
  bool _locked = false;
  bool _busy = false;
  bool _confirmed = false;
  bool _attempted = false;
  bool _invalid = false;

  bool get _current {
    final lease = _lease;
    return mounted && !_locked && !_lifetime.isCancelled && lease != null &&
        widget.runtime.session.isCurrentBearer(lease);
  }

  @override
  void initState() {
    super.initState();
    _basis = widget.initialBasis();
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      final session = widget.runtime.session;
      final directory = widget.runtime.directory;
      final lease = await session.access();
      if (!mounted || _lifetime.isCancelled) return;
      if (!session.isCurrentBearer(lease) ||
          !directory.canReviewStaffGradeScaleVersion(widget.school)) {
        throw const DirectoryFailure(DirectoryFailureKind.forbidden);
      }
      _lease = lease;
      _cleanup = session.registerAccessCleanup(lease, () {
        if (mounted && identical(_lease, lease)) setState(_forget);
      });
      _expiry = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (mounted && identical(_lease, lease) && !_current) setState(_forget);
      });
      final selected = _basis;
      if (selected != null) {
        // A stale list or previously displayed point cannot silently become
        // the new editor's basis. Prove the same selected immutable version.
        await directory.staffGradeScaleBands(widget.school, selected, cancel: _lifetime);
      }
      if (!_current) return;
      setState(() => _loading = false);
    } catch (_) {
      if (mounted && !_lifetime.isCancelled) setState(_forget);
    }
  }

  void _forget() {
    _locked = true;
    _lifetime.cancel();
    _cleanup?.call();
    _cleanup = null;
    _expiry?.cancel();
    _expiry = null;
    _lease = null;
    _review?.forget();
    _review = null;
    _basis = null;
    _outcome = null;
    _confirmed = false;
    _invalid = false;
    _key.clear();
    _label.clear();
    for (final row in _bands) {
      row.clear();
    }
    widget.onForgetBasis();
  }

  @override
  void dispose() {
    _forget();
    _key.dispose();
    _label.dispose();
    for (final row in _bands) {
      row.dispose();
    }
    super.dispose();
  }

  void _exit() {
    // Do not trigger a protected catalogue read while suspended.
    if (widget.runtime.session.phase != SessionPhase.signedIn ||
        widget.runtime.session.protectedReadsSuspended) {
      return;
    }
    _forget();
    widget.onExit();
  }

  Future<void> _prepare() async {
    if (!_current || _busy || _review != null || _attempted) return;
    FocusScope.of(context).unfocus();
    final proposed = [
      for (final row in _bands)
        (minimumPercent: row.minimum.text, gradeLabel: row.label.text),
    ];
    final selected = _basis;
    final directory = widget.runtime.directory;
    setState(() {
      _busy = true;
      _invalid = false;
    });
    try {
      final review = selected == null
          ? await directory.reviewInitialStaffGradeScaleVersion(
              widget.school, _key.text, _label.text, proposed, cancel: _lifetime)
          : await directory.reviewNextStaffGradeScaleVersion(
              widget.school, selected, _label.text, proposed, cancel: _lifetime);
      if (!_current) {
        review.forget();
        return;
      }
      setState(() {
        _review = review;
        _busy = false;
      });
    } catch (_) {
      if (!_current) return;
      setState(() {
        _busy = false;
        _invalid = true;
      });
    }
  }

  Future<void> _confirm() async {
    final review = _review;
    final directory = widget.runtime.directory;
    if (!_current || _busy || _attempted || !_confirmed || review == null ||
        !directory.canConfirmStaffGradeScaleVersion(widget.school, review)) {
      return;
    }
    setState(() {
      _attempted = true;
      _busy = true;
    });
    final outcome = await directory.confirmStaffGradeScaleVersion(widget.school,
        review, confirmed: true, cancel: _lifetime);
    if (!_current || !identical(review, _review)) return;
    setState(() {
      _outcome = outcome;
      _busy = false;
    });
  }

  Future<void> _check() async {
    final review = _review;
    if (!_current || _busy || review == null || !review.mayCheck) return;
    setState(() => _busy = true);
    final outcome = await widget.runtime.directory.checkStaffGradeScaleVersion(
        widget.school, review, cancel: _lifetime);
    if (!_current || !identical(review, _review)) return;
    setState(() {
      _outcome = outcome;
      _busy = false;
    });
  }

  void _editAgain() {
    if (!_current || _busy || _attempted) return;
    setState(() {
      _review?.forget();
      _review = null;
      _confirmed = false;
    });
  }

  Widget _input(TextEditingController controller, String label, {
    int maximum = 100, bool decimal = false,
  }) => TextField(
    controller: controller,
    maxLength: maximum,
    keyboardType: decimal ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
    autocorrect: false,
    enableSuggestions: false,
    decoration: InputDecoration(labelText: label),
  );

  @override
  Widget build(BuildContext context) {
    if (_lease != null && !_current) _forget();
    if (_locked) {
      return _Notice(
        'Grading scale review access changed',
        'Any dispatched version may have been recorded. Nothing will be sent again automatically. Reopen grading scales online and start a fresh selection.',
        actions: [('Return to grading scales', _exit)],
      );
    }
    if (_loading) return const _Busy();
    final review = _review;
    final basis = _basis;
    return _List(
      count: 2,
      item: (_, index) => index == 0
          ? _Heading(
              'Create immutable grading scale version',
              'Metadata only. Existing versions and student records are not changed.',
            )
          : Column(
              spacing: 12,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextButton(onPressed: _busy ? null : _exit, child: const Text('Return to grading scales')),
                if (review == null && !_busy) ...[
                  if (basis == null) ...[
                    const Text('Propose an initial key. Its availability will only be determined by the server when confirmed.'),
                    _input(_key, 'Scale key', maximum: 40),
                  ] else
                    Text('Selected existing version: ${basis.label} · Version ${basis.version}'),
                  _input(_label, 'New scale label'),
                  const Text('Enter 1–20 bands in strictly descending percentage order, with a final minimum of zero. Use at most two decimal places.'),
                  for (var i = 0; i < _bands.length; i++) ...[
                    _input(_bands[i].minimum, 'Band ${i + 1} minimum percent', maximum: 6, decimal: true),
                    _input(_bands[i].label, 'Band ${i + 1} grade label', maximum: 24),
                    if (_bands.length > 1)
                      TextButton(
                        onPressed: () {
                          final removed = _bands.removeAt(i);
                          removed.clear();
                          setState(() {});
                          WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
                        },
                        child: Text('Remove band ${i + 1}'),
                      ),
                  ],
                  if (_bands.length < 20)
                    OutlinedButton(onPressed: () => setState(() => _bands.add(_GradeVersionFields())), child: const Text('Add grading band')),
                  if (_invalid)
                    const Text('Review unavailable. Check the key, label, descending bands, zero coverage and current access.'),
                  FilledButton(onPressed: _prepare, child: const Text('Review proposed version')),
                ],
                if (review != null && !_busy && !_attempted) ...[
                  Text('Scale key: ${review.key}'),
                  Text('Proposed label: ${review.label}'),
                  Text('Expected current version: ${review.expectedVersion}'),
                  for (final row in review.bands) Text('${row.minimumPercent}% · ${row.gradeLabel}'),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _confirmed,
                    onChanged: (value) => setState(() => _confirmed = value ?? false),
                    title: const Text('I confirm this exact immutable version.'),
                  ),
                  FilledButton(onPressed: _confirmed ? _confirm : null, child: const Text('Confirm version creation')),
                  TextButton(onPressed: _editAgain, child: const Text('Return to proposal')),
                ],
                if (_busy) const _Busy(),
                if (_outcome case final outcome?)
                  Semantics(
                    liveRegion: true,
                    child: Text(switch (outcome) {
                      StaffGradeScaleVersionOutcome.recorded => 'New immutable grading scale version recorded.',
                      StaffGradeScaleVersionOutcome.observed => 'The exact immutable version was observed later. This is not proof of the original submission response.',
                      StaffGradeScaleVersionOutcome.uncertain => 'Version creation could not be confirmed. Do not submit again.',
                      StaffGradeScaleVersionOutcome.notSent => 'Version creation was not sent. Start a fresh review.',
                    }),
                  ),
                if (!_busy && _outcome == StaffGradeScaleVersionOutcome.uncertain && review?.mayCheck == true)
                  OutlinedButton(onPressed: _check, child: const Text('Check exact recorded version')),
              ],
            ),
    );
  }
}
