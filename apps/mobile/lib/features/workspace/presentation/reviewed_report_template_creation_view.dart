part of 'workspace_screen.dart';

class _ReportTemplateCreationView extends StatefulWidget {
  const _ReportTemplateCreationView({super.key,required this.school,required this.runtime,
    required this.lease,required this.onBack});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final AccessLease lease;
  final VoidCallback onBack;
  @override
  State<_ReportTemplateCreationView> createState()=>_ReportTemplateCreationViewState();
}
class _ReportTemplateCreationViewState extends State<_ReportTemplateCreationView>{
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _lease=widget.lease;
  late final _session=_runtime.session;
  VoidCallback? _unregister;
  CancelToken? _request;
  ReviewedReportTemplateCreation? _review;
  ReportTemplateCreationOutcome? _outcome;
  final _keyText=TextEditingController(),_label=TextEditingController();
  final _ordered=<StaffReportSectionKind>[];
  late final _headings={for(final kind in StaffReportSectionKind.values)kind:TextEditingController()};
  bool _confirmed=false,_failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
    identical(widget.lease,_lease)&&_runtime.directory.canReviewReportTemplateCreation(_school)&&_session.isCurrentBearer(_lease);
  bool get _canUse=>_current&&_unregister!=null;
  void _clearText(){
    _keyText.clear();_label.clear();_ordered.clear();
    for(final controller in _headings.values){controller.clear();}
  }
  void _clear(){
    _unregister?.call();_unregister=null;_request?.cancel();_request=null;
    _review?.forget();_review=null;_outcome=null;_confirmed=false;_failed=false;_clearText();
  }
  void _changed(){if(mounted&&!_current){setState(_clear);}}
  @override
  void initState(){
    super.initState();_session.addListener(_changed);
    try{
      _unregister=_session.registerAccessCleanup(_lease,(){if(mounted){setState(_clear);}});
    }on NoWorkspaceSession{_clear();}
  }
  @override
  void didUpdateWidget(covariant _ReportTemplateCreationView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current){_clear();}
  }
  @override
  void dispose(){
    _session.removeListener(_changed);_clear();_keyText.dispose();_label.dispose();
    for(final controller in _headings.values){controller.dispose();}
    super.dispose();
  }
  bool _accept(CancelToken request)=>_canUse&&identical(_request,request)&&!request.isCancelled;
  Future<void> _prepare()async{
    if(!_canUse||_request!=null||_review!=null||_outcome!=null||_ordered.isEmpty){return;}
    final request=CancelToken(),key=_keyText.text,label=_label.text;
    final sections=<ReportTemplateVersionSection>[for(final kind in _ordered)(kind:kind,heading:_headings[kind]!.text)];
    setState((){_request=request;_failed=false;});
    try{
      final review=await _runtime.directory.reviewReportTemplateCreation(_school,key,label,sections,cancel:request);
      if(!_accept(request)){review.forget();return;}
      setState((){_request=null;_review=review;_clearText();});
    }catch(_){
      if(!_accept(request)){return;}
      setState((){_request=null;_failed=true;});
    }
  }
  Future<void> _send({required bool check})async{
    final review=_review;
    if(!_canUse||_request!=null||review==null||
        (check?(_outcome!=ReportTemplateCreationOutcome.uncertain||!review.mayCheck):
          (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmReportTemplateCreation(_school,review)))){
      return;
    }
    final request=CancelToken(),confirmed=_confirmed;
    setState((){_request=request;_confirmed=false;});
    final result=check
      ?await _runtime.directory.checkReportTemplateCreation(_school,review,cancel:request)
      :await _runtime.directory.confirmReportTemplateCreation(_school,review,confirmed:confirmed,cancel:request);
    if(!_accept(request)){return;}
    setState((){
      _request=null;_outcome=result;
      if(result!=ReportTemplateCreationOutcome.uncertain){_review?.forget();_review=null;_clearText();}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current){return const SizedBox.shrink();}
    final review=_review,outcome=_outcome,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to report card templates')),
      _Heading('Create a first immutable report template version',_school.displayName),
      const Text('Propose a permanent new key and ordered template sections. The server checks whether the key is unused when you confirm. This review does not reserve a key or establish absence. No student report cards, grades, approval, release or family access are changed.'),
      if(!_canUse)const Text('Return for a fresh template review.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact private report template creation'),
      if(_failed)const Text('The proposed template or current authority could not be verified. No template request was sent.'),
      if(_canUse&&!busy&&review==null&&outcome==null)...[
        TextField(controller:_keyText,maxLength:40,decoration:const InputDecoration(labelText:'New template key',
          helperText:'Lowercase ASCII letters, digits, hyphens; start with a letter')),
        TextField(controller:_label,maxLength:120,decoration:const InputDecoration(labelText:'New template label')),
        const Text('Choose 1–4 section kinds in the order required. No section is selected automatically.'),
        for(final kind in StaffReportSectionKind.values)
          if(!_ordered.contains(kind))
            OutlinedButton(onPressed:()=>setState(()=>_ordered.add(kind)),child:Text('Add ${kind.label} section')),
        for(var i=0;i<_ordered.length;i++)...[
          Text('Section ${i+1}: ${_ordered[i].label}'),
          TextField(key:ValueKey(_ordered[i]),controller:_headings[_ordered[i]],maxLength:90,
            decoration:InputDecoration(labelText:'${_ordered[i].label} heading')),
          OutlinedButton(onPressed:()=>setState((){
            final kind=_ordered.removeAt(i);_headings[kind]?.clear();
          }),child:Text('Remove ${_ordered[i].label} section')),
        ],
        FilledButton(onPressed:_ordered.isEmpty?null:_prepare,child:const Text('Review exact first template version')),
      ],
      if(_canUse&&review!=null&&review.key!=null&&review.label!=null&&outcome==null&&!busy)...[
        const _Heading('Review proposed first immutable template version','Requested version 1 · Key availability not established'),
        Text(review.key!),Text(review.label!),
        for(var i=0;i<review.sections.length;i++)...[
          Text('Section ${i+1}: ${review.sections[i].kind.label}'),
          Text(review.sections[i].heading),
        ],
        CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
          title:const Text('I confirm requesting this exact first immutable template version once.')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmReportTemplateCreation(_school,review)
          ?()=>_send(check:false):null,child:const Text('Request reviewed first template version')),
      ],
      if(_canUse&&outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          ReportTemplateCreationOutcome.recorded=>'Exact first immutable template version confirmed by its receipt and fresh read-back. No student report card was changed.',
          ReportTemplateCreationOutcome.observed=>'Matching immutable first template version observed by exact known-ID read only. This does not establish which attempt created it.',
          ReportTemplateCreationOutcome.notSent=>'No first template version request was sent by this confirmation. Return for a fresh review.',
          ReportTemplateCreationOutcome.uncertain=>'The first template version outcome could not be verified. Do not submit again.',
        })),
        if(outcome==ReportTemplateCreationOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_send(check:true),child:const Text('Check exact known first template version only')),
      ],
    ]);
  }
}
