part of 'school_directory.dart';

/// Explicit civil-date selection within this exact assigned term and year.
/// No date is inferred from the device clock or a publication status.
DateTime? ownTeacherDayTimetableDate(
    AssignedClass assigned, AssignedTimetableTerm term, String text) {
  final day = _parseLeaveDay(text);
  if (day == null || day.year < 1900 ||
      day.isBefore(term.startsOn) || day.isAfter(term.endsOn) ||
      day.isBefore(assigned.startsOn) || day.isAfter(assigned.endsOn)) {
    return null;
  }
  return day;
}

const _ownTeacherDayByteLimit = 512 * 1024;

typedef OwnTeacherRecordedToday = ({String on,List<OwnRegularTimetablePeriod> periods});

/// Opaque selected exact own period. Native projects no subject ID or room.
final class OwnTeacherDatedPeriodChoice {
  const OwnTeacherDatedPeriodChoice._(this._scope,this._assigned,this._term,
    this._id,this._bearer,this.on,this.period);
  final _TimetableScope _scope;
  final AssignedClass _assigned;
  final AssignedTimetableTerm _term;
  final String _id,_bearer,on;
  final OwnRegularTimetablePeriod period;
}
final class OwnTeacherDatedPeriodPage {
  OwnTeacherDatedPeriodPage._(this.on,List<OwnTeacherDatedPeriodChoice> selected)
    :choices=List.unmodifiable(selected);
  final String on;
  final List<OwnTeacherDatedPeriodChoice> choices;
  List<OwnRegularTimetablePeriod> get periods=>List.unmodifiable(choices.map((c)=>c.period));
}

extension OwnTeacherDayTimetableDirectory on SchoolDirectory {
  Future<List<OwnRegularTimetablePeriod>> currentOwnTeacherDayTimetable(
      SchoolMembership school, AssignedClass assigned, AssignedTimetableTerm term,
      String on, {required CancelToken cancel}) async =>
    (await _currentOwnTeacherDay(school,assigned,term,on,cancel:cancel)).periods;

  /// An explicit server-clock read for the already-selected class and term.
  /// No device date, guessed term, or dated/weekly fallback.
  Future<OwnTeacherRecordedToday> currentOwnTeacherDayTimetableToday(
      SchoolMembership school, AssignedClass assigned, AssignedTimetableTerm term,
      {required CancelToken cancel}) async {
    final result=await _currentOwnTeacherDay(school,assigned,term,null,cancel:cancel);
    return (on:result.on,periods:result.periods);
  }

  Future<OwnTeacherDatedPeriodPage> currentOwnTeacherDatedPeriodChoices(
    SchoolMembership school,AssignedClass assigned,AssignedTimetableTerm term,
    String? explicitOn,{required CancelToken cancel}) =>
    _currentOwnTeacherDay(school,assigned,term,explicitOn,cancel:cancel);

