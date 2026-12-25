part of 'school_directory.dart';

// Separate author-only lane. The ordinary status and learner/guardian reads
// are unchanged. The paper is never requested during list discovery.
extension AssignedCourseQuizAuthorGrant on SchoolMembership {
  bool get canReadAssignedQuizAuthorPaper =>
      canReviewAssignedLearning && permissions.contains('learning.quizzes.manage');
}

enum StaffQuizAuthorState { draft, published, archived }

typedef _QuizAuthorRow = ({
  String id,
  String title,
  StaffQuizAuthorState state,
  int revision,
});

typedef _QuizAuthorQuestion = ({
  String id,
  int position,
  String prompt,
  List<String> choices,
  int correctIndex,
});

const _quizAuthorPageSize = 8;

String _quizAuthorText(Map<String, Object?> row, String field, int max) {
  final value = _staffLearningText(row, field, max);
  if (value.trim() != value ||
      RegExp(r'[\u2028\u2029]').hasMatch(value)) {
    throw _invalid;
  }
  // Reject unpaired UTF-16 surrogate escapes rather than displaying a
  // replacement character or ambiguous author content.
  final units = value.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final unit = units[i];
    if (unit >= 0xd800 && unit <= 0xdbff) {
      if (++i == units.length || units[i] < 0xdc00 || units[i] > 0xdfff) {
        throw _invalid;
      }
    } else if (unit >= 0xdc00 && unit <= 0xdfff) {
      throw _invalid;
    }
  }
  return value;
}

_QuizAuthorRow _quizAuthorRow(_StaffCategoryWire wire) {
  final fields = wire._object(4, (key) => switch (key) {
    'id' || 'title' || 'state' => wire._string(),
    'revision' => wire._revision(),
    _ => throw _invalid,
  });
  final revision = fields['revision'] as int;
  return (
    id: _id(fields),
    title: _quizAuthorText(fields, 'title', 140),
    state: switch (fields['state']) {
      'DRAFT' => StaffQuizAuthorState.draft,
      'PUBLISHED' when revision > 0 => StaffQuizAuthorState.published,
      'ARCHIVED' => StaffQuizAuthorState.archived,
      _ => throw _invalid,
    },
    revision: revision,
  );
}

List<_QuizAuthorQuestion> _quizAuthorQuestions(_StaffCategoryWire wire) {
  wire._require(0x5b);
  final rows = <_QuizAuthorQuestion>[];
  final ids = <String>{};
  if (!wire._take(0x5d)) {
    do {
      if (rows.length == 50) throw _invalid;
      final fields = wire._object(5, (key) => switch (key) {
        'id' || 'prompt' => wire._string(),
        'position' || 'correctIndex' => wire._revision(),
        'choices' => _quizAuthorChoices(wire),
        _ => throw _invalid,
      });
      final id = _id(fields);
      final position = fields['position'] as int;
      final correctIndex = fields['correctIndex'] as int;
      final choices = fields['choices'] as List<String>;
      if (position != rows.length + 1 ||
          !ids.add(id) ||
          correctIndex >= choices.length) {
        throw _invalid;
      }
      rows.add((
        id: id,
        position: position,
        prompt: _quizAuthorText(fields, 'prompt', 1000),
        choices: choices,
        correctIndex: correctIndex,
      ));
    } while (wire._take(0x2c));
    wire._require(0x5d);
  }
  return rows;
}

List<String> _quizAuthorChoices(_StaffCategoryWire wire) {
  wire._require(0x5b);
  final choices = <String>[];
  final distinct = <String>{};
  if (!wire._take(0x5d)) {
    do {
      if (choices.length == 6) throw _invalid;
      final choice = _quizAuthorText({'choice': wire._string()}, 'choice', 280);
      if (!distinct.add(choice.toLowerCase())) throw _invalid;
      choices.add(choice);
    } while (wire._take(0x2c));
    wire._require(0x5d);
  }
  if (choices.length < 2) throw _invalid;
  return List<String>.unmodifiable(choices);
}

// These objects expose no transport IDs or raw payload. Consumers must not
// persist private content. Release them on navigation/scope changes; bearer
// invalidation clears owned content synchronously even without UI notification.
final class StaffQuizAuthorPage {
  StaffQuizAuthorPage._(this._session, this._lease, this._course, this._cancel,
      this._data, this._nextId);
  final WorkspaceSession _session;
  final AccessLease _lease;
  final StaffAssignedCourse _course;
  final CancelToken _cancel;
  List<_QuizAuthorRow> _data;
  String? _nextId;
  void Function()? _unregister;
  bool _closed = false;
  StaffQuizAuthorPaper? _paper;
  int _paperRequest = 0;

  bool get isCurrent {
    if (!_closed && (_cancel.isCancelled || !_session.isCurrentBearer(_lease))) {
      dispose();
    }
    return !_closed;
  }
  List<StaffQuizAuthorSelection> get rows => !isCurrent
      ? const []
      : List.unmodifiable([
          for (var i = 0; i < _data.length; i++) StaffQuizAuthorSelection._(this, i),
        ]);
  bool get hasNext => isCurrent && _nextId != null;
  void dispose() {
    if (_closed) return;
    _closed = true;
    _data = const [];
    _paper?.dispose();
    _paper = null;
    _nextId = null;
    _unregister?.call();
    _unregister = null;
  }
}

final class StaffQuizAuthorSelection {
  StaffQuizAuthorSelection._(this._page, this._index);
  final StaffQuizAuthorPage _page;
  final int _index;
  _QuizAuthorRow? get _row => _page.isCurrent ? _page._data[_index] : null;
  String? get title => _row?.title;
  StaffQuizAuthorState? get state => _row?.state;
  bool get canOpenPaper => state == StaffQuizAuthorState.draft ||
      state == StaffQuizAuthorState.published;
}

final class StaffQuizAuthorPaper {
  StaffQuizAuthorPaper._(this._selection, this._session, this._lease, this._cancel,
      this._data);
  final StaffQuizAuthorSelection _selection;
  final WorkspaceSession _session;
  final AccessLease _lease;
  final CancelToken _cancel;
  List<_QuizAuthorQuestion> _data;
  void Function()? _unregister;
  bool _closed = false;

  bool get isCurrent {
    if (!_closed && (_cancel.isCancelled ||
        !_session.isCurrentBearer(_lease) || !_selection._page.isCurrent)) {
      dispose();
    }
    return !_closed;
  }
  String? get title => isCurrent ? _selection.title : null;
  StaffQuizAuthorState? get state => isCurrent ? _selection.state : null;
  List<StaffQuizAuthorQuestion> get questions => !isCurrent
      ? const []
      : List.unmodifiable([
          for (var i = 0; i < _data.length; i++) StaffQuizAuthorQuestion._(this, i),
        ]);
  void dispose() {
    if (_closed) return;
    _closed = true;
    _data = const [];
    _unregister?.call();
    _unregister = null;
  }
}

final class StaffQuizAuthorQuestion {
  StaffQuizAuthorQuestion._(this._paper, this._index);
  final StaffQuizAuthorPaper _paper;
  final int _index;
  _QuizAuthorQuestion? get _row => _paper.isCurrent ? _paper._data[_index] : null;
  int? get position => _row?.position;
  String? get prompt => _row?.prompt;
  int? get choiceCount => _row?.choices.length;
  String? choiceAt(int index) {
    final choices = _row?.choices;
    return choices == null || index < 0 || index >= choices.length
        ? null : choices[index];
  }
  int? get correctIndex => _row?.correctIndex;
}

