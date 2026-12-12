part of 'workspace_screen.dart';

class _StaffSurveyResultsView extends StatefulWidget {
  const _StaffSurveyResultsView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffSurveyResultsView> createState() =>
      _StaffSurveyResultsViewState();
}

class _StaffSurveyResultsViewState extends State<_StaffSurveyResultsView> {
  final _reference = TextEditingController();
  late final SchoolMembership _school;
  late final WorkspaceRuntime _runtime;
  late final int _account, _epoch;
  CancelToken? _pending;
  ClosedStaffSurveyResults? _results;
  bool _unavailable = false;

  @override
  void initState() {
    super.initState();
    _school = widget.school;
    _runtime = widget.runtime;
    final session = _runtime.session;
    _account = session.generation;
    _epoch = session.protectedReadEpoch;
    session.addListener(_sessionChanged);
  }

  bool get _live =>
      mounted &&
      identical(_runtime, widget.runtime) &&
      identical(_school, widget.school) &&
      _school.canReadClosedStaffSurveyResults &&
      _runtime.session.phase == SessionPhase.signedIn &&
      !_runtime.session.protectedReadsSuspended &&
      _runtime.session.generation == _account &&
      _runtime.session.protectedReadEpoch == _epoch;

  void _forget() {
    _pending?.cancel();
    _pending = null;
    _reference.clear();
    _results = null;
    _unavailable = false;
  }

  void _sessionChanged() {
    if (mounted && !_live) setState(_forget);
  }

  @override
  void didUpdateWidget(covariant _StaffSurveyResultsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_live) _forget();
  }

  @override
  void dispose() {
    _runtime.session.removeListener(_sessionChanged);
    _forget();
    _reference.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (!_live || _pending != null || _reference.text.trim().isEmpty) return;
    final reference = _reference.text;
    final token = CancelToken();
    FocusScope.of(context).unfocus();
    setState(() {
      _pending = token;
      _reference.clear();
      _results = null;
      _unavailable = false;
    });
    ClosedStaffSurveyResults? found;
    try {
      found = await _runtime.directory.readKnownClosedStaffSurveyResults(
        _school,
        reference,
        cancel: token,
      );
    } catch (_) {
      // Unknown, non-closed, revoked and incomplete all remain unverified.
    }
    if (!_live || !identical(_pending, token)) return;
    setState(() {
      _pending = null;
      _results = found;
      _unavailable = found == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_live) {
      return const _Notice(
        'Closed survey results unavailable',
        'Return to the workspace to verify current access.',
      );
    }
    final results = _results;
    final children = <Widget>[
      _Heading('Closed staff survey results', _school.displayName),
      const Text(
        'Only combined counts released by the school’s survey privacy rules are shown.',
      ),
      if (_pending != null) const LinearProgressIndicator(),
      if (_unavailable)
        Semantics(
          liveRegion: true,
          child: const Text(
            'These closed survey results could not be verified.',
          ),
        ),
      if (results == null && _pending == null) ...[
        TextField(
          controller: _reference,
          maxLength: 36,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(
            labelText: 'Known closed survey ID',
          ),
        ),
        FilledButton(
          onPressed: _open,
          child: const Text('Check closed survey results'),
        ),
      ],
      if (results != null) ...[
        Text(results.title, style: Theme.of(context).textTheme.titleLarge),
        Text(results.notice),
        for (final (index, question) in results.questions.indexed)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${index + 1}. ${question.prompt}'),
                  if (question.counts case final counts?)
                    for (final cell in counts)
                      Text(
                        '${cell.label}: ${MaterialLocalizations.of(context).formatDecimal(cell.count)}',
                      )
                  else
                    const Text('Counts hidden under the survey privacy rules.'),
                ],
              ),
            ),
          ),
        OutlinedButton(
          onPressed: () => setState(_forget),
          child: const Text('Check another known survey'),
        ),
      ],
    ];
    return _List(count: children.length, item: (_, index) => children[index]);
  }
}
