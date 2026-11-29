part of 'school_directory.dart';

typedef _FamilyAttendanceScope = (
  Object authority,
  String school,
  int account,
  int foreground,
);

/// Exact child selection from a bounded private chooser, not a caller-owned ID.
class AttendanceChild {
  const AttendanceChild._(
    this._scope,
    this._studentId,
    this._after,
    this.displayName,
  );
  final _FamilyAttendanceScope _scope;
  final String _studentId;
  final LinkedChildCursor? _after;
  final String displayName;
}

class AttendanceChildCursor {
  const AttendanceChildCursor._(this._scope, this._after);
  final _FamilyAttendanceScope _scope;
  final LinkedChildCursor _after;
}

class AttendanceChildrenPage {
  const AttendanceChildrenPage._(this.children, this.next);
  final List<AttendanceChild> children;
  final AttendanceChildCursor? next;
}

class FamilyAttendanceCursor {
  const FamilyAttendanceCursor._(
    this._scope,
    this._studentId,
    this._range,
    this._token,
  );
  final _FamilyAttendanceScope _scope;
  final String? _studentId;
  final SchoolCalendarRange _range;
  final String _token;
}

class FamilyAttendanceRecord {
  const FamilyAttendanceRecord._(
    this._cursor,
    this.date,
    this.status,
    this.classLabel,
    this.section,
    this.yearLabel,
  );

  final String _cursor;
  String get _yearId => _cursor.substring(11);

  final DateTime date;
  final AttendanceStatus status;
  final String classLabel;
  final String section;
  final String yearLabel;

  static FamilyAttendanceRecord _parse(
    SchoolCalendarRange range,
    Map<String, Object?> row,
  ) {
    final date = _date(row, 'date');
    final cursor = _field(row, 'cursor', 47);
    if (date.isBefore(range.from) ||
        date.isAfter(range.to) ||
        cursor.length != 47 ||
        !cursor.startsWith('${_schoolDatePath(date)}~') ||
        !_uuid.hasMatch(cursor.substring(11))) {
      throw _invalid;
    }
    final status = switch (row['status']) {
      'PRESENT' => AttendanceStatus.present,
      'ABSENT' => AttendanceStatus.absent,
      'LATE' => AttendanceStatus.late,
      'EXCUSED' => AttendanceStatus.excused,
      _ => throw _invalid,
    };
    return FamilyAttendanceRecord._(
      cursor,
      date,
      status,
      _field(row, 'classLabel', 100),
      _field(row, 'section', 80),
      _field(row, 'yearLabel', 100),
    );
  }
}

class FamilyAttendancePage {
  const FamilyAttendancePage._(this.verifiedChildName, this.records, this.next);

  final String? verifiedChildName;
  final List<FamilyAttendanceRecord> records;
  final FamilyAttendanceCursor? next;

  /// Summary of these verified records only, not all dates in the range.
  Map<AttendanceStatus, int> get pageStatusCounts =>
      attendancePageStatusCounts(records.map((record) => record.status));
}

extension FamilyAttendanceDirectory on SchoolDirectory {
  _FamilyAttendanceScope _familyAttendanceScope(SchoolMembership school) => (
    _familyAttendanceAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<AttendanceChildrenPage> attendanceChildren(
    SchoolMembership school, {
    AttendanceChildCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _familyAttendanceScope(school);
    if (after != null && after._scope != scope) throw _forbidden;
    final page = await myChildren(school, after: after?._after, cancel: cancel);
    if (scope != _familyAttendanceScope(school)) throw _forbidden;
    return AttendanceChildrenPage._(
      List.unmodifiable(
        page.children.map(
          (child) => AttendanceChild._(
            scope,
            child._studentId,
            after?._after,
            child.displayName,
          ),
        ),
      ),
      page.next == null ? null : AttendanceChildCursor._(scope, page.next!),
    );
  }

  Future<FamilyAttendancePage> familyAttendance(
    SchoolMembership school,
    SchoolCalendarRange range, {
    AttendanceChild? child,
    FamilyAttendanceCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _familyAttendanceScope(school);
    if ((child != null && child._scope != scope) ||
        (after != null &&
            (after._scope != scope ||
                after._studentId != child?._studentId ||
                after._range != range))) {
      throw _forbidden;
    }
    String? verifiedChildName;
    final root = '/api/v1/schools/${school.id}/my-attendance';
    String path = root;
    if (child == null) {
      final student = await myStudent(school, cancel: cancel);
      if (student._scope != _studentHomeworkScope(school)) throw _forbidden;
    } else {
      final proof = await myChildren(
        school,
        after: child._after,
        cancel: cancel,
      );
      if (proof.familyAccess?._scope != _familyScope(school)) throw _forbidden;
      for (final row in proof.children) {
        if (row._studentId == child._studentId) {
          verifiedChildName = row.displayName;
        }
      }
      if (verifiedChildName == null) throw _forbidden;
      path = '$root/children/${child._studentId}';
    }
    if (scope != _familyAttendanceScope(school)) throw _forbidden;
    final records = await _get(
      path,
      query: {
        'from': _schoolDatePath(range.from),
        'to': _schoolDatePath(range.to),
        'limit': SchoolDirectory.pageSize,
        'after': ?after?._token,
      },
      cancel: cancel,
      badRequest: _invalidDate,
      parse: (row) => FamilyAttendanceRecord._parse(range, row),
    );
    if (scope != _familyAttendanceScope(school)) throw _forbidden;
    if (records.length > SchoolDirectory.pageSize) throw _invalid;
    var previous = after?._token;
    for (final record in records) {
      // Canonical ISO dates and UUIDs preserve the API's descending keyset order.
      if (previous != null && record._cursor.compareTo(previous) >= 0) {
        throw _invalid;
      }
      previous = record._cursor;
    }
    if (!familyAttendanceYearLabelsCoherent(
      records.map((row) => (yearId: row._yearId, label: row.yearLabel)),
    )) {
      throw _invalid;
    }
    return FamilyAttendancePage._(
      verifiedChildName,
      List.unmodifiable(records),
      records.length == SchoolDirectory.pageSize
          ? FamilyAttendanceCursor._(
              scope,
              child?._studentId,
              range,
              records.last._cursor,
            )
          : null,
    );
  }
}
