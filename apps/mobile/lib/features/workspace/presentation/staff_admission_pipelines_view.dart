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
              count: pipeline.stages.length + pipeline.transitions.length + 4,
              item: (_, index) {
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
                  return const _Heading('Stages', 'Shown in configured order.');
                }
                if (index < pipeline.stages.length + 3) {
                  final stage = pipeline.stages[index - 3];
                  return Card(
                    child: ListTile(
                      title: Text(pipeline.stageLabel(stage)),
                      subtitle: Text(
                        [
                          if (stage.entry) 'Starting stage',
                          'Outcome: ${stage.outcome.label}',
                        ].join(' · '),
                      ),
                    ),
                  );
                }
                if (index == pipeline.stages.length + 3) {
                  return const _Heading(
                    'Allowed transitions',
                    'Configured directions, not applicant activity.',
                  );
                }
                final (from, to) =
                    pipeline.transitions[index - pipeline.stages.length - 4];
                return Text(
                  'From ${pipeline.stageLabel(from)} to ${pipeline.stageLabel(to)}',
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