  Future<OwnTeacherDatedPeriodPage> _currentOwnTeacherDay(
      SchoolMembership school, AssignedClass assigned, AssignedTimetableTerm term,
      String? on, {required CancelToken cancel,AccessLease? fixedLease}) async {
    final today=on==null;
    final path = _assignedPath(school, assigned);
    final scope = _timetableScope(school, assigned);
    if (term._scope != scope) throw _forbidden;
    for (final id in [school.id, assigned.yearId, assigned.classId, term._entityId]) {
      _comparisonId(id);
    }
    if(on!=null&&ownTeacherDayTimetableDate(assigned,term,on)==null) throw _invalidDate;

    // The current assigned-class native read requires no new role or broad
    // academic grant. Do not fall back to a class-wide/weekly/learner read.
    return _boundedStaffQuizStatus(cancel, (request) async {
      final AccessLease lease;
      try {
        lease = fixedLease ?? await _session.access();
      } on NoWorkspaceSession {
        throw _signedOut;
      }
      void current() {
        if (cancel.isCancelled || request.isCancelled || !_session.isCurrent(lease)) {
          throw _signedOut;
        }
        if (scope != _timetableScope(school, assigned) ||
            term._scope != scope || _assignedPath(school, assigned) != path) {
          throw _forbidden;
        }
      }

      Future<void> live() async {
        current();
        try {
          if ((await _session.access()).token != lease.token) throw _signedOut;
        } on NoWorkspaceSession {
          throw _signedOut;
        }
        current();
      }

      Future<void> prove() async {
        await live();
        final memberships = await _readMemberships(cancel: request,
          retryUnauthorized: false, requireCompleteResponse: true, exactPrivateJson: true);
        await live();
        final exact = memberships.where((row) => row.id == school.id);
        if (memberships.map((row) => row.id).toSet().length != memberships.length ||
            exact.length != 1 || exact.single.displayName != school.displayName ||
            (today&&(exact.single.slug.value!=school.slug.value||
              memberships.map((row)=>_comparisonId(row.id)).toSet().length!=memberships.length))) {
          throw _forbidden;
        }
        final assignments = await _readAssignedClasses(exact.single,
          cancel: request, exactReviewProof: true, retryUnauthorized: false);
        await live();
        final matches = assignments.where((row) =>
            row.yearId == assigned.yearId && row.classId == assigned.classId);
        if (matches.length != 1 || matches.single.yearLabel != assigned.yearLabel ||
            matches.single.label != assigned.label || matches.single.section != assigned.section ||
            matches.single.startsOn != assigned.startsOn || matches.single.endsOn != assigned.endsOn) {
          throw _forbidden;
        }
      }

      await prove();
      ResponseBody? unconsumed;
      final String raw;
      try {
        await live();
        final reply = await _dio.get<ResponseBody>(
          '$path/terms/${term._entityId}/my-regular-timetable/day${today?'/today':''}',
          queryParameters: today?null:{'on': on}, cancelToken: request,
          options: Options(responseType: ResponseType.stream,
            followRedirects: false, receiveDataWhenStatusError: false,
            validateStatus: (code) => code == 200,
            headers: {'Authorization': 'Bearer ${lease.token}',
              'Accept': 'application/json', 'Cache-Control': 'no-store'}));
        unconsumed = reply.data;
        await live();
        final body = unconsumed, envelope = _ownTeacherDayEnvelope(reply.headers);
        if (body == null) throw _invalid;
        unconsumed = null;
        raw = await readBoundedUtf8Body(body.stream, maxBytes: _ownTeacherDayByteLimit,
          ensureCurrent: current, abort: request.cancel);
        if (envelope.identity && envelope.length != null &&
            utf8.encode(raw).length != envelope.length) {
          throw _invalid;
        }
        await live();
      } on DioException catch (error) {
        await live();
        throw switch (error.response?.statusCode) {
          401 => _signedOut,
          403 || 404 => _forbidden,
          400 => _invalidDate,
          _ => _unavailable,
        };
      } on FormatException {
        throw _invalid;
      } finally {
        final remaining = unconsumed;
        if (remaining != null) await remaining.stream.listen((_) {}).cancel();
      }

      final wire = _StaffCategoryWire(raw);
      final row = wire._object(8, (key) => switch (key) {
        'schoolId' || 'yearId' || 'classId' || 'termId' || 'on' ||
            'termStartsOn' || 'termEndsOn' => wire._string(),
        'regularPeriods' => wire._comparisonArray(_nativeTimetablePeriodLimit,
          wire._ownTeacherDayPeriod),
        _ => throw _invalid,
      });
      wire._end();
      if (row['schoolId'] != school.id || row['yearId'] != assigned.yearId ||
          row['classId'] != assigned.classId || row['termId'] != term._entityId ||
          (!today&&row['on'] != on) || _date(row, 'termStartsOn') != term.startsOn ||
          _date(row, 'termEndsOn') != term.endsOn) {
        throw _invalid;
      }
      final selectedDay=row['on'] as String;
      final date=ownTeacherDayTimetableDate(assigned,term,selectedDay);
      if(date==null) throw _invalid;
      final entries = row['regularPeriods'] as List<(String,OwnRegularTimetablePeriod)>;
      final ids = <String>{}, labels = <String,String>{};
      final choices = <OwnTeacherDatedPeriodChoice>[];
      final bearer=sha256.convert(utf8.encode(lease.token)).toString();
      String? previous;
      for (final (id, period) in entries) {
        // Native ordering is starts_minute, ends_minute, id (not a promise
        // that overlapping recurring periods are delivered independently).
        final order = '${period.startsAt}${period.endsAt}$id';
        if (period.weekday != date.weekday || !ids.add(id) ||
            (previous != null && order.compareTo(previous) <= 0) ||
            labels.putIfAbsent(period.subjectCode, () => period.subjectLabel) != period.subjectLabel) {
          throw _invalid;
        }
        previous = order;
        choices.add(OwnTeacherDatedPeriodChoice._(scope,assigned,term,id,bearer,selectedDay,period));
      }
      await prove();
      await live();
      return OwnTeacherDatedPeriodPage._(selectedDay,choices);
    });
  }
}

