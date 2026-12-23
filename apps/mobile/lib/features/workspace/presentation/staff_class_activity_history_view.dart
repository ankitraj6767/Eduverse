part of 'workspace_screen.dart';

/// Historical group records are intentionally separate from the daily
/// record flow. This surface has no write, roster or participation controls.
class _StaffClassActivityHistoryView extends StatefulWidget {
  const _StaffClassActivityHistoryView({required this.school,
    required this.assigned, required this.runtime, required this.onBack});

  final SchoolMembership school;
  final AssignedClass assigned;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;

  @override
  State<_StaffClassActivityHistoryView> createState() =>
      _StaffClassActivityHistoryViewState();
}

class _StaffClassActivityHistoryViewState extends State<_StaffClassActivityHistoryView> {
  late final _school = widget.school;
  late final _assigned = widget.assigned;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  final _from = TextEditingController(), _to = TextEditingController();
  CancelToken? _pending;
  HistoricalClassActivity? _result;
  String? _error;

  bool get _current => mounted && identical(widget.school, _school) &&
      identical(widget.assigned, _assigned) && identical(widget.runtime, _runtime) &&
      _school.canReadClassActivity && _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended && _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_scopeChanged);
  }

  void _clear() {
    _pending?.cancel();
    _pending = null;
    _result = null;
    _error = null;
    _from.clear();
    _to.clear();
  }

  void _scopeChanged() {
    if (mounted && !_current) setState(_clear);
  }

  @override
  void didUpdateWidget(covariant _StaffClassActivityHistoryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _clear();
  }

  @override
  void dispose() {
    _session.removeListener(_scopeChanged);
    _pending?.cancel();
    _from.dispose();
    _to.dispose();
    _result = null;
    super.dispose();
  }

  Future<void> _check() async {
    if (!_current || _pending != null) return;
    final from = _from.text, to = _to.text;
    if (classActivityHistoryRange(_assigned, from, to) == null) {
      setState(() {
        _result = null;
        _error = 'Enter 1–31 valid school dates within the selected academic year.';
      });
      return;
    }
    final request = CancelToken();
    FocusScope.of(context).unfocus();
    setState(() {
      _pending = request;
      _result = null;
      _error = null;
    });
    try {
      final result = await _runtime.directory.readAssignedClassActivityHistory(
          _school, _assigned, from, to, cancel: request);
      if (!_current || !identical(_pending, request) || request.isCancelled) return;
      setState(() {
        _pending = null;
        _result = result;
      });
    } catch (_) {
      if (!_current || !identical(_pending, request)) return;
      setState(() {
        _pending = null;
        _error = 'The exact group activity history could not be verified. Check the selected past dates and current access.';
      });
    }
  }

  Widget _dateField(TextEditingController controller, String label) => TextField(
    controller: controller, enabled: _pending == null,
    maxLength: 10, keyboardType: TextInputType.datetime,
    autocorrect: false, enableSuggestions: false,
    decoration: InputDecoration(labelText: label, hintText: 'YYYY-MM-DD'),
    onChanged: (_) => setState(() {
      _result = null;
      _error = null;
    }));

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final result = _result;
    return ListView(padding: const EdgeInsets.all(16), children: [
      OutlinedButton(onPressed: widget.onBack,
        child: const Text('Return to group activities')),
      _Heading('Historical group activities', '${_assigned.label} · Section: ${_assigned.section}'),
      Text('Choose 1–31 past school-local dates within ${_labelDateRange(context, _assigned.startsOn, _assigned.endsOn)}. Today and future dates are not available.'),
      const Text('Recorded group categories only. Missing days are not evidence that activities did not happen. No individual participation, attendance or assessment is shown.'),
      _dateField(_from, 'From school date'),
      _dateField(_to, 'To school date'),
      FilledButton(onPressed: _pending == null ? _check : null,
        child: const Text('Check historical group activities')),
      if (_pending != null)
        const LinearProgressIndicator(semanticsLabel: 'Checking historical group activities'),
      if (_error != null) Semantics(liveRegion: true, child: Text(_error!)),
      if (result != null) ...[
        Text('School timezone: ${result.timezone}'),
        Semantics(liveRegion: true, child: Text(result.days.isEmpty
          ? 'No group activity categories were recorded for these dates.'
          : 'Group activity history ready. Only recorded dates are shown.')),
        for (final day in result.days)
          Card(child: ListTile(title: Text(MaterialLocalizations.of(context).formatFullDate(day.day)),
            subtitle: Text(day.labels.join('\n')))),
      ],
    ]);
  }
}
