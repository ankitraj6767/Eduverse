part of 'school_directory.dart';

extension AssignedCourseDraftEditGrant on SchoolMembership {
  bool get canEditAssignedCourseDraft => permissions.contains('learning.courses.manage');
}

typedef _AssignedLearningLesson = ({String id,int position,String title,String body});
typedef _AssignedCourseSnapshot = ({_StaffCourseWire course,List<_AssignedLearningLesson> lessons});
typedef AssignedCourseDraftText = ({String title,String summary});

enum AssignedCourseDraftOutcome { notSent,uncertain,recorded,observed }

AssignedCourseDraftText? reviewAssignedCourseDraftText(String title,String summary) {
  final t=title.trim(),s=summary.trim();
  if(t.isEmpty||t.length>140||s.isEmpty||s.length>1200||
      !_wellFormedCurriculumAuthorUnicode(t)||!_wellFormedCurriculumAuthorUnicode(s)||
      RegExp(r'[\x00-\x1f\x7f-\x9f]').hasMatch(t)||
      RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]').hasMatch(s)) {
    return null;
  }
  return (title:t,summary:s);
}

final class ReviewedAssignedCourseDraft {
  ReviewedAssignedCourseDraft._(this._choice,this._school,this._assigned,
    this._bearer,this._key,this._epoch,this._snapshot);
  final StaffAssignedCourse _choice;
  final SchoolMembership _school;
  final AssignedClass _assigned;
  final String _bearer;
  final int _key,_epoch;
  _AssignedCourseSnapshot? _snapshot;
  String? get title=>_snapshot?.course.title;
  String? get summary=>_snapshot?.course.summary;
  int? get revision=>_snapshot?.course.revision;
  void forget(){_snapshot=null;}
}

final class AssignedCourseDraftIntent {
  AssignedCourseDraftIntent._(this._review,this.text);
  final ReviewedAssignedCourseDraft _review;
  final AssignedCourseDraftText text;
  bool _attempted=false,_laterSeen=false;
  bool get mayCheck=>_attempted&&_review._snapshot!=null;
}

final _assignedCourseDraftFences=Expando<_LessonDraftFences>();
const _assignedCourseDetailBound=24*1024*1024;

_StaffCourseWire _reviewedAssignedCourseWire(_StaffCategoryWire wire) {
  final row=wire._object(7,(key)=>switch(key){
    'id'||'subjectId'||'subjectLabel'||'title'||'summary'||'state'=>wire._string(),
    'revision'=>wire._revision(),_=>throw _invalid,
  });
  _comparisonId(row['id']);_comparisonId(row['subjectId']);
  final value=_staffLearningCourse(row);
  if(reviewAssignedCourseDraftText(value.title,value.summary)==null) throw _invalid;
  return value;
}

_AssignedCourseSnapshot _reviewedAssignedCourseDetail(String raw) {
  final wire=_StaffCategoryWire(raw);
  final row=wire._object(2,(key)=>switch(key){
    'course'=>_reviewedAssignedCourseWire(wire),
    'lessons'=>wire._comparisonArray(200,(){
      final lesson=wire._object(4,(name)=>switch(name){
        'id'||'title'||'body'=>wire._string(),
        'position'=>wire._revision(),_=>throw _invalid,
      });
      final title=_staffLearningText(lesson,'title',140),body=_staffLearningText(lesson,'body',18000,multiline:true);
      if(!_wellFormedCurriculumAuthorUnicode(title)||!_wellFormedCurriculumAuthorUnicode(body)) {
        throw _invalid;
      }
      return (id:_comparisonId(lesson['id']),position:lesson['position'] as int,title:title,body:body);
    }),
    _=>throw _invalid,
  });
  wire._end();
  final lessons=row['lessons'] as List<_AssignedLearningLesson>;
  final ids=<String>{};
  for(var i=0;i<lessons.length;i++) {
    if(!ids.add(lessons[i].id)||lessons[i].position!=i+1) throw _invalid;
  }
  return (course:row['course'] as _StaffCourseWire,lessons:List.unmodifiable(lessons));
}

bool _sameAssignedCourseLessons(List<_AssignedLearningLesson> a,List<_AssignedLearningLesson> b)=>
    a.length==b.length&&List.generate(a.length,(i)=>a[i]==b[i]).every((v)=>v);

