part of 'workspace_screen.dart';

class _ReviewedManualExamDraftView extends StatefulWidget {
  const _ReviewedManualExamDraftView({super.key,required this.school,required this.runtime,required this.onBack});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_ReviewedManualExamDraftView> createState()=>_ReviewedManualExamDraftViewState();
}

class _ReviewedManualExamDraftViewState extends State<_ReviewedManualExamDraftView>{
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  AccessLease? _lease;
  VoidCallback? _unregister;
  CancelToken? _request;
  List<AcademicYear>? _years;
  AcademicYear? _year;
  ManualExamDraftOptions? _options;
  AcademicClass? _course;
  ManualExamDraftTerm? _term;
  ManualExamDraftSubject? _subject;
  ReviewedManualExamDraft? _review;
  ManualExamDraftOutcome? _outcome;
  final _title=TextEditingController(),_day=TextEditingController(),_start=TextEditingController(),
      _end=TextEditingController(),_room=TextEditingController();
  bool _confirmed=false,_failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
      _school.canReviewManualExamDraft&&_session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
      _session.generation==_generation&&_session.protectedReadEpoch==_epoch;
  bool get _canUse=>_current&&_lease!=null&&_session.isCurrentBearer(_lease!);
  void _clearText(){_title.clear();_day.clear();_start.clear();_end.clear();_room.clear();}
  void _clear(){
    _unregister?.call();_unregister=null;_lease=null;
    _request?.cancel();_request=null;_review?.forget();_review=null;_options?.forget();_options=null;
    _years=null;_year=null;_course=null;_term=null;_subject=null;_outcome=null;
    _confirmed=false;_failed=false;_clearText();
  }
  void _changed(){if(mounted&&!_current){setState(_clear);}}
  @override
  void initState(){super.initState();_session.addListener(_changed);unawaited(_prime());}
  Future<void> _prime()async{
    try{
      final lease=await _session.access();
      if(!_current||!_session.isCurrentBearer(lease)){return;}
      _unregister=_session.registerAccessCleanup(lease,(){if(mounted){setState(_clear);}});
      setState(()=>_lease=lease);
    }catch(_){if(mounted){setState(_clear);}}
  }
  @override
  void didUpdateWidget(covariant _ReviewedManualExamDraftView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current){_clear();}
  }
  @override
  void dispose(){
    _session.removeListener(_changed);_clear();
    _title.dispose();_day.dispose();_start.dispose();_end.dispose();_room.dispose();super.dispose();
  }
  bool _accept(CancelToken request)=>_canUse&&identical(_request,request)&&!request.isCancelled;
  Future<void> _loadYears()async{
    if(!_canUse||_request!=null||_years!=null){return;}
    final request=CancelToken();
    setState((){_request=request;_failed=false;});
    try{
      final rows=await _runtime.directory.loadManualExamDraftYears(_school,cancel:request);
      if(!_accept(request)){return;}
      setState((){_request=null;_years=rows;});
    }catch(_){
      if(!_accept(request)){return;}
      setState((){_request=null;_failed=true;});
    }
  }
  Future<void> _loadOptions()async{
    final year=_year;
    if(!_canUse||_request!=null||year==null||_options!=null||_years?.contains(year)!=true){return;}
    final request=CancelToken();
    setState((){_request=request;_failed=false;});
    try{
      final options=await _runtime.directory.loadManualExamDraftOptions(_school,year,cancel:request);
      if(!_accept(request)||!identical(_year,year)){options.forget();return;}
      setState((){_request=null;_options=options;_years=null;});
    }catch(_){
      if(!_accept(request)){return;}
      setState((){_request=null;_failed=true;});
    }
  }
  Future<void> _prepare()async{
    final o=_options,c=_course,t=_term,s=_subject;
    if(!_canUse||_request!=null||o==null||c==null||t==null||s==null||_review!=null||_outcome!=null){return;}
    final request=CancelToken();
    setState((){_request=request;_failed=false;});
    try{
      final r=await _runtime.directory.reviewManualExamDraft(_school,o,c,t,s,
        _title.text,_day.text,_start.text,_end.text,_room.text,cancel:request);
      if(!_accept(request)){r.forget();return;}
      setState((){_request=null;_review=r;_clearText();});
    }catch(_){
      if(!_accept(request)){return;}
      setState((){_request=null;_failed=true;});
    }
  }
  Future<void> _send({required bool check})async{
    final review=_review;
    if(!_canUse||_request!=null||review==null||
        (check?(_outcome!=ManualExamDraftOutcome.uncertain||!review.mayCheck):
          (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmManualExamDraft(_school,review)))){
      return;
    }
    final request=CancelToken();
    final confirmed=_confirmed;
    setState((){_request=request;_confirmed=false;});
    final result=check
      ?await _runtime.directory.checkManualExamDraft(_school,review,cancel:request)
      :await _runtime.directory.confirmManualExamDraft(_school,review,confirmed:confirmed,cancel:request);
    if(!_accept(request)){return;}
    setState((){
      _request=null;_outcome=result;
      if(result!=ManualExamDraftOutcome.uncertain){_review?.forget();_review=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current){return const SizedBox.shrink();}
    final years=_years,year=_year,options=_options,course=_course,term=_term,subject=_subject,
        review=_review,text=review?.text,outcome=_outcome,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to refreshed exam schedule')),
      _Heading('Create one private exam draft',_school.displayName),
      const Text('Dates and HH:mm times are school-local civil values, not device times. Review is not a reservation or clash, closure or availability check. The server applies its existing scheduling rules when creation is requested. No publication, marks, grades or notice is requested.'),
      if(!_canUse)const Text('Return for a fresh private exam review.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact private exam draft'),
      if(_failed)const Text('The current exact selections or proposed details could not be verified. No creation request was sent.'),
      if(_canUse&&!busy&&review==null&&outcome==null)...[
        if(years==null&&year==null)
          FilledButton(onPressed:_loadYears,child:const Text('Load exam academic years')),
        if(years!=null&&year==null)...[
          const Text('Select the exam academic year'),
          if(years.isEmpty)const Text('No academic years were returned.'),
          for(final y in years)
            ListTile(title:Text(y.label),onTap:()=>setState(()=>_year=y)),
        ],
        if(year!=null)Text('Selected academic year: ${year.label}'),
        if(year!=null&&options==null)
          FilledButton(onPressed:_loadOptions,child:const Text('Load selected year exam options')),
        if(options!=null&&course==null)...[
          const Text('Select the exam class and section'),
          for(final c in options.classes)
            ListTile(title:Text('${c.label} · Section ${c.section}'),onTap:()=>setState(()=>_course=c)),
          if(options.classes.isEmpty)const Text('No classes were returned.'),
        ],
        if(course!=null)Text('Selected class: ${course.label} · Section ${course.section}'),
        if(options!=null&&course!=null&&term==null)...[
          const Text('Select the exam term'),
          for(final t in options.terms)
            ListTile(title:Text(t.label),subtitle:Text('${t.startsOn.toIso8601String().split('T').first} to ${t.endsOn.toIso8601String().split('T').first}'),
              onTap:()=>setState(()=>_term=t)),
          if(options.terms.isEmpty)const Text('No terms were returned.'),
        ],
        if(term!=null)Text('Selected term: ${term.label}'),
        if(options!=null&&course!=null&&term!=null&&subject==null)...[
          const Text('Select the exam subject'),
          for(final s in options.subjects)
            ListTile(title:Text('${s.code} · ${s.label}'),onTap:()=>setState(()=>_subject=s)),
          if(options.subjects.isEmpty)const Text('No subjects were returned.'),
        ],
        if(subject!=null)Text('Selected subject: ${subject.label}'),
        if(course!=null&&term!=null&&subject!=null)...[
          TextField(controller:_title,maxLength:140,decoration:const InputDecoration(labelText:'Exam title')),
          TextField(controller:_day,maxLength:10,decoration:const InputDecoration(labelText:'Exam date (YYYY-MM-DD)')),
          TextField(controller:_start,maxLength:5,decoration:const InputDecoration(labelText:'Exam start (HH:mm)')),
          TextField(controller:_end,maxLength:5,decoration:const InputDecoration(labelText:'Exam end (HH:mm)')),
          TextField(controller:_room,maxLength:100,decoration:const InputDecoration(labelText:'Optional room label')),
          FilledButton(onPressed:_prepare,child:const Text('Review exact private exam draft')),
        ],
      ],
      if(_canUse&&review!=null&&text!=null&&outcome==null&&!busy)...[
        _Heading('Review exact proposed exam draft','${review.yearLabel} · ${review.classLabel} · Section ${review.section} · ${review.termLabel}'),
        Text('Subject: ${review.subjectLabel}'),
        Text(text.title),Text('${text.examOn} · ${text.startsAt} to ${text.endsAt}'),
        Text(text.room==null?'No room selected':'Room: ${text.room}'),
        const Text('This review only verifies the selected catalogue and proposed values. It does not establish eligibility or reserve a room or time.'),
        CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
          title:const Text('I confirm requesting this exact private exam draft once.')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmManualExamDraft(_school,review)
          ?()=>_send(check:false):null,child:const Text('Request reviewed exam draft')),
      ],
      if(_canUse&&outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          ManualExamDraftOutcome.recorded=>'Exact private exam draft confirmed by its receipt and fresh read-back. No publication was requested.',
          ManualExamDraftOutcome.observed=>'Matching private exam draft observed by exact known-ID read only. This does not establish which attempt created it.',
          ManualExamDraftOutcome.notSent=>'No creation request was sent by this confirmation. Return for a fresh review.',
          ManualExamDraftOutcome.uncertain=>'The draft creation outcome could not be verified. Do not submit again.',
        })),
        if(outcome==ManualExamDraftOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_send(check:true),child:const Text('Check exact known exam draft only')),
      ],
    ]);
  }
}
