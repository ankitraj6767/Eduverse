part of 'workspace_screen.dart';

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

extension _AssignedTimetableRoute on _SchoolPickerState {
  Widget _assignedTimetablePage(
    SchoolMembership school,
    AssignedClass assigned,
  ) {
    final runtime = widget.runtime;
    final term = _timetableTerm;
    final selectedPeriod = _lessonPeriod;
    if (term != null &&
        selectedPeriod != null &&
        school.canReadAssignedLessonPlans) {
      return _AssignedLessonPlanView(
        key: _lessonPlanView,
        school: school,
        assigned: assigned,
        term: term,
        period: selectedPeriod,
        runtime: runtime,
        prefill: _lessonPlanPrefill,
      );
    }
    if (term == null) {
      return _AcademicBrowse<AssignedTimetableTerm>(
        key: ValueKey((
          'assigned-timetable-terms',
          school.id,
          assigned.yearId,
          assigned.classId,
        )),
        title: 'Timetable terms',
        subtitle:
            '${assigned.yearLabel} · ${assigned.label} · Section: ${assigned.section}',
        empty: 'No timetable terms are available for this class.',
        load: (cancel) => runtime.directory.currentAssignedTimetableTerms(
          school,
          assigned,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        row: (context, item) {
          final locale = MaterialLocalizations.of(context);
          final start = locale.formatMediumDate(item.startsOn);
          final end = locale.formatMediumDate(item.endsOn);
          return Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(
                  leading: const Icon(Icons.calendar_month_outlined),
                  title: Text(item.label),
                  subtitle: Text('From $start to $end'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _selectAssignedTerm(item),
                ),
                TextButton(
                  onPressed: () =>
                      _selectAssignedTerm(item, ownRegular: true),
                  child: Text('My regular periods: ${item.label}'),
                ),
              ],
            ),
          );
        },
      );
    }
    if (_showOwnRegularTimetable) {
      return _OwnRegularTimetableWithDate(
        key: ValueKey(('own-regular-periods', term, school, assigned, runtime)),
        school: school,
        assigned: assigned,
        term: term,
        runtime: runtime,
      );
    }
    return _AssignedWeeklyTimetable(
      key: ObjectKey(term),
      school: school,
      assigned: assigned,
      term: term,
      runtime: runtime,
      selectPlan: _selectLessonPeriod,
      initialDay: _lessonPlanPrefill?.day,
    );
  }
}

class _OwnRegularTimetableWithDate extends StatefulWidget {
  const _OwnRegularTimetableWithDate({
    required super.key,
    required this.school,
    required this.assigned,
    required this.term,
    required this.runtime,
  });

  final SchoolMembership school;
  final AssignedClass assigned;
  final AssignedTimetableTerm term;
  final WorkspaceRuntime runtime;

  @override
  State<_OwnRegularTimetableWithDate> createState() =>
      _OwnRegularTimetableWithDateState();
}

class _OwnRegularTimetableWithDateState
    extends State<_OwnRegularTimetableWithDate> {
  bool _showDate = false;

  @override
  void didUpdateWidget(covariant _OwnRegularTimetableWithDate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.school, widget.school) ||
        !identical(oldWidget.assigned, widget.assigned) ||
        !identical(oldWidget.term, widget.term) ||
        !identical(oldWidget.runtime, widget.runtime)) {
      _showDate = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final assigned = widget.assigned;
    final term = widget.term;
    final runtime = widget.runtime;
    if (_showDate) {
      return _OwnTeacherDayTimetableView(
        school: school,
        assigned: assigned,
        term: term,
        runtime: runtime,
        onBack: () => setState(() => _showDate = false),
      );
    }
    return _AcademicBrowse<OwnRegularTimetablePeriod>(
      key: ValueKey(('own-regular-periods', term, school, assigned, runtime)),
      title: '${term.label}: my regular periods',
      subtitle: 'Only your recurring periods for this class and term. '
          'Times are local to the school. Dated closures and substitutions '
          'are not included.',
      empty: 'You have no recurring periods for this class and term.',
      load: (cancel) => runtime.directory.currentOwnRegularTimetable(
        school,
        assigned,
        term,
        cancel: cancel,
      ),
      headerAction: OutlinedButton(
        onPressed: () => setState(() => _showDate = true),
        child: const Text('Check my recorded regular periods on a date'),
      ),
      signOut: runtime.session.signOut,
      row: (context, period) => Card(
        child: ListTile(
          title: Text(period.subjectLabel),
          subtitle: Text(
            '${_weekdays[period.weekday - 1]} · ${period.subjectCode} · '
            '${period.startsAt} to ${period.endsAt}',
          ),
        ),
      ),
    );
  }
}

class _AssignedWeeklyTimetable extends StatefulWidget {
  const _AssignedWeeklyTimetable({
    required super.key,
    required this.school,
    required this.assigned,
    required this.term,
    required this.runtime,
    required this.selectPlan,
    required this.initialDay,
  });

