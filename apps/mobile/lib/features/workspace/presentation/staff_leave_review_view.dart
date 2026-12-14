part of 'workspace_screen.dart';

class _StaffLeaveReviewView extends StatefulWidget {
  const _StaffLeaveReviewView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffLeaveReviewView> createState() => _StaffLeaveReviewViewState();
}

class _StaffLeaveReviewViewState extends State<_StaffLeaveReviewView> {
  late final SchoolMembership _school;
  late final WorkspaceRuntime _runtime;
  late final int _generation, _epoch;
  StaffLeaveReviewPage? _page;
  StaffLeaveReviewCursor? _cursor;
  StaffLeaveDecisionReview? _review, _readback;
  StaffLeaveChoice? _choice;
  CancelToken? _operation;
  bool _inReview = false, _inRecordedState = false;
  String? _status;

  @override
  void initState() {
    super.initState();
    _school = widget.school;
    _runtime = widget.runtime;
    _generation = _runtime.session.generation;
    _epoch = _runtime.session.protectedReadEpoch;
    _runtime.session.addListener(_sessionChanged);
    _load(null);
  }

  bool get _current =>
      mounted &&
      identical(_school, widget.school) &&
      identical(_runtime, widget.runtime) &&
      _school.canReviewStaffLeave &&
      _runtime.session.phase == SessionPhase.signedIn &&
      !_runtime.session.protectedReadsSuspended &&
      _runtime.session.generation == _generation &&
      _runtime.session.protectedReadEpoch == _epoch;

  void _forget() {
    _operation?.cancel();
    _operation = null;
    _page = null;
    _cursor = null;
    _review = null;
    _readback = null;
    _choice = null;
    _status = null;
    _inReview = false;
    _inRecordedState = false;
  }

  void _sessionChanged() {
    if (!_current && mounted) setState(_forget);
  }

  @override
  void didUpdateWidget(covariant _StaffLeaveReviewView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _forget();
  }

  @override
  void dispose() {
    _runtime.session.removeListener(_sessionChanged);
    _forget();
    super.dispose();
  }

  bool _accept(CancelToken token) => _current && identical(_operation, token);

  bool _back() {
    if (!_inReview || !_current) return false;
    if (_operation != null) return true;
    if (_choice != null && _review != null) {
      setState(() => _choice = null);
      return true;
    }
    _load(_cursor);
    return true;
  }

  Future<void> _load(StaffLeaveReviewCursor? cursor) async {
    if (!_current || _operation != null) return;
    final cancel = CancelToken();
    setState(() {
      _operation = cancel;
      _cursor = cursor;
      _page = null;
      _review = null;
      _readback = null;
      _choice = null;
      _status = null;
      _inReview = false;
      _inRecordedState = false;
    });
    StaffLeaveReviewPage? page;
    try {
      page = await _runtime.directory.openStaffLeaveReviewQueue(
        _school,
        after: cursor,
        cancel: cancel,
      );
    } catch (_) {
      // Failed access/whole response must not be treated as an empty queue.
    }
    if (!_accept(cancel)) return;
    setState(() {
      _operation = null;
      _page = page;
      if (page == null) {
        _status = 'The leave review queue could not be verified.';
      }
    });
  }

  Future<void> _readRecordedState(StaffLeaveQueueEntry entry) async {
    if (!_current ||
        _operation != null ||
        _inReview ||
        !(_page?.rows.any((row) => identical(row, entry)) ?? false)) {
      return;
    }
    final cancel = CancelToken();
    setState(() {
      _operation = cancel;
      _page = null;
      _status = null;
      _inReview = true;
      _inRecordedState = true;
    });
    OwnStaffLeaveState? state;
    try {
      state = await _runtime.directory.readRecordedStaffLeaveState(
        _school,
        entry,
        cancel: cancel,
      );
    } catch (_) {
      // Missing authority or an incomplete exact read is not an outcome.
    }
    if (!_accept(cancel)) return;
    setState(() {
      _operation = null;
      _status = state == null
          ? 'The current state of this exact request could not be verified.'
          : 'Current recorded state: ${state.label}.';
    });
  }

  Future<void> _prepare(StaffLeaveQueueEntry entry) async {
    if (!_current ||
        _operation != null ||
        !_runtime.directory.canOfferStaffLeaveDecision(_school, entry)) {
      return;
    }
    final cancel = CancelToken();
    setState(() {
      _operation = cancel;
      _status = null;
      _inReview = true;
      _page = null;
    });
    StaffLeaveDecisionReview? review;
    try {
      review = await _runtime.directory.reviewStaffLeaveDecision(
        _school,
        entry,
        cancel: cancel,
      );
    } catch (_) {
      // Do not retain a queue preview on failed exact reproof.
    }
    if (!_accept(cancel)) return;
    setState(() {
      _operation = null;
      _review = review;
      if (review == null) {
        _status = 'This exact request is not available for review.';
      }
    });
  }

