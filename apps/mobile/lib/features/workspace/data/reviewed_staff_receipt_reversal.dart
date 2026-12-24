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
typedef _StaffReceiptReversalContext = ({SchoolMembership school,IssuedInvoiceReferenceMatch match,AccessLease lease});

enum StaffReceiptReversalOutcome {notSent,uncertain,recorded,observed}

/// Retains exact private data only for current protected access; no raw identity
/// escapes through public getters. The independent fence stores hashes only.
final class StaffReceiptReversalReview {
  StaffReceiptReversalReview._(this._snapshot,this._context);
  _StaffReceiptReversalSnapshot? _snapshot;
  _StaffReceiptReversalContext? _context;
  void Function()? _unregister;
  bool _busy=false,_attempted=false;
  String? get method=>_snapshot?.receipt.method;
  String? get receivedOn=>_snapshot?.receipt.receivedOn;
  String? get reason=>_snapshot?.reason;
  bool get attempted=>_attempted;
  String? get formattedAmount {
    final row=_snapshot;
    if(row==null)return null;
    return row.currency.formatMinor(row.receipt.amountMinor);
  }
  void forget(){
    _unregister?.call();
    _unregister=null;
    _snapshot=null;
    _context=null;
  }
}

final class _StaffReceiptReversalAttempt {
  _StaffReceiptReversalAttempt(this.identity,this.currency);
  final String identity,currency;
  String? reversal;
  bool busy=true,contradicted=false;
}
final class _StaffReceiptReversalFence {
  _StaffReceiptReversalFence(this.generation);
  final int generation;
  final _salt=List<int>.generate(32,(_)=>Random.secure().nextInt(256));
  final pending=<String,_StaffReceiptReversalAttempt>{};
  String hash(Object value)=>sha256.convert([..._salt,...utf8.encode(jsonEncode(value))]).toString();
  String key(SchoolMembership school,IssuedInvoiceReferenceMatch match,String id)=>hash([school.id,match._invoice,id]);
  String identity(_KnownStaffReceiptRow row)=>hash([row.id,row.reference,row.method,row.receivedOn,row.amountMinor,row.createdAt.toUtc().toIso8601String()]);
  String reversal(DateTime stamp)=>hash(stamp.toUtc().toIso8601String());
  String currency(FeeCurrency value)=>hash([value.code,value.minorDigits]);
}
final _staffReceiptReversalFences=Expando<_StaffReceiptReversalFence>();

