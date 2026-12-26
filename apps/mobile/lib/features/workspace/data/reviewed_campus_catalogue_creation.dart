part of 'school_directory.dart';

const _campusCatalogueManage = 'campuses.directory.manage';
final _campusCreateAsciiLabel = RegExp(r"^[A-Za-z0-9 .,'()&_-]+$");
final _campusCreateMeaningful = RegExp(r'[A-Za-z0-9]');
final _campusCreateUuidV4 = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

typedef CampusCatalogueCreationText = ({String code, String label});

/// A deliberately narrow normalization-invariant subset of the existing API.
/// The mobile client has no verified NFC implementation. Unicode labels must
/// use the existing Web flow rather than silently approximating NFC here.
CampusCatalogueCreationText? reviewCampusCatalogueCreationText(
  String code, String label,
) {
  if (code.length > 128 || label.length > 256 ||
      !_wellFormedCurriculumAuthorUnicode(code) ||
      !_wellFormedCurriculumAuthorUnicode(label)) {
    return null;
  }
  final rawCode = _appendJavaStrip(code), proposed = _appendJavaStrip(label);
  if (RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,31}$').stringMatch(rawCode) != rawCode ||
      proposed.length > 100 ||
      _campusCreateAsciiLabel.stringMatch(proposed) != proposed ||
      !_campusCreateMeaningful.hasMatch(proposed)) {
    return null;
  }
  return (code: rawCode.toUpperCase(), label: proposed);
}

extension CampusCatalogueCreationGrant on SchoolMembership {
  bool get canCreateCampusCatalogue =>
      permissions.contains(_campusCatalogueManage);
}

enum CampusCatalogueCreationOutcome { notSent, uncertain, recorded, observed }

final class ReviewedCampusCatalogueCreation {
  ReviewedCampusCatalogueCreation._(
    this._directory, this._school, this._scope, this._lease, this._fence,
    this._key, this._epoch, this._text,
  );
  final SchoolDirectory _directory;
  final SchoolMembership _school;
  final _CampusCatalogueScope _scope;
  final AccessLease _lease;
  final _LessonDraftFences _fence;
  final int _key, _epoch;
  CampusCatalogueCreationText? _text;
  void Function()? _unregister;
  bool _attempted = false, _busy = false, _retained = false;
  CancelToken? _observation;
  CampusCatalogueCreationText? get text {
    if (!_directory._session.isCurrentBearer(_lease)) {
      forget();
    }
    return _text;
  }
  void forget() {
    _unregister?.call();
    _unregister = null;
    _text = null;
    _retained = false;
    _observation?.cancel();
    _observation = null;
  }
}

// Native school+code uniqueness reserves retired codes too. Fence one local
// dispatch per normalized school/code (even on success), without claiming the
// client knows whether any proposed code is unused. No list scan or auto retry.
final _campusCreationFences = Expando<_LessonDraftFences>();

