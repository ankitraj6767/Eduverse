part of 'workspace_screen.dart';

/// Explicit private snapshot comparison. Draft authoring is a distinct pane;
/// this read-only view never turns snapshot content into a write intent.
class _PrivateHomepagePreviewView extends StatefulWidget {
  const _PrivateHomepagePreviewView({
    super.key,
    required this.school,required this.runtime,required this.onBack,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_PrivateHomepagePreviewView> createState()=>_PrivateHomepagePreviewViewState();
}

class _PrivateHomepagePreviewViewState extends State<_PrivateHomepagePreviewView> {
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  CancelToken? _request;
  PrivateHomepagePreview? _preview;
  bool _failed=false;
  bool _authoring=false;
  bool _publishing=false;
  bool get _current=>mounted&&identical(_school,widget.school)&&identical(_runtime,widget.runtime)&&
      _school.canPreviewPrivateHomepage&&_session.phase==SessionPhase.signedIn&&
      !_session.protectedReadsSuspended&&_session.generation==_generation&&_session.protectedReadEpoch==_epoch;
  @override
  void initState(){super.initState();_session.addListener(_scopeChanged);}
  void _clear(){_request?.cancel();_request=null;_preview=null;_failed=false;_authoring=false;_publishing=false;}
  void _scopeChanged(){if(mounted&&!_current)setState(_clear);}
  @override
  void didUpdateWidget(covariant _PrivateHomepagePreviewView oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_scopeChanged);_clear();super.dispose();}
  Future<void> _check()async{
    if(!_current||_request!=null)return;
    final request=CancelToken();
    setState((){_clear();_request=request;});
    try{
      final result=await _runtime.directory.readPrivateHomepagePreview(_school,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled)return;
      setState((){_request=null;_preview=result;});
    }catch(_){
      if(!_current||!identical(_request,request))return;
      setState((){_request=null;_failed=true;});
    }
  }
  List<Widget> _blocks(String label,List<PrivateHomepageBlock>? blocks)=>[
    Semantics(header:true,child:Text(label,style:Theme.of(context).textTheme.titleLarge)),
    if(blocks==null)
      const Text('No snapshot at this exact check.')
    else if(blocks.isEmpty)
      const Text('The stored snapshot contains no blocks.')
    else
      for(final block in blocks)
        Card(child:Padding(padding:const EdgeInsets.all(16),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,spacing:8,children:[
            Text(switch(block.kind){
              PrivateHomepageKind.about=>'About',
              PrivateHomepageKind.admissions=>'Admissions',
              PrivateHomepageKind.faq=>'FAQ',
            }),
            Semantics(header:true,child:Text(block.heading)),
            if(block.body case final text?)Text(text),
            for(final entry in block.entries)...[
              Text(entry.question,style:Theme.of(context).textTheme.titleMedium),
              Text(entry.answer),
            ],
          ]))),
  ];
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    if(_authoring){
      return _HomepageDraftAuthoringView(school:_school,runtime:_runtime,onBack:(){if(mounted)setState(_clear);});
    }
    if(_publishing){
      return _HomepagePublicationView(school:_school,runtime:_runtime,onBack:(){if(mounted)setState(_clear);});
    }
    final preview=_preview;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to school tools')),
      _Heading('Private homepage snapshot preview',_school.displayName),
      const Text('Read-only comparison for this school. A stored published pointer does not establish current public visibility, branding, delivery or external availability.'),
      if(_school.canAuthorHomepageDraft)
        OutlinedButton(onPressed:_request==null?()=>setState((){_clear();_authoring=true;}):null,
          child:const Text('Author exact private homepage draft')),
      if(_school.canReviewHomepagePublication)
        OutlinedButton(onPressed:_request==null?()=>setState((){_clear();_publishing=true;}):null,
          child:const Text('Review exact homepage publication')),
      FilledButton(onPressed:_request==null?_check:null,child:const Text('Check exact stored homepage snapshots')),
      if(_request!=null)
        const LinearProgressIndicator(semanticsLabel:'Checking exact private homepage snapshots'),
      if(_failed)
        Semantics(liveRegion:true,child:const Text('The exact private homepage snapshots could not be verified. No draft or published content is shown.')),
      if(preview!=null)...[
        Semantics(liveRegion:true,child:const Text('Private homepage snapshot comparison ready for this exact school.')),
        Text('Stored pointer revision: ${preview.revision}'),
        if(preview.sameStoredSnapshot)
          const Text('The current draft and stored published pointer refer to the same immutable snapshot.'),
        ..._blocks('Latest private draft',preview.draft),
        ..._blocks('Stored published snapshot',preview.published),
      ],
    ]);
  }
}


