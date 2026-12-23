part of 'school_directory.dart';

enum ReviewedTermCreationOutcome { notSent, uncertain, recorded, observed }

final class ReviewedTermCreationProposal {
  const ReviewedTermCreationProposal._(this._school,this.year,this.label,this._canonicalLabel,this.startsOn,this.endsOn);
  final SchoolMembership _school;
  final AcademicYear year;
  final String label,_canonicalLabel,startsOn,endsOn;
  static ReviewedTermCreationProposal? prepare(SchoolMembership school,AcademicYear year,String label,String startsOn,String endsOn){
    // Reuse the qualified Java-strip/UTF-16 checks from manual class creation.
    final canonical=_classCreationCanonical(label,100);
    final dateShape=RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$');
    if(canonical==null||dateShape.stringMatch(startsOn)!=startsOn||dateShape.stringMatch(endsOn)!=endsOn){
      return null;
    }
    try{
      final a=_date({'date':startsOn},'date'),b=_date({'date':endsOn},'date');
      if(year._schoolId!=school.id||b.isBefore(a)||a.isBefore(year.startsOn)||b.isAfter(year.endsOn))return null;
      return ReviewedTermCreationProposal._(school,year,label,canonical,startsOn,endsOn);
    }on DirectoryFailure{return null;}
  }
}
typedef _ManualTermScope=(SchoolDirectory,SchoolMembership,AcademicYear,int,int);
final class ReviewedTermCreation {
  ReviewedTermCreation._(this._proposal,this._scope,this._lease);
  ReviewedTermCreationProposal? _proposal;
  final _ManualTermScope _scope;
  final AccessLease _lease;
  bool _started=false,_sent=false;
  String get label=>_proposal?._canonicalLabel??'';
  String get startsOn=>_proposal?.startsOn??'';
  String get endsOn=>_proposal?.endsOn??'';
  bool get mayCheck=>_proposal!=null&&_sent;
  void forget(){_proposal=null;}
}
final class _TermCreationFence {
  _TermCreationFence(this.generation);
  final int generation;
  final salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final attempted=<int>{};
  // Exact native school/year/label identity, independent of dates.
  int key(ReviewedTermCreationProposal p)=>Object.hash(salt,p._school.id,p.year.id,p._canonicalLabel);
  bool available(int key)=>attempted.length<2048&&!attempted.contains(key);
  bool claim(int key)=>available(key)&&attempted.add(key);
}
final _termCreationFences=Expando<_TermCreationFence>();