extension ReviewedCampusCatalogueCreationDirectory on SchoolDirectory {
  _LessonDraftFences _campusCreationFence() {
    var fence = _campusCreationFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _LessonDraftFences(_session.generation);
      _campusCreationFences[this] = fence;
    }
    return fence;
  }

  bool _campusCreationCurrent(
    SchoolMembership school, ReviewedCampusCatalogueCreation review,
  ) => identical(review._directory, this) && identical(review._school, school) &&
      school.canCreateCampusCatalogue &&
      review._scope == _campusCatalogueScope(school) &&
      _session.isCurrentBearer(review._lease) &&
      identical(review._fence, _campusCreationFence()) && review.text != null;

  Future<ReviewedCampusCatalogueCreation> reviewCampusCatalogueCreation(
    SchoolMembership school, String code, String label, {
    required CancelToken cancel,
  }) async {
    final text = reviewCampusCatalogueCreationText(code, label);
    if (text == null || !school.canCreateCampusCatalogue ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended || cancel.isCancelled) {
      throw _forbidden;
    }
    final scope = _campusCatalogueScope(school), fence = _campusCreationFence();
    final key = fence.key('${_campusRoot(school)}/${text.code}');
    final epoch = fence.epoch(key);
    if (!fence.mayReview(key)) throw _forbidden;
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    final review = await _withStaffFollowupTransport(cancel, (request) async {
      final reader = _CampusCreationReader(this, school, scope, lease, request);
      await reader.prove();
      if (!identical(fence, _campusCreationFence()) ||
          !fence.mayReview(key) || fence.epoch(key) != epoch) {
        throw _forbidden;
      }
      return ReviewedCampusCatalogueCreation._(
        this, school, scope, lease, fence, key, epoch, text,
      );
    });
    try {
      review._unregister = _session.registerAccessCleanup(lease, review.forget);
      if (!canConfirmCampusCatalogueCreation(school, review)) {
        review.forget();
        throw _forbidden;
      }
      return review;
    } on NoWorkspaceSession {
      review.forget();
      throw _signedOut;
    }
  }

  /// Gate a fresh management pane before any protected child or inputs exist.
  Future<void> verifyCampusCatalogueCreationAccess(
    SchoolMembership school, AccessLease lease, {
    required CancelToken cancel,
  }) async {
    final scope = _campusCatalogueScope(school);
    await _withStaffFollowupTransport(cancel, (request) async {
      final reader = _CampusCreationReader(this, school, scope, lease, request);
      await reader.prove();
    });
    if (cancel.isCancelled || scope != _campusCatalogueScope(school) ||
        !_session.isCurrentBearer(lease)) {
      throw _forbidden;
    }
  }

  bool canConfirmCampusCatalogueCreation(
    SchoolMembership school, ReviewedCampusCatalogueCreation review,
  ) => !review._attempted && !review._busy &&
      _campusCreationCurrent(school, review) &&
      review._fence.mayReview(review._key) &&
      review._fence.epoch(review._key) == review._epoch;

  Future<CampusCatalogueCreationOutcome> confirmCampusCatalogueCreation(
    SchoolMembership school, ReviewedCampusCatalogueCreation review, {
    required bool confirmed, required CancelToken cancel,
  }) async {
    final text = review.text;
    if (!confirmed || text == null ||
        !canConfirmCampusCatalogueCreation(school, review)) {
      return CampusCatalogueCreationOutcome.notSent;
    }
    review._busy = true;
    try {
      final result = await _withStaffFollowupTransport(cancel, (request) async {
        final reader = _CampusCreationReader(
          this, school, review._scope, review._lease, request,
        );
        await reader.prove();
        final raw = await reader.wire(_campusRoot(school), body: {
          'code': text.code, 'label': text.label,
        }, beforeSend: () {
          reader.current();
          if (review._attempted || review.text != text ||
              !_campusCreationCurrent(school, review) ||
              !review._fence.reserve(review._key, review._epoch)) {
            throw _forbidden;
          }
          review._attempted = true;
        });
        final wire = _StaffCategoryWire(raw);
        final receipt = wire._object(2, (key) => switch (key) {
          'id' => wire._string(),
          'revision' => wire._revision(),
          _ => throw _invalid,
        });
        wire._end();
        final id = _id(receipt);
        if (_campusCreateUuidV4.stringMatch(id) != id || receipt['revision'] != 0) {
          throw _invalid;
        }
        // The native manage-only create service internally checks an exact
        // ACTIVE rev0 row after audit. This is the private receipt only:
        // no client point/list read, locator disclosure or assignment claim.
        await reader.prove();
        if (review.text != text || !_campusCreationCurrent(school, review)) {
          throw _forbidden;
        }
        return CampusCatalogueCreationOutcome.recorded;
      });
      if (cancel.isCancelled || !_campusCreationCurrent(school, review) || review.text != text) {
        return CampusCatalogueCreationOutcome.uncertain;
      }
      return result;
    } catch (_) {
      if (review._attempted && school.canReadCampusCatalogue &&
          !cancel.isCancelled && _campusCreationCurrent(school, review)) {
        try {
          await _withStaffFollowupTransport(cancel, (request) async {
            final reader = _CampusCreationReader(this, school, review._scope, review._lease, request);
            await reader.prove(both: true);
          });
          review._retained = !cancel.isCancelled && _campusCreationCurrent(school, review);
        } catch (_) { /* Authority or transport unavailable: retain nothing. */ }
      }
      return review._attempted
          ? CampusCatalogueCreationOutcome.uncertain
          : CampusCatalogueCreationOutcome.notSent;
    } finally {
      review._busy = false;
      // A new explicit review can be opened if no dispatch occurred. The
      // per-code fence is never cleared for any attempted dispatch.
      if (!review._retained) {
        review.forget();
      }
    }
  }

  bool canObserveCampusCatalogueCreation(SchoolMembership school, ReviewedCampusCatalogueCreation review) =>
      review._attempted && review._retained && !review._busy && school.canReadCampusCatalogue &&
      _campusCreationCurrent(school, review);

  Future<CampusCatalogueCreationOutcome> observeCampusCatalogueCreation(
    SchoolMembership school, ReviewedCampusCatalogueCreation review, {required CancelToken cancel}
  ) async {
    final text = review.text;
    if (text == null || cancel.isCancelled || !canObserveCampusCatalogueCreation(school, review)) {
      return CampusCatalogueCreationOutcome.uncertain;
    }
    review._busy = true;
    try {
      final result = await _withStaffFollowupTransport(cancel, (request) async {
        review._observation = request;
        final reader = _CampusCreationReader(this, school, review._scope, review._lease, request);
        await reader.prove(both: true);
        final raw = await reader.wire('${_campusRoot(school)}/creation/observation',
          body: {'code': text.code, 'label': text.label}, expectedStatus: 200, beforeSend: () {
            if (review.text != text || !_campusCreationCurrent(school, review)) {
              throw _forbidden;
            }
          });
        final wire = _StaffCategoryWire(raw);
        final answer = wire._object(2, (key) => switch (key) {
          'id' => wire._string(), 'revision' => wire._revision(), _ => throw _invalid,
        });
        wire._end();
        final id = _id(answer);
        if (_campusCreateUuidV4.stringMatch(id) != id || answer['revision'] != 0) {
          throw _invalid;
        }
        await reader.prove(both: true);
        final point = _StaffCategoryWire(await reader.wire('${_campusRoot(school)}/$id', expectedStatus: 200));
        final row = point._object(5, (key) => switch (key) {
          'id' || 'code' || 'label' || 'state' => point._string(), 'revision' => point._revision(), _ => throw _invalid,
        });
        point._end();
        if (_id(row) != id || row['code'] != text.code || row['label'] != text.label ||
            row['state'] != 'ACTIVE' || row['revision'] != 0) {
          throw _invalid;
        }
        await reader.prove(both: true);
        if (cancel.isCancelled || review.text != text || !_campusCreationCurrent(school, review)) {
          throw _forbidden;
        }
        return CampusCatalogueCreationOutcome.observed;
      });
      return !cancel.isCancelled && _campusCreationCurrent(school, review)
          ? result : CampusCatalogueCreationOutcome.uncertain;
    } catch (_) {
      return CampusCatalogueCreationOutcome.uncertain;
    } finally {
      review._observation = null;
      review._busy = false;
      review.forget();
    }
  }
}

