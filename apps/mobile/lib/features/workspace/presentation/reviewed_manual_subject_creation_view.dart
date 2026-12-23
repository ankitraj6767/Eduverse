part of 'workspace_screen.dart';

class _ReviewedManualSubjectCreationView extends StatefulWidget {
  const _ReviewedManualSubjectCreationView({super.key,required this.school,required this.year,
    required this.runtime,required this.close});
  final SchoolMembership school;
  final AcademicYear year;
  final WorkspaceRuntime runtime;
  final VoidCallback close;
  @override
  State<_ReviewedManualSubjectCreationView> createState()=>_ReviewedManualSubjectCreationViewState();
}
class _ReviewedManualSubjectCreationViewState extends State<_ReviewedManualSubjectCreationView>{
  late final _school=widget.school;
  late final _year=widget.year;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  final _code=TextEditingController(),_label=TextEditingController();
  ReviewedSubjectCreation? _review;
  ReviewedSubjectCreationOutcome? _outcome;
  CancelToken? _pending;
  VoidCallback? _cleanup;
  bool _failed=false,_confirmed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.year,_year)&&
    identical(widget.runtime,_runtime)&&_session.phase==SessionPhase.signedIn&&
    !_session.protectedReadsSuspended&&_session.generation==_generation&&
    _session.protectedReadEpoch==_epoch&&_runtime.directory.canReviewSubjectCreation(_school,_year);
  void _clear(){
    _cleanup?.call();_cleanup=null;_pending?.cancel();_pending=null;
    _review?.forget();_review=null;_outcome=null;
    _code.clear();_label.clear();_failed=false;_confirmed=false;
  }
  void _changed(){if(mounted&&!_current)setState(_clear);}
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _ReviewedManualSubjectCreationView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();_code.dispose();_label.dispose();super.dispose();}
  Future<void> _prepare()async{
    if(!_current||_pending!=null||_review!=null||_outcome!=null)return;
    final proposal=ReviewedSubjectCreationProposal.prepare(_school,_year,_code.text,_label.text);
    if(proposal==null){setState(()=>_failed=true);return;}
    final request=CancelToken();
    FocusScope.of(context).unfocus();
    setState((){_pending=request;_failed=false;_confirmed=false;});
    try{
      final lease=await _session.access();
      if(!_current||!identical(_pending,request)||request.isCancelled)return;
      _cleanup?.call();
      _cleanup=_session.registerAccessCleanup(lease,(){if(mounted)setState(_clear);});
      final review=await _runtime.directory.reviewManualSubjectCreation(_school,proposal,cancel:request);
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
        (recovery?(_outcome!=ReviewedSubjectCreationOutcome.uncertain||!review.mayCheck):
          (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmManualSubjectCreation(_school,review)))){
      return;
    }
    final request=CancelToken();
    setState((){_pending=request;_confirmed=false;});
    final result=recovery
      ?await _runtime.directory.checkManualSubjectCreation(_school,review,cancel:request)
      :await _runtime.directory.confirmManualSubjectCreation(_school,review,cancel:request);
    if(!_current||!identical(_pending,request)||request.isCancelled)return;
    setState((){
      _pending=null;_outcome=result;_code.clear();_label.clear();
      if(result!=ReviewedSubjectCreationOutcome.uncertain){review.forget();_review=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final review=_review,outcome=_outcome,busy=_pending!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.close,child:const Text('Return to academic year choices')),
      _Heading('Review creation of one academic subject',_year.label),
      const Text('Create one configured subject in this selected academic year. Enter a code and label explicitly. No subject group, class, learner or teacher assignment, rollover, timetable or fee change is requested.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact academic-subject creation'),
      if(_failed)const Text('The exact unused subject code and label or current scope could not be verified. No creation confirmation was sent.'),
      if(review==null&&outcome==null&&!busy)...[
        TextField(controller:_code,maxLength:24,autocorrect:false,enableSuggestions:false,decoration:const InputDecoration(labelText:'New academic subject code')),
        TextField(controller:_label,maxLength:100,decoration:const InputDecoration(labelText:'New academic subject label')),
        FilledButton(onPressed:_prepare,child:const Text('Request exact academic-subject creation review')),
      ],
      if(review!=null&&outcome==null&&!busy)...[
        const Text('Exact reviewed academic subject'),
        Text('Subject code: ${review.code}'),
        Text('Subject label: ${review.label}'),
        const Text('The code was unused at review. This is not a reservation or scheduling decision. Other subjects may have the same label; current authority and exact unused-code review will be checked again.'),
        CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
          title:const Text('I confirm creating this exact normalized subject code and label once.')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmManualSubjectCreation(_school,review)
          ?()=>_send(recovery:false):null,child:const Text('Confirm exact academic-subject creation')),
        OutlinedButton(onPressed:()=>setState((){review.forget();_review=null;_confirmed=false;}),
          child:const Text('Return without creating')),
      ],
      if(outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          ReviewedSubjectCreationOutcome.recorded=>'The exact new academic subject code and label were recorded and verified. This does not establish a timetable, enrollment or rollover.',
          ReviewedSubjectCreationOutcome.observed=>'A matching configured academic subject code and label were observed. This read-only check does not prove which attempt created it.',
          ReviewedSubjectCreationOutcome.notSent=>'No academic-subject creation confirmation was sent. Return to start a new deliberate review.',
          ReviewedSubjectCreationOutcome.uncertain=>'The academic-subject creation outcome could not be verified. Do not resend. Check the exact subject code and label only.',
        })),
        if(outcome==ReviewedSubjectCreationOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_send(recovery:true),child:const Text('Check exact configured academic subject code and label only')),
      ],
    ]);
  }
}
