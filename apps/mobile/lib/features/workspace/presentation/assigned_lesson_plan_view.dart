part of 'workspace_screen.dart';

class _AssignedLessonPlanView extends StatefulWidget {
  const _AssignedLessonPlanView({
    super.key,
    required this.school,
    required this.assigned,
    required this.term,
    required this.period,
    required this.runtime,
  });

  final SchoolMembership school;
  final AssignedClass assigned;
  final AssignedTimetableTerm term;
  final TimetablePeriod period;
  final WorkspaceRuntime runtime;

  @override
  State<_AssignedLessonPlanView> createState() =>
      _AssignedLessonPlanViewState();
}

class _AssignedLessonPlanViewState extends State<_AssignedLessonPlanView> {
  final _date = TextEditingController();
  AssignedLessonDate? _selection;
  bool _invalid = false;

  String get _weekday => _weekdays[widget.period.weekday - 1];

  bool _back() {
    if (_selection == null) return false;
    _changeDate();
    return true;
  }

  void _changeDate() => setState(() {
    _selection = null;
    _invalid = false;
  });

  void _reviewDate() {
    final selected = AssignedLessonDate.review(
      widget.term,
      widget.period,
      _date.text,
    );
    if (selected == null) {
      setState(() => _invalid = true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _selection = selected;
      _invalid = false;
    });
  }

  @override
  void dispose() {
    _date.dispose();
    _selection = null;
    super.dispose();
  }

  static const _qualification =
      'Access requires your original assignment for this exact class period. Cover does not grant access.';

  @override
  Widget build(BuildContext context) {
    final selection = _selection;
    final period = widget.period;
    final term = widget.term;
    final timetable =
        '${widget.assigned.label} · ${term.label} · ${period.subjectLabel}';
    if (selection == null) {
      return _List(
        count: 7,
        item: (context, index) => switch (index) {
          0 => _Heading('Check own lesson plan', timetable),
          1 => const Text(_qualification),
          2 => Text(
            'Choose a school date on $_weekday within '
            '${_labelDateRange(context, term.startsOn, term.endsOn)}.',
          ),
          3 => Text(
            'Scheduled: ${period.startsAt} to ${period.endsAt} (school wall time)',
          ),
          4 => TextField(
            controller: _date,
            maxLength: 10,
            decoration: const InputDecoration(
              labelText: 'School lesson date',
              hintText: 'YYYY-MM-DD',
            ),
            keyboardType: TextInputType.datetime,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _reviewDate(),
            autocorrect: false,
            enableSuggestions: false,
            autofillHints: null,
          ),
          5 =>
            _invalid
                ? Semantics(
                    liveRegion: true,
                    child: Text(
                      'Enter a valid YYYY-MM-DD date on $_weekday in this term.',
                    ),
                  )
                : const SizedBox.shrink(),
          _ => FilledButton(
            onPressed: _reviewDate,
            child: const Text('View the exact dated plan'),
          ),
        },
      );
    }
    return _WorkspacePager<AssignedLessonRead, Never>(
      load: (_, cancel) => widget.runtime.directory.assignedLessonPlan(
        widget.school,
        widget.assigned,
        selection,
        cancel: cancel,
      ),
      signOut: widget.runtime.session.signOut,
      errorTitle: 'The exact lesson plan could not be verified',
      content: (result, page, first, _) {
        final plan = result.plan;
        final activities = plan?.activities ?? const <String>[];
        final displayDay = MaterialLocalizations.of(
          context,
        ).formatFullDate(selection.day);
        return _List(
          count: plan == null ? 6 : activities.length + 9,
          item: (context, index) {
            if (index == 0) {
              return _Heading(
                'Private lesson plan',
                '$timetable\n$displayDay (school date)',
              );
            }
            if (index == 1) {
              return Text(
                'Scheduled wall time: ${period.startsAt} to ${period.endsAt} · School zone: ${result.schoolTimezone}',
              );
            }
            if (index == 2) {
              return const Text(
                'Planning record only. It does not show that teaching occurred or change attendance.',
              );
            }
            if (index == 3) {
              return result.closed
                  ? const Text(
                      'The school calendar marks this occurrence as closed.',
                    )
                  : const SizedBox.shrink();
            }
            if (index == 4) {
              return Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton(
                    onPressed: first,
                    child: const Text('Refresh exact plan'),
                  ),
                  OutlinedButton(
                    onPressed: _changeDate,
                    child: const Text('Change school date'),
                  ),
                ],
              );
            }
            if (plan == null) {
              return const Text(
                'No saved lesson plan is available for this exact occurrence.',
              );
            }
            if (index == 5) {
              return Text('Planned with time zone: ${plan.plannedTimezone}');
            }
            if (index == 6) {
              return _PlanTextCard('Objective', plan.objective);
            }
            if (index == 7) {
              return Semantics(
                header: true,
                child: const Text('Planned activities'),
              );
            }
            if (index == activities.length + 8) {
              final wrap = plan.wrapUp;
              return wrap == null
                  ? const SizedBox.shrink()
                  : _PlanTextCard('Wrap-up', wrap);
            }
            final n = index - 7;
            return Card(
              child: ListTile(title: Text('$n. ${activities[index - 8]}')),
            );
          },
        );
      },
    );
  }
}

class _PlanTextCard extends StatelessWidget {
  const _PlanTextCard(this.label, this.text);
  final String label;
  final String text;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Semantics(header: true, child: Text(label)),
          Text(text),
        ],
      ),
    ),
  );
}
