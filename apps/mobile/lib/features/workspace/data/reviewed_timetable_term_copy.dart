part of 'school_directory.dart';

typedef _TimetableCopyPeriod=({String id,String subjectId,String subjectCode,String subjectLabel,int weekday,
  String startsAt,String endsAt,String? room});
typedef _TimetableCopyTermSnapshot=({String id,String label,DateTime startsOn,DateTime endsOn});
typedef _TimetableCopySnapshot=({_TimetableCopyTermSnapshot source,_TimetableCopyTermSnapshot target,
  List<_TimetableCopyPeriod> periods,String fingerprint,bool alreadyRecorded,bool targetContainsOtherPeriods});

_TimetableCopyTermSnapshot _timetableCopyTermWire(_StaffCategoryWire wire){
  final row=wire._object(4,(key)=>switch(key){
    'id'||'label'||'startsOn'||'endsOn'=>wire._string(),_=>throw _invalid,
  });
  final start=_date(row,'startsOn'),end=_date(row,'endsOn');
  if(end.isBefore(start))throw _invalid;
  return (id:_comparisonId(row['id']),label:_managedTimetableText(row['label'],100),startsOn:start,endsOn:end);
}

_TimetableCopyPeriod _timetableCopyPeriodWire(_StaffCategoryWire wire){
  final row=wire._object(8,(key)=>switch(key){
    'id'||'subjectId'||'subjectCode'||'subjectLabel'||'startsAt'||'endsAt'=>wire._string(),
    'weekday'=>wire._revision(),'room'=>(value:wire._comparisonNullableString()),_=>throw _invalid,
  });
  final code=_managedTimetableText(row['subjectCode'],24),label=_managedTimetableText(row['subjectLabel'],100);
  final day=row['weekday'] as int,start=_clock(row,'startsAt'),end=_clock(row,'endsAt');
  final room=(row['room'] as ({String? value})).value;
  if(!_subjectCode.hasMatch(code)||day<1||day>7||start.compareTo(end)>=0)throw _invalid;
  return (id:_comparisonId(row['id']),subjectId:_comparisonId(row['subjectId']),subjectCode:code,subjectLabel:label,
    weekday:day,startsAt:start,endsAt:end,room:room==null?null:_managedTimetableText(room,100));
}

bool _sameTimetableCopyTerm(_TimetableCopyTermSnapshot row,ManagedTimetableTerm selected)=>
  row.id==selected._id&&row.label==selected.label&&row.startsOn==selected.startsOn&&row.endsOn==selected.endsOn;

_TimetableCopySnapshot _parseTimetableCopyReview(String raw,ManagedTimetableTerm source,ManagedTimetableTerm target){
  final wire=_StaffCategoryWire(raw);
  final row=wire._object(6,(key)=>switch(key){
    'source'||'target'=>_timetableCopyTermWire(wire),
    'sourcePeriods'=>wire._comparisonArray(50,()=>_timetableCopyPeriodWire(wire)),
    'fingerprint'=>wire._string(),'alreadyRecorded'||'targetContainsOtherPeriods'=>wire._boolean(),
    _=>throw _invalid,
  });
  wire._end();
  final from=row['source'] as _TimetableCopyTermSnapshot,to=row['target'] as _TimetableCopyTermSnapshot;
  final periods=row['sourcePeriods'] as List<_TimetableCopyPeriod>,fingerprint=row['fingerprint'] as String;
  final recorded=row['alreadyRecorded'] as bool,other=row['targetContainsOtherPeriods'] as bool;
  if(!_sameTimetableCopyTerm(from,source)||!_sameTimetableCopyTerm(to,target)||from.id==to.id||
      periods.isEmpty||RegExp(r'^[0-9a-f]{64}$').stringMatch(fingerprint)!=fingerprint||(!recorded&&other)){
    throw _invalid;
  }
  final ids=<String>{},subjects=<({String id,String code,String label})>[];
  String? previous;
  for(final p in periods){
    final key='${p.weekday}|${p.startsAt}|${p.id}',prior=previous;
    if(!ids.add(p.id)||(prior!=null&&key.compareTo(prior)<=0)||
        (p.weekday+7-source.startsOn.weekday)%7>source.endsOn.difference(source.startsOn).inDays){
      throw _invalid;
    }
    previous=key;subjects.add((id:p.subjectId,code:p.subjectCode,label:p.subjectLabel));
  }
  if(!timetableSubjectIdentityIsCoherent(subjects))throw _invalid;
  // The fingerprint commits to native hidden bindings. Treat it as an
  // opaque exact proof; do not infer teacher identity or target eligibility.
  return (source:from,target:to,periods:List.unmodifiable(periods),fingerprint:fingerprint,
    alreadyRecorded:recorded,targetContainsOtherPeriods:other);
}

