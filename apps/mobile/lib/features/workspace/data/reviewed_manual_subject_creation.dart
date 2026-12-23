part of 'school_directory.dart';

enum ReviewedSubjectCreationOutcome { notSent, uncertain, recorded, observed }

final class ReviewedSubjectCreationProposal {
  const ReviewedSubjectCreationProposal._(this._school,this.year,this.code,this._canonicalCode,this.label,this._canonicalLabel);
  final SchoolMembership _school;
  final AcademicYear year;
  final String code,_canonicalCode,label,_canonicalLabel;
  static ReviewedSubjectCreationProposal? prepare(SchoolMembership school,AcademicYear year,String code,String label){
    // Native code must be full ASCII, without trimming or Unicode aliases.
    final codeShape=RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,23}$');
    final canonical=_classCreationCanonical(label,100);
    if(year._schoolId!=school.id||canonical==null||codeShape.stringMatch(code)!=code){
      return null;
    }
    return ReviewedSubjectCreationProposal._(school,year,code,code.toUpperCase(),label,canonical);
  }
}
typedef _ManualSubjectScope=(SchoolDirectory,SchoolMembership,AcademicYear,int,int);
final class ReviewedSubjectCreation {
  ReviewedSubjectCreation._(this._proposal,this._scope,this._lease);
  ReviewedSubjectCreationProposal? _proposal;
  final _ManualSubjectScope _scope;
  final AccessLease _lease;
  bool _started=false,_sent=false;
  String get label=>_proposal?._canonicalLabel??'';
  String get code=>_proposal?._canonicalCode??'';
  bool get mayCheck=>_proposal!=null&&_sent;
  void forget(){_proposal=null;}
}
final class _SubjectCreationFence {
  _SubjectCreationFence(this.generation);
  final int generation;
  final salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final attempted=<int>{};
  // Exact native school/year/uppercase code identity, independent of labels.
  int key(ReviewedSubjectCreationProposal p)=>Object.hash(salt,p._school.id,p.year.id,p._canonicalCode);
  bool available(int key)=>attempted.length<2048&&!attempted.contains(key);
  bool claim(int key)=>available(key)&&attempted.add(key);
}
final _subjectCreationFences=Expando<_SubjectCreationFence>();