extension StaffReceiptReversalReviewDirectory on SchoolDirectory {
  _StaffReceiptReversalFence _receiptReversalFence(){
    var fence=_staffReceiptReversalFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_StaffReceiptReversalFence(_session.generation);
      _staffReceiptReversalFences[this]=fence;
    }
    return fence;
  }
  bool _receiptReversalScope(SchoolMembership school,IssuedInvoiceReferenceMatch match)=>
    school.canReviewStaffReceiptReversal&&school.canLookupIssuedInvoiceReference&&
      match._scope==_invoiceEvidenceScope(school)&&_session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended;
  bool canConfirmStaffReceiptReversal(SchoolMembership school,IssuedInvoiceReferenceMatch match,StaffReceiptReversalReview review){
    final context=review._context,snapshot=review._snapshot;
    if(context==null||snapshot==null||review._busy||review._attempted||
      !identical(context.school,school)||!identical(context.match,match)||!_receiptReversalScope(school,match)||
      !_session.isCurrentBearer(context.lease)){return false;}
    final fence=_receiptReversalFence();
    return fence.pending.length<2048&&!fence.pending.containsKey(fence.key(school,match,snapshot.receipt.id));
  }
  Future<T> _receiptReversalRun<T>(SchoolMembership school,IssuedInvoiceReferenceMatch match,
      AccessLease lease,CancelToken cancel,Future<T> Function(_StaffReceiptReversalReader) use)=>
    _withStaffFollowupTransport(cancel,(request)async{
      final reader=_StaffReceiptReversalReader(this,school,match,lease,cancel,request);
      await reader.prove();
      final result=await use(reader);
      await reader.prove();
      return result;
    });
  Future<StaffReceiptReversalReview> reviewKnownStaffReceiptReversal(
    SchoolMembership school,IssuedInvoiceReferenceMatch match,
    String reference,String reason,{required CancelToken cancel}
  )async{
    final normalized=normalizeStaffReceiptReversalReason(reason);
    final id=_familyReceiptIdFromReference(reference);
    if(normalized==null||id==null||_familyReceiptBefore(id)==null)throw _invalid;
    if(!_receiptReversalScope(school,match))throw _forbidden;
    final AccessLease lease;
    try{lease=await _session.access();}on NoWorkspaceSession{throw _signedOut;}
    final result=await _receiptReversalRun(school,match,lease,cancel,(reader)async{
      final point=await reader.point(reference);
      if(point==null||point.receipt.reversedAt!=null)throw _invalid;
      final fence=_receiptReversalFence();
      if(fence.pending.containsKey(fence.key(school,match,id)))throw _forbidden;
      return StaffReceiptReversalReview._((receipt:point.receipt,currency:point.currency,reason:normalized),
        (school:school,match:match,lease:lease));
    });
    try{
      result._unregister=_session.registerAccessCleanup(lease,result.forget);
      return result;
    }on NoWorkspaceSession{result.forget();throw _signedOut;}
  }
  Future<StaffReceiptReversalOutcome> confirmStaffReceiptReversal(SchoolMembership school,IssuedInvoiceReferenceMatch match,
      StaffReceiptReversalReview review,{required CancelToken cancel})async{
    if(!canConfirmStaffReceiptReversal(school,match,review))return StaffReceiptReversalOutcome.notSent;
    final context=review._context!,snapshot=review._snapshot!,original=snapshot.receipt;
    final fence=_receiptReversalFence(),key=fence.key(school,match,original.id);
    _StaffReceiptReversalAttempt? attempt;
    review._busy=true;
    try{
      await _receiptReversalRun(school,match,context.lease,cancel,(reader)async{
        final fresh=await reader.point(original.reference);
        if(fresh==null||fresh.receipt!=original||fresh.currency.code!=snapshot.currency.code||
          fresh.currency.minorDigits!=snapshot.currency.minorDigits){
          throw _invalid;
        }
        await reader.prove();
        final returned=await reader.reverse(original.id,snapshot.reason,(){
          reader.current();
          if(review._snapshot!=snapshot||review._context!=context||
            !identical(_receiptReversalFence(),fence)||fence.pending.containsKey(key)||fence.pending.length>=2048){
            throw _forbidden;
          }
          final reserved=_StaffReceiptReversalAttempt(fence.identity(original),fence.currency(snapshot.currency));
          fence.pending[key]=reserved;
          attempt=reserved;review._attempted=true;
        });
        final reserved=attempt!;
        _acceptReceiptReversal(fence,reserved,returned);
        final observed=await reader.point(original.reference);
        if(observed==null)throw _invalid;
        if(fence.currency(observed.currency)!=reserved.currency){reserved.contradicted=true;throw _invalid;}
        _acceptReceiptReversal(fence,reserved,observed.receipt);
      });
      if(!identical(_receiptReversalFence(),fence)||!identical(fence.pending[key],attempt)||
        review._snapshot!=snapshot||!_session.isCurrentBearer(context.lease)||attempt!.contradicted){
        return StaffReceiptReversalOutcome.uncertain;
      }
      return StaffReceiptReversalOutcome.recorded;
    }catch(_){return attempt==null?StaffReceiptReversalOutcome.notSent:StaffReceiptReversalOutcome.uncertain;}
    finally{review._busy=false;attempt?.busy=false;}
  }

  /// Explicit original reference only. Never sends a PUT or treats active or
  /// missing evidence as permission to retry. The fence remains for the session.
  Future<StaffReceiptReversalOutcome> checkKnownStaffReceiptReversal(SchoolMembership school,IssuedInvoiceReferenceMatch match,
      String reference,{required CancelToken cancel})async{
    final id=_familyReceiptIdFromReference(reference);
    if(id==null||!_receiptReversalScope(school,match))return StaffReceiptReversalOutcome.uncertain;
    final fence=_receiptReversalFence(),key=fence.key(school,match,id),attempt=fence.pending[key];
    if(attempt==null||attempt.busy||attempt.contradicted)return StaffReceiptReversalOutcome.uncertain;
    attempt.busy=true;
    try{
      final lease=await _session.access();
      await _receiptReversalRun(school,match,lease,cancel,(reader)async{
        if(!identical(_receiptReversalFence(),fence)||!identical(fence.pending[key],attempt))throw _forbidden;
        final point=await reader.point(reference);
        if(point==null)throw _invalid;
        if(fence.currency(point.currency)!=attempt.currency){attempt.contradicted=true;throw _invalid;}
        _acceptReceiptReversal(fence,attempt,point.receipt);
      });
      return identical(_receiptReversalFence(),fence)&&identical(fence.pending[key],attempt)&&
        _session.isCurrentBearer(lease)&&!attempt.contradicted
        ?StaffReceiptReversalOutcome.observed:StaffReceiptReversalOutcome.uncertain;
    }catch(_){return StaffReceiptReversalOutcome.uncertain;}
    finally{attempt.busy=false;}
  }
}

