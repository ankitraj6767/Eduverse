part of 'school_directory.dart';

typedef _StaffHonourScope = (SchoolDirectory, String, int, int);

extension StaffRecognitionMembership on SchoolMembership {
  bool get canReadStaffRecognition =>
      canReadStudents && permissions.contains('recognition.records.read');
}

final class StaffRecognitionStudent {
  const StaffRecognitionStudent._(this._scope, this._id,[this._draftPlacementLease]);
  final _StaffHonourScope _scope;
  final String _id;
  final AccessLease? _draftPlacementLease;
}

enum StaffHonourState {
  draft('Draft', 0),
  approved('Approved', 1),
  declined('Declined', 1),
  released('Released', 2),
  withdrawn('Withdrawn', 3);

  const StaffHonourState(this.label, this._revision);
  final String label;
  final int _revision;

  static StaffHonourState _parse(Object? value) => switch (value) {
    'DRAFT' => draft,
    'APPROVED' => approved,
    'DECLINED' => declined,
    'RELEASED' => released,
    'WITHDRAWN' => withdrawn,
    _ => throw _invalid,
  };
}

final class StaffRecognitionRecord {
  const StaffRecognitionRecord._(
    this._student,
    this._recordId, {
    required this.kind,
    required this.title,
    required this.year,
    required this.classLabel,
    required this.section,
    required this.recordedOn,
    required this.firstReleasedOn,
    required this.state,
  });

  final StaffRecognitionStudent _student;
  final String _recordId;
  final RecognitionKind kind;
  final String title;
  final String year;
  final String classLabel;
  final String section;
  final DateTime recordedOn;
  final DateTime? firstReleasedOn;
  final StaffHonourState state;

  static StaffRecognitionRecord _parse(
    StaffRecognitionStudent student,
    Map<String, Object?> row,
  ) {
    if (row.length != 10 || !row.containsKey('releasedOn')) throw _invalid;
    final state = StaffHonourState._parse(row['state']);
    final hasRelease =
        state == StaffHonourState.released ||
        state == StaffHonourState.withdrawn;
    final revision = row['revision'];
    final section = row['section'];
    final title = _field(row, 'title', 100);
    if (revision is! int ||
        revision != state._revision ||
        hasRelease != (row['releasedOn'] != null) ||
        section is! String ||
        section.length > 80 ||
        _honourControls.hasMatch(title)) {
      throw _invalid;
    }
    return StaffRecognitionRecord._(
      student,
      _id(row),
      kind: RecognitionKind._parse(row['kind']),
      title: title,
      year: _field(row, 'academicYearLabel', 100),
      classLabel: _field(row, 'classLabel', 100),
      section: section,
      recordedOn: _date(row, 'recordedOn'),
      firstReleasedOn: hasRelease ? _date(row, 'releasedOn') : null,
      state: state,
    );
  }

  bool _sameRecordedSource(StaffRecognitionRecord prior) =>
      identical(_student, prior._student) &&
      _recordId == prior._recordId &&
      kind == prior.kind &&
      title == prior.title &&
      year == prior.year &&
      classLabel == prior.classLabel &&
      section == prior.section &&
      recordedOn == prior.recordedOn &&
      (prior.firstReleasedOn == null ||
          firstReleasedOn == prior.firstReleasedOn) &&
      (state == prior.state ||
          (state._revision > prior.state._revision &&
              prior.state != StaffHonourState.declined &&
              state != StaffHonourState.declined) ||
          (state == StaffHonourState.declined &&
              prior.state == StaffHonourState.draft));
}

final class StaffRecognitionCursor {
  const StaffRecognitionCursor._(this._student, this._after);
  final StaffRecognitionStudent _student;
  final String _after;
}

typedef StaffRecognitionPage = ({
  List<StaffRecognitionRecord> records,
  StaffRecognitionCursor? next,
});

extension StaffRecognitionDirectory on SchoolDirectory {
  _StaffHonourScope _staffHonourScope(SchoolMembership school) =>
      (this, school.id, _session.generation, _session.protectedReadEpoch);

