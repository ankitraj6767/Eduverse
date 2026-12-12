part of 'school_directory.dart';

const _reviewCorrectionPageSize = 15;
final _reviewCorrectionNull = Object();

/// A civil school day bound to the already selected own assignment and epoch.
final class AttendanceCorrectionReviewDay {
  const AttendanceCorrectionReviewDay._(this._proof);
  final AttendanceCorrectionDay _proof;
  DateTime get date => _proof.date;
}

final class AttendanceCorrectionReviewRow {
  const AttendanceCorrectionReviewRow._(this._record);
  final AttendanceCorrection _record;

  String? get studentName => _record.studentName;
  AttendanceStatus get original => _record.original;
  AttendanceStatus get requested => _record.requested;
  AttendanceCorrectionState get state => _record.state;
  String get reason => _record.reason;
  String? get decisionReason => _record.decisionReason;
}

final class AttendanceCorrectionReviewCursor {
  const AttendanceCorrectionReviewCursor._(this._day, this._after);
  final AttendanceCorrectionReviewDay _day;
  final String _after;
}

final class AttendanceCorrectionReviewPage {
  const AttendanceCorrectionReviewPage._(this.rows, this.next);
  final List<AttendanceCorrectionReviewRow> rows;
  final AttendanceCorrectionReviewCursor? next;
}

extension AttendanceCorrectionReviewDirectory on SchoolDirectory {
  bool canReviewAssignedCorrections(
    SchoolMembership school,
    AssignedClass assigned,
  ) =>
      assigned.attendanceAvailable &&
      school.permissions.contains('attendance.corrections.decide');

  AttendanceCorrectionReviewDay? selectAssignedCorrectionReviewDay(
    SchoolMembership school,
    AssignedClass assigned,
    String input,
  ) {
    if (!canReviewAssignedCorrections(school, assigned)) return null;
    try {
      final prefix = _assignedPath(school, assigned);
      final day = _date({'day': input.trim()}, 'day');
      if (day.isBefore(assigned.startsOn) || day.isAfter(assigned.endsOn)) {
        return null;
      }
      return AttendanceCorrectionReviewDay._(
        AttendanceCorrectionDay._(
          _correctionScope(school, assigned),
          day,
          '$prefix/attendance/${_schoolDatePath(day)}/corrections',
        ),
      );
    } on DirectoryFailure {
      return null;
    }
  }

