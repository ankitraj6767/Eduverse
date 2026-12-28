part of 'workspace_screen.dart';

class _TransportRouteDraftCreationGate extends StatefulWidget {
  const _TransportRouteDraftCreationGate({
    super.key, required this.school, required this.runtime, required this.close,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback close;
  @override
  State<_TransportRouteDraftCreationGate> createState() => _TransportRouteDraftCreationGateState();
}

class _TransportRouteDraftCreationGateState extends State<_TransportRouteDraftCreationGate> {
  final _life = CancelToken();
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  AccessLease? _lease;
  Timer? _transportRouteDraftExpiry;
  VoidCallback? _unregister;
  bool _ready = false, _failed = false;

  bool get _scope => mounted && !_life.isCancelled &&
      identical(widget.school, _school) && identical(widget.runtime, _runtime) &&
      _school.canCreateTransportRouteDraft && _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended && _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  void _clear() {
    _life.cancel();
    _transportRouteDraftExpiry?.cancel();_transportRouteDraftExpiry=null;
    _unregister?.call();
    _unregister = null;
    _lease = null;
    _ready = false;
    _failed = true;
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
    _transportRouteDraftExpiry=Timer.periodic(const Duration(milliseconds:250),(_)=>_changed());
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  @override
  void didUpdateWidget(covariant _TransportRouteDraftCreationGate oldWidget) {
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
      await _runtime.directory.verifyTransportRouteDraftCreationAccess(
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
    final lease = _lease;
    if (_ready && _scope && lease != null && _session.isCurrentBearer(lease)) {
      return _ReviewedTransportRouteDraftCreationView(
        school: _school, runtime: _runtime, lease: lease, close: widget.close,
      );
    }
    if (_failed || !_scope) {
      return _Notice('Transport route draft creation unavailable',
        'Current management access could not be verified. Return to school tools for a fresh check.',
        actions: [('Return to school tools', widget.close)]);
    }
    return const _Busy();
  }
}

class _ReviewedTransportRouteDraftCreationView extends StatefulWidget {
  const _ReviewedTransportRouteDraftCreationView({
    required this.school, required this.runtime, required this.lease, required this.close,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final AccessLease lease;
  final VoidCallback close;
  @override
  State<_ReviewedTransportRouteDraftCreationView> createState() =>
      _ReviewedTransportRouteDraftCreationViewState();
}

class _ReviewedTransportRouteDraftCreationViewState extends State<_ReviewedTransportRouteDraftCreationView> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _lease = widget.lease;
  final _code = TextEditingController(), _label = TextEditingController();
  ReviewedTransportRouteDraftCreation? _review;
  TransportRouteDraftCreationOutcome? _outcome;
  CancelToken? _request;
  VoidCallback? _unregister;
  bool _confirmed = false, _failed = false, _inputInvalid = false;

  bool get _current => mounted && identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) && identical(widget.lease, _lease) &&
      _school.canCreateTransportRouteDraft && _session.isCurrentBearer(_lease);

  void _clear() {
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

  void _changed() {
    if (mounted && !_current) setState(_clear);
  }

  @override
  void initState() {
    super.initState();
    _session.addListener(_changed);
    try {
      _unregister = _session.registerAccessCleanup(_lease, () {
        if (mounted) setState(_clear);
      });
    } on NoWorkspaceSession {
      _clear();
    }
  }

  @override
  void didUpdateWidget(covariant _ReviewedTransportRouteDraftCreationView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _clear();
  }

  @override
  void dispose() {
    _session.removeListener(_changed);
    _unregister?.call();
    _unregister = null;
    _clear();
    _code.dispose();
    _label.dispose();
    super.dispose();
  }

  bool _pending(CancelToken request) =>
      _current && identical(_request, request) && !request.isCancelled;

  Future<void> _prepare() async {
    if (!_current || _request != null || _review != null || _outcome != null || _failed) return;
    final code = _code.text, label = _label.text;
    if (reviewTransportRouteDraftCreationText(code, label) == null) {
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
      final review = await _runtime.directory.reviewTransportRouteDraftCreation(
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

  Future<void> _send() async {
    final review = _review;
    if (!_current || _request != null || review == null ||
        !_confirmed || _outcome != null ||
        !_runtime.directory.canConfirmTransportRouteDraftCreation(_school, review)) {
      return;
    }
    final request = CancelToken();
    setState(() {
      _request = request;
      _confirmed = false;
    });
    final result = await _runtime.directory.confirmTransportRouteDraftCreation(
      _school, review, confirmed: true, cancel: request,
    );
    if (!_pending(request)) return;
    setState(() {
      _request = null;
      _outcome = result;
      if (result != TransportRouteDraftCreationOutcome.uncertain ||
          !_runtime.directory.canObserveTransportRouteDraftCreation(_school, review)) {
        review.forget();
        _review = null;
      }
      _code.clear();
      _label.clear();
    });
  }

  Future<void> _observe() async {
    final review = _review;
    if (!_current || _request != null || review == null ||
        _outcome != TransportRouteDraftCreationOutcome.uncertain ||
        !_runtime.directory.canObserveTransportRouteDraftCreation(_school, review)) {
      return;
    }
    final request = CancelToken();
    setState(() => _request = request);
    final result = await _runtime.directory.observeTransportRouteDraftCreation(_school, review, cancel: request);
    if (!_pending(request)) return;
    setState(() {
      _request = null;
      _outcome = result;
      review.forget();
      _review = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final review = _review, outcome = _outcome, busy = _request != null;
    final text = review?.text;
    return ListView(padding: const EdgeInsets.all(16), children: [
      OutlinedButton(onPressed: widget.close, child: const Text('Return to school tools')),
      const _Heading('Create one empty transport route draft', 'Metadata only'),
      const Text('Create a route code and label only. This adds no stops, assignments, vehicles, trips or publication.'),
      const Text('Use uppercase letters, digits, underscores or hyphens for the code; enter a canonical label without outer whitespace or control characters.'),
      if (busy) const LinearProgressIndicator(semanticsLabel: 'Checking exact transport route draft creation'),
      if (_failed)
        const Text('The proposed code or current management access could not be verified. No creation request was sent. Return for a fresh review.'),
      if (_inputInvalid)
        const Text('Enter a canonical route code and label within the displayed limits.'),
      if (review == null && outcome == null && !busy && !_failed) ...[
        TextField(controller: _code, maxLength: 30,
          decoration: const InputDecoration(labelText: 'Transport route draft code')),
        TextField(controller: _label, maxLength: 120,
          decoration: const InputDecoration(labelText: 'Transport route draft label')),
        FilledButton(onPressed: _prepare, child: const Text('Review exact empty transport route draft')),
      ],
      if (review != null && text != null && outcome == null && !busy) ...[
        const Text('Exact reviewed empty transport route draft'),
        Text('Route code: ${text.code}'),
        Text('Route label: ${text.label}'),
        const Text('This review is not a reservation or a check that the code is unused. Native current management and module access will be checked again.'),
        CheckboxListTile(value: _confirmed, onChanged: (v) => setState(() => _confirmed = v == true),
          title: const Text('I confirm creating this exact empty transport route draft once.')),
        FilledButton(
          onPressed: _confirmed && _runtime.directory.canConfirmTransportRouteDraftCreation(_school, review) ? _send : null,
          child: const Text('Create reviewed empty transport route draft'),
        ),
        OutlinedButton(
          onPressed: () => setState(() {
            review.forget();
            _review = null;
            _confirmed = false;
          }),
          child: const Text('Return without creating'),
        ),
      ],
      if (outcome != null && !busy)
        Semantics(liveRegion: true, child: Text(switch (outcome) {
          TransportRouteDraftCreationOutcome.recorded =>
            'Transport route draft creation recorded by exact private receipt and empty draft readback. Nothing was published or physically assigned.',
          TransportRouteDraftCreationOutcome.notSent =>
            'No transport route draft creation request was sent by this confirmation. Return for a fresh review.',
          TransportRouteDraftCreationOutcome.uncertain =>
            review != null && _runtime.directory.canObserveTransportRouteDraftCreation(_school, review)
                ? 'The transport route draft creation outcome could not be verified. Do not resend. Check only the exact known private receipt.'
                : 'The transport route draft creation outcome could not be verified. Do not resend or search by code.',
          TransportRouteDraftCreationOutcome.observed =>
            'The exact empty draft identified by the known private receipt is currently observed.',
        })),
      if (outcome == TransportRouteDraftCreationOutcome.uncertain && review != null && !busy &&
          _runtime.directory.canObserveTransportRouteDraftCreation(_school, review))
        OutlinedButton(onPressed: _observe, child: const Text('Check exact empty transport route draft without creating')),
    ]);
  }
}
