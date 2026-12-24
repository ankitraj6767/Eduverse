part of 'school_directory.dart';

enum StaffRecordedMarkReleaseOutcome { notSent, uncertain, recorded, observed }

final class ReviewedStaffRecordedMarkRelease{
  ReviewedStaffRecordedMarkRelease._(this._school,this._student,this._lease,this._fence,
    this._key,this._epoch,this._basis);
  final SchoolMembership _school;
  final StaffMarkStudent _student;
  final AccessLease _lease;
  final _LessonDraftFences _fence;
  final int _key,_epoch;
  _MarkCorrectionRecord? _basis;
  void Function()? _unregister;
  bool _sent=false,_busy=false,_contradicted=false;
  String? get studentName=>_basis==null?null:_student.name;
  String? get examTitle=>_basis==null?null:_student._exam.title;
  StaffRecordedMarkStatus? get status=>_basis?.status;
  String? get points=>_basis?.points==null?null:_displayMarkPoints(_basis!.points!);
  String? get maximum=>_basis==null?null:_displayMarkPoints(_basis!.maximum);
  int? get revision=>_basis?.revision;
  int? get version=>_basis?.version;
  int? get releasedVersion=>_basis?.released;
  bool get mayCheck=>_basis!=null&&_sent&&!_busy&&!_contradicted;
  void forget(){_unregister?.call();_unregister=null;_basis=null;}
}

