part of 'school_directory.dart';

extension ReviewedAdmissionEnrollmentGrant on SchoolMembership {
  bool get canReviewAdmissionEnrollment =>
      canReadAdmissions && canReadStudents &&
      permissions.contains('admissions.enroll') &&
      permissions.contains('students.create');
}

final _reviewedEnrollmentNumber = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$');
bool validReviewedEnrollmentNumber(String value) =>
    _reviewedEnrollmentNumber.stringMatch(value) == value;

enum ReviewedAdmissionEnrollmentOutcome {
  notSent, uncertain, recorded, observed,
}

/// A selected case/revision and a canonical number, not a server reservation.
final class ReviewedAdmissionEnrollment {
  ReviewedAdmissionEnrollment._(this._basis, this._number, this._bearerHash);
  AdmissionCase? _basis;
  String? _number;
  final String _bearerHash;
  bool _used = false;

  String? get studentNumber => _number;
  int? get revision => _basis?.link._revision;
  void forget() {
    _basis = null;
    _number = null;
  }
}

final class _ReviewedEnrollmentFence {
  _ReviewedEnrollmentFence(this.generation);
  final int generation;
  final _salt = (Random.secure().nextInt(1 << 30),
    Random.secure().nextInt(1 << 30));
  final _attempted = <int>{};
  int key(AdmissionCaseLink link) => Object.hash(_salt, link._scope.$2, link._id);
  bool available(int key) => _attempted.length < 2048 && !_attempted.contains(key);
  bool claim(int key) => available(key) && _attempted.add(key);
}
final _reviewedEnrollmentFences = Expando<_ReviewedEnrollmentFence>();

typedef _ExactReviewedEnrollmentReceipt = ({
  String caseId, String studentId, String number, DateTime enrolledAt,
});

class _ReviewedEnrollmentEnvelope {
  const _ReviewedEnrollmentEnvelope(this.identity, this.length);
  final bool identity;
  final int? length;
}

final _reviewedEnrollmentProblemMedia = RegExp(
    r'^application/problem\+json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:"utf-8"|utf-8))?$',
    caseSensitive: false);
const _reviewedEnrollmentMaxBytes = 4096;
_ReviewedEnrollmentEnvelope _reviewedEnrollmentEnvelope(Headers headers, int status) {
  List<String> values(String key) => headers.map.entries
      .where((entry) => entry.key.toLowerCase() == key)
      .expand((entry) => entry.value).toList(growable: false);
  final marker = values('x-eduverse-enrollment-scope');
  final cache = values('cache-control'), type = values('content-type'),
      age = values('age'), length = values('content-length'),
      encoding = values('content-encoding');
  final media = status == 404 ? _reviewedEnrollmentProblemMedia : _exactUtf8JsonMedia;
  final declared = length.length == 1 ? length.single.trim() : null;
  final coding = encoding.length == 1 ? encoding.single.trim().toLowerCase() : null;
  if (marker.length != 1 || marker.single != 'current-v1' ||
      cache.length != 1 || cache.single.trim().toLowerCase() != 'no-store' ||
      type.length != 1 || media.stringMatch(type.single.trim()) != type.single.trim() ||
      values('content-range').isNotEmpty || age.length > 1 ||
      (age.isNotEmpty && age.single.trim() != '0') ||
      encoding.length > 1 || (coding != null && !const {'identity','gzip'}.contains(coding)) ||
      length.length > 1 || (declared != null &&
        (RegExp(r'^(0|[1-9][0-9]{0,5})$').stringMatch(declared) != declared ||
          int.parse(declared) > _reviewedEnrollmentMaxBytes))) {
    throw _invalid;
  }
  return _ReviewedEnrollmentEnvelope(coding == null || coding == 'identity',
      declared == null ? null : int.parse(declared));
}

