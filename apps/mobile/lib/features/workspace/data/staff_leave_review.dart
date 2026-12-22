part of 'school_directory.dart';

typedef _LeaveReviewScope = (SchoolDirectory, SchoolMembership, int, int);
const _leaveReviewLimit = 12;
const _leaveReviewMax = 9007199254740991;

extension StaffLeaveReviewGrant on SchoolMembership {
  bool get canReviewStaffLeave => permissions.contains('leave.review');
}

final class StaffLeaveQueueEntry {
  const StaffLeaveQueueEntry._(
    this._scope,
    this._id,
    this._category,
    this.category,
    this.staffLabel,
    this.startsOn,
    this.endsOn,
    this.state,
    this._revision,
  );
  final _LeaveReviewScope _scope;
  final String _id, _category;
  final String category, staffLabel;
  final DateTime startsOn, endsOn;
  final OwnStaffLeaveState state;
  final int _revision;

  bool _sameRequest(StaffLeaveQueueEntry row) =>
      row._scope == _scope &&
      row._id == _id &&
      row._category == _category &&
      row.category == category &&
      row.staffLabel == staffLabel &&
      row.startsOn == startsOn &&
      row.endsOn == endsOn;

  bool get _pending => state == OwnStaffLeaveState.pending;
}

final class StaffLeaveReviewCursor {
  const StaffLeaveReviewCursor._(this._scope, this._after);
  final _LeaveReviewScope _scope;
  final String _after;
}

final class StaffLeaveReviewPage {
  const StaffLeaveReviewPage._(this.rows, this.next);
  final List<StaffLeaveQueueEntry> rows;
  final StaffLeaveReviewCursor? next;
}

final class StaffLeaveDecisionReview {
  const StaffLeaveDecisionReview._(this.entry, this._bearerBinding);
  final StaffLeaveQueueEntry entry;
  final String _bearerBinding;
}

enum StaffLeaveChoice {
  approve('APPROVE', OwnStaffLeaveState.approved),
  reject('REJECT', OwnStaffLeaveState.rejected);

  const StaffLeaveChoice(this._wire, this.state);
  final String _wire;
  final OwnStaffLeaveState state;
}

enum StaffLeaveDecisionIssue { stale, alreadyAttempted, unconfirmed }

final class StaffLeaveDecisionFailure implements Exception {
  const StaffLeaveDecisionFailure(this.issue);
  final StaffLeaveDecisionIssue issue;
}

final class _StaffLeaveDecisionLedger {
  _StaffLeaveDecisionLedger(this.generation);
  final int generation;
  final sent = <int>{};
  final salt = Random.secure().nextInt(1 << 30);
  int key(String school, String id) => Object.hash(salt, school, id);
  bool offer(int key) => sent.length < 256 && !sent.contains(key);
  bool reserve(int key) => offer(key) && sent.add(key);
}

final _staffLeaveDecisions = Expando<_StaffLeaveDecisionLedger>();

extension StaffLeaveReviewDirectory on SchoolDirectory {
  _LeaveReviewScope _leaveReviewScope(SchoolMembership school) =>
      (this, school, _session.generation, _session.protectedReadEpoch);

  void _requireLeaveReviewer(
    SchoolMembership school,
    _LeaveReviewScope scope,
    CancelToken cancel,
  ) {
    if (!school.canReviewStaffLeave || scope != _leaveReviewScope(school)) {
      throw _forbidden;
    }
    if (cancel.isCancelled ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended) {
      throw _signedOut;
    }
  }

