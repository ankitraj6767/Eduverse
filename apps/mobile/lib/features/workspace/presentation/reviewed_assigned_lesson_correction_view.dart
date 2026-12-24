part of 'workspace_screen.dart';

class _AssignedLessonCorrectionView extends StatefulWidget {
  const _AssignedLessonCorrectionView({super.key,required this.school,required this.assigned,
    required this.choice,required this.runtime,required this.onBack});
  final SchoolMembership school;
  final AssignedClass assigned;
  final StaffAssignedCourse choice;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_AssignedLessonCorrectionView> createState()=>_AssignedLessonCorrectionViewState();
}

class _AssignedLessonCorrectionViewState extends State<_AssignedLessonCorrectionView>{
  late final _school=widget.school;
  late final _assigned=widget.assigned;
  late final _choice=widget.choice;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  AccessLease? _lease;
  VoidCallback? _unregister;
  CancelToken? _request;
  AssignedLessonCorrectionOptions? _options;
  AssignedDraftLessonChoice? _selected;
  ReviewedAssignedLessonCorrection? _review;
  AssignedLessonCorrectionOutcome? _outcome;
  final _title=TextEditingController(),_body=TextEditingController();
  bool _confirmed=false,_failed=false;
  bool get _current=>mounted&&identical(_school,widget.school)&&identical(_assigned,widget.assigned)&&
    identical(_choice,widget.choice)&&identical(_runtime,widget.runtime)&&_school.canEditAssignedCourseDraft&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
    _session.generation==_generation&&_session.protectedReadEpoch==_epoch;
  bool get _canUse=>_current&&_lease!=null&&_session.isCurrentBearer(_lease!);
  void _clear(){
    _unregister?.call();_unregister=null;_lease=null;
    _request?.cancel();_request=null;_review?.forget();_review=null;_options?.forget();_options=null;
    _selected=null;_outcome=null;_confirmed=false;_failed=false;_title.clear();_body.clear();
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
  void didUpdateWidget(covariant _AssignedLessonCorrectionView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current){_clear();}
  }
  @override
  void dispose(){
    _session.removeListener(_changed);_clear();
    _title.dispose();_body.dispose();super.dispose();
  }
  bool _accept(CancelToken request)=>_canUse&&identical(_request,request)&&!request.isCancelled;
  Future<void> _load()async{
    if(!_canUse||_request!=null||_options!=null||_review!=null||_outcome!=null){return;}
    final request=CancelToken();
    setState((){_request=request;_failed=false;});
    try{
      final options=await _runtime.directory.loadAssignedLessonCorrectionOptions(_school,_assigned,_choice,cancel:request);
      if(!_accept(request)){options.forget();return;}
      setState((){_request=null;_options=options;});
    }catch(_){
      if(!_accept(request)){return;}
      setState((){_request=null;_failed=true;});
    }
  }
  void _select(AssignedDraftLessonChoice lesson){
    final title=lesson.title,body=lesson.body;
    if(!_canUse||_request!=null||_options?.lessons.contains(lesson)!=true||title==null||body==null||
        _selected!=null||_review!=null||_outcome!=null){return;}
    setState((){_selected=lesson;_title.text=title;_body.text=body;_failed=false;});
  }
  Future<void> _prepare()async{
    final options=_options,selected=_selected;
    if(!_canUse||_request!=null||options==null||selected==null||_review!=null||_outcome!=null){return;}
    final request=CancelToken(),title=_title.text,body=_body.text;
    setState((){_request=request;_failed=false;});
    try{
      final review=await _runtime.directory.reviewAssignedLessonCorrection(_school,_assigned,options,selected,title,body,cancel:request);
      if(!_accept(request)){review.forget();return;}
      setState((){_request=null;_review=review;_title.clear();_body.clear();});
    }catch(_){
      if(!_accept(request)){return;}
      setState((){_request=null;_failed=true;});
    }
  }
  Future<void> _send({required bool check})async{
    final review=_review;
    if(!_canUse||_request!=null||review==null||
        (check?(_outcome!=AssignedLessonCorrectionOutcome.uncertain||!review.mayCheck):
          (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmAssignedLessonCorrection(_school,_assigned,review)))){
      return;
    }
    final request=CancelToken(),confirmed=_confirmed;
    setState((){_request=request;_confirmed=false;});
    final result=check
      ?await _runtime.directory.checkAssignedLessonCorrection(_school,_assigned,review,cancel:request)
      :await _runtime.directory.confirmAssignedLessonCorrection(_school,_assigned,review,confirmed:confirmed,cancel:request);
    if(!_accept(request)){return;}
    setState((){
      _request=null;_outcome=result;
      if(result!=AssignedLessonCorrectionOutcome.uncertain){
        _review?.forget();_review=null;_options?.forget();_options=null;_selected=null;
      }
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current){return const SizedBox.shrink();}
    final options=_options,selected=_selected,review=_review,text=review?.text,outcome=_outcome,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to class courses')),
      _Heading('Correct one existing private draft lesson','${_assigned.yearLabel} · ${_assigned.label} · Section ${_assigned.section}'),
      const Text('Only the exact existing lesson title and body may change. Course metadata, lesson order, other lessons and publication do not change through this action.'),
      if(!_canUse)const Text('Return for a fresh private course review.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact existing draft lesson'),
      if(_failed)const Text('The selected draft, proposed changes or current authority could not be verified. No correction request was sent.'),
      if(_canUse&&!busy&&review==null&&outcome==null)...[
        if(options==null)
          FilledButton(onPressed:_load,child:const Text('Load exact existing draft lessons')),
        if(options!=null&&selected==null)...[
          Text('Private course: ${options.courseTitle} · Revision ${options.revision}'),
          const Text('Select one exact existing lesson'),
          for(final lesson in options.lessons)
            ListTile(title:Text('${lesson.position}. ${lesson.title}'),onTap:()=>_select(lesson)),
        ],
        if(selected!=null)...[
          Text('Selected lesson position: ${selected.position}'),
          const Text('Existing title'),Text(selected.title??''),
          const Text('Existing body'),Text(selected.body??''),
          TextField(controller:_title,maxLength:140,decoration:const InputDecoration(labelText:'Corrected lesson title')),
          TextField(controller:_body,maxLength:18000,minLines:3,maxLines:6,
            decoration:const InputDecoration(labelText:'Corrected lesson body')),
          FilledButton(onPressed:_prepare,child:const Text('Review exact lesson correction')),
        ],
      ],
      if(_canUse&&review!=null&&text!=null&&outcome==null&&!busy)...[
        _Heading('Review existing lesson correction','Lesson position ${review.position} · Private DRAFT'),
        const Text('Before title'),Text(review.priorTitle??''),
        const Text('Before body'),Text(review.priorBody??''),
        const Text('After title'),Text(text.title),
        const Text('After body'),Text(text.body),
        CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
          title:const Text('I confirm correcting only this exact existing private lesson.')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmAssignedLessonCorrection(_school,_assigned,review)
          ?()=>_send(check:false):null,child:const Text('Request reviewed lesson correction')),
      ],
      if(_canUse&&outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          AssignedLessonCorrectionOutcome.recorded=>'Exact existing lesson correction confirmed by fresh whole-course read-back. No publication was requested.',
          AssignedLessonCorrectionOutcome.observed=>'Matching existing lesson correction observed by a read-only check. This does not establish which attempt changed it.',
          AssignedLessonCorrectionOutcome.notSent=>'No correction request was sent by this confirmation. Return for a fresh course review.',
          AssignedLessonCorrectionOutcome.uncertain=>'The correction outcome could not be verified. Do not submit again.',
        })),
        if(outcome==AssignedLessonCorrectionOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_send(check:true),child:const Text('Check exact recorded lesson correction only')),
      ],
    ]);
  }
}
