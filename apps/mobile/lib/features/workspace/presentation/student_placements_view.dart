part of 'workspace_screen.dart';

class _StudentPlacementsView extends StatelessWidget {
  const _StudentPlacementsView({
    required this.school,
    required this.student,
    required this.runtime,
    this.openGraduation,
    this.openProvenance,
    this.openTransitionContext,
    this.openRollover,
    this.openDraftPair,
    this.openManualPlacement,
    super.key,
  });

  final SchoolMembership school;
  final StudentPlacementLink student;
  final WorkspaceRuntime runtime;
  final VoidCallback? openGraduation;
  final ValueChanged<StudentPlacement>? openProvenance;
  final ValueChanged<StudentPlacement>? openTransitionContext;
  final ValueChanged<StudentPlacement>? openRollover;
  final ValueChanged<StudentPlacement>? openDraftPair;
  final VoidCallback? openManualPlacement;

  @override
  Widget build(
    BuildContext context,
  ) => _WorkspacePager<List<StudentPlacement>, Never>(
    load: (_, cancel) =>
        runtime.directory.studentPlacements(school, student, cancel: cancel),
    signOut: runtime.session.signOut,
    errorTitle: 'Placement history could not be loaded',
    content: (data, page, first, _) => _List(
      count: data.isEmpty ? 3 : data.length + 2,
      item: (context, index) {
        if (index == 0) {
          return _Heading(
            'Placement history',
            '${student.displayName} · Student number: ${student.studentNumber}',
          );
        }
        if (index == 1) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh placement history',
              ),
              if (openManualPlacement case final open?)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton(
                    onPressed: open,
                    child: const Text('Review one manual placement'),
                  ),
                ),
              if (openGraduation case final open?)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton(
                    onPressed: open,
                    child: const Text('View graduation record'),
                  ),
                ),
              if (school.canReadPlacementProvenance && data.length >= 2)
                _KnownPlacementPromotionLinkAction(
                  key: ValueKey(('known-promotion-link',student,data)),
                  school:school,student:student,rows:data,runtime:runtime,
                ),
              if (school.canReviewStaffHostelTransfer)
                _StaffHostelTransferAction(
                  key: ObjectKey(student),
                  school: school,
                  student: student,
                  runtime: runtime,
                ),
              if (school.canDraftReviewedWithdrawal || school.canApproveReviewedWithdrawal)
                _WithdrawalReviewEntry(
                  key: ObjectKey(student),
                  school: school,
                  student: student,
                  runtime: runtime,
                ),
              const Text(
                'School academic years, newest first. Up to 100 recorded placements. The year dates are not enrollment periods.',
              ),
            ],
          );
        }
        if (data.isEmpty) {
          return Semantics(
            liveRegion: true,
            child: const Text('No placements are recorded for this student.'),
          );
        }
        final placement = data[index - 2];
        final locale = MaterialLocalizations.of(context);
        final start = locale.formatFullDate(placement.startsOn);
        final end = locale.formatFullDate(placement.endsOn);
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              spacing: 8,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    placement.yearLabel,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text('${placement.classLabel} · Section ${placement.section}'),
                Text('Academic year dates: $start to $end'),
                if (openProvenance case final open?)
                  OutlinedButton(
                    onPressed: () => open(placement),
                    child: const Text('View recorded placement details'),
                  ),
                if (openTransitionContext case final open?)
                  OutlinedButton(
                    onPressed: () => open(placement),
                    child: const Text('View placement transition context'),
                  ),
                if (openDraftPair case final open?)
                  OutlinedButton(
                    onPressed: () => open(placement),
                    child: const Text('Review fee plan and draft invoice for this placement'),
                  ),
                if (openRollover case final open?)
                  OutlinedButton(
                    onPressed: () => open(placement),
                    child: const Text('Review rollover for this placement'),
                  ),
                if (school.canDraftReviewedWithdrawal || school.canApproveReviewedWithdrawal)
                  _WithdrawalReviewEntry(
                    key: ValueKey(('withdrawal', placement)),
                    school: school,
                    student: student,
                    placement: placement,
                    runtime: runtime,
                  ),
                if (school.canReviewPrivateGraduationDraft)
                  _PrivateGraduationDraftAction(
                    key: ObjectKey(placement),
                    school: school,
                    placement: placement,
                    runtime: runtime,
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _PrivateGraduationDraftAction extends StatefulWidget {
  const _PrivateGraduationDraftAction({
    required this.school,
    required this.placement,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final StudentPlacement placement;
  final WorkspaceRuntime runtime;

  @override
  State<_PrivateGraduationDraftAction> createState() =>
      _PrivateGraduationDraftActionState();
}

class _PrivateGraduationDraftActionState
    extends State<_PrivateGraduationDraftAction> {
  late final _session = widget.runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  CancelToken? _request;
  PrivateGraduationDraftReview? _review, _readback;
  String? _status;
  bool _finished = false;

  bool get _current =>
      mounted &&
      identical(_session, widget.runtime.session) &&
      widget.school.canReviewPrivateGraduationDraft &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_sessionChanged);
  }

  void _clear() {
    _request?.cancel();
    _request = null;
    _review = null;
    _readback = null;
    _status = null;
    _finished = false;
  }

  void _sessionChanged() {
    if (mounted && !_current) setState(_clear);
  }

  @override
  void didUpdateWidget(covariant _PrivateGraduationDraftAction oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current ||
        !identical(oldWidget.school, widget.school) ||
        !identical(oldWidget.placement, widget.placement) ||
        !identical(oldWidget.runtime, widget.runtime)) {
      _clear();
    }
  }

  @override
  void dispose() {
    _session.removeListener(_sessionChanged);
    _clear();
    super.dispose();
  }

  bool _accept(CancelToken request) => _current && identical(request, _request);

  Future<void> _prepare() async {
    if (!_current || _request != null || _finished || _readback != null) return;
    final request = CancelToken();
    setState(() {
      _status = null;
      _request = request;
    });
    PrivateGraduationDraftReview? review;
    try {
      review = await widget.runtime.directory.reviewPrivateGraduationDraft(
        widget.school,
        widget.placement,
        cancel: request,
      );
    } catch (_) {
      // Neither access nor local date can be inferred if proof failed.
    }
    if (!_accept(request)) return;
    setState(() {
      _request = null;
      _review = review;
      if (review == null) {
        _status =
            'This placement could not be verified for a new private draft. No draft was sent.';
      }
    });
  }

  Future<void> _submit(PrivateGraduationDraftReview review) async {
    if (!_current || _request != null || !identical(_review, review)) return;
    final request = CancelToken();
    setState(() {
      _request = request;
      _review = null;
      _status = null;
    });
    final result = await widget.runtime.directory.savePrivateGraduationDraft(
      widget.school,
      review,
      cancel: request,
    );
    if (!_accept(request)) return;
    setState(() {
      _request = null;
      _finished = result == PrivateGraduationDraftOutcome.recorded;
      _readback = result == PrivateGraduationDraftOutcome.uncertain
          ? review
          : null;
      _status = switch (result) {
        PrivateGraduationDraftOutcome.recorded =>
          'Private graduation draft verified for the reviewed placement and school date. It is not released.',
        PrivateGraduationDraftOutcome.uncertain =>
          'The draft could not be confirmed. Check the current record without resending.',
        _ =>
          'No draft was sent from this review. Check the placement again before starting a new review.',
      };
    });
  }

  Future<void> _check(PrivateGraduationDraftReview review) async {
    if (!_current || _request != null || !identical(_readback, review)) return;
    final request = CancelToken();
    setState(() {
      _request = request;
      _status = null;
    });
    final result = await widget.runtime.directory.checkPrivateGraduationDraft(
      widget.school,
      review,
      cancel: request,
    );
    if (!_accept(request)) return;
    setState(() {
      _request = null;
      _finished = result == PrivateGraduationDraftOutcome.observed;
      if (_finished) _readback = null;
      _status = _finished
          ? 'A matching private draft is recorded. This check cannot tell which request created it.'
          : 'The matching draft could not be verified. No draft was resent.';
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final review = _review;
    final readback = _readback;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_status case final status?)
          Semantics(liveRegion: true, child: Text(status)),
        if (_request != null)
          const LinearProgressIndicator(
            semanticsLabel: 'Checking private draft',
          )
        else if (readback != null)
          OutlinedButton(
            onPressed: () => _check(readback),
            child: const Text('Check current draft'),
          )
        else if (review != null) ...[
          Text(review.yearLabel),
          Text(
            review.section.isEmpty
                ? review.classLabel
                : '${review.classLabel} · Section ${review.section}',
          ),
          Text(
            'School date: ${MaterialLocalizations.of(context).formatFullDate(review.schoolDay)} · ${review.timezone}',
          ),
          const Text(
            'Creates only a private draft. It does not change enrollment, placement, attendance, or alumni status, and it does not issue a credential.',
          ),
          FilledButton(
            onPressed: () => _submit(review),
            child: const Text('Confirm private graduation draft'),
          ),
          TextButton(
            onPressed: () => setState(() => _review = null),
            child: const Text('Leave review'),
          ),
        ] else if (!_finished)
          OutlinedButton(
            onPressed: _prepare,
            child: const Text('Review private graduation draft'),
          ),
      ],
    );
  }
}

