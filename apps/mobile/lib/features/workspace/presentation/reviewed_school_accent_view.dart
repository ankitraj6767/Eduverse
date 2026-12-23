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
