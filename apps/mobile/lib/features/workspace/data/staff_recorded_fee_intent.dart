part of 'school_directory.dart';

extension StaffRecordedFeeGrant on SchoolMembership {
  bool get canRecordStaffOfflineReceipt =>
      permissions.contains('fees.read') && permissions.contains('fees.payments.record');
}

const staffRecordedFeeMethods = ['CASH', 'BANK_TRANSFER', 'CHEQUE', 'OTHER'];

/// Strict decimal text, not a floating-point conversion or a currency guess.
int? staffRecordedFeeMinor(String input, int digits) {
  if(digits<0||digits>3||input.length>24) return null;
  final pattern=RegExp(digits==0?r'^[0-9]+$':'^[0-9]+(?:\\.[0-9]{1,$digits})?\$');
  if(pattern.stringMatch(input)!=input)return null;
  final parts=input.split('.');
  final fraction=(parts.length==2?parts[1]:'').padRight(digits,'0');
  final minor=BigInt.parse(parts.first)*BigInt.from(10).pow(digits)+
      (fraction.isEmpty?BigInt.zero:BigInt.parse(fraction));
  if(minor<=BigInt.zero||minor>BigInt.from(9007199254740991))return null;
  return minor.toInt();
}

String _staffRecordedFeeNonce(){
  final random=Random.secure();
  final bytes=List<int>.generate(16,(_)=>random.nextInt(256));
  bytes[6]=(bytes[6]&0x0f)|0x40;
  bytes[8]=(bytes[8]&0x3f)|0x80;
  final hex=bytes.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
  return '${hex.substring(0,8)}-${hex.substring(8,12)}-${hex.substring(12,16)}-${hex.substring(16,20)}-${hex.substring(20)}';
}

final class StaffRecordedFeeBasis{
  StaffRecordedFeeBasis._(this._match,this._bearer,this._evidence,this.currency);
  final IssuedInvoiceReferenceMatch _match;
  final String _bearer;
  final IssuedInvoiceRecordedEvidence _evidence;
  final FeeCurrency currency;
  DateTime get schoolToday=>_evidence.schoolToday;
  DateTime get issuedAt=>_match.issuedAt;
  String get recordedRemainder=>currency.formatBigMinor(_evidence._summary!.remaining);
}

final class StaffRecordedFeeReview{
  StaffRecordedFeeReview._(this._basis,this.method,this.day,this._minor,this._operation);
  final StaffRecordedFeeBasis _basis;
  final String method,day,_operation;
  final int _minor;
  bool _used=false,_discarded=false,_busy=false,_contradicted=false;
  _StaffRecordedFeeRow? _firstIdentity;
  bool get used=>_used;
  void _rememberIdentity(_StaffRecordedFeeRow row){
    if(_contradicted)throw _invalid;
    final prior=_firstIdentity;
    if(prior!=null&&(prior.id!=row.id||prior.reference!=row.reference||prior.created!=row.created||
        (prior.reversedAt!=null&&prior.reversedAt!=row.reversedAt))){
      _contradicted=true;
      throw _invalid;
    }
    // Only a null-to-one-reversal progression, or the exact same recorded reversal, is valid.
    _firstIdentity=row;
  }
  String get formattedAmount=>_basis.currency.formatMinor(_minor);
  void discard(){if(!_used)_discarded=true;}
}

enum StaffRecordedFeeOutcome {notSent,uncertain,recorded,recordedReversed,observed,observedReversed}

final class _StaffRecordedFeeFence{
  _StaffRecordedFeeFence(this.generation);
  final int generation;
  final _salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final pending=<String,StaffRecordedFeeReview>{};
  String key(IssuedInvoiceReferenceMatch match)=>sha256.convert(utf8.encode(
    '${_salt.$1}:${_salt.$2}:${match._scope.$2}:${match._invoice}')).toString();
}
final _staffRecordedFeeFences=Expando<_StaffRecordedFeeFence>();

typedef _StaffRecordedFeeRow=({String id,String reference,DateTime created,DateTime? reversedAt});

