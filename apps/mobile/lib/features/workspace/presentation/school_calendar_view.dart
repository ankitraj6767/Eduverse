part of 'workspace_screen.dart';

final calendarDraftReplacementFeatureProvider = Provider<bool>((_) =>
    const bool.fromEnvironment('EDUVERSE_CALENDAR_REVIEWED_DRAFT_REPLACEMENT', defaultValue: false));

class _SchoolCalendarView extends ConsumerStatefulWidget {
  const _SchoolCalendarView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  ConsumerState<_SchoolCalendarView> createState() => _SchoolCalendarViewState();
}

class _SchoolCalendarViewState extends ConsumerState<_SchoolCalendarView> {
  final _start = TextEditingController();
  final _end = TextEditingController();
  final _staffMonthInput = TextEditingController();
  bool _staffRegister = false;
  AccessLease? _classEventDraftLease;
  VoidCallback? _classEventDraftCleanup;
  Object? _classEventDraftOpening;
  bool _classEventDraftSchoolWide=false;
  StaffCalendarRegisterItem? _classEventPublication;
  AccessLease? _publicationEntryLease,_publicationLease;
  VoidCallback? _publicationCleanup;
  bool _draftReplacementMode = false;
  StaffCalendarRegisterItem? _draftReplacement;
  StaffCalendarRegisterItem? _staffPoint;
  SchoolCalendarRange? _staffMonth;
  bool _staffMonthInvalid = false;
  SchoolCalendarRange? _range;
  PublishedCalendarEvent? _registrationEvent;
  PublishedCalendarEvent? _capacityEvent;
  ({SchoolCalendarCursor after, int page})? _eventReturn;
  final _registration = GlobalKey<_EventRegistrationViewState>();
  String? _invalidRange;

