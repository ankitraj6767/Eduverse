part of 'workspace_screen.dart';

class _ReviewedAssetLabelCorrectionView extends StatefulWidget {
  const _ReviewedAssetLabelCorrectionView({required super.key,required this.school,
    required this.runtime,required this.selected,required this.onScopeLost});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final SchoolAssetRecord selected;
  final ValueChanged<bool> onScopeLost;
  @override
  State<_ReviewedAssetLabelCorrectionView> createState()=>_ReviewedAssetLabelCorrectionViewState();
}

class _ReviewedAssetLabelCorrectionViewState extends State<_ReviewedAssetLabelCorrectionView> {
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late SchoolAssetRecord? _owned=widget.selected;
  WorkspaceSession get _session=>_runtime.session;
  late final int _account=_session.generation,_epoch=_session.protectedReadEpoch;
  final _input=TextEditingController();
  CancelToken? _request,_lifetime;
  AccessLease? _lease;
  VoidCallback? _unregister;
  ReviewedAssetLabelCorrection? _review;
  ReviewedAssetLabelOutcome? _outcome;
  Timer? _expiry;
  bool _closed=false,_invalid=false,_ack=false,_verified=false;
  bool get _possiblySent=>_review?.mayHaveSent==true&&
      _outcome!=ReviewedAssetLabelOutcome.recorded&&_outcome!=ReviewedAssetLabelOutcome.observed;

  bool get _scope=>mounted&&!_closed&&identical(widget.school,_school)&&
      identical(widget.runtime,_runtime)&&_owned!=null&&identical(widget.selected,_owned)&&
      _session.generation==_account&&_session.protectedReadEpoch==_epoch&&
      _runtime.directory.canReviewAssetLabelCorrection(_school,_owned!)&&
      (_lease==null||_session.isCurrentBearer(_lease!));

