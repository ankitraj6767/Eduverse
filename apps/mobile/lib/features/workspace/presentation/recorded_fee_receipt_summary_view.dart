part of 'workspace_screen.dart';

/// One explicit tenant/currency/past date observation. No ledger navigation,
/// identity, inferred missing days, settlement, or as-of balance.
class _RecordedFeeReceiptSummaryView extends StatefulWidget {
  const _RecordedFeeReceiptSummaryView({
    required this.school, required this.runtime, required this.onBack,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_RecordedFeeReceiptSummaryView> createState() =>
      _RecordedFeeReceiptSummaryViewState();
}

class _RecordedFeeReceiptSummaryViewState extends State<_RecordedFeeReceiptSummaryView> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  final _from = TextEditingController(), _to = TextEditingController(),
      _currency = TextEditingController();
  CancelToken? _request;
  RecordedFeeReceiptSummary? _summary;
  String? _error;

  bool get _current => mounted && identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) && _school.permissions.contains('fees.read') &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      _session.generation == _generation && _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_scopeChanged);
  }
  void _clear() {
    _request?.cancel();
    _request = null;
    _summary = null;
    _error = null;
    _from.clear();
    _to.clear();
    _currency.clear();
  }
  void _scopeChanged() {
    if (mounted && !_current) setState(_clear);
  }
  @override
  void didUpdateWidget(covariant _RecordedFeeReceiptSummaryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _clear();
  }
  @override
  void dispose() {
    _session.removeListener(_scopeChanged);
    _request?.cancel();
    _summary = null;
    _from.dispose();
    _to.dispose();
    _currency.dispose();
    super.dispose();
  }
  Future<void> _check() async {
    if (!_current || _request != null) return;
    final from = _from.text, to = _to.text, currency = _currency.text;
    if (recordedFeeReceiptRange(from, to) == null || !recordedFeeReceiptCurrency(currency)) {
      setState(() {
        _summary = null;
        _error = 'Enter up to 31 valid school dates and one uppercase currency code.';
      });
      return;
    }
    FocusScope.of(context).unfocus();
    final request = CancelToken();
    setState(() {
      _request = request;
      _summary = null;
      _error = null;
    });
    try {
      final result = await _runtime.directory.recordedFeeReceiptSummary(
        _school, from, to, currency, cancel: request);
      if (!_current || !identical(_request, request) || request.isCancelled) return;
      setState(() {
        _request = null;
        _summary = result;
      });
    } catch (_) {
      if (!_current || !identical(_request, request)) return;
      setState(() {
        _request = null;
        _error = 'This exact recorded receipt summary could not be verified. Check current access, currency and strictly past school dates.';
      });
    }
  }
  Widget _entry(TextEditingController controller, String label, int maxLength) =>
      TextField(controller: controller, enabled: _request == null,
        maxLength: maxLength, autocorrect: false, enableSuggestions: false,
        decoration: InputDecoration(labelText: label),
        onChanged: (_) => setState(() {
          _summary = null;
          _error = null;
        }));

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final summary = _summary;
    return ListView(padding: const EdgeInsets.all(16), children: [
      OutlinedButton(onPressed: widget.onBack, child: const Text('Return to fees')),
      _Heading('Recorded offline receipt summary', _school.displayName),
      const Text('Choose one currency and up to 31 strictly past school-local dates. Only stored received-on dates with recorded offline receipts of issued invoices are shown.'),
      const Text('Current correction status at this check, not as-of the selected dates. Later receipts or corrections can change this observation. These totals do not establish cash, bank balance, income, settlement, refunds, payments or any provider reconciliation.'),
      _entry(_from, 'Received on from (YYYY-MM-DD)', 10),
      _entry(_to, 'Received on to (YYYY-MM-DD)', 10),
      _entry(_currency, 'Currency (three uppercase letters)', 3),
      FilledButton(onPressed: _request == null ? _check : null,
        child: const Text('Check recorded receipt summary')),
      if (_request != null)
        const LinearProgressIndicator(semanticsLabel: 'Checking recorded receipt summary'),
      if (_error != null) Semantics(liveRegion: true, child: Text(_error!)),
      if (summary != null) ...[
        Text('Checked for ${summary.from} to ${summary.to} · ${summary.currency.code}'),
        Text('School date at check: ${summary.schoolToday} · ${summary.timezone}'),
        Semantics(liveRegion: true, child: Text(summary.days.isEmpty
          ? 'No recorded offline receipts were returned for this exact selection.'
          : 'Recorded receipt summary ready for this exact selection.')),
        for (final row in summary.days)
          Card(child: Padding(padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 6,
              children: [
                Semantics(header: true, child: Text(row.receivedOn)),
                Text('Gross recorded: ${row.grossCount} · ${summary.currency.formatBigMinor(row.grossMinor)}'),
                Text('Currently reversed: ${row.currentlyReversedCount} · ${summary.currency.formatBigMinor(row.currentlyReversedMinor)}'),
                Text('Currently active: ${row.currentlyActiveCount} · ${summary.currency.formatBigMinor(row.currentlyActiveMinor)}'),
              ]))),
        if (summary.days.isNotEmpty)
          Card(child: Padding(padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 6,
              children: [
                Semantics(header: true, child: const Text('Total of returned cohort')),
                Text('Gross recorded total: ${summary.days.fold<int>(0, (sum, row) => sum + row.grossCount)} · ${summary.currency.formatBigMinor(summary.days.fold<BigInt>(BigInt.zero, (sum, row) => sum + row.grossMinor))}'),
                Text('Currently reversed total: ${summary.days.fold<int>(0, (sum, row) => sum + row.currentlyReversedCount)} · ${summary.currency.formatBigMinor(summary.days.fold<BigInt>(BigInt.zero, (sum, row) => sum + row.currentlyReversedMinor))}'),
                Text('Currently active total: ${summary.days.fold<int>(0, (sum, row) => sum + row.currentlyActiveCount)} · ${summary.currency.formatBigMinor(summary.days.fold<BigInt>(BigInt.zero, (sum, row) => sum + row.currentlyActiveMinor))}'),
              ]))),
      ],
    ]);
  }
}
