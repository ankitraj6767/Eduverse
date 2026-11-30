part of 'workspace_screen.dart';

class _ReportAvailabilityView extends StatelessWidget {
  const _ReportAvailabilityView({
    required this.school,
    required this.child,
    required this.access,
    required this.runtime,
    required this.back,
    required this.forgetChildPage,
    super.key,
  });
  final SchoolMembership school;
  final ReportCardChild? child;
  final ReportAvailabilityAccess access;
  final WorkspaceRuntime runtime;
  final VoidCallback back;
  final VoidCallback forgetChildPage;

  @override
  Widget build(
    BuildContext context,
  ) => _WorkspacePager<ReportAvailability, Never>(
    load: (_, cancel) => _reportRead(
      runtime.directory.checkReportAvailability(
        school,
        access,
        child: child,
        cancel: cancel,
      ),
      forgetChildPage,
    ),
    signOut: runtime.session.signOut,
    errorTitle: 'Report availability could not be checked',
    content: (data, _, _, _) => _List(
      count: 3,
      item: (_, index) => switch (index) {
        0 => _Heading(
          'Report availability',
          'This check does not send a notification or mark a report as read.',
        ),
        1 => Semantics(
          liveRegion: true,
          child: Text(switch (data) {
            ReportAvailability.recent =>
              'Report availability was found for this selection. Return to report cards to check access to the report.',
            ReportAvailability.none =>
              'No availability was found for this selection. This does not mean there are no released report cards.',
          }),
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