extension AssignedCourseQuizAuthorDirectory on SchoolDirectory {
  void _quizAuthorCurrent(AccessLease lease, CancelToken cancel) {
    if (!_session.isCurrentBearer(lease)) throw _signedOut;
    if (cancel.isCancelled) throw _unavailable;
  }

  Future<AccessLease> _quizAuthorLease(CancelToken cancel) async {
    try {
      final lease = await _session.access();
      _quizAuthorCurrent(lease, cancel);
      return lease;
    } on NoWorkspaceSession {
      throw _signedOut;
    }
  }

  Future<String> _proveAssignedQuizAuthor(SchoolMembership school,
      StaffAssignedCourse course, AccessLease lease, CancelToken cancel) async {
    final assigned = course._assigned;
    _quizAuthorCurrent(lease, cancel);
    if (!school.canReadAssignedQuizAuthorPaper ||
        course.state == StaffCourseState.archived) {
      throw _forbidden;
    }
    final path = _requireAssignedLearning(school, assigned, cancel);
    final members = await _readMemberships(cancel: cancel,
        exactPrivateJson: true, retryUnauthorized: false,
        requireCompleteResponse: true);
    _quizAuthorCurrent(lease, cancel);
    final member = members.where((row) => row.id == school.id).firstOrNull;
    if (member == null || member.displayName != school.displayName ||
        !member.canReadAssignedQuizAuthorPaper) {
      throw _forbidden;
    }
    final classes = await _readAssignedClasses(school, cancel: cancel,
        exactReviewProof: true);
    _quizAuthorCurrent(lease, cancel);
    if (!classes.any((row) => row.yearId == assigned.yearId &&
        row.classId == assigned.classId && row.yearLabel == assigned.yearLabel &&
        row.label == assigned.label && row.section == assigned.section &&
        row.startsOn == assigned.startsOn && row.endsOn == assigned.endsOn)) {
      throw _forbidden;
    }
    // No academics.manage fallback: this lane only uses an exact assigned
    // class and a course already known through its authorized discovery.
    final module = await _readStaffQuizStatus(
      '/api/v1/schools/${school.id}/learning-capabilities', cancel,
      (wire) => wire._object(2, (key) => switch (key) {
        'canRead' || 'canManage' => wire._boolean(),
        _ => throw _invalid,
      }), maxBytes: 1024);
    _quizAuthorCurrent(lease, cancel);
    if (module['canRead'] != true ||
        (course.state == StaffCourseState.draft &&
            (module['canManage'] != true ||
                !member.permissions.contains('learning.courses.manage')))) {
      throw _forbidden;
    }
    final root = '$path/learning-courses/${course._row.id}/quizzes';
    final cap = await _readStaffQuizStatus('$root/capabilities', cancel,
      (wire) => wire._object(5, (key) => switch (key) {
        'courseTitle' || 'courseState' || 'classLabel' || 'section' ||
            'yearLabel' => wire._string(),
        _ => throw _invalid,
      }), maxBytes: 4096);
    _quizAuthorCurrent(lease, cancel);
    if (cap['courseTitle'] != course.title ||
        cap['courseState'] != course.state.name.toUpperCase() ||
        cap['classLabel'] != assigned.label || cap['section'] != assigned.section ||
        cap['yearLabel'] != assigned.yearLabel) {
      throw _invalid;
    }
    return root;
  }

  Future<StaffQuizAuthorPage> assignedQuizAuthorPage(SchoolMembership school,
      StaffAssignedCourse course, {StaffQuizAuthorPage? after,
      required CancelToken cancel}) => _boundedStaffQuizStatus(cancel, (request) async {
    final lease = await _quizAuthorLease(request);
    String? cursor;
    if (after != null) {
      if (!after.hasNext || !identical(after._course, course) ||
          !identical(after._session, _session)) {
        throw _forbidden;
      }
      cursor = after._nextId;
    }
    final path = await _proveAssignedQuizAuthor(school, course, lease, request);
    final rows = await _readStaffQuizStatus(path, request, (wire) {
      wire._require(0x5b);
      final items = <_QuizAuthorRow>[];
      var prior = cursor;
      if (!wire._take(0x5d)) {
        do {
          if (items.length == _quizAuthorPageSize + 1) throw _invalid;
          final row = _quizAuthorRow(wire);
          if (prior != null && row.id.compareTo(prior) <= 0) throw _invalid;
          prior = row.id;
          items.add(row);
        } while (wire._take(0x2c));
        wire._require(0x5d);
      }
      return items;
    }, query: {'limit': _quizAuthorPageSize + 1, 'after': ?cursor},
       maxBytes: 16 * 1024);
    _quizAuthorCurrent(lease, request);
    await _proveAssignedQuizAuthor(school, course, lease, request);
    if (after != null && !after.isCurrent) throw _signedOut;
    _quizAuthorCurrent(lease, cancel);
    final visible = List<_QuizAuthorRow>.of(rows.take(_quizAuthorPageSize));
    final page = StaffQuizAuthorPage._(_session, lease, course, cancel, visible,
        rows.length > _quizAuthorPageSize ? visible.last.id : null);
    try {
      page._unregister = _session.registerAccessCleanup(lease, page.dispose);
      return page;
    } on NoWorkspaceSession {
      page.dispose();
      throw _signedOut;
    }
  });

  Future<StaffQuizAuthorPaper> checkAssignedQuizAuthorPaper(SchoolMembership school,
      StaffAssignedCourse course, StaffQuizAuthorSelection selected,
      {required CancelToken cancel}) => _boundedStaffQuizStatus(cancel, (request) async {
    final serial = ++selected._page._paperRequest;
    selected._page._paper?.dispose();
    selected._page._paper = null;
    final lease = await _quizAuthorLease(request);
    final row = selected._row;
    if (row == null || row.state == StaffQuizAuthorState.archived ||
        !identical(selected._page._session, _session) ||
        !identical(selected._page._course, course)) {
      throw _forbidden;
    }
    final path = await _proveAssignedQuizAuthor(school, course, lease, request);
    final result = await _readStaffQuizStatus('$path/${row.id}', request,
        (wire) {
      final fields = wire._object(2, (key) => switch (key) {
        'quiz' => _quizAuthorRow(wire),
        'questions' => _quizAuthorQuestions(wire),
        _ => throw _invalid,
      });
      final parsed = fields['quiz'] as _QuizAuthorRow;
      final questions = fields['questions'] as List<_QuizAuthorQuestion>;
      // The native author lifecycle creates revision zero, appends one
      // question per revision, and increments once more on publication.
      // The summary and question queries can see different committed states;
      // a matching selected summary alone cannot prove a coherent paper.
      if (parsed != row) throw _invalid;
      final coherent = switch (parsed.state) {
        StaffQuizAuthorState.draft => parsed.revision <= 50 &&
            questions.length == parsed.revision,
        StaffQuizAuthorState.published => parsed.revision >= 2 &&
            parsed.revision <= 51 &&
            questions.length == parsed.revision - 1,
        StaffQuizAuthorState.archived => false,
      };
      if (!coherent) throw _invalid;
      return questions;
    }, maxBytes: 1024 * 1024);
    _quizAuthorCurrent(lease, request);
    await _proveAssignedQuizAuthor(school, course, lease, request);
    if (selected._row != row || selected._page._paperRequest != serial) {
      throw _signedOut;
    }
    _quizAuthorCurrent(lease, cancel);
    final paper = StaffQuizAuthorPaper._(selected, _session, lease, cancel, result);
    try {
      paper._unregister = _session.registerAccessCleanup(lease, paper.dispose);
      selected._page._paper = paper;
      return paper;
    } on NoWorkspaceSession {
      paper.dispose();
      throw _signedOut;
    }
  });
}