bool _sameAssignedCourseSnapshot(_AssignedCourseSnapshot a,_AssignedCourseSnapshot b)=>
    a.course==b.course&&_sameAssignedCourseLessons(a.lessons,b.lessons);

bool _matchesAssignedCourseEdit(_AssignedCourseSnapshot basis,AssignedCourseDraftText text,
    _StaffCourseWire receipt) {
  final before=basis.course;
  return receipt.id==before.id&&receipt.subjectId==before.subjectId&&
      receipt.subject==before.subject&&receipt.state==StaffCourseState.draft&&
      receipt.revision==before.revision+1&&receipt.title==text.title&&receipt.summary==text.summary;
}

extension AssignedCourseDraftEditDirectory on SchoolDirectory {
  _LessonDraftFences _courseDraftFence(){
    var fence=_assignedCourseDraftFences[this];
    if(fence==null||fence.generation!=_session.generation) {
      fence=_LessonDraftFences(_session.generation);
      _assignedCourseDraftFences[this]=fence;
    }
    return fence;
  }

  Future<T> _courseDraftRun<T>(SchoolMembership school,AssignedClass assigned,StaffAssignedCourse choice,
      CancelToken cancel,Future<T> Function(_AssignedCourseDraftReader) use) =>
    _withStaffFollowupTransport(cancel,(request)async{
      final AccessLease lease;
      try { lease=await _session.access(); }
      on NoWorkspaceSession { throw _signedOut; }
      final reader=_AssignedCourseDraftReader(this,school,assigned,choice,request,lease);
      await reader.live();
      final result=await use(reader);
      await reader.live();
      return result;
    });

  bool canReviewAssignedCourseDraft(SchoolMembership school,AssignedClass assigned,StaffAssignedCourse choice){
    if(!school.canEditAssignedCourseDraft||!identical(choice._assigned,assigned)||
        choice.state!=StaffCourseState.draft||choice._row.revision>=9007199254740991||
        _session.phase!=SessionPhase.signedIn||_session.protectedReadsSuspended) {
      return false;
    }
    try {
      final path='${_assignedPath(school,assigned)}/learning-courses/${choice._row.id}';
      return _courseDraftFence().mayReview(_courseDraftFence().key(path));
    } on DirectoryFailure { return false; }
  }

  Future<ReviewedAssignedCourseDraft> reviewAssignedCourseDraft(SchoolMembership school,AssignedClass assigned,
      StaffAssignedCourse choice,{required CancelToken cancel}) async {
    if(!canReviewAssignedCourseDraft(school,assigned,choice)) throw _forbidden;
    return _courseDraftRun(school,assigned,choice,cancel,(reader)async{
      final fence=_courseDraftFence(),key=fence.key(reader.path),epoch=fence.epoch(key);
      if(!fence.mayReview(key)) throw _forbidden;
      final current=await reader.detail();
      if(current.course!=choice._row||!identical(fence,_courseDraftFence())||
          !fence.mayReview(key)||fence.epoch(key)!=epoch) {
        throw _forbidden;
      }
      return ReviewedAssignedCourseDraft._(choice,school,assigned,reader.bearer,key,epoch,current);
    });
  }

  AssignedCourseDraftIntent? prepareAssignedCourseDraft(ReviewedAssignedCourseDraft review,String title,String summary){
    final snapshot=review._snapshot,text=reviewAssignedCourseDraftText(title,summary);
    if(snapshot==null||text==null||!canReviewAssignedCourseDraft(review._school,review._assigned,review._choice)||
        _courseDraftFence().epoch(review._key)!=review._epoch||
        (snapshot.course.title==text.title&&snapshot.course.summary==text.summary)) {
      return null;
    }
    return AssignedCourseDraftIntent._(review,text);
  }