String _homepageKindLabel(PrivateHomepageKind kind)=>switch(kind){
  PrivateHomepageKind.about=>'About',PrivateHomepageKind.admissions=>'Admissions',PrivateHomepageKind.faq=>'FAQ',
};

class _HomepageFaqFields {
  _HomepageFaqFields([PrivateHomepageFaq? row]){
    question.text=row?.question??'';answer.text=row?.answer??'';
  }
  final question=TextEditingController(),answer=TextEditingController();
  PrivateHomepageFaq get value=>(question:question.text,answer:answer.text);
  void scrub(){question.clear();answer.clear();}
  void dispose(){scrub();question.dispose();answer.dispose();}
  void retire(){scrub();WidgetsBinding.instance.addPostFrameCallback((_)=>dispose());}
}
class _HomepageBlockFields {
  _HomepageBlockFields(this.kind,[PrivateHomepageBlock? row]){
    heading.text=row?.heading??'';body.text=row?.body??'';
    if(kind==PrivateHomepageKind.faq){
      entries.addAll(row?.entries.map(_HomepageFaqFields.new)??[_HomepageFaqFields()]);
    }
  }
  final PrivateHomepageKind kind;
  final heading=TextEditingController(),body=TextEditingController();
  final entries=<_HomepageFaqFields>[];
  PrivateHomepageBlock get value=>(kind:kind,heading:heading.text,
    body:kind==PrivateHomepageKind.faq?null:body.text,
    entries:entries.map((e)=>e.value).toList(growable:false));
  void scrub(){heading.clear();body.clear();for(final entry in entries){entry.scrub();}}
  void dispose(){
    scrub();heading.dispose();body.dispose();
    for(final entry in entries){entry.dispose();}entries.clear();
  }
  void retire(){scrub();WidgetsBinding.instance.addPostFrameCallback((_)=>dispose());}
}

