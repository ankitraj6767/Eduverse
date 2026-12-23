part of 'workspace_screen.dart';

class _AssignedLessonPlanView extends StatefulWidget {
  const _AssignedLessonPlanView({
    super.key,
    required this.school,
    required this.assigned,
    required this.term,
    required this.period,
    required this.runtime,
    required this.prefill,
  });

  final SchoolMembership school;
  final AssignedClass assigned;
  final AssignedTimetableTerm term;
  final TimetablePeriod period;
  final WorkspaceRuntime runtime;
  final AssignedLessonDate? prefill;

  @override
  State<_AssignedLessonPlanView> createState() =>
      _AssignedLessonPlanViewState();
}

class _AssignedLessonPlanViewState extends State<_AssignedLessonPlanView> {
  final _date = TextEditingController();
  final _reviewFocus = FocusNode();
  AssignedLessonDate? _selection;
  AssignedLessonRead? _objectivesPlan;
  bool _showDraftAuthor = false;
  DateTime? _browsedDate;
  bool _invalid = false;
  int? _browseOffset;
  static const _datesPerPage = 8;

  String get _weekday => _weekdays[widget.period.weekday - 1];

  @override
  void initState() {
    super.initState();
    _prefillDate();
  }

  void _prefillDate() {
    final prefill = widget.prefill;
    if (prefill != null &&
        identical(prefill.term, widget.term) &&
        identical(prefill.period, widget.period)) {
      // Navigation only. The existing explicit review is the first read.
      _date.text = prefill.day.toIso8601String().split('T').first;
    }
  }

  bool _back() {
    if (_showDraftAuthor) {
      _backFromDraftAuthor();
      return true;
    }
    if (_objectivesPlan != null) {
      _backFromObjectives();
      return true;
    }
    if (_selection == null) return false;
    _changeDate();
    return true;
  }

  void _backFromDraftAuthor() => setState(() => _showDraftAuthor = false);

  void _backFromObjectives() => setState(() => _objectivesPlan = null);

