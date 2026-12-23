part of 'school_directory.dart';

/// The explicit reviewed list is made from exact existing configured subject
/// objects, never pasted IDs or a silent whole-catalogue selection.
final class SelectedCurriculumPublicationSelection {
  const SelectedCurriculumPublicationSelection._(this.course,this.term,this.subjects);
  final CurriculumClass course;
  final CurriculumTerm term;
  final List<CurriculumSubject> subjects;
  static SelectedCurriculumPublicationSelection? review(CurriculumClass course,
      CurriculumTerm term,List<CurriculumSubject> subjects){
    if(!identical(course.year,term.year)||subjects.isEmpty||subjects.length>50||
        subjects.any((subject)=>!identical(subject.year,course.year))||
        subjects.map((row)=>row._key).toSet().length!=subjects.length) {
      return null;
    }
    return SelectedCurriculumPublicationSelection._(course,term,List.unmodifiable(subjects));
  }
}

typedef SelectedCurriculumPublicationCount = ({
  String code,String label,int? publishedObjectiveCount,
});
const _selectedCurriculumSummaryLimit = 16384;

extension SelectedCurriculumPublicationDirectory on SchoolDirectory {
  Future<List<SelectedCurriculumPublicationCount>> selectedCurriculumPublicationSummary(
      SchoolMembership school,SelectedCurriculumPublicationSelection selected,
      {required CancelToken cancel})async{
    final course=selected.course,term=selected.term,subjects=selected.subjects,year=selected.course.year;
    final scope=_curriculumScope(school);
    if(!school.canReadCurriculumObjectives||year._scope!=scope||
        SelectedCurriculumPublicationSelection.review(course,term,subjects)==null) {
      throw _forbidden;
    }
    final schoolId=_comparisonId(school.id),yearId=_comparisonId(year._year.id),
      termId=_comparisonId(term._key),classId=_comparisonId(course._course.id);
    final ids=List<String>.unmodifiable(subjects.map((row)=>_comparisonId(row._key)));
    final expected=ids.toSet();
    final path='/api/v1/schools/$schoolId/academic-years/$yearId/terms/$termId'
      '/classes/$classId/curriculum-objectives/selected-publication-summary';
    return _boundedStaffQuizStatus(cancel,(request)async{
      final AccessLease lease;
      try{
        lease=await _session.access();
      }on NoWorkspaceSession{
        throw _signedOut;
      }
      void current(){
        if(cancel.isCancelled||request.isCancelled||!_session.isCurrent(lease))throw _signedOut;
        if(!school.canReadCurriculumObjectives||year._scope!=scope||scope!=_curriculumScope(school)){
          throw _forbidden;
        }
      }
      Future<void> live()async{
        current();
        try{
          if((await _session.access()).token!=lease.token)throw _signedOut;
        }on NoWorkspaceSession{
          throw _signedOut;
        }
        current();
      }
      Future<String> read(String exactPath,int bound,{Map<String,Object?>? selection})async{
        ResponseBody? unconsumed;
        try{
          await live();
          // POST is the native read-only exact selection operation. No
          // mutation, retry, generic catalogue query or separate subject load.
          final reply=await _dio.request<ResponseBody>(exactPath,data:selection,cancelToken:request,
            options:Options(method:selection==null?'GET':'POST',responseType:ResponseType.stream,
              followRedirects:false,receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
              contentType:selection==null?null:Headers.jsonContentType,
              headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
          unconsumed=reply.data;
          await live();
          final body=unconsumed,envelope=_selectedCurriculumSummaryEnvelope(reply.headers,bound);
          if(body==null)throw _invalid;
          unconsumed=null;
          final raw=await readBoundedUtf8Body(body.stream,maxBytes:bound,
            ensureCurrent:current,abort:request.cancel);
          if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length){
            throw _invalid;
          }
          await live();
          return raw;
        }on DioException catch(error){
          await live();
          throw switch(error.response?.statusCode){
            401=>_signedOut,403||404=>_forbidden,_=>_unavailable,
          };
        }on FormatException{
          throw _invalid;
        }finally{
          final remaining=unconsumed;
          if(remaining!=null)await remaining.stream.listen((_){}).cancel();
        }
      }
      Future<void> prove()async{
        await live();
        final memberships=await _readMemberships(cancel:request,retryUnauthorized:false,
          requireCompleteResponse:true,exactPrivateJson:true);
        await live();
        final exact=memberships.where((row)=>row.id==school.id);
        if(memberships.map((row)=>row.id).toSet().length!=memberships.length||exact.length!=1||
            exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName||
            !exact.single.canReadCurriculumObjectives){
          throw _forbidden;
        }
        final wire=_StaffCategoryWire(await read('/api/v1/schools/$schoolId/curriculum-objectives/capabilities',512));
        final row=wire._object(3,(key)=>switch(key){
          'canRead'||'canDraft'||'canPublish'=>wire._boolean(),_=>throw _invalid,
        });
        wire._end();
        if(row['canRead']!=true)throw _forbidden;
        await live();
      }
      await prove();
      final raw=await read(path,_selectedCurriculumSummaryLimit,selection:{'subjectIds':ids});
      final wire=_StaffCategoryWire(raw);
      final row=wire._object(5,(key)=>switch(key){
        'schoolId'||'yearId'||'termId'||'classId'=>wire._string(),
        'subjects'=>wire._comparisonArray(50,wire._selectedCurriculumSummaryRow),
        _=>throw _invalid,
      });
      wire._end();
      final entries=row['subjects'] as List<(String,int?)>;
      if(row['schoolId']!=schoolId||row['yearId']!=yearId||row['termId']!=termId||
          row['classId']!=classId||entries.length!=ids.length){
        throw _invalid;
      }
      final counts=<String,int?>{};
      String? previous;
      for(final (id,count) in entries){
        if(!expected.contains(id)||counts.containsKey(id)||
            (previous!=null&&id.compareTo(previous)<=0)) {
          throw _invalid;
        }
        counts[id]=count;
        previous=id;
      }
      await prove();
      await live();
      return List<SelectedCurriculumPublicationCount>.unmodifiable([
        for(final item in subjects)
          (code:item.code,label:item.label,publishedObjectiveCount:counts[item._key]),
      ]);
    });
  }
}

extension _SelectedCurriculumSummaryWire on _StaffCategoryWire {
  ({int? value}) _selectedCurriculumNullableCount(){
    _space();
    if(_wire.startsWith('null',_at)){
      _at+=4;
      return (value:null);
    }
    return (value:_revision());
  }
  (String,int?) _selectedCurriculumSummaryRow(){
    final row=_object(2,(key)=>switch(key){
      'subjectId'=>_string(),
      'publishedObjectiveCount'=>_selectedCurriculumNullableCount(),
      _=>throw _invalid,
    });
    final id=_comparisonId(row['subjectId']),
      count=(row['publishedObjectiveCount'] as ({int? value})).value;
    if(count!=null&&(count<1||count>12))throw _invalid;
    return (id,count);
  }
}

({bool identity,int? length}) _selectedCurriculumSummaryEnvelope(Headers headers,int bound){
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
        (RegExp(r'^(0|[1-9][0-9]{0,4})$').stringMatch(length)!=length||int.parse(length)>bound))){
    throw _invalid;
  }
  return (identity:encoding==null||encoding=='identity',length:length==null?null:int.parse(length));
}
