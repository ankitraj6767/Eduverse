import 'package:eduverse_mobile/features/workspace/data/offline_attendance_draft_state.dart';

const _operation = '10000000-0000-4000-8000-000000000001';
const _receipt = (operationId: _operation, appliedCount: 1);

class _Fixture {
  final learner = OfflineAttendanceHandle();
  final epoch = OfflineAttendanceHandle();
  final OfflineAttendanceScope scope = (
    issuerActor: OfflineAttendanceHandle(),
    device: OfflineAttendanceHandle(),
    school: OfflineAttendanceHandle(),
    year: OfflineAttendanceHandle(),
    classId: OfflineAttendanceHandle(),
    day: '2026-11-27',
  );

  OfflineAttendanceContext at(int second) =>
      (scope: scope, foregroundEpoch: epoch, tick: Duration(seconds: second));

  OfflineAttendanceDraftState reviewed({int expiry = 120}) {
    final draft = OfflineAttendanceDraftState.prepare(
      context: at(0),
      expiresAt: at(expiry).tick,
      operationId: _operation,
      page: [(learner: learner, revision: 0)],
    )!;
    _require(
      draft.edit(at(1), learner, OfflineAttendanceStatus.present),
      'prepare selectable row',
    );
    _require(draft.review(at(2)), 'review row');
    return draft;
  }

  OfflineAttendanceReady? authorize(
    OfflineAttendanceDraftState draft,
    OfflineAttendanceProofRequest request,
    int second, {
    bool allowed = true,
  }) => draft.acceptSendProof(
    at(second),
    request,
    observedAt: at(second).tick,
    authorized: allowed,
    exactRevisions: {learner: 0},
  );
}

void _require(bool passed, String label) {
  if (!passed) throw StateError(label);
}

void checkOfflineAttendanceAttemptExpiry() {
  final f = _Fixture();

  final reviewed = f.reviewed();
  final lostRequest = reviewed.requestFreshProof(f.at(3))!;
  _require(
    reviewed.requestFreshProof(f.at(32)) == null,
    'pending proof must survive until its exact deadline',
  );
  final recoveredRequest = reviewed.requestFreshProof(f.at(33));
  _require(recoveredRequest != null, 'lost proof can be replaced at 30s');
  _require(
    f.authorize(reviewed, lostRequest, 34, allowed: false) == null &&
        reviewed.phase == OfflineAttendancePhase.reviewed,
    'old delayed denial cannot affect the newer proof request',
  );
  final lostReady = f.authorize(reviewed, recoveredRequest!, 34)!;
  _require(
    reviewed.requestFreshProof(f.at(62)) == null,
    'accepted proof keeps its original attempt window while live',
  );
  final refreshed = reviewed.requestFreshProof(f.at(63));
  _require(refreshed != null, 'expired ready proof can be replaced at 30s');
  _require(
    reviewed.beginJournal(f.at(64), lostReady) == null,
    'superseded ready proof cannot start the journal or disrupt new proof',
  );
  final ready = f.authorize(reviewed, refreshed!, 64)!;
  final journal = reviewed.beginJournal(f.at(65), ready)!;
  _require(
    reviewed.payloadForJournal(f.at(65), journal) != null,
    'fresh exact proof still permits the first journal handoff',
  );
  final send = reviewed.dispatchRecorded(
    f.at(66),
    journal,
    authorityStillCurrent: true,
  )!;
  _require(
    reviewed.payloadForCommand(f.at(66), send) != null,
    'one original send handoff is permitted',
  );
  _require(
    reviewed.requestFreshProof(f.at(96)) == null,
    'proof timeout retry cannot produce a second send after journal',
  );
  reviewed.resolveWriteFailure(
    f.at(96),
    send,
    OfflineAttendanceWriteResult.uncertain,
  );

  // Use another live fixture so each response deadline is well inside draft
  // expiry. Verification must never reopen the write path.
  final verify = f.reviewed(expiry: 240);
  final initial = verify.requestFreshProof(f.at(3))!;
  final pending = verify.beginJournal(
    f.at(5),
    f.authorize(verify, initial, 4)!,
  )!;
  _require(
    verify.payloadForJournal(f.at(5), pending) != null,
    'journal handoff',
  );
  verify.interrupt();
  final newerEpoch = OfflineAttendanceHandle();
  OfflineAttendanceContext at(int s) =>
      (scope: f.scope, foregroundEpoch: newerEpoch, tick: f.at(s).tick);
  final lostVerifyRequest = verify.requestFreshProof(at(6))!;
  _require(verify.requestFreshProof(at(35)) == null, 'live read proof stays');
  final readRequest = verify.requestFreshProof(at(36));
  _require(readRequest != null, 'expired read proof can be replaced');
  _require(
    verify.acceptVerifyProof(
          at(37),
          lostVerifyRequest,
          observedAt: at(37).tick,
          authorized: false,
        ) ==
        null,
    'late denial for superseded read proof is ignored',
  );
  final oldRead = verify.acceptVerifyProof(
    at(38),
    readRequest!,
    observedAt: at(38).tick,
    authorized: true,
  )!;
  _require(
    verify.payloadForCommand(at(39), oldRead) != null,
    'exact read handoff',
  );
  _require(
    verify.requestFreshProof(at(67)) == null,
    'keep read response valid until command start plus 30s',
  );
  final newReadRequest = verify.requestFreshProof(at(68));
  _require(newReadRequest != null, 'timed-out read command can be replaced');
  _require(
    !verify.resolveReceipt(at(69), oldRead, _receipt),
    'old read success cannot settle after replacement',
  );
  _require(
    verify.payloadForCommand(at(69), oldRead) == null,
    'old read cannot regain payload',
  );
  _require(
    verify.phase == OfflineAttendancePhase.verifyOnly && !verify.reopen(at(69)),
    'never reopen write path',
  );
  final newRead = verify.acceptVerifyProof(
    at(70),
    newReadRequest!,
    observedAt: at(70).tick,
    authorized: true,
  )!;
  _require(
    verify.payloadForCommand(at(71), newRead) != null,
    'new read handoff',
  );
  _require(
    verify.resolveReceipt(at(72), newRead, _receipt),
    'exact new read receipt is accepted',
  );
  _require(
    verify.readHistoricalReceipt(at(73)) == _receipt,
    'confirmed outcome is historical',
  );

  final expired = f.reviewed(expiry: 33);
  expired.requestFreshProof(f.at(3));
  _require(
    expired.requestFreshProof(f.at(33)) == null &&
        expired.phase == OfflineAttendancePhase.closed,
    'draft expiry wins over proof retry',
  );
}

void main() {
  checkOfflineAttendanceAttemptExpiry();
}