class _HomepageDraftAuthoringView extends StatefulWidget {
  const _HomepageDraftAuthoringView({required this.school,required this.runtime,required this.onBack});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_HomepageDraftAuthoringView> createState()=>_HomepageDraftAuthoringViewState();
}
class _HomepageDraftAuthoringViewState extends State<_HomepageDraftAuthoringView> {
  late final _school=widget.school,_runtime=widget.runtime,_session=_runtime.session;
  late final _generation=_session.generation,_epoch=_session.protectedReadEpoch;
  final _fields=<_HomepageBlockFields>[];
  CancelToken? _request,_lifetime;
  Timer? _expiry;
  HomepageDraftAuthoring? _review;
  HomepageDraftOutcome? _outcome;
  bool _retired=false,_ready=false,_invalid=false,_confirmed=false;
  bool get _scope=>mounted&&!_retired&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
    _school.canAuthorHomepageDraft&&_session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
    _session.generation==_generation&&_session.protectedReadEpoch==_epoch;
  bool get _current=>_scope&&(_review?.isCurrent??true);
  bool _owns(CancelToken request)=>_current&&identical(_request,request)&&!request.isCancelled;
  void _clearFields(){for(final entry in _fields){entry.retire();}_fields.clear();}
  void _retire(){
    if(_retired)return;
    _retired=true;_request?.cancel();_request=null;_lifetime?.cancel();_lifetime=null;
    _review?.forget();_review=null;_clearFields();_outcome=null;_confirmed=false;_ready=false;
    _expiry?.cancel();_expiry=null;
  }
  void _changed(){if(mounted&&!_retired&&!_current)setState(_retire);}
  @override
  void initState(){
    super.initState();_session.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_)=>_open());
  }
  @override
  void didUpdateWidget(covariant _HomepageDraftAuthoringView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_scope){_retire();}
  }
  @override
  void dispose(){_session.removeListener(_changed);_retire();super.dispose();}
  void _close(){_retire();widget.onBack();}
  Future<void> _open()async{
    if(!_scope||_request!=null)return;
    final request=CancelToken();setState((){_request=request;_lifetime=request;});
    HomepageDraftAuthoring? review;
    try{review=await _runtime.directory.openHomepageDraftAuthoring(_school,cancel:request);}
    catch(_){/* No editor until exact current draft authority is proven. */}
    if(!_owns(request)){review?.forget();return;}
    final accepted=review;
    if(accepted==null||!accepted.isCurrent){accepted?.forget();setState(_retire);return;}
    setState((){
      _request=null;_review=accepted;_ready=true;
      _fields.addAll((accepted.draft??const <PrivateHomepageBlock>[]).map((row)=>_HomepageBlockFields(row.kind,row)));
      _expiry=Timer.periodic(const Duration(milliseconds:250),(_)=>_changed());
    });
  }
  Future<void> _prepare()async{
    final review=_review;
    if(!_current||review==null||!_ready||_request!=null||review.proposal!=null||_outcome!=null)return;
    final blocks=reviewHomepageDraftBlocks(_fields.map((field)=>field.value).toList(growable:false));
    if(blocks==null){setState(()=>_invalid=true);return;}
    // No-op detection uses ordered field/FAQ values, not List identity.
    final prior=review.draft;
    if(prior!=null&&_sameHomepageEditorBlocks(prior,blocks)){setState(()=>_invalid=true);return;}
    final request=CancelToken();setState((){_request=request;_invalid=false;});
    try{await _runtime.directory.reviewHomepageDraft(_school,review,blocks,cancel:request);}
    catch(_){if(mounted&&!_retired){setState(_retire);}return;}
    if(!_owns(request)||!identical(_review,review))return;
    setState((){_request=null;_confirmed=false;_clearFields();});
  }
  Future<void> _submit({required bool check})async{
    final review=_review;
    if(!_current||review==null||_request!=null||
      (check?(_outcome!=HomepageDraftOutcome.uncertain||!review.mayCheck):
        (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmHomepageDraft(_school,review)))){
      return;
    }
    final request=CancelToken();setState((){_request=request;_confirmed=false;});
    final outcome=check?await _runtime.directory.checkHomepageDraft(_school,review,cancel:request):
      await _runtime.directory.confirmHomepageDraft(_school,review,confirmed:true,cancel:request);
    if(!_scope||request.isCancelled||!identical(_request,request)||!identical(_review,review))return;
    setState((){
      _request=null;_outcome=outcome;
      if(outcome!=HomepageDraftOutcome.uncertain||!review.mayCheck){
        review.forget();_review=null;_ready=false;
      }
    });
  }
  void _move(int index,int delta){
    if(!_current||_request!=null||index+delta<0||index+delta>=_fields.length)return;
    setState((){final row=_fields.removeAt(index);_fields.insert(index+delta,row);});
  }
  Widget _blockEditor(_HomepageBlockFields block,int index)=>Card(key:ObjectKey(block),
    child:Padding(padding:const EdgeInsets.all(12),child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,spacing:8,children:[
        Text(_homepageKindLabel(block.kind),style:Theme.of(context).textTheme.titleMedium),
        Wrap(spacing:8,children:[
          TextButton(onPressed:index>0?()=>_move(index,-1):null,child:const Text('Move block up')),
          TextButton(onPressed:index+1<_fields.length?()=>_move(index,1):null,child:const Text('Move block down')),
          TextButton(onPressed:()=>setState((){_fields.remove(block);block.retire();}),child:const Text('Remove draft block')),
        ]),
        TextField(controller:block.heading,maxLength:100,decoration:InputDecoration(labelText:'${_homepageKindLabel(block.kind)} heading')),
        if(block.kind!=PrivateHomepageKind.faq)
          TextField(controller:block.body,maxLength:600,maxLines:3,decoration:InputDecoration(labelText:'${_homepageKindLabel(block.kind)} text'))
        else ...[
          for(final (i,entry) in block.entries.indexed)
            Column(key:ObjectKey(entry),crossAxisAlignment:CrossAxisAlignment.start,children:[
              TextField(controller:entry.question,maxLength:120,decoration:InputDecoration(labelText:'FAQ question ${i+1}')),
              TextField(controller:entry.answer,maxLength:400,maxLines:3,decoration:InputDecoration(labelText:'FAQ answer ${i+1}')),
              if(block.entries.length>1)
                TextButton(onPressed:()=>setState((){block.entries.remove(entry);entry.retire();}),child:const Text('Remove FAQ entry')),
            ]),
          if(block.entries.length<6)
            OutlinedButton(onPressed:()=>setState(()=>block.entries.add(_HomepageFaqFields())),child:const Text('Add FAQ entry')),
        ],
      ],
    )));
  List<Widget> _summary(List<PrivateHomepageBlock> blocks)=>[
    for(final block in blocks)...[
      Text('${_homepageKindLabel(block.kind)}: ${block.heading}',style:Theme.of(context).textTheme.titleMedium),
      if(block.body case final body?)Text(body),
      for(final entry in block.entries)...[Text(entry.question),Text(entry.answer)],
    ],
  ];
  @override
  Widget build(BuildContext context){
    if(!_current&&!_retired){_retire();}
    if(_retired){
      return ListView(padding:const EdgeInsets.all(16),children:[
        const _Heading('Homepage draft review closed','Return for fresh current author authority and snapshot review.'),
        TextButton(onPressed:_close,child:const Text('Return to homepage snapshot preview')),
      ]);
    }
    final review=_review,busy=_request!=null;
    final proposal=review?.proposal;
    return ListView(padding:const EdgeInsets.all(16),children:[
      _Heading('Author private homepage draft',_school.displayName),
      const Text('Prepare one exact private draft. This does not publish, withdraw, send or change the stored published snapshot.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact private homepage draft'),
      if(_ready&&review!=null&&_outcome==null)...[
        Text('Reviewed stored pointer revision: ${review.revision}'),
        const Text('Stored published snapshot stays unchanged. This is not a public visibility claim.'),
        if(review.published case final published?)..._summary(published)
        else const Text('No stored published snapshot at this check.'),
      ],
      if(_ready&&proposal==null&&_outcome==null&&!busy)...[
        const Text('Edit one to three ordered plain-text blocks, without line breaks or links. Existing order is retained unless you move blocks.'),
        for(final (i,block) in _fields.indexed)_blockEditor(block,i),
        for(final kind in PrivateHomepageKind.values)
          if(!_fields.any((field)=>field.kind==kind))
            OutlinedButton(onPressed:()=>setState(()=>_fields.add(_HomepageBlockFields(kind))),
              child:Text('Add ${_homepageKindLabel(kind)} block')),
        if(_invalid)const Text('Enter changed, nonempty valid plain-text blocks. Clearing all blocks is not offered here.'),
        FilledButton(onPressed:_prepare,child:const Text('Review exact homepage draft')),
      ],
      if(proposal!=null&&_outcome==null&&!busy)...[
        const Text('Reviewed new private draft'),..._summary(proposal),
        CheckboxListTile(value:_confirmed,onChanged:(value){if(_current)setState(()=>_confirmed=value==true);},
          title:const Text('Confirm this exact new private homepage draft once')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmHomepageDraft(_school,review!)
          ?()=>_submit(check:false):null,child:const Text('Save private homepage draft once')),
      ],
      if(_outcome case final outcome?)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          HomepageDraftOutcome.recorded=>'Exact new private draft receipt and current readback matched. Nothing was published or sent.',
          HomepageDraftOutcome.observed=>'Exact private draft by its known receipt was observed. No publication or delivery was confirmed.',
          HomepageDraftOutcome.notSent=>'No draft request was sent. Return for fresh review.',
          HomepageDraftOutcome.uncertain=>'Draft save could not be verified. Do not resend or infer which attempt edited it.',
        })),
        if(outcome==HomepageDraftOutcome.uncertain&&review?.mayCheck==true&&!busy)
          OutlinedButton(onPressed:()=>_submit(check:true),child:const Text('Check exact recorded homepage draft only')),
      ],
      TextButton(onPressed:_close,child:const Text('Return to homepage snapshot preview')),
    ]);
  }
}

