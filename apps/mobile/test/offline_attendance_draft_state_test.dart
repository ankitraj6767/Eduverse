import 'package:eduverse_mobile/features/workspace/data/offline_attendance_draft_state.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/offline_attendance_attempt_expiry.dart';

const _operation = '10000000-0000-4000-8000-000000000001';
const _differentOperation = '10000000-0000-4000-8000-000000000002';
const _present = OfflineAttendanceStatus.present;
const _absent = OfflineAttendanceStatus.absent;

class _Fixture {
  final actor = OfflineAttendanceHandle();
  final device = OfflineAttendanceHandle();
  final school = OfflineAttendanceHandle();
  final year = OfflineAttendanceHandle();
  final classId = OfflineAttendanceHandle();
  final epoch = OfflineAttendanceHandle();
  final learner = OfflineAttendanceHandle();
  final other = OfflineAttendanceHandle();

  OfflineAttendanceContext at(
    int second, {
    String day = '2026-11-27',
    OfflineAttendanceHandle? scopeActor,
    OfflineAttendanceHandle? scopeDevice,
    OfflineAttendanceHandle? scopeSchool,
    OfflineAttendanceHandle? scopeYear,
    OfflineAttendanceHandle? scopeClass,
    OfflineAttendanceHandle? foreground,
  }) => (
    scope: (
      issuerActor: scopeActor ?? actor,
      device: scopeDevice ?? device,
      school: scopeSchool ?? school,
      year: scopeYear ?? year,
      classId: scopeClass ?? classId,
      day: day,
    ),
    foregroundEpoch: foreground ?? epoch,
    tick: Duration(seconds: second),
  );

  OfflineAttendanceDraftState? prepare({
    OfflineAttendanceContext? context,
    Duration expiresAt = const Duration(hours: 2),
    String operation = _operation,
    List<({OfflineAttendanceHandle learner, int revision})>? page,
  }) => OfflineAttendanceDraftState.prepare(
    context: context ?? at(0),
    expiresAt: expiresAt,
    operationId: operation,
    page:
        page ??
        [(learner: learner, revision: 0), (learner: other, revision: 0)],
  );

  OfflineAttendanceDraftState reviewed() {
    final draft = prepare()!;
    expect(draft.edit(at(1), learner, _present), isTrue);
    expect(draft.review(at(2)), isTrue);
    return draft;
  }

  OfflineAttendanceReady ready(OfflineAttendanceDraftState draft) {
    final request = draft.requestFreshProof(at(3))!;
    return draft.acceptSendProof(
      at(4),
      request,
      observedAt: at(3).tick,
      authorized: true,
      exactRevisions: {learner: 0},
    )!;
  }

  OfflineAttendanceSendCommand dispatch(OfflineAttendanceDraftState draft) {
    final proof = ready(draft);
    final journal = draft.beginJournal(at(5), proof)!;
    expect(draft.payloadForJournal(at(5), journal), isNotNull);
    return draft.dispatchRecorded(at(6), journal, authorityStillCurrent: true)!;
  }

  OfflineAttendanceVerifyCommand verify(
    OfflineAttendanceDraftState draft,
    int second, {
    OfflineAttendanceHandle? foreground,
  }) {
    final context = at(second, foreground: foreground);
    final request = draft.requestFreshProof(context)!;
    return draft.acceptVerifyProof(
      at(second + 1, foreground: foreground),
      request,
      observedAt: context.tick,
      authorized: true,
    )!;
  }
}

