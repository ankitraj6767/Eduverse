part of 'workspace_screen.dart';

class _CampusCatalogueCreationGate extends StatefulWidget {
  const _CampusCatalogueCreationGate({
    super.key, required this.school, required this.runtime, required this.close,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback close;
  @override
  State<_CampusCatalogueCreationGate> createState() => _CampusCatalogueCreationGateState();
}

class _CampusCatalogueCreationGateState extends State<_CampusCatalogueCreationGate> {
  final _life = CancelToken();
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  AccessLease? _lease;
  VoidCallback? _unregister;
  bool _ready = false, _failed = false;

  bool get _scope => mounted && !_life.isCancelled &&
      identical(widget.school, _school) && identical(widget.runtime, _runtime) &&
      _school.canCreateCampusCatalogue && _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended && _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  void _clear() {
    _life.cancel();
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
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  @override
  void didUpdateWidget(covariant _CampusCatalogueCreationGate oldWidget) {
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
      await _runtime.directory.verifyCampusCatalogueCreationAccess(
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
      return _ReviewedCampusCatalogueCreationView(
        school: _school, runtime: _runtime, lease: lease, close: widget.close,
      );
    }
    if (_failed || !_scope) {
      return _Notice('Campus catalogue creation unavailable',
        'Current management access could not be verified. Return to school tools for a fresh check.',
        actions: [('Return to school tools', widget.close)]);
    }
    return const _Busy();
  }
}

class _ReviewedCampusCatalogueCreationView extends StatefulWidget {
  const _ReviewedCampusCatalogueCreationView({
    required this.school, required this.runtime, required this.lease, required this.close,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final AccessLease lease;
  final VoidCallback close;
  @override
  State<_ReviewedCampusCatalogueCreationView> createState() =>
      _ReviewedCampusCatalogueCreationViewState();
}

class _ReviewedCampusCatalogueCreationViewState extends State<_ReviewedCampusCatalogueCreationView> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _lease = widget.lease;
  final _code = TextEditingController(), _label = TextEditingController();
  ReviewedCampusCatalogueCreation? _review;
  CampusCatalogueCreationOutcome? _outcome;
  CancelToken? _request;
  VoidCallback? _unregister;
  bool _confirmed = false, _failed = false, _inputInvalid = false;

  bool get _current => mounted && identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) && identical(widget.lease, _lease) &&
      _school.canCreateCampusCatalogue && _session.isCurrentBearer(_lease);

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
  void didUpdateWidget(covariant _ReviewedCampusCatalogueCreationView oldWidget) {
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
    if (reviewCampusCatalogueCreationText(code, label) == null) {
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
      final review = await _runtime.directory.reviewCampusCatalogueCreation(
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
        !_runtime.directory.canConfirmCampusCatalogueCreation(_school, review)) {
      return;
    }
    final request = CancelToken();
    setState(() {
      _request = request;
      _confirmed = false;
    });
    final result = await _runtime.directory.confirmCampusCatalogueCreation(
      _school, review, confirmed: true, cancel: request,
    );
    if (!_pending(request)) return;
    setState(() {
      _request = null;
      _outcome = result;
      if (result != CampusCatalogueCreationOutcome.uncertain ||
          !_runtime.directory.canObserveCampusCatalogueCreation(_school, review)) {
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
        _outcome != CampusCatalogueCreationOutcome.uncertain ||
        !_runtime.directory.canObserveCampusCatalogueCreation(_school, review)) {
      return;
    }
    final request = CancelToken();
    setState(() => _request = request);
    final result = await _runtime.directory.observeCampusCatalogueCreation(_school, review, cancel: request);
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
      const _Heading('Create one campus catalogue entry', 'Metadata only'),
      const Text('Create a catalogue code and label only. This does not assign a campus, grant access, or establish a physical site.'),
      const Text('This mobile form supports English letters, digits and selected ASCII punctuation only. Use the existing web form for Unicode labels.'),
      if (busy) const LinearProgressIndicator(semanticsLabel: 'Checking exact campus catalogue creation'),
      if (_failed)
        const Text('The proposed code or current management access could not be verified. No creation request was sent. Return for a fresh review.'),
      if (_inputInvalid)
        const Text('Enter a valid catalogue code and an ASCII label within the displayed limits.'),
      if (review == null && outcome == null && !busy && !_failed) ...[
        TextField(controller: _code, maxLength: 32,
          decoration: const InputDecoration(labelText: 'Campus catalogue code')),
        TextField(controller: _label, maxLength: 100,
          decoration: const InputDecoration(labelText: 'Campus catalogue label')),
        FilledButton(onPressed: _prepare, child: const Text('Review exact campus catalogue entry')),
      ],
      if (review != null && text != null && outcome == null && !busy) ...[
        const Text('Exact reviewed campus catalogue entry'),
        Text('Catalogue code: ${text.code}'),
        Text('Catalogue label: ${text.label}'),
        const Text('This review is not a reservation or a check that the code is unused. Native current management and module access will be checked again.'),
        CheckboxListTile(value: _confirmed, onChanged: (v) => setState(() => _confirmed = v == true),
          title: const Text('I confirm creating this exact campus catalogue entry once.')),
        FilledButton(
          onPressed: _confirmed && _runtime.directory.canConfirmCampusCatalogueCreation(_school, review) ? _send : null,
          child: const Text('Create reviewed campus catalogue entry'),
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
          CampusCatalogueCreationOutcome.recorded =>
            'Campus catalogue creation recorded by the exact private native receipt. No assignment or physical location change was requested.',
          CampusCatalogueCreationOutcome.notSent =>
            'No campus catalogue creation request was sent by this confirmation. Return for a fresh review.',
          CampusCatalogueCreationOutcome.uncertain =>
            review != null && _runtime.directory.canObserveCampusCatalogueCreation(_school, review)
                ? 'The campus catalogue creation outcome could not be verified. Do not resend. Check only the exact reviewed entry.'
                : 'The campus catalogue creation outcome could not be verified. Do not resend or search by code. Ask an authorized directory reader if needed.',
          CampusCatalogueCreationOutcome.observed =>
            'The exact initial campus catalogue entry is currently observed. This does not establish which request created it.',
        })),
      if (outcome == CampusCatalogueCreationOutcome.uncertain && review != null && !busy &&
          _runtime.directory.canObserveCampusCatalogueCreation(_school, review))
        OutlinedButton(onPressed: _observe, child: const Text('Check exact campus catalogue entry without creating')),
    ]);
  }
}
