part of 'school_directory.dart';

const _staffLearningPageSize = 24;

extension StaffAssignedLearningGrant on SchoolMembership {
  bool get canReviewAssignedLearning =>
      permissions.contains('learning.courses.read') ||
      permissions.contains('learning.courses.manage');
}

enum StaffCourseState { draft, published, archived }

typedef _StaffCourseWire = ({
  String id,
  String subjectId,
  String subject,
  String title,
  String summary,
  StaffCourseState state,
  int revision,
});

class StaffAssignedCourse {
  const StaffAssignedCourse._(this._assigned, this._row);
  final AssignedClass _assigned;
  final _StaffCourseWire _row;

  String get title => _row.title;
  String get subject => _row.subject;
  StaffCourseState get state => _row.state;
}

class StaffAssignedCourseCursor {
  const StaffAssignedCourseCursor._(this._assigned, this._id);
  final AssignedClass _assigned;
  final String _id;
}

typedef StaffAssignedCoursesPage = ({
  List<StaffAssignedCourse> items,
  StaffAssignedCourseCursor? next,
});

typedef StaffAssignedCourseLesson = ({String title, String body});
typedef StaffAssignedCourseDetail = ({
  String title,
  String subject,
  String summary,
  StaffCourseState state,
  List<StaffAssignedCourseLesson> lessons,
});

String _staffLearningText(
  Map<String, Object?> row,
  String key,
  int max, {
  bool multiline = false,
}) {
  final value = _field(row, key, max);
  final control = multiline
      ? RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]')
      : RegExp(r'[\x00-\x1f\x7f-\x9f]');
  if (control.hasMatch(value)) throw _invalid;
  return value;
}

_StaffCourseWire _staffLearningCourse(Map<String, Object?> row) {
  final revision = row['revision'];
  if (row.length != 7 ||
      revision is! int ||
      revision < 0 ||
      revision > 9007199254740991) {
    throw _invalid;
  }
  return (
    id: _id(row),
    subjectId: _id(row, 'subjectId'),
    subject: _field(row, 'subjectLabel', 100),
    title: _staffLearningText(row, 'title', 140),
    summary: _staffLearningText(row, 'summary', 1200, multiline: true),
    state: switch (row['state']) {
      'DRAFT' => StaffCourseState.draft,
      'PUBLISHED' => StaffCourseState.published,
      'ARCHIVED' => StaffCourseState.archived,
      _ => throw _invalid,
    },
    revision: revision,
  );
}

extension StaffAssignedLearningDirectory on SchoolDirectory {
  String _requireAssignedLearning(
    SchoolMembership school,
    AssignedClass assigned,
    CancelToken cancel,
  ) {
    if (!school.canReviewAssignedLearning) throw _forbidden;
    if (cancel.isCancelled ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended) {
      throw _signedOut;
    }
    return _assignedPath(school, assigned);
  }

  Future<Object?> _readAssignedLearningWire(
    String path,
    CancelToken cancel, {
    Map<String, Object>? query,
    required int maxBytes,
  }) => _read(
    path,
    query: query,
    cancel: cancel,
    retryUnauthorized: false,
    rawJsonByteLimit: maxBytes,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    parse: (wire) {
      if (wire is! String) throw _invalid;
      try {
        return jsonDecode(wire);
      } on FormatException {
        throw _invalid;
      }
    },
  );

  Future<bool> _proveAssignedLearning(
    SchoolMembership school,
    AssignedClass assigned,
    CancelToken cancel,
  ) async {
    _requireAssignedLearning(school, assigned, cancel);
    final memberships = await _readMemberships(
      cancel: cancel,
      requireCompleteResponse: true,
      retryUnauthorized: false,
    );
    final member = memberships.where((row) => row.id == school.id).firstOrNull;
    if (member == null ||
        member.displayName != school.displayName ||
        !member.canReviewAssignedLearning) {
      throw _forbidden;
    }
    final classes = await _readAssignedClasses(
      school,
      cancel: cancel,
      requireCompleteResponse: true,
      retryUnauthorized: false,
    );
    if (!classes.any(
      (row) =>
          row.yearId == assigned.yearId &&
          row.classId == assigned.classId &&
          row.yearLabel == assigned.yearLabel &&
          row.label == assigned.label &&
          row.section == assigned.section,
    )) {
      throw _forbidden;
    }
    _requireAssignedLearning(school, assigned, cancel);
    final capability = await _readAssignedLearningWire(
      '/api/v1/schools/${school.id}/learning-capabilities',
      cancel,
      maxBytes: 1024,
    );
    _requireAssignedLearning(school, assigned, cancel);
    if (capability is! Map<String, Object?> ||
        capability.length != 2 ||
        capability['canRead'] != true ||
        capability['canManage'] is! bool) {
      throw _forbidden;
    }
    return capability['canManage'] == true &&
        member.permissions.contains('learning.courses.manage');
  }