final class _CampusCreationReader {
  _CampusCreationReader(this.directory, this.school, this.scope, this.lease, this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final _CampusCatalogueScope scope;
  final AccessLease lease;
  final CancelToken request;

  void current() {
    if (request.isCancelled || !school.canCreateCampusCatalogue ||
        scope != directory._campusCatalogueScope(school) ||
        directory._session.phase != SessionPhase.signedIn ||
        directory._session.protectedReadsSuspended ||
        !directory._session.isCurrentBearer(lease)) {
      throw _forbidden;
    }
    _comparisonId(school.id);
  }

  Future<void> live() async {
    current();
    try {
      if ((await directory._session.access()).token != lease.token) throw _signedOut;
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    current();
  }

  Future<void> membership({bool both = false}) async {
    await live();
    final rows = await directory._readMemberships(
      cancel: request, retryUnauthorized: false,
      requireCompleteResponse: true, exactPrivateJson: true,
    );
    await live();
    final ids = rows.map((row) => _comparisonId(row.id)).toSet();
    final exact = rows.where((row) => row.id == school.id);
    if (ids.length != rows.length || exact.length != 1 ||
        exact.single.slug.value != school.slug.value ||
        exact.single.displayName != school.displayName ||
        !exact.single.canCreateCampusCatalogue || (both && !exact.single.canReadCampusCatalogue)) {
      throw _forbidden;
    }
  }

  Future<void> prove({bool both = false}) async {
    await membership(both: both);
    final decoder = _StaffCategoryWire(
      await wire('${directory._campusRoot(school)}/capabilities', expectedStatus: both ? 200 : null),
    );
    final cap = decoder._object(2, (key) => switch (key) {
      'canRead' || 'canManage' => decoder._boolean(),
      _ => throw _invalid,
    });
    decoder._end();
    if (cap['canManage'] != true || (both && cap['canRead'] != true)) {
      throw _forbidden;
    }
    await membership(both: both);
    await live();
  }

  Future<String> wire(String path, {
    Map<String, Object?>? body, void Function()? beforeSend, int? expectedStatus,
  }) async {
    ResponseBody? remaining;
    try {
      await live();
      if (body != null) {
        if (beforeSend == null) throw _invalid;
        beforeSend();
      }
      final response = await directory._dio.request<ResponseBody>(
        path, data: body, cancelToken: request, options: Options(
          method: body == null ? 'GET' : 'POST',
          responseType: ResponseType.stream,
          followRedirects: false,
          receiveDataWhenStatusError: false,
          validateStatus: (code) => code == (expectedStatus ?? (body == null ? 200 : 201)),
          contentType: body == null ? null : Headers.jsonContentType,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json', 'Cache-Control': 'no-store',
          },
        ),
      );
      remaining = response.data;
      await live();
      final received = remaining, envelope = _libraryTitleEnvelope(response.headers);
      if (received == null) throw _invalid;
      remaining = null;
      final raw = await readBoundedUtf8Body(
        received.stream, maxBytes: 2048, ensureCurrent: current,
        abort: request.cancel,
        cancellation: expectedStatus == 200 ? request.whenCancel : null,
      );
      if (envelope.identity && envelope.length != null &&
          utf8.encode(raw).length != envelope.length) {
        throw _invalid;
      }
      await live();
      return raw;
    } on DioException catch (error) {
      await live();
      throw switch (error.response?.statusCode) {
        401 => _signedOut,
        403 || 404 || 409 => _forbidden,
        _ => _unavailable,
      };
    } on FormatException {
      throw _invalid;
    } finally {
      final body = remaining;
      if (body != null) {
        if (expectedStatus == 200) {
          if (!request.isCancelled) request.cancel();
          unawaited(_detachClassNoticeCreationBody(body));
        } else {
          await body.stream.listen((_) {}).cancel();
        }
      }
    }
  }
}
