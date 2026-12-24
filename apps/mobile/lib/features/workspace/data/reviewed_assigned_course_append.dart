part of 'school_directory.dart';

typedef AssignedCourseAppendText = ({String title,String body});

// Java Character.isWhitespace (String.strip), not Dart trim: NBSP,
// narrow NBSP and figure space are not stripped by the native contract.
bool _appendJavaWhitespace(int code)=>code>=0x9&&code<=0xd||
    code>=0x1c&&code<=0x20||code==0x1680||
    code>=0x2000&&code<=0x200a&&code!=0x2007||
    code==0x2028||code==0x2029||code==0x205f||code==0x3000;
String _appendJavaStrip(String raw){
  var start=0,end=raw.length;
  while(start<end&&_appendJavaWhitespace(raw.codeUnitAt(start))){start++;}
  while(end>start&&_appendJavaWhitespace(raw.codeUnitAt(end-1))){end--;}
  return raw.substring(start,end);
}

AssignedCourseAppendText? reviewAssignedCourseAppendText(String title,String body){
  if(title.length>140||body.length>18000||
      !_wellFormedCurriculumAuthorUnicode(title)||!_wellFormedCurriculumAuthorUnicode(body)){
    return null;
  }
  final t=_appendJavaStrip(title),b=_appendJavaStrip(body);
  if(t.isEmpty||b.isEmpty||
      RegExp(r'[\x00-\x1f\x7f-\x9f]').hasMatch(t)||
      RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]').hasMatch(b)){
    return null;
  }
  return (title:t,body:b);
}

final class ReviewedAssignedCourseAppend {
  ReviewedAssignedCourseAppend._(this._school,this._assigned,this._choice,
    this._lease,this._fence,this._key,this._epoch,this._snapshot,this._text);
  final SchoolMembership _school;
  final AssignedClass _assigned;
  final StaffAssignedCourse _choice;
  final AccessLease _lease;
  final _LessonDraftFences _fence;
  final int _key,_epoch;
  _AssignedCourseSnapshot? _snapshot;
  AssignedCourseAppendText? _text;
  void Function()? _unregister;
  _AssignedLearningLesson? _receipt;
  bool _attempted=false,_busy=false,_contradiction=false;
  bool get mayCheck=>_attempted&&!_busy&&!_contradiction&&_snapshot!=null&&_text!=null;
  String? get courseTitle=>_snapshot?.course.title;
  int? get revision=>_snapshot?.course.revision;
  int? get nextPosition=>_snapshot==null?null:_snapshot!.lessons.length+1;
  List<String> get lessonTitles=>List.unmodifiable(_snapshot?.lessons.map((l)=>l.title)??const <String>[]);
  AssignedCourseAppendText? get reviewedText=>_text;
  void forget(){
    _unregister?.call();_unregister=null;_snapshot=null;_text=null;_receipt=null;
  }
}

extension AssignedCourseAppendDirectory on SchoolDirectory {
  bool canReviewAssignedCourseAppend(SchoolMembership school,AssignedClass assigned,StaffAssignedCourse choice)=>
    canReviewAssignedCourseDraft(school,assigned,choice);

  bool isCurrentAssignedCourseAppend(SchoolMembership school,AssignedClass assigned,
      StaffAssignedCourse choice,ReviewedAssignedCourseAppend review)=>
    identical(review._school,school)&&identical(review._assigned,assigned)&&identical(review._choice,choice)&&
    _session.isCurrentBearer(review._lease)&&identical(review._fence,_courseDraftFence())&&
    review._fence.mayReview(review._key)&&review._fence.epoch(review._key)==review._epoch&&
    review._snapshot!=null&&review._text!=null;