  bool _returnToRange() {
    if (_classEventPublication!=null) {
      setState(_returnFromClassEventPublication);
      return true;
    }
    if (_classEventDraftLease!=null||_classEventDraftOpening!=null) {
      setState(_returnFromClassEventDraft);
      return true;
    }
    if (_staffPoint != null) {
      setState(() => _staffPoint = null);
      return true;
    }
    if (_draftReplacement != null) {
      setState(() => _draftReplacement = null);
      return true;
    }
    if (_staffRegister) {
      setState(() {
        if (_staffMonth != null) {
          _staffMonth = null;
        } else {
          _staffRegister = false;
          _draftReplacementMode = false;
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

  void _releaseClassEventPublicationOwner(){
    _publicationCleanup?.call();_publicationCleanup=null;
    _publicationEntryLease=null;_publicationLease=null;_classEventPublication=null;
  }
  void _returnFromClassEventPublication(){
    _releaseClassEventPublicationOwner();
    _staffPoint=null;_staffMonth=null;_staffMonthInvalid=false;_staffMonthInput.clear();
  }
  Future<StaffCalendarRegisterPage> _loadStaffPublicationPage(SchoolMembership school,WorkspaceRuntime runtime,
      SchoolCalendarRange month,bool replacementMode,StaffCalendarRegisterCursor? after,CancelToken cancel)async{
    AccessLease? lease;
    _publicationEntryLease=null;
    if(!replacementMode&&school.permissions.contains('calendar.manage')){
      try{lease=await runtime.session.access();}catch(_){
        // Existing staff read can still run; publishing requires a current lease.
      }
    }
    final page=await runtime.directory.staffCalendarMonth(school,month,after:after,
      includeDraftReplacement:replacementMode,cancel:cancel);
    if(mounted&&!cancel.isCancelled&&identical(widget.school,school)&&identical(widget.runtime,runtime)&&
        identical(_staffMonth,month)&&!replacementMode&&_classEventPublication==null&&
        lease!=null&&runtime.session.isCurrentBearer(lease)){
      _publicationEntryLease=lease;
    }
    return page;
  }
  void _openClassEventPublication(StaffCalendarRegisterItem entry,SchoolCalendarRange month){
    final school=widget.school,runtime=widget.runtime,session=runtime.session,lease=_publicationEntryLease;
    if(!mounted||!_staffRegister||!identical(_staffMonth,month)||_draftReplacementMode||_draftReplacement!=null||
        _staffPoint!=null||_classEventDraftLease!=null||_classEventPublication!=null||
        !runtime.directory.canReviewClassCalendarEventPublication(school,entry)){return;}
    if(lease==null||!session.isCurrentBearer(lease)){
      setState(_returnFromClassEventPublication);return;
    }
    try{
      _publicationLease=lease;
      _publicationCleanup=session.registerAccessCleanup(lease,(){
        if(mounted&&identical(_publicationLease,lease)){setState(_returnFromClassEventPublication);}
      });
      setState(()=>_classEventPublication=entry);
    }on NoWorkspaceSession{setState(_returnFromClassEventPublication);}
  }

  void _releaseClassEventDraftOwner(){
    _classEventDraftCleanup?.call();_classEventDraftCleanup=null;
    _classEventDraftLease=null;_classEventDraftOpening=null;_classEventDraftSchoolWide=false;
  }
  void _returnFromClassEventDraft(){
    _releaseClassEventDraftOwner();
    // This entry comes only from the unqueried staff register picker.
    // Never retain or automatically reopen a calendar month after creation.
    _staffMonth=null;_staffMonthInvalid=false;_staffMonthInput.clear();
  }
  Future<void> _openClassEventDraft({bool schoolWide=false})async{
    final school=widget.school,runtime=widget.runtime,session=widget.runtime.session;
    final generation=session.generation,epoch=session.protectedReadEpoch;
    bool current()=>mounted&&identical(widget.school,school)&&identical(widget.runtime,runtime)&&
      _staffRegister&&_staffMonth==null&&!_draftReplacementMode&&_draftReplacement==null&&_staffPoint==null&&
      _classEventDraftLease==null&&school.canReviewClassCalendarEventDraft&&
      session.phase==SessionPhase.signedIn&&!session.protectedReadsSuspended&&
      session.generation==generation&&session.protectedReadEpoch==epoch;
    if(!current()||_classEventDraftOpening!=null){return;}
    final opening=Object();
    setState(()=>_classEventDraftOpening=opening);
    try{
      final lease=await session.access();
      if(!mounted||!identical(_classEventDraftOpening,opening)){return;}
      if(!current()||!session.isCurrentBearer(lease)){
        setState(_releaseClassEventDraftOwner);return;
      }
      _classEventDraftLease=lease;_classEventDraftSchoolWide=schoolWide;
      _classEventDraftCleanup=session.registerAccessCleanup(lease,(){
        if(mounted&&identical(_classEventDraftLease,lease)){
          setState(_returnFromClassEventDraft);
        }
      });
      setState(()=>_classEventDraftOpening=null);
    }catch(_){
      if(mounted&&identical(_classEventDraftOpening,opening)){setState(_releaseClassEventDraftOwner);}
    }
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
  void initState() {
    super.initState();
    widget.runtime.session.addListener(_clearDraftReplacementOnLock);
  }
  void _clearDraftReplacementOnLock() {
    final session = widget.runtime.session;
    final point = _staffPoint;
    final publication=_publicationLease;
    if(mounted&&publication!=null&&!session.isCurrentBearer(publication)){
      setState(_returnFromClassEventPublication);
    }
    final creation=_classEventDraftLease;
    if(mounted&&creation!=null&&!session.isCurrentBearer(creation)){
      setState(_returnFromClassEventDraft);
    }
    if (mounted && point != null &&
        !widget.runtime.directory.canCheckStaffCalendarEvent(widget.school,point)) {
      setState(() {
        _staffPoint = null;
        _staffMonth = null;
      });
    }
    if ((_draftReplacement != null || _draftReplacementMode) &&
        (session.phase != SessionPhase.signedIn || session.protectedReadsSuspended)) {
      setState(() {
        _draftReplacement = null;
        _draftReplacementMode = false;
        _staffMonth = null;
      });
    }
  }
  @override
  void didUpdateWidget(covariant _SchoolCalendarView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.runtime, widget.runtime)) {
      oldWidget.runtime.session.removeListener(_clearDraftReplacementOnLock);
      widget.runtime.session.addListener(_clearDraftReplacementOnLock);
    }
    if (!identical(oldWidget.school, widget.school) ||
        !identical(oldWidget.runtime, widget.runtime)) {
      if (_capacityEvent != null) _eventReturn = null;
      _capacityEvent = null;
      _releaseClassEventPublicationOwner();
      _releaseClassEventDraftOwner();
      _staffRegister = false;
      _draftReplacementMode = false;
      _draftReplacement = null;
      _staffPoint = null;
      _staffMonth = null;
      _staffMonthInvalid = false;
      _staffMonthInput.clear();
    }
  }

  @override
  void dispose() {
    widget.runtime.session.removeListener(_clearDraftReplacementOnLock);
    _releaseClassEventPublicationOwner();
    _releaseClassEventDraftOwner();
    _draftReplacement = null;
    _staffPoint = null;
    _start.dispose();
    _end.dispose();
    _staffMonthInput.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final replacementEnabled = ref.watch(calendarDraftReplacementFeatureProvider) && widget.school.permissions.contains('calendar.manage');
    final publication=_classEventPublication,publicationLease=_publicationLease;
    if(publication!=null){
      if(publicationLease==null||!widget.runtime.session.isCurrentBearer(publicationLease)){
        return ListView(padding:const EdgeInsets.all(16),children:[
          const Text('The private event publication review is no longer current.'),
          OutlinedButton(onPressed:_returnToRange,child:const Text('Return to staff calendar register')),
        ]);
      }
      return _ClassCalendarEventPublicationView(
        key:ValueKey(('class-event-publication',widget.school,widget.runtime,publication,publicationLease)),
        school:widget.school,runtime:widget.runtime,selection:publication,lease:publicationLease,onBack:_returnToRange,
      );
    }
    final creation=_classEventDraftLease;
    if(creation!=null){
      if(!widget.runtime.session.isCurrentBearer(creation)){
        return ListView(padding:const EdgeInsets.all(16),children:[
          const Text('The private calendar draft review is no longer current.'),
          OutlinedButton(onPressed:_returnToRange,child:const Text('Return to staff calendar register')),
        ]);
      }
      return _ClassCalendarEventDraftView(
        key:ValueKey(('class-event-draft',widget.school,widget.runtime,creation,_classEventDraftSchoolWide)),
        school:widget.school,runtime:widget.runtime,lease:creation,onBack:_returnToRange,schoolWide:_classEventDraftSchoolWide,
      );
    }
    if (_staffPoint case final selected?) {
      return _StaffCalendarEventPointPane(
        key:ObjectKey(selected),school:widget.school,runtime:widget.runtime,
        selection:selected,close:_returnToRange,
      );
    }
    if (replacementEnabled && _draftReplacement != null) {
      return _CalendarDraftReplacementPane(school: widget.school, runtime: widget.runtime,
          selection: _draftReplacement!, close: _returnToRange);
    }
    if (_staffRegister && widget.school.canReadStaffCalendarRegister) {
      return _buildStaffRegister(context, replacementEnabled);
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

  Widget _buildStaffRegister(BuildContext context, bool replacementEnabled) {
    final month = _staffMonth;
    final school = widget.school;
    final runtime = widget.runtime;
    final replacementMode = replacementEnabled && _draftReplacementMode;
    if (month == null) {
      return _List(
        count: replacementEnabled ? 6 : 5,
        item: (_, index) => switch (index) {
          0 => Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            _Heading('Staff calendar register', school.displayName),
            if(!replacementMode&&school.canReviewClassCalendarEventDraft)
              OutlinedButton(onPressed:_classEventDraftOpening==null?_openClassEventDraft:null,
                child:const Text('Review creation of a class event draft')),
            if(!replacementMode&&school.canReviewClassCalendarEventDraft)
              OutlinedButton(onPressed:_classEventDraftOpening==null?()=>_openClassEventDraft(schoolWide:true):null,
                child:const Text('Review creation of a school-wide event draft')),
          ]),
          1 => Text(replacementMode
            ? 'Review only a never-published class EVENT draft. Nothing changes until you explicitly confirm native review.'
            : 'Read staff event and closure dates for one school month. Nothing is published or changed here.'),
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
          4 when replacementEnabled => OutlinedButton(onPressed: () => setState(() => _draftReplacementMode = !_draftReplacementMode),
            child: Text(replacementMode ? 'Return to read-only register' : 'Review future class event draft replacements')),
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
      key: ValueKey((month, replacementMode)),
      load: (after, cancel) => _loadStaffPublicationPage(school,runtime,month,replacementMode,after,cancel),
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
          final tile = ListTile(
            title: Text(entry.title),
            subtitle: Text(
              '${entry.kind.label} · ${entry.state.label}\n'
              '${_labelDateRange(context, entry.startsOn, entry.endsOn)}',
            ),
          );
          if (!replacementMode) {
            if (!runtime.directory.canCheckStaffCalendarEvent(school,entry)) return tile;
            return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              tile,
              OutlinedButton(onPressed: () {
                if (mounted && identical(widget.school,school) && identical(widget.runtime,runtime) &&
                    identical(_staffMonth,month) && !_draftReplacementMode && _staffPoint==null &&
                    runtime.directory.canCheckStaffCalendarEvent(school,entry)) {
                  setState(() => _staffPoint = entry);
                }
              },child:const Text('Open exact staff calendar record')),
              if(runtime.directory.canReviewClassCalendarEventPublication(school,entry))
                OutlinedButton(onPressed:()=>_openClassEventPublication(entry,month),
                  child:const Text('Review publication of this class event draft')),
            ]);
          }
          if (!runtime.directory.canReviewCalendarDraftReplacement(school, entry)) return tile;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            tile,
            OutlinedButton(onPressed: () => setState(() => _draftReplacement = entry),
              child: const Text('Review exact class event draft replacement')),
          ]);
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

class _CalendarDraftReplacementPane extends StatefulWidget {
  const _CalendarDraftReplacementPane({required this.school, required this.runtime, required this.selection, required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StaffCalendarRegisterItem selection;
  final VoidCallback close;
  @override
  State<_CalendarDraftReplacementPane> createState() => _CalendarDraftReplacementPaneState();
}
class _CalendarDraftReplacementPaneState extends State<_CalendarDraftReplacementPane> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _selection = widget.selection;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  final _start = TextEditingController(), _end = TextEditingController();
  ReviewedCalendarDraftReplacement? _review;
  CalendarDraftReplacementOutcome? _outcome;
  CancelToken? _pending;
  bool _unavailable = false;
  bool get _current => mounted && identical(_school, widget.school) && identical(_runtime, widget.runtime) &&
      identical(_selection, widget.selection) && _school.permissions.contains('calendar.manage') &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      _session.generation == _generation && _session.protectedReadEpoch == _epoch;
  @override
  void initState() {
    super.initState();
    _session.addListener(_privacy);
  }
  void _forget() {
    _pending?.cancel();
    _pending = null;
    _review?.forget();
    _review = null;
    _outcome = null;
    _start.clear();
    _end.clear();
    _unavailable = false;
  }
  void _privacy() {
    if (mounted && !_current) setState(_forget);
  }
  @override
  void didUpdateWidget(covariant _CalendarDraftReplacementPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _forget();
  }
  @override
  void dispose() {
    _session.removeListener(_privacy);
    _forget();
    _start.dispose();
    _end.dispose();
    super.dispose();
  }
  Future<void> _prepare() async {
    if (!_current || _pending != null || _review != null || _outcome != null) return;
    final request = CancelToken(), start = _start.text, end = _end.text;
    setState(() { _pending = request; _unavailable = false; _start.clear(); _end.clear(); });
    ReviewedCalendarDraftReplacement? review;
    try {
      review = await _runtime.directory.prepareCalendarDraftReplacement(_school, _selection, start, end, cancel: request);
    } catch (_) {
      // Native default-off, date, scope and registration guards are authoritative.
    }
    if (!_current || !identical(_pending, request)) {
      review?.forget();
      return;
    }
    setState(() { _pending = null; _review = review; _unavailable = review == null; });
  }
  Future<void> _confirm({bool checkOnly = false}) async {
    final review = _review;
    if (!_current || _pending != null || review == null ||
        (checkOnly ? _outcome != CalendarDraftReplacementOutcome.uncertain : _outcome != null)) {
      return;
    }
    final request = CancelToken();
    setState(() => _pending = request);
    final outcome = checkOnly ? await _runtime.directory.checkCalendarDraftReplacement(_school, review, cancel: request)
        : await _runtime.directory.confirmCalendarDraftReplacement(_school, review, cancel: request);
    if (!_current || !identical(_pending, request)) return;
    setState(() {
      _pending = null;
      _outcome = outcome;
      if (outcome != CalendarDraftReplacementOutcome.uncertain) { review.forget(); _review = null; }
    });
  }
  Widget _date(TextEditingController controller, String label) => TextField(
    controller: controller, maxLength: 10, keyboardType: TextInputType.datetime,
    autocorrect: false, enableSuggestions: false,
    decoration: InputDecoration(labelText: label, hintText: 'YYYY-MM-DD'));
  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final review = _review, outcome = _outcome;
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Reviewed future class event draft replacement'),
      Text(_selection.title),
      const Text('This replaces only an eligible never-published class event draft. It does not publish, reschedule a published event, change registration or send notifications.'),
      if (_pending != null) const LinearProgressIndicator(semanticsLabel: 'Checking exact class event draft')
      else if (outcome != null) ...[
        Semantics(liveRegion: true, child: Text(switch (outcome) {
          CalendarDraftReplacementOutcome.recorded => 'The exact historical draft replacement receipt and read-back were verified.',
          CalendarDraftReplacementOutcome.observed => 'The exact historical replacement receipt was observed. This does not identify which request recorded it.',
          CalendarDraftReplacementOutcome.notSent => 'No draft replacement request was sent from this review.',
          CalendarDraftReplacementOutcome.uncertain => 'The replacement could not be confirmed. It may already be recorded. Check the original reviewed receipt only; do not resend.',
        })),
        if (outcome == CalendarDraftReplacementOutcome.uncertain)
          OutlinedButton(onPressed: () => _confirm(checkOnly: true), child: const Text('Check exact draft replacement receipt only'))
        else if (outcome != CalendarDraftReplacementOutcome.notSent)
          const Text('Historical original cancellation and replacement draft creation only. Current publication, registration and destination state are not established.'),
      ] else if (review != null) ...[
        Text('${review.yearLabel} · ${review.classLabel} · Section ${review.section}'),
        Text('Original school dates: ${review.sourceStart} → ${review.sourceEnd}'),
        Text('Reviewed destination dates: ${review.targetStart} → ${review.targetEnd}'),
        Text('Reviewed school day: ${review.reviewedSchoolDay} · ${review.timezone}'),
        FilledButton(onPressed: _confirm, child: const Text('Confirm exact class event draft replacement')),
        OutlinedButton(onPressed: () => setState(() { review.forget(); _review = null; }), child: const Text('Cancel draft replacement review')),
      ] else ...[
        Text('Original school dates: ${_labelDateRange(context, _selection.startsOn, _selection.endsOn)}'),
        _date(_start, 'Replacement start school date'),
        _date(_end, 'Replacement end school date'),
        FilledButton(onPressed: _prepare, child: const Text('Review exact replacement dates')),
        if (_unavailable) const Text('The exact original draft or proposed dates could not be verified. No replacement request was sent.'),
      ],
      OutlinedButton(onPressed: widget.close, child: const Text('Back to refreshed staff register')),
    ]);
  }
}


/// Explicit private point observation from a previously selected closed staff
/// row. No automatic point read, and no stale details after a failed check.
class _StaffCalendarEventPointPane extends StatefulWidget {
  const _StaffCalendarEventPointPane({super.key,required this.school,required this.runtime,
    required this.selection,required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StaffCalendarRegisterItem selection;
  final VoidCallback close;
  @override
  State<_StaffCalendarEventPointPane> createState()=>_StaffCalendarEventPointPaneState();
}
class _StaffCalendarEventPointPaneState extends State<_StaffCalendarEventPointPane> {
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _selection=widget.selection;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  CancelToken? _pending;
  StaffCalendarEventObservation? _result;
  VoidCallback? _cleanup;
  bool _failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
      identical(widget.selection,_selection)&&_session.phase==SessionPhase.signedIn&&
      !_session.protectedReadsSuspended&&_session.generation==_generation&&
      _session.protectedReadEpoch==_epoch&&_runtime.directory.canCheckStaffCalendarEvent(_school,_selection);
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  void _clear(){
    _cleanup?.call();_cleanup=null;
    _pending?.cancel();_pending=null;_result=null;_failed=false;
  }
  void _changed(){if(mounted&&!_current) setState(_clear);}
  @override
  void didUpdateWidget(covariant _StaffCalendarEventPointPane oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!_current) _clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();super.dispose();}
  Future<void> _check()async{
    if(!_current||_pending!=null) return;
    final request=CancelToken();
    setState((){_clear();_pending=request;});
    try{
      final lease=await _session.access();
      if(!_current||!identical(_pending,request)||request.isCancelled) return;
      _cleanup=_session.registerAccessCleanup(lease,(){
        if(mounted) setState(_clear);
      });
      final observed=await _runtime.directory.checkStaffCalendarEvent(_school,_selection,cancel:request);
      if(!_current||!identical(_pending,request)||request.isCancelled) return;
      setState((){_pending=null;_result=observed;});
    }catch(_){
      if(!_current||!identical(_pending,request)) return;
      setState((){_clear();_failed=true;});
    }
  }
  @override
  Widget build(BuildContext context){
    if(!_current) return const SizedBox.shrink();
    final result=_result;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.close,child:const Text('Return to staff calendar month')),
      _Heading('Exact staff calendar record',_school.displayName),
      const Text('Read only: verify this selected stored event or closure record. Nothing is changed or published.'),
      FilledButton(onPressed:_pending==null?_check:null,child:const Text('Check this exact staff calendar record')),
      if(_pending!=null) const LinearProgressIndicator(semanticsLabel:'Checking exact calendar record'),
      if(_failed) Semantics(liveRegion:true,child:const Text(
        'This exact record could not be verified or has changed. No current details are shown. Return to refresh the staff calendar month.')),
      if(result!=null)...[
        Text(result.title,style:Theme.of(context).textTheme.titleMedium),
        Semantics(liveRegion:true,child:Text('Recorded ${result.state.label} · Revision ${result.revision}')),
        Text(result.kind.label),
        Text(_labelDateRange(context,result.startsOn,result.endsOn)),
        Text('Academic year: ${result.yearLabel}'),
        Text(result.classLabel==null?'School-wide':'${result.classLabel} · Section ${result.section}'),
        const Text('This checks one stored staff calendar record, not delivery, registration, attendance, or whether school is open.'),
      ],
    ]);
  }
}