_StaffRecordedFeeRow _staffRecordedFeeRow(String raw,StaffRecordedFeeReview expected){
  final wire=_StaffCategoryWire(raw);
  final row=wire._object(8,(key)=>switch(key){
    'id'||'receiptReference'||'method'||'receivedOn'||'createdAt'=>wire._string(),
    'amountMinor'=>wire._revision(),
    'reversed'=>wire._boolean(),
    'reversedAt'=>(value:wire._comparisonNullableString()),
    _=>throw _invalid,
  });
  wire._end();
  final id=_comparisonId(row['id']);
  final reference=row['receiptReference'] as String;
  final created=_staffInvoiceStamp(row['createdAt']);
  final rawReversal=(row['reversedAt'] as ({String? value})).value;
  final reversedAt=rawReversal==null?null:_staffInvoiceStamp(rawReversal);
  if(!recordedFeeReceiptReferenceMatches(id,reference)||row['method']!=expected.method||
      row['receivedOn']!=expected.day||row['amountMinor']!=expected._minor||
      row['reversed']!=(reversedAt!=null)||(reversedAt!=null&&reversedAt.isBefore(created))){
    throw _invalid;
  }
  return (id:id,reference:reference,created:created,reversedAt:reversedAt);
}

bool _sameStaffRecordedFeeBasis(StaffRecordedFeeBasis a,StaffRecordedFeeBasis b)=>
    a._match._scope==b._match._scope&&a._match._invoice==b._match._invoice&&
    a._match.issuedAt==b._match.issuedAt&&a._bearer==b._bearer&&
    a.schoolToday==b.schoolToday&&a._evidence._summary==b._evidence._summary;

