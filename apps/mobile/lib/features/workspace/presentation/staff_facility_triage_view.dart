part of 'workspace_screen.dart';

class _StaffFacilityTriageView extends StatefulWidget {
  const _StaffFacilityTriageView({
    required this.school,
    required this.runtime,
    required this.room,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final PrivateFacility room;

  @override
  State<_StaffFacilityTriageView> createState() =>
      _StaffFacilityTriageViewState();
}

class _StaffFacilityTriageViewState extends State<_StaffFacilityTriageView> {
  late final SchoolMembership _school;
  late final WorkspaceRuntime _runtime;
  late final PrivateFacility _room;
  late final int _generation, _epoch;
  StaffFacilityTriagePage? _page;
  StaffFacilityTriageCursor? _cursor;
  StaffFacilityTriageReview? _review, _readback;
  StaffFacilityTriageItem? _statusTarget, _checkedStatus;
  CancelToken? _pending;
  bool _inDetail = false;
  bool _confirm = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _school = widget.school;
    _runtime = widget.runtime;
    _room = widget.room;
    _generation = _runtime.session.generation;
    _epoch = _runtime.session.protectedReadEpoch;
    _runtime.session.addListener(_sessionChanged);
    _load(null);
  }

  bool get _current =>
      mounted &&
      identical(_school, widget.school) &&
      identical(_runtime, widget.runtime) &&
      identical(_room, widget.room) &&
      _school.canReadStaffFacilityTriage &&
      _runtime.session.phase == SessionPhase.signedIn &&
      !_runtime.session.protectedReadsSuspended &&
      _runtime.session.generation == _generation &&
      _runtime.session.protectedReadEpoch == _epoch;

  void _forget() {
    _pending?.cancel();
    _pending = null;
    _page = null;
    _cursor = null;
    _review = null;
    _readback = null;
    _statusTarget = null;
    _checkedStatus = null;
    _inDetail = false;
    _confirm = false;
    _notice = null;
  }

  void _sessionChanged() {
    if (!_current && mounted) setState(_forget);
  }

  @override
  void didUpdateWidget(covariant _StaffFacilityTriageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _forget();
  }

  @override
  void dispose() {
    _runtime.session.removeListener(_sessionChanged);
    _forget();
    super.dispose();
  }

  bool _accept(CancelToken token) => _current && identical(_pending, token);

  bool _back() {
    if (!_current) return false;
    if (_pending != null) return true;
    if (!_inDetail) return false;
    if (_confirm && _review != null) {
      setState(() => _confirm = false);
    } else {
      _load(_cursor);
    }
    return true;
  }

  Future<void> _load(StaffFacilityTriageCursor? cursor) async {
    if (!_current || _pending != null) return;
    final token = CancelToken();
    setState(() {
      _pending = token;
      _cursor = cursor;
      _page = null;
      _review = null;
      _readback = null;
      _statusTarget = null;
      _checkedStatus = null;
      _notice = null;
      _confirm = false;
      _inDetail = false;
    });
    StaffFacilityTriagePage? page;
    try {
      page = await _runtime.directory.staffFacilityTriageQueue(
        _school,
        _room,
        after: cursor,
        cancel: token,
      );
    } catch (_) {
      // Unverified is not an empty queue.
    }
    if (!_accept(token)) return;
    setState(() {
      _pending = null;
      _page = page;
      if (page == null) {
        _notice = 'The maintenance queue could not be verified.';
      }
    });
  }

  Future<void> _openStatus(StaffFacilityTriageItem selected) async {
    if (!_current ||
        _pending != null ||
        (_inDetail
            ? !identical(_statusTarget, selected)
            : _page?.items.contains(selected) != true)) {
      return;
    }
    final token = CancelToken();
    setState(() {
      _pending = token;
      _page = null;
      _statusTarget = null;
      _checkedStatus = null;
      _inDetail = true;
      _notice = null;
    });
    StaffFacilityTriageItem? checked;
    var canRetry = false;
    try {
      checked = await _runtime.directory.readStaffFacilityMaintenanceStatus(
        _school,
        _room,
        selected,
        cancel: token,
      );
    } on DirectoryFailure catch (error) {
      canRetry =
          error.kind == DirectoryFailureKind.unavailable ||
          error.kind == DirectoryFailureKind.invalidResponse;
    } catch (_) {
      // Unverified responses do not expose a stale row or a fallback lookup.
    }
    if (!_accept(token)) return;
    setState(() {
      _pending = null;
      _checkedStatus = checked;
      if (checked == null) {
        _statusTarget = canRetry ? selected : null;
        _notice = 'This request’s recorded status could not be verified.';
      }
    });
  }

  Future<void> _prepare(StaffFacilityTriageItem item) async {
    if (!_current ||
        _pending != null ||
        _page?.canReview != true ||
        !_runtime.directory.canOfferStaffFacilityTriage(_school, _room, item)) {
      return;
    }
    final token = CancelToken();
    setState(() {
      _pending = token;
      _page = null;
      _inDetail = true;
      _notice = null;
    });
    StaffFacilityTriageReview? review;
    try {
      review = await _runtime.directory.reviewStaffFacilityTriage(
        _school,
        _room,
        item,
        cancel: token,
      );
    } catch (_) {
      // Do not display a stale queue row as the exact current record.
    }
    if (!_accept(token)) return;
    setState(() {
      _pending = null;
      _review = review;
      if (review == null) {
        _notice = 'This exact request could not be verified for triage.';
      }
    });
  }

  Future<void> _triage(StaffFacilityTriageReview review) async {
    if (!_current ||
        _pending != null ||
        !_confirm ||
        !identical(_review, review)) {
      return;
    }
    final token = CancelToken();
    setState(() {
      _pending = token;
      _confirm = false;
      _review = null;
      _notice = null;
    });
    var allowCheck = false;
    var message = 'This exact request could not be verified for triage.';
    try {
      await _runtime.directory.triageReviewedStaffFacilityMaintenance(
        _school,
        _room,
        review,
        cancel: token,
      );
      message = 'Recorded state: Triaged.';
    } on StaffFacilityTriageFailure catch (error) {
      if (error.issue == StaffFacilityTriageIssue.unconfirmed ||
          error.issue == StaffFacilityTriageIssue.attempted) {
        allowCheck = true;
        message = 'Triage could not be confirmed. Check the current record without resending.';
      }
    } catch (_) {
      // Preflight failed; never display private details from old proof.
    }
    if (!_accept(token)) return;
    setState(() {
      _pending = null;
      _notice = message;
      _readback = allowCheck ? review : null;
    });
  }

  Future<void> _check(StaffFacilityTriageReview review) async {
    if (!_current || _pending != null || !identical(_readback, review)) {
      return;
    }
    final token = CancelToken();
    setState(() {
      _pending = token;
      _notice = null;
    });
    FacilityMaintenanceState? state;
    try {
      state = await _runtime.directory.checkStaffFacilityTriage(
        _school,
        _room,
        review,
        cancel: token,
      );
    } catch (_) {
      // Never infer that a request was absent or that our write failed.
    }
    if (!_accept(token)) return;
    setState(() {
      _pending = null;
      _notice = state == null
          ? 'The current record could not be verified.'
          : 'Current recorded state: ${state.label}.';
    });
  }

  Widget _record(StaffFacilityTriageItem item) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(item.kind.label),
      Text(item.state.label),
      Text('Reported: ${_dateLabel(item.reportedAt)} UTC'),
      Text('Last recorded change: ${_dateLabel(item.changedAt)} UTC'),
    ],
  );

  String _dateLabel(DateTime instant) {
    final localizations = MaterialLocalizations.of(context);
    return localizations.formatMediumDate(instant.toUtc());
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) {
      return const _Notice(
        'Staff maintenance unavailable',
        'Return to the workspace to verify current access.',
      );
    }
    final page = _page;
    final review = _review;
    final readback = _readback;
    final notice = _notice;
    final children = <Widget>[
      _Heading('Staff maintenance queue', _room.label),
      if (_pending != null) const LinearProgressIndicator(),
      if (notice != null) Text(notice),
      if (_pending == null && !_inDetail) ...[
        OutlinedButton(
          onPressed: () => _load(null),
          child: const Text('Refresh maintenance queue'),
        ),
        if (page != null) ...[
          if (page.items.isEmpty)
            const Text('No maintenance requests on this page.'),
          for (final item in page.items)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _record(item),
                    OutlinedButton(
                      onPressed: () => _openStatus(item),
                      child: const Text('Check recorded status'),
                    ),
                    if (page.canReview &&
                        _runtime.directory.canOfferStaffFacilityTriage(
                          _school,
                          _room,
                          item,
                        ))
                      OutlinedButton(
                        onPressed: () => _prepare(item),
                        child: const Text('Review this maintenance request'),
                      ),
                  ],
                ),
              ),
            ),
          if (page.next case final next?)
            OutlinedButton(
              onPressed: () => _load(next),
              child: const Text('Next maintenance requests'),
            ),
        ],
      ],
      if (_checkedStatus case final checked?) ...[
        const Text('Recorded maintenance status'),
        _record(checked),
        const Text('A recorded status does not verify work performed.'),
      ],
      if (_pending == null)
        if (_statusTarget case final retry?)
          OutlinedButton(
            onPressed: () => _openStatus(retry),
            child: const Text('Recheck this request’s status'),
          ),
      if (review != null) ...[
        const Text('Exact maintenance request'),
        _record(review.item),
        if (_confirm) ...[
          const Text(
            'This marks the request Triaged. It does not assign or schedule any work.',
          ),
          FilledButton(
            onPressed: () => _triage(review),
            child: const Text('Confirm triage'),
          ),
        ] else
          OutlinedButton(
            onPressed: () => setState(() => _confirm = true),
            child: const Text('Mark as triaged'),
          ),
      ],
      if (_pending == null && readback != null)
        OutlinedButton(
          onPressed: () => _check(readback),
          child: const Text('Check this exact request'),
        ),
      if (_pending == null && _inDetail)
        OutlinedButton(
          onPressed: _back,
          child: Text(
            _confirm ? 'Back to review' : 'Back to maintenance queue',
          ),
        ),
    ];
    return _List(count: children.length, item: (_, index) => children[index]);
  }
}
