part of 'workspace_screen.dart';

class _AttendanceCorrectionReviewView extends StatefulWidget {
  const _AttendanceCorrectionReviewView({
    super.key,
    required this.school,
    required this.assigned,
    required this.runtime,
  });

  final SchoolMembership school;
  final AssignedClass assigned;
  final WorkspaceRuntime runtime;

  @override
  State<_AttendanceCorrectionReviewView> createState() =>
      _AttendanceCorrectionReviewViewState();
}

class _AttendanceCorrectionReviewViewState
    extends State<_AttendanceCorrectionReviewView> {
  final _date = TextEditingController();
  AttendanceCorrectionReviewDay? _selected;
  bool _invalid = false;

  bool _returnToDayInput() {
    if (_selected == null) return false;
    setState(() {
      _selected = null;
      _invalid = false;
    });
    return true;
  }

  void _open() {
    final day = widget.runtime.directory.selectAssignedCorrectionReviewDay(
      widget.school,
      widget.assigned,
      _date.text,
    );
    if (day != null) FocusScope.of(context).unfocus();
    setState(() {
      _selected = day;
      _invalid = day == null;
    });
  }

  @override
  void dispose() {
    _date.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final assigned = widget.assigned;
    final runtime = widget.runtime;
    final scope =
        '${assigned.label} · Section: ${assigned.section} · ${assigned.yearLabel}';
    final day = _selected;

    if (day == null) {
      return _List(
        count: 5,
        item: (_, i) => switch (i) {
          0 => _Heading('Attendance correction review', scope),
          1 => Text(
            'Choose a school date within '
            '${_labelDateRange(context, assigned.startsOn, assigned.endsOn)}.',
          ),
          2 => TextField(
            controller: _date,
            maxLength: 10,
            decoration: const InputDecoration(
              labelText: 'School date',
              hintText: 'YYYY-MM-DD',
            ),
            keyboardType: TextInputType.datetime,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _open(),
            autocorrect: false,
            enableSuggestions: false,
          ),
          3 =>
            _invalid
                ? Semantics(
                    liveRegion: true,
                    child: const Text(
                      'Enter a valid YYYY-MM-DD date in this academic year.',
                    ),
                  )
                : const SizedBox.shrink(),
          _ => FilledButton(
            onPressed: _open,
            child: const Text('Read correction records'),
          ),
        },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 16, 0),
          child: TextButton(
            onPressed: _returnToDayInput,
            child: const Text('Change school date'),
          ),
        ),
        Expanded(
          child:
              _WorkspacePager<
                AttendanceCorrectionReviewPage,
                AttendanceCorrectionReviewCursor
              >(
                key: ObjectKey(day),
                load: (after, cancel) =>
                    runtime.directory.assignedCorrectionReviewPage(
                      widget.school,
                      assigned,
                      day,
                      after: after,
                      cancel: cancel,
                    ),
                signOut: runtime.session.signOut,
                errorTitle:
                    'The exact correction records could not be verified',
                content: (result, page, first, next) => _List(
                  count: result.rows.length + 4,
                  item: (_, i) {
                    if (i == 0) {
                      final schoolDay = MaterialLocalizations.of(
                        context,
                      ).formatFullDate(day.date);
                      return _Heading(
                        'Recorded correction requests',
                        '$scope\n$schoolDay · School date',
                      );
                    }
                    if (i == 1) {
                      return const Text(
                        'Read only. These are correction records, not current official attendance marks.',
                      );
                    }
                    if (i == 2) {
                      return _WorkspacePageStart(
                        page: page,
                        first: first,
                        label: 'Refresh this school date',
                      );
                    }
                    if (i == result.rows.length + 3) {
                      return _WorkspacePageEnd(
                        page: page,
                        empty: result.rows.isEmpty
                            ? 'No correction records were returned on this verified page.'
                            : null,
                        onNext: result.next == null
                            ? null
                            : () => next(result.next!),
                      );
                    }
                    final row = result.rows[i - 3];
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              row.studentName ?? 'Student name unavailable',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text('Review state: ${row.state.label}'),
                            Text('Recorded at request: ${row.original.label}'),
                            Text('Requested change: ${row.requested.label}'),
                            Text('Request reason: ${row.reason}'),
                            if (row.decisionReason case final reason?)
                              Text('Recorded review reason: $reason'),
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
