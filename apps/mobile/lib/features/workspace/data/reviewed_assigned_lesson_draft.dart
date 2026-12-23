part of 'school_directory.dart';

typedef ReviewedLessonContent = ({
  String objective,
  List<String> activities,
  String? wrapUp,
});
typedef _LessonDraftContext = ({String schoolDay, String timezone});
typedef _LessonDraftSnapshot = ({
  String snapshotId, int revision, String timezone, ReviewedLessonContent content,
});

enum ReviewedLessonDraftOutcome { notSent, uncertain, recorded }

/// The native writer additionally performs NFC normalization. This local
/// confirmation trims the text and validates plain Unicode; if native NFC
/// changes a returned field, no exact content success is inferred.
ReviewedLessonContent? reviewAssignedLessonContent(
    String objective, List<String> activities, String wrapUp) {
  if (activities.isEmpty || activities.length > 8) return null;
  String? line(String value) {
    final text = value.trim();
    if (text.isEmpty || text.length > 480 || text.runes.length > 240 ||
        !_wellFormedCurriculumAuthorUnicode(text) ||
        _invalidAuthorText.hasMatch(text) || _unrenderableObjective.hasMatch(text)) {
      return null;
    }
    return text;
  }
  final title = line(objective), closing = wrapUp.trim().isEmpty ? null : line(wrapUp);
  if (title == null || (wrapUp.trim().isNotEmpty && closing == null)) return null;
  final rows = <String>[];
  for (final activity in activities) {
    final text = line(activity);
    if (text == null) return null;
    rows.add(text);
  }
  return (objective: title, activities: List.unmodifiable(rows), wrapUp: closing);
}

bool _sameLessonContent(ReviewedLessonContent a, ReviewedLessonContent b) =>
    a.objective == b.objective && a.wrapUp == b.wrapUp &&
    a.activities.length == b.activities.length &&
    List.generate(a.activities.length, (i) => a.activities[i] == b.activities[i]).every((v) => v);

bool _sameLessonDraftSnapshot(_LessonDraftSnapshot? a, _LessonDraftSnapshot? b) {
  if (a == null || b == null) return a == b;
  return a.snapshotId == b.snapshotId && a.revision == b.revision &&
      a.timezone == b.timezone && _sameLessonContent(a.content,b.content);
}

final class ReviewedAssignedLessonDraft {
  ReviewedAssignedLessonDraft._(this._scope, this._school, this._assigned,
      this._selection, this._tokenHash, this._key, this._dispatchEpoch,
      this._context, this._before);
  final _TimetableScope _scope;
  final SchoolMembership _school;
  final AssignedClass _assigned;
  final AssignedLessonDate _selection;
  final String _tokenHash;
  final int _key, _dispatchEpoch;
  final _LessonDraftContext _context;
  final _LessonDraftSnapshot? _before;
  int get revision => _before?.revision ?? 0;
  String get schoolDay => _context.schoolDay;
  String get timezone => _context.timezone;
  ReviewedLessonContent? get content => _before?.content;
}

final class ReviewedAssignedLessonIntent {
  ReviewedAssignedLessonIntent._(this._review, this.content);
  final ReviewedAssignedLessonDraft _review;
  final ReviewedLessonContent content;
  bool _attempted = false;
}

final class _LessonDraftFenceEntry {
  _LessonDraftFenceEntry(this.epoch, this.unresolved);
  final int epoch;
  bool unresolved;
}

final class _LessonDraftFences {
  _LessonDraftFences(this.generation);
  final int generation;
  final _salt = (Random.secure().nextInt(1 << 30), Random.secure().nextInt(1 << 30));
  final _entries = <int,_LessonDraftFenceEntry>{};
  int key(String path) => Object.hash(_salt,path);
  int epoch(int key) => _entries[key]?.epoch ?? 0;
  bool mayReview(int key) => _entries[key]?.unresolved != true &&
      (_entries.containsKey(key) || _entries.length < 256);
  bool reserve(int key, int expected) {
    if (!mayReview(key) || epoch(key) != expected) return false;
    _entries[key] = _LessonDraftFenceEntry(expected + 1,true);
    return true;
  }
  void recorded(int key,int epoch) {
    final entry = _entries[key];
    if (entry != null && entry.epoch == epoch + 1) entry.unresolved = false;
  }
}