({bool identity, int? length}) _ownTeacherDayEnvelope(Headers headers) {
  List<String> values(String key) => headers.map.entries
      .where((entry) => entry.key.toLowerCase() == key)
      .expand((entry) => entry.value).toList();
  final directives = values('cache-control').expand((value) => value.split(','))
      .map((value) => value.trim().toLowerCase()).toList();
  final ages = values('age'), lengths = values('content-length'),
      encodings = values('content-encoding');
  final length = lengths.length == 1 ? lengths.single.trim() : null;
  final encoding = encodings.length == 1 ? encodings.single.trim().toLowerCase() : null;
  if (!_staffFollowupPrivateReceipt(headers) ||
      directives.toSet().length != directives.length ||
      ages.length > 1 || (ages.isNotEmpty && ages.single.trim() != '0') ||
      encodings.length > 1 || (encoding != null && !['identity','gzip'].contains(encoding)) ||
      lengths.length > 1 || (length != null &&
        (RegExp(r'^(0|[1-9][0-9]{0,5})$').stringMatch(length) != length ||
          int.parse(length) > _ownTeacherDayByteLimit))) {
    throw _invalid;
  }
  return (identity: encoding == null || encoding == 'identity',
    length: length == null ? null : int.parse(length));
}

extension _OwnTeacherDayWire on _StaffCategoryWire {
  (String,OwnRegularTimetablePeriod) _ownTeacherDayPeriod() {
    final row = _object(6, (key) => switch(key) {
      'id' || 'subjectCode' || 'subjectLabel' || 'startsAt' || 'endsAt' => _string(),
      'weekday' => _revision(),
      _ => throw _invalid,
    });
    final id = _comparisonId(row['id']), code = _field(row,'subjectCode',24),
        label = _field(row,'subjectLabel',120);
    final day = row['weekday'] as int;
    final start = _clock(row,'startsAt'), end = _clock(row,'endsAt');
    if (_subjectCode.stringMatch(code) != code || day < 1 || day > 7 ||
        start.compareTo(end) >= 0) {
      throw _invalid;
    }
    return (id,(subjectCode: code, subjectLabel: label, weekday: day,
      startsAt: start, endsAt: end));
  }
}


/// Read-only lesson plan observation for an already selected own period. The
/// result does not expose a subject ID, edit token, or curriculum entitlement.
final class OwnDatedLessonObservation {
  const OwnDatedLessonObservation._(this.on,this.schoolTimezone,this.closed,this.plan);
  final String on,schoolTimezone;
  final bool closed;
  final AssignedLessonPlan? plan;
}
typedef _OwnLessonContext=({String zone,String schoolDay,bool closed,bool canDraft});

extension OwnDatedLessonObservationDirectory on SchoolDirectory {
  bool canReadOwnDatedLesson(SchoolMembership school,AssignedClass assigned,
      AssignedTimetableTerm term,OwnTeacherDatedPeriodChoice choice) {
    return school.canReadAssignedLessonPlans&&_session.phase==SessionPhase.signedIn&&
      !_session.protectedReadsSuspended&&choice._scope==_timetableScope(school,assigned)&&
      identical(choice._assigned,assigned)&&identical(choice._term,term)&&
      term._scope==choice._scope&&
      ownTeacherDayTimetableDate(assigned,term,choice.on)?.weekday==choice.period.weekday;
  }

