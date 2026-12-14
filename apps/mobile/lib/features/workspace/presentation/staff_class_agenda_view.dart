part of 'workspace_screen.dart';

class _StaffClassAgendaView extends StatefulWidget {
  const _StaffClassAgendaView({
    super.key,
    required this.access,
    required this.school,
    required this.runtime,
  });

  final StaffClassAgendaAccess access;
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffClassAgendaView> createState() => _StaffClassAgendaViewState();
}

class _StaffClassAgendaViewState extends State<_StaffClassAgendaView> {
  final _from = TextEditingController();
  final _to = TextEditingController();
  StaffClassAgendaRange? _range;
  bool _invalid = false;
  bool _week = false;

  bool _back() {
    if (_range == null) return false;
    _clearResult();
    return true;
  }

  void _clearResult() => setState(() {
    _range = null;
    _invalid = false;
    _week = false;
  });

  void _review({bool week = false}) {
    final range = week
        ? StaffClassAgendaRange.reviewWeek(widget.access, _from.text)
        : StaffClassAgendaRange.review(widget.access, _from.text, _to.text);
    if (range != null) FocusScope.of(context).unfocus();
    setState(() {
      _range = range;
      _invalid = range == null;
      _week = week;
    });
  }

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    _range = null;
    super.dispose();
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    required bool last,
  }) => TextField(
    controller: controller,
    maxLength: 10,
    decoration: InputDecoration(labelText: label, hintText: 'YYYY-MM-DD'),
    keyboardType: TextInputType.datetime,
    textInputAction: last ? TextInputAction.done : TextInputAction.next,
    onSubmitted: last ? (_) => _review() : null,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: null,
  );

  @override
  Widget build(BuildContext context) {
    final access = widget.access;
    final range = _range;
    final scope =
        '${access.classLabel} · Section: ${access.section} · ${access.yearLabel}';
    if (range == null) {
      return _List(
        count: 7,
        item: (_, i) => switch (i) {
          0 => _Heading('Class agenda', scope),
          1 => Text(
            'Choose 1 to 31 school dates, within '
            '${_labelDateRange(context, access.startsOn, access.endsOn)}.',
          ),
          2 => _field(_from, 'From school date', last: false),
          3 => _field(_to, 'To school date', last: true),
          4 =>
            _invalid
                ? Semantics(
                    liveRegion: true,
                    child: Text(
                      _week
                          ? 'Choose a valid start date with seven school dates inside this academic year.'
                          : 'Enter a valid YYYY-MM-DD range of up to 31 days within this academic year.',
                    ),
                  )
                : const SizedBox.shrink(),
          5 => FilledButton(
            onPressed: _review,
            child: const Text('View exact class agenda'),
          ),
          _ => OutlinedButton(
            onPressed: () => _review(week: true),
            child: const Text('View 7 days from start date'),
          ),
        },
      );
    }
    return _WorkspacePager<StaffClassAgenda, Never>(
      load: (_, cancel) => widget.runtime.directory.staffClassAgenda(
        widget.school,
        range,
        cancel: cancel,
      ),
      signOut: widget.runtime.session.signOut,
      errorTitle: 'The exact class agenda could not be verified',
      content: (result, page, refresh, _) {
        final calendar = result.calendar;
        final exams = result.exams;
        final local = MaterialLocalizations.of(context);
        final rows = <Widget Function()>[
          () => _Heading(
            _week ? 'Published class agenda by day' : 'Published class agenda',
            '$scope\n${_labelDateRange(context, range.from, range.to)} (school dates)',
          ),
          () => Text('School time zone: ${result.timezone}'),
          () => Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton(
                onPressed: refresh,
                child: const Text('Refresh exact class agenda'),
              ),
              OutlinedButton(
                onPressed: _clearResult,
                child: const Text('Change school date range'),
              ),
            ],
          ),
          if (_week)
            ..._weekRows(context, range, result)
          else ...[
            () => _sourceHeading('Published calendar'),
            if (calendar == null)
              () => const Text('Calendar unavailable for this class.')
            else if (calendar.items.isEmpty)
              () => const Text(
                'No published calendar entries in this date range.',
              )
            else ...[
              for (final item in calendar.items)
                () => Card(
                  child: ListTile(
                    title: Text(item.title),
                    subtitle: Text(
                      '${item.closure ? 'Closure' : 'Event'} · '
                      '${_labelDateRange(context, item.start, item.end)}',
                    ),
                  ),
                ),
              if (calendar.truncated)
                () => const Text(
                  'First 50 calendar entries shown. Narrow the date range.',
                ),
            ],
            () => _sourceHeading('Published exams'),
            if (exams == null)
              () => const Text('Exams unavailable for this class.')
            else if (exams.items.isEmpty)
              () => const Text('No published exams in this date range.')
            else ...[
              for (final item in exams.items)
                () => Card(
                  child: ListTile(
                    title: Text(item.title),
                    subtitle: Text(
                      '${local.formatMediumDate(item.day)} · '
                      '${item.startsAt} to ${item.endsAt} (school wall time)',
                    ),
                  ),
                ),
              if (exams.truncated)
                () =>
                    const Text('First 50 exams shown. Narrow the date range.'),
            ],
          ],
        ];
        return _List(count: rows.length, item: (_, i) => rows[i]());
      },
    );
  }

  Iterable<Widget Function()> _weekRows(
    BuildContext context,
    StaffClassAgendaRange range,
    StaffClassAgenda result,
  ) sync* {
    final calendar = result.calendar;
    final exams = result.exams;
    final calendarItems = calendar?.items ?? const <StaffAgendaCalendarItem>[];
    final examItems = exams?.items ?? const <StaffAgendaExamItem>[];
    final complete =
        calendar != null &&
        !calendar.truncated &&
        exams != null &&
        !exams.truncated;
    final local = MaterialLocalizations.of(context);

    yield () => _sourceHeading('Source coverage');
    if (calendar == null) {
      yield () => const Text('Calendar unavailable for this class.');
    } else if (calendar.truncated) {
      yield () =>
          const Text('First 50 calendar entries shown. Narrow the date range.');
    } else {
      yield () => const Text('Calendar checked for these dates.');
    }
    if (exams == null) {
      yield () => const Text('Exams unavailable for this class.');
    } else if (exams.truncated) {
      yield () => const Text('First 50 exams shown. Narrow the date range.');
    } else {
      yield () => const Text('Exams checked for these dates.');
    }

    final spans = calendarItems
        .where((item) => item.start != item.end)
        .toList();
    if (spans.isNotEmpty) {
      yield () => _sourceHeading('Entries spanning multiple school dates');
      for (final item in spans) {
        final start = item.start.isBefore(range.from) ? range.from : item.start;
        final end = item.end.isAfter(range.to) ? range.to : item.end;
        yield () => Card(
          child: ListTile(
            title: Text(item.title),
            subtitle: Text(
              '${item.closure ? 'Closure' : 'Event'} · '
              '${_labelDateRange(context, start, end)} in this view',
            ),
          ),
        );
      }
    }

    final lastIndex = range.to.difference(range.from).inDays;
    for (var index = 0; index <= lastIndex; index++) {
      final day = DateTime.utc(
        range.from.year,
        range.from.month,
        range.from.day + index,
      );
      final dated = calendarItems.where(
        (item) => item.start == day && item.end == day,
      );
      final timed = examItems.where((item) => item.day == day);
      final hasSpan = spans.any(
        (item) => !day.isBefore(item.start) && !day.isAfter(item.end),
      );
      yield () => _sourceHeading(local.formatFullDate(day));
      if (hasSpan) {
        yield () => const Text(
          'A multi-day calendar entry shown above spans this date.',
        );
      }
      for (final item in dated) {
        yield () => Card(
          child: ListTile(
            title: Text(item.title),
            subtitle: Text(item.closure ? 'Closure' : 'Event'),
          ),
        );
      }
      for (final item in timed) {
        yield () => Card(
          child: ListTile(
            title: Text(item.title),
            subtitle: Text(
              'Exam · ${item.startsAt} to ${item.endsAt} (school wall time)',
            ),
          ),
        );
      }
      if (!hasSpan && dated.isEmpty && timed.isEmpty) {
        yield () => Text(
          complete
              ? 'No published entries from these sources.'
              : 'No entries shown; source coverage is incomplete.',
        );
      }
    }
  }

  Widget _sourceHeading(String name) => Semantics(
    header: true,
    child: Text(name, style: Theme.of(context).textTheme.titleLarge),
  );
}
