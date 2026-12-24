part of 'school_directory.dart';

enum AssignedCourseArchiveOutcome { notSent, uncertain, recorded, observed }

final class ReviewedAssignedCourseArchive {
  ReviewedAssignedCourseArchive._(this._school,this._assigned,this._choice,
    this._lease,this._fence,this._key,this._epoch,this._snapshot);
  final SchoolMembership _school;
  final AssignedClass _assigned;
  StaffAssignedCourse? _choice;
  final AccessLease _lease;
  final _LessonDraftFences _fence;
  final int _key,_epoch;
  _AssignedCourseSnapshot? _snapshot;
  void Function()? _unregister;
  bool _attempted=false,_contradiction=false,_inFlight=false,_acknowledged=false,_finished=false;
  String? get title=>_snapshot?.course.title;
  String? get subject=>_snapshot?.course.subject;
  String? get summary=>_snapshot?.course.summary;
  int? get revision=>_snapshot?.course.revision;
  List<String> get lessonTitles=>List.unmodifiable(_snapshot?.lessons.map((l)=>l.title)??const <String>[]);
  bool get mayCheck=>_attempted&&!_contradiction&&!_inFlight&&!_finished&&_snapshot!=null;
  void forget(){
    _unregister?.call();_unregister=null;_snapshot=null;_choice=null;
  }
}

bool _matchesAssignedCourseArchive(_AssignedCourseSnapshot basis,_StaffCourseWire current) {
  final before=basis.course;
  return current.id==before.id&&current.subjectId==before.subjectId&&current.subject==before.subject&&
      current.title==before.title&&current.summary==before.summary&&
      current.state==StaffCourseState.archived&&current.revision==before.revision+1;
}

// Reuse the existing bounded private options/transport, but require an exact
// known published choice and current bearer rather than draft state.
final class _AssignedCourseArchiveReader extends _AssignedCourseDraftReader {
  _AssignedCourseArchiveReader(super.directory,super.school,super.assigned,super.choice,super.request,super.lease);
  @override
  void current(){
    if(request.isCancelled||!directory._session.isCurrentBearer(lease)||
        !school.canEditAssignedCourseDraft||!identical(choice._assigned,assigned)||
        choice.state!=StaffCourseState.published){
      throw _forbidden;
    }
    for(final id in [school.id,assigned.yearId,assigned.classId,choice._row.id,choice._row.subjectId]){
      _comparisonId(id);
    }
    directory._assignedPath(school,assigned);
  }

  // The caller compares any structurally valid point response to the exact
  // selected immutable basis; a contradictory identity must not be discarded
  // as mere malformed transport and later turn into a successful observation.
  @override
  Future<_AssignedCourseSnapshot> detail()async{
    await prove();
    final result=_reviewedAssignedCourseDetail(await read(path,_assignedCourseDetailBound));
    await prove();
    await live();
    return result;
  }
}

extension AssignedCourseArchiveDirectory on SchoolDirectory {
  bool canReviewAssignedCourseArchive(SchoolMembership school,AssignedClass assigned,StaffAssignedCourse choice){
    if(!school.canEditAssignedCourseDraft||!identical(choice._assigned,assigned)||
        choice.state!=StaffCourseState.published||choice._row.revision>=9007199254740991||
        _session.phase!=SessionPhase.signedIn||_session.protectedReadsSuspended){
      return false;
    }
    try{
      final path='${_assignedPath(school,assigned)}/learning-courses/${choice._row.id}';
      final fence=_courseDraftFence();
      return fence.mayReview(fence.key(path));
    }on DirectoryFailure{return false;}
  }

  Future<T> _courseArchiveRun<T>(SchoolMembership school,AssignedClass assigned,StaffAssignedCourse choice,
      AccessLease lease,CancelToken cancel,Future<T> Function(_AssignedCourseArchiveReader) use)=>
    _withStaffFollowupTransport(cancel,(request)async{
      final reader=_AssignedCourseArchiveReader(this,school,assigned,choice,request,lease);
      await reader.live();
      final result=await use(reader);
      await reader.live();
      return result;
    });

  Future<ReviewedAssignedCourseArchive> reviewAssignedCourseArchive(SchoolMembership school,
      AssignedClass assigned,StaffAssignedCourse choice,{required CancelToken cancel})async{
    if(!canReviewAssignedCourseArchive(school,assigned,choice)) throw _forbidden;
    final AccessLease lease;
    try {lease=await _session.access();}
    on NoWorkspaceSession {throw _signedOut;}
    final reviewed=await _courseArchiveRun(school,assigned,choice,lease,cancel,(reader)async{
      final fence=_courseDraftFence(),key=fence.key(reader.path),epoch=fence.epoch(key);
      if(!fence.mayReview(key)) throw _forbidden;
      final current=await reader.detail();
      if(current.course!=choice._row||
          !identical(fence,_courseDraftFence())||!fence.mayReview(key)||fence.epoch(key)!=epoch) {
        throw _forbidden;
      }
      return ReviewedAssignedCourseArchive._(school,assigned,choice,lease,fence,key,epoch,current);
    });
    try {
      reviewed._unregister=_session.registerAccessCleanup(lease,reviewed.forget);
      return reviewed;
    }on NoWorkspaceSession {reviewed.forget();throw _signedOut;}
  }

