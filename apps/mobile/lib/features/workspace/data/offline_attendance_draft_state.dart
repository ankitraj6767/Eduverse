/// An unwired, memory-only transition model. This is neither an offline
/// entitlement nor an implementation of a journal, trusted clock, or client.
/// The callers of boundary methods must eventually be trusted adapters; a
/// caller-created value here is not evidence of identity or a server grant.
/// This guards one instance. Cross-instance/process exclusivity and durable
/// operation tombstones are prerequisites, not properties of this model.
library;

/// An identity-only local fixture handle. No embedded identifier, equality
/// override, or mapping to an authenticated or durable identity.
final class OfflineAttendanceHandle {}

typedef OfflineAttendanceScope = ({
  OfflineAttendanceHandle issuerActor,
  OfflineAttendanceHandle device,
  OfflineAttendanceHandle school,
  OfflineAttendanceHandle year,
  OfflineAttendanceHandle classId,
  String day,
});
typedef OfflineAttendanceContext = ({
  OfflineAttendanceScope scope,
  OfflineAttendanceHandle foregroundEpoch,
  Duration tick,
});
typedef OfflineAttendanceMark = ({
  OfflineAttendanceHandle learner,
  OfflineAttendanceStatus status,
  int expectedRevision,
});

enum OfflineAttendanceStatus { present, absent, late, excused }

enum OfflineAttendancePhase {
  editing,
  reviewed,
  journalPending,
  dispatchRecorded,
  verifyOnly,
  confirmedHistorically,
  closed,
}

enum OfflineAttendanceWriteResult { uncertain, conflict, denied }

enum OfflineAttendanceReceiptFailure { unavailable, denied }

enum _Intent { send, verify }

/// Request correlation only. An instance is not an authorization capability.
final class OfflineAttendanceProofRequest {
  OfflineAttendanceProofRequest._(this._intent, this._issuedAt);

  final _Intent _intent;
  final Duration _issuedAt;
}

/// Synchronous journal-boundary correlation. Neither this nor a successful
/// in-memory transition attests that bytes have been written.
final class OfflineAttendanceReady {
  OfflineAttendanceReady._(this._proofStartedAt);
  final Duration _proofStartedAt;
}

/// Correlation for a journal reservation. Keeping an old handle does not
/// retain its scope, operation identifier, or marks.
final class OfflineAttendanceJournalWork {
  OfflineAttendanceJournalWork._(this._proofStartedAt);
  final Duration _proofStartedAt;
  bool _payloadIssued = false;
}

/// Correlation for one send or verify intent. Keeping an old command does not
/// retain the payload, and the command is not a grant to execute anything.
sealed class OfflineAttendanceCommand {
  OfflineAttendanceCommand._(this._proofStartedAt, this._startedAt);

  final Duration _proofStartedAt;
  final Duration _startedAt;
  bool _payloadIssued = false;
}

/// A one-shot write intent, only from the matched journal acknowledgement.
final class OfflineAttendanceSendCommand extends OfflineAttendanceCommand {
  OfflineAttendanceSendCommand._(super.proofStartedAt, super.startedAt)
    : super._();
}

/// A read-only verification intent, never an input for dispatch.
final class OfflineAttendanceVerifyCommand extends OfflineAttendanceCommand {
  OfflineAttendanceVerifyCommand._(super.proofStartedAt, super.startedAt)
    : super._();
}

/// A transient snapshot for an exact current adapter boundary. An adapter
/// must not retain it across awaits, interruptions, or scope changes. The
/// model can deny future reads but cannot erase a snapshot already received.
typedef OfflineAttendancePayload = ({
  OfflineAttendanceScope scope,
  String operationId,
  List<OfflineAttendanceMark> marks,
});

/// Positive evidence about the historical operation; deliberately no marks,
/// revisions, inferred current attendance, or learner identifiers.
typedef OfflineAttendanceHistoricalReceipt = ({
  String operationId,
  int appliedCount,
});

final class OfflineAttendanceDraftState {
  OfflineAttendanceDraftState._(
    this._scope,
    this._foregroundEpoch,
    this._lastTick,
    this._expiresAt,
    this._operation,
    this._page,
  );

