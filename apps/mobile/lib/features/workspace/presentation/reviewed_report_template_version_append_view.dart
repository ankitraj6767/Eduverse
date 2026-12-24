part of 'workspace_screen.dart';

class _ReportTemplateVersionAppendView extends StatefulWidget {
  const _ReportTemplateVersionAppendView({super.key,required this.school,required this.runtime,
    required this.selected,required this.lease,required this.onBack});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StaffReportTemplate selected;
  final AccessLease lease;
  final VoidCallback onBack;
  @override
  State<_ReportTemplateVersionAppendView> createState()=>_ReportTemplateVersionAppendViewState();
}

class _ReportTemplateVersionAppendViewState extends State<_ReportTemplateVersionAppendView>{
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _selected=widget.selected;
  late final _lease=widget.lease;
  late final _session=_runtime.session;
  VoidCallback? _unregister;
  CancelToken? _request;
  ReportTemplateVersionBasis? _basis;
  ReviewedReportTemplateVersionAppend? _review;
  ReportTemplateVersionAppendOutcome? _outcome;
  final _label=TextEditingController();
  final _headings=<TextEditingController?>[];
  bool _confirmed=false,_failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
    identical(widget.selected,_selected)&&identical(widget.lease,_lease)&&
    _school.canAppendReportTemplateVersion&&_session.isCurrentBearer(_lease);
  bool get _canUse=>_current&&_unregister!=null;
  void _clearText(){
    _label.clear();
    for(final controller in _headings){controller?.clear();}
  }
  void _clear(){
    _unregister?.call();_unregister=null;_request?.cancel();_request=null;
    _review?.forget();_review=null;_basis?.forget();_basis=null;
    _confirmed=false;_failed=false;_outcome=null;_clearText();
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
  void didUpdateWidget(covariant _ReportTemplateVersionAppendView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current){_clear();}
  }
  @override
  void dispose(){
    _session.removeListener(_changed);_clear();_label.dispose();
    for(final controller in _headings){controller?.dispose();}
    super.dispose();
  }
  bool _accept(CancelToken request)=>_canUse&&identical(_request,request)&&!request.isCancelled;
  Future<void> _load()async{
    if(!_canUse||_request!=null||_basis!=null||_review!=null||_outcome!=null){return;}
    final request=CancelToken();
    setState((){_request=request;_failed=false;});
    try{
      final basis=await _runtime.directory.loadReportTemplateVersionBasis(_school,_selected,cancel:request);
      if(!_accept(request)){basis.forget();return;}
      setState((){
        _request=null;_basis=basis;_label.text=basis.label??'';
        for(final section in basis.sections){
          _headings.add(section.kind==StaffReportSectionKind.principalRemarks
            ?null:TextEditingController(text:section.heading));
        }
      });
    }catch(_){
      if(!_accept(request)){return;}
      setState((){_request=null;_failed=true;});
    }
  }
  Future<void> _prepare()async{
    final basis=_basis;
    if(!_canUse||_request!=null||basis==null||_review!=null||_outcome!=null||
        basis.sections.length!=_headings.length){return;}
    final request=CancelToken(),label=_label.text;
    final headings=[for(var i=0;i<basis.sections.length;i++)
      _headings[i]?.text??basis.sections[i].heading];
    setState((){_request=request;_failed=false;});
    try{
      final review=await _runtime.directory.reviewReportTemplateVersionAppend(_school,basis,label,headings,cancel:request);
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
        (check?(_outcome!=ReportTemplateVersionAppendOutcome.uncertain||!review.mayCheck):
          (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmReportTemplateVersionAppend(_school,review)))){
      return;
    }
    final request=CancelToken(),confirmed=_confirmed;
    setState((){_request=request;_confirmed=false;});
    final result=check
      ?await _runtime.directory.checkReportTemplateVersionAppend(_school,review,cancel:request)
      :await _runtime.directory.confirmReportTemplateVersionAppend(_school,review,confirmed:confirmed,cancel:request);
    if(!_accept(request)){return;}
    setState((){
      _request=null;_outcome=result;
      if(result!=ReportTemplateVersionAppendOutcome.uncertain){
        _review?.forget();_review=null;_basis?.forget();_basis=null;_clearText();
      }
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current){return const SizedBox.shrink();}
    final basis=_basis,review=_review,label=review?.label,outcome=_outcome,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to report card templates')),
      _Heading('Append an immutable report template version',_school.displayName),
      const Text('Review one existing saved template. Only the label and existing non-principal headings can change. The permanent key, ordered section kinds and principal heading remain unchanged. This does not change student report cards, grades, approval, release or family access.'),
      if(!_canUse)const Text('Return for a fresh template review.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact private report template version'),
      if(_failed)const Text('The exact selected template, proposed changes or current authority could not be verified. No template request was sent.'),
      if(_canUse&&!busy&&review==null&&outcome==null)...[
        if(basis==null)
          FilledButton(onPressed:_load,child:const Text('Load exact selected template version')),
        if(basis!=null)...[
          Text('Saved version ${basis.version}'),
          TextField(controller:_label,maxLength:120,decoration:const InputDecoration(labelText:'Template label')),
          for(var i=0;i<basis.sections.length;i++)...[
            if(_headings[i] case final controller?)
              TextField(key:ValueKey(basis.sections[i].kind),controller:controller,maxLength:90,
                decoration:InputDecoration(labelText:'${basis.sections[i].kind.label} heading'))
            else ...[
              const Text('Principal remarks heading (unchanged)'),
              Text(basis.sections[i].heading),
            ],
          ],
          FilledButton(onPressed:_prepare,child:const Text('Review exact template version append')),
        ],
      ],
      if(_canUse&&basis!=null&&review!=null&&label!=null&&outcome==null&&!busy)...[
        _Heading('Review proposed immutable template version','Saved version ${review.sourceVersion} → Requested next version'),
        const Text('Before label'),Text(basis.label??''),
        const Text('After label'),Text(label),
        for(var i=0;i<review.sections.length;i++)...[
          Text(review.sections[i].kind.label),
          if(review.sections[i].kind==StaffReportSectionKind.principalRemarks)...[
            const Text('Principal remarks heading remains exactly unchanged'),
            Text(review.sections[i].heading),
          ]else ...[
            const Text('Before heading'),Text(basis.sections[i].heading),
            const Text('After heading'),Text(review.sections[i].heading),
          ],
        ],
        CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
          title:const Text('I confirm requesting this exact next immutable template version once.')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmReportTemplateVersionAppend(_school,review)
          ?()=>_send(check:false):null,child:const Text('Request reviewed template version')),
      ],
      if(_canUse&&outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          ReportTemplateVersionAppendOutcome.recorded=>'Exact new immutable template version confirmed by its receipt and fresh read-back. No student report card was changed.',
          ReportTemplateVersionAppendOutcome.observed=>'Matching immutable template version observed by exact known-ID read only. This does not establish which attempt created it.',
          ReportTemplateVersionAppendOutcome.notSent=>'No template version request was sent by this confirmation. Return for a fresh review.',
          ReportTemplateVersionAppendOutcome.uncertain=>'The template version outcome could not be verified. Do not submit again.',
        })),
        if(outcome==ReportTemplateVersionAppendOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_send(check:true),child:const Text('Check exact known template version only')),
      ],
    ]);
  }
}
