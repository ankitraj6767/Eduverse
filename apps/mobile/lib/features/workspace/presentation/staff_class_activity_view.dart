part of 'workspace_screen.dart';

class _StaffClassActivityView extends StatefulWidget {
  const _StaffClassActivityView({
    super.key,
    required this.school,
    required this.assigned,
    required this.runtime,
  });

  final SchoolMembership school;
  final AssignedClass assigned;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffClassActivityView> createState() =>
      _StaffClassActivityViewState();
}

class _StaffClassActivityViewState extends State<_StaffClassActivityView> {
  final _input = TextEditingController();
  String? _day;
  bool _invalid = false;
  bool _showHistory = false;
  late int _epoch;
  CancelToken? _operation;
  String? _review;
  String? _notice;
  StaffClassActivityDay? _confirmed;
  StaffClassActivityDay? _participationDay;
  String? _participationLabel;

  void _clearRecording() {
    _operation?.cancel();
    _operation = null;
    _review = null;
    _notice = null;
    _confirmed = null;
    _participationDay = null;
    _participationLabel = null;
  }

  Future<void> _confirm(StaffClassActivityDay result, String label) async {
    if (_operation != null || _review != label || _day != result.day) return;
    final operation = CancelToken();
    setState(() {
      _operation = operation;
      _review = null;
      _notice = null;
      _confirmed = null;
    });
    try {
      final confirmed = await widget.runtime.directory
          .recordAssignedClassActivity(
            widget.school,
            widget.assigned,
            result,
            label,
            cancel: operation,
          );
      if (!mounted || !identical(_operation, operation)) return;
      setState(() {
        _operation = null;
        _confirmed = confirmed;
        _notice = '$label is recorded for this date.';
      });
    } catch (error) {
      if (!mounted || !identical(_operation, operation)) return;
      setState(() {
        _operation = null;
        _notice = switch (error) {
          StaffClassActivityRecordIssue.notSent =>
            'Nothing was sent. Refresh and review the current date and access.',
          StaffClassActivityRecordIssue.rejected =>
            'The school did not accept this record. Refresh to check the date and access.',
          _ =>
            'Recording could not be confirmed. Refresh to check what is recorded.',
        };
      });
    }
  }

  @override
  void initState() {
    super.initState();
    final session = widget.runtime.session;
    _epoch = session.protectedReadEpoch;
    session.addListener(_clearOnSessionChange);
  }

  @override
  void didUpdateWidget(covariant _StaffClassActivityView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final session = widget.runtime.session;
    // History results belong to the exact selected membership object, not
    // simply its school ID. Return to the entry on a refreshed selection.
    if (_participationDay != null && !identical(widget.school, oldWidget.school)) {
      _clearRecording();
    }
    if (_showHistory && !identical(widget.school, oldWidget.school)) {
      _showHistory = false;
    }
    if (!identical(session, oldWidget.runtime.session)) {
      oldWidget.runtime.session.removeListener(_clearOnSessionChange);
      session.addListener(_clearOnSessionChange);
    }
    if (!identical(widget.runtime, oldWidget.runtime) ||
        !identical(widget.assigned, oldWidget.assigned) ||
        widget.school.id != oldWidget.school.id ||
        widget.school.canReadClassActivity !=
            oldWidget.school.canReadClassActivity ||
        widget.school.canRecordClassActivity !=
            oldWidget.school.canRecordClassActivity) {
      _epoch = session.protectedReadEpoch;
      _day = null;
      _showHistory = false;
      _invalid = false;
      _input.clear();
      _clearRecording();
    }
  }

  void _clearOnSessionChange() {
    final session = widget.runtime.session;
    if (_epoch == session.protectedReadEpoch &&
        !session.protectedReadsSuspended &&
        session.phase == SessionPhase.signedIn) {
      return;
    }
    setState(() {
      _epoch = session.protectedReadEpoch;
      _day = null;
      _showHistory = false;
      _clearRecording();
      _invalid = false;
      _input.clear();
    });
  }

