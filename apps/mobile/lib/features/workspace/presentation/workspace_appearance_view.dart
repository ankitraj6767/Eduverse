part of 'workspace_screen.dart';

class _WorkspaceSchoolAppearance extends StatefulWidget {
  const _WorkspaceSchoolAppearance({
    required this.school,
    required this.runtime,
    required this.readAppearance,
    required this.child,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final WorkspaceAppearanceReader readAppearance;
  final Widget child;

  @override
  State<_WorkspaceSchoolAppearance> createState() =>
      _WorkspaceSchoolAppearanceState();
}

class _WorkspaceSchoolAppearanceState
    extends State<_WorkspaceSchoolAppearance> {
  CancelToken? _request;
  int? _accent;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(_WorkspaceSchoolAppearance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.school.id != widget.school.id ||
        !identical(oldWidget.runtime, widget.runtime) ||
        !identical(oldWidget.readAppearance, widget.readAppearance)) {
      _read();
    }
  }

  Future<void> _read() async {
    _request?.cancel();
    final request = _request = CancelToken();
    _accent = null;
    final school = widget.school;
    final runtime = widget.runtime;
    final session = runtime.session;
    final account = session.generation;
    final foreground = session.protectedReadEpoch;

    final result = await widget.readAppearance(school, cancel: request);
    if (!mounted ||
        !identical(_request, request) ||
        request.isCancelled ||
        widget.school.id != school.id ||
        !identical(widget.runtime, runtime) ||
        session.phase != SessionPhase.signedIn ||
        session.protectedReadsSuspended ||
        session.generation != account ||
        session.protectedReadEpoch != foreground ||
        result == null) {
      return;
    }
    setState(() => _accent = result);
  }

  @override
  void dispose() {
    _request?.cancel();
    _accent = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final seed = _accent;
    // Keep the same Theme/child shape so a decorative response never remounts
    // active tools, resets focus or becomes a dependency of protected reads.
    return Theme(
      data: seed == null
          ? base
          : EduTheme.build(base.brightness, brand: Color(seed)),
      child: widget.child,
    );
  }
}