bool _sameHomepageEditorBlocks(List<PrivateHomepageBlock> a,List<PrivateHomepageBlock> b){
  if(a.length!=b.length)return false;
  for(var i=0;i<a.length;i++){
    final x=a[i],y=b[i];
    if(x.kind!=y.kind||x.heading!=y.heading||x.body!=y.body||x.entries.length!=y.entries.length){return false;}
    for(var j=0;j<x.entries.length;j++){if(x.entries[j]!=y.entries[j])return false;}
  }
  return true;
}

 
class _HomepagePublicationView extends StatefulWidget{
  const _HomepagePublicationView({required this.school,required this.runtime,required this.onBack});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_HomepagePublicationView> createState()=>_HomepagePublicationViewState();
}
class _HomepagePublicationViewState extends State<_HomepagePublicationView>{
  late final _school=widget.school,_runtime=widget.runtime,_session=_runtime.session;
  late final _generation=_session.generation,_epoch=_session.protectedReadEpoch;
  CancelToken? _request,_lifetime;
  Timer? _expiry;
  HomepagePublicationReview? _review;
  HomepagePublishOutcome? _outcome;
  bool _retired=false,_confirmed=false;
  bool get _scope=>mounted&&!_retired&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
    _school.canReviewHomepagePublication&&_session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
    _session.generation==_generation&&_session.protectedReadEpoch==_epoch;
  bool get _current=>_scope&&(_review?.isCurrent??true);
  void _retire(){
    if(_retired)return;
    _retired=true;_request?.cancel();_request=null;_lifetime?.cancel();_lifetime=null;
    _review?.forget();_review=null;_outcome=null;_confirmed=false;
    _expiry?.cancel();_expiry=null;
  }
  void _changed(){if(mounted&&!_retired&&!_current)setState(_retire);}
  @override
  void initState(){
    super.initState();_session.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_)=>_open());
  }
  @override
  void didUpdateWidget(covariant _HomepagePublicationView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_scope){_retire();}
  }
  @override
  void dispose(){_session.removeListener(_changed);_retire();super.dispose();}
  void _close(){_retire();widget.onBack();}
  Future<void> _open()async{
    if(!_scope||_request!=null)return;
    final request=CancelToken();setState((){_request=request;_lifetime=request;});
    HomepagePublicationReview? review;
    try{review=await _runtime.directory.openHomepagePublicationReview(_school,cancel:request);}
    catch(_){/* No confirmation without native exact publisher proof. */}
    if(!_scope||request.isCancelled||!identical(_request,request)){review?.forget();return;}
    final accepted=review;
    if(accepted==null||!accepted.isCurrent){accepted?.forget();setState(_retire);return;}
    setState((){
      _request=null;_review=accepted;
      _expiry=Timer.periodic(const Duration(milliseconds:250),(_)=>_changed());
    });
  }
  Future<void> _submit({required bool check})async{
    final review=_review;
    if(!_current||review==null||_request!=null||
      (check?(_outcome!=HomepagePublishOutcome.uncertain||!review.mayCheck):
        (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmHomepagePublication(_school,review)))){
      return;
    }
    final request=CancelToken();setState((){_request=request;_confirmed=false;});
    final outcome=check?await _runtime.directory.checkHomepagePublication(_school,review,cancel:request):
      await _runtime.directory.confirmHomepagePublication(_school,review,confirmed:true,cancel:request);
    if(!_scope||request.isCancelled||!identical(_request,request)||!identical(_review,review))return;
    setState((){
      _request=null;_outcome=outcome;
      if(outcome!=HomepagePublishOutcome.uncertain||!review.mayCheck){
        review.forget();_review=null;
      }
    });
  }
  List<Widget> _summary(List<PrivateHomepageBlock>? blocks)=>[
    if(blocks==null)const Text('No stored snapshot at this exact review.')
    else for(final row in blocks)
      Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(_homepageKindLabel(row.kind)),Text(row.heading),
          if(row.body case final body?)Text(body),
          for(final entry in row.entries)...[Text(entry.question),Text(entry.answer)],
        ]))),
  ];
  @override
  Widget build(BuildContext context){
    if(!_scope||!_current){
      return ListView(padding:const EdgeInsets.all(16),children:[
        const _Heading('Homepage publication review closed','No reviewed content or confirmation is available.'),
        TextButton(onPressed:_close,child:const Text('Return to homepage snapshot preview')),
      ]);
    }
    final review=_review,busy=_request!=null,outcome=_outcome;
    return ListView(padding:const EdgeInsets.all(16),children:[
      _Heading('Review exact homepage publication',_school.displayName),
      const Text('Publish only the reviewed saved draft once, if the native service confirms independent publisher authority. This does not verify current public visibility, delivery or domains.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact homepage publication'),
      if(review!=null&&outcome==null)...[
        Text('Reviewed publication revision: ${review.revision}'),
        const Text('Exact draft selected for publication'),..._summary(review.draft),
        const Text('Current stored published snapshot'),..._summary(review.published),
        CheckboxListTile(value:_confirmed,onChanged:busy?null:(value)=>setState(()=>_confirmed=value==true),
          title:const Text('Confirm this exact saved homepage draft for publication once')),
        FilledButton(onPressed:_confirmed&&!busy&&_runtime.directory.canConfirmHomepagePublication(_school,review)
          ?()=>_submit(check:false):null,child:const Text('Publish exact reviewed homepage draft once')),
      ],
      if(outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          HomepagePublishOutcome.recorded=>'Exact publication receipt and stored pointer readback matched. Public visibility was not verified.',
          HomepagePublishOutcome.observed=>'Exact known publication receipt matched a current stored pointer. Public visibility was not verified.',
          HomepagePublishOutcome.notSent=>'No publication request was sent. Return for fresh review.',
          HomepagePublishOutcome.uncertain=>'Publication could not be confirmed. Do not repeat the request.',
        })),
        if(outcome==HomepagePublishOutcome.uncertain&&review?.mayCheck==true&&!busy)
          OutlinedButton(onPressed:()=>_submit(check:true),child:const Text('Check known homepage publication receipt only')),
      ],
      TextButton(onPressed:_close,child:const Text('Return to homepage snapshot preview')),
    ]);
  }
}
