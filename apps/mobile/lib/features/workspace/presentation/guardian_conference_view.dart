part of 'workspace_screen.dart';

class _GuardianConferenceView extends StatefulWidget {
  const _GuardianConferenceView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_GuardianConferenceView> createState() =>
      _GuardianConferenceViewState();
}

class _GuardianConferenceViewState extends State<_GuardianConferenceView> {
  ({GuardianConferenceAccess access, ConferenceChild child})? _audience;
  ConferenceLane? _lane;
  ConferenceChoice? _review;
  ConferenceChoice? _checking;
  ConferenceChoice? _rescheduleSource;
  ({ConferenceCursor after, int page})? _reservationReturn;
  String? _reviewChildName;
  String? _message;
  ConferenceActionIssue? _error;
  CancelToken? _pending;

  bool _back() {
    if (_audience == null) return false;
    if (_pending != null) {
      _pending?.cancel();
      setState(() {
        _pending = null;
        _error = ConferenceActionIssue.unconfirmed;
        _review = null;
        _reviewChildName = null;
      });
      return true;
    }
    setState(() {
      if (_error != null) {
        _error = null;
        _lane = ConferenceLane.reservations;
        _message = null;
      } else if (_rescheduleSource != null) {
        _rescheduleSource = null;
      } else if (_checking != null) {
        _checking = null;
      } else if (_review != null) {
        _review = null;
        _reviewChildName = null;
      } else if (_lane != null) {
        _lane = null;
        _reservationReturn = null;
        _message = null;
      } else {
        _audience = null;
      }
    });
    return true;
  }

  @override
  void dispose() {
    _pending?.cancel();
    super.dispose();
  }

  Future<void> _confirm() async {
    final audience = _audience;
    final reviewed = _review;
    final lane = _lane;
    if (audience == null ||
        reviewed == null ||
        lane == null ||
        _pending != null) {
      return;
    }
    final runtime = widget.runtime;
    final session = runtime.session;
    final epoch = session.protectedReadEpoch;
    final account = session.generation;
    final cancel = CancelToken();
    setState(() => _pending = cancel);
    bool active() =>
        mounted &&
        identical(cancel, _pending) &&
        !cancel.isCancelled &&
        epoch == session.protectedReadEpoch &&
        account == session.generation &&
        !session.protectedReadsSuspended;
    try {
      await runtime.directory.applyGuardianConferenceAction(
        widget.school,
        audience.access,
        audience.child,
        reviewed,
        cancel: cancel,
      );
      if (!active()) return;
      setState(() {
        _pending = null;
        _review = null;
        _reviewChildName = null;
        _lane = ConferenceLane.reservations;
        _reservationReturn = null;
        _message = lane == ConferenceLane.slots
            ? 'The school confirmed your reservation.'
            : 'The school confirmed your cancellation.';
      });
    } on ConferenceActionFailure catch (failure) {
      if (!active()) return;
      _failed(failure.issue);
    } catch (_) {
      if (!active()) return;
      _failed(ConferenceActionIssue.unconfirmed);
    }
  }

