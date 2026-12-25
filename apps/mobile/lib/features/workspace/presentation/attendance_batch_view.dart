part of 'workspace_screen.dart';

typedef _BatchTools = ({
  Future<AttendanceBatchSheet> Function(
    DateTime,
    AttendanceBatchCursor?,
    CancelToken,
  )
  load,
  Future<OrdinaryAttendanceSave> Function(
    AttendanceBatchSheet,
    Map<AttendanceBatchLearner, AttendanceStatus>,
    CancelToken,
    VoidCallback,
  )
  save,
  Future<AttendancePage> Function(DateTime, OrdinaryAttendanceSave, CancelToken)
  official,
});

class _AttendanceBatchView extends StatefulWidget {
  const _AttendanceBatchView({
    required this.tools,
    required this.session,
    required this.title,
    required this.section,
    required this.date,
    required this.onSaved,
    required this.exitAndRefresh,
    required this.exitAfterInterrupted,
    this.reviewed,
    this.onReviewedSaved,
    super.key,
  });

  final _BatchTools tools;
  final _ReviewedBatchActions? reviewed;
  final ValueChanged<ReviewedAttendanceReceipt>? onReviewedSaved;
  final WorkspaceSession session;
  final String title;
  final String section;
  final DateTime date;
  final ValueChanged<OrdinaryAttendanceSave> onSaved;
  final VoidCallback exitAndRefresh,exitAfterInterrupted;

  @override
  State<_AttendanceBatchView> createState() => _AttendanceBatchViewState();
}

class _AttendanceBatchViewState extends State<_AttendanceBatchView> {
  AttendanceBatchCursor? _page;
  AttendanceBatchSheet? _sheet;
  Map<AttendanceBatchLearner, AttendanceStatus> _draft = {};
  CancelToken? _request;
  Object? _loadError;
  AttendanceBatchIssue? _saveError;
  String? _draftMessage;
  bool _reviewing = false;
  bool _discardPrompt = false;
  bool _saving = false;
  PendingReviewedAttendance? _pendingProof;
  String? _receiptMessage;
  bool _receiptRequiresSignIn = false;
  bool _leaveReceiptPrompt = false;
  late final int _openingAccount;
  late final int _openingEpoch;
  AccessLease? _draftLease;
  VoidCallback? _draftCleanup;
  Map<AttendanceBatchLearner, AttendanceStatus>? _retainingRefreshDraft;
  bool _draftAccessChanged = false;
  bool _confirmationInterrupted = false;
  VoidCallback? _confirmationScopeCleanup;
  CancelToken? _confirmationScopeOwner;
  bool _confirmationDispatched = false;

  @override
  void initState() {
    super.initState();
    _openingAccount = widget.session.generation;
    _openingEpoch = widget.session.protectedReadEpoch;
    _load(null);
  }

  bool _current(CancelToken request, int account, int epoch) =>
      mounted &&
      identical(request, _request) &&
      !request.isCancelled &&
      widget.session.generation == account &&
      widget.session.protectedReadEpoch == epoch &&
      !widget.session.protectedReadsSuspended;

  bool get _draftLeaseCurrent {
    final lease = _draftLease;
    return lease != null && widget.session.isCurrentBearer(lease);
  }

  void _releaseDraftLease() {
    _draftCleanup?.call();
    _draftCleanup = null;
    _draftLease = null;
  }

  bool get _openingScopeCurrent =>
      widget.session.phase == SessionPhase.signedIn &&
      widget.session.generation == _openingAccount &&
      widget.session.protectedReadEpoch == _openingEpoch &&
      !widget.session.protectedReadsSuspended;

  void _stopConfirmationScopeWatch([CancelToken? owner]) {
    if (owner != null && !identical(owner, _confirmationScopeOwner)) return;
    _confirmationScopeCleanup?.call();
    _confirmationScopeCleanup = null;
    _confirmationScopeOwner = null;
    _confirmationDispatched = false;
  }

