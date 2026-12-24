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
  ReviewedTimetableTermCopy._(this._directory,this._school,this._source,this._target,this._lease,this._fence,this._key,this._epoch,this._basis);
  final SchoolDirectory _directory;
  final SchoolMembership _school;
  final ManagedTimetableTerm _source,_target;
  final AccessLease _lease;
  final _LessonDraftFences _fence;
  final int _key,_epoch;
  _TimetableCopySnapshot? _basis;
  bool _attempted=false,_busy=false,_contradiction=false,_completed=false;
  bool? _observedOther,_receiptOther;
  bool get mayConfirm=>_basis!=null&&!_basis!.alreadyRecorded&&!_basis!.targetContainsOtherPeriods&&
    !_attempted&&!_busy&&!_completed&&!_contradiction&&_fence.mayReview(_key)&&_fence.epoch(_key)==_epoch;
  bool get mayCheck=>_basis!=null&&_attempted&&!_busy&&!_contradiction&&!_completed;
  bool? get observedOtherPeriods=>_observedOther;
  void Function()? _unregister;
  String? get sourceLabel=>_basis?.source.label;
  String? get targetLabel=>_basis?.target.label;
  String? get fingerprint=>_basis?.fingerprint;
  bool? get alreadyRecorded=>_basis?.alreadyRecorded;
  bool? get targetContainsOtherPeriods=>_basis?.targetContainsOtherPeriods;
  List<ManagedTimetablePeriod> get sourcePeriods=>List.unmodifiable(_basis?.periods.map((p)=>(
    subjectCode:p.subjectCode,subjectLabel:p.subjectLabel,weekday:p.weekday,startsAt:p.startsAt,endsAt:p.endsAt,room:p.room,
  ))??const <ManagedTimetablePeriod>[]);
  void forget(){_unregister?.call();_unregister=null;_basis=null;_observedOther=null;_receiptOther=null;}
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
      final fence=_timetableCopyFence(),key=fence.key(reader.path),epoch=fence.epoch(key);
      final snapshot=await reader.read();
      if(!identical(fence,_timetableCopyFence())||fence.epoch(key)!=epoch)throw _forbidden;
      return ReviewedTimetableTermCopy._(this,school,source,target,lease,fence,key,epoch,snapshot);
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

enum TimetableCopyOutcome {notSent,uncertain,recorded,observed}
final _timetableCopyFences=Expando<_LessonDraftFences>();

bool _sameTimetableCopyBasis(_TimetableCopySnapshot a,_TimetableCopySnapshot b)=>
  a.source==b.source&&a.target==b.target&&a.fingerprint==b.fingerprint&&
  a.periods.length==b.periods.length&&List.generate(a.periods.length,(i)=>a.periods[i]==b.periods[i]).every((match)=>match);

// Exact native/web deterministic target UUIDv8; this is a receipt
// comparison only. Never send an invented ID to the native writer.
String _copyRecordedPeriodId(String fingerprint,String sourceId){
  final bytes=sha256.convert(ascii.encode('eduverse-timetable-term-copy-id-v1:$fingerprint:$sourceId')).bytes.take(16).toList();
  bytes[6]=(bytes[6]&0x0f)|0x80;bytes[8]=(bytes[8]&0x3f)|0x80;
  final hex=bytes.map((b)=>b.toRadixString(16).padLeft(2,'0')).join();
  return '${hex.substring(0,8)}-${hex.substring(8,12)}-${hex.substring(12,16)}-${hex.substring(16,20)}-${hex.substring(20)}';
}

