part of 'school_directory.dart';

enum SubjectGroupCreationOutcome { notSent, uncertain, recorded, observed }
final class SubjectGroupCreationChoices {
  const SubjectGroupCreationChoices._(this.year,this._lease,this.subjects);
  final SubjectGroupYear year;
  final AccessLease _lease;
  final List<GroupCatalogSubject> subjects;
}
final class SubjectGroupCreationProposal {
  const SubjectGroupCreationProposal._(this.choices,this.code,this.label,this.subjects);
  final SubjectGroupCreationChoices choices;
  final String code,label;
  final List<GroupCatalogSubject> subjects;
  static SubjectGroupCreationProposal? prepare(SubjectGroupCreationChoices choices,String code,
      String label,List<GroupCatalogSubject> subjects){
    final neutral=label.trim();
    if(_curriculumSubjectCode.stringMatch(code)!=code||label.length>256||neutral.isEmpty||
        SubjectGroupHeader._neutralLabel.stringMatch(neutral)!=neutral||
        neutral.toLowerCase().contains('www.')||subjects.isEmpty||subjects.length>16||
        subjects.toSet().length!=subjects.length||!subjects.every(choices.subjects.contains)){
      return null;
    }
    return SubjectGroupCreationProposal._(choices,code,label,List.unmodifiable(subjects));
  }
}
final class ReviewedSubjectGroupCreation {
  ReviewedSubjectGroupCreation._(this._proposal,this.label,this._epoch);
  SubjectGroupCreationProposal? _proposal;
  final String label;
  final Object _epoch;
  Object? _owner;
  bool _started=false,_laterSeen=false;
  bool get mayCheck=>_proposal!=null&&_owner!=null;
  void forget(){_proposal=null;}
}
({bool identity,int? length}) _groupCreationEnvelope(Headers headers,int max){
  List<String> values(String name)=>headers.map.entries.where((e)=>e.key.toLowerCase()==name)
    .expand((e)=>e.value).toList();
  final cache=values('cache-control').expand((v)=>v.split(','))
    .map((v)=>v.trim().toLowerCase()).toList();
  final age=values('age'),encoding=values('content-encoding'),length=values('content-length');
  final coding=encoding.length==1?encoding.single.trim().toLowerCase():null;
  final advertised=length.length==1?length.single.trim():null;
  if(!_staffFollowupPrivateReceipt(headers)||cache.toSet().length!=cache.length||
      age.length>1||(age.isNotEmpty&&age.single.trim()!='0')||
      encoding.length>1||(coding!=null&&!['identity','gzip'].contains(coding))||
      length.length>1||(advertised!=null&&
        (RegExp(r'^(0|[1-9][0-9]{0,6})$').stringMatch(advertised)!=advertised||
          int.parse(advertised)>max))){
    throw _invalid;
  }
  return (identity:coding==null||coding=='identity',length:advertised==null?null:int.parse(advertised));
}
extension ReviewedSubjectGroupCreationDirectory on SchoolDirectory {
  bool canCreateSubjectGroup(SchoolMembership school,SubjectGroupYear year)=>
    school.canConfigureSubjectGroupOrder&&_session.phase==SessionPhase.signedIn&&
    !_session.protectedReadsSuspended&&year._year._discoveryScope==_academicDiscoveryScope(school);
  void _groupCreationCurrent(SchoolMembership school,SubjectGroupYear year,AccessLease lease,CancelToken cancel){
    if(cancel.isCancelled||!_session.isCurrent(lease))throw _signedOut;
    if(!canCreateSubjectGroup(school,year))throw _forbidden;
  }
  Future<void> _groupCreationLive(SchoolMembership school,SubjectGroupYear year,AccessLease lease,CancelToken cancel)async{
    _groupCreationCurrent(school,year,lease,cancel);
    try{if((await _session.access()).token!=lease.token)throw _signedOut;}
    on NoWorkspaceSession{throw _signedOut;}
    _groupCreationCurrent(school,year,lease,cancel);
  }
  Future<void> _proveGroupCreation(SchoolMembership school,SubjectGroupYear year,AccessLease lease,CancelToken cancel)async{
    await _groupCreationLive(school,year,lease,cancel);
    final members=await _readMemberships(cancel:cancel,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await _groupCreationLive(school,year,lease,cancel);
    final exact=members.where((row)=>row.id==school.id);
    if(members.map((row)=>_comparisonId(row.id)).toSet().length!=members.length||
        exact.length!=1||!exact.single.canConfigureSubjectGroupOrder||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){
      throw _forbidden;
    }
  }
  Future<String> _groupCreationWire(SchoolMembership school,SubjectGroupYear year,AccessLease lease,
      CancelToken cancel,String path,String method,int status,
      {Map<String,Object>? data,int max=16384,void Function()? beforeSend})async{
    ResponseBody? remaining;
    try{
      await _groupCreationLive(school,year,lease,cancel);
      beforeSend?.call();
      final reply=await _dio.request<ResponseBody>(path,data:data,cancelToken:cancel,
        options:Options(method:method,responseType:ResponseType.stream,followRedirects:false,
          receiveDataWhenStatusError:false,validateStatus:(code)=>code==status,
          contentType:data==null?null:Headers.jsonContentType,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;
      await _groupCreationLive(school,year,lease,cancel);
      final envelope=_groupCreationEnvelope(reply.headers,max),body=remaining;
      if(reply.statusCode!=status||body==null)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:max,
        ensureCurrent:()=>_groupCreationCurrent(school,year,lease,cancel),abort:cancel.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length){
        throw _invalid;
      }
      await _groupCreationLive(school,year,lease,cancel);
      return raw;
    }on DioException catch(error){
      await _groupCreationLive(school,year,lease,cancel);
      throw switch(error.response?.statusCode){401=>_signedOut,403||404||409=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{
      final body=remaining;
      if(body!=null){await body.stream.listen((_){}).cancel();}
    }
  }
  List<GroupCatalogSubject> _groupCreationSubjects(List<Object?> rows){
    final ids=<String>{},codes=<String>{};
    return List.unmodifiable(rows.map((item){
      if(item is! Map<String,Object?>||item.length!=3)throw _invalid;
      final id=_comparisonId(item['id']),code=_groupSubjectCode(item);
      if(!ids.add(id)||!codes.add(code))throw _invalid;
      return GroupCatalogSubject._(id,code,_curriculumLabel(item['label'],100));
    }));
  }
  Future<SubjectGroupCreationChoices> subjectGroupCreationChoices(SchoolMembership school,SubjectGroupYear year,
      {required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request)async{
      if(!canCreateSubjectGroup(school,year))throw _forbidden;
      _comparisonId(school.id);_comparisonId(year._year.id);
      final AccessLease lease;
      try{lease=await _session.access();}
      on NoWorkspaceSession{throw _signedOut;}
      await _proveGroupCreation(school,year,lease,request);
      final raw=await _groupCreationWire(school,year,lease,request,
        '/api/v1/schools/${school.id}/academic-years/${year._year.id}/subjects','GET',200,max:192*1024);
      final wire=_StaffCategoryWire(raw);
      final rows=wire._comparisonArray(399,()=>wire._object(3,(key)=>switch(key){
        'id'||'code'||'label'=>wire._string(),_=>throw _invalid,
      }));
      wire._end();
      final subjects=_groupCreationSubjects(rows);
      await _proveGroupCreation(school,year,lease,request);
      return SubjectGroupCreationChoices._(year,lease,subjects);
    });
  Map<String,Object> _groupCreationBody(SubjectGroupCreationProposal proposal,String label)=>
    {'expectedRevision':0,'label':label,'subjectIds':[for(final subject in proposal.subjects)subject._id]};
  // The proposed header is only a private key basis for the existing shared
  // fence, never a stored group or authorization observation.
  int _groupCreationKey(_GroupActionFence fence,SubjectGroupCreationProposal proposal)=>
    fence.key(SubjectGroupHeader._(proposal.choices.year,proposal.code,'',false,1));
  Future<String> _groupCreationReview(SchoolMembership school,SubjectGroupCreationProposal proposal,
      String label,CancelToken cancel)async{
    final year=proposal.choices.year,lease=proposal.choices._lease;
    await _proveGroupCreation(school,year,lease,cancel);
    final raw=await _groupCreationWire(school,year,lease,cancel,
      '${_subjectGroupsPath(school,year)}/${proposal.code}/creation-review','POST',200,
      data:_groupCreationBody(proposal,label));
    final wire=_StaffCategoryWire(raw);
    final fields=wire._object(7,(key)=>switch(key){
      'schoolId'||'yearId'||'code'||'label'||'observation'=>wire._string(),
      'expectedRevision'=>wire._revision(),'subjects'=>_subjectGroupOrderMembers(wire),_=>throw _invalid,
    });
    wire._end();
    final normalized=_field(fields,'label',160),members=fields['subjects'];
    if(fields['schoolId']!=school.id||fields['yearId']!=year._year.id||
        fields['code']!=proposal.code||fields['expectedRevision']!=0||
        fields['observation']!='UNUSED_AT_REVIEW'||normalized.runes.length>80||
        normalized.trim()!=normalized||SubjectGroupHeader._neutralLabel.stringMatch(normalized)!=normalized||
        normalized.toLowerCase().contains('www.')||members is! List<Object?>||
        !_sameGroupOrder(_groupCreationSubjects(members),proposal.subjects)){
      throw _invalid;
    }
    await _proveGroupCreation(school,year,lease,cancel);
    return normalized;
  }
  Future<ReviewedSubjectGroupCreation> reviewSubjectGroupCreation(SchoolMembership school,
      SubjectGroupCreationProposal proposal,{required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request)async{
      if(SubjectGroupCreationProposal.prepare(proposal.choices,proposal.code,proposal.label,proposal.subjects)==null){
        throw _forbidden;
      }
      final fence=_groupActions(),key=_groupCreationKey(fence,proposal),epoch=fence.epoch(key);
      if(epoch==null||fence.pending.containsKey(key))throw _forbidden;
      final label=await _groupCreationReview(school,proposal,proposal.label,request);
      if(!identical(fence,_groupActions())||!identical(fence.epoch(key),epoch)||fence.pending.containsKey(key)){
        throw _forbidden;
      }
      return ReviewedSubjectGroupCreation._(proposal,label,epoch);
    });
  bool canConfirmSubjectGroupCreation(SchoolMembership school,ReviewedSubjectGroupCreation review){
    final proposal=review._proposal;
    if(proposal==null||review._started||!_session.isCurrent(proposal.choices._lease)||
        !canCreateSubjectGroup(school,proposal.choices.year)){
      return false;
    }
    final fence=_groupActions(),key=_groupCreationKey(fence,proposal);
    return !fence.pending.containsKey(key)&&identical(fence.epoch(key),review._epoch);
  }
  Future<bool> _groupCreationMatches(SchoolMembership school,SubjectGroupCreationProposal proposal,ReviewedSubjectGroupCreation review,CancelToken cancel)async{
    final year=proposal.choices.year,lease=proposal.choices._lease;
    await _proveGroupCreation(school,year,lease,cancel);
    final raw=await _groupCreationWire(school,year,lease,cancel,
      '${_subjectGroupsPath(school,year)}/${proposal.code}','GET',200);
    final fields=_subjectGroupOrderWire(raw,detail:true);
    final header=SubjectGroupHeader._parse(year,fields,detail:true);
    final detail=_parseSubjectGroupDetail(year,header,fields);
    await _proveGroupCreation(school,year,lease,cancel);
    if(header.code==proposal.code&&header.revision>1)review._laterSeen=true;
    return !review._laterSeen&&header.code==proposal.code&&header.label==review.label&&!header.retired&&header.revision==1&&
      _sameGroupOrder(detail.subjects,proposal.subjects);
  }
  Future<SubjectGroupCreationOutcome> confirmSubjectGroupCreation(SchoolMembership school,
      ReviewedSubjectGroupCreation review,{required CancelToken cancel})async{
    final proposal=review._proposal;
    if(proposal==null||!canConfirmSubjectGroupCreation(school,review))return SubjectGroupCreationOutcome.notSent;
    review._started=true;
    final fence=_groupActions(),key=_groupCreationKey(fence,proposal),year=proposal.choices.year,lease=proposal.choices._lease;
    try{
      return await _withStaffFollowupTransport(cancel,(request)async{
        final normalized=await _groupCreationReview(school,proposal,review.label,request);
        if(normalized!=review.label||!identical(review._proposal,proposal)||!identical(fence,_groupActions())){
          return SubjectGroupCreationOutcome.notSent;
        }
        final raw=await _groupCreationWire(school,year,lease,request,
          '${_subjectGroupsPath(school,year)}/${proposal.code}','PUT',201,
          data:_groupCreationBody(proposal,review.label),max:2048,beforeSend:(){
            if(!identical(review._proposal,proposal)||!identical(fence,_groupActions()))throw _forbidden;
            final owner=fence.claim(key,review._epoch);
            if(owner==null)throw _forbidden;
            review._owner=owner;
          });
        final header=SubjectGroupHeader._parse(year,_subjectGroupOrderWire(raw,detail:false),detail:false);
        if(header.code!=proposal.code||header.label!=review.label||header.retired||header.revision!=1||
            !(await _groupCreationMatches(school,proposal,review,request))||
            !identical(review._proposal,proposal)||!identical(fence,_groupActions())){
          throw _invalid;
        }
        fence.finish(key,review._owner);
        return SubjectGroupCreationOutcome.recorded;
      });
    }catch(_){return review._owner==null?SubjectGroupCreationOutcome.notSent:SubjectGroupCreationOutcome.uncertain;}
  }
  Future<SubjectGroupCreationOutcome> checkSubjectGroupCreation(SchoolMembership school,
      ReviewedSubjectGroupCreation review,{required CancelToken cancel})async{
    final proposal=review._proposal,owner=review._owner;
    if(proposal==null||owner==null)return SubjectGroupCreationOutcome.uncertain;
    final fence=_groupActions(),key=_groupCreationKey(fence,proposal);
    if(!identical(fence.pending[key],owner))return SubjectGroupCreationOutcome.uncertain;
    try{
      final matches=await _withStaffFollowupTransport(cancel,
        (request)=>_groupCreationMatches(school,proposal,review,request));
      if(!matches||!identical(review._proposal,proposal)||!identical(fence,_groupActions())){
        return SubjectGroupCreationOutcome.uncertain;
      }
      fence.finish(key,owner);
      return SubjectGroupCreationOutcome.observed;
    }catch(_){return SubjectGroupCreationOutcome.uncertain;}
  }
}