  Future<StaffAssignedCoursesPage> assignedStaffCourses(
    SchoolMembership school,
    AssignedClass assigned, {
    StaffAssignedCourseCursor? after,
    required CancelToken cancel,
  }) async {
    final path = _requireAssignedLearning(school, assigned, cancel);
    if (after != null && !identical(after._assigned, assigned)) {
      throw _forbidden;
    }
    final mayManage = await _proveAssignedLearning(school, assigned, cancel);
    final wire = await _readAssignedLearningWire(
      '$path/learning-courses',
      cancel,
      query: {
        'limit': _staffLearningPageSize + 1,
        if (after != null) 'after': after._id,
      },
      maxBytes: 256 * 1024,
    );
    if (wire is! List || wire.length > _staffLearningPageSize + 1) {
      throw _invalid;
    }
    final rows = <StaffAssignedCourse>[];
    var prior = after?._id;
    for (final item in wire) {
      if (item is! Map<String, Object?>) throw _invalid;
      final row = _staffLearningCourse(item);
      if ((prior != null && row.id.compareTo(prior) <= 0) ||
          (!mayManage && row.state != StaffCourseState.published)) {
        throw _invalid;
      }
      prior = row.id;
      rows.add(StaffAssignedCourse._(assigned, row));
    }
    final stillManages = await _proveAssignedLearning(school, assigned, cancel);
    if (!stillManages &&
        rows.any((row) => row.state != StaffCourseState.published)) {
      throw _forbidden;
    }
    final visible = List<StaffAssignedCourse>.unmodifiable(
      rows.take(_staffLearningPageSize),
    );
    return (
      items: visible,
      next: rows.length > _staffLearningPageSize
          ? StaffAssignedCourseCursor._(assigned, visible.last._row.id)
          : null,
    );
  }

  Future<StaffAssignedCourseDetail> checkAssignedStaffCourse(
    SchoolMembership school,
    AssignedClass assigned,
    StaffAssignedCourse course, {
    required CancelToken cancel,
  }) async {
    final path = _requireAssignedLearning(school, assigned, cancel);
    if (!identical(course._assigned, assigned)) throw _forbidden;
    final mayManage = await _proveAssignedLearning(school, assigned, cancel);
    if (!mayManage && course.state != StaffCourseState.published) {
      throw _forbidden;
    }
    final wire = await _readAssignedLearningWire(
      '$path/learning-courses/${course._row.id}',
      cancel,
      // Accept real JSON escaping as well as UTF-8 bodies at the existing
      // per-lesson string limits, while bounding untrusted streaming input.
      maxBytes: 24 * 1024 * 1024,
    );
    if (wire is! Map<String, Object?> || wire.length != 2) throw _invalid;
    final head = wire['course'];
    final items = wire['lessons'];
    if (head is! Map<String, Object?> ||
        _staffLearningCourse(head) != course._row ||
        items is! List ||
        items.length > 200) {
      throw _invalid;
    }
    final lessons = <StaffAssignedCourseLesson>[];
    final ids = <String>{};
    for (final item in items) {
      if (item is! Map<String, Object?> ||
          item.length != 4 ||
          item['position'] is! int ||
          item['position'] != lessons.length + 1 ||
          !ids.add(_id(item))) {
        throw _invalid;
      }
      lessons.add((
        title: _staffLearningText(item, 'title', 140),
        body: _staffLearningText(item, 'body', 18000, multiline: true),
      ));
    }
    final stillManages = await _proveAssignedLearning(school, assigned, cancel);
    if (!stillManages && course.state != StaffCourseState.published) {
      throw _forbidden;
    }
    return (
      title: course.title,
      subject: course.subject,
      summary: course._row.summary,
      state: course.state,
      lessons: List<StaffAssignedCourseLesson>.unmodifiable(lessons),
    );
  }
}
