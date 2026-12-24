part of 'school_directory.dart';

enum StaffMarkCorrectionOutcome { notSent, uncertain, recorded, observed }
typedef _MarkCorrectionRecord=({int revision,int version,int? approved,int? released,
  StaffRecordedMarkStatus status,int? points,int maximum,String? grade});

_MarkCorrectionRecord _markCorrectionRecord(String raw,int maximum){
  final wire=_StaffCategoryWire(raw);
  final row=wire._object(8,(key)=>switch(key){
    'revision'||'version'=>wire._revision(),
    'approvedVersion'||'releasedVersion'=>_nullableMarkField(wire,wire._revision),
    'points'=>_nullableMarkField(wire,()=>_readMarkPoints(wire)),
    'maximumPoints'=>_readMarkPoints(wire),
    'gradeLabel'=>_nullableMarkField(wire,wire._string),
    'status'=>wire._string(),_=>throw _invalid,
  });
  wire._end();
  final revision=row['revision'] as int,version=row['version'] as int;
  final approved=row['approvedVersion'] is int?row['approvedVersion'] as int:null;
  final released=row['releasedVersion'] is int?row['releasedVersion'] as int:null;
  final points=row['points'] is int?row['points'] as int:null;
  final grade=row['gradeLabel'] is String?row['gradeLabel'] as String:null;
  final status=switch(row['status']){
    'SCORED'=>StaffRecordedMarkStatus.scored,'ABSENT'=>StaffRecordedMarkStatus.absent,
    'EXEMPT'=>StaffRecordedMarkStatus.exempt,_=>throw _invalid,
  };
  if(version<1||revision<version||row['maximumPoints']!=maximum||
    (approved!=null&&approved!=version)||(released!=null&&(released<1||released>version||
      (released==version&&approved!=version)))||
    ((status==StaffRecordedMarkStatus.scored)!=(points!=null))||(points!=null&&points>maximum)||
    (grade!=null&&(points==null||grade.trim().isEmpty||grade.length>24||!_wellFormedCurriculumAuthorUnicode(grade)))){
    throw _invalid;
  }
  return (revision:revision,version:version,approved:approved,released:released,status:status,
    points:points,maximum:maximum,grade:grade);
}

final class ReviewedStaffMarkCorrection{
  ReviewedStaffMarkCorrection._(this._school,this._student,this._lease,this._fence,this._key,this._epoch,this._basis);
  final SchoolMembership _school;
  final StaffMarkStudent _student;
  final AccessLease _lease;
  final _LessonDraftFences _fence;
  final int _key,_epoch;
  _MarkCorrectionRecord? _basis;
  void Function()? _unregister;
  String? get studentName=>_basis==null?null:_student.name;
  String? get examTitle=>_basis==null?null:_student._exam.title;
  int? get version=>_basis?.version;
  int? get revision=>_basis?.revision;
  StaffRecordedMarkStatus? get status=>_basis?.status;
  String? get points=>_basis?.points==null?null:_displayMarkPoints(_basis!.points!);
  String? get maximum=>_basis==null?null:_displayMarkPoints(_basis!.maximum);
  int? get releasedVersion=>_basis?.released;
  bool get approved=>_basis?.approved!=null;
  void forget(){_unregister?.call();_unregister=null;_basis=null;}
}

final class StaffMarkCorrectionIntent{
  StaffMarkCorrectionIntent._(this._review,this.status,this._points);
  final ReviewedStaffMarkCorrection _review;
  final StaffRecordedMarkStatus status;
  final int? _points;
  bool _busy=false,_sent=false,_contradicted=false;
  _MarkCorrectionRecord? _receipt;
  String? get points=>_review._basis==null||_points==null?null:_displayMarkPoints(_points);
  bool get mayCheck=>_review._basis!=null&&_sent&&!_busy&&!_contradicted;
}

