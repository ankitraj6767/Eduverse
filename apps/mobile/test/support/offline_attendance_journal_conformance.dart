/// Test-only conformance contract for a future offline attendance journal.
///
/// All keys are synthetic opaque strings. This suite uses no learner payload,
/// device key, clock, filesystem, database, network, or actual authorization.
/// Passing it cannot qualify encrypted persistence or process/device recovery.
library;

import 'package:flutter_test/flutter_test.dart';

typedef SyntheticJournalKey = ({String scope, String operation});
enum SyntheticJournalPhase { prepared, reserved, dispatchClaimed }

typedef SyntheticJournalSnapshot = ({
  SyntheticJournalKey key,
  int revision,
  SyntheticJournalPhase phase,
});

/// Acknowledgement of an exclusive reservation in the fixture's authoritative
/// journal. It is deliberately not part of a serialized draft snapshot.
abstract interface class SyntheticReservation {
  SyntheticJournalKey get key;
}

abstract interface class SyntheticAttendanceJournal {
  /// Commit the exact prepared-to-reserved transition, or reject. An error or
  /// missing acknowledgement is never permission to send or to reserve again
  /// from the same possibly-dispatched attempt.
  Future<SyntheticReservation?> reserve(SyntheticJournalSnapshot prepared);

  /// Consume this acknowledged reservation exactly once, durably, before a
  /// request is allowed. Unknown acknowledgement never authorizes dispatch.
  Future<bool> claimDispatch(SyntheticReservation reservation);
}

typedef SyntheticAttendanceReceipt = ({SyntheticJournalKey key});

abstract interface class SyntheticAttendanceEndpoint {
  Future<void> dispatch(SyntheticJournalKey key);
  Future<SyntheticAttendanceReceipt?> observe(SyntheticJournalKey key);
}

enum SyntheticJournalFault {
  beforeReservationCommit,
  afterReservationCommitBeforeAcknowledgement,
  afterClaimCommitBeforeAcknowledgement,
  afterServerCommitBeforeReply,
}

/// A future adapter can implement this fixture on an isolated synthetic store
/// to run the identical boundary tests. Fault injection and truth inspection
/// are test witnesses, not APIs intended for the production client.
abstract interface class OfflineJournalConformanceFixture {
  SyntheticAttendanceJournal openJournal();
  SyntheticAttendanceEndpoint get endpoint;
  SyntheticJournalSnapshot get initial;
  SyntheticJournalPhase get authoritativePhase;
  int get dispatches;
  int get serverRecords;
  int get observations;
  void faultOnce(SyntheticJournalFault fault);

  /// Model a backend which cannot attest the current journal lineage. The
  /// contract requires refusal; it does not detect or simulate actual rollback.
  void markProvenanceUntrusted();
}

/// Coordinator under test only. A real implementation must additionally prove
/// authority, trusted time, scope, durable exact payload and authenticated keys.
/// This object is neither that implementation nor a runtime entry point.
final class SyntheticJournalClient {
  SyntheticJournalClient(this._journal,this._endpoint,this._prepared);
  final SyntheticAttendanceJournal _journal;
  final SyntheticAttendanceEndpoint _endpoint;
  final SyntheticJournalSnapshot _prepared;
  bool _reservationAttempted=false,_dispatchAttempted=false;
  SyntheticReservation? _ack;

  Future<bool> reserveOnce() async {
    if(_reservationAttempted)return false;
    _reservationAttempted=true;
    try {
      final ack=await _journal.reserve(_prepared);
      if(ack==null||ack.key!=_prepared.key)return false;
      _ack=ack;
      return true;
    } catch (_) {
      // Unknown reservation outcome is not absence or permission to resend.
      return false;
    }
  }

  Future<bool> dispatchOnce() async {
    final ack=_ack;
    if(!_reservationAttempted||_dispatchAttempted||ack==null)return false;
    _dispatchAttempted=true;
    _ack=null;
    try {
      if(!await _journal.claimDispatch(ack))return false;
      await _endpoint.dispatch(_prepared.key);
      return true;
    } catch (_) {
      // Any ambiguous reservation/dispatch/result remains observation only.
      return false;
    }
  }