  @override
  void dispose() {
    widget.runtime.session.removeListener(_clearOnSessionChange);
    _clearRecording();
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final assigned = widget.assigned;
    final session = widget.runtime.session;
    final day = _day;
    if (session.protectedReadsSuspended ||
        session.phase != SessionPhase.signedIn ||
        !school.canReadClassActivity) {
      return const _Notice(
        'Group activities unavailable',
        'Group activities are not available now.',
      );
    }
    if (_participationDay case final selected?) {
      return _ActivityParticipationView(school: school, assigned: assigned,
        day: selected, label: _participationLabel!, runtime: widget.runtime,
        onBack: () => setState(() {
          _participationDay = null;
          _participationLabel = null;
        }));
    }
    if (_showHistory) {
      return _StaffClassActivityHistoryView(school: school, assigned: assigned,
        runtime: widget.runtime, onBack: () => setState(() => _showHistory = false));
    }
    if (day != null) {
      return _WorkspacePager<StaffClassActivityDay, Never>(
        key: ValueKey((
          school.id,
          assigned.yearId,
          assigned.classId,
          day,
          _epoch,
        )),
        load: (_, cancel) => widget.runtime.directory.readAssignedClassActivity(
          school,
          assigned,
          day,
          cancel: cancel,
        ),
        signOut: session.signOut,
        errorTitle: 'Group activities unavailable',
        content: (snapshot, _, refresh, _) {
          final result = _confirmed ?? snapshot;
          final review = _review;
          final pending = _operation != null;
          final hidden = pending || (_notice != null && _confirmed == null);
          final children = <Widget>[
            _Heading('Group activities', assigned.label),
            Text('School date: ${result.day} · ${result.timezone}'),
            OutlinedButton(
              onPressed: () => setState(() {
                _clearRecording();
                _day = null;
              }),
              child: const Text('Choose another date'),
            ),
            OutlinedButton(
              onPressed: pending
                  ? null
                  : () {
                      setState(_clearRecording);
                      refresh();
                    },
              child: const Text('Refresh group activities'),
            ),
            if (pending)
              Semantics(
                liveRegion: true,
                child: const Text('Checking the recorded activity…'),
              ),
            if (_notice case final message?)
              Semantics(liveRegion: true, child: Text(message)),
            if (!hidden) ...[
              if (result.labels.isEmpty)
                const Text(
                  'No group activity categories recorded for this date.',
                ),
              for (final label in result.labels) Text(label),
              if (school.canReadActivityParticipation && review == null)
                for (final label in result.labels)
                  OutlinedButton(
                    onPressed: () => setState(() {
                      _participationDay = result;
                      _participationLabel = label;
                    }),
                    child: Text('Check $label participation'),
                  ),
              if (review != null) ...[
                Text(
                  'Record $review for ${assigned.label} · ${assigned.section} on ${result.day} (${result.timezone})?',
                ),
                FilledButton(
                  onPressed: () => _confirm(result, review),
                  child: const Text('Confirm group activity'),
                ),
                OutlinedButton(
                  onPressed: () => setState(() => _review = null),
                  child: const Text('Cancel review'),
                ),
              ] else
                for (final label in result.availableLabels)
                  OutlinedButton(
                    onPressed: () => setState(() {
                      _review = label;
                      _notice = null;
                    }),
                    child: Text('Review $label'),
                  ),
            ],
          ];
          return _List(
            count: children.length,
            item: (_, index) => children[index],
          );
        },
      );
    }
    return _List(
      count: 5,
      item: (_, index) => switch (index) {
        0 => _Heading('Group activities', assigned.label),
        1 => const Text(
          'Group categories only. No child details or attendance.',
        ),
        2 => TextField(
          controller: _input,
          decoration: InputDecoration(
            labelText: 'School activity date (YYYY-MM-DD)',
            errorText: _invalid ? 'Enter a date in this academic year' : null,
          ),
        ),
        3 => FilledButton(
          onPressed: () => setState(() {
            _day = StaffClassActivityDay.reviewDate(
              assigned,
              _input.text.trim(),
            );
            _invalid = _day == null;
          }),
          child: const Text('View group activities'),
        ),
        _ => OutlinedButton(onPressed: () => setState(() {
          _showHistory = true;
          _input.clear();
          _invalid = false;
          _clearRecording();
        }), child: const Text('View historical group activities')),
      },
    );
  }
}