  Future<void> _decide(
    StaffLeaveDecisionReview review,
    StaffLeaveChoice choice,
  ) async {
    if (!_current ||
        _operation != null ||
        !identical(_review, review) ||
        _choice != choice) {
      return;
    }
    final cancel = CancelToken();
    setState(() {
      _operation = cancel;
      _review = null;
      _choice = null;
      _status = null;
    });
    var allowCheck = false;
    var status = 'This exact request could not be verified for a decision.';
    try {
      final state = await _runtime.directory.decideReviewedStaffLeave(
        _school,
        review,
        choice,
        cancel: cancel,
      );
      status = 'Recorded state: ${state.label}.';
    } on StaffLeaveDecisionFailure catch (error) {
      if (error.issue != StaffLeaveDecisionIssue.stale) {
        allowCheck = true;
        status = 'The decision could not be confirmed. Check the current record without resending.';
      }
    } catch (_) {
      // Authorization or exact preflight failed; don't show private detail.
    }
    if (!_accept(cancel)) return;
    setState(() {
      _operation = null;
      _status = status;
      _readback = allowCheck ? review : null;
    });
  }

  Future<void> _check(StaffLeaveDecisionReview review) async {
    if (!_current || _operation != null || !identical(_readback, review)) {
      return;
    }
    final cancel = CancelToken();
    setState(() {
      _operation = cancel;
      _status = null;
    });
    OwnStaffLeaveState? state;
    try {
      state = await _runtime.directory.checkStaffLeaveDecision(
        _school,
        review,
        cancel: cancel,
      );
    } catch (_) {
      // Do not infer absence, prior delivery or write outcome.
    }
    if (!_accept(cancel)) return;
    setState(() {
      _operation = null;
      _status = state == null
          ? 'The current record could not be verified.'
          : 'Current recorded state: ${state.label}.';
    });
  }

  String _subtitle(BuildContext context, StaffLeaveQueueEntry entry) =>
      '${entry.category} · ${entry.state.label}\n'
      '${_labelDateRange(context, entry.startsOn, entry.endsOn)}';

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final page = _page,
        review = _review,
        readback = _readback,
        choice = _choice;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _Heading(
          'Review staff leave',
          _inRecordedState
              ? '${_school.displayName} · Read only'
              : '${_school.displayName} · Pending requests',
        ),
        if (_inRecordedState)
          const Text('This check does not record or confirm any decision.'),
        if (_status case final status?)
          Semantics(liveRegion: true, child: Text(status)),
        if (_operation != null)
          const LinearProgressIndicator(
            semanticsLabel: 'Checking exact leave record',
          ),
        if (!_inReview && _operation == null) ...[
          OutlinedButton(
            onPressed: () => _load(null),
            child: const Text('Refresh leave queue'),
          ),
          if (page != null) ...[
            if (page.rows.isEmpty)
              const Text('No pending requests were returned for this page.'),
            for (final entry in page.rows)
              Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ListTile(
                      title: Text(entry.staffLabel),
                      subtitle: Text(_subtitle(context, entry)),
                      trailing:
                          _runtime.directory.canOfferStaffLeaveDecision(
                            _school,
                            entry,
                          )
                          ? TextButton(
                              onPressed: () => _prepare(entry),
                              child: const Text('Review request'),
                            )
                          : null,
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: TextButton(
                        onPressed: () => _readRecordedState(entry),
                        child: const Text('Check recorded state'),
                      ),
                    ),
                  ],
                ),
              ),
            if (page.next case final next?)
              OutlinedButton(
                onPressed: () => _load(next),
                child: const Text('Next pending requests'),
              ),
          ],
        ],
        if (review != null) ...[
          Text(review.entry.staffLabel),
          Text(_subtitle(context, review.entry)),
          if (choice == null) ...[
            OutlinedButton(
              onPressed: () =>
                  setState(() => _choice = StaffLeaveChoice.approve),
              child: const Text('Review approval'),
            ),
            OutlinedButton(
              onPressed: () =>
                  setState(() => _choice = StaffLeaveChoice.reject),
              child: const Text('Review rejection'),
            ),
          ] else ...[
            Text(
              choice == StaffLeaveChoice.approve
                  ? 'Approve only this exact request?'
                  : 'Reject only this exact request?',
            ),
            FilledButton(
              onPressed: () => _decide(review, choice),
              child: Text(
                choice == StaffLeaveChoice.approve
                    ? 'Confirm approval'
                    : 'Confirm rejection',
              ),
            ),
          ],
        ],
        if (readback != null) ...[
          const Text('A check cannot tell which request changed the record.'),
          OutlinedButton(
            onPressed: _operation == null ? () => _check(readback) : null,
            child: const Text('Check this exact decision'),
          ),
        ],
        if (_inReview && _operation == null)
          OutlinedButton(
            onPressed: _back,
            child: Text(
              choice == null
                  ? 'Back to pending requests'
                  : 'Back to decision choices',
            ),
          ),
      ],
    );
  }
}
