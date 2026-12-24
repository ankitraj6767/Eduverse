part of 'school_directory.dart';

enum ManualPlacementOutcome {notSent,uncertain,recorded,observed}

final class _ManualPlacementScope {
  const _ManualPlacementScope(this.school,this.student,this.lease,this.studentRevision);
  final SchoolMembership school;
  final StudentPlacementLink student;
  final AccessLease lease;
  final int studentRevision;
}

final class ManualPlacementYears {
  const ManualPlacementYears._(this._scope,this.years);
  final _ManualPlacementScope _scope;
  final List<AcademicYear> years;
}

final class ManualPlacementClasses {
  const ManualPlacementClasses._(this._scope,this.year,this.classes);
  final _ManualPlacementScope _scope;
  final AcademicYear year;
  final List<AcademicClass> classes;
}

final class _ManualPlacementTarget {
  const _ManualPlacementTarget(this._scope,this.year,this.course);
  final _ManualPlacementScope _scope;
  final AcademicYear year;
  final AcademicClass course;
}

final class ReviewedManualPlacement {
  ReviewedManualPlacement._(this._target,this.alreadyRecorded);
  _ManualPlacementTarget? _target;
  final bool alreadyRecorded;
  bool _started=false,_sent=false;
  bool get mayCheck=>_target!=null&&_sent;
  String get yearLabel=>_target?.year.label??'';
  DateTime? get startsOn=>_target?.year.startsOn;
  DateTime? get endsOn=>_target?.year.endsOn;
  String get classLabel=>_target?.course.label??'';
  String get section=>_target?.course.section??'';
  void forget(){_target=null;}
}

final class _ManualPlacementFence {
  _ManualPlacementFence(this.generation);
  final int generation;
  final salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final attempted=<int>{};
  int key(_ManualPlacementTarget target)=>Object.hash(salt,target._scope.school.id,
    target._scope.student._studentId,target.year.id);
  bool available(int key)=>attempted.length<2048&&!attempted.contains(key);
  bool claim(int key)=>available(key)&&attempted.add(key);
}
final _manualPlacementFences=Expando<_ManualPlacementFence>();

