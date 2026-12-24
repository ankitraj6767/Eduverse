part of 'workspace_screen.dart';

class _ManagedTimetableView extends StatefulWidget {
  const _ManagedTimetableView({
    super.key, required this.school, required this.runtime, required this.onBack,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_ManagedTimetableView> createState() => _ManagedTimetableViewState();
}

class _ManagedTimetableViewState extends State<_ManagedTimetableView> {
  bool _started = false;
  bool _preview = false;
  bool _creation = false;
  AccessLease? _copyLease;
  VoidCallback? _copyCleanup;
  ManagedPlacementProposal? _creationProposal;
  int? _creationGeneration, _creationEpoch;
  WorkspaceSession? _observedSession;

  @override
  void initState() {
    super.initState();
    _listenToSession();
  }

  void _listenToSession() {
    _observedSession?.removeListener(_creationScopeChanged);
    _observedSession = widget.runtime.session;
    _observedSession?.addListener(_creationScopeChanged);
  }

  void _clearCreation() {
    _creation = false;
    _creationProposal = null;
    _creationGeneration = null;
    _creationEpoch = null;
  }

  void _clearCopy({bool resetScope = false}) {
    final unregister = _copyCleanup;
    _copyCleanup = null;
    unregister?.call();
    _copyLease = null;
    if (resetScope) {
      _term = null; _course = null; _year = null;
    }
  }

  Future<void> _openCopy(ManagedTimetableTerm source, SchoolMembership school, WorkspaceRuntime runtime) async {
    final session = runtime.session;
    final generation = session.generation, epoch = session.protectedReadEpoch;
    bool current() => mounted && identical(_term, source) && identical(widget.school, school) &&
        identical(widget.runtime, runtime) && !_preview && !_creation && _copyLease == null &&
        school.canReadManagedTimetable && session.phase == SessionPhase.signedIn && !session.protectedReadsSuspended &&
        session.generation == generation && session.protectedReadEpoch == epoch;
    if (!current()) return;
    try {
      final lease = await session.access();
      if (!current() || !session.isCurrentBearer(lease)) return;
      final unregister = session.registerAccessCleanup(lease, () {
        if (mounted && identical(_copyLease, lease)) {
          setState(() => _clearCopy(resetScope: true));
        }
      });
      setState(() { _copyCleanup = unregister; _copyLease = lease; });
    } on NoWorkspaceSession {
      // No copy review opens on a changed or expired lease.
    }
  }

  void _creationScopeChanged() {
    final session = widget.runtime.session;
    final copyLease = _copyLease;
    if (mounted && copyLease != null && !session.isCurrentBearer(copyLease)) {
      setState(() => _clearCopy(resetScope: true));
    }
    if (mounted && _creation && (session.phase != SessionPhase.signedIn ||
        session.protectedReadsSuspended || session.generation != _creationGeneration ||
        session.protectedReadEpoch != _creationEpoch)) {
      setState(_clearCreation);
    }
  }

  @override
  void dispose() {
    _observedSession?.removeListener(_creationScopeChanged);
    _clearCreation();
    _clearCopy();
    super.dispose();
  }
  AcademicYear? _year;
  AcademicClass? _course;
  ManagedTimetableTerm? _term;

  @override
  void didUpdateWidget(covariant _ManagedTimetableView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.school, oldWidget.school) ||
        !identical(widget.runtime, oldWidget.runtime)) {
      _started = false;
      _preview = false;
      _clearCreation();
      _clearCopy();
      _listenToSession();
      _year = null;
      _course = null;
      _term = null;
    }
  }

