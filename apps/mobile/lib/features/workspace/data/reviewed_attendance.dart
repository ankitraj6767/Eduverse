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

  Map<String, Object> _body() => {
    'operationId': _operation,
    'marks': [
      for (final mark in _marks)
        {
          'studentId': mark.$1,
          'status': mark.$3.name.toUpperCase(),
          'expectedRevision': mark.$4,
        },
    ],
  };
}

/// Minted only for a dispatched, unconfirmed send, not a locally edited draft.
class PendingReviewedAttendance {
  const PendingReviewedAttendance._(this._plan);
  final ReviewedAttendancePlan _plan;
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
    return _reviewedCapability(school, fresh, scope, cancel);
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
    final pending = PendingReviewedAttendance._(plan);
    try {
      final response = await _dio.put<Object?>(
        path,
        data: plan._body(),
        cancelToken: cancel,
        options: _reviewedOptions(lease, (code) => code == 200 || code == 201),
      );
      if (!_currentReviewed(school, assigned, scope, lease, cancel)) {
        throw _signedOut;
      }
      return _parseReviewedReceipt(response.data, plan);
    } on DioException catch (error) {
      if (!_currentReviewed(school, assigned, scope, lease, cancel)) {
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
      if (!_currentReviewed(school, assigned, scope, lease, cancel)) {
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
    final plan = pending._plan;
    final scope = plan._access._scope;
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
        if (closed || (approval && plan._marks.any((mark) => mark.$4 > 0))) {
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
    try {
      // A POST with private proof, but the server VERIFIES only. Do not reread
      // names or compare current revisions to the original committed review.
      final response = await _dio.post<Object?>(
        '$reviewedPath/verify',
        data: plan._body(),
        cancelToken: cancel,
        options: _reviewedOptions(lease, (code) => code == 200),
      );
      if (!_currentReviewed(school, assigned, scope, lease, cancel)) {
        throw _forbidden;
      }
      final data = response.data;
      if (data is! Map<String, Object?> ||
          data.length != 1 ||
          !data.containsKey('receipt')) {
        throw _invalid;
      }
      final receipt = data['receipt'];
      return receipt == null ? null : _parseReviewedReceipt(receipt, plan);
    } on DioException catch (error) {
      if (!_currentReviewed(school, assigned, scope, lease, cancel)) {
        throw _forbidden;
      }
      throw switch (error.response?.statusCode) {
        401 => _signedOut,
        400 || 403 || 404 || 422 || 423 => _forbidden,
        _ => _unavailable,
      };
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

  Options _reviewedOptions(AccessLease lease, ValidateStatus expected) =>
      Options(
        followRedirects: false,
        contentType: Headers.jsonContentType,
        validateStatus: expected,
        headers: {
          'Authorization': 'Bearer ${lease.token}',
          'Accept': 'application/json',
          'Cache-Control': 'no-store',
        },
      );

  ReviewedAttendanceReceipt _parseReviewedReceipt(
    Object? data,
    ReviewedAttendancePlan plan,
  ) {
    if (data is! Map<String, Object?> ||
        data.length != 2 ||
        _id(data, 'operationId') != plan._operation ||
        data['appliedCount'] is! int ||
        data['appliedCount'] != plan.count) {
      throw _invalid;
    }
    return ReviewedAttendanceReceipt._(plan._access, plan._cursor, plan.count);
  }
}