enum StaffQuizCreationOutcome { notSent, uncertain, recorded, observed }

final _quizCreationFences = Expando<_ReportTemplateVersionFence>();

final class ReviewedAssignedQuizCreation {
  ReviewedAssignedQuizCreation._(this._directory, this._school, this._course,
    this._lease, this._fence, this._claim, this._title);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  StaffAssignedCourse? _course;
  AccessLease? _lease;
  final _ReportTemplateVersionFence _fence;
  final int _claim;
  String? _title, _knownId;
  CancelToken? _operation;
  void Function()? _unregister;
  bool _attempted = false, _busy = false, _finished = false, _contradiction = false;

  bool get _current {
    final lease = _lease;
    if (lease == null || !_directory._session.isCurrentBearer(lease)) {
      forget();
    }
    return _title != null && _course != null;
  }
  String? get title => _current ? _title : null;
  bool get mayCheck => _current && _knownId != null && _attempted && !_busy && !_finished && !_contradiction;
  void forget() {
    _unregister?.call();
    _unregister = null;
    _school = null; _course = null; _lease = null;
    _title = null; _knownId = null;
    final operation = _operation;
    _operation = null;
    if (operation != null && !operation.isCancelled) operation.cancel();
  }

  Future<T> _run<T>(CancelToken caller, Future<T> Function(CancelToken) run) async {
    if (!_current || caller.isCancelled || _operation != null) throw _forbidden;
    final operation = _operation = CancelToken();
    CancelToken? forward = operation;
    unawaited(caller.whenCancel.then<void>((_) => forward?.cancel()));
    try {
      return await Future.any<T>([
        run(operation),
        operation.whenCancel.then<T>((_) => throw _signedOut),
      ]).timeout(const Duration(seconds: 30), onTimeout: () {
        if (!operation.isCancelled) operation.cancel();
        throw _unavailable;
      });
    } finally {
      forward = null;
      if (identical(_operation, operation)) _operation = null;
    }
  }
}

String? reviewAssignedQuizTitle(String raw) {
  if (raw.codeUnits.any((unit) => unit <= 0x1f || unit >= 0x7f && unit <= 0x9f)) return null;
  final value = _classCreationCanonical(raw, 140);
  if (value == null) return null;
  try { return _quizAuthorText({'title': value}, 'title', 140); }
  catch (_) { return null; }
}

extension ReviewedAssignedQuizCreationDirectory on SchoolDirectory {
  bool canReviewAssignedQuizCreation(SchoolMembership school, StaffAssignedCourse course) =>
    school.canReadAssignedQuizAuthorPaper && course.state != StaffCourseState.archived &&
    _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended;

