part of 'school_directory.dart';

enum AssignedCoursePublicationOutcome { notSent, uncertain, recorded, observed }

final class ReviewedAssignedCoursePublication {
  ReviewedAssignedCoursePublication._(this._school,this._assigned,this._choice,
    this._lease,this._fence,this._key,this._epoch,this._snapshot);
  final SchoolMembership _school;
  final AssignedClass _assigned;
  final StaffAssignedCourse _choice;
  final AccessLease _lease;
  final _LessonDraftFences _fence;
  final int _key,_epoch;
  _AssignedCourseSnapshot? _snapshot;
  void Function()? _unregister;
  bool _attempted=false,_contradiction=false,_inFlight=false;
  String? get title=>_snapshot?.course.title;
  String? get subject=>_snapshot?.course.subject;
  String? get summary=>_snapshot?.course.summary;
  int? get revision=>_snapshot?.course.revision;
  List<String> get lessonTitles=>List.unmodifiable(_snapshot?.lessons.map((l)=>l.title)??const <String>[]);
  bool get mayCheck=>_attempted&&!_contradiction&&!_inFlight&&_snapshot!=null;
  void forget(){
    _unregister?.call();_unregister=null;_snapshot=null;
  }
}

bool _matchesAssignedCoursePublication(_AssignedCourseSnapshot basis,_StaffCourseWire current) {
  final before=basis.course;
  return current.id==before.id&&current.subjectId==before.subjectId&&current.subject==before.subject&&
      current.title==before.title&&current.summary==before.summary&&
      current.state==StaffCourseState.published&&current.revision==before.revision+1;
}

// Reuse the strict existing draft reader, with the exact bearer revision
// predicate (also rejects a token rotating away and then back).
final class _AssignedCoursePublicationReader extends _AssignedCourseDraftReader {
  _AssignedCoursePublicationReader(super.directory,super.school,super.assigned,super.choice,super.request,super.lease);
  @override
  void current(){
    super.current();
    if(!directory._session.isCurrentBearer(lease)) throw _signedOut;
  }
}

extension AssignedCoursePublicationDirectory on SchoolDirectory {
  bool canReviewAssignedCoursePublication(SchoolMembership school,AssignedClass assigned,StaffAssignedCourse choice)=>
    canReviewAssignedCourseDraft(school,assigned,choice);

  Future<T> _coursePublicationRun<T>(SchoolMembership school,AssignedClass assigned,StaffAssignedCourse choice,
      AccessLease lease,CancelToken cancel,Future<T> Function(_AssignedCoursePublicationReader) use)=>
    _withStaffFollowupTransport(cancel,(request)async{
      final reader=_AssignedCoursePublicationReader(this,school,assigned,choice,request,lease);
      await reader.live();
      final result=await use(reader);
      await reader.live();
      return result;
    });

  Future<ReviewedAssignedCoursePublication> reviewAssignedCoursePublication(SchoolMembership school,
      AssignedClass assigned,StaffAssignedCourse choice,{required CancelToken cancel})async{
    if(!canReviewAssignedCoursePublication(school,assigned,choice)) throw _forbidden;
    final AccessLease lease;
    try {lease=await _session.access();}
    on NoWorkspaceSession {throw _signedOut;}
    final reviewed=await _coursePublicationRun(school,assigned,choice,lease,cancel,(reader)async{
      final fence=_courseDraftFence(),key=fence.key(reader.path),epoch=fence.epoch(key);
      if(!fence.mayReview(key)) throw _forbidden;
      final current=await reader.detail();
      if(current.course!=choice._row||current.lessons.isEmpty||
          !identical(fence,_courseDraftFence())||!fence.mayReview(key)||fence.epoch(key)!=epoch) {
        throw _forbidden;
      }
      return ReviewedAssignedCoursePublication._(school,assigned,choice,lease,fence,key,epoch,current);
    });
    try {
      reviewed._unregister=_session.registerAccessCleanup(lease,reviewed.forget);
      return reviewed;
    }on NoWorkspaceSession {reviewed.forget();throw _signedOut;}
  }