final _markCorrectionFences=Expando<_LessonDraftFences>();
final class _MarkCorrectionReader{
  _MarkCorrectionReader(this.directory,this.school,this.student,this.lease,this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final StaffMarkStudent student;
  final AccessLease lease;
  final CancelToken request;
  StaffMarkExam get exam=>student._exam;
  String get path=>'/api/v1/schools/${_comparisonId(school.id)}/exam-sessions/${_comparisonId(exam._id)}/students/${_comparisonId(student._id)}/mark';
  void current(){
    if(request.isCancelled||!directory._session.isCurrentBearer(lease)||
        !directory.canReviewStaffMarkCorrection(school,student)){
      throw _forbidden;
    }
  }
  Future<void> authority()async{
    current();
    final members=await directory._readMemberships(cancel:request,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    current();
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
      exact.length!=1||!exact.single.permissions.contains('exams.marks.enter')||
      exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){
      throw _forbidden;
    }
  }
  Future<void> prove()async{
    await authority();
    final verifiedExam=await directory._reproveMarkExam(school,exam,lease,request);
    current();
    final verifiedStudent=await directory._reproveMarkStudent(school,verifiedExam,student,request);
    current();
    if(verifiedStudent.name!=student.name||verifiedStudent._id!=student._id||verifiedStudent._mode!=student._mode){
      throw _forbidden;
    }
    await authority();
  }
  Future<_MarkCorrectionRecord> wire({Map<String,Object?>? body,void Function()? beforeWrite})async{
    const bound=4096;
    ResponseBody? remaining;
    try{
      current();
      if(body!=null){
        if(beforeWrite==null) throw _invalid;
        beforeWrite();
      }
      final reply=await directory._dio.request<ResponseBody>(path,data:body,cancelToken:request,
        options:Options(method:body==null?'GET':'PUT',responseType:ResponseType.stream,
          contentType:body==null?null:Headers.jsonContentType,followRedirects:false,
          receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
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
      final record=_markCorrectionRecord(raw,exam._maximum!);
      current();
      return record;
    }on DioException catch(error){
      current();
      throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{final body=remaining;if(body!=null){await body.stream.listen((_){}).cancel();}}
  }
  Future<_MarkCorrectionRecord> exact()async{
    await prove();
    final result=await wire();
    await prove();
    current();
    return result;
  }
}

extension StaffRecordedMarkCorrectionDirectory on SchoolDirectory{
  bool canReviewStaffMarkCorrection(SchoolMembership school,StaffMarkStudent student)=>
    school.permissions.contains('exams.marks.enter')&&student._mode=='LEGACY'&&student._exam._scope==_recordedMarkScope(school)&&
    student._exam.hasPolicy&&student._exam.state!=StaffExamScheduleState.cancelled&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended;

  _LessonDraftFences _markCorrectionFence(){
    var fence=_markCorrectionFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_LessonDraftFences(_session.generation);_markCorrectionFences[this]=fence;
    }
    return fence;
  }
  bool _markCorrectionCurrent(SchoolMembership school,StaffMarkStudent student,ReviewedStaffMarkCorrection review)=>
    identical(school,review._school)&&identical(student,review._student)&&review._basis!=null&&
    canReviewStaffMarkCorrection(school,student)&&_session.isCurrentBearer(review._lease)&&
    identical(review._fence,_markCorrectionFence());

  Future<T> _markCorrectionRun<T>(SchoolMembership school,StaffMarkStudent student,AccessLease lease,
      CancelToken cancel,Future<T> Function(_MarkCorrectionReader) use)=>
    _withStaffFollowupTransport(cancel,(request)async{
      final reader=_MarkCorrectionReader(this,school,student,lease,request);
      reader.current();
      final result=await use(reader);
      reader.current();
      return result;
    });

  Future<ReviewedStaffMarkCorrection> reviewStaffMarkCorrection(SchoolMembership school,StaffMarkStudent student,
      {required CancelToken cancel})async{
    if(!canReviewStaffMarkCorrection(school,student))throw _forbidden;
    final AccessLease lease;
    try{lease=await _session.access();}on NoWorkspaceSession{throw _signedOut;}
    final review=await _markCorrectionRun(school,student,lease,cancel,(reader)async{
      final fence=_markCorrectionFence(),key=fence.key(reader.path),epoch=fence.epoch(key);
      if(!fence.mayReview(key))throw _forbidden;
      final basis=await reader.exact();
      if(basis.revision>=9007199254740991||!identical(fence,_markCorrectionFence())||
          fence.epoch(key)!=epoch||!fence.mayReview(key)){
        throw _forbidden;
      }
      return ReviewedStaffMarkCorrection._(school,student,lease,fence,key,epoch,basis);
    });
    try{review._unregister=_session.registerAccessCleanup(lease,review.forget);return review;}
    on NoWorkspaceSession{review.forget();throw _signedOut;}
  }

  StaffMarkCorrectionIntent? prepareStaffMarkCorrection(ReviewedStaffMarkCorrection review,
      StaffRecordedMarkStatus status,String text){
    final basis=review._basis;
    if(basis==null||!_markCorrectionCurrent(review._school,review._student,review)||
      !review._fence.mayReview(review._key)||review._fence.epoch(review._key)!=review._epoch){
      return null;
    }
    int? points;
    if(status==StaffRecordedMarkStatus.scored){
      if(_recordedPointsPattern.stringMatch(text)!=text)return null;
      final parts=text.split('.');
      points=int.parse(parts[0])*100+(parts.length==1?0:int.parse(parts[1].padRight(2,'0')));
      if(points>basis.maximum)return null;
    }else if(text.isNotEmpty){return null;}
    if(status==basis.status&&points==basis.points)return null;
    return StaffMarkCorrectionIntent._(review,status,points);
  }
  bool _correctedMarkMatches(_MarkCorrectionRecord basis,StaffMarkCorrectionIntent intent,_MarkCorrectionRecord result)=>
    result.revision==basis.revision+1&&result.version==basis.version+1&&result.approved==null&&
    result.released==basis.released&&result.maximum==basis.maximum&&
    result.status==intent.status&&result.points==intent._points;

  void _markCorrectionObserve(_MarkCorrectionRecord basis,StaffMarkCorrectionIntent intent,_MarkCorrectionRecord result){
    final matches=_correctedMarkMatches(basis,intent,result);
    if(result.revision>basis.revision+1||(result.revision==basis.revision+1&&
       (!matches||(intent._receipt!=null&&intent._receipt!=result)))){
      intent._contradicted=true;
    }
    if(intent._contradicted||!matches)throw _invalid;
  }

  Future<StaffMarkCorrectionOutcome> confirmStaffMarkCorrection(SchoolMembership school,StaffMarkStudent student,
      StaffMarkCorrectionIntent intent,{required CancelToken cancel})async{
    final review=intent._review,basis=review._basis;
    if(basis==null||intent._busy||intent._sent||!_markCorrectionCurrent(school,student,review)||
       !review._fence.mayReview(review._key)||review._fence.epoch(review._key)!=review._epoch){
      return StaffMarkCorrectionOutcome.notSent;
    }
    intent._busy=true;
    try{
      final result=await _markCorrectionRun(school,student,review._lease,cancel,(reader)async{
        if(await reader.exact()!=basis||review._key!=review._fence.key(reader.path)){
          return StaffMarkCorrectionOutcome.notSent;
        }
        await reader.prove();
        final received=await reader.wire(body:{
          'status':intent.status.name.toUpperCase(),'points':intent._points==null?null:intent._points/100,
          'expectedRevision':basis.revision,
        },beforeWrite:(){
          reader.current();
          if(intent._sent||!identical(review._basis,basis)||!_markCorrectionCurrent(school,student,review)||
              !review._fence.reserve(review._key,review._epoch)){
            throw _forbidden;
          }
          intent._sent=true;
        });
        _markCorrectionObserve(basis,intent,received);
        intent._receipt=received;
        _markCorrectionObserve(basis,intent,await reader.exact());
        return StaffMarkCorrectionOutcome.recorded;
      });
      if(result==StaffMarkCorrectionOutcome.recorded&&!intent._contradicted&&
         _markCorrectionCurrent(school,student,review)&&identical(review._basis,basis)){
        review._fence.recorded(review._key,review._epoch);
        return result;
      }
      return intent._sent?StaffMarkCorrectionOutcome.uncertain:result;
    }catch(_){return intent._sent?StaffMarkCorrectionOutcome.uncertain:StaffMarkCorrectionOutcome.notSent;}
    finally{intent._busy=false;}
  }
  Future<StaffMarkCorrectionOutcome> checkStaffMarkCorrection(SchoolMembership school,StaffMarkStudent student,
      StaffMarkCorrectionIntent intent,{required CancelToken cancel})async{
    final review=intent._review,basis=review._basis;
    if(basis==null||!intent.mayCheck||!_markCorrectionCurrent(school,student,review)){
      return StaffMarkCorrectionOutcome.uncertain;
    }
    intent._busy=true;
    try{
      final result=await _markCorrectionRun(school,student,review._lease,cancel,(reader)async{
        _markCorrectionObserve(basis,intent,await reader.exact());
        return StaffMarkCorrectionOutcome.observed;
      });
      return _markCorrectionCurrent(school,student,review)&&identical(review._basis,basis)&&!intent._contradicted
        ?result:StaffMarkCorrectionOutcome.uncertain;
    }catch(_){return StaffMarkCorrectionOutcome.uncertain;}
    finally{intent._busy=false;}
  }
}
