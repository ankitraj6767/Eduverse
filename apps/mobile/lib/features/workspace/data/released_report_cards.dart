part of 'school_directory.dart';

const _maxReleasedReportBytes = 512 * 1024;

typedef _ReportScope = (
  Object authority,
  String school,
  int account,
  int foreground,
);

class ReportCardChild {
  const ReportCardChild._(this._scope, this._id, this._after, this.displayName);
  final _ReportScope _scope;
  final String _id;
  final LinkedChildCursor? _after;
  final String displayName;
}

class ReportCardChildCursor {
  const ReportCardChildCursor._(this._scope, this._after);
  final _ReportScope _scope;
  final LinkedChildCursor _after;
}

class ReportCardChildrenPage {
  const ReportCardChildrenPage._(this.children, this.next);
  final List<ReportCardChild> children;
  final ReportCardChildCursor? next;
}

class ReportCardCursor {
  const ReportCardCursor._(this._scope, this._childId, this._last);
  final _ReportScope _scope;
  final String? _childId;
  final String _last;
}

class ReportCardSelection {
  const ReportCardSelection._(
    this._scope,
    this._childId,
    this._yearId,
    this._termId,
    this._cursor,
    this._after,
    this.termLabel,
    this.templateLabel,
    this.version,
  );
  final _ReportScope _scope;
  final String? _childId;
  final String _yearId;
  final String _termId;
  final String _cursor;
  final ReportCardCursor? _after;
  final String termLabel;
  final String templateLabel;
  final int version;

  ReleasedReportSnapshotKey get _snapshotKey => (
    cursor: _cursor,
    yearId: _yearId,
    termId: _termId,
    version: version,
    termLabel: termLabel,
    templateLabel: templateLabel,
  );
}

class ReportCardsPage {
  const ReportCardsPage._(
    this.cards,
    this.next,
    this.availabilityAccess,
    this.verifiedChildName,
  );
  final List<ReportCardSelection> cards;
  final ReportCardCursor? next;
  final ReportAvailabilityAccess availabilityAccess;
  // Null only for self-service; the child label comes from this page's proof.
  final String? verifiedChildName;
}

class ReleasedReportSection {
  const ReleasedReportSection._(this.kind, this.heading);
  final ReleasedReportSectionKind kind;
  final String heading;

  static ReleasedReportSection _parse(Map<String, Object?> data) {
    final kind = switch (data['kind']) {
      'EXAM_RESULTS' => ReleasedReportSectionKind.exams,
      'ATTENDANCE_SUMMARY' => ReleasedReportSectionKind.attendance,
      'TEACHER_REMARKS' => ReleasedReportSectionKind.teacher,
      'PRINCIPAL_REMARKS' => ReleasedReportSectionKind.principal,
      _ => throw _invalid,
    };
    return ReleasedReportSection._(kind, _field(data, 'heading', 90));
  }
}

class ReleasedReportExam {
  const ReleasedReportExam._(this.title, this.subject, this._mark);
  final String title;
  final String subject;
  final _ExactExamMark _mark;
  ExamResultStatus get status => _mark.status;
  String? get points =>
      _mark.points == null ? null : _showPoints(_mark.points!);
  String get maximumPoints => _showPoints(_mark.maximum);
  String? get gradeLabel => _mark.grade;
}

enum ReportAttendanceStatus {
  present('Present'),
  absent('Absent'),
  late('Late'),
  excused('Excused');

  const ReportAttendanceStatus(this.label);
  final String label;
}

class ReleasedReportAttendance {
  const ReleasedReportAttendance._(this.status, this.recordedDays);
  final ReportAttendanceStatus status;
  final int recordedDays;

