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
  final _staffMonthInput = TextEditingController();
  bool _staffRegister = false;
  SchoolCalendarRange? _staffMonth;
  bool _staffMonthInvalid = false;
  SchoolCalendarRange? _range;
  PublishedCalendarEvent? _registrationEvent;
  PublishedCalendarEvent? _capacityEvent;
  ({SchoolCalendarCursor after, int page})? _eventReturn;
  final _registration = GlobalKey<_EventRegistrationViewState>();
  String? _invalidRange;

  bool _returnToRange() {
    if (_staffRegister) {
      setState(() {
        if (_staffMonth != null) {
          _staffMonth = null;
        } else {
          _staffRegister = false;
          _staffMonthInput.clear();
          _staffMonthInvalid = false;
        }
      });
      return true;
    }
    if (_capacityEvent != null) {
      setState(() => _capacityEvent = null);
      return true;
    }
    if (_registrationEvent != null) {
      if (_registration.currentState?._back() ?? false) return true;
      setState(() => _registrationEvent = null);
      return true;
    }
    if (_range == null) return false;
    setState(() {
      _range = null;
      _eventReturn = null;
    });
    return true;
  }

  void _open([SchoolCalendarWindow? window]) {
    if (!mounted || _range != null) return;
    final session = widget.runtime.session;
    if (session.protectedReadsSuspended ||
        session.phase != SessionPhase.signedIn) {
      return;
    }
    final range = window == null
        ? SchoolCalendarRange.tryParse(_start.text, _end.text)
        : SchoolCalendarRange.tryFromAnchor(_start.text, window);
    if (range == null) {
      setState(() {
        _invalidRange = window == null
            ? 'Enter real dates in YYYY-MM-DD format, in order and no more than 366 days apart.'
            : 'Enter a valid Start date in YYYY-MM-DD format for this view.';
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _invalidRange = null;
      _range = range;
      _eventReturn = null;
    });
  }

  @override
  void didUpdateWidget(covariant _SchoolCalendarView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.school, widget.school) ||
        !identical(oldWidget.runtime, widget.runtime)) {
      if (_capacityEvent != null) _eventReturn = null;
      _capacityEvent = null;
      _staffRegister = false;
      _staffMonth = null;
      _staffMonthInvalid = false;
      _staffMonthInput.clear();
    }
  }

  @override
  void dispose() {
    _start.dispose();
    _end.dispose();
    _staffMonthInput.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_staffRegister && widget.school.canReadStaffCalendarRegister) {
      return _buildStaffRegister(context);
    }
    if (_capacityEvent case final event?) {
      final school = widget.school;
      final runtime = widget.runtime;
      return _WorkspacePager<PublishedEventCapacitySummary, Never>(
        key: ObjectKey(event),
        load: (_, cancel) => runtime.directory.publishedEventCapacity(
          school,
          event,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'This event’s capacity could not be verified',
        content: (data, _, refresh, _) {
          final local = MaterialLocalizations.of(context);
          final items = [
            _Heading('Published event capacity', event.title),
            Text(
              'Event starts ${local.formatFullDate(event.startsOn)} (school date).',
            ),
            Text(
              'Checked on ${local.formatFullDate(data.checkedSchoolDay)} (school date).',
            ),
            if (data.seats == null)
              const Text(
                'No registration capacity is configured for this event.',
              )
            else ...[
              Text('Configured capacity: ${data.seats}'),
              Text('Registered seats: ${data.reserved}'),
              Text(
                data.enabled
                    ? 'Registration settings are enabled.'
                    : 'Registration settings are disabled.',
              ),
              Text(
                'Configured dates: ${_labelDateRange(context, data.opensOn!, data.closesOn!)}.',
              ),
            ],
            OutlinedButton(
              onPressed: refresh,
              child: const Text('Check this capacity again'),
            ),
            OutlinedButton(
              onPressed: _returnToRange,
              child: const Text('Back to the published calendar'),
            ),
          ];
          return _List(count: items.length, item: (_, index) => items[index]);
        },
      );
    }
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
                  if (widget.school.canReadStaffCalendarRegister)
                    OutlinedButton(
                      onPressed: () => setState(() => _staffRegister = true),
                      child: const Text('Staff calendar register'),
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
                  const Text(
                    'Or use just the Start date to open a shorter view of the published calendar.',
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      OutlinedButton(
                        onPressed: () => _open(SchoolCalendarWindow.day),
                        child: const Text('Show this day'),
                      ),
                      OutlinedButton(
                        onPressed: () => _open(SchoolCalendarWindow.sevenDays),
                        child: const Text('Show 7 days from start'),
                      ),
                      OutlinedButton(
                        onPressed: () => _open(SchoolCalendarWindow.month),
                        child: const Text('Show this month'),
                      ),
                    ],
                  ),
                ],
              ),
      );
    }
    final runtime = widget.runtime;
    final school = widget.school;
    return _WorkspacePager<SchoolCalendarPage, SchoolCalendarCursor>(
      initialPosition: _eventReturn,
      load: (after, cancel) => runtime.directory.myCalendar(
        school,
        range,
        after: after,
        cancel: cancel,
        includeOwnSchoolWideClosureCheck: true,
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
            closureCheck: data.canCheckOwnSchoolWideClosure(event)
                ? _OwnSchoolWideClosureCheck(
                    key: _OwnSchoolWideClosureKey(event),
                    school: school,
                    runtime: runtime,
                    range: range,
                    page: data,
                    event: event,
                  )
                : null,
            linkedClosureCheck: data.canChooseLinkedClosureChild(event)
                ? _LinkedClosureCheck(
                    key: _LinkedClosureKey(event),
                    school: school,
                    runtime: runtime,
                    range: range,
                    page: data,
                    event: event,
                  )
                : null,
            openCapacity:
                event.kind == PublishedCalendarKind.event &&
                    school.canReadStaffEventCapacity
                ? () => setState(() {
                    _capacityEvent = event;
                    final after = event.sourcePageCursor;
                    _eventReturn = after == null
                        ? null
                        : (after: after, page: page);
                  })
                : null,
            openRegistration: event.kind == PublishedCalendarKind.event
                ? () => setState(() {
                    _registrationEvent = event;
                    final after = event.sourcePageCursor;
                    _eventReturn = after == null
                        ? null
                        : (after: after, page: page);
                  })
                : null,
          );
        },
      ),
    );
  }

  void _openStaffMonth() {
    if (!_staffRegister ||
        _staffMonth != null ||
        !widget.school.canReadStaffCalendarRegister ||
        widget.runtime.session.phase != SessionPhase.signedIn ||
        widget.runtime.session.protectedReadsSuspended) {
      return;
    }
    final value = _staffMonthInput.text.trim();
    final range = RegExp(r'^[0-9]{4}-[0-9]{2}$').stringMatch(value) == value
        ? SchoolCalendarRange.tryFromAnchor(
            '$value-01',
            SchoolCalendarWindow.month,
          )
        : null;
    if (range == null || range.from.year < 1900) {
      setState(() => _staffMonthInvalid = true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _staffMonth = range;
      _staffMonthInvalid = false;
    });
  }

  Widget _buildStaffRegister(BuildContext context) {
    final month = _staffMonth;
    final school = widget.school;
    final runtime = widget.runtime;
    if (month == null) {
      return _List(
        count: 5,
        item: (_, index) => switch (index) {
          0 => _Heading('Staff calendar register', school.displayName),
          1 => const Text(
            'Read staff event and closure dates for one school month. '
            'Nothing is published or changed here.',
          ),
          2 => TextField(
            controller: _staffMonthInput,
            decoration: InputDecoration(
              labelText: 'School month (YYYY-MM)',
              errorText: _staffMonthInvalid
                  ? 'Enter a valid school month.'
                  : null,
            ),
          ),
          3 => FilledButton(
            onPressed: _openStaffMonth,
            child: const Text('Show staff calendar month'),
          ),
          _ => TextButton(
            onPressed: _returnToRange,
            child: const Text('Back to published calendar options'),
          ),
        },
      );
    }
    return _WorkspacePager<
      StaffCalendarRegisterPage,
      StaffCalendarRegisterCursor
    >(
      key: ValueKey(month),
      load: (after, cancel) => runtime.directory.staffCalendarMonth(
        school,
        month,
        after: after,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Staff calendar month could not be verified',
      content: (data, page, first, next) => _List(
        count: data.events.length + 4,
        item: (context, index) {
          if (index == 0) {
            return _Heading(
              'Staff calendar register',
              _labelDateRange(context, month.from, month.to),
            );
          }
          if (index == 1) {
            return TextButton(
              onPressed: _returnToRange,
              child: const Text('Choose another school month'),
            );
          }
          if (index == 2) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh staff calendar month',
            );
          }
          if (index == data.events.length + 3) {
            return _WorkspacePageEnd(
              page: page,
              empty: data.events.isEmpty
                  ? 'No staff calendar entries were found on this page.'
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          }
          final entry = data.events[index - 3];
          return ListTile(
            title: Text(entry.title),
            subtitle: Text(
              '${entry.kind.label} · ${entry.state.label}\n'
              '${_labelDateRange(context, entry.startsOn, entry.endsOn)}',
            ),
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

// Both checks can be siblings for one school-wide event. Keep separate key
// types while resetting each check when its exact event instance changes.
class _OwnSchoolWideClosureKey extends ObjectKey {
  const _OwnSchoolWideClosureKey(PublishedCalendarEvent super.value);
}

class _LinkedClosureKey extends ObjectKey {
  const _LinkedClosureKey(PublishedCalendarEvent super.value);
}

class _CalendarEventCard extends StatelessWidget {
  const _CalendarEventCard(
    this.event, {
    this.openRegistration,
    this.openCapacity,
    this.closureCheck,
    this.linkedClosureCheck,
  });
  final PublishedCalendarEvent event;
  final VoidCallback? openRegistration;
  final VoidCallback? openCapacity;
  final Widget? closureCheck;
  final Widget? linkedClosureCheck;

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
            if (openCapacity case final open?)
              OutlinedButton(
                onPressed: open,
                child: const Text('Check event capacity'),
              ),
            ?closureCheck,
            ?linkedClosureCheck,
          ],
        ),
      ),
    );
  }
}

