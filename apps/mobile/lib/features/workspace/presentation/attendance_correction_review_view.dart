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
  AttendanceCorrectionReviewRow? _selectedRow;
  AttendanceCorrectionReviewRow? _latestRow;
  AttendanceCorrectionReviewRow? _decisionRow;
  AttendanceReviewDecision? _decisionChoice;
  ReviewedAttendanceCorrectionDecision? _reviewed;
  final _decisionReason = TextEditingController();
  CancelToken? _decisionCancel;
  String? _decisionNotice;
  bool _decisionBusy = false;
  bool _invalidReason = false;
  bool _invalid = false;

  bool _fenced(AttendanceCorrectionReviewRow row) =>
      widget.runtime.directory.hasAttemptedCorrectionDecision(row);

  void _beginDecision(
    AttendanceCorrectionReviewRow row,
    AttendanceReviewDecision choice,
  ) {
    if (!identical(row, _latestRow) ||
        !row.canReviewDecision ||
        row.studentName == null ||
        _fenced(row)) {
      return;
    }
    setState(() {
      _decisionRow = row;
      _decisionChoice = choice;
      _reviewed = null;
      _invalidReason = false;
      _decisionReason.clear();
    });
  }

  void _reviewDecision() {
    final row = _decisionRow;
    final choice = _decisionChoice;
    if (row == null || choice == null) return;
    final reviewed = row.reviewDecision(choice, _decisionReason.text);
    if (reviewed != null) FocusScope.of(context).unfocus();
    setState(() {
      _reviewed = reviewed;
      _invalidReason = reviewed == null;
    });
  }

  void _cancelDecision() {
    if (_decisionBusy) return;
    setState(() {
      _decisionRow = null;
      _decisionChoice = null;
      _reviewed = null;
      _invalidReason = false;
      _decisionReason.clear();
      _latestRow = null;
    });
  }

  Future<void> _confirmDecision() async {
    final day = _selected;
    final row = _decisionRow;
    final review = _reviewed;
    if (_decisionBusy ||
        day == null ||
        row == null ||
        review == null ||
        !identical(row, _latestRow) ||
        _fenced(row)) {
      return;
    }
    final school = widget.school;
    final assigned = widget.assigned;
    final runtime = widget.runtime;
    final cancel = CancelToken();
    setState(() {
      _decisionBusy = true;
      _decisionCancel = cancel;
      // The directory synchronously claims the exact account-generation fence
      // before any awaited proof or send.
    });
    AttendanceCorrectionReviewRow? result;
    String notice;
    try {
      result = await runtime.directory.decideAssignedCorrection(
        school,
        assigned,
        day,
        review,
        cancel: cancel,
      );
      notice = 'Recorded decision verified. This is not a current attendance mark.';
    } on AttendanceReviewDecisionIssue catch (error) {
      notice = switch (error) {
        AttendanceReviewDecisionIssue.denied =>
          'Current review access could not be verified. No decision was sent.',
        AttendanceReviewDecisionIssue.stale =>
          'The reviewed request changed. No decision was sent.',
        AttendanceReviewDecisionIssue.notSent =>
          'The request could not be reverified. No decision was sent.',
        AttendanceReviewDecisionIssue.unconfirmed =>
          'The decision could not be verified. Check the exact record; do not resend.',
      };
    } catch (_) {
      notice = 'The decision could not be verified. Check the exact record; do not resend.';
    }
    if (!mounted ||
        cancel.isCancelled ||
        !identical(widget.runtime, runtime) ||
        !identical(widget.school, school) ||
        !identical(widget.assigned, assigned) ||
        !identical(_selected, day) ||
        !identical(_decisionRow, row)) {
      return;
    }
    setState(() {
      _decisionBusy = false;
      _decisionCancel = null;
      _decisionRow = null;
      _decisionChoice = null;
      _reviewed = null;
      _decisionReason.clear();
      _latestRow = result;
      _decisionNotice = notice;
    });
  }


  void _returnToRecords() {
    setState(() {
      _selectedRow = null;
      _latestRow = null;
      _decisionNotice = null;
    });
  }

  bool _returnToDayInput() {
    if (_selected == null) return false;
    if (_decisionBusy) return true;
    if (_decisionRow != null) {
      _cancelDecision();
      return true;
    }
    if (_selectedRow != null) {
      _returnToRecords();
      return true;
    }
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
      _selectedRow = null;
      _latestRow = null;
      _invalid = day == null;
    });
  }

  @override
  void dispose() {
    _decisionCancel?.cancel();
    _decisionReason.dispose();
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

    final selected = _selectedRow;
    if (selected != null) {
      final notice = _decisionNotice;
      if (notice != null) {
        return _List(
          count: 3,
          item: (_, index) => switch (index) {
            0 => Semantics(liveRegion: true, child: Text(notice)),
            1 => OutlinedButton(
              onPressed: () => setState(() => _decisionNotice = null),
              child: const Text('Check exact correction'),
            ),
            _ => TextButton(
              onPressed: _returnToRecords,
              child: const Text('Back to correction records'),
            ),
          },
        );
      }
      final decisionRow = _decisionRow;
      final choice = _decisionChoice;
      if (decisionRow != null && choice != null) {
        final decision = choice == AttendanceReviewDecision.approve
            ? 'Approve'
            : 'Reject';
        final reviewed = _reviewed;
        final date = MaterialLocalizations.of(context).formatFullDate(day.date);
        final details = <Widget>[
          _Heading('Review attendance decision', '$scope\n$date · School date'),
          Text(decisionRow.studentName ?? 'Student name unavailable'),
          Text('Recorded at request: ${decisionRow.original.label}'),
          Text('Requested change: ${decisionRow.requested.label}'),
          Text('Request reason: ${decisionRow.reason}'),
          Text('Proposed decision: $decision'),
          const Text(
            'An approved decision may change the recorded mark. A rejection does not change it.',
          ),
          if (reviewed == null) ...[
            TextField(
              controller: _decisionReason,
              maxLength: 400,
              decoration: InputDecoration(
                labelText: 'Decision reason',
                errorText: _invalidReason ? 'Enter a valid reason.' : null,
              ),
              minLines: 1,
              maxLines: 3,
            ),
            OutlinedButton(
              onPressed: _reviewDecision,
              child: const Text('Review decision'),
            ),
          ] else ...[
            Text('Decision reason: ${reviewed.reason}'),
            if (_decisionBusy)
              const _Busy()
            else
              FilledButton(
                onPressed: _confirmDecision,
                child: const Text('Confirm decision'),
              ),
          ],
          TextButton(
            onPressed: _decisionBusy ? null : _cancelDecision,
            child: const Text('Cancel decision'),
          ),
        ];
        return _List(
          count: details.length,
          item: (_, index) => details[index],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 16, 0),
            child: TextButton(
              onPressed: _returnToRecords,
              child: const Text('Back to correction records'),
            ),
          ),
          Expanded(
            child: _WorkspacePager<AttendanceCorrectionReviewRow, Never>(
              key: ObjectKey(selected),
              load: (_, cancel) async {
                final exact = await runtime.directory
                    .exactAssignedCorrectionReview(
                      widget.school,
                      assigned,
                      day,
                      _latestRow ?? selected,
                      cancel: cancel,
                    );
                if (mounted &&
                    !cancel.isCancelled &&
                    identical(widget.runtime, runtime) &&
                    identical(widget.assigned, assigned) &&
                    identical(_selected, day) &&
                    identical(_selectedRow, selected)) {
                  _latestRow = exact;
                }
                return exact;
              },
              signOut: runtime.session.signOut,
              errorTitle: 'This exact correction could not be verified',
              content: (row, _, refresh, _) {
                final date = MaterialLocalizations.of(
                  context,
                ).formatFullDate(day.date);
                final details = <Widget>[
                  _Heading(
                    'Exact recorded correction',
                    '$scope\n$date · School date',
                  ),
                  Text(row.studentName ?? 'Student name unavailable'),
                  Text('Review state: ${row.state.label}'),
                  Text('Recorded at request: ${row.original.label}'),
                  Text('Requested change: ${row.requested.label}'),
                  Text('Request reason: ${row.reason}'),
                  if (row.decisionReason case final reason?)
                    Text('Recorded review reason: $reason'),
                  Text(
                    row.canReviewDecision
                        ? 'The server currently lists this request as eligible for your review.'
                        : 'The server does not currently list this request as eligible for your review.',
                  ),
                  const Text(
                    'This recorded correction is not the current official attendance mark.',
                  ),
                  if (row.canReviewDecision &&
                      row.studentName != null &&
                      !_fenced(row)) ...[
                    OutlinedButton(
                      onPressed: () => _beginDecision(
                        row,
                        AttendanceReviewDecision.approve,
                      ),
                      child: const Text('Review approval'),
                    ),
                    OutlinedButton(
                      onPressed: () => _beginDecision(
                        row,
                        AttendanceReviewDecision.reject,
                      ),
                      child: const Text('Review rejection'),
                    ),
                  ],
                  if (_fenced(row))
                    const Text(
                      'A decision was attempted in this account session. Review the recorded result; do not resend.',
                    ),
                  OutlinedButton(
                    onPressed: refresh,
                    child: const Text('Refresh exact correction'),
                  ),
                ];
                return _List(
                  count: details.length,
                  item: (_, index) => details[index],
                );
              },
            ),
          ),
        ],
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
                            OutlinedButton(
                              onPressed: () => setState(() {
                                _selectedRow = row;
                                _latestRow = null;
                                _decisionNotice = null;
                              }),
                              child: const Text('Open exact correction'),
                            ),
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
