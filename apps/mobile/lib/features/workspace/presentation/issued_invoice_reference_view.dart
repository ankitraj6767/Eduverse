part of 'workspace_screen.dart';

class _IssuedInvoiceReferenceView extends StatefulWidget {
  const _IssuedInvoiceReferenceView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_IssuedInvoiceReferenceView> createState() =>
      _IssuedInvoiceReferenceViewState();
}

class _IssuedInvoiceReferenceViewState
    extends State<_IssuedInvoiceReferenceView> {
  final _reference = TextEditingController();
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  CancelToken? _pending;
  IssuedInvoiceReferenceMatch? _match;
  CancelToken? _evidencePending;
  IssuedInvoiceRecordedEvidence? _evidence;
  bool _evidenceUnavailable = false;
  bool _invalid = false;
  bool _unverified = false;

  bool get _current =>
      mounted &&
      identical(_school, widget.school) &&
      identical(_runtime, widget.runtime) &&
      _school.canLookupIssuedInvoiceReference &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_onSessionChange);
  }

  void _forget() {
    _pending?.cancel();
    _pending = null;
    _reference.clear();
    _forgetEvidence();
    _match = null;
    _invalid = false;
    _unverified = false;
  }

  void _forgetEvidence() {
    _evidencePending?.cancel();
    _evidencePending = null;
    _evidence = null;
    _evidenceUnavailable = false;
  }

  void _onSessionChange() {
    if (!_current && mounted) setState(_forget);
  }

  @override
  void didUpdateWidget(covariant _IssuedInvoiceReferenceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _forget();
  }

  @override
  void dispose() {
    _session.removeListener(_onSessionChange);
    _forget();
    _reference.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    if (!_current || _pending != null || _evidencePending != null) return;
    final normalized = normalizeIssuedInvoiceReference(_reference.text);
    if (normalized == null) {
      setState(() {
        _match = null;
        _forgetEvidence();
        _unverified = false;
        _invalid = true;
      });
      return;
    }
    final request = CancelToken();
    FocusScope.of(context).unfocus();
    setState(() {
      _forget();
      _pending = request;
    });
    IssuedInvoiceReferenceMatch? match;
    try {
      match = await _runtime.directory.readIssuedInvoiceReference(
        _school,
        normalized,
        cancel: request,
      );
    } on DirectoryFailure {
      // Never disclose status details or echo the attempted reference.
    }
    if (!_current || !identical(_pending, request)) return;
    setState(() {
      _pending = null;
      _match = match;
      _unverified = match == null;
    });
  }

  Future<void> _reviewEvidence() async {
    final selected = _match;
    if (!_current ||
        selected == null ||
        _pending != null ||
        _evidencePending != null) {
      return;
    }
    final request = CancelToken();
    setState(() {
      _forgetEvidence();
      _evidencePending = request;
    });
    IssuedInvoiceRecordedEvidence? result;
    var denied = false;
    try {
      result = await _runtime.directory.readIssuedInvoiceRecordedEvidence(
        _school,
        selected,
        cancel: request,
      );
    } on DirectoryFailure catch (error) {
      denied =
          error.kind == DirectoryFailureKind.signInRequired ||
          error.kind == DirectoryFailureKind.forbidden;
    }
    if (!_current ||
        !identical(_match, selected) ||
        !identical(_evidencePending, request)) {
      return;
    }
    setState(() {
      _evidencePending = null;
      _evidence = result;
      _evidenceUnavailable = result == null;
      if (denied) _match = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final issued = _match?.issuedAt;
    final stamp = issued
        ?.toIso8601String()
        .replaceFirst('T', ' ')
        .replaceFirst('Z', ' UTC');
    final evidence = _evidence;
    final date = MaterialLocalizations.of(context).formatFullDate;
    return _List(
      count: 7,
      item: (_, i) => switch (i) {
        0 => _Heading('Check an issued invoice reference', _school.displayName),
        1 => const Text(
          'Enter one reference you already know. Checking a reference only confirms its issue time. It does not open invoice details or confirm payment.',
        ),
        2 => TextField(
          controller: _reference,
          enabled: _pending == null && _evidencePending == null,
          decoration: const InputDecoration(
            labelText: 'Known invoice reference',
          ),
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          enableInteractiveSelection: false,
          autofillHints: null,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _check(),
          onChanged: (_) {
            if (_invalid ||
                _unverified ||
                _match != null ||
                _evidenceUnavailable) {
              setState(() {
                _match = null;
                _forgetEvidence();
                _invalid = false;
                _unverified = false;
              });
            }
          },
        ),
        3 => FilledButton(
          onPressed: _pending == null && _evidencePending == null
              ? _check
              : null,
          child: const Text('Check exact reference'),
        ),
        4 => Semantics(
          liveRegion: true,
          child: Text(switch ((
            _pending != null,
            _invalid,
            _unverified,
            stamp,
          )) {
            (true, _, _, _) => 'Checking the exact reference…',
            (_, true, _, _) =>
              'Enter FEE- followed by the full 32 hexadecimal characters.',
            (_, _, true, _) => 'No issued invoice could be verified.',
            (_, _, _, final value?) =>
              'School recorded a matching issued invoice at $value.',
            _ => '',
          }),
        ),
        5 => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            if (_match != null)
              OutlinedButton(
                onPressed: _evidencePending == null ? _reviewEvidence : null,
                child: Text(
                  evidence != null || _evidenceUnavailable
                      ? 'Refresh internal recorded amounts'
                      : 'Review internal recorded amounts',
                ),
              ),
            if (_evidencePending != null)
              Semantics(
                liveRegion: true,
                child: const Text('Checking internal recorded amounts…'),
              ),
            if (_evidenceUnavailable)
              Semantics(
                liveRegion: true,
                child: const Text(
                  'Internal recorded amounts could not be verified.',
                ),
              ),
            if (_match case final selected?)
              _KnownStaffReceiptSection(
                key: ObjectKey(selected),
                school: _school,
                runtime: _runtime,
                match: selected,
                isCurrent: () => _current && identical(_match, selected),
                onDenied: () {
                  if (!_current || !identical(_match, selected)) return;
                  setState(() {
                    _forgetEvidence();
                    _match = null;
                    _unverified = true;
                  });
                },
              ),
            if (_match case final selected? when _school.canRecordStaffOfflineReceipt)
              _StaffRecordedFeeIntentSection(
                key: ValueKey(('staff-recorded-fee-intent', selected)),
                school: _school,
                runtime: _runtime,
                match: selected,
                isCurrent: () => _current && identical(_match, selected),
              ),
            if (_match case final selected? when _school.canReviewStaffReceiptReversal)
              _StaffReceiptReversalReviewSection(
                key: ValueKey(('staff-receipt-reversal-review', selected)),
                school: _school, runtime: _runtime, match: selected,
                isCurrent: () => _current && identical(_match, selected),
              ),
            if (evidence != null) ...[
              Semantics(
                header: true,
                child: Text(
                  'Internal invoice evidence · ${date(evidence.schoolToday)}',
                ),
              ),
              Semantics(liveRegion: true, child: Text(evidence.status)),
              const Text(
                'Internal records only. This does not confirm payment, bank settlement or accounting entries.',
              ),
              if (evidence.needsReview) ...[
                const Text(
                  'No totals are shown because the internal records need review.',
                ),
                for (final reason in evidence.discrepancyMessages) Text(reason),
              ],
              for (final (label, amount) in evidence.amounts)
                Text('$label: $amount'),
              if (!evidence.needsReview)
                const Text(
                  'Scheduled uses the issued line dates through the school '
                  'date shown above. It is not an overdue amount or an '
                  'allocation of recorded payments.',
                ),
            ],
          ],
        ),
        _ => const SizedBox(height: 12),
      },
    );
  }
}

