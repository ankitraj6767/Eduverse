part of 'workspace_screen.dart';

class _StaffRecordedMarkApprovalView extends StatefulWidget{
  const _StaffRecordedMarkApprovalView({super.key,required this.school,required this.student,
    required this.runtime,required this.onBack});
  final SchoolMembership school;
  final StaffMarkStudent student;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_StaffRecordedMarkApprovalView> createState()=>_StaffRecordedMarkApprovalViewState();
}
class _StaffRecordedMarkApprovalViewState extends State<_StaffRecordedMarkApprovalView>{
  late final _school=widget.school;
  late final _student=widget.student;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  VoidCallback? _unregister;
  CancelToken? _request;
  ReviewedStaffRecordedMarkApproval? _review;
  StaffRecordedMarkApprovalOutcome? _outcome;
  bool _confirmed=false,_failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.student,_student)&&
    identical(widget.runtime,_runtime)&&_session.generation==_generation&&_session.protectedReadEpoch==_epoch&&
    _runtime.directory.canReviewStaffRecordedMarkApproval(_school,_student);
  void _clear(){
    _unregister?.call();_unregister=null;_request?.cancel();_request=null;
    _review?.forget();_review=null;_outcome=null;_confirmed=false;_failed=false;
  }
  void _changed(){if(mounted&&!_current)setState(_clear);}
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _StaffRecordedMarkApprovalView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();super.dispose();}
  Future<void> _load()async{
    if(!_current||_request!=null)return;
    final request=CancelToken();
    setState((){_clear();_request=request;});
    try{
      final lease=await _session.access();
      if(!_current||!identical(_request,request)||request.isCancelled)return;
      _unregister=_session.registerAccessCleanup(lease,(){if(mounted)setState(_clear);});
      final result=await _runtime.directory.reviewStaffRecordedMarkApproval(_school,_student,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled||!_session.isCurrentBearer(lease)){
        result.forget();return;
      }
      setState((){_request=null;_review=result;});
    }catch(_){
      if(!_current||!identical(_request,request))return;
      setState((){_clear();_failed=true;});
    }
  }

  Future<void> _submit({required bool check})async{
    final review=_review;
    if(!_current||review==null||_request!=null||
        (check?(_outcome!=StaffRecordedMarkApprovalOutcome.uncertain||!review.mayCheck):(!_confirmed||_outcome!=null))){
      return;
    }
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final result=check
      ?await _runtime.directory.checkStaffRecordedMarkApproval(_school,_student,review,cancel:request)
      :await _runtime.directory.confirmStaffRecordedMarkApproval(_school,_student,review,cancel:request);
    if(!_current||!identical(_request,request)||request.isCancelled)return;
    setState((){
      _request=null;_outcome=result;
      if(result!=StaffRecordedMarkApprovalOutcome.uncertain){_review?.forget();_review=null;}
    });
  }

  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final review=_review,busy=_request!=null,outcome=_outcome;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to exam roster')),
      const _Heading('Review an existing private mark approval','Exact current version only'),
      const Text('Approval does not change the recorded mark, maximum, status, or earlier release. This action does not release or withdraw a mark, confirm delivery, or establish exam attendance.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact private mark approval'),
      if(_failed)const Text('The exact current unapproved mark or authority could not be verified. No approval request was sent.'),
      if(!busy&&review==null&&outcome==null)
        FilledButton(onPressed:_load,child:const Text('Check exact mark for approval')),
      if(!busy&&review!=null&&outcome==null)...[
        Text(review.studentName??''),Text(review.examTitle??''),
        Text('Unapproved recorded version ${review.version} · Revision ${review.revision}'),
        Text('Recorded status: ${review.status?.label}'),
        Text('Recorded points: ${review.points??'Not scored'} · Maximum: ${review.maximum}'),
        Text(review.releasedVersion==null?'No release recorded.':'Version ${review.releasedVersion} remains recorded as released.'),
        CheckboxListTile(value:_confirmed,onChanged:(value)=>setState(()=>_confirmed=value==true),
          title:const Text('I confirm approving this exact current private mark version only.')),
        FilledButton(onPressed:_confirmed?()=>_submit(check:false):null,child:const Text('Approve reviewed mark version')),
      ],
      if(!busy&&outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          StaffRecordedMarkApprovalOutcome.recorded=>'Exact private mark approval confirmed by fresh read-back. No release was requested.',
          StaffRecordedMarkApprovalOutcome.observed=>'Matching recorded approval observed in a read-only check. This does not establish which attempt approved it.',
          StaffRecordedMarkApprovalOutcome.notSent=>'No approval request was sent by this confirmation. Return to verify the current mark.',
          StaffRecordedMarkApprovalOutcome.uncertain=>'The approval outcome could not be verified. Do not submit again.',
        })),
        if(outcome==StaffRecordedMarkApprovalOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_submit(check:true),child:const Text('Check exact recorded approval only')),
      ],
    ]);
  }
}
