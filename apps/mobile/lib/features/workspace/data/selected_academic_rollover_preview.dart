part of 'school_directory.dart';

/// An immutable, exact first-page roster already authorized for the selected
/// source class. No pasted IDs, discovery of other classes or implicit picks.
final class SelectedRolloverLearner {
  const SelectedRolloverLearner._(this._id,this.number,this.label);
  final String _id;
  final String number,label;
  bool _same(SelectedRolloverLearner other)=>
      _id==other._id&&number==other.number&&label==other.label;
}
final class SelectedRolloverRoster {
  const SelectedRolloverRoster._(this._selection,this._scope,this._bearer,this.learners);
  final RolloverSelection _selection;
  final _RolloverScope _scope;
  final String _bearer;
  final List<SelectedRolloverLearner> learners;
}
typedef SelectedRolloverReasonRow=({String number,String label,RecordedLearnerRolloverReason reason});
final class SelectedRolloverObservation {
  const SelectedRolloverObservation._(this.schoolDay,this.targetIsNextYear,this.rows);
  final DateTime schoolDay;
  final bool targetIsNextYear;
  final List<SelectedRolloverReasonRow> rows;
}
const _selectedRolloverReasons=<String,RecordedLearnerRolloverReason>{
  'READY_NEW_PLACEMENT':RecordedLearnerRolloverReason.sourcePlacementOnly,
  'READY_EXISTING_TARGET_PLACEMENT':RecordedLearnerRolloverReason.exactTargetPlacement,
  'ALREADY_PROMOTED':RecordedLearnerRolloverReason.exactPromotion,
  'OTHER_PROMOTION':RecordedLearnerRolloverReason.otherPromotion,
  'TARGET_CLASS_CONFLICT':RecordedLearnerRolloverReason.otherPlacement,
  'TARGET_NOT_NEXT_YEAR':RecordedLearnerRolloverReason.notNextYear,
};
const _selectedRolloverCountKeys=<String,String>{
  'READY_NEW_PLACEMENT':'readyNewPlacement',
  'READY_EXISTING_TARGET_PLACEMENT':'readyExistingTargetPlacement',
  'ALREADY_PROMOTED':'alreadyPromoted',
  'OTHER_PROMOTION':'otherPromotion',
  'TARGET_CLASS_CONFLICT':'targetClassConflict',
  'TARGET_NOT_NEXT_YEAR':'targetNotNextYear',
};
extension SelectedRolloverDirectory on SchoolDirectory {
  Future<SelectedRolloverRoster> selectedRolloverRoster(
      SchoolMembership school,RolloverSelection selection,{required CancelToken cancel})=>
    _selectedRolloverRun(school,selection,cancel,(reader)async{
      await reader.proveCatalogue();
      final roster=await reader.roster();
      await reader.proveMembership();
      await reader.live();
      return SelectedRolloverRoster._(selection,reader.scope,reader.bearer,roster);
    });

