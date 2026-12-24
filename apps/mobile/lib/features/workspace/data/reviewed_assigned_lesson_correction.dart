part of 'school_directory.dart';

typedef AssignedLessonCorrectionText=({String title,String body});
enum AssignedLessonCorrectionOutcome {notSent,uncertain,recorded,observed}

AssignedLessonCorrectionText? reviewAssignedLessonCorrectionText(String title,String body){
  // Native NewLearningLesson binds raw UTF-16 lengths, then Java strip.
  final t=_classCreationCanonical(title,140),b=_classCreationCanonical(body,18000);
  // The existing whole-course reader cannot represent Dart-trim-empty text.
  // Preserve native surrounding NBSP/BOM when real content remains.
  if(t==null||b==null||t.trim().isEmpty||b.trim().isEmpty||RegExp(r'[\x00-\x1f\x7f-\x9f]').hasMatch(t)||
      RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]').hasMatch(b)){
    return null;
  }
  return (title:t,body:b);
}

final class AssignedDraftLessonChoice {
  AssignedDraftLessonChoice._(this._lesson);
  _AssignedLearningLesson? _lesson;
  int? get position=>_lesson?.position;
  String? get title=>_lesson?.title;
  String? get body=>_lesson?.body;
  void _forget(){_lesson=null;}
}

final class AssignedLessonCorrectionOptions {
  AssignedLessonCorrectionOptions._(this._school,this._assigned,this._choice,
      this._lease,this._fence,this._key,this._epoch,this._snapshot){
    _lessons=List.unmodifiable(_snapshot!.lessons.map(AssignedDraftLessonChoice._));
  }
  final SchoolMembership _school;
  final AssignedClass _assigned;
  final StaffAssignedCourse _choice;
  final AccessLease _lease;
  final _LessonDraftFences _fence;
  final int _key,_epoch;
  _AssignedCourseSnapshot? _snapshot;
  late List<AssignedDraftLessonChoice> _lessons;
  void Function()? _unregister;
  String? get courseTitle=>_snapshot?.course.title;
  int? get revision=>_snapshot?.course.revision;
  List<AssignedDraftLessonChoice> get lessons=>_lessons;
  void forget(){
    _unregister?.call();_unregister=null;
    for(final lesson in _lessons){lesson._forget();}
    _lessons=const [];_snapshot=null;
  }
}

final class ReviewedAssignedLessonCorrection {
  ReviewedAssignedLessonCorrection._(this._options,this._selected,this._text);
  final AssignedLessonCorrectionOptions _options;
  final AssignedDraftLessonChoice _selected;
  AssignedLessonCorrectionText? _text;
  void Function()? _unregister;
  bool _attempted=false,_busy=false,_contradiction=false,_finished=false;
  AssignedLessonCorrectionText? get text=>_options._snapshot==null?null:_text;
  int? get position=>text==null?null:_selected.position;
  String? get priorTitle=>text==null?null:_selected.title;
  String? get priorBody=>text==null?null:_selected.body;
  bool get mayCheck=>_attempted&&!_busy&&!_contradiction&&!_finished&&text!=null;
  void forget(){_unregister?.call();_unregister=null;_text=null;}
}

_AssignedLearningLesson _parseAssignedLessonCorrectionReceipt(String raw){
  final wire=_StaffCategoryWire(raw);
  final row=wire._object(4,(key)=>switch(key){
    'id'||'title'||'body'=>wire._string(),'position'=>wire._revision(),_=>throw _invalid,
  });
  wire._end();
  final title=row['title'] as String,body=row['body'] as String;
  if(reviewAssignedLessonCorrectionText(title,body)!=(title:title,body:body)){
    throw _invalid;
  }
  final position=row['position'] as int;
  if(position<1||position>200){throw _invalid;}
  return (id:_comparisonId(row['id']),position:position,title:title,body:body);
}

_AssignedLearningLesson _correctedAssignedLesson(_AssignedLearningLesson prior,AssignedLessonCorrectionText text)=>
    (id:prior.id,position:prior.position,title:text.title,body:text.body);

bool _matchesAssignedLessonCorrection(_AssignedCourseSnapshot basis,_AssignedLearningLesson prior,
    AssignedLessonCorrectionText text,_AssignedCourseSnapshot observed){
  final before=basis.course,now=observed.course;
  if(now.id!=before.id||now.subjectId!=before.subjectId||now.subject!=before.subject||
      now.title!=before.title||now.summary!=before.summary||now.state!=StaffCourseState.draft||
      now.revision!=before.revision+1||observed.lessons.length!=basis.lessons.length){
    return false;
  }
  for(var i=0;i<basis.lessons.length;i++){
    final expected=basis.lessons[i]==prior?_correctedAssignedLesson(prior,text):basis.lessons[i];
    if(observed.lessons[i]!=expected){return false;}
  }
  return true;
}

