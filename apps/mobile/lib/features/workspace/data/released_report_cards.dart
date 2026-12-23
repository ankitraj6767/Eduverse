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


const _maxGuardianReportPdfBytes = 3000000;

/// Transient, exact-selection bytes for a future protected viewer. No file,
/// external app, WebView, share or download UI is attached to this adapter.
/// The caller must dispose when leaving its selected report (and on lock).
/// A renderer may copy bytes internally; that platform lifecycle is a
/// separate qualification, not established by this in-memory transport.
final class GuardianReportPdf {
  GuardianReportPdf._(this._session, this._lease, this._lifetime,
      Uint8List buffer, this._length) : _buffer = buffer {
    _unregister = _session.registerAccessCleanup(_lease, dispose);
    unawaited(_lifetime.whenCancel.then((_) => dispose()));
  }

  final WorkspaceSession _session;
  final AccessLease _lease;
  final CancelToken _lifetime;
  final int _length;
  Uint8List? _buffer;
  void Function()? _unregister;

  bool get _current => !_lifetime.isCancelled && _session.isCurrent(_lease);

  /// No copy is made. Any retained view of this buffer is zeroed on dispose.
  /// Do not retain independently copied bytes or render outside this lifetime.
  Future<Uint8List?> currentBytes() async {
    if (!_current) dispose();
    if (_buffer == null) return null;
    try {
      if ((await _session.access()).token != _lease.token || !_current) dispose();
    } catch (_) {
      // Failed refresh cannot keep an exposed private byte view alive.
      dispose();
    }
    final buffer = _buffer;
    return buffer == null ? null :
        Uint8List.sublistView(buffer, 0, _length).asUnmodifiableView();
  }

  void dispose() {
    final buffer = _buffer;
    if (buffer == null) return;
    _buffer = null;
    buffer.fillRange(0, buffer.length, 0);
    _unregister?.call();
    _unregister = null;
  }
}

bool _guardianReportPdfEnvelope(Headers headers, int maxBytes) {
  List<String> values(String name) => headers.map.entries
      .where((entry) => entry.key.toLowerCase() == name)
      .expand((entry) => entry.value).toList();
  bool one(String key, String value) {
    final rows = values(key);
    return rows.length == 1 && rows.single.trim() == value;
  }
  final directives = values('cache-control').expand((v) => v.split(','))
      .map((v) => v.trim().toLowerCase()).toList();
  const allowed = {'no-store','private','no-cache','max-age=0','must-revalidate'};
  final ages = values('age'), lengths = values('content-length'),
      encoding = values('content-encoding');
  final length = lengths.length == 1 ? lengths.single.trim() : null;
  return one('content-type', 'application/pdf') &&
      one('content-disposition', 'attachment; filename="Eduverse-Report-Card.pdf"') &&
      one('x-content-type-options', 'nosniff') &&
      one('x-eduverse-report-selection', 'exact-v1') &&
      !headers.map.keys.any((key) => key.toLowerCase() == 'content-range') &&
      directives.contains('no-store') && directives.toSet().length == directives.length &&
      directives.every(allowed.contains) &&
      ages.length <= 1 && (ages.isEmpty || ages.single.trim() == '0') &&
      encoding.length <= 1 && (encoding.isEmpty || encoding.single.trim().toLowerCase() == 'identity') &&
      lengths.length <= 1 && (length == null ||
        (RegExp(r'^[1-9][0-9]{0,6}$').stringMatch(length) == length &&
          int.parse(length) <= maxBytes));
}

bool _guardianReportPdfFraming(Uint8List buffer, int length) {
  // Framing is a rejection check, not PDF conformance or safe rendering proof.
  const magic = [0x25,0x50,0x44,0x46,0x2d];
  const eof = [0x25,0x25,0x45,0x4f,0x46];
  if (length < 14) return false;
  for (var i=0;i<magic.length;i++) {
    if (buffer[i] != magic[i]) return false;
  }
  if ((buffer[5] != 0x31 && buffer[5] != 0x32) || buffer[6] != 0x2e ||
      buffer[7] < 0x30 || buffer[7] > 0x39 ||
      (buffer[8] != 0x0a && buffer[8] != 0x0d)) {
    return false;
  }
  var end = length;
  while (end > 0 && [0x09,0x0a,0x0c,0x0d,0x20].contains(buffer[end-1])) {
    end--;
  }
  if (end < 14) return false;
  for (var i=0;i<eof.length;i++) {
    if (buffer[end-eof.length+i] != eof[i]) return false;
  }
  return true;
}