void _acceptReceiptReversal(_StaffReceiptReversalFence fence,_StaffReceiptReversalAttempt attempt,_KnownStaffReceiptRow row){
  final stamp=row.reversedAt;
  if(fence.identity(row)!=attempt.identity||
      (attempt.reversal!=null&&(stamp==null||fence.reversal(stamp)!=attempt.reversal))){
    attempt.contradicted=true;
  }
  if(attempt.contradicted||stamp==null)throw _invalid;
  attempt.reversal=fence.reversal(stamp);
}

final class _StaffReceiptReversalReader {
  _StaffReceiptReversalReader(this.directory,this.school,this.match,this.lease,this.lifetime,this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final IssuedInvoiceReferenceMatch match;
  final AccessLease lease;
  final CancelToken lifetime,request;
  String get base=>'/api/v1/schools/${school.id}/fee-invoices/${match._invoice}/recorded-payments';
  void current(){
    if(lifetime.isCancelled||request.isCancelled||!directory._session.isCurrentBearer(lease))throw _signedOut;
    if(!directory._receiptReversalScope(school,match))throw _forbidden;
  }
  Future<void> prove()async{
    current();
    final members=await directory._readMemberships(cancel:request,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    current();
    final exact=members.where((row)=>row.id==school.id);
    if(members.map((row)=>_comparisonId(row.id)).toSet().length!=members.length||exact.length!=1||
      !exact.single.canReviewStaffReceiptReversal||!exact.single.canLookupIssuedInvoiceReference||
      exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){
      throw _forbidden;
    }
  }
  Future<({ _KnownStaffReceiptRow receipt,FeeCurrency currency})?> point(String reference)async{
    final id=_familyReceiptIdFromReference(reference);
    final after=id==null?null:_familyReceiptBefore(id);
    if(id==null||after==null)throw _invalid;
    await prove();
    final evidence=await directory._readIssuedInvoiceIntegrity(school,match,request);
    await prove();
    final basis=evidence._summary;
    if(basis==null)throw _invalid;
    final currency=FeeCurrency.tryParse(basis.currency,basis.digits);
    if(currency==null)throw _invalid;
    final row=await directory._read(base,query:{'limit':1,'after':after},cancel:request,retryUnauthorized:false,
      requireCompleteResponse:true,requirePrivateNoStore:true,requireExactUtf8JsonMediaType:true,rawJsonByteLimit:4096,
      parse:(raw){
        if(raw is! String)throw _invalid;
        return _parseStaffReceiptPointRow(raw,receiptId:id,reference:reference,after:after,
          currency:basis.currency,digits:basis.digits,total:basis.invoice);
      });
    await prove();
    if(row==null)return null;
    return (receipt:row,currency:currency);
  }
  Future<_KnownStaffReceiptRow> reverse(String id,String reason,void Function() beforeSend)async{
    ResponseBody? remaining;
    try{
      current();beforeSend();
      final reply=await directory._dio.request<ResponseBody>('$base/$id/reverse',data:{'reason':reason},cancelToken:request,
        options:Options(method:'PUT',responseType:ResponseType.stream,contentType:Headers.jsonContentType,
          followRedirects:false,receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;
      current();
      final envelope=_assignedCourseDraftEnvelope(reply.headers,4096),stream=remaining;
      if(stream==null||reply.statusCode!=200)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(stream.stream,maxBytes:4096,ensureCurrent:current,abort:request.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      current();
      final wire=_StaffCategoryWire(raw);
      final row=wire._object(8,(key)=>switch(key){
        'id'||'receiptReference'||'method'||'receivedOn'||'createdAt'=>wire._string(),
        'amountMinor'=>wire._revision(),
        'reversed'=>wire._boolean(),
        'reversedAt'=>_parseNullableEvidence(wire,wire._string),
        _=>throw _invalid,
      });
      wire._end();
      if(row['reversedAt'] is _EvidenceNull)row['reversedAt']=null;
      final receiptId=_id(row),reference=_field(row,'receiptReference',37),created=_directoryInstant(row,'createdAt');
      final stamp=recordedFeeReversalAt(row,()=>_directoryInstant(row,'reversedAt'));
      _date(row,'receivedOn');
      if(!recordedFeeReceiptReferenceMatches(receiptId,reference)||stamp==null||stamp.isBefore(created)||
        !staffRecordedFeeMethods.contains(row['method'])||(row['amountMinor'] as int)<=0){
        throw _invalid;
      }
      await prove();
      return (id:receiptId,reference:reference,method:row['method'] as String,receivedOn:row['receivedOn'] as String,
        amountMinor:row['amountMinor'] as int,createdAt:created,reversedAt:stamp);
    }finally{
      final body=remaining;
      if(body!=null)await body.stream.listen((_){}).cancel();
    }
  }
}
