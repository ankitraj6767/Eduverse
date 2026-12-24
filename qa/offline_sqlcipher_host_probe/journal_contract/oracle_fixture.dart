// Pure QA-only oracle for a future multi-process SQLCipher journal fixture.
// No disk, SQLite, process, keys, clock, network, or product imports.
// Passing this oracle cannot establish persistence or crash recovery.
enum Phase { prepared, reserved, claimed }
enum TransactionKind { reserve, claim }

typedef Snapshot = ({
  String scope,
  String operation,
  String payload,
  int revision,
  Phase phase,
});

typedef Reservation = ({
  String scope,
  String operation,
  String payload,
  int revision,
  int processEpoch,
});

typedef Receipt = ({String scope, String operation, String payload});

const initial = (
  scope: 'synthetic-scope',
  operation: 'synthetic-operation',
  payload: 'synthetic-payload',
  revision: 0,
  phase: Phase.prepared,
);
const originalReceipt = (
  scope: 'synthetic-scope',
  operation: 'synthetic-operation',
  payload: 'synthetic-payload',
);

void require(bool condition) {
  if (!condition) throw StateError('Synthetic journal oracle invariant failed');
}

// The oracle models externally specified committed state and process-local
// rights. It is NOT a durable store or an implementation of production policy.
final class JournalOracle {
  Snapshot row = initial;
  TransactionKind? pending;
  Reservation? _ack;
  bool _claimAcknowledged = false;
  bool _attempted = false;
  bool _recoveryOnly = false;
  int processEpoch = 1;
  int dispatches = 0;
  int serverRecords = 0;
  int observations = 0;

  Reservation? get volatileAck => _ack;

  bool beginReservation(Snapshot request) {
    if (_attempted || _recoveryOnly || pending != null) return false;
    _attempted = true;
    if (request != row || row.phase != Phase.prepared) return false;
    pending = TransactionKind.reserve;
    return true;
  }

  void commitReservation({required bool acknowledgementDelivered}) {
    require(pending == TransactionKind.reserve && row.phase == Phase.prepared);
    row = (
      scope: row.scope,
      operation: row.operation,
      payload: row.payload,
      revision: row.revision + 1,
      phase: Phase.reserved,
    );
    pending = null;
    if (acknowledgementDelivered) {
      _ack = (
        scope: row.scope,
        operation: row.operation,
        payload: row.payload,
        revision: row.revision,
        processEpoch: processEpoch,
      );
    } else {
      _recoveryOnly = true;
    }
  }

  bool beginClaim(Reservation request) {
    // The live acknowledgement is a volatile send prerequisite, never an
    // instruction reconstructed from a persisted reservation.
    if (_recoveryOnly || pending != null || _ack == null) return false;
    // An unrelated process cannot consume the genuine owner's private right.
    // A misbound attempt from the same local owner, however, burns its right:
    // it cannot correct and retry the original acknowledgement afterward.
    if (request.processEpoch != processEpoch) return false;
    if (request != _ack || row.phase != Phase.reserved ||
        request.scope != row.scope || request.operation != row.operation ||
        request.payload != row.payload || request.revision != row.revision) {
      _ack = null;
      _recoveryOnly = true;
      return false;
    }
    _ack = null;
    pending = TransactionKind.claim;
    return true;
  }

  void commitClaim({required bool acknowledgementDelivered}) {
    require(pending == TransactionKind.claim && row.phase == Phase.reserved);
    row = (
      scope: row.scope,
      operation: row.operation,
      payload: row.payload,
      revision: row.revision + 1,
      phase: Phase.claimed,
    );
    pending = null;
    _claimAcknowledged = acknowledgementDelivered;
    if (!acknowledgementDelivered) _recoveryOnly = true;
  }

  // Model abrupt process loss at an externally chosen boundary. This only
  // discards the uncommitted oracle change, not real SQLite disk pages.
  void processLost() {
    pending = null;
    _ack = null;
    _claimAcknowledged = false;
    _recoveryOnly = true;
    processEpoch++;
  }

  bool fakeDispatch(Receipt exact) {
    if (_recoveryOnly || !_claimAcknowledged ||
        row.phase != Phase.claimed) return false;
    _claimAcknowledged = false;
    _recoveryOnly = true;
    if (exact != originalReceipt) return false;
    dispatches++;
    return true;
  }

