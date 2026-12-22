part of 'workspace_screen.dart';

class _WorkspaceQuickLinkConfigurationView extends StatefulWidget {
  const _WorkspaceQuickLinkConfigurationView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_WorkspaceQuickLinkConfigurationView> createState() =>
      _WorkspaceQuickLinkConfigurationViewState();
}

class _WorkspaceQuickLinkConfigurationViewState
    extends State<_WorkspaceQuickLinkConfigurationView> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _account = _session.generation;
  late final _foreground = _session.protectedReadEpoch;
  CancelToken? _request;
  WorkspaceQuickLinkConfiguration? _configuration;
  bool _failed = false;
  List<ConfiguredWorkspaceTool>? _draft;
  ReviewedWorkspaceQuickLinks? _review;
  WorkspaceQuickLinkWriteOutcome? _outcome;

  bool get _current =>
      mounted &&
      identical(_school, widget.school) &&
      identical(_runtime, widget.runtime) &&
      _school.canReadWorkspaceQuickLinkConfiguration &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _account &&
      _session.protectedReadEpoch == _foreground;

  @override
  void initState() {
    super.initState();
    _session.addListener(_privacyChanged);
    unawaited(_refresh());
  }

  @override
  void didUpdateWidget(
    covariant _WorkspaceQuickLinkConfigurationView oldWidget,
  ) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _forget();
  }

  @override
  void dispose() {
    _session.removeListener(_privacyChanged);
    _forget();
    super.dispose();
  }

  void _privacyChanged() {
    if (mounted && !_current) setState(_forget);
  }

  void _forget() {
    _request?.cancel();
    _request = null;
    _configuration = null;
    _failed = false;
    _draft = null;
    _review?.forget();
    _review = null;
    _outcome = null;
  }

  Future<void> _refresh() async {
    if (!_current || _request != null) return;
    final request = CancelToken();
    setState(() {
      _forget();
      _request = request;
    });
    bool stillSelected() => _current && identical(_request, request);
    try {
      final configuration = await _runtime.directory
          .readWorkspaceQuickLinkConfiguration(_school, cancel: request);
      if (!stillSelected() || request.isCancelled) return;
      setState(() {
        _request = null;
        _configuration = configuration;
      });
    } catch (_) {
      // An invalid oversized reply can cancel its own transport; clear that
      // request if it still belongs to this view, never an old school or epoch.
      if (!stillSelected()) return;
      setState(() {
        _request = null;
        _failed = true;
      });
    }
  }

  bool _changed(WorkspaceQuickLinkConfiguration base, List<ConfiguredWorkspaceTool> draft) {
    if (base.links.length != draft.length) return true;
    for (var i = 0; i < draft.length; i++) {
      if (base.links[i] != draft[i]) return true;
    }
    return false;
  }

  Future<void> _prepare() async {
    final base = _configuration, draft = _draft;
    if (!_current || _request != null || base == null || draft == null ||
        !_changed(base, draft) || _review != null) {
      return;
    }
    final request = CancelToken();
    setState(() => _request = request);
    ReviewedWorkspaceQuickLinks? review;
    try {
      review = await _runtime.directory.reviewWorkspaceQuickLinks(_school, base, draft, cancel: request);
    } catch (_) {
      // Stale, unavailable or unverified current order does not offer confirmation.
    }
    if (!_current || !identical(_request, request)) {
      review?.forget();
      return;
    }
    setState(() {
      _request = null;
      _review = review;
      if (review == null) {
        _configuration = null;
        _draft = null;
        _failed = true;
      }
    });
  }

  Future<void> _confirm({bool checkOnly = false}) async {
    final review = _review;
    if (!_current || _request != null || review == null ||
        (checkOnly ? _outcome != WorkspaceQuickLinkWriteOutcome.uncertain : _outcome != null)) {
      return;
    }
    final request = CancelToken();
    setState(() => _request = request);
    final outcome = checkOnly
        ? await _runtime.directory.checkWorkspaceQuickLinkReview(_school, review, cancel: request)
        : await _runtime.directory.saveReviewedWorkspaceQuickLinks(_school, review, cancel: request);
    if (!_current || !identical(_request, request)) return;
    setState(() {
      _request = null;
      _outcome = outcome;
      _configuration = null;
      _draft = null;
      if (outcome != WorkspaceQuickLinkWriteOutcome.uncertain) {
        review.forget();
        _review = null;
      }
    });
  }

  List<Widget> _orderRows(String title, List<ConfiguredWorkspaceTool> links) => [
    Semantics(header: true, child: Text(title)),
    if (links.isEmpty) const Text('No shortcuts'),
    for (var i = 0; i < links.length; i++) Text('${i + 1}. ${links[i].label}'),
  ];

  @override
  Widget build(BuildContext context) {
    if (!_current) {
      return const _Notice(
        'Saved dashboard shortcuts unavailable',
        'Return to school tools and reopen this view to check current access.',
      );
    }
    final configuration = _configuration;
    final draft = _draft;
    final review = _review;
    final outcome = _outcome;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _Heading('Saved dashboard shortcuts', _school.displayName),
        const Text(
          'This shows the school’s saved shortcut order, not the tools you '
          'can currently open. Available shortcuts depend on permissions, '
          'modules, and the client. Editing the saved school order does not grant access '
          'or change the baseline navigation.',
        ),
        if (_request != null)
          const LinearProgressIndicator(semanticsLabel: 'Checking saved layout')
        else if (outcome != null) ...[
          Semantics(liveRegion: true, child: Text(switch (outcome) {
            WorkspaceQuickLinkWriteOutcome.recorded => 'The exact reviewed shortcut order was recorded and verified.',
            WorkspaceQuickLinkWriteOutcome.observed => 'The exact current saved shortcut order was observed. This check does not prove which attempt recorded it.',
            WorkspaceQuickLinkWriteOutcome.notSent => 'The current exact order could not be verified. No change was sent.',
            WorkspaceQuickLinkWriteOutcome.uncertain => 'The shortcut change could not be confirmed. It may already be recorded. Check the exact saved order only; do not resend.',
          })),
          if (outcome == WorkspaceQuickLinkWriteOutcome.uncertain)
            OutlinedButton(onPressed: () => _confirm(checkOnly: true), child: const Text('Check exact saved shortcut order'))
          else
            OutlinedButton(onPressed: _refresh, child: const Text('Refresh saved dashboard shortcuts')),
        ] else if (configuration != null && draft != null) ...[
          Text('Saved layout revision ${configuration.revision}'),
          if (review != null) ...[
            ..._orderRows('Previously saved order', configuration.links),
            ..._orderRows('Proposed school order', draft),
            FilledButton(onPressed: _confirm, child: const Text('Confirm exact shortcut order')),
            OutlinedButton(onPressed: () => setState(() { _review?.forget(); _review = null; }),
                child: const Text('Edit proposed shortcuts')),
          ] else ...[
            const Text('Choose only the existing four school shortcut codes. No destination data is fetched.'),
            for (final tool in ConfiguredWorkspaceTool.values)
              CheckboxListTile(title: Text(tool.label), value: draft.contains(tool),
                  onChanged: (value) => setState(() {
                    if (value == true && !draft.contains(tool)) {
                      draft.add(tool);
                    } else if (value == false) {
                      draft.remove(tool);
                    }
                  })),
            Semantics(header: true, child: const Text('Proposed school order')),
            for (var i = 0; i < draft.length; i++)
              ListTile(title: Text('${i + 1}. ${draft[i].label}'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(tooltip: 'Move ${draft[i].label} up', icon: const Icon(Icons.arrow_upward),
                      onPressed: i == 0 ? null : () => setState(() => draft.insert(i - 1, draft.removeAt(i)))),
                  IconButton(tooltip: 'Move ${draft[i].label} down', icon: const Icon(Icons.arrow_downward),
                      onPressed: i == draft.length - 1 ? null : () => setState(() => draft.insert(i + 1, draft.removeAt(i)))),
                ])),
            FilledButton(onPressed: _changed(configuration, draft) ? _prepare : null,
                child: const Text('Review proposed shortcut order')),
          ],
          OutlinedButton(onPressed: _refresh, child: const Text('Cancel and refresh saved shortcuts')),
        ] else ...[
          if (_failed)
            Semantics(
              liveRegion: true,
              child: const Text(
                'Could not verify the saved layout. No shortcuts are shown.',
              ),
            ),
          OutlinedButton(
            onPressed: _refresh,
            child: const Text('Refresh saved dashboard shortcuts'),
          ),
          if (configuration != null) ...[
            Text('Saved layout revision ${configuration.revision}'),
            if (configuration.links.isEmpty)
              Text(
                configuration.revision == 0
                    ? 'No shortcut order has been configured for this school.'
                    : 'No shortcuts are configured in this saved layout.',
              )
            else
              for (final (index, tool) in configuration.links.indexed)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text('${index + 1}. ${tool.label}'),
                  ),
                ),
            if (_runtime.directory.canReviewWorkspaceQuickLinks(_school, configuration))
              OutlinedButton(onPressed: () => setState(() => _draft = [...configuration.links]),
                  child: const Text('Edit saved shortcut order')),
          ],
        ],
      ],
    );
  }
}
