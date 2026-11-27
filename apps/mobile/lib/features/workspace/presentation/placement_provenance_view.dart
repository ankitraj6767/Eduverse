part of 'workspace_screen.dart';

class _PlacementProvenanceView extends StatelessWidget {
  const _PlacementProvenanceView({
    super.key,
    required this.school,
    required this.student,
    required this.placement,
    required this.runtime,
  });
  final SchoolMembership school;
  final StudentPlacementLink student;
  final StudentPlacement placement;
  final WorkspaceRuntime runtime;

  @override
  Widget build(
    BuildContext context,
  ) => _WorkspacePager<PlacementProvenance, Never>(
    load: (_, cancel) => runtime.directory.readPlacementProvenance(
      school,
      student,
      placement,
      cancel: cancel,
    ),
    signOut: runtime.session.signOut,
    errorTitle: 'The exact placement record could not be verified',
    content: (record, _, refresh, _) {
      final schoolDay = MaterialLocalizations.of(
        context,
      ).formatFullDate(record.schoolToday);
      final promotion = record.outgoingPromotionTimestamp;
      return _List(
        count: 7,
        item: (_, i) => switch (i) {
          0 => _Heading(
            'Recorded placement details',
            '${placement.yearLabel} · ${placement.classLabel} · Section ${placement.section}',
          ),
          1 => Text(
            'Academic year dates: '
            '${_labelDateRange(context, record.academicYearStart, record.academicYearEnd)}',
          ),
          2 => Text(
            'School date at lookup: $schoolDay · School zone: ${record.timezone}',
          ),
          3 => _PlanTextCard(
            'Placement recorded at (timestamp with offset)',
            record.placementTimestamp,
          ),
          4 => _PlanTextCard(
            'Outgoing promotion record',
            promotion ??
                'No outgoing promotion record was found for this placement.',
          ),
          5 => const Text(
            'These are recorded facts only. They do not establish current enrollment or an effective enrollment date.',
          ),
          _ => Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: refresh,
              child: const Text('Refresh exact placement record'),
            ),
          ),
        },
      );
    },
  );
}
