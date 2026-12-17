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
  CancelToken? _request;
  String? _instructions;
  bool _unavailable = false;

  Future<void> _toggle(bool expanded) async {
    _request?.cancel();
    final cancel = expanded ? CancelToken() : null;
    setState(() {
      _request = cancel;
      _instructions = null;
      _unavailable = false;
    });
    if (cancel == null) return;

    final school = widget.school;
    final runtime = widget.runtime;
    final family = widget.family;
    final assignment = widget.assignment;
    final session = runtime.session;
    final generation = session.generation;
    final epoch = session.protectedReadEpoch;
    bool current() =>
        mounted &&
        identical(_request, cancel) &&
        !cancel.isCancelled &&
        identical(widget.school, school) &&
        identical(widget.runtime, runtime) &&
        identical(widget.family, family) &&
        identical(widget.assignment, assignment) &&
        session.phase == SessionPhase.signedIn &&
        !session.protectedReadsSuspended &&
        session.generation == generation &&
        session.protectedReadEpoch == epoch;
    if (!current()) return;
    String? text;
    try {
      text = await runtime.directory.readFamilyHomeworkInstructions(
        school,
        family,
        assignment,
        cancel: cancel,
      );
    } on DirectoryFailure {
      // A withheld row and a read failure both show no private instructions.
    }
    if (!current()) return;
    setState(() {
      _request = null;
      _instructions = text;
      _unavailable = text == null;
    });
  }

  @override
  void dispose() {
    _request?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final assignment = widget.assignment;
    final due = MaterialLocalizations.of(context).formatFullDate(
      assignment.dueOn,
    );
    final instructions = _instructions;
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
          if (_request != null)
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
