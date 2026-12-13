part of 'workspace_screen.dart';

class _PreparedSubjectGroupOrder extends StatefulWidget {
  const _PreparedSubjectGroupOrder({
    super.key,
    required this.school,
    required this.runtime,
    required this.base,
    required this.close,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final SubjectGroupDetail base;
  final VoidCallback close;

  @override
  State<_PreparedSubjectGroupOrder> createState() =>
      _PreparedSubjectGroupOrderState();
}

class _PreparedSubjectGroupOrderState
    extends State<_PreparedSubjectGroupOrder> {
  late final _desired = [...widget.base.subjects];
  late final _generation = widget.runtime.session.generation;
  late final _epoch = widget.runtime.session.protectedReadEpoch;
  CancelToken? _request;
  ReviewedSubjectGroupOrder? _review;
  SubjectGroupOrderOutcome? _outcome;
  bool _leaveWarning = false;

  bool get _live {
    final session = widget.runtime.session;
    return mounted &&
        session.phase == SessionPhase.signedIn &&
        !session.protectedReadsSuspended &&
        session.generation == _generation &&
        session.protectedReadEpoch == _epoch;
  }

  bool get _changed {
    for (var i = 0; i < _desired.length; i++) {
      if (!identical(_desired[i], widget.base.subjects[i])) return true;
    }
    return false;
  }

  void _move(int from, int by) {
    if (!_live || _review != null) return;
    setState(() => _desired.insert(from + by, _desired.removeAt(from)));
  }

  void _confirmOrder() {
    if (!_live || !_changed || _review != null) return;
    final review = widget.runtime.directory.reviewSubjectGroupOrder(
      widget.base,
      _desired,
    );
    setState(() => _review = review);
  }

  Future<void> _act({required bool checkOnly}) async {
    final review = _review;
    if (!_live || review == null || _request != null || _leaveWarning) return;
    if (checkOnly
        ? _outcome != SubjectGroupOrderOutcome.uncertain
        : _outcome != null) {
      return;
    }
    final request = CancelToken();
    setState(() => _request = request);
    final directory = widget.runtime.directory;
    final outcome = checkOnly
        ? await directory.checkReviewedSubjectGroupOrder(
            widget.school,
            review,
            cancel: request,
          )
        : await directory.saveReviewedSubjectGroupOrder(
            widget.school,
            review,
            cancel: request,
          );
    if (!_live || !identical(_request, request) || request.isCancelled) return;
    setState(() {
      _request = null;
      _outcome = outcome;
      if (outcome == SubjectGroupOrderOutcome.saved ||
          outcome == SubjectGroupOrderOutcome.observed) {
        _leaveWarning = false;
      }
    });
  }

  void _back() {
    if (_live &&
        (_review?.mayHaveSent ?? false) &&
        _outcome != SubjectGroupOrderOutcome.saved &&
        _outcome != SubjectGroupOrderOutcome.observed) {
      setState(() => _leaveWarning = true);
      return;
    }
    widget.close();
  }

  void _leave() {
    if (_live && _leaveWarning && (_review?.mayHaveSent ?? false)) {
      widget.close();
    }
  }

  @override
  void dispose() {
    _request?.cancel();
    super.dispose();
  }

  List<Widget> _summary(String label, List<GroupCatalogSubject> rows) => [
    Semantics(header: true, child: Text(label)),
    for (var i = 0; i < rows.length; i++)
      Text('${i + 1}. ${rows[i].label} · ${rows[i].code}'),
  ];

  Widget _body() {
    if (!_live) return const _Busy();
    final stage = _outcome;
    if (_leaveWarning) {
      return _Notice(
        'Leave this subject order review?',
        'The change may already be recorded. Leaving does not undo it.',
        actions: [
          ('Keep checking', () => setState(() => _leaveWarning = false)),
          ('Leave review', _leave),
        ],
      );
    }
    if (_request != null) return const _Busy();
    if (stage != null) {
      final message = switch (stage) {
        SubjectGroupOrderOutcome.saved =>
          'The reviewed subject order is recorded.',
        SubjectGroupOrderOutcome.observed =>
          'The exact group now shows the reviewed order. This check does not prove which attempt saved it.',
        SubjectGroupOrderOutcome.notSent =>
          'This review sent no change. Reopen the exact group to verify its current order.',
        SubjectGroupOrderOutcome.denied =>
          (_review?.mayHaveSent ?? false)
              ? 'Access could not be verified. The earlier request may already be recorded. Nothing else was sent.'
              : 'Access to configure this group could not be verified.',
        SubjectGroupOrderOutcome.uncertain =>
          'The change could not be confirmed. It may already be recorded. This review will not send it again.',
      };
      return _Notice(
        'Subject group order',
        message,
        actions: [
          if (stage == SubjectGroupOrderOutcome.uncertain)
            ('Check exact recorded order', () => _act(checkOnly: true)),
          ('Back to subject group', _back),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _Heading('Subject group order', widget.base.header.label),
        const Text(
          'Only this group’s configured order changes. No subject, enrollment, timetable or learner choice is changed.',
        ),
        if (_review != null) ...[
          ..._summary('Previously recorded order', widget.base.subjects),
          ..._summary('Order to record', _desired),
          FilledButton(
            onPressed: () => _act(checkOnly: false),
            child: const Text('Record reviewed subject order'),
          ),
          OutlinedButton(
            onPressed: () => setState(() => _review = null),
            child: const Text('Edit proposed order'),
          ),
        ] else ...[
          for (var i = 0; i < _desired.length; i++)
            ListTile(
              title: Text('${i + 1}. ${_desired[i].label}'),
              subtitle: Text(_desired[i].code),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    onPressed: i == 0 ? null : () => _move(i, -1),
                    tooltip: 'Move ${_desired[i].code} up',
                    icon: const Icon(Icons.arrow_upward),
                  ),
                  IconButton(
                    onPressed: i == _desired.length - 1
                        ? null
                        : () => _move(i, 1),
                    tooltip: 'Move ${_desired[i].code} down',
                    icon: const Icon(Icons.arrow_downward),
                  ),
                ],
              ),
            ),
          FilledButton(
            onPressed: _changed ? _confirmOrder : null,
            child: const Text('Review changed subject order'),
          ),
        ],
        OutlinedButton(
          onPressed: _back,
          child: const Text('Back to subject group'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.runtime.session,
    builder: (_, _) => _body(),
  );
}
