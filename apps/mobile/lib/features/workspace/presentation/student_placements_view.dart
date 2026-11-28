part of 'workspace_screen.dart';

class _StudentPlacementsView extends StatelessWidget {
  const _StudentPlacementsView({
    required this.school,
    required this.student,
    required this.runtime,
    this.openGraduation,
    this.openProvenance,
    this.openTransitionContext,
    super.key,
  });

  final SchoolMembership school;
  final StudentPlacementLink student;
  final WorkspaceRuntime runtime;
  final VoidCallback? openGraduation;
  final ValueChanged<StudentPlacement>? openProvenance;
  final ValueChanged<StudentPlacement>? openTransitionContext;

  @override
  Widget build(
    BuildContext context,
  ) => _WorkspacePager<List<StudentPlacement>, Never>(
    load: (_, cancel) =>
        runtime.directory.studentPlacements(school, student, cancel: cancel),
    signOut: runtime.session.signOut,
    errorTitle: 'Placement history could not be loaded',
    content: (data, page, first, _) => _List(
      count: data.isEmpty ? 3 : data.length + 2,
      item: (context, index) {
        if (index == 0) {
          return _Heading(
            'Placement history',
            '${student.displayName} · Student number: ${student.studentNumber}',
          );
        }
        if (index == 1) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh placement history',
              ),
              if (openGraduation case final open?)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton(
                    onPressed: open,
                    child: const Text('View graduation record'),
                  ),
                ),
              const Text(
                'School academic years, newest first. Up to 100 recorded placements. The year dates are not enrollment periods.',
              ),
            ],
          );
        }
        if (data.isEmpty) {
          return Semantics(
            liveRegion: true,
            child: const Text('No placements are recorded for this student.'),
          );
        }
        final placement = data[index - 2];
        final locale = MaterialLocalizations.of(context);
        final start = locale.formatFullDate(placement.startsOn);
        final end = locale.formatFullDate(placement.endsOn);
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              spacing: 8,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    placement.yearLabel,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text('${placement.classLabel} · Section ${placement.section}'),
                Text('Academic year dates: $start to $end'),
                if (openProvenance case final open?)
                  OutlinedButton(
                    onPressed: () => open(placement),
                    child: const Text('View recorded placement details'),
                  ),
                if (openTransitionContext case final open?)
                  OutlinedButton(
                    onPressed: () => open(placement),
                    child: const Text('View placement transition context'),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
