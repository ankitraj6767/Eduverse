part of 'workspace_screen.dart';

/// This reviewed tool changes only the accent; it never edits publication,
/// locale, time zone, identity or the existing appearance cache.
class _ReviewedSchoolAccentView extends StatefulWidget {
  const _ReviewedSchoolAccentView({
    super.key,
    required this.school, required this.runtime, required this.onBack,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_ReviewedSchoolAccentView> createState() => _ReviewedSchoolAccentViewState();
}

class _ReviewedSchoolAccentViewState extends State<_ReviewedSchoolAccentView> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  final _target = TextEditingController();
  CancelToken? _request;
  ReviewedSchoolAccentBasis? _basis;
  ReviewedSchoolAccentIntent? _intent;
  ReviewedSchoolAccentOutcome? _outcome;
  bool _confirmed=false,_failed=false,_invalid=false;

  bool get _current => mounted && identical(_school,widget.school) &&
      identical(_runtime,widget.runtime) && _school.permissions.contains('schools.brand.configure') &&
      _session.phase==SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      _session.generation==_generation && _session.protectedReadEpoch==_epoch;

  @override
  void initState(){super.initState();_session.addListener(_scopeChanged);}
  void _clear(){
    _request?.cancel();_request=null;_intent?.forget();_intent=null;
    _basis=null;_outcome=null;_confirmed=false;_failed=false;_invalid=false;
    _target.clear();
  }
  void _scopeChanged(){if(mounted&&!_current)setState(_clear);}
  @override
  void didUpdateWidget(covariant _ReviewedSchoolAccentView oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!_current)_clear();
  }
  @override
  void dispose(){
    _session.removeListener(_scopeChanged);_request?.cancel();
    _intent?.forget();_basis=null;_intent=null;_target.dispose();super.dispose();
  }
  Future<void> _load()async{
    if(!_current||_request!=null||_outcome==ReviewedSchoolAccentOutcome.uncertain)return;
    final request=CancelToken();
    setState((){_clear();_request=request;});
    ReviewedSchoolAccentBasis? result;
    try{
      result=await _runtime.directory.reviewSchoolAccent(_school,cancel:request);
    }catch(_){
      // No editable fields when exact current authority or earlier send is unproved.
    }
    if(!_current||!identical(_request,request))return;
    setState((){_request=null;_basis=result;_failed=result==null;});
  }
  void _prepare(){
    final basis=_basis;
    if(!_current||basis==null||_request!=null||_outcome!=null)return;
    FocusScope.of(context).unfocus();
    final intent=_runtime.directory.prepareSchoolAccent(_school,basis,_target.text);
    setState((){_intent=intent;_confirmed=false;_invalid=intent==null;});
  }
  Future<void> _confirm()async{
    final intent=_intent;
    if(!_current||intent==null||!_confirmed||_request!=null||_outcome!=null)return;
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final outcome=await _runtime.directory.confirmSchoolAccent(_school,intent,cancel:request);
    if(!_current||!identical(_request,request))return;
    setState((){_request=null;_outcome=outcome;});
  }
  Future<void> _observe()async{
    final intent=_intent;
    if(!_current||intent==null||_request!=null||_outcome!=ReviewedSchoolAccentOutcome.uncertain)return;
    final request=CancelToken();
    setState(()=>_request=request);
    final outcome=await _runtime.directory.checkSchoolAccent(_school,intent,cancel:request);
    if(!_current||!identical(_request,request))return;
    setState((){_request=null;_outcome=outcome;});
  }
  Widget _swatch(String caption,String color)=>Row(spacing:12,children:[
    Container(width:40,height:40,decoration:BoxDecoration(
      color:Color(0xff000000|int.parse(color.substring(1),radix:16)),
      border:Border.all(color:Theme.of(context).colorScheme.outline))),
    Expanded(child:Text('$caption: $color')),
  ]);
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final basis=_basis,intent=_intent,outcome=_outcome,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to school settings')),
      _Heading('Review school accent color',_school.displayName),
      const Text('Only the accent color and its revision may change. This does not change the school name, locale, time zone, page publication, roles or modules.'),
      _CurrentBrandingMetadataPanel(key:ValueKey(('branding-metadata',_school,_runtime)),school:_school,runtime:_runtime),
      if(basis==null&&outcome==null)
        FilledButton(onPressed:busy?null:_load,child:const Text('Check exact current accent authority')),
      if(_failed)
        Semantics(liveRegion:true,child:const Text('Exact current accent authority could not be verified or an earlier change remains unresolved. No save is offered.')),
      if(basis!=null&&outcome==null)...[
        Text('Reviewed branding revision: ${basis.revision}'),
        _swatch('Current accent',basis.currentColor),
        Text(basis.publicEnabled
          ?'This school is currently public. A confirmed accent change can affect its public school appearance.'
          :'This school is currently private. The accent change does not publish it.'),
        if(intent==null)...[
          TextField(controller:_target,enabled:!busy,maxLength:7,autocorrect:false,enableSuggestions:false,
            decoration:const InputDecoration(labelText:'New accent (#RRGGBB)'),
            onChanged:(_)=>setState(()=>_invalid=false)),
          if(_invalid)Semantics(liveRegion:true,child:const Text('Enter a different valid six-digit accent color or check current authority again.')),
          FilledButton(onPressed:busy?null:_prepare,child:const Text('Review exact accent change')),
        ]else...[
          _swatch('Reviewed new accent preview',intent.targetColor),
          const Text('Preview only. Nothing changes until the single confirmed save; successful storage does not establish delivery to public or installed clients.'),
          OutlinedButton(onPressed:busy?null:()=>setState((){
            intent.forget();_intent=null;_confirmed=false;
          }),child:const Text('Change reviewed color')),
          CheckboxListTile(value:_confirmed,onChanged:busy?null:(value)=>setState(()=>_confirmed=value==true),
            title:const Text('Confirm this exact accent change once')),
          FilledButton(onPressed:busy||!_confirmed?null:_confirm,child:const Text('Save reviewed accent once')),
        ],
      ],
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact school accent'),
      if(outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          ReviewedSchoolAccentOutcome.recorded=>'The exact saved accent and readback matched at this check. Other branding settings remained unchanged. Public or device delivery is not verified.',
          ReviewedSchoolAccentOutcome.observed=>'The intended exact accent was observed by a fresh read; this does not establish which attempt caused the change.',
          ReviewedSchoolAccentOutcome.notSent=>'No save request was sent. Check exact current authority again before a new review.',
          ReviewedSchoolAccentOutcome.uncertain=>'The result could not be verified. Do not resend. A later or different revision does not establish this attempt.',
        })),
        if(outcome==ReviewedSchoolAccentOutcome.uncertain)
          OutlinedButton(onPressed:busy?null:_observe,child:const Text('Check exact current accent without saving')),
        if(outcome!=ReviewedSchoolAccentOutcome.uncertain)
          OutlinedButton(onPressed:busy?null:_load,child:const Text('Check current accent again')),
      ],
    ]);
  }
}


