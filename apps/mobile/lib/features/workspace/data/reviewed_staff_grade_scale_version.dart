part of 'school_directory.dart';

// Metadata only: immutable version creation under the native exams.manage
// CAS. No grading engine, marks, assignment, GPA or policy is inferred.
typedef StaffGradeScaleProposedBand = ({String minimumPercent, String gradeLabel});
typedef _GradeCreationBand = ({int hundredths, String label});
typedef _GradeCreationSnapshot = ({
  String id, String key, String label, int version, List<_GradeCreationBand> bands,
});

enum StaffGradeScaleVersionOutcome { notSent, uncertain, recorded, observed }

final _gradeCreationDecimal = RegExp(r'^(?:0|[1-9][0-9]{0,2})(?:\.[0-9]{1,2})?$');
final _gradeCreationId = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

int? _gradeCreationHundredths(String raw) {
  if (_gradeCreationDecimal.stringMatch(raw) != raw) return null;
  final parts = raw.split('.');
  final value = int.parse(parts.first) * 100 +
      (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
  return value <= 10000 ? value : null;
}

String _gradeCreationDecimalToken(int value) {
  final whole = value ~/ 100, fraction = value % 100;
  if (fraction == 0) return '$whole';
  return '$whole.${fraction.toString().padLeft(2, '0').replaceFirst(RegExp(r'0$'), '')}';
}

String? _gradeCreationLabel(String raw, int limit) {
  if (raw.length > limit) return null;
  // Native uses Java strip. Reuse its conservative control/format/UTF-16
  // boundary (the native band labels additionally reject ISOControl/Cf).
  return normalizeReportTemplateVersionText(raw, 120);
}

List<_GradeCreationBand>? _gradeCreationProposal(List<StaffGradeScaleProposedBand> raw) {
  if (raw.isEmpty || raw.length > 20) return null;
  final result = <_GradeCreationBand>[], labels = <String>{};
  for (final item in raw) {
    final value = _gradeCreationHundredths(item.minimumPercent);
    final label = _gradeCreationLabel(item.gradeLabel, 24);
    if (value == null || label == null ||
        !labels.add(label.toUpperCase()) ||
        (result.isNotEmpty && value >= result.last.hundredths)) {
      return null;
    }
    result.add((hundredths: value, label: label));
  }
  // No implicit reordering or invented lowest band; review exactly the
  // manually entered, strictly descending and zero-covered version.
  if (result.last.hundredths != 0) return null;
  return List.unmodifiable(result);
}

bool _sameGradeCreationBands(List<_GradeCreationBand> a, List<_GradeCreationBand> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _sameGradeCreationSnapshot(_GradeCreationSnapshot a, _GradeCreationSnapshot b) =>
    a.id == b.id && a.key == b.key && a.label == b.label &&
    a.version == b.version && _sameGradeCreationBands(a.bands, b.bands);

_GradeCreationSnapshot _gradeCreationWire(String raw) {
  final wire = _StaffGradeWire(raw), labels = <String>{};
  final bands = <_GradeCreationBand>[];
  final fields = wire._object({
    ...wire._summaryFields,
    'bands': () => wire._array(20, () {
      final band = wire._object({
        'minimumPercent': wire._percent,
        'gradeLabel': wire._string,
      });
      final label = band['gradeLabel'] as String;
      final hundredths = band['minimumPercent'] as int;
      if (_gradeCreationLabel(label, 24) != label ||
          !labels.add(label.toUpperCase()) ||
          (bands.isNotEmpty && hundredths >= bands.last.hundredths)) {
        throw _invalid;
      }
      final entry = (hundredths: hundredths, label: label);
      bands.add(entry);
      return entry;
    }),
  });
  wire._end();
  final id = _comparisonId(fields['id']), key = fields['key'] as String;
  final label = fields['label'] as String, version = fields['version'] as int;
  if (_gradeScaleKey.stringMatch(key) != key || _gradeCreationLabel(label, 100) != label ||
      bands.isEmpty || bands.last.hundredths != 0) {
    throw _invalid;
  }
  return (id: id, key: key, label: label, version: version, bands: List.unmodifiable(bands));
}

// Build a closed JSON request with decimal tokens directly from integer
// hundredths, never a rounded binary double or a numeric string on the wire.
// The JSON encoder still handles every string field and escaping.
String _gradeCreationJson(String key, String label, int version, List<_GradeCreationBand> bands) =>
    '{"key":${jsonEncode(key)},"label":${jsonEncode(label)},"expectedVersion":$version,'
    '"bands":[${bands.map((band) => '{"minimumPercent":${_gradeCreationDecimalToken(band.hundredths)},'
        '"gradeLabel":${jsonEncode(band.label)}}').join(',')}]}';

