part of 'workspace_screen.dart';

class _StaffReportTemplatesView extends StatefulWidget {
  const _StaffReportTemplatesView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffReportTemplatesView> createState() =>
      _StaffReportTemplatesViewState();
}

class _StaffReportTemplatesViewState extends State<_StaffReportTemplatesView> {
  StaffReportTemplate? _selection;

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final selected = _selection;
    if (selected == null) {
      return _WorkspacePager<
        StaffReportTemplatesPage,
        StaffReportTemplatesCursor
      >(
        load: (after, cancel) => runtime.directory.staffReportTemplates(
          school,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Report card templates could not be loaded',
        content: (data, page, first, next) => _List(
          count: data.rows.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Report card templates',
                '${school.displayName} · Latest configured versions · Read only',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh report card templates',
              );
            }
            if (index == data.rows.length + 2) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.rows.isEmpty
                    ? (page == 1
                          ? 'No report card templates were found.'
                          : 'No more report card templates were found.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final row = data.rows[index - 2];
            return Card(
              child: ListTile(
                title: Text(row.label),
                subtitle: Text('Version ${row.version}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() => _selection = row),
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
            child: const Text('Back to report card templates'),
          ),
        ),
        Expanded(
          child: _WorkspacePager<List<StaffReportSection>, Never>(
            load: (_, cancel) => runtime.directory.staffReportTemplateSections(
              school,
              selected,
              cancel: cancel,
            ),
            signOut: runtime.session.signOut,
            errorTitle: 'Template sections could not be loaded',
            content: (sections, page, first, _) => _List(
              count: sections.length + 2,
              item: (_, index) {
                if (index == 0) {
                  return _Heading(
                    selected.label,
                    'Version ${selected.version} · Read only\n'
                    'This shows a template definition, not a student report card.',
                  );
                }
                if (index == 1) {
                  return _WorkspacePageStart(
                    page: page,
                    first: first,
                    label: 'Refresh template sections',
                  );
                }
                final section = sections[index - 2];
                return Card(
                  child: ListTile(
                    title: Text(section.heading),
                    subtitle: Text(section.kind.label),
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
