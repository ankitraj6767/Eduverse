part of 'school_directory.dart';

enum ReviewedYearCreationOutcome { notSent, uncertain, recorded, observed }

final class ReviewedYearCreationProposal {
  const ReviewedYearCreationProposal._(this._school,this.label,this._canonicalLabel,this.startsOn,this.endsOn);
  final SchoolMembership _school;
  final String label,_canonicalLabel,startsOn,endsOn;
  static ReviewedYearCreationProposal? prepare(SchoolMembership school,String label,String startsOn,String endsOn){
    // Reuse the qualified Java-strip/UTF-16 checks from manual class creation.
    final canonical=_classCreationCanonical(label,100);
    final dateShape=RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$');
    if(canonical==null||dateShape.stringMatch(startsOn)!=startsOn||dateShape.stringMatch(endsOn)!=endsOn){
      return null;
    }
    try{
      final a=_date({'date':startsOn},'date'),b=_date({'date':endsOn},'date');
      if(b.isBefore(a)||a.year<1900||b.year>9999)return null;
      return ReviewedYearCreationProposal._(school,label,canonical,startsOn,endsOn);
    }on DirectoryFailure{return null;}
  }
}
typedef _ManualYearScope=(SchoolDirectory,SchoolMembership,int,int);
final class ReviewedYearCreation {
  ReviewedYearCreation._(this._proposal,this._scope,this._lease);
  ReviewedYearCreationProposal? _proposal;
  final _ManualYearScope _scope;
  final AccessLease _lease;
  bool _started=false,_sent=false;
  String get label=>_proposal?._canonicalLabel??'';
  String get startsOn=>_proposal?.startsOn??'';
  String get endsOn=>_proposal?.endsOn??'';
  bool get mayCheck=>_proposal!=null&&_sent;
  void forget(){_proposal=null;}
}
final class _YearCreationFence {
  _YearCreationFence(this.generation);
  final int generation;
  final salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final attempted=<int>{};
  // Label, not the dates, is the exact native school-unique identity.
  int key(ReviewedYearCreationProposal p)=>Object.hash(salt,p._school.id,p._canonicalLabel);
  bool available(int key)=>attempted.length<2048&&!attempted.contains(key);
  bool claim(int key)=>available(key)&&attempted.add(key);
}
final _yearCreationFences=Expando<_YearCreationFence>();

