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

  @override
  Widget build(BuildContext context) {
    if (!_current) {
      return const _Notice(
        'Saved dashboard shortcuts unavailable',
        'Return to school tools and reopen this view to check current access.',
      );
    }
    final configuration = _configuration;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _Heading('Saved dashboard shortcuts', _school.displayName),
        const Text(
          'This shows the school’s saved shortcut order, not the tools you '
          'can currently open. Available shortcuts depend on permissions, '
          'modules, and the client. This view does not change the layout '
          'or grant access.',
        ),
        if (_request != null)
          const LinearProgressIndicator(semanticsLabel: 'Checking saved layout')
        else ...[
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
          ],
        ],
      ],
    );
  }
}
