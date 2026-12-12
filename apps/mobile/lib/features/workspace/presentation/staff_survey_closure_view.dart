part of 'workspace_screen.dart';

class _StaffSurveyClosurePane extends StatefulWidget {
  const _StaffSurveyClosurePane({
    required this.school,
    required this.runtime,
    required this.exit,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback exit;

  @override
  State<_StaffSurveyClosurePane> createState() =>
      _StaffSurveyClosurePaneState();
}

class _StaffSurveyClosurePaneState extends State<_StaffSurveyClosurePane> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  CancelToken? _pending;
  OpenStaffSurveyPage? _page;
  ExactOpenStaffSurvey? _definition;
  ReviewedStaffSurveyClosure? _review;
  ReviewedStaffSurveyClosure? _readback;
  StaffSurveyClosureStatus? _status;
  String? _failure;

  bool get _current =>
      mounted &&
      identical(_school, widget.school) &&
      identical(_runtime, widget.runtime) &&
      _school.canEditStaffSurveyDrafts &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_sessionChanged);
  }

  void _sessionChanged() {
    if (mounted && !_current) setState(_forget);
  }

  @override
  void didUpdateWidget(covariant _StaffSurveyClosurePane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _forget();
  }

  void _forget() {
    _pending?.cancel();
    _pending = null;
    _page = null;
    _definition = null;
    _review = null;
    _readback = null;
    _status = null;
    _failure = null;
  }

  @override
  void dispose() {
    _session.removeListener(_sessionChanged);
    _forget();
    super.dispose();
  }

  bool _accept(CancelToken token) =>
      _current && identical(_pending, token) && !token.isCancelled;

  Future<void> _load([OpenStaffSurveyPage? after]) async {
    if (!_current || _pending != null || _readback != null) return;
    final request = CancelToken();
    setState(() {
      _forget();
      _pending = request;
    });
    OpenStaffSurveyPage? page;
    try {
      page = await _runtime.directory.readOpenStaffSurveysForClosure(
        _school,
        nextFrom: after,
        cancel: request,
      );
    } catch (_) {
      // An inaccessible list is not an empty list.
    }
    if (!_accept(request)) return;
    setState(() {
      _pending = null;
      _page = page;
      if (page == null) _failure = 'Open staff surveys could not be verified.';
    });
  }

  Future<void> _select(StaffSurveyDraftListEntry entry) async {
    if (!_current ||
        _pending != null ||
        !(_page?.surveys.contains(entry) ?? false)) {
      return;
    }
    final request = CancelToken();
    setState(() {
      _page = null;
      _failure = null;
      _pending = request;
    });
    ExactOpenStaffSurvey? exact;
    try {
      exact = await _runtime.directory.readExactOpenStaffSurvey(
        _school,
        entry,
        cancel: request,
      );
    } catch (_) {
      // Only the exact authorized open definition may be reviewed.
    }
    if (!_accept(request)) return;
    setState(() {
      _pending = null;
      _definition = exact;
      if (exact == null) {
        _failure = 'This exact open survey could not be verified.';
      }
    });
  }

  void _startReview(ExactOpenStaffSurvey exact) {
    if (!_current || _pending != null || !identical(_definition, exact)) return;
    try {
      final review = _runtime.directory.reviewOpenStaffSurveyClosure(
        _school,
        exact,
      );
      setState(() {
        _review = review;
        _failure = null;
      });
    } on DirectoryFailure {
      setState(() {
        _definition = null;
        _failure = 'This exact open survey could not be verified.';
      });
    }
  }

  Future<void> _complete(
    ReviewedStaffSurveyClosure review, {
    required bool check,
  }) async {
    if (!_current ||
        _pending != null ||
        !identical(check ? _readback : _review, review)) {
      return;
    }
    final request = CancelToken();
    setState(() {
      _definition = null;
      _review = null;
      _readback = null;
      _status = null;
      _pending = request;
    });
    final result = check
        ? await _runtime.directory.checkReviewedStaffSurveyClosure(
            _school,
            review,
            cancel: request,
          )
        : await _runtime.directory.closeReviewedOpenStaffSurvey(
            _school,
            review,
            cancel: request,
          );
    if (!_accept(request)) return;
    setState(() {
      _pending = null;
      _status = result;
      if (result == StaffSurveyClosureStatus.unconfirmed ||
          result == StaffSurveyClosureStatus.observedStillOpen) {
        _readback = review;
      }
    });
  }

  String _statusText(StaffSurveyClosureStatus status) => switch (status) {
    StaffSurveyClosureStatus.notSent =>
      'No close request was sent from this review. Open the current list before doing anything else.',
    StaffSurveyClosureStatus.unconfirmed =>
      'Closure could not be confirmed. Check this exact survey without sending another close request.',
    StaffSurveyClosureStatus.recorded =>
      'The exact survey is permanently closed. It no longer accepts new ballots.',
    StaffSurveyClosureStatus.observedClosed =>
      'The exact survey is now closed. This check does not identify which request closed it.',
    StaffSurveyClosureStatus.observedStillOpen =>
      'The exact survey was still open when checked. An earlier request may still complete. No close request was resent.',
    StaffSurveyClosureStatus.deniedAfterPossibleSend =>
      'Current access could not be verified after the close request may have been sent. No close request was resent.',
  };

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final status = _status;
    final review = _review;
    final exact = _definition;
    final readback = _readback;
    final page = _page;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _Heading('Manage open staff surveys', _school.displayName),
        const Text(
          'Closing permanently ends new ballots. This tool does not publish surveys or display responses.',
        ),
        TextButton(
          onPressed: _pending == null ? widget.exit : null,
          child: const Text('Back to staff survey drafts'),
        ),
        if (_failure case final message?)
          Semantics(liveRegion: true, child: Text(message)),
        if (status != null)
          Semantics(liveRegion: true, child: Text(_statusText(status))),
        if (_pending != null)
          const LinearProgressIndicator(
            semanticsLabel: 'Checking this staff survey',
          )
        else if (readback != null)
          OutlinedButton(
            onPressed: () => _complete(readback, check: true),
            child: const Text('Check this exact survey without resending'),
          )
        else if (review != null) ...[
          const Text('Review permanent closure'),
          if (exact != null) ...[
            Text(exact.title),
            Text('Recorded open revision ${exact.revision}'),
          ],
          const Text(
            'The survey cannot be reopened. No new ballots can be submitted after closure.',
          ),
          FilledButton(
            onPressed: () => _complete(review, check: false),
            child: const Text('Confirm permanent survey closure'),
          ),
          TextButton(
            onPressed: () => setState(() => _review = null),
            child: const Text('Cancel closure review'),
          ),
        ] else if (exact != null) ...[
          Text(exact.title, style: Theme.of(context).textTheme.titleMedium),
          Text('Recorded open revision ${exact.revision}'),
          for (final (i, prompt) in exact.prompts.indexed)
            Text('${i + 1}. $prompt'),
          OutlinedButton(
            onPressed: () => _startReview(exact),
            child: const Text('Review permanent survey closure'),
          ),
          TextButton(
            onPressed: () => _load(),
            child: const Text('Back to open staff surveys'),
          ),
        ] else ...[
          OutlinedButton(
            onPressed: () => _load(),
            child: Text(
              page == null
                  ? 'Load open staff surveys'
                  : 'Refresh open staff surveys',
            ),
          ),
          if (page != null) ...[
            if (page.hasUnresolvedAttempt)
              const Text(
                'A prior close request may still complete. That open survey cannot be closed again from this session.',
              ),
            if (page.surveys.isEmpty && !page.hasUnresolvedAttempt)
              const Text('No closable open staff surveys on this page.'),
            for (final entry in page.surveys)
              OutlinedButton(
                onPressed: () => _select(entry),
                child: Text(
                  'Review open survey: ${entry.title} · Revision ${entry.revision}',
                ),
              ),
            if (page.hasNext)
              TextButton(
                onPressed: () => _load(page),
                child: const Text('Next open staff surveys'),
              ),
          ],
        ],
      ],
    );
  }
}
