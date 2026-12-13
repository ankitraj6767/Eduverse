part of 'workspace_screen.dart';

class _StaffCoverAssignmentAction extends StatefulWidget {
  const _StaffCoverAssignmentAction({
    required this.school,
    required this.assigned,
    required this.period,
    required this.day,
    required this.runtime,
    super.key,
  });
  final SchoolMembership school;
  final AssignedClass assigned;
  final TimetablePeriod period;
  final DateTime day;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffCoverAssignmentAction> createState() =>
      _StaffCoverAssignmentActionState();
}

class _StaffCoverAssignmentActionState
    extends State<_StaffCoverAssignmentAction> {
  late final _session = widget.runtime.session;
  late final _generation = _session.generation,
      _privacy = _session.protectedReadEpoch;
  late final _school = widget.school,
      _assigned = widget.assigned,
      _period = widget.period;
  late final _day = widget.day, _runtime = widget.runtime;
  CancelToken? _pending;
  StaffCoverAssignmentPage? _page;
  ReviewedStaffCoverAssignment? _review, _readback;
  String? _notice;
  bool _done = false;
  bool _confirmedOnly = false;

  bool get _current =>
      mounted &&
      identical(widget.school, _school) &&
      identical(widget.assigned, _assigned) &&
      identical(widget.period, _period) &&
      identical(widget.runtime, _runtime) &&
      widget.day == _day &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _privacy &&
      _runtime.directory.canAssignStaffCover(_school);

  bool _accept(CancelToken token) =>
      _current && identical(_pending, token) && !token.isCancelled;

  @override
  void initState() {
    super.initState();
    _session.addListener(_sessionChanged);
  }

  @override
  void didUpdateWidget(covariant _StaffCoverAssignmentAction oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _clear();
  }

  @override
  void dispose() {
    _session.removeListener(_sessionChanged);
    _clear();
    super.dispose();
  }

  void _sessionChanged() {
    if (mounted && !_current) setState(_clear);
  }

  void _clear() {
    _pending?.cancel();
    _pending = null;
    _page = null;
    _review = null;
    _readback = null;
    _notice = null;
    _done = false;
    _confirmedOnly = false;
  }

  Future<void> _browse({
    StaffCoverAssignmentPage? next,
    bool? confirmedOnly,
  }) async {
    if (!_current ||
        _pending != null ||
        _review != null ||
        _readback != null ||
        _done) {
      return;
    }
    final token = CancelToken();
    setState(() {
      _pending = token;
      _page = null;
      _notice = null;
      _confirmedOnly = confirmedOnly ?? _confirmedOnly;
    });
    StaffCoverAssignmentPage? page;
    try {
      page = await _runtime.directory.staffCoverDrafts(
        _school,
        _assigned,
        _period,
        _day,
        nextFrom: next,
        cancel: token,
      );
    } on DirectoryFailure {
      // Incomplete reads are never an empty set of proposed substitutions.
    }
    if (!_accept(token)) return;
    setState(() {
      _pending = null;
      _page = page;
      if (page == null) {
        _notice = _confirmedOnly
            ? 'Could not verify confirmed cover for this period and date.'
            : 'Could not verify cover drafts for this period and date.';
      }
    });
  }

  Future<void> _prepare(
    StaffCoverAssignmentPage page,
    StaffCoverDraft proposed, {
    bool cancelAssignment = false,
  }) async {
    if (!_current || _pending != null || !identical(_page, page)) return;
    final token = CancelToken();
    setState(() {
      _pending = token;
      _page = null;
      _notice = null;
    });
    ReviewedStaffCoverAssignment? review;
    try {
      final directory = _runtime.directory;
      review = await (cancelAssignment
          ? directory.reviewStaffCoverCancellation(
              _school,
              _assigned,
              _period,
              page,
              proposed,
              cancel: token,
            )
          : directory.reviewStaffCoverDraft(
              _school,
              _assigned,
              _period,
              page,
              proposed,
              cancel: token,
            ));
    } on DirectoryFailure {
      // No review or action without exact row, occurrence and fresh native eligibility.
    }
    if (!_accept(token)) return;
    setState(() {
      _pending = null;
      _review = review;
      if (review == null) {
        _notice = cancelAssignment
            ? 'Cancellation could not be reviewed for that confirmed cover. Nothing was sent.'
            : 'Assignment could not be reviewed for that draft. Nothing was sent.';
      }
    });
  }

  Future<void> _send(ReviewedStaffCoverAssignment review) async {
    if (!_current || _pending != null || !identical(_review, review)) return;
    final token = CancelToken();
    setState(() {
      _pending = token;
      _review = null;
      _notice = null;
    });
    final directory = _runtime.directory;
    final outcome = await (review.cancelsAssignment
        ? directory.cancelReviewedStaffCover(
            _school,
            _assigned,
            _period,
            review,
            cancel: token,
          )
        : directory.assignReviewedStaffCover(
            _school,
            _assigned,
            _period,
            review,
            cancel: token,
          ));
    if (!_accept(token)) return;
    setState(() {
      _pending = null;
      _done = outcome == StaffCoverWriteOutcome.recorded;
      _readback = outcome == StaffCoverWriteOutcome.uncertain ? review : null;
      _notice = review.cancelsAssignment
          ? switch (outcome) {
              StaffCoverWriteOutcome.recorded =>
                'Confirmed cover was cancelled for this exact occurrence. The base timetable has not changed. No notice was sent.',
              StaffCoverWriteOutcome.uncertain =>
                'The cancellation could not be confirmed. Check the exact record without resending.',
              StaffCoverWriteOutcome.conflict =>
                'The reviewed cover is no longer current. No cancellation was confirmed.',
              StaffCoverWriteOutcome.denied =>
                'This cover cancellation is no longer available to review.',
              _ => 'No new cancellation was sent from this review.',
            }
          : switch (outcome) {
              StaffCoverWriteOutcome.recorded =>
                'The reviewed teacher was assigned to this exact occurrence. No notice was sent.',
              StaffCoverWriteOutcome.uncertain =>
                'The assignment could not be confirmed. Check the exact record without resending.',
              StaffCoverWriteOutcome.conflict =>
                'The reviewed assignment is no longer current. No assignment was confirmed.',
              StaffCoverWriteOutcome.denied =>
                'This cover assignment is no longer available to review.',
              _ => 'No new assignment was sent from this review.',
            };
    });
  }

  Future<void> _check(ReviewedStaffCoverAssignment review) async {
    if (!_current || _pending != null || !identical(_readback, review)) return;
    final token = CancelToken();
    setState(() {
      _pending = token;
      _notice = null;
    });
    final directory = _runtime.directory;
    final outcome = await (review.cancelsAssignment
        ? directory.checkStaffCoverCancellation(
            _school,
            _assigned,
            _period,
            review,
            cancel: token,
          )
        : directory.checkStaffCoverAssignment(
            _school,
            _assigned,
            _period,
            review,
            cancel: token,
          ));
    if (!_accept(token)) return;
    setState(() {
      _pending = null;
      _done = outcome == StaffCoverWriteOutcome.observed;
      if (_done || outcome == StaffCoverWriteOutcome.denied) _readback = null;
      _notice = review.cancelsAssignment
          ? switch (outcome) {
              StaffCoverWriteOutcome.observed =>
                'Cancellation is recorded for this exact occurrence. This check cannot tell which request cancelled it.',
              StaffCoverWriteOutcome.denied =>
                'This cover cancellation is no longer available to review.',
              _ =>
                'The cancellation still could not be verified. Nothing was resent.',
            }
          : switch (outcome) {
              StaffCoverWriteOutcome.observed =>
                'The exact assignment is recorded. This check cannot tell which request assigned it.',
              StaffCoverWriteOutcome.denied =>
                'This cover assignment is no longer available to review.',
              _ =>
                'The assignment still could not be verified. Nothing was resent.',
            };
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final review = _review, page = _page, readback = _readback;
    final date = MaterialLocalizations.of(context).formatFullDate(_day);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_notice case final message?)
          Semantics(liveRegion: true, child: Text(message)),
        if (_pending != null)
          const LinearProgressIndicator(
            semanticsLabel: 'Checking exact cover assignment',
          )
        else if (readback != null)
          OutlinedButton(
            onPressed: () => _check(readback),
            child: Text(
              readback.cancelsAssignment
                  ? 'Check recorded cover cancellation'
                  : 'Check recorded cover assignment',
            ),
          )
        else if (review != null) ...[
          Text(review.teacher),
          if (review.cancelsAssignment)
            Text('${_assigned.label} · ${_period.subjectLabel}'),
          Text(
            '$date · ${_period.startsAt} to ${_period.endsAt} · School zone: ${review.timezone}',
          ),
          Text(
            review.cancelsAssignment
                ? 'Cancels this confirmed cover for this occurrence only. It does not appoint a replacement, change the weekly timetable, or send a notice.'
                : 'Assigns the proposed teacher for this occurrence only. It does not change the weekly timetable or send a notice.',
          ),
          FilledButton(
            onPressed: () => _send(review),
            child: Text(
              review.cancelsAssignment
                  ? 'Confirm this cover cancellation'
                  : 'Confirm this cover assignment',
            ),
          ),
          TextButton(
            onPressed: () => setState(_clear),
            child: const Text('Leave cover review'),
          ),
        ] else if (page != null) ...[
          if (_confirmedOnly) ...[
            if (page.assigned.isEmpty)
              const Text('No confirmed cover on this page.'),
            for (final confirmed in page.assigned)
              OutlinedButton(
                onPressed: () =>
                    _prepare(page, confirmed, cancelAssignment: true),
                child: Text('Review cancellation for ${confirmed.teacher}'),
              ),
          ] else ...[
            if (page.drafts.isEmpty)
              const Text('No assignment drafts on this page.'),
            for (final proposed in page.drafts)
              OutlinedButton(
                onPressed: () => _prepare(page, proposed),
                child: Text('Review cover for ${proposed.teacher}'),
              ),
          ],
          if (page.hasNext)
            OutlinedButton(
              onPressed: () => _browse(next: page),
              child: Text(
                _confirmedOnly ? 'Next confirmed cover' : 'Next cover drafts',
              ),
            ),
          TextButton(
            onPressed: () => setState(_clear),
            child: Text(
              _confirmedOnly ? 'Close confirmed cover' : 'Close cover drafts',
            ),
          ),
        ] else if (!_done) ...[
          OutlinedButton(
            onPressed: () => _browse(confirmedOnly: false),
            child: const Text('Check drafts for this dated period'),
          ),
          TextButton(
            onPressed: () => _browse(confirmedOnly: true),
            child: const Text('Check confirmed cover for this dated period'),
          ),
        ],
      ],
    );
  }
}