extension AssignedLessonCorrectionDirectory on SchoolDirectory {
  bool canReviewAssignedLessonCorrection(SchoolMembership school,AssignedClass assigned,StaffAssignedCourse choice)=>
    canReviewAssignedCourseDraft(school,assigned,choice);
  bool _lessonCorrectionCurrent(SchoolMembership school,AssignedClass assigned,AssignedLessonCorrectionOptions options)=>
    identical(options._school,school)&&identical(options._assigned,assigned)&&
    _session.isCurrentBearer(options._lease)&&identical(options._fence,_courseDraftFence())&&options._snapshot!=null;
  bool _lessonCorrectionAvailable(AssignedLessonCorrectionOptions options)=>
    options._fence.mayReview(options._key)&&options._fence.epoch(options._key)==options._epoch;

  Future<AssignedLessonCorrectionOptions> loadAssignedLessonCorrectionOptions(SchoolMembership school,
      AssignedClass assigned,StaffAssignedCourse choice,{required CancelToken cancel})async{
    if(!canReviewAssignedLessonCorrection(school,assigned,choice)){throw _forbidden;}
    final AccessLease lease;
    try{lease=await _session.access();}
    on NoWorkspaceSession{throw _signedOut;}
    final options=await _coursePublicationRun(school,assigned,choice,lease,cancel,(reader)async{
      final fence=_courseDraftFence(),key=fence.key(reader.path),epoch=fence.epoch(key);
      if(!fence.mayReview(key)){throw _forbidden;}
      final current=await reader.detail();
      if(current.course!=choice._row||current.lessons.isEmpty||
          !identical(fence,_courseDraftFence())||!fence.mayReview(key)||fence.epoch(key)!=epoch){
        throw _forbidden;
      }
      return AssignedLessonCorrectionOptions._(school,assigned,choice,lease,fence,key,epoch,current);
    });
    try{
      options._unregister=_session.registerAccessCleanup(lease,options.forget);
      if(!_lessonCorrectionCurrent(school,assigned,options)||!_lessonCorrectionAvailable(options)){
        options.forget();throw _forbidden;
      }
      return options;
    }on NoWorkspaceSession{options.forget();throw _signedOut;}
  }

  Future<ReviewedAssignedLessonCorrection> reviewAssignedLessonCorrection(SchoolMembership school,
      AssignedClass assigned,AssignedLessonCorrectionOptions options,AssignedDraftLessonChoice selected,
      String title,String body,{required CancelToken cancel})async{
    final basis=options._snapshot,prior=selected._lesson,text=reviewAssignedLessonCorrectionText(title,body);
    if(basis==null||prior==null||text==null||!options.lessons.contains(selected)||
        !basis.lessons.contains(prior)||!_lessonCorrectionCurrent(school,assigned,options)||
        !_lessonCorrectionAvailable(options)||(prior.title==text.title&&prior.body==text.body)){
      throw _forbidden;
    }
    final reviewed=await _coursePublicationRun(school,assigned,options._choice,options._lease,cancel,(reader)async{
      if(options._key!=options._fence.key(reader.path)||!_sameAssignedCourseSnapshot(basis,await reader.detail())||
          !identical(options._snapshot,basis)||!_lessonCorrectionAvailable(options)){
        throw _forbidden;
      }
      return ReviewedAssignedLessonCorrection._(options,selected,text);
    });
    try{
      reviewed._unregister=_session.registerAccessCleanup(options._lease,reviewed.forget);
      if(!_lessonCorrectionCurrent(school,assigned,options)||!_lessonCorrectionAvailable(options)||
          !identical(options._snapshot,basis)||selected._lesson!=prior){
        reviewed.forget();throw _forbidden;
      }
      return reviewed;
    }on NoWorkspaceSession{reviewed.forget();throw _signedOut;}
  }

  bool canConfirmAssignedLessonCorrection(SchoolMembership school,AssignedClass assigned,ReviewedAssignedLessonCorrection review)=>
    review.text!=null&&review._selected._lesson!=null&&!review._attempted&&!review._busy&&!review._finished&&
    _lessonCorrectionCurrent(school,assigned,review._options)&&_lessonCorrectionAvailable(review._options);

