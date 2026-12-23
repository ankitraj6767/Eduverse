part of 'workspace_screen.dart';

class _AssignedCourseDraftEditView extends StatefulWidget {
  const _AssignedCourseDraftEditView({super.key,required this.school,
    required this.assigned,required this.choice,required this.runtime,required this.onBack});
  final SchoolMembership school;
  final AssignedClass assigned;
  final StaffAssignedCourse choice;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_AssignedCourseDraftEditView> createState()=>_AssignedCourseDraftEditViewState();
}

class _AssignedCourseDraftEditViewState extends State<_AssignedCourseDraftEditView> {
  late final _school=widget.school;
  late final _assigned=widget.assigned;
  late final _choice=widget.choice;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _account=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  final _title=TextEditingController(),_summary=TextEditingController();
  ReviewedAssignedCourseDraft? _review;
  AssignedCourseDraftIntent? _intent;
  AssignedCourseDraftOutcome? _outcome;
  CancelToken? _request;
  bool _confirmed=false,_failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.assigned,_assigned)&&
      identical(widget.choice,_choice)&&identical(widget.runtime,_runtime)&&_school.canEditAssignedCourseDraft&&
      _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
      _session.generation==_account&&_session.protectedReadEpoch==_epoch;
  void _clear(){
    _request?.cancel();_request=null;_review?.forget();_review=null;_intent=null;_outcome=null;
    _title.clear();_summary.clear();_confirmed=false;_failed=false;
  }
  void _changed(){
    if(mounted&&!_current) setState(_clear);
  }
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _AssignedCourseDraftEditView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();_title.dispose();_summary.dispose();super.dispose();}

  Future<void> _load()async{
    if(!_current||_request!=null)return;
    final token=CancelToken();
    setState((){_clear();_request=token;});
    try{
      final review=await _runtime.directory.reviewAssignedCourseDraft(_school,_assigned,_choice,cancel:token);
      if(!_current||!identical(_request,token)||token.isCancelled){review.forget();return;}
      setState((){
        _request=null;_review=review;_title.text=review.title??'';_summary.text=review.summary??'';
      });
    }catch(_){
      if(!_current||!identical(_request,token))return;
      setState((){_clear();_failed=true;});
    }
  }
  void _prepare(){
    final review=_review;
    if(!_current||_request!=null||review==null)return;
    final intent=_runtime.directory.prepareAssignedCourseDraft(review,_title.text,_summary.text);
    setState((){_intent=intent;_failed=intent==null;_confirmed=false;});
  }
  Future<void> _save({required bool recover})async{
    final intent=_intent;
    if(!_current||_request!=null||intent==null||
        (!recover&&(!_confirmed||_outcome!=null))||
        (recover&&(_outcome!=AssignedCourseDraftOutcome.uncertain||!intent.mayCheck))) {
      return;
    }
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final outcome=recover
      ?await _runtime.directory.checkAssignedCourseDraft(_school,_assigned,intent,cancel:request)
      :await _runtime.directory.confirmAssignedCourseDraft(_school,_assigned,intent,cancel:request);
    if(!_current||!identical(_request,request)||request.isCancelled)return;
    setState((){
      _request=null;_outcome=outcome;_title.clear();_summary.clear();
      if(outcome!=AssignedCourseDraftOutcome.uncertain){_review?.forget();_review=null;_intent=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final review=_review,intent=_intent,outcome=_outcome,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to class courses')),
      _Heading('Edit existing private course draft','${_assigned.yearLabel} · ${_assigned.label} · ${_assigned.section}'),
      const Text('Only the title and summary can change. Lessons, subject, private draft status and learner access are not modified.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact private draft'),
      if(_failed)const Text('The exact draft or proposed text could not be verified. No edit request was sent.'),
      if(review==null&&outcome==null&&!busy)
        FilledButton(onPressed:_load,child:const Text('Check selected existing draft')),
      if(review!=null&&outcome==null&&!busy)...[
        Text('Draft revision ${review.revision}'),
        if(intent==null)...[
          TextField(controller:_title,maxLength:140,decoration:const InputDecoration(labelText:'Draft title')),
          TextField(controller:_summary,maxLength:1200,minLines:3,maxLines:6,
            decoration:const InputDecoration(labelText:'Draft summary')),
          FilledButton(onPressed:_prepare,child:const Text('Review proposed draft text')),
        ]else...[
          const Text('Current title'),Text(review.title??''),
          const Text('Current summary'),Text(review.summary??''),
          const Text('Proposed title'),Text(intent.text.title),
          const Text('Proposed summary'),Text(intent.text.summary),
          CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
            title:const Text('I confirm changing only this exact private draft text.')),
          FilledButton(onPressed:_confirmed?()=>_save(recover:false):null,
            child:const Text('Save reviewed draft text')),
          OutlinedButton(onPressed:()=>setState((){_intent=null;_confirmed=false;}),
            child:const Text('Revise proposed text')),
        ],
      ],
      if(outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          AssignedCourseDraftOutcome.recorded=>'Exact private draft edit confirmed by fresh read-back. No publication was requested.',
          AssignedCourseDraftOutcome.observed=>'Matching private draft observed in a read-only check. This does not establish which attempt changed it.',
          AssignedCourseDraftOutcome.notSent=>'No edit request was sent by this confirmation. Return for a fresh course review.',
          AssignedCourseDraftOutcome.uncertain=>'The edit outcome could not be verified. Do not submit again.',
        })),
        if(outcome==AssignedCourseDraftOutcome.uncertain&&intent?.mayCheck==true)
          OutlinedButton(onPressed:()=>_save(recover:true),child:const Text('Check exact recorded draft only')),
      ],
    ]);
  }
}