  void _markConfirmationDispatched(CancelToken request) {
    if (identical(_confirmationScopeOwner, request) &&
        identical(_request, request)) {
      _confirmationDispatched = true;
    }
  }

  // A confirmed operation outlives same-epoch bearer rotation, but not
  // a raw protected-scope loss. Own a synchronous generation/epoch cleanup
  // before preflight begins, independent of the exact-bearer draft hook.
  void _watchConfirmationScope(CancelToken request, AccessLease lease) {
    _stopConfirmationScopeWatch();
    _confirmationScopeOwner = request;
    _confirmationScopeCleanup =
        widget.session.registerProtectedScopeCleanup(lease, () {
          if (mounted &&
              identical(_request, request) &&
              _saving &&
              _pendingProof == null) {
            setState(() => _clearDraftAccess(scopeInvalidated: true));
          }
        });
  }

  // Scrub owned draft data synchronously even if the parent receives no
  // session notification. Same-epoch bearer rotation keeps a confirmed
  // save's existing result or uncertainty path. Lost protected scope cannot
  // expose its result or reopen its original reviewed plan.
  void _clearDraftAccess({bool scopeInvalidated = false}) {
    if (_saving &&
        _pendingProof == null &&
        _request != null &&
        (scopeInvalidated || !_openingScopeCurrent)) {
      // Before the exact data-layer HTTP boundary, preserve the existing
      // preflight cancellation. Once that boundary was entered, the result
      // is uncertain and presentation must not cancel the transport.
      if (!_confirmationDispatched) _request?.cancel();
      // Late callbacks cannot match the detached request.
      _stopConfirmationScopeWatch(_request);
      _confirmationInterrupted = true;
      _saving = false;
      _request = null;
      _saveError = null;
    }
    _releaseDraftLease();
    _retainingRefreshDraft?.clear();
    _retainingRefreshDraft = null;
    _sheet = null;
    _draft.clear();
    _draft = {};
    _draftMessage = null;
    _reviewing = false;
    _discardPrompt = false;
    _draftAccessChanged = true;
    if (!_saving && _pendingProof == null && !_confirmationInterrupted) {
      _request?.cancel();
      _request = null;
    }
  }

