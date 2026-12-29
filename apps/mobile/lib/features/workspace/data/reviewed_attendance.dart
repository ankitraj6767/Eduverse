part of 'school_directory.dart';

typedef _ReviewedMark = (
  String studentId,
  AttendanceStatus? previous,
  AttendanceStatus status,
  int revision,
);

/// Affirmative server discovery tied to this live assigned class/day only.
class ReviewedAttendanceAccess {
  const ReviewedAttendanceAccess._(this._scope);
  final _BatchScope _scope;
}

/// Immutable contents of one explicit review; a transmission may claim it
/// once. There is deliberately no public serialization or retry operation.
class ReviewedAttendancePlan {
  ReviewedAttendancePlan._(
    this._access,
    this._cursor,
    this._requiresApproval,
    this._marks,
    this._operation,
  );
  final ReviewedAttendanceAccess _access;
  final AttendanceBatchCursor? _cursor;
  final bool _requiresApproval;
  final List<_ReviewedMark> _marks;
  final String _operation;
  bool _claimed = false;
  int get count => _marks.length;

  Map<String, Object> _body() => _reviewedProofBody(_operation, [
    for (final mark in _marks) (mark.$1, mark.$3, mark.$4),
  ]);
}

typedef _ReviewedVerificationMark = (String, AttendanceStatus, int);

Map<String, Object> _reviewedProofBody(
  String operation,
  List<_ReviewedVerificationMark> marks,
) => {
  'operationId': operation,
  'marks': [
    for (final mark in marks)
      {
        'studentId': mark.$1,
        'status': mark.$2.name.toUpperCase(),
        'expectedRevision': mark.$3,
      },
  ],
};

/// A read-only receipt request, not a write plan or a restorable entitlement.
/// Only an already claimed online attempt can mint it. It keeps no previous
/// mark, correction policy, claim flag or reference back to the write plan.
final class _ReviewedAttendanceReceiptProof {
  const _ReviewedAttendanceReceiptProof._(
    this._access,
    this._cursor,
    this._operation,
    this._marks,
  );

  factory _ReviewedAttendanceReceiptProof._fromClaimed(
    ReviewedAttendancePlan plan,
  ) {
    if (!plan._claimed) throw StateError('Unclaimed reviewed attendance');
    return _ReviewedAttendanceReceiptProof._(
      plan._access,
      plan._cursor,
      plan._operation,
      List.unmodifiable([
        for (final mark in plan._marks) (mark.$1, mark.$3, mark.$4),
      ]),
    );
  }

  final ReviewedAttendanceAccess _access;
  final AttendanceBatchCursor? _cursor;
  final String _operation;
  final List<_ReviewedVerificationMark> _marks;
  int get count => _marks.length;

  Map<String, Object> _body() => _reviewedProofBody(_operation, _marks);
}

/// Minted only for a claimed, unconfirmed send, not a locally edited draft.
/// No public serialization, restoration or dispatch API.
class PendingReviewedAttendance {
  const PendingReviewedAttendance._(this._proof);
  final _ReviewedAttendanceReceiptProof _proof;
}

class ReviewedAttendanceUnconfirmed implements Exception {
  const ReviewedAttendanceUnconfirmed._(this.pending);
  final PendingReviewedAttendance pending;
}

/// Historical confirmation, never a current mark or revision.
class ReviewedAttendanceReceipt {
  const ReviewedAttendanceReceipt._(
    this._access,
    this._page,
    this.appliedCount,
  );
  final ReviewedAttendanceAccess _access;
  final AttendanceBatchCursor? _page;
  final int appliedCount;
  bool get fromLaterRosterPage => _page != null;
}