extension StaffRecordedFeeIntentDirectory on SchoolDirectory{
  _StaffRecordedFeeFence _recordedFeeFence(){
    var fence=_staffRecordedFeeFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_StaffRecordedFeeFence(_session.generation);
      _staffRecordedFeeFences[this]=fence;
    }
    return fence;
  }
  bool _staffRecordedScopeCurrent(SchoolMembership school,IssuedInvoiceReferenceMatch match)=>
    school.canRecordStaffOfflineReceipt&&_session.phase==SessionPhase.signedIn&&
    !_session.protectedReadsSuspended&&match._scope==_invoiceEvidenceScope(school);

  bool hasPendingStaffRecordedFee(SchoolMembership school,IssuedInvoiceReferenceMatch match)=>
    _staffRecordedScopeCurrent(school,match)&&_recordedFeeFence().pending.containsKey(_recordedFeeFence().key(match));

  bool canCheckPendingStaffRecordedFee(SchoolMembership school,IssuedInvoiceReferenceMatch match){
    if(!_staffRecordedScopeCurrent(school,match))return false;
    final fence=_recordedFeeFence(),review=fence.pending[fence.key(match)];
    return review!=null&&!review._busy&&!review._contradicted&&review._basis._match._scope==match._scope&&
        review._basis._match.issuedAt==match.issuedAt;
  }

  bool canConfirmStaffRecordedFee(SchoolMembership school,StaffRecordedFeeReview review)=>
    _staffRecordedScopeCurrent(school,review._basis._match)&&!review._used&&!review._discarded&&
    !hasPendingStaffRecordedFee(school,review._basis._match)&&_recordedFeeFence().pending.length<2048;

  Future<T> _staffRecordedFeeRun<T>(SchoolMembership school,IssuedInvoiceReferenceMatch match,
      CancelToken cancel,Future<T> Function(_StaffRecordedFeeReader) action) async{
    if(!_staffRecordedScopeCurrent(school,match))throw _forbidden;
    return _withStaffFollowupTransport(cancel,(request) async{
      final AccessLease lease;
      try{lease=await _session.access();}on NoWorkspaceSession{throw _signedOut;}
      final reader=_StaffRecordedFeeReader(this,school,match,cancel,request,lease);
      await reader.prove();
      final value=await action(reader);
      await reader.prove();
      return value;
    });
  }

  Future<StaffRecordedFeeBasis> readStaffRecordedFeeBasis(SchoolMembership school,IssuedInvoiceReferenceMatch match,
      {required CancelToken cancel})=>_staffRecordedFeeRun(school,match,cancel,(reader) async{
    if(hasPendingStaffRecordedFee(school,match))throw _forbidden;
    return reader.basis();
  });

  Future<StaffRecordedFeeReview> reviewStaffRecordedFee(SchoolMembership school,StaffRecordedFeeBasis basis,
      {required String method,required String day,required String amount,required CancelToken cancel})=>
    _staffRecordedFeeRun(school,basis._match,cancel,(reader) async{
      final parsed=DateTime.tryParse(day);
      final minor=staffRecordedFeeMinor(amount,basis.currency.minorDigits);
      if(!staffRecordedFeeMethods.contains(method)||parsed==null||
          !RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$').hasMatch(day)||
          parsed.toIso8601String().split('T').first!=day||parsed.year<1||
          day.compareTo(basis.schoolToday.toIso8601String().split('T').first)>0||
          minor==null||BigInt.from(minor)>basis._evidence._summary!.remaining){
        throw _invalid;
      }
      final fresh=await reader.basis();
      if(!_sameStaffRecordedFeeBasis(basis,fresh)||hasPendingStaffRecordedFee(school,basis._match))throw _forbidden;
      return StaffRecordedFeeReview._(basis,method,day,minor,_staffRecordedFeeNonce());
    });

  Future<StaffRecordedFeeOutcome> confirmStaffRecordedFee(SchoolMembership school,StaffRecordedFeeReview review,
      {required CancelToken cancel}) async{
    if(!canConfirmStaffRecordedFee(school,review))return StaffRecordedFeeOutcome.notSent;
    var sent=false;
    try{
      final observed=await _staffRecordedFeeRun(school,review._basis._match,cancel,(reader) async{
        if(!_sameStaffRecordedFeeBasis(review._basis,await reader.basis()))throw _invalid;
        await reader.prove();
        final returned=await reader.receipt(review,observe:false,beforeSend:(){
          reader.current();
          if(!canConfirmStaffRecordedFee(school,review))throw _forbidden;
          final fence=_recordedFeeFence();
          fence.pending[fence.key(review._basis._match)]=review;
          review._used=true;
          review._busy=true;
          sent=true;
        });
        review._rememberIdentity(returned);
        await reader.prove();
        final later=await reader.receipt(review,observe:true);
        review._rememberIdentity(later);
        return later;
      });
      final fence=_recordedFeeFence();
      final key=fence.key(review._basis._match);
      if(!identical(fence.pending[key],review)||review._contradicted)return StaffRecordedFeeOutcome.uncertain;
      fence.pending.remove(key);
      return observed.reversedAt==null?StaffRecordedFeeOutcome.recorded:StaffRecordedFeeOutcome.recordedReversed;
    }catch(_){
      return sent?StaffRecordedFeeOutcome.uncertain:StaffRecordedFeeOutcome.notSent;
    }finally{
      if(sent)review._busy=false;
    }
  }

  Future<StaffRecordedFeeOutcome> checkPendingStaffRecordedFee(SchoolMembership school,IssuedInvoiceReferenceMatch match,
      {required CancelToken cancel}) async{
    if(!canCheckPendingStaffRecordedFee(school,match))return StaffRecordedFeeOutcome.uncertain;
    final fence=_recordedFeeFence(),key=fence.key(match),review=fence.pending[key];
    if(review==null)return StaffRecordedFeeOutcome.uncertain;
    review._busy=true;
    try{
      final observed=await _staffRecordedFeeRun(school,match,cancel,(reader) async{
        if(review._basis._match._scope!=match._scope||review._basis._match.issuedAt!=match.issuedAt||
            review._basis._bearer!=reader.bearer){
          throw _forbidden;
        }
        final later=await reader.receipt(review,observe:true);
        review._rememberIdentity(later);
        return later;
      });
      if(!identical(_recordedFeeFence(),fence)||!identical(fence.pending[key],review)||review._contradicted){
        return StaffRecordedFeeOutcome.uncertain;
      }
      fence.pending.remove(key);
      return observed.reversedAt==null?StaffRecordedFeeOutcome.observed:StaffRecordedFeeOutcome.observedReversed;
    }catch(_){return StaffRecordedFeeOutcome.uncertain;}
    finally{review._busy=false;}
  }
}

