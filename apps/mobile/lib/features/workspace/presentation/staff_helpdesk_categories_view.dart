part of 'workspace_screen.dart';

class _StaffHelpdeskCategoriesView extends StatefulWidget {
  const _StaffHelpdeskCategoriesView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffHelpdeskCategoriesView> createState()=>_StaffHelpdeskCategoriesViewState();
}

class _StaffHelpdeskCategoriesViewState extends State<_StaffHelpdeskCategoriesView> {
  bool _reviewing=false, _creating=false;
  SchoolMembership get school=>widget.school;
  WorkspaceRuntime get runtime=>widget.runtime;
  bool get _canReview=>mounted&&school.permissions.contains('helpdesk.categories.manage')&&
    runtime.session.phase==SessionPhase.signedIn&&!runtime.session.protectedReadsSuspended;
  @override
  void didUpdateWidget(covariant _StaffHelpdeskCategoriesView oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!identical(oldWidget.school,school)||!identical(oldWidget.runtime,runtime)||!_canReview){
      _reviewing=false;
      _creating=false;
    }
  }
  @override
  Widget build(
    BuildContext context,
  ) {
    final currentSchool=school,currentRuntime=runtime;
    if(_creating&&_canReview){
      return _HelpdeskCategoryCreationGate(
        key:ValueKey(('category-creation',currentSchool,currentRuntime)),
        school:currentSchool,runtime:currentRuntime,close:(){
          if(mounted&&_creating&&identical(school,currentSchool)&&identical(runtime,currentRuntime)){
            setState(()=>_creating=false);
          }
        },
      );
    }
    if(_reviewing&&_canReview){
      return _ReviewedHelpdeskCategoryView(
        key:ValueKey(('reviewed-category',currentSchool,currentRuntime,runtime.session.generation,runtime.session.protectedReadEpoch)),
        school:currentSchool,runtime:currentRuntime,close:(){
          if(mounted&&_reviewing&&identical(school,currentSchool)&&identical(runtime,currentRuntime)){
            setState(()=>_reviewing=false);
          }
        },
      );
    }
    return _WorkspacePager<StaffHelpdeskCategoryPage, StaffHelpdeskCategoryCursor>(
    load: (after, cancel) => runtime.directory.staffHelpdeskCategories(
      school,
      after: after,
      cancel: cancel,
    ),
    signOut: runtime.session.signOut,
    errorTitle: 'Helpdesk categories could not be loaded',
    content: (data, page, first, next) => _List(
      count: data.rows.length + 3,
      item: (_, index) {
        if (index == 0) {
          return Column(crossAxisAlignment:CrossAxisAlignment.start,spacing:8,children:[
            _Heading(
              'Helpdesk categories',
              '${school.displayName} · Current configuration · Read only',
            ),
            if(_canReview)
              OutlinedButton(onPressed:(){
                if(_canReview&&identical(school,currentSchool)&&identical(runtime,currentRuntime)){
                  setState(()=>_reviewing=true);
                }
              },child:const Text('Review category settings')),
            if(_canReview)
              OutlinedButton(onPressed:(){
                if(_canReview&&identical(school,currentSchool)&&identical(runtime,currentRuntime)){
                  setState(()=>_creating=true);
                }
              },child:const Text('Review new helpdesk category')),
          ]);
        }
        if (index == 1) {
          return _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh categories',
          );
        }
        if (index == data.rows.length + 2) {
          return _WorkspacePageEnd(
            page: page,
            empty: data.rows.isEmpty
                ? (page == 1
                      ? 'No helpdesk categories have been configured.'
                      : 'No more helpdesk categories were found.')
                : null,
            onNext: data.next == null ? null : () => next(data.next!),
          );
        }
        final row = data.rows[index - 2];
        return Card(
          child: ListTile(
            title: Text(row.label),
            subtitle: Text(
              'Code: ${row.code}\nStatus: ${row.enabled ? 'Enabled' : 'Disabled'}',
            ),
          ),
        );
      },
    ),
    );
  }
}