class _StaffHostelTransferAction extends StatefulWidget {
  const _StaffHostelTransferAction({
    required this.school,
    required this.student,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final StudentPlacementLink student;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffHostelTransferAction> createState() =>
      _StaffHostelTransferActionState();
}

class _StaffHostelTransferActionState
    extends State<_StaffHostelTransferAction> {
  late final _session = widget.runtime.session;
  late final _generation = _session.generation,
      _epoch = _session.protectedReadEpoch;
  CancelToken? _request;
  StaffHostelTransferPage? _page;
  StaffHostelTransferReview? _review, _readback;
  String? _status;
  bool _finished = false;

  bool get _current =>
      mounted &&
      identical(widget.runtime.session, _session) &&
      widget.school.canReviewStaffHostelTransfer &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  bool _accept(CancelToken request) => _current && identical(_request, request);

  @override
  void initState() {
    super.initState();
    _session.addListener(_sessionChanged);
  }

  void _forget() {
    _request?.cancel();
    _request = null;
    _page = null;
    _review = null;
    _readback = null;
    _status = null;
    _finished = false;
  }

  void _sessionChanged() {
    if (mounted && !_current) setState(_forget);
  }

  @override
  void didUpdateWidget(covariant _StaffHostelTransferAction oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current ||
        !identical(oldWidget.student, widget.student) ||
        !identical(oldWidget.school, widget.school) ||
        !identical(oldWidget.runtime, widget.runtime)) {
      _forget();
    }
  }

  @override
  void dispose() {
    _session.removeListener(_sessionChanged);
    _forget();
    super.dispose();
  }

  Future<void> _load([StaffHostelTransferPage? next]) async {
    if (!_current || _request != null || _finished || _readback != null) return;
    final request = CancelToken();
    setState(() {
      _request = request;
      _status = null;
      _page = null;
      _review = null;
    });
    StaffHostelTransferPage? page;
    try {
      page = await widget.runtime.directory.openStaffHostelTransfer(
        widget.school,
        widget.student,
        nextFrom: next,
        cancel: request,
      );
    } catch (_) {
      // Missing source, stale eligibility, and unavailable results are neutral.
    }
    if (!_accept(request)) return;
    setState(() {
      _request = null;
      _page = page;
      if (page == null) {
        _status =
            'The current allocation and available beds could not be verified.';
      }
    });
  }

  Future<void> _prepare(
    StaffHostelTransferPage page,
    StaffHostelTransferBed bed,
  ) async {
    if (!_current || _request != null || !identical(_page, page)) return;
    final request = CancelToken();
    setState(() {
      _request = request;
      _page = null;
      _status = null;
    });
    StaffHostelTransferReview? review;
    try {
      review = await widget.runtime.directory.reviewStaffHostelTransfer(
        widget.school,
        page,
        bed,
        cancel: request,
      );
    } catch (_) {
      // Do not leave room or bed labels on screen without current proof.
    }
    if (!_accept(request)) return;
    setState(() {
      _request = null;
      _review = review;
      if (review == null) {
        _status =
            'The source or destination could not be verified. No transfer was sent.';
      }
    });
  }

  Future<void> _submit(StaffHostelTransferReview review) async {
    if (!_current || _request != null || !identical(_review, review)) return;
    final request = CancelToken();
    setState(() {
      _request = request;
      _review = null;
      _status = null;
    });
    final result = await widget.runtime.directory.saveStaffHostelTransfer(
      widget.school,
      review,
      cancel: request,
    );
    if (!_accept(request)) return;
    setState(() {
      _request = null;
      _finished = result == StaffHostelTransferOutcome.recorded;
      _readback = result == StaffHostelTransferOutcome.uncertain
          ? review
          : null;
      _status = switch (result) {
        StaffHostelTransferOutcome.recorded =>
          'The recorded allocation moved to the reviewed bed. This does not confirm a physical move.',
        StaffHostelTransferOutcome.uncertain =>
          'The transfer could not be confirmed. Check the current allocation without resending.',
        _ => 'No transfer was sent from this review.',
      };
    });
  }

  Future<void> _check(StaffHostelTransferReview review) async {
    if (!_current || _request != null || !identical(_readback, review)) return;
    final request = CancelToken();
    setState(() {
      _request = request;
      _status = null;
    });
    final result = await widget.runtime.directory.checkStaffHostelTransfer(
      widget.school,
      review,
      cancel: request,
    );
    if (!_accept(request)) return;
    setState(() {
      _request = null;
      _finished = result == StaffHostelTransferOutcome.observed;
      if (_finished) _readback = null;
      _status = _finished
          ? 'The current record matches the reviewed destination. This check does not tell which request changed it or confirm a physical move.'
          : 'The reviewed destination could not be verified. No transfer was resent.';
    });
  }

  String _bedLabel(StaffHostelTransferBed bed) =>
      '${bed.building} · ${bed.room} · Bed ${bed.code}';

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final page = _page, review = _review, readback = _readback;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_status case final status?)
          Semantics(liveRegion: true, child: Text(status)),
        if (_request != null)
          const LinearProgressIndicator(
            semanticsLabel: 'Checking private hostel allocation',
          )
        else if (readback != null)
          OutlinedButton(
            onPressed: () => _check(readback),
            child: const Text('Check current allocation'),
          )
        else if (review != null) ...[
          Text('From: ${_bedLabel(review.source)}'),
          Text('To: ${_bedLabel(review.destination)}'),
          const Text(
            'This changes the active hostel allocation. It does not confirm a physical move.',
          ),
          FilledButton(
            onPressed: () => _submit(review),
            child: const Text('Confirm exact room transfer'),
          ),
          TextButton(
            onPressed: () => _load(),
            child: const Text('Leave transfer review'),
          ),
        ] else if (page != null) ...[
          Text('Current allocation: ${_bedLabel(page.source)}'),
          if (page.options.isEmpty)
            const Text(
              'No verified vacant bed in a different room on this page.',
            ),
          for (final bed in page.options)
            OutlinedButton(
              onPressed: () => _prepare(page, bed),
              child: Text('Review ${_bedLabel(bed)}'),
            ),
          if (page.hasNext)
            OutlinedButton(
              onPressed: () => _load(page),
              child: const Text('Next available beds'),
            ),
          TextButton(
            onPressed: () => setState(_forget),
            child: const Text('Close room transfer'),
          ),
        ] else if (!_finished)
          OutlinedButton(
            onPressed: () => _load(),
            child: const Text('Review hostel room transfer'),
          ),
      ],
    );
  }
}


