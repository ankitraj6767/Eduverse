part of 'workspace_screen.dart';

class _CurriculumWithdrawalView extends StatefulWidget{
  const _CurriculumWithdrawalView({required super.key,required this.school,required this.runtime,
    required this.selection,required this.onClose});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final CurriculumSelection selection;
  final VoidCallback onClose;
  @override
  State<_CurriculumWithdrawalView> createState()=>_CurriculumWithdrawalViewState();
}

class _CurriculumWithdrawalViewState extends State<_CurriculumWithdrawalView>{
  late final _school=widget.school,_runtime=widget.runtime;
  CurriculumSelection? _selection;
  late final _session=_runtime.session;
  AccessLease? _lease;
  CancelToken? _request,_lifetime;
  VoidCallback? _cleanup;
  Timer? _expiry;
  ReviewedCurriculumWithdrawal? _review;
  CurriculumWithdrawalOutcome? _outcome;
  bool _retired=false,_ack=false;
  bool get _scope=>mounted&&!_retired&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
    identical(widget.selection,_selection)&&_selection!=null&&
    _runtime.directory.canOpenCurriculumWithdrawal(_school,_selection!)&&
    (_lease==null||_session.isCurrentBearer(_lease!));
  bool _owns(CancelToken request)=>_scope&&_lease!=null&&identical(_request,request)&&!request.isCancelled;
  void _retire(){
    if(_retired)return;
    _retired=true;_request?.cancel();_request=null;_lifetime?.cancel();_lifetime=null;
    _review?.forget();_review=null;_cleanup?.call();_cleanup=null;
    _expiry?.cancel();_expiry=null;_lease=null;_selection=null;_outcome=null;_ack=false;
  }
  void _close(){if(_retired)return;_retire();if(mounted){widget.onClose();}}
  void _retireFromBuild(){
    if(_retired)return;
    final close=widget.onClose;
    _retire();WidgetsBinding.instance.addPostFrameCallback((_){if(mounted&&_retired){close();}});
  }
  void _changed(){if(!_scope){_close();}}
  @override
  void initState(){
    super.initState();_selection=widget.selection;_session.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_){if(mounted&&!_retired){unawaited(_open());}});
  }
  @override
  void didUpdateWidget(covariant _CurriculumWithdrawalView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_scope){_retireFromBuild();}
  }
  @override
  void dispose(){_retire();_session.removeListener(_changed);super.dispose();}
  Future<void> _open()async{
    if(!_scope||_request!=null)return;
    final request=CancelToken();_lifetime=request;setState(()=>_request=request);
    try{
      final lease=await _session.access();
      if(!_scope||request.isCancelled||!identical(_request,request)||!_session.isCurrentBearer(lease))throw const NoWorkspaceSession();
      _lease=lease;_cleanup=_session.registerAccessCleanup(lease,_close);
      _expiry=Timer.periodic(const Duration(milliseconds:250),(_)=>_changed());
      final review=await _runtime.directory.openCurriculumWithdrawal(_school,_selection!,lease,cancel:request);
      if(!_owns(request)){review.forget();return;}
      setState((){_review=review;_request=null;});
    }catch(_){if(mounted&&!_retired&&identical(_request,request)){_close();}}
  }
  Future<void> _send({required bool observe})async{
    final review=_review;
    if(!_scope||review==null||_request!=null||
      (observe?(_outcome!=CurriculumWithdrawalOutcome.uncertain||!review.mayCheck):
        (!_ack||_outcome!=null||!_runtime.directory.canConfirmCurriculumWithdrawal(_school,review)))){return;}
    final request=CancelToken();setState((){_request=request;_ack=false;});
    final outcome=observe?await _runtime.directory.checkCurriculumWithdrawal(_school,review,cancel:request):
      await _runtime.directory.confirmCurriculumWithdrawal(_school,review,confirmed:true,cancel:request);
    if(!_owns(request)||!identical(_review,review))return;
    if(!review.current){_close();return;}
    setState((){_request=null;_outcome=outcome;});
  }
  @override
  Widget build(BuildContext context){
    if(!_scope){_retireFromBuild();return const _Notice('Curriculum review closed','Select a fresh exact scope.');}
    final review=_review,selection=_selection!,busy=_request!=null;
    if(review==null||_lease==null){
      return const _Notice('Checking publication pointer','The exact private scope remains hidden until current permission is verified.');
    }
    return ListView(padding:const EdgeInsets.all(16),children:[
      _Heading('Review exact curriculum publication withdrawal','Metadata only · private staff'),
      if(_outcome==null)...[
        Text('${selection.year.label} · ${selection.term.label} · ${selection.course.label} · ${selection.subject.label}'),
        if(selection.course.section.isNotEmpty)Text('Section ${selection.course.section}'),
        Text(review.hasPublication?'A current publication pointer exists.':'No current publication pointer is recorded.'),
        const Text('Only the current published pointer can be withdrawn. The latest private draft remains unchanged. No objective text is loaded, and no notice is sent.'),
        if(review.attempted)const Text('An earlier draft or publication request for this scope is unconfirmed. No new request is offered.'),
        if(!busy&&_runtime.directory.canConfirmCurriculumWithdrawal(_school,review))...[
          CheckboxListTile(value:_ack,onChanged:(value)=>setState(()=>_ack=value==true),
            title:const Text('Confirm withdrawal of this exact existing publication once')),
          FilledButton(onPressed:_ack?()=>_send(observe:false):null,child:const Text('Withdraw exact publication once')),
        ],
      ],
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact curriculum publication authority'),
      if(_outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(_outcome!){
          CurriculumWithdrawalOutcome.recorded=>'Exact publication withdrawal receipt and current pointer matched. The private draft remains unchanged.',
          CurriculumWithdrawalOutcome.observed=>'The exact publication pointer is absent at the expected revision. This does not establish which request changed it.',
          CurriculumWithdrawalOutcome.notSent=>'No withdrawal request was sent. Return for fresh review.',
          CurriculumWithdrawalOutcome.uncertain=>'The withdrawal could not be verified. Do not resend or automatically republish.',
        })),
        if(_outcome==CurriculumWithdrawalOutcome.uncertain&&review.mayCheck&&!busy)
          OutlinedButton(onPressed:()=>_send(observe:true),child:const Text('Check this exact publication pointer without saving')),
      ],
      TextButton(onPressed:_close,child:const Text('Return to fresh curriculum selection')),
    ]);
  }
}
