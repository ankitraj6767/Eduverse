part of 'workspace_screen.dart';

class _StaffGradeScalesView extends StatefulWidget {
  const _StaffGradeScalesView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffGradeScalesView> createState() => _StaffGradeScalesViewState();
}

class _StaffGradeScalesViewState extends State<_StaffGradeScalesView> {
  StaffGradeScale? _selection;

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final selected = _selection;
    if (selected == null) {
      return _WorkspacePager<StaffGradeScalesPage, StaffGradeScalesCursor>(
        load: (after, cancel) => runtime.directory.staffGradeScales(
          school,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Exam grading scales could not be loaded',
        content: (data, page, first, next) => _List(
          count: data.rows.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Exam grading scales',
                '${school.displayName} · Latest configured versions · Read only',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh grading scales',
              );
            }
            if (index == data.rows.length + 2) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.rows.isEmpty
                    ? (page == 1
                          ? 'No grading scales were found.'
                          : 'No more grading scales were found.')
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
            child: const Text('Back to grading scales'),
          ),
        ),
        Expanded(
          child: _WorkspacePager<List<StaffGradeBand>, Never>(
            load: (_, cancel) => runtime.directory.staffGradeScaleBands(
              school,
              selected,
              cancel: cancel,
            ),
            signOut: runtime.session.signOut,
            errorTitle: 'Grading thresholds could not be loaded',
            content: (bands, page, first, _) => _List(
              count: bands.length + 2,
              item: (_, index) {
                if (index == 0) {
                  return _Heading(
                    selected.label,
                    'Version ${selected.version} · Read only\n'
                    'These are grading thresholds, not student results.',
                  );
                }
                if (index == 1) {
                  return _WorkspacePageStart(
                    page: page,
                    first: first,
                    label: 'Refresh thresholds',
                  );
                }
                final band = bands[index - 2];
                return Card(
                  child: ListTile(
                    title: Text(band.label),
                    subtitle: Text('Minimum: ${band.minimumPercent}'),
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
