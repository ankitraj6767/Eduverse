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

  void _clearRecording() {
    _operation?.cancel();
    _operation = null;
    _review = null;
    _notice = null;
    _confirmed = null;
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
