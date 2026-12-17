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

/// One day and academic year from a school- and session-scoped source list.
sealed class AttendancePointSelection {
  const AttendancePointSelection._(this._scope, this._cursor, this.date);

  final _FamilyAttendanceScope _scope;
  final String _cursor;
  final DateTime date;

  String? get _upperBound {
    final year = BigInt.parse(
      _cursor.substring(11).replaceAll('-', ''),
      radix: 16,
    );
    final next = year + BigInt.one;
    if (next == (BigInt.one << 128)) return null;
    final code = next.toRadixString(16).padLeft(32, '0');
    // The native query excludes the upper bound and orders UUID bytes descending.
    final parts = [
      code.substring(0, 8),
      code.substring(8, 12),
      code.substring(12, 16),
      code.substring(16, 20),
      code.substring(20),
    ];
    return '${_schoolDatePath(date)}~${parts.join('-')}';
  }
}

class OwnAttendancePointSelection extends AttendancePointSelection {
  const OwnAttendancePointSelection._(super._scope, super._cursor, super.date)
    : super._();
}

class LinkedAttendancePointSelection extends AttendancePointSelection {
  const LinkedAttendancePointSelection._(
    super._scope,
    super._cursor,
    super.date,
    this._child,
  ) : super._();

  final AttendanceChild _child;
}

class FamilyAttendanceRecord {
  const FamilyAttendanceRecord._(
    this._cursor,
    this.date,
    this.status,
    this.classLabel,
    this.section,
    this.yearLabel,
    this.ownPoint,
    this.linkedPoint,
  );

  final String _cursor;
  String get _yearId => _cursor.substring(11);

  final DateTime date;
  final AttendanceStatus status;
  final String classLabel;
  final String section;
  final String yearLabel;
  final OwnAttendancePointSelection? ownPoint;
  final LinkedAttendancePointSelection? linkedPoint;

  static FamilyAttendanceRecord _parse(
    SchoolCalendarRange range,
    Map<String, Object?> row, {
    _FamilyAttendanceScope? ownScope,
    AttendanceChild? child,
  }) {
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
      ownScope == null
          ? null
          : OwnAttendancePointSelection._(ownScope, cursor, date),
      child == null
          ? null
          : LinkedAttendancePointSelection._(child._scope, cursor, date, child),
    );
  }
}

class FamilyAttendancePage {
  const FamilyAttendancePage._(
    this.verifiedChildName,
    this.records,
    this.next,
    this.sourcePageCursor,
  );

  final String? verifiedChildName;
  final List<FamilyAttendanceRecord> records;
  final FamilyAttendanceCursor? next;
  final FamilyAttendanceCursor? sourcePageCursor;

  /// Summary of these verified records only, not all dates in the range.
  Map<AttendanceStatus, int> get pageStatusCounts =>
      attendancePageStatusCounts(records.map((record) => record.status));
}

