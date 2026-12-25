part of 'workspace_screen.dart';

class _ReviewedInstitutionProfileView extends StatefulWidget{
  const _ReviewedInstitutionProfileView({super.key,required this.school,required this.runtime,required this.onBack});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_ReviewedInstitutionProfileView> createState()=>_ReviewedInstitutionProfileState();
}

class _ReviewedInstitutionProfileState extends State<_ReviewedInstitutionProfileView>{
  late final _school=widget.school,_runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _account=_session.generation,_epoch=_session.protectedReadEpoch;
  AccessLease? _lease;
  VoidCallback? _cleanup;
  Timer? _expiry;
  CancelToken? _request;
  ReviewedInstitutionProfileBasis? _basis;
  ReviewedInstitutionProfileIntent? _intent;
  ReviewedInstitutionProfileOutcome? _outcome;
  String? _category,_framework;
  bool _clearSelected=false,_confirmed=false,_failed=false,_retired=false;
  bool get _scope=>mounted&&!_retired&&identical(_school,widget.school)&&identical(_runtime,widget.runtime)&&
    _school.permissions.contains('schools.profile.configure')&&_session.phase==SessionPhase.signedIn&&
    _session.generation==_account&&_session.protectedReadEpoch==_epoch&&!_session.protectedReadsSuspended;
  bool get _current=>_scope&&_lease!=null&&_session.isCurrentBearer(_lease!);
  bool _owns(CancelToken request)=>_current&&identical(_request,request)&&!request.isCancelled;
  void _clearForm(){
    _request?.cancel();_request=null;
    _intent?.forget();_intent=null;_basis?.forget();_basis=null;
    _category=null;_framework=null;_clearSelected=false;_confirmed=false;_outcome=null;_failed=false;
  }
  void _retire(){
    if(_retired)return;
    _retired=true;_clearForm();_expiry?.cancel();_expiry=null;_cleanup?.call();_cleanup=null;_lease=null;
  }
  void _changed(){
    if(mounted&&!_retired&&(!_scope||(_lease!=null&&!_current)))setState(_retire);
  }
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _ReviewedInstitutionProfileView oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!_scope){_retire();}
  }
  @override
  void dispose(){_session.removeListener(_changed);_retire();super.dispose();}
  void _close(){_retire();widget.onBack();}
  Future<void> _load()async{
    if(!_scope||_request!=null||_outcome==ReviewedInstitutionProfileOutcome.uncertain)return;
    final request=CancelToken();
    setState((){_clearForm();_request=request;});
    try{
      if(_lease==null){
        final lease=await _session.access();
        if(!_scope||!identical(_request,request)||!_session.isCurrentBearer(lease))throw const NoWorkspaceSession();
        _lease=lease;
        _cleanup=_session.registerAccessCleanup(lease,(){if(mounted&&!_retired)setState(_retire);});
        _expiry=Timer.periodic(const Duration(milliseconds:250),(_)=>_changed());
      }
      final basis=await _runtime.directory.reviewInstitutionProfile(_school,cancel:request);
      if(!_owns(request)){basis.forget();return;}
      setState((){_basis=basis;_request=null;});
    }catch(_){
      if(_owns(request)){setState((){_request=null;_failed=true;});}
      else if(mounted&&!_retired&&identical(_request,request)){setState(_retire);}
    }
  }
  void _prepare(){
    final basis=_basis;
    if(!_current||basis==null||_request!=null||_intent!=null||_outcome!=null)return;
    final pair=_clearSelected?(category:null,framework:null):(category:_category,framework:_framework);
    if(!validInstitutionProfilePair(pair)||pair==basis.current)return;
    final intent=_runtime.directory.prepareInstitutionProfile(_school,basis,pair);
    if(intent==null){setState(_retire);return;}
    setState((){_intent=intent;_confirmed=false;});
  }
  Future<void> _submit({required bool observe})async{
    final intent=_intent;
    if(!_current||intent==null||_request!=null||
      (observe?_outcome!=ReviewedInstitutionProfileOutcome.uncertain:(!_confirmed||_outcome!=null))) {
      return;
    }
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final result=observe
      ?await _runtime.directory.checkInstitutionProfile(_school,intent,cancel:request)
      :await _runtime.directory.confirmInstitutionProfile(_school,intent,cancel:request);
    if(!_owns(request))return;
    setState((){
      _request=null;_outcome=result;
      if(result!=ReviewedInstitutionProfileOutcome.uncertain){
        _intent?.forget();_intent=null;_basis?.forget();_basis=null;
        _category=null;_framework=null;_clearSelected=false;
      }
    });
  }
  String _pair(InstitutionProfilePair pair)=>pair.category==null?'Unconfigured':'${pair.category} / ${pair.framework}';
  @override
  Widget build(BuildContext context){
    if(_lease!=null&&!_current){_retire();}
    if(_retired)return const _Notice('Institution profile unavailable','Return to school tools for a fresh current review.');
    final basis=_basis,current=basis?.current,revision=basis?.revision,intent=_intent,outcome=_outcome,busy=_request!=null;
    final target=_clearSelected?(category:null,framework:null):(category:_category,framework:_framework);
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:_close,child:const Text('Return to school settings')),
      _Heading('Review institution profile',_school.displayName),
      const Text('Private, self-described institution category and curriculum framework only. No affiliation, compliance, grade policy, public profile or module is changed.'),
      if(basis==null&&outcome==null)
        FilledButton(onPressed:busy?null:_load,child:const Text('Check exact current profile authority')),
      if(_failed)const Text('Current profile is unavailable to this account or disabled for this school. No saved status was inferred.'),
      if(current!=null&&revision!=null&&outcome==null)...[
        Text('Reviewed profile revision: $revision'),
        Text('Current profile: ${_pair(current)}'),
        if(intent==null)...[
          const Text('Choose institution category'),
          Wrap(spacing:8,children:[for(final item in institutionCategories)
            ChoiceChip(label:Text(item),selected:_category==item&&!_clearSelected,
              onSelected:busy?null:(_)=>setState((){_category=item;_clearSelected=false;}))]),
          const Text('Choose curriculum framework'),
          Wrap(spacing:8,children:[for(final item in curriculumFrameworks)
            ChoiceChip(label:Text(item),selected:_framework==item&&!_clearSelected,
              onSelected:busy?null:(_)=>setState((){_framework=item;_clearSelected=false;}))]),
          if(current.category!=null)
            OutlinedButton(onPressed:busy?null:()=>setState((){_category=null;_framework=null;_clearSelected=true;}),
              child:const Text('Review clearing both profile fields')),
          if(_clearSelected)const Text('Selected change: clear both profile fields'),
          FilledButton(onPressed:busy||!validInstitutionProfilePair(target)||target==current||
              (!_clearSelected&&_category==null)?null:_prepare,child:const Text('Review exact profile change')),
        ]else if(intent.target case final reviewed?)...[
          Text('Reviewed new profile: ${_pair(reviewed)}'),
          const Text('Nothing changes until confirmed once. Clearing also appends a new version.'),
          OutlinedButton(onPressed:busy?null:()=>setState((){intent.forget();_intent=null;_confirmed=false;}),
            child:const Text('Change reviewed profile')),
          CheckboxListTile(value:_confirmed,onChanged:busy?null:(value)=>setState(()=>_confirmed=value==true),
            title:const Text('Confirm this exact profile change once')),
          FilledButton(onPressed:busy||!_confirmed?null:()=>_submit(observe:false),child:const Text('Save reviewed profile once')),
        ],
      ],
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact institution profile'),
      if(outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          ReviewedInstitutionProfileOutcome.recorded=>'The exact profile receipt and current readback matched. No affiliation or public setting was verified.',
          ReviewedInstitutionProfileOutcome.observed=>'The exact intended profile was observed by a fresh read. This does not establish which attempt caused it.',
          ReviewedInstitutionProfileOutcome.notSent=>'No save request was sent. Check exact current authority before a new review.',
          ReviewedInstitutionProfileOutcome.uncertain=>'The save result could not be verified. Do not resend. A different or later revision cannot establish this attempt.',
        })),
        if(outcome==ReviewedInstitutionProfileOutcome.uncertain)
          OutlinedButton(onPressed:busy?null:()=>_submit(observe:true),child:const Text('Check exact current profile without saving')),
        if(outcome!=ReviewedInstitutionProfileOutcome.uncertain)
          OutlinedButton(onPressed:busy?null:_load,child:const Text('Check current profile again')),
      ],
    ]);
  }
}
