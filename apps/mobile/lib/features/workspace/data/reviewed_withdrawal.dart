part of 'school_directory.dart';

extension ReviewedWithdrawalGrant on SchoolMembership {
  bool get canDraftReviewedWithdrawal => canReadPlacements &&
      permissions.contains('academics.manage') &&
      permissions.contains('enrollment_withdrawal.draft');
  bool get canApproveReviewedWithdrawal => canReadPlacements &&
      permissions.contains('academics.manage') &&
      permissions.contains('enrollment_withdrawal.approve');
}
enum WithdrawalMode { author, reviewer }
enum WithdrawalChangeKind { draft, revision, approval }
enum WithdrawalDisposition { recorded, observed, notSent, uncertain }
const _withdrawalMaxRevision=9007199254740991;
final _withdrawalId=RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
bool validWithdrawalIntentCode(String value)=>value.length==36&&_withdrawalId.stringMatch(value)==value&&
    value!='00000000-0000-0000-0000-000000000000';
String _withdrawalDate(DateTime day)=>'${day.year.toString().padLeft(4,'0')}-${day.month.toString().padLeft(2,'0')}-${day.day.toString().padLeft(2,'0')}';
final _withdrawalInstant=RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}T(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9](?:\.[0-9]{1,9})?Z$');
String _withdrawalUtc(Object? value){
  if(value is! String||_withdrawalInstant.stringMatch(value)!=value||DateTime.tryParse(value)==null)throw _invalid;
  _date({'day':value.substring(0,10)},'day');return value;
}

final class WithdrawalKnownScope {
  const WithdrawalKnownScope._(this._student,this._placement);
  final StudentPlacementLink _student;
  final StudentPlacement? _placement;
  bool get isSchoolWide=>_placement==null;
  String get scopeLabel=>isSchoolWide?'School-wide':'Exact class and academic year';
  String? get yearLabel=>_placement?.yearLabel;
  String? get classLabel {final placement=_placement;return placement==null?null:'${placement.classLabel} · Section ${placement.section}';}
}
final class WithdrawalIntentEvidence {
  const WithdrawalIntentEvidence._(this._scope,this.intentId,this.revision,this.reviewedOn,this.timezone,this.effectiveOn,this.effectiveOnset);
  final WithdrawalKnownScope _scope;
  final String intentId;
  final int revision;
  final DateTime reviewedOn;
  final String timezone;
  final DateTime effectiveOn;
  final String effectiveOnset;
}
final class WithdrawalApprovalEvidence {
  const WithdrawalApprovalEvidence._(this.intent,this.approvalId,this.approvedAt);
  final WithdrawalIntentEvidence intent;
  final String approvalId;
  final String approvedAt;
}
final class WithdrawalReviewedChange {
  WithdrawalReviewedChange._(this._scope,this.kind,this.effectiveOn,this.prior,this._fingerprint);
  final WithdrawalKnownScope _scope;
  final WithdrawalChangeKind kind;
  final DateTime effectiveOn;
  final WithdrawalIntentEvidence? prior;
  String? _fingerprint;
  bool _attempted=false;
  Object? _attemptFence;
  void forget(){_fingerprint=null;}
}
final class WithdrawalResult {
  const WithdrawalResult._(this.disposition,this.intent,[this.approval]);
  final WithdrawalDisposition disposition;
  final WithdrawalIntentEvidence? intent;
  final WithdrawalApprovalEvidence? approval;
}