/// Uses only the rows the existing history already returned; never loads target candidates.
class _KnownPlacementPromotionLinkAction extends StatefulWidget{
  const _KnownPlacementPromotionLinkAction({super.key,required this.school,required this.student,
    required this.rows,required this.runtime});
  final SchoolMembership school;
  final StudentPlacementLink student;
  final List<StudentPlacement> rows;
  final WorkspaceRuntime runtime;
  @override
  State<_KnownPlacementPromotionLinkAction> createState()=>_KnownPlacementPromotionLinkActionState();
}

class _KnownPlacementPromotionLinkActionState extends State<_KnownPlacementPromotionLinkAction>{
  late final _session=widget.runtime.session;
  late final _generation=_session.generation,_epoch=_session.protectedReadEpoch;
  late final _school=widget.school,_student=widget.student,_runtime=widget.runtime,_rows=widget.rows;
  bool _opened=false,_closed=false,_failed=false;
  StudentPlacement? _source,_target;
  AccessLease? _lease;
  CancelToken? _request;
  VoidCallback? _cleanup;
  Timer? _expiry;
  KnownPlacementPromotionLink? _record;
  bool get _scope=>mounted&&!_closed&&identical(widget.school,_school)&&identical(widget.student,_student)&&
    identical(widget.runtime,_runtime)&&identical(widget.rows,_rows)&&_school.canReadPlacementProvenance&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
    _session.generation==_generation&&_session.protectedReadEpoch==_epoch;
  bool get _current=>_scope&&_lease!=null&&_session.isCurrentBearer(_lease!);
  void _retire(){
    _closed=true;_opened=false;_source=null;_target=null;_lease=null;_record=null;_failed=false;
    _request?.cancel();_request=null;_cleanup?.call();_cleanup=null;_expiry?.cancel();_expiry=null;
  }
  void _changed(){if(mounted&&!_closed&&(!_scope||(_lease!=null&&!_current)))setState(_retire);}
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _KnownPlacementPromotionLinkAction oldWidget){
    super.didUpdateWidget(oldWidget);if(!_scope||(_lease!=null&&!_current))_retire();
  }
  @override
  void dispose(){_session.removeListener(_changed);_retire();super.dispose();}
  Future<void> _open()async{
    if(!_scope||_request!=null||_opened)return;
    final request=CancelToken();setState(()=>_request=request);
    try{
      final lease=await _session.access();
      if(!_scope||!identical(_request,request)||request.isCancelled||!_session.isCurrentBearer(lease))throw const NoWorkspaceSession();
      _lease=lease;
      _cleanup=_session.registerAccessCleanup(lease,(){if(mounted&&!_closed)setState(_retire);});
      _expiry=Timer.periodic(const Duration(seconds:1),(_){if(!_current)_changed();});
      setState((){_opened=true;_request=null;});
    }catch(_){if(mounted&&identical(_request,request))setState(_retire);}
  }
  Future<void> _check()async{
    final source=_source,target=_target,lease=_lease;
    if(!_current||source==null||target==null||identical(source,target)||lease==null||_request!=null||_record!=null||_failed)return;
    final request=CancelToken();setState(()=>_request=request);
    KnownPlacementPromotionLink? record;
    try{
      record=await _runtime.directory.readKnownPlacementPromotionLink(_school,_student,source,target,lease,cancel:request);
    }catch(_){
      if(_current&&identical(_request,request)&&!request.isCancelled){
        setState((){_failed=true;_request=null;_source=null;_target=null;});
      }
      return;
    }
    if(!_current||!identical(_request,request)||request.isCancelled||!identical(_source,source)||!identical(_target,target))return;
    setState((){_request=null;_record=record;});
  }
  String _label(StudentPlacement row)=>'${row.yearLabel} · ${row.classLabel} · Section ${row.section}';
  @override
  Widget build(BuildContext context){
    if(!_scope||(_lease!=null&&!_current)){if(!_closed)_retire();return const SizedBox.shrink();}
    if(!_opened)return OutlinedButton(onPressed:_request==null?_open:null,child:const Text('Check recorded promotion link'));
    final source=_source,target=_target,record=_record;
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('Compare two already recorded placements for this learner. No destination discovery, enrollment or eligibility is implied.'),
      if(_failed)const Text('The exact pair could not be verified. Refresh placement history for a new selection.')
      else if(source==null)...[
        const Text('Select the known source placement:'),
        for(final row in _rows)
          TextButton(onPressed:()=>setState(()=>_source=row),child:Text('Source: ${_label(row)}')),
      ]else if(target==null)...[
        Text('Selected source: ${_label(source)}'),
        const Text('Select the known target placement:'),
        for(final row in _rows)
          if(!identical(row,source))
            TextButton(onPressed:()=>setState(()=>_target=row),child:Text('Target: ${_label(row)}')),
      ]else ...[
        Text('Selected source: ${_label(source)}'),
        Text('Selected target: ${_label(target)}'),
        if(record==null)
          FilledButton(onPressed:_request==null?_check:null,child:const Text('Check this exact pair'))
        else Text(record.recordedAt??'No matching stored promotion record was observed.'),
        if(record!=null)const Text('This is a recorded fact only. It is not an effective enrollment date.'),
      ],
      if(_request!=null)const LinearProgressIndicator(semanticsLabel:'Checking exact pair'),
      TextButton(onPressed:()=>setState(_retire),child:const Text('Close promotion link check')),
    ]);
  }
}
