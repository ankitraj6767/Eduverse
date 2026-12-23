part of 'school_directory.dart';

extension LearnerDayTimetableDirectory on SchoolDirectory {
  /// The learner-only workspace entry rechecks the exact own student link on
  /// tap, without loading the timetable before a separate date selection.
  Future<MyStudentAccess> proveLearnerDayTimetableAccess(
    SchoolMembership school, {
    required CancelToken cancel,
  }) => _reproveLearnerDay(school, _studentHomeworkScope(school), cancel);

  bool _learnerDayCurrent(
    SchoolMembership school,
    _StudentHomeworkScope scope,
    CancelToken cancel,
  ) =>
      !cancel.isCancelled &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      scope == _studentHomeworkScope(school);

  Future<MyStudentAccess> _reproveLearnerDay(
    SchoolMembership school,
    _StudentHomeworkScope scope,
    CancelToken cancel,
  ) async {
    if (!_learnerDayCurrent(school, scope, cancel)) throw _forbidden;
    final proof = await _readMyStudent(
      school,
      cancel: cancel,
      requireCompleteResponse: true,
    );
    if (proof == null ||
        !_learnerDayCurrent(school, scope, cancel) ||
        proof._scope != scope) {
      throw _forbidden;
    }
    return proof;
  }

  /// Runs only for one explicitly selected school/date. Missing or lost scope
  /// cannot become an empty timetable or a different-date fallback.
  Future<LearnerRecordedDay?> learnerRecordedRegularPeriods(
    SchoolMembership school,
    String on, {
    required CancelToken cancel,
  }) async {
    if (!_uuid.hasMatch(school.id) || !isCanonicalLearnerTimetableDay(on)) {
      throw _invalid;
    }
    final scope = _studentHomeworkScope(school);
    bool current() => _learnerDayCurrent(school, scope, cancel);

    await _reproveLearnerDay(school, scope, cancel);
    final result = await _read<LearnerRecordedDay?>(
      '/api/v1/schools/${school.id}/my-timetable/day',
      query: {'on': on},
      cancel: cancel,
      onNotFound: () => null,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireJsonMediaType: true,
      rawJsonByteLimit: maxLearnerDayTimetableWireBytes,
      parse: (body) {
        if (body is! String) throw _invalid;
        return parseLearnerRecordedDay(body, schoolId: school.id, on: on);
      },
    );
    if (!current()) throw _forbidden;
    if (result == null) return null;
    await _reproveLearnerDay(school, scope, cancel);
    if (!current()) throw _forbidden;
    return result;
  }

  /// The explicitly tapped native Today route selects the school's current
  /// civil date; it never uses or falls back to a local device date.
  Future<LearnerRecordedDay?> learnerRecordedRegularPeriodsToday(
      SchoolMembership school,{required CancelToken cancel}) async {
    _comparisonId(school.id);
    final scope=_studentHomeworkScope(school);
    return _boundedStaffQuizStatus(cancel,(request) async {
      final AccessLease lease;
      try {
        lease=await _session.access();
      } on NoWorkspaceSession {
        throw _signedOut;
      }
      void current(){
        if(!_learnerDayCurrent(school,scope,request)||cancel.isCancelled||!_session.isCurrent(lease)) {
          throw _signedOut;
        }
      }
      Future<void> live() async {
        current();
        try {
          if((await _session.access()).token!=lease.token)throw _signedOut;
        } on NoWorkspaceSession {
          throw _signedOut;
        }
        current();
      }
      Future<String?> read(String path,int bound,{bool allowUnavailable=false}) async {
        ResponseBody? unconsumed;
        try {
          await live();
          final reply=await _dio.get<ResponseBody>(path,cancelToken:request,
            options:Options(responseType:ResponseType.stream,followRedirects:false,
              receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
              headers:{'Authorization':'Bearer ${lease.token}',
                'Accept':'application/json','Cache-Control':'no-store'}));
          unconsumed=reply.data;
          await live();
          final body=unconsumed,envelope=_learnerTodayEnvelope(reply.headers,bound);
          if(body==null)throw _invalid;
          unconsumed=null;
          final raw=await readBoundedUtf8Body(body.stream,maxBytes:bound,
            ensureCurrent:current,abort:request.cancel);
          if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length) {
            throw _invalid;
          }
          await live();
          return raw;
        } on DioException catch(error) {
          await live();
          if(allowUnavailable&&error.response?.statusCode==404)return null;
          throw switch(error.response?.statusCode){
            401=>_signedOut,403||404=>_forbidden,_=>_unavailable,
          };
        } on FormatException {
          throw _invalid;
        } finally {
          final remaining=unconsumed;
          if(remaining!=null)await remaining.stream.listen((_){}).cancel();
        }
      }
      Future<String> proveOwn() async {
        final raw=await read('/api/v1/schools/${school.id}/my-student',2048);
        if(raw==null)throw _forbidden;
        final wire=_StaffCategoryWire(raw);
        final row=wire._object(1,(key)=>switch(key){
          'displayName'=>wire._string(),_=>throw _invalid,
        });
        wire._end();
        final name=_field(row,'displayName',160);
        await live();
        return name;
      }
      final before=await proveOwn();
      final raw=await read('/api/v1/schools/${school.id}/my-timetable/day/today',
        maxLearnerDayTimetableWireBytes,allowUnavailable:true);
      if(raw==null)return null;
      final LearnerRecordedDay result;
      try {
        result=parseLearnerRecordedToday(raw,schoolId:school.id);
      } on FormatException {
        throw _invalid;
      }
      // The native Today response already reproves exact link generation,
      // school-local day/zone and scope after the period statement. Reconfirm
      // the current own-account projection and same bearer before showing it.
      if ((await proveOwn()) != before) throw _forbidden;
      await live();
      return result;
    });
  }

}


({bool identity,int? length}) _learnerTodayEnvelope(Headers headers,int bound){
  List<String> values(String key)=>headers.map.entries
      .where((entry)=>entry.key.toLowerCase()==key).expand((entry)=>entry.value).toList();
  final directives=values('cache-control').expand((v)=>v.split(','))
      .map((v)=>v.trim().toLowerCase()).toList();
  final ages=values('age'),lengths=values('content-length'),encodings=values('content-encoding');
  final length=lengths.length==1?lengths.single.trim():null;
  final encoding=encodings.length==1?encodings.single.trim().toLowerCase():null;
  if(!_staffFollowupPrivateReceipt(headers)||directives.toSet().length!=directives.length||
      ages.length>1||(ages.isNotEmpty&&ages.single.trim()!='0')||
      encodings.length>1||(encoding!=null&&!['identity','gzip'].contains(encoding))||
      lengths.length>1||(length!=null&&
        (RegExp(r'^(0|[1-9][0-9]{0,6})$').stringMatch(length)!=length||int.parse(length)>bound))) {
    throw _invalid;
  }
  return (identity:encoding==null||encoding=='identity',length:length==null?null:int.parse(length));
}
