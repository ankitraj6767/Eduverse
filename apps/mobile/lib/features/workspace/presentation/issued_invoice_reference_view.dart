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
  IssuedInvoiceReferenceMatch? _match;
  CancelToken? _evidencePending;
  IssuedInvoiceRecordedEvidence? _evidence;
  bool _evidenceUnavailable = false;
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
    _forgetEvidence();
    _match = null;
    _invalid = false;
    _unverified = false;
  }

  void _forgetEvidence() {
    _evidencePending?.cancel();
    _evidencePending = null;
    _evidence = null;
    _evidenceUnavailable = false;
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
    if (!_current || _pending != null || _evidencePending != null) return;
    final normalized = normalizeIssuedInvoiceReference(_reference.text);
    if (normalized == null) {
      setState(() {
        _match = null;
        _forgetEvidence();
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
    IssuedInvoiceReferenceMatch? match;
    try {
      match = await _runtime.directory.readIssuedInvoiceReference(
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
      _match = match;
      _unverified = match == null;
    });
  }

  Future<void> _reviewEvidence() async {
    final selected = _match;
    if (!_current ||
        selected == null ||
        _pending != null ||
        _evidencePending != null) {
      return;
    }
    final request = CancelToken();
    setState(() {
      _forgetEvidence();
      _evidencePending = request;
    });
    IssuedInvoiceRecordedEvidence? result;
    var denied = false;
    try {
      result = await _runtime.directory.readIssuedInvoiceRecordedEvidence(
        _school,
        selected,
        cancel: request,
      );
    } on DirectoryFailure catch (error) {
      denied =
          error.kind == DirectoryFailureKind.signInRequired ||
          error.kind == DirectoryFailureKind.forbidden;
    }
    if (!_current ||
        !identical(_match, selected) ||
        !identical(_evidencePending, request)) {
      return;
    }
    setState(() {
      _evidencePending = null;
      _evidence = result;
      _evidenceUnavailable = result == null;
      if (denied) _match = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final issued = _match?.issuedAt;
    final stamp = issued
        ?.toIso8601String()
        .replaceFirst('T', ' ')
        .replaceFirst('Z', ' UTC');
    final evidence = _evidence;
    final date = MaterialLocalizations.of(context).formatFullDate;
    return _List(
      count: 7,
      item: (_, i) => switch (i) {
        0 => _Heading('Check an issued invoice reference', _school.displayName),
        1 => const Text(
          'Enter one reference you already know. Checking a reference only confirms its issue time. It does not open invoice details or confirm payment.',
        ),
        2 => TextField(
          controller: _reference,
          enabled: _pending == null && _evidencePending == null,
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
            if (_invalid ||
                _unverified ||
                _match != null ||
                _evidenceUnavailable) {
              setState(() {
                _match = null;
                _forgetEvidence();
                _invalid = false;
                _unverified = false;
              });
            }
          },
        ),
        3 => FilledButton(
          onPressed: _pending == null && _evidencePending == null
              ? _check
              : null,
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
        5 => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            if (_match != null)
              OutlinedButton(
                onPressed: _evidencePending == null ? _reviewEvidence : null,
                child: Text(
                  evidence != null || _evidenceUnavailable
                      ? 'Refresh internal recorded amounts'
                      : 'Review internal recorded amounts',
                ),
              ),
            if (_evidencePending != null)
              Semantics(
                liveRegion: true,
                child: const Text('Checking internal recorded amounts…'),
              ),
            if (_evidenceUnavailable)
              Semantics(
                liveRegion: true,
                child: const Text(
                  'Internal recorded amounts could not be verified.',
                ),
              ),
            if (_match case final selected?)
              _KnownStaffReceiptSection(
                key: ObjectKey(selected),
                school: _school,
                runtime: _runtime,
                match: selected,
                isCurrent: () => _current && identical(_match, selected),
                onDenied: () {
                  if (!_current || !identical(_match, selected)) return;
                  setState(() {
                    _forgetEvidence();
                    _match = null;
                    _unverified = true;
                  });
                },
              ),
            if (_match case final selected? when _school.canRecordStaffOfflineReceipt)
              _StaffRecordedFeeIntentSection(
                key: ValueKey(('staff-recorded-fee-intent', selected)),
                school: _school,
                runtime: _runtime,
                match: selected,
                isCurrent: () => _current && identical(_match, selected),
              ),
            if (evidence != null) ...[
              Semantics(
                header: true,
                child: Text(
                  'Internal invoice evidence · ${date(evidence.schoolToday)}',
                ),
              ),
              Semantics(liveRegion: true, child: Text(evidence.status)),
              const Text(
                'Internal records only. This does not confirm payment, bank settlement or accounting entries.',
              ),
              if (evidence.needsReview) ...[
                const Text(
                  'No totals are shown because the internal records need review.',
                ),
                for (final reason in evidence.discrepancyMessages) Text(reason),
              ],
              for (final (label, amount) in evidence.amounts)
                Text('$label: $amount'),
              if (!evidence.needsReview)
                const Text(
                  'Scheduled uses the issued line dates through the school '
                  'date shown above. It is not an overdue amount or an '
                  'allocation of recorded payments.',
                ),
            ],
          ],
        ),
        _ => const SizedBox(height: 12),
      },
    );
  }
}

class _KnownStaffReceiptSection extends StatefulWidget {
  const _KnownStaffReceiptSection({
    required super.key,
    required this.school,
    required this.runtime,
    required this.match,
    required this.isCurrent,
    required this.onDenied,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final IssuedInvoiceReferenceMatch match;
  final bool Function() isCurrent;
  final VoidCallback onDenied;

  @override
  State<_KnownStaffReceiptSection> createState() =>
      _KnownStaffReceiptSectionState();
}

class _KnownStaffReceiptSectionState extends State<_KnownStaffReceiptSection> {
  final _input = TextEditingController();
  CancelToken? _pending;
  RecordedStaffReceiptStatus? _status;
  bool _opened = false;
  bool _invalid = false;
  bool _unverified = false;

  void _clear() {
    _pending?.cancel();
    _pending = null;
    _input.clear();
    _status = null;
    _invalid = false;
    _unverified = false;
  }

  @override
  void dispose() {
    _clear();
    _input.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (!_opened || _pending != null || !widget.isCurrent()) return;
    final reference = _input.text;
    if (!isFamilyReceiptReference(reference)) {
      setState(() {
        _clear();
        _invalid = true;
      });
      return;
    }
    final request = CancelToken();
    FocusScope.of(context).unfocus();
    setState(() {
      _clear();
      _pending = request;
    });
    RecordedStaffReceiptStatus? status;
    var denied = false;
    try {
      status = await widget.runtime.directory.readKnownStaffReceiptStatus(
        widget.school,
        widget.match,
        reference,
        cancel: request,
      );
    } on DirectoryFailure catch (error) {
      denied =
          error.kind == DirectoryFailureKind.signInRequired ||
          error.kind == DirectoryFailureKind.forbidden;
    }
    if (!mounted || !widget.isCurrent() || !identical(_pending, request)) {
      return;
    }
    if (denied) {
      widget.onDenied();
      return;
    }
    setState(() {
      _pending = null;
      _status = status;
      _unverified = status == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_opened) {
      return OutlinedButton(
        onPressed: () => setState(() => _opened = true),
        child: const Text('Check recorded receipt status'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        const Text(
          'Use one full receipt reference you already have for this '
          'invoice. This only checks its internal ledger status.',
        ),
        TextField(
          controller: _input,
          enabled: _pending == null,
          decoration: const InputDecoration(
            labelText: 'Known receipt reference',
          ),
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          enableInteractiveSelection: false,
          autofillHints: null,
          onChanged: (_) {
            if (_status != null || _invalid || _unverified) {
              setState(() {
                _status = null;
                _invalid = false;
                _unverified = false;
              });
            }
          },
        ),
        OutlinedButton(
          onPressed: _pending == null ? _verify : null,
          child: const Text('Verify exact recorded receipt'),
        ),
        Semantics(
          liveRegion: true,
          child: Text(switch ((
            _pending != null,
            _invalid,
            _unverified,
            _status,
          )) {
            (true, _, _, _) => 'Checking the exact receipt…',
            (_, true, _, _) =>
              'Enter RCPT- followed by the full 32 uppercase hexadecimal characters.',
            (_, _, true, _) =>
              'The current status of that receipt could not be verified.',
            (_, _, _, RecordedStaffReceiptStatus.recorded) =>
              'No reversal is recorded for this receipt.',
            (_, _, _, RecordedStaffReceiptStatus.reversed) =>
              'This receipt is reversed in the school ledger.',
            _ => '',
          }),
        ),
        if (_status != null)
          const Text(
            'This does not confirm settlement, a payment or a refund.',
          ),
        TextButton(
          onPressed: () => setState(() {
            _clear();
            _opened = false;
          }),
          child: const Text('Close receipt check'),
        ),
      ],
    );
  }
}