final class _WithdrawalFence {
  _WithdrawalFence(this.generation):salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final int generation;
  final (int,int) salt;
  final attempted=<int,Object>{};
  // Same-account exact scope, not action kind or revision: unresolved
  // dispatch cannot unlock an opposing author/reviewer mutation on re-entry.
  int key(WithdrawalKnownScope scope)=>Object.hash(salt,
    scope._student._scope.$2,scope._student._studentId,
    scope._placement?._yearId,scope._placement?._classId);
}
final _withdrawalFences=Expando<_WithdrawalFence>();
final _withdrawalNull=Object();
extension _WithdrawalWire on _StaffCategoryWire {
  Object _nullableWithdrawalId(){
    _space();
    if(_wire.startsWith('null',_at)){_at+=4;return _withdrawalNull;}
    return _string();
  }
  WithdrawalIntentEvidence _intentEvidence(WithdrawalKnownScope scope){
    final fields=_object(11,(key)=>switch(key){
      'schoolId'||'studentId'||'scope'||'intentId'||'reviewedOn'||'reviewedTimezone'||'effectiveOn'||'effectiveOnset'=>_string(),
      'yearId'||'classId'=>_nullableWithdrawalId(),
      'revision'=>_revision(),_=>throw _invalid,
    });
    final school=_id(fields,'schoolId'),student=_id(fields,'studentId'),intent=_id(fields,'intentId');
    final year=fields['yearId'],clazz=fields['classId'],revision=fields['revision'],selected=scope._placement;
    if(![school,student,intent].every(validWithdrawalIntentCode)||
       school!=scope._student._scope.$2||student!=scope._student._studentId||
       fields['scope']!=(selected==null?'SCHOOL':'PLACEMENT')||
       (selected==null?(year!=_withdrawalNull||clazz!=_withdrawalNull):(year!=selected._yearId||clazz!=selected._classId))||
       revision is! int||revision<1||revision>_withdrawalMaxRevision){
      throw _invalid;
    }
    final reviewed=_date(fields,'reviewedOn'),effective=_date(fields,'effectiveOn');
    if(!effective.isAfter(reviewed))throw _invalid;
    return WithdrawalIntentEvidence._(scope,intent,revision,reviewed,
      _staffTimeZone({'timezone':fields['reviewedTimezone']}),effective,_withdrawalUtc(fields['effectiveOnset']));
  }
  WithdrawalApprovalEvidence _approvalEvidence(WithdrawalKnownScope scope){
    final fields=_object(3,(key)=>switch(key){
      'intent'=>_intentEvidence(scope),'approvalId'||'approvedAt'=>_string(),_=>throw _invalid,
    });
    final intent=fields['intent'] as WithdrawalIntentEvidence;
    final id=_id(fields,'approvalId'),approved=_withdrawalUtc(fields['approvedAt']);
    if(!validWithdrawalIntentCode(id)||!DateTime.parse(approved).isBefore(DateTime.parse(intent.effectiveOnset)))throw _invalid;
    return WithdrawalApprovalEvidence._(intent,id,approved);
  }
}
bool _sameWithdrawalScope(WithdrawalKnownScope a,WithdrawalKnownScope b)=>
    identical(a._student,b._student)&&identical(a._placement,b._placement);
bool _sameWithdrawalIntent(WithdrawalIntentEvidence a,WithdrawalIntentEvidence b)=>
    _sameWithdrawalScope(a._scope,b._scope)&&a.intentId==b.intentId&&a.revision==b.revision&&
    a.reviewedOn==b.reviewedOn&&a.timezone==b.timezone&&a.effectiveOn==b.effectiveOn&&a.effectiveOnset==b.effectiveOnset;
bool _sameWithdrawalApproval(WithdrawalApprovalEvidence a,WithdrawalApprovalEvidence b)=>
    _sameWithdrawalIntent(a.intent,b.intent)&&a.approvalId==b.approvalId&&a.approvedAt==b.approvedAt;