  static const _maxLearners = 50;
  // Do not evict old epochs: that would let them reenter. Close on overflow
  // rather than keeping an unbounded history or starting a new operation.
  static const _maxRetiredEpochs = 8;
  static const _maxLifetime = Duration(hours: 24);
  static const _proofLifetime = Duration(seconds: 30);
  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );
  static final _isoDay = RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$');

  /// The proposed first slice admits *one* bounded prepared page of unmarked
  /// learners only. Inputs are opaque; no roster metadata is stored here.
  /// The caller must supply a freshly resolved school-local day and an
  /// externally bounded monotonic expiry no later than that day's cutoff.
  static OfflineAttendanceDraftState? prepare({
    required OfflineAttendanceContext context,
    required Duration expiresAt,
    required String operationId,
    required List<({OfflineAttendanceHandle learner, int revision})> page,
  }) {
    if (!_validDay(context.scope.day) ||
        context.tick.isNegative ||
        expiresAt <= context.tick ||
        expiresAt - context.tick > _maxLifetime ||
        !_uuid.hasMatch(operationId) ||
        operationId.length != 36 ||
        page.isEmpty ||
        page.length > _maxLearners) {
      return null;
    }
    final learners = <OfflineAttendanceHandle>{};
    for (final item in page) {
      if (item.revision != 0 || !learners.add(item.learner)) {
        return null;
      }
    }
    return OfflineAttendanceDraftState._(
      context.scope,
      context.foregroundEpoch,
      context.tick,
      expiresAt,
      operationId,
      learners,
    );
  }

  final OfflineAttendanceScope _scope;
  OfflineAttendanceHandle? _foregroundEpoch;
  final _retiredEpochs = <OfflineAttendanceHandle>{};
  Duration _lastTick;
  final Duration _expiresAt;
  final String _operation;
  final Set<OfflineAttendanceHandle> _page;
  final _edits = <OfflineAttendanceHandle, OfflineAttendanceStatus>{};
  List<OfflineAttendanceMark> _review = const [];
  OfflineAttendanceProofRequest? _request;
  OfflineAttendanceReady? _ready;
  OfflineAttendanceJournalWork? _journal;
  OfflineAttendanceCommand? _activeCommand;
  OfflineAttendanceHistoricalReceipt? _receipt;
  OfflineAttendancePhase _phase = OfflineAttendancePhase.editing;

  OfflineAttendancePhase get phase => _phase;
  int get selectedCount => _edits.length;

  /// Read the confirmed historical outcome in the same live context only.
  /// This never re-enters an interrupted foreground or unlocks a closed draft.
  /// The adapter must supply a fresh observation, not a cached context.
  OfflineAttendanceHistoricalReceipt? readHistoricalReceipt(
    OfflineAttendanceContext context,
  ) => _phase == OfflineAttendancePhase.confirmedHistorically && _live(context)
      ? _receipt
      : null;

  static bool _validDay(String value) {
    if (value.length != 10 || !_isoDay.hasMatch(value)) return false;
    final day = DateTime.tryParse('${value}T00:00:00Z');
    return day != null &&
        day.year > 0 &&
        day.toIso8601String().substring(0, 10) == value;
  }

  bool _live(OfflineAttendanceContext context, {bool reenter = false}) {
    if (_phase == OfflineAttendancePhase.closed) return false;
    if (context.scope != _scope ||
        context.tick < _lastTick ||
        context.tick >= _expiresAt ||
        (!identical(context.foregroundEpoch, _foregroundEpoch) &&
            !(reenter &&
                _foregroundEpoch == null &&
                !_retiredEpochs.contains(context.foregroundEpoch)))) {
      revoke();
      return false;
    }
    _foregroundEpoch = context.foregroundEpoch;
    _lastTick = context.tick;
    return true;
  }

  /// Call on an observed expiry, sign-out, scope handoff or definitive denial.
  /// There is no restore/unlock constructor or ability to replace the UUID.
  void revoke() {
    _phase = OfflineAttendancePhase.closed;
    _page.clear();
    _edits.clear();
    _review = const [];
    _request = null;
    _ready = null;
    _journal = null;
    _activeCommand = null;
    _foregroundEpoch = null;
    _retiredEpochs.clear();
    _receipt = null;
  }

  /// Sample the injected context even when no edit/review is attempted. No
  /// real timers are installed. This cannot unlock an interrupted session.
  bool observe(OfflineAttendanceContext context) => _live(context);

  bool edit(
    OfflineAttendanceContext context,
    OfflineAttendanceHandle learner,
    OfflineAttendanceStatus? status,
  ) {
    if (!_live(context) ||
        _phase != OfflineAttendancePhase.editing ||
        !_page.contains(learner)) {
      return false;
    }
    if (status case final selection?) {
      _edits[learner] = selection;
    } else {
      _edits.remove(learner);
    }
    return true;
  }

  bool review(OfflineAttendanceContext context) {
    if (!_live(context) ||
        _phase != OfflineAttendancePhase.editing ||
        _edits.isEmpty) {
      return false;
    }
    _review = List.unmodifiable([
      for (final row in _edits.entries)
        (learner: row.key, status: row.value, expectedRevision: 0),
    ]);
    _phase = OfflineAttendancePhase.reviewed;
    return true;
  }

  bool reopen(OfflineAttendanceContext context) {
    if (!_live(context) || _phase != OfflineAttendancePhase.reviewed) {
      return false;
    }
    _review = const [];
    _request = null;
    _ready = null;
    _phase = OfflineAttendancePhase.editing;
    return true;
  }

  /// Explicit after review (send) or explicit after uncertainty (verify).
  /// An old proof request or a proof for another intent cannot be adopted.
  OfflineAttendanceProofRequest? requestFreshProof(
    OfflineAttendanceContext context,
  ) {
    if (_phase != OfflineAttendancePhase.reviewed &&
        _phase != OfflineAttendancePhase.verifyOnly) {
      return null;
    }
    final verifying = _phase == OfflineAttendancePhase.verifyOnly;
    if (!_live(context, reenter: verifying)) return null;
    _retireExpiredProof(context.tick);
    if (_request != null || _ready != null || _activeCommand != null) {
      return null;
    }
    return _request = OfflineAttendanceProofRequest._(
      verifying ? _Intent.verify : _Intent.send,
      context.tick,
    );
  }

  // A lost adapter callback cannot hold a live draft hostage. Only an
  // explicit new proof request reaches here, never work already on the
  // journal or send path. A verification command is read-only, and must
  // retain the same response window as resolveReceipt.
  void _retireExpiredProof(Duration now) {
    if (_request case final request?) {
      if (now - request._issuedAt >= _proofLifetime) _request = null;
    }
    if (_ready case final ready?) {
      if (now - ready._proofStartedAt >= _proofLifetime) _ready = null;
    }
    if (_activeCommand case OfflineAttendanceVerifyCommand command) {
      if (now - command._startedAt >= _proofLifetime) _activeCommand = null;
    }
  }

  bool _consumeProof(
    OfflineAttendanceContext context,
    OfflineAttendanceProofRequest request,
    _Intent intent, {
    required Duration observedAt,
    required bool authorized,
  }) {
    if (!identical(request, _request) || request._intent != intent) {
      return false;
    }
    _request = null;
    if (!_live(context)) return false;
    if (!authorized) {
      revoke();
      return false;
    }
    return observedAt >= request._issuedAt &&
        observedAt <= context.tick &&
        context.tick - request._issuedAt < _proofLifetime;
  }

  /// Inject a fresh exact authorization, including roster, day, assignment and
  /// correction policy. The revision proof must cover every selected row
  /// exactly; an already marked learner or changed revision closes the draft.
  OfflineAttendanceReady? acceptSendProof(
    OfflineAttendanceContext context,
    OfflineAttendanceProofRequest request, {
    required Duration observedAt,
    required bool authorized,
    required Map<OfflineAttendanceHandle, int> exactRevisions,
  }) {
    if (_phase != OfflineAttendancePhase.reviewed ||
        !_consumeProof(
          context,
          request,
          _Intent.send,
          observedAt: observedAt,
          authorized: authorized,
        )) {
      return null;
    }
    if (exactRevisions.length != _review.length ||
        _review.any(
          (row) => exactRevisions[row.learner] != row.expectedRevision,
        )) {
      revoke();
      return null;
    }
    return _ready = OfflineAttendanceReady._(request._issuedAt);
  }

  /// Reserve the only hypothetical write-ahead journal attempt. Do this
  /// synchronously *before* awaiting any storage outcome. From here onward
  /// reopening/editing the payload or choosing another send is impossible.
  OfflineAttendanceJournalWork? beginJournal(
    OfflineAttendanceContext context,
    OfflineAttendanceReady ready,
  ) {
    if (_phase != OfflineAttendancePhase.reviewed ||
        !identical(ready, _ready)) {
      return null;
    }
    _ready = null;
    if (!_live(context) ||
        context.tick - ready._proofStartedAt >= _proofLifetime) {
      return null;
    }
    _page.clear();
    _edits.clear();
    _phase = OfflineAttendancePhase.journalPending;
    return _journal = OfflineAttendanceJournalWork._(ready._proofStartedAt);
  }

  /// Model acknowledgement of the write-ahead boundary. A future trusted
  /// adapter must atomically reserve the unique operation and record the
  /// immutable payload before acknowledging it
  /// here. No journal is read or written. Only an acknowledgement for a
  /// still-live token that yielded its payload can produce a send intent.
  /// An acknowledgement without a modeled handoff is inconsistent and
  /// becomes verification-only. The future adapter must prove durability,
  /// and the server must still enforce authority and revisions.
  OfflineAttendanceSendCommand? dispatchRecorded(
    OfflineAttendanceContext context,
    OfflineAttendanceJournalWork work, {
    required bool authorityStillCurrent,
  }) {
    if (_phase != OfflineAttendancePhase.journalPending ||
        !identical(work, _journal)) {
      return null;
    }
    _journal = null;
    if (!_live(context)) return null;
    if (!authorityStillCurrent) {
      revoke();
      return null;
    }
    if (!work._payloadIssued ||
        context.tick - work._proofStartedAt >= _proofLifetime) {
      _enterVerifyOnly();
      return null;
    }
    _phase = OfflineAttendancePhase.dispatchRecorded;
    final command = OfflineAttendanceSendCommand._(
      work._proofStartedAt,
      context.tick,
    );
    _activeCommand = command;
    return command;
  }

  /// Obtain the exact payload at the journal boundary, before any await.
  /// Only the first eligible handoff yields the payload. Repeated reads still
  /// observe scope and proof expiry without yielding another snapshot.
  /// A retired or foreign token is ignored without touching live state.
  OfflineAttendancePayload? payloadForJournal(
    OfflineAttendanceContext context,
    OfflineAttendanceJournalWork work,
  ) {
    if (!identical(work, _journal)) return null;
    final payload = _currentPayload(context, work._proofStartedAt);
    if (payload == null || work._payloadIssued) return null;
    work._payloadIssued = true;
    return payload;
  }

  /// Obtain the exact payload at the current send/verify boundary. Only the
  /// first eligible read of either command returns it. Verification attempts
  /// require a new explicit proof for another handoff. Subsequent reads still
  /// observe loss of context but yield no payload. This cannot prevent replay
  /// of bytes an adapter already holds or attest a real dispatch.
  OfflineAttendancePayload? payloadForCommand(
    OfflineAttendanceContext context,
    OfflineAttendanceCommand command,
  ) {
    if (!identical(command, _activeCommand)) return null;
    final sending = command is OfflineAttendanceSendCommand;
    if (sending && command._payloadIssued) {
      _live(context);
      return null;
    }
    final payload = _currentPayload(context, command._proofStartedAt);
    if (payload == null || command._payloadIssued) return null;
    command._payloadIssued = true;
    return payload;
  }

  OfflineAttendancePayload? _currentPayload(
    OfflineAttendanceContext context,
    Duration proofStartedAt,
  ) {
    if (!_live(context)) return null;
    if (context.tick - proofStartedAt >= _proofLifetime) {
      _enterVerifyOnly();
      return null;
    }
    return (scope: _scope, operationId: _operation, marks: _review);
  }

  void _enterVerifyOnly() {
    _phase = OfflineAttendancePhase.verifyOnly;
    _page.clear();
    _edits.clear();
    _request = null;
    _ready = null;
    _journal = null;
    _activeCommand = null;
  }

  /// Models interruption of the *same memory object*, not persistent recovery.
  /// A handed-off or recorded journal is treated as possibly dispatched.
  /// A journal token alone cannot have dispatched; interrupting before its
  /// payload handoff discards the draft. The eventual trusted lifecycle
  /// adapter must retire each interrupted foreground epoch and supply a
  /// fresh handle on foreground reentry.
  void interrupt() {
    final journalHandedOff =
        _phase == OfflineAttendancePhase.journalPending &&
        _journal?._payloadIssued == true;
    if (journalHandedOff ||
        _phase == OfflineAttendancePhase.dispatchRecorded ||
        _phase == OfflineAttendancePhase.verifyOnly) {
      if (_foregroundEpoch case final epoch?) {
        if (_retiredEpochs.length >= _maxRetiredEpochs) {
          revoke();
          return;
        }
        _retiredEpochs.add(epoch);
        _foregroundEpoch = null;
      }
      _enterVerifyOnly();
    } else {
      revoke();
    }
  }

  void resolveWriteFailure(
    OfflineAttendanceContext context,
    OfflineAttendanceSendCommand command,
    OfflineAttendanceWriteResult failure,
  ) {
    if (_phase != OfflineAttendancePhase.dispatchRecorded ||
        !identical(command, _activeCommand) ||
        !_live(context)) {
      return;
    }
    if (failure == OfflineAttendanceWriteResult.uncertain) {
      _enterVerifyOnly();
    } else {
      revoke();
    }
  }

  /// Verify uses the original payload, plus its own current exact authorization.
  /// Current marks/revisions can legitimately differ and aren't evidence here.
  OfflineAttendanceVerifyCommand? acceptVerifyProof(
    OfflineAttendanceContext context,
    OfflineAttendanceProofRequest request, {
    required Duration observedAt,
    required bool authorized,
  }) {
    if (_phase != OfflineAttendancePhase.verifyOnly ||
        !_consumeProof(
          context,
          request,
          _Intent.verify,
          observedAt: observedAt,
          authorized: authorized,
        )) {
      return null;
    }
    final command = OfflineAttendanceVerifyCommand._(
      request._issuedAt,
      context.tick,
    );
    _activeCommand = command;
    return command;
  }

  void resolveVerifyFailure(
    OfflineAttendanceContext context,
    OfflineAttendanceVerifyCommand command,
    OfflineAttendanceReceiptFailure failure,
  ) {
    if (_phase != OfflineAttendancePhase.verifyOnly ||
        !identical(command, _activeCommand) ||
        !_live(context)) {
      return;
    }
    if (failure == OfflineAttendanceReceiptFailure.denied) {
      revoke();
    } else {
      _enterVerifyOnly();
    }
  }

  /// Match a result only to a send or verify attempt that obtained its exact
  /// payload. A result cannot replace the adapter's request handoff.
  bool resolveReceipt(
    OfflineAttendanceContext context,
    OfflineAttendanceCommand command,
    OfflineAttendanceHistoricalReceipt? receipt,
  ) {
    if (!identical(command, _activeCommand) || !_live(context)) {
      return false;
    }
    if (!command._payloadIssued ||
        context.tick - command._startedAt >= _proofLifetime ||
        receipt == null ||
        receipt.operationId != _operation ||
        receipt.appliedCount != _review.length) {
      _enterVerifyOnly();
      return false;
    }
    _activeCommand = null;
    _review = const [];
    _receipt = receipt;
    _phase = OfflineAttendancePhase.confirmedHistorically;
    return true;
  }
}
