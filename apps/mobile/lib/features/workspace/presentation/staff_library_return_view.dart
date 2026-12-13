part of 'workspace_screen.dart';

enum _PhysicalLibraryReturnStage {
  preparing,
  review,
  sending,
  checking,
  confirmed,
  observedReturned,
  observedOpen,
  notSent,
  uncertain,
  denied,
  unavailable,
}

class _PhysicalLibraryReturnView extends StatefulWidget {
  const _PhysicalLibraryReturnView({
    super.key,
    required this.school,
    required this.runtime,
    required this.selected,
    required this.rememberDispatch,
    required this.close,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StaffCirculationLoan selected;
  final ValueChanged<StaffLibraryReturnFence> rememberDispatch;
  final void Function(StaffCirculationLoan? known, bool denied) close;

  @override
  State<_PhysicalLibraryReturnView> createState() =>
      _PhysicalLibraryReturnViewState();
}

class _PhysicalLibraryReturnViewState
    extends State<_PhysicalLibraryReturnView> {
  _PhysicalLibraryReturnStage _stage = _PhysicalLibraryReturnStage.preparing;
  StaffLibraryReturnReview? _review;
  StaffCirculationLoan? _known;
  CancelToken? _request;
  bool _physical = false;
  bool _leaveWarning = false;
  late final int _generation;
  late final int _epoch;

  WorkspaceSession get _session => widget.runtime.session;
  SchoolDirectory get _directory => widget.runtime.directory;

  bool get _sameVisit =>
      mounted &&
      _session.phase == SessionPhase.signedIn &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch &&
      !_session.protectedReadsSuspended;

  bool _current(CancelToken cancel) =>
      _sameVisit && identical(_request, cancel) && !cancel.isCancelled;

  bool get _unresolved =>
      _review?.mayHaveSent == true && _known?.returnedOn == null;

  @override
  void initState() {
    super.initState();
    _generation = _session.generation;
    _epoch = _session.protectedReadEpoch;
    _prepare();
  }

  @override
  void dispose() {
    _request?.cancel();
    _request = null;
    _review = null;
    _known = null;
    super.dispose();
  }

  Future<void> _prepare() async {
    if (!_sameVisit || _request != null || _review != null) return;
    final request = CancelToken();
    setState(() {
      _request = request;
      _stage = _PhysicalLibraryReturnStage.preparing;
      _physical = false;
    });
    try {
      final review = await _directory.reviewPhysicalLibraryReturn(
        widget.school,
        widget.selected,
        cancel: request,
      );
      if (!_current(request)) return;
      setState(() {
        _request = null;
        _review = review;
        _known = review.loan.returnedOn == null ? null : review.loan;
        _stage = _known == null
            ? _PhysicalLibraryReturnStage.review
            : _PhysicalLibraryReturnStage.observedReturned;
      });
    } on DirectoryFailure catch (error) {
      if (!_current(request)) return;
      setState(() {
        _request = null;
        _stage =
            error.kind == DirectoryFailureKind.forbidden ||
                error.kind == DirectoryFailureKind.signInRequired
            ? _PhysicalLibraryReturnStage.denied
            : _PhysicalLibraryReturnStage.unavailable;
      });
    }
  }

  Future<void> _act({required bool checkOnly}) async {
    final review = _review;
    if (!_sameVisit || review == null || _request != null || _leaveWarning) {
      return;
    }
    if (checkOnly
        ? (_stage != _PhysicalLibraryReturnStage.uncertain &&
              _stage != _PhysicalLibraryReturnStage.observedOpen)
        : (_stage != _PhysicalLibraryReturnStage.review || !_physical)) {
      return;
    }
    final request = CancelToken();
    setState(() {
      _request = request;
      _physical = false;
      _known = null;
      _stage = checkOnly
          ? _PhysicalLibraryReturnStage.checking
          : _PhysicalLibraryReturnStage.sending;
    });
    final result = checkOnly
        ? await _directory.checkReviewedPhysicalLibraryReturn(
            widget.school,
            review,
            cancel: request,
          )
        : await _directory.recordReviewedPhysicalLibraryReturn(
            widget.school,
            review,
            cancel: request,
            onDispatch: widget.rememberDispatch,
          );
    if (!_current(request) || !identical(_review, review)) return;
    setState(() {
      _request = null;
      _known = result.loan;
      _stage = switch (result.outcome) {
        StaffLibraryReturnOutcome.notSent =>
          _PhysicalLibraryReturnStage.notSent,
        StaffLibraryReturnOutcome.denied => _PhysicalLibraryReturnStage.denied,
        StaffLibraryReturnOutcome.uncertain =>
          _PhysicalLibraryReturnStage.uncertain,
        StaffLibraryReturnOutcome.confirmed =>
          _PhysicalLibraryReturnStage.confirmed,
        StaffLibraryReturnOutcome.observed =>
          _known?.returnedOn == null
              ? _PhysicalLibraryReturnStage.observedOpen
              : _PhysicalLibraryReturnStage.observedReturned,
      };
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

  void _leaveUncertain() {
    if (_sameVisit && _leaveWarning && _unresolved) _close();
  }

  void _close() {
    if (!_sameVisit) return;
    _request?.cancel();
    _request = null;
    widget.close(
      _known?.returnedOn == null ? null : _known,
      _stage == _PhysicalLibraryReturnStage.denied,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_sameVisit) return const _Busy();
    final knownReturn = _known?.returnedOn;
    final date = MaterialLocalizations.of(context).formatFullDate;
    final shown = _review?.loan;
    final canCheck =
        _stage == _PhysicalLibraryReturnStage.uncertain ||
        _stage == _PhysicalLibraryReturnStage.observedOpen;
    final message = switch (_stage) {
      _PhysicalLibraryReturnStage.preparing =>
        'Checking this exact library loan.',
      _PhysicalLibraryReturnStage.review =>
        'Check the physical copy’s accession code before recording the return.',
      _PhysicalLibraryReturnStage.sending =>
        'Recording or verifying this exact return.',
      _PhysicalLibraryReturnStage.checking =>
        'Checking this exact loan without sending another return.',
      _PhysicalLibraryReturnStage.confirmed => 'The return is recorded.',
      _PhysicalLibraryReturnStage.observedReturned =>
        _review?.mayHaveSent == true
            ? 'The loan now shows a recorded return. This check does not confirm which request recorded it.'
            : 'The loan already shows a recorded return. No return was sent.',
      _PhysicalLibraryReturnStage.observedOpen =>
        'The loan is still shown as open. The earlier request may still have gone through. This check sent nothing.',
      _PhysicalLibraryReturnStage.notSent =>
        'No return was sent. Reopen the exact loan to review it again.',
      _PhysicalLibraryReturnStage.uncertain =>
        'The return could not be confirmed. It may already be recorded. Checking the exact loan will not send it again.',
      _PhysicalLibraryReturnStage.denied =>
        _unresolved
            ? 'Access could not be confirmed. The earlier request may already be recorded. No additional return was sent.'
            : 'Access to record this return could not be verified.',
      _PhysicalLibraryReturnStage.unavailable =>
        'This exact loan could not be verified for return. Nothing was sent.',
    };
    return _List(
      count: 1,
      item: (_, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: _leaveWarning
            ? [
                const _Heading(
                  'Leave without confirming the return?',
                  'The return may already be recorded. Leaving does not undo it.',
                  announceTitle: true,
                ),
                FilledButton(
                  onPressed: () => setState(() => _leaveWarning = false),
                  child: const Text('Keep checking'),
                ),
                OutlinedButton(
                  onPressed: _leaveUncertain,
                  child: const Text('Leave without confirming'),
                ),
              ]
            : [
                _Heading(
                  'Physical library return',
                  message,
                  announceTitle: true,
                ),
                if (_stage == _PhysicalLibraryReturnStage.review &&
                    shown != null) ...[
                  Text(shown.title),
                  Text('Accession code: ${shown.accessionCode}'),
                  CheckboxListTile(
                    value: _physical,
                    onChanged: (value) {
                      if (_sameVisit &&
                          _stage == _PhysicalLibraryReturnStage.review) {
                        setState(() => _physical = value == true);
                      }
                    },
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text('I have received this physical copy.'),
                  ),
                  FilledButton(
                    onPressed: _physical ? () => _act(checkOnly: false) : null,
                    child: const Text('Record physical return'),
                  ),
                ],
                if (knownReturn != null) Text('Returned: ${date(knownReturn)}'),
                if (canCheck)
                  FilledButton(
                    onPressed: () => _act(checkOnly: true),
                    child: const Text('Check exact loan status'),
                  ),
                if (_stage == _PhysicalLibraryReturnStage.unavailable)
                  OutlinedButton(
                    onPressed: _prepare,
                    child: const Text('Retry exact review'),
                  ),
                OutlinedButton(
                  onPressed: _requestClose,
                  child: const Text('Back to library loan'),
                ),
              ],
      ),
    );
  }
}
