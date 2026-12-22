part of 'workspace_screen.dart';

class _SchoolRoleDefinitionsView extends StatefulWidget {
  const _SchoolRoleDefinitionsView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_SchoolRoleDefinitionsView> createState() =>
      _SchoolRoleDefinitionsViewState();
}

class _SchoolRoleDefinitionsViewState
    extends State<_SchoolRoleDefinitionsView> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _account = _session.generation;
  late final _foreground = _session.protectedReadEpoch;
  CancelToken? _pending;
  List<SchoolRoleDefinition>? _rows;
  bool _failed = false;

  bool get _current =>
      mounted &&
      identical(_school, widget.school) &&
      identical(_runtime, widget.runtime) &&
      _school.canReadSchoolRoleCapabilities &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _account &&
      _session.protectedReadEpoch == _foreground;

  @override
  void initState() {
    super.initState();
    _session.addListener(_privacyChanged);
  }

  @override
  void didUpdateWidget(covariant _SchoolRoleDefinitionsView oldWidget) {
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
    _rows = null;
    _failed = false;
  }

  Future<void> _refresh() async {
    if (!_current || _pending != null) return;
    final request = CancelToken();
    setState(() {
      _forget();
      _pending = request;
    });
    try {
      final result = await _runtime.directory.readSchoolRoleDefinitions(
        _school,
        cancel: request,
      );
      if (!_current || !identical(_pending, request) || request.isCancelled) {
        return;
      }
      setState(() {
        _pending = null;
        _rows = result;
      });
    } catch (_) {
      if (!_current || !identical(_pending, request)) return;
      setState(() {
        _pending = null;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) {
      return const _Notice(
        'School role definitions unavailable',
        'Return to school tools and reopen this view to check current access.',
      );
    }
    final rows = _rows;
    return _List(
      count: 2 + (rows?.length ?? 0),
      item: (_, index) {
        if (index == 0) return _Heading('School role definitions', _school.displayName);
        if (index == 1) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              const Text(
                'View stored role definitions in this school. These are configured '
                'permissions, including ones you may not be able to delegate. '
                'They do not identify members, prove an account’s current access, '
                'or change any role or assignment.',
              ),
              if (_pending != null)
                const LinearProgressIndicator(semanticsLabel: 'Checking school role definitions')
              else ...[
                if (_failed)
                  Semantics(liveRegion: true, child: const Text(
                    'Could not verify school role definitions. No roles are shown.',
                  )),
                OutlinedButton(
                  onPressed: _refresh,
                  child: Text(rows == null && !_failed
                      ? 'Check school role definitions' : 'Refresh school role definitions'),
                ),
                if (rows != null && rows.isEmpty)
                  const Text('No role definitions were returned. This does not establish account access.'),
                if (rows != null && rows.length == 200)
                  const Text('Showing the bounded first 200 role definitions. More may exist.'),
              ],
            ],
          );
        }
        final row = rows![index - 2];
        return Card(
          child: ExpansionTile(
            title: Text(row.label),
            subtitle: Text('Stored revision ${row.revision} · ${row.permissions.length} configured permissions'),
            children: [
              if (row.permissions.isEmpty)
                const ListTile(title: Text('No configured permissions')),
              for (final key in row.permissions)
                ListTile(title: Text('Permission key: $key')),
            ],
          ),
        );
      },
    );
  }
}