class _ActivityParticipationView extends StatefulWidget {
  const _ActivityParticipationView({required this.school, required this.assigned,
    required this.day, required this.label, required this.runtime, required this.onBack});
  final SchoolMembership school;
  final AssignedClass assigned;
  final StaffClassActivityDay day;
  final String label;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;

  @override
  State<_ActivityParticipationView> createState() => _ActivityParticipationViewState();
}

class _ActivityParticipationViewState extends State<_ActivityParticipationView> {
  ActivityParticipationRoster? _page;
  ReviewedActivityParticipation? _review;
  CancelToken? _operation, _lifetime;
  Timer? _expiry;
  bool _confirm = false;
  String? _notice;

  void _clear() {
    _operation?.cancel();
    _operation = null;
    _lifetime?.cancel();
    _lifetime = null;
    _review?.forget();
    _review = null;
    _page?.forget();
    _page = null;
    _confirm = false;
    _notice = null;
  }

  void _checkAccess() {
    if (!mounted) return;
    final session = widget.runtime.session;
    if (session.protectedReadsSuspended || session.phase != SessionPhase.signedIn ||
        (_page != null && !_page!.current) ||
        (_review != null && !_review!.current)) {
      setState(_clear);
    }
  }

  @override
  void initState() {
    super.initState();
    widget.runtime.session.addListener(_checkAccess);
    _expiry = Timer.periodic(const Duration(seconds: 1), (_) => _checkAccess());
    _load(null);
  }

