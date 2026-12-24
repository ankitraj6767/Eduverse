part of 'workspace_screen.dart';

class _AssignedCourseArchiveView extends StatefulWidget {
  const _AssignedCourseArchiveView({super.key,required this.school,
    required this.assigned,required this.choice,required this.runtime,required this.lease,required this.onBack});
  final SchoolMembership school;
  final AssignedClass assigned;
  final StaffAssignedCourse choice;
  final WorkspaceRuntime runtime;
  final AccessLease lease;
  final VoidCallback onBack;
  @override
  State<_AssignedCourseArchiveView> createState()=>_AssignedCourseArchiveViewState();
}

class _AssignedCourseArchiveViewState extends State<_AssignedCourseArchiveView>{
  late final _school=widget.school;
  late final _assigned=widget.assigned;
  late final _choice=widget.choice;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _lease=widget.lease;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  VoidCallback? _unregister;
  ReviewedAssignedCourseArchive? _review;
  AssignedCourseArchiveOutcome? _outcome;
  CancelToken? _request;
  bool _confirmed=false,_failed=false;

  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.assigned,_assigned)&&
    identical(widget.choice,_choice)&&identical(widget.runtime,_runtime)&&_school.canEditAssignedCourseDraft&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
    _session.generation==_generation&&_session.protectedReadEpoch==_epoch&&
    identical(widget.lease,_lease)&&_session.isCurrentBearer(_lease);
  void _clear(){
    _unregister?.call();_unregister=null;
    _request?.cancel();_request=null;
    _review?.forget();_review=null;_outcome=null;_confirmed=false;_failed=false;
  }
  void _changed(){
    if(mounted&&!_current) setState(_clear);
  }
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _AssignedCourseArchiveView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();super.dispose();}

  Future<void> _load()async{
    if(!_current||_request!=null)return;
    final request=CancelToken();
    setState((){_clear();_request=request;});
    try{
      final lease=_lease;
      if(!_current||!identical(_request,request)||request.isCancelled)return;
      _unregister=_session.registerAccessCleanup(lease,(){
        if(mounted)setState(_clear);
      });
      final reviewed=await _runtime.directory.reviewAssignedCourseArchive(_school,_assigned,_choice,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled||!_session.isCurrentBearer(lease)){
        reviewed.forget();return;
      }
      setState((){_request=null;_review=reviewed;});
    }catch(_){
      if(!_current||!identical(_request,request))return;
      setState((){_clear();_failed=true;});
    }
  }

  Future<void> _submit({required bool check})async{
    final review=_review;
    if(!_current||_request!=null||review==null||
        (!check&&(!_confirmed||_outcome!=null))||
        (check&&(_outcome!=AssignedCourseArchiveOutcome.uncertain||!review.mayCheck))){
      return;
    }
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final result=check
      ?await _runtime.directory.checkAssignedCourseArchive(_school,_assigned,review,cancel:request)
      :await _runtime.directory.confirmAssignedCourseArchive(_school,_assigned,review,confirmed:true,cancel:request);
    if(!_current||!identical(_request,request)||request.isCancelled)return;
    setState((){
      _request=null;_outcome=result;
      if(result!=AssignedCourseArchiveOutcome.uncertain){
        _review?.forget();_review=null;
      }
    });
  }

  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final review=_review,outcome=_outcome,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to class courses')),
      _Heading('Review and archive existing published course','${_assigned.yearLabel} · ${_assigned.label} · ${_assigned.section}'),
      const Text('Archiving changes the existing course publication under current access rules. It does not delete recorded lessons or establish any change in learner progress, grade or delivery.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact course archive'),
      if(_failed)const Text('The exact published course, current authority or persisted lessons could not be verified. No archive request was sent.'),
      if(review==null&&outcome==null&&!busy)
        FilledButton(onPressed:_load,child:const Text('Check selected published course for archive')),
      if(review!=null&&outcome==null&&!busy)...[
        Text('Published course revision ${review.revision}'),
        Text(review.title??''),Text(review.subject??''),Text(review.summary??''),
        Text('Persisted ordered lessons: ${review.lessonTitles.length}'),
        for(final (index,title) in review.lessonTitles.indexed) Text('${index+1}. $title'),
        CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
          title:const Text('I confirm archiving only this exact published course.')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmAssignedCourseArchive(_school,_assigned,review)?()=>_submit(check:false):null,
          child:const Text('Archive reviewed course')),
      ],
      if(outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          AssignedCourseArchiveOutcome.recorded=>'Exact archived course and unchanged lessons confirmed by fresh read-back. No learner progress change is established.',
          AssignedCourseArchiveOutcome.observed=>'Matching archived revision observed in a read-only check. This does not establish which attempt changed it.',
          AssignedCourseArchiveOutcome.notSent=>'No archive request was sent by this confirmation. Return for a fresh course review.',
          AssignedCourseArchiveOutcome.uncertain=>'The archive outcome could not be verified. Do not submit again.',
        })),
        if(outcome==AssignedCourseArchiveOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_submit(check:true),child:const Text('Check exact recorded archive only')),
      ],
    ]);
  }
}