  String _staffHonourRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}';

  String _staffHonourPath(
    SchoolMembership school,
    StaffRecognitionStudent student,
  ) => '${_staffHonourRoot(school)}/students/${student._id}/recognition';

  void _guardStaffHonour(
    SchoolMembership school,
    StaffRecognitionStudent student,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        _staffHonourScope(school) != student._scope ||
        !school.canReadStaffRecognition) {
      throw _forbidden;
    }
  }

  Future<T> _staffHonourRead<T>(
    String path,
    CancelToken cancel, {
    Map<String, Object>? query,
    required int maxBytes,
    required T Function(Object?) parse,
  }) => _read(
    path,
    query: query,
    cancel: cancel,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireJsonMediaType: true,
    rawJsonByteLimit: maxBytes,
    parse: (raw) {
      if (raw is! String) throw _invalid;
      try {
        return parse(jsonDecode(raw));
      } on FormatException {
        throw _invalid;
      }
    },
  );

  Future<void> _proveStaffHonour(
    SchoolMembership school,
    StaffRecognitionStudent student,
    CancelToken cancel,
  ) async {
    _guardStaffHonour(school, student, cancel);
    final membership = (await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
    )).where((item) => item.id == school.id).firstOrNull;
    _guardStaffHonour(school, student, cancel);
    if (membership?.canReadStaffRecognition != true) throw _forbidden;
    await _staffHonourRead<void>(
      '${_staffHonourRoot(school)}/recognition/capabilities',
      cancel,
      maxBytes: 4096,
      parse: (data) {
        if (data is! Map<String, Object?> ||
            data.length != 6 ||
            data['canRead'] is! bool ||
            data['canDraft'] is! bool ||
            data['canReview'] is! bool ||
            data['canPublish'] is! bool) {
          throw _invalid;
        }
        _date(data, 'schoolToday');
        _field(data, 'titleGuidance', 1024);
        if (data['canRead'] != true) throw _forbidden;
      },
    );
    _guardStaffHonour(school, student, cancel);
  }

  Future<StaffRecognitionPage> staffRecognitionPage(
    SchoolMembership school,
    StaffRecognitionStudent student, {
    StaffRecognitionCursor? after,
    required CancelToken cancel,
  }) async {
    const limit = 16;
    if (after != null && !identical(after._student, student)) throw _forbidden;
    await _proveStaffHonour(school, student, cancel);
    final records = await _staffHonourRead(
      _staffHonourPath(school, student),
      cancel,
      query: {'limit': limit, 'after': ?after?._after},
      maxBytes: 24 * 1024,
      parse: (data) {
        if (data is! List || data.length > limit) throw _invalid;
        var previous = after?._after;
        final rows = <StaffRecognitionRecord>[];
        for (final row in data) {
          if (row is! Map<String, Object?>) throw _invalid;
          final item = StaffRecognitionRecord._parse(student, row);
          if (previous != null && previous.compareTo(item._recordId) >= 0) {
            throw _invalid;
          }
          rows.add(item);
          previous = item._recordId;
        }
        return List<StaffRecognitionRecord>.unmodifiable(rows);
      },
    );
    await _proveStaffHonour(school, student, cancel);
    return (
      records: records,
      next: records.length == limit
          ? StaffRecognitionCursor._(student, records.last._recordId)
          : null,
    );
  }

  Future<StaffRecognitionRecord> staffRecognitionRecord(
    SchoolMembership school,
    StaffRecognitionRecord selected, {
    required CancelToken cancel,
  }) async {
    final student = selected._student;
    await _proveStaffHonour(school, student, cancel);
    final item = await _staffHonourRead(
      '${_staffHonourPath(school, student)}/${selected._recordId}',
      cancel,
      maxBytes: 4096,
      parse: (data) {
        if (data is! Map<String, Object?>) throw _invalid;
        return StaffRecognitionRecord._parse(student, data);
      },
    );
    if (!item._sameRecordedSource(selected)) throw _forbidden;
    await _proveStaffHonour(school, student, cancel);
    return item;
  }
}


/// The private author-context projection, not a draft or an authorization to write.
typedef RecognitionDraftPlacementView=({String year,String classLabel,String section});
typedef RecognitionDraftPlacementReview=({DateTime schoolToday,List<RecognitionDraftPlacementView> placements});

extension StaffRecognitionDraftPlacementDirectory on SchoolDirectory {
  bool canReadRecognitionDraftPlacement(SchoolMembership school,StaffRecognitionStudent student)=>
    school.canReadStaffRecognition&&school.permissions.contains('recognition.draft')&&
    student._draftPlacementLease!=null&&_session.isCurrentBearer(student._draftPlacementLease)&&
    _staffHonourScope(school)==student._scope&&_session.phase==SessionPhase.signedIn&&
    !_session.protectedReadsSuspended;