  _ReportTemplateVersionFence _quizCreationFence() {
    var fence = _quizCreationFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _ReportTemplateVersionFence(_session.generation);
      _quizCreationFences[this] = fence;
    }
    return fence;
  }

  bool _quizCreationCurrent(SchoolMembership school, ReviewedAssignedQuizCreation review) =>
    identical(review._directory, this) && identical(review._school, school) &&
    review._current && canReviewAssignedQuizCreation(school, review._course!) &&
    identical(review._fence, _quizCreationFence());

  // Creation proofs use their exact owned bearer/transport, including after
  // response headers. The existing author read-only lane is untouched.
  Future<T> _readQuizCreation<T>(String path, AccessLease lease,
      CancelToken operation, T Function(String) parse, {required int maxBytes}) async {
    void current() => _quizAuthorCurrent(lease, operation);
    current();
    ResponseBody? remaining;
    try {
      final reply = await _dio.get<ResponseBody>(path,
        cancelToken: operation, options: Options(responseType: ResponseType.stream,
          followRedirects: false, receiveDataWhenStatusError: false,
          validateStatus: (status) => status == 200, headers: {
            'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json',
            'Cache-Control': 'no-store',
          }));
      remaining = reply.data;
      current();
      final body = remaining, envelope = _classCreationEnvelope(reply.headers, maxBytes);
      if (reply.statusCode != 200 || body == null) throw _invalid;
      remaining = null;
      final raw = await readBoundedUtf8Body(body.stream, maxBytes: maxBytes,
        ensureCurrent: current, abort: operation.cancel, cancellation: operation.whenCancel);
      current();
      if (envelope.identity && envelope.length != null && utf8.encode(raw).length != envelope.length) {
        throw _invalid;
      }
      final value = parse(raw);
      current();
      return value;
    } finally {
      if (remaining case final body?) {
        if (!operation.isCancelled) operation.cancel();
        unawaited(_detachQuizCreationBody(body));
      }
    }
  }

  Future<String> _proveQuizCreation(SchoolMembership school, StaffAssignedCourse course,
      AccessLease lease, CancelToken request) async {
    _quizAuthorCurrent(lease, request);
    if (!school.canReadAssignedQuizAuthorPaper || course.state == StaffCourseState.archived) {
      throw _forbidden;
    }
    final assigned = course._assigned;
    final path = _requireAssignedLearning(school, assigned, request);
    final member = await _readQuizCreation('/api/v1/me/schools', lease, request, (raw) {
      final wire=_StaffCategoryWire(raw),members=<SchoolMembership>[];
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
                do{
                  if(permissions.length>=512||!permissions.add(wire._string()))throw _invalid;
                }while(wire._take(0x2c));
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
      final exact = members.where((row) => row.id == school.id);
      if (members.map((row) => _comparisonId(row.id)).toSet().length != members.length ||
          exact.length != 1 || exact.single.slug.value != school.slug.value ||
          exact.single.displayName != school.displayName || !exact.single.canReadAssignedQuizAuthorPaper) {
        throw _forbidden;
      }
      return exact.single;
    }, maxBytes: 1024 * 1024);
    await _readQuizCreation('/api/v1/schools/${school.id}/my-classes', lease, request, (raw) {
      final wire=_StaffCategoryWire(raw);
      final scope=<(String,String)>{};
      final years=<String,(String,DateTime,DateTime)>{};
      var matching=false,count=0;
      wire._require(0x5b);
      if(!wire._take(0x5d)){
        do{
          if(++count>400)throw _invalid;
          final item=wire._object(9,(key)=>switch(key){
            'yearId'||'classId'||'yearLabel'||'label'||'section'||'startsOn'||'endsOn'=>wire._string(),
            'attendanceAvailable'||'canMarkAttendance'=>wire._boolean(),
            _=>throw _invalid,
          });
          final row=AssignedClass._parse(_assignmentAuthority,school.id,
            _session.generation,_session.protectedReadEpoch,item);
          if(!scope.add((row.yearId,row.classId)))throw _invalid;
          final year=(row.yearLabel,row.startsOn,row.endsOn);
          if(years.putIfAbsent(row.yearId,()=>year)!=year)throw _invalid;
          matching=matching||(row.yearId==assigned.yearId&&row.classId==assigned.classId&&
            row.yearLabel==assigned.yearLabel&&row.label==assigned.label&&row.section==assigned.section&&
            row.startsOn==assigned.startsOn&&row.endsOn==assigned.endsOn);
        }while(wire._take(0x2c));
        wire._require(0x5d);
      }
      wire._end();
      if (!matching) throw _forbidden;
      return true;
    }, maxBytes: 1024 * 1024);
    final module = await _readQuizCreation('/api/v1/schools/${school.id}/learning-capabilities',
      lease, request, (raw) {
        final wire = _StaffCategoryWire(raw);
        final value = wire._object(2, (key) => switch (key) {
          'canRead' || 'canManage' => wire._boolean(),
          _ => throw _invalid,
        });
        wire._end();
        return value;
      }, maxBytes: 1024);
    if (module['canRead'] != true ||
        (course.state == StaffCourseState.draft &&
            (module['canManage'] != true || !member.permissions.contains('learning.courses.manage')))) {
      throw _forbidden;
    }
    final root = '$path/learning-courses/${course._row.id}/quizzes';
    final cap = await _readQuizCreation('$root/capabilities', lease, request, (raw) {
      final wire = _StaffCategoryWire(raw);
      final value = wire._object(5, (key) => switch (key) {
        'courseTitle' || 'courseState' || 'classLabel' || 'section' ||
            'yearLabel' => wire._string(),
        _ => throw _invalid,
      });
      wire._end();
      return value;
    }, maxBytes: 4096);
    _quizAuthorCurrent(lease, request);
    if (cap['courseTitle'] != course.title ||
        cap['courseState'] != course.state.name.toUpperCase() ||
        cap['classLabel'] != assigned.label || cap['section'] != assigned.section ||
        cap['yearLabel'] != assigned.yearLabel) {
      throw _invalid;
    }
    return root;
  }

  Future<ReviewedAssignedQuizCreation> reviewAssignedQuizCreation(SchoolMembership school,
      StaffAssignedCourse selected, AccessLease lease, String raw, {required CancelToken cancel}) async {
    final title = reviewAssignedQuizTitle(raw);
    if (title == null || !_session.isCurrentBearer(lease) || cancel.isCancelled ||
        !canReviewAssignedQuizCreation(school, selected)) {
      throw _forbidden;
    }
    final fence = _quizCreationFence();
    final claim = Object.hash(fence.salt, school.id, selected._row.id, title);
    if (!fence.available(claim)) throw _forbidden;
    final operation = CancelToken();
    CancelToken? forward = operation;
    void Function()? unregister;
    try {
      unregister = _session.registerAccessCleanup(lease, operation.cancel);
      unawaited(cancel.whenCancel.then<void>((_) => forward?.cancel()));
      await Future.any<String>([
        _proveQuizCreation(school, selected, lease, operation),
        operation.whenCancel.then<String>((_) => throw _signedOut),
      ]).timeout(const Duration(seconds: 15), onTimeout: () {
        if (!operation.isCancelled) operation.cancel();
        throw _unavailable;
      });
    } on NoWorkspaceSession {
      throw _signedOut;
    } finally {
      forward = null;
      unregister?.call();
      if (!operation.isCancelled) operation.cancel();
    }
    if (cancel.isCancelled || !_session.isCurrentBearer(lease) ||
        !identical(fence, _quizCreationFence()) || !fence.available(claim)) {
      throw _forbidden;
    }
    final review = ReviewedAssignedQuizCreation._(this, school, selected, lease, fence, claim, title);
    try {
      review._unregister = _session.registerAccessCleanup(lease, review.forget);
      if (!canConfirmAssignedQuizCreation(school, review)) {
        review.forget(); throw _forbidden;
      }
      return review;
    } on NoWorkspaceSession {
      review.forget(); throw _signedOut;
    }
  }

  bool canConfirmAssignedQuizCreation(SchoolMembership school, ReviewedAssignedQuizCreation review) =>
    _quizCreationCurrent(school, review) && !review._attempted && !review._busy &&
    !review._finished && review._fence.available(review._claim);

  Future<StaffQuizCreationOutcome> confirmAssignedQuizCreation(SchoolMembership school,
      ReviewedAssignedQuizCreation review, {required bool confirmed, required CancelToken cancel}) async {
    final course = review._course, title = review._title, lease = review._lease;
    if (!confirmed || cancel.isCancelled || course == null || title == null || lease == null ||
        !canConfirmAssignedQuizCreation(school, review)) {
      return StaffQuizCreationOutcome.notSent;
    }
    review._busy = true;
    try {
      await review._run(cancel, (operation) async {
        void current() {
          _quizAuthorCurrent(lease, operation);
          if (!_quizCreationCurrent(school, review) || !identical(course, review._course) ||
              title != review._title) {
            throw _forbidden;
          }
        }
        final root = await _proveQuizCreation(school, course, lease, operation);
        current();
        if (review._attempted || !review._fence.claim(review._claim)) throw _forbidden;
        review._attempted = true;
        ResponseBody? remaining;
        final _QuizAuthorRow receipt;
        try {
          final reply = await _dio.request<ResponseBody>(root, data: {'title': title},
            cancelToken: operation, options: Options(method: 'POST', contentType: Headers.jsonContentType,
              responseType: ResponseType.stream, followRedirects: false, receiveDataWhenStatusError: false,
              validateStatus: (status) => status == 201, headers: {
                'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json', 'Cache-Control': 'no-store',
              }));
          remaining = reply.data;
          current();
          final body = remaining, envelope = _classCreationEnvelope(reply.headers, 2048);
          if (reply.statusCode != 201 || body == null) throw _invalid;
          remaining = null;
          final raw = await readBoundedUtf8Body(body.stream, maxBytes: 2048, ensureCurrent: current,
            abort: operation.cancel, cancellation: operation.whenCancel);
          if (envelope.identity && envelope.length != null && utf8.encode(raw).length != envelope.length) {
            throw _invalid;
          }
          final wire = _StaffCategoryWire(raw);
          receipt = _quizAuthorRow(wire); wire._end();
        } finally {
          if (remaining case final body?) {
            if (!operation.isCancelled) operation.cancel();
            unawaited(_detachQuizCreationBody(body));
          }
        }
        current();
        if (!RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch(receipt.id) ||
            receipt.title != title || receipt.state != StaffQuizAuthorState.draft || receipt.revision != 0) {
          review._contradiction = true; throw _invalid;
        }
        await _proveQuizCreation(school, course, lease, operation);
        current();
        review._knownId = receipt.id;
        await _observeQuizCreation(school, review, course, title, lease, operation);
        current();
      });
      if (cancel.isCancelled || !_quizCreationCurrent(school, review) || review._contradiction) {
        return StaffQuizCreationOutcome.uncertain;
      }
      review._finished = true;
      return StaffQuizCreationOutcome.recorded;
    } catch (_) {
      return review._attempted ? StaffQuizCreationOutcome.uncertain : StaffQuizCreationOutcome.notSent;
    } finally { review._busy = false; }
  }

  Future<void> _observeQuizCreation(SchoolMembership school, ReviewedAssignedQuizCreation review,
      StaffAssignedCourse course, String title, AccessLease lease, CancelToken operation) async {
    final id = review._knownId;
    if (id == null || review._contradiction) throw _forbidden;
    final root = await _proveQuizCreation(school, course, lease, operation);
    final point = await _readQuizCreation('$root/$id', lease, operation, (raw) {
      final wire = _StaffCategoryWire(raw);
      final value = wire._object(2, (key) => switch (key) {
        'quiz' => _quizAuthorRow(wire), 'questions' => _quizAuthorQuestions(wire),
        _ => throw _invalid,
      });
      wire._end();
      return value;
    }, maxBytes: 1024 * 1024);
    _quizAuthorCurrent(lease, operation);
    await _proveQuizCreation(school, course, lease, operation);
    if (!_quizCreationCurrent(school, review) || review._knownId != id) throw _signedOut;
    final row = point['quiz'] as _QuizAuthorRow;
    final questions = point['questions'] as List<_QuizAuthorQuestion>;
    if (row.id != id || row.title != title || row.state != StaffQuizAuthorState.draft ||
        row.revision != 0 || questions.isNotEmpty) {
      review._contradiction = true; throw _invalid;
    }
  }

  Future<StaffQuizCreationOutcome> checkAssignedQuizCreation(SchoolMembership school,
      ReviewedAssignedQuizCreation review, {required CancelToken cancel}) async {
    final course = review._course, title = review._title, lease = review._lease;
    if (course == null || title == null || lease == null || cancel.isCancelled ||
        !review.mayCheck || !_quizCreationCurrent(school, review)) {
      return StaffQuizCreationOutcome.uncertain;
    }
    review._busy = true;
    try {
      await review._run(cancel, (operation) =>
        _observeQuizCreation(school, review, course, title, lease, operation));
      if (cancel.isCancelled || !_quizCreationCurrent(school, review) || review._contradiction) {
        return StaffQuizCreationOutcome.uncertain;
      }
      review._finished = true;
      return StaffQuizCreationOutcome.observed;
    } catch (_) { return StaffQuizCreationOutcome.uncertain; }
    finally { review._busy = false; }
  }
}