  bool canConfirmAssignedCourseArchive(SchoolMembership school,AssignedClass assigned,ReviewedAssignedCourseArchive review)=>
    !review._attempted&&!review._inFlight&&!review._finished&&!review._contradiction&&
    _courseArchiveCurrent(school,assigned,review)&&review._fence.mayReview(review._key)&&
    review._fence.epoch(review._key)==review._epoch;

  bool _courseArchiveCurrent(SchoolMembership school,AssignedClass assigned,ReviewedAssignedCourseArchive review)=>
    identical(review._school,school)&&identical(review._assigned,assigned)&&
    _session.isCurrentBearer(review._lease)&&identical(review._fence,_courseDraftFence())&&review._snapshot!=null&&review._choice!=null;

  void _courseArchiveObserve(ReviewedAssignedCourseArchive review,_AssignedCourseSnapshot basis,
      _AssignedCourseSnapshot observed){
    final rev=observed.course.revision;
    final match=_matchesAssignedCourseArchive(basis,observed.course)&&
      _sameAssignedCourseLessons(basis.lessons,observed.lessons);
    final prior=rev==basis.course.revision&&_sameAssignedCourseSnapshot(basis,observed);
    if(!match&&(!prior||review._acknowledged)){
      review._contradiction=true;
    }
    if(review._contradiction||!match||!identical(review._snapshot,basis)) throw _invalid;
  }

  Future<AssignedCourseArchiveOutcome> confirmAssignedCourseArchive(SchoolMembership school,
      AssignedClass assigned,ReviewedAssignedCourseArchive review,{required bool confirmed,required CancelToken cancel})async{
    final basis=review._snapshot,choice=review._choice;
    if(!confirmed||basis==null||choice==null||review._attempted||review._inFlight||review._finished||!_courseArchiveCurrent(school,assigned,review)||
        !review._fence.mayReview(review._key)||review._fence.epoch(review._key)!=review._epoch) {
      return AssignedCourseArchiveOutcome.notSent;
    }
    review._inFlight=true;
    try {
      final result=await _courseArchiveRun(school,assigned,choice,review._lease,cancel,(reader)async{
        if(review._key!=review._fence.key(reader.path)||
            !_sameAssignedCourseSnapshot(basis,await reader.detail())) {
          return AssignedCourseArchiveOutcome.notSent;
        }
        await reader.prove();
        final wire=_StaffCategoryWire(await reader.read('${reader.path}/publication',8192,
          body:{'state':'ARCHIVED','expectedRevision':basis.course.revision},
          beforeWrite:(){
            reader.current();
            if(review._attempted||!identical(review._snapshot,basis)||
                !identical(review._fence,_courseDraftFence())||!review._fence.reserve(review._key,review._epoch)) {
              throw _forbidden;
            }
            review._attempted=true;
          }));
        final receipt=_reviewedAssignedCourseWire(wire);
        wire._end();
        final exactReceipt=_matchesAssignedCourseArchive(basis,receipt);
        if(!exactReceipt){review._contradiction=true;throw _invalid;}
        review._acknowledged=true;
        _courseArchiveObserve(review,basis,await reader.detail());
        return AssignedCourseArchiveOutcome.recorded;
      });
      if(result==AssignedCourseArchiveOutcome.recorded&&!review._contradiction&&_courseArchiveCurrent(school,assigned,review)&&
          identical(review._snapshot,basis)) {
        review._fence.recorded(review._key,review._epoch);
        review._finished=true;
        return result;
      }
      return review._attempted?AssignedCourseArchiveOutcome.uncertain:result;
    }catch(_){return review._attempted?AssignedCourseArchiveOutcome.uncertain:AssignedCourseArchiveOutcome.notSent;}
    finally{review._inFlight=false;}
  }

  Future<AssignedCourseArchiveOutcome> checkAssignedCourseArchive(SchoolMembership school,
      AssignedClass assigned,ReviewedAssignedCourseArchive review,{required CancelToken cancel})async{
    final basis=review._snapshot,choice=review._choice;
    if(basis==null||choice==null||!review.mayCheck||!_courseArchiveCurrent(school,assigned,review)) {
      return AssignedCourseArchiveOutcome.uncertain;
    }
    review._inFlight=true;
    try {
      final result=await _courseArchiveRun(school,assigned,choice,review._lease,cancel,(reader)async{
        _courseArchiveObserve(review,basis,await reader.detail());
        return AssignedCourseArchiveOutcome.observed;
      });
      if(_courseArchiveCurrent(school,assigned,review)&&identical(review._snapshot,basis)&&!review._contradiction){
        review._finished=true;return result;
      }
      return AssignedCourseArchiveOutcome.uncertain;
    }catch(_){return AssignedCourseArchiveOutcome.uncertain;}
    finally{review._inFlight=false;}
  }
}
