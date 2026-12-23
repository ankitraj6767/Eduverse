part of 'workspace_screen.dart';

class _ReviewedTermPlanView extends StatefulWidget {
  const _ReviewedTermPlanView({required this.school,required this.source,
    required this.target,required this.runtime,required this.onBack});
  final SchoolMembership school;
  final AcademicYear source,target;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_ReviewedTermPlanView> createState()=>_ReviewedTermPlanViewState();
}

class _ReviewedTermPlanViewState extends State<_ReviewedTermPlanView> {
  late final _session=widget.runtime.session;
  late final _directory=widget.runtime.directory;
  late final _school=widget.school;
  late final _source=widget.source;
  late final _target=widget.target;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  final _day=TextEditingController(),_zone=TextEditingController(),
    _fingerprint=TextEditingController(),_operation=TextEditingController();
  final _dates=<String,({TextEditingController start,TextEditingController end})>{};
  CancelToken? _request;
  ReviewedTermOptions? _options;
  ReviewedTermPlan? _review;
  ReviewedTermCopyOutcome? _outcome;
  bool _confirmed=false,_failed=false,_receiptAvailable=false;

  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.source,_source)&&
    identical(widget.target,_target)&&identical(widget.runtime.directory,_directory)&&
    _school.canPlanReviewedTermCatalogue&&_session.phase==SessionPhase.signedIn&&
    !_session.protectedReadsSuspended&&_session.generation==_generation&&_session.protectedReadEpoch==_epoch;

  @override
  void initState(){super.initState();_session.addListener(_scopeChanged);}
  void _scopeChanged(){if(mounted&&!_current)setState(_clear);}
  @override
  void didUpdateWidget(covariant _ReviewedTermPlanView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }

  void _disposeDates(){
    for(final entry in _dates.values){
      entry.start.dispose();entry.end.dispose();
    }
    _dates.clear();
  }

  void _clear(){
    _request?.cancel();_request=null;_options=null;_review=null;_outcome=null;
    _confirmed=false;_failed=false;_receiptAvailable=false;
    for(final entry in _dates.values){
      entry.start.clear();entry.end.clear();
    }
    _day.clear();_zone.clear();_fingerprint.clear();_operation.clear();
  }

  @override
  void dispose(){
    _session.removeListener(_scopeChanged);_request?.cancel();_disposeDates();
    _day.dispose();_zone.dispose();_fingerprint.dispose();_operation.dispose();super.dispose();
  }

  Future<void> _inspect()async{
    if(!_current||_request!=null||_outcome!=null)return;
    final request=CancelToken();
    setState((){_request=request;_options=null;_review=null;_failed=false;_confirmed=false;_receiptAvailable=false;});
    final result=await _directory.inspectReviewedTermPlan(_school,_source,_target,cancel:request);
    if(!_current||!identical(_request,request))return;
    setState((){
      _request=null;_options=result.options;_failed=result.options==null;_receiptAvailable=result.receiptAvailable;
      _disposeDates();
      for(final term in result.options?.terms??<ReviewedTermSource>[]){
        // Deliberately blank; source dates are context only.
        _dates[term.id]=(start:TextEditingController(),end:TextEditingController());
      }
    });
  }

  Future<void> _prepare()async{
    final options=_options;
    if(!_current||options==null||_request!=null||_outcome!=null)return;
    final request=CancelToken();
    final dates=<ExplicitTermDates>[
      for(final term in options.terms)
        (sourceTermId:term.id,startsOn:_dates[term.id]!.start.text,endsOn:_dates[term.id]!.end.text),
    ];
    FocusScope.of(context).unfocus();
    setState((){_request=request;_review=null;_confirmed=false;_failed=false;});
    ReviewedTermPlan? result;
    try{
      result=await _directory.prepareReviewedTermPlan(_school,options,dates,cancel:request);
    }catch(_){
      // No partial review or mutation on invalid explicit dates or current scope.
    }
    if(!_current||!identical(_request,request))return;
    setState((){_request=null;_review=result;_failed=result==null;});
  }

  Future<void> _confirm()async{
    final review=_review;
    if(review==null||!_current||_request!=null||!_confirmed||_outcome!=null)return;
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final result=await _directory.confirmReviewedTermPlan(_school,review,cancel:request);
    if(!_current||!identical(_request,request))return;
    setState((){_request=null;_outcome=result;});
  }

  Future<void> _check({bool known=false})async{
    final review=_review;
    if(!_current||_request!=null||!_receiptAvailable||(!known&&review==null))return;
    final request=CancelToken();
    setState(()=>_request=request);
    final result=known?await _directory.checkKnownTermPlanReceipt(_school,_source,_target,
      _day.text,_zone.text,_fingerprint.text,_operation.text,cancel:request):
      await _directory.checkReviewedTermPlanReceipt(_school,review!,cancel:request);
    if(!_current||!identical(_request,request))return;
    setState((){_request=null;_outcome=result;});
  }

  Widget _dateInput(TextEditingController controller,String label,bool enabled)=>TextField(
    controller:controller,enabled:enabled,maxLength:10,keyboardType:TextInputType.datetime,
    autocorrect:false,enableSuggestions:false,decoration:InputDecoration(labelText:label,hintText:'YYYY-MM-DD'),
    onChanged:(_)=>setState((){_review=null;_confirmed=false;_failed=false;}));

  @override
  Widget build(BuildContext context){
    if(!_current||!_directory.reviewedTermPlanAvailable)return const SizedBox.shrink();
    final options=_options,review=_review,busy=_request!=null,outcome=_outcome;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:busy?null:widget.onBack,child:const Text('Return to exact year comparison')),
      const Text('Reviewed explicit term plan'),
      Text('${_source.label} → ${_target.label}'),
      const Text('Enter every target term date yourself. Dates are inclusive and must not overlap. Gaps are allowed. Nothing is copied or shifted automatically. No subject, schedule, staff or learner changes.'),
      if(options==null&&outcome==null)
        FilledButton(onPressed:busy?null:_inspect,child:const Text('Load exact source term options')),
      if(_failed)Semantics(liveRegion:true,child:const Text(
        'A complete current term plan could not be verified. Check every target date and current authority. No generation is offered.')),
      if(options!=null&&outcome==null&&review==null)...[
        Text('Reviewed school day: ${options.reviewedSchoolDay} · ${options.reviewedTimezone}'),
        Text('Target bounds: ${MaterialLocalizations.of(context).formatMediumDate(_target.startsOn)} to ${MaterialLocalizations.of(context).formatMediumDate(_target.endsOn)}'),
        for(final term in options.terms)...[
          Text(term.label),
          Text('Source dates only: ${term.startsOn} to ${term.endsOn}'),
          _dateInput(_dates[term.id]!.start,'${term.label} target first date',!busy),
          _dateInput(_dates[term.id]!.end,'${term.label} target last date',!busy),
        ],
        FilledButton(onPressed:busy?null:_prepare,child:const Text('Review explicit next-year term dates')),
      ],
      if(review!=null)...[
        const Text('Exact reviewed source terms and explicit target dates'),
        for(final row in review.terms)
          ListTile(title:Text(row.label),subtitle:Text('Source: ${row.sourceStartsOn} to ${row.sourceEndsOn}\nTarget: ${row.startsOn} to ${row.endsOn}')),
        SelectableText('Operation: ${review.operationId}'),
        SelectableText('Reviewed school day: ${review.reviewedSchoolDay}'),
        SelectableText('Reviewed timezone: ${review.reviewedTimezone}'),
        SelectableText('Fingerprint: ${review.expectedFingerprint}'),
        if(outcome==null)...[
          OutlinedButton(onPressed:busy?null:()=>setState((){_review=null;_confirmed=false;}),
            child:const Text('Edit explicit dates')),
          CheckboxListTile(value:_confirmed,onChanged:busy?null:(value)=>setState(()=>_confirmed=value==true),
            title:const Text('Confirm exactly these target term dates once')),
          FilledButton(onPressed:busy||!_confirmed?null:_confirm,child:const Text('Generate reviewed term plan once')),
        ],
        if(outcome==ReviewedTermCopyOutcome.uncertain)
          OutlinedButton(onPressed:busy?null:()=>_check(),child:const Text('Check recorded receipt only')),
      ],
      if(outcome!=null)Semantics(liveRegion:true,child:Text(switch(outcome){
        ReviewedTermCopyOutcome.recorded=>'The exact historical term plan receipt was verified. This does not establish current catalogue completeness.',
        ReviewedTermCopyOutcome.notSent=>'No generation request was sent. Reload the exact comparison to review again.',
        ReviewedTermCopyOutcome.uncertain=>'The recorded outcome could not be verified. Do not resend; use exact receipt recovery.',
      })),
      if(_receiptAvailable)...[
        const Divider(),const Text('Check an exact earlier recorded term receipt (read-only)'),
        TextField(controller:_operation,enabled:!busy,maxLength:36,decoration:const InputDecoration(labelText:'Operation ID')),
        TextField(controller:_day,enabled:!busy,maxLength:10,decoration:const InputDecoration(labelText:'Reviewed school day (YYYY-MM-DD)')),
        TextField(controller:_zone,enabled:!busy,maxLength:100,decoration:const InputDecoration(labelText:'Reviewed timezone')),
        TextField(controller:_fingerprint,enabled:!busy,maxLength:64,decoration:const InputDecoration(labelText:'Review fingerprint')),
        OutlinedButton(onPressed:busy?null:()=>_check(known:true),child:const Text('Check exact historical term receipt')),
      ],
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact reviewed term plan'),
    ]);
  }
}