Future<void> _detachQuizCreationBody(ResponseBody body) async {
  try {
    final subscription = body.stream.listen((_) {}, onError: (Object _) {});
    await subscription.cancel();
  } catch (_) { /* Owner operation abort already requested. */ }
}

enum StaffQuizAppendOutcome { notSent, uncertain, recorded, observed }

typedef ReviewedQuizQuestion = ({String prompt, List<String> choices, int correctIndex});

ReviewedQuizQuestion? reviewAssignedQuizQuestion(String rawPrompt, List<String> rawChoices, int correctIndex) {
  String? text(String raw, int max) {
    if (raw.codeUnits.any((unit) => unit <= 0x1f || unit >= 0x7f && unit <= 0x9f)) {
      return null;
    }
    final value = _classCreationCanonical(raw, max);
    if (value == null) return null;
    try { return _quizAuthorText({'text': value}, 'text', max); }
    catch (_) { return null; }
  }
  if (rawChoices.length < 2 || rawChoices.length > 6 ||
      correctIndex < 0 || correctIndex >= rawChoices.length) {
    return null;
  }
  final prompt = text(rawPrompt, 1000);
  if (prompt == null) return null;
  final choices = <String>[];
  final distinct = <String>{};
  for (final raw in rawChoices) {
    final value = text(raw, 280);
    if (value == null || !distinct.add(value.toLowerCase())) return null;
    choices.add(value);
  }
  // The server additionally enforces NFC equivalence; all server denial
  // responses remain unverified rather than an inferred successful append.
  return (prompt: prompt, choices: List.unmodifiable(choices), correctIndex: correctIndex);
}

String _quizQuestionDigest(List<_QuizAuthorQuestion> rows) =>
    sha256.convert(utf8.encode(jsonEncode([
      for (final row in rows) [row.id, row.position, row.prompt, row.choices, row.correctIndex],
    ]))).toString();

final _quizAppendFences = Expando<_ReportTemplateVersionFence>();

final class ReviewedAssignedQuizAppend {
  ReviewedAssignedQuizAppend._(this._directory, this._school, this._course,
      this._lease, this._before, this._prefix, this._proposal, this._fence, this._claim);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  StaffAssignedCourse? _course;
  AccessLease? _lease;
  _QuizAuthorRow? _before;
  String? _prefix, _receiptId;
  ReviewedQuizQuestion? _proposal;
  final _ReportTemplateVersionFence _fence;
  final int _claim;
  CancelToken? _operation;
  void Function()? _unregister;
  void Function()? _detachLifetime;
  bool _attempted = false, _busy = false, _finished = false, _contradiction = false;

  bool get _current {
    final lease = _lease;
    if (lease == null || !_directory._session.isCurrentBearer(lease)) forget();
    return _proposal != null && _before != null && _course != null;
  }
  String? get prompt => _current ? _proposal?.prompt : null;
  int get choiceCount => _current ? _proposal?.choices.length ?? 0 : 0;
  String? choiceAt(int index) => !_current || index < 0 || index >= choiceCount
      ? null : _proposal?.choices[index];
  int? get correctIndex => _current ? _proposal?.correctIndex : null;
  int? get expectedRevision => _current ? _before?.revision : null;
  String? get quizTitle => _current ? _before?.title : null;
  bool get mayCheck => _current && _attempted && !_busy && !_finished && !_contradiction;

  void forget() {
    _detachLifetime?.call(); _detachLifetime = null;
    _unregister?.call(); _unregister = null;
    _school = null; _course = null; _lease = null; _before = null;
    _prefix = null; _receiptId = null; _proposal = null;
    final operation = _operation; _operation = null;
    if (operation != null && !operation.isCancelled) operation.cancel();
  }

  Future<T> _run<T>(CancelToken caller, Future<T> Function(CancelToken) run) async {
    if (!_current || caller.isCancelled || _operation != null) throw _forbidden;
    final operation = _operation = CancelToken();
    CancelToken? forward = operation;
    unawaited(caller.whenCancel.then<void>((_) => forward?.cancel()));
    try {
      return await Future.any<T>([
        run(operation), operation.whenCancel.then<T>((_) => throw _signedOut),
      ]).timeout(const Duration(seconds: 30), onTimeout: () {
        if (!operation.isCancelled) operation.cancel();
        throw _unavailable;
      });
    } finally {
      forward = null;
      if (identical(_operation, operation)) _operation = null;
    }
  }
}

typedef _QuizAppendPaper = ({_QuizAuthorRow row, List<_QuizAuthorQuestion> questions});

_QuizAppendPaper _quizAppendPaper(String raw) {
  final wire = _StaffCategoryWire(raw);
  final fields = wire._object(2, (key) => switch (key) {
    'quiz' => _quizAuthorRow(wire), 'questions' => _quizAuthorQuestions(wire),
    _ => throw _invalid,
  });
  wire._end();
  return (row: fields['quiz'] as _QuizAuthorRow,
    questions: fields['questions'] as List<_QuizAuthorQuestion>);
}