class _KnownStaffReceiptSection extends StatefulWidget {
  const _KnownStaffReceiptSection({
    required super.key,
    required this.school,
    required this.runtime,
    required this.match,
    required this.isCurrent,
    required this.onDenied,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final IssuedInvoiceReferenceMatch match;
  final bool Function() isCurrent;
  final VoidCallback onDenied;

  @override
  State<_KnownStaffReceiptSection> createState() =>
      _KnownStaffReceiptSectionState();
}

class _KnownStaffReceiptSectionState extends State<_KnownStaffReceiptSection> {
  final _input = TextEditingController();
  CancelToken? _pending;
  RecordedStaffReceiptStatus? _status;
  bool _opened = false;
  bool _invalid = false;
  bool _unverified = false;

  void _clear() {
    _pending?.cancel();
    _pending = null;
    _input.clear();
    _status = null;
    _invalid = false;
    _unverified = false;
  }

  @override
  void dispose() {
    _clear();
    _input.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (!_opened || _pending != null || !widget.isCurrent()) return;
    final reference = _input.text;
    if (!isFamilyReceiptReference(reference)) {
      setState(() {
        _clear();
        _invalid = true;
      });
      return;
    }
    final request = CancelToken();
    FocusScope.of(context).unfocus();
    setState(() {
      _clear();
      _pending = request;
    });
    RecordedStaffReceiptStatus? status;
    var denied = false;
    try {
      status = await widget.runtime.directory.readKnownStaffReceiptStatus(
        widget.school,
        widget.match,
        reference,
        cancel: request,
      );
    } on DirectoryFailure catch (error) {
      denied =
          error.kind == DirectoryFailureKind.signInRequired ||
          error.kind == DirectoryFailureKind.forbidden;
    }
    if (!mounted || !widget.isCurrent() || !identical(_pending, request)) {
      return;
    }
    if (denied) {
      widget.onDenied();
      return;
    }
    setState(() {
      _pending = null;
      _status = status;
      _unverified = status == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_opened) {
      return OutlinedButton(
        onPressed: () => setState(() => _opened = true),
        child: const Text('Check recorded receipt status'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        const Text(
          'Use one full receipt reference you already have for this '
          'invoice. This only checks its internal ledger status.',
        ),
        TextField(
          controller: _input,
          enabled: _pending == null,
          decoration: const InputDecoration(
            labelText: 'Known receipt reference',
          ),
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          enableInteractiveSelection: false,
          autofillHints: null,
          onChanged: (_) {
            if (_status != null || _invalid || _unverified) {
              setState(() {
                _status = null;
                _invalid = false;
                _unverified = false;
              });
            }
          },
        ),
        OutlinedButton(
          onPressed: _pending == null ? _verify : null,
          child: const Text('Verify exact recorded receipt'),
        ),
        Semantics(
          liveRegion: true,
          child: Text(switch ((
            _pending != null,
            _invalid,
            _unverified,
            _status,
          )) {
            (true, _, _, _) => 'Checking the exact receipt…',
            (_, true, _, _) =>
              'Enter RCPT- followed by the full 32 uppercase hexadecimal characters.',
            (_, _, true, _) =>
              'The current status of that receipt could not be verified.',
            (_, _, _, RecordedStaffReceiptStatus.recorded) =>
              'No reversal is recorded for this receipt.',
            (_, _, _, RecordedStaffReceiptStatus.reversed) =>
              'This receipt is reversed in the school ledger.',
            _ => '',
          }),
        ),
        if (_status != null)
          const Text(
            'This does not confirm settlement, a payment or a refund.',
          ),
        TextButton(
          onPressed: () => setState(() {
            _clear();
            _opened = false;
          }),
          child: const Text('Close receipt check'),
        ),
      ],
    );
  }
}

class _StaffReceiptReversalReviewSection extends StatefulWidget {
  const _StaffReceiptReversalReviewSection({required super.key,required this.school,
    required this.runtime,required this.match,required this.isCurrent});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final IssuedInvoiceReferenceMatch match;
  final bool Function() isCurrent;
  @override
  State<_StaffReceiptReversalReviewSection> createState()=>_StaffReceiptReversalReviewSectionState();
}

class _StaffReceiptReversalReviewSectionState extends State<_StaffReceiptReversalReviewSection> {
  final _reference=TextEditingController(),_reason=TextEditingController();
  CancelToken? _opening,_pending;
  AccessLease? _lease;
  void Function()? _unregister;
  StaffReceiptReversalReview? _review;
  bool _opened=false,_invalid=false,_failed=false;
  bool get _scopeCurrent=>mounted&&widget.isCurrent()&&widget.school.canReviewStaffReceiptReversal;
  bool get _leaseCurrent {
    final lease=_lease;
    return _scopeCurrent&&lease!=null&&widget.runtime.session.isCurrentBearer(lease);
  }
  void _clearFields(){
    _pending?.cancel();_pending=null;
    _review?.forget();_review=null;
    _reference.clear();_reason.clear();_invalid=false;_failed=false;
  }
  void _close(){
    _opening?.cancel();_opening=null;
    final unregister=_unregister;_unregister=null;_lease=null;
    unregister?.call();
    _clearFields();
    _opened=false;
  }
  void _accessLost(){
    // Raw protected-read relock and same-generation bearer replacement each
    // invoke this owned lease cleanup even without a session notifier event.
    _close();
    if(mounted)setState((){});
  }
  Future<void> _open()async{
    if(!_scopeCurrent||_opening!=null||_opened)return;
    final school=widget.school,runtime=widget.runtime,match=widget.match;
    final opening=CancelToken();
    setState(()=>_opening=opening);
    try{
      final lease=await runtime.session.access();
      if(!_scopeCurrent||!identical(_opening,opening)||opening.isCancelled||
        !identical(widget.school,school)||!identical(widget.runtime,runtime)||!identical(widget.match,match)||
        !runtime.session.isCurrentBearer(lease)){
        return;
      }
      // Register before exposing any fields; a cleanup can revoke the entire
      // review including unsent input, not only the directory's returned row.
      _unregister=runtime.session.registerAccessCleanup(lease,_accessLost);
      _lease=lease;
      if(!_leaseCurrent){if(mounted)setState(_close);return;}
      setState(()=>_opened=true);
    }on NoWorkspaceSession {
      if(mounted&&identical(_opening,opening))setState(_close);
    }finally{
      if(mounted&&identical(_opening,opening))setState(()=>_opening=null);
    }
  }
  @override
  void dispose(){_close();_reference.dispose();_reason.dispose();super.dispose();}
  @override
  void didUpdateWidget(covariant _StaffReceiptReversalReviewSection oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!_scopeCurrent||!identical(oldWidget.school,widget.school)||
      !identical(oldWidget.runtime,widget.runtime)||!identical(oldWidget.match,widget.match)){
      _close();
    }
  }
  Future<void> _prepare()async{
    final lease=_lease,school=widget.school,runtime=widget.runtime,match=widget.match;
    if(!_leaseCurrent||lease==null||!_opened||_pending!=null)return;
    final ref=_reference.text,reason=normalizeStaffReceiptReversalReason(_reason.text);
    if(!isFamilyReceiptReference(ref)||reason==null){
      setState((){_review?.forget();_review=null;_invalid=true;_failed=false;});return;
    }
    FocusScope.of(context).unfocus();
    final request=CancelToken();
    setState((){_clearFields();_pending=request;});
    StaffReceiptReversalReview? result;
    try{
      result=await runtime.directory.reviewKnownStaffReceiptReversal(school,match,ref,reason,cancel:request);
    }on DirectoryFailure {
      // Do not echo private attempted references, reasons or error payloads.
    }
    if(!_leaseCurrent||!identical(_lease,lease)||!identical(widget.school,school)||
      !identical(widget.runtime,runtime)||!identical(widget.match,match)||
      !identical(_pending,request)||request.isCancelled){result?.forget();return;}
    setState((){_pending=null;_review=result;_failed=result==null;});
  }
  @override
  Widget build(BuildContext context){
    if(!_scopeCurrent)return const SizedBox.shrink();
    if(!_opened){
      return OutlinedButton(onPressed:_opening==null?_open:null,
        child:const Text('Review an internal receipt reversal'));
    }
    if(!_leaseCurrent)return const SizedBox.shrink();
    final review=_review,busy=_pending!=null;
    return Column(crossAxisAlignment:CrossAxisAlignment.start,spacing:8,children:[
      const Text('Review one known active internal receipt. This review cannot reverse a receipt, refund or move money.'),
      if(review?.method==null)...[
        TextField(controller:_reference,enabled:!busy,obscureText:true,
          decoration:const InputDecoration(labelText:'Known receipt reference for review'),
          autocorrect:false,enableSuggestions:false,enableIMEPersonalizedLearning:false,
          enableInteractiveSelection:false,autofillHints:null),
        TextField(controller:_reason,enabled:!busy,
          decoration:const InputDecoration(labelText:'Reason for reviewing the internal correction'),
          maxLength:300,autocorrect:false,enableSuggestions:false,enableIMEPersonalizedLearning:false,autofillHints:null),
        const Text('Use a brief internal correction reason. Do not include personal or bank details.'),
        OutlinedButton(onPressed:busy?null:_prepare,child:const Text('Check exact active receipt for review')),
      ],
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking active receipt review'),
      if(_invalid)const Text('Enter the full receipt reference and a valid internal reason.'),
      if(_failed)const Text('The exact active receipt review could not be verified. No reversal request was sent.'),
      if(review!=null&&review.method!=null)...[
        Text('Recorded method: ${review.method}'),
        Text('Received date: ${review.receivedOn}'),
        Text('Recorded amount: ${review.formattedAmount}'),
        Text('Reviewed reason: ${review.reason}'),
        const Text('Review only. No reversal request was sent. This does not establish any refund, bank settlement or accounting action.'),
      ],
      if(!busy)TextButton(onPressed:()=>setState(_close),child:const Text('Close reversal review')),
    ]);
  }
}