  Future<OwnDatedLessonObservation> readOwnDatedLesson(SchoolMembership school,
      AssignedClass assigned,AssignedTimetableTerm term,OwnTeacherDatedPeriodChoice choice,
      {required CancelToken cancel}) =>
    _withStaffFollowupTransport(cancel,(request)async{
      if(!canReadOwnDatedLesson(school,assigned,term,choice)) throw _forbidden;
      final base=_assignedPath(school,assigned);
      for(final id in [school.id,assigned.yearId,assigned.classId,term._entityId,choice._id]){
        _comparisonId(id);
      }
      final AccessLease lease;
      try{lease=await _session.access();}
      on NoWorkspaceSession {throw _signedOut;}
      void current(){
        if(cancel.isCancelled||request.isCancelled||!_session.isCurrent(lease)) throw _signedOut;
        if(!canReadOwnDatedLesson(school,assigned,term,choice)||
            choice._bearer!=sha256.convert(utf8.encode(lease.token)).toString()||
            _assignedPath(school,assigned)!=base) {
          throw _forbidden;
        }
      }
      Future<void> live()async{
        current();
        try{if((await _session.access()).token!=lease.token)throw _signedOut;}
        on NoWorkspaceSession {throw _signedOut;}
        current();
      }
      Future<void> proveGrant()async{
        await live();
        final rows=await _readMemberships(cancel:request,retryUnauthorized:false,
          requireCompleteResponse:true,exactPrivateJson:true);
        await live();
        final exact=rows.where((r)=>r.id==school.id);
        if(rows.map((r)=>_comparisonId(r.id)).toSet().length!=rows.length||exact.length!=1||
            !exact.single.canReadAssignedLessonPlans||exact.single.slug.value!=school.slug.value||
            exact.single.displayName!=school.displayName) {
          throw _forbidden;
        }
        final assignments=await _readAssignedClasses(exact.single,cancel:request,
          exactReviewProof:true,retryUnauthorized:false);
        await live();
        final matches=assignments.where((r)=>r.yearId==assigned.yearId&&r.classId==assigned.classId);
        if(matches.length!=1||matches.single.yearLabel!=assigned.yearLabel||
            matches.single.label!=assigned.label||matches.single.section!=assigned.section||
            matches.single.startsOn!=assigned.startsOn||matches.single.endsOn!=assigned.endsOn) {
          throw _forbidden;
        }
      }
      Future<void> proveOwnPeriod()async{
        await proveGrant();
        // Even for a Today selection reprove the explicitly returned civil
        // date, never another Today or a class-wide weekly timetable.
        final page=await _currentOwnTeacherDay(school,assigned,term,choice.on,
          cancel:request,fixedLease:lease);
        await live();
        final exact=page.choices.where((r)=>r._id==choice._id);
        if(page.on!=choice.on||exact.length!=1||exact.single.period!=choice.period||
            exact.single._scope!=choice._scope||exact.single._bearer!=choice._bearer) {
          throw _forbidden;
        }
        await proveGrant();
      }
      final endpoint='$base/terms/${term._entityId}/timetable/${choice._id}/lesson-plans/${choice.on}';
      Future<String?> read(String path,{bool context=false,bool allowMissing=false})async{
        ResponseBody? remaining;
        try{
          await live();
          final reply=await _dio.get<ResponseBody>(path,
            queryParameters:const {'originalAssignmentOnly':'true'},cancelToken:request,
            options:Options(responseType:ResponseType.stream,followRedirects:false,
              receiveDataWhenStatusError:false,validateStatus:(code)=>code==200||(allowMissing&&code==404),
              headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
          remaining=reply.data;
          await live();
          final body=remaining,envelope=_lessonDraftEnvelope(reply.headers,problem:reply.statusCode==404);
          if(body==null||(context&&!_hasOriginalLessonWriteMarker(reply.headers))) throw _invalid;
          remaining=null;
          final raw=await readBoundedUtf8Body(body.stream,maxBytes:32768,
            ensureCurrent:current,abort:request.cancel);
          if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length) {
            throw _invalid;
          }
          await live();
          return reply.statusCode==404?null:raw;
        }on DioException catch(error){
          await live();
          throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
        }on FormatException {throw _invalid;}
        finally {
          final body=remaining;
          if(body!=null) {await body.stream.listen((_){}).cancel();}
        }
      }
      Future<_OwnLessonContext> context()async{
        final raw=await read('$endpoint/context',context:true);
        if(raw==null)throw _invalid;
        final wire=_StaffCategoryWire(raw);
        final row=wire._object(9,(key)=>switch(key){
          'lessonOn'||'startsAt'||'endsAt'||'timezone'||'schoolToday'||'classLabel'||'subjectLabel'=>wire._string(),
          'closed'||'canDraft'=>wire._boolean(),_=>throw _invalid,
        });
        wire._end();
        final schoolDay=_date(row,'schoolToday');
        if(row['lessonOn']!=choice.on||row['startsAt']!=choice.period.startsAt||
            row['endsAt']!=choice.period.endsAt||row['classLabel']!=assigned.label||
            row['subjectLabel']!=choice.period.subjectLabel||row['schoolToday']!=_schoolDatePath(schoolDay)) {
          throw _forbidden;
        }
        return (zone:_lessonPlanZone(row,'timezone'),schoolDay:row['schoolToday'] as String,
          closed:row['closed'] as bool,canDraft:row['canDraft'] as bool);
      }
      Future<AssignedLessonPlan?> plan()async{
        final raw=await read(endpoint,allowMissing:true);
        if(raw==null)return null;
        final wire=_StaffCategoryWire(raw);
        final row=wire._object(7,(key)=>switch(key){
          'snapshotId'||'lessonOn'||'plannedTimezone'||'objective'=>wire._string(),
          'revision'=>wire._revision(),'activities'=>wire._comparisonArray(8,wire._string),
          'wrapUp'=>(value:wire._comparisonNullableString()),_=>throw _invalid,
        });
        wire._end();
        _comparisonId(row['snapshotId']);
        final activities=row['activities'] as List<String>,wrap=(row['wrapUp'] as ({String? value})).value;
        if(row['lessonOn']!=choice.on||(row['revision'] as int)<1||activities.isEmpty) throw _invalid;
        return AssignedLessonPlan._(_lessonPlanZone(row,'plannedTimezone'),_lessonLine(row['objective']),
          List.unmodifiable(activities.map(_lessonLine)),wrap==null?null:_lessonLine(wrap));
      }
      await proveOwnPeriod();
      final before=await context(),recorded=await plan(),after=await context();
      if(before!=after) throw _forbidden;
      await proveOwnPeriod();
      await live();
      return OwnDatedLessonObservation._(choice.on,after.zone,after.closed,recorded);
    });
}