String _newReviewedOperation() {
  final rng = Random.secure();
  final bytes = List.generate(16, (_) => rng.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

extension ReviewedAttendanceDirectory on SchoolDirectory {
  String _reviewedPath(
    SchoolMembership school,
    AssignedClass assigned,
    DateTime day,
  ) =>
      '${_assignedPath(school, assigned)}/attendance/${_schoolDatePath(day)}/batch/reviewed';

  Future<AssignedClass> _freshReviewedAssignment(
    SchoolMembership school,
    AssignedClass assigned,
    _BatchScope scope,
    CancelToken cancel,
  ) async {
    _assignedPath(school, assigned);
    if (!assigned.canMarkAttendance ||
        scope != _batchScope(school, assigned, scope.$7) ||
        _session.protectedReadsSuspended) {
      throw _forbidden;
    }
    final current = (await myClasses(school, cancel: cancel))
        .where(
          (row) =>
              row.yearId == assigned.yearId && row.classId == assigned.classId,
        )
        .firstOrNull;
    if (current == null ||
        !current.canMarkAttendance ||
        scope != _batchScope(school, assigned, scope.$7)) {
      throw _forbidden;
    }
    if (scope.$7.isBefore(current.startsOn) ||
        scope.$7.isAfter(current.endsOn)) {
      throw _invalidDate;
    }
    return current;
  }

  Future<ReviewedAttendanceAccess?> _reviewedCapability(
    SchoolMembership school,
    AssignedClass assigned,
    _BatchScope scope,
    CancelToken cancel,
  ) async {
    final access = await _read<ReviewedAttendanceAccess?>(
      '${_reviewedPath(school, assigned, scope.$7)}/capabilities',
      cancel: cancel,
      badRequest: _invalidDate,
      onNotFound: () => null,
      parse: (data) {
        if (data is! Map<String, Object?> ||
            data.length != 1 ||
            data['enabled'] != true) {
          throw _invalid;
        }
        return ReviewedAttendanceAccess._(scope);
      },
    );
    if (scope != _batchScope(school, assigned, scope.$7)) throw _forbidden;
    return access;
  }

  Future<ReviewedAttendanceAccess?> reviewedAttendanceAccess(
    SchoolMembership school,
    AssignedClass assigned,
    DateTime date, {
    required CancelToken cancel,
  }) async {
    final scope = _batchScope(school, assigned, date);
    final fresh = await _freshReviewedAssignment(
      school,
      assigned,
      scope,
      cancel,
    );
    final access = await _reviewedCapability(school, fresh, scope, cancel);
    if (access == null) return null;
    // Receipt support alone does not mean this particular day is open.
    // Reuse the exact read-only day policy without fetching another roster.
    final config = await _assignedAttendanceBatchConfig(
      _assignedPath(school, fresh),
      scope.$7,
      cancel,
    );
    if (scope != _batchScope(school, assigned, date) ||
        _session.protectedReadsSuspended ||
        cancel.isCancelled) {
      throw _forbidden;
    }
    return config.closed ? null : access;
  }

  Future<AttendanceBatchSheet> reviewedAttendanceSheet(
    SchoolMembership school,
    AssignedClass assigned,
    ReviewedAttendanceAccess access,
    DateTime date, {
    AttendanceBatchCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = access._scope;
    if (scope != _batchScope(school, assigned, date)) throw _forbidden;
    final current = await _freshReviewedAssignment(
      school,
      assigned,
      scope,
      cancel,
    );
    if (await _reviewedCapability(school, current, scope, cancel) == null) {
      throw _forbidden;
    }
    return assignedAttendanceBatchSheet(
      school,
      current,
      date,
      after: after,
      cancel: cancel,
    );
  }

  ReviewedAttendancePlan? sealReviewedAttendance(
    SchoolMembership school,
    AssignedClass assigned,
    ReviewedAttendanceAccess access,
    AttendanceBatchSheet sheet,
    Map<AttendanceBatchLearner, AttendanceStatus> choices,
  ) {
    final scope = access._scope;
    _assignedPath(school, assigned);
    if (_session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        !assigned.canMarkAttendance ||
        scope != _batchScope(school, assigned, scope.$7) ||
        sheet._scope != scope ||
        choices.isEmpty ||
        choices.length > SchoolDirectory.pageSize ||
        choices.entries.any(
          (row) => !sheet.canEdit(row.key) || row.key.status == row.value,
        )) {
      return null;
    }
    final frozen = <_ReviewedMark>[
      for (final row in choices.entries)
        (
          row.key._entry.studentId,
          row.key.status,
          row.value,
          row.key._entry._recordedRevision ?? 0,
        ),
    ];
    if (frozen.map((mark) => mark.$1).toSet().length != frozen.length) {
      return null;
    }
    return ReviewedAttendancePlan._(
      access,
      sheet._page,
      sheet.requiresApprovalForExisting,
      List.unmodifiable(frozen),
      _newReviewedOperation(),
    );
  }

  Future<ReviewedAttendanceReceipt> sendReviewedAttendance(
    SchoolMembership school,
    AssignedClass assigned,
    ReviewedAttendancePlan plan, {
    required CancelToken cancel,
    void Function()? onDispatch,
  }) async {
    final scope = plan._access._scope;
    if (plan._claimed || scope != _batchScope(school, assigned, scope.$7)) {
      throw const AttendanceBatchFailure(AttendanceBatchIssue.invalidDraft);
    }
    // Claim synchronously, including while performing the reproof.
    plan._claimed = true;
    final AccessLease lease;
    final AttendanceBatchSheet latest;
    try {
      latest = await reviewedAttendanceSheet(
        school,
        assigned,
        plan._access,
        scope.$7,
        after: plan._cursor,
        cancel: cancel,
      );
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw const AttendanceBatchFailure(AttendanceBatchIssue.signedOut);
    } on DirectoryFailure catch (failure) {
      throw AttendanceBatchFailure(switch (failure.kind) {
        DirectoryFailureKind.signInRequired => AttendanceBatchIssue.signedOut,
        DirectoryFailureKind.forbidden => AttendanceBatchIssue.accessLost,
        DirectoryFailureKind.invalidDate => AttendanceBatchIssue.stale,
        _ => AttendanceBatchIssue.unavailableBeforeWrite,
      });
    } catch (_) {
      throw const AttendanceBatchFailure(
        AttendanceBatchIssue.unavailableBeforeWrite,
      );
    }

    if (!_currentReviewed(school, assigned, scope, lease, cancel)) {
      throw const AttendanceBatchFailure(AttendanceBatchIssue.signedOut);
    }
    if (latest.closed) {
      throw const AttendanceBatchFailure(AttendanceBatchIssue.closed);
    }
    if (latest.requiresApprovalForExisting != plan._requiresApproval) {
      throw const AttendanceBatchFailure(AttendanceBatchIssue.policyChanged);
    }
    final roster = {
      for (final learner in latest.learners) learner._entry.studentId: learner,
    };
    for (final mark in plan._marks) {
      final learner = roster[mark.$1];
      if (learner == null ||
          !latest.canEdit(learner) ||
          learner.status != mark.$2 ||
          (learner._entry._recordedRevision ?? 0) != mark.$4) {
        throw const AttendanceBatchFailure(AttendanceBatchIssue.stale);
      }
    }

    final path = _reviewedPath(school, assigned, scope.$7);
    final proof = _ReviewedAttendanceReceiptProof._fromClaimed(plan);
    final pending = PendingReviewedAttendance._(proof);
    bool current() => _currentReviewed(school, assigned, scope, lease, cancel);
    try {
      final wire = await _writeReviewedWire(
        path,
        plan: plan,
        lease: lease,
        caller: cancel,
        current: current,
        onDispatch: onDispatch,
      );
      if (!current()) throw _signedOut;
      return _matchingReviewedReceipt(
        _ReviewedReceiptJson(wire).parse()!,
        proof,
      );
    } on DioException catch (error) {
      if (!current()) {
        throw const AttendanceBatchFailure(AttendanceBatchIssue.signedOut);
      }
      throw switch (error.response?.statusCode) {
        400 || 409 => const AttendanceBatchFailure(AttendanceBatchIssue.stale),
        401 => const AttendanceBatchFailure(AttendanceBatchIssue.signedOut),
        403 ||
        404 => const AttendanceBatchFailure(AttendanceBatchIssue.accessLost),
        422 => const AttendanceBatchFailure(AttendanceBatchIssue.policyChanged),
        423 => const AttendanceBatchFailure(AttendanceBatchIssue.closed),
        _ => ReviewedAttendanceUnconfirmed._(pending),
      };
    } catch (_) {
      if (!current()) {
        throw const AttendanceBatchFailure(AttendanceBatchIssue.signedOut);
      }
      throw ReviewedAttendanceUnconfirmed._(pending);
    }
  }

  Future<ReviewedAttendanceReceipt?> verifyReviewedAttendance(
    SchoolMembership school,
    AssignedClass assigned,
    PendingReviewedAttendance pending, {
    required CancelToken cancel,
  }) async {
    final proof = pending._proof;
    final scope = proof._access._scope;
    final current = await _freshReviewedAssignment(
      school,
      assigned,
      scope,
      cancel,
    );
    if (await _reviewedCapability(school, current, scope, cancel) == null) {
      throw _forbidden;
    }
    final reviewedPath = _reviewedPath(school, current, scope.$7);
    final root = _assignedPath(school, current);
    await _getObject(
      '$root/attendance/${_schoolDatePath(scope.$7)}/batch/capabilities',
      cancel: cancel,
      badRequest: _invalidDate,
      parse: (data) {
        final approval = data['requiresApprovalForExisting'];
        final closed = data['closed'];
        if (approval is! bool || closed is! bool) throw _invalid;
        if (closed || (approval && proof._marks.any((mark) => mark.$3 > 0))) {
          throw _forbidden;
        }
        return true;
      },
    );
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    } catch (_) {
      throw _unavailable;
    }
    if (!_currentReviewed(school, assigned, scope, lease, cancel)) {
      throw _forbidden;
    }
    // Write receipts deliberately survive ordinary bearer rotation. A separate
    // read-only verification must instead remain tied to its exact bearer.
    bool currentScope() =>
        _currentReviewed(school, assigned, scope, lease, cancel) &&
        _session.isCurrentBearer(lease);
    try {
      // A POST with private proof, but the server VERIFIES only. Do not reread
      // names or compare current revisions to the original committed review.
      final wire = await _verifyReviewedWire(
        reviewedPath,
        proof: proof,
        lease: lease,
        caller: cancel,
        current: currentScope,
      );
      if (!currentScope()) throw _forbidden;
      final receipt = _ReviewedReceiptJson(wire).parse(verification: true);
      return receipt == null ? null : _matchingReviewedReceipt(receipt, proof);
    } on DioException catch (error) {
      if (!_currentReviewed(school, assigned, scope, lease, cancel)) {
        throw _forbidden;
      }
      if (!currentScope()) throw _unavailable;
      throw switch (error.response?.statusCode) {
        401 => _signedOut,
        400 || 403 || 404 || 422 || 423 => _forbidden,
        _ => _unavailable,
      };
    } on DirectoryFailure {
      if (!_currentReviewed(school, assigned, scope, lease, cancel)) {
        throw _forbidden;
      }
      // A superseded bearer cannot establish receipt evidence or denial for
      // the new bearer. The original pending proof remains verification-only.
      if (!currentScope()) throw _unavailable;
      rethrow;
    }
  }

  Future<AttendancePage> currentRosterAfterReviewedAttendance(
    SchoolMembership school,
    AssignedClass assigned,
    DateTime date,
    ReviewedAttendanceReceipt receipt, {
    required CancelToken cancel,
  }) async {
    final scope = receipt._access._scope;
    if (scope != _batchScope(school, assigned, date)) throw _forbidden;
    final fresh = await _freshReviewedAssignment(
      school,
      assigned,
      scope,
      cancel,
    );
    if (await _reviewedCapability(school, fresh, scope, cancel) == null) {
      throw _forbidden;
    }
    return assignedClassAttendance(
      school,
      fresh,
      date,
      after: receipt._page?._after,
      cancel: cancel,
    );
  }

  bool _currentReviewed(
    SchoolMembership school,
    AssignedClass assigned,
    _BatchScope scope,
    AccessLease lease,
    CancelToken cancel,
  ) =>
      !cancel.isCancelled &&
      _session.isCurrent(lease) &&
      scope == _batchScope(school, assigned, scope.$7);

  Future<String> _writeReviewedWire(
    String path, {
    required ReviewedAttendancePlan plan,
    required AccessLease lease,
    required CancelToken caller,
    required bool Function() current,
    void Function()? onDispatch,
  }) => _readReviewedWire(
    path,
    method: 'PUT',
    makeBody: plan._body,
    lease: lease,
    caller: caller,
    current: current,
    stale: _signedOut,
    expected: (code) => code == 200 || code == 201,
    onDispatch: onDispatch,
  );

  Future<String> _verifyReviewedWire(
    String path, {
    required _ReviewedAttendanceReceiptProof proof,
    required AccessLease lease,
    required CancelToken caller,
    required bool Function() current,
  }) => _readReviewedWire(
    '$path/verify',
    method: 'POST',
    makeBody: proof._body,
    lease: lease,
    caller: caller,
    current: current,
    stale: _forbidden,
    expected: (code) => code == 200,
  );

  // Shared bounded response transport. Only the two private typed callers
  // above choose a method, endpoint or payload; proof is never a PUT input.
  Future<String> _readReviewedWire(
    String path, {
    required String method,
    required Map<String, Object> Function() makeBody,
    required AccessLease lease,
    required CancelToken caller,
    required bool Function() current,
    required DirectoryFailure stale,
    required ValidateStatus expected,
    void Function()? onDispatch,
  }) async {
    if (!current()) throw stale;
    final transport = CancelToken();
    // Caller cancellation propagates one way. An invalid/oversized reply or
    // local timeout must not cancel the screen, which owns uncertainty UI.
    CancelToken? forward = transport;
    caller.whenCancel.then<void>((_) {
      forward?.cancel();
    });

    Never stop(DirectoryFailure reason) {
      transport.cancel();
      throw reason;
    }

    Future<String> read() async {
      onDispatch?.call();
      final response = await _dio.request<ResponseBody>(
        path,
        data: makeBody(),
        cancelToken: transport,
        options: Options(
          method: method,
          responseType: ResponseType.stream,
          receiveDataWhenStatusError: false,
          followRedirects: false,
          contentType: Headers.jsonContentType,
          validateStatus: expected,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      if (!current()) stop(stale);
      final mime = response.headers[Headers.contentTypeHeader];
      final body = response.data;
      if (mime == null ||
          mime.length != 1 ||
          _reviewedReceiptMime.stringMatch(mime.single) != mime.single ||
          body == null) {
        stop(_invalid);
      }
      final bytes = <int>[];
      await for (final chunk in body.stream) {
        if (!current()) stop(stale);
        if (chunk.length > _reviewedReceiptMaxBytes - bytes.length) {
          // Dio's downstream stream cancellation alone does not stop upstream.
          stop(_invalid);
        }
        bytes.addAll(chunk);
      }
      if (!current()) throw stale;
      try {
        return utf8.decode(bytes, allowMalformed: false);
      } on FormatException {
        throw _invalid;
      }
    }

    try {
      // Bound total final receipt time, not just Dio's inter-chunk timeout.
      return await read().timeout(
        _reviewedReceiptTimeout,
        onTimeout: () => stop(_unavailable),
      );
    } finally {
      forward = null;
    }
  }

  ReviewedAttendanceReceipt _matchingReviewedReceipt(
    (String, int) receipt,
    _ReviewedAttendanceReceiptProof proof,
  ) {
    if (receipt.$1 != proof._operation || receipt.$2 != proof.count) {
      throw _invalid;
    }
    return ReviewedAttendanceReceipt._(proof._access, proof._cursor, proof.count);
  }
}

const _reviewedReceiptMaxBytes = 512;
const _reviewedReceiptTimeout = Duration(seconds: 20);
final _reviewedReceiptMime = RegExp(
  r'^[ \t]*application/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?[ \t]*$',
  caseSensitive: false,
);

// Two closed grammars, no decoded map or recursive arbitrary JSON. String
// tokens alone use the standard JSON decoder so escaped keys are identical.
final class _ReviewedReceiptJson {
  _ReviewedReceiptJson(this._text);

  final String _text;
  int _at = 0;

  (String, int)? parse({bool verification = false}) {
    final (String, int)? receipt;
    if (verification) {
      _require(0x7b);
      if (_string() != 'receipt') throw _invalid;
      _require(0x3a);
      _skipWhitespace();
      if (_text.startsWith('null', _at)) {
        _at += 4;
        receipt = null;
      } else {
        receipt = _receipt();
      }
      _require(0x7d);
    } else {
      receipt = _receipt();
    }
    _skipWhitespace();
    if (_at != _text.length) throw _invalid;
    return receipt;
  }

  (String, int) _receipt() {
    _require(0x7b);
    String? operation;
    int? count;
    for (var field = 0; field < 2; field++) {
      if (field != 0) _require(0x2c);
      final key = _string();
      _require(0x3a);
      switch (key) {
        case 'operationId' when operation == null:
          operation = _string();
        case 'appliedCount' when count == null:
          count = _count();
        default:
          throw _invalid;
      }
    }
    _require(0x7d);
    if (operation == null || count == null) throw _invalid;
    return (operation, count);
  }

  String _string() {
    _skipWhitespace();
    final start = _at;
    _require(0x22);
    while (_at < _text.length) {
      final char = _text.codeUnitAt(_at++);
      if (char == 0x22) {
        try {
          final value = jsonDecode(_text.substring(start, _at));
          if (value is String) return value;
          throw _invalid;
        } on FormatException {
          throw _invalid;
        }
      }
      if (char == 0x5c) _at++;
    }
    throw _invalid;
  }

  int _count() {
    _skipWhitespace();
    final start = _at;
    while (_at < _text.length && _at - start < 2) {
      final char = _text.codeUnitAt(_at);
      if (char < 0x30 || char > 0x39) break;
      _at++;
    }
    if (start == _at || _text.codeUnitAt(start) == 0x30) throw _invalid;
    final count = int.parse(_text.substring(start, _at));
    if (count > 50) throw _invalid;
    return count;
  }

  void _require(int token) {
    _skipWhitespace();
    if (_at == _text.length || _text.codeUnitAt(_at++) != token) throw _invalid;
  }

  void _skipWhitespace() {
    while (_at < _text.length) {
      final char = _text.codeUnitAt(_at);
      if (char != 0x20 && char != 0x09 && char != 0x0a && char != 0x0d) return;
      _at++;
    }
  }
}
