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
            final due = MaterialLocalizations.of(
              context,
            ).formatFullDate(assignment.dueOn);
            return Card(
              child: ExpansionTile(
                key: ObjectKey(assignment),
                title: Text(assignment.title),
                subtitle: Text(
                  '${assignment.subjectLabel}\n'
                  '${assignment.classLabel} · Section ${assignment.section}\n'
                  'School due date: $due',
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'Instructions',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(assignment.instructions),
                ],
              ),
            );
          },
        ),
      );
}
