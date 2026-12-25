part of 'workspace_screen.dart';

class _OperationalTemplateOrderView extends StatefulWidget {
  const _OperationalTemplateOrderView({
    super.key,
    required this.school,
    required this.runtime,
    required this.template,
    required this.done,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final RoutineTemplate template;
  final VoidCallback done;

  @override
  State<_OperationalTemplateOrderView> createState() =>
      _OperationalTemplateOrderViewState();
}

class _OperationalTemplateOrderViewState
    extends State<_OperationalTemplateOrderView> {
  late final WorkspaceRuntime _runtime;
  late final SchoolMembership _school;
  late final RoutineTemplate _template;
  late final int _account, _epoch;
  late List<RoutineCode> _desired;
  CancelToken? _request;
  ReviewedRoutineTemplateOrder? _review;
  RoutineTemplateOrderResult? _outcome;

  @override
  void initState() {
    super.initState();
    _runtime = widget.runtime;
    _school = widget.school;
    _template = widget.template;
    _desired = _template.orderedCodes.toList();
    final session = _runtime.session;
    _account = session.generation;
    _epoch = session.protectedReadEpoch;
    session.addListener(_changed);
  }

  bool get _live =>
      mounted &&
      identical(_runtime, widget.runtime) &&
      identical(_school, widget.school) &&
      identical(_template, widget.template) &&
      _school.canReorderRoutineTemplates &&
      _runtime.session.phase == SessionPhase.signedIn &&
      !_runtime.session.protectedReadsSuspended &&
      _runtime.session.generation == _account &&
      _runtime.session.protectedReadEpoch == _epoch;

  void _forget() {
    _request?.cancel();
    _request = null;
    _review = null;
    _outcome = null;
    _desired = [];
  }

  void _changed() {
    if (mounted && !_live) setState(_forget);
  }

  @override
  void didUpdateWidget(covariant _OperationalTemplateOrderView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_live) _forget();
  }

  @override
  void dispose() {
    _runtime.session.removeListener(_changed);
    _forget();
    super.dispose();
  }

  bool _back() {
    if (_request != null) return true;
    if (_review != null && _outcome == null) {
      setState(() => _review = null);
      return true;
    }
    return false;
  }

  void _move(int from, int to) {
    if (!_live ||
        _review != null ||
        _outcome != null ||
        _request != null ||
        from < 0 ||
        from >= _desired.length ||
        to < 0 ||
        to >= _desired.length) {
      return;
    }
    setState(() => _desired.insert(to, _desired.removeAt(from)));
  }

  Future<void> _operate({bool check = false}) async {
    if (!_live || _request != null) return;
    final review = _review;
    if (check
        ? _outcome != RoutineTemplateOrderResult.uncertain || review == null
        : _outcome != null) {
      return;
    }
    final token = CancelToken();
    setState(() => _request = token);
    ReviewedRoutineTemplateOrder? next;
    RoutineTemplateOrderResult? result;
    try {
      if (review == null) {
        next = await _runtime.directory.reviewRoutineTemplateOrder(
          _school,
          _template,
          _desired,
          cancel: token,
        );
      } else {
        result = check
            ? await _runtime.directory.checkRoutineTemplateOrder(
                _school,
                review,
                cancel: token,
              )
            : await _runtime.directory.saveRoutineTemplateOrder(
                _school,
                review,
                cancel: token,
              );
      }
    } on DirectoryFailure catch (error) {
      result =
          error.kind == DirectoryFailureKind.forbidden ||
              error.kind == DirectoryFailureKind.signInRequired
          ? RoutineTemplateOrderResult.denied
          : RoutineTemplateOrderResult.notSent;
    } catch (_) {
      result = review?.mayHaveSent == true
          ? RoutineTemplateOrderResult.uncertain
          : RoutineTemplateOrderResult.notSent;
    }
    if (!_live || !identical(_request, token)) return;
    setState(() {
      _request = null;
      _review = result == RoutineTemplateOrderResult.denied
          ? null
          : review ?? next;
      _outcome = result;
      if (result == RoutineTemplateOrderResult.denied) _desired = [];
    });
  }

  List<Widget> _codes(List<RoutineCode> codes) => List.generate(
    codes.length,
    (index) => Text('${index + 1}. ${codes[index].label}'),
  );

  @override
  Widget build(BuildContext context) {
    if (!_live) {
      return _Notice(
        'Routine template unavailable',
        'Return to the workspace to verify current access.',
        actions: [('Back to routines', widget.done)],
      );
    }
    final review = _review;
    final outcome = _outcome;
    final changed = !Iterable<int>.generate(
      _desired.length,
    ).every((index) => _desired[index] == _template.orderedCodes[index]);
    final children = <Widget>[
      _Heading('Reorder routine template', _template.kind.label),
      const Text(
        'Previously opened daily checklists keep their original order.',
      ),
      if (_request != null) const LinearProgressIndicator(),
      if (outcome == null && review == null) ...[
        for (var i = 0; i < _desired.length; i++)
          Card(
            child: Column(
              children: [
                ListTile(title: Text('${i + 1}. ${_desired[i].label}')),
                Wrap(
                  children: [
                    IconButton(
                      tooltip: 'Move ${_desired[i].label} up',
                      onPressed: i == 0 || _request != null
                          ? null
                          : () => _move(i, i - 1),
                      icon: const Icon(Icons.arrow_upward),
                    ),
                    IconButton(
                      tooltip: 'Move ${_desired[i].label} down',
                      onPressed: i + 1 == _desired.length || _request != null
                          ? null
                          : () => _move(i, i + 1),
                      icon: const Icon(Icons.arrow_downward),
                    ),
                  ],
                ),
              ],
            ),
          ),
        FilledButton(
          onPressed: changed && _request == null ? _operate : null,
          child: const Text('Review template order'),
        ),
      ],
      if (outcome == null && review != null) ...[
        const Text('Review this exact template order'),
        const Text('Current order'),
        ..._codes(_template.orderedCodes),
        const Text('New order'),
        ..._codes(review.codes),
        FilledButton(
          onPressed: _request == null ? _operate : null,
          child: const Text('Confirm template order'),
        ),
      ],
      if (outcome != null)
        Semantics(
          liveRegion: true,
          child: Text(switch (outcome) {
            RoutineTemplateOrderResult.denied =>
              'Routine template access could not be verified.',
            RoutineTemplateOrderResult.notSent =>
              'Nothing was sent. Reopen the current template before editing.',
            RoutineTemplateOrderResult.uncertain =>
              'The template order could not be confirmed. No automatic retry was made.',
            RoutineTemplateOrderResult.saved =>
              'Verified template order saved.',
            RoutineTemplateOrderResult.observed =>
              'This exact order is recorded on the template.',
          }),
        ),
      if (outcome == RoutineTemplateOrderResult.uncertain &&
          review?.mayHaveSent == true)
        OutlinedButton(
          onPressed: _request == null ? () => _operate(check: true) : null,
          child: const Text('Check this exact template'),
        ),
      if (_request == null)
        OutlinedButton(
          onPressed: review != null && outcome == null ? _back : widget.done,
          child: Text(
            review != null && outcome == null
                ? 'Back to ordering'
                : 'Back to routines',
          ),
        ),
    ];
    return _List(count: children.length, item: (_, index) => children[index]);
  }
}

/// Separate explicit membership lane. Pure reorder and daily history remain
/// in their existing views and share only the adapter's exact attempt fence.
class _OperationalTemplateConfigurationView extends StatefulWidget {
  const _OperationalTemplateConfigurationView({
    super.key,
    required this.school,
    required this.runtime,
    required this.template,
    required this.lease,
    required this.done,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final RoutineTemplate template;
  final AccessLease lease;
  final VoidCallback done;

  @override
  State<_OperationalTemplateConfigurationView> createState() =>
      _OperationalTemplateConfigurationViewState();
}

class _OperationalTemplateConfigurationViewState
    extends State<_OperationalTemplateConfigurationView> {
  late final _runtime = widget.runtime;
  late final _school = widget.school;
  AccessLease? _lease;
  RoutineTemplate? _selected;
  List<RoutineCode> _desired = [];
  CancelToken? _lifetime, _request;
  ReviewedRoutineTemplateConfiguration? _review;
  RoutineTemplateConfigurationOutcome? _outcome;
  VoidCallback? _unregister;
  bool _confirmed = false;

  bool get _live {
    final lease = _lease;
    final selected = _selected;
    return mounted && identical(widget.runtime, _runtime) &&
        identical(widget.school, _school) && lease != null &&
        identical(widget.lease, lease) && selected != null &&
        identical(widget.template, selected) &&
        _runtime.session.isCurrentBearer(lease) &&
        _runtime.directory.canReviewRoutineTemplateConfiguration(_school, selected);
  }

  @override
  void initState() {
    super.initState();
    _lease = widget.lease;
    _selected = widget.template;
    if (!_live) { _forget(); return; }
    _desired = widget.template.orderedCodes.toList();
    try {
      _unregister = _runtime.session.registerAccessCleanup(widget.lease, _invalidated);
    } on NoWorkspaceSession {
      _forget();
    }
  }

  void _invalidated() {
    _forget();
    if (mounted) setState(() {});
  }

  void _clearReview() {
    _request?.cancel();
    _request = null;
    _lifetime?.cancel();
    _lifetime = null;
    _review?.forget();
    _review = null;
    _confirmed = false;
  }

  void _forget() {
    _unregister?.call();
    _unregister = null;
    _clearReview();
    _outcome = null;
    _desired = [];
    _lease = null;
    _selected = null;
  }

  @override
  void didUpdateWidget(covariant _OperationalTemplateConfigurationView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_live) _forget();
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  bool _back() {
    if (_request != null) return true;
    if (_review != null && _outcome == null) {
      setState(_clearReview);
      return true;
    }
    return false;
  }

  bool get _editing => _live && _review == null && _outcome == null && _request == null;
  bool get _membershipChanged {
    final selected = _selected;
    if (selected == null || _desired.isEmpty) return false;
    final before = selected.orderedCodes.toSet(), after = _desired.toSet();
    return before.length != after.length || !before.containsAll(after);
  }

  void _setItem(RoutineCode code, bool included) {
    if (!_editing) return;
    if (included && !_desired.contains(code)) {
      setState(() => _desired.add(code));
    } else if (!included && _desired.contains(code)) {
      setState(() => _desired.remove(code));
    }
  }

  void _move(int from, int to) {
    if (!_editing || from<0 || to<0 || from>=_desired.length || to>=_desired.length) return;
    setState(() => _desired.insert(to, _desired.removeAt(from)));
  }

  Future<void> _prepare() async {
    final selected = _selected, lease = _lease;
    if (!_editing || !_membershipChanged || selected == null || lease == null) return;
    final lifetime = CancelToken();
    final request = _request = lifetime;
    _lifetime = lifetime;
    setState(() {});
    ReviewedRoutineTemplateConfiguration? result;
    try {
      result = await _runtime.directory.reviewRoutineTemplateConfiguration(
        _school, selected, lease, _desired, cancel: lifetime,
      );
      if (!_live || !identical(_request, request) || lifetime.isCancelled) {
        result.forget();
        return;
      }
      setState(() {
        _request = null;
        _review = result;
      });
    } catch (_) {
      result?.forget();
      if (!_live || !identical(_request, request)) return;
      setState(() {
        _clearReview();
        _outcome = RoutineTemplateConfigurationOutcome.notSent;
        _desired = [];
      });
    }
  }

  Future<void> _operate({bool check = false}) async {
    final review = _review;
    if (!_live || _request != null || review == null ||
        (check ? _outcome != RoutineTemplateConfigurationOutcome.uncertain || !review.mayCheck
               : _outcome != null || !_confirmed ||
                 !_runtime.directory.canConfirmRoutineTemplateConfiguration(_school, review))) {
      return;
    }
    final token = CancelToken();
    setState(() {
      _request = token;
      _confirmed = false;
    });
    final RoutineTemplateConfigurationOutcome outcome;
    try {
      outcome = check
          ? await _runtime.directory.checkRoutineTemplateConfiguration(_school, review, cancel: token)
          : await _runtime.directory.confirmRoutineTemplateConfiguration(_school, review, confirmed: true, cancel: token);
    } catch (_) {
      if (!_live || !identical(_request, token)) return;
      setState(() {
        _request = null;
        _outcome = RoutineTemplateConfigurationOutcome.uncertain;
        _desired = [];
      });
      return;
    }
    if (!_live || !identical(_request, token)) return;
    setState(() {
      _request = null;
      _outcome = outcome;
      _desired = [];
      if (outcome != RoutineTemplateConfigurationOutcome.uncertain || !review.mayCheck) {
        _clearReview();
      }
    });
  }

  List<Widget> _codes(List<RoutineCode> codes) => List.generate(
    codes.length, (i) => Text('${i+1}. ${codes[i].label}'),
  );

  @override
  Widget build(BuildContext context) {
    if (!_live) {
      return _Notice(
        'Routine template unavailable',
        'Return to the routines to verify current access.',
        actions: [('Back to routines', widget.done)],
      );
    }
    final selected = _selected!;
    final review = _review;
    final outcome = _outcome;
    final children = <Widget>[
      _Heading('Change routine template items', selected.kind.label),
      const Text('Previously opened daily checklists keep their original items and order. This does not complete a routine or certify safety.'),
      if (_request != null) const LinearProgressIndicator(),
      if (outcome == null && review == null) ...[
        const Text('Choose the items for future checklists. At least one item is required.'),
        for (final code in RoutineCode.values)
          CheckboxListTile(
            title: Text(code.label),
            value: _desired.contains(code),
            onChanged: !_editing ? null : (value) => _setItem(code,value==true),
          ),
        const Text('Proposed order'),
        for (var i=0;i<_desired.length;i++)
          Card(child: Column(children: [
            ListTile(title: Text('${i+1}. ${_desired[i].label}')),
            Wrap(children: [
              IconButton(tooltip: 'Move proposed ${_desired[i].label} up',
                onPressed: _editing && i>0 ? () => _move(i,i-1) : null,
                icon: const Icon(Icons.arrow_upward)),
              IconButton(tooltip: 'Move proposed ${_desired[i].label} down',
                onPressed: _editing && i+1<_desired.length ? () => _move(i,i+1) : null,
                icon: const Icon(Icons.arrow_downward)),
            ]),
          ])),
        const Text('For an unchanged set of items, use the separate reorder workflow.'),
        FilledButton(
          onPressed: _editing && _membershipChanged ? _prepare : null,
          child: const Text('Review template item changes'),
        ),
      ],
      if (outcome == null && review != null) ...[
        const Text('Review the exact template version and ordered membership'),
        Text('Expected revision ${review.expectedRevision}'),
        const Text('Current items'),
        ..._codes(review.currentCodes),
        const Text('New items'),
        ..._codes(review.desiredCodes),
        CheckboxListTile(
          value: _confirmed,
          onChanged: _request != null ? null : (value) => setState(() => _confirmed = value == true),
          title: const Text('Confirm changing exactly these future template items'),
        ),
        FilledButton(
          onPressed: _request == null && _confirmed &&
            _runtime.directory.canConfirmRoutineTemplateConfiguration(_school, review) ? _operate : null,
          child: const Text('Confirm template items once'),
        ),
      ],
      if (outcome != null) Semantics(liveRegion: true, child: Text(switch (outcome) {
        RoutineTemplateConfigurationOutcome.notSent => 'No template change was sent. Reload the current template before editing.',
        RoutineTemplateConfigurationOutcome.uncertain => 'The change could not be confirmed. Do not resend this template revision.',
        RoutineTemplateConfigurationOutcome.recorded => 'Verified template item change recorded.',
        RoutineTemplateConfigurationOutcome.observed => 'The exact new items and order are recorded. This read does not prove which request changed them.',
      })),
      if (outcome == RoutineTemplateConfigurationOutcome.uncertain && review?.mayCheck == true)
        OutlinedButton(
          onPressed: _request == null ? () => _operate(check: true) : null,
          child: const Text('Check exact template items only'),
        ),
      if (_request == null)
        OutlinedButton(
          onPressed: review != null && outcome == null ? _back : widget.done,
          child: Text(review != null && outcome == null ? 'Back to item selection' : 'Back to routines'),
        ),
    ];
    return KeyedSubtree(
      key: ValueKey(outcome != null ? 'configuration-outcome' :
        review != null ? 'configuration-review' : 'configuration-selection'),
      child: _List(count: children.length, item: (_, index) => children[index]),
    );
  }
}
