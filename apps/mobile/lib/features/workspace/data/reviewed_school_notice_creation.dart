part of 'school_directory.dart';

// One explicit school-wide DRAFT, never a class notice or a publication.
typedef SchoolNoticeCreationText = ({String title, String body});
typedef _SchoolNoticeCreationSnapshot = ({
  String id, String title, String body, String state, int revision,
  String? year, String? schoolClass, String? publishedAt,
});
enum SchoolNoticeCreationOutcome { notSent, uncertain, recorded, observed }

final _schoolNoticeCreationUuidV4 = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

SchoolNoticeCreationText? reviewSchoolNoticeCreationText(String title, String body) {
  if (title.length > 160 || body.length > 8000 ||
      !_wellFormedCurriculumAuthorUnicode(title) ||
      !_wellFormedCurriculumAuthorUnicode(body)) {
    return null;
  }
  final normalizedTitle = _appendJavaStrip(title);
  final normalizedBody = _appendJavaStrip(body);
  if (normalizedTitle.trim().isEmpty || normalizedBody.trim().isEmpty ||
      _noticeTitleControls.hasMatch(normalizedTitle) ||
      _noticeBodyControls.hasMatch(normalizedBody)) {
    return null;
  }
  return (title: normalizedTitle, body: normalizedBody);
}

_SchoolNoticeCreationSnapshot _schoolNoticeCreationWire(String raw) {
  final wire = _StaffCategoryWire(raw);
  final row = wire._object(8, (key) => switch (key) {
    'id' || 'title' || 'body' || 'state' => wire._string(),
    'yearId' || 'classId' || 'publishedAt' => wire._staffClaimOptionalString(),
    'revision' => wire._revision(),
    _ => throw _invalid,
  });
  wire._end();
  String? optional(String key) {
    final value = row[key];
    if (identical(value, _staffClaimNull)) {
      return null;
    }
    if (value is! String) {
      throw _invalid;
    }
    return value;
  }
  final id = _comparisonId(row['id']);
  final title = _field(row, 'title', 160), body = _field(row, 'body', 8000);
  final state = row['state'] as String;
  if (reviewSchoolNoticeCreationText(title, body) != (title: title, body: body) ||
      !const {'DRAFT', 'PUBLISHED', 'WITHDRAWN'}.contains(state)) {
    throw _invalid;
  }
  final year = optional('yearId'), cls = optional('classId'), published = optional('publishedAt');
  if (year != null) {
    _comparisonId(year);
  }
  if (cls != null) {
    _comparisonId(cls);
  }
  if (published != null) {
    _directoryInstant({'publishedAt': published}, 'publishedAt');
  }
  return (id: id, title: title, body: body, state: state,
    revision: row['revision'] as int, year: year, schoolClass: cls, publishedAt: published);
}

bool _matchesSchoolNoticeCreation(_SchoolNoticeCreationSnapshot row, SchoolNoticeCreationText text) =>
    _schoolNoticeCreationUuidV4.stringMatch(row.id) == row.id &&
    row.title == text.title && row.body == text.body && row.state == 'DRAFT' &&
    row.revision == 0 && row.year == null && row.schoolClass == null && row.publishedAt == null;

final _schoolNoticeCreationFences = Expando<_ReportTemplateVersionFence>();

final class ReviewedSchoolNoticeCreation {
  ReviewedSchoolNoticeCreation._(this._directory, this._school, this._scope,
    this._lease, this._lifetime, this._fence, this._claim, this._text);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  final _SchoolNoticeDraftScope _scope;
  final AccessLease _lease;
  final CancelToken _lifetime;
  final _ReportTemplateVersionFence _fence;
  final int _claim;
  SchoolNoticeCreationText? _text;
  _SchoolNoticeCreationSnapshot? _receipt;
  void Function()? _unregister;
  CancelToken? _transport;
  bool _attempted = false, _busy = false, _finished = false, _contradiction = false;

  bool get _current {
    if (_lifetime.isCancelled || !_directory._session.isCurrentBearer(_lease)) {
      forget();
    }
    return _text != null;
  }
  SchoolNoticeCreationText? get text => _current ? _text : null;
  bool get mayCheck => _current && _attempted && !_busy && !_finished &&
      !_contradiction && _receipt != null;

