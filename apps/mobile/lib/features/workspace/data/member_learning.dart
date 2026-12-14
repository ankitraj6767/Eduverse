part of 'school_directory.dart';

typedef _LearningScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);

final _observedOwnCourseExamScopes = Expando<_LearningScope>();

class LearningAccess {
  const LearningAccess._(this._scope);
  final _LearningScope _scope;
}

class LearningChild {
  const LearningChild._(
    this._scope,
    this._id,
    this._previousPage,
    this.displayName,
  );
  final _LearningScope _scope;
  final String _id;
  final LinkedChildCursor? _previousPage;
  final String displayName;
}

class LearningChildCursor {
  const LearningChildCursor._(this._scope, this._next);
  final _LearningScope _scope;
  final LinkedChildCursor _next;
}

class LearningChildrenPage {
  const LearningChildrenPage._(this.children, this.next);
  final List<LearningChild> children;
  final LearningChildCursor? next;
}

class LearningCourseCursor {
  const LearningCourseCursor._(this._scope, this._child, this._last);
  final _LearningScope _scope;
  final String? _child;
  final String _last;
}

final _learningSingleLineControls = RegExp(r'[\u0000-\u001f\u007f-\u009f]');
final _learningMultilineControls = RegExp(
  r'[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f-\u009f]',
);

String _learningText(
  Map<String, Object?> wire,
  String key,
  int max, {
  bool multiline = false,
}) {
  final value = _field(wire, key, max);
  if ((multiline ? _learningMultilineControls : _learningSingleLineControls)
      .hasMatch(value)) {
    throw _invalid;
  }
  return value;
}

class PublishedLearningCourse {
  const PublishedLearningCourse._(
    this._scope,
    this._child,
    this._courseId,
    this._subject,
    this.subjectLabel,
    this.title,
    this.summary,
    this._revision,
  );
  final _LearningScope _scope;
  final String? _child;
  final String _courseId;
  final String _subject;
  final String subjectLabel;
  final String title;
  final String summary;
  final int _revision;

  static PublishedLearningCourse _parse(
    _LearningScope scope,
    String? child,
    Map<String, Object?> row,
  ) {
    final version = row['revision'];
    if (row['state'] != 'PUBLISHED' ||
        version is! int ||
        version < 0 ||
        version > 9007199254740991) {
      throw _invalid;
    }
    return PublishedLearningCourse._(
      scope,
      child,
      _id(row),
      _id(row, 'subjectId'),
      _learningText(row, 'subjectLabel', 100),
      _learningText(row, 'title', 140),
      _learningText(row, 'summary', 1200, multiline: true),
      version,
    );
  }

  bool _sameRelease(PublishedLearningCourse selected) =>
      _courseId == selected._courseId &&
      _subject == selected._subject &&
      _revision == selected._revision &&
      subjectLabel == selected.subjectLabel &&
      title == selected.title &&
      summary == selected.summary;
}

class LearningCoursesPage {
  const LearningCoursesPage._(this.verifiedChildName, this.courses, this.next);
  final String? verifiedChildName;
  final List<PublishedLearningCourse> courses;
  final LearningCourseCursor? next;
}

class PublishedLearningLesson {
  const PublishedLearningLesson._(
    this._id,
    this.position,
    this.title,
    this.body,
  );
  final String _id;
  final int position;
  final String title;
  final String body;
}

class LearningCourseDetail {
  const LearningCourseDetail._(
    this.verifiedChildName,
    this.course,
    this.lessons,
  );
  final String? verifiedChildName;
  final PublishedLearningCourse course;
  final List<PublishedLearningLesson> lessons;
}

