part of 'workspace_screen.dart';

enum _ClassClosureDraftStage {
  editing,
  review,
  saving,
  checking,
  recorded,
  uncertain,
  denied,
}

class _StaffClassClosureDraftView extends StatefulWidget {
  const _StaffClassClosureDraftView({
    super.key,
    required this.access,
    required this.school,
    required this.runtime,
    required this.isFenced,
    required this.onClose,
  });
  final StaffClassClosureAccess access;
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final bool Function(DateTime) isFenced;
  final void Function(StaffClassClosureFence?) onClose;

  @override
  State<_StaffClassClosureDraftView> createState() =>
      _StaffClassClosureDraftViewState();
}

class _StaffClassClosureDraftViewState
    extends State<_StaffClassClosureDraftView> {
  final _title = TextEditingController();
  final _day = TextEditingController();
  _ClassClosureDraftStage _stage = _ClassClosureDraftStage.editing;
  CancelToken? _request;
  StaffClassClosureReview? _review;
  String? _error;
  bool _leaveWarning = false;
  late final int _generation;
  late final int _epoch;

  WorkspaceSession get _session => widget.runtime.session;
  SchoolDirectory get _directory => widget.runtime.directory;

  @override
  void initState() {
    super.initState();
    _generation = _session.generation;
    _epoch = _session.protectedReadEpoch;
  }

  @override
  void dispose() {
    _request?.cancel();
    _review = null;
    _title.dispose();
    _day.dispose();
    super.dispose();
  }

  bool get _sameVisit =>
      mounted &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  bool _current(CancelToken request) =>
      _sameVisit && identical(_request, request) && !request.isCancelled;

  bool get _unresolved =>
      _review?.mayHaveSent == true &&
      _stage != _ClassClosureDraftStage.recorded;

  Future<void> _prepare() async {
    if (!_sameVisit ||
        _stage != _ClassClosureDraftStage.editing ||
        _request != null) {
      return;
    }
    final selectedDay = widget.access.date(_day.text);
    final title = _title.text.trim();
    if (selectedDay == null || title.isEmpty || title.length > 120) {
      setState(
        () => _error =
            'Enter a title and one real school date within this academic year.',
      );
      return;
    }
    if (widget.isFenced(selectedDay)) {
      setState(
        () => _error =
            'The earlier draft for this class and date may already exist. Check it in the staff calendar. This visit will not send it again.',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    final request = CancelToken();
    setState(() {
      _error = null;
      _request = request;
    });
    try {
      final review = await _directory.reviewStaffClassClosure(
        widget.school,
        widget.access,
        title: title,
        date: _day.text,
        cancel: request,
      );
      if (!_current(request)) return;
      setState(() {
        _request = null;
        _review = review;
        _stage = _ClassClosureDraftStage.review;
      });
    } on DirectoryFailure catch (failure) {
      if (!_current(request)) return;
      setState(() {
        _request = null;
        if (failure.kind == DirectoryFailureKind.forbidden ||
            failure.kind == DirectoryFailureKind.signInRequired) {
          _stage = _ClassClosureDraftStage.denied;
          _title.clear();
          _day.clear();
        } else {
          _error =
              'The exact class and date could not be verified. Nothing was sent.';
        }
      });
    }
  }

  Future<void> _act({required bool checkOnly}) async {
    final review = _review;
    if (!_sameVisit ||
        review == null ||
        _request != null ||
        _leaveWarning ||
        (checkOnly
            ? _stage != _ClassClosureDraftStage.uncertain || !review.mayCheck
            : _stage != _ClassClosureDraftStage.review ||
                  widget.isFenced(review.day))) {
      return;
    }
    final request = CancelToken();
    setState(() {
      _request = request;
      _stage = checkOnly
          ? _ClassClosureDraftStage.checking
          : _ClassClosureDraftStage.saving;
    });
    final result = checkOnly
        ? await _directory.checkReviewedClassClosure(
            widget.school,
            review,
            cancel: request,
          )
        : await _directory.saveReviewedClassClosure(
            widget.school,
            review,
            cancel: request,
          );
    if (!_current(request) || !identical(_review, review)) return;
    setState(() {
      _request = null;
      _stage = switch (result) {
        StaffClassClosureResult.recorded => _ClassClosureDraftStage.recorded,
        StaffClassClosureResult.uncertain => _ClassClosureDraftStage.uncertain,
        StaffClassClosureResult.denied => _ClassClosureDraftStage.denied,
        StaffClassClosureResult.notSent => _ClassClosureDraftStage.editing,
      };
      if (_stage == _ClassClosureDraftStage.editing) {
        _review = null;
        _error = 'The exact class could not be checked. No draft was sent.';
      } else {
        _title.clear();
        _day.clear();
      }
      if (!_unresolved) _leaveWarning = false;
    });
  }

  void _requestClose() {
    if (!_sameVisit) return;
    if (_leaveWarning) {
      setState(() => _leaveWarning = false);
    } else if (_unresolved) {
      setState(() => _leaveWarning = true);
    } else {
      _close();
    }
  }

  void _close() {
    if (!_sameVisit) return;
    _request?.cancel();
    _request = null;
    widget.onClose(_unresolved ? _review!.fence : null);
  }

  @override
  Widget build(BuildContext context) {
    if (!_sameVisit) return const _Busy();
    final review = _review;
    final denied = _stage == _ClassClosureDraftStage.denied;
    final editing = _stage == _ClassClosureDraftStage.editing;
    final reviewing = _stage == _ClassClosureDraftStage.review;
    final format = MaterialLocalizations.of(context).formatFullDate;
    final summary = switch (_stage) {
      _ClassClosureDraftStage.editing =>
        'Choose one school-calendar date. A draft does not publish a closure or change attendance.',
      _ClassClosureDraftStage.review =>
        'This saves only a private draft for the class and date shown.',
      _ClassClosureDraftStage.saving =>
        'Saving or verifying this exact private draft.',
      _ClassClosureDraftStage.checking =>
        'Checking the exact receipt without creating another draft.',
      _ClassClosureDraftStage.recorded =>
        'Private class closure draft saved. It was verified as unpublished.',
      _ClassClosureDraftStage.uncertain =>
        review?.mayCheck == true
            ? 'The draft may already be saved. Check its exact receipt without sending again.'
            : 'The draft may already be saved. This request cannot be identified. Check the staff calendar before creating another draft.',
      _ClassClosureDraftStage.denied =>
        _unresolved
            ? 'Access could not be verified. The draft may already be saved. No additional draft was sent.'
            : 'Access to draft a closure for this exact class could not be verified.',
    };
    return _List(
      count: 1,
      item: (_, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: _leaveWarning
            ? [
                const _Heading(
                  'Leave without confirming the draft?',
                  'It may already exist. Leaving does not undo the request.',
                  announceTitle: true,
                ),
                FilledButton(
                  onPressed: () => setState(() => _leaveWarning = false),
                  child: const Text('Keep checking'),
                ),
                OutlinedButton(
                  onPressed: () {
                    if (_sameVisit && _leaveWarning && _unresolved) _close();
                  },
                  child: const Text('Leave without confirming'),
                ),
              ]
            : [
                _Heading(
                  'Private class closure draft',
                  summary,
                  announceTitle: true,
                ),
                if (!denied && (editing || reviewing))
                  Text(
                    '${widget.access.classLabel} · Section ${widget.access.section} · ${widget.access.yearLabel}',
                  ),
                if (editing) ...[
                  TextField(
                    controller: _title,
                    enabled: _request == null,
                    maxLength: 120,
                    decoration: const InputDecoration(
                      labelText: 'Closure title',
                    ),
                  ),
                  TextField(
                    controller: _day,
                    enabled: _request == null,
                    maxLength: 10,
                    keyboardType: TextInputType.datetime,
                    decoration: const InputDecoration(
                      labelText: 'School date',
                      hintText: 'YYYY-MM-DD',
                    ),
                    autocorrect: false,
                    enableSuggestions: false,
                  ),
                  if (_error case final error?)
                    Semantics(liveRegion: true, child: Text(error)),
                  FilledButton(
                    onPressed: _request == null ? _prepare : null,
                    child: const Text('Review closure draft'),
                  ),
                ],
                if (reviewing && review != null) ...[
                  Text(review.title),
                  Text(format(review.day)),
                  FilledButton(
                    onPressed: () => _act(checkOnly: false),
                    child: const Text('Save private draft'),
                  ),
                  OutlinedButton(
                    onPressed: () => setState(() {
                      _review = null;
                      _stage = _ClassClosureDraftStage.editing;
                    }),
                    child: const Text('Edit draft details'),
                  ),
                ],
                if (_stage == _ClassClosureDraftStage.uncertain &&
                    review?.mayCheck == true)
                  FilledButton(
                    onPressed: () => _act(checkOnly: true),
                    child: const Text('Check exact draft receipt'),
                  ),
                OutlinedButton(
                  onPressed: _requestClose,
                  child: const Text('Back to class tools'),
                ),
              ],
      ),
    );
  }
}
