part of 'school_directory.dart';

typedef _LeaveReviewScope = (SchoolDirectory, SchoolMembership, int, int);
typedef _LeaveReviewKey = (String, String, int);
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
  const StaffLeaveDecisionReview._(this.entry);
  final StaffLeaveQueueEntry entry;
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
  final sent = <_LeaveReviewKey>{};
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

  Future<T> _leaveReviewWire<T>(
    SchoolMembership school,
    _LeaveReviewScope scope,
    String path,
    CancelToken cancel, {
    required int bound,
    required T Function(_StaffCategoryWire) decode,
    Map<String, Object>? query,
    Map<String, Object>? decision,
    void Function()? reserve,
  }) async {
    _requireLeaveReviewer(school, scope, cancel);
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    }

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
      live();
      final body = reply.data;
      if (body == null || !_wholeStaffLeaveReview(reply)) {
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
      final wire = _StaffCategoryWire(raw);
      final result = decode(wire);
      wire._end();
      live();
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
  ) async {
    _requireLeaveReviewer(school, scope, cancel);
    final memberships = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
    );
    _requireLeaveReviewer(school, scope, cancel);
    if (!memberships.any(
      (row) => row.id == school.id && row.canReviewStaffLeave,
    )) {
      throw _forbidden;
    }
    final allowed = await _leaveReviewWire(
      school,
      scope,
      '${_leaveReviewBase(school)}/capabilities',
      cancel,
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
  }

  Future<StaffLeaveReviewPage> openStaffLeaveReviewQueue(
    SchoolMembership school, {
    StaffLeaveReviewCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _leaveReviewScope(school);
    if (after != null && after._scope != scope) throw _forbidden;
    await _proveLeaveReviewer(school, scope, cancel);
    final rows = await _leaveReviewWire(
      school,
      scope,
      '${_leaveReviewBase(school)}/review',
      cancel,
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
    await _proveLeaveReviewer(school, scope, cancel);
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
  ) async {
    await _proveLeaveReviewer(school, row._scope, cancel);
    final current = await _leaveReviewWire(
      school,
      row._scope,
      _leaveReviewItemPath(school, row),
      cancel,
      bound: 3072,
      decode: (wire) => wire._leaveReviewerRow(row._scope),
    );
    if (!row._sameRequest(current)) throw _invalid;
    await _proveLeaveReviewer(school, row._scope, cancel);
    return current;
  }

  Future<OwnStaffLeaveState> readRecordedStaffLeaveState(
    SchoolMembership school,
    StaffLeaveQueueEntry selected, {
    required CancelToken cancel,
  }) async {
    final current = await _currentLeaveReviewRow(school, selected, cancel);
    if (current._revision < selected._revision ||
        (current._revision == selected._revision &&
            current.state != selected.state)) {
      throw _invalid;
    }
    return current.state;
  }

  _LeaveReviewKey _leaveDecisionKey(
    SchoolMembership school,
    StaffLeaveQueueEntry row,
  ) => (school.id, row._id, row._revision);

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
    final history = _staffLeaveDecisions[this];
    return history == null ||
        history.generation != _session.generation ||
        !history.sent.contains(_leaveDecisionKey(school, row));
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
    final current = await _currentLeaveReviewRow(school, row, cancel);
    if (!current._pending || current._revision != row._revision) {
      throw const StaffLeaveDecisionFailure(StaffLeaveDecisionIssue.stale);
    }
    return StaffLeaveDecisionReview._(current);
  }

  Future<OwnStaffLeaveState> checkStaffLeaveDecision(
    SchoolMembership school,
    StaffLeaveDecisionReview review, {
    required CancelToken cancel,
  }) async {
    final row = review.entry;
    final current = await _currentLeaveReviewRow(school, row, cancel);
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
    final key = _leaveDecisionKey(school, row);
    await reviewStaffLeaveDecision(school, row, cancel: cancel);
    var handedOff = false;
    try {
      final receipt = await _leaveReviewWire(
        school,
        row._scope,
        '${_leaveReviewItemPath(school, row)}/decision',
        cancel,
        bound: 3072,
        decision: {'decision': choice._wire, 'expectedRevision': row._revision},
        reserve: () {
          var history = _staffLeaveDecisions[this];
          if (history == null || history.generation != _session.generation) {
            history = _StaffLeaveDecisionLedger(_session.generation);
            _staffLeaveDecisions[this] = history;
          }
          if (!history.sent.add(key)) {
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
          receipt.state != choice.state ||
          await checkStaffLeaveDecision(school, review, cancel: cancel) !=
              choice.state) {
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

bool _wholeStaffLeaveReview(Response<Object?> reply) {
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
      .toSet();
  const allowed = {
    'private',
    'no-store',
    'no-cache',
    'max-age=0',
    'must-revalidate',
  };
  return media.length == 1 &&
      media.single.split(';').first.trim().toLowerCase() ==
          Headers.jsonContentType &&
      cache.contains('no-store') &&
      cache.every(allowed.contains);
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
