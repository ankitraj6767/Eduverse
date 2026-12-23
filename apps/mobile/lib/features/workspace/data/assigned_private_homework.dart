part of 'school_directory.dart';

extension AssignedPrivateHomeworkGrant on SchoolMembership {
  // Native permits assignment-scoped managers independently of broad
  // academics.read/manage; this route never falls back to broad discovery.
  bool get canReviewAssignedPrivateHomework =>
      permissions.contains('academics.assignments.manage');
}

typedef _PrivateHomeworkTerm=({String id,String label,DateTime start,DateTime end});
typedef _PrivateHomeworkSubject=({String id,String code,String label});

final class PrivateHomeworkTaskChoice {
  const PrivateHomeworkTaskChoice._(this._assigned,this._bearer,this._id,
    this._term,this._subject,this.title,this.subject,this.dueOn,this._revision,
    this._instructionHash);
  final AssignedClass _assigned;
  final String _bearer,_id;
  final _PrivateHomeworkTerm _term;
  final _PrivateHomeworkSubject _subject;
  final String title,subject,_instructionHash;
  final DateTime dueOn;
  final int _revision;
}

final class PrivateHomeworkTaskCursor {
  const PrivateHomeworkTaskCursor._(this._assigned,this._bearer,this._after);
  final AssignedClass _assigned;
  final String _bearer,_after;
}

final class PrivateHomeworkTaskPage {
  const PrivateHomeworkTaskPage._(this.drafts,this.next);
  final List<PrivateHomeworkTaskChoice> drafts;
  final PrivateHomeworkTaskCursor? next;
}

final class PrivateHomeworkTaskReview {
  const PrivateHomeworkTaskReview._(this.choice,this.instructions);
  final PrivateHomeworkTaskChoice choice;
  final String instructions;
  int get revision=>choice._revision;
  String get termLabel=>choice._term.label;
}

typedef _PrivateHomeworkOptions=({
  Map<String,_PrivateHomeworkTerm> terms,
  Map<String,_PrivateHomeworkSubject> subjects,
});
const _privateHomeworkPageSize=12;
final _privateHomeworkUnsafeLabel=RegExp(r'[\p{Cc}\p{Cs}\p{Cf}]',unicode:true);
final _privateHomeworkUnsafeBody=RegExp(r'[\p{Cs}\p{Cf}]',unicode:true);

String _privateHomeworkLabel(Map<String,Object?> row,String key,int max) {
  final label=_field(row,key,max);
  if(_privateHomeworkUnsafeLabel.hasMatch(label)) throw _invalid;
  return label;
}
String _privateHomeworkInstructionHash(String value)=>sha256.convert(utf8.encode(value)).toString();

_PublishedHomeworkWire _privateHomeworkTaskWire(_StaffCategoryWire wire) {
  final row=wire._object(9,(key)=>switch(key){
    'id'||'termId'||'subjectId'||'subjectLabel'||'title'||'instructions'||'dueOn'=>wire._string(),
    'published'=>wire._boolean(),'revision'=>wire._revision(),_=>throw _invalid,
  });
  _comparisonId(row['id']);_comparisonId(row['termId']);_comparisonId(row['subjectId']);
  _privateHomeworkLabel(row,'title',140);_privateHomeworkLabel(row,'subjectLabel',100);
  final parsed=_staffHwTaskRow(row);
  if(_staffHwUnsafeText.hasMatch(parsed.instructions)||
      _privateHomeworkUnsafeBody.hasMatch(parsed.instructions)) {
    throw _invalid;
  }
  return parsed;
}

extension AssignedPrivateHomeworkDirectory on SchoolDirectory {
  Future<T> _privateHomeworkRun<T>(SchoolMembership school,AssignedClass assigned,
      CancelToken cancel,Future<T> Function(_PrivateHomeworkReader) operation) async {
    if(!school.canReviewAssignedPrivateHomework) throw _forbidden;
    final path=_assignedPath(school,assigned);
    _comparisonId(school.id);_comparisonId(assigned.yearId);_comparisonId(assigned.classId);
    return _withStaffFollowupTransport(cancel,(request) async {
      final AccessLease lease;
      try { lease=await _session.access(); }
      on NoWorkspaceSession { throw _signedOut; }
      final reader=_PrivateHomeworkReader(this,school,assigned,path,cancel,request,lease);
      await reader.live();
      try {
        final result=await operation(reader);
        await reader.live();
        return result;
      } on FormatException {
        throw _invalid;
      }
    });
  }