/// Explicit independent read-only observation; never prepares or resolves a write.
class _CurrentBrandingMetadataPanel extends StatefulWidget{
  const _CurrentBrandingMetadataPanel({super.key,required this.school,required this.runtime});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  @override
  State<_CurrentBrandingMetadataPanel> createState()=>_CurrentBrandingMetadataPanelState();
}

class _CurrentBrandingMetadataPanelState extends State<_CurrentBrandingMetadataPanel>{
  late final _school=widget.school,_runtime=widget.runtime,_session=_runtime.session;
  late final _generation=_session.generation,_epoch=_session.protectedReadEpoch;
  AccessLease? _lease;
  CancelToken? _request;
  CurrentSchoolBrandingMetadata? _metadata;
  VoidCallback? _cleanup;
  Timer? _expiry;
  bool _closed=false,_failed=false;
  bool get _scope=>mounted&&!_closed&&identical(_school,widget.school)&&identical(_runtime,widget.runtime)&&
    _school.permissions.contains('schools.brand.configure')&&_session.phase==SessionPhase.signedIn&&
    !_session.protectedReadsSuspended&&_session.generation==_generation&&_session.protectedReadEpoch==_epoch;
  bool get _current=>_scope&&_lease!=null&&_session.isCurrentBearer(_lease!);
  void _forget(){
    _metadata?.forget();_metadata=null;_lease=null;
    _request?.cancel();_request=null;_cleanup?.call();_cleanup=null;_expiry?.cancel();_expiry=null;
    _failed=false;
  }
  void _retire(){_closed=true;_forget();}
  void _changed(){
    if(mounted&&!_closed&&(!_scope||(_lease!=null&&!_current)))setState(_retire);
  }
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _CurrentBrandingMetadataPanel oldWidget){
    super.didUpdateWidget(oldWidget);if(!_scope||(_lease!=null&&!_current))_retire();
  }
  @override
  void dispose(){_session.removeListener(_changed);_retire();super.dispose();}
  Future<void> _load()async{
    if(!_scope||_request!=null)return;
    final request=CancelToken();
    setState((){_forget();_request=request;});
    try{
      final lease=await _session.access();
      if(!_scope||!identical(_request,request)||request.isCancelled||!_session.isCurrentBearer(lease))throw const NoWorkspaceSession();
      _lease=lease;
      _cleanup=_session.registerAccessCleanup(lease,(){if(mounted&&!_closed)setState(_retire);});
      _expiry=Timer.periodic(const Duration(seconds:1),(_){if(!_current)_changed();});
      final metadata=await _runtime.directory.readCurrentSchoolBrandingMetadata(_school,lease,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled||metadata.current==null){
        metadata.forget();return;
      }
      setState((){_metadata=metadata;_request=null;});
    }catch(_){
      if(_scope&&identical(_request,request)){
        setState((){_forget();_failed=true;});
      }
    }
  }
  @override
  Widget build(BuildContext context){
    if(!_scope||(_lease!=null&&!_current)){if(!_closed)_retire();return const SizedBox.shrink();}
    final metadata=_metadata?.current;
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('Current stored branding settings (read-only)'),
      const Text('This is a separate exact read. It does not resolve a save or prove public or installed-client delivery.'),
      if(metadata!=null)...[
        Text('Configured time zone: ${metadata.timezone}'),
        Text('Configured locale: ${metadata.locale}'),
        Text('Stored accent: ${metadata.color}'),
        Text('Stored branding revision: ${metadata.revision}'),
        Text(metadata.publicEnabled?'Stored public-enabled setting: enabled':'Stored public-enabled setting: disabled'),
        TextButton(onPressed:()=>setState(_forget),child:const Text('Clear stored branding settings')),
      ],
      if(_failed)const Text('Current stored settings could not be verified.'),
      if(_request!=null)
        const LinearProgressIndicator(semanticsLabel:'Checking stored branding settings')
      else
        OutlinedButton(onPressed:_load,child:const Text('Check current stored branding settings')),
    ]);
  }
}
