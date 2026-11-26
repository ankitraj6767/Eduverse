part of 'workspace_screen.dart';

class _FeePlansView extends StatelessWidget {
  const _FeePlansView({
    required this.school,
    required this.runtime,
    required this.select,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ValueChanged<FeePlanLink> select;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<FeePlansPage, FeePlanCursor>(
        load: (after, cancel) =>
            runtime.directory.feePlans(school, after: after, cancel: cancel),
        signOut: runtime.session.signOut,
        errorTitle: 'Fee plans could not be loaded',
        content: (data, page, first, next) => _List(
          count: data.plans.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading('Fee plans', '${school.displayName} · Read only');
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh fee plans',
              );
            }
            if (index < data.plans.length + 2) {
              final plan = data.plans[index - 2];
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.receipt_long_outlined),
                  title: Text(plan.label),
                  subtitle: Text('${plan.status}\n${plan.academicScope}'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => select(plan.link),
                ),
              );
            }
            return _WorkspacePageEnd(
              page: page,
              empty: data.plans.isEmpty
                  ? (page == 1
                        ? 'No fee plans are listed.'
                        : 'No more fee plans are listed.')
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          },
        ),
      );
}

class _FeePlanDetailView extends StatelessWidget {
  const _FeePlanDetailView({
    required this.school,
    required this.selection,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final FeePlanLink selection;
  final WorkspaceRuntime runtime;

  @override
  Widget build(BuildContext context) => _WorkspacePager<FeePlanDetails, Never>(
    load: (_, cancel) =>
        runtime.directory.readFeePlan(school, selection, cancel: cancel),
    signOut: runtime.session.signOut,
    errorTitle: 'Fee plan could not be loaded',
    content: (data, page, first, _) => _List(
      count: data.lines.length + 4,
      item: (context, index) {
        if (index == 0) {
          return _Heading(data.plan.label, '${school.displayName} · Fee plan');
        }
        if (index == 1) {
          return _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh fee plan',
          );
        }
        if (index == 2) {
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                spacing: 8,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Status: ${data.plan.status}'),
                  Text(data.plan.academicScope),
                  Text('Planned total: ${data.formattedTotal}'),
                  const Text(
                    'This is a planned schedule, not a student balance or a bill.',
                  ),
                ],
              ),
            ),
          );
        }
        if (index == 3) {
          return const _Heading('Planned dues', 'Dates set by the school.');
        }
        final line = data.lines[index - 4];
        final date = MaterialLocalizations.of(
          context,
        ).formatFullDate(line.dueOn);
        return Card(
          child: ListTile(
            title: Text(line.label),
            subtitle: Text('Due: $date\n${data.formattedAmount(line)}'),
          ),
        );
      },
    ),
  );
}
