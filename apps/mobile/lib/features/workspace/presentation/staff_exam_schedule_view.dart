part of 'workspace_screen.dart';

class _StaffExamScheduleView extends StatefulWidget {
  const _StaffExamScheduleView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffExamScheduleView> createState() => _StaffExamScheduleViewState();
}
class _StaffExamScheduleViewState extends State<_StaffExamScheduleView> {
  StaffExamScheduleEntry? _selected;
  StaffExamScheduleEntry? _markPolicySelection;
  bool _creating=false;
  int _refresh = 0;
  SchoolMembership get school => widget.school;
  WorkspaceRuntime get runtime => widget.runtime;
  @override
  void initState() {
    super.initState();
    runtime.session.addListener(_privacy);
  }
  void _privacy() {
    if ((_selected != null || _markPolicySelection!=null || _creating) && (runtime.session.phase != SessionPhase.signedIn || runtime.session.protectedReadsSuspended)) {
      setState(() { _selected = null; _markPolicySelection=null; _creating=false; _refresh++; });
    }
  }
  @override
  void didUpdateWidget(covariant _StaffExamScheduleView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.runtime, runtime)) {
      oldWidget.runtime.session.removeListener(_privacy);
      runtime.session.addListener(_privacy);
    }
    if (!identical(oldWidget.school, school) || !identical(oldWidget.runtime, runtime)) {
      _selected = null;
      _markPolicySelection=null;
      _creating=false;
      _refresh++;
    }
  }
  @override
  void dispose() {
    runtime.session.removeListener(_privacy);
    _selected = null;
    _markPolicySelection=null;
    _creating=false;
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final selected = _selected,markPolicy=_markPolicySelection;
    if(markPolicy!=null){
      return _StaffExamMarkPolicyPane(school:school,runtime:runtime,selected:markPolicy,
        close:()=>setState(()=>_markPolicySelection=null));
    }
    if (_creating && school.canReviewManualExamDraft) {
      return _ReviewedManualExamDraftView(
        key:ValueKey(('manual-exam-draft',school,runtime,runtime.session.generation,runtime.session.protectedReadEpoch)),
        school:school,runtime:runtime,
        onBack:()=>setState((){_creating=false;_refresh++;}),
      );
    }
    if (selected != null) {
      return _ReviewedExamStatePane(school: school, runtime: runtime, basis: selected,
        close: () => setState(() { _selected = null; _refresh++; }));
    }
    return _WorkspacePager<StaffExamSchedulePage, StaffExamScheduleCursor>(
    key: ValueKey(_refresh),
    load: (after, cancel) => runtime.directory.staffExamSchedule(
      school,
      after: after,
      cancel: cancel,
    ),
    signOut: runtime.session.signOut,
    errorTitle: 'School examination schedule could not be loaded',
    content: (data, page, first, next) => _List(
      count: data.rows.length + 3,
      item: (context, index) {
        if (index == 0) {
          return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            _Heading(
              'School examination schedule',
              '${school.displayName} · Staff${school.permissions.contains('exams.manage') ? '' : ' · Read only'}\nDates and times are local to the school (24-hour clock).',
            ),
            if(school.canReviewManualExamDraft)
              OutlinedButton(onPressed:()=>setState(()=>_creating=true),child:const Text('Review creation of a private exam draft')),
          ]);
        }
        if (index == 1) {
          return _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh exam schedule',
          );
        }
        if (index == data.rows.length + 2) {
          return _WorkspacePageEnd(
            page: page,
            empty: data.rows.isEmpty
                ? (page == 1
                      ? 'No examination sessions are scheduled.'
                      : 'No more examination sessions were found.')
                : null,
            onNext: data.next == null ? null : () => next(data.next!),
          );
        }
        final row = data.rows[index - 2];
        final date = MaterialLocalizations.of(
          context,
        ).formatFullDate(row.examOn);
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Semantics(header: true, child: Text(row.title)),
                Text('Status: ${row.state.label}'),
                Text(
                  '${row.classLabel} · Section ${row.section} · ${row.subjectLabel}',
                ),
                Text(date),
                Text('${row.startsAt} to ${row.endsAt}'),
                if (row.room case final room?) Text('Room: $room'),
                if(runtime.directory.canCheckStaffExamMarkPolicy(school,row))
                  OutlinedButton(onPressed:()=>setState(()=>_markPolicySelection=row),
                    child:const Text('Check exact exam mark policy')),
                if (runtime.directory.canReviewExamState(school, row))
                  OutlinedButton(onPressed: () => setState(() => _selected = row), child: const Text('Review exact exam state change')),
              ],
            ),
          ),
        );
      },
    ),
  );
  }
}

