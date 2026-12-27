part of 'school_directory.dart';

/// An observation of configured dates and recorded placement facts, never a
/// participation interval, an effective enrollment date, or an eligibility
/// or transition decision.
final class PlacementTransitionContext {
  const PlacementTransitionContext._(
    this.schoolToday,
    this.timezone,
    this.sourceYearContainsSchoolToday,
    this.hasExactOutgoingPromotion,
    this.otherPlacementYearIncludesSchoolToday,
    this.hasLaterDatedPlacementYear,
  );

  final DateTime schoolToday;
  final String timezone;
  final bool sourceYearContainsSchoolToday;
  final bool hasExactOutgoingPromotion;
  final bool otherPlacementYearIncludesSchoolToday;
  final bool hasLaterDatedPlacementYear;

  static PlacementTransitionContext _parse(
    StudentPlacement selected,
    Map<String, Object?> raw,
  ) {
    final observed = _date(raw, 'schoolToday');
    final source = raw['sourceYearContainsSchoolToday'];
    final promotion = raw['hasExactOutgoingPromotion'];
    final other = raw['otherPlacementYearIncludesSchoolToday'];
    final later = raw['hasLaterDatedPlacementYear'];
    if (source is! bool ||
        promotion is! bool ||
        other is! bool ||
        later is! bool ||
        source !=
            (!observed.isBefore(selected.startsOn) &&
                !observed.isAfter(selected.endsOn))) {
      throw _invalid;
    }
    return PlacementTransitionContext._(
      observed,
      _lessonPlanZone(raw, 'timezone'),
      source,
      promotion,
      other,
      later,
    );
  }
}

extension PlacementTransitionContextDirectory on SchoolDirectory {
  bool canReadKnownPlacementTransition(SchoolMembership school,StudentPlacementLink student,StudentPlacement selected)=>
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
    identical(selected._student,student)&&school.canReadPlacementTransitionContext&&
    student._scope==_placementScope(school);

  Future<PlacementTransitionContext> readPlacementTransitionContext(
    SchoolMembership school,
    StudentPlacementLink student,
    StudentPlacement selected, {
    required CancelToken cancel,
    AccessLease? ownerLease,
  })async{
    if(cancel.isCancelled||!canReadKnownPlacementTransition(school,student,selected))throw _forbidden;
    final AccessLease lease;
    try{lease=ownerLease??await _session.access();}
    on NoWorkspaceSession{throw _signedOut;}
    if(cancel.isCancelled||!_session.isCurrentBearer(lease))throw _signedOut;
    final request=CancelToken(),interrupted=Completer<void>();
    void Function()? unregister,forward;
    void interrupt(){
      if(!interrupted.isCompleted)interrupted.complete();
      if(!request.isCancelled)request.cancel();
    }
    forward=interrupt;
    cancel.whenCancel.then<void>((_)=>forward?.call());
    final reader=_PlacementTransitionReader(this,school,student,selected,lease,request);
    Future<PlacementTransitionContext> observe()async{
      await reader.membership();
      final raw=await reader.read('/api/v1/schools/${_comparisonId(school.id)}/academic-years/${_comparisonId(selected._yearId)}'
        '/classes/${_comparisonId(selected._classId)}/students/${_comparisonId(student._studentId)}'
        '/placement-transition-context',_maxTransitionContextBytes);
      final record=PlacementTransitionContext._parse(selected,_TransitionContextJson(raw).parse());
      await reader.membership();
      reader.current();return record;
    }
    try{
      unregister=_session.registerAccessCleanup(lease,interrupt);
      final projection=await Future.any<PlacementTransitionContext>([
        observe(),
        interrupted.future.then<PlacementTransitionContext>((_)=>throw (_session.isCurrentBearer(lease)?_unavailable:_signedOut)),
      ]).timeout(const Duration(seconds:30),onTimeout:(){request.cancel();throw _unavailable;});
      reader.current();return projection;
    }on NoWorkspaceSession{throw _signedOut;}
    finally{
      forward=null;unregister?.call();
      if(!request.isCancelled)request.cancel();
    }
  }
}

