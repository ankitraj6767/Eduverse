part of 'workspace_screen.dart';

class _ReviewedHostelMarkView extends StatefulWidget {
  const _ReviewedHostelMarkView({
    required this.school,required this.runtime,required this.page,
    required this.entry,required this.close,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StaffHostelAttendancePage page;
  final StaffHostelAttendanceEntry entry;
  final VoidCallback close;
  @override
  State<_ReviewedHostelMarkView> createState()=>_ReviewedHostelMarkViewState();
}

class _ReviewedHostelMarkViewState extends State<_ReviewedHostelMarkView>{
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _page=widget.page;
  late final _entry=widget.entry;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  CancelToken? _pending;
  ReviewedHostelMark? _review;
  ReviewedHostelMarkOutcome? _outcome;
  bool _failed=false;
  bool get _current=>mounted && identical(widget.school,_school) &&
      identical(widget.runtime,_runtime) && identical(widget.page,_page) &&
      identical(widget.entry,_entry) && _school.canReviewHostelMark &&
      _session.phase==SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      _session.generation==_generation && _session.protectedReadEpoch==_epoch;

  @override
  void initState(){
    super.initState();
    _session.addListener(_privacyChanged);
  }
  @override
  void didUpdateWidget(covariant _ReviewedHostelMarkView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){
    _session.removeListener(_privacyChanged);_clear();super.dispose();
  }
  void _clear(){
    _pending?.cancel();_pending=null;_review=null;_outcome=null;_failed=false;
  }
  void _privacyChanged(){
    if(mounted && !_current)setState(_clear);
  }

  Future<void> _prepare(StaffHostelRollCallStatus status)async{
    if(!_current || _pending!=null || _review!=null || _outcome!=null)return;
    final request=CancelToken();
    setState((){_pending=request;_failed=false;});
    ReviewedHostelMark? review;
    try{
      review=await _runtime.directory.reviewHostelMark(
        _school,_page,_entry,status,cancel:request,
      );
    }catch(_){
      // No current bed, date or eligibility is inferred from a failed proof.
    }
    if(!_current || !identical(request,_pending) || request.isCancelled)return;
    setState((){_pending=null;_review=review;_failed=review==null;});
  }

  Future<void> _finish({bool check=false})async{
    final review=_review;
    if(!_current || _pending!=null || review==null ||
        (check?_outcome!=ReviewedHostelMarkOutcome.uncertain:_outcome!=null)) {
      return;
    }
    final request=CancelToken();
    setState(()=>_pending=request);
    final outcome=check
        ?await _runtime.directory.checkReviewedHostelMark(_school,review,cancel:request)
        :await _runtime.directory.recordReviewedHostelMark(_school,review,cancel:request);
    if(!_current || !identical(request,_pending) || request.isCancelled)return;
    setState((){_pending=null;_outcome=outcome;});
  }

  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final review=_review,outcome=_outcome;
    final date=MaterialLocalizations.of(context).formatFullDate(_page.chosenDay);
    return ListView(padding:const EdgeInsets.all(16),children:[
      _Heading('Review exact hostel roll call',_page.window.room.label),
      Text('Bed ${_entry.bedCode} · $date · ${_page.window.timezone}'),
      const Text('One immutable manual attendance mark for this exact current bed allocation. '
          'No learner identity, live location or other room’s status is shown.'),
      if(_pending!=null)
        const LinearProgressIndicator(semanticsLabel:'Checking exact hostel attendance')
      else if(review==null)...[
        if(_failed)Semantics(liveRegion:true,child:const Text(
          'This bed allocation, school day or attendance authority could not be verified. '
          'A prior interrupted request may still be recorded. Check recorded history.',
        )),
        OutlinedButton(onPressed:()=>_prepare(StaffHostelRollCallStatus.present),
            child:const Text('Review present mark')),
        OutlinedButton(onPressed:()=>_prepare(StaffHostelRollCallStatus.absent),
            child:const Text('Review absent mark')),
      ]else...[
        Text('Reviewed status: ${review.status.label}'),
        if(outcome==null)...[
          const Text('Confirm the exact reviewed bed and school date. The server checks current '
              'allocation and whether an immutable mark already exists.'),
          FilledButton(onPressed:_finish,child:const Text('Confirm this exact hostel mark')),
        ]else...[
          Semantics(liveRegion:true,child:Text(switch(outcome){
            ReviewedHostelMarkOutcome.recorded=>'Exact hostel attendance mark recorded.',
            ReviewedHostelMarkOutcome.observed=>'Original recorded operation and historical mark verified.',
            ReviewedHostelMarkOutcome.notSent=>'No mark request was sent. Current scope could not be verified.',
            ReviewedHostelMarkOutcome.uncertain=>'The recorded mark could not be confirmed. '
                'An unverified response does not establish that no mark exists.',
          })),
          if(outcome==ReviewedHostelMarkOutcome.uncertain)
            OutlinedButton(onPressed:()=>_finish(check:true),
              child:const Text('Check original recorded operation (read-only)')),
          const Text('Checking does not resend a mark or prove current room occupancy. '
              'Return to the room’s recorded history for an independent view.'),
        ],
      ],
      OutlinedButton(onPressed:widget.close,child:const Text('Back to room roll call')),
    ]);
  }
}
