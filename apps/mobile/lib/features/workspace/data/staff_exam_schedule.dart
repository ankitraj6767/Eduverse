part of 'school_directory.dart';

const _staffExamPageSize = 15;
const _staffExamWireLimit = 96 * 1024;
typedef _StaffExamScope = (
  Object authority,
  SchoolMembership school,
  int account,
  int foreground,
);

enum StaffExamScheduleState {
  draft('Draft'),
  published('Published'),
  cancelled('Cancelled');

  const StaffExamScheduleState(this.label);
  final String label;
}

final class StaffExamScheduleEntry {
  const StaffExamScheduleEntry._(
    this._id, this._scope, this._academicIds, this._revision, {
    required this.classLabel,
    required this.section,
    required this.subjectLabel,
    required this.title,
    required this.examOn,
    required this.startsAt,
    required this.endsAt,
    required this.room,
    required this.state,
  });

  final String _id;
  final _StaffExamScope _scope;
  final (String, String, String, String) _academicIds;
  final int _revision;
  final String classLabel;
  final String section;
  final String subjectLabel;
  final String title;
  final DateTime examOn;
  final String startsAt;
  final String endsAt;
  final String? room;
  final StaffExamScheduleState state;
}

final class StaffExamScheduleCursor {
  const StaffExamScheduleCursor._(this._scope, this._last);
  final _StaffExamScope _scope;
  final String _last;
}

final class StaffExamSchedulePage {
  const StaffExamSchedulePage._(this.rows, this.next);
  final List<StaffExamScheduleEntry> rows;
  final StaffExamScheduleCursor? next;
}