  void _back() {
    if (!_started) {
      widget.onBack();
    } else {
      setState(() {
        if (_copyLease != null) {
          _clearCopy();
        } else if (_creation) {
          _clearCreation();
        } else if (_preview) {
          _preview = false;
        } else if (_term != null) {
          _term = null;
        } else if (_course != null) {
          _course = null;
        } else if (_year != null) {
          _year = null;
        } else {
          _started = false;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school, runtime = widget.runtime;
    final session = runtime.session;
    if (!school.canReadManagedTimetable || session.phase != SessionPhase.signedIn ||
        session.protectedReadsSuspended) {
      return const SizedBox.shrink();
    }
    final back = OutlinedButton(onPressed: _back, child: const Text('Back'));
    if (!_started) {
      return _List(count: 4, item: (_, i) => switch (i) {
        0 => _Heading('Manage school timetable', school.displayName),
        1 => const Text('Read stored weekly periods in a chosen academic year, class and term. Local school times; no evidence of actual class delivery.'),
        2 => FilledButton(onPressed: () => setState(() => _started = true),
          child: const Text('Choose timetable academic year')),
        _ => back,
      });
    }
    final year = _year, course = _course, term = _term;
    final scope = (school, runtime, session.generation, session.protectedReadEpoch);
    if (year == null) {
      return _AcademicBrowse<AcademicYear>(
        key: ValueKey(('managed-timetable-years', scope)),
        title: 'Choose timetable year', subtitle: school.displayName,
        empty: 'No academic years are recorded.',
        load: (cancel) => runtime.directory.managedTimetableYears(school, cancel: cancel),
        signOut: session.signOut, headerAction: back,
        row: (_, item) => ListTile(title: Text(item.label),
          subtitle: Text(_labelDateRange(context, item.startsOn, item.endsOn)),
          onTap: () => setState(() => _year = item)),
      );
    }
    if (course == null) {
      return _AcademicBrowse<AcademicClass>(
        key: ValueKey(('managed-timetable-classes', scope, year)),
        title: 'Choose timetable class', subtitle: year.label,
        empty: 'No classes are recorded for this academic year.',
        load: (cancel) => runtime.directory.managedTimetableClasses(school, year, cancel: cancel),
        signOut: session.signOut, headerAction: back,
        row: (_, item) => ListTile(title: Text(item.label),
          subtitle: Text('Section ${item.section}'),
          onTap: () => setState(() => _course = item)),
      );
    }
    if (term == null) {
      return _AcademicBrowse<ManagedTimetableTerm>(
        key: ValueKey(('managed-timetable-terms', scope, year, course)),
        title: 'Choose timetable term', subtitle: '${course.label} · Section ${course.section} · ${year.label}',
        empty: 'No timetable terms are recorded for this class.',
        load: (cancel) => runtime.directory.managedTimetableTerms(school, year, course, cancel: cancel),
        signOut: session.signOut, headerAction: back,
        row: (_, item) => ListTile(title: Text(item.label),
          subtitle: Text(_labelDateRange(context, item.startsOn, item.endsOn)),
          onTap: () => setState(() => _term = item)),
      );
    }
    final copyLease = _copyLease;
    if (copyLease != null && session.isCurrentBearer(copyLease)) {
      return _ReviewedTimetableCopyView(
        key: ValueKey(('reviewed-timetable-copy', scope, term, copyLease)),
        school: school, runtime: runtime, source: term, lease: copyLease, onBack: _back,
      );
    }
    if (_creation && _creationGeneration == session.generation &&
        _creationEpoch == session.protectedReadEpoch && school.permissions.contains('academics.read')) {
      final proposal = _creationProposal;
      if (proposal != null) {
        return _ReviewedManualPeriodView(
          key: ValueKey(('reviewed-manual-period', scope, term, proposal)),
          school: school, runtime: runtime, term: term, proposal: proposal,
          onBack: _back,
        );
      }
      return _ManagedPlacementPreviewView(
        key: ValueKey(('choose-manual-period', scope, term)),
        school: school, runtime: runtime, term: term, onBack: _back,
        openReviewedCreation: (selected) {
          if (mounted && _creation && identical(_term,term) &&
              identical(widget.school,school) && identical(widget.runtime,runtime) &&
              session.phase == SessionPhase.signedIn && !session.protectedReadsSuspended &&
              session.generation == _creationGeneration && session.protectedReadEpoch == _creationEpoch) {
            setState(() => _creationProposal = selected);
          }
        },
      );
    }
    if (_preview) {
      return _ManagedPlacementPreviewView(
        key: ValueKey(('managed-placement-preview', scope, term)),
        school: school,
        runtime: runtime,
        term: term,
        onBack: _back,
      );
    }
    const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    return _AcademicBrowse<ManagedTimetablePeriod>(
      key: ValueKey(('managed-timetable-periods', scope, year, course, term)),
      title: 'Recorded weekly timetable',
      subtitle: '${course.label} · Section ${course.section} · ${year.label} · ${term.label}\n'
        '${_labelDateRange(context, term.startsOn, term.endsOn)} · school-local times\n'
        'Stored recurring periods only; not evidence of delivered classes.',
      empty: 'No weekly periods are recorded for this term.',
      load: (cancel) => runtime.directory.managedTimetablePeriods(school, term, cancel: cancel),
      signOut: session.signOut,
      headerAction: Wrap(spacing: 8, runSpacing: 8, children: [
        back,
        OutlinedButton(onPressed: () {
          if (mounted && identical(_term, term) &&
              identical(widget.school, school) && identical(widget.runtime, runtime) &&
              school.canReadManagedTimetable && session.phase == SessionPhase.signedIn &&
              !session.protectedReadsSuspended) {
            setState(() => _preview = true);
          }
        }, child: const Text('Check proposed weekly placement')),
        OutlinedButton(onPressed: () => unawaited(_openCopy(term, school, runtime)),
          child: const Text('Review copy to another term')),
        if (school.permissions.contains('academics.read'))
          OutlinedButton(onPressed: () {
            if (mounted && identical(_term,term) && identical(widget.school,school) &&
                identical(widget.runtime,runtime) && school.canReadManagedTimetable &&
                school.permissions.contains('academics.read') && session.phase == SessionPhase.signedIn &&
                !session.protectedReadsSuspended) {
              setState(() {
                _clearCreation();
                _preview = false;
                _creation = true;
                _creationGeneration = session.generation;
                _creationEpoch = session.protectedReadEpoch;
              });
            }
          }, child: const Text('Review creation of a recurring period')),
      ]),
      refreshLabel: 'Refresh this timetable',
      row: (_, item) => Card(child: ListTile(
        title: Text('${item.subjectCode} · ${item.subjectLabel}'),
        subtitle: Text('${days[item.weekday - 1]} · ${item.startsAt} to ${item.endsAt}\nRoom: ${item.room ?? 'Not set'}'),
      )),
    );
  }
}