  Future<ReviewedAssignedCourseAppend> reviewAssignedCourseAppend(SchoolMembership school,
      AssignedClass assigned,StaffAssignedCourse choice,String title,String body,{required CancelToken cancel})async{
    final text=reviewAssignedCourseAppendText(title,body);
    if(text==null||!canReviewAssignedCourseAppend(school,assigned,choice)) throw _forbidden;
    final AccessLease lease;
    try {lease=await _session.access();}
    on NoWorkspaceSession {throw _signedOut;}
    final reviewed=await _coursePublicationRun(school,assigned,choice,lease,cancel,(reader)async{
      final fence=_courseDraftFence(),key=fence.key(reader.path),epoch=fence.epoch(key);
      if(!fence.mayReview(key)) throw _forbidden;
      final current=await reader.detail();
      if(current.course!=choice._row||current.lessons.length>=200||
          !identical(fence,_courseDraftFence())||!fence.mayReview(key)||fence.epoch(key)!=epoch){
        throw _forbidden;
      }
      return ReviewedAssignedCourseAppend._(school,assigned,choice,lease,fence,key,epoch,current,text);
    });
    try {
      reviewed._unregister=_session.registerAccessCleanup(lease,reviewed.forget);
      if(!isCurrentAssignedCourseAppend(school,assigned,choice,reviewed)){
        reviewed.forget();throw _forbidden;
      }
      return reviewed;
    }on NoWorkspaceSession {reviewed.forget();throw _signedOut;}
  }
}

enum AssignedCourseAppendOutcome {notSent,uncertain,recorded,observed}

_AssignedLearningLesson _parseAssignedCourseAppendedLesson(String raw){
  final wire=_StaffCategoryWire(raw);
  final row=wire._object(4,(key)=>switch(key){
    'id'||'title'||'body'=>wire._string(),
    'position'=>wire._revision(),_=>throw _invalid,
  });
  wire._end();
  final title=_staffLearningText(row,'title',140),body=_staffLearningText(row,'body',18000,multiline:true);
  if(reviewAssignedCourseAppendText(title,body)!=(title:title,body:body)) throw _invalid;
  return (id:_comparisonId(row['id']),position:row['position'] as int,title:title,body:body);
}

bool _matchesCourseAppendedLesson(_AssignedCourseSnapshot basis,AssignedCourseAppendText text,_AssignedLearningLesson tail)=>
  tail.position==basis.lessons.length+1&&tail.title==text.title&&tail.body==text.body&&
  !basis.lessons.any((lesson)=>lesson.id==tail.id);

bool _matchesCourseAppend(_AssignedCourseSnapshot basis,AssignedCourseAppendText text,
    _AssignedCourseSnapshot observed,_AssignedLearningLesson? receipt){
  final before=basis.course,now=observed.course;
  return now.id==before.id&&now.subjectId==before.subjectId&&now.subject==before.subject&&
    now.title==before.title&&now.summary==before.summary&&now.state==StaffCourseState.draft&&
    now.revision==before.revision+1&&observed.lessons.length==basis.lessons.length+1&&
    _sameAssignedCourseLessons(basis.lessons,observed.lessons.take(basis.lessons.length).toList())&&
    _matchesCourseAppendedLesson(basis,text,observed.lessons.last)&&
    (receipt==null||receipt==observed.lessons.last);
}

