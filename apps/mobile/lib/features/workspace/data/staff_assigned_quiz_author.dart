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
