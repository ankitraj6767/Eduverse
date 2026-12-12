part of 'workspace_screen.dart';

class _StaffCanteenAbandonAction extends StatefulWidget {
  const _StaffCanteenAbandonAction({
    super.key,
    required this.school,
    required this.category,
    required this.selected,
    required this.runtime,
  });

  final SchoolMembership school;
  final StaffCanteenCategory category;
  final StaffCanteenMenu selected;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffCanteenAbandonAction> createState() =>
      _StaffCanteenAbandonActionState();
}

class _StaffCanteenAbandonActionState
    extends State<_StaffCanteenAbandonAction> {
  late final _runtime = widget.runtime;
  late final _school = widget.school;
  late final _category = widget.category;
  late final _selected = widget.selected;
  late final _generation = _runtime.session.generation;
  late final _epoch = _runtime.session.protectedReadEpoch;
  CancelToken? _request;
  StaffCanteenAbandonReview? _review;
  StaffCanteenAbandonReview? _readback;
  String? _status;
  bool _recorded = false;

  bool get _current =>
      mounted &&
      identical(_school, widget.school) &&
      identical(_category, widget.category) &&
      identical(_selected, widget.selected) &&
      identical(_runtime, widget.runtime) &&
      _school.canAbandonStaffCanteenDraft &&
      _selected.state == StaffCanteenMenuState.draft &&
      _runtime.session.generation == _generation &&
      _runtime.session.protectedReadEpoch == _epoch &&
      _runtime.session.phase == SessionPhase.signedIn &&
      !_runtime.session.protectedReadsSuspended;

  @override
  void initState() {
    super.initState();
    _runtime.session.addListener(_scopeChanged);
    _scopeChanged();
  }

  void _forget() {
    _request?.cancel();
    _request = null;
    _review = null;
    _readback = null;
    _status = null;
    _recorded = false;
  }

  void _scopeChanged() {
    if (!_current) _forget();
  }

  @override
  void didUpdateWidget(covariant _StaffCanteenAbandonAction oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scopeChanged();
  }

  @override
  void dispose() {
    _runtime.session.removeListener(_scopeChanged);
    _forget();
    super.dispose();
  }

  bool _accept(CancelToken request) => _current && identical(_request, request);

  Future<void> _loadReview() async {
    if (!_current || _request != null || _readback != null || _recorded) {
      return;
    }
    final cancel = CancelToken();
    setState(() {
      _request = cancel;
      _review = null;
      _status = null;
    });
    StaffCanteenAbandonReview? ready;
    try {
      ready = await _runtime.directory.reviewStaffCanteenAbandon(
        _school,
        _category,
        _selected,
        cancel: cancel,
      );
    } catch (_) {
      // Do not disclose another menu or why an exact read was refused.
    }
    if (!_accept(cancel)) return;
    setState(() {
      _request = null;
      _review = ready;
      if (ready == null) {
        _status = 'This unpublished draft could not be verified.';
      }
    });
  }

  Future<void> _abandon(StaffCanteenAbandonReview review) async {
    if (!_current || _request != null || !identical(_review, review)) return;
    final cancel = CancelToken();
    setState(() {
      _request = cancel;
      _review = null;
      _status = null;
    });
    var verified = false;
    var readback = false;
    try {
      await _runtime.directory.abandonReviewedStaffCanteenDraft(
        _school,
        review,
        cancel: cancel,
      );
      verified = true;
    } on StaffCanteenAbandonFailure catch (failure) {
      readback =
          failure.issue == StaffCanteenAbandonIssue.attempted ||
          failure.issue == StaffCanteenAbandonIssue.unconfirmed;
    } catch (_) {
      // A fault before an attempted request is not a successful change.
    }
    if (!_accept(cancel)) return;
    setState(() {
      _request = null;
      _recorded = verified;
      _readback = readback ? review : null;
      _status = verified
          ? 'Draft abandoned. The saved history is retained.'
          : readback
          ? 'Abandonment was not confirmed. Check the recorded status without sending again.'
          : 'This unpublished draft could not be verified for abandonment.';
    });
  }

  Future<void> _check(StaffCanteenAbandonReview review) async {
    if (!_current || _request != null || !identical(_readback, review)) return;
    final cancel = CancelToken();
    setState(() {
      _request = cancel;
      _status = null;
    });
    StaffCanteenAbandonStatus? observed;
    try {
      observed = await _runtime.directory.checkReviewedStaffCanteenAbandon(
        _school,
        review,
        cancel: cancel,
      );
    } catch (_) {
      // Do not infer success or failure from an unverified response.
    }
    if (!_accept(cancel)) return;
    setState(() {
      _request = null;
      _recorded = observed == StaffCanteenAbandonStatus.abandonedDraft;
      if (_recorded) _readback = null;
      _status = switch (observed) {
        StaffCanteenAbandonStatus.abandonedDraft =>
          'Recorded status: draft abandoned. The saved history is retained.',
        StaffCanteenAbandonStatus.draftRecorded =>
          'The same draft is still recorded. No request was sent by this check.',
        null => 'The exact recorded status could not be verified.',
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final review = _review, readback = _readback, status = _status;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_request != null)
          const Text('Checking this exact menu…')
        else if (review != null) ...[
          const Text('Abandon this unpublished draft?'),
          Text(
            '${review.servingOn.toIso8601String().split('T').first}'
            ' · ${review.startsAt}–${review.endsAt} · ${review.timezone}',
          ),
          for (final food in review.foods) Text(food),
          const Text(
            'This retains the saved history and does not publish a menu.',
          ),
          FilledButton(
            onPressed: () => _abandon(review),
            child: const Text('Confirm abandon unpublished draft'),
          ),
          TextButton(
            onPressed: () => setState(() => _review = null),
            child: const Text('Keep this draft'),
          ),
        ] else if (readback != null)
          TextButton(
            onPressed: () => _check(readback),
            child: const Text('Check recorded draft status'),
          )
        else if (!_recorded)
          OutlinedButton(
            onPressed: _loadReview,
            child: const Text('Review abandonment of this draft'),
          ),
        if (status != null) Semantics(liveRegion: true, child: Text(status)),
      ],
    );
  }
}