class _ReviewedExamStatePane extends StatefulWidget {
  const _ReviewedExamStatePane({required this.school, required this.runtime, required this.basis, required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StaffExamScheduleEntry basis;
  final VoidCallback close;
  @override
  State<_ReviewedExamStatePane> createState() => _ReviewedExamStatePaneState();
}
class _ReviewedExamStatePaneState extends State<_ReviewedExamStatePane> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _basis = widget.basis;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  CancelToken? _pending;
  ReviewedExamState? _review;
  ExamStateOutcome? _outcome;
  bool _unavailable = false;
  bool get _current => mounted && identical(_school, widget.school) && identical(_runtime, widget.runtime) &&
      identical(_basis, widget.basis) && _school.permissions.contains('exams.manage') &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      _session.generation == _generation && _session.protectedReadEpoch == _epoch;
  @override
  void initState() {
    super.initState();
    _session.addListener(_privacy);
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
  void _privacy() {
    if (mounted && !_current) setState(_forget);
  }
  @override
  void didUpdateWidget(covariant _ReviewedExamStatePane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _forget();
  }
  @override
  void dispose() {
    _session.removeListener(_privacy);
    _forget();
    super.dispose();
  }
  Future<void> _load() async {
    if (!_current || _pending != null) return;
    final request = CancelToken();
    setState(() => _pending = request);
    ReviewedExamState? review;
    try {
      review = await _runtime.directory.prepareExamState(_school, _basis, cancel: request);
    } catch (_) {
      // Exact native route availability and current authority are required.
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
        (checkOnly ? _outcome != ExamStateOutcome.uncertain : _outcome != null)) {
      return;
    }
    final request = CancelToken();
    setState(() => _pending = request);
    final outcome = checkOnly ? await _runtime.directory.checkExamState(_school, review, cancel: request)
        : await _runtime.directory.confirmExamState(_school, review, cancel: request);
    if (!_current || !identical(_pending, request)) return;
    setState(() {
      _pending = null;
      _outcome = outcome;
      if (outcome != ExamStateOutcome.uncertain) { review.forget(); _review = null; }
    });
  }
  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final review = _review, outcome = _outcome;
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Exact examination schedule state change'),
      const Text('Only the selected schedule state is reviewed. Marks, grades, student accounts and notifications are not changed by this action.'),
      if (_pending != null) const LinearProgressIndicator(semanticsLabel: 'Checking exact examination session')
      else if (outcome != null) ...[
        Semantics(liveRegion: true, child: Text(switch (outcome) {
          ExamStateOutcome.recorded => 'The exact next schedule revision and matching read-back were verified.',
          ExamStateOutcome.observed => 'The exact next schedule revision was observed. This does not prove which attempt changed it.',
          ExamStateOutcome.notSent => 'The exact session or required authority could not be verified. No state change was sent.',
          ExamStateOutcome.uncertain => 'The state change could not be confirmed. It may already be recorded. Check the exact next revision only; do not resend.',
        })),
        if (outcome == ExamStateOutcome.uncertain)
          OutlinedButton(onPressed: () => _confirm(checkOnly: true), child: const Text('Check exact exam state revision only'))
        else if (outcome != ExamStateOutcome.notSent)
          const Text('This does not prove ongoing access, notification delivery, actual sitting, marks or grades.'),
      ] else if (review != null) ...[
        Text(_basis.title),
        Text('${_basis.classLabel} · Section ${_basis.section} · ${_basis.subjectLabel}'),
        Text(MaterialLocalizations.of(context).formatFullDate(_basis.examOn)),
        Text('${_basis.startsAt} to ${_basis.endsAt}'),
        if (_basis.room case final room?) Text('Room: $room'),
        Text('Reviewed state: ${_basis.state.label} · Revision ${review.revision}'),
        Text('Requested state: ${review.target.label}'),
        FilledButton(onPressed: _confirm, child: const Text('Confirm exact exam state change')),
      ] else if (_unavailable)
        const Text('The exact native examination session and current authority could not be verified. No state change was sent.'),
      OutlinedButton(onPressed: widget.close, child: const Text('Back to refreshed exam schedule')),
    ]);
  }
}