void main() {
  const receipt = (operationId: _operation, appliedCount: 1);
  test(
    'expired in-flight proof can only be replaced at an explicit live boundary',
    checkOfflineAttendanceAttemptExpiry,
  );

  test(
    'validates school calendar day, bounded unmarked page, expiry and UUID',
    () {
      final f = _Fixture();
      expect(f.prepare(context: f.at(0, day: '2024-02-29')), isNotNull);
      for (final day in [
        '2026-02-29',
        '0000-01-01',
        '2026-11-27\n',
        '2026-11-7',
      ]) {
        expect(f.prepare(context: f.at(0, day: day)), isNull);
      }
      expect(f.prepare(context: f.at(-1)), isNull);
      expect(f.prepare(expiresAt: Duration.zero), isNull);
      expect(f.prepare(expiresAt: const Duration(hours: 25)), isNull);
      expect(f.prepare(operation: 'invented'), isNull);
      expect(f.prepare(operation: '$_operation\n'), isNull);
      expect(f.prepare(page: []), isNull);
      expect(f.prepare(page: [(learner: f.learner, revision: 1)]), isNull);
      expect(
        f.prepare(
          page: [
            (learner: f.learner, revision: 0),
            (learner: f.learner, revision: 0),
          ],
        ),
        isNull,
      );
      final page = List.generate(
        51,
        (_) => (learner: OfflineAttendanceHandle(), revision: 0),
      );
      expect(f.prepare(page: page.take(50).toList()), isNotNull);
      expect(f.prepare(page: page), isNull);
    },
  );

  test(
    'only prepared selected edits, review snapshot, and explicit send proof',
    () {
      final f = _Fixture();
      final page = [(learner: f.learner, revision: 0)];
      final draft = f.prepare(page: page)!;
      page.add((learner: f.other, revision: 0));
      expect(draft.edit(f.at(0), f.other, _absent), isFalse);
      expect(draft.review(f.at(1)), isFalse);
      expect(draft.requestFreshProof(f.at(1)), isNull);
      expect(draft.edit(f.at(1), f.learner, _present), isTrue);
      expect(draft.edit(f.at(1), f.learner, null), isTrue);
      expect(draft.selectedCount, 0);
      expect(draft.edit(f.at(1), f.learner, _present), isTrue);
      expect(draft.review(f.at(2)), isTrue);
      expect(draft.edit(f.at(2), f.learner, _absent), isFalse);
      final ready = f.ready(draft);
      final journal = draft.beginJournal(f.at(5), ready)!;
      final payload = draft.payloadForJournal(f.at(5), journal)!;
      expect(payload.scope, f.at(5).scope);
      expect(payload.operationId, _operation);
      expect(payload.marks, [
        (learner: f.learner, status: _present, expectedRevision: 0),
      ]);
      expect(payload.marks.clear, throwsUnsupportedError);
    },
  );

  test(
    'foreign school, issuer/actor, device, year, class, date or epoch closes',
    () {
      final f = _Fixture();
      final unknown = OfflineAttendanceHandle();
      for (final context in [
        f.at(3, scopeActor: unknown),
        f.at(3, scopeDevice: unknown),
        f.at(3, scopeSchool: unknown),
        f.at(3, scopeYear: unknown),
        f.at(3, scopeClass: unknown),
        f.at(3, day: '2026-11-28'),
        f.at(3, foreground: unknown),
      ]) {
        final draft = f.reviewed();
        expect(draft.requestFreshProof(context), isNull);
        expect(draft.phase, OfflineAttendancePhase.closed);
        expect(draft.selectedCount, 0);
        expect(draft.edit(f.at(3), f.learner, _absent), isFalse);
      }
    },
  );

  test(
    'expiry, caller-reported revocation, or monotonic rollback clears state',
    () {
      final f = _Fixture();
      final expired = f.prepare(expiresAt: const Duration(seconds: 10))!;
      expect(expired.edit(f.at(9), f.learner, _present), isTrue);
      expect(expired.observe(f.at(10)), isFalse);
      expect(expired.phase, OfflineAttendancePhase.closed);
      expect(expired.selectedCount, 0);
      final rollback = f.reviewed();
      expect(rollback.observe(f.at(1)), isFalse);
      expect(rollback.phase, OfflineAttendancePhase.closed);
      final revoked = f.reviewed();
      final ready = f.ready(revoked);
      revoked.revoke();
      expect(revoked.beginJournal(f.at(5), ready), isNull);
      expect(revoked.phase, OfflineAttendancePhase.closed);
    },
  );

  test('old, foreign, future or too-old proof cannot authorize review', () {
    final f = _Fixture();
    final draft = f.reviewed();
    final old = draft.requestFreshProof(f.at(3))!;
    final foreign = f.reviewed().requestFreshProof(f.at(3))!;
    expect(draft.requestFreshProof(f.at(3)), isNull);
    expect(draft.reopen(f.at(4)), isTrue);
    expect(draft.edit(f.at(4), f.learner, _absent), isTrue);
    expect(draft.review(f.at(5)), isTrue);
    final current = draft.requestFreshProof(f.at(6))!;
    for (final stale in [old, foreign]) {
      expect(
        draft.acceptSendProof(
          f.at(7),
          stale,
          observedAt: f.at(7).tick,
          authorized: true,
          exactRevisions: {f.learner: 0},
        ),
        isNull,
      );
    }
    expect(
      draft.acceptSendProof(
        f.at(7),
        current,
        observedAt: f.at(8).tick,
        authorized: true,
        exactRevisions: {f.learner: 0},
      ),
      isNull,
    );
    final oldObservation = draft.requestFreshProof(f.at(8))!;
    expect(
      draft.acceptSendProof(
        f.at(9),
        oldObservation,
        observedAt: f.at(7).tick,
        authorized: true,
        exactRevisions: {f.learner: 0},
      ),
      isNull,
    );
    final timeout = draft.requestFreshProof(f.at(10))!;
    expect(
      draft.acceptSendProof(
        f.at(40),
        timeout,
        observedAt: f.at(40).tick,
        authorized: true,
        exactRevisions: {f.learner: 0},
      ),
      isNull,
    );
    expect(draft.phase, OfflineAttendancePhase.reviewed);
  });

  test(
    'a denial, revision conflict, missing row, or extra row never dispatches',
    () {
      final f = _Fixture();
      for (final proof in [
        (true, {f.learner: 1}),
        (true, <OfflineAttendanceHandle, int>{}),
        (true, {f.learner: 0, f.other: 0}),
        (true, {f.other: 0}),
        (false, {f.learner: 0}),
      ]) {
        final draft = f.reviewed();
        final request = draft.requestFreshProof(f.at(3))!;
        expect(
          draft.acceptSendProof(
            f.at(4),
            request,
            observedAt: f.at(3).tick,
            authorized: proof.$1,
            exactRevisions: proof.$2,
          ),
          isNull,
        );
        expect(draft.phase, OfflineAttendancePhase.closed);
        expect(draft.requestFreshProof(f.at(5)), isNull);
      }
    },
  );

  test('fresh denial cannot revive a prior ready token before journaling', () {
    final f = _Fixture();
    final draft = f.reviewed();
    final priorReady = f.ready(draft);
    final request = draft.requestFreshProof(f.at(33))!;

    expect(
      draft.acceptSendProof(
        f.at(34),
        request,
        observedAt: f.at(33).tick,
        authorized: false,
        exactRevisions: {f.learner: 0},
      ),
      isNull,
    );
    expect(draft.phase, OfflineAttendancePhase.closed);
    expect(draft.selectedCount, 0);

    expect(
      draft.acceptSendProof(
        f.at(35),
        request,
        observedAt: f.at(33).tick,
        authorized: true,
        exactRevisions: {f.learner: 0},
      ),
      isNull,
    );
    expect(draft.beginJournal(f.at(35), priorReady), isNull);
    expect(draft.requestFreshProof(f.at(36)), isNull);
    expect(draft.readHistoricalReceipt(f.at(36)), isNull);
  });

  test(
    'journal reservation precedes one exact send; foreign and double taps fail',
    () {
      final f = _Fixture();
      final draft = f.reviewed();
      final ready = f.ready(draft);
      final another = f.reviewed();
      final foreign = another.beginJournal(f.at(5), f.ready(another))!;
      final journal = draft.beginJournal(f.at(5), ready)!;
      expect(draft.phase, OfflineAttendancePhase.journalPending);
      expect(draft.beginJournal(f.at(5), ready), isNull);
      expect(draft.reopen(f.at(5)), isFalse);
      expect(draft.edit(f.at(5), f.learner, _absent), isFalse);
      expect(
        draft.dispatchRecorded(f.at(5), foreign, authorityStillCurrent: true),
        isNull,
      );
      final reserved = draft.payloadForJournal(f.at(5), journal);
      final send = draft.dispatchRecorded(
        f.at(6),
        journal,
        authorityStillCurrent: true,
      )!;
      expect(draft.phase, OfflineAttendancePhase.dispatchRecorded);
      expect(
        draft.dispatchRecorded(f.at(6), journal, authorityStillCurrent: true),
        isNull,
      );
      expect(draft.requestFreshProof(f.at(6)), isNull);
      expect(reserved, isNotNull);
      expect(draft.payloadForJournal(f.at(6), journal), isNull);
      expect(draft.payloadForCommand(f.at(6), send), reserved);
    },
  );

  test('payload requires matching scope and exclusive draft expiry', () {
    final f = _Fixture();
    final revoked = f.reviewed();
    final old = revoked.beginJournal(f.at(5), f.ready(revoked))!;
    revoked.revoke();
    expect(revoked.payloadForJournal(f.at(5), old), isNull);

    final foreignScope = f.reviewed();
    final token = foreignScope.beginJournal(f.at(5), f.ready(foreignScope))!;
    expect(
      foreignScope.payloadForJournal(
        f.at(6, scopeSchool: OfflineAttendanceHandle()),
        token,
      ),
      isNull,
    );
    expect(foreignScope.phase, OfflineAttendancePhase.closed);

    final expiring = f.prepare(expiresAt: const Duration(seconds: 10))!;
    expect(expiring.edit(f.at(1), f.learner, _present), isTrue);
    expect(expiring.review(f.at(2)), isTrue);
    final send = f.dispatch(expiring);
    expect(expiring.payloadForCommand(f.at(9), send), isNotNull);
    expect(expiring.payloadForCommand(f.at(10), send), isNull);
    expect(expiring.phase, OfflineAttendancePhase.closed);
  });

  test('journal and commands cannot disclose past original proof lifetime', () {
    final f = _Fixture();
    final needsVerify = f.reviewed();
    final journal = needsVerify.beginJournal(f.at(5), f.ready(needsVerify))!;
    expect(needsVerify.payloadForJournal(f.at(32), journal), isNotNull);
    expect(needsVerify.payloadForJournal(f.at(33), journal), isNull);
    expect(needsVerify.phase, OfflineAttendancePhase.verifyOnly);
    expect(
      needsVerify.dispatchRecorded(
        f.at(33),
        journal,
        authorityStillCurrent: true,
      ),
      isNull,
    );

    final sending = f.reviewed();
    final work = sending.beginJournal(f.at(5), f.ready(sending))!;
    expect(sending.payloadForJournal(f.at(5), work), isNotNull);
    final send = sending.dispatchRecorded(
      f.at(32),
      work,
      authorityStillCurrent: true,
    )!;
    expect(sending.payloadForCommand(f.at(33), send), isNull);
    expect(sending.phase, OfflineAttendancePhase.verifyOnly);

    final verify = f.verify(sending, 34);
    expect(sending.payloadForCommand(f.at(63), verify), isNotNull);
    expect(sending.payloadForCommand(f.at(64), verify), isNull);
    expect(sending.phase, OfflineAttendancePhase.verifyOnly);
    expect(sending.payloadForCommand(f.at(64), send), isNull);
  });

  test('the current journal token hands off its payload once', () {
    final f = _Fixture();
    final draft = f.reviewed();
    final work = draft.beginJournal(f.at(5), f.ready(draft))!;
    final payload = draft.payloadForJournal(f.at(5), work)!;
    expect(payload.operationId, _operation);
    expect(payload.marks, [
      (learner: f.learner, status: _present, expectedRevision: 0),
    ]);
    expect(draft.payloadForJournal(f.at(5), work), isNull);
    expect(draft.payloadForJournal(f.at(6), work), isNull);
    expect(draft.phase, OfflineAttendancePhase.journalPending);

    final send = draft.dispatchRecorded(
      f.at(7),
      work,
      authorityStillCurrent: true,
    )!;
    expect(draft.payloadForCommand(f.at(7), send), payload);
    expect(draft.resolveReceipt(f.at(8), send, receipt), isTrue);
  });

  test('a repeated journal read still observes loss of current scope', () {
    final f = _Fixture();
    final draft = f.reviewed();
    final work = draft.beginJournal(f.at(5), f.ready(draft))!;
    expect(draft.payloadForJournal(f.at(5), work), isNotNull);
    expect(
      draft.payloadForJournal(f.at(6, scopeSchool: f.other), work),
      isNull,
    );
    expect(draft.phase, OfflineAttendancePhase.closed);
    expect(
      draft.dispatchRecorded(f.at(7), work, authorityStillCurrent: true),
      isNull,
    );
  });

  test('the exact send command can disclose its payload only once', () {
    final f = _Fixture();
    final draft = f.reviewed();
    final send = f.dispatch(draft);
    final foreign = f.dispatch(f.reviewed());
    expect(draft.payloadForCommand(f.at(6), foreign), isNull);
    final payload = draft.payloadForCommand(f.at(6), send);
    expect(payload?.operationId, _operation);
    expect(draft.payloadForCommand(f.at(6), send), isNull);
    expect(draft.payloadForCommand(f.at(7), send), isNull);
    expect(draft.phase, OfflineAttendancePhase.dispatchRecorded);
    expect(draft.resolveReceipt(f.at(8), send, receipt), isTrue);
    expect(draft.readHistoricalReceipt(f.at(8)), receipt);
    expect(draft.payloadForCommand(f.at(8), send), isNull);
  });

  test('a current verification command hands off the exact payload once', () {
    final f = _Fixture();
    final draft = f.reviewed();
    final send = f.dispatch(draft);
    final payload = draft.payloadForCommand(f.at(6), send)!;
    draft.resolveWriteFailure(
      f.at(7),
      send,
      OfflineAttendanceWriteResult.uncertain,
    );
    final verify = f.verify(draft, 8);
    expect(draft.payloadForCommand(f.at(9), verify), payload);
    expect(draft.payloadForCommand(f.at(9), verify), isNull);
    expect(draft.payloadForCommand(f.at(10), verify), isNull);
    expect(draft.phase, OfflineAttendancePhase.verifyOnly);
    expect(draft.requestFreshProof(f.at(10)), isNull);
    expect(draft.resolveReceipt(f.at(11), verify, receipt), isTrue);
    expect(draft.readHistoricalReceipt(f.at(11)), receipt);
  });

  test('repeated verification still observes expiry and scope loss', () {
    final f = _Fixture();
    final draft = f.reviewed();
    final send = f.dispatch(draft);
    final payload = draft.payloadForCommand(f.at(6), send)!;
    draft.resolveWriteFailure(
      f.at(7),
      send,
      OfflineAttendanceWriteResult.uncertain,
    );
    final verify = f.verify(draft, 8);
    expect(draft.payloadForCommand(f.at(9), verify), payload);
    expect(draft.payloadForCommand(f.at(37), verify), isNull);
    expect(draft.requestFreshProof(f.at(37)), isNull);
    expect(draft.payloadForCommand(f.at(38), verify), isNull);
    expect(draft.resolveReceipt(f.at(38), verify, receipt), isFalse);
    expect(draft.phase, OfflineAttendancePhase.verifyOnly);
    final next = f.verify(draft, 39);
    expect(draft.payloadForCommand(f.at(40), next), payload);
    expect(
      draft.payloadForCommand(f.at(41, scopeSchool: f.other), next),
      isNull,
    );
    expect(draft.phase, OfflineAttendancePhase.closed);
    expect(draft.resolveReceipt(f.at(42), next, receipt), isFalse);
    expect(draft.payloadForCommand(f.at(42), send), isNull);
  });

  test('an unacquired send cannot confirm; only fresh verify remains', () {
    final f = _Fixture();
    final draft = f.reviewed();
    final send = f.dispatch(draft);
    expect(draft.resolveReceipt(f.at(7), send, receipt), isFalse);
    expect(draft.phase, OfflineAttendancePhase.verifyOnly);
    expect(draft.payloadForCommand(f.at(7), send), isNull);
    expect(draft.readHistoricalReceipt(f.at(7)), isNull);
    final verification = f.verify(draft, 8);
    expect(
      draft.payloadForCommand(f.at(9), verification)?.operationId,
      _operation,
    );
    expect(draft.resolveReceipt(f.at(10), verification, receipt), isTrue);
    expect(draft.readHistoricalReceipt(f.at(10)), receipt);
  });

  test('an acknowledgement without exact journal handoff cannot dispatch', () {
    final f = _Fixture();
    final draft = f.reviewed();
    final journal = draft.beginJournal(f.at(5), f.ready(draft))!;
    final foreignDraft = f.reviewed();
    final foreign = foreignDraft.beginJournal(f.at(5), f.ready(foreignDraft))!;
    expect(foreignDraft.payloadForJournal(f.at(5), foreign), isNotNull);
    expect(draft.payloadForJournal(f.at(5), foreign), isNull);
    expect(foreignDraft.payloadForJournal(f.at(5), journal), isNull);
    expect(
      draft.dispatchRecorded(f.at(6), journal, authorityStillCurrent: true),
      isNull,
    );
    expect(draft.phase, OfflineAttendancePhase.verifyOnly);
    expect(draft.payloadForJournal(f.at(6), journal), isNull);
    expect(
      draft.dispatchRecorded(f.at(7), journal, authorityStillCurrent: true),
      isNull,
    );
    final command = f.verify(draft, 8);
    final payload = draft.payloadForCommand(f.at(9), command)!;
    expect(payload.operationId, _operation);
    expect(payload.marks.single.learner, same(f.learner));
    expect(draft.resolveReceipt(f.at(10), command, receipt), isTrue);
  });

  test('interruption before any journal handoff purges the draft', () {
    final f = _Fixture();
    final draft = f.reviewed();
    final journal = draft.beginJournal(f.at(5), f.ready(draft))!;
    expect(draft.phase, OfflineAttendancePhase.journalPending);
    draft.interrupt();
    expect(draft.phase, OfflineAttendancePhase.closed);
    expect(draft.payloadForJournal(f.at(5), journal), isNull);
    final resumed = f.at(6, foreground: OfflineAttendanceHandle());
    expect(draft.requestFreshProof(resumed), isNull);
    expect(draft.readHistoricalReceipt(resumed), isNull);
    expect(
      draft.dispatchRecorded(resumed, journal, authorityStillCurrent: true),
      isNull,
    );
  });

  test(
    'interruption after handoff keeps only fresh read-only verification',
    () {
      final f = _Fixture();
      final draft = f.reviewed();
      final journal = draft.beginJournal(f.at(5), f.ready(draft))!;
      final handedOff = draft.payloadForJournal(f.at(5), journal)!;
      draft.interrupt();
      expect(draft.phase, OfflineAttendancePhase.verifyOnly);
      final next = OfflineAttendanceHandle();
      final resumed = f.at(6, foreground: next);
      expect(draft.payloadForJournal(resumed, journal), isNull);
      expect(
        draft.dispatchRecorded(resumed, journal, authorityStillCurrent: true),
        isNull,
      );
      final check = f.verify(draft, 7, foreground: next);
      expect(
        draft.payloadForCommand(f.at(8, foreground: next), check),
        handedOff,
      );
      expect(
        draft.resolveReceipt(f.at(9, foreground: next), check, receipt),
        isTrue,
      );
    },
  );

  test('receipt requires exact handoff from the current verify attempt', () {
    final f = _Fixture();
    final draft = f.reviewed();
    f.dispatch(draft);
    draft.interrupt();
    final next = OfflineAttendanceHandle();
    final unused = f.verify(draft, 8, foreground: next);
    final unrelated = f.reviewed();
    f.dispatch(unrelated);
    unrelated.interrupt();
    final foreign = f.verify(unrelated, 8, foreground: next);
    final context = f.at(9, foreground: next);
    expect(unrelated.payloadForCommand(context, foreign), isNotNull);
    expect(draft.payloadForCommand(context, foreign), isNull);
    expect(draft.resolveReceipt(context, unused, receipt), isFalse);
    expect(draft.phase, OfflineAttendancePhase.verifyOnly);
    expect(draft.readHistoricalReceipt(context), isNull);
    expect(draft.payloadForCommand(context, unused), isNull);

    final current = f.verify(draft, 10, foreground: next);
    final then = f.at(11, foreground: next);
    expect(draft.payloadForCommand(then, current)?.operationId, _operation);
    expect(draft.resolveReceipt(then, unused, receipt), isFalse);
    expect(draft.resolveReceipt(then, current, receipt), isTrue);
    expect(draft.readHistoricalReceipt(then), receipt);
  });

  test('loss of current authority before journal acknowledgement closes', () {
    final f = _Fixture();
    final draft = f.reviewed();
    final journal = draft.beginJournal(f.at(5), f.ready(draft))!;
    expect(draft.payloadForJournal(f.at(5), journal), isNotNull);
    expect(
      draft.dispatchRecorded(f.at(6), journal, authorityStillCurrent: false),
      isNull,
    );
    expect(draft.phase, OfflineAttendancePhase.closed);
    expect(
      draft.dispatchRecorded(f.at(7), journal, authorityStillCurrent: true),
      isNull,
    );
  });

  test(
    'delayed acknowledgement or interruption dismisses send permanently',
    () {
      final f = _Fixture();
      final beforeJournal = f.reviewed();
      final unusedReady = f.ready(beforeJournal);
      expect(beforeJournal.beginJournal(f.at(33), unusedReady), isNull);
      expect(beforeJournal.phase, OfflineAttendancePhase.reviewed);
      beforeJournal.interrupt();
      expect(beforeJournal.phase, OfflineAttendancePhase.closed);

      for (final interrupt in [false, true]) {
        final draft = f.reviewed();
        final journal = draft.beginJournal(f.at(5), f.ready(draft))!;
        final reserved = draft.payloadForJournal(f.at(5), journal)!;
        if (interrupt) draft.interrupt();
        expect(
          draft.dispatchRecorded(
            f.at(33),
            journal,
            authorityStillCurrent: true,
          ),
          isNull,
        );
        expect(draft.phase, OfflineAttendancePhase.verifyOnly);
        final epoch = interrupt ? OfflineAttendanceHandle() : null;
        final verify = f.verify(draft, 34, foreground: epoch);
        expect(draft.payloadForJournal(f.at(5), journal), isNull);
        expect(
          draft.payloadForCommand(f.at(35, foreground: epoch), verify),
          reserved,
        );
      }
    },
  );

  test('uncertain write verifies repeatedly only by fresh exact proof; null never resends', () {
    final f = _Fixture();
    final draft = f.reviewed();
    final send = f.dispatch(draft);
    final submitted = draft.payloadForCommand(f.at(6), send)!;
    draft.resolveWriteFailure(
      f.at(7),
      send,
      OfflineAttendanceWriteResult.uncertain,
    );
    expect(draft.phase, OfflineAttendancePhase.verifyOnly);
    expect(draft.resolveReceipt(f.at(8), send, receipt), isFalse);
    final first = f.verify(draft, 9);
    expect(draft.payloadForCommand(f.at(10), first), isNotNull);
    expect(draft.resolveReceipt(f.at(11), first, null), isFalse);
    expect(draft.readHistoricalReceipt(f.at(11)), isNull);
    expect(draft.reopen(f.at(11)), isFalse);
    expect(draft.review(f.at(11)), isFalse);
    final second = f.verify(draft, 12);
    expect(draft.payloadForCommand(f.at(6), send), isNull);
    expect(draft.payloadForCommand(f.at(13), second), submitted);
    expect(draft.resolveReceipt(f.at(14), first, receipt), isFalse);
    expect(draft.resolveReceipt(f.at(14), second, receipt), isTrue);
    expect(draft.readHistoricalReceipt(f.at(14)), receipt);
    expect(draft.phase, OfflineAttendancePhase.confirmedHistorically);
    expect(draft.selectedCount, 0);
    expect(draft.requestFreshProof(f.at(15)), isNull);
    draft.revoke();
    expect(draft.readHistoricalReceipt(f.at(15)), isNull);
  });

  test('changed foreground after dispatch ignores old callback and reproves exact identity', () {
    final f = _Fixture();
    final draft = f.reviewed();
    final send = f.dispatch(draft);
    draft.interrupt();
    final foreground = OfflineAttendanceHandle();
    final verify = f.verify(draft, 8, foreground: foreground);
    expect(
      draft.payloadForCommand(f.at(9, foreground: foreground), verify),
      isNotNull,
    );
    expect(draft.resolveReceipt(f.at(10), send, receipt), isFalse);
    expect(
      draft.resolveReceipt(f.at(10, foreground: foreground), verify, receipt),
      isTrue,
    );

    final foreign = f.reviewed();
    f.dispatch(foreign);
    foreign.interrupt();
    expect(
      foreign.requestFreshProof(f.at(8, scopeActor: OfflineAttendanceHandle())),
      isNull,
    );
    expect(foreign.phase, OfflineAttendancePhase.closed);
  });

  test(
    'interrupted original foreground cannot reenter or emit any command',
    () {
      final f = _Fixture();
      final draft = f.reviewed();
      final send = f.dispatch(draft);
      draft.interrupt();

      expect(draft.requestFreshProof(f.at(8)), isNull);
      expect(draft.phase, OfflineAttendancePhase.closed);
      expect(draft.resolveReceipt(f.at(9), send, receipt), isFalse);
      expect(
        draft.requestFreshProof(f.at(9, foreground: OfflineAttendanceHandle())),
        isNull,
      );
    },
  );

  test('A to B to A is rejected even after successful reentry in B', () {
    final f = _Fixture();
    final draft = f.reviewed();
    f.dispatch(draft);
    draft.interrupt();
    final epochB = OfflineAttendanceHandle();
    final verifyB = f.verify(draft, 8, foreground: epochB);
    expect(verifyB, isA<OfflineAttendanceVerifyCommand>());

    draft.interrupt();
    expect(draft.requestFreshProof(f.at(10)), isNull);
    expect(draft.phase, OfflineAttendancePhase.closed);
    expect(
      draft.resolveReceipt(f.at(11, foreground: epochB), verifyB, receipt),
      isFalse,
    );
  });

  test(
    'stale proof, failure and receipt cannot consume a current exact attempt',
    () {
      final f = _Fixture();
      final draft = f.reviewed();
      final send = f.dispatch(draft);
      expect(send, isA<OfflineAttendanceSendCommand>());
      draft.interrupt();

      final epochB = OfflineAttendanceHandle();
      final proofB = draft.requestFreshProof(f.at(8, foreground: epochB))!;
      draft.interrupt();
      final epochC = OfflineAttendanceHandle();
      final current = f.at(10, foreground: epochC);
      final proofC = draft.requestFreshProof(current)!;

      // Even a replay with deliberately invalid times or old context must be
      // rejected on correlation first, not interpreted as a current handoff.
      expect(
        draft.acceptVerifyProof(
          f.at(8, foreground: epochB),
          proofB,
          observedAt: f.at(8).tick,
          authorized: false,
        ),
        isNull,
      );
      draft.resolveWriteFailure(
        f.at(4),
        send,
        OfflineAttendanceWriteResult.denied,
      );
      expect(draft.resolveReceipt(f.at(4), send, receipt), isFalse);
      expect(draft.phase, OfflineAttendancePhase.verifyOnly);
      final verify = draft.acceptVerifyProof(
        current,
        proofC,
        observedAt: current.tick,
        authorized: true,
      )!;
      expect(draft.payloadForCommand(f.at(4), send), isNull);
      final payload = draft.payloadForCommand(current, verify)!;
      expect(payload.scope, current.scope);
      expect(payload.operationId, _operation);
      expect(payload.marks, [
        (learner: f.learner, status: _present, expectedRevision: 0),
      ]);
      expect(
        draft.resolveReceipt(f.at(11, foreground: epochC), verify, receipt),
        isTrue,
      );
    },
  );

  test('retirement history stays bounded and closes instead of evicting', () {
    final f = _Fixture();
    final draft = f.reviewed();
    f.dispatch(draft);
    for (var i = 0; i < 8; i++) {
      draft.interrupt();
      draft.interrupt(); // A duplicate lifecycle signal retires no extra epoch.
      expect(draft.phase, OfflineAttendancePhase.verifyOnly);
      f.verify(draft, 8 + 2 * i, foreground: OfflineAttendanceHandle());
    }
    draft.interrupt();
    expect(draft.phase, OfflineAttendancePhase.closed);
    expect(
      draft.requestFreshProof(f.at(25, foreground: OfflineAttendanceHandle())),
      isNull,
    );
  });

  test(
    'definitive conflict/denial is terminal; verification denial closes',
    () {
      final f = _Fixture();
      for (final failure in [
        OfflineAttendanceWriteResult.conflict,
        OfflineAttendanceWriteResult.denied,
      ]) {
        final draft = f.reviewed();
        final send = f.dispatch(draft);
        draft.resolveWriteFailure(f.at(7), send, failure);
        expect(draft.phase, OfflineAttendancePhase.closed);
        expect(draft.requestFreshProof(f.at(8)), isNull);
      }
      final draft = f.reviewed();
      final send = f.dispatch(draft);
      draft.resolveWriteFailure(
        f.at(7),
        send,
        OfflineAttendanceWriteResult.uncertain,
      );
      final verify = f.verify(draft, 8);
      draft.resolveVerifyFailure(
        f.at(10),
        verify,
        OfflineAttendanceReceiptFailure.denied,
      );
      expect(draft.phase, OfflineAttendancePhase.closed);
    },
  );

  test('historical receipt is visible in the same live context, then purged at expiry', () {
    final f = _Fixture();
    final draft = f.prepare(expiresAt: const Duration(seconds: 10))!;
    expect(draft.edit(f.at(1), f.learner, _present), isTrue);
    expect(draft.review(f.at(2)), isTrue);
    final send = f.dispatch(draft);
    expect(draft.readHistoricalReceipt(f.at(6)), isNull);
    expect(draft.payloadForCommand(f.at(6), send), isNotNull);
    expect(draft.resolveReceipt(f.at(7), send, receipt), isTrue);
    expect(draft.readHistoricalReceipt(f.at(9)), receipt);
    expect(draft.readHistoricalReceipt(f.at(10)), isNull);
    expect(draft.phase, OfflineAttendancePhase.closed);
    expect(draft.readHistoricalReceipt(f.at(9)), isNull);
  });

  test('historical receipt cannot be read in stale or foreign scope', () {
    final f = _Fixture();
    final unknown = OfflineAttendanceHandle();
    for (final context in [
      f.at(6),
      f.at(8, foreground: unknown),
      f.at(8, scopeSchool: unknown),
      f.at(8, scopeActor: unknown),
      f.at(8, day: '2026-11-28'),
    ]) {
      final draft = f.reviewed();
      final send = f.dispatch(draft);
      expect(draft.payloadForCommand(f.at(6), send), isNotNull);
      expect(draft.resolveReceipt(f.at(7), send, receipt), isTrue);
      expect(draft.readHistoricalReceipt(context), isNull);
      expect(draft.phase, OfflineAttendancePhase.closed);
      expect(draft.readHistoricalReceipt(f.at(8)), isNull);
    }
  });

  test('confirmed verification keeps the new epoch only and never reopens', () {
    final f = _Fixture();
    final draft = f.reviewed();
    final send = f.dispatch(draft);
    draft.interrupt();
    final next = OfflineAttendanceHandle();
    final verify = f.verify(draft, 8, foreground: next);
    final current = f.at(10, foreground: next);
    expect(draft.readHistoricalReceipt(current), isNull);
    expect(draft.resolveReceipt(current, send, receipt), isFalse);
    expect(draft.payloadForCommand(current, verify), isNotNull);
    expect(draft.resolveReceipt(current, verify, receipt), isTrue);
    expect(draft.readHistoricalReceipt(current), receipt);
    draft.interrupt();
    expect(draft.readHistoricalReceipt(f.at(11, foreground: next)), isNull);
    expect(draft.readHistoricalReceipt(f.at(11)), isNull);
    expect(draft.phase, OfflineAttendancePhase.closed);
  });

  test(
    'malformed or stale receipts do not affect official marks or allow sends',
    () {
      final f = _Fixture();
      for (final candidate in [
        (f.at(7), (operationId: _differentOperation, appliedCount: 1)),
        (f.at(7), (operationId: _operation, appliedCount: 2)),
        (f.at(36), receipt),
      ]) {
        final draft = f.reviewed();
        final send = f.dispatch(draft);
        expect(draft.payloadForCommand(f.at(6), send), isNotNull);
        expect(draft.resolveReceipt(candidate.$1, send, candidate.$2), isFalse);
        expect(draft.phase, OfflineAttendancePhase.verifyOnly);
        expect(draft.readHistoricalReceipt(candidate.$1), isNull);
      }
      final draft = f.reviewed();
      final send = f.dispatch(draft);
      expect(draft.payloadForCommand(f.at(6), send), isNotNull);
      expect(draft.resolveReceipt(f.at(7), send, receipt), isTrue);
      expect(draft.readHistoricalReceipt(f.at(7)), receipt);
    },
  );
}