  Future<_AssignedCourseSnapshot> _readCorrectionObservation(_AssignedCoursePublicationReader reader)async{
    // Keep the same exact route and current proof as detail(), while
    // permitting a structurally valid contradictory whole snapshot to latch.
    await reader.prove();
    final snapshot=_reviewedAssignedCourseDetail(await reader.read(reader.path,_assignedCourseDetailBound));
    await reader.prove();
    await reader.live();
    return snapshot;
  }

  void _observeAssignedLessonCorrection(ReviewedAssignedLessonCorrection review,_AssignedCourseSnapshot basis,
      _AssignedLearningLesson prior,AssignedLessonCorrectionText text,_AssignedCourseSnapshot observed){
    final matches=_matchesAssignedLessonCorrection(basis,prior,text,observed),next=basis.course.revision+1;
    if(observed.course.id!=basis.course.id||observed.course.subjectId!=basis.course.subjectId||
        observed.course.revision>next||(observed.course.revision==next&&!matches)){
      review._contradiction=true;
    }
    if(review._contradiction||!matches||!identical(review._options._snapshot,basis)||review.text!=text){
      throw _invalid;
    }
  }

  Future<AssignedLessonCorrectionOutcome> confirmAssignedLessonCorrection(SchoolMembership school,
      AssignedClass assigned,ReviewedAssignedLessonCorrection review,{required bool confirmed,required CancelToken cancel})async{
    final options=review._options,basis=review._options._snapshot,prior=review._selected._lesson,text=review.text;
    if(!confirmed||basis==null||prior==null||text==null||!canConfirmAssignedLessonCorrection(school,assigned,review)){
      return AssignedLessonCorrectionOutcome.notSent;
    }
    review._busy=true;
    try{
      final result=await _coursePublicationRun(school,assigned,options._choice,options._lease,cancel,(reader)async{
        if(options._key!=options._fence.key(reader.path)||!_sameAssignedCourseSnapshot(basis,await reader.detail())){
          return AssignedLessonCorrectionOutcome.notSent;
        }
        await reader.prove();
        // Existing exact private PUT200, same bounded lesson framing.
        final raw=await reader.read('${reader.path}/lessons/${_comparisonId(prior.id)}',128*1024,
          body:{'title':text.title,'body':text.body,'expectedRevision':basis.course.revision},
          beforeWrite:(){
            reader.current();
            if(review._attempted||review.text!=text||!identical(options._snapshot,basis)||
                !_lessonCorrectionCurrent(school,assigned,options)||!options._fence.reserve(options._key,options._epoch)){
              throw _forbidden;
            }
            review._attempted=true;
          });
        final receipt=_parseAssignedLessonCorrectionReceipt(raw);
        if(receipt!=_correctedAssignedLesson(prior,text)){
          review._contradiction=true;throw _invalid;
        }
        _observeAssignedLessonCorrection(review,basis,prior,text,await _readCorrectionObservation(reader));
        return AssignedLessonCorrectionOutcome.recorded;
      });
      if(result==AssignedLessonCorrectionOutcome.recorded&&!review._contradiction&&
          _lessonCorrectionCurrent(school,assigned,options)&&identical(options._snapshot,basis)&&review.text==text){
        options._fence.recorded(options._key,options._epoch);
        review._finished=true;return result;
      }
      return review._attempted?AssignedLessonCorrectionOutcome.uncertain:result;
    }catch(_){return review._attempted?AssignedLessonCorrectionOutcome.uncertain:AssignedLessonCorrectionOutcome.notSent;}
    finally{review._busy=false;}
  }

  Future<AssignedLessonCorrectionOutcome> checkAssignedLessonCorrection(SchoolMembership school,
      AssignedClass assigned,ReviewedAssignedLessonCorrection review,{required CancelToken cancel})async{
    final options=review._options,basis=review._options._snapshot,prior=review._selected._lesson,text=review.text;
    if(basis==null||prior==null||text==null||!review.mayCheck||!_lessonCorrectionCurrent(school,assigned,options)){
      return AssignedLessonCorrectionOutcome.uncertain;
    }
    review._busy=true;
    try{
      final result=await _coursePublicationRun(school,assigned,options._choice,options._lease,cancel,(reader)async{
        _observeAssignedLessonCorrection(review,basis,prior,text,await _readCorrectionObservation(reader));
        return AssignedLessonCorrectionOutcome.observed;
      });
      if(!_lessonCorrectionCurrent(school,assigned,options)||!identical(options._snapshot,basis)||review.text!=text){
        return AssignedLessonCorrectionOutcome.uncertain;
      }
      review._finished=true;return result;
    }catch(_){return AssignedLessonCorrectionOutcome.uncertain;}
    finally{review._busy=false;}
  }
}
