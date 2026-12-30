part of 'school_directory.dart';

extension StaffLeaveLabelGrant on SchoolMembership {
  bool get canManageStaffLeaveLabels =>
      permissions.contains('leave.categories.manage');
}

final class StaffLeaveLabelCursor {
  const StaffLeaveLabelCursor._(this._scope, this._after);
  final _LeaveScope _scope;
  final String _after;
}

final class StaffLeaveLabelCategory {
  const StaffLeaveLabelCategory._(
    this._scope,
    this._cursor,
    this._id,
    this.code,
    this.label,
    this.enabled,
    this._revision,
  );
  final _LeaveScope _scope;
  final StaffLeaveLabelCursor? _cursor;
  final String _id, code, label;
  final bool enabled;
  final int _revision;

  bool get canRename => enabled && _revision < 9007199254740991;

  bool _sameIdentity(StaffLeaveLabelCategory other) =>
      _scope == other._scope && _id == other._id && code == other.code;
  bool _same(StaffLeaveLabelCategory other) =>
      _sameIdentity(other) &&
      _revision == other._revision &&
      enabled == other.enabled &&
      label == other.label;
}

final class StaffLeaveLabelPage {
  const StaffLeaveLabelPage._(this.rows, this.next);
  final List<StaffLeaveLabelCategory> rows;
  final StaffLeaveLabelCursor? next;
}

final class ReviewedStaffLeaveLabel {
  ReviewedStaffLeaveLabel._(this._before, this.label);
  final StaffLeaveLabelCategory _before;
  final String label;
  bool _started = false, _sent = false;
  bool get mayHaveSent => _sent;
}

enum StaffLeaveLabelOutcome { notSent, denied, uncertain, saved, observed }

final class _StaffLeaveLabelLedger {
  _StaffLeaveLabelLedger(this.generation);
  final int generation;
  final keys = <(String, String, int)>{};
}

final _staffLeaveLabelLedgers = Expando<_StaffLeaveLabelLedger>();
const _leaveLabelPageSize = 15;
final _leaveLabelControls = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\p{Cf}\p{Zl}\p{Zp}]',
  unicode: true,
);
final _leaveLabelCode = RegExp(r'^[A-Z0-9][A-Z0-9_-]{0,31}$');

String _validStaffLeaveLabel(String raw) {
  final label = raw.trim();
  if (raw.length > 120 || label.isEmpty || _leaveLabelControls.hasMatch(raw)) {
    throw _invalid;
  }
  return label;
}

extension StaffLeaveCategoryLabelsDirectory on SchoolDirectory {
  String _leaveCategoryAdminPath(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/staff-leave/categories';

  void _checkLeaveLabelAccess(
    SchoolMembership school,
    _LeaveScope scope,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled) throw _unavailable;
    if (!school.canManageStaffLeaveLabels ||
        scope != _leaveScope(school) ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended) {
      throw _forbidden;
    }
  }

  Future<T> _readLeaveLabelWire<T>(
    String path,
    CancelToken cancel,
    T Function(_StaffCategoryWire) parse, {
    Map<String, Object>? query,
  }) => _read(
    path,
    query: query,
    cancel: cancel,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: 12 * 1024,
    parse: (raw) {
      if (raw is! String) throw _invalid;
      final wire = _StaffCategoryWire(raw);
      final data = parse(wire);
      wire._end();
      return data;
    },
  );