class _PlacementTransitionReader{
  _PlacementTransitionReader(this.directory,this.school,this.student,this.selected,this.lease,this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final StudentPlacementLink student;
  final StudentPlacement selected;
  final AccessLease lease;
  final CancelToken request;
  void current(){
    if(request.isCancelled||!directory._session.isCurrentBearer(lease))throw _signedOut;
    if(!directory.canReadKnownPlacementTransition(school,student,selected))throw _forbidden;
  }
  Future<void> membership()async{
    // Both membership proofs use the same fixed bearer, strict complete
    // private wire, unique school and permission IDs and exact school metadata.
    // The native context independently checks opt-in and authority atomically.
    final wire=_StaffCategoryWire(await read('/api/v1/me/schools',1024*1024));
    final members=<SchoolMembership>[];
    wire._require(0x5b);
    if(!wire._take(0x5d)){
      do{
        if(members.length>=400)throw _invalid;
        final row=wire._object(4,(key)=>switch(key){
          'id'||'slug'||'displayName'=>wire._string(),
          'permissions'=>(() {
            final permissions=<String>{};
            wire._require(0x5b);
            if(!wire._take(0x5d)){
              do{if(permissions.length>=512||!permissions.add(wire._string()))throw _invalid;}
              while(wire._take(0x2c));
              wire._require(0x5d);
            }
            return permissions.toList();
          })(),_=>throw _invalid,
        });
        members.add(SchoolMembership.fromJson(row));
      }while(wire._take(0x2c));
      wire._require(0x5d);
    }
    wire._end();
    if(members.map((row)=>_comparisonId(row.id)).toSet().length!=members.length)throw _invalid;
    final exact=members.where((row)=>row.id==school.id);
    if(exact.length!=1||exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName||
        !exact.single.canReadPlacementTransitionContext){
      throw _forbidden;
    }
    current();
  }
  Future<String> read(String path,int bound)async{
    ResponseBody? remaining;
    try{
      current();
      final reply=await directory._dio.get<ResponseBody>(path,cancelToken:request,
        options:Options(responseType:ResponseType.stream,followRedirects:false,
          receiveDataWhenStatusError:false,validateStatus:(status)=>status==200,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;current();
      final received=remaining,envelope=_classCreationEnvelope(reply.headers,bound);
      if(received==null||reply.statusCode!=200)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(received.stream,maxBytes:bound,ensureCurrent:current,
        abort:request.cancel,cancellation:request.whenCancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      current();return raw;
    }on DioException catch(error){
      current();throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{
      if(remaining case final body?){
        if(!request.isCancelled)request.cancel();
        unawaited(_detachClassNoticeCreationBody(body));
      }
    }
  }
}

// Closed six-field scalar object; no nested/decoded-map parsing before
// checking decoded field identities. Cap bytes before copying or decoding.
const _maxTransitionContextBytes = 2048;

final class _TransitionContextJson {
  _TransitionContextJson(this._text);

  final String _text;
  int _at = 0;

  Map<String, Object?> parse() {
    _require(0x7b); // {
    final fields = <String, Object?>{};
    for (var index = 0; index < 6; index++) {
      if (index != 0) _require(0x2c); // ,
      final key = _string();
      if (fields.containsKey(key)) throw _invalid;
      _require(0x3a); // :
      fields[key] = switch (key) {
        'schoolToday' || 'timezone' => _string(),
        'sourceYearContainsSchoolToday' ||
        'hasExactOutgoingPromotion' ||
        'otherPlacementYearIncludesSchoolToday' ||
        'hasLaterDatedPlacementYear' => _boolean(),
        _ => throw _invalid,
      };
    }
    _require(0x7d); // }
    _skipWhitespace();
    if (_at != _text.length) throw _invalid;
    return fields;
  }

  String _string() {
    _skipWhitespace();
    final start = _at;
    _require(0x22);
    while (_at < _text.length) {
      final token = _text.codeUnitAt(_at++);
      if (token == 0x22) {
        final result = jsonDecode(_text.substring(start, _at));
        if (result is! String) throw _invalid;
        return result;
      }
      if (token == 0x5c) _at++; // JSON escape syntax is checked by jsonDecode.
    }
    throw _invalid;
  }

  bool _boolean() {
    _skipWhitespace();
    if (_text.startsWith('true', _at)) {
      _at += 4;
      return true;
    }
    if (_text.startsWith('false', _at)) {
      _at += 5;
      return false;
    }
    throw _invalid;
  }

  void _require(int token) {
    _skipWhitespace();
    if (_at == _text.length || _text.codeUnitAt(_at++) != token) throw _invalid;
  }

  void _skipWhitespace() {
    while (_at < _text.length) {
      final char = _text.codeUnitAt(_at);
      if (char != 0x20 && char != 0x09 && char != 0x0a && char != 0x0d) return;
      _at++;
    }
  }
}
