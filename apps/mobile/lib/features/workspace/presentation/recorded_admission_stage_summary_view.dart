part of 'workspace_screen.dart';

/// Read-only current aggregate for one already selected configured pipeline.
class _RecordedAdmissionStageSummaryView extends StatefulWidget {
  const _RecordedAdmissionStageSummaryView({
    required this.school, required this.runtime, required this.pipeline,
    required this.label, required this.onBack,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StaffAdmissionPipelineLink pipeline;
  final String label;
  final VoidCallback onBack;

  @override
  State<_RecordedAdmissionStageSummaryView> createState() =>
      _RecordedAdmissionStageSummaryViewState();
}

class _RecordedAdmissionStageSummaryViewState extends State<_RecordedAdmissionStageSummaryView> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _pipeline = widget.pipeline;
  late final _label = widget.label;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  CancelToken? _request;
  RecordedAdmissionStageSummary? _result;
  bool _failed = false;

  bool get _current => mounted && identical(_school, widget.school) &&
      identical(_runtime, widget.runtime) && identical(_pipeline, widget.pipeline) &&
      _label == widget.label && _school.canReadAdmissions &&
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
    _result = null;
    _failed = false;
  }
  void _scopeChanged() {
    if (mounted && !_current) setState(_clear);
  }
  @override
  void didUpdateWidget(covariant _RecordedAdmissionStageSummaryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _clear();
  }
  @override
  void dispose() {
    _session.removeListener(_scopeChanged);
    _clear();
    super.dispose();
  }

  Future<void> _check() async {
    if (!_current || _request != null) return;
    final request = CancelToken();
    setState(() {
      _clear();
      _request = request;
    });
    try {
      final result = await _runtime.directory.recordedAdmissionStageSummary(
        _school, _pipeline, cancel: request);
      if (!_current || !identical(_request, request) || request.isCancelled) return;
      setState(() {
        _request = null;
        _result = result;
      });
    } catch (_) {
      if (!_current || !identical(_request, request)) return;
      setState(() {
        _request = null;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final result = _result;
    return ListView(padding: const EdgeInsets.all(16), children: [
      OutlinedButton(onPressed: widget.onBack, child: const Text('Return to selected pipeline')),
      _Heading('Recorded admission stage summary', _label),
      const Text('Current recorded cases for this exact configured pipeline only. A zero is shown only for a verified configured stage with no current matching cases.'),
      const Text('Case records are not unique applicants or a historical funnel. A recorded admitted outcome does not establish learner enrollment.'),
      FilledButton(onPressed: _request == null ? _check : null,
        child: const Text('Check current recorded stage counts')),
      if (_request != null)
        const LinearProgressIndicator(semanticsLabel: 'Checking recorded admission stage counts'),
      if (_failed)
        Semantics(liveRegion: true, child: const Text(
          'This exact recorded stage summary could not be verified. No counts are available.')),
      if (result != null) ...[
        Semantics(liveRegion: true, child: const Text('Current recorded stage summary ready for this exact pipeline.')),
        Text('Total recorded cases: ${result.recordedCaseCount}'),
        for (final stage in result.stages)
          Card(child: ListTile(
            title: Text(stage.label),
            subtitle: Text('Recorded outcome: ${stage.outcome.label}'),
            trailing: Text('${stage.recordedCaseCount}'),
          )),
      ],
    ]);
  }
}
