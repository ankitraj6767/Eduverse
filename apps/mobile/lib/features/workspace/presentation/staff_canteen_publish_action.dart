part of 'workspace_screen.dart';

class _StaffCanteenPublishAction extends StatefulWidget {
  const _StaffCanteenPublishAction({
    super.key, required this.school, required this.category,
    required this.selected, required this.runtime,
  });

  final SchoolMembership school;
  final StaffCanteenCategory category;
  final StaffCanteenMenu selected;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffCanteenPublishAction> createState() => _StaffCanteenPublishActionState();
}

class _StaffCanteenPublishActionState extends State<_StaffCanteenPublishAction> {
  late final _school = widget.school;
  late final _category = widget.category;
  late final _selected = widget.selected;
  late final _runtime = widget.runtime;
  late final int _generation = _runtime.session.generation;
  late final int _epoch = _runtime.session.protectedReadEpoch;

  CancelToken? _operation;
  StaffCanteenPublishReview? _review;
  StaffCanteenPublishReview? _readbackOnly;
  String? _status;
  bool _confirming = false;

  @override
  void initState() {
    super.initState();
    // Bind the review to the mounted identity before any user action.
    _runtime.session.addListener(_sessionChanged);
    _sessionChanged();
  }

  bool get _current => mounted &&
      identical(widget.school, _school) && identical(widget.category, _category) &&
      identical(widget.selected, _selected) && identical(widget.runtime, _runtime) &&
      _school.canPublishStaffCanteen &&
      _selected.state == StaffCanteenMenuState.draft &&
      _runtime.session.generation == _generation &&
      _runtime.session.protectedReadEpoch == _epoch &&
      _runtime.session.phase == SessionPhase.signedIn &&
      !_runtime.session.protectedReadsSuspended;

  void _forget() {
    _operation?.cancel();
    _operation = null;
    _review = null;
    _readbackOnly = null;
    _status = null;
    _confirming = false;
  }

  void _sessionChanged() {
    if (!_current) _forget();
  }

  @override
  void didUpdateWidget(covariant _StaffCanteenPublishAction oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _forget();
  }

  @override
  void dispose() {
    _runtime.session.removeListener(_sessionChanged);
    _forget();
    super.dispose();
  }

  bool _show(CancelToken token) => _current && identical(_operation, token);

  Future<void> _reviewDraft() async {
    if (!_current || _operation != null || _readbackOnly != null) return;
    final cancel = CancelToken();
    setState(() {
      _operation = cancel;
      _review = null;
      _status = null;
      _confirming = false;
    });
    StaffCanteenPublishReview? review;
    try {
      review = await _runtime.directory.reviewStaffCanteenPublication(
        _school, _category, _selected, cancel: cancel,
      );
    } catch (_) {
      // No private state or role explanations returned for an unavailable menu.
    }
    if (!_show(cancel)) return;
    setState(() {
      _operation = null;
      _review = review;
      if (review == null) {
        _status = 'This exact draft is not available for publication review.';
      }
    });
  }

  Future<void> _publish(StaffCanteenPublishReview review) async {
    if (!_current || !_confirming || _operation != null ||
        !identical(_review, review)) {
      return;
    }
    final cancel = CancelToken();
    setState(() {
      _operation = cancel;
      _review = null;
      _confirming = false;
      _status = null;
    });
    var verified = false;
    var canCheck = false;
    try {
      await _runtime.directory.publishReviewedStaffCanteenDraft(
        _school, review, cancel: cancel,
      );
      verified = true;
    } on StaffCanteenPublicationFailure catch (error) {
      canCheck = error.issue == StaffCanteenPublicationIssue.unconfirmed ||
          error.issue == StaffCanteenPublicationIssue.attempted;
    } catch (_) {
      // No retry or disclosure after request or access errors.
    }
    if (!_show(cancel)) return;
    setState(() {
      _operation = null;
      _readbackOnly = canCheck ? review : null;
      _status = verified
          ? 'Published this meal schedule in Eduverse.'
          : canCheck
              ? 'Publication was not confirmed. Check this exact menu without sending again.'
              : 'Publication could not be confirmed with the current draft and access.';
    });
  }

  Future<void> _checkCurrent(StaffCanteenPublishReview review) async {
    if (!_current || _operation != null || !identical(_readbackOnly, review)) return;
    final cancel = CancelToken();
    setState(() {
      _operation = cancel;
      _status = null;
    });
    StaffCanteenPublicationStatus? status;
    try {
      status = await _runtime.directory.checkReviewedStaffCanteenPublication(
        _school, review, cancel: cancel,
      );
    } catch (_) {
      // An unavailable response never substitutes for a published or draft result.
    }
    if (!_show(cancel)) return;
    setState(() {
      _operation = null;
      _status = switch (status) {
        StaffCanteenPublicationStatus.publicationRecorded =>
          'Publication is recorded for the exact reviewed menu.',
        StaffCanteenPublicationStatus.draftRecorded =>
          'The exact reviewed version is still recorded as a draft. It was not sent again.',
        null => 'The current status could not be verified for this exact menu.',
      };
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _runtime.session,
    builder: (_, _) {
      if (!_current) return const SizedBox.shrink();
      final review = _review, readbackOnly = _readbackOnly, status = _status;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_operation != null) const Text('Checking the exact meal schedule…'),
          if (status != null) Text(status, semanticsLabel: status),
          if (_operation == null && review == null && readbackOnly == null && status == null)
            OutlinedButton(
              onPressed: _reviewDraft, child: const Text('Review draft for publication'),
            ),
          if (review != null) ...[
            const Text('Review this saved draft'),
            Text('${review.servingOn.toIso8601String().split('T').first} · '
                '${review.startsAt}–${review.endsAt} · ${review.timezone}'),
            for (final food in review.foods) Text(food),
            const Text(
              'This publishes the reviewed meal schedule to eligible school members in '
              'Eduverse. Publication uses the current category name.',
            ),
            if (!_confirming)
              OutlinedButton(
                onPressed: () => setState(() => _confirming = true),
                child: const Text('Continue to confirmation'),
              )
            else ...[
              const Text('Confirm publication of this exact reviewed draft.'),
              FilledButton(
                onPressed: () => _publish(review),
                child: const Text('Confirm publication'),
              ),
            ],
            OutlinedButton(
              onPressed: () => setState(() {
                _review = null;
                _confirming = false;
              }),
              child: const Text('Cancel publication review'),
            ),
          ],
          if (readbackOnly != null && _operation == null)
            OutlinedButton(
              onPressed: () => _checkCurrent(readbackOnly),
              child: const Text('Check exact current status'),
            ),
        ],
      );
    },
  );
}
