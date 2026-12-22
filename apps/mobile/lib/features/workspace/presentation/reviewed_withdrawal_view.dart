part of 'workspace_screen.dart';

/// Only mounts for an already authorized known learner or exact recorded
/// placement. All controls stay hidden until the server's scoped opt-in probe.
class _WithdrawalReviewEntry extends StatefulWidget {
  const _WithdrawalReviewEntry({required this.school,required this.student,
    this.placement,required this.runtime,super.key});
  final SchoolMembership school;
  final StudentPlacementLink student;
  final StudentPlacement? placement;
  final WorkspaceRuntime runtime;
  @override
  State<_WithdrawalReviewEntry> createState()=>_WithdrawalReviewEntryState();
}

class _WithdrawalReviewEntryState extends State<_WithdrawalReviewEntry> with WidgetsBindingObserver {
  late final _session=widget.runtime.session;
  late final _generation=_session.generation,_epoch=_session.protectedReadEpoch;
  final _date=TextEditingController(),_intent=TextEditingController(),_revision=TextEditingController();
  CancelToken? _request;
  WithdrawalKnownScope? _scope;
  WithdrawalIntentEvidence? _prior;
  WithdrawalReviewedChange? _review;
  WithdrawalResult? _result;
  WithdrawalApprovalEvidence? _knownReceipt;
  WithdrawalMode _mode=WithdrawalMode.author;
  bool _author=false,_reviewer=false,_open=false,_attempted=false,_locked=false;
  String? _notice;
  bool get _current=>mounted&&!_locked&&identical(widget.runtime.session,_session)&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
    _session.generation==_generation&&_session.protectedReadEpoch==_epoch;
  bool _accept(CancelToken request)=>_current&&identical(_request,request);
  @override
  void initState(){
    super.initState();_session.addListener(_sessionChanged);WidgetsBinding.instance.addObserver(this);
    unawaited(_probe());
  }
  void _forget(){
    _request?.cancel();_request=null;_review?.forget();_review=null;_scope=null;_prior=null;
    _result=null;_knownReceipt=null;_notice=null;_author=false;_reviewer=false;
    _open=false;_locked=true;_date.clear();_intent.clear();_revision.clear();
  }
  void _sessionChanged(){if(mounted&&!_current)setState(_forget);}
  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    if(state!=AppLifecycleState.resumed&&mounted)setState(_forget);
  }
  @override
  void didUpdateWidget(covariant _WithdrawalReviewEntry oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!identical(oldWidget.school,widget.school)||!identical(oldWidget.student,widget.student)||
      !identical(oldWidget.placement,widget.placement)||!identical(oldWidget.runtime,widget.runtime)){
      _forget();
    }
  }
  @override
  void dispose(){
    WidgetsBinding.instance.removeObserver(this);_session.removeListener(_sessionChanged);
    _forget();_date.dispose();_intent.dispose();_revision.dispose();super.dispose();
  }
  Future<void> _probe()async{
    if(!_current||_request!=null)return;
    final school=widget.school;
    if(!school.canDraftReviewedWithdrawal&&!school.canApproveReviewedWithdrawal)return;
    final request=CancelToken();_request=request;
    try{
      final directory=widget.runtime.directory,scope=directory.knownWithdrawalScope(school,widget.student,placement:widget.placement);
      final author=school.canDraftReviewedWithdrawal&&await directory.reviewedWithdrawalAvailable(school,scope,WithdrawalMode.author,cancel:request);
      final reviewer=school.canApproveReviewedWithdrawal&&await directory.reviewedWithdrawalAvailable(school,scope,WithdrawalMode.reviewer,cancel:request);
      if(!_accept(request))return;
      setState((){_request=null;_scope=scope;_author=author;_reviewer=reviewer;_mode=author?WithdrawalMode.author:WithdrawalMode.reviewer;});
    }catch(_){if(_accept(request))setState((){_request=null;});}
  }
  Future<void> _start(WithdrawalMode mode)async{
    final scope=_scope;if(!_current||scope==null||_request!=null||_attempted)return;
    final request=CancelToken();setState((){_request=request;_notice=null;_review?.forget();_review=null;_prior=null;_mode=mode;});
    try{
      final directory=widget.runtime.directory,school=widget.school;
      if(!await directory.reviewedWithdrawalAvailable(school,scope,mode,cancel:request))throw StateError('Unavailable');
      final prior=mode==WithdrawalMode.author?await directory.readAuthoredWithdrawal(school,scope,cancel:request):null;
      if(!_accept(request))return;
      setState((){_request=null;_prior=prior;_open=true;});
    }catch(_){if(_accept(request))setState((){_request=null;_notice='The exact withdrawal review is unavailable.';});}
  }
  DateTime? _day(String text){
    if(!RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$').hasMatch(text)||text.length!=10)return null;
    final parsed=DateTime.tryParse('${text}T00:00:00Z');
    if(parsed==null||parsed.year<1900||parsed.toIso8601String().substring(0,10)!=text)return null;
    return parsed;
  }
  Future<void> _prepare()async{
    final scope=_scope;if(!_current||scope==null||_request!=null||_attempted)return;
    final day=_day(_date.text),id=_intent.text;
    if(_mode==WithdrawalMode.author?day==null:!validWithdrawalIntentCode(id)){
      setState(()=>_notice='Enter a valid exact date or intent ID.');return;
    }
    final request=CancelToken();setState((){_request=request;_notice=null;});
    WithdrawalReviewedChange? review;
    try{
      final directory=widget.runtime.directory,school=widget.school;
      review=_mode==WithdrawalMode.author?
        await directory.prepareAuthoredWithdrawal(school,scope,day!,prior:_prior,cancel:request):
        await directory.prepareWithdrawalApproval(school,scope,id,cancel:request);
    }catch(_){/* No review or action may be inferred. */}
    if(!_accept(request)){review?.forget();return;}
    setState((){_request=null;_review=review;if(review==null)_notice='The exact current review could not be verified. No action was sent.';});
  }
  Future<void> _confirm()async{
    final review=_review;if(!_current||review==null||_request!=null||_attempted)return;
    final request=CancelToken();setState((){_attempted=true;_request=request;_notice=null;});
    final result=await widget.runtime.directory.confirmReviewedWithdrawal(widget.school,review,cancel:request);
    if(!_accept(request))return;
    setState((){_request=null;_result=result;_notice=switch(result.disposition){
      WithdrawalDisposition.recorded=>'Exact recorded evidence verified by a fresh private read.',
      WithdrawalDisposition.notSent=>'The exact review changed or is unavailable. No action was sent.',
      _=>'The result could not be verified. Check recorded evidence only. Do not resend.',
    };});
  }
  Future<void> _recover()async{
    final review=_review;if(!_current||review==null||_request!=null||!_attempted)return;
    final request=CancelToken();setState((){_request=request;_notice=null;});
    final result=await widget.runtime.directory.checkReviewedWithdrawal(widget.school,review,cancel:request);
    if(!_accept(request))return;
    setState((){_request=null;_result=result;_notice=result.disposition==WithdrawalDisposition.observed?
      'Matching historical evidence found. This does not establish which submission created it.':
      'Exact recorded evidence could not be verified. No action was resent.';});
  }
  Future<void> _readReceipt()async{
    final scope=_scope,revision=int.tryParse(_revision.text);
    if(!_current||scope==null||_request!=null||_attempted||!_reviewer||
      !validWithdrawalIntentCode(_intent.text)||revision==null||revision<1||revision>9007199254740991||
      revision.toString()!=_revision.text){
      return;
    }
    final request=CancelToken();setState((){_request=request;_notice=null;_knownReceipt=null;});
    WithdrawalApprovalEvidence? received;
    try{received=await widget.runtime.directory.readKnownWithdrawalReceipt(widget.school,scope,_intent.text,revision,cancel:request);}
    catch(_){/* No receipt is inferred on denial. */}
    if(!_accept(request))return;
    setState((){_request=null;_knownReceipt=received;_notice=received==null?
      'No exact receipt could be verified.':'Matching historical receipt found. No new approval was submitted.';});
  }
  String _dayLabel(DateTime day)=>day.toIso8601String().substring(0,10);
  List<Widget> _evidence(WithdrawalIntentEvidence value,[WithdrawalApprovalEvidence? receipt])=>[
    SelectableText('Known intent ID: ${value.intentId}'),
    Text('Recorded revision: ${value.revision}'),
    Text('Reviewed school day: ${_dayLabel(value.reviewedOn)} · ${value.timezone}'),
    Text('First excluded school-local day: ${_dayLabel(value.effectiveOn)}'),
    Text('Frozen onset (UTC): ${value.effectiveOnset}'),
    if(receipt!=null)...[SelectableText('Approval ID: ${receipt.approvalId}'),Text('Recorded approval (UTC): ${receipt.approvedAt}')],
  ];
  @override
  Widget build(BuildContext context){
    final scope=_scope,review=_review,prior=_prior,result=_result,receipt=_knownReceipt;
    if(!_current||scope==null||(!_author&&!_reviewer))return const SizedBox.shrink();
    final fenced=widget.runtime.directory.reviewedWithdrawalMutationFenced(widget.school,scope);
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      if(_notice case final notice?)Semantics(liveRegion:true,child:Text(notice)),
      if(fenced&&!_attempted)const Text('An earlier exact withdrawal request is unresolved in this account session. Inspect recorded evidence only; no new mutation is offered.'),
      if(_request!=null)const LinearProgressIndicator(semanticsLabel:'Checking exact private withdrawal evidence')
      else if(receipt!=null)..._evidence(receipt.intent,receipt)
      else if(result?.intent case final intent?)..._evidence(intent,result?.approval)
      else if(!_open)...[
        if(_author)OutlinedButton(onPressed:()=>_start(WithdrawalMode.author),
          child:Text('Review ${scope.isSchoolWide?'school-wide':'this placement’s'} withdrawal draft')),
        if(_reviewer)OutlinedButton(onPressed:()=>_start(WithdrawalMode.reviewer),
          child:Text('Review independent ${scope.isSchoolWide?'school-wide':'placement'} withdrawal')),
      ]else...[
        Text(scope.scopeLabel),
        if(scope.yearLabel case final year?)Text(year),
        if(scope.classLabel case final course?)Text(course),
        const Text('Records reviewed evidence only. Does not confirm current enrollment or remove placement history, accounts, guardian access, physical obligations or financial records.'),
        if(review!=null)...[
          if(review.prior case final previous?)..._evidence(previous),
          if(review.kind!=WithdrawalChangeKind.approval)Text('Proposed first excluded school-local day: ${_dayLabel(review.effectiveOn)}'),
          if(!_attempted)...[
            if(!fenced)FilledButton(onPressed:_confirm,child:const Text('Confirm exact withdrawal evidence once')),
            TextButton(onPressed:()=>setState((){review.forget();_review=null;}),child:const Text('Cancel review')),
          ]else if(result?.disposition==WithdrawalDisposition.uncertain)
            OutlinedButton(onPressed:_recover,child:const Text('Check recorded evidence only')),
        ]else if(!_attempted)...[
          if(_mode==WithdrawalMode.author)...[
            if(prior!=null)..._evidence(prior),
            if(!fenced)...[
              TextField(controller:_date,decoration:const InputDecoration(labelText:'First excluded school-local day (YYYY-MM-DD)'),maxLength:10),
              const Text('The server checks the current school-local day and exact academic-year bounds.'),
            ],
          ]else...[
            TextField(controller:_intent,decoration:const InputDecoration(labelText:'Known exact intent ID'),maxLength:36,autocorrect:false),
            const Text('A different current authorized draft author is required. No intent list or search.'),
            TextField(controller:_revision,decoration:const InputDecoration(labelText:'Known revision for receipt only'),maxLength:16,
              keyboardType:TextInputType.number),
            OutlinedButton(onPressed:_readReceipt,child:const Text('Read exact receipt only')),
          ],
          if(!fenced)OutlinedButton(onPressed:_prepare,child:const Text('Prepare exact withdrawal review')),
          TextButton(onPressed:()=>setState((){_open=false;_prior=null;_date.clear();_intent.clear();_revision.clear();}),child:const Text('Close withdrawal review')),
        ],
      ],
      if(result?.intent!=null||receipt!=null)const Text('Historical recorded evidence, not a current enrollment status.'),
    ]);
  }
}
