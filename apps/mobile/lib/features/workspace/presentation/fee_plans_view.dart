part of 'workspace_screen.dart';

class _FeePlansWithReceiptSummary extends StatefulWidget {
  const _FeePlansWithReceiptSummary({
    required super.key, required this.school, required this.runtime, required this.select,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ValueChanged<FeePlanLink> select;
  @override
  State<_FeePlansWithReceiptSummary> createState() => _FeePlansWithReceiptSummaryState();
}

class _FeePlansWithReceiptSummaryState extends State<_FeePlansWithReceiptSummary> {
  bool _showSummary = false, _showCreation = false;
  final _creation = GlobalKey<_FeeDraftCreationPaneState>();

  bool get _canCreate => widget.runtime.directory.canReviewFeeDraftCreation(widget.school);

  @override
  void didUpdateWidget(covariant _FeePlansWithReceiptSummary oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.school,widget.school) ||
        !identical(oldWidget.runtime,widget.runtime) || !widget.school.permissions.contains('fees.read')) {
      _showSummary = false;
    }
    if (!identical(oldWidget.school,widget.school) ||
        !identical(oldWidget.runtime,widget.runtime) || !_canCreate) {
      _creation.currentState?._retire();
      _showCreation = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school, runtime = widget.runtime;
    if (_showCreation && !_canCreate) {
      _creation.currentState?._retire();
      _showCreation=false;
    }
    if (_showCreation && _canCreate) {
      return _FeeDraftCreationPane(key:_creation,school:school,runtime:runtime,
        close:(){
          _creation.currentState?._retire();
          if(mounted)setState(()=>_showCreation=false);
        });
    }
    if (_showSummary && school.permissions.contains('fees.read')) {
      return _RecordedFeeReceiptSummaryView(school:school,runtime:runtime,
        onBack:()=>setState(()=>_showSummary=false));
    }
    return _FeePlansView(
      key:ValueKey(('fee-plans',school.id)),
      school:school,runtime:runtime,select:widget.select,
      openCreation:_canCreate?()=>setState(()=>_showCreation=true):null,
      openSummary:school.permissions.contains('fees.read')
        ?()=>setState(()=>_showSummary=true):null);
  }
}

class _FeePlansView extends StatelessWidget {
  const _FeePlansView({
    required this.school,
    required this.runtime,
    required this.select,
    required this.openSummary,
    required this.openCreation,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ValueChanged<FeePlanLink> select;
  final VoidCallback? openSummary, openCreation;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<FeePlansPage, FeePlanCursor>(
        load: (after, cancel) =>
            runtime.directory.feePlans(school, after: after, cancel: cancel),
        signOut: runtime.session.signOut,
        errorTitle: 'Fee plans could not be loaded',
        content: (data, page, first, next) => _List(
          count: data.plans.length + 3,
          item: (_, index) {
            if (index == 0) {
              if (openSummary == null && openCreation == null) {
                return _Heading('Fee plans', '${school.displayName} · Read only');
              }
              return Column(crossAxisAlignment:CrossAxisAlignment.start,spacing:8,children:[
                _Heading('Fee plans', '${school.displayName} · Read only'),
                if(openSummary!=null)
                  OutlinedButton(onPressed:openSummary,child:const Text('Recorded offline receipt summary')),
                if(openCreation!=null)
                  OutlinedButton(onPressed:openCreation,child:const Text('Review new fee plan draft')),
              ]);
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh fee plans',
              );
            }
            if (index < data.plans.length + 2) {
              final plan = data.plans[index - 2];
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.receipt_long_outlined),
                  title: Text(plan.label),
                  subtitle: Text('${plan.status}\n${plan.academicScope}'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => select(plan.link),
                ),
              );
            }
            return _WorkspacePageEnd(
              page: page,
              empty: data.plans.isEmpty
                  ? (page == 1
                        ? 'No fee plans are listed.'
                        : 'No more fee plans are listed.')
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          },
        ),
      );
}

class _FeePlanDetailView extends StatefulWidget {
  const _FeePlanDetailView({
    required this.school,
    required this.selection,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final FeePlanLink selection;
  final WorkspaceRuntime runtime;

  @override
  State<_FeePlanDetailView> createState() => _FeePlanDetailViewState();
}

class _FeePlanDetailViewState extends State<_FeePlanDetailView> {
  FeePlanDetails? _reviewed;
  int _refresh = 0;
  SchoolMembership get school => widget.school;
  FeePlanLink get selection => widget.selection;
  WorkspaceRuntime get runtime => widget.runtime;
  @override
  void initState() {
    super.initState();
    runtime.session.addListener(_privacyChanged);
  }
  void _privacyChanged() {
    if (_reviewed != null && (runtime.session.phase != SessionPhase.signedIn || runtime.session.protectedReadsSuspended)) {
      setState(() { _reviewed = null; _refresh++; });
    }
  }
  @override
  void didUpdateWidget(covariant _FeePlanDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.runtime, runtime)) {
      oldWidget.runtime.session.removeListener(_privacyChanged);
      runtime.session.addListener(_privacyChanged);
    }
    if (!identical(oldWidget.runtime, runtime) || !identical(oldWidget.school, school) ||
        !identical(oldWidget.selection, selection)) {
      _reviewed = null;
      _refresh++;
    }
  }
  @override
  void dispose() {
    runtime.session.removeListener(_privacyChanged);
    _reviewed = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reviewed = _reviewed;
    if (reviewed != null) {
      return _FeePublicationPane(school: school, runtime: runtime, basis: reviewed,
        close: () => setState(() { _reviewed = null; _refresh++; }));
    }
    return _WorkspacePager<FeePlanDetails, Never>(
    key: ValueKey(_refresh),
    load: (_, cancel) =>
        runtime.directory.readFeePlan(school, selection, cancel: cancel),
    signOut: runtime.session.signOut,
    errorTitle: 'Fee plan could not be loaded',
    content: (data, page, first, _) => _List(
      count: data.lines.length + 4 + (runtime.directory.canReviewFeePublication(school, data) ? 1 : 0),
      item: (context, index) {
        if (index == 0) {
          return _Heading(data.plan.label, '${school.displayName} · Fee plan');
        }
        if (index == 1) {
          return _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh fee plan',
          );
        }
        if (index == 2) {
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                spacing: 8,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Status: ${data.plan.status}'),
                  Text(data.plan.academicScope),
                  Text('Planned total: ${data.formattedTotal}'),
                  const Text(
                    'This is a planned schedule, not a student balance or a bill.',
                  ),
                ],
              ),
            ),
          );
        }
        if (index == 3) {
          return const _Heading('Planned dues', 'Dates set by the school.');
        }
        if (index == data.lines.length + 4) {
          return OutlinedButton(onPressed: () => setState(() => _reviewed = data),
              child: const Text('Review exact fee plan publication change'));
        }
        final line = data.lines[index - 4];
        final date = MaterialLocalizations.of(
          context,
        ).formatFullDate(line.dueOn);
        return Card(
          child: ListTile(
            title: Text(line.label),
            subtitle: Text('Due: $date\n${data.formattedAmount(line)}'),
          ),
        );
      },
    ),
  );
  }
}