class _OwnSchoolWideClosureCheck extends StatefulWidget {
  const _OwnSchoolWideClosureCheck({
    required this.school,
    required this.runtime,
    required this.range,
    required this.page,
    required this.event,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final SchoolCalendarRange range;
  final SchoolCalendarPage page;
  final PublishedCalendarEvent event;

  @override
  State<_OwnSchoolWideClosureCheck> createState() =>
      _OwnSchoolWideClosureCheckState();
}

class _OwnSchoolWideClosureCheckState
    extends State<_OwnSchoolWideClosureCheck> {
  CancelToken? _pending;
  bool? _verified;
  late final WorkspaceSession _session;
  late final int _generation;
  late final int _epoch;

  @override
  void initState() {
    super.initState();
    _session = widget.runtime.session;
    _generation = _session.generation;
    _epoch = _session.protectedReadEpoch;
  }

  bool get _current =>
      identical(_session, widget.runtime.session) &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch &&
      !_session.protectedReadsSuspended &&
      widget.page.canCheckOwnSchoolWideClosure(widget.event);

  @override
  void dispose() {
    _pending?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    if (_pending != null || !_current) return;
    final token = CancelToken();
    setState(() {
      _pending = token;
      _verified = null;
    });

    bool verified;
    try {
      await widget.runtime.directory.checkOwnSchoolWideClosure(
        widget.school,
        widget.range,
        widget.page,
        widget.event,
        cancel: token,
      );
      verified = true;
    } on DirectoryFailure {
      verified = false;
    }
    if (!mounted || !identical(_pending, token)) return;
    setState(() {
      _pending = null;
      _verified = _current ? verified && !token.isCancelled : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final result = _verified;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton(
          onPressed: _pending == null ? _check : null,
          child: Text(
            _pending != null
                ? 'Checking closure…'
                : result == null
                ? 'Check this closure'
                : 'Check this closure again',
          ),
        ),
        if (result != null)
          Semantics(
            liveRegion: true,
            child: Text(
              result
                  ? 'The school-wide closure is still recorded for the dates shown.'
                  : 'Could not verify this closure. This does not mean school is open.',
            ),
          ),
      ],
    );
  }
}

class _LinkedClosureCheck extends StatefulWidget {
  const _LinkedClosureCheck({
    required this.school,
    required this.runtime,
    required this.range,
    required this.page,
    required this.event,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final SchoolCalendarRange range;
  final SchoolCalendarPage page;
  final PublishedCalendarEvent event;

  @override
  State<_LinkedClosureCheck> createState() => _LinkedClosureCheckState();
}

class _LinkedClosureCheckState extends State<_LinkedClosureCheck> {
  bool _expanded = false;
  bool? _verified;
  CancelToken? _pending;
  late final WorkspaceSession _session;
  late final int _account;
  late final int _foreground;

  @override
  void initState() {
    super.initState();
    _session = widget.runtime.session;
    _account = _session.generation;
    _foreground = _session.protectedReadEpoch;
  }

  bool get _current =>
      identical(_session, widget.runtime.session) &&
      _account == _session.generation &&
      _foreground == _session.protectedReadEpoch &&
      !_session.protectedReadsSuspended &&
      widget.page.canChooseLinkedClosureChild(widget.event);

  void _toggle() => setState(() {
    _pending?.cancel();
    _pending = null;
    _verified = null;
    _expanded = !_expanded;
  });

  @override
  void dispose() {
    _pending?.cancel();
    super.dispose();
  }

  Future<void> _verify(
    LinkedClosureChildrenPage selection,
    LinkedChild child,
  ) async {
    if (!_current || !_expanded || _pending != null) return;
    final token = CancelToken();
    setState(() {
      _verified = null;
      _pending = token;
    });
    bool verified;
    try {
      verified = await widget.runtime.directory.checkLinkedCalendarClosure(
        widget.school,
        widget.range,
        widget.page,
        widget.event,
        selection,
        child,
        cancel: token,
      );
    } on DirectoryFailure {
      verified = false;
    }
    if (!mounted || !identical(_pending, token)) return;
    setState(() {
      _pending = null;
      _verified = _current && !token.isCancelled ? verified : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton(
          onPressed: _toggle,
          child: Text(
            _expanded ? 'Close linked-child check' : 'Check for a linked child',
          ),
        ),
        if (_expanded)
          _WorkspacePager<LinkedClosureChildrenPage, LinkedChildCursor>(
            keepPositionOnRefresh: true,
            load: (after, cancel) =>
                widget.runtime.directory.linkedClosureChildren(
                  widget.school,
                  widget.range,
                  widget.page,
                  widget.event,
                  after: after,
                  cancel: cancel,
                ),
            signOut: widget.runtime.session.signOut,
            errorTitle: 'Linked children could not be verified',
            content: (data, page, refresh, next) {
              if (_pending != null) {
                return Semantics(
                  liveRegion: true,
                  child: const Text(
                    'Checking this closure for the selected child…',
                  ),
                );
              }
              if (_verified case final result?) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        result
                            ? 'This closure is still recorded for the selected child and the dates shown.'
                            : 'Could not verify this closure for the selected child. This does not mean school is open.',
                      ),
                    ),
                    OutlinedButton(
                      onPressed: () {
                        setState(() => _verified = null);
                        refresh();
                      },
                      child: const Text('Choose a linked child again'),
                    ),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Choose the child whose closure you want to check.',
                  ),
                  for (final child in data.children)
                    TextButton(
                      onPressed: () => _verify(data, child),
                      child: Text(child.displayName),
                    ),
                  _WorkspacePageEnd(
                    page: page,
                    empty: data.children.isEmpty
                        ? 'No linked children on this page.'
                        : null,
                    onNext: data.next == null ? null : () => next(data.next!),
                  ),
                ],
              );
            },
          ),
      ],
    );
  }
}
