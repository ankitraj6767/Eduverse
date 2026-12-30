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
  final _createCode = TextEditingController(), _createLabel = TextEditingController();
  bool _creating = false, _categoryCreateFailed = false;
  AccessLease? _categoryCreateLease;
  Timer? _categoryCreateExpiry;
  void Function()? _categoryCreateCleanup;
  ReviewedStaffLeaveCategoryCreate? _categoryCreateReview;
  StaffLeaveCategoryCreateOutcome? _categoryCreateOutcome;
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
    _forgetCreation();
  }

  void _forgetCreation() {
    if (_creating) {
      _pending?.cancel();
      _pending = null;
    }
    _categoryCreateCleanup?.call();
    _categoryCreateCleanup = null;
    _categoryCreateExpiry?.cancel();
    _categoryCreateExpiry = null;
    _categoryCreateLease = null;
    _categoryCreateFailed = false;
    _categoryCreateReview?.forget();
    _categoryCreateReview = null;
    _categoryCreateOutcome = null;
    _creating = false;
    _createCode.clear();
    _createLabel.clear();
  }

  void _sessionChanged() {
    if (mounted && !_live) {
      setState(_forget);
    } else {
      _checkCategoryCreationLease();
    }
  }

  bool get _currentCategoryCreate {
    final lease = _categoryCreateLease;
    return _live && _creating && !_categoryCreateFailed &&
        lease != null && _runtime.session.isCurrentBearer(lease);
  }

  void _loseCategoryCreation() {
    _forgetCreation();
    _creating = true;
    _categoryCreateFailed = true;
  }

  void _checkCategoryCreationLease() {
    final lease = _categoryCreateLease;
    if (mounted && _creating && !_categoryCreateFailed &&
        lease != null && !_currentCategoryCreate) {
      setState(_loseCategoryCreation);
    }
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
    _createCode.dispose();
    _createLabel.dispose();
    super.dispose();
  }

  bool _back() {
    if (_pending != null) return true;
    if (_creating) {
      _load(_cursor);
      return true;
    }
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

  Future<void> _startCreation() async {
    if (!_live || _pending != null || _page == null ||
        !_runtime.directory.canReviewStaffLeaveCategoryCreate(_school)) {
      return;
    }
    final request = CancelToken();
    setState(() {
      _forgetCreation();
      _page = null;
      _creating = true;
      _pending = request;
    });
    try {
      final lease = await _runtime.session.access();
      if (!_accept(request) || !_creating ||
          !_runtime.session.isCurrentBearer(lease)) {
        throw const NoWorkspaceSession();
      }
      _categoryCreateLease = lease;
      _categoryCreateCleanup = _runtime.session.registerAccessCleanup(lease, () {
        if (mounted && _creating) {
          setState(_loseCategoryCreation);
        }
      });
      _categoryCreateExpiry = Timer.periodic(
        const Duration(milliseconds: 250), (_) => _checkCategoryCreationLease(),
      );
      await _runtime.directory.verifyStaffLeaveCategoryCreateAccess(
        _school, lease, cancel: request,
      );
      if (!_accept(request) || !_currentCategoryCreate) {
        return;
      }
      setState(() => _pending = null);
    } catch (_) {
      if (_accept(request) && _creating) {
        setState(_loseCategoryCreation);
      }
    }
  }

  Future<void> _createCategory() async {
    if (!_currentCategoryCreate || _pending != null || _categoryCreateOutcome != null) {
      return;
    }
    final request = CancelToken(), reviewed = _categoryCreateReview;
    final code = _createCode.text, label = _createLabel.text;
    FocusScope.of(context).unfocus();
    setState(() {
      _pending = request;
      _createCode.clear();
      _createLabel.clear();
    });
    ReviewedStaffLeaveCategoryCreate? next;
    StaffLeaveCategoryCreateOutcome? outcome;
    try {
      if (reviewed == null) {
        next = await _runtime.directory.reviewStaffLeaveCategoryCreate(
          _school, code, label, cancel: request,
        );
      } else {
        outcome = await _runtime.directory.confirmStaffLeaveCategoryCreate(
          _school, reviewed, confirmed: true, cancel: request,
        );
      }
    } catch (_) {
      outcome = reviewed == null
          ? StaffLeaveCategoryCreateOutcome.notSent
          : StaffLeaveCategoryCreateOutcome.uncertain;
    }
    if (!_accept(request) || !_currentCategoryCreate) {
      next?.forget();
      return;
    }
    setState(() {
      _pending = null;
      _categoryCreateReview = next;
      _categoryCreateOutcome = outcome;
      if (outcome != null) {
        reviewed?.forget();
        _createCode.clear();
        _createLabel.clear();
      }
    });
  }

  List<Widget> _categoryCreateConfirmation(StaffLeaveCategoryCreateText text) => [
    Text('Code: ${text.code}'),
    Text('Label: ${text.label}'),
    const Text('This new category will be enabled.'),
    FilledButton(
      onPressed: _pending == null ? _createCategory : null,
      child: const Text('Confirm category creation'),
    ),
  ];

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
    final categoryCreateText = _currentCategoryCreate ? _categoryCreateReview?.text : null;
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
        if (_runtime.directory.canReviewStaffLeaveCategoryCreate(_school))
          OutlinedButton(
            onPressed: _pending == null ? _startCreation : null,
            child: const Text('Create leave category'),
          )
        else
          const Text('New category creation is unavailable in this session.'),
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
      if (_creating) ...[
        const Text('Create an enabled category for future requests'),
        if (_categoryCreateFailed)
          const Text('Current category creation access could not be verified. Return for a fresh review.'),
        if (_currentCategoryCreate && _pending == null &&
            _categoryCreateReview == null && _categoryCreateOutcome == null) ...[
          TextField(
            controller: _createCode,
            maxLength: 32,
            enabled: _pending == null,
            decoration: const InputDecoration(labelText: 'Category code'),
          ),
          TextField(
            controller: _createLabel,
            maxLength: 120,
            enabled: _pending == null,
            decoration: const InputDecoration(labelText: 'Category label'),
          ),
          FilledButton(
            onPressed: _pending == null ? _createCategory : null,
            child: const Text('Review new category'),
          ),
        ],
        if (_currentCategoryCreate && categoryCreateText != null &&
            _categoryCreateOutcome == null && _pending == null)
          ..._categoryCreateConfirmation(categoryCreateText),
        if (_currentCategoryCreate && _categoryCreateOutcome != null)
          Semantics(
            liveRegion: true,
            child: Text(switch (_categoryCreateOutcome!) {
              StaffLeaveCategoryCreateOutcome.notSent =>
                'No new category was sent. Reopen this page to review again.',
              StaffLeaveCategoryCreateOutcome.uncertain =>
                'Category creation could not be confirmed. No repeat submission will be offered in this session.',
              StaffLeaveCategoryCreateOutcome.recorded =>
                'Verified enabled category created.',
            }),
          ),
        OutlinedButton(
          onPressed: _pending == null ? _back : null,
          child: const Text('Back to categories'),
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
