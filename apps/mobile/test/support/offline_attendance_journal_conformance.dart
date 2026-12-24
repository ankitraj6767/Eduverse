/// Test-only conformance contract for a future offline attendance journal.
///
/// All keys and payload tags are synthetic opaque strings, not real data or digests.
/// This suite uses no learner payload,
/// device key, clock, filesystem, database, network, or actual authorization.
/// Passing it cannot qualify encrypted persistence or process/device recovery.
library;

import 'package:flutter_test/flutter_test.dart';

typedef SyntheticJournalKey = ({String scope, String operation});
enum SyntheticJournalPhase { prepared, reserved, dispatchClaimed }

typedef SyntheticJournalSnapshot = ({
  SyntheticJournalKey key,
  String payloadTag,
  int revision,
  SyntheticJournalPhase phase,
});

/// Acknowledgement of an exclusive reservation in the fixture's authoritative
/// journal. It is deliberately not part of a serialized draft snapshot.
abstract interface class SyntheticReservation {
  SyntheticJournalKey get key;
  String get payloadTag;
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

typedef SyntheticAttendanceReceipt = ({SyntheticJournalKey key,String payloadTag});

abstract interface class SyntheticAttendanceEndpoint {
  Future<void> dispatch(SyntheticJournalKey key,String payloadTag);
  Future<SyntheticAttendanceReceipt?> observe(SyntheticJournalKey key,String payloadTag);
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
      if(ack==null||ack.key!=_prepared.key||ack.payloadTag!=_prepared.payloadTag)return false;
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
      await _endpoint.dispatch(_prepared.key,_prepared.payloadTag);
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
      final result=await _endpoint.observe(_prepared.key,_prepared.payloadTag);
      return result!=null&&result.key==_prepared.key&&result.payloadTag==_prepared.payloadTag?result:null;
    } catch (_) {
      return null;
    }
  }
}

/// A deliberately misbound acknowledgement: the real synthetic reservation can
/// commit, but the caller must not treat a different tag as its send right.
final class _MisboundReservation implements SyntheticReservation {
  const _MisboundReservation(this.key,this.payloadTag);
  @override final SyntheticJournalKey key;
  @override final String payloadTag;
}
final class _MisboundJournal implements SyntheticAttendanceJournal {
  _MisboundJournal(this.delegate);
  final SyntheticAttendanceJournal delegate;
  int claims=0;
  @override
  Future<SyntheticReservation?> reserve(SyntheticJournalSnapshot prepared)async{
    final ack=await delegate.reserve(prepared);
    return ack==null?null:_MisboundReservation(ack.key,'synthetic-different-payload');
  }
  @override
  Future<bool> claimDispatch(SyntheticReservation reservation){
    claims++;
    return delegate.claimDispatch(reservation);
  }
}
final class _MisboundObservationEndpoint implements SyntheticAttendanceEndpoint {
  const _MisboundObservationEndpoint(this.delegate);
  final SyntheticAttendanceEndpoint delegate;
  @override
  Future<void> dispatch(SyntheticJournalKey key,String payloadTag)=>delegate.dispatch(key,payloadTag);
  @override
  Future<SyntheticAttendanceReceipt?> observe(SyntheticJournalKey key,String payloadTag)async{
    final result=await delegate.observe(key,payloadTag);
    return result==null?null:(key:result.key,payloadTag:'synthetic-different-payload');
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
      payloadTag:saved.payloadTag,revision:saved.revision,phase:saved.phase);
    final wrong=client(f,foreign);
    expect(await wrong.reserveOnce(),isFalse);
    expect(await wrong.dispatchOnce(),isFalse);
    expect(await wrong.observeOriginal(),isNull);
    expect(f.dispatches,1);expect(f.serverRecords,1);
  });

  test('same operation and scope cannot bind a substituted synthetic payload',()async{
    final f=fixture(),saved=f.initial;
    final changed=(key:saved.key,payloadTag:'synthetic-different-payload',revision:saved.revision,phase:saved.phase);
    final wrong=client(f,changed);
    expect(await wrong.reserveOnce(),isFalse);
    expect(await wrong.dispatchOnce(),isFalse);
    expect(f.authoritativePhase,SyntheticJournalPhase.prepared);
    final original=client(f,saved);
    expect(await original.reserveOnce(),isTrue);
    expect(await original.dispatchOnce(),isTrue);
    expect((await original.observeOriginal())?.payloadTag,saved.payloadTag);
    expect(await wrong.observeOriginal(),isNull);
    expect(f.dispatches,1);expect(f.serverRecords,1);
    final replay=client(f,changed);
    expect(await replay.reserveOnce(),isFalse);
    expect(await replay.dispatchOnce(),isFalse);
    expect(await replay.observeOriginal(),isNull);
    expect(f.dispatches,1);expect(f.serverRecords,1);
  });

  test('committed reservation with misbound acknowledgement never authorizes dispatch',()async{
    final f=fixture(),saved=f.initial;
    final journal=_MisboundJournal(f.openJournal());
    final c=SyntheticJournalClient(journal,f.endpoint,saved);
    expect(await c.reserveOnce(),isFalse);
    expect(f.authoritativePhase,SyntheticJournalPhase.reserved);
    expect(await c.dispatchOnce(),isFalse);
    expect(journal.claims,0);
    expect(await c.observeOriginal(),isNull);
    final reopened=client(f,saved);
    expect(await reopened.reserveOnce(),isFalse);
    expect(await reopened.dispatchOnce(),isFalse);
    expect(f.dispatches,0);expect(f.serverRecords,0);
  });

  test('endpoint independently refuses a mismatched opaque tag after the exact journal claim',()async{
    final f=fixture(),saved=f.initial,journal=f.openJournal();
    final ack=await journal.reserve(saved);
    expect(ack,isNotNull);
    final acknowledged=ack!;
    expect(await journal.claimDispatch(acknowledged),isTrue);
    await expectLater(f.endpoint.dispatch(saved.key,'synthetic-different-payload'),throwsA(anything));
    expect(f.dispatches,1);expect(f.serverRecords,0);
    expect(await f.endpoint.observe(saved.key,saved.payloadTag),isNull);
    expect(await journal.reserve(saved),isNull);
    expect(await journal.claimDispatch(acknowledged),isFalse);
  });

  test('same operation receipt with contradictory payload tag is not original evidence',()async{
    final f=fixture(),saved=f.initial;
    final c=SyntheticJournalClient(f.openJournal(),_MisboundObservationEndpoint(f.endpoint),saved);
    expect(await c.reserveOnce(),isTrue);
    f.faultOnce(SyntheticJournalFault.afterServerCommitBeforeReply);
    expect(await c.dispatchOnce(),isFalse);
    expect(await c.observeOriginal(),isNull);
    expect(await c.dispatchOnce(),isFalse);
    final reopened=client(f,saved);
    expect(await reopened.reserveOnce(),isFalse);
    final observed=await reopened.observeOriginal();
    expect(observed?.key,saved.key);
    expect(observed?.payloadTag,saved.payloadTag);
    expect(f.dispatches,1);expect(f.serverRecords,1);expect(f.observations,2);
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
