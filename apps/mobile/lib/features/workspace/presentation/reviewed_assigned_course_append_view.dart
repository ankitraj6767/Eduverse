part of 'workspace_screen.dart';

class _AssignedCourseAppendView extends StatefulWidget {
  const _AssignedCourseAppendView({super.key,required this.school,required this.assigned,
    required this.choice,required this.runtime,required this.onBack});
  final SchoolMembership school;
  final AssignedClass assigned;
  final StaffAssignedCourse choice;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_AssignedCourseAppendView> createState()=>_AssignedCourseAppendViewState();
}

class _AssignedCourseAppendViewState extends State<_AssignedCourseAppendView>{
  late final _school=widget.school;
  late final _assigned=widget.assigned;
  late final _choice=widget.choice;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  final _title=TextEditingController(),_body=TextEditingController();
  AccessLease? _lease;
  VoidCallback? _unregister;
  ReviewedAssignedCourseAppend? _review;
  AssignedCourseAppendOutcome? _outcome;
  CancelToken? _request;
  bool _confirmed=false,_failed=false;

  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.assigned,_assigned)&&
    identical(widget.choice,_choice)&&identical(widget.runtime,_runtime)&&_school.canEditAssignedCourseDraft&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
    _session.generation==_generation&&_session.protectedReadEpoch==_epoch;
  bool get _canUse=>_current&&_lease!=null&&_session.isCurrentBearer(_lease!);
  void _clear(){
    _unregister?.call();_unregister=null;_lease=null;_request?.cancel();_request=null;
    _review?.forget();_review=null;_outcome=null;_confirmed=false;_failed=false;
    _title.clear();_body.clear();
  }
  void _changed(){
    if(mounted&&!_current) setState(_clear);
  }
  @override
  void initState(){super.initState();_session.addListener(_changed);_prime();}
  Future<void> _prime()async{
    try{
      final lease=await _session.access();
      if(!_current||!_session.isCurrentBearer(lease))return;
      _unregister=_session.registerAccessCleanup(lease,(){if(mounted)setState(_clear);});
      setState(()=>_lease=lease);
    }catch(_){
      if(mounted)setState(_clear);
    }
  }
  @override
  void didUpdateWidget(covariant _AssignedCourseAppendView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){
    _session.removeListener(_changed);_clear();_title.dispose();_body.dispose();super.dispose();
  }

  Future<void> _load()async{
    if(!_canUse||_request!=null||_review!=null||_outcome!=null)return;
    final title=_title.text,body=_body.text,request=CancelToken(),lease=_lease!;
    if(reviewAssignedCourseAppendText(title,body)==null){setState(()=>_failed=true);return;}
    setState((){_failed=false;_request=request;});
    try{
      final reviewed=await _runtime.directory.reviewAssignedCourseAppend(_school,_assigned,_choice,title,body,cancel:request);
      if(!_canUse||!identical(_request,request)||request.isCancelled||!_session.isCurrentBearer(lease)){
        reviewed.forget();return;
      }
      setState((){_request=null;_review=reviewed;_title.clear();_body.clear();});
    }catch(_){
      if(!_canUse||!identical(_request,request))return;
      setState((){_request=null;_title.clear();_body.clear();_failed=true;});
    }
  }
  Future<void> _submit({required bool check})async{
    final review=_review;
    if(!_canUse||_request!=null||review==null||
        (!check&&(!_confirmed||_outcome!=null))||
        (check&&(_outcome!=AssignedCourseAppendOutcome.uncertain||!review.mayCheck))){
      return;
    }
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final result=check
      ?await _runtime.directory.checkAssignedCourseAppend(_school,_assigned,review,cancel:request)
      :await _runtime.directory.confirmAssignedCourseAppend(_school,_assigned,review,cancel:request);
    if(!_canUse||!identical(_request,request)||request.isCancelled)return;
    setState((){
      _request=null;_outcome=result;
      if(result!=AssignedCourseAppendOutcome.uncertain){_review?.forget();_review=null;}
    });
  }

  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final review=_review,text=review?.reviewedText,outcome=_outcome,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to class courses')),
      _Heading('Append one private draft lesson','${_assigned.yearLabel} · ${_assigned.label} · ${_assigned.section}'),
      const Text('Append exactly one new lesson after the saved ordered lessons. This does not publish, archive, edit older lessons or establish learner delivery.'),
      if(!_canUse)const Text('Return for a fresh private course review.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact ordered draft lesson'),
      if(_failed)const Text('The proposed text, exact saved draft or current authority could not be verified. No append request was sent.'),
      if(_canUse&&review==null&&outcome==null&&!busy)...[
        TextField(controller:_title,maxLength:140,decoration:const InputDecoration(labelText:'New lesson title')),
        TextField(controller:_body,maxLength:18000,minLines:3,maxLines:6,
          decoration:const InputDecoration(labelText:'New lesson body')),
        FilledButton(onPressed:_load,child:const Text('Check exact draft and review new lesson')),
      ],
      if(_canUse&&review!=null&&text!=null&&outcome==null&&!busy)...[
        Text('Private draft revision ${review.revision}'),
        Text(review.courseTitle??''),
        Text('Persisted ordered lessons: ${review.lessonTitles.length}'),
        for(final (index,title) in review.lessonTitles.indexed) Text('${index+1}. $title'),
        Text('New lesson position: ${review.nextPosition}'),
        const Text('Proposed lesson title'),Text(text.title),
        const Text('Proposed lesson body'),Text(text.body),
        CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
          title:const Text('I confirm appending this one exact lesson to the private draft.')),
        FilledButton(onPressed:_confirmed?()=>_submit(check:false):null,
          child:const Text('Append reviewed private lesson')),
      ],
      if(_canUse&&outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          AssignedCourseAppendOutcome.recorded=>'Exact new private lesson confirmed by fresh read-back. No course publication was requested.',
          AssignedCourseAppendOutcome.observed=>'Matching new private lesson observed in a read-only check. This does not establish which attempt added it.',
          AssignedCourseAppendOutcome.notSent=>'No append request was sent by this confirmation. Return for a fresh course review.',
          AssignedCourseAppendOutcome.uncertain=>'The append outcome could not be verified. Do not submit again.',
        })),
        if(outcome==AssignedCourseAppendOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_submit(check:true),child:const Text('Check exact recorded lesson only')),
      ],
    ]);
  }
}