  /// Explicit read-only call for the original opaque operation. A null result
  /// is unknown; it never permits a retry or a replacement operation.
  Future<SyntheticAttendanceReceipt?> observeOriginal() async {
    if(!_reservationAttempted)return null;
    // Once choosing observation, discard any remaining volatile send right.
    _dispatchAttempted=true;
    _ack=null;
    try {
      final result=await _endpoint.observe(_prepared.key);
      return result?.key==_prepared.key?result:null;
    } catch (_) {
      return null;
    }
  }
}

/// No tests depend on the fake's private internals. An alternative synthetic
/// fixture can run these same cases to prove its adapter boundary behavior.
void runOfflineJournalConformance(OfflineJournalConformanceFixture Function() fixture) {
  SyntheticJournalClient client(OfflineJournalConformanceFixture f,
      [SyntheticJournalSnapshot? saved]) =>
    SyntheticJournalClient(f.openJournal(),f.endpoint,saved??f.initial);

  test('no dispatch without an acknowledged committed reservation; failed attempt cannot resend',()async{
    final f=fixture(),c=client(f);
    expect(await c.dispatchOnce(),isFalse);
    expect(f.dispatches,0);
    f.faultOnce(SyntheticJournalFault.beforeReservationCommit);
    expect(await c.reserveOnce(),isFalse);
    expect(f.authoritativePhase,SyntheticJournalPhase.prepared);
    expect(await c.reserveOnce(),isFalse);
    expect(await c.dispatchOnce(),isFalse);
    expect(f.dispatches,0);expect(f.serverRecords,0);
    expect(await c.observeOriginal(),isNull);
    expect(f.observations,1);
    expect(await c.dispatchOnce(),isFalse);
  });

  test('lost committed reservation acknowledgement is never reused from another client',()async{
    final f=fixture(),saved=f.initial,first=client(f);
    f.faultOnce(SyntheticJournalFault.afterReservationCommitBeforeAcknowledgement);
    expect(await first.reserveOnce(),isFalse);
    expect(f.authoritativePhase,SyntheticJournalPhase.reserved);
    expect(await first.dispatchOnce(),isFalse);
    final recreated=client(f,saved);
    expect(await recreated.reserveOnce(),isFalse);
    expect(await recreated.dispatchOnce(),isFalse);
    expect(await recreated.observeOriginal(),isNull);
    expect(f.dispatches,0);expect(f.serverRecords,0);expect(f.observations,1);
    expect(f.authoritativePhase,SyntheticJournalPhase.reserved);
  });

  test('abandon after acknowledged reserve before send; stale prepared snapshot cannot resurrect',()async{
    final f=fixture(),saved=f.initial,abandoned=client(f);
    expect(await abandoned.reserveOnce(),isTrue);
    expect(f.authoritativePhase,SyntheticJournalPhase.reserved);
    // Do not pass the old live acknowledgement to the replacement client.
    final recreated=client(f,saved);
    expect(await recreated.reserveOnce(),isFalse);
    expect(await recreated.dispatchOnce(),isFalse);
    expect(await recreated.observeOriginal(),isNull);
    expect(f.authoritativePhase,SyntheticJournalPhase.reserved);
    expect(f.dispatches,0);expect(f.serverRecords,0);expect(f.observations,1);
  });

  test('explicit observation consumes any remaining volatile send right',()async{
    final f=fixture(),c=client(f);
    expect(await c.reserveOnce(),isTrue);
    expect(await c.observeOriginal(),isNull);
    expect(await c.dispatchOnce(),isFalse);
    expect(await c.reserveOnce(),isFalse);
    expect(f.authoritativePhase,SyntheticJournalPhase.reserved);
    expect(f.dispatches,0);expect(f.serverRecords,0);expect(f.observations,1);
  });

  test('lost dispatch claim acknowledgement cannot authorize transport even though claim committed',()async{
    final f=fixture(),saved=f.initial,c=client(f);
    expect(await c.reserveOnce(),isTrue);
    f.faultOnce(SyntheticJournalFault.afterClaimCommitBeforeAcknowledgement);
    expect(await c.dispatchOnce(),isFalse);
    expect(f.authoritativePhase,SyntheticJournalPhase.dispatchClaimed);
    final recreated=client(f,saved);
    expect(await recreated.reserveOnce(),isFalse);
    expect(await recreated.dispatchOnce(),isFalse);
    expect(await recreated.observeOriginal(),isNull);
    expect(await c.dispatchOnce(),isFalse);
    expect(f.dispatches,0);expect(f.serverRecords,0);expect(f.observations,1);
  });

  test('simulated server commit before reply permits only original explicit read-only observation',()async{
    final f=fixture(),saved=f.initial,first=client(f);
    expect(await first.reserveOnce(),isTrue);
    f.faultOnce(SyntheticJournalFault.afterServerCommitBeforeReply);
    expect(await first.dispatchOnce(),isFalse);
    expect(f.authoritativePhase,SyntheticJournalPhase.dispatchClaimed);
    expect(f.dispatches,1);expect(f.serverRecords,1);expect(f.observations,0);
    expect(await first.dispatchOnce(),isFalse);
    final recreated=client(f,saved);
    expect(await recreated.reserveOnce(),isFalse);
    expect(await recreated.dispatchOnce(),isFalse);
    expect(f.observations,0);
    expect((await recreated.observeOriginal())?.key,saved.key);
    expect((await first.observeOriginal())?.key,saved.key);
    expect(f.dispatches,1);expect(f.serverRecords,1);expect(f.observations,2);
    expect(await recreated.reserveOnce(),isFalse);
    expect(await recreated.dispatchOnce(),isFalse);
    expect(f.authoritativePhase,SyntheticJournalPhase.dispatchClaimed);
  });

  test('competing independently constructed clients reserve at most once and cannot double dispatch',()async{
    final f=fixture(),saved=f.initial,first=client(f),second=client(f);
    final results=await Future.wait([first.reserveOnce(),second.reserveOnce()]);
    expect(results.where((ok)=>ok),hasLength(1));
    expect(f.authoritativePhase,SyntheticJournalPhase.reserved);
    final sends=await Future.wait([first.dispatchOnce(),second.dispatchOnce(),first.dispatchOnce(),second.dispatchOnce()]);
    expect(sends.where((ok)=>ok),hasLength(1));
    expect(f.authoritativePhase,SyntheticJournalPhase.dispatchClaimed);
    expect(f.dispatches,1);expect(f.serverRecords,1);
    final stale=client(f,saved);
    expect(await stale.reserveOnce(),isFalse);
    expect(await stale.dispatchOnce(),isFalse);
    expect((await stale.observeOriginal())?.key,saved.key);
    expect(f.dispatches,1);expect(f.serverRecords,1);
  });

  test('journal acknowledgement is exclusive at backend boundary, not only client boolean',()async{
    final f=fixture(),a=f.openJournal(),b=f.openJournal();
    final ack=await a.reserve(f.initial);
    expect(ack,isNotNull);
    final acknowledged=ack!;
    final claims=await Future.wait([a.claimDispatch(acknowledged),b.claimDispatch(acknowledged)]);
    expect(claims.where((ok)=>ok),hasLength(1));
    expect(f.authoritativePhase,SyntheticJournalPhase.dispatchClaimed);
    expect(f.dispatches,0);expect(f.serverRecords,0);
    expect(await b.reserve(f.initial),isNull);
    expect(await b.claimDispatch(acknowledged),isFalse);
  });

  test('wrong exact scope cannot see original observation or acquire reservation',()async{
    final f=fixture(),saved=f.initial,first=client(f);
    expect(await first.reserveOnce(),isTrue);expect(await first.dispatchOnce(),isTrue);
    final foreign=(key:(scope:'synthetic-other-scope',operation:saved.key.operation),
      revision:saved.revision,phase:saved.phase);
    final wrong=client(f,foreign);
    expect(await wrong.reserveOnce(),isFalse);
    expect(await wrong.dispatchOnce(),isFalse);
    expect(await wrong.observeOriginal(),isNull);
    expect(f.dispatches,1);expect(f.serverRecords,1);
  });

  test('untrusted current lineage fails closed; no simulated restoration claim',()async{
    final f=fixture(),saved=f.initial,first=client(f);
    expect(await first.reserveOnce(),isTrue);
    f.markProvenanceUntrusted();
    final recreated=client(f,saved);
    expect(await recreated.reserveOnce(),isFalse);
    expect(await recreated.dispatchOnce(),isFalse);
    expect(await first.dispatchOnce(),isFalse);
    expect(f.dispatches,0);expect(f.serverRecords,0);
    expect(f.authoritativePhase,SyntheticJournalPhase.reserved);
  });
}
