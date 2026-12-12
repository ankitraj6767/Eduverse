part of 'workspace_screen.dart';

class _ReportAvailabilityView extends StatelessWidget {
  const _ReportAvailabilityView({
    required this.school,
    required this.child,
    required this.access,
    required this.runtime,
    required this.back,
    required this.openReport,
    required this.forgetChildPage,
    super.key,
  });
  final SchoolMembership school;
  final ReportCardChild? child;
  final ReportAvailabilityAccess access;
  final WorkspaceRuntime runtime;
  final VoidCallback back;
  final ValueChanged<ReportCardSelection> openReport;
  final VoidCallback forgetChildPage;

  @override
  Widget build(
    BuildContext context,
  ) => _WorkspacePager<ReportAvailabilityHandoff, Never>(
    load: (_, cancel) => _reportRead(
      child == null
          ? runtime.directory
                .checkReportAvailability(school, access, cancel: cancel)
                .then<ReportAvailabilityHandoff>(
                  (status) => (status: status, exactSelection: null),
                )
          : runtime.directory.checkLinkedReportAvailabilityHandoff(
              school,
              access,
              child: child!,
              cancel: cancel,
            ),
      forgetChildPage,
    ),
    signOut: runtime.session.signOut,
    errorTitle: 'Report availability could not be checked',
    content: (data, _, _, _) => _List(
      count: data.exactSelection == null ? 3 : 4,
      item: (_, index) => switch (index) {
        0 => _Heading(
          'Report availability',
          'This check does not send a notification or mark a report as read.',
        ),
        1 => Semantics(
          liveRegion: true,
          child: Text(switch (data.status) {
            ReportAvailability.recent when data.exactSelection != null => 'Report availability was found for this selection. Open the matched release to check access.',
            ReportAvailability.recent => 'Report availability was found for this selection. Return to report cards to check access to the report.',
            ReportAvailability.none => 'No availability was found for this selection. This does not mean there are no released report cards.',
          }),
        ),
        2 when data.exactSelection != null => Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            onPressed: () => openReport(data.exactSelection!),
            child: const Text('Open this released report'),
          ),
        ),
        _ => Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            onPressed: back,
            child: const Text('Return to report cards'),
          ),
        ),
      },
    ),
  );
}
