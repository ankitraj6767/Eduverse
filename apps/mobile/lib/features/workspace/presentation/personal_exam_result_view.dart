part of 'workspace_screen.dart';

typedef _ExamResultPage = ({
  ExamReleasePresentation<ReleasedExamResult>? release,
});

class _PersonalExamResultView extends StatelessWidget {
  const _PersonalExamResultView({
    required this.school,
    required this.runtime,
    required this.selection,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ExamResultSelection selection;

  @override
  Widget build(BuildContext context) => _WorkspacePager<_ExamResultPage, Never>(
    load: (_, cancel) async => (
      release: bindExactExamRelease(
        await runtime.directory.myExamResult(school, selection, cancel: cancel),
        () => selection.title,
      ),
    ),
    signOut: runtime.session.signOut,
    errorTitle: 'Exam result could not be verified',
    content: (data, page, first, _) => _List(
      count: 3,
      item: (_, index) {
        if (index == 0) {
          final released = data.release;
          return _Heading(
            released?.title ?? 'Examination result',
            released == null
                ? school.displayName
                : '${school.displayName} · Your released result',
          );
        }
        if (index == 1) {
          return _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh result',
          );
        }
        return _ReleasedExamDetails(data.release?.result);
      },
    ),
  );
}

class _ReleasedExamDetails extends StatelessWidget {
  const _ReleasedExamDetails(this.result);
  final ReleasedExamResult? result;

  @override
  Widget build(BuildContext context) {
    final result = this.result;
    if (result == null) {
      return Semantics(
        liveRegion: true,
        child: const Text(
          'No released result is available for this examination.',
        ),
      );
    }
    final points = result.points;
    final percentage = result.percentageOfExamPoints;
    final grade = result.gradeLabel;
    return Semantics(
      liveRegion: true,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            spacing: 8,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Status: ${result.status.label}'),
              if (points != null)
                Text('Points: $points out of ${result.maximumPoints}')
              else
                Text('Maximum points: ${result.maximumPoints}'),
              if (percentage != null)
                Text('Percentage of exam points: $percentage'),
              if (grade != null) Text('Grade: $grade'),
              Text('Released version: ${result.version}'),
            ],
          ),
        ),
      ),
    );
  }
}