  String _leaveReviewBase(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/staff-leave';

  Future<AccessLease> _leaveReviewerLease(SchoolMembership school,
      _LeaveReviewScope scope, CancelToken cancel) async {
    _requireLeaveReviewer(school, scope, cancel);
    final lease = await _leaveAccessLease();
    await _sameLeaveReviewerLease(school, scope, cancel, lease);
    return lease;
  }

  Future<AccessLease> _leaveAccessLease() async {
    try {
      return await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    }
  }

  Future<void> _sameLeaveReviewerLease(SchoolMembership school,
      _LeaveReviewScope scope, CancelToken cancel, AccessLease lease) async {
    _requireLeaveReviewer(school, scope, cancel);
    if (!_session.isCurrent(lease) || (await _leaveAccessLease()).token != lease.token) {
      throw _signedOut;
    }
    _requireLeaveReviewer(school, scope, cancel);
    if (!_session.isCurrent(lease)) throw _signedOut;
  }

  String _leaveBearerBinding(AccessLease lease) => sha256.convert(utf8.encode(lease.token)).toString();

  Future<T> _leaveReviewWire<T>(
    SchoolMembership school,
    _LeaveReviewScope scope,
    String path,
    CancelToken cancel, {
    required AccessLease lease,
    required int bound,
    required T Function(_StaffCategoryWire) decode,
    Map<String, Object>? query,
    Map<String, Object>? decision,
    void Function()? reserve,
  }) async {
    await _sameLeaveReviewerLease(school, scope, cancel, lease);

    void live() {
      _requireLeaveReviewer(school, scope, cancel);
      if (!_session.isCurrent(lease)) throw _signedOut;
    }

    live();
    final options = Options(
      followRedirects: false,
      responseType: ResponseType.stream,
      receiveDataWhenStatusError: false,
      validateStatus: (status) => status == 200,
      contentType: decision == null ? null : Headers.jsonContentType,
      headers: {
        'Authorization': 'Bearer ${lease.token}',
        'Accept': 'application/json',
        'Cache-Control': 'no-store',
      },
    );
    reserve?.call();
    try {
      final reply = decision == null
          ? await _dio.get<ResponseBody>(
              path,
              queryParameters: query,
              options: options,
              cancelToken: cancel,
            )
          : await _dio.put<ResponseBody>(
              path,
              data: decision,
              options: options,
              cancelToken: cancel,
            );
      await _sameLeaveReviewerLease(school, scope, cancel, lease);
      final body = reply.data;
      if (body == null || !_wholeStaffLeaveReview(reply, bound)) {
        if (body != null) await body.stream.listen((_) {}).cancel();
        throw _invalid;
      }
      final raw = await readBoundedUtf8Body(
        body.stream,
        maxBytes: bound,
        ensureCurrent: live,
        abort: () {
          if (!cancel.isCancelled) cancel.cancel();
        },
      );
      final length = reply.headers.value('content-length');
      final encoding = reply.headers.value('content-encoding')?.trim().toLowerCase();
      if ((encoding == null || encoding == 'identity') && length != null &&
          int.parse(length.trim()) != utf8.encode(raw).length) {
        throw _invalid;
      }
      final wire = _StaffCategoryWire(raw);
      final result = decode(wire);
      wire._end();
      await _sameLeaveReviewerLease(school, scope, cancel, lease);
      return result;
    } on DioException catch (error) {
      live();
      throw switch (error.response?.statusCode) {
        401 => _signedOut,
        403 || 404 => _forbidden,
        _ => _unavailable,
      };
    } on FormatException {
      throw _invalid;
    }
  }

  Future<void> _proveLeaveReviewer(
    SchoolMembership school,
    _LeaveReviewScope scope,
    CancelToken cancel,
    AccessLease lease,
  ) async {
    await _sameLeaveReviewerLease(school, scope, cancel, lease);
    final memberships = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    );
    await _sameLeaveReviewerLease(school, scope, cancel, lease);
    final exact = memberships.where((row) => row.id == school.id);
    if (memberships.map((row) => row.id).toSet().length != memberships.length ||
        exact.length != 1 || !exact.single.canReviewStaffLeave) {
      throw _forbidden;
    }
    final allowed = await _leaveReviewWire(
      school,
      scope,
      '${_leaveReviewBase(school)}/capabilities',
      cancel,
      lease: lease,
      bound: 1024,
      decode: (wire) {
        final fields = wire._object(
          4,
          (key) => switch (key) {
            'canRequest' || 'canReview' || 'canConfigure' => wire._boolean(),
            'schoolToday' => wire._string(),
            _ => throw _invalid,
          },
        );
        if (_parseLeaveDay(fields['schoolToday']) == null) throw _invalid;
        return fields['canReview'] == true;
      },
    );
    if (!allowed) throw _forbidden;
    await _sameLeaveReviewerLease(school, scope, cancel, lease);
  }

