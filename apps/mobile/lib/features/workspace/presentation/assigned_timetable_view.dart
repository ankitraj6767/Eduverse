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
        load: (cancel) => runtime.directory.assignedTimetableTerms(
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
            child: ListTile(
              leading: const Icon(Icons.calendar_month_outlined),
              title: Text(item.label),
              subtitle: Text('From $start to $end'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _selectAssignedTerm(item),
            ),
          );
        },
      );
    }
    return _AcademicBrowse<(int? day, TimetablePeriod? period)>(
      key: ObjectKey(term),
      title: '${term.label} weekly timetable',
      subtitle:
          '${assigned.yearLabel} · ${assigned.label} · Section: ${assigned.section}. '
          'Times are local to the school.',
      empty: 'No periods are scheduled for this term.',
      refreshLabel: 'Refresh timetable',
      load: (cancel) async {
        final periods = await runtime.directory.assignedWeeklyTimetable(
          school,
          assigned,
          term,
          cancel: cancel,
        );
        final rows = <(int?, TimetablePeriod?)>[];
        int? day;
        for (final period in periods) {
          if (day != period.weekday) {
            day = period.weekday;
            rows.add((day, null));
          }
          rows.add((null, period));
        }
        return rows;
      },
      signOut: runtime.session.signOut,
      row: (context, row) {
        final (day, period) = row;
        if (day != null) {
          return Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Semantics(
              header: true,
              child: Text(
                _weekdays[day - 1],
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
                if (school.canReadAssignedLessonPlans)
                  OutlinedButton(
                    onPressed: () => _selectLessonPeriod(slot),
                    child: const Text('Check own lesson plan'),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