  final SchoolMembership school;
  final AssignedClass assigned;
  final AssignedTimetableTerm term;
  final WorkspaceRuntime runtime;
  final void Function(TimetablePeriod, DateTime?) selectPlan;
  final DateTime? initialDay;

  @override
  State<_AssignedWeeklyTimetable> createState() =>
      _AssignedWeeklyTimetableState();
}

class _AssignedWeeklyTimetableState extends State<_AssignedWeeklyTimetable> {
  late final _date = TextEditingController(
    text: widget.initialDay?.toIso8601String().split('T').first,
  );
  late DateTime? _day = widget.initialDay;
  bool _choosing = false;
  bool _invalidDate = false;
  int _readVersion = 0;

  void _showDate() {
    final day = widget.term.weeklyPlanDate(_date.text);
    if (day == null) {
      setState(() => _invalidDate = true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _day = day;
      _choosing = false;
      _invalidDate = false;
      _readVersion++;
    });
  }

  @override
  void dispose() {
    _date.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final assigned = widget.assigned;
    final term = widget.term;
    final runtime = widget.runtime;
    final day = _day;
    final label = day == null
        ? null
        : MaterialLocalizations.of(context).formatMediumDate(day);
    return _AcademicBrowse<(int?, TimetablePeriod?)>(
      key: ValueKey((day, _readVersion)),
      title: day == null
          ? '${term.label} weekly timetable'
          : '${term.label} weekly plan',
      subtitle: day == null
          ? '${assigned.yearLabel} · ${assigned.label} · Section: ${assigned.section}. '
              'Times are local to the school.'
          : '${assigned.yearLabel} · ${assigned.label} · Section: ${assigned.section}. '
              '$label · School-local date. Only the weekly pattern is shown. '
              'Holiday, cancellation and substitution changes are not confirmed.',
      empty: day == null
          ? 'No periods are scheduled for this term.'
          : 'No weekly plan periods are listed for this school-local date.',
      headerAction: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          if (_choosing) ...[
            TextField(
              controller: _date,
              decoration: const InputDecoration(
                labelText: 'School-local date (YYYY-MM-DD)',
              ),
              onChanged: (value) {
                if (_invalidDate && widget.term.weeklyPlanDate(value) != null) {
                  setState(() => _invalidDate = false);
                }
              },
              onSubmitted: (_) => _showDate(),
            ),
            if (_invalidDate)
              Semantics(
                liveRegion: true,
                child: const Text('Enter a real date within this timetable term.'),
              ),
            OutlinedButton(
              onPressed: _showDate,
              child: const Text('Show weekly plan for date'),
            ),
          ] else
            OutlinedButton(
              onPressed: () => setState(() => _choosing = true),
              child: const Text('Choose date for weekly plan'),
            ),
          if (day != null)
            TextButton(
              onPressed: () => setState(() {
                _day = null;
                _choosing = false;
                _invalidDate = false;
                _date.clear();
                _readVersion++;
              }),
              child: const Text('Show full week'),
            ),
        ],
      ),
      refreshLabel: 'Refresh timetable',
      load: (cancel) async {
        final periods = await runtime.directory.currentAssignedWeeklyTimetable(
          school,
          assigned,
          term,
          weeklyPlanDay: day,
          cancel: cancel,
        );
        final rows = <(int?, TimetablePeriod?)>[];
        int? groupedWeekday;
        for (final period in periods) {
          if (groupedWeekday != period.weekday) {
            groupedWeekday = period.weekday;
            rows.add((groupedWeekday, null));
          }
          rows.add((null, period));
        }
        return rows;
      },
      signOut: runtime.session.signOut,
      row: (context, row) {
        final (weekday, period) = row;
        if (weekday != null) {
          return Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Semantics(
              header: true,
              child: Text(
                _weekdays[weekday - 1],
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          );
        }
        final slot = period!;
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  slot.subjectLabel,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  '${slot.subjectCode} · ${slot.startsAt} to ${slot.endsAt}',
                ),
                if (slot.room != null) Text('Room: ${slot.room}'),
                if (day != null &&
                    runtime.directory.canAssignStaffCover(school))
                  _StaffCoverAssignmentAction(
                    key: ValueKey((slot, day)),
                    school: school,
                    assigned: assigned,
                    period: slot,
                    day: day,
                    runtime: runtime,
                  ),
                if (day != null &&
                    runtime.directory.canReadStaffCoverRecords(school))
                  _StaffRecordedCoverAction(
                    key: ValueKey((slot, day, 'recorded cover')),
                    school: school,
                    assigned: assigned,
                    period: slot,
                    day: day,
                    runtime: runtime,
                  ),
                if (school.canReadAssignedLessonPlans)
                  OutlinedButton(
                    onPressed: () => widget.selectPlan(slot, day),
                    child: Text(
                      day == null
                          ? 'Check own lesson plan'
                          : 'Check own lesson plan for this date',
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