  Future<RecognitionDraftPlacementReview> readRecognitionDraftPlacement(SchoolMembership school,
      StaffRecognitionStudent student,AccessLease lease,{required CancelToken cancel})async{
    if(!canReadRecognitionDraftPlacement(school,student))throw _forbidden;
    if(cancel.isCancelled||!_session.isCurrentBearer(lease))throw _signedOut;
    return _withStaffFollowupTransport(cancel,(request)async{
      final reader=_RecognitionDraftPlacementReader(this,school,student,lease,request);
      void Function()? unregister;
      Future<RecognitionDraftPlacementReview> observe()async{
        final day=await reader.prove();
        final rows=await reader.placements();
        if(await reader.prove()!=day)throw _forbidden;
        reader.current();
        return (schoolToday:day,placements:rows);
      }
      try{
        unregister=_session.registerAccessCleanup(lease,request.cancel);
        final result=await Future.any<RecognitionDraftPlacementReview>([
          observe(),request.whenCancel.then<RecognitionDraftPlacementReview>((_)=>
            throw (_session.isCurrentBearer(lease)?_unavailable:_signedOut)),
        ]).timeout(const Duration(seconds:30),onTimeout:(){request.cancel();throw _unavailable;});
        reader.current();
        return result;
      }on FormatException{
        throw _invalid;
      }finally{
        unregister?.call();
        if(!request.isCancelled)request.cancel();
      }
    });
  }
}

class _RecognitionDraftPlacementReader{
  _RecognitionDraftPlacementReader(this.directory,this.school,this.student,this.lease,this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final StaffRecognitionStudent student;
  final AccessLease lease;
  final CancelToken request;
  String get root=>'/api/v1/schools/${_comparisonId(school.id)}';
  void current(){
    if(request.isCancelled||!directory._session.isCurrentBearer(lease))throw _signedOut;
    if(!directory.canReadRecognitionDraftPlacement(school,student))throw _forbidden;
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
    }finally{
      if(remaining case final body?){
        if(!request.isCancelled)request.cancel();
        unawaited(_detachClassNoticeCreationBody(body));
      }
    }
  }
  Future<void> membership()async{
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
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
        exact.length!=1||exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName||
        !exact.single.canReadStaffRecognition||!exact.single.permissions.contains('recognition.draft')){
      throw _forbidden;
    }
  }
  Future<DateTime> prove()async{
    await membership();
    final wire=_StaffCategoryWire(await read('$root/recognition/capabilities',4096));
    final caps=wire._object(6,(key)=>switch(key){
      'canRead'||'canDraft'||'canReview'||'canPublish'=>wire._boolean(),
      'schoolToday'||'titleGuidance'=>wire._string(),_=>throw _invalid,
    });
    wire._end();
    final day=_date(caps,'schoolToday');
    _field(caps,'titleGuidance',1024);
    if(caps['canRead']!=true||caps['canDraft']!=true)throw _forbidden;
    await membership();current();
    return day;
  }
  Future<List<RecognitionDraftPlacementView>> placements()async{
    // Only the originally selected opaque student is accepted; never list
    // or scan other students or fetch honours within the context reader.
    final wire=_StaffCategoryWire(await read('$root/students/${_comparisonId(student._id)}/recognition/draft-context',32*1024));
    final ids=<String>{},rows=<RecognitionDraftPlacementView>[];
    wire._object(1,(key){
      if(key!='placements')throw _invalid;
      wire._require(0x5b);
      if(!wire._take(0x5d)){
        do{
          if(rows.length>=20)throw _invalid;
          final row=wire._object(4,(key)=>switch(key){
            'academicYearId'||'academicYearLabel'||'classLabel'||'section'=>wire._string(),
            _=>throw _invalid,
          });
          final id=row['academicYearId'],year=_field(row,'academicYearLabel',100),
            label=_field(row,'classLabel',100),section=row['section'];
          if(id is! String||id!=id.toLowerCase()||!ids.add(_comparisonId(id))||section is! String||section.length>80||
              _honourControls.hasMatch(year)||_honourControls.hasMatch(label)||_honourControls.hasMatch(section)){
            throw _invalid;
          }
          rows.add((year:year,classLabel:label,section:section));
        }while(wire._take(0x2c));
        wire._require(0x5d);
      }
      return true;
    });
    wire._end();current();
    return List.unmodifiable(rows);
  }
}