  static ReleasedReportAttendance _parse(Map<String, Object?> data) {
    final status = switch (data['status']) {
      'PRESENT' => ReportAttendanceStatus.present,
      'ABSENT' => ReportAttendanceStatus.absent,
      'LATE' => ReportAttendanceStatus.late,
      'EXCUSED' => ReportAttendanceStatus.excused,
      _ => throw _invalid,
    };
    final count = data['recordedDays'];
    if (count is! int || count < 1 || count > 2147483647) throw _invalid;
    return ReleasedReportAttendance._(status, count);
  }
}

class ReleasedReportCard {
  const ReleasedReportCard._({
    required this.version,
    required this.studentName,
    required this.classLabel,
    required this.section,
    required this.termLabel,
    required this.templateLabel,
    required this.sections,
    required this.exams,
    required this.attendance,
    required this.teacherRemarks,
    required this.principalRemarks,
  });
  final int version;
  final String studentName;
  final String classLabel;
  final String section;
  final String termLabel;
  final String templateLabel;
  final List<ReleasedReportSection> sections;
  final List<ReleasedReportExam> exams;
  final List<ReleasedReportAttendance> attendance;
  final String? teacherRemarks;
  final String? principalRemarks;
}

int _reportVersion(Object? raw) {
  if (raw is! int || raw < 1 || raw > 9007199254740991) throw _invalid;
  return raw;
}

Map<String, Object?> _reportObject(Object? json) {
  if (json is! Map<String, Object?>) throw _invalid;
  return json;
}

List<Object?> _reportArray(Object? json, int max, {int min = 0}) {
  if (json is! List<Object?> || json.length > max || json.length < min) {
    throw _invalid;
  }
  return json;
}

String? _reportRemark(Object? value) {
  if (value == null) return null;
  if (value is! String || value.length > 1600) throw _invalid;
  return value.trim().isEmpty ? null : value;
}

ReleasedReportCard? _parseReleasedReportCard(
  Object? wire,
  ReportCardSelection listed,
) {
  if (wire is! String || wire.length > _maxReleasedReportBytes) throw _invalid;
  final data = _reportObject(jsonDecode(wire));
  final version = _reportVersion(data['version']);
  final term = _field(data, 'termLabel', 100);
  final template = _field(data, 'templateLabel', 120);
  if (version != listed.version) return null;
  if (term != listed.termLabel || template != listed.templateLabel) {
    throw _invalid;
  }

  final sections = _reportArray(data['sections'], 4, min: 1)
      .map((e) => ReleasedReportSection._parse(_reportObject(e)))
      .toList(growable: false);
  final sectionKinds = sections.map((item) => item.kind).toSet();
  if (sectionKinds.length != sections.length) throw _invalid;
  final marks = _reportArray(data['exams'], 100);
  final attendance = _reportArray(data['attendance'], 4)
      .map((e) => ReleasedReportAttendance._parse(_reportObject(e)))
      .toList(growable: false);
  if (attendance.map((e) => e.status).toSet().length != attendance.length) {
    throw _invalid;
  }
  final teacher = _reportRemark(data['teacherRemarks']);
  final principal = _reportRemark(data['principalRemarks']);
  if ((!sectionKinds.contains(ReleasedReportSectionKind.exams) &&
          marks.isNotEmpty) ||
      (!sectionKinds.contains(ReleasedReportSectionKind.attendance) &&
          attendance.isNotEmpty) ||
      (!sectionKinds.contains(ReleasedReportSectionKind.teacher) &&
          teacher != null) ||
      (!sectionKinds.contains(ReleasedReportSectionKind.principal) &&
          principal != null)) {
    throw _invalid;
  }

  final rawMarks = _rawReportExamRows(wire);
  if (rawMarks.length != marks.length) throw _invalid;
  final exams = <ReleasedReportExam>[];
  for (var i = 0; i < marks.length; i++) {
    final mark = _reportObject(marks[i]);
    exams.add(
      ReleasedReportExam._(
        _field(mark, 'examTitle', 140),
        _field(mark, 'subjectLabel', 100),
        _parseExamMarkFields(mark, _examFieldTokens(rawMarks[i])),
      ),
    );
  }
  return ReleasedReportCard._(
    version: version,
    studentName: _field(data, 'studentName', 160),
    classLabel: _field(data, 'classLabel', 100),
    section: _field(data, 'section', 80),
    termLabel: term,
    templateLabel: template,
    sections: List.unmodifiable(sections),
    exams: List.unmodifiable(exams),
    attendance: List.unmodifiable(attendance),
    teacherRemarks: teacher,
    principalRemarks: principal,
  );
}