  Future<void> _proveLeaveLabelAccess(
    SchoolMembership school,
    _LeaveScope scope,
    CancelToken cancel,
  ) async {
    _checkLeaveLabelAccess(school, scope, cancel);
    final active = (await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    )).where((row) => row.id == school.id);
    if (active.length != 1 || !active.single.canManageStaffLeaveLabels) {
      throw _forbidden;
    }
    final caps = await _readLeaveLabelWire(
      '/api/v1/schools/${school.id}/staff-leave/capabilities',
      cancel,
      (wire) => wire._object(
        4,
        (key) => switch (key) {
          'canConfigure' || 'canRequest' || 'canReview' => wire._boolean(),
          'schoolToday' => wire._string(),
          _ => throw _invalid,
        },
      ),
    );
    _checkLeaveLabelAccess(school, scope, cancel);
    _date(caps, 'schoolToday');
    if (caps['canConfigure'] != true) throw _forbidden;
  }

  Future<List<StaffLeaveLabelCategory>> _staffLeaveLabelRows(
    SchoolMembership school,
    _LeaveScope scope,
    StaffLeaveLabelCursor? cursor,
    CancelToken request,
  ) async {
    if (cursor != null && cursor._scope != scope) throw _forbidden;
    await _proveLeaveLabelAccess(school, scope, request);
    final rows = await _readLeaveLabelWire(
      _leaveCategoryAdminPath(school),
      request,
      (wire) => wire._leaveLabelPage(scope, cursor),
      query: {'limit': _leaveLabelPageSize + 1, 'after': ?cursor?._after},
    );
    await _proveLeaveLabelAccess(school, scope, request);
    return rows;
  }

  Future<StaffLeaveLabelPage> staffLeaveLabelCategories(
    SchoolMembership school, {
    StaffLeaveLabelCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _leaveScope(school);
    final rows = await _withStaffFollowupTransport(
      cancel,
      (request) => _staffLeaveLabelRows(school, scope, after, request),
    );
    _checkLeaveLabelAccess(school, scope, cancel);
    final shown = List<StaffLeaveLabelCategory>.unmodifiable(
      rows.take(_leaveLabelPageSize),
    );
    return StaffLeaveLabelPage._(
      shown,
      rows.length > _leaveLabelPageSize
          ? StaffLeaveLabelCursor._(scope, shown.last._id)
          : null,
    );
  }

  Future<StaffLeaveLabelCategory> _exactLeaveLabelCategory(
    SchoolMembership school,
    StaffLeaveLabelCategory before,
    CancelToken request,
  ) async {
    final rows = await _staffLeaveLabelRows(
      school,
      before._scope,
      before._cursor,
      request,
    );
    final candidates = rows
        .take(_leaveLabelPageSize)
        .where((row) => row._id == before._id);
    if (candidates.length != 1 || !before._sameIdentity(candidates.single)) {
      throw _invalid;
    }
    return candidates.single;
  }

  Future<ReviewedStaffLeaveLabel> reviewStaffLeaveLabel(
    SchoolMembership school,
    StaffLeaveLabelCategory category,
    String value, {
    required CancelToken cancel,
  }) async {
    final label = _validStaffLeaveLabel(value);
    if (!category.canRename || label == category.label) throw _invalid;
    final fresh = await _withStaffFollowupTransport(
      cancel,
      (request) => _exactLeaveLabelCategory(school, category, request),
    );
    _checkLeaveLabelAccess(school, category._scope, cancel);
    if (!fresh._same(category)) throw _invalid;
    return ReviewedStaffLeaveLabel._(category, label);
  }

  bool _labelMatches(
    ReviewedStaffLeaveLabel review,
    StaffLeaveLabelCategory row,
  ) =>
      row._sameIdentity(review._before) &&
      row.enabled &&
      row.label == review.label &&
      row._revision == review._before._revision + 1;

  Future<StaffLeaveLabelOutcome> saveStaffLeaveLabel(
    SchoolMembership school,
    ReviewedStaffLeaveLabel review, {
    required CancelToken cancel,
  }) async {
    if (review._started) {
      return review._sent
          ? StaffLeaveLabelOutcome.uncertain
          : StaffLeaveLabelOutcome.notSent;
    }
    review._started = true;
    final before = review._before;
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        final current = await _exactLeaveLabelCategory(school, before, request);
        if (!before.canRename || !current._same(before)) {
          return StaffLeaveLabelOutcome.notSent;
        }
        final lease = await _session.access();
        void live() {
          _checkLeaveLabelAccess(school, before._scope, request);
          _checkLeaveLabelAccess(school, before._scope, cancel);
          if (!_session.isCurrent(lease)) throw _signedOut;
        }

        live();
        var ledger = _staffLeaveLabelLedgers[this];
        if (ledger == null || ledger.generation != _session.generation) {
          ledger = _StaffLeaveLabelLedger(_session.generation);
          _staffLeaveLabelLedgers[this] = ledger;
        }
        if (!ledger.keys.add((school.id, before._id, before._revision))) {
          return StaffLeaveLabelOutcome.notSent;
        }
        review._sent = true;
        final reply = await _dio.put<ResponseBody>(
          '${_leaveCategoryAdminPath(school)}/${before._id}',
          data: {
            'label': review.label,
            'enabled': before.enabled,
            'expectedRevision': before._revision,
          },
          cancelToken: request,
          options: Options(
            followRedirects: false,
            responseType: ResponseType.stream,
            receiveDataWhenStatusError: false,
            validateStatus: (status) => status == 200,
            contentType: Headers.jsonContentType,
            headers: {
              'Authorization': 'Bearer ${lease.token}',
              'Accept': 'application/json',
              'Cache-Control': 'no-store',
            },
          ),
        );
        live();
        final body = reply.data;
        if (body == null || !_staffFollowupPrivateReceipt(reply.headers)) {
          request.cancel();
          throw _invalid;
        }
        final raw = await readBoundedUtf8Body(
          body.stream,
          maxBytes: 2048,
          ensureCurrent: live,
          abort: request.cancel,
        );
        final wire = _StaffCategoryWire(raw);
        final saved = wire._leaveLabelCategory(before._scope, before._cursor);
        wire._end();
        if (!_labelMatches(review, saved) ||
            !_labelMatches(
              review,
              await _exactLeaveLabelCategory(school, before, request),
            )) {
          throw _invalid;
        }
        live();
        return StaffLeaveLabelOutcome.saved;
      });
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        return StaffLeaveLabelOutcome.denied;
      }
    } on DioException catch (error) {
      if (const [401, 403, 404].contains(error.response?.statusCode)) {
        return StaffLeaveLabelOutcome.denied;
      }
    } catch (_) {
      // No inference is made after an uncertain dispatched response.
    }
    return review._sent
        ? StaffLeaveLabelOutcome.uncertain
        : StaffLeaveLabelOutcome.notSent;
  }

  Future<StaffLeaveLabelOutcome> checkStaffLeaveLabel(
    SchoolMembership school,
    ReviewedStaffLeaveLabel review, {
    required CancelToken cancel,
  }) async {
    if (!review._sent) return StaffLeaveLabelOutcome.notSent;
    try {
      final exact = await _withStaffFollowupTransport(
        cancel,
        (request) => _exactLeaveLabelCategory(school, review._before, request),
      );
      _checkLeaveLabelAccess(school, review._before._scope, cancel);
      return _labelMatches(review, exact)
          ? StaffLeaveLabelOutcome.observed
          : StaffLeaveLabelOutcome.uncertain;
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        return StaffLeaveLabelOutcome.denied;
      }
    } catch (_) {
      // Absence or a different label does not settle the earlier request.
    }
    return StaffLeaveLabelOutcome.uncertain;
  }
}

