part of 'workspace_screen.dart';

class _StaffHelpdeskClaimView extends StatefulWidget {
  const _StaffHelpdeskClaimView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffHelpdeskClaimView> createState() =>
      _StaffHelpdeskClaimViewState();
}

class _StaffHelpdeskClaimViewState extends State<_StaffHelpdeskClaimView> {
  late final SchoolMembership _school;
  late final WorkspaceRuntime _runtime;
  late final int _generation, _epoch;
  StaffHelpdeskQueuePage? _page;
  StaffHelpdeskQueueCursor? _cursor;
  StaffHelpdeskQueueItem? _selection;
  StaffHelpdeskClaimReview? _review, _readback;
  final _resolutionDraft = TextEditingController();
  StaffHelpdeskResolutionTarget? _resolutionTarget;
  StaffHelpdeskResolutionReview? _resolutionReview, _resolutionCheck;
  ReviewedStaffOwnRelease? _releaseReview;
  StaffOwnReleaseOutcome? _releaseOutcome;
  bool _notesOpen = false;
  bool _recoveryOpen = false;
  bool _knownReleaseOpen = false;
  StaffClaimNotesPage? _notesPage;
  StaffClaimNoteCursor? _notesCursor;
  CancelToken? _operation;
  String? _status;

  @override
  void initState() {
    super.initState();
    _school = widget.school;
    _runtime = widget.runtime;
    _generation = _runtime.session.generation;
    _epoch = _runtime.session.protectedReadEpoch;
    _runtime.session.addListener(_sessionChanged);
    _load(null);
  }

  bool get _current =>
      mounted &&
      identical(_school, widget.school) &&
      identical(_runtime, widget.runtime) &&
      _school.canReadStaffHelpdeskQueue &&
      _runtime.session.phase == SessionPhase.signedIn &&
      !_runtime.session.protectedReadsSuspended &&
      _runtime.session.generation == _generation &&
      _runtime.session.protectedReadEpoch == _epoch;

  void _clearNotes() {
    _notesOpen = false;
    _notesPage = null;
    _notesCursor = null;
  }

  void _forgetResolution() {
    _clearNotes();
    _resolutionTarget = null;
    _resolutionReview = null;
    _resolutionCheck = null;
    _releaseReview?.forget();
    _releaseReview = null;
    _releaseOutcome = null;
    _resolutionDraft.clear();
  }

  void _forget() {
    _operation?.cancel();
    _operation = null;
    _page = null;
    _cursor = null;
    _selection = null;
    _review = null;
    _readback = null;
    _forgetResolution();
    _recoveryOpen = false;
    _knownReleaseOpen = false;
    _status = null;
  }

  void _sessionChanged() {
    if (!_current && mounted) setState(_forget);
  }

  @override
  void didUpdateWidget(covariant _StaffHelpdeskClaimView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _forget();
  }

  @override
  void dispose() {
    _runtime.session.removeListener(_sessionChanged);
    _forget();
    _resolutionDraft.dispose();
    super.dispose();
  }

  bool _accept(CancelToken token) => _current && identical(_operation, token);

  bool _back() {
    if (!_current) return false;
    if (_knownReleaseOpen) {
      _closeKnownRelease();
      return true;
    }
    if (_recoveryOpen) {
      _closeRecovery();
      return true;
    }
    if (_selection == null) return false;
    if (_notesOpen) {
      _operation?.cancel();
      setState(() {
        _operation = null;
        _clearNotes();
      });
      return true;
    }
    if (_operation != null) return true;
    _load(_cursor);
    return true;
  }

  void _closeKnownRelease() {
    if (!_current || !_knownReleaseOpen) return;
    setState(() => _knownReleaseOpen = false);
    _load(null);
  }

  void _closeRecovery() {
    if (!_current || !_recoveryOpen) return;
    setState(() => _recoveryOpen = false);
    _load(null);
  }

