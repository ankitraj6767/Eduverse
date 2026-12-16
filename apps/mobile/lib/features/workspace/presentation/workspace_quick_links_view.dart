part of 'workspace_screen.dart';

class _PinnedStaffWorkspaceTools extends StatefulWidget {
  const _PinnedStaffWorkspaceTools({
    required this.school,
    required this.runtime,
    required this.open,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ValueChanged<StaffWorkspacePin> open;

  @override
  State<_PinnedStaffWorkspaceTools> createState() =>
      _PinnedStaffWorkspaceToolsState();
}

class _PinnedStaffWorkspaceToolsState extends State<_PinnedStaffWorkspaceTools> {
  CancelToken? _request;
  List<StaffWorkspacePin> _visible = const [];

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check({StaffWorkspacePin? selected}) async {
    if (selected != null && !_visible.contains(selected)) return;
    _request?.cancel();
    final request = _request = CancelToken();
    final runtime = widget.runtime;
    final school = widget.school;
    final session = runtime.session;
    final account = session.generation;
    final foreground = session.protectedReadEpoch;
    if (selected != null) setState(() => _visible = const []);
    final allowed = await runtime.directory.staffWorkspacePins(
      school,
      cancel: request,
    );
    if (!mounted ||
        !identical(_request, request) ||
        request.isCancelled ||
        !identical(widget.runtime, runtime) ||
        !identical(widget.school, school) ||
        session.phase != SessionPhase.signedIn ||
        session.protectedReadsSuspended ||
        session.generation != account ||
        session.protectedReadEpoch != foreground) {
      return;
    }
    if (selected != null && allowed.contains(selected)) {
      widget.open(selected);
    } else {
      setState(() => _visible = allowed);
    }
  }

  @override
  void dispose() {
    _request?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.runtime.session;
    if (_visible.isEmpty ||
        session.phase != SessionPhase.signedIn ||
        session.protectedReadsSuspended) {
      return const SizedBox.shrink();
    }
    return Column(
      children: [
        for (final pin in _visible)
          Card(
            child: ListTile(
              leading: const Icon(Icons.push_pin_outlined),
              title: Text(switch (pin) {
                StaffWorkspacePin.academicSetup =>
                  'Pinned: Academic years and classes',
                StaffWorkspacePin.examSchedule =>
                  'Pinned: School examination schedule',
              }),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _check(selected: pin),
            ),
          ),
      ],
    );
  }
}