bool _checkTimetableCopyReceipt(String raw,int status,_TimetableCopySnapshot basis){
  final wire=_StaffCategoryWire(raw);
  final row=wire._object(4,(key)=>switch(key){
    'sourceTermId'||'targetTermId'=>wire._string(),
    'recordedPeriods'=>wire._comparisonArray(50,()=>_timetableCopyPeriodWire(wire)),
    'targetContainsOtherPeriods'=>wire._boolean(),_=>throw _invalid,
  });
  wire._end();
  final recorded=row['recordedPeriods'] as List<_TimetableCopyPeriod>,other=row['targetContainsOtherPeriods'] as bool;
  if((status!=200&&status!=201)||_comparisonId(row['sourceTermId'])!=basis.source.id||
      _comparisonId(row['targetTermId'])!=basis.target.id||recorded.length!=basis.periods.length||recorded.map((p)=>p.id).toSet().length!=recorded.length||
      (status==201&&other)){
    throw _invalid;
  }
  for(var i=0;i<recorded.length;i++){
    final p=basis.periods[i];
    final expected=(id:_copyRecordedPeriodId(basis.fingerprint,p.id),subjectId:p.subjectId,subjectCode:p.subjectCode,
      subjectLabel:p.subjectLabel,weekday:p.weekday,startsAt:p.startsAt,endsAt:p.endsAt,room:p.room);
    if(recorded[i]!=expected)throw _invalid;
  }
  return other;
}

extension ReviewedTimetableCopyMutation on SchoolDirectory {
  _LessonDraftFences _timetableCopyFence(){
    var fence=_timetableCopyFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_LessonDraftFences(_session.generation);_timetableCopyFences[this]=fence;
    }
    return fence;
  }
  bool _timetableCopyCurrent(ReviewedTimetableTermCopy review)=>
    isCurrentTimetableTermCopy(review._school,review._source,review._target,review)&&
    identical(review._fence,_timetableCopyFence());

  Future<TimetableCopyOutcome> confirmTimetableTermCopy(SchoolMembership school,ManagedTimetableTerm source,
      ManagedTimetableTerm target,ReviewedTimetableTermCopy review,{required bool confirmed,required CancelToken cancel})async{
    final basis=review._basis;
    if(!confirmed||basis==null||!review.mayConfirm||!_timetableCopyCurrent(review)||
        !identical(school,review._school)||!identical(source,review._source)||!identical(target,review._target)){
      return TimetableCopyOutcome.notSent;
    }
    review._busy=true;
    try{
      final outcome=await _withStaffFollowupTransport(cancel,(request)async{
        final reader=_TimetableCopyReader(this,school,source,target,review._lease,request);
        final before=await reader.read();
        if(!_sameTimetableCopyBasis(basis,before)||review._key!=review._fence.key(reader.path)){
          return TimetableCopyOutcome.notSent;
        }
        if(before.alreadyRecorded){
          review._observedOther=before.targetContainsOtherPeriods;
          return TimetableCopyOutcome.observed;
        }
        if(before.targetContainsOtherPeriods)return TimetableCopyOutcome.notSent;
        await reader.prove();
        int? receiptStatus;
        bool? receiptOther;
        try{
          final response=await _postTimetableCopy(reader,basis,review,(){
            reader.current();
            if(!_timetableCopyCurrent(review)||!identical(review._basis,basis)||review._attempted||
                !review._fence.reserve(review._key,review._epoch)){
              throw _forbidden;
            }
            review._attempted=true;
          });
          receiptStatus=response.status;
          try{
            receiptOther=_checkTimetableCopyReceipt(response.raw,response.status,basis);
            review._receiptOther=receiptOther;
          }
          catch(_){review._contradiction=true;throw _invalid;}
        }catch(_){
          if(!review._attempted)return TimetableCopyOutcome.notSent;
          if(review._contradiction)return TimetableCopyOutcome.uncertain;
        }
        final observed=await _observeTimetableCopy(reader,review,basis,receiptOther:receiptOther);
        if(!observed)return TimetableCopyOutcome.uncertain;
        return receiptStatus==201?TimetableCopyOutcome.recorded:TimetableCopyOutcome.observed;
      });
      if((outcome==TimetableCopyOutcome.recorded||outcome==TimetableCopyOutcome.observed)&&
          _timetableCopyCurrent(review)&&identical(review._basis,basis)&&!review._contradiction){
        review._completed=true;
        if(outcome==TimetableCopyOutcome.recorded){review._fence.recorded(review._key,review._epoch);}
        return outcome;
      }
      if(outcome==TimetableCopyOutcome.recorded||outcome==TimetableCopyOutcome.observed){
        return TimetableCopyOutcome.uncertain;
      }
      return review._attempted?TimetableCopyOutcome.uncertain:outcome;
    }catch(_){return review._attempted?TimetableCopyOutcome.uncertain:TimetableCopyOutcome.notSent;}
    finally{review._busy=false;}
  }
  Future<TimetableCopyOutcome> checkTimetableTermCopy(SchoolMembership school,ManagedTimetableTerm source,
      ManagedTimetableTerm target,ReviewedTimetableTermCopy review,{required CancelToken cancel})async{
    final basis=review._basis;
    if(basis==null||!review.mayCheck||!_timetableCopyCurrent(review)||
        !identical(school,review._school)||!identical(source,review._source)||!identical(target,review._target)){
      return TimetableCopyOutcome.uncertain;
    }
    review._busy=true;
    try{
      final match=await _withStaffFollowupTransport(cancel,(request)=>
        _observeTimetableCopy(_TimetableCopyReader(this,school,source,target,review._lease,request),review,basis));
      if(match&&_timetableCopyCurrent(review)&&identical(review._basis,basis)&&!review._contradiction){
        review._completed=true;return TimetableCopyOutcome.observed;
      }
      return TimetableCopyOutcome.uncertain;
    }catch(_){return TimetableCopyOutcome.uncertain;}
    finally{review._busy=false;}
  }
}