  Future<void> _load(StaffHelpdeskQueueCursor? cursor) async {
    if (!_current || _operation != null) return;
    final cancel = CancelToken();
    setState(() {
      _operation = cancel;
      _cursor = cursor;
      _page = null;
      _selection = null;
      _review = null;
      _readback = null;
      _forgetResolution();
      _status = null;
    });
    StaffHelpdeskQueuePage? page;
    try {
      page = await _runtime.directory.openStaffHelpdeskQueue(
        _school,
        after: cursor,
        cancel: cancel,
      );
    } catch (_) {
      // Unavailable data must not be rendered as an empty queue.
    }
    if (!_accept(cancel)) return;
    setState(() {
      _operation = null;
      _page = page;
      if (page == null) _status = 'The open queue could not be verified.';
    });
  }

  Future<void> _prepare(StaffHelpdeskQueueItem item) async {
    if (!_current ||
        _operation != null ||
        _page?.canReviewClaims != true ||
        !_runtime.directory.canOfferStaffHelpdeskClaim(_school, item)) {
      return;
    }
    final cancel = CancelToken();
    setState(() {
      _operation = cancel;
      _selection = item;
      _page = null;
      _status = null;
    });
    StaffHelpdeskClaimReview? review;
    try {
      review = await _runtime.directory.reviewStaffHelpdeskClaim(
        _school,
        item,
        cancel: cancel,
      );
    } catch (_) {
      // Hide any preview not confirmed under the current read and manage grant.
    }
    if (!_accept(cancel)) return;
    setState(() {
      _operation = null;
      _review = review;
      if (review == null) {
        _status =
            'This ticket is not available for claim review. No claim was sent.';
      }
    });
  }

  Future<void> _claim(StaffHelpdeskClaimReview review) async {
    if (!_current || _operation != null || !identical(_review, review)) {
      return;
    }
    final cancel = CancelToken();
    setState(() {
      _operation = cancel;
      _review = null;
      _status = null;
    });
    var readbackOnly = false;
    StaffHelpdeskResolutionTarget? assigned;
    var result =
        'The ticket could not be verified for a claim. No claim was sent.';
    try {
      assigned = await _runtime.directory.claimReviewedStaffHelpdeskTicket(
        _school,
        review,
        cancel: cancel,
      );
      result =
          'At the next revision, the ticket is in progress and assigned to you.';
    } on StaffHelpdeskClaimFailure catch (error) {
      if (error.issue != StaffHelpdeskClaimIssue.notSent) {
        readbackOnly = true;
        result =
            'The assignment could not be confirmed. Check the current record without resending.';
      }
    } catch (_) {
      // This known preflight failure is before the transport is handed a PUT.
    }
    if (!_accept(cancel)) return;
    setState(() {
      _operation = null;
      _readback = readbackOnly ? review : null;
      _resolutionTarget = assigned;
      _status = result;
    });
  }

  Future<void> _check(StaffHelpdeskClaimReview review) async {
    if (!_current || _operation != null || !identical(_readback, review)) {
      return;
    }
    final cancel = CancelToken();
    setState(() {
      _operation = cancel;
      _status = null;
    });
    StaffHelpdeskClaimRecord? record;
    try {
      record = await _runtime.directory.checkStaffHelpdeskClaim(
        _school,
        review,
        cancel: cancel,
      );
    } catch (_) {
      // Exact unavailable remains unconfirmed.
    }
    if (!_accept(cancel)) return;
    setState(() {
      _operation = null;
      _status = switch (record) {
        StaffHelpdeskClaimRecord.assigned =>
          'At the next revision, the ticket is in progress and assigned to you.',
        StaffHelpdeskClaimRecord.unchanged =>
          'The ticket is still open and unassigned at the reviewed revision.',
        StaffHelpdeskClaimRecord.different =>
          'The current record differs from the reviewed claim.',
        null => 'The current assignment could not be verified.',
      };
    });
  }

