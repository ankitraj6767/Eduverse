part of 'workspace_screen.dart';

class _PinnedStaffExamSchedule extends StatefulWidget {
  const _PinnedStaffExamSchedule({
    required this.school,
    required this.runtime,
    required this.open,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback open;

  @override
  State<_PinnedStaffExamSchedule> createState() =>
      _PinnedStaffExamScheduleState();
}

class _PinnedStaffExamScheduleState extends State<_PinnedStaffExamSchedule> {
  CancelToken? _request;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check({bool open = false}) async {
    if (open && !_visible) return;
    _request?.cancel();
    final request = _request = CancelToken();
    final runtime = widget.runtime;
    final school = widget.school;
    final session = runtime.session;
    final account = session.generation;
    final foreground = session.protectedReadEpoch;
    if (open) setState(() => _visible = false);
    final allowed = await runtime.directory.pinnedStaffExamSchedule(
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
    if (open && allowed) {
      // The existing schedule still independently rechecks membership and
      // the destination API. A remembered shortcut cannot open the view.
      widget.open();
    } else if (allowed) {
      setState(() => _visible = true);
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
    if (!_visible ||
        session.phase != SessionPhase.signedIn ||
        session.protectedReadsSuspended) {
      return const SizedBox.shrink();
    }
    return Card(
      child: ListTile(
        leading: const Icon(Icons.push_pin_outlined),
        title: const Text('Pinned: School examination schedule'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _check(open: true),
      ),
    );
  }
}