extension ReviewedAssignedQuizAppendDirectory on SchoolDirectory {
  bool canReviewAssignedQuizAppend(SchoolMembership school, StaffAssignedCourse course,
      StaffQuizAuthorPaper paper, AccessLease lease) =>
    _session.isCurrentBearer(lease) && paper.isCurrent &&
    identical(paper._session, _session) && _session.isCurrentBearer(paper._lease) &&
    identical(paper._selection._page._course, course) &&
    canReviewAssignedQuizCreation(school, course) &&
    paper.state == StaffQuizAuthorState.draft && paper._data.length < 50 &&
    paper._selection._row?.revision == paper._data.length;

  _ReportTemplateVersionFence _quizAppendFence() {
    var fence = _quizAppendFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _ReportTemplateVersionFence(_session.generation);
      _quizAppendFences[this] = fence;
    }
    return fence;
  }

  bool _quizAppendCurrent(SchoolMembership school, ReviewedAssignedQuizAppend review) =>
    identical(review._directory, this) && identical(review._school, school) &&
    review._current && canReviewAssignedQuizCreation(school, review._course!) &&
    identical(review._fence, _quizAppendFence());

  Future<_QuizAppendPaper> _quizAppendPoint(SchoolMembership school, StaffAssignedCourse course,
      AccessLease lease, CancelToken operation, String id) async {
    final root = await _proveQuizCreation(school, course, lease, operation);
    final point = await _readQuizCreation('$root/$id', lease, operation, _quizAppendPaper,
      maxBytes: 1024 * 1024);
    await _proveQuizCreation(school, course, lease, operation);
    _quizAuthorCurrent(lease, operation);
    return point;
  }

  Future<ReviewedAssignedQuizAppend> reviewAssignedQuizAppend(SchoolMembership school,
      StaffAssignedCourse course, StaffQuizAuthorPaper paper, AccessLease lease,
      String rawPrompt, List<String> rawChoices, int correctIndex, {required CancelToken cancel}) async {
    final proposal = reviewAssignedQuizQuestion(rawPrompt, rawChoices, correctIndex);
    if (proposal == null || cancel.isCancelled || !canReviewAssignedQuizAppend(school, course, paper, lease)) {
      throw _forbidden;
    }
    final before = paper._selection._row!;
    final digest = _quizQuestionDigest(paper._data);
    final fence = _quizAppendFence();
    final claim = Object.hash(fence.salt, school.id, course._row.id, before.id, before.revision);
    if (!fence.available(claim)) throw _forbidden;
    final operation = CancelToken();
    CancelToken? forward = operation;
    void Function()? unregister;
    try {
      unregister = _session.registerAccessCleanup(lease, operation.cancel);
      unawaited(cancel.whenCancel.then<void>((_) => forward?.cancel()));
      final fresh = await Future.any<_QuizAppendPaper>([
        _quizAppendPoint(school, course, lease, operation, before.id),
        operation.whenCancel.then<_QuizAppendPaper>((_) => throw _signedOut),
      ]).timeout(const Duration(seconds: 15), onTimeout: () {
        if (!operation.isCancelled) operation.cancel();
        throw _unavailable;
      });
      if (fresh.row != before || _quizQuestionDigest(fresh.questions) != digest) throw _invalid;
    } on NoWorkspaceSession {
      throw _signedOut;
    } finally {
      forward = null; unregister?.call();
      if (!operation.isCancelled) operation.cancel();
    }
    if (cancel.isCancelled || !canReviewAssignedQuizAppend(school, course, paper, lease) ||
        !identical(fence, _quizAppendFence()) || !fence.available(claim)) {
      throw _forbidden;
    }
    final review = ReviewedAssignedQuizAppend._(this, school, course, lease,
      before, digest, proposal, fence, claim);
    try {
      review._unregister = _session.registerAccessCleanup(lease, review.forget);
      ReviewedAssignedQuizAppend? lifetimeOwner = review;
      review._detachLifetime = () => lifetimeOwner = null;
      unawaited(cancel.whenCancel.then<void>((_) => lifetimeOwner?.forget()));
      if (cancel.isCancelled || !canConfirmAssignedQuizAppend(school, review)) {
        review.forget(); throw _forbidden;
      }
      return review;
    } on NoWorkspaceSession {
      review.forget(); throw _signedOut;
    }
  }

  bool canConfirmAssignedQuizAppend(SchoolMembership school, ReviewedAssignedQuizAppend review) =>
    _quizAppendCurrent(school, review) && !review._attempted && !review._busy &&
    !review._finished && review._fence.available(review._claim);

  String? _matchQuizAppend(ReviewedAssignedQuizAppend review, _QuizAppendPaper point) {
    final before = review._before, proposal = review._proposal;
    if (before == null || proposal == null) throw _signedOut;
    final row = point.row, questions = point.questions;
    if (row.id != before.id || row.title != before.title || row.state != StaffQuizAuthorState.draft ||
        row.revision != before.revision + 1 || questions.length != row.revision ||
        _quizQuestionDigest(questions.take(before.revision).toList()) != review._prefix) {
      return null;
    }
    final appended = questions.last;
    if (appended.position != row.revision || appended.prompt != proposal.prompt ||
        appended.correctIndex != proposal.correctIndex || appended.choices.length != proposal.choices.length ||
        !List.generate(appended.choices.length, (i) => appended.choices[i] == proposal.choices[i]).every((same) => same) ||
        !RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch(appended.id) ||
        (review._receiptId != null && review._receiptId != appended.id)) {
      return null;
    }
    return appended.id;
  }

  Future<void> _observeQuizAppend(SchoolMembership school, ReviewedAssignedQuizAppend review,
      StaffAssignedCourse course, AccessLease lease, CancelToken operation) async {
    final before = review._before;
    if (before == null || review._contradiction) throw _forbidden;
    final point = await _quizAppendPoint(school, course, lease, operation, before.id);
    if (!_quizAppendCurrent(school, review)) throw _signedOut;
    if (_matchQuizAppend(review, point) == null) {
      final unchanged = point.row == before && _quizQuestionDigest(point.questions) == review._prefix;
      if (!unchanged || review._receiptId != null) review._contradiction = true;
      throw _invalid;
    }
  }

  Future<StaffQuizAppendOutcome> confirmAssignedQuizAppend(SchoolMembership school,
      ReviewedAssignedQuizAppend review, {required bool confirmed, required CancelToken cancel}) async {
    final course = review._course, lease = review._lease;
    if (!confirmed || cancel.isCancelled || course == null || lease == null ||
        !canConfirmAssignedQuizAppend(school, review)) {
      return StaffQuizAppendOutcome.notSent;
    }
    review._busy = true;
    try {
      await review._run(cancel, (operation) async {
        void current() {
          _quizAuthorCurrent(lease, operation);
          if (!_quizAppendCurrent(school, review)) throw _forbidden;
        }
        current();
        final before = review._before!, proposal = review._proposal!;
        final point = await _quizAppendPoint(school, course, lease, operation, before.id);
        current();
        if (point.row != before || _quizQuestionDigest(point.questions) != review._prefix) throw _forbidden;
        final root = await _proveQuizCreation(school, course, lease, operation);
        current();
        if (review._attempted || !review._fence.claim(review._claim)) throw _forbidden;
        review._attempted = true;
        ResponseBody? remaining;
        final _QuizAppendPaper receipt;
        try {
          final reply = await _dio.request<ResponseBody>('$root/${before.id}/questions',
            data: {'prompt': proposal.prompt, 'choices': proposal.choices,
              'correctIndex': proposal.correctIndex, 'expectedRevision': before.revision},
            cancelToken: operation, options: Options(method: 'POST', contentType: Headers.jsonContentType,
              responseType: ResponseType.stream, followRedirects: false, receiveDataWhenStatusError: false,
              validateStatus: (status) => status == 201, headers: {
                'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json', 'Cache-Control': 'no-store',
              }));
          remaining = reply.data;
          current();
          final body = remaining, envelope = _classCreationEnvelope(reply.headers, 1024 * 1024);
          if (reply.statusCode != 201 || body == null) throw _invalid;
          remaining = null;
          final raw = await readBoundedUtf8Body(body.stream, maxBytes: 1024 * 1024,
            ensureCurrent: current, abort: operation.cancel, cancellation: operation.whenCancel);
          if (envelope.identity && envelope.length != null && utf8.encode(raw).length != envelope.length) throw _invalid;
          receipt = _quizAppendPaper(raw);
        } finally {
          if (remaining case final body?) {
            if (!operation.isCancelled) operation.cancel();
            unawaited(_detachQuizCreationBody(body));
          }
        }
        current();
        final id = _matchQuizAppend(review, receipt);
        if (id == null) { review._contradiction = true; throw _invalid; }
        // An authenticated exact receipt pins its successor before any
        // subsequent proof can fail. Scope cleanup still erases this ID.
        review._receiptId = id;
        await _proveQuizCreation(school, course, lease, operation);
        current();
        await _observeQuizAppend(school, review, course, lease, operation);
        current();
      });
      if (cancel.isCancelled || !_quizAppendCurrent(school, review) || review._contradiction) {
        return StaffQuizAppendOutcome.uncertain;
      }
      review._finished = true;
      return StaffQuizAppendOutcome.recorded;
    } catch (_) {
      return review._attempted ? StaffQuizAppendOutcome.uncertain : StaffQuizAppendOutcome.notSent;
    } finally { review._busy = false; }
  }

  Future<StaffQuizAppendOutcome> checkAssignedQuizAppend(SchoolMembership school,
      ReviewedAssignedQuizAppend review, {required CancelToken cancel}) async {
    final course = review._course, lease = review._lease;
    if (course == null || lease == null || cancel.isCancelled || !review.mayCheck ||
        !_quizAppendCurrent(school, review)) {
      return StaffQuizAppendOutcome.uncertain;
    }
    review._busy = true;
    try {
      await review._run(cancel, (operation) => _observeQuizAppend(school, review, course, lease, operation));
      if (cancel.isCancelled || !_quizAppendCurrent(school, review) || review._contradiction) {
        return StaffQuizAppendOutcome.uncertain;
      }
      review._finished = true;
      return StaffQuizAppendOutcome.observed;
    } catch (_) { return StaffQuizAppendOutcome.uncertain; }
    finally { review._busy = false; }
  }
}