extension ReviewedManualPlacementDirectory on SchoolDirectory {
  bool _manualPlacementGrant(SchoolMembership school)=>school.canReadAcademics&&
    school.canReadStudents&&school.permissions.contains('academics.manage');
  bool canReviewManualPlacement(SchoolMembership school,StudentPlacementLink student)=>
    _manualPlacementGrant(school)&&_session.phase==SessionPhase.signedIn&&
    !_session.protectedReadsSuspended&&student._scope==_placementScope(school);
  _ManualPlacementFence _manualPlacementFence(){
    var fence=_manualPlacementFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_ManualPlacementFence(_session.generation);_manualPlacementFences[this]=fence;
    }
    return fence;
  }
  void _manualPlacementCurrent(SchoolMembership school,StudentPlacementLink student,AccessLease lease,CancelToken cancel){
    if(cancel.isCancelled||!_session.isCurrent(lease))throw _signedOut;
    if(!canReviewManualPlacement(school,student))throw _forbidden;
  }
  Future<void> _manualPlacementLive(SchoolMembership school,StudentPlacementLink student,AccessLease lease,CancelToken cancel)async{
    _manualPlacementCurrent(school,student,lease,cancel);
    try{if((await _session.access()).token!=lease.token)throw _signedOut;}
    on NoWorkspaceSession{throw _signedOut;}
    _manualPlacementCurrent(school,student,lease,cancel);
  }
  Future<void> _manualPlacementMembership(SchoolMembership school,StudentPlacementLink student,AccessLease lease,CancelToken cancel)async{
    await _manualPlacementLive(school,student,lease,cancel);
    final members=await _readMemberships(cancel:cancel,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await _manualPlacementLive(school,student,lease,cancel);
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
        exact.length!=1||!_manualPlacementGrant(exact.single)||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){
      throw _forbidden;
    }
  }
  Future<String> _manualPlacementWire(SchoolMembership school,StudentPlacementLink student,AccessLease lease,
      CancelToken cancel,String path,{String method='GET',Map<String,Object>? data,int max=4096,void Function()? beforeSend})async{
    ResponseBody? remaining;
    try{
      await _manualPlacementLive(school,student,lease,cancel);
      beforeSend?.call();
      final reply=await _dio.request<ResponseBody>(path,data:data,cancelToken:cancel,
        options:Options(method:method,responseType:ResponseType.stream,followRedirects:false,
          receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
          contentType:data==null?null:Headers.jsonContentType,headers:{'Authorization':'Bearer ${lease.token}',
            'Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;
      await _manualPlacementLive(school,student,lease,cancel);
      final envelope=_classCreationEnvelope(reply.headers,max),body=remaining;
      if(reply.statusCode!=200||body==null)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:max,
        ensureCurrent:()=>_manualPlacementCurrent(school,student,lease,cancel),abort:cancel.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      await _manualPlacementLive(school,student,lease,cancel);
      return raw;
    }on DioException catch(error){
      await _manualPlacementLive(school,student,lease,cancel);
      throw switch(error.response?.statusCode){401=>_signedOut,403||404||409=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{
      final body=remaining;
      if(body!=null){await body.stream.listen((_){}).cancel();}
    }
  }
  Future<int> _manualPlacementIdentity(SchoolMembership school,StudentPlacementLink student,AccessLease lease,CancelToken cancel)async{
    await _manualPlacementMembership(school,student,lease,cancel);
    final raw=await _manualPlacementWire(school,student,lease,cancel,
      '/api/v1/schools/${_comparisonId(school.id)}/students/${_comparisonId(student._studentId)}');
    final wire=_StaffCategoryWire(raw);
    final row=wire._object(4,(key)=>switch(key){
      'id'||'displayName'||'studentNumber'=>wire._string(),'revision'=>wire._revision(),_=>throw _invalid,
    });
    wire._end();
    if(_comparisonId(row['id'])!=student._studentId||row['displayName']!=student.displayName||
        row['studentNumber']!=student.studentNumber){
      throw _forbidden;
    }
    await _manualPlacementMembership(school,student,lease,cancel);
    return row['revision']! as int;
  }
  Future<void> _proveManualPlacement(_ManualPlacementScope scope,CancelToken cancel)async{
    if(await _manualPlacementIdentity(scope.school,scope.student,scope.lease,cancel)!=scope.studentRevision){
      throw _forbidden;
    }
  }
  void _manualPlacementTargetCurrent(_ManualPlacementTarget target,CancelToken cancel){
    final scope=target._scope;
    _manualPlacementCurrent(scope.school,scope.student,scope.lease,cancel);
    if(target.year._discoveryScope!=_academicDiscoveryScope(scope.school)||
        !_matchesClass(scope.school,target.year,target.course)||
        !identical(target.course._selectedYear,target.year)){
      throw _forbidden;
    }
  }
  String _placementCataloguePath(SchoolMembership s)=>'/api/v1/schools/${_comparisonId(s.id)}/academic-years';
  String _manualPlacementPath(_ManualPlacementTarget t)=>'${_placementCataloguePath(t._scope.school)}/${_comparisonId(t.year.id)}/students/${_comparisonId(t._scope.student._studentId)}/placement';

  Future<ManualPlacementYears> manualPlacementYears(SchoolMembership school,StudentPlacementLink student,
      {required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request)async{
      if(!canReviewManualPlacement(school,student))throw _forbidden;
      final lease=await _session.access();
      final scope=_ManualPlacementScope(school,student,lease,await _manualPlacementIdentity(school,student,lease,request));
      final raw=await _manualPlacementWire(school,student,lease,request,_placementCataloguePath(school),max:128*1024);
      final wire=_StaffCategoryWire(raw),ids=<String>{};
      final rows=wire._comparisonArray(200,(){
        final row=wire._object(4,(key)=>switch(key){
          'id'||'label'||'startsOn'||'endsOn'=>wire._string(),_=>throw _invalid,
        });
        if(!ids.add(_comparisonId(row['id'])))throw _invalid;
        return AcademicYear._parse(_academicDiscoveryScope(school),school.id,row);
      });
      wire._end();
      await _proveManualPlacement(scope,request);
      return ManualPlacementYears._(scope,List.unmodifiable(rows));
    });

  Future<ManualPlacementClasses> manualPlacementClasses(SchoolMembership school,StudentPlacementLink student,
      ManualPlacementYears choices,AcademicYear year,{required CancelToken cancel})=>
    _withStaffFollowupTransport(cancel,(request)async{
      final scope=choices._scope;
      if(!identical(scope.school,school)||!identical(scope.student,student)||!choices.years.contains(year)||
          year._discoveryScope!=_academicDiscoveryScope(school)){
        throw _forbidden;
      }
      await _proveManualPlacement(scope,request);
      final raw=await _manualPlacementWire(school,student,scope.lease,request,
        '${_placementCataloguePath(school)}/${_comparisonId(year.id)}/classes',max:256*1024);
      final wire=_StaffCategoryWire(raw),ids=<String>{};
      final rows=wire._comparisonArray(400,(){
        final row=wire._object(4,(key)=>switch(key){
          'id'||'yearId'||'label'||'section'=>wire._string(),_=>throw _invalid,
        });
        if(!ids.add(_comparisonId(row['id']))||_comparisonId(row['yearId'])!=year.id)throw _invalid;
        return AcademicClass._parse(year,row);
      });
      wire._end();
      await _proveManualPlacement(scope,request);
      return ManualPlacementClasses._(scope,year,List.unmodifiable(rows));
    });

  Future<bool> _readManualPlacementReview(_ManualPlacementTarget target,CancelToken request)async{
    final scope=target._scope,year=target.year,course=target.course;
    _manualPlacementTargetCurrent(target,request);
    await _proveManualPlacement(scope,request);
    final raw=await _manualPlacementWire(scope.school,scope.student,scope.lease,request,
      '${_manualPlacementPath(target)}/review',method:'POST',data:{'classId':_comparisonId(course.id)});
    final wire=_StaffCategoryWire(raw);
    final row=wire._object(10,(key)=>switch(key){
      'schoolId'||'studentId'||'yearId'||'yearLabel'||'startsOn'||'endsOn'||'classId'||'classLabel'||'section'||'observation'=>wire._string(),
      _=>throw _invalid,
    });
    wire._end();
    if(_comparisonId(row['schoolId'])!=scope.school.id||_comparisonId(row['studentId'])!=scope.student._studentId||
        _comparisonId(row['yearId'])!=year.id||_comparisonId(row['classId'])!=course.id||
        row['yearLabel']!=year.label||row['classLabel']!=course.label||row['section']!=course.section||
        _date(row,'startsOn')!=year.startsOn||_date(row,'endsOn')!=year.endsOn){
      throw _invalid;
    }
    final recorded=switch(row['observation']){
      'ABSENT_AT_REVIEW'=>false,'SAME_CLASS_RECORDED'=>true,_=>throw _invalid,
    };
    await _proveManualPlacement(scope,request);
    return recorded;
  }

  Future<ReviewedManualPlacement> reviewManualPlacement(SchoolMembership school,StudentPlacementLink student,
      ManualPlacementClasses choices,AcademicClass course,{required CancelToken cancel})=>
    _withStaffFollowupTransport(cancel,(request)async{
      final scope=choices._scope;
      if(!identical(scope.school,school)||!identical(scope.student,student)||!choices.classes.contains(course))throw _forbidden;
      final target=_ManualPlacementTarget(scope,choices.year,course);
      final recorded=await _readManualPlacementReview(target,request);
      if(!recorded&&!_manualPlacementFence().available(_manualPlacementFence().key(target)))throw _forbidden;
      return ReviewedManualPlacement._(target,recorded);
    });
  bool canConfirmManualPlacement(SchoolMembership school,StudentPlacementLink student,ReviewedManualPlacement review){
    final target=review._target;
    if(target==null||review._started||review.alreadyRecorded||!identical(target._scope.school,school)||
        !identical(target._scope.student,student)||!canReviewManualPlacement(school,student)||
        !_session.isCurrent(target._scope.lease)){
      return false;
    }
    final fence=_manualPlacementFence();
    return fence.available(fence.key(target));
  }
  void _checkManualPlacementTuple(_ManualPlacementTarget target,String raw){
    final wire=_StaffCategoryWire(raw);
    final row=wire._object(3,(key)=>switch(key){
      'studentId'||'yearId'||'classId'=>wire._string(),_=>throw _invalid,
    });
    wire._end();
    if(_comparisonId(row['studentId'])!=target._scope.student._studentId||
        _comparisonId(row['yearId'])!=target.year.id||_comparisonId(row['classId'])!=target.course.id){
      throw _invalid;
    }
  }
  Future<void> _observeManualPlacement(_ManualPlacementTarget target,CancelToken request)async{
    final scope=target._scope;
    _manualPlacementTargetCurrent(target,request);
    await _proveManualPlacement(scope,request);
    final raw=await _manualPlacementWire(scope.school,scope.student,scope.lease,request,
      '${_manualPlacementPath(target)}/recorded-observation',method:'POST',data:{'classId':target.course.id});
    _checkManualPlacementTuple(target,raw);
    if(!await _readManualPlacementReview(target,request))throw _invalid;
  }
  Future<ManualPlacementOutcome> confirmManualPlacement(SchoolMembership school,StudentPlacementLink student,
      ReviewedManualPlacement review,{required CancelToken cancel})async{
    final target=review._target;
    if(target==null||!canConfirmManualPlacement(school,student,review))return ManualPlacementOutcome.notSent;
    review._started=true;
    final fence=_manualPlacementFence(),key=fence.key(target),scope=target._scope;
    try{
      return await _withStaffFollowupTransport(cancel,(request)async{
        if(await _readManualPlacementReview(target,request))throw _forbidden;
        final receipt=await _manualPlacementWire(school,student,scope.lease,request,_manualPlacementPath(target),
          method:'PUT',data:{'classId':target.course.id},beforeSend:(){
            if(!identical(review._target,target)||!identical(fence,_manualPlacementFence())||!fence.claim(key)){
              throw _forbidden;
            }
            review._sent=true;
          });
        _checkManualPlacementTuple(target,receipt);
        await _observeManualPlacement(target,request);
        if(!identical(review._target,target)||!identical(fence,_manualPlacementFence()))throw _forbidden;
        return ManualPlacementOutcome.recorded;
      });
    }catch(_){return review._sent?ManualPlacementOutcome.uncertain:ManualPlacementOutcome.notSent;}
  }
  Future<ManualPlacementOutcome> checkManualPlacement(SchoolMembership school,StudentPlacementLink student,
      ReviewedManualPlacement review,{required CancelToken cancel})async{
    final target=review._target;
    if(target==null||!review._sent||!identical(target._scope.school,school)||!identical(target._scope.student,student)){
      return ManualPlacementOutcome.uncertain;
    }
    final fence=_manualPlacementFence();
    try{
      await _withStaffFollowupTransport(cancel,(request)=>_observeManualPlacement(target,request));
      if(!identical(review._target,target)||!identical(fence,_manualPlacementFence()))throw _forbidden;
      return ManualPlacementOutcome.observed;
    }catch(_){return ManualPlacementOutcome.uncertain;}
  }
}
