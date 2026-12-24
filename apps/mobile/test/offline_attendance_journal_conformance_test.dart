import 'support/offline_attendance_journal_conformance.dart';

/// Shared in-memory fixture state. The client objects are independently
/// reconstructed, but this is NOT a durable store, OS process termination,
/// transactional filesystem, rollback detection, or real server.
final class _FakeAtomicJournalFixture implements OfflineJournalConformanceFixture {
  _FakeAtomicJournalFixture() : _row=_initial;
  static const _key=(scope:'synthetic-scope-one',operation:'synthetic-operation-one');
  static const SyntheticJournalSnapshot _initial=(key:_key,payloadTag:'synthetic-payload-one',revision:0,phase:SyntheticJournalPhase.prepared);
  SyntheticJournalSnapshot _row;
  _FakeReservation? _reservation;
  SyntheticJournalFault? _fault;
  bool _trusted=true;
  final _recorded=<SyntheticJournalKey,SyntheticAttendanceReceipt>{};
  int _dispatches=0,_observations=0;

  @override
  SyntheticJournalSnapshot get initial=>_initial;
  @override
  SyntheticJournalPhase get authoritativePhase=>_row.phase;
  @override
  int get dispatches=>_dispatches;
  @override
  int get serverRecords=>_recorded.length;
  @override
  int get observations=>_observations;
  @override
  SyntheticAttendanceJournal openJournal()=>_FakeJournalConnection(this);
  @override
  SyntheticAttendanceEndpoint get endpoint=>_FakeEndpoint(this);

  @override
  void faultOnce(SyntheticJournalFault fault){
    if(_fault!=null)throw StateError('Fixture fault already armed');
    _fault=fault;
  }

  bool _consumeFault(SyntheticJournalFault fault){
    if(_fault!=fault)return false;
    _fault=null;return true;
  }

  @override
  void markProvenanceUntrusted(){_trusted=false;}

  Future<SyntheticReservation?> _reserve(SyntheticJournalSnapshot expected) async {
    // Give both independent clients an asynchronous opportunity to submit,
    // then perform the simulated compare-and-commit with no await in it.
    await Future<void>.value();
    if(!_trusted||expected!=_row||_row.phase!=SyntheticJournalPhase.prepared)return null;
    if(_consumeFault(SyntheticJournalFault.beforeReservationCommit)){
      throw StateError('Synthetic fault before reservation commit');
    }
    final ack=_FakeReservation(_row.key,_row.payloadTag);
    _reservation=ack;
    _row=(key:_row.key,payloadTag:_row.payloadTag,revision:_row.revision+1,phase:SyntheticJournalPhase.reserved);
    if(_consumeFault(SyntheticJournalFault.afterReservationCommitBeforeAcknowledgement)){
      throw StateError('Synthetic lost reservation acknowledgement');
    }
    return ack;
  }

  Future<bool> _claim(SyntheticReservation ack)async{
    await Future<void>.value();
    if(!_trusted||_row.phase!=SyntheticJournalPhase.reserved||
        !identical(ack,_reservation)||ack.key!=_row.key||ack.payloadTag!=_row.payloadTag){
      return false;
    }
    _reservation=null;
    _row=(key:_row.key,payloadTag:_row.payloadTag,revision:_row.revision+1,phase:SyntheticJournalPhase.dispatchClaimed);
    if(_consumeFault(SyntheticJournalFault.afterClaimCommitBeforeAcknowledgement)){
      throw StateError('Synthetic lost dispatch claim acknowledgement');
    }
    return true;
  }

  Future<void> _dispatch(SyntheticJournalKey key,String payloadTag)async{
    // A separate synthetic endpoint counts every attempted send before
    // idempotent record insertion. The conformance tests assert both counts.
    _dispatches++;
    if(_row.phase!=SyntheticJournalPhase.dispatchClaimed||key!=_row.key||payloadTag!=_row.payloadTag){
      throw StateError('Synthetic transport called without committed claim');
    }
    _recorded.putIfAbsent(key,()=>(key:key,payloadTag:payloadTag));
    if(_consumeFault(SyntheticJournalFault.afterServerCommitBeforeReply)){
      throw StateError('Synthetic reply lost after record commit');
    }
  }

  Future<SyntheticAttendanceReceipt?> _observe(SyntheticJournalKey key,String payloadTag)async{
    _observations++;
    final record=_recorded[key];
    return record!=null&&record.payloadTag==payloadTag?record:null;
  }
}

final class _FakeReservation implements SyntheticReservation {
  const _FakeReservation(this.key,this.payloadTag);
  @override
  final SyntheticJournalKey key;
  @override
  final String payloadTag;
}

final class _FakeJournalConnection implements SyntheticAttendanceJournal {
  const _FakeJournalConnection(this._fixture);
  final _FakeAtomicJournalFixture _fixture;
  @override
  Future<SyntheticReservation?> reserve(SyntheticJournalSnapshot prepared)=>
    _fixture._reserve(prepared);
  @override
  Future<bool> claimDispatch(SyntheticReservation reservation)=>
    _fixture._claim(reservation);
}

final class _FakeEndpoint implements SyntheticAttendanceEndpoint {
  const _FakeEndpoint(this._fixture);
  final _FakeAtomicJournalFixture _fixture;
  @override
  Future<void> dispatch(SyntheticJournalKey key,String payloadTag)=>_fixture._dispatch(key,payloadTag);
  @override
  Future<SyntheticAttendanceReceipt?> observe(SyntheticJournalKey key,String payloadTag)=>_fixture._observe(key,payloadTag);
}

void main(){
  runOfflineJournalConformance(_FakeAtomicJournalFixture.new);
}
