part of 'workspace_screen.dart';

class _ClassCalendarEventDraftView extends StatefulWidget{
  const _ClassCalendarEventDraftView({super.key,required this.school,required this.runtime,
    required this.lease,required this.onBack,this.schoolWide=false});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final AccessLease lease;
  final VoidCallback onBack;
  final bool schoolWide;
  @override
  State<_ClassCalendarEventDraftView> createState()=>_ClassCalendarEventDraftViewState();
}
class _ClassCalendarEventDraftViewState extends State<_ClassCalendarEventDraftView>{
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _lease=widget.lease;
  late final _session=_runtime.session;
  late final _schoolWide=widget.schoolWide;
  VoidCallback? _unregister;
  CancelToken? _request;
  List<AcademicYear>? _years;
  AcademicYear? _year;
  ClassCalendarEventDraftOptions? _options;
  AcademicClass? _course;
  ReviewedClassCalendarEventDraft? _review;
  ClassCalendarEventDraftOutcome? _outcome;
  final _title=TextEditingController(),_start=TextEditingController(),_end=TextEditingController();
  bool _confirmed=false,_failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
    identical(widget.lease,_lease)&&widget.schoolWide==_schoolWide&&_school.canReviewClassCalendarEventDraft&&_session.isCurrentBearer(_lease);
  bool get _canUse=>_current&&_unregister!=null;
  void _clearText(){_title.clear();_start.clear();_end.clear();}
  void _clear(){
    _unregister?.call();_unregister=null;_request?.cancel();_request=null;
    _review?.forget();_review=null;_options?.forget();_options=null;_year=null;_years=null;_course=null;
    _confirmed=false;_failed=false;_outcome=null;_clearText();
  }
  void _changed(){if(mounted&&!_current){setState(_clear);}}
  @override
  void initState(){
    super.initState();_session.addListener(_changed);
    try{
      _unregister=_session.registerAccessCleanup(_lease,(){if(mounted){setState(_clear);}});
    }on NoWorkspaceSession{_clear();}
  }
  @override
  void didUpdateWidget(covariant _ClassCalendarEventDraftView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current){_clear();}
  }
  @override
  void dispose(){
    _session.removeListener(_changed);_clear();_title.dispose();_start.dispose();_end.dispose();super.dispose();
  }
  bool _accept(CancelToken request)=>_canUse&&identical(_request,request)&&!request.isCancelled;
  Future<void> _loadYears()async{
    if(!_canUse||_request!=null||_years!=null){return;}
    final request=CancelToken();
    setState((){_request=request;_failed=false;});
    try{
      final rows=await _runtime.directory.loadClassCalendarEventYears(_school,cancel:request);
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
      final options=_schoolWide
        ?await _runtime.directory.loadSchoolWideCalendarEventOptions(_school,year,cancel:request)
        :await _runtime.directory.loadClassCalendarEventOptions(_school,year,cancel:request);
      if(!_accept(request)||!identical(_year,year)){options.forget();return;}
      setState((){_request=null;_options=options;_years=null;});
    }catch(_){
      if(!_accept(request)){return;}
      setState((){_request=null;_failed=true;});
    }
  }
  Future<void> _prepare()async{
    final o=_options,c=_course;
    if(!_canUse||_request!=null||o==null||(!_schoolWide&&c==null)||_review!=null||_outcome!=null){return;}
    final request=CancelToken(),title=_title.text,start=_start.text,end=_end.text;
    setState((){_request=request;_failed=false;});
    try{
      final review=_schoolWide
        ?await _runtime.directory.reviewSchoolWideCalendarEventDraft(_school,o,title,start,end,cancel:request)
        :await _runtime.directory.reviewClassCalendarEventDraft(_school,o,c!,title,start,end,cancel:request);
      if(!_accept(request)){review.forget();return;}
      setState((){_request=null;_review=review;_clearText();});
    }catch(_){
      if(!_accept(request)){return;}
      setState((){_request=null;_failed=true;});
    }
  }
  bool _canConfirm(ReviewedClassCalendarEventDraft review)=>_schoolWide
    ?_runtime.directory.canConfirmSchoolWideCalendarEventDraft(_school,review)
    :_runtime.directory.canConfirmClassCalendarEventDraft(_school,review);
  Future<void> _send({required bool check})async{
    final review=_review;
    if(!_canUse||_request!=null||review==null||
        (check?(_outcome!=ClassCalendarEventDraftOutcome.uncertain||!review.mayCheck):
          (!_confirmed||_outcome!=null||!_canConfirm(review)))){
      return;
    }
    final request=CancelToken(),confirmed=_confirmed;
    setState((){_request=request;_confirmed=false;});
    final result=_schoolWide
      ?(check?await _runtime.directory.checkSchoolWideCalendarEventDraft(_school,review,cancel:request)
        :await _runtime.directory.confirmSchoolWideCalendarEventDraft(_school,review,confirmed:confirmed,cancel:request))
      :(check?await _runtime.directory.checkClassCalendarEventDraft(_school,review,cancel:request)
        :await _runtime.directory.confirmClassCalendarEventDraft(_school,review,confirmed:confirmed,cancel:request));
    if(!_accept(request)){return;}
    setState((){
      _request=null;_outcome=result;
      if(result!=ClassCalendarEventDraftOutcome.uncertain){
        _review?.forget();_review=null;_options?.forget();_options=null;_course=null;_year=null;
      }
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current){return const SizedBox.shrink();}
    final years=_years,year=_year,options=_options,course=_course,review=_review,
      text=review?.text,outcome=_outcome,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to staff calendar register')),
      _Heading(_schoolWide?'Create one private school-wide event draft':'Create one private class event draft',_school.displayName),
      Text(_schoolWide?'Choose one known academic year and explicit school dates. Only an ordinary private school-wide EVENT draft is requested. No class event, closure, publication, registration, or notification is requested.':'Choose one known class in an academic year and explicit school dates. Only an ordinary private EVENT draft is requested. No school-wide event, closure, publication, registration, or notification is requested.'),
      if(!_canUse)const Text('Return for a fresh private calendar review.'),
      if(busy)LinearProgressIndicator(semanticsLabel:_schoolWide?'Checking exact private school-wide event draft':'Checking exact private class event draft'),
      if(_failed)Text(_schoolWide?'The exact current year or proposed dates and title could not be verified. No creation request was sent.':'The exact current class, year or proposed dates and title could not be verified. No creation request was sent.'),
      if(_canUse&&!busy&&review==null&&outcome==null)...[
        if(years==null&&year==null)
          FilledButton(onPressed:_loadYears,child:const Text('Load event academic years')),
        if(years!=null&&year==null)...[
          const Text('Select the event academic year'),
          if(years.isEmpty)const Text('No academic years were returned.'),
          for(final y in years)
            ListTile(title:Text(y.label),onTap:()=>setState(()=>_year=y)),
        ],
        if(year!=null)Text('Selected academic year: ${year.label}'),
        if(year!=null&&options==null)
          FilledButton(onPressed:_loadOptions,child:Text(_schoolWide?'Check selected school-wide event year':'Load selected year event classes')),
        if(!_schoolWide&&options!=null&&course==null)...[
          const Text('Select the event class and section'),
          if(options.classes.isEmpty)const Text('No classes were returned.'),
          for(final c in options.classes)
            ListTile(title:Text('${c.label} · Section ${c.section}'),onTap:()=>setState(()=>_course=c)),
        ],
        if(_schoolWide?options!=null:course!=null)...[
          if(_schoolWide)const Text('Selected scope: Entire school (no class)')
          else if(course!=null)Text('Selected class: ${course.label} · Section ${course.section}'),
          TextField(controller:_title,maxLength:120,decoration:InputDecoration(labelText:_schoolWide?'School-wide event title':'Class event title')),
          TextField(controller:_start,maxLength:10,decoration:const InputDecoration(labelText:'Event start date (YYYY-MM-DD)')),
          TextField(controller:_end,maxLength:10,decoration:const InputDecoration(labelText:'Event end date (YYYY-MM-DD)')),
          FilledButton(onPressed:_prepare,child:Text(_schoolWide?'Review exact private school-wide event draft':'Review exact private class event draft')),
        ],
      ],
      if(_canUse&&review!=null&&text!=null&&outcome==null&&!busy)...[
        _Heading(_schoolWide?'Review exact proposed school-wide event draft':'Review exact proposed class event draft',
          _schoolWide?'${review.yearLabel} · Entire school (no class)':'${review.yearLabel} · ${review.classLabel} · Section ${review.section}'),
        Text(text.title),Text('${text.startsOn} to ${text.endsOn} (school dates)'),
        const Text('This review does not establish that a draft exists or reserve dates. The server applies its existing creation rules.'),
        CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
          title:Text(_schoolWide?'I confirm requesting this exact private school-wide EVENT draft once.':'I confirm requesting this exact private class EVENT draft once.')),
        FilledButton(onPressed:_confirmed&&_canConfirm(review)
          ?()=>_send(check:false):null,child:Text(_schoolWide?'Request reviewed school-wide event draft':'Request reviewed class event draft')),
      ],
      if(_canUse&&outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          ClassCalendarEventDraftOutcome.recorded=>_schoolWide?'Exact private school-wide event draft confirmed by its receipt and fresh read-back. No publication was requested.':'Exact private class event draft confirmed by its receipt and fresh read-back. No publication was requested.',
          ClassCalendarEventDraftOutcome.observed=>_schoolWide?'Matching private school-wide event draft observed by exact known-ID read only. This does not establish which attempt created it.':'Matching private class event draft observed by exact known-ID read only. This does not establish which attempt created it.',
          ClassCalendarEventDraftOutcome.notSent=>'No creation request was sent by this confirmation. Return for a fresh review.',
          ClassCalendarEventDraftOutcome.uncertain=>'The draft creation outcome could not be verified. Do not submit again.',
        })),
        if(outcome==ClassCalendarEventDraftOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_send(check:true),child:Text(_schoolWide?'Check exact known school-wide event draft only':'Check exact known class event draft only')),
      ],
    ]);
  }
}
