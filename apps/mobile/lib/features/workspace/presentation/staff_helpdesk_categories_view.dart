part of 'workspace_screen.dart';

class _StaffHelpdeskCategoriesView extends StatelessWidget {
  const _StaffHelpdeskCategoriesView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  Widget build(
    BuildContext context,
  ) => _WorkspacePager<StaffHelpdeskCategoryPage, StaffHelpdeskCategoryCursor>(
    load: (after, cancel) => runtime.directory.staffHelpdeskCategories(
      school,
      after: after,
      cancel: cancel,
    ),
    signOut: runtime.session.signOut,
    errorTitle: 'Helpdesk categories could not be loaded',
    content: (data, page, first, next) => _List(
      count: data.rows.length + 3,
      item: (_, index) {
        if (index == 0) {
          return _Heading(
            'Helpdesk categories',
            '${school.displayName} · Current configuration · Read only',
          );
        }
        if (index == 1) {
          return _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh categories',
          );
        }
        if (index == data.rows.length + 2) {
          return _WorkspacePageEnd(
            page: page,
            empty: data.rows.isEmpty
                ? (page == 1
                      ? 'No helpdesk categories have been configured.'
                      : 'No more helpdesk categories were found.')
                : null,
            onNext: data.next == null ? null : () => next(data.next!),
          );
        }
        final row = data.rows[index - 2];
        return Card(
          child: ListTile(
            title: Text(row.label),
            subtitle: Text(
              'Code: ${row.code}\nStatus: ${row.enabled ? 'Enabled' : 'Disabled'}',
            ),
          ),
        );
      },
    ),
  );
}
