part of 'school_directory.dart';

enum ReviewedClassCreationOutcome { notSent, uncertain, recorded, observed }

String? _classCreationCanonical(String raw,int limit){
  if(raw.length>limit)return null;
  final units=raw.codeUnits;
  for(var i=0;i<units.length;i++){
    final c=units[i];
    if(c==0||c>=0xdc00&&c<=0xdfff)return null;
    if(c>=0xd800&&c<=0xdbff){
      if(++i>=units.length||units[i]<0xdc00||units[i]>0xdfff)return null;
    }
  }
  // Java Character.isWhitespace/strip, not Dart trim (NBSP differs).
  bool gap(int c)=>(c>=9&&c<=13)||(c>=28&&c<=32)||c==0x1680||
    (c>=0x2000&&c<=0x2006)||(c>=0x2008&&c<=0x200a)||
    c==0x2028||c==0x2029||c==0x205f||c==0x3000;
  var start=0,end=units.length;
  while(start<end&&gap(units[start])){start++;}
  while(end>start&&gap(units[end-1])){end--;}
  return start==end?null:raw.substring(start,end);
}

final class ReviewedClassCreationProposal {
  const ReviewedClassCreationProposal._(this.year,this.label,this.section,
    this._canonicalLabel,this._canonicalSection);
  final AcademicYear year;
  final String label,section,_canonicalLabel,_canonicalSection;
  static ReviewedClassCreationProposal? prepare(AcademicYear year,String label,String section){
    final a=_classCreationCanonical(label,100),b=_classCreationCanonical(section,80);
    if(a==null||b==null)return null;
    return ReviewedClassCreationProposal._(year,label,section,a,b);
  }
}
final class ReviewedClassCreation {
  ReviewedClassCreation._(this._proposal,this._lease);
  ReviewedClassCreationProposal? _proposal;
  final AccessLease _lease;
  bool _started=false,_sent=false;
  String get label=>_proposal?._canonicalLabel??'';
  String get section=>_proposal?._canonicalSection??'';
  bool get mayCheck=>_proposal!=null&&_sent;
  void forget(){_proposal=null;}
}
final class _ClassCreationFence {
  _ClassCreationFence(this.generation);
  final int generation;
  final salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final attempted=<int>{};
  int key(SchoolMembership school,ReviewedClassCreationProposal p)=>
    Object.hash(salt,school.id,p.year.id,p._canonicalLabel,p._canonicalSection);
  bool available(int key)=>attempted.length<2048&&!attempted.contains(key);
  bool claim(int key)=>available(key)&&attempted.add(key);
}
final _classCreationFences=Expando<_ClassCreationFence>();

({bool identity,int? length}) _classCreationEnvelope(Headers headers,int max){
  List<String> values(String name)=>headers.map.entries.where((e)=>e.key.toLowerCase()==name)
    .expand((e)=>e.value).toList();
  final cache=values('cache-control').expand((v)=>v.split(',')).map((v)=>v.trim().toLowerCase()).toList();
  final age=values('age'),encoding=values('content-encoding'),length=values('content-length');
  final coding=encoding.length==1?encoding.single.trim().toLowerCase():null;
  final advertised=length.length==1?length.single.trim():null;
  if(!_staffFollowupPrivateReceipt(headers)||cache.toSet().length!=cache.length||
      age.length>1||(age.isNotEmpty&&age.single.trim()!='0')||
      encoding.length>1||(coding!=null&&!['identity','gzip'].contains(coding))||
      length.length>1||(advertised!=null&&
        (RegExp(r'^(0|[1-9][0-9]{0,6})$').stringMatch(advertised)!=advertised||int.parse(advertised)>max))){
    throw _invalid;
  }
  return(identity:coding==null||coding=='identity',length:advertised==null?null:int.parse(advertised));
}