final class ReviewedTimetableTermCopy {
  ReviewedTimetableTermCopy._(this._directory,this._school,this._source,this._target,this._lease,this._basis);
  final SchoolDirectory _directory;
  final SchoolMembership _school;
  final ManagedTimetableTerm _source,_target;
  final AccessLease _lease;
  _TimetableCopySnapshot? _basis;
  void Function()? _unregister;
  String? get sourceLabel=>_basis?.source.label;
  String? get targetLabel=>_basis?.target.label;
  String? get fingerprint=>_basis?.fingerprint;
  bool? get alreadyRecorded=>_basis?.alreadyRecorded;
  bool? get targetContainsOtherPeriods=>_basis?.targetContainsOtherPeriods;
  List<ManagedTimetablePeriod> get sourcePeriods=>List.unmodifiable(_basis?.periods.map((p)=>(
    subjectCode:p.subjectCode,subjectLabel:p.subjectLabel,weekday:p.weekday,startsAt:p.startsAt,endsAt:p.endsAt,room:p.room,
  ))??const <ManagedTimetablePeriod>[]);
  void forget(){_unregister?.call();_unregister=null;_basis=null;}
}

extension ReviewedTimetableTermCopyDirectory on SchoolDirectory {
  Future<List<ManagedTimetableTerm>> timetableCopyTargets(SchoolMembership school,
      ManagedTimetableTerm source,{required CancelToken cancel})async{
    final year=source._year,course=source._course;
    final AccessLease lease;
    try{lease=await _session.access();}on NoWorkspaceSession{throw _signedOut;}
    void current(){
      if(cancel.isCancelled||!_session.isCurrentBearer(lease)||!school.canReadManagedTimetable||
          year._discoveryScope!=_academicDiscoveryScope(school)||year._schoolId!=school.id||
          !_matchesClass(school,year,course)||!identical(course._selectedYear,year)){
        throw _forbidden;
      }
    }
    Future<void> prove()async{
      current();
      final members=await _readMemberships(cancel:cancel,retryUnauthorized:false,requireCompleteResponse:true,exactPrivateJson:true);
      current();
      final exact=members.where((m)=>m.id==school.id);
      if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||exact.length!=1||
          !exact.single.canReadManagedTimetable||exact.single.slug.value!=school.slug.value||
          exact.single.displayName!=school.displayName){
        throw _forbidden;
      }
    }
    await prove();
    final terms=await managedTimetableTerms(school,year,course,cancel:cancel);
    await prove();
    final known=terms.where((term)=>term._id==source._id);
    if(known.length!=1||known.single.label!=source.label||
        known.single.startsOn!=source.startsOn||known.single.endsOn!=source.endsOn){
      throw _forbidden;
    }
    return List.unmodifiable(terms.where((term)=>canReviewTimetableTermCopy(school,source,term)));
  }

  bool canReviewTimetableTermCopy(SchoolMembership school,ManagedTimetableTerm source,ManagedTimetableTerm target){
    final year=source._year,course=source._course;
    return school.canReadManagedTimetable&&source._id!=target._id&&
      identical(year,target._year)&&identical(course,target._course)&&
      year._discoveryScope==_academicDiscoveryScope(school)&&year._schoolId==school.id&&
      _matchesClass(school,year,course)&&identical(course._selectedYear,year)&&
      _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended;
  }
  bool isCurrentTimetableTermCopy(SchoolMembership school,ManagedTimetableTerm source,ManagedTimetableTerm target,
      ReviewedTimetableTermCopy review)=>identical(review._directory,this)&&identical(review._school,school)&&
    identical(review._source,source)&&identical(review._target,target)&&_session.isCurrentBearer(review._lease)&&review._basis!=null;

  Future<ReviewedTimetableTermCopy> reviewTimetableTermCopy(SchoolMembership school,
      ManagedTimetableTerm source,ManagedTimetableTerm target,{required CancelToken cancel})async{
    if(!canReviewTimetableTermCopy(school,source,target))throw _forbidden;
    final AccessLease lease;
    try{lease=await _session.access();}on NoWorkspaceSession{throw _signedOut;}
    final reviewed=await _withStaffFollowupTransport(cancel,(request)async{
      final reader=_TimetableCopyReader(this,school,source,target,lease,request);
      final snapshot=await reader.read();
      return ReviewedTimetableTermCopy._(this,school,source,target,lease,snapshot);
    });
    try{
      reviewed._unregister=_session.registerAccessCleanup(lease,reviewed.forget);
      if(!isCurrentTimetableTermCopy(school,source,target,reviewed)){
        reviewed.forget();throw _forbidden;
      }
      return reviewed;
    }on NoWorkspaceSession{reviewed.forget();throw _signedOut;}
  }
}