  Future<void> _reviewResolution(StaffHelpdeskResolutionTarget target) async {
    if (!_current ||
        _operation != null ||
        !identical(_resolutionTarget, target)) {
      return;
    }
    final cancel = CancelToken();
    setState(() {
      _operation = cancel;
      _status = null;
    });
    StaffHelpdeskResolutionReview? review;
    var invalidNote = false;
    try {
      review = await _runtime.directory.reviewOwnStaffHelpdeskResolution(
        _school,
        target,
        _resolutionDraft.text,
        cancel: cancel,
      );
    } on StaffHelpdeskResolutionFailure catch (error) {
      invalidNote = error.issue == StaffHelpdeskResolutionIssue.invalidNote;
    } catch (_) {
      // The selected private ticket could not be reverified.
    }
    if (!_accept(cancel)) return;
    setState(() {
      _operation = null;
      if (review == null) {
        if (!invalidNote) _forgetResolution();
        _status = invalidNote
            ? 'Enter a nonempty plain-text resolution of up to 2,400 characters.'
            : 'This assignment could not be verified. No resolution was sent.';
      } else {
        _resolutionReview = review;
      }
    });
  }

  Future<void> _confirmResolution(StaffHelpdeskResolutionReview review) async {
    if (!_current ||
        _operation != null ||
        !identical(_resolutionReview, review)) {
      return;
    }
    final cancel = CancelToken();
    setState(() {
      _operation = cancel;
      _forgetResolution();
      _status = null;
    });
    var checkOnly = false;
    var status =
        'This assignment could not be verified. No resolution was sent.';
    try {
      await _runtime.directory.resolveReviewedOwnStaffHelpdeskTicket(
        _school,
        review,
        cancel: cancel,
      );
      status = 'The ticket is resolved and the reviewed note is recorded.';
    } on StaffHelpdeskResolutionFailure catch (error) {
      checkOnly =
          error.issue == StaffHelpdeskResolutionIssue.unconfirmed ||
          error.issue == StaffHelpdeskResolutionIssue.alreadyAttempted;
      if (checkOnly) {
        status =
            'The resolution could not be confirmed. Check the current record without resending.';
      }
    } catch (_) {
      // An exception not marked uncertain happens before dispatch.
    }
    if (!_accept(cancel)) return;
    setState(() {
      _operation = null;
      _resolutionCheck = checkOnly ? review : null;
      _status = status;
    });
  }

  Future<void> _checkResolution(StaffHelpdeskResolutionReview review) async {
    if (!_current ||
        _operation != null ||
        !identical(_resolutionCheck, review)) {
      return;
    }
    final cancel = CancelToken();
    setState(() {
      _operation = cancel;
      _status = null;
    });
    StaffHelpdeskResolutionRecord? record;
    try {
      record = await _runtime.directory.checkOwnStaffHelpdeskResolution(
        _school,
        review,
        cancel: cancel,
      );
    } catch (_) {
      // This exact read cannot currently prove a resolution.
    }
    if (!_accept(cancel)) return;
    setState(() {
      _operation = null;
      if (record == StaffHelpdeskResolutionRecord.recorded) {
        _resolutionCheck = null;
      }
      _status = switch (record) {
        StaffHelpdeskResolutionRecord.recorded =>
          'The current record contains the reviewed resolution. This check cannot tell which request changed it.',
        StaffHelpdeskResolutionRecord.unchanged =>
          'The ticket is still in progress at the reviewed revision. No resolution was resent.',
        StaffHelpdeskResolutionRecord.different =>
          'The current record differs from the reviewed resolution. No resolution was resent.',
        null =>
          'The current resolution could not be verified. No resolution was resent.',
      };
    });
  }


  Future<void> _prepareRelease(StaffHelpdeskResolutionTarget target) async {
    if (!_current || _operation != null || !identical(_resolutionTarget,target) ||
        !_runtime.directory.canOfferReviewedStaffOwnRelease(_school,target)) {
      return;
    }
    final request=CancelToken();
    setState(() {
      _operation=request;
      _status=null;
      _clearNotes();
      _resolutionDraft.clear();
    });
    ReviewedStaffOwnRelease? review;
    try {
      review=await _runtime.directory.reviewOwnStaffHelpdeskRelease(_school,target,cancel:request);
    } catch (_) {
      // Missing own authority or exact native revision never enables release.
    }
    if (!_accept(request)) {review?.forget();return;}
    setState(() {
      _operation=null;
      _releaseReview=review;
      if(review==null)_status='Your exact own claim could not be verified. No release was sent.';
    });
  }

