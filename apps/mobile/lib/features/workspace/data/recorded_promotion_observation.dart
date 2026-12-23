part of 'school_directory.dart';

/// A private observation of existing exact promotion history, not approval,
/// eligibility, current enrollment or proof of which request created it.
enum RecordedPromotionObservation { matching, notObserved }

extension RecordedPromotionObservationDirectory on SchoolDirectory {
  Future<RecordedPromotionObservation> observeRecordedPromotion(
    SchoolMembership school, StudentPlacement placement, RolloverSelection selection,
    {required CancelToken cancel}
  ) => _withStaffFollowupTransport(cancel,(request)async{
    final scope=_rolloverScope(school);
    final AccessLease lease;
    _requireLearnerRollover(school,placement,scope,request);
    if(selection.source.year._scope!=scope||selection.target.year._scope!=scope||
        !_sameRolloverSource(placement,selection.source)||
        ![school.id,placement._student._studentId,placement._yearId,placement._classId,
          selection.target.year._year.id,selection.target._course.id].every(_validRolloverApplyId)) {
      throw _forbidden;
    }
    try {lease=await _session.access();}
    on NoWorkspaceSession {throw _signedOut;}
    void current(){
      _requireLearnerRollover(school,placement,scope,request);
      if(cancel.isCancelled||!_session.isCurrent(lease)) throw _signedOut;
    }
    Future<void> live()async {
      current();
      try {if((await _session.access()).token!=lease.token) throw _signedOut;}
      on NoWorkspaceSession {throw _signedOut;}
      current();
    }
    Future<void> currentMembership()async {
      await live();
      final members=await _readMemberships(cancel:request,retryUnauthorized:false,
        requireCompleteResponse:true,exactPrivateJson:true);
      await live();
      final exact=members.where((m)=>m.id==school.id);
      if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
          exact.length!=1||!exact.single.canPreviewAcademicRollover||
          exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName) {
        throw _forbidden;
      }
    }
    Future<void> prove()async {
      await currentMembership();
      await _proveExactReadyRolloverSelection(school,placement,selection,scope,request);
      await live();
      await _proveReadyRolloverSchool(school,scope,request);
      await currentMembership();
    }
    await prove();
    ResponseBody? remaining;
    final String raw;
    try {
      await live();
      final reply=await _dio.get<ResponseBody>(
        '/api/v1/schools/${school.id}/academic-years/${placement._yearId}'
        '/classes/${placement._classId}/rollover-preview/students/${placement._student._studentId}',
        queryParameters:{'targetYearId':selection.target.year._year.id,
          'targetClassId':selection.target._course.id},
        cancelToken:request,options:Options(responseType:ResponseType.stream,
          followRedirects:false,receiveDataWhenStatusError:false,validateStatus:(status)=>status==200,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;
      await live();
      final body=remaining,envelope=_managedPlacementEnvelope(reply.headers);
      if(body==null||reply.statusCode!=200||(envelope.length!=null&&envelope.length!>2048)) {
        throw _invalid;
      }
      remaining=null;
      raw=await readBoundedUtf8Body(body.stream,maxBytes:2048,
        ensureCurrent:current,abort:request.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length) {
        throw _invalid;
      }
      await live();
    } on DioException catch(error) {
      await live();
      throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    } on FormatException {throw _invalid;}
    finally {
      final body=remaining;
      if(body!=null) {await body.stream.listen((_){}).cancel();}
    }
    final RecordedPromotionObservation result;
    try {
      final wire=_StaffCategoryWire(raw);
      final row=wire._object(3,(key)=>switch(key){
        'reason'||'snapshot'=>wire._string(),'canUseManualPromotion'=>wire._boolean(),_=>throw _invalid,
      });
      wire._end();
      final snapshot=row['snapshot'] as String;
      if(snapshot.length!=64||_rolloverSnapshot.stringMatch(snapshot)!=snapshot) throw _invalid;
      final (observation,policy)=switch(row['reason']){
        'ALREADY_PROMOTED'=>(RecordedPromotionObservation.matching,true),
        'READY_NEW_PLACEMENT'||'READY_EXISTING_TARGET_PLACEMENT'=>(RecordedPromotionObservation.notObserved,true),
        'OTHER_PROMOTION'||'TARGET_CLASS_CONFLICT'||'TARGET_NOT_NEXT_YEAR'=>(RecordedPromotionObservation.notObserved,false),
        _=>throw _invalid,
      };
      // Validate, never offer a write from this historical read.
      if(row['canUseManualPromotion']!=policy) throw _invalid;
      result=observation;
    } on FormatException {throw _invalid;}
    await prove();
    await live();
    return result;
  });
}