class _HelpdeskCategoryCreationGate extends StatefulWidget {
  const _HelpdeskCategoryCreationGate({
    super.key, required this.school, required this.runtime, required this.close,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback close;
  @override
  State<_HelpdeskCategoryCreationGate> createState() => _HelpdeskCategoryCreationGateState();
}

class _HelpdeskCategoryCreationGateState extends State<_HelpdeskCategoryCreationGate> {
  final _life = CancelToken();
  final _child = GlobalKey<_ReviewedHelpdeskCategoryCreationViewState>();
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _account = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  AccessLease? _lease;
  VoidCallback? _unregister;
  Timer? _expiry;
  bool _ready = false, _failed = false;

  bool get _scope => mounted && !_life.isCancelled &&
      identical(widget.school, _school) && identical(widget.runtime, _runtime) &&
      _school.canViewHelpdeskConfiguration &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      _session.generation == _account && _session.protectedReadEpoch == _epoch;

  void _clear() {
    // The owned child must forget before detaching, not at a later frame.
    _child.currentState?._retire();
    _expiry?.cancel();
    _expiry = null;
    _life.cancel();
    _unregister?.call();
    _unregister = null;
    _lease = null;
    _ready = false;
    _failed = true;
  }

  void _close() {
    _clear();
    widget.close();
  }

  void _changed() {
    final lease = _lease;
    if (mounted && !_failed && (!_scope ||
        (lease != null && !_session.isCurrentBearer(lease)))) {
      setState(_clear);
    }
  }

  @override
  void initState() {
    super.initState();
    _session.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  @override
  void didUpdateWidget(covariant _HelpdeskCategoryCreationGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_scope) _clear();
  }

  @override
  void dispose() {
    _session.removeListener(_changed);
    _clear();
    super.dispose();
  }

  Future<void> _open() async {
    if (!_scope) return;
    try {
      final lease = await _session.access();
      if (!_scope || !_session.isCurrentBearer(lease)) throw const NoWorkspaceSession();
      _unregister = _session.registerAccessCleanup(lease, () {
        if (mounted) setState(_clear);
      });
      _lease = lease;
      _expiry = Timer.periodic(const Duration(milliseconds: 250), (_) => _changed());
      await _runtime.directory.verifyHelpdeskCategoryCreationAccess(
        _school, lease, cancel: _life,
      );
      if (!_scope || !_session.isCurrentBearer(lease) ||
          !identical(_lease, lease)) {
        return;
      }
      setState(() => _ready = true);
    } catch (_) {
      if (mounted && !_failed) setState(_clear);
    }
  }

  @override
  Widget build(BuildContext context) {
    final owned = _lease;
    // Expiry has no notification. A rebuild cannot display the stale child.
    if (owned != null && !_session.isCurrentBearer(owned)) _clear();
    final lease = _lease;
    if (_ready && _scope && lease != null && _session.isCurrentBearer(lease)) {
      return _ReviewedHelpdeskCategoryCreationView(
        key: _child, school: _school, runtime: _runtime, lease: lease, close: _close,
      );
    }
    if (_failed || !_scope) {
      return _Notice('Helpdesk category creation unavailable',
        'Current configuration access could not be verified. Return to the categories for a fresh check.',
        actions: [('Return to helpdesk categories', _close)]);
    }
    return const _Busy();
  }
}

class _ReviewedHelpdeskCategoryCreationView extends StatefulWidget {
  const _ReviewedHelpdeskCategoryCreationView({
    super.key, required this.school, required this.runtime, required this.lease, required this.close,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final AccessLease lease;
  final VoidCallback close;
  @override
  State<_ReviewedHelpdeskCategoryCreationView> createState() =>
      _ReviewedHelpdeskCategoryCreationViewState();
}

class _ReviewedHelpdeskCategoryCreationViewState extends State<_ReviewedHelpdeskCategoryCreationView> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _lease = widget.lease;
  final _code = TextEditingController(), _label = TextEditingController();
  ReviewedHelpdeskCategoryCreation? _review;
  HelpdeskCategoryCreationOutcome? _outcome;
  CancelToken? _request;
  VoidCallback? _unregister;
  Timer? _expiry;
  bool _confirmed = false, _failed = false, _inputInvalid = false, _retired = false;

  bool get _current => mounted && !_retired && identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) && identical(widget.lease, _lease) &&
      _school.canViewHelpdeskConfiguration && _session.isCurrentBearer(_lease);

  void _clear() {
    _expiry?.cancel();
    _expiry = null;
    _request?.cancel();
    _request = null;
    _review?.forget();
    _review = null;
    _outcome = null;
    _code.clear();
    _label.clear();
    _confirmed = false;
    _failed = false;
    _inputInvalid = false;
  }

  void _retire() {
    if (_retired) return;
    _retired = true;
    _unregister?.call();
    _unregister = null;
    _clear();
  }

  void _close() {
    _retire();
    widget.close();
  }

  void _changed() {
    if (mounted && !_current && !_retired) setState(_retire);
  }

  @override
  void initState() {
    super.initState();
    _session.addListener(_changed);
    try {
      _unregister = _session.registerAccessCleanup(_lease, () {
        if (mounted && !_retired) setState(_retire);
      });
      _expiry = Timer.periodic(const Duration(milliseconds: 250), (_) => _changed());
    } on NoWorkspaceSession {
      _retire();
    }
  }

  @override
  void didUpdateWidget(covariant _ReviewedHelpdeskCategoryCreationView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _retire();
  }

  @override
  void dispose() {
    _session.removeListener(_changed);
    _retire();
    _code.dispose();
    _label.dispose();
    super.dispose();
  }

  bool _pending(CancelToken request) => _current &&
      identical(_request, request) && !request.isCancelled;

  Future<void> _prepare() async {
    if (!_current) {
      if (mounted) setState(_retire);
      return;
    }
    if (_request != null || _review != null || _outcome != null || _failed) return;
    final code = _code.text, label = _label.text;
    if (reviewHelpdeskCategoryCreationText(code, label) == null) {
      setState(() => _inputInvalid = true);
      return;
    }
    FocusScope.of(context).unfocus();
    final request = CancelToken();
    setState(() {
      _request = request;
      _inputInvalid = false;
      _confirmed = false;
      _code.clear();
      _label.clear();
    });
    try {
      final review = await _runtime.directory.reviewHelpdeskCategoryCreation(
        _school, code, label, cancel: request,
      );
      if (!_pending(request)) {
        review.forget();
        return;
      }
      setState(() {
        _request = null;
        _review = review;
      });
    } catch (_) {
      if (!_pending(request)) return;
      setState(() {
        _clear();
        _failed = true;
      });
    }
  }

  Future<void> _finish({required bool check}) async {
    if (!_current) {
      if (mounted) setState(_retire);
      return;
    }
    final review = _review;
    if (_request != null || review == null ||
        (check ? (_outcome != HelpdeskCategoryCreationOutcome.uncertain || !review.mayCheck)
          : (!_confirmed || _outcome != null ||
              !_runtime.directory.canConfirmHelpdeskCategoryCreation(_school, review)))) {
      return;
    }
    final request = CancelToken();
    setState(() {
      _request = request;
      _confirmed = false;
      _code.clear();
      _label.clear();
    });
    final result = check
        ? await _runtime.directory.checkHelpdeskCategoryCreation(_school, review, cancel: request)
        : await _runtime.directory.confirmHelpdeskCategoryCreation(
          _school, review, confirmed: true, cancel: request,
        );
    if (!_pending(request)) return;
    setState(() {
      _request = null;
      _outcome = result;
      if (result != HelpdeskCategoryCreationOutcome.uncertain || !review.mayCheck) {
        review.forget();
        _review = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) {
      _retire();
      return const SizedBox.shrink();
    }
    final review = _review, outcome = _outcome, busy = _request != null;
    final text = review?.text;
    return ListView(padding: const EdgeInsets.all(16), children: [
      OutlinedButton(onPressed: busy ? null : _close,
        child: const Text('Return to helpdesk categories')),
      const _Heading('Create one helpdesk category', 'Configuration only'),
      const Text('This creates an enabled category code and label. It does not create or change tickets, assignments, routing or notifications.'),
      if (busy) const LinearProgressIndicator(semanticsLabel: 'Checking exact helpdesk category creation'),
      if (_failed)
        const Text('The proposed category or current configuration access could not be verified. No creation request was sent. Return for a fresh review.'),
      if (_inputInvalid)
        const Text('Enter a valid category code and label within the displayed limits.'),
      if (review == null && outcome == null && !busy && !_failed) ...[
        TextField(controller: _code, maxLength: 32,
          onChanged: (_) { if (!_current) setState(_clear); },
          decoration: const InputDecoration(labelText: 'New category code')),
        TextField(controller: _label, maxLength: 120,
          onChanged: (_) { if (!_current) setState(_clear); },
          decoration: const InputDecoration(labelText: 'New category label')),
        FilledButton(onPressed: _prepare, child: const Text('Review exact new category')),
      ],
      if (review != null && text != null && outcome == null && !busy) ...[
        const Text('Exact reviewed new helpdesk category'),
        Text('Category code: ${text.code}'),
        Text('Category label: ${text.label}'),
        const Text('Initial status: Enabled'),
        const Text('This is not a reservation or a check that the code is unused. Current configuration access will be checked again.'),
        CheckboxListTile(value: _confirmed, onChanged: (v) {
          if (!_current) { setState(_clear); return; }
          setState(() => _confirmed = v == true);
        },
          title: const Text('I confirm creating this exact enabled category once.')),
        FilledButton(
          onPressed: _confirmed && _runtime.directory.canConfirmHelpdeskCategoryCreation(_school, review)
            ? () => _finish(check: false) : null,
          child: const Text('Create reviewed helpdesk category'),
        ),
        OutlinedButton(
          onPressed: () => setState(() {
            review.forget(); _review = null; _confirmed = false;
          }),
          child: const Text('Return without creating'),
        ),
      ],
      if (outcome != null && !busy) ...[
        Semantics(liveRegion: true, child: Text(switch (outcome) {
          HelpdeskCategoryCreationOutcome.recorded =>
            'Exact enabled helpdesk category confirmed by private receipt and read-back.',
          HelpdeskCategoryCreationOutcome.observed =>
            'Matching enabled category observed by its exact known reference. The check does not establish which request created it.',
          HelpdeskCategoryCreationOutcome.notSent =>
            'No helpdesk category creation request was sent by this confirmation. Return for a fresh review.',
          HelpdeskCategoryCreationOutcome.uncertain =>
            'The helpdesk category creation outcome could not be verified. Do not resend or search by code.',
        })),
        if (outcome == HelpdeskCategoryCreationOutcome.uncertain && review?.mayCheck == true)
          OutlinedButton(onPressed: () => _finish(check: true),
            child: const Text('Check exact known category only')),
      ],
    ]);
  }
}