  bool _coursePublicationCurrent(SchoolMembership school,AssignedClass assigned,ReviewedAssignedCoursePublication review)=>
    identical(review._school,school)&&identical(review._assigned,assigned)&&
    _session.isCurrentBearer(review._lease)&&identical(review._fence,_courseDraftFence())&&review._snapshot!=null;

  void _coursePublicationObserve(ReviewedAssignedCoursePublication review,_AssignedCourseSnapshot basis,
      _AssignedCourseSnapshot observed){
    final rev=observed.course.revision,next=basis.course.revision+1;
    final match=_matchesAssignedCoursePublication(basis,observed.course)&&
      _sameAssignedCourseLessons(basis.lessons,observed.lessons);
    if(rev>next||(rev==next&&!match)) {
      review._contradiction=true;
    }
    if(review._contradiction||!match||!identical(review._snapshot,basis)) throw _invalid;
  }

  Future<AssignedCoursePublicationOutcome> confirmAssignedCoursePublication(SchoolMembership school,
      AssignedClass assigned,ReviewedAssignedCoursePublication review,{required CancelToken cancel})async{
    final basis=review._snapshot;
    if(basis==null||review._attempted||review._inFlight||!_coursePublicationCurrent(school,assigned,review)||
        !review._fence.mayReview(review._key)||review._fence.epoch(review._key)!=review._epoch) {
      return AssignedCoursePublicationOutcome.notSent;
    }
    review._inFlight=true;
    try {
      final result=await _coursePublicationRun(school,assigned,review._choice,review._lease,cancel,(reader)async{
        if(review._key!=review._fence.key(reader.path)||
            !_sameAssignedCourseSnapshot(basis,await reader.detail())) {
          return AssignedCoursePublicationOutcome.notSent;
        }
        await reader.prove();
        final wire=_StaffCategoryWire(await reader.read('${reader.path}/publication',8192,
          body:{'state':'PUBLISHED','expectedRevision':basis.course.revision},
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
        final exactReceipt=_matchesAssignedCoursePublication(basis,receipt);
        if(receipt.revision>basis.course.revision+1||
            (receipt.revision==basis.course.revision+1&&!exactReceipt)) {
          review._contradiction=true;
        }
        if(review._contradiction||!exactReceipt) throw _invalid;
        _coursePublicationObserve(review,basis,await reader.detail());
        return AssignedCoursePublicationOutcome.recorded;
      });
      if(result==AssignedCoursePublicationOutcome.recorded&&!review._contradiction&&_coursePublicationCurrent(school,assigned,review)&&
          identical(review._snapshot,basis)) {
        review._fence.recorded(review._key,review._epoch);
        return result;
      }
      return review._attempted?AssignedCoursePublicationOutcome.uncertain:result;
    }catch(_){return review._attempted?AssignedCoursePublicationOutcome.uncertain:AssignedCoursePublicationOutcome.notSent;}
    finally{review._inFlight=false;}
  }

  Future<AssignedCoursePublicationOutcome> checkAssignedCoursePublication(SchoolMembership school,
      AssignedClass assigned,ReviewedAssignedCoursePublication review,{required CancelToken cancel})async{
    final basis=review._snapshot;
    if(basis==null||!review.mayCheck||!_coursePublicationCurrent(school,assigned,review)) {
      return AssignedCoursePublicationOutcome.uncertain;
    }
    review._inFlight=true;
    try {
      final result=await _coursePublicationRun(school,assigned,review._choice,review._lease,cancel,(reader)async{
        _coursePublicationObserve(review,basis,await reader.detail());
        return AssignedCoursePublicationOutcome.observed;
      });
      return _coursePublicationCurrent(school,assigned,review)&&identical(review._snapshot,basis)
        ?result:AssignedCoursePublicationOutcome.uncertain;
    }catch(_){return AssignedCoursePublicationOutcome.uncertain;}
    finally{review._inFlight=false;}
  }
}