final _gradeCreationFences = Expando<_ReportTemplateVersionFence>();

final class ReviewedStaffGradeScaleVersion {
  ReviewedStaffGradeScaleVersion._(this._directory, this._school, this._lease,
      this._lifetime, this._fence, this._claim, this._key, this._label, this._expected,
      this._bands, this._basis);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  final AccessLease _lease;
  final CancelToken _lifetime;
  final _ReportTemplateVersionFence _fence;
  final int _claim;
  String? _key, _label;
  int? _expected;
  List<_GradeCreationBand>? _bands;
  _GradeCreationSnapshot? _basis, _receipt;
  void Function()? _unregister;
  CancelToken? _transport;
  bool _attempted = false, _busy = false, _finished = false, _contradiction = false;

  bool get _current {
    if (_lifetime.isCancelled || !_directory._session.isCurrentBearer(_lease)) {
      forget();
    }
    return _key != null;
  }
  String? get key => _current ? _key : null;
  String? get label => _current ? _label : null;
  int? get expectedVersion => _current ? _expected : null;
  List<StaffGradeScaleProposedBand> get bands => !_current ? const [] :
      List.unmodifiable(_bands!.map((row) => (
        minimumPercent: _gradeCreationDecimalToken(row.hundredths),
        gradeLabel: row.label,
      )));
  bool get mayCheck => _current && _attempted && !_busy && !_finished &&
      !_contradiction && _receipt != null;

  void forget() {
    _unregister?.call();
    _unregister = null;
    _transport?.cancel();
    _transport = null;
    _school = null;
    _key = null;
    _label = null;
    _expected = null;
    _bands = null;
    _basis = null;
    _receipt = null;
  }
}