  // Exact owned receipt only, never an arbitrary reference or list-search.
  // Consumers must clear their own selection on scope loss.
  StaffSchoolNoticeDraft? get verifiedDraft {
    final row = _receipt;
    if (!_current || !_finished || _contradiction || row == null) {
      return null;
    }
    return StaffSchoolNoticeDraft._(_scope, row.id, row.revision, (row.title, row.body));
  }

  void forget() {
    _unregister?.call();
    _unregister = null;
    _transport?.cancel();
    _transport = null;
    _school = null;
    _text = null;
    _receipt = null;
  }
}

extension ReviewedSchoolNoticeCreationDirectory on SchoolDirectory {
  _ReportTemplateVersionFence _schoolNoticeCreationFence() {
    var fence = _schoolNoticeCreationFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _ReportTemplateVersionFence(_session.generation);
      _schoolNoticeCreationFences[this] = fence;
    }
    return fence;
  }

  bool canReviewSchoolNoticeCreation(SchoolMembership school) =>
      school.canEditSchoolNoticeDraft && _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended;

  bool _schoolNoticeCreationCurrent(SchoolMembership school, ReviewedSchoolNoticeCreation review) =>
      identical(review._directory, this) && identical(review._school, school) &&
      review._scope == _schoolNoticeDraftScope(school) && review._current &&
      canReviewSchoolNoticeCreation(school) &&
      identical(review._fence, _schoolNoticeCreationFence());

  Future<T> _schoolNoticeCreationRun<T>(CancelToken cancel,
    Future<T> Function(CancelToken) read) => _withStaffFollowupTransport(cancel,
      (request) => read(request).timeout(const Duration(seconds: 15), onTimeout: () {
        if (!request.isCancelled) {
          request.cancel();
        }
        throw _unavailable;
      }));

  Future<void> verifySchoolNoticeCreationAccess(
    SchoolMembership school, AccessLease lease, {required CancelToken cancel}) async {
    if (!canReviewSchoolNoticeCreation(school) || !_session.isCurrentBearer(lease) ||
        cancel.isCancelled) {
      throw _forbidden;
    }
    final scope = _schoolNoticeDraftScope(school);
    await _schoolNoticeCreationRun(cancel, (request) async {
      await _SchoolNoticeCreationReader(this, school, scope, lease, request).prove();
    });
    if (cancel.isCancelled || !_session.isCurrentBearer(lease) ||
        scope != _schoolNoticeDraftScope(school)) {
      throw _forbidden;
    }
  }

  Future<ReviewedSchoolNoticeCreation> reviewSchoolNoticeCreation(
    SchoolMembership school, String title, String body, {required CancelToken cancel}) async {
    final text = reviewSchoolNoticeCreationText(title, body);
    if (!canReviewSchoolNoticeCreation(school) || text == null || cancel.isCancelled) {
      throw _forbidden;
    }
    final scope = _schoolNoticeDraftScope(school), fence = _schoolNoticeCreationFence();
    // No server idempotency key. Never open this exact normalized proposal
    // again within this generation after any attempted dispatch.
    final claim = Object.hash(fence.salt, school.id, text.title, text.body);
    if (!fence.available(claim)) {
      throw _forbidden;
    }
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    await _schoolNoticeCreationRun(cancel, (request) async {
      final reader = _SchoolNoticeCreationReader(this, school, scope, lease, request);
      await reader.prove();
    });
    if (cancel.isCancelled || !_session.isCurrentBearer(lease) ||
        scope != _schoolNoticeDraftScope(school) ||
        !identical(fence, _schoolNoticeCreationFence()) || !fence.available(claim)) {
      throw _forbidden;
    }
    final review = ReviewedSchoolNoticeCreation._(
      this, school, scope, lease, cancel, fence, claim, text);
    try {
      review._unregister = _session.registerAccessCleanup(lease, review.forget);
      if (!canConfirmSchoolNoticeCreation(school, review)) {
        review.forget();
        throw _forbidden;
      }
      return review;
    } on NoWorkspaceSession {
      review.forget();
      throw _signedOut;
    }
  }

  bool canConfirmSchoolNoticeCreation(SchoolMembership school, ReviewedSchoolNoticeCreation review) =>
      !review._attempted && !review._busy && !review._finished && !review._contradiction &&
      _schoolNoticeCreationCurrent(school, review) && review._fence.available(review._claim);

  Future<SchoolNoticeCreationOutcome> confirmSchoolNoticeCreation(
    SchoolMembership school, ReviewedSchoolNoticeCreation review,
    {required bool confirmed, required CancelToken cancel}) async {
    final text = review.text;
    if (!confirmed || text == null || !canConfirmSchoolNoticeCreation(school, review)) {
      return SchoolNoticeCreationOutcome.notSent;
    }
    review._busy = true;
    try {
      final result = await _schoolNoticeCreationRun(cancel, (request) async {
        review._transport = request;
        final reader = _SchoolNoticeCreationReader(this, school, review._scope, review._lease, request);
        void current() {
          reader.current();
          if (!_schoolNoticeCreationCurrent(school, review) || review.text != text) {
            throw _forbidden;
          }
        }
        await reader.prove();
        current();
        final raw = await reader.read(reader.base, body: {
          'yearId': null, 'classId': null, 'title': text.title, 'body': text.body,
        }, beforeSend: () {
          current();
          if (review._attempted || !review._fence.claim(review._claim)) {
            throw _forbidden;
          }
          review._attempted = true;
        }, expected: 201);
        final receipt = _schoolNoticeCreationWire(raw);
        if (!_matchesSchoolNoticeCreation(receipt, text)) {
          review._contradiction = true;
          throw _invalid;
        }
        current();
        review._receipt = receipt;
        await _observeSchoolNoticeCreation(reader, review);
        current();
        return SchoolNoticeCreationOutcome.recorded;
      });
      if (!cancel.isCancelled && _schoolNoticeCreationCurrent(school, review) && !review._contradiction) {
        review._finished = true;
        return result;
      }
      return SchoolNoticeCreationOutcome.uncertain;
    } catch (_) {
      return review._attempted ? SchoolNoticeCreationOutcome.uncertain : SchoolNoticeCreationOutcome.notSent;
    } finally {
      review._transport = null;
      review._busy = false;
    }
  }

  Future<void> _observeSchoolNoticeCreation(_SchoolNoticeCreationReader reader,
    ReviewedSchoolNoticeCreation review) async {
    final receipt = review._receipt;
    if (receipt == null || review._contradiction || !_schoolNoticeCreationCurrent(reader.school, review)) {
      throw _forbidden;
    }
    await reader.prove();
    final point = _schoolNoticeCreationWire(await reader.read('${reader.base}/${receipt.id}'));
    await reader.prove();
    reader.current();
    if (!_schoolNoticeCreationCurrent(reader.school, review) || review._receipt != receipt) {
      throw _forbidden;
    }
    if (point != receipt) {
      review._contradiction = true;
      throw _invalid;
    }
  }

  // Explicit handoff only from a verified creation; independently prove the
  // exact current DRAFT again before an editor is allowed to retain a copy.
  Future<StaffSchoolNoticeDraft> openCreatedSchoolNoticeDraftForEdit(
    SchoolMembership school, ReviewedSchoolNoticeCreation review,
    {required CancelToken cancel}) async {
    if (review.verifiedDraft == null || review._busy ||
        !_schoolNoticeCreationCurrent(school, review) || cancel.isCancelled) {
      throw _forbidden;
    }
    review._busy = true;
    try {
      await _schoolNoticeCreationRun(cancel, (request) async {
        review._transport = request;
        final reader = _SchoolNoticeCreationReader(this, school, review._scope, review._lease, request);
        await _observeSchoolNoticeCreation(reader, review);
      });
      final exact = review.verifiedDraft;
      if (cancel.isCancelled || exact == null ||
          !_schoolNoticeCreationCurrent(school, review)) {
        throw _forbidden;
      }
      return exact;
    } finally {
      review._busy = false;
      review._transport = null;
    }
  }

  Future<SchoolNoticeCreationOutcome> checkSchoolNoticeCreation(SchoolMembership school,
    ReviewedSchoolNoticeCreation review, {required CancelToken cancel}) async {
    if (!review.mayCheck || !_schoolNoticeCreationCurrent(school, review)) {
      return SchoolNoticeCreationOutcome.uncertain;
    }
    review._busy = true;
    try {
      await _schoolNoticeCreationRun(cancel, (request) async {
        review._transport = request;
        final reader = _SchoolNoticeCreationReader(this, school, review._scope, review._lease, request);
        await _observeSchoolNoticeCreation(reader, review);
      });
      if (cancel.isCancelled || !_schoolNoticeCreationCurrent(school, review) || review._contradiction) {
        return SchoolNoticeCreationOutcome.uncertain;
      }
      review._finished = true;
      return SchoolNoticeCreationOutcome.observed;
    } catch (_) {
      return SchoolNoticeCreationOutcome.uncertain;
    } finally {
      review._transport = null;
      review._busy = false;
    }
  }
}