// The entire body is valid JSON before calling this helper. Extract only the
// direct object entries of the declared root exams array, keeping decimals
// untouched for the shared exam mark parser.
List<String> _rawReportExamRows(String wire) {
  final tokens = _resultJsonToken.allMatches(wire).toList(growable: false);
  var depth = 0;
  int? array;
  final fields = <String>{};
  for (var i = 0; i < tokens.length; i++) {
    final token = tokens[i][0]!;
    if (token == '{' || token == '[') {
      depth++;
    } else if (token == '}' || token == ']') {
      depth--;
    } else if (depth == 1 &&
        token.startsWith('"') &&
        i + 2 < tokens.length &&
        tokens[i + 1][0] == ':') {
      final key = jsonDecode(token) as String;
      if (!fields.add(key)) throw _invalid;
      if (key == 'exams') {
        if (tokens[i + 2][0] != '[') throw _invalid;
        array = i + 2;
      }
    }
  }
  if (array == null) throw _invalid;
  depth = 0;
  final rows = <String>[];
  int? start;
  for (var i = array + 1; i < tokens.length; i++) {
    final part = tokens[i];
    final token = part[0];
    if (depth == 0) {
      if (token == ']') return rows;
      if (token == ',') continue;
      if (token != '{') throw _invalid;
      start = part.start;
    }
    if (token == '{' || token == '[') {
      depth++;
    } else if (token == '}' || token == ']') {
      depth--;
      if (depth == 0) {
        rows.add(wire.substring(start!, part.end));
        if (rows.length > 100) throw _invalid;
      }
    }
  }
  throw _invalid;
}

