part of 'workspace_screen.dart';

class _StaffMarkCorrectionView extends StatefulWidget{
  const _StaffMarkCorrectionView({super.key,required this.school,required this.student,
    required this.runtime,required this.onBack});
  final SchoolMembership school;
  final StaffMarkStudent student;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_StaffMarkCorrectionView> createState()=>_StaffMarkCorrectionViewState();
}
class _StaffMarkCorrectionViewState extends State<_StaffMarkCorrectionView>{
  late final _school=widget.school;
  late final _student=widget.student;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  final _points=TextEditingController();
  VoidCallback? _unregister;
  CancelToken? _request;
  ReviewedStaffMarkCorrection? _review;
  StaffMarkCorrectionIntent? _intent;
  StaffRecordedMarkStatus? _status;
  StaffMarkCorrectionOutcome? _outcome;
  bool _confirmed=false,_failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.student,_student)&&
    identical(widget.runtime,_runtime)&&_session.generation==_generation&&_session.protectedReadEpoch==_epoch&&
    _runtime.directory.canReviewStaffMarkCorrection(_school,_student);
  void _clear(){
    _unregister?.call();_unregister=null;_request?.cancel();_request=null;
    _review?.forget();_review=null;_intent=null;_status=null;_outcome=null;
    _points.clear();_confirmed=false;_failed=false;
  }
  void _changed(){if(mounted&&!_current)setState(_clear);}
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _StaffMarkCorrectionView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();_points.dispose();super.dispose();}
  Future<void> _load()async{
    if(!_current||_request!=null)return;
    final request=CancelToken();
    setState((){_clear();_request=request;});
    try{
      final lease=await _session.access();
      if(!_current||!identical(_request,request)||request.isCancelled)return;
      _unregister=_session.registerAccessCleanup(lease,(){if(mounted)setState(_clear);});
      final result=await _runtime.directory.reviewStaffMarkCorrection(_school,_student,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled||!_session.isCurrentBearer(lease)){
        result.forget();return;
      }
      setState((){_request=null;_review=result;});
    }catch(_){
      if(!_current||!identical(_request,request))return;
      setState((){_clear();_failed=true;});
    }
  }
  void _prepare(){
    final review=_review,status=_status;
    if(!_current||review==null||status==null||_request!=null)return;
    final intent=_runtime.directory.prepareStaffMarkCorrection(review,status,_points.text);
    setState((){_intent=intent;_confirmed=false;_failed=intent==null;});
  }
  Future<void> _submit({required bool check})async{
    final intent=_intent;
    if(!_current||intent==null||_request!=null||
        (check?(_outcome!=StaffMarkCorrectionOutcome.uncertain||!intent.mayCheck):(!_confirmed||_outcome!=null))){
      return;
    }
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final result=check
      ?await _runtime.directory.checkStaffMarkCorrection(_school,_student,intent,cancel:request)
      :await _runtime.directory.confirmStaffMarkCorrection(_school,_student,intent,cancel:request);
    if(!_current||!identical(_request,request)||request.isCancelled)return;
    setState((){
      _request=null;_outcome=result;_points.clear();_status=null;
      if(result!=StaffMarkCorrectionOutcome.uncertain){_review?.forget();_review=null;_intent=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final review=_review,intent=_intent,busy=_request!=null,outcome=_outcome;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to exam roster')),
      const _Heading('Review an existing private mark correction','One new private version only'),
      const Text('This changes an already-recorded mark, not exam attendance or sitting. Current approval is reset; any earlier recorded release remains unchanged. Nothing is approved, released or withdrawn by this action.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact existing mark'),
      if(_failed)const Text('The exact mark or proposed correction could not be verified. No correction request was sent.'),
      if(!busy&&review==null&&outcome==null)
        FilledButton(onPressed:_load,child:const Text('Check exact existing mark for correction')),
      if(!busy&&review!=null&&outcome==null)...[
        Text(review.studentName??''),
        Text(review.examTitle??''),
        Text('Recorded version ${review.version} · Revision ${review.revision}'),
        Text('Current status: ${review.status?.label}'),
        Text('Current points: ${review.points??'Not scored'} · Maximum: ${review.maximum}'),
        Text(review.approved?'Current version approved; correction resets approval.':'Current version not approved.'),
        Text(review.releasedVersion==null?'No release recorded.':'Version ${review.releasedVersion} remains recorded as released.'),
        if(intent==null)...[
          Wrap(spacing:8,runSpacing:8,children:[
            for(final status in StaffRecordedMarkStatus.values)
              ChoiceChip(label:Text(status.label),selected:_status==status,onSelected:(selected){
                if(selected)setState((){_status=status;_points.clear();_failed=false;});
              }),
          ]),
          if(_status==StaffRecordedMarkStatus.scored)
            TextField(controller:_points,keyboardType:const TextInputType.numberWithOptions(decimal:true),
              decoration:const InputDecoration(labelText:'Proposed points'),maxLength:9,autocorrect:false,enableSuggestions:false),
          FilledButton(onPressed:_status==null?null:_prepare,child:const Text('Review exact mark correction')),
        ]else...[
          Text('Proposed status: ${intent.status.label}'),
          Text('Proposed points: ${intent.points??'Not scored'}'),
          CheckboxListTile(value:_confirmed,onChanged:(value)=>setState(()=>_confirmed=value==true),
            title:const Text('I confirm saving one new private version of this exact recorded mark.')),
          FilledButton(onPressed:_confirmed?()=>_submit(check:false):null,child:const Text('Save reviewed mark correction')),
          OutlinedButton(onPressed:()=>setState((){_intent=null;_confirmed=false;}),child:const Text('Revise proposed correction')),
        ],
      ],
      if(!busy&&outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          StaffMarkCorrectionOutcome.recorded=>'Exact new private mark version confirmed by fresh read-back. Nothing was approved or released.',
          StaffMarkCorrectionOutcome.observed=>'Matching private version observed in a read-only check. This does not establish which attempt changed it.',
          StaffMarkCorrectionOutcome.notSent=>'No correction request was sent by this confirmation. Return to verify the current mark.',
          StaffMarkCorrectionOutcome.uncertain=>'The correction outcome could not be verified. Do not submit again.',
        })),
        if(outcome==StaffMarkCorrectionOutcome.uncertain&&intent?.mayCheck==true)
          OutlinedButton(onPressed:()=>_submit(check:true),child:const Text('Check exact recorded correction only')),
      ],
    ]);
  }
}
