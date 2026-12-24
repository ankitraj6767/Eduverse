part of 'school_directory.dart';

enum AssignedReportReleaseOutcome {notSent,uncertain,recorded,observed}

bool _matchesReleasedSnapshot(_AssignedApprovalSnapshot basis,_AssignedApprovalSnapshot observed)=>
  basis.current.immutableEquals(observed.current)&&basis.pointers.approved==basis.pointers.draft&&
  observed.pointers==(draft:basis.pointers.draft,revision:basis.pointers.revision+1,
    approved:basis.pointers.approved,released:basis.pointers.draft);

final class ReviewedAssignedReportRelease {
  ReviewedAssignedReportRelease._(this._school,this._cohort,this._learner,this._selected,
    this._lease,this._fence,this._key,this._epoch,this._snapshot);
  final SchoolMembership _school;
  final StaffReviewCohort _cohort;
  final StaffReviewLearner _learner;
  final StaffReportReviewObservation _selected;
  final AccessLease _lease;
  final _LessonDraftFences _fence;
  final int _key,_epoch;
  _AssignedApprovalSnapshot? _snapshot;
  void Function()? _unregister;
  bool _attempted=false,_busy=false,_contradiction=false;
  StaffReviewPointers? get pointers=>_snapshot?.pointers;
  String? get templateLabel=>_snapshot?.current.templateLabel;
  bool get mayCheck=>_snapshot!=null&&_attempted&&!_busy&&!_contradiction;
  void forget(){_unregister?.call();_unregister=null;_snapshot=null;}
}

extension AssignedReportReleaseDirectory on SchoolDirectory {
  bool canReviewAssignedReportRelease(SchoolMembership school,StaffReviewCohort cohort,
      StaffReviewLearner learner,StaffReportReviewObservation selected)=>
    school.permissions.contains('reports.cards.publish')&&cohort._scope==_staffReviewScope(school)&&
    identical(learner._cohort,cohort)&&identical(selected._learner,learner)&&
    selected.checkableIntents.contains(StaffReportReviewIntent.release)&&
    selected.pointers.approved==selected.pointers.draft&&selected.pointers.released!=selected.pointers.draft&&
    selected.pointers.revision<_staffReviewVersionMax&&_session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended;

  Future<ReviewedAssignedReportRelease> reviewAssignedReportRelease(SchoolMembership school,
      StaffReviewCohort cohort,StaffReviewLearner learner,StaffReportReviewObservation selected,
      {required CancelToken cancel})async{
    if(!canReviewAssignedReportRelease(school,cohort,learner,selected))throw _forbidden;
    final AccessLease lease;
    try{lease=await _session.access();}on NoWorkspaceSession{throw _signedOut;}
    final review=await _withStaffFollowupTransport(cancel,(request)async{
      final reader=_AssignedReleaseReader(this,school,cohort,learner,selected,lease,request);
      // Same card-local generation fence as approval: an unresolved prior
      // approval can never create a newly reviewed release request.
      final fence=_assignedApprovalFence(),key=fence.key(reader.path),epoch=fence.epoch(key);
      if(!fence.mayReview(key))throw _forbidden;
      final snapshot=await reader.read();
      if(snapshot.pointers!=selected.pointers||snapshot.pointers.approved!=snapshot.pointers.draft||
          !identical(fence,_assignedApprovalFence())||!fence.mayReview(key)||fence.epoch(key)!=epoch){
        throw _forbidden;
      }
      return ReviewedAssignedReportRelease._(school,cohort,learner,selected,lease,fence,key,epoch,snapshot);
    });
    try{review._unregister=_session.registerAccessCleanup(lease,review.forget);return review;}
    on NoWorkspaceSession{review.forget();throw _signedOut;}
  }
  bool _assignedReleaseCurrent(SchoolMembership school,StaffReviewCohort cohort,StaffReviewLearner learner,
      ReviewedAssignedReportRelease reviewed)=>
    identical(school,reviewed._school)&&identical(cohort,reviewed._cohort)&&identical(learner,reviewed._learner)&&
    _session.isCurrentBearer(reviewed._lease)&&identical(reviewed._fence,_assignedApprovalFence())&&reviewed._snapshot!=null;