class _StaffRecordedCoverAction extends StatefulWidget {
  const _StaffRecordedCoverAction({
    super.key,
    required this.school,
    required this.assigned,
    required this.period,
    required this.day,
    required this.runtime,
  });

  final SchoolMembership school;
  final AssignedClass assigned;
  final TimetablePeriod period;
  final DateTime day;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffRecordedCoverAction> createState() =>
      _StaffRecordedCoverActionState();
}

class _StaffRecordedCoverActionState extends State<_StaffRecordedCoverAction> {
  late final WorkspaceSession _session;
  late final int _generation;
  late final int _epoch;
  late final SchoolMembership _school;
  late final AssignedClass _assigned;
  late final TimetablePeriod _period;
  late final DateTime _day;
  late final WorkspaceRuntime _runtime;
  CancelToken? _pending;
  StaffRecordedCoverPage? _page;
  bool _unavailable = false;

  bool get _current =>
      identical(widget.school, _school) &&
      identical(widget.assigned, _assigned) &&
      identical(widget.period, _period) &&
      widget.day == _day &&
      identical(widget.runtime, _runtime) &&
      _runtime.directory.canReadStaffCoverRecords(_school) &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _school = widget.school;
    _assigned = widget.assigned;
    _period = widget.period;
    _day = widget.day;
    _runtime = widget.runtime;
    _session = _runtime.session;
    _generation = _session.generation;
    _epoch = _session.protectedReadEpoch;
    _session.addListener(_onSession);
  }

  void _onSession() {
    if (mounted && !_current) setState(_clear);
  }

  void _clear() {
    _pending?.cancel();
    _pending = null;
    _page = null;
    _unavailable = false;
  }

  @override
  void dispose() {
    _session.removeListener(_onSession);
    _clear();
    super.dispose();
  }

  Future<void> _check() async {
    if (!_current) return;
    if (_pending != null) return;
    final request = CancelToken();
    setState(() {
      _clear();
      _pending = request;
    });
    StaffRecordedCoverPage? page;
    try {
      page = await _runtime.directory.staffRecordedCover(
        _school,
        _assigned,
        _period,
        _day,
        cancel: request,
      );
    } on DirectoryFailure {
      // Missing or incomplete evidence is not a verified empty page.
    }
    if (!mounted || !_current || !identical(_pending, request)) return;
    setState(() {
      _pending = null;
      _page = page;
      _unavailable = page == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final page = _page;
    final local = MaterialLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton(
          onPressed: _pending == null ? _check : null,
          child: Text(
            _pending != null
                ? 'Checking recorded cover…'
                : page == null && !_unavailable
                ? 'Review recorded cover for this dated period'
                : 'Check recorded cover again',
          ),
        ),
        if (_unavailable)
          Semantics(
            liveRegion: true,
            child: const Text(
              'Recorded cover for this exact period could not be verified.',
            ),
          ),
        if (page != null) ...[
          if (page.rows.isEmpty)
            const Text(
              'No confirmed or formerly confirmed cover on this page.',
            ),
          for (final row in page.rows)
            Text(
              'Recorded as ${row.cancelled ? 'cancelled' : 'assigned'} · '
              '${local.formatCompactDate(row.day)} · School zone: ${row.timezone}',
            ),
          if (page.hasMore)
            const Text(
              'This view shows only the first page for this exact period.',
            ),
        ],
      ],
    );
  }
}
