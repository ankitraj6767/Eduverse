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
  bool _showFormPublication = false;

  Widget _forms(SchoolMembership school, WorkspaceRuntime runtime) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
          child: TextButton(
            onPressed: () => setState(() => _showFormPublication = false),
            child: const Text('Back to admissions pipelines'),
          ),
        ),
        Expanded(
          child: _WorkspacePager<List<StaffAdmissionFormPublication>, Never>(
            load: (_, cancel) => runtime.directory.staffAdmissionFormPublication(
              school,
              cancel: cancel,
            ),
            signOut: runtime.session.signOut,
            errorTitle: 'Admission form publication states could not be loaded',
            content: (rows, page, first, _) => _List(
              count: rows.isEmpty ? 3 : rows.length + 2,
              item: (_, index) {
                if (index == 0) {
                  return const _Heading(
                    'Admission form publication',
                    'Up to 100 configured forms. Read only. '
                        'No applications or question text.',
                  );
                }
                if (index == 1) {
                  return _WorkspacePageStart(
                    page: page,
                    first: first,
                    label: 'Refresh form publication states',
                  );
                }
                if (rows.isEmpty) {
                  return const Text('No admission forms were found.');
                }
                final row = rows[index - 2];
                return Card(
                  child: ListTile(
                    title: Text(row.title),
                    subtitle: Text(
                      '${row.key} · ${row.enabled ? 'Published' : 'Unpublished'}'
                      ' · ${row.questionCount} configured '
                      '${row.questionCount == 1 ? 'question' : 'questions'}',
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

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final selection = _selection;
    final canInspectForms =
        school.permissions.contains('admissions.configure') &&
        runtime.session.phase == SessionPhase.signedIn &&
        !runtime.session.protectedReadsSuspended;
    if (_showFormPublication && canInspectForms) return _forms(school, runtime);
    if (selection == null) {
      return _WorkspacePager<List<StaffAdmissionPipelineSummary>, Never>(
        load: (_, cancel) =>
            runtime.directory.staffAdmissionPipelines(school, cancel: cancel),
        signOut: runtime.session.signOut,
        errorTitle: 'Admissions pipelines could not be loaded',
        content: (items, page, first, _) => _List(
          count: (items.isEmpty ? 3 : items.length + 2) +
              (canInspectForms ? 1 : 0),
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
            if (index == 2 && canInspectForms) {
              return Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  onPressed: () => setState(() => _showFormPublication = true),
                  child: const Text('Review form publication'),
                ),
              );
            }
            if (items.isEmpty) {
              return const Text('No admissions pipelines were found.');
            }
            final row = items[index - (canInspectForms ? 3 : 2)];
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
