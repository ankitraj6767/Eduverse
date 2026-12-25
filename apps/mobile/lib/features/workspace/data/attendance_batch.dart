part of 'school_directory.dart';

enum AttendanceBatchIssue {
  invalidDraft,
  stale,
  closed,
  policyChanged,
  accessLost,
  signedOut,
  unavailableBeforeWrite,
  unconfirmed,
}

class AttendanceBatchFailure implements Exception {
  const AttendanceBatchFailure(this.issue);
  final AttendanceBatchIssue issue;
}

typedef _BatchScope = (Object, String, String, String, int, int, DateTime);

class AttendanceBatchCursor {
  const AttendanceBatchCursor._(this._scope, this._after);
  final _BatchScope _scope;
  final String _after;
}

/// In-memory acknowledgment of exactly one ordinary online save.
class OrdinaryAttendanceSave {
  const OrdinaryAttendanceSave._(this._scope, this._page, this._applied);
  final _BatchScope _scope;
  final AttendanceBatchCursor? _page;
  final Map<String, ({AttendanceStatus status, int revision})> _applied;

  int get appliedCount => _applied.length;
  bool get fromLaterRosterPage => _page != null;
}

class AttendanceSavedRosterChanged implements Exception {
  const AttendanceSavedRosterChanged();
}

class AttendanceBatchLearner {
  const AttendanceBatchLearner._(this._entry);

  final AttendanceEntry _entry;
  String get displayName => _entry.displayName;
  String get studentNumber => _entry.studentNumber;
  AttendanceStatus? get status => _entry.status;

  bool _sameAs(AttendanceBatchLearner other) =>
      _entry.studentId == other._entry.studentId &&
      studentNumber == other.studentNumber &&
      displayName == other.displayName &&
      status == other.status &&
      _entry._recordedRevision == other._entry._recordedRevision;
}

class AttendanceBatchSheet {
  const AttendanceBatchSheet._(
    this._scope,
    this._page,
    this.next,
    this.requiresApprovalForExisting,
    this.closed,
    this.learners,
  );

  final _BatchScope _scope;
  final AttendanceBatchCursor? _page;
  final AttendanceBatchCursor? next;
  final bool requiresApprovalForExisting;
  final bool closed;
  final List<AttendanceBatchLearner> learners;

  bool canEdit(AttendanceBatchLearner learner) =>
      !closed &&
      learners.contains(learner) &&
      (learner._entry._recordedRevision ?? 0) <= _maxCorrectionMarkRevision &&
      (!requiresApprovalForExisting || learner.status == null);

  /// Reapply only intentions whose exact identity and mark were unchanged.
  Map<AttendanceBatchLearner, AttendanceStatus> retainUnchangedDraft(
    AttendanceBatchSheet previous,
    Map<AttendanceBatchLearner, AttendanceStatus> draft,
  ) {
    if (previous._scope != _scope || previous._page?._after != _page?._after) {
      return {};
    }
    return {
      for (final learner in learners)
        for (final old in draft.entries)
          if (previous.learners.contains(old.key) &&
              canEdit(learner) &&
              learner._sameAs(old.key) &&
              old.value != learner.status)
            learner: old.value,
    };
  }
}

extension AssignedAttendanceBatchDirectory on SchoolDirectory {
  _BatchScope _batchScope(
    SchoolMembership school,
    AssignedClass assigned,
    DateTime date,
  ) => (
    _assignmentAuthority,
    school.id,
    assigned.yearId,
    assigned.classId,
    _session.generation,
    _session.protectedReadEpoch,
    DateTime.utc(date.year, date.month, date.day),
  );

  Future<({bool approval, bool closed})> _assignedAttendanceBatchConfig(
    String root,
    DateTime day,
    CancelToken cancel,
  ) => _getObject(
    '$root/attendance/${_schoolDatePath(day)}/batch/capabilities',
    cancel: cancel,
    badRequest: _invalidDate,
    parse: (data) {
      final approval = data['requiresApprovalForExisting'];
      final closed = data['closed'];
      if (approval is! bool || closed is! bool) throw _invalid;
      return (approval: approval, closed: closed);
    },
  );

