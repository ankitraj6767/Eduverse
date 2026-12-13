part of 'workspace_screen.dart';

class _AdmissionInvoiceOwnershipView extends StatefulWidget {
  const _AdmissionInvoiceOwnershipView({
    required this.school,
    required this.directory,
    required this.enrollment,
    required this.current,
    super.key,
  });

  final SchoolMembership school;
  final SchoolDirectory directory;
  final ConfirmedAdmissionEnrollment enrollment;
  final bool Function() current;

  @override
  State<_AdmissionInvoiceOwnershipView> createState() =>
      _AdmissionInvoiceOwnershipViewState();
}

enum _InvoiceOwnershipStatus { invalid, pending, unavailable, confirmed }

class _AdmissionInvoiceOwnershipViewState
    extends State<_AdmissionInvoiceOwnershipView> {
  final _input = TextEditingController();
  CancelToken? _pending;
  bool _open = false;
  _InvoiceOwnershipStatus? _status;

  void _clear() {
    _pending?.cancel();
    _pending = null;
    _input.clear();
    _status = null;
    _open = false;
  }

  @override
  void dispose() {
    _clear();
    _input.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    if (!_open || !widget.current() || _pending != null) return;
    final reference = normalizeIssuedInvoiceReference(_input.text);
    if (reference == null) {
      setState(() => _status = _InvoiceOwnershipStatus.invalid);
      return;
    }
    final request = CancelToken();
    FocusScope.of(context).unfocus();
    setState(() {
      _input.clear();
      _pending = request;
      _status = _InvoiceOwnershipStatus.pending;
    });
    var status = _InvoiceOwnershipStatus.unavailable;
    try {
      await widget.directory.verifyAdmissionIssuedInvoiceOwnership(
        widget.school,
        widget.enrollment,
        reference,
        cancel: request,
      );
      status = _InvoiceOwnershipStatus.confirmed;
    } on DirectoryFailure {
      // Unknown, not visible and not matching intentionally look identical.
    }
    if (!mounted || !widget.current() || !identical(_pending, request)) return;
    setState(() {
      _pending = null;
      _status = status;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.current()) return const SizedBox.shrink();
    if (!_open) {
      return OutlinedButton(
        onPressed: () => setState(() => _open = true),
        child: const Text('Check a known issued invoice for this case'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        const Text(
          'Enter one reference you already know. This checks which enrollment '
          'the issued invoice belongs to. It does not confirm payment.',
        ),
        TextField(
          controller: _input,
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
          onChanged: (_) {
            if (_status != null) setState(() => _status = null);
          },
          onSubmitted: (_) => _check(),
        ),
        FilledButton(
          onPressed: _pending == null ? _check : null,
          child: const Text('Check exact invoice ownership'),
        ),
        if (_status case final status?)
          Semantics(
            liveRegion: true,
            child: Text(switch (status) {
              _InvoiceOwnershipStatus.invalid =>
                'Enter FEE- followed by the full 32 hexadecimal characters.',
              _InvoiceOwnershipStatus.pending =>
                'Checking the exact issued invoice…',
              _InvoiceOwnershipStatus.unavailable =>
                'Could not verify an issued invoice for this case.',
              _InvoiceOwnershipStatus.confirmed =>
                'The issued invoice is recorded for the learner enrolled on this case.',
            }),
          ),
        TextButton(
          onPressed: () => setState(_clear),
          child: const Text('Back to recorded enrollment'),
        ),
      ],
    );
  }
}