  Future<void> _confirmRelease(ReviewedStaffOwnRelease review,{bool checkOnly=false}) async {
    if(!_current||_operation!=null||!identical(_releaseReview,review)||
        (checkOnly?_releaseOutcome!=StaffOwnReleaseOutcome.uncertain:_releaseOutcome!=null)){
      return;
    }
    final request=CancelToken();
    setState(() {
      _operation=request;
      _status=null;
      _clearNotes();
      _resolutionTarget=null;
      _resolutionReview=null;
      _resolutionCheck=null;
      _resolutionDraft.clear();
    });
    final outcome=checkOnly
        ? await _runtime.directory.checkReviewedStaffOwnRelease(_school,review,cancel:request)
        : await _runtime.directory.confirmReviewedStaffOwnRelease(_school,review,cancel:request);
    if(!_accept(request))return;
    setState(() {
      _operation=null;
      _releaseOutcome=outcome;
      _status=switch(outcome){
        StaffOwnReleaseOutcome.recorded=>'Exact voluntary claim release recorded and independently verified.',
        StaffOwnReleaseOutcome.observed=>'Matching historical own release evidence observed. This does not establish which submission created it.',
        StaffOwnReleaseOutcome.notSent=>'The exact current claim changed or is unavailable. No release was sent.',
        StaffOwnReleaseOutcome.uncertain=>'The release could not be confirmed. It may have committed. Check recorded evidence only; do not resend.',
      };
      if(outcome!=StaffOwnReleaseOutcome.uncertain){
        review.forget();
        _releaseReview=null;
      }
    });
  }

  Future<void> _loadNotes(
    StaffHelpdeskResolutionTarget target,
    StaffClaimNoteCursor? cursor,
  ) async {
    if (!_current ||
        _operation != null ||
        !identical(_resolutionTarget, target)) {
      return;
    }
    final request = CancelToken();
    setState(() {
      _operation = request;
      _notesOpen = true;
      _notesPage = null;
      _notesCursor = cursor;
    });
    StaffClaimNotesPage? verified;
    try {
      verified = await _runtime.directory.readClaimedStaffHelpdeskNotes(
        _school,
        target,
        after: cursor,
        cancel: request,
      );
    } catch (_) {
      // An unverified current assignment cannot reveal stale note content.
    }
    if (!_accept(request)) return;
    setState(() {
      _operation = null;
      _notesPage = verified;
    });
  }

