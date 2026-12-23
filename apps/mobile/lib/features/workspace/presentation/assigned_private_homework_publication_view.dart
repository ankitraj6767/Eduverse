part of 'workspace_screen.dart';

class _PrivateHomeworkPublicationView extends StatefulWidget {
  const _PrivateHomeworkPublicationView({
    super.key,required this.school,required this.runtime,required this.assigned,
    required this.basis,required this.onBack,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final AssignedClass assigned;
  final PrivateHomeworkTaskReview basis;
  final VoidCallback onBack;
  @override
  State<_PrivateHomeworkPublicationView> createState()=>_PrivateHomeworkPublicationViewState();
}

class _PrivateHomeworkPublicationViewState extends State<_PrivateHomeworkPublicationView> {
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _assigned=widget.assigned;
  late final _basis=widget.basis;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  CancelToken? _request;
  ReviewedPrivateHomeworkPublication? _review;
  PrivateHomeworkPublishOutcome? _outcome;
  bool _confirmed=false,_failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
    identical(widget.assigned,_assigned)&&identical(widget.basis,_basis)&&
    _school.canReviewAssignedPrivateHomework&&_session.phase==SessionPhase.signedIn&&
    !_session.protectedReadsSuspended&&_session.generation==_generation&&
    _session.protectedReadEpoch==_epoch;
  void _clear(){
    _request?.cancel();_request=null;_review?.forget();_review=null;
    _outcome=null;_confirmed=false;_failed=false;
  }
  void _scopeChanged(){
    if(mounted&&!_current) setState(_clear);
  }
  @override
  void initState(){
    super.initState();_session.addListener(_scopeChanged);
  }
  @override
  void didUpdateWidget(covariant _PrivateHomeworkPublicationView oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!_current) _clear();
  }
  @override
  void dispose(){
    _session.removeListener(_scopeChanged);_clear();super.dispose();
  }

  Future<void> _prepare() async {
    if(!_current||_request!=null) return;
    final request=CancelToken();
    setState((){_clear();_request=request;});
    try {
      final review=await _runtime.directory.preparePrivateHomeworkPublication(
        _school,_assigned,_basis,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled) {
        review.forget();return;
      }
      setState((){_review=review;_request=null;});
    } catch(_) {
      if(!_current||!identical(_request,request)) return;
      setState((){_clear();_failed=true;});
    }
  }

  Future<void> _publish({required bool recover}) async {
    final review=_review;
    if(!_current||_request!=null||review==null||
        (!recover&&(!_confirmed||_outcome!=null))||
        (recover&&(_outcome!=PrivateHomeworkPublishOutcome.uncertain||!review.mayCheck))) {
      return;
    }
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final result=recover
      ? await _runtime.directory.checkPrivateHomeworkPublication(_school,_assigned,review,cancel:request)
      : await _runtime.directory.confirmPrivateHomeworkPublication(_school,_assigned,review,cancel:request);
    if(!_current||!identical(_request,request)||request.isCancelled) return;
    setState((){_request=null;_outcome=result;});
  }

  @override
  Widget build(BuildContext context){
    if(!_current) return const SizedBox.shrink();
    final review=_review,busy=_request!=null,outcome=_outcome;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to private homework review')),
      _Heading('Publish exact existing homework draft',
        '${_assigned.yearLabel} · ${_assigned.label} · Section ${_assigned.section}'),
      const Text('This checks and publishes an existing private assignment only. No draft creation, learner selection, submission or notice is sent.'),
      if(busy) const LinearProgressIndicator(semanticsLabel:'Checking exact private homework publication'),
      if(_failed) Semantics(liveRegion:true,child:const Text('The exact draft could not be reverified. No publication request was sent.')),
      if(!busy&&review==null&&outcome==null)
        FilledButton(onPressed:()=>_prepare(),child:const Text('Verify exact existing draft for publication')),
      if(review!=null&&!busy&&outcome==null)...[
        _Heading('Reviewed private homework',_basis.choice.title),
        Text('${_basis.termLabel} · ${_basis.choice.subject} · Due ${_basis.choice.dueOn.toIso8601String().split('T').first}'),
        Text('Unpublished revision ${_basis.revision}'),
        Text(_basis.instructions),
        const Text('Publishing makes this stored assignment eligible for existing linked-family and learner access. It does not establish actual delivery or completion.'),
        CheckboxListTile(value:_confirmed,onChanged:(value)=>setState(()=>_confirmed=value==true),
          title:const Text('I confirm publication of this exact reviewed assignment.')),
        FilledButton(onPressed:_confirmed?()=>_publish(recover:false):null,
          child:const Text('Publish exact reviewed homework')),
      ],
      if(outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          PrivateHomeworkPublishOutcome.recorded=>'Exact publication and unchanged stored homework confirmed by fresh read-back. No actual delivery or learner activity is proved.',
          PrivateHomeworkPublishOutcome.observed=>'The matching published revision was observed. This does not establish which attempt published it.',
          PrivateHomeworkPublishOutcome.notSent=>'No publication request was sent by this confirmation. Return to the private draft list for a fresh review.',
          PrivateHomeworkPublishOutcome.uncertain=>'Publication outcome could not be verified. Do not submit it again.',
        })),
        if(outcome==PrivateHomeworkPublishOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_publish(recover:true),child:const Text('Check exact stored publication only')),
      ],
    ]);
  }
}
