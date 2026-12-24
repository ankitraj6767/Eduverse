part of 'workspace_screen.dart';

class _ReviewedPublishedHomeworkUnpublishView extends StatefulWidget {
  const _ReviewedPublishedHomeworkUnpublishView({
    super.key,required this.school,required this.runtime,required this.assigned,
    required this.onBack,required this.onRawScopeLost,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final AssignedClass assigned;
  final VoidCallback onBack,onRawScopeLost;
  @override
  State<_ReviewedPublishedHomeworkUnpublishView> createState()=>_ReviewedPublishedHomeworkUnpublishViewState();
}

class _ReviewedPublishedHomeworkUnpublishViewState extends State<_ReviewedPublishedHomeworkUnpublishView> {
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _assigned=widget.assigned;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  CancelToken? _request;
  AccessLease? _lease;
  VoidCallback? _unregister;
  PublishedHomeworkPage? _page;
  ReviewedHomeworkUnpublish? _review;
  HomeworkUnpublishOutcome? _outcome;
  bool _checked=false,_failed=false;
  bool get _scope=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
      identical(widget.assigned,_assigned)&&_school.canReviewAssignedPrivateHomework&&
      _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
      _session.generation==_generation&&_session.protectedReadEpoch==_epoch;
  bool get _current=>_scope&&(_lease==null||_session.isCurrentBearer(_lease!));
  void _clearPrivate(){
    _request?.cancel();_request=null;
    _review?.forget();_review=null;
    _page?.forget();_page=null;
    _outcome=null;_checked=false;_failed=false;
  }
  void _clear(){
    _unregister?.call();_unregister=null;_lease=null;_clearPrivate();
  }
  void _rawLost(){
    _clear();
    if(mounted){
      setState((){});
      widget.onRawScopeLost();
    }
  }
  void _scopeChanged(){
    if(mounted&&!_current){_rawLost();}
  }
  @override
  void initState(){
    super.initState();_session.addListener(_scopeChanged);
  }
  @override
  void didUpdateWidget(covariant _ReviewedPublishedHomeworkUnpublishView oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!_current){_clear();}
  }
  @override
  void dispose(){
    _session.removeListener(_scopeChanged);_clear();super.dispose();
  }
  bool _pending(CancelToken request)=>_current&&identical(_request,request)&&!request.isCancelled;
  Future<void> _load([PublishedHomeworkCursor? after])async{
    if(!_current||_request!=null){return;}
    final request=CancelToken();
    setState((){_clearPrivate();_request=request;});
    try{
      final lease=_lease??await _session.access();
      if(!_pending(request)||!_session.isCurrentBearer(lease)){
        if(mounted&&identical(_request,request)){_rawLost();}
        return;
      }
      if(_lease==null){
        _lease=lease;
        _unregister=_session.registerAccessCleanup(lease,_rawLost);
      }
      final page=await _runtime.directory.publishedHomeworkTasks(_school,_assigned,after:after,cancel:request);
      if(!_pending(request)){page.forget();return;}
      setState((){_request=null;_page=page;});
    }catch(_){
      if(!mounted||!identical(_request,request)){return;}
      if(!_current){_rawLost();return;}
      setState((){_clearPrivate();_failed=true;});
    }
  }
  Future<void> _inspect(PublishedHomeworkChoice choice)async{
    if(!_current||_request!=null||_page?.tasks.contains(choice)!=true){return;}
    final request=CancelToken();
    setState((){_request=request;_failed=false;});
    try{
      final review=await _runtime.directory.reviewHomeworkUnpublish(_school,_assigned,choice,cancel:request);
      if(!_pending(request)){review.forget();return;}
      setState((){_request=null;_review=review;_checked=false;});
    }catch(_){
      if(!_pending(request)){return;}
      setState((){_clearPrivate();_failed=true;});
    }
  }
  Future<void> _send({required bool recover})async{
    final review=_review;
    if(!_current||_request!=null||review==null||
        (!recover&&(!_checked||_outcome!=null))||
        (recover&&(_outcome!=HomeworkUnpublishOutcome.uncertain||!review.mayCheck))){return;}
    final request=CancelToken();
    setState((){_request=request;_checked=false;});
    final result=recover
      ?await _runtime.directory.checkHomeworkUnpublish(_school,_assigned,review,cancel:request)
      :await _runtime.directory.confirmHomeworkUnpublish(_school,_assigned,review,confirmed:true,cancel:request);
    if(!_pending(request)){return;}
    setState((){_request=null;_outcome=result;});
  }
  @override
  Widget build(BuildContext context){
    if(!_current){return const SizedBox.shrink();}
    final page=_page,review=_review,busy=_request!=null,outcome=_outcome;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to private homework drafts')),
      _Heading('Unpublish existing homework',
        '${_assigned.yearLabel} · ${_assigned.label} · Section ${_assigned.section}'),
      const Text('Only an existing published assignment for this exact assigned class may be reviewed here. Reading does not change its publication.'),
      if(busy) const LinearProgressIndicator(semanticsLabel:'Checking exact published homework access'),
      if(_failed) Semantics(liveRegion:true,child:const Text('The exact published homework could not be verified. No private details are shown.')),
      if(!busy&&page==null)
        FilledButton(onPressed:()=>_load(),child:const Text('Load first published homework page')),
      if(page!=null&&!busy&&review==null)...[
        if(page.tasks.isEmpty) const Text('No published homework is shown on this page.'),
        for(final task in page.tasks)
          if(task.title!=null)
            Card(child:ListTile(title:Text(task.title!),
              subtitle:Text('${task.subject} · Due ${task.dueOn?.toIso8601String().split('T').first}'),
              onTap:()=>_inspect(task))),
        if(page.next!=null)
          OutlinedButton(onPressed:()=>_load(page.next),child:const Text('Load next published homework page')),
        OutlinedButton(onPressed:()=>_load(),child:const Text('Reload first published homework page')),
      ],
      if(review!=null&&!busy&&review.title!=null&&outcome==null)...[
        _Heading('Exact currently published homework',review.title!),
        Text('${review.termLabel} · ${review.subject} · Due ${review.dueOn?.toIso8601String().split('T').first}'),
        Text('Published revision ${review.revision}'),
        const Text('Stored instructions:'),
        Text(review.instructions!),
        const Text('Unpublishing removes the current publication under existing access rules. It does not delete submissions or grades, send a notice, or establish delivery history.'),
        CheckboxListTile(value:_checked,onChanged:(value)=>setState(()=>_checked=value==true),
          title:const Text('I confirm unpublishing only this exact reviewed assignment.')),
        FilledButton(onPressed:_checked&&_runtime.directory.canConfirmHomeworkUnpublish(_school,_assigned,review)
          ?()=>_send(recover:false):null,child:const Text('Unpublish exact reviewed homework')),
      ],
      if(outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          HomeworkUnpublishOutcome.recorded=>'Exact unpublication and unchanged homework confirmed by fresh read-back.',
          HomeworkUnpublishOutcome.observed=>'The matching unpublished revision was observed. This does not establish which attempt unpublished it.',
          HomeworkUnpublishOutcome.notSent=>'No unpublication request was sent by this confirmation. Return for a fresh review.',
          HomeworkUnpublishOutcome.uncertain=>'Unpublication outcome could not be verified. Do not submit it again.',
        })),
        if(outcome==HomeworkUnpublishOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_send(recover:true),child:const Text('Check exact stored unpublication only')),
      ],
    ]);
  }
}
