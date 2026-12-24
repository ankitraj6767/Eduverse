part of 'school_directory.dart';

extension StaffReceiptReversalGrant on SchoolMembership {
  bool get canReviewStaffReceiptReversal => permissions.contains('fees.read') &&
      permissions.contains('fees.payments.reverse');
}

/// Private internal ledger review only. No reversal request or financial action.
String? normalizeStaffReceiptReversalReason(String input) {
  // The native DTO bounds the raw UTF-16 length, then Java String.strip
  // precedes the ISO-control/FORMAT/SURROGATE check. The existing Java-strip
  // helper also rejects malformed surrogate pairs and NUL (never stripped).
  final value=_classCreationCanonical(input,300);
  if(value==null)return null;
  // Java 21 Character uses Unicode 15.0: reject precisely the Cf category,
  // not every character in an assigned script/block.
  bool range(int x,int a,int b)=>x>=a&&x<=b;
  for(final r in value.runes){
    if(r<32||range(r,127,159)||const {0xad,0x61c,0x6dd,0x70f,0x8e2,0x180e,0xfeff,0x110bd,0x110cd,0xe0001}.contains(r)||
      range(r,0x600,0x605)||range(r,0x890,0x891)||range(r,0x200b,0x200f)||range(r,0x202a,0x202e)||
      range(r,0x2060,0x2064)||range(r,0x2066,0x206f)||range(r,0xfff9,0xfffb)||
      range(r,0x13430,0x1343f)||range(r,0x1bca0,0x1bca3)||range(r,0x1d173,0x1d17a)||range(r,0xe0020,0xe007f)){
      return null;
    }
  }
  return value;
}

typedef _StaffReceiptReversalSnapshot = ({_KnownStaffReceiptRow receipt,FeeCurrency currency,String reason});

/// Retains the exact private row/reason only for the current protected access.
/// It exposes no payment or invoice identity and has no dispatch method.
final class StaffReceiptReversalReview {
  StaffReceiptReversalReview._(this._snapshot);
  _StaffReceiptReversalSnapshot? _snapshot;
  void Function()? _unregister;
  String? get method=>_snapshot?.receipt.method;
  String? get receivedOn=>_snapshot?.receipt.receivedOn;
  String? get reason=>_snapshot?.reason;
  String? get formattedAmount {
    final row=_snapshot;
    if(row==null)return null;
    return row.currency.formatMinor(row.receipt.amountMinor);
  }
  void forget(){
    _unregister?.call();
    _unregister=null;
    _snapshot=null;
  }
}

extension StaffReceiptReversalReviewDirectory on SchoolDirectory {
  Future<StaffReceiptReversalReview> reviewKnownStaffReceiptReversal(
    SchoolMembership school,IssuedInvoiceReferenceMatch match,
    String reference,String reason,{required CancelToken cancel}
  )async{
    final normalized=normalizeStaffReceiptReversalReason(reason);
    final id=_familyReceiptIdFromReference(reference);
    if(normalized==null||id==null)throw _invalid;
    final after=_familyReceiptBefore(id);
    if(after==null)throw _invalid;
    bool scope()=>school.canReviewStaffReceiptReversal&&school.canLookupIssuedInvoiceReference&&
      match._scope==_invoiceEvidenceScope(school)&&_session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended;
    if(!scope())throw _forbidden;
    final AccessLease lease;
    try{lease=await _session.access();}on NoWorkspaceSession{throw _signedOut;}
    return _withStaffFollowupTransport(cancel,(request)async{
      void current(){
        if(cancel.isCancelled||request.isCancelled||!_session.isCurrentBearer(lease))throw _signedOut;
        if(!scope())throw _forbidden;
      }
      Future<void> prove()async{
        current();
        final members=await _readMemberships(cancel:request,retryUnauthorized:false,
          requireCompleteResponse:true,exactPrivateJson:true);
        current();
        final exact=members.where((row)=>row.id==school.id);
        if(members.map((row)=>_comparisonId(row.id)).toSet().length!=members.length||exact.length!=1||
          !exact.single.canReviewStaffReceiptReversal||!exact.single.canLookupIssuedInvoiceReference||
          exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){
          throw _forbidden;
        }
      }
      await prove();
      final evidence=await _readIssuedInvoiceIntegrity(school,match,request);
      await prove();
      final basis=evidence._summary;
      if(basis==null)throw _invalid;
      final currency=FeeCurrency.tryParse(basis.currency,basis.digits);
      if(currency==null)throw _invalid;
      final row=await _read('/api/v1/schools/${school.id}/fee-invoices/${match._invoice}/recorded-payments',
        query:{'limit':1,'after':after},cancel:request,retryUnauthorized:false,
        requireCompleteResponse:true,requirePrivateNoStore:true,requireExactUtf8JsonMediaType:true,rawJsonByteLimit:4096,
        parse:(raw){
          if(raw is! String)throw _invalid;
          return _parseStaffReceiptPointRow(raw,receiptId:id,reference:reference,after:after,
            currency:basis.currency,digits:basis.digits,total:basis.invoice);
        });
      await prove();
      if(row==null||row.reversedAt!=null)throw _invalid;
      final result=StaffReceiptReversalReview._((receipt:row,currency:currency,reason:normalized));
      try{
        current();
        result._unregister=_session.registerAccessCleanup(lease,result.forget);
        return result;
      }on NoWorkspaceSession{result.forget();throw _signedOut;}
    });
  }
}