  Future<AttendanceBatchSheet> assignedAttendanceBatchSheet(
    SchoolMembership school,
    AssignedClass assigned,
    DateTime date, {
    AttendanceBatchCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _batchScope(school, assigned, date);
    final root = _assignedPath(school, assigned);
    if (!assigned.canMarkAttendance ||
        (after != null && after._scope != scope)) {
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
        scope != _batchScope(school, assigned, date)) {
      throw _forbidden;
    }
    final day = scope.$7;
    if (day.isBefore(current.startsOn) || day.isAfter(current.endsOn)) {
      throw _invalidDate;
    }
    final config = await _assignedAttendanceBatchConfig(root, day, cancel);
    if (scope != _batchScope(school, assigned, date)) throw _forbidden;
    if (config.closed) {
      return AttendanceBatchSheet._(
        scope,
        after,
        null,
        config.approval,
        true,
        const [],
      );
    }
    final roster = await assignedClassAttendance(
      school,
      current,
      day,
      after: after?._after,
      cancel: cancel,
    );
    if (scope != _batchScope(school, assigned, date)) throw _forbidden;
    return AttendanceBatchSheet._(
      scope,
      after,
      roster.next == null ? null : AttendanceBatchCursor._(scope, roster.next!),
      config.approval,
      false,
      List.unmodifiable(roster.entries.map(AttendanceBatchLearner._)),
    );
  }

  Future<OrdinaryAttendanceSave> saveAssignedAttendanceBatch(
    SchoolMembership school,
    AssignedClass assigned,
    AttendanceBatchSheet reviewed,
    Map<AttendanceBatchLearner, AttendanceStatus> choices, {
    required CancelToken cancel,
    void Function()? onDispatch,
  }) async {
    final date = reviewed._scope.$7;
    final scope = _batchScope(school, assigned, date);
    final draft = Map<AttendanceBatchLearner, AttendanceStatus>.unmodifiable(
      choices,
    );
    if (reviewed._scope != scope ||
        draft.isEmpty ||
        draft.length > SchoolDirectory.pageSize ||
        draft.entries.any(
          (entry) =>
              !reviewed.canEdit(entry.key) || entry.key.status == entry.value,
        )) {
      throw const AttendanceBatchFailure(AttendanceBatchIssue.invalidDraft);
    }

    final AttendanceBatchSheet latest;
    final AccessLease lease;
    try {
      latest = await assignedAttendanceBatchSheet(
        school,
        assigned,
        date,
        after: reviewed._page,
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

    bool isCurrent() =>
        !cancel.isCancelled &&
        _session.isCurrent(lease) &&
        scope == _batchScope(school, assigned, date);
    if (!isCurrent()) {
      throw const AttendanceBatchFailure(AttendanceBatchIssue.signedOut);
    }
    if (latest.closed) {
      throw const AttendanceBatchFailure(AttendanceBatchIssue.closed);
    }
    if (latest.requiresApprovalForExisting !=
        reviewed.requiresApprovalForExisting) {
      throw const AttendanceBatchFailure(AttendanceBatchIssue.policyChanged);
    }
    final verified = latest.retainUnchangedDraft(reviewed, draft);
    if (verified.length != draft.length) {
      throw const AttendanceBatchFailure(AttendanceBatchIssue.stale);
    }
    final expected = {
      for (final item in verified.entries)
        item.key._entry.studentId: (
          item.value,
          item.key._entry._recordedRevision ?? 0,
        ),
    };
    final root = _assignedPath(school, assigned);
    try {
      onDispatch?.call();
      final response = await _dio.put<Object?>(
        '$root/attendance/${_schoolDatePath(date)}/batch',
        data: {
          'marks': [
            for (final item in expected.entries)
              {
                'studentId': item.key,
                'status': item.value.$1.name.toUpperCase(),
                'expectedRevision': item.value.$2,
              },
          ],
        },
        cancelToken: cancel,
        options: Options(
          contentType: Headers.jsonContentType,
          followRedirects: false,
          validateStatus: (status) => status == 200,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      if (!isCurrent()) {
        throw const AttendanceBatchFailure(AttendanceBatchIssue.signedOut);
      }
      final data = response.data;
      final marks = data is Map<String, Object?> ? data['marks'] : null;
      if (marks is! List || marks.length != expected.length) throw _invalid;
      final returned = <String>{};
      for (final row in marks) {
        if (row is! Map<String, Object?>) throw _invalid;
        final id = _id(row, 'studentId');
        final mark = expected[id];
        final revision = row['revision'];
        if (mark == null ||
            !returned.add(id) ||
            _correctionStatus(row['status']) != mark.$1 ||
            revision is! int ||
            revision != mark.$2 + 1) {
          throw _invalid;
        }
      }
      return OrdinaryAttendanceSave._(
        scope,
        reviewed._page,
        Map.unmodifiable({
          for (final item in expected.entries)
            item.key: (status: item.value.$1, revision: item.value.$2 + 1),
        }),
      );
    } on DioException catch (error) {
      if (!isCurrent()) {
        throw const AttendanceBatchFailure(AttendanceBatchIssue.signedOut);
      }
      throw AttendanceBatchFailure(switch (error.response?.statusCode) {
        400 || 404 || 409 => AttendanceBatchIssue.stale,
        401 => AttendanceBatchIssue.signedOut,
        403 => AttendanceBatchIssue.accessLost,
        422 => AttendanceBatchIssue.policyChanged,
        423 => AttendanceBatchIssue.closed,
        _ => AttendanceBatchIssue.unconfirmed,
      });
    } on AttendanceBatchFailure {
      rethrow;
    } catch (_) {
      throw const AttendanceBatchFailure(AttendanceBatchIssue.unconfirmed);
    }
  }

  Future<AttendancePage> currentRosterAfterOrdinaryAttendance(
    SchoolMembership school,
    AssignedClass assigned,
    DateTime date,
    OrdinaryAttendanceSave saved, {
    required CancelToken cancel,
  }) async {
    final scope = _batchScope(school, assigned, date);
    if (saved._scope != scope) throw _forbidden;
    final page = await currentAssignedClassAttendance(
      school,
      assigned,
      date,
      after: saved._page?._after,
      cancel: cancel,
    );
    if (scope != _batchScope(school, assigned, date)) throw _forbidden;
    if (cancel.isCancelled) throw _unavailable;
    // The native cursor is an immutable student number, not a snapshot of
    // placements. A saved learner can subsequently leave the current page.
    if (saved._page != null) {
      final rows = {for (final row in page.entries) row.studentId: row};
      for (final mark in saved._applied.entries) {
        final row = rows[mark.key];
        if (row == null) throw const AttendanceSavedRosterChanged();
        final revision = row._recordedRevision;
        if (revision == null ||
            revision < mark.value.revision ||
            (revision == mark.value.revision &&
                row.status != mark.value.status)) {
          throw _invalid;
        }
      }
    }
    return page;
  }
}
