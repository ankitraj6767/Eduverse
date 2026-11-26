part of 'workspace_screen.dart';

class _SchoolOperationsView extends StatefulWidget {
  const _SchoolOperationsView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_SchoolOperationsView> createState() => _SchoolOperationsViewState();
}

class _SchoolOperationsViewState extends State<_SchoolOperationsView> {
  final _day = TextEditingController();
  ({SchoolOperationsAccess access, DateTime date})? _selected;
  bool _invalidInput = false;

  bool _returnToDate() {
    if (_selected == null) return false;
    setState(() {
      _selected = null;
      _invalidInput = false;
    });
    return true;
  }

  void _show(SchoolOperationsAccess access) {
    final day = access.parseAttendanceDay(_day.text);
    if (day == null) {
      setState(() => _invalidInput = true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _invalidInput = false;
      _selected = (access: access, date: day);
    });
  }

  @override
  void dispose() {
    _day.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final selected = _selected;
    if (selected == null) {
      return _WorkspacePager<SchoolOperationsAccess, Never>(
        load: (_, cancel) =>
            runtime.directory.operationsAccess(school, cancel: cancel),
        signOut: runtime.session.signOut,
        errorTitle: 'Operations access could not be verified',
        content: (access, _, _, _) => _List(
          count: 2,
          item: (context, index) {
            if (index == 0) {
              return _Heading('Operations overview', school.displayName);
            }
            final window = access.window;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                const Text(
                  'Choose the school-local attendance date. Other sections show the current school snapshot.',
                ),
                Text(
                  '${_labelDateRange(context, window.earliestAttendanceDay, window.schoolToday)}\n'
                  'School time zone: ${window.timezone}',
                ),
                TextField(
                  controller: _day,
                  maxLength: 10,
                  keyboardType: TextInputType.datetime,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _show(access),
                  autocorrect: false,
                  enableSuggestions: false,
                  autofillHints: null,
                  decoration: const InputDecoration(
                    labelText: 'Attendance date',
                    hintText: 'YYYY-MM-DD',
                  ),
                ),
                if (_invalidInput)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      'Enter a date within the displayed school range in YYYY-MM-DD format.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                FilledButton(
                  onPressed: () => _show(access),
                  child: const Text('Show operations overview'),
                ),
              ],
            );
          },
        ),
      );
    }
    return _WorkspacePager<({SchoolOperationsOverview? overview}), Never>(
      load: (_, cancel) async {
        try {
          final overview = await runtime.directory.schoolOperations(
            school,
            selected.access,
            selected.date,
            cancel: cancel,
          );
          return (overview: overview);
        } on DirectoryFailure catch (error) {
          if (error.kind != DirectoryFailureKind.invalidDate) rethrow;
          return (overview: null);
        }
      },
      signOut: runtime.session.signOut,
      errorTitle: 'Operations overview could not be loaded',
      content: (result, page, first, _) {
        final snapshot = result.overview;
        if (snapshot == null) {
          return Semantics(
            liveRegion: true,
            child: _Notice(
              'Attendance date is not available',
              'Choose a school-local date within the school’s current attendance window.',
              actions: [('Change attendance date', _returnToDate)],
            ),
          );
        }
        return _List(
          count: snapshot.sections.length + 4,
          item: (context, index) {
            if (index == 0) {
              return _Heading('Operations overview', school.displayName);
            }
            if (index == 1) {
              final format = MaterialLocalizations.of(context).formatFullDate;
              return Text(
                'Attendance date: ${format(snapshot.attendanceDay)}\n'
                'Current school date: ${format(snapshot.window.schoolToday)}\n'
                'School time zone: ${snapshot.window.timezone}',
              );
            }
            if (index == 2) {
              return Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  onPressed: _returnToDate,
                  child: const Text('Change attendance date'),
                ),
              );
            }
            if (index == 3) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh overview',
              );
            }
            return _OperationsSectionCard(snapshot.sections[index - 4]);
          },
        );
      },
    );
  }
}

class _OperationsSectionCard extends StatelessWidget {
  const _OperationsSectionCard(this.section);
  final OperationsSection section;

  @override
  Widget build(BuildContext context) {
    final metrics = section.metrics;
    final format = MaterialLocalizations.of(context).formatDecimal;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Semantics(
              header: true,
              child: Text(
                section.area.label,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (metrics == null)
              const Text('Not available')
            else
              for (final metric in metrics)
                Text('${metric.label}: ${format(metric.count)}'),
          ],
        ),
      ),
    );
  }
}
