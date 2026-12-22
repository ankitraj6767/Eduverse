part of 'school_directory.dart';

typedef _CorrectionScope = (
  Object authority,
  String school,
  String year,
  String course,
  int account,
  int foreground,
);

class AttendanceCorrectionDay {
  const AttendanceCorrectionDay._(this._scope, this.date, this._path);
  final _CorrectionScope _scope;
  final DateTime date;
  final String _path;
}

class AttendanceCorrectionMark {
  const AttendanceCorrectionMark._(
    this._day,
    this._student,
    this.status,
    this._revision,
  );
  final AttendanceCorrectionDay _day;
  final String _student;
  final AttendanceStatus status;
  final int _revision;
}

enum AttendanceCorrectionState {
  pending('Pending review'),
  approved('Approved'),
  rejected('Rejected');

  const AttendanceCorrectionState(this.label);
  final String label;
}

class AttendanceCorrection {
  const AttendanceCorrection._(
    this._recordId,
    this.studentId,
    this.studentName,
    this.original,
    this.requested,
    this._originalRevision,
    this.state,
    this.reason,
    this.decisionReason,
  );

  final String _recordId;
  final String studentId;
  final String? studentName;
  final AttendanceStatus original;
  final AttendanceStatus requested;
  final int _originalRevision;
  final AttendanceCorrectionState state;
  final String reason;
  final String? decisionReason;

  static AttendanceCorrection _parse(Map<String, Object?> body) {
    final original = _correctionStatus(body['originalStatus']);
    final requested = _correctionStatus(body['requestedStatus']);
    final state = switch (body['state']) {
      'PENDING' => AttendanceCorrectionState.pending,
      'APPROVED' => AttendanceCorrectionState.approved,
      'REJECTED' => AttendanceCorrectionState.rejected,
      _ => throw _invalid,
    };
    final markRevision = body['originalRevision'];
    final reason = body['reason'];
    final decision = body['decisionReason'];
    final revision = body['revision'];
    final pending = state == AttendanceCorrectionState.pending;
    if (original == requested ||
        markRevision is! int ||
        markRevision < 1 ||
        markRevision > _maxCorrectionMarkRevision ||
        revision is! int ||
        revision != (pending ? 0 : 1) ||
        reason is! String ||
        !validAttendanceCorrectionReason(reason) ||
        (pending
            ? decision != null
            : decision is! String ||
                  !validAttendanceCorrectionReason(decision)) ||
        body['canDecide'] is! bool) {
      throw _invalid;
    }
    return AttendanceCorrection._(
      _id(body),
      _id(body, 'studentId'),
      body['studentName'] == null ? null : _field(body, 'studentName', 160),
      original,
      requested,
      markRevision,
      state,
      reason,
      decision as String?,
    );
  }
}

class AttendanceCorrectionCursor {
  const AttendanceCorrectionCursor._(this._day, this._last);
  final AttendanceCorrectionDay _day;
  final String _last;
}

class AttendanceCorrectionsPage {
  const AttendanceCorrectionsPage._(this.requests, this.next);
  final List<AttendanceCorrection> requests;
  final AttendanceCorrectionCursor? next;
}

enum AttendanceCorrectionFailureKind {
  invalidInput,
  signInRequired,
  forbidden,
  stale,
  unconfirmed,
}

class AttendanceCorrectionFailure implements Exception {
  const AttendanceCorrectionFailure(this.kind);
  final AttendanceCorrectionFailureKind kind;
}

const _maxCorrectionMarkRevision = 9007199254740990;
final _correctionControls = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\p{Cf}\p{Cs}]',
  unicode: true,
);

bool validAttendanceCorrectionReason(String text) =>
    text.trim().isNotEmpty &&
    text.length <= 400 &&
    !_correctionControls.hasMatch(text);

AttendanceStatus _correctionStatus(Object? status) => switch (status) {
  'PRESENT' => AttendanceStatus.present,
  'ABSENT' => AttendanceStatus.absent,
  'LATE' => AttendanceStatus.late,
  'EXCUSED' => AttendanceStatus.excused,
  _ => throw _invalid,
};

extension AttendanceCorrectionsDirectory on SchoolDirectory {
  bool canRequestAssignedCorrection(
    SchoolMembership school,
    AssignedClass assigned,
  ) =>
      assigned.attendanceAvailable &&
      school.permissions.contains('attendance.corrections.request') &&
      (assigned.canMarkAttendance ||
          school.permissions.contains('attendance.manage'));

