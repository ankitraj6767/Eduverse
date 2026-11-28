part of 'workspace_screen.dart';

class _StaffExamScheduleView extends StatelessWidget {
  const _StaffExamScheduleView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  Widget build(
    BuildContext context,
  ) => _WorkspacePager<StaffExamSchedulePage, StaffExamScheduleCursor>(
    load: (after, cancel) => runtime.directory.staffExamSchedule(
      school,
      after: after,
      cancel: cancel,
    ),
    signOut: runtime.session.signOut,
    errorTitle: 'School examination schedule could not be loaded',
    content: (data, page, first, next) => _List(
      count: data.rows.length + 3,
      item: (context, index) {
        if (index == 0) {
          return _Heading(
            'School examination schedule',
            '${school.displayName} · Staff · Read only\nDates and times are local to the school (24-hour clock).',
          );
        }
        if (index == 1) {
          return _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh exam schedule',
          );
        }
        if (index == data.rows.length + 2) {
          return _WorkspacePageEnd(
            page: page,
            empty: data.rows.isEmpty
                ? (page == 1
                      ? 'No examination sessions are scheduled.'
                      : 'No more examination sessions were found.')
                : null,
            onNext: data.next == null ? null : () => next(data.next!),
          );
        }
        final row = data.rows[index - 2];
        final date = MaterialLocalizations.of(
          context,
        ).formatFullDate(row.examOn);
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Semantics(header: true, child: Text(row.title)),
                Text('Status: ${row.state.label}'),
                Text(
                  '${row.classLabel} · Section ${row.section} · ${row.subjectLabel}',
                ),
                Text(date),
                Text('${row.startsAt} to ${row.endsAt}'),
                if (row.room case final room?) Text('Room: $room'),
              ],
            ),
          ),
        );
      },
    ),
  );
}
