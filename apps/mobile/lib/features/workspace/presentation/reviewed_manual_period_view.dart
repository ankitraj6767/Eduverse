part of 'workspace_screen.dart';

/// Explicit separate workflow for a known selected proposal; entering this
/// route never requests a review, confirmation or receipt automatically.
class _ReviewedManualPeriodView extends StatefulWidget {
  const _ReviewedManualPeriodView({super.key,required this.school,required this.runtime,
    required this.term,required this.proposal,required this.onBack});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ManagedTimetableTerm term;
  final ManagedPlacementProposal proposal;
  final VoidCallback onBack;
  @override
  State<_ReviewedManualPeriodView> createState()=>_ReviewedManualPeriodViewState();
}
class _ReviewedManualPeriodViewState extends State<_ReviewedManualPeriodView> {
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _term=widget.term;
  late final _proposal=widget.proposal;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  ReviewedManualPeriod? _review;
  CancelToken? _request;
  ReviewedManualPeriodOutcome? _outcome;
  bool _confirmed=false,_failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
    identical(widget.term,_term)&&identical(widget.proposal,_proposal)&&
    _school.canReadManagedTimetable&&_school.permissions.contains('academics.read')&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
    _session.generation==_generation&&_session.protectedReadEpoch==_epoch;
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  void _clear(){
    _request?.cancel();_request=null;_review?.forget();_review=null;
    _confirmed=false;_failed=false;_outcome=null;
  }
  void _changed(){if(mounted&&!_current) setState(_clear);}
  @override
  void didUpdateWidget(covariant _ReviewedManualPeriodView oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!_current) _clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();super.dispose();}
  Future<void> _prepare()async{
    if(!_current||_request!=null||_review!=null||_outcome!=null) return;
    final request=CancelToken();
    setState((){_request=request;_failed=false;});
    try{
      final result=await _runtime.directory.reviewManualPeriod(_school,_term,_proposal,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled){result.forget();return;}
      setState((){_review=result;_request=null;});
    }catch(_){
      if(!_current||!identical(_request,request)) return;
      setState((){_request=null;_failed=true;});
    }
  }
  Future<void> _send({required bool recovery})async{
    final review=_review;
    if(!_current||review==null||_request!=null||
        (recovery?!review.mayCheck:(!_confirmed||_outcome!=null||
          !_runtime.directory.canConfirmManualPeriod(_school,review)))) {
      return;
    }
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final result=recovery
      ?await _runtime.directory.checkManualPeriod(_school,review,cancel:request)
      :await _runtime.directory.confirmManualPeriod(_school,review,cancel:request);
    if(!_current||!identical(_request,request)||request.isCancelled) return;
    setState((){_request=null;_outcome=result;});
  }
  @override
  Widget build(BuildContext context){
    if(!_current) return const SizedBox.shrink();
    final review=_review,busy=_request!=null,outcome=_outcome;
    const days=['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to selected timetable')),
      _Heading('Reviewed recurring period creation',
        '${_term.yearLabel} · ${_term.classLabel} · Section ${_term.section} · ${_term.label}'),
      Text('Subject: ${_proposal.subject.code} · ${_proposal.subject.label}'),
      Text('${days[_proposal.weekday-1]} · ${_proposal.startsAt}–${_proposal.endsAt} school-local time'),
      Text(_proposal.room==null?'No room selected':'Room: ${_proposal.room}'),
      const Text('No teacher is selected. A review is not a reservation or availability guarantee. Only explicit confirmation requests creation.'),
      if(busy) const LinearProgressIndicator(semanticsLabel:'Checking exact recurring period'),
      if(_failed) const Text('The native exact review was unavailable. No creation was requested.'),
      if(review==null&&outcome==null)
        FilledButton(onPressed:busy?null:_prepare,child:const Text('Request fresh exact review')),
      if(review!=null&&outcome==null) ...[
        if(review.observation==ManagedPlacementObservation.clash)
          const Text('A recorded clash was found. No creation is permitted from this review.')
        else ...[
          const Text('No recorded clash was found at the review. The server will check again at confirmation.'),
          CheckboxListTile(value:_confirmed,
            onChanged:busy?null:(value)=>setState(()=>_confirmed=value==true),
            title:const Text('I confirm requesting this exact recurring period.')),
          FilledButton(onPressed:busy||!_confirmed||!_runtime.directory.canConfirmManualPeriod(_school,review)
            ?null:()=>_send(recovery:false),child:const Text('Confirm exact period once')),
        ],
      ],
      if(outcome!=null) Semantics(liveRegion:true,child:Text(switch(outcome){
        ReviewedManualPeriodOutcome.recorded=>'Exact recorded period and matching visible timetable row were confirmed. No delivery or current teacher assignment is proved.',
        ReviewedManualPeriodOutcome.observed=>'Exact recorded period and matching visible timetable row were observed. This does not establish which attempt created it.',
        ReviewedManualPeriodOutcome.notSent=>'No confirmation was sent from this review. Return to the selected timetable.',
        ReviewedManualPeriodOutcome.uncertain=>'The outcome could not be verified. Do not resend. Check only the existing exact operation.',
      })),
      if(outcome==ReviewedManualPeriodOutcome.uncertain&&review?.mayCheck==true)
        OutlinedButton(onPressed:busy?null:()=>_send(recovery:true),
          child:const Text('Check exact recorded period only')),
    ]);
  }
}
