part of 'workspace_screen.dart';

class _AdmissionCasesView extends StatelessWidget {
  const _AdmissionCasesView({
    required this.school,
    required this.runtime,
    required this.select,
    super.key,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ValueChanged<AdmissionCaseLink> select;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<AdmissionCasesPage, AdmissionCaseCursor>(
        load: (after, cancel) => runtime.directory.admissionCases(
          school,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Admissions cases could not be loaded',
        content: (data, page, first, next) => _List(
          count: data.cases.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Admissions cases',
                '${school.displayName} · Read only',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh cases',
              );
            }
            if (index < data.cases.length + 2) {
              final item = data.cases[index - 2];
              return Card(
                child: InkWell(
                  onTap: () => select(item.link),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.applicantName,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text('Reference: ${item.reference}'),
                        Text('Stage: ${item.stageLabel}'),
                        Text('Decision: ${item.outcome.label}'),
                      ],
                    ),
                  ),
                ),
              );
            }
            return _WorkspacePageEnd(
              page: page,
              empty: data.cases.isEmpty
                  ? 'No admissions cases were found on this page.'
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          },
        ),
      );
}

typedef _AdmissionDetailPage = (
  AdmissionCase,
  Map<String, String>,
  AdmissionHistoryPage,
);

class _AdmissionDetailView extends StatelessWidget {
  const _AdmissionDetailView({
    required this.school,
    required this.selection,
    required this.runtime,
    super.key,
  });
  final SchoolMembership school;
  final AdmissionCaseLink selection;
  final WorkspaceRuntime runtime;

  Future<_AdmissionDetailPage> _load(
    AdmissionHistoryCursor? after,
    CancelToken cancel,
  ) async {
    final directory = runtime.directory;
    final detail = await directory.readAdmissionCase(
      school,
      selection,
      cancel: cancel,
    );
    final labels = await directory.admissionStageLabels(
      school,
      selection,
      cancel: cancel,
    );
    final history = await directory.admissionHistory(
      school,
      selection,
      after: after,
      cancel: cancel,
    );
    for (final record in history.records) {
      final previous = record.previousStage;
      if (!labels.containsKey(record.nextStage) ||
          (previous != null && !labels.containsKey(previous))) {
        throw const DirectoryFailure(DirectoryFailureKind.invalidResponse);
      }
    }
    return (detail, labels, history);
  }

  @override
  Widget build(
    BuildContext context,
  ) => _WorkspacePager<_AdmissionDetailPage, AdmissionHistoryCursor>(
    load: _load,
    signOut: runtime.session.signOut,
    errorTitle: 'Admission case could not be loaded',
    content: (data, page, first, next) {
      final (detail, stages, history) = data;
      return _List(
        count: history.records.length + 4,
        item: (_, index) {
          if (index == 0) {
            return _Heading(
              detail.applicantName,
              'Reference: ${detail.reference}',
            );
          }
          if (index == 1) {
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Stage: ${detail.stageLabel}'),
                    Text('Decision: ${detail.outcome.label}'),
                    const SizedBox(height: 8),
                    const Text(
                      'An admission decision is not an enrollment confirmation.',
                    ),
                  ],
                ),
              ),
            );
          }
          if (index == 2) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _Heading(
                  'Stage history',
                  'Times shown in this device’s time zone.',
                ),
                _WorkspacePageStart(
                  page: page,
                  first: first,
                  label: 'Refresh case',
                ),
              ],
            );
          }
          if (index < history.records.length + 3) {
            final record = history.records[index - 3];
            final when = record.occurredAt.toLocal();
            final locale = MaterialLocalizations.of(context);
            final date = locale.formatFullDate(when);
            final time = locale.formatTimeOfDay(TimeOfDay.fromDateTime(when));
            final previous = record.previousStage;
            final stage = stages[record.nextStage]!;
            return Card(
              child: ListTile(
                title: Text(
                  previous == null
                      ? 'Started in $stage'
                      : 'From ${stages[previous]} to $stage',
                ),
                subtitle: Text('$date · $time'),
              ),
            );
          }
          return _WorkspacePageEnd(
            page: page,
            empty: history.records.isEmpty
                ? 'No stage changes were found on this page.'
                : null,
            onNext: history.next == null ? null : () => next(history.next!),
          );
        },
      );
    },
  );
}
