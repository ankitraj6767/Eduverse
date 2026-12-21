part of 'workspace_screen.dart';

class _StaffClassActivityView extends StatefulWidget {
  const _StaffClassActivityView({
    super.key,
    required this.school,
    required this.assigned,
    required this.runtime,
  });

  final SchoolMembership school;
  final AssignedClass assigned;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffClassActivityView> createState() =>
      _StaffClassActivityViewState();
}

class _StaffClassActivityViewState extends State<_StaffClassActivityView> {
  final _input = TextEditingController();
  String? _day;
  bool _invalid = false;
  late int _epoch;

  @override
  void initState() {
    super.initState();
    final session = widget.runtime.session;
    _epoch = session.protectedReadEpoch;
    session.addListener(_clearOnSessionChange);
  }

  void _clearOnSessionChange() {
    final session = widget.runtime.session;
    if (_epoch == session.protectedReadEpoch &&
        !session.protectedReadsSuspended &&
        session.phase == SessionPhase.signedIn) {
      return;
    }
    setState(() {
      _epoch = session.protectedReadEpoch;
      _day = null;
      _invalid = false;
      _input.clear();
    });
  }

  @override
  void dispose() {
    widget.runtime.session.removeListener(_clearOnSessionChange);
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final assigned = widget.assigned;
    final session = widget.runtime.session;
    final day = _day;
    if (session.protectedReadsSuspended ||
        session.phase != SessionPhase.signedIn ||
        !school.canReadClassActivity) {
      return const _Notice(
        'Group activities unavailable',
        'Group activities are not available now.',
      );
    }
    if (day != null) {
      return _WorkspacePager<StaffClassActivityDay, Never>(
        key: ValueKey((
          school.id,
          assigned.yearId,
          assigned.classId,
          day,
          _epoch,
        )),
        load: (_, cancel) => widget.runtime.directory.readAssignedClassActivity(
          school,
          assigned,
          day,
          cancel: cancel,
        ),
        signOut: session.signOut,
        errorTitle: 'Group activities unavailable',
        content: (result, _, refresh, _) => _List(
          count: 4 + (result.labels.isEmpty ? 1 : result.labels.length),
          item: (_, index) => switch (index) {
            0 => _Heading('Group activities', assigned.label),
            1 => Text('School date: ${result.day} · ${result.timezone}'),
            2 => OutlinedButton(
              onPressed: () => setState(() => _day = null),
              child: const Text('Choose another date'),
            ),
            3 => OutlinedButton(
              onPressed: refresh,
              child: const Text('Refresh group activities'),
            ),
            _ => Text(
              result.labels.isEmpty
                  ? 'No group activity categories recorded for this date.'
                  : result.labels[index - 4],
            ),
          },
        ),
      );
    }
    return _List(
      count: 4,
      item: (_, index) => switch (index) {
        0 => _Heading('Group activities', assigned.label),
        1 => const Text(
          'Read-only group categories. No child details or attendance.',
        ),
        2 => TextField(
          controller: _input,
          decoration: InputDecoration(
            labelText: 'School activity date (YYYY-MM-DD)',
            errorText: _invalid ? 'Enter a date in this academic year' : null,
          ),
        ),
        _ => FilledButton(
          onPressed: () => setState(() {
            _day = StaffClassActivityDay.reviewDate(
              assigned,
              _input.text.trim(),
            );
            _invalid = _day == null;
          }),
          child: const Text('View group activities'),
        ),
      },
    );
  }
}