  _CorrectionScope _correctionScope(
    SchoolMembership school,
    AssignedClass assigned,
  ) => (
    _attendanceCorrectionAuthority,
    school.id,
    assigned.yearId,
    assigned.classId,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<AttendanceCorrectionDay> _currentCorrectionDay(
    SchoolMembership school,
    AssignedClass assigned,
    AttendanceCorrectionDay day,
    CancelToken? cancel,
  ) async {
    final path = _assignedPath(school, assigned);
    final scope = _correctionScope(school, assigned);
    if (!canRequestAssignedCorrection(school, assigned) ||
        day._scope != scope ||
        day._path !=
            '$path/attendance/${_schoolDatePath(day.date)}/corrections') {
      throw _forbidden;
    }
    final current = (await myClasses(school, cancel: cancel))
        .where(
          (record) =>
              record.yearId == assigned.yearId &&
              record.classId == assigned.classId,
        )
        .firstOrNull;
    if (current == null ||
        !current.attendanceAvailable ||
        scope != _correctionScope(school, assigned)) {
      throw _forbidden;
    }
    if (day.date.isBefore(current.startsOn) ||
        day.date.isAfter(current.endsOn)) {
      throw _invalidDate;
    }
    final canRequest = await _getObject(
      '${day._path}/capabilities',
      cancel: cancel,
      badRequest: _invalidDate,
      parse: (body) {
        final request = body['canRequest'];
        if (request is! bool ||
            body['canDecide'] is! bool ||
            body['requiresApprovalForExisting'] is! bool) {
          throw _invalid;
        }
        return request;
      },
    );
    if (!canRequest || scope != _correctionScope(school, assigned)) {
      throw _forbidden;
    }
    return day;
  }

  Future<AttendanceCorrectionsPage> assignedAttendanceCorrections(
    SchoolMembership school,
    AssignedClass assigned,
    AttendanceCorrectionDay day, {
    AttendanceCorrectionCursor? after,
    CancelToken? cancel,
  }) async {
    if (after != null &&
        (after._day._scope != day._scope || after._day.date != day.date)) {
      throw _forbidden;
    }
    await _currentCorrectionDay(school, assigned, day, cancel);
    final records = await _get(
      day._path,
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      cancel: cancel,
      badRequest: _invalidDate,
      requireCompleteResponse: true,
      parse: AttendanceCorrection._parse,
    );
    var previous = after?._last;
    if (records.length > SchoolDirectory.pageSize) throw _invalid;
    for (final record in records) {
      if (previous != null && record._recordId.compareTo(previous) <= 0) {
        throw _invalid;
      }
      previous = record._recordId;
    }
    return AttendanceCorrectionsPage._(
      records,
      records.length == SchoolDirectory.pageSize
          ? AttendanceCorrectionCursor._(day, records.last._recordId)
          : null,
    );
  }

  Future<void> requestAssignedAttendanceCorrection(
    SchoolMembership school,
    AssignedClass assigned,
    AttendanceCorrectionMark mark,
    AttendanceStatus requested,
    String reason, {
    required CancelToken cancel,
  }) async {
    const signIn = AttendanceCorrectionFailure(
      AttendanceCorrectionFailureKind.signInRequired,
    );
    const forbidden = AttendanceCorrectionFailure(
      AttendanceCorrectionFailureKind.forbidden,
    );
    const uncertain = AttendanceCorrectionFailure(
      AttendanceCorrectionFailureKind.unconfirmed,
    );
    if (!validAttendanceCorrectionReason(reason) || requested == mark.status) {
      throw const AttendanceCorrectionFailure(
        AttendanceCorrectionFailureKind.invalidInput,
      );
    }
    try {
      await _currentCorrectionDay(school, assigned, mark._day, cancel);
    } on DirectoryFailure catch (error) {
      throw switch (error.kind) {
        DirectoryFailureKind.signInRequired => signIn,
        DirectoryFailureKind.forbidden => forbidden,
        DirectoryFailureKind.invalidDate => const AttendanceCorrectionFailure(
          AttendanceCorrectionFailureKind.stale,
        ),
        _ => uncertain,
      };
    }
    if (cancel.isCancelled) throw signIn;
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw signIn;
    } catch (_) {
      throw uncertain;
    }
    bool current() =>
        !cancel.isCancelled &&
        _session.isCurrent(lease) &&
        mark._day._scope == _correctionScope(school, assigned);
    if (!current()) throw signIn;
    final plain = reason.trim();
    try {
      final response = await _dio.post<Object?>(
        mark._day._path,
        data: {
          'studentId': mark._student,
          'expectedMarkRevision': mark._revision,
          'requestedStatus': requested.name.toUpperCase(),
          'reason': plain,
        },
        cancelToken: cancel,
        options: Options(
          followRedirects: false,
          contentType: Headers.jsonContentType,
          validateStatus: (status) => status == 201,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      if (!current()) throw signIn;
      final data = response.data;
      if (data is! Map<String, Object?>) throw uncertain;
      final record = AttendanceCorrection._parse(data);
      if (record.studentId != mark._student ||
          record.original != mark.status ||
          record.requested != requested ||
          record._originalRevision != mark._revision ||
          record.state != AttendanceCorrectionState.pending ||
          record.reason != plain) {
        throw uncertain;
      }
    } on DioException catch (error) {
      if (!current()) throw signIn;
      throw AttendanceCorrectionFailure(switch (error.response?.statusCode) {
        400 => AttendanceCorrectionFailureKind.invalidInput,
        401 => AttendanceCorrectionFailureKind.signInRequired,
        403 => AttendanceCorrectionFailureKind.forbidden,
        404 || 409 => AttendanceCorrectionFailureKind.stale,
        _ => AttendanceCorrectionFailureKind.unconfirmed,
      });
    } on AttendanceCorrectionFailure {
      rethrow;
    } catch (_) {
      if (!current()) throw signIn;
      throw uncertain;
    }
  }
}