extension _StaffLeaveLabelWire on _StaffCategoryWire {
  StaffLeaveLabelCategory _leaveLabelCategory(
    _LeaveScope scope,
    StaffLeaveLabelCursor? cursor,
  ) {
    final row = _object(
      5,
      (key) => switch (key) {
        'id' || 'label' || 'code' => _string(),
        'enabled' => _boolean(),
        'revision' => _revision(),
        _ => throw _invalid,
      },
    );
    final code = _field(row, 'code', 32);
    if (!_leaveLabelCode.hasMatch(code)) throw _invalid;
    final raw = row['label'] as String;
    final label = _validStaffLeaveLabel(raw);
    if (label != raw) throw _invalid;
    return StaffLeaveLabelCategory._(
      scope,
      cursor,
      _id(row),
      code,
      label,
      row['enabled'] as bool,
      row['revision'] as int,
    );
  }

  List<StaffLeaveLabelCategory> _leaveLabelPage(
    _LeaveScope scope,
    StaffLeaveLabelCursor? cursor,
  ) {
    _require(0x5b);
    final rows = <StaffLeaveLabelCategory>[];
    String? last = cursor?._after;
    if (!_take(0x5d)) {
      do {
        if (rows.length > _leaveLabelPageSize) throw _invalid;
        final row = _leaveLabelCategory(scope, cursor);
        if (last != null && row._id.compareTo(last) <= 0) throw _invalid;
        rows.add(row);
        last = row._id;
      } while (_take(0x2c));
      _require(0x5d);
    }
    return rows;
  }
}