  Future<SelectedRolloverObservation> selectedRolloverPreview(
      SchoolMembership school,SelectedRolloverRoster roster,List<SelectedRolloverLearner> selected,
      {required CancelToken cancel})async{
    final picked=List<SelectedRolloverLearner>.unmodifiable(selected);
    if(picked.isEmpty||picked.length>50||picked.toSet().length!=picked.length||
        picked.any((row)=>!roster.learners.contains(row))) {
      throw _forbidden;
    }
    return _selectedRolloverRun(school,roster._selection,cancel,(reader)async{
      if(roster._scope!=reader.scope||roster._bearer!=reader.bearer)throw _forbidden;
      final ids=picked.map((row)=>row._id).toList()..sort();
      if(ids.toSet().length!=ids.length)throw _invalid;
      Future<void> prove()async{
        await reader.proveCatalogue();
        final fresh=await reader.roster();
        for(final row in picked){
          if(!fresh.any(row._same))throw _forbidden;
        }
        await reader.proveMembership();
      }
      await prove();
      final raw=await reader.read('${reader.sourcePath}/rollover-preview/selected',16384,
        body:{'targetYearId':reader.targetYear,'targetClassId':reader.targetClass,'studentIds':ids});
      final wire=_StaffCategoryWire(raw);
      final result=wire._object(10,(key)=>switch(key){
        'schoolId'||'sourceYearId'||'sourceClassId'||'targetYearId'||'targetClassId'||'schoolDay'||'policy'=>wire._string(),
        'targetIsNextYear'=>wire._boolean(),
        'rows'=>wire._comparisonArray(50,()=>wire._object(2,(key)=>switch(key){
          'studentId'||'reason'=>wire._string(),_=>throw _invalid,
        })),
        'counts'=>wire._object(7,(key){
          if(key!='total'&&!_selectedRolloverCountKeys.containsValue(key))throw _invalid;
          return wire._revision();
        }),
        _=>throw _invalid,
      });
      wire._end();
      final next=result['targetIsNextYear'] as bool;
      if(result['schoolId']!=school.id||result['sourceYearId']!=reader.sourceYear||
          result['sourceClassId']!=reader.sourceClass||result['targetYearId']!=reader.targetYear||
          result['targetClassId']!=reader.targetClass||result['policy']!='manual-next-year-v1'||
          (next&&!roster._selection.target.year.startsOn.isAfter(roster._selection.source.year.endsOn))) {
        throw _invalid;
      }
      final schoolDay=_date(result,'schoolDay');
      final rows=result['rows'] as List<Map<String,Object?>>;
      final counts=result['counts'] as Map<String,Object?>;
      final observation=RolloverCohortCounts._parse(counts,next);
      if(rows.length!=ids.length||observation.total!=ids.length)throw _invalid;
      final byId=<String,RecordedLearnerRolloverReason>{};
      final observed={for(final key in _selectedRolloverCountKeys.keys)key:0};
      for(var i=0;i<rows.length;i++){
        final row=rows[i],id=_comparisonId(rows[i]['studentId']);
        final value=row['reason'],reason=_selectedRolloverReasons[value];
        if(id!=ids[i]||reason==null)throw _invalid;
        byId[id]=reason;
        final code=value as String;
        observed[code]=observed[code]!+1;
      }
      for(final entry in _selectedRolloverCountKeys.entries){
        if(counts[entry.value]!=observed[entry.key])throw _invalid;
      }
      await prove();
      await reader.live();
      return SelectedRolloverObservation._(schoolDay,next,List.unmodifiable([
        for(final row in picked)(number:row.number,label:row.label,reason:byId[row._id]!),
      ]));
    });
  }

  Future<T> _selectedRolloverRun<T>(SchoolMembership school,RolloverSelection selection,
      CancelToken cancel,Future<T> Function(_SelectedRolloverRead) action)async{
    final scope=_rolloverScope(school);
    if(!school.canPreviewAcademicRollover||selection.source.year._scope!=scope||
        selection.target.year._scope!=scope||RolloverSelection.review(selection.source,selection.target)==null){
      throw _forbidden;
    }
    return _boundedStaffQuizStatus(cancel,(request)async{
      final AccessLease lease;
      try{
        lease=await _session.access();
      }on NoWorkspaceSession{
        throw _signedOut;
      }
      final reader=_SelectedRolloverRead(this,school,selection,scope,cancel,request,lease);
      await reader.live();
      return action(reader);
    });
  }
}
final class _SelectedRolloverRead {
  _SelectedRolloverRead(this.directory,this.school,this.selection,this.scope,this.lifetime,this.request,this.lease);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final RolloverSelection selection;
  final _RolloverScope scope;
  final CancelToken lifetime,request;
  final AccessLease lease;
  String get bearer=>sha256.convert(utf8.encode(lease.token)).toString();
  String get base=>'/api/v1/schools/${_comparisonId(school.id)}';
  String get sourceYear=>_comparisonId(selection.source.year._year.id);
  String get targetYear=>_comparisonId(selection.target.year._year.id);
  String get sourceClass=>_comparisonId(selection.source._course.id);
  String get targetClass=>_comparisonId(selection.target._course.id);
  String get sourcePath=>'$base/academic-years/$sourceYear/classes/$sourceClass';

  void current(){
    if(lifetime.isCancelled||request.isCancelled||!directory._session.isCurrent(lease))throw _signedOut;
    if(!school.canPreviewAcademicRollover||scope!=directory._rolloverScope(school))throw _forbidden;
  }
  Future<void> live()async{
    current();
    try{
      if((await directory._session.access()).token!=lease.token)throw _signedOut;
    }on NoWorkspaceSession{
      throw _signedOut;
    }
    current();
  }
  Future<String> read(String path,int bound,{Map<String,Object?>? query,Map<String,Object?>? body})async{
    ResponseBody? unconsumed;
    try{
      await live();
      final reply=await directory._dio.request<ResponseBody>(path,data:body,queryParameters:query,
        options:Options(method:body==null?'GET':'POST',responseType:ResponseType.stream,
          followRedirects:false,receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
          contentType:body==null?null:Headers.jsonContentType,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}),
        cancelToken:request);
      unconsumed=reply.data;
      await live();
      final response=unconsumed,envelope=_selectedRolloverEnvelope(reply.headers,bound);
      if(response==null)throw _invalid;
      unconsumed=null;
      final raw=await readBoundedUtf8Body(response.stream,maxBytes:bound,
        ensureCurrent:current,abort:request.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      await live();
      return raw;
    }on DioException catch(error){
      await live();
      throw switch(error.response?.statusCode){
        401=>_signedOut,403||404=>_forbidden,409=>RolloverPreviewIssue.changedSelection,_=>_unavailable,
      };
    }on FormatException{
      throw _invalid;
    }finally{
      final remaining=unconsumed;
      if(remaining!=null)await remaining.stream.listen((_){}).cancel();
    }
  }

