part of 'workspace_screen.dart';

/// Explicit private snapshot comparison. Neither pointer nor permission flags
/// become a write action or a claim about the current public website.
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
  bool get _current=>mounted&&identical(_school,widget.school)&&identical(_runtime,widget.runtime)&&
      _school.canPreviewPrivateHomepage&&_session.phase==SessionPhase.signedIn&&
      !_session.protectedReadsSuspended&&_session.generation==_generation&&_session.protectedReadEpoch==_epoch;
  @override
  void initState(){super.initState();_session.addListener(_scopeChanged);}
  void _clear(){_request?.cancel();_request=null;_preview=null;_failed=false;}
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
    final preview=_preview;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to school tools')),
      _Heading('Private homepage snapshot preview',_school.displayName),
      const Text('Read-only comparison for this school. A stored published pointer does not establish current public visibility, branding, delivery or external availability.'),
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
