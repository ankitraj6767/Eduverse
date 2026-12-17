part of 'school_directory.dart';

typedef _LeaveScope = (Object authority, String school, int account, int epoch);

class StaffLeaveAccess {
  const StaffLeaveAccess._(this._scope, this.schoolToday);
  final _LeaveScope _scope;
  final DateTime schoolToday;
}

class StaffLeaveReference {
  const StaffLeaveReference._(this._id);
  final String _id;

  static StaffLeaveReference? tryParse(String value) {
    final canonical = value.trim().toLowerCase();
    return canonical.length == 36 && _uuid.stringMatch(canonical) == canonical
        ? StaffLeaveReference._(canonical)
        : null;
  }
}

enum _LeaveList { categories, requests }

class StaffLeaveCursor {
  const StaffLeaveCursor._(this._scope, this._list, this._last);
  final _LeaveScope _scope;
  final _LeaveList _list;
  final String _last;
}

class StaffLeavePage<T> {
  const StaffLeavePage._(this.rows, this.next);
  final List<T> rows;
  final StaffLeaveCursor? next;
}

class StaffLeaveCategory {
  const StaffLeaveCategory._(
    this._scope,
    this._key,
    this._before,
    this.code,
    this.label,
  );
  final _LeaveScope _scope;
  final String _key;
  final StaffLeaveCursor? _before;
  final String code;
  final String label;
}

DateTime? _parseLeaveDay(Object? value) {
  if (value is! String || value.length != 10) return null;
  final parts = _calendarDate.firstMatch(value);
  if (parts == null) return null;
  final y = int.parse(parts[1]!);
  final m = int.parse(parts[2]!);
  final d = int.parse(parts[3]!);
  final date = DateTime.utc(y, m, d);
  return y >= 1 && date.year == y && date.month == m && date.day == d
      ? date
      : null;
}

bool _validLeaveWindow(DateTime start, DateTime end) {
  final days = end.difference(start).inDays;
  return days >= 0 && days <= 29;
}

final _leaveControl = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\u202a-\u202e\u2066-\u2069]',
);
final _leaveCode = RegExp(r'^[A-Z0-9][A-Z0-9_-]{0,31}$');

String _leaveLabel(Map<String, Object?> row, String field) {
  final label = row[field];
  if (label is! String ||
      label.trim().isEmpty ||
      label.length > 120 ||
      _leaveControl.hasMatch(label)) {
    throw _invalid;
  }
  return label;
}

enum OwnStaffLeaveState {
  pending('Pending'),
  approved('Approved'),
  rejected('Rejected'),
  withdrawn('Withdrawn');

  const OwnStaffLeaveState(this.label);
  final String label;
}

class OwnStaffLeave {
  const OwnStaffLeave._(
    this._scope,
    this._requestId,
    this._category,
    this.categoryLabel,
    this.startsOn,
    this.endsOn,
    this.state,
    this._revision,
  );
  final _LeaveScope _scope;
  final String _requestId;
  final String _category;
  final String categoryLabel;
  final DateTime startsOn;
  final DateTime endsOn;
  final OwnStaffLeaveState state;
  final int _revision;

  bool get canWithdraw =>
      state == OwnStaffLeaveState.pending && _revision <= 9007199254740990;

  bool _sameRequest(OwnStaffLeave other) =>
      _requestId == other._requestId &&
      _category == other._category &&
      categoryLabel == other.categoryLabel &&
      startsOn == other.startsOn &&
      endsOn == other.endsOn;

  static OwnStaffLeave _parse(_LeaveScope scope, Map<String, Object?> row) {
    final start = _parseLeaveDay(row['startsOn']);
    final end = _parseLeaveDay(row['endsOn']);
    final state = switch (row['state']) {
      'PENDING' => OwnStaffLeaveState.pending,
      'APPROVED' => OwnStaffLeaveState.approved,
      'REJECTED' => OwnStaffLeaveState.rejected,
      'WITHDRAWN' => OwnStaffLeaveState.withdrawn,
      _ => throw _invalid,
    };
    final revision = row['revision'];
    if (start == null ||
        end == null ||
        !_validLeaveWindow(start, end) ||
        revision is! int ||
        revision < 0 ||
        revision > 9007199254740991) {
      throw _invalid;
    }
    return OwnStaffLeave._(
      scope,
      _id(row),
      _id(row, 'categoryId'),
      _leaveLabel(row, 'categoryLabel'),
      start,
      end,
      state,
      revision,
    );
  }
}

