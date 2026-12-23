import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/workspace_session.dart';
import '../data/learner_day_timetable_wire.dart';
import '../data/school_directory.dart';
import '../data/workspace_providers.dart';

/// Only place this button in an already verified own learner view. The fresh
/// check on tap prevents a stale roster view from opening a new learner tool.
class LearnerDayTimetableEntry extends StatefulWidget {
  const LearnerDayTimetableEntry({
    required this.school,
    required this.runtime,
    required this.open,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback open;

  @override
  State<LearnerDayTimetableEntry> createState() =>
      _LearnerDayTimetableEntryState();
}

class _LearnerDayTimetableEntryState extends State<LearnerDayTimetableEntry> {
  CancelToken? _checking;
  bool _unavailable = false;

  Future<void> _proveAndOpen() async {
    if (_checking != null) return;
    final runtime = widget.runtime;
    final school = widget.school;
    final session = runtime.session;
    final account = session.generation;
    final epoch = session.protectedReadEpoch;
    final attempt = CancelToken();
    setState(() {
      _checking = attempt;
      _unavailable = false;
    });
    bool attached() => mounted && identical(_checking, attempt);
    bool current() =>
        attached() &&
        !attempt.isCancelled &&
        identical(widget.runtime, runtime) &&
        identical(widget.school, school) &&
        session.phase == SessionPhase.signedIn &&
        !session.protectedReadsSuspended &&
        session.generation == account &&
        session.protectedReadEpoch == epoch;
    try {
      await runtime.directory.proveLearnerDayTimetableAccess(
        school,
        cancel: attempt,
      );
      if (!attached()) return;
      final verified = current();
      setState(() {
        _checking = null;
        _unavailable = !verified;
      });
      if (verified) widget.open();
    } catch (_) {
      if (!attached()) return;
      setState(() {
        _checking = null;
        _unavailable = true;
      });
    }
  }

  @override
  void didUpdateWidget(covariant LearnerDayTimetableEntry oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.runtime, oldWidget.runtime) ||
        !identical(widget.school, oldWidget.school)) {
      _checking?.cancel();
      _checking = null;
      _unavailable = false;
    }
  }

  @override
  void dispose() {
    _checking?.cancel();
    _checking = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      OutlinedButton(
        onPressed: _checking == null ? _proveAndOpen : null,
        child: const Text('Open my regular periods'),
      ),
      if (_unavailable) const Text('Learner access could not be verified.'),
    ],
  );
}

/// Entry for the learner's own area only. Navigation should preserve the
/// parent-selected school. The native and directory checks remain mandatory.
class LearnerDayTimetableView extends StatefulWidget {
  const LearnerDayTimetableView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<LearnerDayTimetableView> createState() =>
      _LearnerDayTimetableViewState();
}