// Creating an enabled category is a separate reviewed operation. Native has no
// exact category point lookup; an unconfirmed receipt must not trigger a scan
// or another submission. The bounded fence survives reopening this view in the
// same authenticated session, not process restart.
enum StaffLeaveCategoryCreateOutcome {notSent, uncertain, recorded}

typedef StaffLeaveCategoryCreateText = ({String code, String label});

StaffLeaveCategoryCreateText? reviewStaffLeaveCategoryCreateText(
  String rawCode, String rawLabel,
) {
  if (rawCode.length > 32 ||
      rawLabel.length > 120 ||
      !_wellFormedCurriculumAuthorUnicode(rawCode) ||
      !_wellFormedCurriculumAuthorUnicode(rawLabel) ||
      _leaveLabelControls.hasMatch(rawCode) ||
      _leaveLabelControls.hasMatch(rawLabel)) {
    return null;
  }
  final code = _appendJavaStrip(rawCode);
  final label = _appendJavaStrip(rawLabel);
  if (RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,31}$').stringMatch(code) != code ||
      label.trim().isEmpty || label.trim() != label) {
    return null;
  }
  return (code: code.toUpperCase(), label: label);
}

final class ReviewedStaffLeaveCategoryCreate {
  ReviewedStaffLeaveCategoryCreate._(
    this._directory, this._school, this._createScope, this._lease,
    this._fence, this._key, this._epoch, this._createText,
    this._categoryCreateLifetime,
  );
  final SchoolDirectory _directory;
  final SchoolMembership _school;
  final _LeaveScope _createScope;
  final AccessLease _lease;
  final _LessonDraftFences _fence;
  final int _key, _epoch;
  StaffLeaveCategoryCreateText? _createText;
  StaffLeaveCategoryCreateText? get text {
    if (_categoryCreateLifetime?.isCancelled != false ||
        !_directory._session.isCurrentBearer(_lease)) {
      forget();
    }
    return _createText;
  }
  void Function()? _unregister, _detachCategoryCreateLifetime;
  CancelToken? _categoryCreateLifetime, _categoryCreateRequest;
  bool _attempted = false, _busy = false, _finished = false;

  void forget() {
    _unregister?.call();
    _unregister = null;
    _detachCategoryCreateLifetime?.call();
    _detachCategoryCreateLifetime = null;
    _categoryCreateLifetime = null;
    _createText = null;
    _categoryCreateRequest?.cancel();
    _categoryCreateRequest = null;
  }
}

final _staffLeaveCategoryCreateFences = Expando<_LessonDraftFences>();

