part of 'workspace_screen.dart';

class _ReviewedManualClassCreationView extends StatefulWidget {
  const _ReviewedManualClassCreationView({super.key,required this.school,required this.year,
    required this.runtime,required this.close});
  final SchoolMembership school;
  final AcademicYear year;
  final WorkspaceRuntime runtime;
  final VoidCallback close;
  @override
  State<_ReviewedManualClassCreationView> createState()=>_ReviewedManualClassCreationViewState();
}
class _ReviewedManualClassCreationViewState extends State<_ReviewedManualClassCreationView>{
  late final _school=widget.school;
  late final _year=widget.year;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  final _label=TextEditingController(),_section=TextEditingController();
  ReviewedClassCreation? _review;
  ReviewedClassCreationOutcome? _outcome;
  CancelToken? _pending;
  VoidCallback? _cleanup;
  bool _failed=false,_confirmed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.year,_year)&&
    identical(widget.runtime,_runtime)&&_session.phase==SessionPhase.signedIn&&
    !_session.protectedReadsSuspended&&_session.generation==_generation&&
    _session.protectedReadEpoch==_epoch&&_runtime.directory.canReviewClassCreation(_school,_year);
  void _clear(){
    _cleanup?.call();_cleanup=null;_pending?.cancel();_pending=null;
    _review?.forget();_review=null;_outcome=null;
    _label.clear();_section.clear();_failed=false;_confirmed=false;
  }
  void _changed(){if(mounted&&!_current)setState(_clear);}
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _ReviewedManualClassCreationView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();_label.dispose();_section.dispose();super.dispose();}
  Future<void> _prepare()async{
    if(!_current||_pending!=null||_review!=null||_outcome!=null)return;
    final proposal=ReviewedClassCreationProposal.prepare(_year,_label.text,_section.text);
    if(proposal==null){setState(()=>_failed=true);return;}
    final request=CancelToken();
    FocusScope.of(context).unfocus();
    setState((){_pending=request;_failed=false;_confirmed=false;});
    try{
      final lease=await _session.access();
      if(!_current||!identical(_pending,request)||request.isCancelled)return;
      _cleanup?.call();
      _cleanup=_session.registerAccessCleanup(lease,(){if(mounted)setState(_clear);});
      final review=await _runtime.directory.reviewManualClassCreation(_school,proposal,cancel:request);
      if(!_current||!identical(_pending,request)||request.isCancelled){review.forget();return;}
      setState((){_pending=null;_review=review;});
    }catch(_){
      if(!_current||!identical(_pending,request))return;
      setState((){_pending=null;_failed=true;});
    }
  }
  Future<void> _send({required bool recovery})async{
    final review=_review;
    if(!_current||_pending!=null||review==null||
        (recovery?(_outcome!=ReviewedClassCreationOutcome.uncertain||!review.mayCheck):
          (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmManualClassCreation(_school,review)))){
      return;
    }
    final request=CancelToken();
    setState((){_pending=request;_confirmed=false;});
    final result=recovery
      ?await _runtime.directory.checkManualClassCreation(_school,review,cancel:request)
      :await _runtime.directory.confirmManualClassCreation(_school,review,cancel:request);
    if(!_current||!identical(_pending,request)||request.isCancelled)return;
    setState((){
      _pending=null;_outcome=result;_label.clear();_section.clear();
      if(result!=ReviewedClassCreationOutcome.uncertain){review.forget();_review=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final review=_review,outcome=_outcome,busy=_pending!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.close,child:const Text('Return to academic year choices')),
      _Heading('Review creation of one class and section',_year.label),
      const Text('Create one exact configured class and section in the selected academic year. This does not assign learners or teachers, create a timetable, or change fees.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact class creation'),
      if(_failed)const Text('The exact unused class and section or current scope could not be verified. No creation confirmation was sent.'),
      if(review==null&&outcome==null&&!busy)...[
        TextField(controller:_label,maxLength:100,decoration:const InputDecoration(labelText:'New class label')),
        TextField(controller:_section,maxLength:80,decoration:const InputDecoration(labelText:'New section')),
        FilledButton(onPressed:_prepare,child:const Text('Request exact class creation review')),
      ],
      if(review!=null&&outcome==null&&!busy)...[
        const Text('Exact reviewed class and section'),
        Text('Class: ${review.label}'),
        Text('Section: ${review.section}'),
        const Text('The pair was unused at review. This is not a reservation. Current authority and exact unused-pair review will be checked again.'),
        CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
          title:const Text('I confirm creating this exact normalized class and section once.')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmManualClassCreation(_school,review)
          ?()=>_send(recovery:false):null,child:const Text('Confirm exact class creation')),
        OutlinedButton(onPressed:()=>setState((){review.forget();_review=null;_confirmed=false;}),
          child:const Text('Return without creating')),
      ],
      if(outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          ReviewedClassCreationOutcome.recorded=>'The exact new class and section were recorded and verified. No learner or teacher assignment is established.',
          ReviewedClassCreationOutcome.observed=>'A matching configured class and section were observed. This read-only check does not prove which attempt created it.',
          ReviewedClassCreationOutcome.notSent=>'No class creation confirmation was sent. Return to start a new deliberate review.',
          ReviewedClassCreationOutcome.uncertain=>'The class creation outcome could not be verified. Do not resend. Check the exact pair only.',
        })),
        if(outcome==ReviewedClassCreationOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_send(recovery:true),child:const Text('Check exact configured class and section only')),
      ],
    ]);
  }
}
