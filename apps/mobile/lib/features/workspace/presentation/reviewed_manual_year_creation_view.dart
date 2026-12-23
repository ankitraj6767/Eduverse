part of 'workspace_screen.dart';

class _ReviewedManualYearCreationView extends StatefulWidget {
  const _ReviewedManualYearCreationView({super.key,required this.school,
    required this.runtime,required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback close;
  @override
  State<_ReviewedManualYearCreationView> createState()=>_ReviewedManualYearCreationViewState();
}
class _ReviewedManualYearCreationViewState extends State<_ReviewedManualYearCreationView>{
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  final _label=TextEditingController(),_starts=TextEditingController(),_ends=TextEditingController();
  ReviewedYearCreation? _review;
  ReviewedYearCreationOutcome? _outcome;
  CancelToken? _pending;
  VoidCallback? _cleanup;
  bool _failed=false,_confirmed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&
    identical(widget.runtime,_runtime)&&_session.phase==SessionPhase.signedIn&&
    !_session.protectedReadsSuspended&&_session.generation==_generation&&
    _session.protectedReadEpoch==_epoch&&_runtime.directory.canReviewYearCreation(_school);
  void _clear(){
    _cleanup?.call();_cleanup=null;_pending?.cancel();_pending=null;
    _review?.forget();_review=null;_outcome=null;
    _label.clear();_starts.clear();_ends.clear();_failed=false;_confirmed=false;
  }
  void _changed(){if(mounted&&!_current)setState(_clear);}
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _ReviewedManualYearCreationView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();_label.dispose();_starts.dispose();_ends.dispose();super.dispose();}
  Future<void> _prepare()async{
    if(!_current||_pending!=null||_review!=null||_outcome!=null)return;
    final proposal=ReviewedYearCreationProposal.prepare(_school,_label.text,_starts.text,_ends.text);
    if(proposal==null){setState(()=>_failed=true);return;}
    final request=CancelToken();
    FocusScope.of(context).unfocus();
    setState((){_pending=request;_failed=false;_confirmed=false;});
    try{
      final lease=await _session.access();
      if(!_current||!identical(_pending,request)||request.isCancelled)return;
      _cleanup?.call();
      _cleanup=_session.registerAccessCleanup(lease,(){if(mounted)setState(_clear);});
      final review=await _runtime.directory.reviewManualYearCreation(_school,proposal,cancel:request);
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
        (recovery?(_outcome!=ReviewedYearCreationOutcome.uncertain||!review.mayCheck):
          (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmManualYearCreation(_school,review)))){
      return;
    }
    final request=CancelToken();
    setState((){_pending=request;_confirmed=false;});
    final result=recovery
      ?await _runtime.directory.checkManualYearCreation(_school,review,cancel:request)
      :await _runtime.directory.confirmManualYearCreation(_school,review,cancel:request);
    if(!_current||!identical(_pending,request)||request.isCancelled)return;
    setState((){
      _pending=null;_outcome=result;_label.clear();_starts.clear();_ends.clear();
      if(result!=ReviewedYearCreationOutcome.uncertain){review.forget();_review=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final review=_review,outcome=_outcome,busy=_pending!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.close,child:const Text('Return to school tools')),
      _Heading('Review creation of one academic year',_school.displayName),
      const Text('Create one configured academic year for this school. Enter both dates explicitly. No active year, class, learner placement, rollover, timetable or fee change is requested.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact academic-year creation'),
      if(_failed)const Text('The exact unused year label, supplied dates or current scope could not be verified. No creation confirmation was sent.'),
      if(review==null&&outcome==null&&!busy)...[
        TextField(controller:_label,maxLength:100,decoration:const InputDecoration(labelText:'New academic year label')),
        TextField(controller:_starts,maxLength:10,keyboardType:TextInputType.datetime,decoration:const InputDecoration(labelText:'Start date YYYY-MM-DD')),
        TextField(controller:_ends,maxLength:10,keyboardType:TextInputType.datetime,decoration:const InputDecoration(labelText:'End date YYYY-MM-DD')),
        FilledButton(onPressed:_prepare,child:const Text('Request exact academic-year creation review')),
      ],
      if(review!=null&&outcome==null&&!busy)...[
        const Text('Exact reviewed academic year'),
        Text('Year label: ${review.label}'),
        Text('Start date: ${review.startsOn}'),
        Text('End date: ${review.endsOn}'),
        const Text('The label was unused at review. This is not a reservation or an active-year decision. Other differently labeled years may overlap; current authority and exact unused-label review will be checked again.'),
        CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
          title:const Text('I confirm creating this exact normalized year label and dates once.')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmManualYearCreation(_school,review)
          ?()=>_send(recovery:false):null,child:const Text('Confirm exact academic-year creation')),
        OutlinedButton(onPressed:()=>setState((){review.forget();_review=null;_confirmed=false;}),
          child:const Text('Return without creating')),
      ],
      if(outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          ReviewedYearCreationOutcome.recorded=>'The exact new academic year and dates were recorded and verified. This does not establish an active year, enrollment or rollover.',
          ReviewedYearCreationOutcome.observed=>'A matching configured academic year and dates were observed. This read-only check does not prove which attempt created it.',
          ReviewedYearCreationOutcome.notSent=>'No academic-year creation confirmation was sent. Return to start a new deliberate review.',
          ReviewedYearCreationOutcome.uncertain=>'The academic-year creation outcome could not be verified. Do not resend. Check the exact year label and dates only.',
        })),
        if(outcome==ReviewedYearCreationOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_send(recovery:true),child:const Text('Check exact configured academic year and dates only')),
      ],
    ]);
  }
}