extension ReviewedTermCreationDirectory on SchoolDirectory {
  bool canReviewTermCreation(SchoolMembership school,AcademicYear year)=>
    school.canReadAcademics&&school.permissions.contains('academics.manage')&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
    year._schoolId==school.id&&year._discoveryScope==_academicDiscoveryScope(school);
  _ManualTermScope _manualTermScope(SchoolMembership school,AcademicYear year)=>
    (this,school,year,_session.generation,_session.protectedReadEpoch);
  _TermCreationFence _manualTermFence(){
    var fence=_termCreationFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_TermCreationFence(_session.generation);_termCreationFences[this]=fence;
    }
    return fence;
  }
  void _manualTermCurrent(SchoolMembership school,_ManualTermScope scope,AccessLease lease,CancelToken cancel){
    if(cancel.isCancelled||!_session.isCurrent(lease))throw _signedOut;
    if(!canReviewTermCreation(school,scope.$3)||scope!=_manualTermScope(school,scope.$3))throw _forbidden;
  }
  Future<void> _manualTermLive(SchoolMembership school,_ManualTermScope scope,AccessLease lease,CancelToken cancel)async{
    _manualTermCurrent(school,scope,lease,cancel);
    try{if((await _session.access()).token!=lease.token)throw _signedOut;}
    on NoWorkspaceSession{throw _signedOut;}
    _manualTermCurrent(school,scope,lease,cancel);
  }
  Future<void> _proveManualTerm(SchoolMembership school,_ManualTermScope scope,AccessLease lease,CancelToken cancel)async{
    await _manualTermLive(school,scope,lease,cancel);
    final members=await _readMemberships(cancel:cancel,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await _manualTermLive(school,scope,lease,cancel);
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
        exact.length!=1||!exact.single.canReadAcademics||
        !exact.single.permissions.contains('academics.manage')||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){
      throw _forbidden;
    }
  }
  String _manualTermPath(SchoolMembership school,AcademicYear year)=>'/api/v1/schools/${school.id}/academic-years/${year.id}/terms';
  Future<Map<String,Object?>> _manualTermWire(SchoolMembership school,_ManualTermScope scope,
      ReviewedTermCreationProposal proposal,AccessLease lease,CancelToken cancel,
      {required String suffix,required int status,required String label,
      required Set<String> fields,void Function()? beforeSend})async{
    const max=4096;
    ResponseBody? remaining;
    try{
      await _manualTermLive(school,scope,lease,cancel);
      beforeSend?.call();
      final response=await _dio.post<ResponseBody>('${_manualTermPath(school,proposal.year)}$suffix',
        data:{'label':label,'startsOn':proposal.startsOn,'endsOn':proposal.endsOn},cancelToken:cancel,
        options:Options(responseType:ResponseType.stream,followRedirects:false,
          receiveDataWhenStatusError:false,validateStatus:(code)=>code==status,
          contentType:Headers.jsonContentType,headers:{'Authorization':'Bearer ${lease.token}',
            'Cache-Control':'no-store','Accept':'application/json'}));
      remaining=response.data;
      await _manualTermLive(school,scope,lease,cancel);
      // Same strict bounded private JSON envelope as manual class creation.
      final envelope=_classCreationEnvelope(response.headers,max),body=remaining;
      if(response.statusCode!=status||body==null)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:max,
        ensureCurrent:()=>_manualTermCurrent(school,scope,lease,cancel),abort:cancel.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      await _manualTermLive(school,scope,lease,cancel);
      final wire=_StaffCategoryWire(raw);
      final row=wire._object(fields.length,(key)=>fields.contains(key)?wire._string():throw _invalid);
      wire._end();
      return row;
    }on DioException catch(error){
      await _manualTermLive(school,scope,lease,cancel);
      throw switch(error.response?.statusCode){401=>_signedOut,403||404||409=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{
      final body=remaining;
      if(body!=null){await body.stream.listen((_){}).cancel();}
    }
  }
  Future<void> _manualTermReview(SchoolMembership school,_ManualTermScope scope,ReviewedTermCreationProposal p,
      AccessLease lease,CancelToken cancel,{required bool canonical})async{
    await _proveManualTerm(school,scope,lease,cancel);
    final row=await _manualTermWire(school,scope,p,lease,cancel,suffix:'/creation-review',status:200,
      label:canonical?p._canonicalLabel:p.label,
      fields:const {'schoolId','yearId','label','startsOn','endsOn','observation'});
    if(row['schoolId']!=school.id||row['yearId']!=p.year.id||row['label']!=p._canonicalLabel||
        row['startsOn']!=p.startsOn||row['endsOn']!=p.endsOn||
        row['observation']!='UNUSED_AT_REVIEW'){
      throw _invalid;
    }
    await _proveManualTerm(school,scope,lease,cancel);
  }
  Future<ReviewedTermCreation> reviewManualTermCreation(SchoolMembership school,ReviewedTermCreationProposal proposal,
      {required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request)async{
      if(!identical(proposal._school,school)||!canReviewTermCreation(school,proposal.year))throw _forbidden;
      _comparisonId(school.id);_comparisonId(proposal.year.id);
      final scope=_manualTermScope(school,proposal.year),lease=await _session.access();
      final fence=_manualTermFence(),key=fence.key(proposal);
      if(!fence.available(key))throw _forbidden;
      await _manualTermReview(school,scope,proposal,lease,request,canonical:false);
      if(!identical(_manualTermFence(),fence)||!fence.available(key))throw _forbidden;
      return ReviewedTermCreation._(proposal,scope,lease);
    });
  bool canConfirmManualTermCreation(SchoolMembership school,ReviewedTermCreation review){
    final p=review._proposal;
    if(p==null||review._started||!identical(p._school,school)||
        review._scope!=_manualTermScope(school,p.year)||!_session.isCurrent(review._lease)||
        !canReviewTermCreation(school,p.year)){
      return false;
    }
    final fence=_manualTermFence();
    return fence.available(fence.key(p));
  }
  String _manualTermIdentity(ReviewedTermCreationProposal p,Map<String,Object?> row){
    if(row['label']!=p._canonicalLabel||row['startsOn']!=p.startsOn||row['endsOn']!=p.endsOn)throw _invalid;
    return _comparisonId(row['id']);
  }
  Future<String> _observeManualTerm(SchoolMembership school,_ManualTermScope scope,ReviewedTermCreationProposal p,
      AccessLease lease,CancelToken cancel)async{
    await _proveManualTerm(school,scope,lease,cancel);
    final row=await _manualTermWire(school,scope,p,lease,cancel,suffix:'/creation-observation',status:200,
      label:p._canonicalLabel,fields:const {'id','label','startsOn','endsOn'});
    final id=_manualTermIdentity(p,row);
    await _proveManualTerm(school,scope,lease,cancel);
    return id;
  }
  Future<ReviewedTermCreationOutcome> confirmManualTermCreation(SchoolMembership school,ReviewedTermCreation review,
      {required CancelToken cancel})async{
    final p=review._proposal;
    if(p==null||!canConfirmManualTermCreation(school,review))return ReviewedTermCreationOutcome.notSent;
    review._started=true;
    final scope=review._scope,lease=review._lease,fence=_manualTermFence(),key=fence.key(p);
    try{
      return await _withStaffFollowupTransport(cancel,(request)async{
        await _manualTermReview(school,scope,p,lease,request,canonical:true);
        final row=await _manualTermWire(school,scope,p,lease,request,suffix:'',status:201,
          label:p._canonicalLabel,fields:const {'id','label','startsOn','endsOn'},
          beforeSend:(){
            if(!identical(review._proposal,p)||!identical(fence,_manualTermFence())||!fence.claim(key))throw _forbidden;
            review._sent=true;
          });
        final id=_manualTermIdentity(p,row);
        if(await _observeManualTerm(school,scope,p,lease,request)!=id||
            !identical(review._proposal,p)||!identical(fence,_manualTermFence())){
          throw _invalid;
        }
        return ReviewedTermCreationOutcome.recorded;
      });
    }catch(_){return review._sent?ReviewedTermCreationOutcome.uncertain:ReviewedTermCreationOutcome.notSent;}
  }
  Future<ReviewedTermCreationOutcome> checkManualTermCreation(SchoolMembership school,ReviewedTermCreation review,
      {required CancelToken cancel})async{
    final p=review._proposal;
    if(p==null||!review._sent||!identical(p._school,school))return ReviewedTermCreationOutcome.uncertain;
    try{
      final fence=_manualTermFence();
      await _withStaffFollowupTransport(cancel,(request)=>_observeManualTerm(school,review._scope,p,review._lease,request));
      if(!identical(review._proposal,p)||!identical(fence,_manualTermFence()))throw _invalid;
      return ReviewedTermCreationOutcome.observed;
    }catch(_){return ReviewedTermCreationOutcome.uncertain;}
  }
}