/// The exact current mark and, only for a successful linked-child read, its name.
typedef FamilyAttendancePointRead = ({
  FamilyAttendanceRecord? mark,
  String? verifiedChildName,
});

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

  Future<String> _verifiedAttendanceChild(
    SchoolMembership school,
    _FamilyAttendanceScope scope,
    AttendanceChild child,
    CancelToken? cancel, {
    bool requireCompleteResponse = false,
  }) async {
    final proof = await _readLinkedChildren(
      school,
      after: child._after,
      cancel: cancel,
      requireCompleteResponse: requireCompleteResponse,
    );
    if (scope != _familyAttendanceScope(school) ||
        proof.familyAccess?._scope != _familyScope(school)) {
      throw _forbidden;
    }
    final exact = proof.children
        .where((row) => row._studentId == child._studentId)
        .firstOrNull;
    if (exact == null) throw _forbidden;
    return exact.displayName;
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
    final root = '/api/v1/schools/${school.id}/my-attendance';
    String path = root;
    if (child == null) {
      final student = await myStudent(school, cancel: cancel);
      if (student._scope != _studentHomeworkScope(school)) throw _forbidden;
    } else {
      await _verifiedAttendanceChild(school, scope, child, cancel);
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
      requireCompleteResponse: true,
      parse: (row) => FamilyAttendanceRecord._parse(
        range,
        row,
        ownScope: child == null ? scope : null,
        child: child,
      ),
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
    // The native attendance query can return no rows if a link disappears
    // after the initial authorization check. Confirm the same chooser page
    // and child again before displaying either records or a known-empty page.
    final verifiedChildName = child == null
        ? null
        : await _verifiedAttendanceChild(school, scope, child, cancel);
    if (scope != _familyAttendanceScope(school)) throw _forbidden;
    if (cancel?.isCancelled ?? false) throw _unavailable;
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
      after,
    );
  }

  /// One fresh current-own read for that school, civil day and year, never a
  /// retry, list scan, or claim that the person's linked student is unchanged.
  Future<FamilyAttendanceRecord?> ownAttendancePoint(
    SchoolMembership school,
    OwnAttendancePointSelection selection, {
    CancelToken? cancel,
  }) async => (await _attendancePoint(school, selection, cancel: cancel)).mark;

  /// The existing native exact-child list with a one-row civil-day/year bound.
  Future<FamilyAttendancePointRead> linkedAttendancePoint(
    SchoolMembership school,
    AttendanceChild child,
    LinkedAttendancePointSelection selection, {
    CancelToken? cancel,
  }) async {
    if (!identical(child, selection._child)) throw _forbidden;
    return _attendancePoint(school, selection, child: child, cancel: cancel);
  }

  Future<FamilyAttendancePointRead> _attendancePoint(
    SchoolMembership school,
    AttendancePointSelection selection, {
    AttendanceChild? child,
    CancelToken? cancel,
  }) async {
    final request = cancel ?? CancelToken();
    bool sameScope() => selection._scope == _familyAttendanceScope(school);
    if (!sameScope()) throw _forbidden;
    if (request.isCancelled) throw _unavailable;
    if (child == null) {
      final student = await myStudent(school, cancel: request);
      if (!sameScope() || student._scope != _studentHomeworkScope(school)) {
        throw _forbidden;
      }
    } else {
      await _verifiedAttendanceChild(school, selection._scope, child, request);
    }
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    } catch (_) {
      throw _unavailable;
    }
    void ensureCurrent() {
      if (!sameScope() || !_session.isCurrent(lease)) {
        if (!request.isCancelled) request.cancel();
        throw _signedOut;
      }
      if (request.isCancelled) throw _unavailable;
    }

    ensureCurrent();
    final date = _schoolDatePath(selection.date);
    final root = '/api/v1/schools/${school.id}/my-attendance';
    final path = child == null ? root : '$root/children/${child._studentId}';
    try {
      final response = await _dio.get<ResponseBody>(
        path,
        queryParameters: {
          'from': date,
          'to': date,
          'limit': 1,
          'after': ?selection._upperBound,
        },
        cancelToken: request,
        options: Options(
          responseType: ResponseType.stream,
          receiveDataWhenStatusError: false,
          followRedirects: false,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      ensureCurrent();
      final body = response.data;
      final contentType = response.headers[Headers.contentTypeHeader];
      final cacheControl = response.headers.map.entries
          .where((header) => header.key.toLowerCase() == 'cache-control')
          .expand((header) => header.value)
          .toList();
      // Both native attendance routes return one bare no-store policy.
      // A current guardian link cannot vouch for a cached attendance mark.
      if (response.statusCode != 200 ||
          cacheControl.length != 1 ||
          cacheControl.single.trim().toLowerCase() != 'no-store' ||
          response.headers.map.keys.any(
            (header) => header.toLowerCase() == 'content-range',
          ) ||
          contentType == null ||
          contentType.length != 1 ||
          !RegExp(
            r'^application/json(?:\s*;|$)',
            caseSensitive: false,
          ).hasMatch(contentType.single) ||
          body == null) {
        request.cancel();
        throw _invalid;
      }
      final payload = jsonDecode(
        await readBoundedUtf8Body(
          body.stream,
          maxBytes: 8192,
          ensureCurrent: ensureCurrent,
          abort: () {
            if (!request.isCancelled) request.cancel();
          },
        ),
      );
      ensureCurrent();
      if (payload is! List<Object?> || payload.length > 1) throw _invalid;
      FamilyAttendanceRecord? mark;
      if (payload.isNotEmpty) {
        final row = payload.single;
        if (row is! Map<String, Object?>) throw _invalid;
        final candidate = FamilyAttendanceRecord._parse(
          SchoolCalendarRange._(selection.date, selection.date),
          row,
        );
        if (candidate._cursor == selection._cursor) mark = candidate;
      }
      String? verifiedChildName;
      if (child != null) {
        // An authorized query can observe a removed link as no rows. Recheck
        // the original child after the read even for inconclusive results.
        verifiedChildName = await _verifiedAttendanceChild(
          school,
          selection._scope,
          child,
          request,
          requireCompleteResponse: true,
        );
        ensureCurrent();
      }
      return (
        mark: mark,
        verifiedChildName: mark == null ? null : verifiedChildName,
      );
    } on DioException catch (error) {
      ensureCurrent();
      throw switch (error.response?.statusCode) {
        401 => _signedOut,
        403 || 404 => _forbidden,
        _ => _unavailable,
      };
    } on FormatException {
      throw _invalid;
    }
  }
}