  Future<StaffLeaveReviewPage> openStaffLeaveReviewQueue(
    SchoolMembership school, {
    StaffLeaveReviewCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _leaveReviewScope(school);
    if (after != null && after._scope != scope) throw _forbidden;
    final lease = await _leaveReviewerLease(school, scope, cancel);
    await _proveLeaveReviewer(school, scope, cancel, lease);
    final rows = await _leaveReviewWire(
      school,
      scope,
      '${_leaveReviewBase(school)}/review',
      cancel,
      lease: lease,
      bound: 24 * 1024,
      query: {
        'limit': _leaveReviewLimit,
        if (after != null) 'after': after._after,
      },
      decode: (wire) {
        var id = after?._after;
        final page = <StaffLeaveQueueEntry>[];
        wire._require(0x5b);
        if (!wire._take(0x5d)) {
          do {
            if (page.length == _leaveReviewLimit) throw _invalid;
            final row = wire._leaveReviewerRow(scope);
            if (!row._pending || (id != null && row._id.compareTo(id) <= 0)) {
              throw _invalid;
            }
            page.add(row);
            id = row._id;
          } while (wire._take(0x2c));
          wire._require(0x5d);
        }
        return page;
      },
    );
    await _proveLeaveReviewer(school, scope, cancel, lease);
    return StaffLeaveReviewPage._(
      List.unmodifiable(rows),
      rows.length == _leaveReviewLimit
          ? StaffLeaveReviewCursor._(scope, rows.last._id)
          : null,
    );
  }

  String _leaveReviewItemPath(
    SchoolMembership school,
    StaffLeaveQueueEntry row,
  ) => '${_leaveReviewBase(school)}/review/${row._id}';

  Future<StaffLeaveQueueEntry> _currentLeaveReviewRow(
    SchoolMembership school,
    StaffLeaveQueueEntry row,
    CancelToken cancel,
    AccessLease lease,
  ) async {
    await _proveLeaveReviewer(school, row._scope, cancel, lease);
    final current = await _leaveReviewWire(
      school,
      row._scope,
      _leaveReviewItemPath(school, row),
      cancel,
      lease: lease,
      bound: 3072,
      decode: (wire) => wire._leaveReviewerRow(row._scope),
    );
    if (!row._sameRequest(current)) throw _invalid;
    await _proveLeaveReviewer(school, row._scope, cancel, lease);
    return current;
  }

  Future<OwnStaffLeaveState> readRecordedStaffLeaveState(
    SchoolMembership school,
    StaffLeaveQueueEntry selected, {
    required CancelToken cancel,
  }) async {
    final lease = await _leaveReviewerLease(school, selected._scope, cancel);
    final current = await _currentLeaveReviewRow(school, selected, cancel, lease);
    if (current._revision < selected._revision ||
        (current._revision == selected._revision &&
            current.state != selected.state)) {
      throw _invalid;
    }
    return current.state;
  }

  _StaffLeaveDecisionLedger _leaveDecisionLedger() {
    var history = _staffLeaveDecisions[this];
    if (history == null || history.generation != _session.generation) {
      history = _StaffLeaveDecisionLedger(_session.generation);
      _staffLeaveDecisions[this] = history;
    }
    return history;
  }

  bool canOfferStaffLeaveDecision(
    SchoolMembership school,
    StaffLeaveQueueEntry row,
  ) {
    if (!school.canReviewStaffLeave ||
        row._scope != _leaveReviewScope(school) ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        !row._pending ||
        row._revision >= _leaveReviewMax) {
      return false;
    }
    final history = _leaveDecisionLedger();
    return history.offer(history.key(school.id, row._id));
  }

  Future<StaffLeaveDecisionReview> reviewStaffLeaveDecision(
    SchoolMembership school,
    StaffLeaveQueueEntry row, {
    required CancelToken cancel,
  }) async {
    _requireLeaveReviewer(school, row._scope, cancel);
    if (!row._pending || row._revision >= _leaveReviewMax) {
      throw const StaffLeaveDecisionFailure(StaffLeaveDecisionIssue.stale);
    }
    if (!canOfferStaffLeaveDecision(school, row)) {
      throw const StaffLeaveDecisionFailure(
        StaffLeaveDecisionIssue.alreadyAttempted,
      );
    }
    final lease = await _leaveReviewerLease(school, row._scope, cancel);
    final current = await _currentLeaveReviewRow(school, row, cancel, lease);
    if (!current._pending || current._revision != row._revision) {
      throw const StaffLeaveDecisionFailure(StaffLeaveDecisionIssue.stale);
    }
    return StaffLeaveDecisionReview._(current, _leaveBearerBinding(lease));
  }

  Future<OwnStaffLeaveState> checkStaffLeaveDecision(
    SchoolMembership school,
    StaffLeaveDecisionReview review, {
    required CancelToken cancel,
  }) async {
    final row = review.entry;
    final lease = await _leaveReviewerLease(school, row._scope, cancel);
    if (_leaveBearerBinding(lease) != review._bearerBinding) throw _signedOut;
    final current = await _currentLeaveReviewRow(school, row, cancel, lease);
    if ((current._pending && current._revision != row._revision) ||
        (!current._pending && current._revision != row._revision + 1)) {
      throw _invalid;
    }
    return current.state;
  }

  Future<OwnStaffLeaveState> decideReviewedStaffLeave(
    SchoolMembership school,
    StaffLeaveDecisionReview review,
    StaffLeaveChoice choice, {
    required CancelToken cancel,
  }) async {
    final row = review.entry;
    final lease = await _leaveReviewerLease(school, row._scope, cancel);
    if (_leaveBearerBinding(lease) != review._bearerBinding) throw _signedOut;
    final history = _leaveDecisionLedger();
    final key = history.key(school.id, row._id);
    if (!history.offer(key)) {
      throw const StaffLeaveDecisionFailure(StaffLeaveDecisionIssue.alreadyAttempted);
    }
    final fresh = await _currentLeaveReviewRow(school, row, cancel, lease);
    if (!fresh._pending || fresh._revision != row._revision || !row._pending ||
        row._revision >= _leaveReviewMax) {
      throw const StaffLeaveDecisionFailure(StaffLeaveDecisionIssue.stale);
    }
    var handedOff = false;
    try {
      final receipt = await _leaveReviewWire(
        school,
        row._scope,
        '${_leaveReviewItemPath(school, row)}/decision',
        cancel,
        lease: lease,
        bound: 3072,
        decision: {'decision': choice._wire, 'expectedRevision': row._revision},
        reserve: () {
          if (!identical(history, _leaveDecisionLedger()) || !history.reserve(key)) {
            throw const StaffLeaveDecisionFailure(
              StaffLeaveDecisionIssue.alreadyAttempted,
            );
          }
          handedOff = true;
        },
        decode: (wire) => wire._leaveReviewerRow(row._scope),
      );
      if (!row._sameRequest(receipt) ||
          receipt._revision != row._revision + 1 ||
          receipt.state != choice.state) {
        throw _invalid;
      }
      final observed = await _currentLeaveReviewRow(school, row, cancel, lease);
      if (observed.state != choice.state || observed._revision != receipt._revision) {
        throw _invalid;
      }
      return receipt.state;
    } catch (_) {
      if (handedOff) {
        throw const StaffLeaveDecisionFailure(
          StaffLeaveDecisionIssue.unconfirmed,
        );
      }
      rethrow;
    }
  }
}

bool _wholeStaffLeaveReview(Response<Object?> reply, int bound) {
  if (reply.statusCode != 200 ||
      reply.headers.map.keys.any(
        (key) => key.toLowerCase() == 'content-range',
      )) {
    return false;
  }
  Iterable<String> header(String name) => reply.headers.map.entries
      .where((row) => row.key.toLowerCase() == name)
      .expand((row) => row.value);
  final media = header('content-type').toList();
  final cache = header('cache-control')
      .expand((row) => row.split(','))
      .map((row) => row.trim().toLowerCase())
      .toList();
  final age = header('age').toList();
  final length = header('content-length').toList();
  final encoding = header('content-encoding').toList();
  const allowed = {
    'private',
    'no-store',
    'no-cache',
    'max-age=0',
    'must-revalidate',
  };
  return media.length == 1 &&
      RegExp(r'^application/json(?:\s*;\s*charset\s*=\s*utf-8)?$', caseSensitive: false)
          .stringMatch(media.single.trim()) == media.single.trim() &&
      cache.toSet().length == cache.length &&
      cache.contains('no-store') && cache.every(allowed.contains) &&
      age.length <= 1 && (age.isEmpty || age.single.trim() == '0') &&
      encoding.length <= 1 && (encoding.isEmpty ||
          ['identity', 'gzip'].contains(encoding.single.trim().toLowerCase())) &&
      length.length <= 1 && (length.isEmpty ||
          (RegExp(r'^(0|[1-9][0-9]{0,15})$').stringMatch(length.single.trim()) == length.single.trim() &&
              int.parse(length.single.trim()) <= bound));
}

extension _StaffLeaveReviewDecoder on _StaffCategoryWire {
  StaffLeaveQueueEntry _leaveReviewerRow(_LeaveReviewScope scope) {
    final row = _object(
      8,
      (key) => switch (key) {
        'id' ||
        'categoryId' ||
        'categoryLabel' ||
        'staffLabel' ||
        'startsOn' ||
        'endsOn' ||
        'state' => _string(),
        'revision' => _revision(),
        _ => throw _invalid,
      },
    );
    final original = OwnStaffLeave._parse(_leaveScopeFromReview(scope), row);
    return StaffLeaveQueueEntry._(
      scope,
      original._requestId,
      original._category,
      original.categoryLabel,
      _leaveLabel(row, 'staffLabel'),
      original.startsOn,
      original.endsOn,
      original.state,
      original._revision,
    );
  }
}

_LeaveScope _leaveScopeFromReview(_LeaveReviewScope scope) =>
    (scope.$1._staffLeaveAuthority, scope.$2.id, scope.$3, scope.$4);
