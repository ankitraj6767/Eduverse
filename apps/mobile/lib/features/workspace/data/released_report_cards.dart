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
  const ReportCardChildrenPage._(
    this.children,
    this.next,
    this.sourcePageCursor,
  );
  final List<ReportCardChild> children;
  final ReportCardChildCursor? next;

  /// Navigation only. The exact linked roster is fetched again on return.
  final ReportCardChildCursor? sourcePageCursor;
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

  /// The opaque start of the list page that issued this exact selection.
  /// It is not a report identifier or authorization to bypass a fresh read.
  ReportCardCursor? get sourcePageCursor => _after;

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
    this.sourcePageCursor,
  );
  final List<ReportCardSelection> cards;
  final ReportCardCursor? next;
  final ReportAvailabilityAccess availabilityAccess;
  // Navigation only, including an empty later page. Reopening verifies access.
  final ReportCardCursor? sourcePageCursor;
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
  final (data, rawMarks) = parseReleasedReportEnvelope(wire);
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
    final page = await _readLinkedChildren(
      school,
      after: after?._after,
      cancel: cancel,
      requireCompleteResponse: true,
    );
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
      after,
    );
  }

  Future<ReportCardsPage> releasedReportCards(
    SchoolMembership school, {
    ReportCardChild? child,
    ReportCardCursor? after,
    CancelToken? cancel,
  }) => _loadReportCards(
    school,
    _reportScope(school),
    child,
    after,
    cancel,
    proveLinkedDisplay: true,
  );

  Future<String?> _verifyReportAudience(
    SchoolMembership school,
    _ReportScope scope,
    ReportCardChild? child,
    ReportCardCursor? after,
    CancelToken? cancel, {
    bool exactPrivateChildProof = false,
  }) async {
    if ((child != null && child._scope != scope) ||
        (after != null &&
            (after._scope != scope || after._childId != child?._id))) {
      throw _forbidden;
    }
    String? verifiedChildName;
    if (child == null) {
      final student = await _readMyStudent(
        school,
        cancel: cancel,
        requireCompleteResponse: true,
      );
      if (student?._scope != _studentHomeworkScope(school)) throw _forbidden;
    } else {
      final linked = await _readLinkedChildren(
        school,
        after: child._after,
        cancel: cancel,
        requireCompleteResponse: true,
        exactPrivateJson: exactPrivateChildProof,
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
    CancelToken? cancel, {
    bool proveLinkedDisplay = false,
  }) async {
    var verifiedChildName = await _verifyReportAudience(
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
      // A partial list cannot prove a current selection or a missing report,
      // including when rechecking the exact page before opening a release.
      requireCompleteResponse: true,
      // The linked history supplies private list rows and the exact selection
      // handoff. Do not expose either from an unqualified response.
      exactPrivateJson: child != null,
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
    if (child != null && proveLinkedDisplay) {
      // The list itself has private labels and an availability/navigation
      // handoff. Do not expose them after the link was lost in flight.
      verifiedChildName = await _reproveLinkedReportDelivery(
        school,
        scope,
        child,
        after,
        cancel,
      );
    }
    if (_session.protectedReadsSuspended || scope != _reportScope(school)) {
      throw _forbidden;
    }
    return ReportCardsPage._(
      rows,
      rows.length == SchoolDirectory.pageSize
          ? ReportCardCursor._(scope, child?._id, rows.last._cursor)
          : null,
      ReportAvailabilityAccess._(scope, child, child == null ? const [] : rows),
      verifiedChildName,
      after,
    );
  }

  Future<String?> _reproveLinkedReportDelivery(
    SchoolMembership school,
    _ReportScope scope,
    ReportCardChild child,
    ReportCardCursor? after,
    CancelToken? cancel,
  ) async {
    if (cancel?.isCancelled ?? false) throw _unavailable;
    if (_session.protectedReadsSuspended || scope != _reportScope(school)) {
      throw _forbidden;
    }
    final currentName = await _verifyReportAudience(
      school,
      scope,
      child,
      after,
      cancel,
      exactPrivateChildProof: true,
    );
    if (cancel?.isCancelled ?? false) throw _unavailable;
    if (_session.protectedReadsSuspended || scope != _reportScope(school)) {
      throw _forbidden;
    }
    return currentName;
  }

  Future<ReleasedReportCard?> releasedReportCard(
    SchoolMembership school,
    ReportCardSelection selection, {
    ReportCardChild? child,
    CancelToken? cancel,
  }) async {
    final opened = await openReleasedReportCard(
      school,
      selection,
      child: child,
      cancel: cancel,
    );
    return opened.card;
  }

  Future<({ReleasedReportCard? card, ReportCardSelection? newer})>
  openReleasedReportCard(
    SchoolMembership school,
    ReportCardSelection selection, {
    ReportCardChild? child,
    CancelToken? cancel,
    bool offerReplacement = false,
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
    if (current == null) {
      // A verified newer row is a navigation choice, not permission to open it.
      // Do not use another report, term, page, or the learner's own view.
      if (offerReplacement && child != null && cancel?.isCancelled != true) {
        for (final row in listed.cards) {
          if (row._cursor == selection._cursor &&
              row._yearId == selection._yearId &&
              row._termId == selection._termId &&
              row.version > selection.version) {
            await _reproveLinkedReportDelivery(
              school,
              scope,
              child,
              after,
              cancel,
            );
            return (card: null, newer: row);
          }
        }
      }
      return (card: null, newer: null);
    }
    final root =
        '/api/v1/schools/${school.id}/academic-years/${current._yearId}'
        '/terms/${current._termId}/my-report-card';
    final exact = exactReleasedReportRead(
      child == null ? root : '$root/children/${child._id}',
      current._snapshotKey,
    );
    final card = await _read<ReleasedReportCard?>(
      exact.path,
      exactReleasedReport: exact,
      cancel: cancel,
      // Only an exact response can decide this selection. Never use the
      // legacy child route, a newer snapshot, or the learner's own route.
      retryUnauthorized: child == null,
      onNotFound: () => null,
      rawJsonByteLimit: _maxReleasedReportBytes,
      requireCompleteResponse: true,
      requirePrivateNoStore: child != null,
      requireExactUtf8JsonMediaType: child != null,
      parse: (wire) => _parseReleasedReportCard(wire, selection),
    );
    if (child != null && card != null) {
      // The report endpoint can finish after the guardian loses the link.
      // Reprove the same child on its original roster page before exposing
      // any part of the already verified release. Do not reopen the report.
      await _reproveLinkedReportDelivery(school, scope, child, after, cancel);
    }
    return (card: card, newer: null);
  }
}
