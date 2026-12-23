part of 'workspace_screen.dart';

class _StaffInvoiceIssueView extends StatefulWidget {
  const _StaffInvoiceIssueView({
    super.key,required this.school,required this.runtime,required this.onBack,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_StaffInvoiceIssueView> createState()=>_StaffInvoiceIssueViewState();
}

class _StaffInvoiceIssueViewState extends State<_StaffInvoiceIssueView> {
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  CancelToken? _request;
  StaffInvoiceIssuePage? _page;
  StaffInvoiceIssueReview? _review;
  StaffInvoiceIssueOutcome? _outcome;
  bool _confirmed=false,_failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&
    identical(widget.runtime,_runtime)&&_school.canReviewStaffInvoiceIssue&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
    _session.generation==_generation&&_session.protectedReadEpoch==_epoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_scopeChanged);
  }
  void _clear() {
    _request?.cancel();_request=null;_page=null;
    _review?.forget();_review=null;_outcome=null;
    _confirmed=false;_failed=false;
  }
  void _scopeChanged() {
    if(mounted&&!_current) setState(_clear);
  }
  @override
  void didUpdateWidget(covariant _StaffInvoiceIssueView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if(!_current) _clear();
  }
  @override
  void dispose() {
    _session.removeListener(_scopeChanged);
    _clear();
    super.dispose();
  }
  Future<void> _load([StaffInvoiceIssueCursor? after]) async {
    if(!_current||_request!=null) return;
    final request=CancelToken();
    setState((){_clear();_request=request;});
    try {
      final page=await _runtime.directory.staffExistingDraftInvoices(_school,
        after:after,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled) return;
      setState((){_page=page;_request=null;});
    } catch(_) {
      if(!_current||!identical(_request,request)) return;
      setState((){_clear();_failed=true;});
    }
  }
  Future<void> _inspect(StaffInvoiceCandidate row) async {
    if(!_current||_request!=null||_page?.drafts.contains(row)!=true) return;
    final request=CancelToken();
    setState((){_clear();_request=request;});
    try {
      final review=await _runtime.directory.reviewExistingStaffInvoice(_school,row,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled) {
        review.forget();return;
      }
      setState((){_review=review;_request=null;});
    } catch(_) {
      if(!_current||!identical(_request,request)) return;
      setState((){_clear();_failed=true;});
    }
  }
  Future<void> _issue({required bool recover}) async {
    final review=_review;
    if(!_current||_request!=null||review==null||
        (!recover&&(!_confirmed||_outcome!=null||
          !_runtime.directory.canConfirmStaffInvoiceIssue(_school,review)))||
        (recover&&(_outcome!=StaffInvoiceIssueOutcome.uncertain||!review.mayCheck))) {
      return;
    }
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final result=recover
      ? await _runtime.directory.checkStaffInvoiceIssue(_school,review,cancel:request)
      : await _runtime.directory.confirmStaffInvoiceIssue(_school,review,cancel:request);
    if(!_current||!identical(_request,request)||request.isCancelled) return;
    setState((){_request=null;_outcome=result;});
  }
  @override
  Widget build(BuildContext context) {
    if(!_current) return const SizedBox.shrink();
    final page=_page,review=_review,outcome=_outcome,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to school tools')),
      _Heading('Issue an existing draft invoice',_school.displayName),
      const Text('Review an existing stored invoice only. This tool does not create drafts, charge a payment or send a notice.'),
      if(busy) const LinearProgressIndicator(semanticsLabel:'Checking exact private invoice scope'),
      if(_failed) Semantics(liveRegion:true,
        child:const Text('The exact invoice information could not be verified. No draft detail is shown.')),
      if(!busy&&page==null&&review==null)
        FilledButton(onPressed:()=>_load(),child:const Text('Load first existing invoice page')),
      if(page!=null&&!busy)...[
        if(page.drafts.isEmpty) const Text('No draft invoices on this page.'),
        for(final row in page.drafts)
          Card(child:ListTile(title:Text(row.reference),
            subtitle:Text('Stored draft · revision ${row.revision}'),
            onTap:()=>_inspect(row))),
        if(page.next!=null)
          OutlinedButton(onPressed:()=>_load(page.next),child:const Text('Load next invoice page')),
        OutlinedButton(onPressed:()=>_load(),child:const Text('Return to first invoice page')),
      ],
      if(review!=null&&outcome==null&&!busy)...[
        _Heading('Review exact stored draft',review.reference),
        Text('Revision ${review.revision} · Total ${review.formattedTotal}'),
        for(final line in review.lines)
          Card(child:ListTile(title:Text(line.label),subtitle:Text(
            'Due ${line.dueOn.toIso8601String().split('T').first} · ${review.formattedAmount(line)}'))),
        const Text('Issuing this exact stored draft makes its issued record eligible for existing linked-guardian access. It does not prove delivery, notice receipt or payment.'),
        CheckboxListTile(value:_confirmed,onChanged:(value)=>setState(()=>_confirmed=value==true),
          title:const Text('I confirm issuance of this exact reviewed draft.')),
        FilledButton(
          onPressed:_confirmed&&_runtime.directory.canConfirmStaffInvoiceIssue(_school,review)
            ? ()=>_issue(recover:false):null,
          child:const Text('Issue exact existing draft')),
        OutlinedButton(onPressed:()=>setState(_clear),child:const Text('Return without issuing')),
      ],
      if(outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          StaffInvoiceIssueOutcome.recorded=>'Exact issued record confirmed by fresh read-back. No payment, notification or actual guardian delivery is proved.',
          StaffInvoiceIssueOutcome.observed=>'The matching issued record was observed in a new read. This does not identify which attempt issued it.',
          StaffInvoiceIssueOutcome.notSent=>'No issue request was sent by this confirmation. Reload current drafts before any new review.',
          StaffInvoiceIssueOutcome.uncertain=>'The issue outcome could not be verified. Do not submit it again.',
        })),
        if(outcome==StaffInvoiceIssueOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_issue(recover:true),child:const Text('Check exact recorded issue only')),
        OutlinedButton(onPressed:()=>setState(_clear),child:const Text('Return to invoice selection')),
      ],
    ]);
  }
}
