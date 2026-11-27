part of 'workspace_screen.dart';

class _PlacementTransitionContextView extends StatelessWidget {
  const _PlacementTransitionContextView({
    required this.school,
    required this.student,
    required this.placement,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final StudentPlacementLink student;
  final StudentPlacement placement;
  final WorkspaceRuntime runtime;

  @override
  Widget build(
    BuildContext context,
  ) => _WorkspacePager<PlacementTransitionContext, Never>(
    load: (_, cancel) => runtime.directory.readPlacementTransitionContext(
      school,
      student,
      placement,
      cancel: cancel,
    ),
    signOut: runtime.session.signOut,
    errorTitle: 'Placement transition context could not be verified',
    content: (record, _, refresh, _) {
      final date = MaterialLocalizations.of(
        context,
      ).formatFullDate(record.schoolToday);
      String result(bool value) => value ? 'Yes' : 'No';
      return _List(
        count: 8,
        item: (_, index) => switch (index) {
          0 => _Heading(
            'Placement transition context',
            '${placement.yearLabel} · ${placement.classLabel} · Section ${placement.section}',
          ),
          1 => Text(
            'School date at lookup: $date · School zone: ${record.timezone}',
          ),
          2 => const Text(
            'These are recorded facts and configured dates only. They do not establish current enrollment, eligibility, a withdrawal decision, or an effective date.',
          ),
          3 => _PlanTextCard(
            'Selected academic year includes this school date',
            result(record.sourceYearContainsSchoolToday),
          ),
          4 => _PlanTextCard(
            'Outgoing promotion recorded for this placement',
            result(record.hasExactOutgoingPromotion),
          ),
          5 => _PlanTextCard(
            'Another recorded placement year includes this school date',
            result(record.otherPlacementYearIncludesSchoolToday),
          ),
          6 => _PlanTextCard(
            'Another recorded placement year starts later',
            result(record.hasLaterDatedPlacementYear),
          ),
          _ => Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: refresh,
              child: const Text('Refresh placement transition context'),
            ),
          ),
        },
      );
    },
  );
}
