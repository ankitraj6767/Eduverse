part of 'school_directory.dart';

enum AssignedReportApprovalOutcome {notSent,uncertain,recorded,observed}
final class _AssignedApprovalSnapshot{
  const _AssignedApprovalSnapshot(this.current,this.pointers);
  final _ReportAuthorSnapshot current;
  final StaffReviewPointers pointers;
  bool same(_AssignedApprovalSnapshot other)=>current.immutableEquals(other.current)&&pointers==other.pointers;
}

// Consume the exact bounded nested current object without reserializing its
// decimals, nulls or duplicate keys; reuse the existing strict draft parser.
String _approvalSnapshotObject(_StaffCategoryWire wire){
  wire._space();
  final start=wire._at;
  if(start>=wire._wire.length||wire._wire.codeUnitAt(start)!=0x7b)throw _invalid;
  final closing=<int>[];
  bool quoted=false,escaped=false;
  while(wire._at<wire._wire.length){
    final c=wire._wire.codeUnitAt(wire._at++);
    if(quoted){
      if(escaped){escaped=false;continue;}
      if(c==0x5c){escaped=true;continue;}
      if(c==0x22)quoted=false;
      continue;
    }
    if(c==0x22){quoted=true;continue;}
    if(c==0x7b||c==0x5b){closing.add(c==0x7b?0x7d:0x5d);if(closing.length>5)throw _invalid;}
    else if(c==0x7d||c==0x5d){
      if(closing.isEmpty||closing.removeLast()!=c)throw _invalid;
      if(closing.isEmpty)return wire._wire.substring(start,wire._at);
    }
  }
  throw _invalid;
}
_AssignedApprovalSnapshot _parseAssignedApproval(String raw){
  final wire=_StaffCategoryWire(raw);
  final fields=wire._object(2,(key)=>switch(key){
    'current'=>_parseReportAuthorSnapshot(_approvalSnapshotObject(wire)),
    'review'=>wire._object(3,(key)=>switch(key){
      'reviewRevision'=>wire._revision(),
      'approvedVersion'||'releasedVersion'=>_nullableMarkField(wire,wire._revision),
      _=>throw _invalid,
    }),
    _=>throw _invalid,
  });
  wire._end();
  final snapshot=fields['current'] as _ReportAuthorSnapshot,
    review=fields['review'] as Map<String,Object?>;
  int? pointer(String key){
    if(identical(review[key],_nilMark))return null;
    final n=review[key] as int;
    if(n<1||n>snapshot.version)throw _invalid;
    return n;
  }
  if(snapshot.version!=snapshot.cardRevision)throw _invalid;
  return _AssignedApprovalSnapshot(snapshot,(draft:snapshot.version,revision:review['reviewRevision'] as int,
    approved:pointer('approvedVersion'),released:pointer('releasedVersion')));
}
bool _matchesApprovedSnapshot(_AssignedApprovalSnapshot basis,_AssignedApprovalSnapshot observed)=>
  basis.current.immutableEquals(observed.current)&&
  observed.pointers==(draft:basis.pointers.draft,revision:basis.pointers.revision+1,
    approved:basis.pointers.draft,released:basis.pointers.released);