enum StaffQuizPublicationOutcome { notSent, uncertain, recorded, observed }

final class ReviewedAssignedQuizPublication {
  ReviewedAssignedQuizPublication._(this._directory, this._school, this._course,
      this._lease, this._before, this._prefix, this._questionCount, this._fence, this._claim);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  StaffAssignedCourse? _course;
  AccessLease? _lease;
  _QuizAuthorRow? _before;
  String? _prefix;
  int? _questionCount;
  bool _receiptKnown=false;
  final _ReportTemplateVersionFence _fence;
  final int _claim;
  CancelToken? _operation;
  void Function()? _unregister;
  void Function()? _detachLifetime;
  bool _attempted = false, _busy = false, _finished = false, _contradiction = false;

  bool get _current {
    final lease = _lease;
    if (lease == null || !_directory._session.isCurrentBearer(lease)) forget();
    return _prefix != null && _before != null && _course != null;
  }
  int? get questionCount => _current ? _questionCount : null;
  int? get expectedRevision => _current ? _before?.revision : null;
  String? get quizTitle => _current ? _before?.title : null;
  bool get mayCheck => _current && _attempted && !_busy && !_finished && !_contradiction;

  void forget() {
    _detachLifetime?.call(); _detachLifetime = null;
    _unregister?.call(); _unregister = null;
    _school = null; _course = null; _lease = null; _before = null;
    _prefix = null; _questionCount = null; _receiptKnown=false;
    final operation = _operation; _operation = null;
    if (operation != null && !operation.isCancelled) operation.cancel();
  }

  Future<T> _run<T>(CancelToken caller, Future<T> Function(CancelToken) run) async {
    if (!_current || caller.isCancelled || _operation != null) throw _forbidden;
    final operation = _operation = CancelToken();
    CancelToken? forward = operation;
    unawaited(caller.whenCancel.then<void>((_) => forward?.cancel()));
    try {
      return await Future.any<T>([
        run(operation), operation.whenCancel.then<T>((_) => throw _signedOut),
      ]).timeout(const Duration(seconds: 30), onTimeout: () {
        if (!operation.isCancelled) operation.cancel();
        throw _unavailable;
      });
    } finally {
      forward = null;
      if (identical(_operation, operation)) _operation = null;
    }
  }
}

extension ReviewedAssignedQuizPublicationDirectory on SchoolDirectory {
  bool canReviewAssignedQuizPublication(SchoolMembership school, StaffAssignedCourse course,
      StaffQuizAuthorPaper paper,AccessLease lease) =>
    _session.isCurrentBearer(lease)&&paper.isCurrent&&
    identical(paper._session,_session)&&_session.isCurrentBearer(paper._lease)&&
    identical(paper._selection._page._course,course)&&canReviewAssignedQuizCreation(school,course)&&
    paper.state==StaffQuizAuthorState.draft&&paper._data.isNotEmpty&&
    paper._selection._row?.revision==paper._data.length;

  bool _quizPublicationCurrent(SchoolMembership school,ReviewedAssignedQuizPublication review)=>
    identical(review._directory,this)&&identical(review._school,school)&&review._current&&
    canReviewAssignedQuizCreation(school,review._course!)&&identical(review._fence,_quizAppendFence());

  bool _matchQuizPublicationRow(ReviewedAssignedQuizPublication review,_QuizAuthorRow row){
    final before=review._before;
    return before!=null&&row.id==before.id&&row.title==before.title&&
      row.state==StaffQuizAuthorState.published&&row.revision==before.revision+1;
  }

  bool _matchQuizPublication(ReviewedAssignedQuizPublication review,_QuizAppendPaper point)=>
    _matchQuizPublicationRow(review,point.row)&&point.questions.length==review._questionCount&&
    _quizQuestionDigest(point.questions)==review._prefix;

