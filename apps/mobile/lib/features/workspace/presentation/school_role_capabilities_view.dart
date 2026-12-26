part of 'workspace_screen.dart';

class _SchoolRoleCapabilitiesView extends StatefulWidget {
  const _SchoolRoleCapabilitiesView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_SchoolRoleCapabilitiesView> createState() =>
      _SchoolRoleCapabilitiesViewState();
}

class _SchoolRoleCapabilitiesViewState
    extends State<_SchoolRoleCapabilitiesView> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _account = _session.generation;
  late final _foreground = _session.protectedReadEpoch;
  CancelToken? _pending;
  List<SchoolRoleCapability>? _rows;
  bool _failed = false;
  bool _invitationOpen = false;
  final _invitation = GlobalKey<_ReviewedMemberInvitationViewState>();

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
  void didUpdateWidget(covariant _SchoolRoleCapabilitiesView oldWidget) {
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
    _invitation.currentState?._retire();
    _invitationOpen = false;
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
      final result = await _runtime.directory.readSchoolRoleCapabilities(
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
        'Delegable permission catalogue unavailable',
        'Return to school tools and reopen this view to check current access.',
      );
    }
    if (_invitationOpen) {
      return _ReviewedMemberInvitationView(
        key: _invitation, school: _school, runtime: _runtime,
        onClose: () {
          if (mounted && _current) {
            setState(() => _invitationOpen = false);
          }
        },
      );
    }
    final rows = _rows;
    final groups = <String, List<SchoolRoleCapability>>{};
    if (rows != null) {
      for (final row in rows) {
        (groups[row.groupName] ??= []).add(row);
      }
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _Heading('Delegable school permissions', _school.displayName),
        const Text(
          'Inspect the permissions the server currently lists as available '
          'for this account to delegate in this school. This does not show '
          'any role assignment, change a role, or grant anyone access.',
        ),
        OutlinedButton(
          onPressed: _pending != null ? null : () => setState(() => _invitationOpen = true),
          child: const Text('Review new member invitation'),
        ),
        if (_pending != null)
          const LinearProgressIndicator(
            semanticsLabel: 'Checking delegable permissions',
          )
        else ...[
          if (_failed)
            Semantics(
              liveRegion: true,
              child: const Text(
                'Could not verify delegable school permissions. No permissions are shown.',
              ),
            ),
          OutlinedButton(
            onPressed: _refresh,
            child: Text(
              rows == null && !_failed
                  ? 'Check delegable permissions'
                  : 'Refresh delegable permissions',
            ),
          ),
          if (rows != null)
            if (rows.isEmpty)
              const Text(
                'No delegable choices were returned. This does not mean '
                'the account has no other permissions.',
              )
            else
              for (final group in groups.entries) ...[
                Semantics(
                  header: true,
                  child: Text(
                    group.key,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                for (final row in group.value)
                  Card(
                    child: ListTile(
                      title: Text(row.label),
                      subtitle: Text('Permission key: ${row.key}'),
                    ),
                  ),
              ],
        ],
      ],
    );
  }
}