extension ReviewedYearCreationDirectory on SchoolDirectory {
  bool canReviewYearCreation(SchoolMembership school)=>
    school.canReadAcademics&&school.permissions.contains('academics.manage')&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended;
  _ManualYearScope _manualYearScope(SchoolMembership school)=>
    (this,school,_session.generation,_session.protectedReadEpoch);
  _YearCreationFence _manualYearFence(){
    var fence=_yearCreationFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_YearCreationFence(_session.generation);_yearCreationFences[this]=fence;
    }
    return fence;
  }
  void _manualYearCurrent(SchoolMembership school,_ManualYearScope scope,AccessLease lease,CancelToken cancel){
    if(cancel.isCancelled||!_session.isCurrent(lease))throw _signedOut;
    if(!canReviewYearCreation(school)||scope!=_manualYearScope(school))throw _forbidden;
  }
  Future<void> _manualYearLive(SchoolMembership school,_ManualYearScope scope,AccessLease lease,CancelToken cancel)async{
    _manualYearCurrent(school,scope,lease,cancel);
    try{if((await _session.access()).token!=lease.token)throw _signedOut;}
    on NoWorkspaceSession{throw _signedOut;}
    _manualYearCurrent(school,scope,lease,cancel);
  }
  Future<void> _proveManualYear(SchoolMembership school,_ManualYearScope scope,AccessLease lease,CancelToken cancel)async{
    await _manualYearLive(school,scope,lease,cancel);
    final members=await _readMemberships(cancel:cancel,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await _manualYearLive(school,scope,lease,cancel);
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
        exact.length!=1||!exact.single.canReadAcademics||
        !exact.single.permissions.contains('academics.manage')||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){
      throw _forbidden;
    }
  }
  String _manualYearPath(SchoolMembership school)=>'/api/v1/schools/${school.id}/academic-years';
  Future<Map<String,Object?>> _manualYearWire(SchoolMembership school,_ManualYearScope scope,
      ReviewedYearCreationProposal proposal,AccessLease lease,CancelToken cancel,
      {required String suffix,required int status,required String label,
      required Set<String> fields,void Function()? beforeSend})async{
    const max=4096;
    ResponseBody? remaining;
    try{
      await _manualYearLive(school,scope,lease,cancel);
      beforeSend?.call();
      final response=await _dio.post<ResponseBody>('${_manualYearPath(school)}$suffix',
        data:{'label':label,'startsOn':proposal.startsOn,'endsOn':proposal.endsOn},cancelToken:cancel,
        options:Options(responseType:ResponseType.stream,followRedirects:false,
          receiveDataWhenStatusError:false,validateStatus:(code)=>code==status,
          contentType:Headers.jsonContentType,headers:{'Authorization':'Bearer ${lease.token}',
            'Cache-Control':'no-store','Accept':'application/json'}));
      remaining=response.data;
      await _manualYearLive(school,scope,lease,cancel);
      // Same strict bounded private JSON envelope as manual class creation.
      final envelope=_classCreationEnvelope(response.headers,max),body=remaining;
      if(response.statusCode!=status||body==null)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:max,
        ensureCurrent:()=>_manualYearCurrent(school,scope,lease,cancel),abort:cancel.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      await _manualYearLive(school,scope,lease,cancel);
      final wire=_StaffCategoryWire(raw);
      final row=wire._object(fields.length,(key)=>fields.contains(key)?wire._string():throw _invalid);
      wire._end();
      return row;
    }on DioException catch(error){
      await _manualYearLive(school,scope,lease,cancel);
      throw switch(error.response?.statusCode){401=>_signedOut,403||404||409=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{
      final body=remaining;
      if(body!=null){await body.stream.listen((_){}).cancel();}
    }
  }
  Future<void> _manualYearReview(SchoolMembership school,_ManualYearScope scope,ReviewedYearCreationProposal p,
      AccessLease lease,CancelToken cancel,{required bool canonical})async{
    await _proveManualYear(school,scope,lease,cancel);
    final row=await _manualYearWire(school,scope,p,lease,cancel,suffix:'/creation-review',status:200,
      label:canonical?p._canonicalLabel:p.label,
      fields:const {'schoolId','label','startsOn','endsOn','observation'});
    if(row['schoolId']!=school.id||row['label']!=p._canonicalLabel||
        row['startsOn']!=p.startsOn||row['endsOn']!=p.endsOn||
        row['observation']!='UNUSED_AT_REVIEW'){
      throw _invalid;
    }
    await _proveManualYear(school,scope,lease,cancel);
  }
  Future<ReviewedYearCreation> reviewManualYearCreation(SchoolMembership school,ReviewedYearCreationProposal proposal,
      {required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request)async{
      if(!identical(proposal._school,school)||!canReviewYearCreation(school))throw _forbidden;
      _comparisonId(school.id);
      final scope=_manualYearScope(school),lease=await _session.access();
      final fence=_manualYearFence(),key=fence.key(proposal);
      if(!fence.available(key))throw _forbidden;
      await _manualYearReview(school,scope,proposal,lease,request,canonical:false);
      if(!identical(_manualYearFence(),fence)||!fence.available(key))throw _forbidden;
      return ReviewedYearCreation._(proposal,scope,lease);
    });
  bool canConfirmManualYearCreation(SchoolMembership school,ReviewedYearCreation review){
    final p=review._proposal;
    if(p==null||review._started||!identical(p._school,school)||
        review._scope!=_manualYearScope(school)||!_session.isCurrent(review._lease)||
        !canReviewYearCreation(school)){
      return false;
    }
    final fence=_manualYearFence();
    return fence.available(fence.key(p));
  }
  String _manualYearIdentity(ReviewedYearCreationProposal p,Map<String,Object?> row){
    if(row['label']!=p._canonicalLabel||row['startsOn']!=p.startsOn||row['endsOn']!=p.endsOn)throw _invalid;
    return _comparisonId(row['id']);
  }
  Future<String> _observeManualYear(SchoolMembership school,_ManualYearScope scope,ReviewedYearCreationProposal p,
      AccessLease lease,CancelToken cancel)async{
    await _proveManualYear(school,scope,lease,cancel);
    final row=await _manualYearWire(school,scope,p,lease,cancel,suffix:'/creation-observation',status:200,
      label:p._canonicalLabel,fields:const {'id','label','startsOn','endsOn'});
    final id=_manualYearIdentity(p,row);
    await _proveManualYear(school,scope,lease,cancel);
    return id;
  }
  Future<ReviewedYearCreationOutcome> confirmManualYearCreation(SchoolMembership school,ReviewedYearCreation review,
      {required CancelToken cancel})async{
    final p=review._proposal;
    if(p==null||!canConfirmManualYearCreation(school,review))return ReviewedYearCreationOutcome.notSent;
    review._started=true;
    final scope=review._scope,lease=review._lease,fence=_manualYearFence(),key=fence.key(p);
    try{
      return await _withStaffFollowupTransport(cancel,(request)async{
        await _manualYearReview(school,scope,p,lease,request,canonical:true);
        final row=await _manualYearWire(school,scope,p,lease,request,suffix:'',status:201,
          label:p._canonicalLabel,fields:const {'id','label','startsOn','endsOn'},
          beforeSend:(){
            if(!identical(review._proposal,p)||!identical(fence,_manualYearFence())||!fence.claim(key))throw _forbidden;
            review._sent=true;
          });
        final id=_manualYearIdentity(p,row);
        if(await _observeManualYear(school,scope,p,lease,request)!=id||
            !identical(review._proposal,p)||!identical(fence,_manualYearFence())){
          throw _invalid;
        }
        return ReviewedYearCreationOutcome.recorded;
      });
    }catch(_){return review._sent?ReviewedYearCreationOutcome.uncertain:ReviewedYearCreationOutcome.notSent;}
  }
  Future<ReviewedYearCreationOutcome> checkManualYearCreation(SchoolMembership school,ReviewedYearCreation review,
      {required CancelToken cancel})async{
    final p=review._proposal;
    if(p==null||!review._sent||!identical(p._school,school))return ReviewedYearCreationOutcome.uncertain;
    try{
      final fence=_manualYearFence();
      await _withStaffFollowupTransport(cancel,(request)=>_observeManualYear(school,review._scope,p,review._lease,request));
      if(!identical(review._proposal,p)||!identical(fence,_manualYearFence()))throw _invalid;
      return ReviewedYearCreationOutcome.observed;
    }catch(_){return ReviewedYearCreationOutcome.uncertain;}
  }
}