  // This models the simulated endpoint's commit independently of the reply.
  // The host protocol must never connect to any real endpoint.
  void fakeEndpointCommit(Receipt exact) {
    require(dispatches == 1 && serverRecords == 0 && exact == originalReceipt);
    serverRecords++;
  }

  Receipt? observeOriginal(Receipt exact) {
    _ack = null;
    _claimAcknowledged = false;
    _recoveryOnly = true;
    observations++;
    return exact == originalReceipt && serverRecords == 1
        ? originalReceipt
        : null;
  }
}

void exactState(JournalOracle f, Phase phase, int revision, int sends,
    int records, int observations) {
  require(f.row == (
    scope: initial.scope, operation: initial.operation, payload: initial.payload,
    revision: revision, phase: phase,
  ));
  require(f.pending == null && f.dispatches == sends &&
      f.serverRecords == records && f.observations == observations);
}

void noResend(JournalOracle f, Reservation? oldAck) {
  require(!f.beginReservation(initial));
  if (oldAck != null) require(!f.beginClaim(oldAck));
  require(!f.fakeDispatch(originalReceipt));
}

Reservation reserve(JournalOracle f) {
  require(f.beginReservation(initial));
  f.commitReservation(acknowledgementDelivered: true);
  final ack = f.volatileAck;
  require(ack != null);
  return ack!;
}

