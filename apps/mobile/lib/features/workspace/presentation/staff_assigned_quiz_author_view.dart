part of 'workspace_screen.dart';

// A deliberate, read-only author surface. No paper or answer-key request is
// made by opening the selected course or listing its quiz records.
class _AssignedQuizAuthorView extends StatefulWidget {
  const _AssignedQuizAuthorView({
    super.key,
    required this.school,
    required this.runtime,
    required this.course,
    required this.lease,
    required this.onBack,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StaffAssignedCourse course;
  final AccessLease lease;
  final VoidCallback onBack;

  @override
  State<_AssignedQuizAuthorView> createState() => _AssignedQuizAuthorViewState();
}

class _AssignedQuizAuthorViewState extends State<_AssignedQuizAuthorView> {
  late final SchoolMembership _school;
  late final WorkspaceRuntime _runtime;
  late final StaffAssignedCourse _course;
  late final AccessLease _lease;
  WorkspaceSession get _session => _runtime.session;
  CancelToken? _pending;
  StaffQuizAuthorPage? _page;
  StaffQuizAuthorPaper? _paper;
  VoidCallback? _unregister;
  Timer? _expiryCheck;
  bool _closed = false;
  bool _failed = false;
  bool _point = false;

  bool get _current => mounted && !_closed &&
      identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) &&
      identical(widget.course, _course) &&
      identical(widget.lease, _lease) &&
      _school.canReadAssignedQuizAuthorPaper &&
      _session.isCurrentBearer(_lease);

  @override
  void initState() {
    super.initState();
    _school = widget.school;
    _runtime = widget.runtime;
    _course = widget.course;
    _lease = widget.lease;
    try {
      _unregister = _session.registerAccessCleanup(_lease, _invalidate);
      // Expiry may occur without a session notification; do not wait for the
      // next tap to remove an already visible private answer key.
      _expiryCheck = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!_current) _invalidate();
      });
    } on NoWorkspaceSession {
      _closed = true;
    }
  }

  @override
  void didUpdateWidget(covariant _AssignedQuizAuthorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _invalidate();
  }

  void _dropOwned() {
    _pending?.cancel();
    _pending = null;
    _paper?.dispose();
    _paper = null;
    _page?.dispose();
    _page = null;
    _point = false;
  }

  void _invalidate() {
    if (_closed) return;
    _closed = true;
    _expiryCheck?.cancel();
    _expiryCheck = null;
    _dropOwned();
    _unregister?.call();
    _unregister = null;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _closed = true;
    _expiryCheck?.cancel();
    _unregister?.call();
    _dropOwned();
    super.dispose();
  }

  bool _accept(CancelToken request) => _current &&
      identical(_pending, request) && !request.isCancelled;

  Future<void> _list({bool next = false}) async {
    if (!_current || _pending != null) return;
    final previous = _page;
    if (next && !(previous?.hasNext ?? false)) return;
    final request = CancelToken();
    setState(() {
      _paper?.dispose();
      _paper = null;
      _point = false;
      _failed = false;
      _pending = request;
      if (!next) {
        previous?.dispose();
        _page = null;
      }
    });
    StaffQuizAuthorPage? loaded;
    try {
      loaded = await _runtime.directory.assignedQuizAuthorPage(
        _school, _course, after: next ? previous : null, cancel: request);
    } on DirectoryFailure {
      // No empty-list claim or stale metadata after an unverified request.
    }
    if (!_accept(request)) {
      loaded?.dispose();
      return;
    }
    previous?.dispose();
    setState(() {
      _page = loaded;
      _pending = null;
      _failed = loaded == null;
    });
  }

  Future<void> _open(StaffQuizAuthorSelection selection) async {
    if (!_current || _pending != null ||
        !(_page?.isCurrent ?? false) || !selection.canOpenPaper) {
      return;
    }
    final request = CancelToken();
    setState(() {
      _paper?.dispose();
      _paper = null;
      _point = true;
      _pending = request;
      _failed = false;
    });
    StaffQuizAuthorPaper? loaded;
    try {
      loaded = await _runtime.directory.checkAssignedQuizAuthorPaper(
        _school, _course, selection, cancel: request);
    } on DirectoryFailure {
      // Do not show even a partial paper when live authorization is uncertain.
    }
    if (!_accept(request)) {
      loaded?.dispose();
      return;
    }
    setState(() {
      _paper = loaded;
      _pending = null;
      _failed = loaded == null;
      if (_failed) {
        _page?.dispose();
        _page = null;
        _point = false;
      }
    });
  }

  void _backToList() {
    if (!mounted) return;
    // A paper is not a navigation cache. Return to a deliberate fresh list.
    setState(() {
      _dropOwned();
      _failed = false;
    });
  }

  void _leave() {
    _dropOwned();
    widget.onBack();
  }

  static String _stateName(StaffQuizAuthorState? state) => switch (state) {
    StaffQuizAuthorState.draft => 'Draft',
    StaffQuizAuthorState.published => 'Published',
    StaffQuizAuthorState.archived => 'Archived',
    null => 'Unverified',
  };

  @override
  Widget build(BuildContext context) {
    if (!_current) {
      return ListView(children: [
        const Text('The private quiz author scope is no longer current.'),
        TextButton(onPressed: _leave, child: const Text('Return to class courses')),
      ]);
    }
    final page = _page;
    final paper = _paper;
    final children = <Widget>[
      const _Heading('Private quiz author review',
        'Assigned course · Read-only · Author access only'),
      const Text('Quiz papers and answer keys are private. This review does not change quizzes or release answers to learners.'),
      if (_pending != null)
        const LinearProgressIndicator(semanticsLabel: 'Checking private quiz author records'),
      if (_failed)
        const Text('The private quiz author record could not be verified.'),
      if (_pending == null && _point && paper != null && paper.isCurrent) ...[
        _Heading('Private quiz answer key',
          '${paper.title ?? ''} · ${_stateName(paper.state)}'),
        if (paper.questions.isEmpty) const Text('No questions in this verified draft.'),
        for (final question in paper.questions)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Question ${question.position}: ${question.prompt ?? ''}'),
                  for (var i = 0; i < (question.choiceCount ?? 0); i++)
                    Text('${question.choiceAt(i) ?? ''}${question.correctIndex == i ? ' · Correct answer' : ''}'),
                ],
              ),
            ),
          ),
        TextButton(onPressed: _backToList, child: const Text('Back to private quiz list')),
      ] else if (_pending == null && !_point) ...[
        OutlinedButton(
          onPressed: () => _list(),
          child: Text(page == null ? 'Load private author quizzes' : 'Reload private author quizzes'),
        ),
        if (page != null && page.isCurrent) ...[
          if (page.rows.isEmpty) const Text('No quizzes on this verified author page.'),
          for (final selected in page.rows)
            Card(
              child: ListTile(
                title: Text(selected.title ?? ''),
                subtitle: Text(selected.canOpenPaper
                  ? '${_stateName(selected.state)} · Open private paper'
                  : 'Archived · Paper review unavailable'),
                onTap: selected.canOpenPaper ? () => _open(selected) : null,
              ),
            ),
          if (page.hasNext)
            TextButton(onPressed: () => _list(next: true),
              child: const Text('Next private author page')),
        ],
      ],
      TextButton(onPressed: _leave, child: const Text('Return to class courses')),
    ];
    return _List(count: children.length, item: (_, i) => children[i]);
  }
}