class _FeePublicationPane extends StatefulWidget {
  const _FeePublicationPane({required this.school, required this.runtime, required this.basis, required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final FeePlanDetails basis;
  final VoidCallback close;
  @override
  State<_FeePublicationPane> createState() => _FeePublicationPaneState();
}

class _FeePublicationPaneState extends State<_FeePublicationPane> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _basis = widget.basis;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  ReviewedFeePublication? _review;
  FeePublicationOutcome? _outcome;
  CancelToken? _pending;
  bool _unavailable = false;

  bool get _current => mounted && identical(_school, widget.school) && identical(_runtime, widget.runtime) &&
      identical(_basis, widget.basis) && _school.permissions.contains('fees.manage') &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      _session.generation == _generation && _session.protectedReadEpoch == _epoch;
  @override
  void initState() {
    super.initState();
    _session.addListener(_privacyChanged);
    unawaited(_load());
  }
  void _forget() {
    _pending?.cancel();
    _pending = null;
    _review?.forget();
    _review = null;
    _outcome = null;
    _unavailable = false;
  }
  void _privacyChanged() {
    if (mounted && !_current) setState(_forget);
  }
  @override
  void didUpdateWidget(covariant _FeePublicationPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _forget();
  }
  @override
  void dispose() {
    _session.removeListener(_privacyChanged);
    _forget();
    super.dispose();
  }
  Future<void> _load() async {
    if (!_current || _pending != null) return;
    final request = CancelToken();
    setState(() { _forget(); _pending = request; });
    ReviewedFeePublication? review;
    try {
      review = await _runtime.directory.prepareFeePublication(_school, _basis, cancel: request);
    } catch (_) {
      // Stale, unavailable or unauthorized data cannot offer a confirmation.
    }
    if (!_current || !identical(_pending, request)) {
      review?.forget();
      return;
    }
    setState(() { _pending = null; _review = review; _unavailable = review == null; });
  }
  Future<void> _confirm({bool checkOnly = false}) async {
    final review = _review;
    if (!_current || _pending != null || review == null ||
        (checkOnly ? _outcome != FeePublicationOutcome.uncertain : _outcome != null)) {
      return;
    }
    final request = CancelToken();
    setState(() => _pending = request);
    final outcome = checkOnly
      ? await _runtime.directory.checkFeePublication(_school, review, cancel: request)
      : await _runtime.directory.confirmFeePublication(_school, review, cancel: request);
    if (!_current || !identical(_pending, request)) return;
    setState(() {
      _pending = null;
      _outcome = outcome;
      if (outcome != FeePublicationOutcome.uncertain) {
        review.forget();
        _review = null;
      }
    });
  }
  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final review = _review, outcome = _outcome;
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Exact fee plan publication change'),
      const Text('Only the selected planned schedule publication status changes. No amounts, due dates, invoices, payments or student balances are changed by this action.'),
      if (_pending != null)
        const LinearProgressIndicator(semanticsLabel: 'Checking exact fee plan publication')
      else if (outcome != null) ...[
        Semantics(liveRegion: true, child: Text(switch (outcome) {
          FeePublicationOutcome.recorded => 'The exact reviewed publication change and matching read-back were verified.',
          FeePublicationOutcome.observed => 'The exact expected next plan revision was observed. This does not prove which attempt changed it.',
          FeePublicationOutcome.notSent => 'The exact plan or current authority could not be verified. No publication change was sent.',
          FeePublicationOutcome.uncertain => 'The publication change could not be confirmed. It may already be recorded. Check the exact next revision only; do not resend.',
        })),
        if (outcome == FeePublicationOutcome.uncertain)
          OutlinedButton(onPressed: () => _confirm(checkOnly: true),
              child: const Text('Check exact fee plan revision only'))
        else if (outcome != FeePublicationOutcome.notSent)
          const Text('This is evidence of the reviewed revision, not a promise of ongoing publication, billing or student access.'),
      ] else if (review != null) ...[
        Text(review.label),
        Text('Reviewed revision: ${review.revision}'),
        Text('Current reviewed status: ${review.targetPublished ? 'Draft / unpublished' : 'Published'}'),
        Text('Requested status: ${review.targetPublished ? 'Published' : 'Draft / unpublished'}'),
        Text('Unchanged planned total: ${review.formattedTotal}'),
        for (final line in _basis.lines)
          Text('${line.label} · ${_basis.formattedAmount(line)} · ${MaterialLocalizations.of(context).formatFullDate(line.dueOn)}'),
        FilledButton(onPressed: _confirm, child: const Text('Confirm exact fee plan publication change')),
      ] else if (_unavailable)
        const Text('The exact current plan and publication authority could not be verified. No publication change was sent.'),
      OutlinedButton(onPressed: widget.close, child: const Text('Back to refreshed fee plan')),
    ]);
  }
}