  @override
  void initState(){
    super.initState();
    _session.addListener(_changed);
    _expiry=Timer.periodic(const Duration(seconds:1),(_)=>_changed());
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(mounted&&!_closed){unawaited(_precheck());}
    });
  }
  void _changed(){if(!_scope){_invalidate();}}
  void _retire(){
    _closed=true;
    _request?.cancel();_request=null;
    _review?.forget();_review=null;
    _lifetime?.cancel();_lifetime=null;
    _lease=null;_unregister?.call();_unregister=null;
    _expiry?.cancel();_expiry=null;
    _owned=null;_input.clear();_outcome=null;_ack=false;_invalid=false;_verified=false;
  }
  void _invalidate(){
    if(_closed){return;}
    final possible=_possiblySent;
    _retire();
    if(mounted){widget.onScopeLost(possible);}
  }
  // Expiry may first be observed by a rebuild, before the periodic timer.
  // Permanently retire the owned values in that frame; a clock rollback
  // cannot reopen the form. The parent mutation belongs after the build.
  void _retireFromBuild(){
    if(_closed){return;}
    final possible=_possiblySent,onLost=widget.onScopeLost;
    _retire();
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(mounted&&_closed){onLost(possible);}
    });
  }
  @override
  void dispose(){
    _retire();_session.removeListener(_changed);_input.dispose();super.dispose();
  }
  @override
  void didUpdateWidget(covariant _ReviewedAssetLabelCorrectionView oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!_scope){_retireFromBuild();}
  }

  Future<void> _precheck()async{
    if(!_scope||_request!=null||_verified){return;}
    final selected=_owned!,request=CancelToken();
    setState(()=>_request=request);
    try {
      final lease=await _session.access();
      if(!_scope||request.isCancelled||!identical(_request,request)||!_session.isCurrentBearer(lease)){return;}
      _lease=lease;
      _unregister=_session.registerAccessCleanup(lease,_invalidate);
      await _runtime.directory.verifyAssetLabelCorrectionAccess(_school,selected,lease,cancel:request);
      if(!_scope||request.isCancelled||!identical(_request,request)){return;}
      setState(()=>_verified=true);
    } catch (_) {
      if(mounted&&identical(_request,request)){_invalidate();}
    } finally {
      if(_scope&&identical(_request,request)){setState(()=>_request=null);}
    }
  }

  Future<void> _prepare()async{
    if(!_scope||!_verified||_lease==null||_request!=null||_outcome!=null){return;}
    final selected=_owned!,target=reviewAssetLabel(_input.text);
    if(target==null||target==selected.label){setState(()=>_invalid=true);return;}
    FocusScope.of(context).unfocus();
    final lifetime=CancelToken();
    setState((){
      _review?.forget();_review=null;_lifetime?.cancel();_lifetime=lifetime;
      _request=lifetime;_invalid=false;_ack=false;
    });
    try{
      final lease=_lease!;
      final review=await _runtime.directory.reviewAssetLabelCorrection(_school,selected,lease,target,cancel:lifetime);
      if(!_scope||lifetime.isCancelled||!identical(_request,lifetime)){
        review.forget();return;
      }
      setState((){_review=review;_input.clear();});
    }catch(_){
      if(_scope&&identical(_request,lifetime)){_invalidate();}
    }finally{
      if(_scope&&identical(_request,lifetime)){setState(()=>_request=null);}
    }
  }

  void _discard(){
    if(!_scope||_request!=null||_outcome!=null){return;}
    setState((){
      _review?.forget();_review=null;_lifetime?.cancel();_lifetime=null;
      _input.clear();_ack=false;_invalid=false;
    });
  }

  Future<void> _send({bool observe=false})async{
    final review=_review;
    if(!_scope||review==null||_request!=null||
        (observe?(_outcome!=ReviewedAssetLabelOutcome.uncertain||!review.canObserve):
        (_outcome!=null||!_ack))){return;}
    final request=CancelToken();
    setState((){_request=request;_ack=false;});
    final outcome=observe
      ?await _runtime.directory.checkAssetLabelCorrection(_school,review,cancel:request)
      :await _runtime.directory.confirmAssetLabelCorrection(_school,review,confirmed:true,cancel:request);
    if(!_scope||!identical(_request,request)){return;}
    if(!review.isCurrent){_invalidate();return;}
    setState((){_request=null;_outcome=outcome;});
  }

  @override
  Widget build(BuildContext context){
    if(!_scope){
      _retireFromBuild();
      return const _Notice('Asset label review closed','Select a fresh asset before reviewing current access.');
    }
    if(!_verified||_lease==null){
      return const _Notice('Checking current asset authority','The private label form remains hidden until the exact record and current permissions are verified.');
    }
    final review=_review,outcome=_outcome,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      _Heading('Review asset label correction',_school.displayName),
      if(outcome==null)Text('Current recorded label: ${_owned!.label}'),
      const Text('Only the recorded label and its revision may change. This does not change tag, category, recorded state, physical condition, value, allocation or maintenance.'),
      if(review==null&&outcome==null)...[
        TextField(controller:_input,enabled:!busy,maxLength:120,
          decoration:const InputDecoration(labelText:'Corrected label'),
          onChanged:(_)=>setState(()=>_invalid=false)),
        if(_invalid)const Text('Enter a different visible label, up to 120 characters.'),
        FilledButton(onPressed:busy?null:_prepare,child:const Text('Review exact label change')),
      ],
      if(review!=null&&outcome==null)...[
        Text('Reviewed label: ${review.targetLabel??''}'),
        const Text('Check this exact proposed label before confirming.'),
        CheckboxListTile(value:_ack,title:const Text('I understand only the recorded label will change'),
          onChanged:busy?null:(value)=>setState(()=>_ack=value??false)),
        OutlinedButton(onPressed:busy?null:_discard,child:const Text('Discard review')),
        FilledButton(onPressed:busy||!_ack?null:()=>_send(),child:const Text('Confirm label correction')),
      ],
      if(outcome==ReviewedAssetLabelOutcome.notSent)
        const Text('The reviewed change was not sent. Return to a fresh asset selection.'),
      if(outcome==ReviewedAssetLabelOutcome.uncertain)...[
        const Text('Could not confirm the label change. Do not send it again.'),
        if(review?.canObserve==true)
          OutlinedButton(onPressed:busy?null:()=>_send(observe:true),child:const Text('Check this exact recorded label')),
      ],
      if(outcome==ReviewedAssetLabelOutcome.recorded)
        const Text('Exact label correction recorded.'),
      if(outcome==ReviewedAssetLabelOutcome.observed)
        const Text('The exact corrected label is recorded. This check does not prove which request changed it.'),
      if(busy)const Text('Checking current asset authority…'),
    ]);
  }
}