final class _TimetableCopyReader{
  _TimetableCopyReader(this.directory,this.school,this.source,this.target,this.lease,this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final ManagedTimetableTerm source,target;
  final AccessLease lease;
  final CancelToken request;
  String get path=>'/api/v1/schools/${school.id}/academic-years/${source._year.id}/classes/${source._course.id}/terms/${target._id}/timetable-copy';
  void current(){
    if(request.isCancelled||!directory._session.isCurrentBearer(lease)||
        !directory.canReviewTimetableTermCopy(school,source,target)){
      throw _forbidden;
    }
    for(final id in [school.id,source._year.id,source._course.id,source._id,target._id]){_comparisonId(id);}
  }
  Future<void> proveMembership()async{
    current();
    final members=await directory._readMemberships(cancel:request,retryUnauthorized:false,requireCompleteResponse:true,exactPrivateJson:true);
    current();
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||exact.length!=1||
        !exact.single.canReadManagedTimetable||exact.single.slug.value!=school.slug.value||
        exact.single.displayName!=school.displayName){
      throw _forbidden;
    }
  }
  Future<void> prove()async{
    await proveMembership();
    final terms=await directory.managedTimetableTerms(school,source._year,source._course,cancel:request);
    current();
    for(final selected in [source,target]){
      final found=terms.where((term)=>term._id==selected._id);
      if(found.length!=1||found.single.label!=selected.label||
          found.single.startsOn!=selected.startsOn||found.single.endsOn!=selected.endsOn){
        throw _forbidden;
      }
    }
    await proveMembership();
  }
  Future<_TimetableCopySnapshot> read()async{
    await prove();
    const bound=128*1024;
    ResponseBody? remaining;
    final String raw;
    try{
      current();
      final reply=await directory._dio.get<ResponseBody>(path,queryParameters:{'sourceTerm':source._id},
        cancelToken:request,options:Options(responseType:ResponseType.stream,followRedirects:false,
          receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;current();
      final envelope=_reportAuthorEnvelope(reply.headers,bound,false),stream=remaining;
      if(stream==null)throw _invalid;
      remaining=null;
      raw=await readBoundedUtf8Body(stream.stream,maxBytes:bound,ensureCurrent:current,abort:request.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      current();
    }on DioException catch(error){
      current();throw switch(error.response?.statusCode){401=>_signedOut,403||404||409=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{final body=remaining;if(body!=null){await body.stream.listen((_){}).cancel();}}
    final snapshot=_parseTimetableCopyReview(raw,source,target);
    await prove();current();
    return snapshot;
  }
}