  void _requireCorrectionReviewScope(
    SchoolMembership school,
    AssignedClass assigned,
    AttendanceCorrectionReviewDay day,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled) throw _unavailable;
    if (_session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        !canReviewAssignedCorrections(school, assigned) ||
        day._proof._scope != _correctionScope(school, assigned) ||
        day._proof._path !=
            '${_assignedPath(school, assigned)}'
                '/attendance/${_schoolDatePath(day.date)}/corrections') {
      throw _forbidden;
    }
  }

  Future<void> _proveAssignedCorrectionReview(
    SchoolMembership school,
    AssignedClass assigned,
    AttendanceCorrectionReviewDay day,
    CancelToken cancel,
  ) async {
    _requireCorrectionReviewScope(school, assigned, day, cancel);
    final memberships = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    );
    _requireCorrectionReviewScope(school, assigned, day, cancel);
    if (!memberships.any(
      (row) =>
          row.id == school.id && canReviewAssignedCorrections(row, assigned),
    )) {
      throw _forbidden;
    }

    final assignments = await _readAssignedClasses(
      school,
      cancel: cancel,
      exactReviewProof: true,
    );
    _requireCorrectionReviewScope(school, assigned, day, cancel);
    final current = assignments
        .where(
          (row) =>
              row.yearId == assigned.yearId && row.classId == assigned.classId,
        )
        .firstOrNull;
    if (current == null ||
        !current.attendanceAvailable ||
        current.label != assigned.label ||
        current.section != assigned.section ||
        current.yearLabel != assigned.yearLabel) {
      throw _forbidden;
    }
    if (day.date.isBefore(current.startsOn) ||
        day.date.isAfter(current.endsOn)) {
      throw _invalidDate;
    }

    // This existing capability endpoint also validates the school's civil day.
    // A positive reviewer capability is checked, not row-level decision power.
    await _read<void>(
      '${day._proof._path}/capabilities',
      badRequest: _invalidDate,
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 4096,
      parse: (wire) {
        if (wire is! String) throw _invalid;
        final reader = _StaffCategoryWire(wire);
        final fields = reader._object(
          6,
          (name) => switch (name) {
            'classLabel' || 'section' || 'yearLabel' => reader._string(),
            'canRequest' ||
            'canDecide' ||
            'requiresApprovalForExisting' => reader._boolean(),
            _ => throw _invalid,
          },
        );
        reader._end();
        if (fields['canDecide'] != true ||
            fields['classLabel'] != current.label ||
            fields['section'] != current.section ||
            fields['yearLabel'] != current.yearLabel) {
          throw _forbidden;
        }
      },
    );
    _requireCorrectionReviewScope(school, assigned, day, cancel);
  }

  Future<AttendanceCorrectionReviewPage> assignedCorrectionReviewPage(
    SchoolMembership school,
    AssignedClass assigned,
    AttendanceCorrectionReviewDay day, {
    AttendanceCorrectionReviewCursor? after,
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    _requireCorrectionReviewScope(school, assigned, day, request);
    if (after != null && !identical(after._day, day)) throw _forbidden;
    await _proveAssignedCorrectionReview(school, assigned, day, request);
    final raw = await _read(
      day._proof._path,
      query: {'limit': _reviewCorrectionPageSize + 1, 'after': ?after?._after},
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 128 * 1024,
      badRequest: _invalidDate,
      parse: (wire) => _parseCorrectionReviewPage(wire, after?._after),
    );
    _requireCorrectionReviewScope(school, assigned, day, request);
    await _proveAssignedCorrectionReview(school, assigned, day, request);
    _requireCorrectionReviewScope(school, assigned, day, request);
    final visible = raw.take(_reviewCorrectionPageSize).toList(growable: false);
    return AttendanceCorrectionReviewPage._(
      List.unmodifiable(visible.map(AttendanceCorrectionReviewRow._)),
      raw.length > _reviewCorrectionPageSize
          ? AttendanceCorrectionReviewCursor._(day, visible.last._recordId)
          : null,
    );
  });
}

Object _correctionReviewNullableString(_StaffCategoryWire reader) {
  reader._space();
  if (!reader._wire.startsWith('null', reader._at)) return reader._string();
  reader._at += 4;
  return _reviewCorrectionNull;
}

List<AttendanceCorrection> _parseCorrectionReviewPage(
  Object? raw,
  String? after,
) {
  if (raw is! String) throw _invalid;
  final reader = _StaffCategoryWire(raw);
  reader._require(0x5b);
  final rows = <AttendanceCorrection>[];
  var previous = after;
  if (!reader._take(0x5d)) {
    do {
      if (rows.length > _reviewCorrectionPageSize) throw _invalid;
      final fields = reader._object(
        11,
        (name) => switch (name) {
          'id' ||
          'studentId' ||
          'originalStatus' ||
          'requestedStatus' ||
          'state' ||
          'reason' => reader._string(),
          'studentName' ||
          'decisionReason' => _correctionReviewNullableString(reader),
          'revision' || 'originalRevision' => reader._revision(),
          'canDecide' => reader._boolean(),
          _ => throw _invalid,
        },
      );
      for (final key in ['studentName', 'decisionReason']) {
        if (identical(fields[key], _reviewCorrectionNull)) fields[key] = null;
      }
      final row = AttendanceCorrection._parse(fields);
      if ((row.state != AttendanceCorrectionState.pending &&
              fields['canDecide'] != false) ||
          (previous != null && row._recordId.compareTo(previous) <= 0)) {
        throw _invalid;
      }
      previous = row._recordId;
      rows.add(row);
    } while (reader._take(0x2c));
    reader._require(0x5d);
  }
  reader._end();
  return rows;
}