class _FeeDraftLineFields {
  final label=TextEditingController(), date=TextEditingController(), amount=TextEditingController();
  void clear(){label.clear();date.clear();amount.clear();}
  void dispose(){label.dispose();date.dispose();amount.dispose();}
}

class _FeeDraftCreationPane extends StatefulWidget {
  const _FeeDraftCreationPane({super.key,required this.school,required this.runtime,required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback close;
  @override
  State<_FeeDraftCreationPane> createState()=>_FeeDraftCreationPaneState();
}

class _FeeDraftCreationPaneState extends State<_FeeDraftCreationPane> {
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  final _lifetime=CancelToken();
  final _label=TextEditingController();
  final _lines=<_FeeDraftLineFields>[_FeeDraftLineFields()];
  List<AcademicYear> _years=[];
  List<AcademicClass> _classes=[];
  List<FeeDraftCurrency> _currencies=[];
  AcademicYear? _year;
  AcademicClass? _selectedClass;
  FeeDraftCurrency? _currency;
  AccessLease? _lease;
  VoidCallback? _cleanup;
  Timer? _expiry;
  CancelToken? _pending;
  ReviewedFeeDraftCreation? _review;
  FeeDraftCreationOutcome? _outcome;
  bool _retired=false,_loading=true,_wholeYear=false,_confirmed=false,_invalid=false,_attempted=false;
  bool _showYears=false,_showClasses=false,_showCurrencies=false;

  bool get _scope=>mounted&&!_retired&&!_lifetime.isCancelled&&
    identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
    _session.generation==_generation&&_session.protectedReadEpoch==_epoch&&
    _runtime.directory.canReviewFeeDraftCreation(_school);
  bool get _current=>_scope&&_lease!=null&&_session.isCurrentBearer(_lease!);
  bool _owns(CancelToken request)=>_current&&identical(_pending,request)&&!request.isCancelled;

  @override
  void initState(){
    super.initState();
    _session.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_)=>_open());
  }

