part of 'workspace_screen.dart';

class _ReviewedLearnerRolloverApplyView extends StatefulWidget {
  const _ReviewedLearnerRolloverApplyView({
    required this.school, required this.runtime, required this.placement,
    required this.selection, required this.close,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StudentPlacement placement;
  final RolloverSelection selection;
  final VoidCallback close;
  @override
  State<_ReviewedLearnerRolloverApplyView> createState() =>
      _ReviewedLearnerRolloverApplyViewState();
}

class _ReviewedLearnerRolloverApplyViewState extends State<_ReviewedLearnerRolloverApplyView> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _placement = widget.placement;
  late final _selection = widget.selection;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  CancelToken? _pending;
  ReviewedLearnerRolloverApply? _review;
  ReviewedLearnerRolloverOutcome? _outcome;
  bool _failed = false;

  bool get _current => mounted && identical(widget.school,_school) &&
      identical(widget.runtime,_runtime) && identical(widget.placement,_placement) &&
      identical(widget.selection,_selection) && _school.canApplyReviewedLearnerRollover &&
      _session.phase==SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      _session.generation==_generation && _session.protectedReadEpoch==_epoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_privacyChanged);
  }
  @override
  void didUpdateWidget(covariant _ReviewedLearnerRolloverApplyView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _clear();
  }
  @override
  void dispose() {
    _session.removeListener(_privacyChanged);
    _clear();
    super.dispose();
  }

  void _clear() {
    _pending?.cancel();
    _pending=null;
    _review?.forget();
    _review=null;
    _outcome=null;
    _failed=false;
  }
  void _privacyChanged() {
    if(mounted && !_current) setState(_clear);
  }

  Future<void> _prepare() async {
    if (!_current || _pending != null || _review != null || _outcome != null) return;
    final request=CancelToken();
    setState(() { _failed=false; _pending=request; });
    ReviewedLearnerRolloverApply? review;
    try {
      review=await _runtime.directory.prepareReviewedLearnerRolloverApply(
        _school,_placement,_selection,cancel:request,
      );
    } catch (_) {
      // No confirmation or eligibility is inferred from missing evidence.
    }
    if(!_current || !identical(request,_pending) || request.isCancelled) {
      review?.forget();
      return;
    }
    setState(() {
      _pending=null;
      _review=review;
      _failed=review==null;
    });
  }

  Future<void> _confirm() async {
    final review=_review;
    if(!_current || _pending!=null || review==null || _outcome!=null ||
        review.schoolDay==null) {
      return;
    }
    final request=CancelToken();
    setState(()=>_pending=request);
    final outcome=await _runtime.directory.applyReviewedLearnerRollover(
      _school,review,cancel:request,
    );
    if(!_current || !identical(request,_pending) || request.isCancelled) return;
    setState(() { _pending=null; _outcome=outcome; });
  }

  @override
  Widget build(BuildContext context) {
    if(!_current) return const SizedBox.shrink();
    final review=_review,outcome=_outcome;
    return ListView(padding:const EdgeInsets.all(16),children:[
      _Heading('Review single-learner rollover apply',_school.displayName),
      _RolloverClassLabel(_selection.source,descriptor:'Recorded source class'),
      _RolloverClassLabel(_selection.target,descriptor:'Exact target class'),
      const Text('This is a single explicitly confirmed promotion request, not a bulk rollover, '
          'independent approval, or enrollment policy. The source record is preserved.'),
      if(_pending!=null)
        const LinearProgressIndicator(semanticsLabel:'Checking exact rollover')
      else if(outcome!=null) ...[
        Semantics(liveRegion:true, child:Text(switch(outcome){
          ReviewedLearnerRolloverOutcome.notSent =>
             'No apply request was sent. The current review could not be verified.',
          ReviewedLearnerRolloverOutcome.uncertain =>
             'The promotion could not be confirmed. Check the known learner’s recorded '
             'placement history independently. An unverified response does not establish '
             'that no change occurred. No apply request will be resent.',
          ReviewedLearnerRolloverOutcome.recorded =>
             'Exact single-learner promotion recorded and matching target placement observed.',
        })),
        const Text('Recorded placement history is not proof of current enrollment, attendance, '
            'or other access.'),
        if (outcome == ReviewedLearnerRolloverOutcome.uncertain)
          _RecordedPromotionObservationView(
            school:_school,runtime:_runtime,placement:_placement,selection:_selection,
          ),
      ] else if(review==null) ...[
        if(_failed)
          Semantics(liveRegion:true, child:const Text(
            'The exact apply review is unavailable. No confirmation is possible. '
            'If a prior request was interrupted, inspect the recorded placement history without resending.',
          )),
        OutlinedButton(onPressed:_prepare,child:const Text('Check exact apply review')),
      ] else ...[
        Text('Known learner: ${review.learnerName} · ${review.learnerNumber}'),
        Text('Reviewed school date: ${MaterialLocalizations.of(context).formatFullDate(review.schoolDay!)}'),
        Text('Reviewed school timezone: ${review.timezone}'),
        Text(review.targetAlreadyRecorded
            ? 'The selected target placement already exists; this would record the exact promotion.'
            : 'No selected target placement was recorded at review; this would record the exact promotion and target placement.'),
        const Text('Confirm this exact learner, source and target only. The server checks the review again.'),
        FilledButton(onPressed:_confirm,child:const Text('Confirm this exact learner rollover')),
      ],
      OutlinedButton(onPressed:widget.close,child:const Text('Back to review selection')),
    ]);
  }
}
