part of 'workspace_screen.dart';

class _AssignedCourseCreationView extends StatefulWidget {
  const _AssignedCourseCreationView({
    super.key,required this.school,required this.assigned,required this.runtime,
    required this.lease,required this.onBack,
  });
  final SchoolMembership school;
  final AssignedClass assigned;
  final WorkspaceRuntime runtime;
  final AccessLease lease;
  final VoidCallback onBack;
  @override
  State<_AssignedCourseCreationView> createState()=>_AssignedCourseCreationViewState();
}
class _AssignedCourseCreationViewState extends State<_AssignedCourseCreationView>{
  late final _school=widget.school;
  late final _assigned=widget.assigned;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _lease=widget.lease;
  final _title=TextEditingController(),_summary=TextEditingController();
  AssignedCourseCreationOptions? _options;
  AssignedCourseCreationSubject? _subject;
  ReviewedAssignedCourseCreation? _review;
  AssignedCourseCreationOutcome? _outcome;
  CancelToken? _request;
  VoidCallback? _unregister;
  bool _confirmed=false,_failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.assigned,_assigned)&&
    identical(widget.runtime,_runtime)&&identical(widget.lease,_lease)&&_school.canEditAssignedCourseDraft&&
    _session.isCurrentBearer(_lease);
  void _clear(){
    _request?.cancel();_request=null;_review?.forget();_review=null;
    _options?.forget();_options=null;_subject=null;_outcome=null;
    _title.clear();_summary.clear();_confirmed=false;_failed=false;
  }
  void _changed(){if(mounted&&!_current){setState(_clear);}}
  @override
  void initState(){
    super.initState();
    _session.addListener(_changed);
    try{
      _unregister=_session.registerAccessCleanup(_lease,(){
        if(mounted){setState(_clear);}
      });
    }on NoWorkspaceSession{_clear();}
  }
  @override
  void didUpdateWidget(covariant _AssignedCourseCreationView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current){_clear();}
  }
  @override
  void dispose(){
    _session.removeListener(_changed);_unregister?.call();_unregister=null;
    _clear();_title.dispose();_summary.dispose();super.dispose();
  }
  bool _pending(CancelToken request)=>_current&&identical(_request,request)&&!request.isCancelled;
  Future<void> _load()async{
    if(!_current||_request!=null){return;}
    final request=CancelToken();
    setState((){_clear();_request=request;});
    try{
      final options=await _runtime.directory.assignedCourseCreationOptions(_school,_assigned,cancel:request);
      if(!_pending(request)){options.forget();return;}
      setState((){_options=options;_request=null;});
    }catch(_){
      if(!_pending(request)){return;}
      setState((){_clear();_failed=true;});
    }
  }
  Future<void> _prepare()async{
    final options=_options,subject=_subject,title=_title.text,summary=_summary.text;
    if(!_current||_request!=null||options==null||subject==null){return;}
    if(reviewAssignedCourseCreationText(title,summary)==null){setState(()=>_failed=true);return;}
    final request=CancelToken();
    FocusScope.of(context).unfocus();
    setState((){_request=request;_failed=false;_confirmed=false;});
    try{
      final reviewed=await _runtime.directory.reviewAssignedCourseCreation(_school,_assigned,options,subject,title,summary,cancel:request);
      if(!_pending(request)){reviewed.forget();return;}
      setState((){_review=reviewed;_request=null;});
    }catch(_){
      if(!_pending(request)){return;}
      setState((){_clear();_failed=true;});
    }
  }
  Future<void> _send({required bool recovery})async{
    final review=_review;
    if(!_current||_request!=null||review==null||
        (recovery?(_outcome!=AssignedCourseCreationOutcome.uncertain||!review.mayCheck):
          (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmAssignedCourseCreation(_school,_assigned,review)))){return;}
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final result=recovery
      ?await _runtime.directory.checkAssignedCourseCreation(_school,_assigned,review,cancel:request)
      :await _runtime.directory.confirmAssignedCourseCreation(_school,_assigned,review,confirmed:true,cancel:request);
    if(!_pending(request)){return;}
    setState((){
      _request=null;_outcome=result;
      _title.clear();_summary.clear();_subject=null;
      // Uncertain trusted-ID recovery owns its options; do not forget them
      // until the outcome is terminal or the route closes/relocks.
      if(result!=AssignedCourseCreationOutcome.uncertain||!review.mayCheck){
        review.forget();_review=null;_options?.forget();_options=null;
      }
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current){return const SizedBox.shrink();}
    final options=_options,subject=_subject,review=_review,outcome=_outcome,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to class courses')),
      _Heading('Create one private assigned course draft','${_assigned.yearLabel} · ${_assigned.label} · ${_assigned.section}'),
      const Text('Create an empty private learning course only. No lesson append, publication, quiz, grade or learner access is requested.'),
      if(busy) const LinearProgressIndicator(semanticsLabel:'Checking exact private course creation'),
      if(_failed) const Text('The exact proposal or current scope could not be verified. No course creation request was sent.'),
      if(options==null&&outcome==null&&!busy)
        FilledButton(onPressed:_load,child:const Text('Load current course subject choices')),
      if(options!=null&&review==null&&outcome==null&&!busy)...[
        const Text('Select an exact current subject. None is chosen automatically.'),
        if(options.subjects.isEmpty) const Text('No current subject choices were returned.'),
        if(subject==null)
          for(final choice in options.subjects)
            ListTile(title:Text('${choice.code} · ${choice.label}'),onTap:()=>setState(()=>_subject=choice)),
        if(subject!=null)...[
          Text('Selected subject: ${subject.code} · ${subject.label}'),
          OutlinedButton(onPressed:()=>setState(()=>_subject=null),child:const Text('Change subject')),
          TextField(controller:_title,maxLength:140,decoration:const InputDecoration(labelText:'Private course title')),
          TextField(controller:_summary,maxLength:1200,minLines:3,maxLines:8,
            decoration:const InputDecoration(labelText:'Private course summary')),
          FilledButton(onPressed:_prepare,child:const Text('Review exact private course draft')),
        ],
      ],
      if(review!=null&&review.text!=null&&outcome==null&&!busy)...[
        const Text('Exact reviewed private course draft'),
        Text(review.subjectLabel??''),Text(review.text!.title),Text(review.text!.summary),
        const Text('The review is not a reservation. Current assignment and subject will be checked again. No lessons will be created.'),
        CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
          title:const Text('I confirm creating this exact private course draft once.')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmAssignedCourseCreation(_school,_assigned,review)
          ?()=>_send(recovery:false):null,child:const Text('Create reviewed private course draft')),
        OutlinedButton(onPressed:()=>setState((){review.forget();_review=null;_confirmed=false;}),
          child:const Text('Return without creating')),
      ],
      if(outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          AssignedCourseCreationOutcome.recorded=>'Exact empty private course draft confirmed by fresh read-back. No publication was requested.',
          AssignedCourseCreationOutcome.observed=>'Matching empty private course draft observed by its exact known ID. This does not establish which attempt created it.',
          AssignedCourseCreationOutcome.notSent=>'No course creation request was sent by this confirmation. Return for a fresh review.',
          AssignedCourseCreationOutcome.uncertain=>'The course creation outcome could not be verified. Do not resend or search by title.',
        })),
        if(outcome==AssignedCourseCreationOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_send(recovery:true),child:const Text('Check exact known course draft only')),
      ],
    ]);
  }
}