extension ReviewedSubjectCreationDirectory on SchoolDirectory {
  bool canReviewSubjectCreation(SchoolMembership school,AcademicYear year)=>
    school.canReadAcademics&&school.permissions.contains('academics.manage')&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
    year._schoolId==school.id&&year._discoveryScope==_academicDiscoveryScope(school);
  _ManualSubjectScope _manualSubjectScope(SchoolMembership school,AcademicYear year)=>
    (this,school,year,_session.generation,_session.protectedReadEpoch);
  _SubjectCreationFence _manualSubjectFence(){
    var fence=_subjectCreationFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_SubjectCreationFence(_session.generation);_subjectCreationFences[this]=fence;
    }
    return fence;
  }
  void _manualSubjectCurrent(SchoolMembership school,_ManualSubjectScope scope,AccessLease lease,CancelToken cancel){
    if(cancel.isCancelled||!_session.isCurrent(lease))throw _signedOut;
    if(!canReviewSubjectCreation(school,scope.$3)||scope!=_manualSubjectScope(school,scope.$3))throw _forbidden;
  }
  Future<void> _manualSubjectLive(SchoolMembership school,_ManualSubjectScope scope,AccessLease lease,CancelToken cancel)async{
    _manualSubjectCurrent(school,scope,lease,cancel);
    try{if((await _session.access()).token!=lease.token)throw _signedOut;}
    on NoWorkspaceSession{throw _signedOut;}
    _manualSubjectCurrent(school,scope,lease,cancel);
  }
  Future<void> _proveManualSubject(SchoolMembership school,_ManualSubjectScope scope,AccessLease lease,CancelToken cancel)async{
    await _manualSubjectLive(school,scope,lease,cancel);
    final members=await _readMemberships(cancel:cancel,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await _manualSubjectLive(school,scope,lease,cancel);
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
        exact.length!=1||!exact.single.canReadAcademics||
        !exact.single.permissions.contains('academics.manage')||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){
      throw _forbidden;
    }
  }
  String _manualSubjectPath(SchoolMembership school,AcademicYear year)=>'/api/v1/schools/${school.id}/academic-years/${year.id}/subjects';
  Future<Map<String,Object?>> _manualSubjectWire(SchoolMembership school,_ManualSubjectScope scope,
      ReviewedSubjectCreationProposal proposal,AccessLease lease,CancelToken cancel,
      {required String suffix,required int status,required String code,required String label,
      required Set<String> fields,void Function()? beforeSend})async{
    const max=4096;
    ResponseBody? remaining;
    try{
      await _manualSubjectLive(school,scope,lease,cancel);
      beforeSend?.call();
      final response=await _dio.post<ResponseBody>('${_manualSubjectPath(school,proposal.year)}$suffix',
        data:{'code':code,'label':label},cancelToken:cancel,
        options:Options(responseType:ResponseType.stream,followRedirects:false,
          receiveDataWhenStatusError:false,validateStatus:(code)=>code==status,
          contentType:Headers.jsonContentType,headers:{'Authorization':'Bearer ${lease.token}',
            'Cache-Control':'no-store','Accept':'application/json'}));
      remaining=response.data;
      await _manualSubjectLive(school,scope,lease,cancel);
      // Same strict bounded private JSON envelope as manual class creation.
      final envelope=_classCreationEnvelope(response.headers,max),body=remaining;
      if(response.statusCode!=status||body==null)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:max,
        ensureCurrent:()=>_manualSubjectCurrent(school,scope,lease,cancel),abort:cancel.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      await _manualSubjectLive(school,scope,lease,cancel);
      final wire=_StaffCategoryWire(raw);
      final row=wire._object(fields.length,(key)=>fields.contains(key)?wire._string():throw _invalid);
      wire._end();
      return row;
    }on DioException catch(error){
      await _manualSubjectLive(school,scope,lease,cancel);
      throw switch(error.response?.statusCode){401=>_signedOut,403||404||409=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{
      final body=remaining;
      if(body!=null){await body.stream.listen((_){}).cancel();}
    }
  }
  Future<void> _manualSubjectReview(SchoolMembership school,_ManualSubjectScope scope,ReviewedSubjectCreationProposal p,
      AccessLease lease,CancelToken cancel,{required bool canonical})async{
    await _proveManualSubject(school,scope,lease,cancel);
    final row=await _manualSubjectWire(school,scope,p,lease,cancel,suffix:'/creation-review',status:200,
      code:canonical?p._canonicalCode:p.code,label:canonical?p._canonicalLabel:p.label,
      fields:const {'schoolId','yearId','code','label','observation'});
    if(row['schoolId']!=school.id||row['yearId']!=p.year.id||row['code']!=p._canonicalCode||row['label']!=p._canonicalLabel||
        row['observation']!='UNUSED_AT_REVIEW'){
      throw _invalid;
    }
    await _proveManualSubject(school,scope,lease,cancel);
  }
  Future<ReviewedSubjectCreation> reviewManualSubjectCreation(SchoolMembership school,ReviewedSubjectCreationProposal proposal,
      {required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request)async{
      if(!identical(proposal._school,school)||!canReviewSubjectCreation(school,proposal.year))throw _forbidden;
      _comparisonId(school.id);_comparisonId(proposal.year.id);
      final scope=_manualSubjectScope(school,proposal.year),lease=await _session.access();
      final fence=_manualSubjectFence(),key=fence.key(proposal);
      if(!fence.available(key))throw _forbidden;
      await _manualSubjectReview(school,scope,proposal,lease,request,canonical:false);
      if(!identical(_manualSubjectFence(),fence)||!fence.available(key))throw _forbidden;
      return ReviewedSubjectCreation._(proposal,scope,lease);
    });
  bool canConfirmManualSubjectCreation(SchoolMembership school,ReviewedSubjectCreation review){
    final p=review._proposal;
    if(p==null||review._started||!identical(p._school,school)||
        review._scope!=_manualSubjectScope(school,p.year)||!_session.isCurrent(review._lease)||
        !canReviewSubjectCreation(school,p.year)){
      return false;
    }
    final fence=_manualSubjectFence();
    return fence.available(fence.key(p));
  }
  String _manualSubjectIdentity(ReviewedSubjectCreationProposal p,Map<String,Object?> row){
    if(row['code']!=p._canonicalCode||row['label']!=p._canonicalLabel)throw _invalid;
    return _comparisonId(row['id']);
  }
  Future<String> _observeManualSubject(SchoolMembership school,_ManualSubjectScope scope,ReviewedSubjectCreationProposal p,
      AccessLease lease,CancelToken cancel)async{
    await _proveManualSubject(school,scope,lease,cancel);
    final row=await _manualSubjectWire(school,scope,p,lease,cancel,suffix:'/creation-observation',status:200,
      code:p._canonicalCode,label:p._canonicalLabel,fields:const {'id','code','label'});
    final id=_manualSubjectIdentity(p,row);
    await _proveManualSubject(school,scope,lease,cancel);
    return id;
  }
  Future<ReviewedSubjectCreationOutcome> confirmManualSubjectCreation(SchoolMembership school,ReviewedSubjectCreation review,
      {required CancelToken cancel})async{
    final p=review._proposal;
    if(p==null||!canConfirmManualSubjectCreation(school,review))return ReviewedSubjectCreationOutcome.notSent;
    review._started=true;
    final scope=review._scope,lease=review._lease,fence=_manualSubjectFence(),key=fence.key(p);
    try{
      return await _withStaffFollowupTransport(cancel,(request)async{
        await _manualSubjectReview(school,scope,p,lease,request,canonical:true);
        final row=await _manualSubjectWire(school,scope,p,lease,request,suffix:'',status:201,
          code:p._canonicalCode,label:p._canonicalLabel,fields:const {'id','code','label'},
          beforeSend:(){
            if(!identical(review._proposal,p)||!identical(fence,_manualSubjectFence())||!fence.claim(key))throw _forbidden;
            review._sent=true;
          });
        final id=_manualSubjectIdentity(p,row);
        if(await _observeManualSubject(school,scope,p,lease,request)!=id||
            !identical(review._proposal,p)||!identical(fence,_manualSubjectFence())){
          throw _invalid;
        }
        return ReviewedSubjectCreationOutcome.recorded;
      });
    }catch(_){return review._sent?ReviewedSubjectCreationOutcome.uncertain:ReviewedSubjectCreationOutcome.notSent;}
  }
  Future<ReviewedSubjectCreationOutcome> checkManualSubjectCreation(SchoolMembership school,ReviewedSubjectCreation review,
      {required CancelToken cancel})async{
    final p=review._proposal;
    if(p==null||!review._sent||!identical(p._school,school))return ReviewedSubjectCreationOutcome.uncertain;
    try{
      final fence=_manualSubjectFence();
      await _withStaffFollowupTransport(cancel,(request)=>_observeManualSubject(school,review._scope,p,review._lease,request));
      if(!identical(review._proposal,p)||!identical(fence,_manualSubjectFence()))throw _invalid;
      return ReviewedSubjectCreationOutcome.observed;
    }catch(_){return ReviewedSubjectCreationOutcome.uncertain;}
  }
}