extension ReviewedClassCreationDirectory on SchoolDirectory {
  bool canReviewClassCreation(SchoolMembership school,AcademicYear year)=>
    school.canReadAcademics&&school.permissions.contains('academics.manage')&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
    year._schoolId==school.id&&year._discoveryScope==_academicDiscoveryScope(school);
  _ClassCreationFence _manualClassFence(){
    var fence=_classCreationFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_ClassCreationFence(_session.generation);_classCreationFences[this]=fence;
    }
    return fence;
  }
  void _manualClassCurrent(SchoolMembership school,AcademicYear year,AccessLease lease,CancelToken cancel){
    if(cancel.isCancelled||!_session.isCurrent(lease))throw _signedOut;
    if(!canReviewClassCreation(school,year))throw _forbidden;
  }
  Future<void> _manualClassLive(SchoolMembership school,AcademicYear year,AccessLease lease,CancelToken cancel)async{
    _manualClassCurrent(school,year,lease,cancel);
    try{if((await _session.access()).token!=lease.token)throw _signedOut;}
    on NoWorkspaceSession{throw _signedOut;}
    _manualClassCurrent(school,year,lease,cancel);
  }
  Future<void> _proveManualClass(SchoolMembership school,AcademicYear year,AccessLease lease,CancelToken cancel)async{
    await _manualClassLive(school,year,lease,cancel);
    final members=await _readMemberships(cancel:cancel,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await _manualClassLive(school,year,lease,cancel);
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
        exact.length!=1||!exact.single.canReadAcademics||
        !exact.single.permissions.contains('academics.manage')||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){
      throw _forbidden;
    }
  }
  String _manualClassPath(SchoolMembership school,AcademicYear year)=>
    '/api/v1/schools/${school.id}/academic-years/${year.id}/classes';
  Future<Map<String,Object?>> _manualClassWire(SchoolMembership school,ReviewedClassCreationProposal proposal,
      AccessLease lease,CancelToken cancel,{required String suffix,required int status,
      required String label,required String section,required Set<String> fields,void Function()? beforeSend})async{
    const max=4096;
    final year=proposal.year;
    ResponseBody? remaining;
    try{
      await _manualClassLive(school,year,lease,cancel);
      beforeSend?.call();
      final response=await _dio.post<ResponseBody>('${_manualClassPath(school,year)}$suffix',
        data:{'label':label,'section':section},cancelToken:cancel,
        options:Options(responseType:ResponseType.stream,followRedirects:false,
          receiveDataWhenStatusError:false,validateStatus:(code)=>code==status,
          contentType:Headers.jsonContentType,headers:{'Authorization':'Bearer ${lease.token}',
            'Cache-Control':'no-store','Accept':'application/json'}));
      remaining=response.data;
      await _manualClassLive(school,year,lease,cancel);
      final envelope=_classCreationEnvelope(response.headers,max),body=remaining;
      if(response.statusCode!=status||body==null)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:max,
        ensureCurrent:()=>_manualClassCurrent(school,year,lease,cancel),abort:cancel.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      await _manualClassLive(school,year,lease,cancel);
      final wire=_StaffCategoryWire(raw);
      final row=wire._object(fields.length,(key)=>fields.contains(key)?wire._string():throw _invalid);
      wire._end();
      return row;
    }on DioException catch(error){
      await _manualClassLive(school,year,lease,cancel);
      throw switch(error.response?.statusCode){401=>_signedOut,403||404||409=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{
      final body=remaining;
      if(body!=null){await body.stream.listen((_){}).cancel();}
    }
  }
  Future<void> _manualClassReview(SchoolMembership school,ReviewedClassCreationProposal p,AccessLease lease,
      CancelToken cancel,{required bool canonical})async{
    await _proveManualClass(school,p.year,lease,cancel);
    final row=await _manualClassWire(school,p,lease,cancel,suffix:'/creation-review',status:200,
      label:canonical?p._canonicalLabel:p.label,section:canonical?p._canonicalSection:p.section,
      fields:const {'schoolId','yearId','label','section','observation'});
    if(row['schoolId']!=school.id||row['yearId']!=p.year.id||
        row['label']!=p._canonicalLabel||row['section']!=p._canonicalSection||
        row['observation']!='UNUSED_AT_REVIEW'){
      throw _invalid;
    }
    await _proveManualClass(school,p.year,lease,cancel);
  }
  Future<ReviewedClassCreation> reviewManualClassCreation(SchoolMembership school,ReviewedClassCreationProposal proposal,
      {required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request)async{
      if(!canReviewClassCreation(school,proposal.year))throw _forbidden;
      _comparisonId(school.id);_comparisonId(proposal.year.id);
      final lease=await _session.access(),fence=_manualClassFence(),key=fence.key(school,proposal);
      if(!fence.available(key))throw _forbidden;
      await _manualClassReview(school,proposal,lease,request,canonical:false);
      if(!identical(_manualClassFence(),fence)||!fence.available(key))throw _forbidden;
      return ReviewedClassCreation._(proposal,lease);
    });
  bool canConfirmManualClassCreation(SchoolMembership school,ReviewedClassCreation review){
    final p=review._proposal;
    if(p==null||review._started||!_session.isCurrent(review._lease)||!canReviewClassCreation(school,p.year))return false;
    final fence=_manualClassFence();
    return fence.available(fence.key(school,p));
  }
  String _manualClassIdentity(ReviewedClassCreationProposal p,Map<String,Object?> row){
    if(row['yearId']!=p.year.id||row['label']!=p._canonicalLabel||row['section']!=p._canonicalSection)throw _invalid;
    return _comparisonId(row['id']);
  }
  Future<String> _observeManualClass(SchoolMembership school,ReviewedClassCreationProposal p,AccessLease lease,CancelToken cancel)async{
    await _proveManualClass(school,p.year,lease,cancel);
    final row=await _manualClassWire(school,p,lease,cancel,suffix:'/creation-observation',status:200,
      label:p._canonicalLabel,section:p._canonicalSection,fields:const {'id','yearId','label','section'});
    final id=_manualClassIdentity(p,row);
    await _proveManualClass(school,p.year,lease,cancel);
    return id;
  }
  Future<ReviewedClassCreationOutcome> confirmManualClassCreation(SchoolMembership school,ReviewedClassCreation review,
      {required CancelToken cancel})async{
    final p=review._proposal;
    if(p==null||!canConfirmManualClassCreation(school,review))return ReviewedClassCreationOutcome.notSent;
    review._started=true;
    final lease=review._lease,fence=_manualClassFence(),key=fence.key(school,p);
    try{
      return await _withStaffFollowupTransport(cancel,(request)async{
        await _manualClassReview(school,p,lease,request,canonical:true);
        final row=await _manualClassWire(school,p,lease,request,suffix:'',status:201,
          label:p._canonicalLabel,section:p._canonicalSection,fields:const {'id','yearId','label','section'},
          beforeSend:(){
            if(!identical(review._proposal,p)||!identical(fence,_manualClassFence())||!fence.claim(key))throw _forbidden;
            review._sent=true;
          });
        final id=_manualClassIdentity(p,row);
        if(await _observeManualClass(school,p,lease,request)!=id||
            !identical(review._proposal,p)||!identical(fence,_manualClassFence())){
          throw _invalid;
        }
        return ReviewedClassCreationOutcome.recorded;
      });
    }catch(_){return review._sent?ReviewedClassCreationOutcome.uncertain:ReviewedClassCreationOutcome.notSent;}
  }
  Future<ReviewedClassCreationOutcome> checkManualClassCreation(SchoolMembership school,ReviewedClassCreation review,
      {required CancelToken cancel})async{
    final p=review._proposal;
    if(p==null||!review._sent)return ReviewedClassCreationOutcome.uncertain;
    try{
      final fence=_manualClassFence();
      await _withStaffFollowupTransport(cancel,(request)=>_observeManualClass(school,p,review._lease,request));
      if(!identical(review._proposal,p)||!identical(fence,_manualClassFence()))throw _invalid;
      return ReviewedClassCreationOutcome.observed;
    }catch(_){return ReviewedClassCreationOutcome.uncertain;}
  }
}
