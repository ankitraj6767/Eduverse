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


// Explicit private draft authoring is separate from the existing context and
// reviewer panes. The native reviewed fingerprint binds the hidden class ID.
typedef _RecognitionAuthorPlacementRow=({String yearId,String year,String classLabel,String section});
typedef _RecognitionAuthorProposal=({int index,RecognitionKind kind,String title,String operation,String fingerprint});
typedef RecognitionAuthorPreview=({String year,String classLabel,String section,DateTime day,RecognitionKind kind,String title});
enum RecognitionAuthorOutcome {notSent,uncertain,recorded,observed}
final _recognitionAuthorFences=Expando<_ReportTemplateVersionFence>();
final _recognitionAuthorOperation=RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
final _recognitionAuthorRecord=RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-8[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
final _recognitionAuthorFingerprint=RegExp(r'^[0-9a-f]{64}$');
String _recognitionAuthorKind(RecognitionKind kind)=>switch(kind){
  RecognitionKind.academic=>'ACADEMIC',RecognitionKind.sport=>'SPORT',RecognitionKind.arts=>'ARTS',
  RecognitionKind.service=>'SERVICE',RecognitionKind.teamwork=>'TEAMWORK',RecognitionKind.otherPositive=>'OTHER_POSITIVE',
};
bool validRecognitionAuthorTitle(String title)=>title.isNotEmpty&&title.length<=100&&
    title.trim().isNotEmpty&&_appendJavaStrip(title)==title&&_wellFormedCurriculumAuthorUnicode(title)&&
    !_honourControls.hasMatch(title);

final class RecognitionAuthorPlacement{
  RecognitionAuthorPlacement._(this._recognitionAuthorOwner,this._recognitionAuthorIndex);
  final RecognitionDraftAuthoring _recognitionAuthorOwner;
  final int _recognitionAuthorIndex;
  _RecognitionAuthorPlacementRow? get _recognitionAuthorRow {
    if (!_recognitionAuthorOwner.isCurrent) { return null; }
    return _recognitionAuthorOwner._recognitionAuthorRows?[_recognitionAuthorIndex];
  }
  String? get year=>_recognitionAuthorRow?.year;
  String? get classLabel=>_recognitionAuthorRow?.classLabel;
  String? get section=>_recognitionAuthorRow?.section;
  @override
  String toString()=>'RecognitionAuthorPlacement';
}

final class RecognitionDraftAuthoring{
  RecognitionDraftAuthoring._(this._recognitionAuthorDirectory,this._recognitionAuthorSchool,
    this._recognitionAuthorStudent,this._recognitionAuthorLease,this._recognitionAuthorFence);
  final SchoolDirectory _recognitionAuthorDirectory;
  SchoolMembership? _recognitionAuthorSchool;
  StaffRecognitionStudent? _recognitionAuthorStudent;
  AccessLease? _recognitionAuthorLease;
  final _ReportTemplateVersionFence _recognitionAuthorFence;
  DateTime? _recognitionAuthorDay;
  List<_RecognitionAuthorPlacementRow>? _recognitionAuthorRows;
  List<RecognitionAuthorPlacement>? _recognitionAuthorChoices;
  _RecognitionAuthorProposal? _recognitionAuthorIntent;
  String? _recognitionAuthorReceipt;
  int? _recognitionAuthorClaim;
  CancelToken? _recognitionAuthorRequest,_recognitionAuthorLifetime;
  void Function()? _recognitionAuthorCleanup,_recognitionAuthorDetach;
  bool _recognitionAuthorAttempted=false,_recognitionAuthorBusy=false,_recognitionAuthorFinished=false;
  bool get isCurrent{
    final school=_recognitionAuthorSchool,student=_recognitionAuthorStudent,lease=_recognitionAuthorLease;
    if(school==null||student==null||lease==null||_recognitionAuthorLifetime?.isCancelled!=false||
        !_recognitionAuthorDirectory._session.isCurrentBearer(lease)||
        !_recognitionAuthorDirectory.canReadRecognitionDraftPlacement(school,student)){forget();}
    return _recognitionAuthorSchool!=null;
  }
  DateTime? get schoolDay=>isCurrent?_recognitionAuthorDay:null;
  List<RecognitionAuthorPlacement> get placements=>isCurrent?_recognitionAuthorChoices??const []:const [];
  RecognitionAuthorPreview? get preview{
    final intent=_recognitionAuthorIntent,rows=_recognitionAuthorRows,day=_recognitionAuthorDay;
    if(!isCurrent||intent==null||rows==null||day==null)return null;
    final row=rows[intent.index];
    return (year:row.year,classLabel:row.classLabel,section:row.section,day:day,kind:intent.kind,title:intent.title);
  }
  bool get mayCheck=>isCurrent&&_recognitionAuthorAttempted&&!_recognitionAuthorBusy&&
    !_recognitionAuthorFinished&&_recognitionAuthorReceipt!=null;
  void forget(){
    _recognitionAuthorCleanup?.call();_recognitionAuthorCleanup=null;
    _recognitionAuthorDetach?.call();_recognitionAuthorDetach=null;_recognitionAuthorLifetime=null;
    _recognitionAuthorSchool=null;_recognitionAuthorStudent=null;_recognitionAuthorLease=null;
    _recognitionAuthorDay=null;_recognitionAuthorRows=null;_recognitionAuthorChoices=null;
    _recognitionAuthorIntent=null;_recognitionAuthorReceipt=null;_recognitionAuthorClaim=null;
    _recognitionAuthorRequest?.cancel();_recognitionAuthorRequest=null;
  }
  Future<T> _runRecognitionAuthor<T>(CancelToken caller,Future<T> Function(CancelToken) run)async{
    if(!isCurrent||caller.isCancelled||_recognitionAuthorRequest!=null){throw _forbidden;}
    final request=_recognitionAuthorRequest=CancelToken();CancelToken? forward=request;
    unawaited(caller.whenCancel.then<void>((_)=>forward?.cancel()));
    try{
      return await Future.any<T>([run(request),request.whenCancel.then<T>((_)=>throw _signedOut)])
        .timeout(const Duration(seconds:30),onTimeout:(){request.cancel();throw _unavailable;});
    }finally{forward=null;if(identical(_recognitionAuthorRequest,request)){_recognitionAuthorRequest=null;}}
  }
  @override
  String toString()=>'RecognitionDraftAuthoring';
}

extension ReviewedRecognitionAuthorDirectory on SchoolDirectory{
  _ReportTemplateVersionFence _recognitionAuthorFenceForAccount(){
    var fence=_recognitionAuthorFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_ReportTemplateVersionFence(_session.generation);_recognitionAuthorFences[this]=fence;
    }
    return fence;
  }
  bool _recognitionAuthorCurrent(SchoolMembership school,RecognitionDraftAuthoring author)=>
    identical(author._recognitionAuthorDirectory,this)&&identical(author._recognitionAuthorSchool,school)&&author.isCurrent&&
      identical(author._recognitionAuthorFence,_recognitionAuthorFenceForAccount());
  Future<RecognitionDraftAuthoring> openRecognitionDraftAuthoring(SchoolMembership school,
      StaffRecognitionStudent student,AccessLease lease,{required CancelToken cancel})async{
    if(cancel.isCancelled||!canReadRecognitionDraftPlacement(school,student)||!_session.isCurrentBearer(lease)){
      throw _forbidden;
    }
    final author=RecognitionDraftAuthoring._(this,school,student,lease,_recognitionAuthorFenceForAccount());
    try{
      author._recognitionAuthorLifetime=cancel;
      author._recognitionAuthorCleanup=_session.registerAccessCleanup(lease,author.forget);
      RecognitionDraftAuthoring? owner=author;
      author._recognitionAuthorDetach=()=>owner=null;
      unawaited(cancel.whenCancel.then<void>((_)=>owner?.forget()));
      final context=await author._runRecognitionAuthor(cancel,(request)async{
        final reader=_RecognitionDraftAuthorReader(this,school,student,lease,request);
        return reader.context();
      });
      if(cancel.isCancelled||!_recognitionAuthorCurrent(school,author)){throw _signedOut;}
      author._recognitionAuthorDay=context.day;author._recognitionAuthorRows=context.rows;
      author._recognitionAuthorChoices=List.unmodifiable([
        for(var i=0;i<context.rows.length;i++)RecognitionAuthorPlacement._(author,i),
      ]);
      return author;
    }catch(_){author.forget();rethrow;}
  }
  Future<void> prepareRecognitionDraftAuthor(SchoolMembership school,RecognitionDraftAuthoring author,
      RecognitionAuthorPlacement placement,RecognitionKind kind,String title,{required CancelToken cancel})async{
    final student=author._recognitionAuthorStudent,lease=author._recognitionAuthorLease,row=placement._recognitionAuthorRow,
      day=author._recognitionAuthorDay;
    if(student==null||lease==null||row==null||day==null||cancel.isCancelled||
      !identical(placement._recognitionAuthorOwner,author)||!_recognitionAuthorCurrent(school,author)||
      !validRecognitionAuthorTitle(title)||author._recognitionAuthorIntent!=null||
      author._recognitionAuthorAttempted||author._recognitionAuthorBusy){throw _forbidden;}
    final fence=author._recognitionAuthorFence,
      claim=Object.hash(fence.salt,school.id,student._id,row.yearId,kind,title);
    if(!fence.available(claim)){throw _forbidden;}
    author._recognitionAuthorBusy=true;
    try{
      final intent=await author._runRecognitionAuthor(cancel,(request)async{
        final reader=_RecognitionDraftAuthorReader(this,school,student,lease,request);
        await reader.reprove(row,day);
        final wire=_StaffCategoryWire(await reader.post('review',{'academicYearId':row.yearId,
          'kind':_recognitionAuthorKind(kind),'title':title}));
        final response=wire._object(8,(key)=>switch(key){
          'academicYearLabel'||'classLabel'||'section'||'schoolDay'||'kind'||'title'||'operationId'||'expectedFingerprint'=>wire._string(),
          _=>throw _invalid,
        });
        wire._end();
        final operation=_field(response,'operationId',36),fingerprint=_field(response,'expectedFingerprint',64);
        if(response['academicYearLabel']!=row.year||response['classLabel']!=row.classLabel||response['section']!=row.section||
          _date(response,'schoolDay')!=day||response['kind']!=_recognitionAuthorKind(kind)||response['title']!=title||
          _recognitionAuthorOperation.stringMatch(operation)!=operation||
          _recognitionAuthorFingerprint.stringMatch(fingerprint)!=fingerprint){throw _invalid;}
        await reader.reprove(row,day);
        return (index:placement._recognitionAuthorIndex,kind:kind,title:title,operation:operation,fingerprint:fingerprint);
      });
      if(cancel.isCancelled||!_recognitionAuthorCurrent(school,author)||!fence.available(claim)){throw _forbidden;}
      author._recognitionAuthorIntent=intent;author._recognitionAuthorClaim=claim;
    }catch(_){author.forget();rethrow;}
    finally{author._recognitionAuthorBusy=false;}
  }
  bool canConfirmRecognitionDraftAuthor(SchoolMembership school,RecognitionDraftAuthoring author)=>
    _recognitionAuthorCurrent(school,author)&&author._recognitionAuthorIntent!=null&&author._recognitionAuthorClaim!=null&&
      author._recognitionAuthorFence.available(author._recognitionAuthorClaim!)&&!author._recognitionAuthorAttempted&&
      !author._recognitionAuthorBusy&&!author._recognitionAuthorFinished;
  Future<RecognitionAuthorOutcome> confirmRecognitionDraftAuthor(SchoolMembership school,RecognitionDraftAuthoring author,
      {required bool confirmed,required CancelToken cancel})async{
    final student=author._recognitionAuthorStudent,lease=author._recognitionAuthorLease,intent=author._recognitionAuthorIntent,
      day=author._recognitionAuthorDay,claim=author._recognitionAuthorClaim,rows=author._recognitionAuthorRows;
    if(!confirmed||cancel.isCancelled||student==null||lease==null||intent==null||day==null||claim==null||rows==null||
      !canConfirmRecognitionDraftAuthor(school,author)){return RecognitionAuthorOutcome.notSent;}
    final row=rows[intent.index];author._recognitionAuthorBusy=true;
    try{
      await author._runRecognitionAuthor(cancel,(request)async{
        final reader=_RecognitionDraftAuthorReader(this,school,student,lease,request);
        await reader.reprove(row,day);
        final wire=_StaffCategoryWire(await reader.post('confirm',{'academicYearId':row.yearId,
          'kind':_recognitionAuthorKind(intent.kind),'title':intent.title,'operationId':intent.operation,
          'expectedFingerprint':intent.fingerprint},beforeSend:(){
            reader.current();
            if(!_recognitionAuthorCurrent(school,author)||author._recognitionAuthorAttempted||
              !author._recognitionAuthorFence.claim(claim)){throw _forbidden;}
            author._recognitionAuthorAttempted=true;
          }));
        final receipt=wire._object(5,(key)=>switch(key){
          'id'||'state'||'operationId'||'intentFingerprint'=>wire._string(),'revision'=>wire._revision(),_=>throw _invalid,
        });
        wire._end();final id=_id(receipt);
        if(_recognitionAuthorRecord.stringMatch(id)!=id||receipt['state']!='DRAFT'||receipt['revision']!=0||
          receipt['operationId']!=intent.operation||receipt['intentFingerprint']!=intent.fingerprint){throw _invalid;}
        if(!_recognitionAuthorCurrent(school,author)){throw _signedOut;}
        author._recognitionAuthorReceipt=id;
        await reader.observe(id,row,day,intent);
      });
      if(cancel.isCancelled||!_recognitionAuthorCurrent(school,author)){throw _signedOut;}
      author._recognitionAuthorFinished=true;author.forget();return RecognitionAuthorOutcome.recorded;
    }on DirectoryFailure catch(error){
      if(error.kind!=DirectoryFailureKind.unavailable||author._recognitionAuthorReceipt==null||cancel.isCancelled||
        !_recognitionAuthorCurrent(school,author)){author.forget();}
      return author._recognitionAuthorAttempted?RecognitionAuthorOutcome.uncertain:RecognitionAuthorOutcome.notSent;
    }catch(_){author.forget();return author._recognitionAuthorAttempted?RecognitionAuthorOutcome.uncertain:RecognitionAuthorOutcome.notSent;}
    finally{author._recognitionAuthorBusy=false;}
  }
  Future<RecognitionAuthorOutcome> checkRecognitionDraftAuthor(SchoolMembership school,RecognitionDraftAuthoring author,
      {required CancelToken cancel})async{
    final student=author._recognitionAuthorStudent,lease=author._recognitionAuthorLease,intent=author._recognitionAuthorIntent,
      day=author._recognitionAuthorDay,id=author._recognitionAuthorReceipt,rows=author._recognitionAuthorRows;
    if(student==null||lease==null||intent==null||day==null||id==null||rows==null||cancel.isCancelled||!author.mayCheck||
      !_recognitionAuthorCurrent(school,author)){return RecognitionAuthorOutcome.uncertain;}
    author._recognitionAuthorBusy=true;
    try{
      await author._runRecognitionAuthor(cancel,(request)=>_RecognitionDraftAuthorReader(this,school,student,lease,request)
        .observe(id,rows[intent.index],day,intent));
      return !cancel.isCancelled&&_recognitionAuthorCurrent(school,author)?RecognitionAuthorOutcome.observed:RecognitionAuthorOutcome.uncertain;
    }catch(_){return RecognitionAuthorOutcome.uncertain;}
    finally{author._recognitionAuthorBusy=false;author.forget();}
  }
}