  Future<void> proveMembership()async{
    await live();
    final rows=await directory._readMemberships(cancel:request,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await live();
    final ids=rows.map((row)=>_comparisonId(row.id)).toSet(),exact=rows.where((row)=>row.id==school.id);
    if(ids.length!=rows.length||exact.length!=1||!exact.single.canPreviewAcademicRollover||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){
      throw _forbidden;
    }
    final wire=_StaffCategoryWire(await read('$base/academic-rollover/capabilities',1024));
    final row=wire._object(1,(key)=>key=='enabled'?wire._boolean():throw _invalid);
    wire._end();
    if(row['enabled']!=true)throw _forbidden;
    await live();
  }
  Future<void> proveCatalogue()async{
    await proveMembership();
    final years=_privateRolloverCatalogueRows(await read('$base/academic-years',256*1024),
      200,{'id','label','startsOn','endsOn'}).map((row)=>AcademicYear._parse(
        directory._academicDiscoveryScope(school),school.id,row)).toList();
    if(years.map((row)=>_comparisonId(row.id)).toSet().length!=years.length)throw _invalid;
    for(final selected in [selection.source,selection.target]){
      final fresh=years.where((row)=>row.id==selected.year._year.id).firstOrNull;
      if(fresh==null||!selected.year._matches(fresh))throw RolloverPreviewIssue.changedSelection;
      final classes=_privateRolloverCatalogueRows(await read('$base/academic-years/${fresh.id}/classes',512*1024),
        400,{'id','yearId','label','section'}).map((row)=>AcademicClass._parse(fresh,row)).toList();
      if(classes.map((row)=>_comparisonId(row.id)).toSet().length!=classes.length)throw _invalid;
      final course=classes.where((row)=>row.id==selected._course.id).firstOrNull;
      if(course==null||!selected._matches(course))throw RolloverPreviewIssue.changedSelection;
    }
  }
  Future<List<SelectedRolloverLearner>> roster()async{
    final rows=_privateRolloverCatalogueRows(await read('$sourcePath/students',64*1024,query:{'limit':50}),
      50,{'id','studentNumber','displayName'});
    final learners=[
      for(final row in rows)SelectedRolloverLearner._(_comparisonId(row['id']),
        _rolloverLabel(row['studentNumber'],40),_rolloverLabel(row['displayName'],160)),
    ];
    if(learners.any((row)=>_studentNumber.stringMatch(row.number)!=row.number)||
        learners.map((row)=>row._id).toSet().length!=learners.length||
        learners.map((row)=>row.number).toSet().length!=learners.length) {
      throw _invalid;
    }
    return List.unmodifiable(learners);
  }
}
({bool identity,int? length}) _selectedRolloverEnvelope(Headers headers,int bound){
  List<String> values(String name)=>headers.map.entries.where((e)=>e.key.toLowerCase()==name)
    .expand((e)=>e.value).toList();
  final directives=values('cache-control').expand((v)=>v.split(',')).map((v)=>v.trim().toLowerCase()).toList();
  final ages=values('age'),lengths=values('content-length'),encodings=values('content-encoding');
  final length=lengths.length==1?lengths.single.trim():null;
  final encoding=encodings.length==1?encodings.single.trim().toLowerCase():null;
  if(!_staffFollowupPrivateReceipt(headers)||directives.toSet().length!=directives.length||
      ages.length>1||(ages.isNotEmpty&&ages.single.trim()!='0')||
      encodings.length>1||(encoding!=null&&!['identity','gzip'].contains(encoding))||
      lengths.length>1||(length!=null&&
        (RegExp(r'^(0|[1-9][0-9]{0,5})$').stringMatch(length)!=length||int.parse(length)>bound))){
    throw _invalid;
  }
  return (identity:encoding==null||encoding=='identity',length:length==null?null:int.parse(length));
}