extension StaffGradeScaleVersionCreationDirectory on SchoolDirectory {
  _ReportTemplateVersionFence _gradeCreationFence() {
    var fence = _gradeCreationFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _ReportTemplateVersionFence(_session.generation);
      _gradeCreationFences[this] = fence;
    }
    return fence;
  }

  bool canReviewStaffGradeScaleVersion(SchoolMembership school) =>
      school.canReadStaffGradeScales && _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended;

  bool _gradeCreationCurrent(SchoolMembership school, ReviewedStaffGradeScaleVersion review) =>
      identical(review._directory, this) && identical(review._school, school) &&
      review._current && canReviewStaffGradeScaleVersion(school) &&
      identical(review._fence, _gradeCreationFence());

  Future<T> _gradeCreationRun<T>(CancelToken cancel,
      Future<T> Function(CancelToken) read) => _withStaffFollowupTransport(cancel,
        (request) => read(request).timeout(const Duration(seconds: 15), onTimeout: () {
          if (!request.isCancelled) request.cancel();
          throw _unavailable;
        }));

  Future<ReviewedStaffGradeScaleVersion> reviewInitialStaffGradeScaleVersion(
      SchoolMembership school, String key, String label,
      List<StaffGradeScaleProposedBand> bands, {required CancelToken cancel}) =>
      _reviewStaffGradeScaleVersion(school, key, label, bands, cancel, null);

  Future<ReviewedStaffGradeScaleVersion> reviewNextStaffGradeScaleVersion(
      SchoolMembership school, StaffGradeScale selected, String label,
      List<StaffGradeScaleProposedBand> bands, {required CancelToken cancel}) =>
      _reviewStaffGradeScaleVersion(school, selected._key, label, bands, cancel, selected);

  Future<ReviewedStaffGradeScaleVersion> _reviewStaffGradeScaleVersion(
      SchoolMembership school, String key, String rawLabel, List<StaffGradeScaleProposedBand> proposed,
      CancelToken cancel, StaffGradeScale? selected) async {
    final label = _gradeCreationLabel(rawLabel, 100), bands = _gradeCreationProposal(proposed);
    final expected = selected?.version ?? 0;
    if (!canReviewStaffGradeScaleVersion(school) || _gradeScaleKey.stringMatch(key) != key ||
        label == null || bands == null || expected > 9007199254740990 ||
        (selected != null && (selected._scope != _gradeScope(school) || expected < 1 ||
            !_session.isCurrentBearer(selected._lease)))) {
      throw _forbidden;
    }
    final fence = _gradeCreationFence();
    final claim = Object.hash(fence.salt, school.id, key, expected);
    if (!fence.available(claim)) throw _forbidden;
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    if (selected != null && !_session.isCurrentBearer(selected._lease)) {
      throw _forbidden;
    }
    final _GradeCreationSnapshot? basis = await _gradeCreationRun<_GradeCreationSnapshot?>(cancel, (request) async {
      final reader = _GradeScaleCreationReader(this, school, lease, request);
      await reader.prove();
      // Initial proposal makes no claim that a manually entered key is unused.
      // The atomic native expectedVersion:0 CAS is its only absence test.
      if (selected == null) return null;
      final point = await reader.point(selected._id);
      if (point.id != selected._id || point.key != key || point.label != selected.label ||
          point.version != expected || selected._scope != _gradeScope(school) ||
          !_session.isCurrentBearer(selected._lease)) {
        throw _invalid;
      }
      return point;
    });
    if (cancel.isCancelled || !_session.isCurrentBearer(lease) ||
        (selected != null && !_session.isCurrentBearer(selected._lease)) ||
        !identical(fence, _gradeCreationFence()) || !fence.available(claim)) {
      throw _forbidden;
    }
    final review = ReviewedStaffGradeScaleVersion._(
      this, school, lease, cancel, fence, claim, key, label, expected, bands, basis,
    );
    try {
      review._unregister = _session.registerAccessCleanup(lease, review.forget);
      if (!canConfirmStaffGradeScaleVersion(school, review)) {
        review.forget();
        throw _forbidden;
      }
      return review;
    } on NoWorkspaceSession {
      review.forget();
      throw _signedOut;
    }
  }

  bool canConfirmStaffGradeScaleVersion(SchoolMembership school,
      ReviewedStaffGradeScaleVersion review) =>
      !review._attempted && !review._busy && !review._finished && !review._contradiction &&
      _gradeCreationCurrent(school, review) && review._fence.available(review._claim);

  Future<StaffGradeScaleVersionOutcome> confirmStaffGradeScaleVersion(
      SchoolMembership school, ReviewedStaffGradeScaleVersion review,
      {required bool confirmed, required CancelToken cancel}) async {
    final key = review.key, label = review.label, expected = review.expectedVersion, bands = review._bands;
    if (!confirmed || key == null || label == null || expected == null || bands == null ||
        !canConfirmStaffGradeScaleVersion(school, review)) {
      return StaffGradeScaleVersionOutcome.notSent;
    }
    final basis = review._basis;
    review._busy = true;
    try {
      final result = await _gradeCreationRun(cancel, (request) async {
        review._transport = request;
        final reader = _GradeScaleCreationReader(this, school, review._lease, request);
        void current() {
          reader.current();
          if (!_gradeCreationCurrent(school, review) || review.key != key ||
              review.label != label || review.expectedVersion != expected ||
              !identical(review._bands, bands) || !identical(review._basis, basis)) {
            throw _forbidden;
          }
        }
        await reader.prove();
        if (basis != null && !_sameGradeCreationSnapshot(basis, await reader.point(basis.id))) {
          return StaffGradeScaleVersionOutcome.notSent;
        }
        current();
        final raw = await reader.read(reader.base,
          body: _gradeCreationJson(key, label, expected, bands), beforeSend: () {
            current();
            if (review._attempted || !review._fence.claim(review._claim)) throw _forbidden;
            review._attempted = true;
          });
        final receipt = _gradeCreationWire(raw);
        if (_gradeCreationId.stringMatch(receipt.id) != receipt.id || receipt.id == basis?.id ||
            receipt.key != key || receipt.label != label || receipt.version != expected + 1 ||
            !_sameGradeCreationBands(receipt.bands, bands)) {
          review._contradiction = true;
          throw _invalid;
        }
        current();
        review._receipt = receipt;
        await _observeStaffGradeScaleVersion(reader, review);
        current();
        return StaffGradeScaleVersionOutcome.recorded;
      });
      if (result == StaffGradeScaleVersionOutcome.recorded && !cancel.isCancelled &&
          _gradeCreationCurrent(school, review) && !review._contradiction) {
        review._finished = true;
        return result;
      }
      return review._attempted ? StaffGradeScaleVersionOutcome.uncertain : result;
    } catch (_) {
      return review._attempted ? StaffGradeScaleVersionOutcome.uncertain
          : StaffGradeScaleVersionOutcome.notSent;
    } finally {
      review._transport = null;
      review._busy = false;
    }
  }

  Future<void> _observeStaffGradeScaleVersion(_GradeScaleCreationReader reader,
      ReviewedStaffGradeScaleVersion review) async {
    final receipt = review._receipt;
    if (receipt == null || review._contradiction ||
        !_gradeCreationCurrent(reader.school, review)) {
      throw _forbidden;
    }
    final point = await reader.point(receipt.id);
    reader.current();
    if (!_gradeCreationCurrent(reader.school, review) || review._receipt != receipt) {
      throw _forbidden;
    }
    if (!_sameGradeCreationSnapshot(receipt, point)) {
      review._contradiction = true;
      throw _invalid;
    }
  }

  Future<StaffGradeScaleVersionOutcome> checkStaffGradeScaleVersion(
      SchoolMembership school, ReviewedStaffGradeScaleVersion review,
      {required CancelToken cancel}) async {
    if (!review.mayCheck || !_gradeCreationCurrent(school, review)) {
      return StaffGradeScaleVersionOutcome.uncertain;
    }
    review._busy = true;
    try {
      await _gradeCreationRun(cancel, (request) async {
        review._transport = request;
        final reader = _GradeScaleCreationReader(this, school, review._lease, request);
        await _observeStaffGradeScaleVersion(reader, review);
      });
      if (cancel.isCancelled || !_gradeCreationCurrent(school, review) || review._contradiction) {
        return StaffGradeScaleVersionOutcome.uncertain;
      }
      review._finished = true;
      // A known immutable row observed later is not a recovered POST acknowledgement.
      // The expected-version fence is never reopened.
      return StaffGradeScaleVersionOutcome.observed;
    } catch (_) {
      return StaffGradeScaleVersionOutcome.uncertain;
    } finally {
      review._transport = null;
      review._busy = false;
    }
  }
}

