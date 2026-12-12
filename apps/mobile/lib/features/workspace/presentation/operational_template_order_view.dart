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