extension ReleasedReportCardsDirectory on SchoolDirectory {
  _ReportScope _reportScope(SchoolMembership school) => (
    _reportsAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  /// Reuse the existing report route without granting a read. It rechecks
  /// this exact child at the original authenticated page before any report.
  ReportCardChild? reportCardChildFromLinkedPage(
    SchoolMembership school,
    LinkedChildPage page,
    LinkedChild selected,
  ) {
    final familyScope = _familyScope(school);
    if (!canLinkReportFromCurrentChildPage(
      live:
          _session.phase == SessionPhase.signedIn &&
          !_session.protectedReadsSuspended,
      issuedScope: page.familyAccess?._scope,
      currentScope: familyScope,
      issuedRows: page.children,
      selected: selected,
    )) {
      return null;
    }
    return ReportCardChild._(
      _reportScope(school),
      selected._studentId,
      page._after,
      selected.displayName,
    );
  }

  Future<ReportCardChildrenPage> reportCardChildren(
    SchoolMembership school, {
    ReportCardChildCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _reportScope(school);
    if (after != null && after._scope != scope) throw _forbidden;
    final page = await myChildren(school, after: after?._after, cancel: cancel);
    if (scope != _reportScope(school)) throw _forbidden;
    return ReportCardChildrenPage._(
      List.unmodifiable(
        page.children.map(
          (child) => ReportCardChild._(
            scope,
            child._studentId,
            after?._after,
            child.displayName,
          ),
        ),
      ),
      page.next == null ? null : ReportCardChildCursor._(scope, page.next!),
    );
  }

  Future<ReportCardsPage> releasedReportCards(
    SchoolMembership school, {
    ReportCardChild? child,
    ReportCardCursor? after,
    CancelToken? cancel,
  }) => _loadReportCards(school, _reportScope(school), child, after, cancel);

  Future<String?> _verifyReportAudience(
    SchoolMembership school,
    _ReportScope scope,
    ReportCardChild? child,
    ReportCardCursor? after,
    CancelToken? cancel,
  ) async {
    if ((child != null && child._scope != scope) ||
        (after != null &&
            (after._scope != scope || after._childId != child?._id))) {
      throw _forbidden;
    }
    String? verifiedChildName;
    if (child == null) {
      final student = await myStudent(school, cancel: cancel);
      if (student._scope != _studentHomeworkScope(school)) throw _forbidden;
    } else {
      final linked = await myChildren(
        school,
        after: child._after,
        cancel: cancel,
      );
      verifiedChildName = verifiedLinkedReportChildName(
        verifiedFamilyScope:
            linked.familyAccess?._scope == _familyScope(school),
        selectedChildId: child._id,
        linkedChildren: linked.children.map(
          (entry) => (id: entry._studentId, displayName: entry.displayName),
        ),
      );
      if (verifiedChildName == null) throw _forbidden;
    }
    if (scope != _reportScope(school)) throw _forbidden;
    return verifiedChildName;
  }

  Future<ReportCardsPage> _loadReportCards(
    SchoolMembership school,
    _ReportScope scope,
    ReportCardChild? child,
    ReportCardCursor? after,
    CancelToken? cancel,
  ) async {
    final verifiedChildName = await _verifyReportAudience(
      school,
      scope,
      child,
      after,
      cancel,
    );
    if (scope != _reportScope(school) || _session.protectedReadsSuspended) {
      throw _forbidden;
    }
    final root = '/api/v1/schools/${school.id}/my-report-cards';
    final rows = await _get(
      child == null ? root : '$root/children/${child._id}',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      cancel: cancel,
      parse: (json) => ReportCardSelection._(
        scope,
        child?._id,
        _id(json, 'yearId'),
        _id(json, 'termId'),
        _id(json, 'cursor'),
        after,
        _field(json, 'termLabel', 100),
        _field(json, 'templateLabel', 120),
        _reportVersion(json['version']),
      ),
    );
    if (rows.length > SchoolDirectory.pageSize) throw _invalid;
    var previous = after?._last;
    final terms = <(String, String)>{};
    for (final row in rows) {
      if (!terms.add((row._yearId, row._termId)) ||
          (previous != null && row._cursor.compareTo(previous) <= 0)) {
        throw _invalid;
      }
      previous = row._cursor;
    }
    if (_session.protectedReadsSuspended || scope != _reportScope(school)) {
      throw _forbidden;
    }
    return ReportCardsPage._(
      rows,
      rows.length == SchoolDirectory.pageSize
          ? ReportCardCursor._(scope, child?._id, rows.last._cursor)
          : null,
      ReportAvailabilityAccess._(scope, child),
      verifiedChildName,
    );
  }

  Future<ReleasedReportCard?> releasedReportCard(
    SchoolMembership school,
    ReportCardSelection selection, {
    ReportCardChild? child,
    CancelToken? cancel,
  }) async {
    final scope = _reportScope(school);
    if (selection._scope != scope || selection._childId != child?._id) {
      throw _forbidden;
    }
    final after = selection._after;
    final listed = await _loadReportCards(school, scope, child, after, cancel);
    final current = findReleasedReportSnapshot(
      listed.cards,
      selection._snapshotKey,
      (row) => row._snapshotKey,
    );
    if (scope != _reportScope(school)) throw _forbidden;
    if (current == null) return null;
    final root =
        '/api/v1/schools/${school.id}/academic-years/${current._yearId}'
        '/terms/${current._termId}/my-report-card';
    return _read<ReleasedReportCard?>(
      child == null ? root : '$root/children/${child._id}',
      cancel: cancel,
      onNotFound: () => null,
      rawJsonByteLimit: _maxReleasedReportBytes,
      parse: (wire) => _parseReleasedReportCard(wire, selection),
    );
  }
}