extension MemberLearningDirectory on SchoolDirectory {
  _LearningScope _learningScope(SchoolMembership school) => (
    _learningAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<LearningAccess> learningAccess(
    SchoolMembership school, {
    CancelToken? cancel,
  }) async {
    final scope = _learningScope(school);
    final available = await _getObject(
      '/api/v1/schools/${school.id}/my-learning/capabilities',
      cancel: cancel,
      parse: (row) {
        final enabled = row['enabled'];
        if (enabled is! bool) throw _invalid;
        return enabled;
      },
    );
    if (!available || scope != _learningScope(school)) throw _forbidden;
    return LearningAccess._(scope);
  }

  Future<LearningChildrenPage> learningChildren(
    SchoolMembership school,
    LearningAccess access, {
    LearningChildCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _learningScope(school);
    if (access._scope != scope || (after != null && after._scope != scope)) {
      throw _forbidden;
    }
    final verified = await learningAccess(school, cancel: cancel);
    if (verified._scope != scope || scope != _learningScope(school)) {
      throw _forbidden;
    }
    final page = await myChildren(school, after: after?._next, cancel: cancel);
    if (scope != _learningScope(school)) throw _forbidden;
    return LearningChildrenPage._(
      List.unmodifiable(
        page.children.map(
          (row) => LearningChild._(
            scope,
            row._studentId,
            after?._next,
            row.displayName,
          ),
        ),
      ),
      page.next == null ? null : LearningChildCursor._(scope, page.next!),
    );
  }

  Future<String?> _verifyLearningAudience(
    SchoolMembership school,
    _LearningScope scope,
    LearningChild? child,
    CancelToken? cancel,
  ) async {
    // The exact course reads enforce module and placement themselves. Reprove
    // the student's account link or the guardian's exact child first as well.
    if (child == null) {
      final current = await myStudent(school, cancel: cancel);
      if (scope != _learningScope(school) ||
          current._scope != _studentHomeworkScope(school)) {
        throw _forbidden;
      }
      return null;
    }
    final page = await myChildren(
      school,
      after: child._previousPage,
      cancel: cancel,
    );
    if (scope != _learningScope(school) ||
        page.familyAccess?._scope != _familyScope(school)) {
      throw _forbidden;
    }
    final exact = page.children
        .where((row) => row._studentId == child._id)
        .firstOrNull;
    if (exact == null) throw _forbidden;
    return exact.displayName;
  }

  String _learningPath(SchoolMembership school, LearningChild? child) {
    final root = '/api/v1/schools/${school.id}/my-learning';
    return child == null
        ? '$root/courses'
        : '$root/children/${child._id}/courses';
  }

  Future<LearningCoursesPage> learningCourses(
    SchoolMembership school,
    LearningAccess access, {
    LearningChild? child,
    LearningCourseCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _learningScope(school);
    if (access._scope != scope ||
        (child != null && child._scope != scope) ||
        (after != null &&
            (after._scope != scope || after._child != child?._id))) {
      throw _forbidden;
    }
    final name = await _verifyLearningAudience(school, scope, child, cancel);
    final courses = await _get(
      _learningPath(school, child),
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      cancel: cancel,
      parse: (row) => PublishedLearningCourse._parse(scope, child?._id, row),
    );
    if (scope != _learningScope(school)) throw _forbidden;
    if (courses.length > SchoolDirectory.pageSize) throw _invalid;
    var last = after?._last;
    for (final course in courses) {
      if (last != null && course._courseId.compareTo(last) <= 0) throw _invalid;
      last = course._courseId;
    }
    return LearningCoursesPage._(
      name,
      List.unmodifiable(courses),
      courses.length == SchoolDirectory.pageSize
          ? LearningCourseCursor._(scope, child?._id, courses.last._courseId)
          : null,
    );
  }

  /// Deliberate own-course action. No guardian path, alternate selection or
  /// broader examination-calendar fallback.
  Future<OwnCourseExamSchedule?> ownCourseExamSchedule(
    SchoolMembership school,
    LearningAccess access,
    PublishedLearningCourse selected, {
    required CancelToken cancel,
  }) async {
    final scope = _learningScope(school);
    bool current() =>
        !cancel.isCancelled &&
        !_session.protectedReadsSuspended &&
        _session.phase == SessionPhase.signedIn &&
        scope == _learningScope(school);

    if (access._scope != scope ||
        selected._scope != scope ||
        selected._child != null ||
        !current()) {
      throw _forbidden;
    }
    final learnerScope = _studentHomeworkScope(school);
    Future<void> requireOwnLearner() async {
      if (!current()) throw _forbidden;
      final proof = await _readMyStudent(
        school,
        cancel: cancel,
        requireCompleteResponse: true,
      );
      if (!current() || proof?._scope != learnerScope) throw _forbidden;
    }

    await requireOwnLearner();
    final schedule = await _read<OwnCourseExamSchedule?>(
      '${_learningPath(school, null)}/${selected._courseId}/published-exams',
      cancel: cancel,
      onNotFound: () => null,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireJsonMediaType: true,
      rawJsonByteLimit: maxOwnCourseExamWireBytes,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        return parseOwnCourseExamSchedule(
          raw,
          courseId: selected._courseId,
          subjectLabel: selected.subjectLabel,
        );
      },
    );
    if (!current()) throw _forbidden;
    if (schedule != null) await requireOwnLearner();
    if (!current()) throw _forbidden;
    if (schedule != null) _observedOwnCourseExamScopes[schedule] = scope;
    return schedule;
  }

  /// Intentional own learner observation; never fabricates a calendar selector.
  Future<ReleasedExamResult?> readOwnCourseExamResult(
    SchoolMembership school,
    LearningAccess access,
    PublishedLearningCourse course,
    OwnCourseExamSchedule observed,
    OwnCourseExam exam, {
    required CancelToken cancel,
  }) async {
    final scope = _learningScope(school);
    bool current() =>
        !cancel.isCancelled &&
        !_session.protectedReadsSuspended &&
        _session.phase == SessionPhase.signedIn &&
        scope == _learningScope(school);
    if (!current() ||
        access._scope != scope ||
        course._scope != scope ||
        course._child != null ||
        _observedOwnCourseExamScopes[observed] != scope) {
      throw _forbidden;
    }
    final path = observed.matchingOwnResultPath(
      school.id,
      course._courseId,
      exam,
    );
    if (path == null) throw _forbidden;

    Future<void> requireSameSchedule() async {
      final fresh = await ownCourseExamSchedule(
        school,
        access,
        course,
        cancel: cancel,
      );
      if (!current() ||
          fresh == null ||
          fresh.fromSchoolDay != observed.fromSchoolDay ||
          fresh.matchingOwnResultPath(school.id, course._courseId, exam) !=
              path) {
        throw _forbidden;
      }
    }

    await requireSameSchedule();
    final result = await _read<ReleasedExamResult?>(
      path,
      cancel: cancel,
      onNotFound: () => null,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireJsonMediaType: true,
      rawJsonByteLimit: maxReleasedExamResultBytes,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        final result = _parseReleasedExamResult(raw);
        final keys = _examFieldTokens(raw).keys;
        if (keys.length != 5 ||
            !keys.toSet().containsAll({
              'version',
              'status',
              'points',
              'maximumPoints',
              'gradeLabel',
            })) {
          throw _invalid;
        }
        final grade = result.gradeLabel;
        if (grade != null &&
            grade.runes.any((r) => r < 32 || (r >= 127 && r <= 159))) {
          throw _invalid;
        }
        return result;
      },
    );
    // Both schedule observations independently recheck the own learner in the
    // same signed session. An exact result 404 is ambiguous without this.
    await requireSameSchedule();
    if (!current()) throw _forbidden;
    return result;
  }

  Future<LearningCourseDetail> learningCourseDetail(
    SchoolMembership school,
    LearningAccess access,
    PublishedLearningCourse selected, {
    LearningChild? child,
    CancelToken? cancel,
    bool readOwnLessonsOnly = false,
  }) async {
    final scope = _learningScope(school);
    if (access._scope != scope ||
        selected._scope != scope ||
        selected._child != child?._id ||
        (child != null && child._scope != scope) ||
        (readOwnLessonsOnly && child != null)) {
      throw _forbidden;
    }
    final name = await _verifyLearningAudience(school, scope, child, cancel);
    final detail = await _read(
      '${_learningPath(school, child)}/${selected._courseId}',
      cancel: cancel,
      requireCompleteResponse: child == null,
      parse: (wire) {
        if (wire is! Map<String, Object?>) throw _invalid;
        final header = wire['course'];
        final rows = wire['lessons'];
        if (header is! Map<String, Object?> ||
            rows is! List ||
            rows.isEmpty ||
            rows.length > 200) {
          throw _invalid;
        }
        final course = PublishedLearningCourse._parse(
          scope,
          child?._id,
          header,
        );
        if (!course._sameRelease(selected)) throw _forbidden;
        final lessons = <PublishedLearningLesson>[];
        final seen = <String>{};
        for (final row in rows) {
          if (row is! Map<String, Object?> ||
              row['position'] is! int ||
              row['position'] != lessons.length + 1 ||
              !seen.add(_id(row))) {
            throw _invalid;
          }
          lessons.add(
            PublishedLearningLesson._(
              _id(row),
              lessons.length + 1,
              _learningText(row, 'title', 140),
              _learningText(row, 'body', 18000, multiline: true),
            ),
          );
        }
        return LearningCourseDetail._(name, course, List.unmodifiable(lessons));
      },
    );
    if (readOwnLessonsOnly) {
      // The exact course endpoint enforces placement and publication at the
      // read. Reprove the own account and the module before returning it.
      await _verifyLearningAudience(school, scope, null, cancel);
      await learningAccess(school, cancel: cancel);
    }
    if (scope != _learningScope(school)) throw _forbidden;
    return detail;
  }
}
