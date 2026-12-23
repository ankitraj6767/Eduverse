part of 'workspace_screen.dart';

class _StaffDraftPairView extends StatefulWidget {
  const _StaffDraftPairView({
    super.key,required this.school,required this.runtime,required this.placement,
    required this.onBack,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StudentPlacement placement;
  final VoidCallback onBack;
  @override
  State<_StaffDraftPairView> createState()=>_StaffDraftPairViewState();
}

class _StaffDraftPairViewState extends State<_StaffDraftPairView> {
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _placement=widget.placement;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  CancelToken? _request;
  StaffDraftPairPlans? _page;
  StaffDraftPairReview? _review;
  StaffDraftPairOutcome? _outcome;
  bool _confirmed=false,_failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
      identical(widget.placement,_placement)&&_school.canSelectStaffDraftPair&&
      _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
      _session.generation==_generation&&_session.protectedReadEpoch==_epoch;
  void _clear(){
    _request?.cancel();_request=null;_review?.forget();_review=null;_page=null;
    _outcome=null;_confirmed=false;_failed=false;
  }
  void _scopeChanged(){
    if(mounted&&!_current)setState(_clear);
  }
  @override
  void initState(){super.initState();_session.addListener(_scopeChanged);}
  @override
  void didUpdateWidget(covariant _StaffDraftPairView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_scopeChanged);_clear();super.dispose();}

  Future<void> _load([StaffDraftPairCursor? after])async{
    if(!_current||_request!=null)return;
    final request=CancelToken();
    setState((){_clear();_request=request;});
    try{
      final page=await _runtime.directory.staffDraftPairPlans(_school,_placement,after:after,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled)return;
      setState((){_page=page;_request=null;});
    }catch(_){
      if(!_current||!identical(_request,request))return;
      setState((){_clear();_failed=true;});
    }
  }
  Future<void> _reviewPlan(StaffDraftPairPlan plan)async{
    if(!_current||_request!=null||_page?.plans.contains(plan)!=true)return;
    final request=CancelToken();
    setState((){_clear();_request=request;});
    try{
      final review=await _runtime.directory.reviewStaffDraftPair(_school,plan,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled){review.forget();return;}
      setState((){_review=review;_request=null;});
    }catch(_){
      if(!_current||!identical(_request,request))return;
      setState((){_clear();_failed=true;});
    }
  }
  Future<void> _confirm({required bool recover})async{
    final review=_review;
    if(!_current||_request!=null||review==null||
        (!recover&&(!_confirmed||_outcome!=null))||
        (recover&&(_outcome!=StaffDraftPairOutcome.uncertain||!review.mayCheck))) {
      return;
    }
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final result=recover
      ?await _runtime.directory.checkStaffDraftPair(_school,review,cancel:request)
      :await _runtime.directory.confirmStaffDraftPair(_school,review,cancel:request);
    if(!_current||!identical(_request,request)||request.isCancelled)return;
    setState((){_request=null;_outcome=result;});
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final page=_page,review=_review,busy=_request!=null,outcome=_outcome;
    final plan=review?.reviewedPlan,prior=review?.existingReference;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to selected placement')),
      _Heading('Review fee invoice draft for selected learner',
        '${_placement.yearLabel} · ${_placement.classLabel} · Section ${_placement.section}'),
      const Text('Only an existing applicable fee plan can be reviewed. A draft is not an issued invoice, payment, charge or notice.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact private fee plan and learner pair'),
      if(_failed)Semantics(liveRegion:true,child:const Text('The exact pair or draft plan could not be verified. No draft creation request was sent.')),
      if(!busy&&outcome==null)
        const Text('This flow uses the learner placement already selected in the private directory.'),
      if(!busy&&page==null&&review==null)
        FilledButton(onPressed:()=>_load(),child:const Text('Load first fee plan page')),
      if(page!=null&&!busy)...[
        if(page.plans.isEmpty)const Text('No applicable fee plan on this page.'),
        for(final option in page.plans)
          ListTile(title:Text(option.label),subtitle:Text(option.published?'Published plan':'Unpublished plan · prior pair check only'),
            onTap:()=>_reviewPlan(option)),
        if(page.next!=null)
          OutlinedButton(onPressed:()=>_load(page.next),child:const Text('Load next fee plan page')),
      ],
      if(prior!=null&&!busy&&outcome==null)...[
        Text('An existing invoice record was observed for this exact pair: $prior'),
        const Text('This does not establish who created or issued it, or whether the original plan is still published. No new draft will be requested.'),
        OutlinedButton(onPressed:()=>setState(_clear),child:const Text('Return to fee plan selection')),
      ],
      if(plan!=null&&review!=null&&!busy&&outcome==null)...[
        _Heading('Review exact published fee plan',plan.plan.label),
        Text('Selected learner: ${review.selectedLearnerName} · ${review.selectedLearnerNumber}'),
        Text('Plan revision ${review.planRevision} · Total ${plan.formattedTotal}'),
        for(final line in plan.lines)
          Card(child:ListTile(title:Text(line.label),subtitle:Text('Due ${line.dueOn.toIso8601String().split('T').first} · ${plan.formattedAmount(line)}'))),
        const Text('A marked absence was observed for this exact known pair. It does not reserve a draft or guarantee eligibility. Confirm only this reviewed plan and learner placement.'),
        CheckboxListTile(value:_confirmed,onChanged:(value)=>setState(()=>_confirmed=value==true),
          title:const Text('I confirm requesting a draft for this exact selected plan and learner.')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmStaffDraftPair(_school,review)
          ?()=>_confirm(recover:false):null,child:const Text('Request exact invoice draft')),
        OutlinedButton(onPressed:()=>setState(_clear),child:const Text('Return without requesting')),
      ],
      if(outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          StaffDraftPairOutcome.recordedMatchingDraft=>'Matching stored draft confirmed by exact receipt and read-back. This does not establish which attempt created it. No issue, payment or notice was requested.',
          StaffDraftPairOutcome.observedMatchingDraft=>'Matching stored draft observed in a read-only check. This does not establish which attempt created it.',
          StaffDraftPairOutcome.observedExisting=>'An existing invoice record was observed for this exact pair; a matching draft outcome was not established.',
          StaffDraftPairOutcome.notSent=>'No draft request was sent by this confirmation. Use a fresh selection and review.',
          StaffDraftPairOutcome.uncertain=>'The draft outcome could not be verified. Do not submit again.',
        })),
        if(outcome==StaffDraftPairOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_confirm(recover:true),child:const Text('Check exact recorded pair only')),
        OutlinedButton(onPressed:()=>setState(_clear),child:const Text('Return to fee plan selection')),
      ],
    ]);
  }
}