extension GuardianReportPdfDirectory on SchoolDirectory {
  /// The own-learner PDF route has no exact client cursor opt-in. This adapter
  /// is intentionally guardian-only, bound to the established child selection.
  Future<GuardianReportPdf> guardianReportPdf(
      SchoolMembership school, ReportCardChild child, ReportCardSelection selection,
      {required CancelToken cancel}) async {
    final scope = _reportScope(school);
    void selected() {
      if (scope != _reportScope(school) || child._scope != scope ||
          selection._scope != scope || selection._childId != child._id) {
        throw _forbidden;
      }
      if (_session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended || cancel.isCancelled) {
        throw _signedOut;
      }
    }
    selected();
    for (final id in [school.id, child._id, selection._yearId, selection._termId, selection._cursor]) {
      _comparisonId(id);
    }
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    void liveSync() {
      selected();
      if (!_session.isCurrent(lease)) throw _signedOut;
    }
    Future<void> live() async {
      liveSync();
      try {
        if ((await _session.access()).token != lease.token) throw _signedOut;
      } on NoWorkspaceSession {
        throw _signedOut;
      }
      liveSync();
    }
    Future<void> exactCurrent() async {
      await live();
      // Reprove the original exact private linked child page and the selected
      // exact release; a newer version is never substituted.
      await _reproveLinkedReportDelivery(school, scope, child, selection._after, cancel);
      await live();
      final opened = await openReleasedReportCard(school, selection,
        child: child, cancel: cancel);
      await live();
      final card = opened.card;
      if (card == null || opened.newer != null || card.version != selection.version) {
        throw _forbidden;
      }
    }

    final buffer = Uint8List(_maxGuardianReportPdfBytes);
    var length = 0, handedOff = false;
    ResponseBody? unconsumed;
    Uint8List? clearing = buffer;
    void clearPending() {
      final bytes = clearing;
      if (bytes != null) bytes.fillRange(0, bytes.length, 0);
    }
    void Function()? unregister;
    unawaited(cancel.whenCancel.then((_) => clearPending()));
    try {
      unregister = _session.registerAccessCleanup(lease, () {
        clearPending();
        if (!cancel.isCancelled) cancel.cancel();
      });
      await exactCurrent();
      final root = '/api/v1/schools/${school.id}/academic-years/${selection._yearId}'
          '/terms/${selection._termId}/my-report-card/children/${child._id}';
      final exact = exactReleasedReportRead(root, selection._snapshotKey);
      final response = await _dio.get<ResponseBody>('$root/pdf',
        queryParameters: {'version': selection.version.toString()},
        cancelToken: cancel, options: Options(responseType: ResponseType.stream,
          followRedirects: false, receiveDataWhenStatusError: false,
          validateStatus: (status) => status == 200,
          headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/pdf',
            'Accept-Encoding': 'identity', 'Cache-Control': 'no-store', ...exact.headers}));
      unconsumed = response.data;
      await live();
      final body = unconsumed;
      if (body == null || !_guardianReportPdfEnvelope(response.headers, buffer.length)) {
        throw _invalid;
      }
      final reported = response.headers.value('content-length');
      unconsumed = null;
      await for (final chunk in body.stream) {
        liveSync();
        if (chunk.length > buffer.length - length) throw _invalid;
        buffer.setRange(length, length + chunk.length, chunk);
        length += chunk.length;
      }
      if ((reported != null && int.parse(reported.trim()) != length) ||
          !_guardianReportPdfFraming(buffer, length)) {
        throw _invalid;
      }
      await live();
      await exactCurrent();
      final result = GuardianReportPdf._(_session, lease, cancel, buffer, length);
      handedOff = true;
      return result;
    } on NoWorkspaceSession {
      throw _signedOut;
    } on DioException catch (error) {
      await live();
      throw switch (error.response?.statusCode) {
        401 => _signedOut,
        403 || 404 => _forbidden,
        _ => _unavailable,
      };
    } finally {
      unregister?.call();
      if (!handedOff) {
        clearPending();
        final pending = unconsumed;
        if (pending != null) await pending.stream.listen((_) {}).cancel();
      }
      clearing = null;
    }
  }
}