  Future<PrivateHomeworkTaskPage> assignedPrivateHomeworkDrafts(
      SchoolMembership school,AssignedClass assigned,
      {PrivateHomeworkTaskCursor? after,required CancelToken cancel}) =>
    _privateHomeworkRun(school,assigned,cancel,(reader) async {
      if(after!=null&&(!identical(after._assigned,assigned)||after._bearer!=reader.bearer)) {
        throw _forbidden;
      }
      final before=await reader.prove();
      final raw=await reader.read('${reader.path}/homework',512*1024,
        query:{'limit':_privateHomeworkPageSize+1,'after':?after?._after});
      final wire=_StaffCategoryWire(raw);
      final rows=wire._comparisonArray(_privateHomeworkPageSize+1,()=>_privateHomeworkTaskWire(wire));
      wire._end();
      String? previous=after?._after;
      final bounded=rows.take(_privateHomeworkPageSize).toList();
      final selected=<PrivateHomeworkTaskChoice>[];
      for(final row in rows) {
        final prior=previous;
        if(prior!=null&&row.id.compareTo(prior)<=0) throw _invalid;
        previous=row.id;
        final choice=reader.choice(row,before);
        if(!row.published&&bounded.contains(row)) selected.add(choice);
      }
      final current=await reader.prove();
      for(final choice in selected) {
        reader.verifyChoiceOptions(choice,current);
      }
      return PrivateHomeworkTaskPage._(List.unmodifiable(selected),
        rows.length>_privateHomeworkPageSize
          ? PrivateHomeworkTaskCursor._(assigned,reader.bearer,bounded.last.id):null);
    });

  Future<PrivateHomeworkTaskReview> readAssignedPrivateHomeworkDraft(
      SchoolMembership school,AssignedClass assigned,PrivateHomeworkTaskChoice choice,
      {required CancelToken cancel}) =>
    _privateHomeworkRun(school,assigned,cancel,(reader) async {
      if(!identical(choice._assigned,assigned)||choice._bearer!=reader.bearer) throw _forbidden;
      final before=await reader.prove();
      reader.verifyChoiceOptions(choice,before);
      final wire=_StaffCategoryWire(await reader.read('${reader.path}/homework/${choice._id}',32768));
      final exact=_privateHomeworkTaskWire(wire);
      wire._end();
      final observed=reader.choice(exact,before);
      if(exact.published||observed._id!=choice._id||observed._revision!=choice._revision||
          observed._term!=choice._term||observed._subject!=choice._subject||
          observed.title!=choice.title||observed.subject!=choice.subject||
          observed.dueOn!=choice.dueOn||observed._instructionHash!=choice._instructionHash) {
        throw _forbidden;
      }
      final after=await reader.prove();
      reader.verifyChoiceOptions(choice,after);
      return PrivateHomeworkTaskReview._(choice,exact.instructions);
    });
}