  Future<AssignedCourseDraftOutcome> confirmAssignedCourseDraft(SchoolMembership school,
      AssignedClass assigned,AssignedCourseDraftIntent intent,{required CancelToken cancel})async{
    final review=intent._review,basis=review._snapshot;
    if(basis==null||intent._attempted||!identical(review._school,school)||
        !identical(review._assigned,assigned)) {
      return AssignedCourseDraftOutcome.notSent;
    }
    var sent=false;
    try {
      final outcome=await _courseDraftRun(school,assigned,review._choice,cancel,(reader)async{
        final fence=_courseDraftFence(),key=fence.key(reader.path);
        if(reader.bearer!=review._bearer||key!=review._key||!fence.mayReview(key)||
            fence.epoch(key)!=review._epoch||!_sameAssignedCourseSnapshot(basis,await reader.detail())) {
          return AssignedCourseDraftOutcome.notSent;
        }
        await reader.prove();
        final wire=_StaffCategoryWire(await reader.read('${reader.path}/draft',8192,
          body:{'title':intent.text.title,'summary':intent.text.summary,'expectedRevision':basis.course.revision},
          beforeWrite:(){
            reader.current();
            if(intent._attempted||!identical(review._snapshot,basis)||
                !identical(fence,_courseDraftFence())||!fence.reserve(key,review._epoch)) {
              throw _forbidden;
            }
            intent._attempted=true;sent=true;
          }));
        final receipt=_reviewedAssignedCourseWire(wire);
        wire._end();
        if(receipt.revision>basis.course.revision+1) intent._laterSeen=true;
        if(!_matchesAssignedCourseEdit(basis,intent.text,receipt)) throw _invalid;
        final observed=await reader.detail();
        if(observed.course.revision>basis.course.revision+1) intent._laterSeen=true;
        if(intent._laterSeen||observed.course!=receipt||
            !_sameAssignedCourseLessons(basis.lessons,observed.lessons)||
            !identical(review._snapshot,basis)||!identical(fence,_courseDraftFence())) {
          throw _invalid;
        }
        return AssignedCourseDraftOutcome.recorded;
      });
      if(outcome==AssignedCourseDraftOutcome.recorded&&identical(review._snapshot,basis)) {
        _courseDraftFence().recorded(review._key,review._epoch);
        return outcome;
      }
      return sent?AssignedCourseDraftOutcome.uncertain:outcome;
    }catch(_){return sent?AssignedCourseDraftOutcome.uncertain:AssignedCourseDraftOutcome.notSent;}
  }

  Future<AssignedCourseDraftOutcome> checkAssignedCourseDraft(SchoolMembership school,
      AssignedClass assigned,AssignedCourseDraftIntent intent,{required CancelToken cancel}) async {
    final review=intent._review,basis=review._snapshot;
    if(basis==null||!intent._attempted||!identical(review._school,school)||
        !identical(review._assigned,assigned)) {
      return AssignedCourseDraftOutcome.uncertain;
    }
    try {
      return await _courseDraftRun(school,assigned,review._choice,cancel,(reader)async{
        if(reader.bearer!=review._bearer) throw _forbidden;
        final observed=await reader.detail();
        if(observed.course.revision>basis.course.revision+1) intent._laterSeen=true;
        if(intent._laterSeen||!_matchesAssignedCourseEdit(basis,intent.text,observed.course)||
            !_sameAssignedCourseLessons(basis.lessons,observed.lessons)||!identical(review._snapshot,basis)) {
          throw _invalid;
        }
        return AssignedCourseDraftOutcome.observed;
      });
    }catch(_){return AssignedCourseDraftOutcome.uncertain;}
  }
}

final class _AssignedCourseDraftReader {
  _AssignedCourseDraftReader(this.directory,this.school,this.assigned,this.choice,this.request,this.lease);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final AssignedClass assigned;
  final StaffAssignedCourse choice;
  final CancelToken request;
  final AccessLease lease;
  String get bearer=>sha256.convert(utf8.encode(lease.token)).toString();
  String get base=>directory._assignedPath(school,assigned);
  String get path=>'$base/learning-courses/${choice._row.id}';

  void current(){
    if(request.isCancelled||!directory._session.isCurrent(lease)||
        !school.canEditAssignedCourseDraft||!identical(choice._assigned,assigned)||
        choice.state!=StaffCourseState.draft) {
      throw _forbidden;
    }
    for(final id in [school.id,assigned.yearId,assigned.classId,choice._row.id,choice._row.subjectId]) {
      _comparisonId(id);
    }
    directory._assignedPath(school,assigned);
  }

  Future<void> live()async{
    current();
    try {
      if((await directory._session.access()).token!=lease.token) throw _signedOut;
    }on NoWorkspaceSession {throw _signedOut;}
    current();
  }