  Future<AssignedReportReleaseOutcome> confirmAssignedReportRelease(SchoolMembership school,StaffReviewCohort cohort,
      StaffReviewLearner learner,ReviewedAssignedReportRelease reviewed,{required CancelToken cancel})async{
    final basis=reviewed._snapshot;
    if(basis==null||reviewed._busy||reviewed._attempted||!_assignedReleaseCurrent(school,cohort,learner,reviewed)||
        !reviewed._fence.mayReview(reviewed._key)||reviewed._fence.epoch(reviewed._key)!=reviewed._epoch){
      return AssignedReportReleaseOutcome.notSent;
    }
    reviewed._busy=true;
    try{
      final outcome=await _withStaffFollowupTransport(cancel,(request)async{
        final reader=_AssignedReleaseReader(this,school,cohort,learner,reviewed._selected,reviewed._lease,request);
        if(!basis.same(await reader.read()))return AssignedReportReleaseOutcome.notSent;
        if(!await checkStaffReportReviewIntent(school,cohort,learner,reviewed._selected,
            StaffReportReviewIntent.release,cancel:request)){
          return AssignedReportReleaseOutcome.notSent;
        }
        await reader.authority();
        final receipt=await reader.write(basis,beforeSend:(){
          reader.current();
          if(!_assignedReleaseCurrent(school,cohort,learner,reviewed)||!identical(reviewed._snapshot,basis)||
              reviewed._attempted||!reviewed._fence.reserve(reviewed._key,reviewed._epoch)){
            throw _forbidden;
          }
          reviewed._attempted=true;
        });
        if(!_matchesReleasedSnapshot(basis,receipt)){
          if(receipt.pointers.revision>=basis.pointers.revision+1)reviewed._contradiction=true;
          throw _invalid;
        }
        final observed=await reader.read();
        if(!_matchesReleasedSnapshot(basis,observed)){
          if(observed.pointers.revision>=basis.pointers.revision+1)reviewed._contradiction=true;
          throw _invalid;
        }
        return AssignedReportReleaseOutcome.recorded;
      });
      if(outcome==AssignedReportReleaseOutcome.recorded&&_assignedReleaseCurrent(school,cohort,learner,reviewed)&&
          identical(reviewed._snapshot,basis)&&!reviewed._contradiction){
        reviewed._fence.recorded(reviewed._key,reviewed._epoch);return outcome;
      }
      return reviewed._attempted?AssignedReportReleaseOutcome.uncertain:outcome;
    }catch(_){return reviewed._attempted?AssignedReportReleaseOutcome.uncertain:AssignedReportReleaseOutcome.notSent;}
    finally{reviewed._busy=false;}
  }

  Future<AssignedReportReleaseOutcome> checkAssignedReportRelease(SchoolMembership school,StaffReviewCohort cohort,
      StaffReviewLearner learner,ReviewedAssignedReportRelease reviewed,{required CancelToken cancel})async{
    final basis=reviewed._snapshot;
    if(basis==null||!reviewed.mayCheck||!_assignedReleaseCurrent(school,cohort,learner,reviewed)){
      return AssignedReportReleaseOutcome.uncertain;
    }
    reviewed._busy=true;
    try{
      final observed=await _withStaffFollowupTransport(cancel,(request)=>
        _AssignedReleaseReader(this,school,cohort,learner,reviewed._selected,reviewed._lease,request).read());
      if(!_matchesReleasedSnapshot(basis,observed)){
        if(observed.pointers.revision>=basis.pointers.revision+1)reviewed._contradiction=true;
        return AssignedReportReleaseOutcome.uncertain;
      }
      return _assignedReleaseCurrent(school,cohort,learner,reviewed)&&identical(reviewed._snapshot,basis)&&!reviewed._contradiction
        ?AssignedReportReleaseOutcome.observed:AssignedReportReleaseOutcome.uncertain;
    }catch(_){return AssignedReportReleaseOutcome.uncertain;}
    finally{reviewed._busy=false;}
  }
}

// Reuse only the already-qualified exact bounded private snapshot transport,
// parser and selected-class status reconciliation. All authority and the
// sole write action are explicitly release-only here.
final class _AssignedReleaseReader extends _AssignedApprovalReader {
  _AssignedReleaseReader(super.directory,super.school,super.cohort,super.learner,super.selected,super.lease,super.request);
  @override
  void current(){
    if(request.isCancelled||!directory._session.isCurrentBearer(lease)||
        cohort._scope!=directory._staffReviewScope(school)||!identical(learner._cohort,cohort)||
        !identical(selected._learner,learner)||!school.permissions.contains('reports.cards.publish')){
      throw _forbidden;
    }
  }
  @override
  Future<void> authority()async{
    await live();
    final rows=await directory._readMemberships(cancel:request,retryUnauthorized:false,requireCompleteResponse:true,exactPrivateJson:true);
    await live();
    final exact=rows.where((r)=>r.id==school.id);
    if(rows.map((r)=>_comparisonId(r.id)).toSet().length!=rows.length||exact.length!=1||
        !exact.single.permissions.contains('reports.cards.publish')||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){
      throw _forbidden;
    }
  }
  @override
  Future<StaffReportReviewObservation> status()async{
    await authority();
    final now=await directory.staffReportReviewStatus(school,cohort,learner,cancel:request);
    await authority();
    if(now._card!=selected._card||!now._allowed.contains('reports.cards.publish'))throw _forbidden;
    return now;
  }
  @override
  Future<_AssignedApprovalSnapshot> write(_AssignedApprovalSnapshot basis,{required void Function() beforeSend})async{
    if(basis.pointers.approved!=basis.pointers.draft||basis.pointers.released==basis.pointers.draft)throw _forbidden;
    final result=await wire(data:{'action':'RELEASE','expectedReviewRevision':basis.pointers.revision,
      'version':basis.pointers.draft},beforeSend:beforeSend);
    await authority();return result;
  }
}