  void _failed(ConferenceActionIssue issue) {
    setState(() {
      _pending = null;
      _review = null;
      _reviewChildName = null;
      _error = issue;
      _message = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_pending != null) return const _Busy();
    final runtime = widget.runtime;
    final school = widget.school;
    final audience = _audience;
    if (_error case final issue?) return _problem(issue);
    final review = _review;
    final lane = _lane;
    if (review != null && lane != null) return _reviewPage(review, lane);
    final rescheduleSource = _rescheduleSource;
    if (audience != null && rescheduleSource != null) {
      return _GuardianConferenceRescheduleView(school: school, runtime: runtime,
          access: audience.access, child: audience.child, source: rescheduleSource, close: _back);
    }
    final checking = _checking;
    if (audience != null && checking != null) {
      return _reservationStatus(audience, checking);
    }
    if (audience == null) {
      return _WorkspacePager<GuardianConferenceAccess, Never>(
        load: (_, cancel) =>
            runtime.directory.conferenceAccess(school, cancel: cancel),
        signOut: runtime.session.signOut,
        errorTitle: 'Conference access could not be verified',
        content: (access, _, _, _) => _ConferenceChildrenView(
          school: school,
          runtime: runtime,
          access: access,
          select: (child) =>
              setState(() => _audience = (access: access, child: child)),
        ),
      );
    }
    if (lane == null) return _menu();
    return _WorkspacePager<ConferencePage, ConferenceCursor>(
      initialPosition: lane == ConferenceLane.reservations
          ? _reservationReturn
          : null,
      load: (after, cancel) => runtime.directory.guardianConferencePage(
        school,
        audience.access,
        audience.child,
        lane,
        after: after,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Conferences could not be loaded',
      content: (data, page, first, next) {
        final slot = lane == ConferenceLane.slots;
        return _List(
          count: data.choices.length + 4,
          item: (context, index) {
            if (index == 0) {
              return _Heading(
                slot ? 'Available conference slots' : 'My reservations',
                '${school.displayName} · ${data.verifiedChildName}',
              );
            }
            if (index == 1) {
              return Semantics(
                liveRegion: true,
                child: Text(
                  _message ??
                      (slot
                          ? 'A slot is not reserved until the school confirms it.'
                          : 'Only upcoming reservations can be cancelled.'),
                ),
              );
            }
            if (index == 2) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: slot ? 'Refresh slots' : 'Refresh reservations',
              );
            }
            if (index == data.choices.length + 3) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.choices.isEmpty
                    ? (page > 1
                          ? 'No more conferences were found.'
                          : slot
                          ? 'No available conference slots are listed.'
                          : 'No current reservations are listed.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final choice = data.choices[index - 3];
            final blocked = runtime.directory.guardianConferenceMoveBlocksAction(school,audience.child,choice);
            final reviewAction = !blocked && (slot || choice.canCancel)
                ? OutlinedButton(
                    onPressed: () => setState(() {
                      _message = null;
                      _review = choice;
                      _reviewChildName = data.verifiedChildName;
                    }),
                    child: Text(
                      slot ? 'Review reservation' : 'Review cancellation',
                    ),
                  )
                : null;
            return _ConferenceScheduleCard(
              choice.schedule,
              action: slot
                  ? (blocked ? const Text('An earlier reschedule is unresolved for this exact slot.') : reviewAction)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        OutlinedButton(
                          onPressed: () => setState(() {
                            _message = null;
                            _checking = choice;
                            final after = choice.previousPage;
                            _reservationReturn = after == null
                                ? null
                                : (after: after, page: page);
                          }),
                          child: const Text('Check reservation'),
                        ),
                        if (blocked) const Text('An earlier reschedule is unresolved for this exact reservation.'),
                        if (!blocked && choice.canCancel) OutlinedButton(
                          onPressed: () => setState(() {
                            _message = null;
                            _rescheduleSource = choice;
                          }),
                          child: const Text('Review reschedule'),
                        ),
                        ?reviewAction,
                      ],
                    ),
            );
          },
        );
      },
    );
  }

  Widget _reservationStatus(
    ({GuardianConferenceAccess access, ConferenceChild child}) audience,
    ConferenceChoice selected,
  ) => _WorkspacePager<GuardianConferenceReservationStatus, Never>(
    load: (_, cancel) => widget.runtime.directory
        .checkGuardianConferenceReservation(
          widget.school,
          audience.access,
          audience.child,
          selected,
          cancel: cancel,
        ),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Reservation could not be verified',
    content: (value, _, refresh, _) {
      final schedule = value.schedule;
      return _List(
        count: schedule == null ? 3 : 4,
        item: (_, index) {
          if (index == 0) {
            return _Heading(
              'Current reservation status',
              '${widget.school.displayName} · ${value.verifiedChildName}',
            );
          }
          if (index == 1) {
            return Text(
              schedule == null
                  ? 'This exact reservation could not be verified as current.'
                  : value.canCancel
                  ? 'The school lists this reservation as current and allows cancellation.'
                  : 'The school lists this reservation as current. Cancellation is not available.',
            );
          }
          if (index == 2 && schedule != null) {
            return _ConferenceScheduleCard(schedule);
          }
          return Wrap(
            spacing: 8,
            children: [
              OutlinedButton(
                onPressed: refresh,
                child: const Text('Check this reservation again'),
              ),
              TextButton(
                onPressed: _back,
                child: const Text('Back to reservations'),
              ),
            ],
          );
        },
      );
    },
  );

  Widget _menu() => _List(
    count: 3,
    item: (_, index) => switch (index) {
      0 => _Heading('Class conferences', widget.school.displayName),
      1 => Card(
        child: ListTile(
          title: const Text('Available conference slots'),
          subtitle: const Text(
            'Browse slots the school has opened for your linked child.',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => setState(() => _lane = ConferenceLane.slots),
        ),
      ),
      _ => Card(
        child: ListTile(
          title: const Text('My reservations'),
          subtitle: const Text(
            'Check or cancel your own upcoming reservations.',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => setState(() => _lane = ConferenceLane.reservations),
        ),
      ),
    },
  );

  Widget _reviewPage(ConferenceChoice choice, ConferenceLane lane) {
    final book = lane == ConferenceLane.slots;
    return _List(
      count: 4,
      item: (_, index) => switch (index) {
        0 => _Heading(
          book ? 'Review reservation' : 'Review cancellation',
          '${widget.school.displayName} · $_reviewChildName',
        ),
        1 => _ConferenceScheduleCard(choice.schedule),
        2 => Text(
          book
              ? 'Confirm this exact school conference time for the selected child.'
              : 'Confirm that you want to cancel only this reservation.',
        ),
        _ => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FilledButton(
              onPressed: _confirm,
              child: Text(
                book ? 'Confirm reservation' : 'Confirm cancellation',
              ),
            ),
            TextButton(
              onPressed: _back,
              child: const Text('Back without changes'),
            ),
          ],
        ),
      },
    );
  }

  Widget _problem(ConferenceActionIssue issue) {
    final (title, message) = switch (issue) {
      ConferenceActionIssue.denied => (
        'Access no longer available',
        'The school no longer allows this conference action.',
      ),
      ConferenceActionIssue.signedOut => (
        'Your session is no longer accepted',
        'Sign in again to check your reservations.',
      ),
      ConferenceActionIssue.stale => (
        'This conference could not be changed',
        'The appointment may have changed, become unavailable or overlapped another reservation. Refresh before reviewing again.',
      ),
      ConferenceActionIssue.notSent => (
        'This conference could not be verified',
        'No request was sent. Refresh before reviewing again.',
      ),
      ConferenceActionIssue.unconfirmed => (
        'The conference change could not be confirmed',
        'Check your reservations before trying again. The school may have received the request.',
      ),
    };
    return Semantics(
      liveRegion: true,
      child: _Notice(
        title,
        message,
        actions: [
          if (issue == ConferenceActionIssue.signedOut)
            ('Sign out', widget.runtime.session.signOut)
          else
            ('Check my reservations', _back),
        ],
      ),
    );
  }
}