class _StaffExamMarkPolicyPane extends StatefulWidget{
  const _StaffExamMarkPolicyPane({required this.school,required this.runtime,required this.selected,required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StaffExamScheduleEntry selected;
  final VoidCallback close;
  @override
  State<_StaffExamMarkPolicyPane> createState()=>_StaffExamMarkPolicyPaneState();
}

class _StaffExamMarkPolicyPaneState extends State<_StaffExamMarkPolicyPane>{
  late final _school=widget.school,_runtime=widget.runtime,_selected=widget.selected,_session=_runtime.session;
  late final _generation=_session.generation,_epoch=_session.protectedReadEpoch;
  AccessLease? _lease;
  CancelToken? _request;
  Timer? _expiry;
  VoidCallback? _cleanup;
  StaffExamMarkPolicyMetadata? _metadata;
  bool _retired=false,_failed=false;
  bool get _scope=>mounted&&!_retired&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
    identical(widget.selected,_selected)&&_session.generation==_generation&&_session.protectedReadEpoch==_epoch&&
    _runtime.directory.canCheckStaffExamMarkPolicy(_school,_selected);
  bool get _current=>_scope&&(_lease==null||_session.isCurrentBearer(_lease!));
  void _retire(){
    _retired=true;_request?.cancel();_request=null;_metadata=null;_lease=null;
    _expiry?.cancel();_expiry=null;_cleanup?.call();_cleanup=null;_failed=false;
  }
  void _privacy(){if(mounted&&!_retired&&!_current){setState(_retire);}}
  @override
  void initState(){super.initState();_session.addListener(_privacy);}
  @override
  void didUpdateWidget(covariant _StaffExamMarkPolicyPane oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current){_retire();}
  }
  @override
  void dispose(){_session.removeListener(_privacy);_retire();super.dispose();}
  Future<void> _check()async{
    if(!_current||_request!=null||_metadata!=null||_failed)return;
    final request=CancelToken();setState(()=>_request=request);
    StaffExamMarkPolicyMetadata? metadata;
    try{
      final lease=await _session.access();
      if(!_scope||request.isCancelled||!_session.isCurrentBearer(lease)){throw const NoWorkspaceSession();}
      _cleanup=_session.registerAccessCleanup(lease,(){if(mounted&&!_retired){setState(_retire);}});
      _lease=lease;_expiry=Timer.periodic(const Duration(milliseconds:250),(_)=>_privacy());
      metadata=await _runtime.directory.checkStaffExamMarkPolicy(_school,_selected,lease,cancel:request);
    }catch(_){/* No private metadata on any incomplete or denied proof. */}
    if(!_current||!identical(_request,request)||request.isCancelled)return;
    setState((){
      _request=null;_metadata=metadata;_failed=metadata==null;
      if(_failed){_cleanup?.call();_cleanup=null;_lease=null;_expiry?.cancel();_expiry=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current&&!_retired){_retire();}
    final metadata=_metadata;
    return ListView(padding:const EdgeInsets.all(16),children:[
      const _Heading('Exact examination mark policy','Private metadata only'),
      if(_retired)const Text('Current private access is no longer verified. Return to the exam schedule.')
      else if(_failed)const Text('Exact current session metadata could not be verified. Return to the exam schedule.')
      else if(_request!=null)const LinearProgressIndicator(semanticsLabel:'Checking exact examination mark policy')
      else if(metadata==null)
        FilledButton(onPressed:_check,child:const Text('Verify this exact session policy'))
      else ...[
        Text(_selected.title),
        Text(metadata.maximum==null?'No maximum points policy is configured for this exact session.':
          'Configured maximum: ${metadata.maximum} points'),
        const Text('This check does not read marks or learner rosters, grant access, or change an examination.'),
      ],
      TextButton(onPressed:(){_retire();widget.close();},child:const Text('Return to exam schedule')),
    ]);
  }
}
