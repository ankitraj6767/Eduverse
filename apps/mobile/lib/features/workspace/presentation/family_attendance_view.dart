part of 'workspace_screen.dart';

class _AttendanceChildrenView extends StatelessWidget {
  const _AttendanceChildrenView({
    required this.school,
    required this.runtime,
    required this.select,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ValueChanged<AttendanceChild> select;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<AttendanceChildrenPage, AttendanceChildCursor>(
        load: (after, cancel) => runtime.directory.attendanceChildren(
          school,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Linked children could not be verified',
        content: (data, page, first, next) => _List(
          count: data.children.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Choose a linked child',
                '${school.displayName} · Attendance',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh linked children',
              );
            }
            if (index == data.children.length + 2) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.children.isEmpty
                    ? (page == 1
                          ? 'No active children are linked to your account.'
                          : 'No more linked children were found.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final child = data.children[index - 2];
            return Card(
              child: ListTile(
                title: Text(child.displayName),
                subtitle: const Text('Choose attendance dates'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => select(child),
              ),
            );
          },
        ),
      );
}

class _FamilyAttendanceView extends StatefulWidget {
  const _FamilyAttendanceView({
    required this.school,
    required this.runtime,
    required this.child,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final AttendanceChild? child;

  @override
  State<_FamilyAttendanceView> createState() => _FamilyAttendanceViewState();
}

class _FamilyAttendanceViewState extends State<_FamilyAttendanceView> {
  final _start = TextEditingController();
  final _end = TextEditingController();
  SchoolCalendarRange? _range;
  AttendancePointSelection? _point;
  ({FamilyAttendanceCursor after, int page})? _fromPoint;
  bool _invalidRange = false;
  bool _oneDay = false;

  bool get _showsOneDay => widget.child == null && _oneDay;

  String get _changeDatesLabel =>
      _showsOneDay ? 'Change attendance date' : 'Change date range';

  String get _title =>
      widget.child == null ? 'My attendance' : 'Linked attendance';

  bool _returnToRange() {
    if (_point != null) {
      _leavePoint();
      return true;
    }
    if (_range == null) return false;
    setState(() {
      _range = null;
      _fromPoint = null;
    });
    return true;
  }

  void _leavePoint() => setState(() => _point = null);

  void _openPoint(
    AttendancePointSelection selection,
    FamilyAttendanceCursor? after,
    int page,
  ) {
    if (_range == null) return;
    setState(() {
      _point = selection;
      _fromPoint = after == null ? null : (after: after, page: page);
    });
  }

  void _selectDateMode({required bool oneDay}) {
    if (widget.child != null || _oneDay == oneDay) return;
    setState(() {
      _oneDay = oneDay;
      _invalidRange = false;
    });
  }

  void _open() {
    final range = SchoolCalendarRange.tryParse(
      _start.text,
      _showsOneDay ? _start.text : _end.text,
    );
    if (range == null) {
      setState(() => _invalidRange = true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _invalidRange = false;
      _range = range;
    });
  }

  @override
  void dispose() {
    _start.dispose();
    _end.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final range = _range;
    final runtime = widget.runtime;
    final school = widget.school;
    final child = widget.child;
    final point = _point;
    final oneDay = _showsOneDay;
    if (point is OwnAttendancePointSelection && child == null) {
      return _pointView(
        point.date,
        linked: false,
        read: (cancel) async => (
          mark: await runtime.directory.ownAttendancePoint(
            school,
            point,
            cancel: cancel,
          ),
          verifiedChildName: null,
        ),
      );
    }
    if (point is LinkedAttendancePointSelection && child != null) {
      return _pointView(
        point.date,
        linked: true,
        read: (cancel) => runtime.directory.linkedAttendancePoint(
          school,
          child,
          point,
          cancel: cancel,
        ),
      );
    }
    if (range == null) {
      return _List(
        count: 2,
        item: (_, index) => index == 0
            ? _Heading(_title, school.displayName)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 14,
                children: [
                  if (child == null)
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Date range'),
                          selected: !oneDay,
                          onSelected: (_) => _selectDateMode(oneDay: false),
                        ),
                        ChoiceChip(
                          label: const Text('One day'),
                          selected: oneDay,
                          onSelected: (_) => _selectDateMode(oneDay: true),
                        ),
                      ],
                    ),
                  Text(
                    oneDay
                        ? 'Choose one school-local date to view recorded attendance.'
                        : 'Choose school-local dates to view recorded attendance. Dates can be up to 366 days apart.',
                  ),
                  _dateField(
                    _start,
                    oneDay ? 'Attendance date' : 'Start date',
                    last: oneDay,
                  ),
                  if (!oneDay) _dateField(_end, 'End date', last: true),
                  if (_invalidRange)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        oneDay
                            ? 'Enter a real date in YYYY-MM-DD format.'
                            : 'Enter real dates in YYYY-MM-DD format, in order and no more than 366 days apart.',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  FilledButton(
                    onPressed: _open,
                    child: const Text('Show attendance records'),
                  ),
                ],
              ),
      );
    }
    return _WorkspacePager<
      ({FamilyAttendancePage? data}),
      FamilyAttendanceCursor
    >(
      initialPosition: _fromPoint,
      load: (after, cancel) async {
        try {
          return (
            data: await runtime.directory.familyAttendance(
              school,
              range,
              child: child,
              after: after,
              cancel: cancel,
            ),
          );
        } on DirectoryFailure catch (error) {
          if (error.kind != DirectoryFailureKind.invalidDate) rethrow;
          return (data: null);
        }
      },
      signOut: runtime.session.signOut,
      errorTitle: 'Attendance records could not be loaded',
      content: (result, page, first, next) {
        final data = result.data;
        if (data == null) {
          return Semantics(
            liveRegion: true,
            child: _Notice(
              'Attendance dates need review',
              'Review the selected dates before requesting attendance again.',
              actions: [(_changeDatesLabel, _returnToRange)],
            ),
          );
        }
        return _List(
          count: data.records.length + 5,
          item: (context, index) {
            if (index == 0) {
              return _Heading(
                _title,
                data.verifiedChildName == null
                    ? school.displayName
                    : '${school.displayName} · ${data.verifiedChildName}',
              );
            }
            if (index == 1) {
              final counts = data.pageStatusCounts;
              final locale = MaterialLocalizations.of(context);
              final summary = counts.entries
                  .map(
                    (entry) =>
                        '${entry.key.label}: ${locale.formatDecimal(entry.value)}',
                  )
                  .join(' · ');
              return Semantics(
                liveRegion: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Text(
                      '${_labelDateRange(context, range.from, range.to)}\n'
                      'School-local dates · Recorded marks only · Newest first',
                    ),
                    if (data.records.isNotEmpty)
                      Text('Marks on this page only: $summary'),
                    const Text('Unrecorded dates are not counted as absences.'),
                  ],
                ),
              );
            }
            if (index == 2) {
              return Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  onPressed: _returnToRange,
                  child: Text(_changeDatesLabel),
                ),
              );
            }
            if (index == 3) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh attendance',
              );
            }
            if (index == data.records.length + 4) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.records.isEmpty
                    ? (page == 1
                          ? 'No attendance records were shared for these dates.'
                          : 'No more attendance records were found.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final record = data.records[index - 4];
            final selection = record.ownPoint ?? record.linkedPoint;
            return _AttendanceRecordCard(
              record,
              linked: child != null,
              check: selection == null
                  ? null
                  : () => _openPoint(selection, data.sourcePageCursor, page),
            );
          },
        );
      },
    );
  }

  Widget _pointView(
    DateTime date, {
    required bool linked,
    required Future<FamilyAttendancePointRead> Function(CancelToken) read,
  }) => _WorkspacePager<FamilyAttendancePointRead, Never>(
    load: (_, cancel) => read(cancel),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Attendance mark could not be verified',
    content: (result, _, recheck, _) {
      final mark = result.mark;
      return _List(
        count: 3,
        item: (context, index) {
          if (index == 0) {
            return _Heading(
              'Check one attendance mark',
              '${widget.school.displayName} · '
                  '${MaterialLocalizations.of(context).formatFullDate(date)}',
            );
          }
          if (index == 1) {
            return mark == null
                ? Text(
                    linked
                        ? 'The selected date and academic year could not be verified. '
                              'This does not mean the child was absent.'
                        : 'The selected date and academic year could not be verified. '
                              'This does not mean you were absent.',
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        linked
                            ? 'Linked child’s current recorded mark'
                            : 'Your current recorded mark',
                      ),
                      if (result.verifiedChildName case final name?)
                        Text('Linked child: $name'),
                      _AttendanceRecordCard(mark),
                    ],
                  );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OutlinedButton(
                onPressed: recheck,
                child: const Text('Check this mark again'),
              ),
              OutlinedButton(
                onPressed: _leavePoint,
                child: const Text('Back to attendance records'),
              ),
            ],
          );
        },
      );
    },
  );

  Widget _dateField(
    TextEditingController controller,
    String label, {
    bool last = false,
  }) => TextField(
    controller: controller,
    maxLength: 10,
    decoration: InputDecoration(labelText: label, hintText: 'YYYY-MM-DD'),
    keyboardType: TextInputType.datetime,
    textInputAction: last ? TextInputAction.done : TextInputAction.next,
    onSubmitted: last ? (_) => _open() : null,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: null,
  );
}

class _AttendanceRecordCard extends StatelessWidget {
  const _AttendanceRecordCard(this.record, {this.check, this.linked = false});
  final FamilyAttendanceRecord record;
  final VoidCallback? check;
  final bool linked;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Semantics(
            header: true,
            child: Text(
              MaterialLocalizations.of(context).formatFullDate(record.date),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          Text('Status: ${record.status.label}'),
          Text('${record.classLabel} · Section ${record.section}'),
          Text('Academic year: ${record.yearLabel}'),
          if (check != null)
            OutlinedButton(
              onPressed: check,
              child: Text(
                linked
                    ? 'Check this child’s recorded mark'
                    : 'Check this recorded mark',
              ),
            ),
        ],
      ),
    ),
  );
}