final _lessonDraftFences = Expando<_LessonDraftFences>();
const _lessonDraftOriginal = <String,String>{'originalAssignmentOnly':'true'};
const _lessonDraftWireBound = 32768;

extension ReviewedAssignedLessonAuthorDirectory on SchoolDirectory {
  _LessonDraftFences _lessonAuthorFences() {
    var fence = _lessonDraftFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _LessonDraftFences(_session.generation);
      _lessonDraftFences[this] = fence;
    }
    return fence;
  }

  String _lessonAuthorPath(SchoolMembership school, AssignedClass assigned,
      AssignedLessonDate selection, CancelToken request) {
    final base = _assignedPath(school, assigned);
    final term = selection.term, period = selection.period;
    if (!school.canReadAssignedLessonPlans || request.isCancelled ||
        _session.phase != SessionPhase.signedIn || _session.protectedReadsSuspended ||
        term._scope != _timetableScope(school, assigned) || !identical(period._term,term) ||
        AssignedLessonDate.matchingDays(term,period)?.indexOf(selection.day) == null) {
      throw _forbidden;
    }
    for (final id in [school.id,assigned.yearId,assigned.classId,term._entityId,period._entityId]) {
      _comparisonId(id);
    }
    return '$base/terms/${term._entityId}/timetable/${period._entityId}'
        '/lesson-plans/${_schoolDatePath(selection.day)}';
  }

  String _lessonBearerHash(AccessLease lease) =>
      sha256.convert(utf8.encode(lease.token)).toString();

  Future<void> _lessonAuthorLive(SchoolMembership school, AssignedClass assigned,
      AssignedLessonDate selection, AccessLease lease, CancelToken request) async {
    _lessonAuthorPath(school,assigned,selection,request);
    if (!_session.isCurrent(lease)) throw _signedOut;
    try {
      if ((await _session.access()).token != lease.token) throw _signedOut;
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    _lessonAuthorPath(school,assigned,selection,request);
    if (!_session.isCurrent(lease)) throw _signedOut;
  }

  Future<void> _proveLessonAuthor(SchoolMembership school, AssignedClass assigned,
      AssignedLessonDate selection, AccessLease lease, CancelToken request) async {
    await _lessonAuthorLive(school,assigned,selection,lease,request);
    final rows = await _readMemberships(cancel: request,retryUnauthorized: false,
        requireCompleteResponse: true,exactPrivateJson: true);
    await _lessonAuthorLive(school,assigned,selection,lease,request);
    final exact = rows.where((r) => r.id == school.id);
    if (rows.map((r) => r.id).toSet().length != rows.length || exact.length != 1 ||
        !exact.single.canReadAssignedLessonPlans || exact.single.displayName != school.displayName) {
      throw _forbidden;
    }
    final assignments = await _readAssignedClasses(exact.single,cancel: request,
      exactReviewProof: true,retryUnauthorized: false);
    await _lessonAuthorLive(school,assigned,selection,lease,request);
    final current = assignments.where((r) => r.yearId == assigned.yearId && r.classId == assigned.classId);
    if (current.length != 1 || current.single.yearLabel != assigned.yearLabel ||
        current.single.label != assigned.label || current.single.section != assigned.section ||
        current.single.startsOn != assigned.startsOn || current.single.endsOn != assigned.endsOn) {
      throw _forbidden;
    }
  }

  Future<String?> _lessonAuthorWire(String path, SchoolMembership school,
      AssignedClass assigned, AssignedLessonDate selection, AccessLease lease,
      CancelToken request, {Map<String,Object?>? body,bool allowMissing=false,
        bool requireOriginalMarker=false,void Function()? beforeSend}) async {
    ResponseBody? unconsumed;
    try {
      await _lessonAuthorLive(school,assigned,selection,lease,request);
      beforeSend?.call();
      final reply = await _dio.request<ResponseBody>(path,data: body,
        queryParameters: _lessonDraftOriginal,cancelToken:request,
        options: Options(method:body==null?'GET':'PUT',responseType:ResponseType.stream,
          contentType:Headers.jsonContentType,followRedirects:false,
          receiveDataWhenStatusError:false,
          validateStatus:(code)=>code==200 || (allowMissing&&code==404),
          headers:{'Authorization':'Bearer ${lease.token}',
            'Accept':'application/json','Cache-Control':'no-store'}));
      unconsumed=reply.data;
      await _lessonAuthorLive(school,assigned,selection,lease,request);
      final received=unconsumed, envelope=_lessonDraftEnvelope(reply.headers,
        problem:reply.statusCode==404);
      if (requireOriginalMarker&&!_hasOriginalLessonWriteMarker(reply.headers)) throw _invalid;
      if (received==null) throw _invalid;
      unconsumed=null;
      final raw=await readBoundedUtf8Body(received.stream,maxBytes:_lessonDraftWireBound,
        ensureCurrent:(){
          _lessonAuthorPath(school,assigned,selection,request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        },abort:request.cancel);
      if (envelope.identity && envelope.length!=null && utf8.encode(raw).length!=envelope.length) {
        throw _invalid;
      }
      await _lessonAuthorLive(school,assigned,selection,lease,request);
      // Missing is usable only inside stable, independently authorized exact
      // context reads before and after; no response error details are rendered.
      return reply.statusCode==404?null:raw;
    } on DioException catch(error) {
      await _lessonAuthorLive(school,assigned,selection,lease,request);
      throw switch(error.response?.statusCode) {
        401=>_signedOut,403||404=>_forbidden,400=>_invalidDate,_=>_unavailable,
      };
    } on FormatException {
      throw _invalid;
    } finally {
      final remaining=unconsumed;
      if (remaining!=null) await remaining.stream.listen((_) {}).cancel();
    }
  }

  Future<_LessonDraftContext> _lessonAuthorContext(SchoolMembership school,
      AssignedClass assigned,AssignedLessonDate selection,AccessLease lease,
      CancelToken request) async {
    final path=_lessonAuthorPath(school,assigned,selection,request);
    final raw=await _lessonAuthorWire('$path/context',school,assigned,selection,lease,request,
      requireOriginalMarker:true);
    if (raw==null) throw _invalid;
    final wire=_StaffCategoryWire(raw);
    final row=wire._object(9,(key)=>switch(key) {
      'lessonOn'||'startsAt'||'endsAt'||'timezone'||'schoolToday'||
        'classLabel'||'subjectLabel'=>wire._string(),
      'closed'||'canDraft'=>wire._boolean(),
      _=>throw _invalid,
    });
    wire._end();
    final day=_parseLeaveDay(row['schoolToday']);
    if (_date(row,'lessonOn')!=selection.day || row['startsAt']!=selection.period.startsAt ||
        row['endsAt']!=selection.period.endsAt || row['classLabel']!=assigned.label ||
        row['subjectLabel']!=selection.period.subjectLabel || row['closed']!=false ||
        row['canDraft']!=true || day==null || selection.day.isBefore(day) ||
        selection.day.difference(day).inDays>30) {
      throw _forbidden;
    }
    return (schoolDay:row['schoolToday'] as String,timezone:_lessonPlanZone(row,'timezone'));
  }

  Future<_LessonDraftSnapshot?> _lessonAuthorSnapshot(SchoolMembership school,
      AssignedClass assigned,AssignedLessonDate selection,AccessLease lease,
      CancelToken request) async {
    final raw=await _lessonAuthorWire(_lessonAuthorPath(school,assigned,selection,request),
      school,assigned,selection,lease,request,allowMissing:true);
    if (raw==null) return null;
    final wire=_StaffCategoryWire(raw);
    final row=wire._object(7,(key)=>switch(key) {
      'snapshotId'||'lessonOn'||'plannedTimezone'||'objective'=>wire._string(),
      'revision'=>wire._revision(),
      'activities'=>wire._comparisonArray(8,wire._string),
      'wrapUp'=>(value:wire._comparisonNullableString()),
      _=>throw _invalid,
    });
    wire._end();
    final revision=row['revision'] as int;
    if (revision<1 || _date(row,'lessonOn')!=selection.day) throw _invalid;
    final wrapUp=(row['wrapUp'] as ({String? value})).value;
    final text=reviewAssignedLessonContent(
      row['objective'] as String,row['activities'] as List<String>,wrapUp ?? '');
    if (text==null || text.objective!=row['objective'] || text.wrapUp!=wrapUp ||
        !_sameLessonContent(text,(objective:row['objective'] as String,
          activities:row['activities'] as List<String>,wrapUp:wrapUp))) {
      throw _invalid;
    }
    return (snapshotId:_comparisonId(row['snapshotId']),revision:revision,
      timezone:_lessonPlanZone(row,'plannedTimezone'),content:text);
  }

  Future<({_LessonDraftContext context,_LessonDraftSnapshot? snapshot})> _stableLessonAuthor(
      SchoolMembership school,AssignedClass assigned,AssignedLessonDate selection,
      AccessLease lease,CancelToken request) async {
    await _proveLessonAuthor(school,assigned,selection,lease,request);
    final first=await _lessonAuthorContext(school,assigned,selection,lease,request);
    final snapshot=await _lessonAuthorSnapshot(school,assigned,selection,lease,request);
    final second=await _lessonAuthorContext(school,assigned,selection,lease,request);
    await _proveLessonAuthor(school,assigned,selection,lease,request);
    if (first!=second) throw _forbidden;
    return (context:second,snapshot:snapshot);
  }

  Future<ReviewedAssignedLessonDraft> reviewAssignedLessonDraft(
      SchoolMembership school,AssignedClass assigned,AssignedLessonDate selection,
      {required CancelToken cancel}) =>
    _withStaffFollowupTransport(cancel,(request) async {
      final path=_lessonAuthorPath(school,assigned,selection,request);
      final fence=_lessonAuthorFences(),key=fence.key(path),epoch=fence.epoch(key);
      if (!fence.mayReview(key)) throw _forbidden;
      final lease=await _session.access();
      final current=await _stableLessonAuthor(school,assigned,selection,lease,request);
      if (!identical(fence,_lessonAuthorFences()) || !fence.mayReview(key) ||
          fence.epoch(key)!=epoch || (current.snapshot?.revision ?? 0)>=9007199254740991) {
        throw _forbidden;
      }
      return ReviewedAssignedLessonDraft._(_timetableScope(school,assigned),school,assigned,
        selection,_lessonBearerHash(lease),key,epoch,current.context,current.snapshot);
    });

  ReviewedAssignedLessonIntent? prepareAssignedLessonDraft(
      ReviewedAssignedLessonDraft reviewed,String objective,List<String> activities,String wrapUp) {
    final content=reviewAssignedLessonContent(objective,activities,wrapUp);
    if (content==null) return null;
    final fence=_lessonAuthorFences();
    if (reviewed._scope!=_timetableScope(reviewed._school,reviewed._assigned) ||
        !fence.mayReview(reviewed._key)||fence.epoch(reviewed._key)!=reviewed._dispatchEpoch) {
      return null;
    }
    return ReviewedAssignedLessonIntent._(reviewed,content);
  }

  Future<ReviewedLessonDraftOutcome> confirmAssignedLessonDraft(
      SchoolMembership school,AssignedClass assigned,AssignedLessonDate selection,
      ReviewedAssignedLessonIntent intent,{required CancelToken cancel}) async {
    if (intent._attempted) return ReviewedLessonDraftOutcome.notSent;
    intent._attempted=true;
    var sent=false;
    final review=intent._review,content=intent.content;
    try {
      return await _withStaffFollowupTransport(cancel,(request) async {
        final path=_lessonAuthorPath(school,assigned,selection,request);
        final lease=await _session.access(),fence=_lessonAuthorFences();
        final key=fence.key(path);
        if (!identical(school,review._school)||!identical(assigned,review._assigned)||
            !identical(selection,review._selection)||review._scope!=_timetableScope(school,assigned)||
            _lessonBearerHash(lease)!=review._tokenHash||key!=review._key||
            !fence.mayReview(key)||fence.epoch(key)!=review._dispatchEpoch) {
          return ReviewedLessonDraftOutcome.notSent;
        }
        final fresh=await _stableLessonAuthor(school,assigned,selection,lease,request);
        if (fresh.context!=review._context||!_sameLessonDraftSnapshot(fresh.snapshot,review._before)) {
          return ReviewedLessonDraftOutcome.notSent;
        }
        final raw=await _lessonAuthorWire(path,school,assigned,selection,lease,request,
          requireOriginalMarker:true,body:{'expectedRevision':review.revision,'expectedSchoolDay':review.schoolDay,
            'expectedTimezone':review.timezone,'objective':content.objective,
            'activities':content.activities,'wrapUp':content.wrapUp},
          beforeSend:(){
            if (!identical(fence,_lessonAuthorFences())||!fence.reserve(key,review._dispatchEpoch)) {
              throw _forbidden;
            }
            sent=true;
          });
        if (raw==null) throw _invalid;
        final wire=_StaffCategoryWire(raw);
        final row=wire._object(2,(field)=>switch(field) {
          'snapshotId'=>wire._string(),'revision'=>wire._revision(),_=>throw _invalid,
        });
        wire._end();
        final snapshotId=_comparisonId(row['snapshotId']),revision=row['revision'] as int;
        if (revision!=review.revision+1||snapshotId==review._before?.snapshotId) throw _invalid;
        final observed=await _stableLessonAuthor(school,assigned,selection,lease,request);
        final snapshot=observed.snapshot;
        if (observed.context!=review._context||snapshot==null||
            snapshot.snapshotId!=snapshotId||snapshot.revision!=revision||
            snapshot.timezone!=review.timezone||!_sameLessonContent(snapshot.content,content)) {
          throw _invalid;
        }
        await _lessonAuthorLive(school,assigned,selection,lease,request);
        if (!identical(fence,_lessonAuthorFences())) throw _forbidden;
        fence.recorded(key,review._dispatchEpoch);
        return ReviewedLessonDraftOutcome.recorded;
      });
    } catch (_) {
      return sent?ReviewedLessonDraftOutcome.uncertain:ReviewedLessonDraftOutcome.notSent;
    }
  }
}

bool _hasOriginalLessonWriteMarker(Headers headers) {
  final values=headers.map.entries
      .where((entry)=>entry.key.toLowerCase()=='x-eduverse-lesson-write-scope')
      .expand((entry)=>entry.value).toList();
  return values.length==1&&values.single=='original-v1';
}

({bool identity,int? length}) _lessonDraftEnvelope(Headers headers,{required bool problem}) {
  List<String> values(String key)=>headers.map.entries
      .where((entry)=>entry.key.toLowerCase()==key).expand((entry)=>entry.value).toList();
  final directives=values('cache-control').expand((v)=>v.split(','))
      .map((v)=>v.trim().toLowerCase()).toList();
  final ages=values('age'),lengths=values('content-length'),encodings=values('content-encoding');
  final length=lengths.length==1?lengths.single.trim():null;
  final encoding=encodings.length==1?encodings.single.trim().toLowerCase():null;
  final media=values('content-type');
  // The real Spring advice returns application/problem+json on the exact
  // missing-pointer path. Never treat a cached/problem response as a 200.
  const allowed={'no-store','private','no-cache','max-age=0','must-revalidate'};
  final privateProblem=media.length==1&&RegExp(
      r'^application/problem\+json(?:;\s*charset=utf-8)?$',caseSensitive:false)
      .stringMatch(media.single.trim())==media.single.trim()&&
      values('content-range').isEmpty&&directives.contains('no-store')&&
      directives.every(allowed.contains);
  if ((problem?!privateProblem:!_staffFollowupPrivateReceipt(headers))||
      directives.toSet().length!=directives.length||
      ages.length>1||(ages.isNotEmpty&&ages.single.trim()!='0')||
      encodings.length>1||(encoding!=null&&!['identity','gzip'].contains(encoding))||
      lengths.length>1||(length!=null&&
        (RegExp(r'^(0|[1-9][0-9]{0,5})$').stringMatch(length)!=length||
          int.parse(length)>_lessonDraftWireBound))) {
    throw _invalid;
  }
  return (identity:encoding==null||encoding=='identity',length:length==null?null:int.parse(length));
}