  void _forget() {
    final lostDispatchedConfirmation =
        _saving &&
        _pendingProof == null &&
        _confirmationDispatched &&
        !_openingScopeCurrent;
    _stopConfirmationScopeWatch();
    if (!lostDispatchedConfirmation) _request?.cancel();
    _releaseDraftLease();
    _retainingRefreshDraft?.clear();
    _retainingRefreshDraft = null;
    _sheet = null;
    _draft.clear();
    _draft = {};
    _pendingProof = null;
    _receiptMessage = null;
    _discardPrompt = false;
    _leaveReceiptPrompt = false;
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  bool get _idleDraftContext =>
      _draftLeaseCurrent &&
      _sheet?.closed == false &&
      _request == null &&
      !_saving &&
      _loadError == null &&
      _pendingProof == null &&
      !_receiptRequiresSignIn &&
      widget.session.phase == SessionPhase.signedIn &&
      widget.session.generation == _openingAccount &&
      widget.session.protectedReadEpoch == _openingEpoch &&
      !widget.session.protectedReadsSuspended;

  bool get _activeUnsentEditor => _idleDraftContext && _saveError == null;

  // Only this exact failure proves the confirmation stopped before dispatch.
  // Stale/policy errors can also follow a server response, and uncertainty,
  // denial or lost scope must never be recast as an unsent draft.
  bool get _preDispatchUnavailableDraft =>
      _idleDraftContext &&
      _saveError == AttendanceBatchIssue.unavailableBeforeWrite &&
      _draft.isNotEmpty;

  bool get _canDiscardSelections =>
      _activeUnsentEditor || _preDispatchUnavailableDraft;

  static const _onlineOnly =
      'Online only. Unsaved selections are lost when this screen closes.';

  bool _handleBack() {
    if (_confirmationInterrupted) return true;
    // Keep the exact reviewed operation in this session until it resolves or
    // the staff member explicitly chooses to return without checking it.
    if (widget.reviewed != null && (_saving || _pendingProof != null)) {
      if (_leaveReceiptPrompt) _keepReceiptCheck();
      return true;
    }
    if (_preDispatchUnavailableDraft) {
      if (_discardPrompt) {
        _keepSelections();
      } else {
        setState(() => _discardPrompt = true);
      }
      return true;
    }
    switch (attendanceDraftBackAction(
      activeUnsentEditor: _activeUnsentEditor,
      fromPreview: _reviewing,
      discardPromptOpen: _discardPrompt,
      selectedCount: _draft.length,
    )) {
      case AttendanceDraftBackAction.leave:
        return false;
      case AttendanceDraftBackAction.returnToSelections:
        _keepSelections();
        return true;
      case AttendanceDraftBackAction.confirmDiscard:
        setState(() => _discardPrompt = true);
        return true;
    }
  }

  void _keepSelections() => setState(() {
    _reviewing = false;
    _discardPrompt = false;
  });

  void _discardSelectionsAndReturn() {
    if (!_discardPrompt || !_canDiscardSelections) return;
    widget.exitAndRefresh();
  }

  void _returnFromFailure() {
    if (_preDispatchUnavailableDraft) {
      setState(() => _discardPrompt = true);
    } else {
      widget.exitAndRefresh();
    }
  }

  bool _backFromPreview() {
    if (!_reviewing || _saving || _saveError != null) return false;
    _keepSelections();
    return true;
  }

  Future<void> _load(AttendanceBatchCursor? page, {bool retain = false}) async {
    _request?.cancel();
    _retainingRefreshDraft?.clear();
    final canRetain = retain && _draftLeaseCurrent;
    final previous = canRetain ? _sheet : null;
    final pending = canRetain
        ? _draft
        : <AttendanceBatchLearner, AttendanceStatus>{};
    _retainingRefreshDraft = pending;
    final request = CancelToken();
    final account = widget.session.generation;
    final epoch = widget.session.protectedReadEpoch;
    setState(() {
      _page = page;
      _sheet = null;
      _draft = {};
      _request = request;
      _loadError = null;
      _saveError = null;
      _draftMessage = null;
      _reviewing = false;
      _discardPrompt = false;
      _draftAccessChanged = false;
    });
    try {
      final lease = await widget.session.access();
      if (!_current(request, account, epoch)) return;
      if (!widget.session.isCurrentBearer(lease)) {
        setState(_clearDraftAccess);
        return;
      }
      _releaseDraftLease();
      _draftLease = lease;
      _draftCleanup = widget.session.registerAccessCleanup(lease, () {
        if (mounted && identical(_draftLease, lease)) {
          setState(_clearDraftAccess);
        }
      });
      final load = widget.reviewed?.load ?? widget.tools.load;
      final sheet = await load(widget.date, page, request);
      if (!_current(request, account, epoch)) return;
      if (!_draftLeaseCurrent) {
        setState(_clearDraftAccess);
        return;
      }
      setState(() {
        _sheet = sheet;
        _request = null;
        if (previous != null && pending.isNotEmpty && !sheet.closed) {
          _draft = sheet.retainUnchangedDraft(previous, pending);
          final removed = pending.length - _draft.length;
          _draftMessage = removed == 0
              ? 'Your draft was kept. Review it against the refreshed attendance before confirming.'
              : '$removed selection(s) were cleared because attendance, eligibility or school policy changed.';
        }
      });
    } catch (error) {
      if (!_current(request, account, epoch)) return;
      setState(() {
        _releaseDraftLease();
        _request = null;
        _loadError = error;
      });
    } finally {
      pending.clear();
      if (identical(_retainingRefreshDraft, pending)) {
        _retainingRefreshDraft = null;
      }
    }
  }

  Future<void> _save() async {
    final sheet = _sheet;
    if (!_reviewing ||
        _saving ||
        _saveError != null ||
        sheet == null ||
        _draft.isEmpty) {
      return;
    }
    if (!_draftLeaseCurrent) {
      setState(_clearDraftAccess);
      return;
    }
    final choices = Map<AttendanceBatchLearner, AttendanceStatus>.of(_draft);
    final request = CancelToken();
    final account = widget.session.generation;
    final epoch = widget.session.protectedReadEpoch;
    setState(() {
      _request = request;
      _saving = true;
    });
    try {
      _watchConfirmationScope(request, _draftLease!);
      final reviewed = widget.reviewed;
      if (reviewed == null) {
        final saved = await widget.tools.save(
          sheet,
          choices,
          request,
          () => _markConfirmationDispatched(request),
        );
        if (!_current(request, account, epoch)) return;
        _request = null;
        _releaseDraftLease();
        _draft.clear();
        _draft = {};
        widget.onSaved(saved);
      } else {
        final receipt = await reviewed.save(
          sheet,
          choices,
          request,
          () => _markConfirmationDispatched(request),
        );
        if (!_current(request, account, epoch)) return;
        _request = null;
        _releaseDraftLease();
        _draft.clear();
        _draft = {};
        widget.onReviewedSaved!(receipt);
      }
    } on ReviewedAttendanceUnconfirmed catch (error) {
      if (!_current(request, account, epoch)) return;
      setState(() {
        _request = null;
        _saving = false;
        _releaseDraftLease();
        _sheet = null;
        _draft.clear();
        _draft = {};
        _reviewing = false;
        _pendingProof = error.pending;
        _receiptMessage = null;
      });
    } on AttendanceBatchFailure catch (failure) {
      if (!_current(request, account, epoch)) return;
      _failed(failure.issue);
    } catch (_) {
      if (!_current(request, account, epoch)) return;
      _failed(AttendanceBatchIssue.unconfirmed);
    } finally {
      // Finalize lost scope before releasing this request's cleanup, even
      // if the operation settled during a transition. Never attach a late result.
      if (mounted &&
          identical(_request, request) &&
          _saving &&
          _pendingProof == null &&
          !_openingScopeCurrent) {
        setState(_clearDraftAccess);
      }
      _stopConfirmationScopeWatch(request);
    }
  }

  Future<void> _checkReceipt() async {
    final pending = _pendingProof;
    final reviewed = widget.reviewed;
    if (_leaveReceiptPrompt ||
        _request != null ||
        pending == null ||
        reviewed == null) {
      return;
    }
    final request = CancelToken();
    final account = widget.session.generation;
    final epoch = widget.session.protectedReadEpoch;
    setState(() {
      _request = request;
      _saving = true;
      _receiptMessage = null;
    });
    try {
      final receipt = await reviewed.verify(pending, request);
      if (!_current(request, account, epoch)) return;
      if (receipt != null) {
        _request = null;
        _pendingProof = null;
        widget.onReviewedSaved!(receipt);
        return;
      }
      setState(() {
        _request = null;
        _saving = false;
        _receiptMessage =
            'No matching receipt was observed. This does not prove the original save failed.';
      });
    } catch (error) {
      if (!_current(request, account, epoch)) return;
      if (error is DirectoryFailure &&
          error.kind == DirectoryFailureKind.signInRequired) {
        setState(() {
          _request = null;
          _saving = false;
          _pendingProof = null;
          _receiptRequiresSignIn = true;
        });
        return;
      }
      final lostScope =
          error is DirectoryFailure &&
          (error.kind == DirectoryFailureKind.forbidden ||
              error.kind == DirectoryFailureKind.invalidDate);
      if (lostScope) {
        _pendingProof = null;
        _failed(AttendanceBatchIssue.unconfirmed);
      } else {
        setState(() {
          _request = null;
          _saving = false;
          _receiptMessage =
              'Could not check the receipt. The earlier save remains unconfirmed.';
        });
      }
    }
  }

  void _offerLeaveReceiptCheck() {
    if (_request != null || _saving || _pendingProof == null) return;
    setState(() => _leaveReceiptPrompt = true);
  }

  void _keepReceiptCheck() => setState(() => _leaveReceiptPrompt = false);

  void _closeReceiptCheck() {
    if (!_leaveReceiptPrompt || _request != null || _pendingProof == null) {
      return;
    }
    _leaveReceiptPrompt = false;
    _pendingProof = null;
    widget.exitAndRefresh();
  }

  Widget _pendingReceiptNotice() {
    if (_leaveReceiptPrompt) {
      return Semantics(
        key: const ValueKey('reviewed-attendance-exit-confirmation'),
        liveRegion: true,
        child: _Notice(
          'Close this attendance receipt check?',
          'The earlier save is still unconfirmed. Closing this check means '
              'you cannot check this receipt again from here. Review official '
              'attendance before making another change.',
          actions: [
            ('Keep receipt check', _keepReceiptCheck),
            ('Close receipt check and return', _closeReceiptCheck),
          ],
        ),
      );
    }
    final message =
        _receiptMessage ??
        'The batch may have reached the school. Checking the receipt does not resend the save.';
    return Semantics(
      liveRegion: true,
      child: _Notice(
        'Attendance save could not be confirmed',
        '$message Returning to official attendance closes this receipt check.',
        actions: [
          ('Check whether saved', _checkReceipt),
          ('Return to official attendance', _offerLeaveReceiptCheck),
        ],
      ),
    );
  }

  void _failed(AttendanceBatchIssue issue) {
    setState(() {
      _request = null;
      _saving = false;
      _saveError = issue;
      if (issue == AttendanceBatchIssue.accessLost ||
          issue == AttendanceBatchIssue.signedOut ||
          issue == AttendanceBatchIssue.unconfirmed) {
        _releaseDraftLease();
        _draft.clear();
        _draft = {};
        _sheet = null;
      }
    });
  }

  Widget _title(BuildContext context, String name) => _Heading(
    name,
    '${widget.title} · Section ${widget.section}\n'
    '${MaterialLocalizations.of(context).formatFullDate(widget.date)} (school date)',
  );

  @override
  Widget build(BuildContext context) {
    // Expiry has no notification of its own. A rebuild must not reveal a
    // stale draft or prompt even before another access call refreshes it.
    if (_draftLease != null && !_draftLeaseCurrent) _clearDraftAccess();
    if (_confirmationInterrupted) return _interruptedConfirmationNotice();
    if (_saving) return const _Busy();
    if (_receiptRequiresSignIn) {
      return Semantics(
        liveRegion: true,
        child: _Notice(
          'Attendance save could not be confirmed',
          'The batch may have reached the school. Your session is no longer accepted. '
              'Sign out and sign back in before checking official attendance.',
          actions: [('Sign out', widget.session.signOut)],
        ),
      );
    }
    if (_pendingProof != null) return _pendingReceiptNotice();
    if (_draftAccessChanged &&
        (_saveError == null ||
            _saveError == AttendanceBatchIssue.unavailableBeforeWrite)) {
      return Semantics(
        liveRegion: true,
        child: _Notice(
          'Attendance selections are no longer available',
          'Your access changed. Return to official attendance and reopen '
              'marking to check current access.',
          actions: [('Return to official attendance', widget.exitAndRefresh)],
        ),
      );
    }
    if (_discardPrompt && _preDispatchUnavailableDraft) {
      return _discardNotice();
    }
    if (_saveError case final issue?) return _failure(issue);
    if (_loadError case final error?) {
      return Semantics(
        liveRegion: true,
        child: _ErrorNotice(
          error,
          retry: () => _load(_page),
          signOut: widget.session.signOut,
          unavailableTitle: 'Attendance options could not be loaded',
        ),
      );
    }
    final sheet = _sheet;
    if (sheet == null) return const _Busy();
    if (sheet.closed) {
      return const _Notice(
        'Attendance marking is closed',
        'The published school calendar blocks attendance marking for this date.',
      );
    }
    if (_discardPrompt && _activeUnsentEditor) return _discardNotice();
    if (_reviewing) return _review(context);
    return _List(
      count: sheet.learners.length + 3,
      item: (context, index) {
        if (index == 0) {
          return _title(
            context,
            widget.reviewed == null
                ? 'Mark attendance'
                : 'Mark attendance with receipt',
          );
        }
        if (index == 1) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              const Text(
                'Choose each learner’s new status yourself. Unselected learners will not change.',
              ),
              const Text(_onlineOnly),
              if (sheet.requiresApprovalForExisting)
                const Text(
                  'Existing marks need an approved correction and cannot be changed here.',
                ),
              if (_draftMessage case final message?)
                Semantics(liveRegion: true, child: Text(message)),
              Semantics(
                liveRegion: true,
                child: Text('Selected: ${_draft.length} of up to 50'),
              ),
              FilledButton(
                onPressed: _draft.isEmpty
                    ? null
                    : () => setState(() => _reviewing = true),
                child: const Text('Review selected marks'),
              ),
              if (_draft.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() => _draft = {}),
                  child: const Text('Clear selected marks'),
                ),
            ],
          );
        }
        if (index == sheet.learners.length + 2) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (sheet.learners.isEmpty)
                const Text('No learners are available on this page.'),
              if (_page != null || sheet.next != null)
                const Text(
                  'Review or clear this page’s selections before moving to another roster page.',
                ),
              if (_page != null)
                OutlinedButton(
                  onPressed: _draft.isEmpty ? () => _load(null) : null,
                  child: const Text('First roster page'),
                ),
              if (sheet.next case final next?)
                OutlinedButton(
                  onPressed: _draft.isEmpty ? () => _load(next) : null,
                  child: const Text('Next roster page'),
                ),
            ],
          );
        }
        final learner = sheet.learners[index - 2];
        final editable = sheet.canEdit(learner);
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                Text(
                  learner.displayName,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text('Student number: ${learner.studentNumber}'),
                Text('Current: ${learner.status?.label ?? 'Not marked'}'),
                if (editable)
                  Semantics(
                    label: 'New status for ${learner.displayName}',
                    container: true,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final status in AttendanceStatus.values)
                          if (status != learner.status)
                            ChoiceChip(
                              label: Text(status.label),
                              selected: _draft[learner] == status,
                              onSelected: (selected) => setState(() {
                                if (selected) {
                                  _draft[learner] = status;
                                } else {
                                  _draft.remove(learner);
                                }
                              }),
                            ),
                      ],
                    ),
                  )
                else
                  const Text('Direct changes are unavailable for this mark.'),
              ],
            ),
          ),
        );
      },
    );
  }

  void _returnAfterInterruptedConfirmation() {
    // A raw resume does not notify this widget. The explicit action checks
    // the current account and unlock state again, and the official roster
    // performs its normal fresh online authorization/read.
    if (!_confirmationInterrupted ||
        widget.session.generation != _openingAccount ||
        widget.session.phase != SessionPhase.signedIn ||
        widget.session.protectedReadsSuspended) {
      return;
    }
    widget.exitAfterInterrupted();
  }

  Widget _interruptedConfirmationNotice() => Semantics(
    liveRegion: true,
    child: _Notice(
      'Attendance save outcome unavailable',
      'The request may have reached the school. Its result is no longer '
          'available here. After current access returns, check official '
          'attendance before making another change. Current marks do not '
          'prove what happened to this save.',
      actions: [
        ('Return to official attendance', _returnAfterInterruptedConfirmation),
      ],
    ),
  );

  Widget _discardNotice() {
    final count = _draft.length;
    return Semantics(
      liveRegion: true,
      child: _Notice(
        'Discard unsent selections?',
        '$count attendance ${count == 1 ? 'selection has' : 'selections have'} not been sent. Discard them to return to official attendance.',
        actions: [
          ('Keep selections', _keepSelections),
          ('Discard and return', _discardSelectionsAndReturn),
        ],
      ),
    );
  }

  Widget _review(BuildContext context) {
    final items = _draft.entries.toList();
    final count = items.length;
    return _List(
      count: count + 3,
      item: (context, index) {
        if (index == 0) return _title(context, 'Review attendance changes');
        if (index == 1) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Text(
                'Confirm $count selected ${count == 1 ? 'mark' : 'marks'}. All reviewed changes are sent together; other learners will not change.'
                '${widget.reviewed == null ? '' : ' This route requests a receipt for the exact batch.'}',
              ),
              const Text(_onlineOnly),
            ],
          );
        }
        if (index == count + 2) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FilledButton(
                onPressed: _save,
                child: Text(
                  'Confirm and save $count ${count == 1 ? 'mark' : 'marks'}',
                ),
              ),
              TextButton(
                onPressed: _backFromPreview,
                child: const Text('Back to selections'),
              ),
            ],
          );
        }
        final item = items[index - 2];
        return Card(
          child: ListTile(
            title: Text(item.key.displayName),
            subtitle: Text(
              'Student number: ${item.key.studentNumber}\n'
              '${item.key.status?.label ?? 'Not marked'} → ${item.value.label}',
            ),
          ),
        );
      },
    );
  }

  Widget _failure(AttendanceBatchIssue issue) {
    final (title, message) = switch (issue) {
      AttendanceBatchIssue.stale || AttendanceBatchIssue.invalidDraft => (
        'Attendance changed',
        'Nothing was saved. Refresh this roster page; only unchanged selections will be kept for another review.',
      ),
      AttendanceBatchIssue.policyChanged => (
        'Correction policy changed',
        'Nothing was saved. Refresh to check the current policy and review your selections again.',
      ),
      AttendanceBatchIssue.closed => (
        'Attendance marking is closed',
        'Nothing was saved. The school calendar currently blocks marking for this date.',
      ),
      AttendanceBatchIssue.accessLost => (
        'Attendance access is no longer available',
        'Your assignment no longer allows these changes.',
      ),
      AttendanceBatchIssue.signedOut => (
        'Your session is no longer accepted',
        'Sign in again before reviewing any attendance details.',
      ),
      AttendanceBatchIssue.unavailableBeforeWrite => (
        'Attendance could not be verified',
        'No save was attempted. Your selections are temporary. Refresh online '
            'to verify your roster and review any unchanged selections.',
      ),
      AttendanceBatchIssue.unconfirmed => (
        'Attendance save could not be confirmed',
        'The batch may have reached the school. Check official attendance before making any more changes.',
      ),
    };
    final canRetain =
        issue == AttendanceBatchIssue.stale ||
        issue == AttendanceBatchIssue.policyChanged ||
        issue == AttendanceBatchIssue.invalidDraft ||
        issue == AttendanceBatchIssue.unavailableBeforeWrite;
    return Semantics(
      liveRegion: true,
      child: _Notice(
        title,
        message,
        actions: [
          if (canRetain)
            ('Refresh and review draft', () => _load(_page, retain: true)),
          if (issue == AttendanceBatchIssue.signedOut)
            ('Sign out', widget.session.signOut)
          else
            ('Return to official attendance', _returnFromFailure),
        ],
      ),
    );
  }
}