extension StaffLeaveCategoryCreationDirectory on SchoolDirectory {
  _LessonDraftFences _staffLeaveCreateFence() {
    var fence = _staffLeaveCategoryCreateFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _LessonDraftFences(_session.generation);
      _staffLeaveCategoryCreateFences[this] = fence;
    }
    return fence;
  }

  bool canReviewStaffLeaveCategoryCreate(SchoolMembership school) {
    if (!school.canManageStaffLeaveLabels ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended) {
      return false;
    }
    final fence = _staffLeaveCreateFence();
    return fence.mayReview(fence.key(_leaveCategoryAdminPath(school)));
  }

  bool _staffLeaveCreateCurrent(
    SchoolMembership school, ReviewedStaffLeaveCategoryCreate review,
  ) => identical(this, review._directory) &&
      identical(school, review._school) &&
      review._createScope == _leaveScope(school) &&
      _session.isCurrentBearer(review._lease) &&
      identical(review._fence, _staffLeaveCreateFence()) &&
      review.text != null;

  Future<void> verifyStaffLeaveCategoryCreateAccess(
    SchoolMembership school, AccessLease lease, {
    required CancelToken cancel,
  }) async {
    final scope = _leaveScope(school);
    try {
      await _withTransportRouteDraftRequest(cancel, (request) async {
        final unregister = _session.registerAccessCleanup(lease, request.cancel);
        try {
          await _proveStaffLeaveCreate(school, scope, lease, request);
        } finally {
          unregister();
        }
      });
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    if (cancel.isCancelled || scope != _leaveScope(school) ||
        !_session.isCurrentBearer(lease)) {
      throw _forbidden;
    }
  }

  Future<void> _proveStaffLeaveCreate(
    SchoolMembership school, _LeaveScope scope, AccessLease lease,
    CancelToken request,
  ) async {
    void current() {
      _checkLeaveLabelAccess(school, scope, request);
      if (!_session.isCurrentBearer(lease)) { throw _signedOut; }
      _comparisonId(school.id);
    }

    Future<void> live() async {
      current();
      try {
        if ((await _session.access()).token != lease.token) {
          throw _signedOut;
        }
      } on NoWorkspaceSession {
        throw _signedOut;
      }
      current();
    }

    Future<void> membership() async {
      await live();
      final members = await _readMemberships(
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      );
      await live();
      final ids = members.map((row) => _comparisonId(row.id)).toSet();
      final active = members.where((row) => row.id == school.id);
      if (ids.length != members.length || active.length != 1 ||
          active.single.slug.value != school.slug.value ||
          active.single.displayName != school.displayName ||
          !active.single.canManageStaffLeaveLabels) {
        throw _forbidden;
      }
    }

    await membership();
    ResponseBody? remaining;
    try {
      await live();
      final response = await _dio.get<ResponseBody>(
        '/api/v1/schools/${school.id}/staff-leave/capabilities',
        cancelToken: request,
        options: Options(
          followRedirects: false,
          responseType: ResponseType.stream,
          receiveDataWhenStatusError: false,
          validateStatus: (status) => status == 200,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      remaining = response.data;
      await live();
      final body = remaining, envelope = _libraryTitleEnvelope(response.headers);
      if (body == null) {
        throw _invalid;
      }
      remaining = null;
      final raw = await readBoundedUtf8Body(
        body.stream, maxBytes: 2048, ensureCurrent: current,
        abort: request.cancel, cancellation: request.whenCancel,
      );
      if (envelope.identity && envelope.length != null &&
          utf8.encode(raw).length != envelope.length) {
        throw _invalid;
      }
      await live();
      final wire = _StaffCategoryWire(raw);
      final caps = wire._object(
        4,
        (key) => switch (key) {
          'canConfigure' || 'canRequest' || 'canReview' => wire._boolean(),
          'schoolToday' => wire._string(),
          _ => throw _invalid,
        },
      );
      wire._end();
      _date(caps, 'schoolToday');
      if (caps['canConfigure'] != true) {
        throw _forbidden;
      }
    } finally {
      final body = remaining;
      if (body != null) {
        if (!request.isCancelled) {
          request.cancel();
        }
        unawaited(_detachClassNoticeCreationBody(body));
      }
    }
    await membership();
    await live();
  }

  Future<ReviewedStaffLeaveCategoryCreate> reviewStaffLeaveCategoryCreate(
    SchoolMembership school, String code, String label, {
    required CancelToken cancel,
  }) async {
    final text = reviewStaffLeaveCategoryCreateText(code, label);
    if (text == null || !canReviewStaffLeaveCategoryCreate(school)) {
      throw _forbidden;
    }
    final scope = _leaveScope(school);
    final fence = _staffLeaveCreateFence();
    final key = fence.key(_leaveCategoryAdminPath(school)), epoch = fence.epoch(key);
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    final review = await _withTransportRouteDraftRequest(cancel, (request) async {
      final unregister = _session.registerAccessCleanup(lease, request.cancel);
      try {
        await _proveStaffLeaveCreate(school, scope, lease, request);
        return ReviewedStaffLeaveCategoryCreate._(
          this, school, scope, lease, fence, key, epoch, text, cancel,
        );
      } finally {
        unregister();
      }
    });
    try {
      if (cancel.isCancelled) {
        review.forget();
        throw _signedOut;
      }
      review._unregister = _session.registerAccessCleanup(lease, review.forget);
      ReviewedStaffLeaveCategoryCreate? lifetime = review;
      review._detachCategoryCreateLifetime = () => lifetime = null;
      unawaited(cancel.whenCancel.then<void>((_) => lifetime?.forget()));
      if (cancel.isCancelled || !canConfirmStaffLeaveCategoryCreate(school, review)) {
        review.forget();
        throw _forbidden;
      }
      return review;
    } on NoWorkspaceSession {
      review.forget();
      throw _signedOut;
    }
  }

  bool canConfirmStaffLeaveCategoryCreate(
    SchoolMembership school, ReviewedStaffLeaveCategoryCreate review,
  ) => !review._attempted && !review._busy && !review._finished &&
      _staffLeaveCreateCurrent(school, review) &&
      review._fence.mayReview(review._key) &&
      review._fence.epoch(review._key) == review._epoch;

  Future<StaffLeaveCategoryCreateOutcome> confirmStaffLeaveCategoryCreate(
    SchoolMembership school, ReviewedStaffLeaveCategoryCreate review, {
    required bool confirmed, required CancelToken cancel,
  }) async {
    final text = review.text;
    if (!confirmed || text == null ||
        !canConfirmStaffLeaveCategoryCreate(school, review)) {
      return StaffLeaveCategoryCreateOutcome.notSent;
    }
    review._busy = true;
    try {
      await _withTransportRouteDraftRequest(cancel, (request) async {
        review._categoryCreateRequest = request;
        void live() {
          _checkLeaveLabelAccess(school, review._createScope, request);
          _checkLeaveLabelAccess(school, review._createScope, cancel);
          if (!_staffLeaveCreateCurrent(school, review) || review.text != text) {
            throw _forbidden;
          }
        }

        await _proveStaffLeaveCreate(school, review._createScope, review._lease, request);
        live();
        if (!review._fence.reserve(review._key, review._epoch)) { throw _forbidden; }
        review._attempted = true;
        ResponseBody? remaining;
        try {
          final response = await _dio.post<ResponseBody>(
            _leaveCategoryAdminPath(school),
            data: {'code': text.code, 'label': text.label},
            cancelToken: request,
            options: Options(
              followRedirects: false,
              responseType: ResponseType.stream,
              receiveDataWhenStatusError: false,
              validateStatus: (status) => status == 201,
              contentType: Headers.jsonContentType,
              headers: {
                'Authorization': 'Bearer ${review._lease.token}',
                'Accept': 'application/json',
                'Cache-Control': 'no-store',
              },
            ),
          );
          remaining = response.data;
          live();
          final body = remaining, envelope = _libraryTitleEnvelope(response.headers);
          if (body == null) { throw _invalid; }
          remaining = null;
          final raw = await readBoundedUtf8Body(
            body.stream, maxBytes: 2048, ensureCurrent: live,
            abort: request.cancel, cancellation: request.whenCancel,
          );
          if (envelope.identity && envelope.length != null &&
              utf8.encode(raw).length != envelope.length) { throw _invalid; }
          final wire = _StaffCategoryWire(raw);
          final row = wire._leaveLabelCategory(review._createScope, null);
          wire._end();
          if (row.code != text.code || row.label != text.label || !row.enabled ||
              row._revision != 0 ||
              RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')
                  .stringMatch(row._id) != row._id) { throw _invalid; }
          await _proveStaffLeaveCreate(school, review._createScope, review._lease, request);
          live();
        } finally {
          final body = remaining;
          if (body != null) {
            if (!request.isCancelled) {
              request.cancel();
            }
            unawaited(_detachClassNoticeCreationBody(body));
          }
        }
      });
      if (cancel.isCancelled || !_staffLeaveCreateCurrent(school, review)) {
        throw _forbidden;
      }
      review._fence.recorded(review._key, review._epoch);
      review._finished = true;
      return StaffLeaveCategoryCreateOutcome.recorded;
    } catch (_) {
      return review._attempted
          ? StaffLeaveCategoryCreateOutcome.uncertain
          : StaffLeaveCategoryCreateOutcome.notSent;
    } finally {
      review._categoryCreateRequest = null;
      review._busy = false;
      review.forget();
    }
  }
}