class _ConferenceChildrenView extends StatelessWidget {
  const _ConferenceChildrenView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.select,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final GuardianConferenceAccess access;
  final ValueChanged<ConferenceChild> select;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<ConferenceChildPage, ConferenceChildCursor>(
        load: (after, cancel) => runtime.directory.conferenceChildren(
          school,
          access,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Linked conference access could not be verified',
        content: (data, page, first, next) => _List(
          count: data.children.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Choose a linked child',
                '${school.displayName} · Class conferences',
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
                subtitle: const Text('Open class conferences'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => select(child),
              ),
            );
          },
        ),
      );
}

class _ConferenceScheduleCard extends StatelessWidget {
  const _ConferenceScheduleCard(this.schedule, {this.action});
  final ConferenceSchedule schedule;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final date = MaterialLocalizations.of(
      context,
    ).formatFullDate(schedule.serviceOn);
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
                schedule.label,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Text('With: ${schedule.facilitator}'),
            Text(date),
            Text(
              '${schedule.localStart} to ${schedule.localEnd} · ${schedule.timezone}',
            ),
            Text(schedule.utcOffsetLabel),
            ?action,
          ],
        ),
      ),
    );
  }
}

class _GuardianConferenceRescheduleView extends StatefulWidget {
  const _GuardianConferenceRescheduleView({required this.school,required this.runtime,
      required this.access,required this.child,required this.source,required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final GuardianConferenceAccess access;
  final ConferenceChild child;
  final ConferenceChoice source;
  final VoidCallback close;
  @override
  State<_GuardianConferenceRescheduleView> createState()=>_GuardianConferenceRescheduleViewState();
}

class _GuardianConferenceRescheduleViewState extends State<_GuardianConferenceRescheduleView> {
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _access=widget.access;
  late final _child=widget.child;
  late final _source=widget.source;
  late final _session=_runtime.session;
  late final _generation=_session.generation,_epoch=_session.protectedReadEpoch;
  ConferenceChoice? _target;
  ReviewedConferenceMove? _review;
  ReviewedConferenceMoveResult? _result;
  CancelToken? _pending;
  bool _failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
    identical(widget.access,_access)&&identical(widget.child,_child)&&identical(widget.source,_source)&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
    _session.generation==_generation&&_session.protectedReadEpoch==_epoch;

  @override
  void initState(){
    super.initState();
    _session.addListener(_privacyChanged);
  }
  void _clear(){
    _pending?.cancel();_pending=null;_review?.forget();_review=null;_target=null;_result=null;_failed=false;
  }
  void _privacyChanged(){if(mounted&&!_current)setState(_clear);}
  @override
  void didUpdateWidget(covariant _GuardianConferenceRescheduleView oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!_current)_clear();
  }
  @override
  void dispose(){
    _session.removeListener(_privacyChanged);_clear();super.dispose();
  }
  bool _accept(CancelToken request)=>_current&&identical(_pending,request)&&!request.isCancelled;

  Future<void> _prepare(ConferenceChoice target)async{
    if(!_current||_pending!=null||_review!=null||_result!=null)return;
    final request=CancelToken();
    setState((){_target=target;_pending=request;_failed=false;});
    ReviewedConferenceMove? review;
    try{
      review=await _runtime.directory.prepareGuardianConferenceMove(_school,_access,_child,_source,target,cancel:request);
    }catch(_){/* Unverified native review never exposes confirmation. */}
    if(!_accept(request)){review?.forget();return;}
    setState((){_pending=null;_review=review;_failed=review==null;});
  }
  Future<void> _confirm()async{
    final review=_review;
    if(!_current||_pending!=null||_result!=null||review==null||!review.canConfirm)return;
    final request=CancelToken();
    setState(()=>_pending=request);
    final result=await _runtime.directory.applyReviewedGuardianConferenceMove(_school,review,cancel:request);
    if(!_accept(request))return;
    setState((){_pending=null;_result=result;});
  }
  Future<void> _recover()async{
    final review=_review;
    if(!_current||_pending!=null||review==null||_result?.outcome!=ReviewedConferenceMoveOutcome.uncertain)return;
    final request=CancelToken();
    setState(()=>_pending=request);
    final result=await _runtime.directory.checkReviewedGuardianConferenceMove(_school,review,cancel:request);
    if(!_accept(request))return;
    setState((){_pending=null;_result=result;});
  }

  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    if(_target==null){
      return _WorkspacePager<ConferencePage,ConferenceCursor>(
        load:(after,cancel)=>_runtime.directory.guardianConferencePage(_school,_access,_child,
            ConferenceLane.slots,after:after,cancel:cancel),
        signOut:_session.signOut,errorTitle:'Replacement conference slots could not be verified',
        content:(data,page,first,next)=>_List(
          count:data.choices.length+5,
          item:(_,index){
            if(index==0)return _Heading('Choose a replacement slot',_school.displayName);
            if(index==1)return _ConferenceScheduleCard(_source.schedule);
            if(index==2){
              return const Text('Choose only a slot opened for this linked child. '
                  'The school rechecks the same class, academic year and facilitator before any move.');
            }
            if(index==3)return _WorkspacePageStart(page:page,first:first,label:'Refresh replacement slots');
            if(index==data.choices.length+4){
              return _WorkspacePageEnd(page:page,
                  empty:data.choices.isEmpty?'No available replacement slots were listed.':null,
                  onNext:data.next==null?null:()=>next(data.next!));
            }
            final target=data.choices[index-4];
            final blocked=_runtime.directory.guardianConferenceMoveBlocksAction(_school,_child,target);
            return _ConferenceScheduleCard(target.schedule,action:blocked
                ? const Text('An earlier reschedule is unresolved for this exact slot.')
                : OutlinedButton(onPressed:()=>_prepare(target),child:const Text('Review this replacement slot')));
          },
        ),
      );
    }
    final review=_review,result=_result;
    final sourceSchedule=review?.sourceSchedule,targetSchedule=review?.targetSchedule;
    final alreadyRecorded=review?.recorded==true;
    final cancelled=result?.destinationCancelled??review?.destinationCancelled;
    return ListView(padding:const EdgeInsets.all(16),children:[
      _Heading('Exact conference reschedule review',_school.displayName),
      if(_pending!=null)const LinearProgressIndicator(semanticsLabel:'Checking exact reschedule')
      else if(result!=null) ...[
        Semantics(liveRegion:true,child:Text(switch(result.outcome){
          ReviewedConferenceMoveOutcome.recorded=>'Exact conference reschedule receipt recorded and matching historical marker observed.',
          ReviewedConferenceMoveOutcome.observed=>'Matching historical reschedule marker found. This does not establish which submission created it.',
          ReviewedConferenceMoveOutcome.notSent=>'No reschedule request was sent. Return to reservations and review current availability.',
          ReviewedConferenceMoveOutcome.uncertain=>'The reschedule could not be confirmed. It may have committed. Do not resend; check only recorded evidence.',
        })),
        if(result.outcome==ReviewedConferenceMoveOutcome.uncertain)
          OutlinedButton(onPressed:_recover,child:const Text('Check recorded reschedule only')),
      ]else if(_failed) ...[
        const Text('The exact source and replacement could not be verified. No confirmation is offered.'),
        OutlinedButton(onPressed:()=>setState(_clear),child:const Text('Choose another replacement')),
      ]else if(review!=null&&sourceSchedule!=null&&targetSchedule!=null) ...[
        const Text('Original recorded schedule'),
        _ConferenceScheduleCard(sourceSchedule),
        const Text('Exact replacement schedule'),
        _ConferenceScheduleCard(targetSchedule),
        if(alreadyRecorded)
          const Text('Matching historical reschedule marker already exists. No new request is offered.')
        else if(review.canConfirm) ...[
          const Text('Confirm only this exact replacement. The school atomically records the original cancellation and new reservation or neither. '
              'No calendar or notification delivery is implied.'),
          FilledButton(onPressed:_confirm,child:const Text('Confirm this exact conference reschedule')),
          OutlinedButton(onPressed:()=>setState(_clear),child:const Text('Choose another replacement')),
        ]else
          const Text('No reschedule confirmation is offered. Check current reservations; do not resend.'),
      ],
      if(cancelled!=null)Text(cancelled?'The recorded destination has a cancellation marker.':
          'No cancellation marker was reported for the recorded destination in this read.'),
      if(alreadyRecorded||cancelled!=null)
        const Text('Historical recorded evidence is not proof of a current or upcoming appointment.'),
      OutlinedButton(onPressed:widget.close,child:const Text('Back to reservations')),
    ]);
  }
}
