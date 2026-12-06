part of 'workspace_screen.dart';

class _AssignedTripClosureView extends StatefulWidget {
  const _AssignedTripClosureView({
    required this.school,
    required this.runtime,
    super.key,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_AssignedTripClosureView> createState() =>
      _AssignedTripClosureViewState();
}

class _AssignedTripClosureViewState extends State<_AssignedTripClosureView> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _generation = _runtime.session.generation;
  late final _epoch = _runtime.session.protectedReadEpoch;
  bool _showRoutes = false;
  AssignedTripClosureRoute? _route;
  AssignedTripClosureChoice? _choice;
  AssignedTripClosureReview? _review;
  CancelToken? _operation;
  AssignedTripClosureStatus? _status;
  bool _unavailable = false;

  bool get _current =>
      mounted &&
      identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) &&
      _school.canCloseAssignedTransportTrip &&
      _runtime.session.generation == _generation &&
      _runtime.session.protectedReadEpoch == _epoch &&
      _runtime.session.phase == SessionPhase.signedIn &&
      !_runtime.session.protectedReadsSuspended;

  @override
  void initState() {
    super.initState();
    _runtime.session.addListener(_sessionChanged);
  }

  void _sessionChanged() {
    if (!_current) {
      _operation?.cancel();
      if (mounted) {
        setState(() {
          _resetChoice();
          _route = null;
          _showRoutes = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _runtime.session.removeListener(_sessionChanged);
    _resetChoice();
    super.dispose();
  }

  void _resetChoice() {
    _operation?.cancel();
    _operation = null;
    _choice = null;
    _review = null;
    _status = null;
    _unavailable = false;
  }

  bool _back() {
    if (_choice != null) {
      setState(_resetChoice);
      return true;
    }
    if (_route != null) {
      setState(() => _route = null);
      return true;
    }
    if (_showRoutes) {
      setState(() => _showRoutes = false);
      return true;
    }
    return false;
  }

  void _pick(AssignedTripClosureChoice choice) {
    if (!_current) return;
    setState(() => _choice = choice);
  }

  Future<void> _perform({required bool confirm, required bool inspect}) async {
    final choice = _choice;
    final review = _review;
    if (!_current ||
        _operation != null ||
        choice == null ||
        (confirm && (review == null || !identical(review.choice, choice)))) {
      return;
    }
    final token = CancelToken();
    final directory = _runtime.directory;
    setState(() {
      _operation = token;
      _review = null;
      _status = null;
      _unavailable = false;
    });
    AssignedTripClosureReview? nextReview;
    AssignedTripClosureStatus? nextStatus;
    var unavailable = false;
    try {
      if (confirm) {
        nextStatus = await directory.endReviewedAssignedTrip(
          _school,
          review!,
          cancel: token,
        );
      } else if (inspect) {
        nextStatus = await directory.checkAttemptedAssignedTripClosure(
          _school,
          choice,
          cancel: token,
        );
      } else {
        nextReview = await directory.reviewAssignedTripClosure(
          _school,
          choice,
          cancel: token,
        );
      }
    } catch (_) {
      unavailable = true;
    }
    if (!_current ||
        !identical(_operation, token) ||
        !identical(_choice, choice)) {
      return;
    }
    setState(() {
      _operation = null;
      _review = nextReview;
      _status = nextStatus;
      _unavailable = unavailable;
    });
  }

  static const _limit =
      'Ending a trip record does not verify rider pickup or drop-off. It stops further rider updates on this trip.';

  @override
  Widget build(BuildContext context) {
    if (!_current) {
      return const Center(child: Text('Assigned trip access unavailable.'));
    }
    final directory = _runtime.directory;
    final choice = _choice;
    if (choice != null) {
      final attempted = directory.wasAssignedTripClosureAttempted(
        _school,
        choice,
      );
      final status = switch (_status) {
        AssignedTripClosureStatus.endRecorded =>
          'The exact trip record is ended. This does not verify who ended it.',
        AssignedTripClosureStatus.stillStarted => 'The exact trip was still started when checked. No second close was sent.',
        AssignedTripClosureStatus.unconfirmed => 'The result is not verified. Check this same trip without sending another close.',
        null =>
          _unavailable
              ? 'The exact trip or your current access could not be verified.'
              : null,
      };
      final rows = <Widget>[
        _Heading('Close an assigned trip record', choice.route.label),
        Text('${choice.schoolDay} · ${choice.direction.label}'),
        const Text(_limit),
        if (status != null) Text(status),
        if (_operation != null) const LinearProgressIndicator(),
        if (!attempted && _review == null && _operation == null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: () => _perform(confirm: false, inspect: false),
              child: const Text('Review this exact trip'),
            ),
          ),
        if (!attempted && _review != null && _operation == null) ...[
          const Text(
            'This exact trip is started. End its record only if intended.',
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton(
              onPressed: () => _perform(confirm: true, inspect: false),
              child: const Text('Confirm ending this trip record'),
            ),
          ),
        ],
        if (attempted &&
            _operation == null &&
            _status != AssignedTripClosureStatus.endRecorded)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: () => _perform(confirm: false, inspect: true),
              child: const Text('Check this exact trip without resending'),
            ),
          ),
      ];
      return _List(count: rows.length, item: (_, index) => rows[index]);
    }
    final route = _route;
    if (route != null) {
      return _WorkspacePager<List<AssignedTripClosureChoice>, Never>(
        key: ObjectKey(route),
        load: (_, cancel) =>
            directory.startedAssignedTrips(_school, route, cancel: cancel),
        signOut: _runtime.session.signOut,
        errorTitle: 'Today’s assigned trips could not be verified',
        content: (rows, _, refresh, _) => _List(
          count: rows.length + 3,
          item: (_, index) {
            if (index == 0) return _Heading('Started trips', route.label);
            if (index == 1) return const Text(_limit);
            if (index == 2) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (rows.isEmpty)
                    const Text(
                      'No started trips are listed for this route today.',
                    ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton(
                      onPressed: refresh,
                      child: const Text('Refresh started trips'),
                    ),
                  ),
                ],
              );
            }
            final item = rows[index - 3];
            return Card(
              child: ListTile(
                title: Text(item.direction.label),
                subtitle: Text('${item.schoolDay} · Started'),
                onTap: () => _pick(item),
              ),
            );
          },
        ),
      );
    }
    if (_showRoutes) {
      return _WorkspacePager<
        AssignedTripClosureRoutes,
        AssignedTripClosureCursor
      >(
        load: (after, cancel) => directory.assignedTripClosureRoutes(
          _school,
          after: after,
          cancel: cancel,
        ),
        signOut: _runtime.session.signOut,
        errorTitle: 'Assigned trip routes could not be verified',
        content: (data, page, first, next) => _List(
          count: data.routes.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Assigned trip routes',
                '${data.schoolDay} · ${data.timezone}',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh assigned trip routes',
              );
            }
            if (index == data.routes.length + 2) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.routes.isEmpty
                    ? 'No assigned trip routes are listed.'
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final route = data.routes[index - 2];
            return Card(
              child: ListTile(
                title: Text(route.label),
                subtitle: Text(route.code),
                onTap: () => setState(() => _route = route),
              ),
            );
          },
        ),
      );
    }
    return _List(
      count: 3,
      item: (_, index) => switch (index) {
        0 => _Heading('End an assigned trip record', _school.displayName),
        1 => const Text(_limit),
        _ => Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            onPressed: () => setState(() => _showRoutes = true),
            child: const Text('Check today’s assigned trips'),
          ),
        ),
      },
    );
  }
}
