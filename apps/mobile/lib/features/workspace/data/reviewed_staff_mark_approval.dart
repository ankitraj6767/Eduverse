part of 'school_directory.dart';

enum StaffRecordedMarkApprovalOutcome { notSent, uncertain, recorded, observed }

final class ReviewedStaffRecordedMarkApproval{
  ReviewedStaffRecordedMarkApproval._(this._school,this._student,this._lease,this._fence,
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
// ENTER as approval authority. Only this explicit APPROVE command is added.
final class _MarkApprovalReader extends _MarkCorrectionReader{
  _MarkApprovalReader(super.directory,super.school,super.student,super.lease,super.request);
  @override
  void current(){
    if(request.isCancelled||!directory._session.isCurrentBearer(lease)||
        !directory.canReviewStaffRecordedMarkApproval(school,student)){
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
        exact.length!=1||!exact.single.permissions.contains('exams.marks.approve')||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){
      throw _forbidden;
    }
  }
  Future<_MarkCorrectionRecord> approve(_MarkCorrectionRecord basis,void Function() beforeWrite)async{
    const bound=4096;
    ResponseBody? remaining;
    try{
      current();
      beforeWrite();
      final reply=await directory._dio.put<ResponseBody>('$path/state',
        data:{'action':'APPROVE','expectedRevision':basis.revision,'version':basis.version},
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

extension StaffRecordedMarkApprovalDirectory on SchoolDirectory{
  bool canReviewStaffRecordedMarkApproval(SchoolMembership school,StaffMarkStudent student)=>
    school.permissions.contains('exams.marks.approve')&&student._mode=='LEGACY'&&
    student._exam._scope==_recordedMarkScope(school)&&student._exam.hasPolicy&&
    student._exam.state!=StaffExamScheduleState.cancelled&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended;
  bool _markApprovalCurrent(SchoolMembership school,StaffMarkStudent student,ReviewedStaffRecordedMarkApproval review)=>
    identical(school,review._school)&&identical(student,review._student)&&review._basis!=null&&
    canReviewStaffRecordedMarkApproval(school,student)&&_session.isCurrentBearer(review._lease)&&
    identical(review._fence,_markCorrectionFence());

  Future<T> _markApprovalRun<T>(SchoolMembership school,StaffMarkStudent student,AccessLease lease,
      CancelToken cancel,Future<T> Function(_MarkApprovalReader) use)=>
    _withStaffFollowupTransport(cancel,(request)async{
      final reader=_MarkApprovalReader(this,school,student,lease,request);
      reader.current();
      final result=await use(reader);
      reader.current();
      return result;
    });

  Future<ReviewedStaffRecordedMarkApproval> reviewStaffRecordedMarkApproval(SchoolMembership school,
      StaffMarkStudent student,{required CancelToken cancel})async{
    if(!canReviewStaffRecordedMarkApproval(school,student))throw _forbidden;
    final AccessLease lease;
    try{lease=await _session.access();}on NoWorkspaceSession{throw _signedOut;}
    final review=await _markApprovalRun(school,student,lease,cancel,(reader)async{
      // Same exact opaque school/exam/student fence as private correction.
      final fence=_markCorrectionFence(),key=fence.key(reader.path),epoch=fence.epoch(key);
      if(!fence.mayReview(key))throw _forbidden;
      final basis=await reader.exact();
      if(basis.approved!=null||basis.revision>=9007199254740991||
          !identical(fence,_markCorrectionFence())||!fence.mayReview(key)||fence.epoch(key)!=epoch){
        throw _forbidden;
      }
      return ReviewedStaffRecordedMarkApproval._(school,student,lease,fence,key,epoch,basis);
    });
    try{review._unregister=_session.registerAccessCleanup(lease,review.forget);return review;}
    on NoWorkspaceSession{review.forget();throw _signedOut;}
  }

  bool _matchesMarkApproval(_MarkCorrectionRecord basis,_MarkCorrectionRecord result)=>
    result.revision==basis.revision+1&&result.version==basis.version&&result.approved==basis.version&&
    result.released==basis.released&&result.status==basis.status&&result.points==basis.points&&
    result.maximum==basis.maximum&&result.grade==basis.grade;

  void _markApprovalObserve(ReviewedStaffRecordedMarkApproval review,_MarkCorrectionRecord basis,
      _MarkCorrectionRecord result){
    final match=_matchesMarkApproval(basis,result);
    if(result.revision>basis.revision+1||(result.revision==basis.revision+1&&!match)){
      review._contradicted=true;
    }
    if(review._contradicted||!match||!identical(review._basis,basis))throw _invalid;
  }

  Future<StaffRecordedMarkApprovalOutcome> confirmStaffRecordedMarkApproval(SchoolMembership school,
      StaffMarkStudent student,ReviewedStaffRecordedMarkApproval review,{required CancelToken cancel})async{
    final basis=review._basis;
    if(basis==null||review._sent||review._busy||!_markApprovalCurrent(school,student,review)||
        !review._fence.mayReview(review._key)||review._fence.epoch(review._key)!=review._epoch){
      return StaffRecordedMarkApprovalOutcome.notSent;
    }
    review._busy=true;
    try{
      final outcome=await _markApprovalRun(school,student,review._lease,cancel,(reader)async{
        if(await reader.exact()!=basis||review._key!=review._fence.key(reader.path)){
          return StaffRecordedMarkApprovalOutcome.notSent;
        }
        await reader.prove();
        final result=await reader.approve(basis,(){
          reader.current();
          if(review._sent||!identical(review._basis,basis)||!_markApprovalCurrent(school,student,review)||
              !review._fence.reserve(review._key,review._epoch)){
            throw _forbidden;
          }
          review._sent=true;
        });
        _markApprovalObserve(review,basis,result);
        _markApprovalObserve(review,basis,await reader.exact());
        return StaffRecordedMarkApprovalOutcome.recorded;
      });
      if(outcome==StaffRecordedMarkApprovalOutcome.recorded&&!review._contradicted&&
          _markApprovalCurrent(school,student,review)&&identical(review._basis,basis)){
        review._fence.recorded(review._key,review._epoch);
        return outcome;
      }
      return review._sent?StaffRecordedMarkApprovalOutcome.uncertain:outcome;
    }catch(_){return review._sent?StaffRecordedMarkApprovalOutcome.uncertain:StaffRecordedMarkApprovalOutcome.notSent;}
    finally{review._busy=false;}
  }
  Future<StaffRecordedMarkApprovalOutcome> checkStaffRecordedMarkApproval(SchoolMembership school,
      StaffMarkStudent student,ReviewedStaffRecordedMarkApproval review,{required CancelToken cancel})async{
    final basis=review._basis;
    if(basis==null||!review.mayCheck||!_markApprovalCurrent(school,student,review)){
      return StaffRecordedMarkApprovalOutcome.uncertain;
    }
    review._busy=true;
    try{
      final outcome=await _markApprovalRun(school,student,review._lease,cancel,(reader)async{
        _markApprovalObserve(review,basis,await reader.exact());
        return StaffRecordedMarkApprovalOutcome.observed;
      });
      return _markApprovalCurrent(school,student,review)&&identical(review._basis,basis)&&!review._contradicted
        ?outcome:StaffRecordedMarkApprovalOutcome.uncertain;
    }catch(_){return StaffRecordedMarkApprovalOutcome.uncertain;}
    finally{review._busy=false;}
  }
}
