part of 'workspace_screen.dart';

class _StaffRecordedMarkReleaseView extends StatefulWidget{
  const _StaffRecordedMarkReleaseView({super.key,required this.school,required this.student,
    required this.runtime,required this.onBack});
  final SchoolMembership school;
  final StaffMarkStudent student;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_StaffRecordedMarkReleaseView> createState()=>_StaffRecordedMarkReleaseViewState();
}
class _StaffRecordedMarkReleaseViewState extends State<_StaffRecordedMarkReleaseView>{
  late final _school=widget.school;
  late final _student=widget.student;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  VoidCallback? _unregister;
  CancelToken? _request;
  ReviewedStaffRecordedMarkRelease? _review;
  StaffRecordedMarkReleaseOutcome? _outcome;
  bool _confirmed=false,_failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.student,_student)&&
    identical(widget.runtime,_runtime)&&_session.generation==_generation&&_session.protectedReadEpoch==_epoch&&
    _runtime.directory.canReviewStaffRecordedMarkRelease(_school,_student);
  void _clear(){
    _unregister?.call();_unregister=null;_request?.cancel();_request=null;
    _review?.forget();_review=null;_outcome=null;_confirmed=false;_failed=false;
  }
  void _changed(){if(mounted&&!_current)setState(_clear);}
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _StaffRecordedMarkReleaseView oldWidget){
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
      final result=await _runtime.directory.reviewStaffRecordedMarkRelease(_school,_student,cancel:request);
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
        (check?(_outcome!=StaffRecordedMarkReleaseOutcome.uncertain||!review.mayCheck):(!_confirmed||_outcome!=null))){
      return;
    }
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final result=check
      ?await _runtime.directory.checkStaffRecordedMarkRelease(_school,_student,review,cancel:request)
      :await _runtime.directory.confirmStaffRecordedMarkRelease(_school,_student,review,cancel:request);
    if(!_current||!identical(_request,request)||request.isCancelled)return;
    setState((){
      _request=null;_outcome=result;
      if(result!=StaffRecordedMarkReleaseOutcome.uncertain){_review?.forget();_review=null;}
    });
  }

  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final review=_review,busy=_request!=null,outcome=_outcome;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to exam roster')),
      const _Heading('Review release of an approved mark','Exact approved current version only'),
      const Text('Release records this approved version as eligible for existing authorized learner or guardian access. It does not change points, grade or approval, send a notice, confirm delivery or actual access, or establish attendance.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact private mark release'),
      if(_failed)const Text('The exact current approved and unreleased version or authority could not be verified. No release request was sent.'),
      if(!busy&&review==null&&outcome==null)
        FilledButton(onPressed:_load,child:const Text('Check exact approved mark for release')),
      if(!busy&&review!=null&&outcome==null)...[
        Text(review.studentName??''),Text(review.examTitle??''),
        Text('Approved recorded version ${review.version} · Revision ${review.revision}'),
        Text('Recorded status: ${review.status?.label}'),
        Text('Recorded points: ${review.points??'Not scored'} · Maximum: ${review.maximum}'),
        Text(review.releasedVersion==null?'No release recorded.':'Prior recorded released version: ${review.releasedVersion}.'),
        CheckboxListTile(value:_confirmed,onChanged:(value)=>setState(()=>_confirmed=value==true),
          title:const Text('I confirm releasing this exact approved current version only.')),
        FilledButton(onPressed:_confirmed?()=>_submit(check:false):null,child:const Text('Release reviewed mark version')),
      ],
      if(!busy&&outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          StaffRecordedMarkReleaseOutcome.recorded=>'Exact mark release recorded and verified by fresh read-back. This does not confirm delivery or actual access.',
          StaffRecordedMarkReleaseOutcome.observed=>'Matching recorded release observed in a read-only check. This does not establish which attempt recorded the release or actual access.',
          StaffRecordedMarkReleaseOutcome.notSent=>'No release request was sent by this confirmation. Return to verify the current mark.',
          StaffRecordedMarkReleaseOutcome.uncertain=>'The release outcome could not be verified. Do not submit again.',
        })),
        if(outcome==StaffRecordedMarkReleaseOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_submit(check:true),child:const Text('Check exact recorded release only')),
      ],
    ]);
  }
}
