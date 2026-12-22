part of 'workspace_screen.dart';

class _ExactTransportIssueReceiptView extends StatefulWidget {
  const _ExactTransportIssueReceiptView({
    super.key,
    required this.school,
    required this.runtime,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_ExactTransportIssueReceiptView> createState() =>
      _ExactTransportIssueReceiptViewState();
}

class _ExactTransportIssueReceiptViewState
    extends State<_ExactTransportIssueReceiptView> {
  final _routeReference = TextEditingController();
  final _operationReference = TextEditingController();
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  CancelToken? _request;
  RecordedTransportIssueRevocation? _receipt;
  String? _message;

  bool get _current =>
      mounted &&
      identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) &&
      _school.canReadTransportIssueReceipt &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_scopeChanged);
  }

  @override
  void didUpdateWidget(covariant _ExactTransportIssueReceiptView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _clear();
  }

  @override
  void dispose() {
    _session.removeListener(_scopeChanged);
    _request?.cancel();
    _routeReference.dispose();
    _operationReference.dispose();
    super.dispose();
  }

  void _clear() {
    _request?.cancel();
    _request = null;
    _routeReference.clear();
    _operationReference.clear();
    _receipt = null;
    _message = null;
  }

  void _scopeChanged() {
    if (mounted && !_current) setState(_clear);
  }

  void _clearResult() {
    setState(() {
      _receipt = null;
      _message = null;
    });
  }

  Future<void> _check() async {
    if (!_current || _request != null) return;
    final reference = TransportIssueReceiptReference.tryParse(
      _routeReference.text,
      _operationReference.text,
    );
    if (reference == null) {
      setState(() {
        _receipt = null;
        _message = 'Enter both exact references provided by your school.';
      });
      return;
    }
    FocusScope.of(context).unfocus();
    final request = CancelToken();
    setState(() {
      _routeReference.clear();
      _operationReference.clear();
      _receipt = null;
      _message = null;
      _request = request;
    });
    RecordedTransportIssueRevocation? receipt;
    try {
      receipt = await _runtime.directory.exactTransportIssueReceipt(
        _school,
        reference,
        cancel: request,
      );
    } catch (_) {
      // No target, identifier, or result is inferred from a failed lookup.
    }
    if (!_current || !identical(_request, request) || request.isCancelled) {
      return;
    }
    setState(() {
      _request = null;
      _receipt = receipt;
      _message = receipt == null
          ? 'The exact supervisor operation could not be verified.'
          : null;
    });
  }

  Widget _field(TextEditingController controller, String label) => TextField(
    controller: controller,
    enabled: _request == null,
    autocorrect: false,
    enableSuggestions: false,
    enableIMEPersonalizedLearning: false,
    autofillHints: null,
    decoration: InputDecoration(labelText: label),
    onChanged: (_) => _clearResult(),
  );

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    return _List(
      count: 2,
      item: (_, index) => index == 0
          ? _Heading('Check known supervisor operation', _school.displayName)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                const Text(
                  'Enter the exact route reference and operation reference from your '
                  'earlier supervisor review. This does not search for grants or accounts. '
                  'An unavailable receipt does not establish that an operation never committed.',
                ),
                _field(_routeReference, 'Route reference'),
                _field(_operationReference, 'Operation reference'),
                FilledButton(
                  onPressed: _request == null ? _check : null,
                  child: const Text('Check operation receipt'),
                ),
                if (_request != null)
                  const LinearProgressIndicator(
                    semanticsLabel: 'Checking exact supervisor operation',
                  ),
                if (_message case final message?)
                  Semantics(liveRegion: true, child: Text(message)),
                if (_receipt case final receipt?) ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      receipt == RecordedTransportIssueRevocation.revoked
                          ? 'Revocation recorded.'
                          : 'No revocation recorded.',
                    ),
                  ),
                  const Text(
                    'This is the recorded operation status, not proof of continuing '
                    'route access. No grant was issued or changed.',
                  ),
                ],
              ],
            ),
    );
  }
}
