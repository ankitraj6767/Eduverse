part of 'workspace_screen.dart';

class _SchoolStockCodeLookupView extends StatefulWidget {
  const _SchoolStockCodeLookupView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.openVerified,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final SchoolStockAccess access;
  final ValueChanged<SchoolStockItem> openVerified;

  @override
  State<_SchoolStockCodeLookupView> createState() =>
      _SchoolStockCodeLookupViewState();
}

class _SchoolStockCodeLookupViewState
    extends State<_SchoolStockCodeLookupView> {
  final _code = TextEditingController();
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _access = widget.access;
  late final _session = _runtime.session;
  late final _account = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  CancelToken? _pending;
  SchoolStockItem? _found;
  bool _invalid = false;
  bool _unavailable = false;

  bool get _current =>
      mounted &&
      identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) &&
      identical(widget.access, _access) &&
      _school.canReadStock &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _account &&
      _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_sessionChanged);
  }

  void _forget() {
    _pending?.cancel();
    _pending = null;
    _code.clear();
    _found = null;
    _invalid = false;
    _unavailable = false;
  }

  void _sessionChanged() {
    if (!_current && mounted) setState(_forget);
  }

  @override
  void didUpdateWidget(covariant _SchoolStockCodeLookupView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _forget();
  }

  @override
  void dispose() {
    _session.removeListener(_sessionChanged);
    _forget();
    _code.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    if (!_current || _pending != null) return;
    final code = normalizeKnownStockCode(_code.text);
    if (code == null) {
      setState(() {
        _found = null;
        _invalid = true;
        _unavailable = false;
      });
      return;
    }

    final request = CancelToken();
    FocusScope.of(context).unfocus();
    setState(() {
      _forget();
      _pending = request;
    });
    SchoolStockItem? match;
    try {
      match = await _runtime.directory.findStockItemByCode(
        _school,
        _access,
        code,
        cancel: request,
      );
    } on DirectoryFailure {
      // Do not echo the input or distinguish absent and unauthorized records.
    }
    if (!_current || !identical(_pending, request)) return;
    setState(() {
      _pending = null;
      _found = match;
      _unavailable = match == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final match = _found;
    return _List(
      count: match == null ? 5 : 7,
      item: (_, index) => switch (index) {
        0 => _Heading('Find a stock item by code', _school.displayName),
        1 => const Text(
          'Enter the full code on the stock item. This does not change any stock records.',
        ),
        2 => TextField(
          controller: _code,
          enabled: _pending == null,
          decoration: const InputDecoration(labelText: 'Known stock code'),
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          enableInteractiveSelection: false,
          autofillHints: null,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _check(),
          onChanged: (_) => setState(() {
            _found = null;
            _invalid = false;
            _unavailable = false;
          }),
        ),
        3 => Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton(
            onPressed: _pending == null ? _check : null,
            child: const Text('Check exact stock code'),
          ),
        ),
        4 => Semantics(
          liveRegion: true,
          child: Text(switch ((
            _pending != null,
            _invalid,
            _unavailable,
            match,
          )) {
            (true, _, _, _) => 'Checking the exact stock code…',
            (_, true, _, _) =>
              'Enter one complete stock code, up to 40 characters.',
            (_, _, true, _) => 'No stock item could be verified.',
            (_, _, _, SchoolStockItem()) => 'Verified matching stock item.',
            _ => '',
          }),
        ),
        5 => Card(
          child: ListTile(
            title: Text(match!.label),
            subtitle: Text(
              '${match.active ? 'Active' : 'Retired'} · '
              'On hand at last check: ${_stockQuantity(context, match.quantity, match.unitLabel)}',
            ),
          ),
        ),
        _ => Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            onPressed: () {
              if (!_current || !identical(_found, match) || match == null) {
                return;
              }
              widget.openVerified(match);
            },
            child: const Text('Open verified stock item'),
          ),
        ),
      },
    );
  }
}