class _LearnerDayTimetableViewState extends State<LearnerDayTimetableView>
    with WidgetsBindingObserver {
  final _date = TextEditingController();
  CancelToken? _active;
  LearnerRecordedDay? _recorded;
  String? _validation;
  bool _unavailable = false;
  bool _todayAttempt = false;
  late int _account;
  late int _epoch;

  WorkspaceSession get _session => widget.runtime.session;
  bool get _sessionCurrent =>
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _account &&
      _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _captureScope();
    _session.addListener(_sessionChanged);
    WidgetsBinding.instance.addObserver(this);
  }

  void _captureScope() {
    _account = _session.generation;
    _epoch = _session.protectedReadEpoch;
  }

  @override
  void didUpdateWidget(covariant LearnerDayTimetableView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newRuntime = !identical(oldWidget.runtime, widget.runtime);
    final newSchool = oldWidget.school.id != widget.school.id;
    if (newRuntime || !identical(oldWidget.school, widget.school)) {
      if (newRuntime) {
        oldWidget.runtime.session.removeListener(_sessionChanged);
        _session.addListener(_sessionChanged);
      }
      final hadRead = _active != null || _recorded != null || _unavailable;
      _reset();
      if (newSchool || newRuntime) _date.clear();
      _unavailable = !newSchool && !newRuntime && hadRead;
      _validation = null;
      _captureScope();
    }
  }

  void _sessionChanged() {
    if (!mounted || _sessionCurrent) return;
    setState(() {
      final hadRead = _recorded != null || _active != null || _unavailable;
      _reset();
      _captureScope();
      _unavailable = hadRead;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    if (state == AppLifecycleState.resumed) {
      // Deliberately no background or resume fetch. Re-entry needs another tap.
      _sessionChanged();
      return;
    }
    if (_active == null && _recorded == null) return;
    setState(() {
      _reset();
      _unavailable = true;
    });
  }

  void _reset() {
    _active?.cancel();
    _active = null;
    _recorded = null;
    _todayAttempt = false;
  }

  Future<void> _check({bool today = false}) async {
    if (_active != null) return;
    final on = _date.text;
    if (!today && !isCanonicalLearnerTimetableDay(on)) {
      setState(() {
        _reset();
        _unavailable = false;
        _validation = 'Enter a real date as YYYY-MM-DD.';
      });
      return;
    }
    if (!_sessionCurrent) {
      setState(() {
        _reset();
        _captureScope();
        _unavailable = true;
        _validation = null;
      });
      return;
    }

    final runtime = widget.runtime;
    final school = widget.school;
    final account = _account;
    final epoch = _epoch;
    final cancel = CancelToken();
    setState(() {
      _reset();
      _active = cancel;
      _todayAttempt = today;
      if (today) _date.clear();
      _unavailable = false;
      _validation = null;
    });
    bool inFlight() => mounted && identical(_active, cancel);
    try {
      final reply = today
          ? await runtime.directory.learnerRecordedRegularPeriodsToday(school,cancel:cancel)
          : await runtime.directory.learnerRecordedRegularPeriods(
              school,on,cancel:cancel);
      if (!inFlight()) return;
      final usable =
          !cancel.isCancelled &&
          identical(widget.runtime, runtime) &&
          identical(widget.school,school) &&
          (today || _date.text == on) &&
          _sessionCurrent &&
          _account == account &&
          _epoch == epoch &&
          reply != null &&
          reply.schoolId == school.id &&
          (today ? isCanonicalLearnerTimetableDay(reply.on) : reply.on == on);
      setState(() {
        _active = null;
        _recorded = usable ? reply : null;
        _unavailable = !usable;
      });
    } catch (_) {
      if (!inFlight()) return;
      setState(() {
        _active = null;
        _recorded = null;
        _unavailable = true;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _session.removeListener(_sessionChanged);
    _reset();
    _date.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final recorded = _sessionCurrent ? _recorded : null;
    final displayUnavailable =
        _unavailable || (_recorded != null && recorded == null);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'My recorded regular periods',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        Text(widget.school.displayName),
        const SizedBox(height: 12),
        const Text(
          'Choose a school date. This shows recorded regular periods only '
          'and does not confirm changes to the schedule or a complete day. '
          'Today uses the current school date at check, not the device date.',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _date,
          key: const Key('learner-recorded-periods-date'),
          decoration: InputDecoration(
            labelText: 'School date (YYYY-MM-DD)',
            errorText: _validation,
          ),
          onChanged: (_) => setState(() {
            _reset();
            _validation = null;
            _unavailable = false;
          }),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Wrap(
            spacing:8,runSpacing:8,
            children:[
              FilledButton(
                onPressed: _active == null ? () => _check() : null,
                child: const Text('Check recorded periods'),
              ),
              OutlinedButton(
                onPressed: _active == null ? () => _check(today:true) : null,
                child: const Text("Check today's recorded periods"),
              ),
            ],
          ),
        ),
        if (_active != null)
          const LinearProgressIndicator(
            semanticsLabel: 'Checking recorded periods',
          ),
        if (displayUnavailable)
          Text(_todayAttempt
            ? "Today's recorded periods are unavailable. This does not mean there were no recorded periods."
            : 'Recorded periods are unavailable for this date. '
                'This does not mean there were no recorded periods.'),
        if (recorded != null) ...[
          const SizedBox(height: 12),
          Text(_todayAttempt
            ? 'School today at check: ${recorded.on}'
            : 'Recorded regular periods for ${recorded.on}'),
          if (recorded.regularPeriods.isEmpty)
            const Text('No recorded regular periods for this date.'),
          for (final period in recorded.regularPeriods)
            Card(
              child: ListTile(
                title: Text(period.subjectLabel),
                subtitle: Text(
                  '${period.subjectCode} · ${period.startsAt} to ${period.endsAt}',
                ),
              ),
            ),
        ],
      ],
    );
  }
}