Future<bool> _observeTimetableCopy(_TimetableCopyReader reader,ReviewedTimetableTermCopy review,
    _TimetableCopySnapshot basis,{bool? receiptOther})async{
  try{
    final now=await reader.read();
    if(!_sameTimetableCopyBasis(basis,now)||((receiptOther==true||review._receiptOther==true)&&!now.targetContainsOtherPeriods)){
      review._contradiction=true;
    }
    if(review._contradiction||!now.alreadyRecorded||!identical(review._basis,basis))return false;
    review._observedOther=now.targetContainsOtherPeriods;return true;
  }on DirectoryFailure catch(error){
    if(error.kind==DirectoryFailureKind.invalidResponse){review._contradiction=true;}
    return false;
  }
}

Future<({int status,String raw})> _postTimetableCopy(_TimetableCopyReader reader,_TimetableCopySnapshot basis,
    ReviewedTimetableTermCopy review,void Function() beforeSend)async{
  const bound=128*1024;
  ResponseBody? remaining;
  bool accepted=false;
  try{
    reader.current();beforeSend();
    final reply=await reader.directory._dio.post<ResponseBody>(reader.path,
      data:{'sourceTermId':basis.source.id,'periodIds':basis.periods.map((p)=>p.id).toList(),
        'expectedFingerprint':basis.fingerprint},
      cancelToken:reader.request,options:Options(responseType:ResponseType.stream,contentType:Headers.jsonContentType,
        followRedirects:false,receiveDataWhenStatusError:false,validateStatus:(code)=>code==200||code==201,
        headers:{'Authorization':'Bearer ${reader.lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
    accepted=true;remaining=reply.data;reader.current();
    final envelope=_reportAuthorEnvelope(reply.headers,bound,false),stream=remaining;
    if(stream==null)throw _invalid;
    remaining=null;
    final raw=await readBoundedUtf8Body(stream.stream,maxBytes:bound,ensureCurrent:reader.current,abort:reader.request.cancel);
    if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
    reader.current();
    return (status:reply.statusCode!,raw:raw);
  }on DioException catch(error){
    final status=error.response?.statusCode;
    if(review._attempted&&status!=null&&status<500){review._contradiction=true;}
    reader.current();
    throw switch(status){401=>_signedOut,403||404||409=>_forbidden,_=>_unavailable};
  }catch(_){
    if(accepted)review._contradiction=true;
    rethrow;
  }finally{final body=remaining;if(body!=null){await body.stream.listen((_){}).cancel();}}
}