  Widget _viewNotes(StaffHelpdeskResolutionTarget target) {
    final page = _notesPage;
    final reading = _operation != null;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const _Heading('Private follow-up notes', 'Read only'),
        if (reading)
          const LinearProgressIndicator(semanticsLabel: 'Checking notes')
        else if (page == null) ...[
          const Text('Could not verify the notes for this assigned ticket.'),
          OutlinedButton(
            onPressed: () => _loadNotes(target, _notesCursor),
            child: const Text('Retry this note page'),
          ),
        ] else ...[
          if (page.notes.isEmpty)
            const Text('No notes were returned on this page.'),
          for (final note in page.notes)
            Card(
              child: ListTile(
                title: Text(
                  note.author == HelpdeskNoteAuthor.support
                      ? 'School support'
                      : 'Ticket creator',
                ),
                subtitle: Text(note.body),
              ),
            ),
          if (_notesCursor != null)
            OutlinedButton(
              onPressed: () => _loadNotes(target, null),
              child: const Text('First note page'),
            ),
          if (page.next case final next?)
            OutlinedButton(
              onPressed: () => _loadNotes(target, next),
              child: const Text('Next note page'),
            ),
        ],
        OutlinedButton(
          onPressed: _back,
          child: const Text('Back to this claimed request'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    if (_knownReleaseOpen && _school.canClaimStaffHelpdeskTicket) {
      return _KnownOwnHelpdeskReleasePane(school:_school,runtime:_runtime,close:_closeKnownRelease);
    }
    if (_recoveryOpen && _school.canReviewStaffHelpdeskRecovery) {
      return _StaffHelpdeskRecoveryPane(
        school: _school,
        runtime: _runtime,
        close: _closeRecovery,
      );
    }
    final page = _page;
    final review = _review;
    final readback = _readback;
    final target = _resolutionTarget;
    final resolutionReview = _resolutionReview;
    final resolutionCheck = _resolutionCheck;
    final releaseReview = _releaseReview;
    final releaseOutcome = _releaseOutcome;
    final blocked = target!=null&&_runtime.directory.staffOwnReleaseBlocksTarget(_school,target);
    if (_notesOpen && target != null) return _viewNotes(target);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _Heading(
          'Staff helpdesk queue',
          '${_school.displayName} · Open requests',
        ),
        if (_status case final status?)
          Semantics(liveRegion: true, child: Text(status)),
        if (_operation != null)
          const LinearProgressIndicator(semanticsLabel: 'Checking helpdesk'),
        if (_selection == null && _operation == null) ...[
          OutlinedButton(
            onPressed: () => _load(null),
            child: const Text('Refresh open requests'),
          ),
          if (page?.canReviewClaims == true && _school.canClaimStaffHelpdeskTicket)
            OutlinedButton(
              onPressed: () => setState(() {
                _page = null;
                _status = null;
                _knownReleaseOpen = true;
              }),
              child: const Text('Review release of a known own claim'),
            ),
          if (page != null && _school.canReviewStaffHelpdeskRecovery)
            OutlinedButton(
              onPressed: () => setState(() {
                _page = null;
                _status = null;
                _recoveryOpen = true;
              }),
              child: const Text('Review return of a known claim'),
            ),
          if (page != null) ...[
            if (page.items.isEmpty)
              const Text('No open requests were returned for this page.'),
            for (final item in page.items)
              Card(
                child: ListTile(
                  title: Text(item.title),
                  subtitle: Text(item.category),
                  trailing:
                      page.canReviewClaims &&
                          _runtime.directory.canOfferStaffHelpdeskClaim(
                            _school,
                            item,
                          )
                      ? TextButton(
                          onPressed: () => _prepare(item),
                          child: const Text('Review claim'),
                        )
                      : null,
                ),
              ),
            if (page.next case final next?)
              OutlinedButton(
                onPressed: () => _load(next),
                child: const Text('Next open requests'),
              ),
          ],
        ],
        if (review != null) ...[
          Text(review.item.title),
          Text(review.item.category),
          Text('Open · Revision ${review.item.revision}'),
          const Text('Claim only this request and assign it to your account.'),
          if(_runtime.directory.canOfferStaffHelpdeskClaim(_school,review.item))
            FilledButton(
              onPressed: () => _claim(review),
              child: const Text('Confirm exact claim'),
            )else const Text('An exact helpdesk change is unresolved; no new claim is offered.'),
        ],
        if (readback != null) ...[
          const Text(
            'This checks the current record. It cannot tell which request changed it.',
          ),
          OutlinedButton(
            onPressed: _operation == null ? () => _check(readback) : null,
            child: const Text('Check this exact claim'),
          ),
        ],
        if (target != null &&
            resolutionReview == null && releaseReview==null &&
            _operation == null) ...[
          if(blocked)
            const Text('An earlier exact helpdesk change is unresolved for this ticket. Check recorded evidence only.')
          else ...[
          OutlinedButton(
            onPressed: () => _loadNotes(target, null),
            child: const Text('Read private follow-up notes'),
          ),
          TextField(
            controller: _resolutionDraft,
            decoration: const InputDecoration(labelText: 'Resolution note'),
            maxLines: 4,
            maxLength: 2400,
          ),
          const Text(
            'The requester can read a recorded resolution in their private ticket.',
          ),
          OutlinedButton(
            onPressed: () => _reviewResolution(target),
            child: const Text('Review resolution'),
          ),
          if(_runtime.directory.canOfferReviewedStaffOwnRelease(_school,target))
            OutlinedButton(onPressed:()=>_prepareRelease(target),
              child:const Text('Review voluntary release of my claim')),
          ],
        ],
        if (resolutionReview != null && _operation == null) ...[
          Text(resolutionReview.title),
          Text('In progress · Revision ${resolutionReview.revision}'),
          const Text('Review the note before resolving this exact ticket.'),
          SelectableText(resolutionReview.note),
          if(!blocked)FilledButton(
            onPressed: () => _confirmResolution(resolutionReview),
            child: const Text('Confirm exact resolution'),
          )else const Text('An exact helpdesk change is unresolved; no new resolution is offered.'),
          OutlinedButton(
            onPressed: () => setState(() => _resolutionReview = null),
            child: const Text('Edit resolution note'),
          ),
        ],

        if(releaseReview!=null&&_operation==null)...[
          Text('Exact reviewed own claim · Revision ${releaseReview.revision}'),
          const Text('Return only your reviewed claim to the queue. No new assignee, resolution or message change is submitted.'),
          if(releaseOutcome==null)...[
            FilledButton(onPressed:()=>_confirmRelease(releaseReview),
              child:const Text('Confirm exact voluntary release')),
            OutlinedButton(onPressed:()=>setState(() {
              releaseReview.forget();_releaseReview=null;
            }),child:const Text('Keep my claim')),
          ]else if(releaseOutcome==StaffOwnReleaseOutcome.uncertain)
            OutlinedButton(onPressed:()=>_confirmRelease(releaseReview,checkOnly:true),
              child:const Text('Check recorded own release only')),
        ],
        if(releaseOutcome==StaffOwnReleaseOutcome.recorded||releaseOutcome==StaffOwnReleaseOutcome.observed)
          const Text('Historical release evidence is not proof that this ticket is currently open or assigned to anyone.'),
        if (resolutionCheck != null)
          OutlinedButton(
            onPressed: _operation == null
                ? () => _checkResolution(resolutionCheck)
                : null,
            child: const Text('Check this exact resolution'),
          ),
        if (_selection != null && _operation == null)
          OutlinedButton(
            onPressed: _back,
            child: const Text('Back to open requests'),
          ),
      ],
    );
  }
}

