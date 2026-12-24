part of 'workspace_screen.dart';

/// Read-only, in-memory pager shared by the school directory and class rosters.
/// Its parent keys it by the entire scope and removes it when the session ends.
class _PagedStudents extends StatefulWidget {
  const _PagedStudents({
    required this.title,
    required this.subtitle,
    required this.empty,
    required this.signOut,
    required this.load,
    required this.unavailableTitle,
    this.openPlacement,
    this.openRecognition,
    this.canOpenNameCorrection,
    this.openNameCorrection,
    this.loadTransport,
    super.key,
  });

  final String title;
  final String subtitle;
  final String empty;
  final String unavailableTitle;
  final ValueChanged<StudentPlacementLink>? openPlacement;
  final ValueChanged<StaffRecognitionStudent>? openRecognition;
  final bool Function(StudentSummary)? canOpenNameCorrection;
  final ValueChanged<StudentSummary>? openNameCorrection;
  final Future<StaffTransportAssignment> Function(
    StaffTransportLearner learner,
    CancelToken cancel,
  )?
  loadTransport;
  final VoidCallback signOut;
  final Future<StudentPage> Function(String? after, CancelToken cancel) load;

  @override
  State<_PagedStudents> createState() => _PagedStudentsState();
}

class _PagedStudentsState extends State<_PagedStudents> {
  final _students = <StudentSummary>[];
  final _ids = <String>{};
  final _numbers = <String>{};
  String? _cursor;
  CancelToken? _request;
  Object? _error;
  StaffTransportLearner? _transportSelection;
  CancelToken? _transportRequest;
  StaffTransportAssignment? _assignment;
  Object? _transportError;

  void _forgetTransport() {
    _transportRequest?.cancel();
    _transportRequest = null;
    _transportSelection = null;
    _assignment = null;
    _transportError = null;
  }