  @override
  void didUpdateWidget(covariant _ActivityParticipationView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.runtime, widget.runtime)) {
      oldWidget.runtime.session.removeListener(_checkAccess);
      widget.runtime.session.addListener(_checkAccess);
    }
    if (!identical(oldWidget.school, widget.school) ||
        !identical(oldWidget.assigned, widget.assigned) ||
        !identical(oldWidget.day, widget.day) || oldWidget.label != widget.label ||
        !identical(oldWidget.runtime, widget.runtime)) {
      _clear();
    }
  }

  @override
  void dispose() {
    widget.runtime.session.removeListener(_checkAccess);
    _expiry?.cancel();
    _clear();
    super.dispose();
  }

  Future<void> _load(String? after) async {
    if (_operation != null) return;
    final operation = CancelToken();
    setState(() {
      _clear();
      _operation = operation;
    });
    try {
      final page = await widget.runtime.directory.readParticipationRoster(
          widget.school, widget.assigned, widget.day, widget.label,
          after: after, cancel: operation);
      if (!mounted || !identical(_operation, operation) || !page.current) {
        page.forget();
        return;
      }
      setState(() { _operation = null; _page = page; });
    } catch (_) {
      if (!mounted || !identical(_operation, operation)) return;
      setState(() { _operation = null; _notice = 'Participation roster unavailable.'; });
    }
  }

  Future<void> _open(ActivityParticipationRoster page, StudentSummary student) async {
    if (_operation != null || !identical(_page, page) || !page.current) return;
    final operation = CancelToken();
    setState(() {
      _review?.forget();
      _review = null;
      _lifetime?.cancel();
      _lifetime = operation;
      _operation = operation;
      _confirm = false;
      _notice = null;
    });
    try {
      final review = await widget.runtime.directory.openActivityParticipation(
          page, student, cancel: operation);
      if (!mounted || !identical(_operation, operation) || !review.current) {
        review.forget();
        return;
      }
      setState(() { _operation = null; _review = review; });
    } catch (_) {
      if (!mounted || !identical(_operation, operation)) return;
      setState(() { _clear(); _notice = 'Participation observation unavailable.'; });
    }
  }

  Future<void> _record(ReviewedActivityParticipation review) async {
    if (!_confirm || _operation != null || !identical(_review, review) || !review.mayConfirm) return;
    final operation = CancelToken();
    setState(() { _operation = operation; _confirm = false; _notice = null; });
    final result = await widget.runtime.directory.confirmActivityParticipation(
        review, confirmed: true, cancel: operation);
    if (!mounted || !identical(_operation, operation)) return;
    setState(() {
      _operation = null;
      if (!review.current) {
        _clear();
        return;
      }
      _notice = switch (result) {
        ActivityParticipationOutcome.recorded => 'Positive observation is recorded.',
        ActivityParticipationOutcome.notSent => 'Nothing sent. Review current access.',
        ActivityParticipationOutcome.uncertain => 'Recording could not be confirmed. Check the recorded state only.',
      };
    });
  }

  Future<void> _observe(ReviewedActivityParticipation review) async {
    if (_operation != null || !identical(_review, review) || !review.mayObserve) return;
    final operation = CancelToken();
    setState(() { _operation = operation; _notice = null; });
    final result = await widget.runtime.directory.observeActivityParticipation(review, cancel: operation);
    if (!mounted || !identical(_operation, operation)) return;
    setState(() {
      _operation = null;
      if (!review.current) {
        _clear();
        return;
      }
      _notice = result == true ? 'A positive observation is recorded.'
          : 'Recording remains unconfirmed.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final page = _page, review = _review, pending = _operation != null;
    final session = widget.runtime.session;
    if (!widget.school.canReadActivityParticipation || session.protectedReadsSuspended ||
        session.phase != SessionPhase.signedIn ||
        (page != null && !page.current) || (review != null && !review.current)) {
      return const _Notice('Participation unavailable', 'Current access is unavailable.');
    }
    final children = <Widget>[
      _Heading('Private participation', widget.assigned.label),
      Text('${widget.label} · ${widget.day.day} (${widget.day.timezone})'),
      const Text('One positive group-activity observation only. Not attendance or assessment.'),
      OutlinedButton(onPressed: widget.onBack, child: const Text('Back to group activities')),
      if (pending) const _Busy(),
      if (!pending && _notice != null) Semantics(liveRegion: true, child: Text(_notice!)),
      if (!pending && review != null) ...[
        Text(review.studentName ?? ''),
        Text(switch (review.recorded) {
          true => 'Positive observation recorded',
          false => 'No positive observation recorded',
          null => 'Recorded state unconfirmed',
        }),
        if (review.mayConfirm && !_confirm)
          OutlinedButton(onPressed: () => setState(() => _confirm = true),
              child: const Text('Review positive observation')),
        if (_confirm && review.mayConfirm) ...[
          const Text('Record this positive observation for the selected learner and group activity?'),
          FilledButton(onPressed: () => _record(review),
              child: const Text('Confirm positive observation')),
          OutlinedButton(onPressed: () => setState(() => _confirm = false),
              child: const Text('Cancel review')),
        ],
        if (review.mayObserve)
          OutlinedButton(onPressed: () => _observe(review), child: const Text('Check recorded state only')),
        OutlinedButton(onPressed: () => setState(() {
          review.forget();
          _review = null;
          _lifetime?.cancel();
          _lifetime = null;
          _confirm = false;
          _notice = null;
        }), child: const Text('Choose another learner')),
      ] else if (!pending && page != null) ...[
        if (page.students.isEmpty) const Text('No learners in this roster page.'),
        for (final student in page.students)
          OutlinedButton(onPressed: () => _open(page, student),
              child: Text('Check ${student.displayName} · ${student.number}')),
        if (page.next case final cursor?)
          OutlinedButton(onPressed: () => _load(cursor), child: const Text('Next roster page')),
        OutlinedButton(onPressed: () => _load(null), child: const Text('Refresh participation roster')),
      ] else if (!pending)
        OutlinedButton(onPressed: () => _load(null), child: const Text('Refresh participation roster')),
    ];
    return _List(count: children.length, item: (_, index) => children[index]);
  }
}
