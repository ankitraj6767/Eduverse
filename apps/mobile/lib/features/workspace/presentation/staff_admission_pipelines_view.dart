part of 'workspace_screen.dart';

class _StaffAdmissionPipelinesView extends StatefulWidget {
  const _StaffAdmissionPipelinesView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffAdmissionPipelinesView> createState() =>
      _StaffAdmissionPipelinesViewState();
}

class _StaffAdmissionPipelinesViewState
    extends State<_StaffAdmissionPipelinesView> {
  StaffAdmissionPipelineLink? _selection;

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final selection = _selection;
    if (selection == null) {
      return _WorkspacePager<List<StaffAdmissionPipelineSummary>, Never>(
        load: (_, cancel) =>
            runtime.directory.staffAdmissionPipelines(school, cancel: cancel),
        signOut: runtime.session.signOut,
        errorTitle: 'Admissions pipelines could not be loaded',
        content: (items, page, first, _) => _List(
          count: items.isEmpty ? 3 : items.length + 2,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Admissions pipelines',
                '${school.displayName} · Read only\nConfigured workflows, not applicant records.',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh pipelines',
              );
            }
            if (items.isEmpty) {
              return const Text('No admissions pipelines were found.');
            }
            final row = items[index - 2];
            return Card(
              child: ListTile(
                title: Text(row.label),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() => _selection = row.link),
              ),
            );
          },
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
          child: TextButton(
            onPressed: () => setState(() => _selection = null),
            child: const Text('Back to admissions pipelines'),
          ),
        ),
        Expanded(
          child: _WorkspacePager<StaffAdmissionPipeline, Never>(
            load: (_, cancel) => runtime.directory.staffAdmissionPipeline(
              school,
              selection,
              cancel: cancel,
            ),
            signOut: runtime.session.signOut,
            errorTitle: 'Admissions pipeline could not be loaded',
            content: (pipeline, page, first, _) => _List(
              count: pipeline.stages.length + 3,
              item: (context, index) {
                if (index == 0) {
                  return _Heading(
                    pipeline.label,
                    '${school.displayName} · Workflow definition · Read only',
                  );
                }
                if (index == 1) {
                  return _WorkspacePageStart(
                    page: page,
                    first: first,
                    label: 'Refresh pipeline',
                  );
                }
                if (index == 2) {
                  return const _Heading(
                    'Stages',
                    'Configured order and next stages. This does not show '
                        'applicant activity or let you move a case.',
                  );
                }
                final stage = pipeline.stages[index - 3];
                final destinations = pipeline.configuredNextStages(stage);
                final theme = Theme.of(context);
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 6,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            pipeline.stageLabel(stage),
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        Text(
                          [
                            if (stage.entry) 'Starting stage',
                            'Outcome: ${stage.outcome.label}',
                          ].join(' · '),
                        ),
                        if (destinations.isEmpty)
                          const Text('No next stage in this workflow.')
                        else ...[
                          Text(
                            'Configured next stages',
                            style: theme.textTheme.labelLarge,
                          ),
                          for (final destination in destinations)
                            Text('To ${pipeline.stageLabel(destination)}'),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