final class _PrivateHomeworkReader {
  _PrivateHomeworkReader(this.directory,this.school,this.assigned,this.path,
    this.lifetime,this.request,this.lease);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final AssignedClass assigned;
  final String path;
  final CancelToken lifetime,request;
  final AccessLease lease;
  String get bearer=>sha256.convert(utf8.encode(lease.token)).toString();
  void current() {
    if(lifetime.isCancelled||request.isCancelled||!directory._session.isCurrent(lease)) throw _signedOut;
    if(!school.canReviewAssignedPrivateHomework||directory._assignedPath(school,assigned)!=path) {
      throw _forbidden;
    }
  }
  Future<void> live() async {
    current();
    try {
      if((await directory._session.access()).token!=lease.token) throw _signedOut;
    } on NoWorkspaceSession { throw _signedOut; }
    current();
  }
  Future<void> proveAuthority() async {
    await live();
    final rows=await directory._readMemberships(cancel:request,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await live();
    final exact=rows.where((m)=>m.id==school.id);
    if(rows.map((m)=>_comparisonId(m.id)).toSet().length!=rows.length||exact.length!=1||
        !exact.single.canReviewAssignedPrivateHomework||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName) {
      throw _forbidden;
    }
    final classes=await directory._readAssignedClasses(exact.single,cancel:request,
      exactReviewProof:true,retryUnauthorized:false);
    await live();
    final match=classes.where((c)=>c.yearId==assigned.yearId&&c.classId==assigned.classId);
    if(match.length!=1||match.single.yearLabel!=assigned.yearLabel||
        match.single.label!=assigned.label||match.single.section!=assigned.section||
        match.single.startsOn!=assigned.startsOn||match.single.endsOn!=assigned.endsOn) {
      throw _forbidden;
    }
    await live();
  }
  Future<_PrivateHomeworkOptions> prove() async {
    await proveAuthority();
    final wire=_StaffCategoryWire(await read('$path/homework-options',512*1024));
    final result=wire._object(3,(key)=>switch(key){
      'canManage'=>wire._boolean(),
      'terms'=>wire._comparisonArray(99,(){
        final row=wire._object(4,(name)=>switch(name){
          'id'||'label'||'startsOn'||'endsOn'=>wire._string(),_=>throw _invalid,
        });
        final start=_date(row,'startsOn'),end=_date(row,'endsOn');
        if(start.isBefore(assigned.startsOn)||end.isAfter(assigned.endsOn)||end.isBefore(start)) {
          throw _invalid;
        }
        return (id:_comparisonId(row['id']),label:_privateHomeworkLabel(row,'label',100),start:start,end:end);
      }),
      'subjects'=>wire._comparisonArray(399,(){
        final row=wire._object(3,(name)=>switch(name){
          'id'||'code'||'label'=>wire._string(),_=>throw _invalid,
        });
        final code=_privateHomeworkLabel(row,'code',24);
        if(!_subjectCode.hasMatch(code)) throw _invalid;
        return (id:_comparisonId(row['id']),code:code,label:_privateHomeworkLabel(row,'label',100));
      }),
      _=>throw _invalid,
    });
    wire._end();
    if(result['canManage']!=true) throw _forbidden;
    final terms=result['terms'] as List<_PrivateHomeworkTerm>;
    final subjects=result['subjects'] as List<_PrivateHomeworkSubject>;
    if(terms.map((v)=>v.id).toSet().length!=terms.length||
        subjects.map((v)=>v.id).toSet().length!=subjects.length||
        subjects.map((v)=>v.code).toSet().length!=subjects.length) {
      throw _invalid;
    }
    await proveAuthority();
    await live();
    return (terms:{for(final item in terms)item.id:item},
      subjects:{for(final item in subjects)item.id:item});
  }
  PrivateHomeworkTaskChoice choice(_PublishedHomeworkWire row,_PrivateHomeworkOptions options) {
    final term=options.terms[row.termId],subject=options.subjects[row.subjectId];
    if(term==null||subject==null||row.due.isBefore(term.start)||row.due.isAfter(term.end)||
        row.subject!=subject.label) {
      throw _invalid;
    }
    return PrivateHomeworkTaskChoice._(assigned,bearer,row.id,term,subject,row.title,
      row.subject,row.due,row.revision,_privateHomeworkInstructionHash(row.instructions));
  }
  void verifyChoiceOptions(PrivateHomeworkTaskChoice choice,_PrivateHomeworkOptions options) {
    if(options.terms[choice._term.id]!=choice._term||options.subjects[choice._subject.id]!=choice._subject) {
      throw _forbidden;
    }
  }
  Future<String> read(String address,int limit,{Map<String,Object?>? query}) async {
    ResponseBody? remaining;
    try {
      await live();
      final response=await directory._dio.get<ResponseBody>(address,queryParameters:query,
        cancelToken:request,options:Options(followRedirects:false,responseType:ResponseType.stream,
          receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,headers:{
            'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store',
          }));
      remaining=response.data;
      await live();
      final body=remaining;
      if(body==null||!_staffFollowupPrivateReceipt(response.headers)||
          !_exactPrivateHomeworkTaskHeaders(response.headers)) {
        throw _invalid;
      }
      final length=response.headers.value('content-length')?.trim();
      final encoding=response.headers.value('content-encoding')?.trim().toLowerCase();
      if(length!=null&&int.parse(length)>limit) throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:limit,ensureCurrent:current,abort:request.cancel);
      if((encoding==null||encoding=='identity')&&length!=null&&utf8.encode(raw).length!=int.parse(length)) {
        throw _invalid;
      }
      await live();
      return raw;
    } on DioException catch(error) {
      await live();
      throw switch(error.response?.statusCode){
        401=>_signedOut,403||404=>_forbidden,_=>_unavailable,
      };
    } on FormatException { throw _invalid; }
    finally {
      final body=remaining;
      if(body!=null) {
        unawaited(_discardInvalidHomeworkEnvelope(body));
      }
    }
  }
}