  void _clearInputs(){
    _label.clear();
    for(final line in _lines){line.clear();}
    _confirmed=false;_invalid=false;
  }

  void _retire(){
    if(_retired)return;
    _retired=true;
    _expiry?.cancel();_expiry=null;
    _cleanup?.call();_cleanup=null;
    _lifetime.cancel();
    _pending?.cancel();_pending=null;
    _review?.forget();_review=null;_outcome=null;
    _lease=null;_year=null;_selectedClass=null;_currency=null;
    _years=[];_classes=[];_currencies=[];_wholeYear=false;
    _showYears=false;_showClasses=false;_showCurrencies=false;
    _clearInputs();
  }

  void _changed(){
    if(mounted&&!_retired&&(!_scope||(_lease!=null&&!_current))){
      setState(_retire);
    }
  }

  @override
  void didUpdateWidget(covariant _FeeDraftCreationPane oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!_scope){_retire();}
  }

  @override
  void dispose(){
    _session.removeListener(_changed);
    _retire();
    _label.dispose();
    for(final line in _lines){line.dispose();}
    super.dispose();
  }

  void _close(){
    if(!mounted)return;
    _retire();
    widget.close();
  }

  Future<void> _open()async{
    if(!_scope)return;
    try{
      final lease=await _session.access();
      if(!_scope||!_session.isCurrentBearer(lease)){throw const NoWorkspaceSession();}
      _lease=lease;
      _cleanup=_session.registerAccessCleanup(lease,(){
        if(mounted&&!_retired)setState(_retire);
      });
      _expiry=Timer.periodic(const Duration(milliseconds:250),(_)=>_changed());
      final options=await _runtime.directory.feeDraftCreationOptions(_school,lease,cancel:_lifetime);
      if(!_current)return;
      setState((){
        _years=options.years;_currencies=options.currencies;_loading=false;
      });
    }catch(_){
      if(mounted&&!_retired)setState(_retire);
    }
  }

  Future<void> _chooseYear(AcademicYear? year)async{
    if(!_current||_pending!=null||_review!=null||_attempted||year==null||
        !_years.any((value)=>identical(value,year))){return;}
    final lease=_lease!,request=CancelToken();
    setState((){
      _year=year;_classes=[];_selectedClass=null;_wholeYear=false;
      _showYears=false;_showClasses=false;_clearInputs();_pending=request;
    });
    try{
      final rows=await _runtime.directory.feeDraftCreationClasses(_school,lease,year,cancel:request);
      if(!_owns(request))return;
      setState((){_classes=rows;_pending=null;});
    }catch(_){
      if(_owns(request))setState(_retire);
    }
  }

  void _chooseScope(AcademicClass? selected,{required bool wholeYear}){
    if(!_current||_pending!=null||_review!=null||_attempted||_year==null||
        (!wholeYear&&(selected==null||!_classes.any((value)=>identical(value,selected))))){return;}
    setState((){
      _selectedClass=selected;_wholeYear=wholeYear;_showClasses=false;_clearInputs();
    });
  }

  void _chooseCurrency(FeeDraftCurrency? currency){
    if(!_current||_pending!=null||_review!=null||_attempted||currency==null||
        !_currencies.any((value)=>identical(value,currency))){return;}
    setState((){_currency=currency;_showCurrencies=false;_clearInputs();});
  }

  Future<void> _prepare()async{
    if(!_current||_pending!=null||_review!=null||_attempted)return;
    final year=_year,currency=_currency;
    if(year==null||currency==null||(!_wholeYear&&_selectedClass==null))return;
    final proposed=<FeeDraftInstallment>[];
    for(final line in _lines){
      final minor=parseFeeDraftAmountMinor(currency,line.amount.text);
      if(minor==null){setState(()=>_invalid=true);return;}
      proposed.add((label:line.label.text,dueOn:line.date.text,amountMinor:minor));
    }
    final proposal=ReviewedFeeDraftProposal.prepare(year:year,selectedClass:_selectedClass,
      currency:currency,label:_label.text,lines:proposed);
    if(proposal==null){setState(()=>_invalid=true);return;}
    FocusScope.of(context).unfocus();
    final request=CancelToken();
    setState((){_pending=request;_clearInputs();});
    try{
      final review=await _runtime.directory.reviewFeeDraftCreation(_school,proposal,cancel:request);
      if(!_owns(request)){review.forget();return;}
      setState((){_pending=null;_review=review;});
    }catch(_){
      if(_owns(request))setState(_retire);
    }
  }

  Future<void> _finish({required bool check})async{
    if(!_current||_pending!=null)return;
    final review=_review;
    if(review==null||
      (check?(_outcome!=FeeDraftCreationOutcome.uncertain||!review.mayCheck):
      (_attempted||!_confirmed||!_runtime.directory.canConfirmFeeDraftCreation(_school,review)))){return;}
    final request=CancelToken();
    setState((){
      _pending=request;_attempted=true;_confirmed=false;_clearInputs();
    });
    final outcome=check
      ?await _runtime.directory.checkFeeDraftCreation(_school,review,cancel:request)
      :await _runtime.directory.confirmFeeDraftCreation(_school,review,confirmed:true,cancel:request);
    if(!_owns(request))return;
    setState((){
      _pending=null;_outcome=outcome;
      if(outcome!=FeeDraftCreationOutcome.uncertain||!review.mayCheck){review.forget();_review=null;}
    });
  }

  Widget _field(TextEditingController controller,String label,{int max=100,bool amount=false})=>
    TextField(controller:controller,maxLength:max,autocorrect:false,enableSuggestions:false,
      keyboardType:amount?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,
      decoration:InputDecoration(labelText:label),
      onChanged:(_){if(!_current&&!_retired){setState(_retire);}});

  @override
  Widget build(BuildContext context){
    if(_lease!=null&&!_current){_retire();}
    if(_retired){
      return _Notice('Fee plan draft creation unavailable',
        'Current access or the exact proposal could not be verified. Any dispatched creation may have been recorded. Nothing will be sent again automatically.',
        actions:[('Return to fee plans',_close)]);
    }
    if(_loading)return const _Busy();
    final year=_year,currency=_currency,review=_review,outcome=_outcome,busy=_pending!=null;
    final proposal=review?.proposal;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:busy?null:_close,child:const Text('Return to fee plans')),
      const _Heading('Create one fee plan draft','Planned schedule only'),
      const Text('This does not publish a plan, issue a bill, change a balance, record a payment or collect money.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact fee plan draft'),
      if(!busy&&review==null&&outcome==null&&!_attempted)...[
        if(_years.isEmpty)const Text('No current academic years are available to select.'),
        if(_currencies.isEmpty)const Text('No verified currencies are available to select.'),
        // Keep private choice labels inside the owned pane, not a modal route
        // that could outlive lease retirement.
        OutlinedButton(onPressed:_years.isEmpty?null:(){
          if(_current)setState(()=>_showYears=!_showYears);
        },child:Text(year==null?'Select exact academic year':'Selected year: ${year.label}')),
        if(_showYears)
          for(final item in _years)
            OutlinedButton(onPressed:()=>_chooseYear(item),child:Text(item.label)),
        if(year!=null)...[
          Text('Allowed due dates: ${_feeDraftDate(year.startsOn)} to ${_feeDraftDate(year.endsOn)}'),
          OutlinedButton(onPressed:()=>_chooseScope(null,wholeYear:true),
            child:Text(_wholeYear?'Whole selected year (selected)':'Choose whole selected year')),
          OutlinedButton(onPressed:_classes.isEmpty?null:(){
            if(_current)setState(()=>_showClasses=!_showClasses);
          },child:Text(_selectedClass==null?'Select exact class':'Selected class: ${_selectedClass!.label} · ${_selectedClass!.section}')),
          if(_showClasses)
            for(final item in _classes)
              OutlinedButton(onPressed:()=>_chooseScope(item,wholeYear:false),
                child:Text('${item.label} · ${item.section}${identical(_selectedClass,item)?' (selected)':''}')),
        ],
        OutlinedButton(onPressed:_currencies.isEmpty?null:(){
          if(_current)setState(()=>_showCurrencies=!_showCurrencies);
        },child:Text(currency==null?'Select verified currency':'Selected currency: ${currency.code} · ${currency.minorDigits} decimals')),
        if(_showCurrencies)
          for(final item in _currencies)
            OutlinedButton(onPressed:()=>_chooseCurrency(item),child:Text('${item.code} · ${item.minorDigits} decimals')),
        if(year!=null&&currency!=null&&(_wholeYear||_selectedClass!=null))...[
          _field(_label,'Draft fee plan label'),
          for(var i=0;i<_lines.length;i++)...[
            _field(_lines[i].label,'Installment ${i+1} label'),
            _field(_lines[i].date,'Installment ${i+1} due date (YYYY-MM-DD)',max:10),
            _field(_lines[i].amount,'Installment ${i+1} amount (${currency.code})',max:24,amount:true),
            if(_lines.length>1)
              TextButton(onPressed:(){
                if(!_current)return;
                final removed=_lines.removeAt(i);removed.clear();setState((){});
                WidgetsBinding.instance.addPostFrameCallback((_)=>removed.dispose());
              },child:Text('Remove installment ${i+1}')),
          ],
          if(_lines.length<20)
            OutlinedButton(onPressed:(){
              if(_current)setState(()=>_lines.add(_FeeDraftLineFields()));
            },child:const Text('Add installment')),
          if(_invalid)const Text('Check exact labels, dates within the selected year, and positive amounts at the displayed currency precision.'),
          FilledButton(onPressed:_prepare,child:const Text('Review exact fee plan draft')),
        ],
      ],
      if(!busy&&review!=null&&proposal!=null&&outcome==null&&!_attempted)...[
        const Text('Exact reviewed unpublished plan'),
        Text('Year: ${proposal.year.label}'),
        Text('Scope: ${proposal.selectedClass==null?'Whole selected year':'${proposal.selectedClass!.label} · ${proposal.selectedClass!.section}'}'),
        Text('Label: ${proposal.label}'),
        Text('Currency: ${proposal.currency.code} · ${proposal.currency.minorDigits} decimals'),
        for(final line in proposal.lines)
          Text('${line.label} · ${line.dueOn} · ${proposal.currency.formatMinor(line.amountMinor)}'),
        Text('Planned total: ${proposal.formattedTotal}'),
        CheckboxListTile(value:_confirmed,onChanged:(value){
          if(_current)setState(()=>_confirmed=value==true);
        },title:const Text('I confirm creating this exact unpublished plan once.')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmFeeDraftCreation(_school,review)?()=>_finish(check:false):null,
          child:const Text('Create reviewed fee plan draft')),
        OutlinedButton(onPressed:(){
          if(!_current)return;
          setState((){review.forget();_review=null;_confirmed=false;});
        },child:const Text('Return without creating')),
      ],
      if(!busy&&outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          FeeDraftCreationOutcome.recorded=>'Exact unpublished fee plan draft confirmed by private receipt and read-back.',
          FeeDraftCreationOutcome.observed=>'Matching unpublished draft observed by its exact known reference. The check does not prove which request created it.',
          FeeDraftCreationOutcome.notSent=>'No creation request was sent by this confirmation. Return for a fresh review.',
          FeeDraftCreationOutcome.uncertain=>'The draft creation outcome could not be verified. Do not resend or search by label.',
        })),
        if(outcome==FeeDraftCreationOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_finish(check:true),child:const Text('Check exact known fee draft only')),
      ],
    ]);
  }
}

String _feeDraftDate(DateTime date)=>'${date.year.toString().padLeft(4,'0')}-${date.month.toString().padLeft(2,'0')}-${date.day.toString().padLeft(2,'0')}';