final class _RecognitionDraftAuthorReader extends _RecognitionDraftPlacementReader{
  _RecognitionDraftAuthorReader(super.directory,super.school,super.student,super.lease,super.request);
  String get recognitionRoot=>'$root/students/${_comparisonId(student._id)}/recognition';
  Future<({DateTime day,List<_RecognitionAuthorPlacementRow> rows})> context()async{
    final day=await prove(),rows=await authorPlacements();
    if(await prove()!=day){throw _forbidden;}
    current();return (day:day,rows:rows);
  }
  Future<void> reprove(_RecognitionAuthorPlacementRow row,DateTime day)async{
    final fresh=await context();
    if(fresh.day!=day||!fresh.rows.contains(row)){throw _forbidden;}
  }
  Future<List<_RecognitionAuthorPlacementRow>> authorPlacements()async{
    final wire=_StaffCategoryWire(await read('$recognitionRoot/draft-context',32*1024));
    final ids=<String>{},rows=<_RecognitionAuthorPlacementRow>[];
    wire._object(1,(key){
      if(key!='placements'){throw _invalid;}
      wire._require(0x5b);
      if(!wire._take(0x5d)){
        do{
          if(rows.length>=20){throw _invalid;}
          final row=wire._object(4,(key)=>switch(key){
            'academicYearId'||'academicYearLabel'||'classLabel'||'section'=>wire._string(),_=>throw _invalid,
          });
          final id=_comparisonId(_field(row,'academicYearId',36)),year=_field(row,'academicYearLabel',100),
            label=_field(row,'classLabel',100),section=row['section'];
          if(!ids.add(id)||section is! String||section.length>80||
              _honourControls.hasMatch(year)||_honourControls.hasMatch(label)||_honourControls.hasMatch(section)){
            throw _invalid;
          }
          rows.add((yearId:id,year:year,classLabel:label,section:section));
        }while(wire._take(0x2c));
        wire._require(0x5d);
      }
      return true;
    });
    wire._end();current();return List.unmodifiable(rows);
  }
  Future<String> post(String action,Map<String,Object?> body,{void Function()? beforeSend})async{
    ResponseBody? remaining;
    try{
      current();
      if((action=='review'&&beforeSend!=null)||(action=='confirm'&&beforeSend==null)||
        (action!='review'&&action!='confirm')){throw _invalid;}
      beforeSend?.call();
      final status=action=='review'?200:201;
      final reply=await directory._dio.post<ResponseBody>('$recognitionRoot/reviewed-draft/$action',data:body,cancelToken:request,
        options:Options(responseType:ResponseType.stream,followRedirects:false,receiveDataWhenStatusError:false,
          validateStatus:(code)=>code==status,contentType:Headers.jsonContentType,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;current();
      final envelope=_classCreationEnvelope(reply.headers,4096),received=remaining;
      if(received==null||reply.statusCode!=status){throw _invalid;}
      remaining=null;
      final raw=await readBoundedUtf8Body(received.stream,maxBytes:4096,ensureCurrent:current,
        abort:request.cancel,cancellation:request.whenCancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length){throw _invalid;}
      current();return raw;
    }on DioException catch(error){
      current();throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,503=>_unavailable,_=>_invalid};
    }on FormatException{throw _invalid;}
    finally{
      if(remaining case final body?){
        if(!request.isCancelled){request.cancel();}
        unawaited(_detachClassNoticeCreationBody(body));
      }
    }
  }
  Future<void> observe(String id,_RecognitionAuthorPlacementRow basis,DateTime day,_RecognitionAuthorProposal intent)async{
    await reprove(basis,day);
    final wire=_StaffCategoryWire(await read('$recognitionRoot/$id',4096)),absent=Object();
    final row=wire._object(10,(key)=>switch(key){
      'id'||'kind'||'title'||'academicYearLabel'||'classLabel'||'section'||'recordedOn'||'state'=>wire._string(),
      'revision'=>wire._revision(),
      'releasedOn'=>(() {
        wire._space();
        if(wire._wire.startsWith('null',wire._at)){wire._at+=4;return absent;}
        return wire._string();
      })(),_=>throw _invalid,
    });
    wire._end();
    if(!identical(row['releasedOn'],absent)||_id(row)!=id||row['kind']!=_recognitionAuthorKind(intent.kind)||
      row['title']!=intent.title||row['academicYearLabel']!=basis.year||row['classLabel']!=basis.classLabel||
      row['section']!=basis.section||_date(row,'recordedOn')!=day||row['state']!='DRAFT'||row['revision']!=0){throw _invalid;}
    await reprove(basis,day);current();
  }
}
