part of 'workspace_screen.dart';

class _StaffLeaveCategoryLabelsView extends StatefulWidget {
  const _StaffLeaveCategoryLabelsView({
    super.key,
    required this.school,
    required this.runtime,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffLeaveCategoryLabelsView> createState() =>
      _StaffLeaveCategoryLabelsViewState();
}

class _StaffLeaveCategoryLabelsViewState
    extends State<_StaffLeaveCategoryLabelsView> {
  final _label = TextEditingController();
  late final SchoolMembership _school;
  late final WorkspaceRuntime _runtime;
  late final int _account, _epoch;
  StaffLeaveLabelPage? _page;
  StaffLeaveLabelCursor? _cursor;
  StaffLeaveLabelCategory? _selected;
  ReviewedStaffLeaveLabel? _review;
  StaffLeaveLabelOutcome? _outcome;
  CancelToken? _pending;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _school = widget.school;
    _runtime = widget.runtime;
    final session = _runtime.session;
    _account = session.generation;
    _epoch = session.protectedReadEpoch;
    session.addListener(_sessionChanged);
    _load(null);
  }

  bool get _live =>
      mounted &&
      identical(_school, widget.school) &&
      identical(_runtime, widget.runtime) &&
      _school.canManageStaffLeaveLabels &&
      _runtime.session.phase == SessionPhase.signedIn &&
      !_runtime.session.protectedReadsSuspended &&
      _runtime.session.generation == _account &&
      _runtime.session.protectedReadEpoch == _epoch;

  bool _accept(CancelToken token) => _live && identical(_pending, token);

  void _forget() {
    _pending?.cancel();
    _pending = null;
    _page = null;
    _cursor = null;
    _selected = null;
    _review = null;
    _outcome = null;
    _failed = false;
    _label.clear();
  }

  void _sessionChanged() {
    if (mounted && !_live) setState(_forget);
  }

  @override
  void didUpdateWidget(covariant _StaffLeaveCategoryLabelsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_live) _forget();
  }

  @override
  void dispose() {
    _runtime.session.removeListener(_sessionChanged);
    _forget();
    _label.dispose();
    super.dispose();
  }

  bool _back() {
    if (_pending != null) return true;
    if (_selected == null && _outcome == null && _review == null) return false;
    if (_review != null && _outcome == null) {
      setState(() => _review = null);
    } else {
      _load(_cursor);
    }
    return true;
  }

  Future<void> _load(StaffLeaveLabelCursor? after) async {
    if (!_live || _pending != null) return;
    final request = CancelToken();
    setState(() {
      _forget();
      _pending = request;
      _cursor = after;
    });
    StaffLeaveLabelPage? found;
    try {
      found = await _runtime.directory.staffLeaveLabelCategories(
        _school,
        after: after,
        cancel: request,
      );
    } catch (_) {
      // An unverified page is not empty.
    }
    if (!_accept(request)) return;
    setState(() {
      _page = found;
      _failed = found == null;
      _pending = null;
    });
  }

  void _edit(StaffLeaveLabelCategory row) {
    if (!_live ||
        _pending != null ||
        !row.canRename ||
        _page?.rows.contains(row) != true) {
      return;
    }
    setState(() {
      _page = null;
      _selected = row;
      _label.text = row.label;
    });
  }

