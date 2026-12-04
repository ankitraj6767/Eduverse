part of 'workspace_screen.dart';

class _SchoolCalendarView extends StatefulWidget {
  const _SchoolCalendarView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_SchoolCalendarView> createState() => _SchoolCalendarViewState();
}

class _SchoolCalendarViewState extends State<_SchoolCalendarView> {
  final _start = TextEditingController();
  final _end = TextEditingController();
  SchoolCalendarRange? _range;
  PublishedCalendarEvent? _registrationEvent;
  ({SchoolCalendarCursor after, int page})? _registrationReturn;
  final _registration = GlobalKey<_EventRegistrationViewState>();
  String? _invalidRange;

  bool _returnToRange() {
    if (_registrationEvent != null) {
      if (_registration.currentState?._back() ?? false) return true;
      setState(() => _registrationEvent = null);
      return true;
    }
    if (_range == null) return false;
    setState(() {
      _range = null;
      _registrationReturn = null;
    });
    return true;
  }

  void _open() {
    final range = SchoolCalendarRange.tryParse(_start.text, _end.text);
    if (range == null) {
      setState(() {
        _invalidRange =
            'Enter real dates in YYYY-MM-DD format, in order and no more than 366 days apart.';
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _invalidRange = null;
      _range = range;
      _registrationReturn = null;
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
    if (_registrationEvent case final event?) {
      return _EventRegistrationView(
        key: _registration,
        school: widget.school,
        runtime: widget.runtime,
        event: event,
      );
    }
    final range = _range;
    if (range == null) {
      return _List(
        count: 2,
        item: (_, index) => index == 0
            ? _Heading('School calendar', widget.school.displayName)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 14,
                children: [
                  const Text(
                    'Enter the school calendar dates you want to see. Dates can be up to 366 days apart.',
                  ),
                  _dateField(_start, 'Start date'),
                  _dateField(_end, 'End date', last: true),
                  if (_invalidRange case final message?)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        message,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  FilledButton(
                    onPressed: _open,
                    child: const Text('Show published calendar'),
                  ),
                ],
              ),
      );
    }
    final runtime = widget.runtime;
    final school = widget.school;
    return _WorkspacePager<SchoolCalendarPage, SchoolCalendarCursor>(
      initialPosition: _registrationReturn,
      load: (after, cancel) => runtime.directory.myCalendar(
        school,
        range,
        after: after,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'School calendar could not be loaded',
      content: (data, page, first, next) => _List(
        count: data.events.length + 5,
        item: (context, index) {
          if (index == 0) {
            return _Heading(
              'School calendar',
              '${school.displayName} · Published schedule',
            );
          }
          if (index == 1) {
            return Semantics(
              liveRegion: true,
              child: Text(
                '${_labelDateRange(context, range.from, range.to)}\n'
                'School calendar dates. Each page is sorted by start date.',
              ),
            );
          }
          if (index == 2) {
            return Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                onPressed: _returnToRange,
                child: const Text('Change date range'),
              ),
            );
          }
          if (index == 3) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh calendar',
            );
          }
          if (index == data.events.length + 4) {
            return _WorkspacePageEnd(
              page: page,
              empty: data.events.isEmpty
                  ? (page == 1
                        ? 'No published calendar dates are shared in this range.'
                        : 'No more published calendar dates were found.')
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          }
          final event = data.events[index - 4];
          return _CalendarEventCard(
            event,
            openRegistration: event.kind == PublishedCalendarKind.event
                ? () => setState(() {
                    _registrationEvent = event;
                    final after = event.sourcePageCursor;
                    _registrationReturn = after == null
                        ? null
                        : (after: after, page: page);
                  })
                : null,
          );
        },
      ),
    );
  }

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

String _labelDateRange(BuildContext context, DateTime from, DateTime to) {
  final formatter = MaterialLocalizations.of(context);
  final start = formatter.formatFullDate(from);
  return from == to ? start : '$start to ${formatter.formatFullDate(to)}';
}

class _CalendarEventCard extends StatelessWidget {
  const _CalendarEventCard(this.event, {this.openRegistration});
  final PublishedCalendarEvent event;
  final VoidCallback? openRegistration;

  @override
  Widget build(BuildContext context) {
    final classLabel = event.classLabel;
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
                event.title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Text(event.kind.label),
            Text(_labelDateRange(context, event.startsOn, event.endsOn)),
            Text(
              classLabel == null
                  ? 'School-wide'
                  : '$classLabel · Section ${event.section}',
            ),
            if (openRegistration case final open?)
              OutlinedButton(
                onPressed: open,
                child: const Text('View event registration'),
              ),
          ],
        ),
      ),
    );
  }
}
