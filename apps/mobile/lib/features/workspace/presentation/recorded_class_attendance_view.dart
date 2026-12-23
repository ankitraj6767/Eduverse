part of 'workspace_screen.dart';

class _RecordedClassAttendanceView extends StatefulWidget {
  const _RecordedClassAttendanceView({super.key, required this.title,
    required this.section, required this.startsOn, required this.endsOn,
    required this.session, required this.load});
  final String title, section;
  final DateTime startsOn, endsOn;
  final WorkspaceSession session;
  final Future<List<RecordedClassAttendanceDay>> Function(
      String from, String to, CancelToken cancel) load;

  @override
  State<_RecordedClassAttendanceView> createState() =>
      _RecordedClassAttendanceViewState();
}

class _RecordedClassAttendanceViewState extends State<_RecordedClassAttendanceView> {
  late final _session = widget.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  final _from = TextEditingController(), _to = TextEditingController();
  CancelToken? _pending;
  List<RecordedClassAttendanceDay>? _rows;
  String? _error;
  bool get _current => mounted && identical(widget.session, _session) &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      _session.generation == _generation && _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_privacyChanged);
  }

  void _privacyChanged() {
    if (mounted && !_current) {
      setState(() {
        _pending?.cancel();
        _pending = null;
        _rows = null;
        _error = null;
        _from.clear();
        _to.clear();
      });
    }
  }

  @override
  void dispose() {
    _session.removeListener(_privacyChanged);
    _pending?.cancel();
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    if (!_current || _pending != null) return;
    final from = _from.text, to = _to.text;
    final range = recordedClassAttendanceRange(from, to, widget.startsOn, widget.endsOn);
    if (range == null) {
      setState(() {
        _rows = null;
        _error = 'Enter 1–31 valid school dates within this academic year.';
      });
      return;
    }
    final cancel = CancelToken();
    FocusScope.of(context).unfocus();
    setState(() {
      _pending = cancel;
      _rows = null;
      _error = null;
    });
    try {
      final rows = await widget.load(from, to, cancel);
      if (!_current || !identical(_pending, cancel) || cancel.isCancelled) return;
      setState(() {
        _pending = null;
        _rows = rows;
      });
    } catch (_) {
      if (!_current || !identical(_pending, cancel)) return;
      setState(() {
        _pending = null;
        _error = 'The exact historical summary could not be verified. Check the selected past dates and current access.';
      });
    }
  }

  Widget _dateField(TextEditingController controller, String label) => TextField(
    controller: controller, enabled: _pending == null, maxLength: 10,
    keyboardType: TextInputType.datetime, autocorrect: false,
    enableSuggestions: false, decoration: InputDecoration(labelText: label,
        hintText: 'YYYY-MM-DD'),
    onChanged: (_) => setState(() {
      _rows = null;
      _error = null;
    }));

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final rows = _rows;
    return ListView(padding: const EdgeInsets.all(16), children: [
      _Heading('Recorded class attendance summary', '${widget.title} · Section: ${widget.section}'),
      Text('Choose 1–31 past school-local dates within ${_labelDateRange(context, widget.startsOn, widget.endsOn)}. Today and future dates are not available.'),
      const Text('Counts are stored marks only, not a roster or attendance rate. Unrecorded days are not absences.'),
      _dateField(_from, 'From school date'),
      _dateField(_to, 'To school date'),
      FilledButton(onPressed: _pending == null ? _check : null,
        child: const Text('Check recorded attendance summary')),
      if (_pending != null) const LinearProgressIndicator(semanticsLabel: 'Checking recorded class attendance summary'),
      if (_error != null) Semantics(liveRegion: true, child: Text(_error!)),
      if (rows != null)
        Semantics(liveRegion: true, child: Text(rows.isEmpty
          ? 'No stored marks were returned for these dates.'
          : 'Recorded attendance summary ready. Only stored dates are shown.')),
      if (rows != null)
        for (final row in rows)
          Card(child: ListTile(title: Text(MaterialLocalizations.of(context).formatFullDate(row.day)),
            subtitle: Text('Recorded marks: ${row.recorded}\nPresent: ${row.present}\nAbsent: ${row.absent}\nLate: ${row.lateCount}\nExcused: ${row.excused}'))),
    ]);
  }
}