_ExactReviewedEnrollmentReceipt _parseReviewedEnrollmentReceipt(String raw, AdmissionCaseLink link) {
  final wire = _StaffCategoryWire(raw);
  final row = wire._object(4, (key) => switch (key) {
    'caseId' || 'studentId' || 'studentNumber' || 'enrolledAt' => wire._string(),
    _ => throw _invalid,
  });
  wire._end();
  final caseId = _comparisonId(row['caseId']), studentId = _comparisonId(row['studentId']);
  final number = row['studentNumber'];
  if (caseId != link._id || number is! String || !validReviewedEnrollmentNumber(number)) {
    throw _invalid;
  }
  return (caseId: caseId, studentId: studentId, number: number,
      enrolledAt: _directoryInstant(row, 'enrolledAt'));
}

void _parseMarkedEnrollmentAbsence(String raw, String path) {
  // The native API uses its existing generic ProblemDetail on a specifically
  // marked, authorized extant case with no receipt. Never equate a generic
  // 404/status or an arbitrary body with the required absence observation.
  final wire = _StaffCategoryWire(raw);
  final row = wire._object(4, (key) => switch (key) {
    'type' || 'title' || 'instance' => wire._string(),
    'status' => wire._revision(),
    _ => throw _invalid,
  });
  wire._end();
  if (row['type'] != 'about:blank' || row['title'] != 'Not Found' ||
      row['status'] != 404 || row['instance'] != path) {
    throw _invalid;
  }
}

bool _sameReviewedEnrollmentReceipt(_ExactReviewedEnrollmentReceipt a, _ExactReviewedEnrollmentReceipt b) =>
    a.caseId == b.caseId && a.studentId == b.studentId && a.number == b.number &&
    a.enrolledAt.isAtSameMomentAs(b.enrolledAt);