  Future<void> _act({bool readOnly = false}) async {
    final selected = _selected;
    final review = _review;
    if (!_live || _pending != null || selected == null) return;
    if (readOnly
        ? _outcome != StaffLeaveLabelOutcome.uncertain || review == null
        : _outcome != null) {
      return;
    }
    final request = CancelToken();
    FocusScope.of(context).unfocus();
    setState(() => _pending = request);
    ReviewedStaffLeaveLabel? next;
    StaffLeaveLabelOutcome? outcome;
    try {
      if (review == null) {
        next = await _runtime.directory.reviewStaffLeaveLabel(
          _school,
          selected,
          _label.text,
          cancel: request,
        );
      } else {
        outcome = readOnly
            ? await _runtime.directory.checkStaffLeaveLabel(
                _school,
                review,
                cancel: request,
              )
            : await _runtime.directory.saveStaffLeaveLabel(
                _school,
                review,
                cancel: request,
              );
      }
    } on DirectoryFailure catch (error) {
      outcome =
          error.kind == DirectoryFailureKind.forbidden ||
              error.kind == DirectoryFailureKind.signInRequired
          ? StaffLeaveLabelOutcome.denied
          : StaffLeaveLabelOutcome.notSent;
    } catch (_) {
      outcome = review?.mayHaveSent == true
          ? StaffLeaveLabelOutcome.uncertain
          : StaffLeaveLabelOutcome.notSent;
    }
    if (!_accept(request)) return;
    setState(() {
      _pending = null;
      _outcome = outcome;
      _review = outcome == StaffLeaveLabelOutcome.denied
          ? null
          : review ?? next;
      if (outcome == StaffLeaveLabelOutcome.denied) {
        _selected = null;
        _label.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_live) {
      return const _Notice(
        'Leave categories unavailable',
        'Reopen the workspace to verify current access.',
      );
    }
    final page = _page;
    final selected = _selected;
    final review = _review;
    final outcome = _outcome;
    final children = <Widget>[
      _Heading('Manage leave category labels', _school.displayName),
      const Text(
        'The label applies to future requests only. Previous requests retain their recorded label.',
      ),
      if (_pending != null) const LinearProgressIndicator(),
      if (_failed) ...[
        const Text('The category page could not be verified.'),
        OutlinedButton(
          onPressed: () => _load(_cursor),
          child: const Text('Recheck this category page'),
        ),
      ],
      if (page != null) ...[
        if (page.rows.isEmpty)
          const Text('No categories on this verified page.'),
        for (final row in page.rows)
          Card(
            child: ListTile(
              title: Text(row.label),
              subtitle: Text(
                '${row.code} · ${row.enabled ? "Enabled" : "Disabled"}',
              ),
              trailing: row.canRename
                  ? TextButton(
                      onPressed: () => _edit(row),
                      child: const Text('Rename label'),
                    )
                  : null,
            ),
          ),
        if (page.next case final next?)
          OutlinedButton(
            onPressed: () => _load(next),
            child: const Text('Next category page'),
          ),
        if (_cursor != null)
          OutlinedButton(
            onPressed: () => _load(null),
            child: const Text('First category page'),
          ),
      ],
      if (selected != null && review == null && outcome == null) ...[
        Text('Current label: ${selected.label}'),
        TextField(
          controller: _label,
          maxLength: 120,
          enabled: _pending == null,
          decoration: const InputDecoration(labelText: 'New label'),
        ),
        FilledButton(
          onPressed: _pending == null ? _act : null,
          child: const Text('Review new label'),
        ),
      ],
      if (selected != null && review != null && outcome == null) ...[
        const Text('Review this exact leave category'),
        Text('Old label: ${selected.label}'),
        Text('New label: ${review.label}'),
        const Text('This category remains enabled.'),
        FilledButton(
          onPressed: _pending == null ? _act : null,
          child: const Text('Confirm label change'),
        ),
      ],
      if (outcome != null)
        Semantics(
          liveRegion: true,
          child: Text(switch (outcome) {
            StaffLeaveLabelOutcome.notSent =>
              'No update was sent. Reopen the current category to review again.',
            StaffLeaveLabelOutcome.denied =>
              'Leave category access could not be verified.',
            StaffLeaveLabelOutcome.uncertain =>
              'The category label could not be confirmed. No automatic retry was made.',
            StaffLeaveLabelOutcome.saved => 'Verified category label saved.',
            StaffLeaveLabelOutcome.observed =>
              'This exact category label is now recorded.',
          }),
        ),
      if (review?.mayHaveSent == true &&
          outcome == StaffLeaveLabelOutcome.uncertain)
        OutlinedButton(
          onPressed: _pending == null ? () => _act(readOnly: true) : null,
          child: const Text('Check this exact category label'),
        ),
      if (_pending == null && (selected != null || outcome != null))
        OutlinedButton(
          onPressed: _back,
          child: Text(
            review != null && outcome == null
                ? 'Back to label'
                : 'Back to category page',
          ),
        ),
    ];
    return _List(count: children.length, item: (_, index) => children[index]);
  }
}