  Future<ReviewedAssignedQuizPublication> reviewAssignedQuizPublication(SchoolMembership school,
      StaffAssignedCourse course, StaffQuizAuthorPaper paper, AccessLease lease,
      {required CancelToken cancel}) async {
    if (cancel.isCancelled || !canReviewAssignedQuizPublication(school, course, paper, lease)) {
      throw _forbidden;
    }
    final before = paper._selection._row!;
    final digest = _quizQuestionDigest(paper._data);
    final fence = _quizAppendFence();
    final claim = Object.hash(fence.salt, school.id, course._row.id, before.id, before.revision);
    if (!fence.available(claim)) throw _forbidden;
    final operation = CancelToken();
    CancelToken? forward = operation;
    void Function()? unregister;
    try {
      unregister = _session.registerAccessCleanup(lease, operation.cancel);
      unawaited(cancel.whenCancel.then<void>((_) => forward?.cancel()));
      final fresh = await Future.any<_QuizAppendPaper>([
        _quizAppendPoint(school, course, lease, operation, before.id),
        operation.whenCancel.then<_QuizAppendPaper>((_) => throw _signedOut),
      ]).timeout(const Duration(seconds: 15), onTimeout: () {
        if (!operation.isCancelled) operation.cancel();
        throw _unavailable;
      });
      if (fresh.row != before || _quizQuestionDigest(fresh.questions) != digest) throw _invalid;
    } on NoWorkspaceSession {
      throw _signedOut;
    } finally {
      forward = null; unregister?.call();
      if (!operation.isCancelled) operation.cancel();
    }
    if (cancel.isCancelled || !canReviewAssignedQuizPublication(school, course, paper, lease) ||
        !identical(fence, _quizAppendFence()) || !fence.available(claim)) {
      throw _forbidden;
    }
    final review = ReviewedAssignedQuizPublication._(this, school, course, lease,
      before, digest, paper._data.length, fence, claim);
    try {
      review._unregister = _session.registerAccessCleanup(lease, review.forget);
      ReviewedAssignedQuizPublication? lifetimeOwner = review;
      review._detachLifetime = () => lifetimeOwner = null;
      unawaited(cancel.whenCancel.then<void>((_) => lifetimeOwner?.forget()));
      if (cancel.isCancelled || !canConfirmAssignedQuizPublication(school, review)) {
        review.forget(); throw _forbidden;
      }
      return review;
    } on NoWorkspaceSession {
      review.forget(); throw _signedOut;
    }
  }

  bool canConfirmAssignedQuizPublication(SchoolMembership school, ReviewedAssignedQuizPublication review) =>
    _quizPublicationCurrent(school, review) && !review._attempted && !review._busy &&
    !review._finished && review._fence.available(review._claim);

  Future<void> _observeQuizPublication(SchoolMembership school, ReviewedAssignedQuizPublication review,
      StaffAssignedCourse course, AccessLease lease, CancelToken operation) async {
    final before = review._before;
    if (before == null || review._contradiction) throw _forbidden;
    final point = await _quizAppendPoint(school, course, lease, operation, before.id);
    if (!_quizPublicationCurrent(school, review)) throw _signedOut;
    if (!_matchQuizPublication(review, point)) {
      final unchanged = point.row == before && _quizQuestionDigest(point.questions) == review._prefix;
      if (!unchanged || review._receiptKnown) review._contradiction = true;
      throw _invalid;
    }
  }

  Future<StaffQuizPublicationOutcome> confirmAssignedQuizPublication(SchoolMembership school,
      ReviewedAssignedQuizPublication review, {required bool confirmed, required CancelToken cancel}) async {
    final course = review._course, lease = review._lease;
    if (!confirmed || cancel.isCancelled || course == null || lease == null ||
        !canConfirmAssignedQuizPublication(school, review)) {
      return StaffQuizPublicationOutcome.notSent;
    }
    review._busy = true;
    try {
      await review._run(cancel, (operation) async {
        void current() {
          _quizAuthorCurrent(lease, operation);
          if (!_quizPublicationCurrent(school, review)) throw _forbidden;
        }
        current();
        final before = review._before!;
        final point = await _quizAppendPoint(school, course, lease, operation, before.id);
        current();
        if (point.row != before || _quizQuestionDigest(point.questions) != review._prefix) throw _forbidden;
        final root = await _proveQuizCreation(school, course, lease, operation);
        current();
        if (review._attempted || !review._fence.claim(review._claim)) throw _forbidden;
        review._attempted = true;
        ResponseBody? remaining;
        final _QuizAuthorRow receipt;
        try {
          final reply = await _dio.request<ResponseBody>('$root/${before.id}/publication',
            data: {'expectedRevision': before.revision},
            cancelToken: operation, options: Options(method: 'PUT', contentType: Headers.jsonContentType,
              responseType: ResponseType.stream, followRedirects: false, receiveDataWhenStatusError: false,
              validateStatus: (status) => status == 200, headers: {
                'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json', 'Cache-Control': 'no-store',
              }));
          remaining = reply.data;
          current();
          final body = remaining, envelope = _classCreationEnvelope(reply.headers, 4096);
          if (reply.statusCode != 200 || body == null) throw _invalid;
          remaining = null;
          final raw = await readBoundedUtf8Body(body.stream, maxBytes: 4096,
            ensureCurrent: current, abort: operation.cancel, cancellation: operation.whenCancel);
          if (envelope.identity && envelope.length != null && utf8.encode(raw).length != envelope.length) throw _invalid;
          final wire=_StaffCategoryWire(raw);
          receipt=_quizAuthorRow(wire);wire._end();
        } finally {
          if (remaining case final body?) {
            if (!operation.isCancelled) operation.cancel();
            unawaited(_detachQuizCreationBody(body));
          }
        }
        current();
        review._receiptKnown=true;
        if(!_matchQuizPublicationRow(review, receipt)){
          review._contradiction=true;throw _invalid;
        }
        await _proveQuizCreation(school, course, lease, operation);
        current();
        await _observeQuizPublication(school, review, course, lease, operation);
        current();
      });
      if (cancel.isCancelled || !_quizPublicationCurrent(school, review) || review._contradiction) {
        return StaffQuizPublicationOutcome.uncertain;
      }
      review._finished = true;
      return StaffQuizPublicationOutcome.recorded;
    } catch (_) {
      return review._attempted ? StaffQuizPublicationOutcome.uncertain : StaffQuizPublicationOutcome.notSent;
    } finally { review._busy = false; }
  }

  Future<StaffQuizPublicationOutcome> checkAssignedQuizPublication(SchoolMembership school,
      ReviewedAssignedQuizPublication review, {required CancelToken cancel}) async {
    final course = review._course, lease = review._lease;
    if (course == null || lease == null || cancel.isCancelled || !review.mayCheck ||
        !_quizPublicationCurrent(school, review)) {
      return StaffQuizPublicationOutcome.uncertain;
    }
    review._busy = true;
    try {
      await review._run(cancel, (operation) => _observeQuizPublication(school, review, course, lease, operation));
      if (cancel.isCancelled || !_quizPublicationCurrent(school, review) || review._contradiction) {
        return StaffQuizPublicationOutcome.uncertain;
      }
      review._finished = true;
      return StaffQuizPublicationOutcome.observed;
    } catch (_) { return StaffQuizPublicationOutcome.uncertain; }
    finally { review._busy = false; }
  }
}