final class _GradeScaleCreationReader {
  _GradeScaleCreationReader(this.directory, this.school, this.lease, this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final AccessLease lease;
  final CancelToken request;
  String get base => '/api/v1/schools/${_comparisonId(school.id)}/exam-grading-scales';

  void current() {
    if (request.isCancelled || !directory._session.isCurrentBearer(lease)) throw _signedOut;
    if (!directory.canReviewStaffGradeScaleVersion(school)) throw _forbidden;
    _comparisonId(school.id);
  }

  Future<void> prove() async {
    current();
    final members = await directory._readMemberships(cancel: request,
      retryUnauthorized: false, requireCompleteResponse: true, exactPrivateJson: true);
    current();
    final exact = members.where((row) => row.id == school.id);
    // Native membership enumerates only effective permissions for enabled
    // modules; create and point also lock the exams module and reprove on server.
    if (members.map((row) => _comparisonId(row.id)).toSet().length != members.length ||
        exact.length != 1 || !exact.single.canReadStaffGradeScales ||
        exact.single.displayName != school.displayName || exact.single.slug.value != school.slug.value) {
      throw _forbidden;
    }
  }

  Future<_GradeCreationSnapshot> point(String id) async {
    await prove();
    final _GradeCreationSnapshot value;
    try {
      value = _gradeCreationWire(await read('$base/${_comparisonId(id)}'));
    } on FormatException {
      throw _invalid;
    }
    await prove();
    current();
    return value;
  }

  Future<String> read(String path, {String? body, void Function()? beforeSend}) async {
    ResponseBody? remaining;
    const bound = _staffGradeWireMax;
    try {
      current();
      if (body != null) {
        if (beforeSend == null || path != base) throw _invalid;
        beforeSend();
      }
      final reply = await directory._dio.request<ResponseBody>(path, data: body,
        cancelToken: request, options: Options(method: body == null ? 'GET' : 'POST',
          responseType: ResponseType.stream,
          contentType: body == null ? null : Headers.jsonContentType,
          followRedirects: false, receiveDataWhenStatusError: false,
          validateStatus: (code) => code == (body == null ? 200 : 201),
          headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json',
            'Cache-Control': 'no-store'}));
      remaining = reply.data;
      current();
      final responseBody = remaining, envelope = _assignedCourseDraftEnvelope(reply.headers, bound);
      if (responseBody == null || reply.statusCode != (body == null ? 200 : 201)) throw _invalid;
      remaining = null;
      final raw = await readBoundedUtf8Body(responseBody.stream,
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
      if (body != null) await body.stream.listen((_) {}).cancel();
    }
  }
}