class _StaffHelpdeskRecoveryPane extends StatefulWidget {
  const _StaffHelpdeskRecoveryPane({
    required this.school,
    required this.runtime,
    required this.close,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback close;

  @override
  State<_StaffHelpdeskRecoveryPane> createState() =>
      _StaffHelpdeskRecoveryPaneState();
}

class _StaffHelpdeskRecoveryPaneState extends State<_StaffHelpdeskRecoveryPane> {
  final _reference = TextEditingController();
  CancelToken? _recoveryRequest;
  late final int _generation, _epoch;
  StaffHelpdeskRecoveryReview? _review;
  StaffHelpdeskRecoveryOutcome? _outcome;
  bool _busy = false;
  bool _unavailable = false;

  bool get _current {
    final session = widget.runtime.session;
    return mounted &&
        session.phase == SessionPhase.signedIn &&
        !session.protectedReadsSuspended &&
        session.generation == _generation &&
        session.protectedReadEpoch == _epoch;
  }

  @override
  void initState() {
    super.initState();
    _generation = widget.runtime.session.generation;
    _epoch = widget.runtime.session.protectedReadEpoch;
  }

  @override
  void dispose() {
    _recoveryRequest?.cancel();
    _reference.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    if (!_current || _busy || _review != null || _outcome != null) return;
    final request = _recoveryRequest = CancelToken();
    final ref = _reference.text.trim();
    _reference.clear();
    setState(() {
      _busy = true;
      _unavailable = false;
    });
    StaffHelpdeskRecoveryReview? result;
    try {
      result = await widget.runtime.directory.reviewKnownStaffHelpdeskRecovery(
        widget.school,
        ref,
        cancel: request,
      );
    } catch (_) {
      // An unavailable reference must not be described as absent or denied.
    }
    if (!_current || !identical(_recoveryRequest, request)) return;
    setState(() {
      _recoveryRequest = null;
      _busy = false;
      _review = result;
      _unavailable = result == null;
    });
  }

  Future<void> _confirm() async {
    final review = _review;
    if (!_current || _busy || review == null || _outcome != null) return;
    final request = _recoveryRequest = CancelToken();
    setState(() {
      _busy = true;
      _review = null;
    });
    final outcome = await widget.runtime.directory.returnKnownStaffHelpdeskToQueue(
      widget.school,
      review,
      cancel: request,
    );
    if (!_current || !identical(_recoveryRequest, request)) return;
    setState(() {
      _recoveryRequest = null;
      _busy = false;
      _outcome = outcome;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    if (_busy) {
      return _Notice(
        'Checking the exact claim',
        'No other helpdesk request will be opened.',
        actions: [('Back to open requests', widget.close)],
      );
    }
    final outcome = _outcome;
    if (outcome != null) {
      final (title, body) = switch (outcome) {
        StaffHelpdeskRecoveryOutcome.confirmed => (
          'Return to queue verified',
          'The reviewed change returned this claim to the open queue without assigning it.',
        ),
        StaffHelpdeskRecoveryOutcome.unconfirmed => (
          'Return to queue could not be verified',
          'The return may have been recorded. Do not resend it from this review.',
        ),
        StaffHelpdeskRecoveryOutcome.notSent => (
          'No return was sent',
          'The claim could not be reviewed at the same revision.',
        ),
      };
      return _Notice(
        title,
        body,
        actions: [('Back to open requests', widget.close)],
      );
    }
    if (_review case final review?) {
      return _Notice(
        'Review return to open queue',
        'Revision ${review.revision}. The current assignee can no longer manage this claim. '
            'This does not assign the request or change its contents.',
        actions: [
          ('Confirm exact return', _confirm),
          ('Back to open requests', widget.close),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const _Heading(
          'Check a known helpdesk claim',
          'Only enter a reference you already have for this school.',
        ),
        TextField(
          controller: _reference,
          autocorrect: false,
          enableSuggestions: false,
          maxLength: 36,
          decoration: const InputDecoration(labelText: 'Known claim reference'),
        ),
        if (_unavailable)
          Semantics(
            liveRegion: true,
            child: const Text('This claim could not be reviewed for return.'),
          ),
        OutlinedButton(onPressed: _check, child: const Text('Review reference')),
        TextButton(
          onPressed: widget.close,
          child: const Text('Back to open requests'),
        ),
      ],
    );
  }
}

class _KnownOwnHelpdeskReleasePane extends StatefulWidget {
  const _KnownOwnHelpdeskReleasePane({required this.school,required this.runtime,required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback close;
  @override
  State<_KnownOwnHelpdeskReleasePane> createState()=>_KnownOwnHelpdeskReleasePaneState();
}

class _KnownOwnHelpdeskReleasePaneState extends State<_KnownOwnHelpdeskReleasePane> {
  final _reference=TextEditingController();
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  ReviewedStaffOwnRelease? _review;
  StaffOwnReleaseOutcome? _outcome;
  CancelToken? _pending;
  bool _unavailable=false;

  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
      _school.canClaimStaffHelpdeskTicket&&_session.phase==SessionPhase.signedIn&&
      !_session.protectedReadsSuspended&&_session.generation==_generation&&_session.protectedReadEpoch==_epoch;

  @override
  void initState(){
    super.initState();
    _session.addListener(_privacyChanged);
  }
  void _clear(){
    _pending?.cancel();_pending=null;_review?.forget();_review=null;_outcome=null;
    _reference.clear();_unavailable=false;
  }
  void _privacyChanged(){if(mounted&&!_current)setState(_clear);}
  @override
  void didUpdateWidget(covariant _KnownOwnHelpdeskReleasePane oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!_current)_clear();
  }
  @override
  void dispose(){
    _session.removeListener(_privacyChanged);_clear();_reference.dispose();super.dispose();
  }
  bool _accept(CancelToken request)=>_current&&identical(_pending,request)&&!request.isCancelled;

  Future<void> _prepare()async{
    if(!_current||_pending!=null||_review!=null||_outcome!=null)return;
    final reference=_reference.text;
    _reference.clear();
    FocusScope.of(context).unfocus();
    final request=CancelToken();
    setState((){_pending=request;_unavailable=false;});
    ReviewedStaffOwnRelease? review;
    try {
      review=await _runtime.directory.reviewKnownOwnStaffHelpdeskRelease(_school,reference,cancel:request);
    } catch (_) {
      // Unavailable exact own evidence never establishes another actor or ticket existence.
    }
    if(!_accept(request)){review?.forget();return;}
    setState((){_pending=null;_review=review;_unavailable=review==null;});
  }

  Future<void> _confirm({bool checkOnly=false})async{
    final review=_review;
    if(!_current||_pending!=null||review==null||
        (checkOnly?_outcome!=StaffOwnReleaseOutcome.uncertain:_outcome!=null)){
      return;
    }
    final request=CancelToken();
    setState(()=>_pending=request);
    final outcome=checkOnly
        ? await _runtime.directory.checkReviewedStaffOwnRelease(_school,review,cancel:request)
        : await _runtime.directory.confirmReviewedStaffOwnRelease(_school,review,cancel:request);
    if(!_accept(request))return;
    setState((){
      _pending=null;_outcome=outcome;
      if(outcome!=StaffOwnReleaseOutcome.uncertain){review.forget();_review=null;}
    });
  }

  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final review=_review,outcome=_outcome;
    return ListView(padding:const EdgeInsets.all(16),children:[
      _Heading('Known own helpdesk claim',_school.displayName),
      const Text('Enter one already known exact ticket reference. Only a current own claim can be reviewed. '
          'No ticket text, assignee identity, list or search is available.'),
      if(_pending!=null)
        const LinearProgressIndicator(semanticsLabel:'Checking exact own release')
      else if(outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          StaffOwnReleaseOutcome.recorded=>'Exact voluntary claim release recorded and independently verified.',
          StaffOwnReleaseOutcome.observed=>'Matching historical own release evidence observed. This does not establish which submission created it.',
          StaffOwnReleaseOutcome.notSent=>'The exact own claim could not be verified. No release was sent.',
          StaffOwnReleaseOutcome.uncertain=>'The release could not be confirmed. It may have committed. Check recorded evidence only; do not resend.',
        })),
        if(outcome==StaffOwnReleaseOutcome.uncertain)
          OutlinedButton(onPressed:()=>_confirm(checkOnly:true),child:const Text('Check recorded own release only'))
        else if(outcome==StaffOwnReleaseOutcome.recorded||outcome==StaffOwnReleaseOutcome.observed)
          const Text('Historical release evidence is not proof that this ticket is currently open or assigned to anyone.'),
      ]else if(review!=null)...[
        Text('Exact current own claim reviewed · Revision ${review.revision}'),
        const Text('Confirm only this voluntary return of your own reviewed claim to the queue. '
            'No new assignee, resolution or message change is submitted.'),
        FilledButton(onPressed:_confirm,child:const Text('Confirm exact voluntary release')),
        OutlinedButton(onPressed:()=>setState(_clear),child:const Text('Keep my claim')),
      ]else ...[
        if(_unavailable)
          const Text('The exact current own claim could not be verified. No release was sent.'),
        TextField(controller:_reference,maxLength:36,autocorrect:false,enableSuggestions:false,
            decoration:const InputDecoration(labelText:'Known exact own ticket UUID')),
        OutlinedButton(onPressed:_prepare,child:const Text('Inspect known own claim')),
      ],
      OutlinedButton(onPressed:widget.close,child:const Text('Back to open requests')),
    ]);
  }
}