// Reuse the existing exact mark, metadata and roster proof without treating
// ENTER as release authority. Only this explicit RELEASE command is added.
final class _MarkReleaseReader extends _MarkCorrectionReader{
  _MarkReleaseReader(super.directory,super.school,super.student,super.lease,super.request);
  @override
  void current(){
    if(request.isCancelled||!directory._session.isCurrentBearer(lease)||
        !directory.canReviewStaffRecordedMarkRelease(school,student)){
      throw _forbidden;
    }
  }
  @override
  Future<void> authority()async{
    current();
    final members=await directory._readMemberships(cancel:request,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    current();
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
        exact.length!=1||!exact.single.permissions.contains('exams.marks.publish')||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){
      throw _forbidden;
    }
  }
  Future<_MarkCorrectionRecord> release(_MarkCorrectionRecord basis,void Function() beforeWrite)async{
    const bound=4096;
    ResponseBody? remaining;
    try{
      current();
      beforeWrite();
      final reply=await directory._dio.put<ResponseBody>('$path/state',
        data:{'action':'RELEASE','expectedRevision':basis.revision,'version':basis.version},
        cancelToken:request,options:Options(responseType:ResponseType.stream,
          contentType:Headers.jsonContentType,followRedirects:false,receiveDataWhenStatusError:false,
          validateStatus:(code)=>code==200,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;
      current();
      final envelope=_assignedCourseDraftEnvelope(reply.headers,bound),stream=remaining;
      if(stream==null)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(stream.stream,maxBytes:bound,ensureCurrent:current,abort:request.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length){
        throw _invalid;
      }
      current();
      final result=_markCorrectionRecord(raw,exam._maximum!);
      current();
      return result;
    }on DioException catch(error){
      current();
      throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{final body=remaining;if(body!=null){await body.stream.listen((_){}).cancel();}}
  }
}

extension StaffRecordedMarkReleaseDirectory on SchoolDirectory{
  bool canReviewStaffRecordedMarkRelease(SchoolMembership school,StaffMarkStudent student)=>
    school.permissions.contains('exams.marks.publish')&&student._mode=='LEGACY'&&
    student._exam._scope==_recordedMarkScope(school)&&student._exam.hasPolicy&&
    student._exam.state==StaffExamScheduleState.published&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended;
  bool _markReleaseCurrent(SchoolMembership school,StaffMarkStudent student,ReviewedStaffRecordedMarkRelease review)=>
    identical(school,review._school)&&identical(student,review._student)&&review._basis!=null&&
    canReviewStaffRecordedMarkRelease(school,student)&&_session.isCurrentBearer(review._lease)&&
    identical(review._fence,_markCorrectionFence());

  Future<T> _markReleaseRun<T>(SchoolMembership school,StaffMarkStudent student,AccessLease lease,
      CancelToken cancel,Future<T> Function(_MarkReleaseReader) use)=>
    _withStaffFollowupTransport(cancel,(request)async{
      final reader=_MarkReleaseReader(this,school,student,lease,request);
      reader.current();
      final result=await use(reader);
      reader.current();
      return result;
    });

  Future<ReviewedStaffRecordedMarkRelease> reviewStaffRecordedMarkRelease(SchoolMembership school,
      StaffMarkStudent student,{required CancelToken cancel})async{
    if(!canReviewStaffRecordedMarkRelease(school,student))throw _forbidden;
    final AccessLease lease;
    try{lease=await _session.access();}on NoWorkspaceSession{throw _signedOut;}
    final review=await _markReleaseRun(school,student,lease,cancel,(reader)async{
      // Same exact opaque school/exam/student fence as private correction.
      final fence=_markCorrectionFence(),key=fence.key(reader.path),epoch=fence.epoch(key);
      if(!fence.mayReview(key))throw _forbidden;
      final basis=await reader.exact();
      if(basis.approved!=basis.version||basis.released==basis.version||basis.revision>=9007199254740991||
          !identical(fence,_markCorrectionFence())||!fence.mayReview(key)||fence.epoch(key)!=epoch){
        throw _forbidden;
      }
      return ReviewedStaffRecordedMarkRelease._(school,student,lease,fence,key,epoch,basis);
    });
    try{review._unregister=_session.registerAccessCleanup(lease,review.forget);return review;}
    on NoWorkspaceSession{review.forget();throw _signedOut;}
  }

  bool _matchesMarkRelease(_MarkCorrectionRecord basis,_MarkCorrectionRecord result)=>
    result.revision==basis.revision+1&&result.version==basis.version&&result.approved==basis.version&&
    result.released==basis.version&&result.status==basis.status&&result.points==basis.points&&
    result.maximum==basis.maximum&&result.grade==basis.grade;

  void _markReleaseObserve(ReviewedStaffRecordedMarkRelease review,_MarkCorrectionRecord basis,
      _MarkCorrectionRecord result){
    final match=_matchesMarkRelease(basis,result);
    if(result.revision>basis.revision+1||(result.revision==basis.revision+1&&!match)){
      review._contradicted=true;
    }
    if(review._contradicted||!match||!identical(review._basis,basis))throw _invalid;
  }

  Future<StaffRecordedMarkReleaseOutcome> confirmStaffRecordedMarkRelease(SchoolMembership school,
      StaffMarkStudent student,ReviewedStaffRecordedMarkRelease review,{required CancelToken cancel})async{
    final basis=review._basis;
    if(basis==null||review._sent||review._busy||!_markReleaseCurrent(school,student,review)||
        !review._fence.mayReview(review._key)||review._fence.epoch(review._key)!=review._epoch){
      return StaffRecordedMarkReleaseOutcome.notSent;
    }
    review._busy=true;
    try{
      final outcome=await _markReleaseRun(school,student,review._lease,cancel,(reader)async{
        if(await reader.exact()!=basis||review._key!=review._fence.key(reader.path)){
          return StaffRecordedMarkReleaseOutcome.notSent;
        }
        await reader.prove();
        final result=await reader.release(basis,(){
          reader.current();
          if(review._sent||!identical(review._basis,basis)||!_markReleaseCurrent(school,student,review)||
              !review._fence.reserve(review._key,review._epoch)){
            throw _forbidden;
          }
          review._sent=true;
        });
        _markReleaseObserve(review,basis,result);
        _markReleaseObserve(review,basis,await reader.exact());
        return StaffRecordedMarkReleaseOutcome.recorded;
      });
      if(outcome==StaffRecordedMarkReleaseOutcome.recorded&&!review._contradicted&&
          _markReleaseCurrent(school,student,review)&&identical(review._basis,basis)){
        review._fence.recorded(review._key,review._epoch);
        return outcome;
      }
      return review._sent?StaffRecordedMarkReleaseOutcome.uncertain:outcome;
    }catch(_){return review._sent?StaffRecordedMarkReleaseOutcome.uncertain:StaffRecordedMarkReleaseOutcome.notSent;}
    finally{review._busy=false;}
  }
  Future<StaffRecordedMarkReleaseOutcome> checkStaffRecordedMarkRelease(SchoolMembership school,
      StaffMarkStudent student,ReviewedStaffRecordedMarkRelease review,{required CancelToken cancel})async{
    final basis=review._basis;
    if(basis==null||!review.mayCheck||!_markReleaseCurrent(school,student,review)){
      return StaffRecordedMarkReleaseOutcome.uncertain;
    }
    review._busy=true;
    try{
      final outcome=await _markReleaseRun(school,student,review._lease,cancel,(reader)async{
        _markReleaseObserve(review,basis,await reader.exact());
        return StaffRecordedMarkReleaseOutcome.observed;
      });
      return _markReleaseCurrent(school,student,review)&&identical(review._basis,basis)&&!review._contradicted
        ?outcome:StaffRecordedMarkReleaseOutcome.uncertain;
    }catch(_){return StaffRecordedMarkReleaseOutcome.uncertain;}
    finally{review._busy=false;}
  }
}
