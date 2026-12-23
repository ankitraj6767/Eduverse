part of 'workspace_screen.dart';

class _ReviewedHelpdeskCategoryView extends StatefulWidget {
  const _ReviewedHelpdeskCategoryView({super.key,required this.school,
    required this.runtime,required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback close;
  @override
  State<_ReviewedHelpdeskCategoryView> createState()=>_ReviewedHelpdeskCategoryViewState();
}
class _ReviewedHelpdeskCategoryViewState extends State<_ReviewedHelpdeskCategoryView>{
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  final _label=TextEditingController();
  ReviewedHelpdeskCategoryPage? _page;
  ReviewedHelpdeskCategoryBasis? _basis;
  ReviewedHelpdeskCategoryIntent? _intent;
  ReviewedHelpdeskCategoryOutcome? _outcome;
  CancelToken? _pending;
  VoidCallback? _cleanup;
  bool _failed=false,_invalid=false,_confirmed=false,_enabled=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
    _session.generation==_generation&&_session.protectedReadEpoch==_epoch&&
    _school.permissions.contains('helpdesk.categories.manage');
  void _clear(){
    _cleanup?.call();_cleanup=null;_pending?.cancel();_pending=null;
    _intent?.forget();_intent=null;_outcome=null;_basis=null;_page=null;
    _label.clear();_enabled=false;_failed=false;_invalid=false;_confirmed=false;
  }
  void _changed(){if(mounted&&!_current)setState(_clear);}
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _ReviewedHelpdeskCategoryView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();_label.dispose();super.dispose();}
  Future<void> _load([ReviewedHelpdeskCategoryChoice? after])async{
    if(!_current||_pending!=null||_outcome==ReviewedHelpdeskCategoryOutcome.uncertain)return;
    final request=CancelToken();
    setState((){_clear();_pending=request;});
    try{
      final lease=await _session.access();
      if(!_current||!identical(_pending,request)||request.isCancelled)return;
      _cleanup=_session.registerAccessCleanup(lease,(){if(mounted)setState(_clear);});
      final page=await _runtime.directory.reviewedHelpdeskCategoryPage(
        _school,after:after,cancel:request);
      if(!_current||!identical(_pending,request)||request.isCancelled)return;
      setState((){_pending=null;_page=page;});
    }catch(_){
      if(!_current||!identical(_pending,request))return;
      setState((){_pending=null;_failed=true;});
    }
  }
  Future<void> _select(ReviewedHelpdeskCategoryChoice choice)async{
    if(!_current||_pending!=null||_outcome!=null||_page?.rows.contains(choice)!=true)return;
    final request=CancelToken();
    setState((){_pending=request;_page=null;_failed=false;});
    try{
      final basis=await _runtime.directory.reviewHelpdeskCategory(_school,choice,cancel:request);
      if(!_current||!identical(_pending,request)||request.isCancelled)return;
      setState((){_pending=null;_basis=basis;_label.text=basis.label;_enabled=basis.enabled;});
    }catch(_){
      if(!_current||!identical(_pending,request))return;
      setState((){_pending=null;_failed=true;});
    }
  }
  void _prepare(){
    final basis=_basis;
    if(!_current||_pending!=null||basis==null||_outcome!=null)return;
    FocusScope.of(context).unfocus();
    final intent=_runtime.directory.prepareHelpdeskCategory(_school,basis,_label.text,_enabled);
    setState((){_intent=intent;_confirmed=false;_invalid=intent==null;});
  }
  Future<void> _send({required bool recovery})async{
    final intent=_intent;
    if(!_current||_pending!=null||intent==null||
        (recovery?_outcome!=ReviewedHelpdeskCategoryOutcome.uncertain:
          (!_confirmed||_outcome!=null))) {
      return;
    }
    final request=CancelToken();
    setState((){_pending=request;_confirmed=false;});
    final result=recovery
      ?await _runtime.directory.checkHelpdeskCategory(_school,intent,cancel:request)
      :await _runtime.directory.confirmHelpdeskCategory(_school,intent,cancel:request);
    if(!_current||!identical(_pending,request)||request.isCancelled)return;
    setState((){
      _pending=null;_outcome=result;_page=null;_basis=null;_label.clear();_enabled=false;
      if(result!=ReviewedHelpdeskCategoryOutcome.uncertain){intent.forget();_intent=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final page=_page,basis=_basis,intent=_intent,outcome=_outcome,busy=_pending!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.close,child:const Text('Return to helpdesk categories')),
      _Heading('Review existing helpdesk category',_school.displayName),
      const Text('Only the selected category label and enabled setting can change. Its code is immutable. Disabling affects new category use, not the stored history of existing tickets. This tool does not open or change tickets.'),
      if(page==null&&basis==null&&outcome==null)
        FilledButton(onPressed:busy?null:()=>_load(),child:const Text('Load current categories for review')),
      if(_failed)
        Semantics(liveRegion:true,child:const Text('Exact current category authority or selected metadata could not be verified. No save is offered.')),
      if(page!=null)...[
        if(page.rows.isEmpty)const Text('No category rows were returned on this page.'),
        for(final row in page.rows)
          Card(child:ListTile(title:Text(row.label),subtitle:Text('Code: ${row.code}\n${row.enabled?'Enabled':'Disabled'} · Revision ${row.revision}'),
            onTap:busy?null:()=>_select(row))),
        if(page.next!=null)
          OutlinedButton(onPressed:busy?null:()=>_load(page.next),child:const Text('Next category page')),
        OutlinedButton(onPressed:busy?null:()=>_load(),child:const Text('Load first category page')),
      ],
      if(basis!=null&&outcome==null)...[
        Text('Selected code: ${basis.code} · Revision ${basis.revision}'),
        Text('Current label: ${basis.label}'),
        Text('Current setting: ${basis.enabled?'Enabled':'Disabled'}'),
        if(intent==null)...[
          TextField(controller:_label,enabled:!busy,maxLength:120,autocorrect:false,enableSuggestions:false,
            decoration:const InputDecoration(labelText:'Proposed category label'),
            onChanged:(_)=>setState(()=>_invalid=false)),
          CheckboxListTile(value:_enabled,onChanged:busy?null:(value)=>setState(()=>_enabled=value==true),
            title:const Text('Enable this category for new use')),
          if(_invalid)
            Semantics(liveRegion:true,child:const Text('Enter a different valid category label or change the enabled setting. Use no leading/trailing whitespace or control characters.')),
          FilledButton(onPressed:busy?null:_prepare,child:const Text('Review exact category change')),
        ]else...[
          Text('Reviewed label: ${intent.label}'),
          Text('Reviewed setting: ${intent.enabled?'Enabled':'Disabled'}'),
          OutlinedButton(onPressed:busy?null:()=>setState((){
            intent.forget();_intent=null;_confirmed=false;
          }),child:const Text('Change reviewed proposal')),
          CheckboxListTile(value:_confirmed,onChanged:busy?null:(value)=>setState(()=>_confirmed=value==true),
            title:const Text('Confirm this exact category change once')),
          FilledButton(onPressed:busy||!_confirmed?null:()=>_send(recovery:false),
            child:const Text('Save reviewed category once')),
        ],
        OutlinedButton(onPressed:busy?null:()=>_load(),child:const Text('Discard review and load categories again')),
      ],
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact helpdesk category'),
      if(outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          ReviewedHelpdeskCategoryOutcome.recorded=>'The exact saved category and fresh current readback matched at this check.',
          ReviewedHelpdeskCategoryOutcome.observed=>'The exact intended category was observed by a fresh current read. This does not identify which attempt caused it.',
          ReviewedHelpdeskCategoryOutcome.notSent=>'No save was sent. Reload the exact current category for a new review.',
          ReviewedHelpdeskCategoryOutcome.uncertain=>'The result could not be verified. Do not resend. A different or later revision does not prove this attempt.',
        })),
        if(outcome==ReviewedHelpdeskCategoryOutcome.uncertain&&intent?.mayCheck==true)
          OutlinedButton(onPressed:busy?null:()=>_send(recovery:true),child:const Text('Check exact category without saving')),
        if(outcome!=ReviewedHelpdeskCategoryOutcome.uncertain)
          OutlinedButton(onPressed:busy?null:()=>_load(),child:const Text('Load current categories again')),
      ],
    ]);
  }
}