// Native append is POST/201 only. The existing draft GET/PUT200 path is
// unchanged. Keep the same bounded private streaming and exact bearer proof.
Future<String> _postAssignedCourseAppend(_AssignedCoursePublicationReader reader,
    Map<String,Object?> data,void Function() beforeWrite)async{
  const bound=128*1024;
  ResponseBody? remaining;
  try{
    await reader.live();
    beforeWrite();
    final response=await reader.directory._dio.request<ResponseBody>('${reader.path}/lessons',data:data,cancelToken:reader.request,
      options:Options(method:'POST',responseType:ResponseType.stream,contentType:Headers.jsonContentType,
        followRedirects:false,receiveDataWhenStatusError:false,validateStatus:(code)=>code==201,
        headers:{'Authorization':'Bearer ${reader.lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
    remaining=response.data;
    await reader.live();
    final received=remaining,envelope=_assignedCourseDraftEnvelope(response.headers,bound);
    if(received==null) throw _invalid;
    remaining=null;
    final raw=await readBoundedUtf8Body(received.stream,maxBytes:bound,ensureCurrent:reader.current,abort:reader.request.cancel);
    if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length) throw _invalid;
    await reader.live();
    return raw;
  }on DioException catch(error){
    await reader.live();
    throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
  }on FormatException {throw _invalid;}
  finally {
    final body=remaining;
    if(body!=null){await body.stream.listen((_){}).cancel();}
  }
}

extension AssignedCourseAppendMutation on SchoolDirectory {
  bool _appendCurrent(SchoolMembership school,AssignedClass assigned,ReviewedAssignedCourseAppend review)=>
    identical(review._school,school)&&identical(review._assigned,assigned)&&
    _session.isCurrentBearer(review._lease)&&identical(review._fence,_courseDraftFence())&&
    review._snapshot!=null&&review._text!=null;

  void _observeCourseAppend(ReviewedAssignedCourseAppend review,_AssignedCourseSnapshot basis,
      AssignedCourseAppendText text,_AssignedCourseSnapshot observed){
    final match=_matchesCourseAppend(basis,text,observed,review._receipt),next=basis.course.revision+1;
    if(observed.course.revision>next||(observed.course.revision==next&&!match)){
      review._contradiction=true;
    }
    if(review._contradiction||!match||!identical(review._snapshot,basis)) throw _invalid;
  }

  Future<AssignedCourseAppendOutcome> confirmAssignedCourseAppend(SchoolMembership school,AssignedClass assigned,
      ReviewedAssignedCourseAppend review,{required CancelToken cancel})async{
    final basis=review._snapshot,text=review._text;
    if(basis==null||text==null||basis.lessons.length>=200||review._attempted||review._busy||
        !_appendCurrent(school,assigned,review)||!review._fence.mayReview(review._key)||
        review._fence.epoch(review._key)!=review._epoch){
      return AssignedCourseAppendOutcome.notSent;
    }
    review._busy=true;
    try{
      final outcome=await _coursePublicationRun(school,assigned,review._choice,review._lease,cancel,(reader)async{
        if(review._key!=review._fence.key(reader.path)||!_sameAssignedCourseSnapshot(basis,await reader.detail())){
          return AssignedCourseAppendOutcome.notSent;
        }
        await reader.prove();
        final raw=await _postAssignedCourseAppend(reader,{'title':text.title,'body':text.body,
          'expectedRevision':basis.course.revision},(){
          reader.current();
          if(!_appendCurrent(school,assigned,review)||review._attempted||!identical(review._snapshot,basis)||
              !review._fence.reserve(review._key,review._epoch)){
            throw _forbidden;
          }
          review._attempted=true;
        });
        final receipt=_parseAssignedCourseAppendedLesson(raw);
        if(!_matchesCourseAppendedLesson(basis,text,receipt)){
          review._contradiction=true;throw _invalid;
        }
        if(!_appendCurrent(school,assigned,review)||!identical(review._snapshot,basis)) throw _forbidden;
        review._receipt=receipt;
        _observeCourseAppend(review,basis,text,await reader.detail());
        return AssignedCourseAppendOutcome.recorded;
      });
      if(outcome==AssignedCourseAppendOutcome.recorded&&!review._contradiction&&
          _appendCurrent(school,assigned,review)&&identical(review._snapshot,basis)){
        review._fence.recorded(review._key,review._epoch);return outcome;
      }
      return review._attempted?AssignedCourseAppendOutcome.uncertain:outcome;
    }catch(_){return review._attempted?AssignedCourseAppendOutcome.uncertain:AssignedCourseAppendOutcome.notSent;}
    finally{review._busy=false;}
  }

  Future<AssignedCourseAppendOutcome> checkAssignedCourseAppend(SchoolMembership school,AssignedClass assigned,
      ReviewedAssignedCourseAppend review,{required CancelToken cancel})async{
    final basis=review._snapshot,text=review._text;
    if(basis==null||text==null||!review.mayCheck||!_appendCurrent(school,assigned,review)){
      return AssignedCourseAppendOutcome.uncertain;
    }
    review._busy=true;
    try{
      final outcome=await _coursePublicationRun(school,assigned,review._choice,review._lease,cancel,(reader)async{
        _observeCourseAppend(review,basis,text,await reader.detail());
        return AssignedCourseAppendOutcome.observed;
      });
      return _appendCurrent(school,assigned,review)&&identical(review._snapshot,basis)
        ?outcome:AssignedCourseAppendOutcome.uncertain;
    }catch(_){return AssignedCourseAppendOutcome.uncertain;}
    finally{review._busy=false;}
  }
}