  Future<void> prove()async{
    await live();
    final members=await directory._readMemberships(cancel:request,retryUnauthorized:false,
        requireCompleteResponse:true,exactPrivateJson:true);
    await live();
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
        exact.length!=1||!exact.single.canEditAssignedCourseDraft||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName) {
      throw _forbidden;
    }
    final assignments=await directory._readAssignedClasses(exact.single,cancel:request,
      exactReviewProof:true,retryUnauthorized:false);
    await live();
    final matches=assignments.where((a)=>a.yearId==assigned.yearId&&a.classId==assigned.classId);
    if(matches.length!=1||matches.single.yearLabel!=assigned.yearLabel||
        matches.single.label!=assigned.label||matches.single.section!=assigned.section||
        matches.single.startsOn!=assigned.startsOn||matches.single.endsOn!=assigned.endsOn) {
      throw _forbidden;
    }
    final wire=_StaffCategoryWire(await read('$base/learning-options',256*1024));
    final options=wire._object(5,(key)=>switch(key){
      'canManage'=>wire._boolean(),
      'classLabel'||'section'||'yearLabel'=>wire._string(),
      'subjects'=>wire._comparisonArray(400,()=>wire._object(3,(name)=>switch(name){
        'id'||'code'||'label'=>wire._string(),_=>throw _invalid,
      })),
      _=>throw _invalid,
    });
    wire._end();
    if(options['canManage']!=true||options['classLabel']!=assigned.label||
        options['section']!=assigned.section||options['yearLabel']!=assigned.yearLabel) {
      throw _forbidden;
    }
    final subjects=options['subjects'] as List<Map<String,Object?>>;
    final ids=<String>{},codes=<String>{};
    for(final subject in subjects) {
      if(!ids.add(_comparisonId(subject['id']))||!codes.add(_field(subject,'code',40))) throw _invalid;
      _field(subject,'label',100);
    }
    final selected=subjects.where((s)=>s['id']==choice._row.subjectId);
    if(selected.length!=1||selected.single['label']!=choice._row.subject) throw _forbidden;
    await live();
  }

  Future<_AssignedCourseSnapshot> detail()async{
    await prove();
    final result=_reviewedAssignedCourseDetail(await read(path,_assignedCourseDetailBound));
    if(result.course.id!=choice._row.id||result.course.subjectId!=choice._row.subjectId||
        result.course.subject!=choice._row.subject) {
      throw _invalid;
    }
    await prove();
    await live();
    return result;
  }

  Future<String> read(String url,int bound,{Map<String,Object?>? body,void Function()? beforeWrite})async{
    ResponseBody? remaining;
    try{
      await live();
      if(body!=null) {
        if(beforeWrite==null) throw _invalid;
        beforeWrite();
      }
      final response=await directory._dio.request<ResponseBody>(url,data:body,cancelToken:request,
        options:Options(method:body==null?'GET':'PUT',responseType:ResponseType.stream,
          contentType:body==null?null:Headers.jsonContentType,followRedirects:false,
          receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=response.data;
      await live();
      final received=remaining;
      final envelope=_assignedCourseDraftEnvelope(response.headers,bound);
      if(received==null) throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(received.stream,maxBytes:bound,
        ensureCurrent:current,abort:request.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length) {
        throw _invalid;
      }
      await live();
      return raw;
    }on DioException catch(error){
      await live();
      throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    }on FormatException {throw _invalid;}
    finally {
      final body=remaining;
      if(body!=null) {
        await body.stream.listen((_){}).cancel();
      }
    }
  }
}

({bool identity,int? length}) _assignedCourseDraftEnvelope(Headers headers,int bound){
  List<String> values(String key)=>headers.map.entries.where((e)=>e.key.toLowerCase()==key)
      .expand((e)=>e.value).toList();
  final directives=values('cache-control').expand((v)=>v.split(',')).map((v)=>v.trim().toLowerCase()).toList(),
      age=values('age'),encoding=values('content-encoding'),length=values('content-length');
  final size=length.length==1?length.single.trim():null,coding=encoding.length==1?encoding.single.trim().toLowerCase():null;
  if(!_staffFollowupPrivateReceipt(headers)||directives.length!=directives.toSet().length||
      age.length>1||(age.isNotEmpty&&age.single.trim()!='0')||encoding.length>1||
      (coding!=null&&!['identity','gzip'].contains(coding))||length.length>1||
      (size!=null&&(RegExp(r'^(0|[1-9][0-9]{0,7})$').stringMatch(size)!=size||int.parse(size)>bound))) {
    throw _invalid;
  }
  return (identity:coding==null||coding=='identity',length:size==null?null:int.parse(size));
}