extension ReviewedWithdrawalDirectory on SchoolDirectory {
  WithdrawalKnownScope knownWithdrawalScope(SchoolMembership school,StudentPlacementLink student,{StudentPlacement? placement}){
    if(student._scope!=_placementScope(school)||(placement!=null&&!identical(placement._student,student))||
       ![school.id,student._studentId,if(placement!=null)...[placement._yearId,placement._classId]].every(validWithdrawalIntentCode)){
      throw _forbidden;
    }
    return WithdrawalKnownScope._(student,placement);
  }
  WithdrawalMode _withdrawalMode(WithdrawalReviewedChange change)=>
      change.kind==WithdrawalChangeKind.approval?WithdrawalMode.reviewer:WithdrawalMode.author;
  bool _withdrawalGrant(SchoolMembership school,WithdrawalMode mode)=>
      mode==WithdrawalMode.author?school.canDraftReviewedWithdrawal:school.canApproveReviewedWithdrawal;
  void _requireWithdrawal(SchoolMembership school,WithdrawalKnownScope scope,WithdrawalMode mode,CancelToken cancel){
    if(cancel.isCancelled||_session.phase!=SessionPhase.signedIn||_session.protectedReadsSuspended||scope._student._scope!=_placementScope(school)||
       !_withdrawalGrant(school,mode)){
      throw _forbidden;
    }
  }
  String _withdrawalRoot(SchoolMembership school,WithdrawalKnownScope scope){
    final p=scope._placement;
    final base='/api/v1/schools/${school.id}';
    final placement=p==null?'':'/academic-years/${p._yearId}/classes/${p._classId}';
    return '$base$placement/students/${scope._student._studentId}/withdrawal-intents';
  }
  Future<void> _proveWithdrawal(SchoolMembership school,WithdrawalKnownScope scope,WithdrawalMode mode,CancelToken cancel)async{
    _requireWithdrawal(school,scope,mode,cancel);
    final members=await _readMemberships(cancel:cancel,retryUnauthorized:false,requireCompleteResponse:true,exactPrivateJson:true);
    _requireWithdrawal(school,scope,mode,cancel);
    final exact=members.where((entry)=>entry.id==school.id);
    if(exact.length!=1||!_withdrawalGrant(exact.single,mode))throw _forbidden;
  }