  Future<void> _readTransport(StaffTransportLearner learner) async {
    final load = widget.loadTransport;
    if (load == null) return;
    final cancel = CancelToken();
    setState(() {
      _forgetTransport();
      _transportSelection = learner;
      _transportRequest = cancel;
    });
    bool current() =>
        mounted &&
        identical(_transportRequest, cancel) &&
        identical(_transportSelection, learner) &&
        !cancel.isCancelled;
    try {
      final assignment = await load(learner, cancel);
      if (!current()) return;
      setState(() {
        _transportRequest = null;
        _assignment = assignment;
      });
    } catch (error) {
      if (!current()) return;
      setState(() {
        _transportRequest = null;
        _transportError = error;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _request?.cancel();
    _clear();
    super.dispose();
  }

  void _clear() {
    _students.clear();
    _ids.clear();
    _numbers.clear();
    _cursor = null;
    _forgetTransport();
  }

  Future<void> _load() async {
    if (_request != null) return;
    final request = CancelToken();
    setState(() {
      _forgetTransport();
      _request = request;
      _error = null;
    });
    try {
      final page = await widget.load(_cursor, request);
      if (!mounted || request.isCancelled) return;
      if (page.students.any(
        (student) =>
            _ids.contains(student.id) || _numbers.contains(student.number),
      )) {
        throw const DirectoryFailure(DirectoryFailureKind.invalidResponse);
      }
      setState(() {
        _students.addAll(page.students);
        _ids.addAll(page.students.map((student) => student.id));
        _numbers.addAll(page.students.map((student) => student.number));
        _cursor = page.next;
        _request = null;
      });
    } catch (error) {
      if (!mounted || request.isCancelled) return;
      setState(() {
        if (error is DirectoryFailure &&
            (error.kind == DirectoryFailureKind.signInRequired ||
                error.kind == DirectoryFailureKind.forbidden)) {
          _clear();
        }
        _error = error;
        _request = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_students.isEmpty) {
      if (_request != null) return const _Busy();
      if (_error != null) {
        return Semantics(
          liveRegion: true,
          child: _ErrorNotice(
            _error,
            retry: _load,
            signOut: widget.signOut,
            unavailableTitle: widget.unavailableTitle,
          ),
        );
      }
    }
    return _List(
      count: _students.length + 2,
      item: (_, i) {
        if (i == 0) return _Heading(widget.title, widget.subtitle);
        if (i <= _students.length) {
          final student = _students[i - 1];
          final place = student.placement;
          final open = widget.openPlacement;
          final hasHistory = place != null && open != null;
          final tile = ListTile(
            leading: const Icon(Icons.person_outline),
            title: Text(student.displayName),
            subtitle: Text(
              'Student number: ${student.number}'
              '${hasHistory ? '\nView placement history' : ''}',
            ),
            onTap: hasHistory ? () => open(place) : null,
            trailing: hasHistory ? const Icon(Icons.chevron_right) : null,
          );
          final learner = student.transportLearner;
          final loadTransport = widget.loadTransport;
          final recognition = student.recognitionStudent;
          final openRecognition = widget.openRecognition;
          final hasTransport = learner != null && loadTransport != null;
          final hasRecognition = recognition != null && openRecognition != null;
          final openNameCorrection = widget.openNameCorrection;
          final hasNameCorrection = openNameCorrection != null && widget.canOpenNameCorrection?.call(student) == true;
          if (!hasTransport && !hasRecognition && !hasNameCorrection) return Card(child: tile);
          final selected = hasTransport && identical(_transportSelection, learner);
          return Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                tile,
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (hasNameCorrection)
                        Semantics(
                          label: student.displayName,
                          child: OutlinedButton(
                            onPressed: () => openNameCorrection(student),
                            child: const Text('Review display-name correction'),
                          ),
                        ),
                      if (hasRecognition)
                        Semantics(
                          label: student.displayName,
                          child: OutlinedButton(
                            onPressed: () => openRecognition(recognition),
                            child: const Text('View recorded recognition'),
                          ),
                        ),
                      if (hasTransport)
                        OutlinedButton(
                          onPressed: selected
                              ? () => setState(_forgetTransport)
                              : () => _readTransport(learner),
                          child: Text(
                            selected
                                ? 'Close transport assignment'
                                : 'View transport assignment',
                          ),
                        ),
                      if (hasTransport && selected)
                        _transportPanel(context, learner),
                    ],
                  ),
                ),
              ],
            ),
          );
        }
        if (_students.isEmpty) {
          return Semantics(liveRegion: true, child: Text(widget.empty));
        }
        if (_request != null) return const _Busy();
        if (_cursor == null && _error == null) return const SizedBox.shrink();
        return Center(
          child: Column(
            children: [
              if (_error != null)
                Semantics(
                  liveRegion: true,
                  child: const Text('More students could not be loaded.'),
                ),
              OutlinedButton(
                onPressed: _load,
                child: Text(
                  _error == null ? 'Load more students' : 'Retry next page',
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _transportPanel(BuildContext context, StaffTransportLearner learner) {
    final assignment = _assignment;
    final error = _transportError;
    final denied =
        error is DirectoryFailure &&
        (error.kind == DirectoryFailureKind.forbidden ||
            error.kind == DirectoryFailureKind.signInRequired);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        if (_transportRequest != null)
          Semantics(
            liveRegion: true,
            child: const Text('Checking this learner’s transport assignment'),
          )
        else if (assignment != null) ...[
          Semantics(
            header: true,
            child: const Text('Transport assignment on record'),
          ),
          Text('Route: ${assignment.routeLabel}'),
          Text('Stop: ${assignment.stopLabel}'),
          if (assignment.pickup case final time?) Text('Pickup: $time'),
          if (assignment.dropOff case final time?) Text('Drop-off: $time'),
          Text('School time: ${assignment.timezone}'),
          Text(
            'Assigned on: ${MaterialLocalizations.of(context).formatFullDate(assignment.assignedOn)}',
          ),
          const Text('This does not confirm live transport service.'),
          OutlinedButton(
            onPressed: () => _readTransport(learner),
            child: const Text('Refresh assignment'),
          ),
        ] else ...[
          Semantics(
            liveRegion: true,
            child: Text(
              denied
                  ? 'Transport assignment access is no longer available.'
                  : 'This learner’s transport assignment could not be verified.',
            ),
          ),
          if (!denied)
            OutlinedButton(
              onPressed: () => _readTransport(learner),
              child: const Text('Try assignment again'),
            ),
        ],
      ],
    );
  }
}
