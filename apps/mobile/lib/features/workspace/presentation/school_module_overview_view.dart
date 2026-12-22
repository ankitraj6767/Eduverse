part of 'workspace_screen.dart';

class _SchoolModuleOverviewView extends StatefulWidget {
  const _SchoolModuleOverviewView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_SchoolModuleOverviewView> createState() =>
      _SchoolModuleOverviewViewState();
}

class _SchoolModuleOverviewViewState extends State<_SchoolModuleOverviewView> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _account = _session.generation;
  late final _foreground = _session.protectedReadEpoch;
  CancelToken? _pending;
  List<SchoolModuleSetting>? _settings;
  bool _failed = false;

  bool get _current =>
      mounted &&
      identical(_school, widget.school) &&
      identical(_runtime, widget.runtime) &&
      _school.canReadSchoolModuleOverview &&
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
  void didUpdateWidget(covariant _SchoolModuleOverviewView oldWidget) {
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
    _pending?.cancel();
    _pending = null;
    _settings = null;
    _failed = false;
  }

  Future<void> _refresh() async {
    if (!_current || _pending != null) return;
    final request = CancelToken();
    setState(() {
      _forget();
      _pending = request;
    });
    bool live() =>
        _current && identical(_pending, request) && !request.isCancelled;
    try {
      final settings = await _runtime.directory.readSchoolModuleOverview(
        _school,
        cancel: request,
      );
      if (!live()) return;
      setState(() {
        _pending = null;
        _settings = settings;
      });
    } catch (_) {
      // The bounded reader can cancel an oversized or incomplete response.
      // That still needs an error if this is the request shown on this screen.
      if (!_current || !identical(_pending, request)) return;
      setState(() {
        _pending = null;
        _failed = true;
      });
    }
  }

  String _label(String key) => key
      .split(RegExp(r'[-_]+'))
      .where((part) => part.isNotEmpty)
      .map((part) => part[0].toUpperCase() + part.substring(1))
      .join(' ');

  @override
  Widget build(BuildContext context) {
    if (!_current) {
      return const _Notice(
        'School module settings unavailable',
        'Return to school tools and reopen this view to check current access.',
      );
    }
    final settings = _settings;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _Heading('School module settings', _school.displayName),
        const Text(
          'Read saved settings for this school. A module being enabled does '
          'not grant anyone access. This view cannot change settings.',
        ),
        if (_pending != null)
          const LinearProgressIndicator(semanticsLabel: 'Checking settings')
        else ...[
          if (_failed)
            Semantics(
              liveRegion: true,
              child: const Text(
                'Could not verify school module settings. No settings are shown.',
              ),
            ),
          OutlinedButton(
            onPressed: _refresh,
            child: const Text('Refresh school module settings'),
          ),
          if (settings != null)
            if (settings.isEmpty)
              const Text(
                'No module settings were returned. This does not mean modules '
                'are disabled.',
              )
            else
              for (final setting in settings)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _label(setting.key),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text('Module key: ${setting.key}'),
                        Text(
                          '${setting.enabled ? 'Enabled' : 'Disabled'} · '
                          '${setting.revision == 0 ? 'Catalog default' : 'School setting'}',
                        ),
                        if (setting.revision > 0)
                          Text('Setting revision ${setting.revision}'),
                      ],
                    ),
                  ),
                ),
        ],
      ],
    );
  }
}