final class ReviewedAssignedReportApproval{
  ReviewedAssignedReportApproval._(this._school,this._cohort,this._learner,this._selected,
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
  List<String> get headings=>List.unmodifiable(_snapshot?.current.sections.map((s)=>s.heading)??const <String>[]);
  StaffDraftPreview? get preview{
    final snapshot=_snapshot?.current;
    if(snapshot==null)return null;
    return (
      templateLabel:snapshot.templateLabel,
      sections:List.unmodifiable(snapshot.sections.map((s)=>(kind:switch(s.kind){
        'EXAM_RESULTS'=>StaffDraftPreviewSection.results,'ATTENDANCE_SUMMARY'=>StaffDraftPreviewSection.attendance,
        'TEACHER_REMARKS'=>StaffDraftPreviewSection.teacherRemarks,
        'PRINCIPAL_REMARKS'=>StaffDraftPreviewSection.principalRemarks,_=>throw _invalid,
      },heading:s.heading))),
      exams:List.unmodifiable(snapshot.exams.map((e)=>(
        examTitle:e.examTitle,subjectLabel:e.subjectLabel,status:switch(e.status){
          'SCORED'=>'Scored','ABSENT'=>'Absent','EXEMPT'=>'Exempt',_=>throw _invalid,
        },points:e.points==null?null:_approvalPoints(e.points!),maximumPoints:_approvalPoints(e.maximum),gradeLabel:e.grade))),
      attendance:List.unmodifiable(snapshot.attendance.map((a)=>(status:a.status,recordedDays:a.recordedDays))),
      teacherRemarks:snapshot.teacher,principalRemarks:snapshot.principal,
    );
  }
  bool get mayCheck=>_snapshot!=null&&_attempted&&!_busy&&!_contradiction;
  void forget(){_unregister?.call();_unregister=null;_snapshot=null;}
}
String _approvalPoints(int minor)=>'${minor~/100}.${(minor%100).toString().padLeft(2,'0')}';
final _assignedApprovalFences=Expando<_LessonDraftFences>();

extension AssignedReportApprovalDirectory on SchoolDirectory{
  _LessonDraftFences _assignedApprovalFence(){
    var fence=_assignedApprovalFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_LessonDraftFences(_session.generation);_assignedApprovalFences[this]=fence;
    }
    return fence;
  }
  bool canReviewAssignedReportApproval(SchoolMembership school,StaffReviewCohort cohort,
      StaffReviewLearner learner,StaffReportReviewObservation selected)=>
    school.permissions.contains('reports.cards.approve')&&cohort._scope==_staffReviewScope(school)&&
    identical(learner._cohort,cohort)&&identical(selected._learner,learner)&&selected.canPreviewDraft&&
    selected.pointers.approved!=selected.pointers.draft&&selected.pointers.revision<_staffReviewVersionMax&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended;
  Future<ReviewedAssignedReportApproval> reviewAssignedReportApproval(SchoolMembership school,
      StaffReviewCohort cohort,StaffReviewLearner learner,StaffReportReviewObservation selected,
      {required CancelToken cancel})async{
    if(!canReviewAssignedReportApproval(school,cohort,learner,selected))throw _forbidden;
    final AccessLease lease;
    try{lease=await _session.access();}on NoWorkspaceSession{throw _signedOut;}
    final review=await _withStaffFollowupTransport(cancel,(request)async{
      final reader=_AssignedApprovalReader(this,school,cohort,learner,selected,lease,request);
      final fence=_assignedApprovalFence(),key=fence.key(reader.path),epoch=fence.epoch(key);
      if(!fence.mayReview(key))throw _forbidden;
      final snapshot=await reader.read();
      if(snapshot.pointers!=selected.pointers||!identical(fence,_assignedApprovalFence())||
          !fence.mayReview(key)||fence.epoch(key)!=epoch){
        throw _forbidden;
      }
      return ReviewedAssignedReportApproval._(school,cohort,learner,selected,lease,fence,key,epoch,snapshot);
    });
    try{review._unregister=_session.registerAccessCleanup(lease,review.forget);return review;}
    on NoWorkspaceSession{review.forget();throw _signedOut;}
  }
  bool _assignedApprovalCurrent(SchoolMembership school,StaffReviewCohort cohort,StaffReviewLearner learner,
      ReviewedAssignedReportApproval reviewed)=>
    identical(school,reviewed._school)&&identical(cohort,reviewed._cohort)&&identical(learner,reviewed._learner)&&
    _session.isCurrentBearer(reviewed._lease)&&identical(reviewed._fence,_assignedApprovalFence())&&reviewed._snapshot!=null;
  Future<AssignedReportApprovalOutcome> confirmAssignedReportApproval(SchoolMembership school,StaffReviewCohort cohort,
      StaffReviewLearner learner,ReviewedAssignedReportApproval reviewed,{required CancelToken cancel})async{
    final basis=reviewed._snapshot;
    if(basis==null||reviewed._busy||reviewed._attempted||!_assignedApprovalCurrent(school,cohort,learner,reviewed)||
        !reviewed._fence.mayReview(reviewed._key)||reviewed._fence.epoch(reviewed._key)!=reviewed._epoch){
      return AssignedReportApprovalOutcome.notSent;
    }
    reviewed._busy=true;
    try{
      final outcome=await _withStaffFollowupTransport(cancel,(request)async{
        final reader=_AssignedApprovalReader(this,school,cohort,learner,reviewed._selected,reviewed._lease,request);
        if(!basis.same(await reader.read()))return AssignedReportApprovalOutcome.notSent;
        if(!await checkStaffReportReviewIntent(school,cohort,learner,reviewed._selected,
            StaffReportReviewIntent.approval,cancel:request)){
          return AssignedReportApprovalOutcome.notSent;
        }
        await reader.authority();
        final receipt=await reader.write(basis,beforeSend:(){
          reader.current();
          if(!_assignedApprovalCurrent(school,cohort,learner,reviewed)||!identical(reviewed._snapshot,basis)||
              reviewed._attempted||!reviewed._fence.reserve(reviewed._key,reviewed._epoch)){
            throw _forbidden;
          }
          reviewed._attempted=true;
        });
        if(!_matchesApprovedSnapshot(basis,receipt)){
          if(receipt.pointers.revision>=basis.pointers.revision+1)reviewed._contradiction=true;
          throw _invalid;
        }
        final observed=await reader.read();
        if(!_matchesApprovedSnapshot(basis,observed)){
          if(observed.pointers.revision>=basis.pointers.revision+1)reviewed._contradiction=true;
          throw _invalid;
        }
        return AssignedReportApprovalOutcome.recorded;
      });
      if(outcome==AssignedReportApprovalOutcome.recorded&&_assignedApprovalCurrent(school,cohort,learner,reviewed)&&
          identical(reviewed._snapshot,basis)&&!reviewed._contradiction){
        reviewed._fence.recorded(reviewed._key,reviewed._epoch);return outcome;
      }
      return reviewed._attempted?AssignedReportApprovalOutcome.uncertain:outcome;
    }catch(_){return reviewed._attempted?AssignedReportApprovalOutcome.uncertain:AssignedReportApprovalOutcome.notSent;}
    finally{reviewed._busy=false;}
  }
  Future<AssignedReportApprovalOutcome> checkAssignedReportApproval(SchoolMembership school,StaffReviewCohort cohort,
      StaffReviewLearner learner,ReviewedAssignedReportApproval reviewed,{required CancelToken cancel})async{
    final basis=reviewed._snapshot;
    if(basis==null||!reviewed.mayCheck||!_assignedApprovalCurrent(school,cohort,learner,reviewed)){
      return AssignedReportApprovalOutcome.uncertain;
    }
    reviewed._busy=true;
    try{
      final observed=await _withStaffFollowupTransport(cancel,(request)=>
        _AssignedApprovalReader(this,school,cohort,learner,reviewed._selected,reviewed._lease,request).read());
      if(!_matchesApprovedSnapshot(basis,observed)){
        if(observed.pointers.revision>=basis.pointers.revision+1)reviewed._contradiction=true;
        return AssignedReportApprovalOutcome.uncertain;
      }
      return _assignedApprovalCurrent(school,cohort,learner,reviewed)&&identical(reviewed._snapshot,basis)&&!reviewed._contradiction
        ?AssignedReportApprovalOutcome.observed:AssignedReportApprovalOutcome.uncertain;
    }catch(_){return AssignedReportApprovalOutcome.uncertain;}
    finally{reviewed._busy=false;}
  }
}
final class _AssignedApprovalReader{
  _AssignedApprovalReader(this.directory,this.school,this.cohort,this.learner,this.selected,this.lease,this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final StaffReviewCohort cohort;
  final StaffReviewLearner learner;
  final StaffReportReviewObservation selected;
  final AccessLease lease;
  final CancelToken request;
  String get path=>'/api/v1/schools/${_comparisonId(school.id)}/academic-years/${_comparisonId(cohort._year)}/terms/'
    '${_comparisonId(cohort._position.$1)}/students/${_comparisonId(learner._id)}/report-card/review';
  void current(){
    if(request.isCancelled||!directory._session.isCurrentBearer(lease)||
        cohort._scope!=directory._staffReviewScope(school)||!identical(learner._cohort,cohort)||
        !identical(selected._learner,learner)||!school.permissions.contains('reports.cards.approve')){
      throw _forbidden;
    }
  }
  Future<void> live()async{
    current();
    try{if((await directory._session.access()).token!=lease.token)throw _signedOut;}
    on NoWorkspaceSession{throw _signedOut;}
    current();
  }
  Future<void> authority()async{
    await live();
    final rows=await directory._readMemberships(cancel:request,retryUnauthorized:false,requireCompleteResponse:true,exactPrivateJson:true);
    await live();
    final exact=rows.where((r)=>r.id==school.id);
    if(rows.map((r)=>_comparisonId(r.id)).toSet().length!=rows.length||exact.length!=1||
        !exact.single.permissions.contains('reports.cards.approve')||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){
      throw _forbidden;
    }
  }
  Future<StaffReportReviewObservation> status()async{
    await authority();
    final now=await directory.staffReportReviewStatus(school,cohort,learner,cancel:request);
    await authority();
    if(now._card!=selected._card||!now.canPreviewDraft)throw _forbidden;
    return now;
  }
  Future<_AssignedApprovalSnapshot> wire({Map<String,Object>? data,void Function()? beforeSend})async{
    ResponseBody? remaining;
    try{
      await live();
      if(data!=null){if(beforeSend==null)throw _invalid;beforeSend();}
      final reply=await directory._dio.request<ResponseBody>(path,data:data,cancelToken:request,
        options:Options(method:data==null?'GET':'PUT',responseType:ResponseType.stream,
          contentType:data==null?null:Headers.jsonContentType,followRedirects:false,
          receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;
      await live();
      final envelope=_reportAuthorEnvelope(reply.headers,_reportAuthorMax,false),stream=remaining;
      if(stream==null)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(stream.stream,maxBytes:_reportAuthorMax,ensureCurrent:current,abort:request.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      await live();
      return _parseAssignedApproval(raw);
    }on DioException catch(error){
      await live();throw switch(error.response?.statusCode){401=>_signedOut,403||404||409=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{final body=remaining;if(body!=null){await body.stream.listen((_){}).cancel();}}
  }
  Future<_AssignedApprovalSnapshot> read()async{
    final before=await status(),snapshot=await wire(),after=await status();
    if(snapshot.current.id!=_comparisonId(selected._card)||before.pointers!=snapshot.pointers||after.pointers!=snapshot.pointers){
      throw _forbidden;
    }
    return snapshot;
  }
  Future<_AssignedApprovalSnapshot> write(_AssignedApprovalSnapshot basis,{required void Function() beforeSend})async{
    final result=await wire(data:{'action':'APPROVE','expectedReviewRevision':basis.pointers.revision,
      'version':basis.pointers.draft},beforeSend:beforeSend);
    await authority();return result;
  }
}