extension StaffExamScheduleDirectory on SchoolDirectory {
  _StaffExamScope _staffExamScope(SchoolMembership school) => (
    _staffExamScheduleAuthority,
    school,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<StaffExamSchedulePage> staffExamSchedule(
    SchoolMembership school, {
    StaffExamScheduleCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _staffExamScope(school);
    bool current() =>
        !cancel.isCancelled &&
        !_session.protectedReadsSuspended &&
        _session.phase == SessionPhase.signedIn &&
        scope == _staffExamScope(school);
    if (!school.canReadStaffExamSchedule ||
        (after != null && after._scope != scope)) {
      throw _forbidden;
    }
    if (!current()) throw _signedOut;
    final members = await memberships(cancel: cancel, retryUnauthorized: false);
    if (!current()) throw _signedOut;
    if (!members.any((m) => m.id == school.id && m.canReadStaffExamSchedule)) {
      throw _forbidden;
    }

    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    } catch (_) {
      throw _unavailable;
    }
    bool live() => current() && _session.isCurrent(lease);
    if (!live()) throw _signedOut;
    final transport = CancelToken();
    CancelToken? forward = transport;
    cancel.whenCancel.then<void>((_) {
      forward?.cancel();
    });
    final List<StaffExamScheduleEntry> rows;
    try {
      // The existing exact school endpoint owns the module and permission
      // check. No fallback to personal exams, staff marks or roster endpoints.
      final response = await _dio.get<ResponseBody>(
        '/api/v1/schools/${school.id}/exam-sessions',
        queryParameters: {'limit': _staffExamPageSize, 'after': ?after?._last},
        cancelToken: transport,
        options: Options(
          responseType: ResponseType.stream,
          receiveDataWhenStatusError: false,
          followRedirects: false,
          validateStatus: (code) => code == 200,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      if (!live()) {
        transport.cancel();
        throw _signedOut;
      }
      final body = response.data;
      if (body == null) throw _invalid;
      final bytes = <int>[];
      await for (final chunk in body.stream) {
        if (!live()) {
          transport.cancel();
          throw _signedOut;
        }
        if (chunk.length > _staffExamWireLimit - bytes.length) {
          transport.cancel();
          throw _invalid;
        }
        bytes.addAll(chunk);
      }
      if (!live()) throw _signedOut;
      rows = _StaffExamWire(utf8.decode(bytes, allowMalformed: false), scope).parse();
    } on DioException catch (error) {
      if (!live()) throw _signedOut;
      throw switch (error.response?.statusCode) {
        401 => _signedOut,
        403 || 404 => _forbidden,
        _ => _unavailable,
      };
    } on FormatException {
      throw _invalid;
    } finally {
      forward = null;
    }

    var previous = after?._last;
    for (final row in rows) {
      if (previous != null && row._id.compareTo(previous) <= 0) throw _invalid;
      previous = row._id;
    }
    return StaffExamSchedulePage._(
      List.unmodifiable(rows),
      rows.length == _staffExamPageSize
          ? StaffExamScheduleCursor._(scope, rows.last._id)
          : null,
    );
  }
}

// Bound a single array of exact flat objects before decoding individual
// strings, so no marks/identity extensions or duplicate decoded keys survive.
final class _StaffExamWire {
  _StaffExamWire(this._wire, this._scope);
  final String _wire;
  final _StaffExamScope _scope;
  int _at = 0;

  List<StaffExamScheduleEntry> parse() {
    _require(0x5b);
    final rows = <StaffExamScheduleEntry>[];
    if (!_take(0x5d)) {
      do {
        if (rows.length == _staffExamPageSize) throw _invalid;
        rows.add(_row());
      } while (_take(0x2c));
      _require(0x5d);
    }
    _space();
    if (_at != _wire.length) throw _invalid;
    return rows;
  }

  StaffExamScheduleEntry exact() {
    final row = _row(requireRoom: true);
    _space();
    if (_at != _wire.length) throw _invalid;
    return row;
  }

  StaffExamScheduleEntry _row({bool requireRoom = false}) {
    _require(0x7b);
    final fields = <String, Object?>{};
    do {
      final key = _string();
      if (fields.containsKey(key)) throw _invalid;
      _require(0x3a);
      fields[key] = switch (key) {
        'id' ||
        'yearId' ||
        'termId' ||
        'classId' ||
        'subjectId' ||
        'classLabel' ||
        'section' ||
        'subjectLabel' ||
        'title' ||
        'examOn' ||
        'startsAt' ||
        'endsAt' ||
        'state' => _string(),
        'room' => _nullOrString(),
        'revision' => _revision(),
        _ => throw _invalid,
      };
    } while (_take(0x2c));
    _require(0x7d);
    // The current service emits room:null; OAS also permits no room key.
    if ((requireRoom && !fields.containsKey('room')) || fields.length != (fields.containsKey('room') ? 15 : 14)) throw _invalid;

    final start = _clock(fields, 'startsAt');
    final end = _clock(fields, 'endsAt');
    if (start.compareTo(end) >= 0) throw _invalid;
    return StaffExamScheduleEntry._(
      _id(fields), _scope, (_id(fields, 'yearId'), _id(fields, 'termId'), _id(fields, 'classId'), _id(fields, 'subjectId')), fields['revision']! as int,
      classLabel: _field(fields, 'classLabel', 100),
      section: _field(fields, 'section', 80),
      subjectLabel: _field(fields, 'subjectLabel', 100),
      title: _field(fields, 'title', 140),
      examOn: _date(fields, 'examOn'),
      startsAt: start,
      endsAt: end,
      room: fields['room'] == null ? null : _field(fields, 'room', 100),
      state: switch (fields['state']) {
        'DRAFT' => StaffExamScheduleState.draft,
        'PUBLISHED' => StaffExamScheduleState.published,
        'CANCELLED' => StaffExamScheduleState.cancelled,
        _ => throw _invalid,
      },
    );
  }

  Object? _nullOrString() {
    _space();
    if (!_wire.startsWith('null', _at)) return _string();
    _at += 4;
    return null;
  }

  String _string() {
    _space();
    final start = _at;
    _require(0x22);
    while (_at < _wire.length) {
      final ch = _wire.codeUnitAt(_at++);
      if (ch == 0x22) {
        final value = jsonDecode(_wire.substring(start, _at));
        if (value is String) return value;
        throw _invalid;
      }
      if (ch == 0x5c) _at++;
    }
    throw _invalid;
  }

  int _revision() {
    _space();
    final start = _at;
    while (_at < _wire.length) {
      final ch = _wire.codeUnitAt(_at);
      if (ch < 0x30 || ch > 0x39) break;
      if (++_at - start > 16) throw _invalid;
    }
    final raw = _wire.substring(start, _at);
    if (raw.isEmpty || (raw.length > 1 && raw.startsWith('0'))) throw _invalid;
    final number = int.parse(raw);
    if (number > 9007199254740991) throw _invalid;
    return number;
  }

  bool _take(int token) {
    _space();
    if (_at == _wire.length || _wire.codeUnitAt(_at) != token) return false;
    _at++;
    return true;
  }

  void _require(int token) {
    if (!_take(token)) throw _invalid;
  }

  void _space() {
    while (_at < _wire.length) {
      final ch = _wire.codeUnitAt(_at);
      if (ch != 0x20 && ch != 0x09 && ch != 0x0a && ch != 0x0d) return;
      _at++;
    }
  }
}

enum ExamStateOutcome { notSent, uncertain, recorded, observed }
final class ReviewedExamState {
  ReviewedExamState._(this._basis, this._epoch);
  StaffExamScheduleEntry? _basis;
  final Object _epoch;
  Object? _owner;
  bool _used = false, _laterSeen = false;
  StaffExamScheduleState get target => _basis?.state == StaffExamScheduleState.draft
      ? StaffExamScheduleState.published : StaffExamScheduleState.cancelled;
  int get revision => _basis?._revision ?? 0;
  void forget() { _basis = null; }
}
final class _ExamStateFence {
  _ExamStateFence(this.generation);
  final int generation;
  final salt = (Random.secure().nextInt(1 << 30), Random.secure().nextInt(1 << 30));
  final epochs = <int, Object>{};
  final pending = <int, Object>{};
  int key(StaffExamScheduleEntry row) => Object.hash(salt, row._scope.$2.id, row._id);
  Object? epoch(int key) {
    if (epochs.containsKey(key)) return epochs[key];
    if (epochs.length >= 2048) return null;
    return epochs[key] = Object();
  }
  Object? claim(int key, Object before) {
    if (!identical(epochs[key], before) || pending.containsKey(key)) return null;
    final owner = Object();
    pending[key] = owner;
    epochs[key] = Object();
    return owner;
  }
  void finish(int key, Object owner) {
    if (identical(pending[key], owner)) pending.remove(key);
  }
}
final _examStateFences = Expando<_ExamStateFence>();

bool _sameExamStateContent(StaffExamScheduleEntry a, StaffExamScheduleEntry b) =>
    a._scope == b._scope && a._id == b._id && a._academicIds == b._academicIds &&
    a.classLabel == b.classLabel && a.section == b.section && a.subjectLabel == b.subjectLabel &&
    a.title == b.title && a.examOn == b.examOn && a.startsAt == b.startsAt &&
    a.endsAt == b.endsAt && a.room == b.room;
bool _sameExamStateBasis(StaffExamScheduleEntry a, StaffExamScheduleEntry b) =>
    _sameExamStateContent(a, b) && a._revision == b._revision && a.state == b.state;
bool _examStatePrivateReceipt(Headers headers) {
  if (!_staffFollowupPrivateReceipt(headers)) return false;
  List<String> values(String name) => headers.map.entries.where((e) => e.key.toLowerCase() == name)
      .expand((e) => e.value).toList(growable: false);
  final directives = values('cache-control').expand((v) => v.split(','))
      .map((v) => v.trim().toLowerCase()).toList(growable: false);
  final age = values('age'), encoding = values('content-encoding'), length = values('content-length');
  return values('cache-control').length == 1 && directives.toSet().length == directives.length &&
      (age.isEmpty || (age.length == 1 && age.single.trim() == '0')) &&
      (encoding.isEmpty || (encoding.length == 1 && const {'identity', 'gzip'}.contains(encoding.single.trim().toLowerCase()))) &&
      (length.isEmpty || (length.length == 1 && RegExp(r'^(0|[1-9][0-9]{0,15})$').hasMatch(length.single.trim())));
}

extension ReviewedExamStateDirectory on SchoolDirectory {
  _ExamStateFence _examStateFence() {
    var fence = _examStateFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _ExamStateFence(_session.generation);
      _examStateFences[this] = fence;
    }
    return fence;
  }
  void _requireExamState(SchoolMembership school, StaffExamScheduleEntry row, CancelToken cancel) {
    if (cancel.isCancelled) throw _unavailable;
    if (!school.permissions.contains('exams.manage') || _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended || row._scope != _staffExamScope(school)) {
      throw _forbidden;
    }
  }
  Future<void> _proveExamState(SchoolMembership school, StaffExamScheduleEntry row, CancelToken cancel) async {
    _requireExamState(school, row, cancel);
    final memberships = await _readMemberships(cancel: cancel, retryUnauthorized: false,
        requireCompleteResponse: true, exactPrivateJson: true);
    _requireExamState(school, row, cancel);
    final exact = memberships.where((m) => m.id == school.id);
    if (exact.length != 1 || !exact.single.permissions.contains('exams.manage')) throw _forbidden;
  }
  bool canReviewExamState(SchoolMembership school, StaffExamScheduleEntry row) {
    if (!school.permissions.contains('exams.manage') || _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended || row._scope != _staffExamScope(school) ||
        row.state == StaffExamScheduleState.cancelled || row._revision >= 9007199254740991) {
      return false;
    }
    final fence = _examStateFence();
    return !fence.pending.containsKey(fence.key(row));
  }
  String _examStatePath(SchoolMembership school, StaffExamScheduleEntry row) =>
      '/api/v1/schools/${school.id}/exam-sessions/${row._id}';
  Future<StaffExamScheduleEntry> _exactExamStateRead(SchoolMembership school, StaffExamScheduleEntry row,
      CancelToken cancel) => _read<StaffExamScheduleEntry>(_examStatePath(school, row),
        cancel: cancel, retryUnauthorized: false, requireCompleteResponse: true, requirePrivateNoStore: true,
        requireExactUtf8JsonMediaType: true, rawJsonByteLimit: 8192, parse: (raw) {
          if (raw is! String) throw _invalid;
          final exact = _StaffExamWire(raw, row._scope).exact();
          if (exact._id != row._id) throw _invalid;
          return exact;
        });
  Future<void> _reproveExamStateBasis(SchoolMembership school, StaffExamScheduleEntry basis, CancelToken cancel) async {
    await _proveExamState(school, basis, cancel);
    if (!_sameExamStateBasis(basis, await _exactExamStateRead(school, basis, cancel))) throw _invalid;
    await _proveExamState(school, basis, cancel);
    _requireExamState(school, basis, cancel);
  }
  Future<ReviewedExamState> prepareExamState(SchoolMembership school, StaffExamScheduleEntry basis,
      {required CancelToken cancel}) async {
    if (!canReviewExamState(school, basis)) throw _forbidden;
    final fence = _examStateFence(), key = fence.key(basis), epoch = fence.epoch(key);
    if (epoch == null) throw _forbidden;
    await _reproveExamStateBasis(school, basis, cancel);
    _requireExamState(school, basis, cancel);
    if (!identical(fence.epoch(key), epoch) || fence.pending.containsKey(key)) throw _forbidden;
    return ReviewedExamState._(basis, epoch);
  }
  bool _matchesExamState(ReviewedExamState review, StaffExamScheduleEntry basis, StaffExamScheduleEntry actual) {
    if (actual._id == basis._id && actual._revision > basis._revision + 1) review._laterSeen = true;
    return !review._laterSeen && _sameExamStateContent(basis, actual) &&
        actual._revision == basis._revision + 1 && actual.state == review.target;
  }
  Future<void> _readExamStateEvidence(SchoolMembership school, ReviewedExamState review,
      StaffExamScheduleEntry basis, CancelToken cancel) async {
    await _proveExamState(school, basis, cancel);
    if (!_matchesExamState(review, basis, await _exactExamStateRead(school, basis, cancel))) throw _invalid;
    await _proveExamState(school, basis, cancel);
    _requireExamState(school, basis, cancel);
  }
  Future<ExamStateOutcome> confirmExamState(SchoolMembership school, ReviewedExamState review,
      {required CancelToken cancel}) async {
    final basis = review._basis;
    if (basis == null || review._used) return ExamStateOutcome.notSent;
    var sent = false;
    try {
      if (!canReviewExamState(school, basis)) return ExamStateOutcome.notSent;
      final fence = _examStateFence(), key = fence.key(basis);
      return await _withStaffFollowupTransport(cancel, (request) async {
        await _reproveExamStateBasis(school, basis, request);
        final lease = await _session.access();
        void live() {
          _requireExamState(school, basis, request);
          _requireExamState(school, basis, cancel);
          if (!_session.isCurrent(lease) || !identical(review._basis, basis)) throw _signedOut;
        }
        live();
        if (review._used) return ExamStateOutcome.notSent;
        final owner = fence.claim(key, review._epoch);
        if (owner == null) return ExamStateOutcome.notSent;
        review._owner = owner;
        review._used = true;
        sent = true;
        final response = await _dio.put<ResponseBody>('${_examStatePath(school, basis)}/state',
          data: {'state': review.target.name.toUpperCase(), 'expectedRevision': basis._revision}, cancelToken: request,
          options: Options(followRedirects: false, responseType: ResponseType.stream, receiveDataWhenStatusError: false,
            validateStatus: (status) => status == 200, contentType: Headers.jsonContentType,
            headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json', 'Cache-Control': 'no-store'}));
        live();
        final body = response.data;
        if (response.statusCode != 200 || body == null || !_examStatePrivateReceipt(response.headers)) {
          request.cancel();
          throw _invalid;
        }
        final raw = await readBoundedUtf8Body(body.stream, maxBytes: 8192, ensureCurrent: live, abort: request.cancel);
        final length = response.headers.value('content-length'), encoding = response.headers.value('content-encoding')?.trim().toLowerCase();
        if (length != null && (encoding == null || encoding == 'identity') && int.tryParse(length.trim()) != utf8.encode(raw).length) {
          throw _invalid;
        }
        if (!_matchesExamState(review, basis, _StaffExamWire(raw, basis._scope).exact())) throw _invalid;
        await _readExamStateEvidence(school, review, basis, request);
        live();
        fence.finish(key, owner);
        return ExamStateOutcome.recorded;
      });
    } catch (_) {
      return sent ? ExamStateOutcome.uncertain : ExamStateOutcome.notSent;
    }
  }
  Future<ExamStateOutcome> checkExamState(SchoolMembership school, ReviewedExamState review,
      {required CancelToken cancel}) async {
    final basis = review._basis, owner = review._owner;
    if (basis == null || owner == null) return ExamStateOutcome.uncertain;
    try {
      await _readExamStateEvidence(school, review, basis, cancel);
      _requireExamState(school, basis, cancel);
      if (!identical(review._basis, basis)) return ExamStateOutcome.uncertain;
      final fence = _examStateFence();
      fence.finish(fence.key(basis), owner);
      return ExamStateOutcome.observed;
    } catch (_) {
      return ExamStateOutcome.uncertain;
    }
  }
}


/// Only the maximum configured for the exact manager-selected session.
/// A null maximum is a verified absence of a policy, not a zero-mark result.
typedef StaffExamMarkPolicyMetadata = ({String? maximum});

extension StaffExamMarkPolicyMetadataDirectory on SchoolDirectory {
  bool canCheckStaffExamMarkPolicy(SchoolMembership school,StaffExamScheduleEntry selected)=>
      school.permissions.contains('exams.manage')&&selected._scope==_staffExamScope(school)&&
      _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended;

  Future<StaffExamMarkPolicyMetadata> checkStaffExamMarkPolicy(SchoolMembership school,
      StaffExamScheduleEntry selected,AccessLease lease,{required CancelToken cancel})async{
    if(cancel.isCancelled||!canCheckStaffExamMarkPolicy(school,selected)||!_session.isCurrentBearer(lease)){
      throw _forbidden;
    }
    final request=CancelToken();
    CancelToken? forward=request;
    unawaited(cancel.whenCancel.then<void>((_)=>forward?.cancel()));
    void current(){
      if(request.isCancelled||cancel.isCancelled||!_session.isCurrentBearer(lease)){
        throw _signedOut;
      }
      if(!canCheckStaffExamMarkPolicy(school,selected)){throw _forbidden;}
    }
    Future<void> prove()async{
      current();
      final members=await _readMemberships(cancel:request,retryUnauthorized:false,
        requireCompleteResponse:true,exactPrivateJson:true);
      current();
      final exact=members.where((m)=>m.id==school.id);
      if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
          exact.length!=1||exact.single.slug.value!=school.slug.value||
          exact.single.displayName!=school.displayName||!exact.single.permissions.contains('exams.manage')){
        throw _forbidden;
      }
    }
    Future<StaffExamMarkPolicyMetadata> exactRead()async{
      ResponseBody? remaining;
      try{
        await prove();current();
        final response=await _dio.get<ResponseBody>(
          '/api/v1/schools/${_comparisonId(school.id)}/exam-mark-sessions/${_comparisonId(selected._id)}',
          cancelToken:request,
          options:Options(responseType:ResponseType.stream,followRedirects:false,
            receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
            headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
        remaining=response.data;current();
        final envelope=_classCreationEnvelope(response.headers,8192),body=remaining;
        if(body==null||response.statusCode!=200){throw _invalid;}
        remaining=null;
        final raw=await readBoundedUtf8Body(body.stream,maxBytes:8192,ensureCurrent:current,
          abort:request.cancel,cancellation:request.whenCancel);
        if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length){throw _invalid;}
        current();
        final wire=_StaffCategoryWire(raw);
        final row=wire._object(8,(key)=>switch(key){
          'id'||'title'||'classLabel'||'section'||'subjectLabel'||'examOn'||'state'=>wire._string(),
          'maximumPoints'=>_nullableMarkField(wire,()=>_readMarkPoints(wire)),_=>throw _invalid,
        });
        wire._end();
        final maximum=row['maximumPoints'];
        final expectedState=switch(selected.state){
          StaffExamScheduleState.draft=>'DRAFT',StaffExamScheduleState.published=>'PUBLISHED',
          StaffExamScheduleState.cancelled=>'CANCELLED',
        };
        if(_id(row)!=selected._id||row['title']!=selected.title||
          row['classLabel']!=selected.classLabel||row['section']!=selected.section||
          row['subjectLabel']!=selected.subjectLabel||_date(row,'examOn')!=selected.examOn||
          row['state']!=expectedState||maximum==0){throw _invalid;}
        await prove();current();
        return (maximum:maximum is int?_displayMarkPoints(maximum):null);
      }on DioException catch(error){
        current();throw switch(error.response?.statusCode){
          401=>_signedOut,403||404=>_forbidden,_=>_unavailable,
        };
      }on FormatException{throw _invalid;}
      finally{
        if(remaining case final body?){
          if(!request.isCancelled){request.cancel();}
          unawaited(_detachClassNoticeCreationBody(body));
        }
      }
    }
    void Function()? cleanup;
    try{
      cleanup=_session.registerAccessCleanup(lease,request.cancel);
      final result=await Future.any<StaffExamMarkPolicyMetadata>([
        exactRead(),request.whenCancel.then<StaffExamMarkPolicyMetadata>((_)=>throw _signedOut),
      ]).timeout(const Duration(seconds:30),onTimeout:(){request.cancel();throw _unavailable;});
      current();return result;
    }on NoWorkspaceSession{throw _signedOut;}
    finally{forward=null;cleanup?.call();if(!request.isCancelled){request.cancel();}}
  }
}