extension ReviewedAdmissionEnrollmentDirectory on SchoolDirectory {
  _ReviewedEnrollmentFence _reviewedEnrollmentFence() {
    var fence = _reviewedEnrollmentFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _ReviewedEnrollmentFence(_session.generation);
      _reviewedEnrollmentFences[this] = fence;
    }
    return fence;
  }

  bool canOpenReviewedAdmissionEnrollment(SchoolMembership school, AdmissionCase selected) {
    if (!school.canReviewAdmissionEnrollment || selected.outcome != AdmissionOutcome.admitted ||
        _session.phase != SessionPhase.signedIn || _session.protectedReadsSuspended) {
      return false;
    }
    return selected.link._scope == _admissionScope(school);
  }

  bool canPrepareReviewedAdmissionEnrollment(SchoolMembership school, AdmissionCase selected) {
    if (!canOpenReviewedAdmissionEnrollment(school, selected)) return false;
    final fence = _reviewedEnrollmentFence();
    return fence.available(fence.key(selected.link));
  }

  String _reviewEnrollmentPath(SchoolMembership school, AdmissionCase selected) {
    if (!canOpenReviewedAdmissionEnrollment(school, selected)) throw _forbidden;
    _comparisonId(school.id);
    _comparisonId(selected.link._id);
    _comparisonId(selected.link._pipelineId);
    return '${_admissionCasePath(school, selected.link)}/enrollment';
  }

  String _enrollmentBearerHash(String value) => sha256.convert(utf8.encode(value)).toString();

  void _currentEnrollmentReview(SchoolMembership school, AdmissionCase selected,
      CancelToken lifetime, CancelToken request, AccessLease lease) {
    if (lifetime.isCancelled || request.isCancelled || !_session.isCurrent(lease)) {
      throw _signedOut;
    }
    _reviewEnrollmentPath(school, selected);
  }

  Future<void> _liveEnrollmentReview(SchoolMembership school, AdmissionCase selected,
      CancelToken lifetime, CancelToken request, AccessLease lease) async {
    _currentEnrollmentReview(school, selected, lifetime, request, lease);
    try {
      if ((await _session.access()).token != lease.token) throw _signedOut;
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    _currentEnrollmentReview(school, selected, lifetime, request, lease);
  }

  Future<void> _proveEnrollmentReviewMembership(SchoolMembership school, AdmissionCase selected,
      CancelToken lifetime, CancelToken request, AccessLease lease) async {
    await _liveEnrollmentReview(school, selected, lifetime, request, lease);
    final rows = await _readMemberships(cancel: request, retryUnauthorized: false,
        requireCompleteResponse: true, exactPrivateJson: true);
    await _liveEnrollmentReview(school, selected, lifetime, request, lease);
    final exact = rows.where((row) => row.id == school.id);
    if (rows.map((row) => row.id).toSet().length != rows.length || exact.length != 1 ||
        exact.single.displayName != school.displayName ||
        !exact.single.canReviewAdmissionEnrollment) {
      throw _forbidden;
    }
  }

  Future<void> _proveExactAdmittedEnrollmentCase(SchoolMembership school, AdmissionCase selected,
      CancelToken lifetime, CancelToken request, AccessLease lease) async {
    await _liveEnrollmentReview(school, selected, lifetime, request, lease);
    final observed = await _exactAdmissionMoveRead(school, selected.link, request);
    await _liveEnrollmentReview(school, selected, lifetime, request, lease);
    if (!_sameAdmissionMoveBasis(selected, observed) || observed.outcome != AdmissionOutcome.admitted) {
      throw _forbidden;
    }
  }

  Future<_ExactReviewedEnrollmentReceipt?> _readMarkedEnrollment(
      SchoolMembership school, AdmissionCase selected, CancelToken lifetime,
      CancelToken request, AccessLease lease, {String? number, void Function()? beforeWrite}) async {
    final path = _reviewEnrollmentPath(school, selected);
    await _liveEnrollmentReview(school, selected, lifetime, request, lease);
    ResponseBody? unconsumed;
    try {
      final writing = number != null;
      final options = Options(followRedirects: false,
          responseType: ResponseType.stream, receiveDataWhenStatusError: false,
          validateStatus: (status) => status == 200 || (!writing && status == 404),
          contentType: writing ? Headers.jsonContentType : null,
          headers: {'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json, application/problem+json',
            'Cache-Control': 'no-store'});
      if (writing) {
        final claim = beforeWrite;
        if (claim == null) throw _invalid;
        claim();
      }
      final response = writing
          ? await _dio.put<ResponseBody>(path, data: {
              'studentNumber': number, 'expectedRevision': selected.link._revision,
            }, cancelToken: request, options: options)
          : await _dio.get<ResponseBody>(path, cancelToken: request, options: options);
      unconsumed = response.data;
      await _liveEnrollmentReview(school, selected, lifetime, request, lease);
      final status = response.statusCode;
      if (status == null || (status != 200 && (writing || status != 404))) throw _invalid;
      final envelope = _reviewedEnrollmentEnvelope(response.headers, status);
      final body = unconsumed;
      if (body == null) throw _invalid;
      unconsumed = null;
      final raw = await readBoundedUtf8Body(body.stream,
          maxBytes: _reviewedEnrollmentMaxBytes,
          ensureCurrent: () => _currentEnrollmentReview(school, selected, lifetime, request, lease),
          abort: request.cancel);
      if (envelope.identity && envelope.length != null &&
          envelope.length != utf8.encode(raw).length) {
        throw _invalid;
      }
      await _liveEnrollmentReview(school, selected, lifetime, request, lease);
      if (status == 404) {
        _parseMarkedEnrollmentAbsence(raw, path);
        return null;
      }
      return _parseReviewedEnrollmentReceipt(raw, selected.link);
    } on DioException {
      await _liveEnrollmentReview(school, selected, lifetime, request, lease);
      throw _unavailable;
    } on FormatException {
      throw _invalid;
    } finally {
      final remaining = unconsumed;
      if (remaining != null) await remaining.stream.listen((_) {}).cancel();
    }
  }

  Future<_ExactReviewedEnrollmentReceipt?> _inspectReviewedEnrollment(
      SchoolMembership school, AdmissionCase selected, CancelToken lifetime,
      CancelToken request, AccessLease lease) async {
    await _proveEnrollmentReviewMembership(school, selected, lifetime, request, lease);
    await _proveExactAdmittedEnrollmentCase(school, selected, lifetime, request, lease);
    final receipt = await _readMarkedEnrollment(school, selected, lifetime, request, lease);
    await _proveExactAdmittedEnrollmentCase(school, selected, lifetime, request, lease);
    await _proveEnrollmentReviewMembership(school, selected, lifetime, request, lease);
    return receipt;
  }

  Future<ReviewedAdmissionEnrollment> prepareReviewedAdmissionEnrollment(
      SchoolMembership school, AdmissionCase selected, String number,
      {required CancelToken cancel}) async {
    if (!validReviewedEnrollmentNumber(number) || !canPrepareReviewedAdmissionEnrollment(school, selected)) {
      throw _forbidden;
    }
    return _withStaffFollowupTransport(cancel, (request) async {
      final lease = await _session.access();
      final prior = await _inspectReviewedEnrollment(school, selected, cancel, request, lease);
      await _liveEnrollmentReview(school, selected, cancel, request, lease);
      if (prior != null || !canPrepareReviewedAdmissionEnrollment(school, selected)) throw _forbidden;
      return ReviewedAdmissionEnrollment._(selected, number, _enrollmentBearerHash(lease.token));
    });
  }

  Future<ReviewedAdmissionEnrollmentOutcome> confirmReviewedAdmissionEnrollment(
      SchoolMembership school, ReviewedAdmissionEnrollment review,
      {required CancelToken cancel}) async {
    final basis = review._basis, number = review._number;
    if (basis == null || number == null || review._used ||
        !canPrepareReviewedAdmissionEnrollment(school, basis)) {
      return ReviewedAdmissionEnrollmentOutcome.notSent;
    }
    var sent = false;
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        final lease = await _session.access();
        if (_enrollmentBearerHash(lease.token) != review._bearerHash) throw _signedOut;
        final prior = await _inspectReviewedEnrollment(school, basis, cancel, request, lease);
        await _liveEnrollmentReview(school, basis, cancel, request, lease);
        if (prior != null || review._used || !identical(review._basis, basis) ||
            review._number != number) {
          return ReviewedAdmissionEnrollmentOutcome.notSent;
        }
        final returned = await _readMarkedEnrollment(school, basis, cancel, request, lease,
            number: number, beforeWrite: () {
          _currentEnrollmentReview(school, basis, cancel, request, lease);
          if (review._used || !identical(review._basis, basis) || review._number != number) {
            throw _forbidden;
          }
          final fence = _reviewedEnrollmentFence();
          if (!fence.claim(fence.key(basis.link))) throw _forbidden;
          // Claim immediately before native dispatch. No eviction or resend.
          review._used = true;
          sent = true;
        });
        if (returned == null || returned.number != number) throw _invalid;
        if (!identical(review._basis, basis) || review._number != number) throw _forbidden;
        final observed = await _inspectReviewedEnrollment(school, basis, cancel, request, lease);
        await _liveEnrollmentReview(school, basis, cancel, request, lease);
        if (observed == null || !_sameReviewedEnrollmentReceipt(returned, observed) ||
            !identical(review._basis, basis) || review._number != number) {
          throw _invalid;
        }
        return ReviewedAdmissionEnrollmentOutcome.recorded;
      });
    } catch (_) {
      return sent ? ReviewedAdmissionEnrollmentOutcome.uncertain : ReviewedAdmissionEnrollmentOutcome.notSent;
    }
  }

  /// Independent GET-only exact known case/number check, including after an
  /// uncertain send or reopening a screen. Not a proof of which attempt wrote.
  Future<ReviewedAdmissionEnrollmentOutcome> checkKnownReviewedAdmissionEnrollment(
      SchoolMembership school, AdmissionCase selected, String number,
      {required CancelToken cancel}) async {
    if (!validReviewedEnrollmentNumber(number) || !canOpenReviewedAdmissionEnrollment(school, selected)) {
      return ReviewedAdmissionEnrollmentOutcome.uncertain;
    }
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        final lease = await _session.access();
        final prior = await _inspectReviewedEnrollment(school, selected, cancel, request, lease);
        await _liveEnrollmentReview(school, selected, cancel, request, lease);
        return prior != null && prior.number == number
            ? ReviewedAdmissionEnrollmentOutcome.observed : ReviewedAdmissionEnrollmentOutcome.uncertain;
      });
    } catch (_) {
      return ReviewedAdmissionEnrollmentOutcome.uncertain;
    }
  }
}