final class _SchoolNoticeCreationReader {
  _SchoolNoticeCreationReader(this.directory, this.school, this.scope, this.lease, this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final _SchoolNoticeDraftScope scope;
  final AccessLease lease;
  final CancelToken request;
  String get base => '/api/v1/schools/${_comparisonId(school.id)}/announcements';

  void current() {
    if (request.isCancelled || !directory._session.isCurrentBearer(lease)) {
      throw _signedOut;
    }
    if (!directory.canReviewSchoolNoticeCreation(school) ||
        scope != directory._schoolNoticeDraftScope(school)) {
      throw _forbidden;
    }
    _comparisonId(school.id);
  }

  Future<void> membership() async {
    current();
    final members = await directory._readMemberships(cancel: request,
      retryUnauthorized: false, requireCompleteResponse: true, exactPrivateJson: true);
    current();
    final exact = members.where((member) => member.id == school.id);
    if (members.map((member) => _comparisonId(member.id)).toSet().length != members.length ||
        exact.length != 1 || !exact.single.canEditSchoolNoticeDraft ||
        exact.single.slug.value != school.slug.value || exact.single.displayName != school.displayName) {
      throw _forbidden;
    }
  }

  Future<void> prove() async {
    await membership();
    final wire = _StaffCategoryWire(await read('$base/capabilities', bound: 1024));
    final caps = wire._object(3, (key) => switch (key) {
      'canRead' || 'canManage' || 'schoolWideManage' => wire._boolean(),
      _ => throw _invalid,
    });
    wire._end();
    if (caps['canRead'] != true || caps['canManage'] != true || caps['schoolWideManage'] != true) {
      throw _forbidden;
    }
    await membership();
    current();
  }

  Future<String> read(String path, {Map<String, Object?>? body,
    void Function()? beforeSend, int expected = 200, int bound = 64 * 1024}) async {
    ResponseBody? remaining;
    try {
      current();
      if (body != null) {
        if (beforeSend == null || path != base || expected != 201) {
          throw _invalid;
        }
        beforeSend();
      }
      final reply = await directory._dio.request<ResponseBody>(path, data: body,
        cancelToken: request, options: Options(method: body == null ? 'GET' : 'POST',
          responseType: ResponseType.stream, followRedirects: false,
          receiveDataWhenStatusError: false, validateStatus: (code) => code == expected,
          contentType: body == null ? null : Headers.jsonContentType,
          headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json',
            'Cache-Control': 'no-store'}));
      remaining = reply.data;
      current();
      final received = remaining, envelope = _assignedCourseDraftEnvelope(reply.headers, bound);
      if (received == null || reply.statusCode != expected) {
        throw _invalid;
      }
      remaining = null;
      final raw = await readBoundedUtf8Body(received.stream,
        maxBytes: bound, ensureCurrent: current, abort: request.cancel);
      if (envelope.identity && envelope.length != null &&
          utf8.encode(raw).length != envelope.length) {
        throw _invalid;
      }
      current();
      return raw;
    } on DioException catch (error) {
      current();
      throw switch (error.response?.statusCode) {
        401 => _signedOut, 403 || 404 => _forbidden, _ => _unavailable,
      };
    } on FormatException {
      throw _invalid;
    } finally {
      final body = remaining;
      if (body != null) {
        await body.stream.listen((_) {}).cancel();
      }
    }
  }
}