  void _changeDate() => setState(() {
    _showDraftAuthor = false;
    _objectivesPlan = null;
    _selection = null;
    _browsedDate = null;
    _invalid = false;
    _browseOffset = null;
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
      _browsedDate = null;
      _invalid = false;
      _browseOffset = null;
    });
  }

  @override
  void didUpdateWidget(covariant _AssignedLessonPlanView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.runtime, widget.runtime) ||
        !identical(oldWidget.assigned, widget.assigned) ||
        !identical(oldWidget.school, widget.school) ||
        !identical(oldWidget.term, widget.term) ||
        !identical(oldWidget.period, widget.period) ||
        !identical(oldWidget.prefill, widget.prefill)) {
      _showDraftAuthor = false;
    }
    if (!identical(oldWidget.runtime, widget.runtime) ||
        !identical(oldWidget.assigned, widget.assigned) ||
        !identical(oldWidget.school, widget.school)) {
      _objectivesPlan = null;
    }
    if (oldWidget.term != widget.term ||
        oldWidget.period != widget.period ||
        oldWidget.school.id != widget.school.id ||
        oldWidget.prefill != widget.prefill) {
      _date.clear();
      _prefillDate();
      _selection = null;
      _objectivesPlan = null;
      _browsedDate = null;
      _invalid = false;
      _browseOffset = null;
    }
  }

  void _chooseMatchingDate(DateTime day) {
    final term = widget.term;
    final period = widget.period;
    final runtime = widget.runtime;
    final school = widget.school.id;
    final value = day.toIso8601String().split('T').first;
    _date.text = value;
    setState(() {
      _invalid = false;
      _browsedDate = day;
      _browseOffset = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _selection != null ||
          _browsedDate != day ||
          _date.text != value ||
          widget.school.id != school ||
          !identical(widget.term, term) ||
          !identical(widget.period, period) ||
          !identical(widget.runtime, runtime)) {
        return;
      }
      final target = _reviewFocus.context;
      if (target == null) return;
      _reviewFocus.requestFocus();
      Scrollable.ensureVisible(target, alignment: 0.5);
    });
  }

  Widget _browseMatchingDates(BuildContext context, AssignedLessonDays days) {
    final offset = _browseOffset;
    if (offset == null) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton(
          onPressed: () {
            final current = AssignedLessonDate.review(
              widget.term,
              widget.period,
              _date.text,
            );
            final index = current == null ? 0 : days.indexOf(current.day) ?? 0;
            FocusScope.of(context).unfocus();
            setState(
              () => _browseOffset = index ~/ _datesPerPage * _datesPerPage,
            );
          },
          child: const Text('Browse matching school dates'),
        ),
      );
    }
    final next = offset + _datesPerPage;
    final end = next < days.length ? next : days.length;
    final labels = MaterialLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            'Matching dates ${offset + 1} to $end of ${days.length}.',
          ),
        ),
        const Text('Choosing a date only fills the field above.'),
        for (var i = offset; i < end; i++)
          TextButton(
            onPressed: () => _chooseMatchingDate(days.at(i)),
            child: Text('Use ${labels.formatFullDate(days.at(i))}'),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            if (offset > 0)
              TextButton(
                onPressed: () =>
                    setState(() => _browseOffset = offset - _datesPerPage),
                child: const Text('Earlier matching dates'),
              ),
            if (end < days.length)
              TextButton(
                onPressed: () => setState(() => _browseOffset = end),
                child: const Text('Later matching dates'),
              ),
            TextButton(
              onPressed: () => setState(() => _browseOffset = null),
              child: const Text('Close date choices'),
            ),
          ],
        ),
      ],
    );
  }

  @override
  void dispose() {
    _reviewFocus.dispose();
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
      final days = AssignedLessonDate.matchingDays(term, period);
      final browsedDate = _browsedDate;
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
            onChanged: (_) {
              if (_browsedDate != null) setState(() => _browsedDate = null);
            },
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
          _ => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (browsedDate != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    'Selected school date: ${MaterialLocalizations.of(context).formatFullDate(browsedDate)}.',
                  ),
                ),
              FilledButton(
                focusNode: _reviewFocus,
                onPressed: days == null ? null : _reviewDate,
                child: const Text('View the exact dated plan'),
              ),
              if (days == null)
                Text('No $_weekday school dates fall within this term.')
              else
                _browseMatchingDates(context, days),
            ],
          ),
        },
      );
    }
    if (_showDraftAuthor) {
      return _AssignedLessonDraftAuthorView(
        school: widget.school,
        assigned: widget.assigned,
        selection: selection,
        runtime: widget.runtime,
        onBack: _backFromDraftAuthor,
      );
    }
    final opened = _objectivesPlan;
    if (opened != null) {
      final day = MaterialLocalizations.of(
        context,
      ).formatFullDate(selection.day);
      return _WorkspacePager<
        ({PublishedCurriculumObjectives? snapshot}),
        Never
      >(
        key: const ValueKey('assigned-lesson-published-objectives'),
        load: (_, cancel) async => (
          snapshot: await widget.runtime.directory
              .assignedLessonPublishedObjectives(
                widget.school,
                widget.assigned,
                selection,
                opened,
                cancel: cancel,
              ),
        ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'These published objectives could not be verified',
        content: (result, _, refresh, _) {
          final lines = result.snapshot?.text ?? const <String>[];
          final items = [
            _Heading('Published curriculum objectives', timetable),
            Text('Selected lesson-plan date: $day (school date).'),
            const Text(
              'Current published objectives for this class, term and subject. This does not show what was taught on the selected date.',
            ),
            if (result.snapshot == null)
              const Text(
                'No published objectives could be verified for this exact scope.',
              ),
            for (final (index, objective) in lines.indexed)
              _PlanTextCard('Objective ${index + 1}', objective),
            OutlinedButton(
              onPressed: refresh,
              child: const Text('Recheck published objectives'),
            ),
            OutlinedButton(
              onPressed: _backFromObjectives,
              child: const Text('Back to this lesson plan'),
            ),
          ];
          return _List(count: items.length, item: (_, index) => items[index]);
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
                  if (!result.closed && widget.school.canReadAssignedLessonPlans)
                    OutlinedButton(
                      onPressed: () => setState(() => _showDraftAuthor = true),
                      child: const Text('Review original assigned draft authority'),
                    ),
                  if (plan != null &&
                      !result.closed &&
                      widget.school.canReadCurriculumObjectives)
                    OutlinedButton(
                      onPressed: () => setState(() => _objectivesPlan = result),
                      child: const Text(
                        'Review published curriculum objectives',
                      ),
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
