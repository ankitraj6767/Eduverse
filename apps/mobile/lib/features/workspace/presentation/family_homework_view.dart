part of 'workspace_screen.dart';

class _FamilyHomeworkView extends StatelessWidget {
  const _FamilyHomeworkView({
    required this.school,
    required this.runtime,
    required this.family,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final FamilyAccess family;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<FamilyHomeworkPage, FamilyHomeworkCursor>(
        load: (after, cancel) => runtime.directory.myHomework(
          school,
          family,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Family homework could not be loaded',
        content: (data, page, first, next) => _List(
          count: data.assignments.length + 3,
          item: (context, index) {
            if (index == 0) {
              return _Heading(
                'Family homework',
                '${school.displayName} · Published assignments',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh homework',
              );
            }
            if (index == data.assignments.length + 2) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.assignments.isEmpty
                    ? (page == 1
                          ? 'No published homework is shared with this account.'
                          : 'No more published homework was found.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final assignment = data.assignments[index - 2];
            return _FamilyHomeworkCard(
              key: ObjectKey(assignment),
              school: school,
              runtime: runtime,
              family: family,
              assignment: assignment,
            );
          },
        ),
      );
}

class _FamilyHomeworkCard extends StatefulWidget {
  const _FamilyHomeworkCard({
    required super.key,
    required this.school,
    required this.runtime,
    required this.family,
    required this.assignment,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final FamilyAccess family;
  final FamilyHomework assignment;

  @override
  State<_FamilyHomeworkCard> createState() => _FamilyHomeworkCardState();
}

class _FamilyHomeworkCardState extends State<_FamilyHomeworkCard> {
  FamilyHomeworkInstructionRead? _owner;
  Timer? _expiryTimer;
  bool _checking = false, _unavailable = false;

  void _forget() {
    _expiryTimer?.cancel();
    _expiryTimer = null;
    _owner?.forget();
    _owner = null;
    _checking = false;
  }

  bool _watchExpiry() {
    final owner = _owner;
    if (owner == null || owner.snapshot.current) return false;
    _forget();
    _unavailable = true;
    return true;
  }

  Future<void> _toggle(bool expanded) async {
    _forget();
    setState(() { _unavailable = false; });
    if (!expanded) return;

    final school = widget.school;
    final runtime = widget.runtime;
    final family = widget.family;
    final assignment = widget.assignment;
    final FamilyHomeworkInstructionRead owner;
    try {
      owner = runtime.directory.prepareFamilyHomeworkInstructions(school, family, assignment);
    } on DirectoryFailure {
      setState(() { _unavailable = true; });
      return;
    }
    setState(() { _owner = owner; _checking = true; });
    _expiryTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted && _watchExpiry()) setState(() {});
    });
    bool currentView() => mounted && identical(_owner, owner) &&
        identical(widget.school, school) && identical(widget.runtime, runtime) &&
        identical(widget.family, family) && identical(widget.assignment, assignment);
    try {
      await runtime.directory.readFamilyHomeworkInstructions(
        school, family, assignment, owner: owner);
    } on DirectoryFailure {
      // A withheld row or read failure displays no private instructions.
    }
    if (!currentView()) { owner.forget(); return; }
    setState(() {
      _checking = false;
      final snapshot = owner.snapshot;
      if (!snapshot.current || snapshot.instructions == null) {
        _forget();
        _unavailable = true;
      }
    });
  }

  @override
  void didUpdateWidget(covariant _FamilyHomeworkCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.school, widget.school) ||
        !identical(oldWidget.runtime, widget.runtime) ||
        !identical(oldWidget.family, widget.family) ||
        !identical(oldWidget.assignment, widget.assignment)) {
      _forget();
      _unavailable = true;
    }
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final assignment = widget.assignment;
    final due = MaterialLocalizations.of(context).formatFullDate(
      assignment.dueOn,
    );
    final snapshot = _owner?.snapshot;
    if (snapshot != null && !snapshot.current) {
      _forget();
      _unavailable = true;
    }
    final instructions = snapshot != null && snapshot.current ? snapshot.instructions : null;
    return Card(
      child: ExpansionTile(
        title: Text(assignment.title),
        subtitle: Text(
          '${assignment.subjectLabel}\n'
          '${assignment.classLabel} · Section ${assignment.section}\n'
          'School due date: $due',
        ),
        onExpansionChanged: _toggle,
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_checking)
            const LinearProgressIndicator(
              semanticsLabel: 'Checking assignment instructions',
            )
          else if (_unavailable)
            Semantics(
              liveRegion: true,
              child: const Text(
                'Instructions could not be verified for this assignment.',
              ),
            )
          else if (instructions != null) ...[
            Semantics(
              header: true,
              child: Text(
                'Instructions',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            const SizedBox(height: 8),
            Text(instructions),
          ],
        ],
      ),
    );
  }
}
