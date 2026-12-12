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