void main() {
  var cases = 0;

  // 1: Abrupt loss after guarded reservation update, before COMMIT.
  {
    final f = JournalOracle();
    require(f.beginReservation(initial));
    f.processLost();
    noResend(f, null);
    require(f.observeOriginal(originalReceipt) == null);
    exactState(f, Phase.prepared, 0, 0, 0, 1);
    cases++;
  }
  // 2: Durable reservation, process lost before acknowledgement.
  {
    final f = JournalOracle();
    require(f.beginReservation(initial));
    f.commitReservation(acknowledgementDelivered: false);
    f.processLost();
    require(f.volatileAck == null);
    noResend(f, null);
    require(f.observeOriginal(originalReceipt) == null);
    exactState(f, Phase.reserved, 1, 0, 0, 1);
    cases++;
  }
  // 3: Acknowledged reservation, then process loss before claim.
  {
    final f = JournalOracle();
    final ack = reserve(f);
    f.processLost();
    require(f.volatileAck == null);
    noResend(f, ack);
    require(f.observeOriginal(originalReceipt) == null);
    exactState(f, Phase.reserved, 1, 0, 0, 1);
    cases++;
  }
  // 4: Abrupt loss after guarded claim update, before COMMIT.
  {
    final f = JournalOracle();
    final ack = reserve(f);
    require(f.beginClaim(ack));
    f.processLost();
    noResend(f, ack);
    require(f.observeOriginal(originalReceipt) == null);
    exactState(f, Phase.reserved, 1, 0, 0, 1);
    cases++;
  }
  // 5: Durable claim, lost acknowledgement, zero sends.
  {
    final f = JournalOracle();
    final ack = reserve(f);
    require(f.beginClaim(ack));
    f.commitClaim(acknowledgementDelivered: false);
    f.processLost();
    noResend(f, ack);
    require(f.observeOriginal(originalReceipt) == null);
    exactState(f, Phase.claimed, 2, 0, 0, 1);
    cases++;
  }
  // 6: Acknowledged claim then process loss before fake dispatch.
  {
    final f = JournalOracle();
    final ack = reserve(f);
    require(f.beginClaim(ack));
    f.commitClaim(acknowledgementDelivered: true);
    f.processLost();
    noResend(f, ack);
    require(f.observeOriginal(originalReceipt) == null);
    exactState(f, Phase.claimed, 2, 0, 0, 1);
    cases++;
  }
  // 7: Fake endpoint commits before reply loss. Read-only evidence only.
  {
    final f = JournalOracle();
    final ack = reserve(f);
    require(f.beginClaim(ack));
    f.commitClaim(acknowledgementDelivered: true);
    require(f.fakeDispatch(originalReceipt));
    f.fakeEndpointCommit(originalReceipt);
    f.processLost();
    noResend(f, ack);
    require(f.observeOriginal(originalReceipt) == originalReceipt);
    noResend(f, ack);
    exactState(f, Phase.claimed, 2, 1, 1, 1);
    cases++;
  }
  // 8: Exact scope, operation, payload and revision mismatch never reserves.
  for (final wrong in <Snapshot>[
    (scope: 'other-scope', operation: initial.operation, payload: initial.payload,
      revision: 0, phase: Phase.prepared),
    (scope: initial.scope, operation: 'other-operation', payload: initial.payload,
      revision: 0, phase: Phase.prepared),
    (scope: initial.scope, operation: initial.operation, payload: 'other-payload',
      revision: 0, phase: Phase.prepared),
    (scope: initial.scope, operation: initial.operation, payload: initial.payload,
      revision: 1, phase: Phase.prepared),
  ]) {
    final f = JournalOracle();
    require(!f.beginReservation(wrong));
    noResend(f, null);
    exactState(f, Phase.prepared, 0, 0, 0, 0);
    cases++;
  }
  // 12: Competing claim uses the same live acknowledgement. Only one
  // model transaction starts; real process lock/CAS is a future gate.
  {
    final f = JournalOracle();
    final ack = reserve(f);
    require(f.beginClaim(ack));
    require(!f.beginClaim(ack));
    f.commitClaim(acknowledgementDelivered: true);
    require(!f.beginClaim(ack));
    require(f.fakeDispatch(originalReceipt));
    require(!f.fakeDispatch(originalReceipt));
    f.fakeEndpointCommit(originalReceipt);
    exactState(f, Phase.claimed, 2, 1, 1, 0);
    cases++;
  }
  // 13: Explicit observation consumes volatile reservation right.
  {
    final f = JournalOracle();
    final ack = reserve(f);
    require(f.observeOriginal(originalReceipt) == null);
    noResend(f, ack);
    exactState(f, Phase.reserved, 1, 0, 0, 1);
    cases++;
  }
  // 14: Wrong receipt payload never becomes original evidence.
  {
    final f = JournalOracle();
    final ack = reserve(f);
    require(f.beginClaim(ack));
    f.commitClaim(acknowledgementDelivered: true);
    require(f.fakeDispatch(originalReceipt));
    f.fakeEndpointCommit(originalReceipt);
    const wrong = (scope: 'synthetic-scope', operation: 'synthetic-operation',
        payload: 'other-payload');
    require(f.observeOriginal(wrong) == null);
    require(f.observeOriginal(originalReceipt) == originalReceipt);
    noResend(f, ack);
    exactState(f, Phase.claimed, 2, 1, 1, 2);
    cases++;
  }
  // 15: A substituted fake-dispatch identity consumes the one volatile
  // right without authorizing even a mock send or replacement payload.
  {
    final f = JournalOracle();
    final ack = reserve(f);
    require(f.beginClaim(ack));
    f.commitClaim(acknowledgementDelivered: true);
    const wrong = (scope: 'synthetic-scope', operation: 'synthetic-operation',
        payload: 'other-payload');
    require(!f.fakeDispatch(wrong));
    noResend(f, ack);
    exactState(f, Phase.claimed, 2, 0, 0, 0);
    cases++;
  }
  // 16–19: A misbound same-owner claim burns the live acknowledgement.
  // Retrying the correct original acknowledgement is still forbidden.
  for (final mismatch in <String>['scope', 'operation', 'payload', 'revision']) {
    final f = JournalOracle();
    final ack = reserve(f);
    final wrong = (
      scope: mismatch == 'scope' ? 'other-scope' : ack.scope,
      operation: mismatch == 'operation' ? 'other-operation' : ack.operation,
      payload: mismatch == 'payload' ? 'other-payload' : ack.payload,
      revision: mismatch == 'revision' ? ack.revision + 1 : ack.revision,
      processEpoch: ack.processEpoch,
    );
    require(!f.beginClaim(wrong));
    require(f.volatileAck == null);
    noResend(f, ack);
    exactState(f, Phase.reserved, 1, 0, 0, 0);
    cases++;
  }
  // 20: An unrelated synthetic process cannot burn the owner's live right.
  {
    final f = JournalOracle();
    final ack = reserve(f);
    final outsider = (
      scope: ack.scope, operation: ack.operation, payload: ack.payload,
      revision: ack.revision, processEpoch: ack.processEpoch + 1,
    );
    require(!f.beginClaim(outsider));
    require(f.volatileAck == ack);
    require(f.beginClaim(ack));
    f.commitClaim(acknowledgementDelivered: true);
    require(f.fakeDispatch(originalReceipt));
    require(!f.fakeDispatch(originalReceipt));
    f.fakeEndpointCommit(originalReceipt);
    exactState(f, Phase.claimed, 2, 1, 1, 0);
    cases++;
  }
  require(cases == 20);
}