class ReviewedStaffLeave {
  const ReviewedStaffLeave._(
    this.category,
    this._from,
    this._to,
    this._operation,
  );
  final StaffLeaveCategory category;
  final String _from;
  final String _to;
  final String _operation;
  DateTime get startsOn => _parseLeaveDay(_from)!;
  DateTime get endsOn => _parseLeaveDay(_to)!;

  static ReviewedStaffLeave? review(
    StaffLeaveAccess access,
    StaffLeaveCategory category,
    String from,
    String to,
  ) {
    final start = _parseLeaveDay(from);
    final end = _parseLeaveDay(to);
    if (category._scope != access._scope ||
        start == null ||
        end == null ||
        start.isBefore(access.schoolToday) ||
        !_validLeaveWindow(start, end)) {
      return null;
    }
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return ReviewedStaffLeave._(
      category,
      from,
      to,
      '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}',
    );
  }
}

enum StaffLeaveWriteIssue { denied, signedOut, stale, notSent, unconfirmed }

class StaffLeaveWriteFailure implements Exception {
  const StaffLeaveWriteFailure(this.issue);
  final StaffLeaveWriteIssue issue;
}

extension OwnStaffLeaveDirectory on SchoolDirectory {
  _LeaveScope _leaveScope(SchoolMembership school) => (
    _staffLeaveAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  String _leaveEndpoint(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/my-staff-leave';

  // A private capability or exact own outcome must have a complete GET response.
  Future<T> _readCompleteLeaveObject<T>(
    String path, {
    CancelToken? cancel,
    required T Function(Map<String, Object?>) parse,
    bool exactPrivate = false,
  }) => _read(
    path,
    cancel: cancel,
    retryUnauthorized: !exactPrivate,
    requireCompleteResponse: true,
    requireJsonMediaType: exactPrivate,
    requirePrivateNoStore: exactPrivate,
    parse: (data) {
      if (data is! Map<String, Object?>) throw _invalid;
      return parse(data);
    },
  );

  Future<StaffLeaveAccess> staffLeaveAccess(
    SchoolMembership school, {
    CancelToken? cancel,
  }) => _staffLeaveAccess(school, cancel);

  Future<StaffLeaveAccess> _staffLeaveAccess(
    SchoolMembership school,
    CancelToken? cancel, {
    bool exactPrivate = false,
  }) async {
    final scope = _leaveScope(school);
    if (!school.canRequestStaffLeave) throw _forbidden;
    final (allowed, today) = await _readCompleteLeaveObject(
      '/api/v1/schools/${school.id}/staff-leave/capabilities',
      cancel: cancel,
      exactPrivate: exactPrivate,
      parse: (row) {
        final canRequest = row['canRequest'];
        final today = _parseLeaveDay(row['schoolToday']);
        if (canRequest is! bool ||
            row['canReview'] is! bool ||
            row['canConfigure'] is! bool ||
            today == null) {
          throw _invalid;
        }
        return (canRequest, today);
      },
    );
    if (!allowed || scope != _leaveScope(school)) throw _forbidden;
    return StaffLeaveAccess._(scope, today);
  }

  Future<StaffLeaveAccess> _recheckLeave(
    SchoolMembership school,
    _LeaveScope scope,
    CancelToken? cancel, {
    bool exactPrivate = false,
  }) async {
    final fresh = await _staffLeaveAccess(
      school,
      cancel,
      exactPrivate: exactPrivate,
    );
    if (fresh._scope != scope || scope != _leaveScope(school)) throw _forbidden;
    return fresh;
  }

  Future<StaffLeavePage<T>> _leavePage<T>(
    SchoolMembership school,
    StaffLeaveAccess access,
    _LeaveList list,
    StaffLeaveCursor? after,
    CancelToken? cancel,
    T Function(_LeaveScope, Map<String, Object?>) parse,
    String Function(T) id,
  ) async {
    final scope = _leaveScope(school);
    if (access._scope != scope ||
        (after != null && (after._scope != scope || after._list != list))) {
      throw _forbidden;
    }
    await _recheckLeave(school, scope, cancel);
    final rows = await _get(
      '${_leaveEndpoint(school)}/${list.name}',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      cancel: cancel,
      parse: (row) => parse(scope, row),
    );
    if (scope != _leaveScope(school)) throw _forbidden;
    if (rows.length > SchoolDirectory.pageSize) throw _invalid;
    var last = after?._last;
    for (final row in rows) {
      final next = id(row);
      if (last != null && next.compareTo(last) <= 0) throw _invalid;
      last = next;
    }
    return StaffLeavePage._(
      List.unmodifiable(rows),
      rows.length == SchoolDirectory.pageSize
          ? StaffLeaveCursor._(scope, list, id(rows.last))
          : null,
    );
  }

  Future<StaffLeavePage<StaffLeaveCategory>> staffLeaveCategories(
    SchoolMembership school,
    StaffLeaveAccess access, {
    StaffLeaveCursor? after,
    CancelToken? cancel,
  }) => _leavePage(school, access, _LeaveList.categories, after, cancel, (
    scope,
    row,
  ) {
    final code = _field(row, 'code', 32);
    if (_leaveCode.stringMatch(code) != code) throw _invalid;
    return StaffLeaveCategory._(
      scope,
      _id(row),
      after,
      code,
      _leaveLabel(row, 'label'),
    );
  }, (row) => row._key);

  Future<StaffLeavePage<OwnStaffLeave>> ownStaffLeaveRequests(
    SchoolMembership school,
    StaffLeaveAccess access, {
    StaffLeaveCursor? after,
    CancelToken? cancel,
  }) => _leavePage(
    school,
    access,
    _LeaveList.requests,
    after,
    cancel,
    OwnStaffLeave._parse,
    (row) => row._requestId,
  );

  Future<OwnStaffLeave> ownStaffLeave(
    SchoolMembership school,
    StaffLeaveAccess access,
    OwnStaffLeave selected, {
    CancelToken? cancel,
  }) async {
    final scope = _leaveScope(school);
    if (access._scope != scope || selected._scope != scope) throw _forbidden;
    await _recheckLeave(school, scope, cancel, exactPrivate: true);
    final row = await _readCompleteLeaveObject(
      '${_leaveEndpoint(school)}/requests/${selected._requestId}',
      cancel: cancel,
      exactPrivate: true,
      parse: (row) => OwnStaffLeave._parse(scope, row),
    );
    if (scope != _leaveScope(school) || !row._sameRequest(selected)) {
      throw _forbidden;
    }
    // The native state and revision move together. Do not replace a retained
    // outcome with an older or contradictory response.
    if (row._revision < selected._revision ||
        (row._revision == selected._revision && row.state != selected.state)) {
      throw _invalid;
    }
    // A GET can finish after leave access was removed. Publish only after a
    // fresh read-only capability check, also during withdrawal recovery.
    await _recheckLeave(school, scope, cancel, exactPrivate: true);
    return row;
  }

  Future<OwnStaffLeave> knownOwnStaffLeave(
    SchoolMembership school,
    StaffLeaveAccess access,
    StaffLeaveReference reference, {
    CancelToken? cancel,
  }) async {
    final scope = _leaveScope(school);
    if (access._scope != scope) throw _forbidden;
    await _recheckLeave(school, scope, cancel, exactPrivate: true);
    final row = await _readCompleteLeaveObject(
      '${_leaveEndpoint(school)}/requests/${reference._id}',
      cancel: cancel,
      exactPrivate: true,
      parse: (row) => OwnStaffLeave._parse(scope, row),
    );
    if (scope != _leaveScope(school) || row._requestId != reference._id) {
      throw _forbidden;
    }
    // Do not reveal a result if the grant was lost while its read was in flight.
    await _recheckLeave(school, scope, cancel, exactPrivate: true);
    return row;
  }

  Future<OwnStaffLeave> submitReviewedStaffLeave(
    SchoolMembership school,
    StaffLeaveAccess access,
    ReviewedStaffLeave review, {
    required CancelToken cancel,
  }) async {
    final scope = _leaveScope(school);
    if (access._scope != scope || review.category._scope != scope) {
      throw const StaffLeaveWriteFailure(StaffLeaveWriteIssue.denied);
    }
    return _writeStaffLeave(
      school,
      scope,
      cancel,
      preflight: () async {
        final fresh = await _recheckLeave(school, scope, cancel);
        if (review.startsOn.isBefore(fresh.schoolToday)) {
          throw const StaffLeaveWriteFailure(StaffLeaveWriteIssue.stale);
        }
        final available = await staffLeaveCategories(
          school,
          access,
          after: review.category._before,
          cancel: cancel,
        );
        if (!available.rows.any(
          (row) =>
              row._key == review.category._key &&
              row.code == review.category.code &&
              row.label == review.category.label,
        )) {
          throw const StaffLeaveWriteFailure(StaffLeaveWriteIssue.stale);
        }
      },
      path: '${_leaveEndpoint(school)}/requests',
      method: 'POST',
      payload: {
        'categoryId': review.category._key,
        'startsOn': review._from,
        'endsOn': review._to,
        'operationId': review._operation,
      },
      validate: (row, code) =>
          row._category == review.category._key &&
          row.startsOn == review.startsOn &&
          row.endsOn == review.endsOn &&
          row.categoryLabel == review.category.label &&
          (code == 200 ||
              (row.state == OwnStaffLeaveState.pending && row._revision == 0)),
    );
  }

  Future<OwnStaffLeave> withdrawReviewedStaffLeave(
    SchoolMembership school,
    StaffLeaveAccess access,
    OwnStaffLeave review, {
    required CancelToken cancel,
  }) async {
    final scope = _leaveScope(school);
    if (access._scope != scope ||
        review._scope != scope ||
        !review.canWithdraw) {
      throw const StaffLeaveWriteFailure(StaffLeaveWriteIssue.denied);
    }
    return _writeStaffLeave(
      school,
      scope,
      cancel,
      preflight: () async {
        final fresh = await ownStaffLeave(
          school,
          access,
          review,
          cancel: cancel,
        );
        if (!fresh.canWithdraw || fresh._revision != review._revision) {
          throw const StaffLeaveWriteFailure(StaffLeaveWriteIssue.stale);
        }
      },
      path:
          '${_leaveEndpoint(school)}/requests/${review._requestId}/withdrawal',
      method: 'PUT',
      payload: {'expectedRevision': review._revision},
      validate: (row, _) =>
          row._sameRequest(review) &&
          row.state == OwnStaffLeaveState.withdrawn &&
          row._revision == review._revision + 1,
    );
  }

  Future<OwnStaffLeave> _writeStaffLeave(
    SchoolMembership school,
    _LeaveScope scope,
    CancelToken cancel, {
    required Future<void> Function() preflight,
    required String path,
    required String method,
    required Map<String, Object?> payload,
    required bool Function(OwnStaffLeave, int?) validate,
  }) async {
    const signedOut = StaffLeaveWriteFailure(StaffLeaveWriteIssue.signedOut);
    const denied = StaffLeaveWriteFailure(StaffLeaveWriteIssue.denied);
    const notSent = StaffLeaveWriteFailure(StaffLeaveWriteIssue.notSent);
    const unconfirmed = StaffLeaveWriteFailure(
      StaffLeaveWriteIssue.unconfirmed,
    );
    final AccessLease lease;
    try {
      if (cancel.isCancelled) throw signedOut;
      await preflight();
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw signedOut;
    } on DirectoryFailure catch (error) {
      throw switch (error.kind) {
        DirectoryFailureKind.forbidden => denied,
        DirectoryFailureKind.signInRequired => signedOut,
        _ => notSent,
      };
    } on StaffLeaveWriteFailure {
      rethrow;
    } catch (_) {
      throw notSent;
    }
    bool current() =>
        !cancel.isCancelled &&
        _session.isCurrent(lease) &&
        scope == _leaveScope(school);
    if (!current()) throw signedOut;
    try {
      final response = await _dio.request<Object?>(
        path,
        data: payload,
        cancelToken: cancel,
        options: Options(
          method: method,
          contentType: Headers.jsonContentType,
          followRedirects: false,
          validateStatus: (code) =>
              code == 200 || (method == 'POST' && code == 201),
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      if (!current()) throw signedOut;
      if (response.headers.map.keys.any(
        (header) => header.toLowerCase() == 'content-range',
      )) {
        throw unconfirmed;
      }
      final body = response.data;
      if (body is! Map<String, Object?>) throw unconfirmed;
      final row = OwnStaffLeave._parse(scope, body);
      if (!validate(row, response.statusCode)) throw unconfirmed;
      return row;
    } on DioException catch (error) {
      if (!current()) throw signedOut;
      throw switch (error.response?.statusCode) {
        401 => signedOut,
        403 => denied,
        400 ||
        404 ||
        409 => const StaffLeaveWriteFailure(StaffLeaveWriteIssue.stale),
        _ => unconfirmed,
      };
    } on StaffLeaveWriteFailure {
      rethrow;
    } catch (_) {
      if (!current()) throw signedOut;
      throw unconfirmed;
    }
  }
}