  // Strict private one-shot transport, no redirect or unauthorized retry.
  Future<(int,String)> _withdrawalRequest(SchoolMembership school,WithdrawalKnownScope scope,
      WithdrawalMode mode,CancelToken cancel,String path,
      {Map<String,Object?>? body,Set<int> statuses=const {200}})async{
    _requireWithdrawal(school,scope,mode,cancel);
    final lease=await _session.access();
    return _withStaffFollowupTransport(cancel,(request)async{
      void ensure(){
        _requireWithdrawal(school,scope,mode,request);
        if(!_session.isCurrent(lease))throw _signedOut;
      }
      ensure();
      final result=await _dio.request<ResponseBody>(path,data:body,cancelToken:request,
        options:Options(method:body==null?'GET':'POST',followRedirects:false,responseType:ResponseType.stream,
          receiveDataWhenStatusError:false,validateStatus:(code)=>statuses.contains(code),
          contentType:body==null?null:Headers.jsonContentType,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      ensure();final status=result.statusCode;
      if(status==null||!statuses.contains(status))throw _invalid;
      final headers=result.headers.map.entries;
      List<String> values(String name)=>headers.where((entry)=>entry.key.toLowerCase()==name).expand((entry)=>entry.value).toList();
      final cache=values('cache-control').expand((value)=>value.split(',')).map((value)=>value.trim().toLowerCase()).toList();
      const allowed={'no-store','private','no-cache','max-age=0','must-revalidate'};
      final ages=values('age'),length=values('content-length');
      if(!cache.contains('no-store')||cache.toSet().length!=cache.length||!cache.every(allowed.contains)||
        values('content-range').isNotEmpty||ages.length>1||(ages.isNotEmpty&&ages.single!='0')||
        length.length>1||(length.isNotEmpty&&(!RegExp(r'^[0-9]{1,6}$').hasMatch(length.single)||int.parse(length.single)>4096))){
        throw _invalid;
      }
      final stream=result.data;
      if(status==204){
        if(length.isNotEmpty&&length.single!='0')throw _invalid;
        if(stream!=null){
          final empty=await readBoundedUtf8Body(stream.stream,maxBytes:1,ensureCurrent:ensure,abort:()=>request.cancel());
          if(empty.isNotEmpty)throw _invalid;
        }
        ensure();return(status,'');
      }
      if(stream==null)throw _invalid;
      if(status!=404&&!_staffFollowupPrivateReceipt(result.headers))throw _invalid;
      final raw=await readBoundedUtf8Body(stream.stream,maxBytes:4096,ensureCurrent:ensure,abort:()=>request.cancel());
      final encoding=values('content-encoding');
      if((encoding.isEmpty||encoding.length==1&&encoding.single.toLowerCase()=='identity')&&length.isNotEmpty&&
          utf8.encode(raw).length!=int.parse(length.single)){
        throw _invalid;
      }
      ensure();return(status,raw);
    });
  }
  Future<void> _withdrawalAvailable(SchoolMembership school,WithdrawalKnownScope scope,WithdrawalMode mode,CancelToken cancel)async{
    await _proveWithdrawal(school,scope,mode,cancel);
    await _withdrawalRequest(school,scope,mode,cancel,_withdrawalRoot(school,scope)+
      (mode==WithdrawalMode.author?'/draft-availability':'/review-availability'),statuses:const {204});
    await _proveWithdrawal(school,scope,mode,cancel);
  }
  Future<bool> reviewedWithdrawalAvailable(SchoolMembership school,WithdrawalKnownScope scope,WithdrawalMode mode,
      {required CancelToken cancel})async{
    try{await _withdrawalAvailable(school,scope,mode,cancel);return true;}catch(_){return false;}
  }
  Future<WithdrawalIntentEvidence?> _currentWithdrawal(SchoolMembership school,WithdrawalKnownScope scope,CancelToken cancel)async{
    final(status,raw)=await _withdrawalRequest(school,scope,WithdrawalMode.author,cancel,
      '${_withdrawalRoot(school,scope)}/current',statuses:const {200,404});
    if(status==404)return null;
    final wire=_StaffCategoryWire(raw),value=wire._intentEvidence(scope);wire._end();return value;
  }
  Future<WithdrawalIntentEvidence?> readAuthoredWithdrawal(SchoolMembership school,WithdrawalKnownScope scope,
      {required CancelToken cancel})async{
    await _withdrawalAvailable(school,scope,WithdrawalMode.author,cancel);
    final result=await _currentWithdrawal(school,scope,cancel);
    await _withdrawalAvailable(school,scope,WithdrawalMode.author,cancel);return result;
  }
  Future<(WithdrawalIntentEvidence,String)> _reviewWithdrawal(SchoolMembership school,WithdrawalKnownScope scope,String id,CancelToken cancel)async{
    if(!validWithdrawalIntentCode(id))throw _invalid;
    final(_,raw)=await _withdrawalRequest(school,scope,WithdrawalMode.reviewer,cancel,'${_withdrawalRoot(school,scope)}/$id/review');
    final wire=_StaffCategoryWire(raw),fields=wire._object(2,(key)=>switch(key){
      'intent'=>wire._intentEvidence(scope),'fingerprint'=>wire._string(),_=>throw _invalid,
    });wire._end();
    final intent=fields['intent'] as WithdrawalIntentEvidence,proof=fields['fingerprint'];
    if(intent.intentId!=id||proof is! String||proof.length!=64||!RegExp(r'^[0-9a-f]{64}$').hasMatch(proof))throw _invalid;
    return(intent,proof);
  }
  _WithdrawalFence _withdrawalFence(){
    var fence=_withdrawalFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_WithdrawalFence(_session.generation);_withdrawalFences[this]=fence;
    }
    return fence;
  }
  bool reviewedWithdrawalMutationFenced(SchoolMembership school,WithdrawalKnownScope scope){
    if(scope._student._scope!=_placementScope(school)||_session.phase!=SessionPhase.signedIn||_session.protectedReadsSuspended)return true;
    return _withdrawalFence().attempted.containsKey(_withdrawalFence().key(scope));
  }
  Future<WithdrawalReviewedChange> prepareAuthoredWithdrawal(SchoolMembership school,WithdrawalKnownScope scope,
      DateTime effectiveOn,{WithdrawalIntentEvidence? prior,required CancelToken cancel})async{
    final day=_date({'day':_withdrawalDate(effectiveOn)},'day');
    if(prior!=null&&(!_sameWithdrawalScope(prior._scope,scope)||prior.revision==_withdrawalMaxRevision))throw _invalid;
    await _withdrawalAvailable(school,scope,WithdrawalMode.author,cancel);
    final latest=await _currentWithdrawal(school,scope,cancel);
    if(prior==null?latest!=null:latest==null||!_sameWithdrawalIntent(latest,prior))throw _forbidden;
    await _withdrawalAvailable(school,scope,WithdrawalMode.author,cancel);
    final review=WithdrawalReviewedChange._(scope,prior==null?WithdrawalChangeKind.draft:WithdrawalChangeKind.revision,day,prior,null);
    if(_withdrawalFence().attempted.containsKey(_withdrawalFence().key(scope)))throw _forbidden;
    return review;
  }
  Future<WithdrawalReviewedChange> prepareWithdrawalApproval(SchoolMembership school,WithdrawalKnownScope scope,String intentId,
      {required CancelToken cancel})async{
    await _withdrawalAvailable(school,scope,WithdrawalMode.reviewer,cancel);
    final(intent,proof)=await _reviewWithdrawal(school,scope,intentId,cancel);
    await _withdrawalAvailable(school,scope,WithdrawalMode.reviewer,cancel);
    final review=WithdrawalReviewedChange._(scope,WithdrawalChangeKind.approval,intent.effectiveOn,intent,proof);
    if(_withdrawalFence().attempted.containsKey(_withdrawalFence().key(scope)))throw _forbidden;
    return review;
  }
  bool _matchesWithdrawal(WithdrawalReviewedChange review,WithdrawalIntentEvidence intent){
    if(!_sameWithdrawalScope(review._scope,intent._scope)||intent.effectiveOn!=review.effectiveOn)return false;
    return switch(review.kind){
      WithdrawalChangeKind.draft=>intent.revision==1,
      WithdrawalChangeKind.revision=>intent.intentId==review.prior!.intentId&&intent.revision==review.prior!.revision+1,
      WithdrawalChangeKind.approval=>_sameWithdrawalIntent(intent,review.prior!),
    };
  }
  Future<WithdrawalApprovalEvidence> _readWithdrawalReceipt(SchoolMembership school,WithdrawalKnownScope scope,
      String intent,int revision,CancelToken cancel)async{
    if(!validWithdrawalIntentCode(intent)||revision<1||revision>_withdrawalMaxRevision)throw _invalid;
    final(_,raw)=await _withdrawalRequest(school,scope,WithdrawalMode.reviewer,cancel,
      '${_withdrawalRoot(school,scope)}/$intent/approval/$revision');
    final wire=_StaffCategoryWire(raw),receipt=wire._approvalEvidence(scope);wire._end();
    if(receipt.intent.intentId!=intent||receipt.intent.revision!=revision)throw _invalid;
    return receipt;
  }
  Future<WithdrawalApprovalEvidence> readKnownWithdrawalReceipt(SchoolMembership school,WithdrawalKnownScope scope,
      String intent,int revision,{required CancelToken cancel})async{
    await _withdrawalAvailable(school,scope,WithdrawalMode.reviewer,cancel);
    final receipt=await _readWithdrawalReceipt(school,scope,intent,revision,cancel);
    await _withdrawalAvailable(school,scope,WithdrawalMode.reviewer,cancel);return receipt;
  }
  Future<WithdrawalResult> _recoverWithdrawal(SchoolMembership school,WithdrawalReviewedChange review,CancelToken cancel,
      {WithdrawalResult? sent})async{
    final scope=review._scope,mode=_withdrawalMode(review);
    await _withdrawalAvailable(school,scope,mode,cancel);
    final approved=review.kind==WithdrawalChangeKind.approval?
      await _readWithdrawalReceipt(school,scope,review.prior!.intentId,review.prior!.revision,cancel):null;
    final intent=approved?.intent??await _currentWithdrawal(school,scope,cancel);
    if(intent==null||!_matchesWithdrawal(review,intent)||(sent!=null&&(!_sameWithdrawalIntent(sent.intent!,intent)||
        (approved!=null&&(sent.approval==null||!_sameWithdrawalApproval(sent.approval!,approved)))))){
      throw _invalid;
    }
    await _withdrawalAvailable(school,scope,mode,cancel);
    // Current same-actor exact immutable evidence has moved past this
    // attempted CAS; observed recovery does not attribute its creation.
    // An older recovery must never release a newer dispatch's fence.
    final fence=_withdrawalFence(),key=fence.key(scope);
    if(review._attemptFence!=null&&identical(fence.attempted[key],review._attemptFence)){
      fence.attempted.remove(key);
    }
    return WithdrawalResult._(sent==null?WithdrawalDisposition.observed:WithdrawalDisposition.recorded,intent,approved);
  }
  Future<WithdrawalResult> confirmReviewedWithdrawal(SchoolMembership school,WithdrawalReviewedChange review,
      {required CancelToken cancel})async{
    const notSent=WithdrawalResult._(WithdrawalDisposition.notSent,null);
    const uncertain=WithdrawalResult._(WithdrawalDisposition.uncertain,null);
    if(review._attempted)return uncertain;
    final scope=review._scope,mode=_withdrawalMode(review);
    var sent=false;
    try{
      await _withdrawalAvailable(school,scope,mode,cancel);
      if(review.kind==WithdrawalChangeKind.approval){
        final(current,proof)=await _reviewWithdrawal(school,scope,review.prior!.intentId,cancel);
        if(proof!=review._fingerprint||!_sameWithdrawalIntent(current,review.prior!))return notSent;
      }else{
        final current=await _currentWithdrawal(school,scope,cancel),prior=review.prior;
        if(prior==null?current!=null:current==null||!_sameWithdrawalIntent(current,prior))return notSent;
      }
      await _withdrawalAvailable(school,scope,mode,cancel);
      _requireWithdrawal(school,scope,mode,cancel);
      final fence=_withdrawalFence(),id=fence.key(scope);
      if(review._attempted||fence.attempted.length>=256||fence.attempted.containsKey(id))return notSent;
      final attempt=Object();
      fence.attempted[id]=attempt;
      review._attemptFence=attempt;
      review._attempted=true;sent=true;
      final root=_withdrawalRoot(school,scope),date=_withdrawalDate(review.effectiveOn);
      final path=switch(review.kind){
        WithdrawalChangeKind.draft=>root,
        WithdrawalChangeKind.revision=>'$root/${review.prior!.intentId}/revisions',
        WithdrawalChangeKind.approval=>'$root/${review.prior!.intentId}/approval',
      };
      final body=switch(review.kind){
        WithdrawalChangeKind.draft=><String,Object?>{'effectiveOn':date},
        WithdrawalChangeKind.revision=><String,Object?>{'effectiveOn':date,'expectedRevision':review.prior!.revision},
        WithdrawalChangeKind.approval=><String,Object?>{'expectedRevision':review.prior!.revision,'fingerprint':review._fingerprint,'confirmed':true},
      };
      final(_,raw)=await _withdrawalRequest(school,scope,mode,cancel,path,body:body,
        statuses:review.kind==WithdrawalChangeKind.approval?const {201,200}:const {201});
      final wire=_StaffCategoryWire(raw),approved=review.kind==WithdrawalChangeKind.approval?wire._approvalEvidence(scope):null;
      final intent=approved?.intent??wire._intentEvidence(scope);wire._end();
      if(!_matchesWithdrawal(review,intent))return uncertain;
      return await _recoverWithdrawal(school,review,cancel,sent:WithdrawalResult._(WithdrawalDisposition.recorded,intent,approved));
    }catch(_){return sent?uncertain:notSent;}
  }
  Future<WithdrawalResult> checkReviewedWithdrawal(SchoolMembership school,WithdrawalReviewedChange review,
      {required CancelToken cancel})async{
    if(!review._attempted)return const WithdrawalResult._(WithdrawalDisposition.notSent,null);
    try{return await _recoverWithdrawal(school,review,cancel);}
    catch(_){return const WithdrawalResult._(WithdrawalDisposition.uncertain,null);}
  }
}
