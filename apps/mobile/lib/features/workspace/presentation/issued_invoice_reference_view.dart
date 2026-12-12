part of 'workspace_screen.dart';

class _IssuedInvoiceReferenceView extends StatefulWidget {
  const _IssuedInvoiceReferenceView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_IssuedInvoiceReferenceView> createState() =>
      _IssuedInvoiceReferenceViewState();
}

class _IssuedInvoiceReferenceViewState
    extends State<_IssuedInvoiceReferenceView> {
  final _reference = TextEditingController();
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  CancelToken? _pending;
  DateTime? _issuedAt;
  bool _invalid = false;
  bool _unverified = false;

  bool get _current =>
      mounted &&
      identical(_school, widget.school) &&
      identical(_runtime, widget.runtime) &&
      _school.canLookupIssuedInvoiceReference &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_onSessionChange);
  }

  void _forget() {
    _pending?.cancel();
    _pending = null;
    _reference.clear();
    _issuedAt = null;
    _invalid = false;
    _unverified = false;
  }

  void _onSessionChange() {
    if (!_current && mounted) setState(_forget);
  }

  @override
  void didUpdateWidget(covariant _IssuedInvoiceReferenceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _forget();
  }

  @override
  void dispose() {
    _session.removeListener(_onSessionChange);
    _forget();
    _reference.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    if (!_current || _pending != null) return;
    final normalized = normalizeIssuedInvoiceReference(_reference.text);
    if (normalized == null) {
      setState(() {
        _issuedAt = null;
        _unverified = false;
        _invalid = true;
      });
      return;
    }
    final request = CancelToken();
    FocusScope.of(context).unfocus();
    setState(() {
      _forget();
      _pending = request;
    });
    DateTime? time;
    try {
      time = await _runtime.directory.readIssuedInvoiceReferenceTime(
        _school,
        normalized,
        cancel: request,
      );
    } on DirectoryFailure {
      // Never disclose status details or echo the attempted reference.
    }
    if (!_current || !identical(_pending, request)) return;
    setState(() {
      _pending = null;
      _issuedAt = time;
      _unverified = time == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final issued = _issuedAt;
    final stamp = issued
        ?.toIso8601String()
        .replaceFirst('T', ' ')
        .replaceFirst('Z', ' UTC');
    return _List(
      count: 6,
      item: (_, i) => switch (i) {
        0 => _Heading('Check an issued invoice reference', _school.displayName),
        1 => const Text(
          'Enter one reference you already know. This check does not open invoice details or show amounts or payment status.',
        ),
        2 => TextField(
          controller: _reference,
          enabled: _pending == null,
          decoration: const InputDecoration(
            labelText: 'Known invoice reference',
          ),
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          enableInteractiveSelection: false,
          autofillHints: null,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _check(),
          onChanged: (_) {
            if (_invalid || _unverified || _issuedAt != null) {
              setState(() {
                _issuedAt = null;
                _invalid = false;
                _unverified = false;
              });
            }
          },
        ),
        3 => FilledButton(
          onPressed: _pending == null ? _check : null,
          child: const Text('Check exact reference'),
        ),
        4 => Semantics(
          liveRegion: true,
          child: Text(switch ((
            _pending != null,
            _invalid,
            _unverified,
            stamp,
          )) {
            (true, _, _, _) => 'Checking the exact reference…',
            (_, true, _, _) =>
              'Enter FEE- followed by the full 32 hexadecimal characters.',
            (_, _, true, _) => 'No issued invoice could be verified.',
            (_, _, _, final value?) =>
              'School recorded a matching issued invoice at $value.',
            _ => '',
          }),
        ),
        _ => const SizedBox(height: 12),
      },
    );
  }
}