final class _StaffRecordedFeeReader{
  _StaffRecordedFeeReader(this.directory,this.school,this.match,this.lifetime,this.request,this.lease);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final IssuedInvoiceReferenceMatch match;
  final CancelToken lifetime,request;
  final AccessLease lease;
  String get bearer=>sha256.convert(utf8.encode(lease.token)).toString();
  String get base=>'/api/v1/schools/${school.id}/fee-invoices/${match._invoice}/recorded-payments';
  void current(){
    if(lifetime.isCancelled||request.isCancelled||!directory._session.isCurrent(lease))throw _signedOut;
    if(!directory._staffRecordedScopeCurrent(school,match))throw _forbidden;
  }
  Future<void> live()async{
    current();
    try{if((await directory._session.access()).token!=lease.token)throw _signedOut;}
    on NoWorkspaceSession{throw _signedOut;}
    current();
  }
  Future<void> prove()async{
    await live();
    final members=await directory._readMemberships(cancel:request,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await live();
    final exact=members.where((row)=>row.id==school.id);
    if(members.map((row)=>_comparisonId(row.id)).toSet().length!=members.length||exact.length!=1||
        !exact.single.canRecordStaffOfflineReceipt||exact.single.slug.value!=school.slug.value||
        exact.single.displayName!=school.displayName){
      throw _forbidden;
    }
  }
  Future<StaffRecordedFeeBasis> basis()async{
    await prove();
    final evidence=_parseRecordedInvoiceEvidence(await read('$base/integrity',expected:const [200]));
    await prove();
    final summary=evidence._summary;
    if(summary==null||summary.remaining<=BigInt.zero)throw _invalid;
    final currency=FeeCurrency.tryParse(summary.currency,summary.digits);
    if(currency==null)throw _invalid;
    return StaffRecordedFeeBasis._(match,bearer,evidence,currency);
  }
  Future<_StaffRecordedFeeRow> receipt(StaffRecordedFeeReview review,{required bool observe,void Function()? beforeSend})async{
    if(review._basis._bearer!=bearer||review._basis._match._scope!=match._scope||
        review._basis._match._invoice!=match._invoice||review._basis._match.issuedAt!=match.issuedAt||
        (observe&&!review._used)||(!observe&&beforeSend==null)){
      throw _forbidden;
    }
    final raw=await read(observe?'$base/recorded-observation':base,expected:observe?const [200]:const [200,201],
        body:{'operationId':review._operation,'method':review.method,'receivedOn':review.day,'amountMinor':review._minor},
        beforeSend:beforeSend);
    return _staffRecordedFeeRow(raw,review);
  }
  Future<String> read(String path,{required List<int> expected,Map<String,Object?>? body,void Function()? beforeSend})async{
    ResponseBody? remaining;
    try{
      await live();
      beforeSend?.call();
      final response=await directory._dio.request<ResponseBody>(path,data:body,cancelToken:request,
        options:Options(method:body==null?'GET':'POST',responseType:ResponseType.stream,
          contentType:body==null?null:Headers.jsonContentType,followRedirects:false,receiveDataWhenStatusError:false,
          validateStatus:(status)=>expected.contains(status),
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=response.data;
      await live();
      final stream=remaining;
      final envelope=_staffInvoiceIssueEnvelope(response.headers);
      if(!expected.contains(response.statusCode)||stream==null||
          (envelope.length!=null&&envelope.length!>4096)){
        throw _invalid;
      }
      remaining=null;
      final raw=await readBoundedUtf8Body(stream.stream,maxBytes:4096,ensureCurrent:current,abort:request.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      await live();
      return raw;
    }on DioException catch(error){
      await live();
      throw switch(error.response?.statusCode){401=>_signedOut,403=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{
      final body=remaining;
      if(body!=null)await body.stream.listen((_){}).cancel();
    }
  }
}
