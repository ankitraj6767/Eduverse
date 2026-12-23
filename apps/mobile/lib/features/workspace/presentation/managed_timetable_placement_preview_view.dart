part of 'workspace_screen.dart';

class _ManagedPlacementPreviewView extends StatefulWidget {
  const _ManagedPlacementPreviewView({
    super.key, required this.school, required this.runtime,
    required this.term, required this.onBack, this.openReviewedCreation,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ManagedTimetableTerm term;
  final VoidCallback onBack;
  /// Only supplied from the separate creation entry, never from preview.
  final ValueChanged<ManagedPlacementProposal>? openReviewedCreation;

  @override
  State<_ManagedPlacementPreviewView> createState() => _ManagedPlacementPreviewViewState();
}

class _ManagedPlacementPreviewViewState extends State<_ManagedPlacementPreviewView> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _term = widget.term;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  final _start = TextEditingController();
  final _end = TextEditingController();
  final _room = TextEditingController();
  CancelToken? _request;
  List<ManagedPlacementSubject>? _subjects;
  ManagedPlacementSubject? _subject;
  int? _weekday;
  bool _failed = false, _invalidInput = false;
  ManagedPlacementObservation? _observation;

  bool get _current => mounted && identical(widget.school,_school) &&
      identical(widget.runtime,_runtime) && identical(widget.term,_term) &&
      _school.canReadManagedTimetable && _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended && _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_scopeChanged);
  }
  void _clear() {
    _request?.cancel();
    _request = null;
    _subjects = null;
    _subject = null;
    _weekday = null;
    _start.clear();
    _end.clear();
    _room.clear();
    _failed = false;
    _invalidInput = false;
    _observation = null;
  }
  void _scopeChanged() {
    if (mounted && !_current) setState(_clear);
  }
  @override
  void didUpdateWidget(covariant _ManagedPlacementPreviewView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _clear();
  }
  @override
  void dispose() {
    _session.removeListener(_scopeChanged);
    _clear();
    _start.dispose();
    _end.dispose();
    _room.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_current || _request != null) return;
    final request = CancelToken();
    setState(() { _clear(); _request = request; });
    try {
      final subjects = await _runtime.directory.managedPlacementSubjects(
        _school, _term, cancel: request);
      if (!_current || !identical(_request,request) || request.isCancelled) return;
      setState(() { _request = null; _subjects = subjects; });
    } catch (_) {
      if (!_current || !identical(_request,request)) return;
      setState(() { _clear(); _failed = true; });
    }
  }

  void _changed() {
    if (!_current) return;
    setState(() {
      _request?.cancel();
      _request = null;
      _observation = null;
      _failed = false;
      _invalidInput = false;
    });
  }

  Future<void> _check() async {
    final selected = _subject, weekday = _weekday;
    if (!_current || _request != null || selected == null || weekday == null) return;
    final proposal = ManagedPlacementProposal.review(_term, selected, weekday,
      _start.text, _end.text, _room.text);
    if (proposal == null) {
      setState(() { _invalidInput = true; _observation = null; });
      return;
    }
    FocusScope.of(context).unfocus();
    if (widget.openReviewedCreation case final open?) {
      open(proposal);
      return;
    }
    final request = CancelToken();
    setState(() {
      _request = request; _observation = null; _failed = false; _invalidInput = false;
    });
    try {
      final result = await _runtime.directory.checkManagedPlacement(
        _school, _term, proposal, cancel: request);
      if (!_current || !identical(_request,request) || request.isCancelled) return;
      setState(() { _observation = result; _request = null; });
    } catch (_) {
      if (!_current || !identical(_request,request)) return;
      setState(() { _clear(); _failed = true; });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final selected = _subject, subjects = _subjects,
        busy = _request != null, observation = _observation;
    final creation = widget.openReviewedCreation != null;
    const days = ['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
    Widget clock(TextEditingController controller, String label) => TextField(
      controller: controller, enabled: !busy, maxLength: 5,
      decoration: InputDecoration(labelText: label, hintText: 'HH:mm'),
      autocorrect:false, enableSuggestions:false, onChanged: (_) => _changed(),
    );
    return ListView(padding: const EdgeInsets.all(16), children: [
      OutlinedButton(onPressed: widget.onBack, child: const Text('Return to weekly timetable')),
      _Heading(creation ? 'Choose a proposed period for reviewed creation' : 'Check proposed weekly placement',
        '${_term.yearLabel} · ${_term.classLabel} · Section ${_term.section} · ${_term.label}\n'
        '${_labelDateRange(context,_term.startsOn,_term.endsOn)}'),
      Text(creation
        ? 'Choose one exact proposal. Continuing does not request a native review or create a period. No teacher is selected.'
        : 'Read-only observation using the existing scheduling rules. No teacher is selected or checked for this proposal. No period is reserved or created.'),
      if (busy) const LinearProgressIndicator(semanticsLabel: 'Checking exact timetable placement scope'),
      if (_failed) Semantics(liveRegion:true,
        child: const Text('The exact placement could not be verified. No recorded observation is shown.')),
      if (subjects == null)
        OutlinedButton(onPressed: busy ? null : _load, child: const Text('Load subjects in this selected year'))
      else if (selected == null) ...[
        if (subjects.isEmpty) const Text('No subjects are recorded for this year.'),
        for (final item in subjects)
          ListTile(title: Text('${item.code} · ${item.label}'),
            onTap: busy ? null : () => setState(() { _subject = item; _observation = null; })),
      ] else ...[
        Text('Subject: ${selected.code} · ${selected.label}'),
        OutlinedButton(onPressed: busy ? null : () => setState(() {
          _subject = null; _weekday = null; _start.clear(); _end.clear(); _room.clear();
          _observation = null; _failed = false; _invalidInput = false;
        }), child: const Text('Choose another known subject')),
        const Text('Choose a weekday that occurs within the selected term:'),
        Wrap(spacing:8, runSpacing:8, children:[
          for (var day=1; day<=7; day++)
            if ((day + 7 - _term.startsOn.weekday) % 7 <=
                _term.endsOn.difference(_term.startsOn).inDays)
              OutlinedButton(onPressed: busy ? null : () {
                _changed();
                setState(() => _weekday = day);
              }, child: Text(days[day-1])),
        ]),
        Text(_weekday == null ? 'No weekday selected' : 'Selected weekday: ${days[_weekday!-1]}'),
        clock(_start, 'Start school-local time'),
        clock(_end, 'End school-local time'),
        TextField(controller:_room, enabled:!busy, maxLength:100,
          decoration: const InputDecoration(labelText:'Room (optional)'),
          autocorrect:false, enableSuggestions:false, onChanged: (_) => _changed()),
        if (_invalidInput) Semantics(liveRegion:true,
          child: const Text('Choose a weekday, enter valid same-day school-local times and a valid optional room.')),
        FilledButton(onPressed: busy || _weekday == null ? null : _check,
          child: Text(creation ? 'Continue to reviewed creation' : 'Check exact proposed placement')),
        if (observation != null)
          Semantics(liveRegion:true, child: Text(
            observation == ManagedPlacementObservation.clash
              ? 'A clash was recorded for this exact proposal. No conflicting record or cause is shown.'
              : 'No recorded clash was found at this check. This is not an availability guarantee or reservation.')),
        if (!creation) const Text('Changing any proposal field clears the previous observation.'),
      ],
    ]);
  }
}
