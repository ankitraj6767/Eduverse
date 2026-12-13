part of 'school_directory.dart';

const _staffCoverPage = 15;
final _staffCoverAttempts = Expando<_StaffCoverAttempts>(
  'reviewed cover attempts',
);

enum StaffCoverWriteOutcome {
  recorded,
  observed,
  uncertain,
  conflict,
  denied,
  notSent,
}

final class _StaffCoverAttempts {
  _StaffCoverAttempts(this.generation);
  final int generation;
  final keys = <(String, String, String)>{};
}

final class StaffCoverDraft {
  const StaffCoverDraft._(
    this._id,
    this._candidate,
    this.teacher,
    this._state,
    this._revision,
  );
  final String _id, _candidate, teacher, _state;
  final int _revision;

  bool _sameCandidate(StaffCoverDraft other) =>
      _id == other._id &&
      _candidate == other._candidate &&
      teacher == other.teacher;
}

final class StaffCoverAssignmentPage {
  const StaffCoverAssignmentPage._(
    this._scope,
    this._zone,
    this._cursor,
    this.drafts,
    this.assigned,
  );
  final _StaffCoverOccurrence _scope;
  final String _zone;
  final String? _cursor;
  final List<StaffCoverDraft> drafts;
  final List<StaffCoverDraft> assigned;
  bool get hasNext => _cursor != null;
}

final class ReviewedStaffCoverAssignment {
  ReviewedStaffCoverAssignment._(
    this._scope,
    this._zone,
    this._original, {
    this.cancelsAssignment = false,
  });
  final _StaffCoverOccurrence _scope;
  final String _zone;
  final StaffCoverDraft _original;
  final bool cancelsAssignment;
  String get _target => cancelsAssignment ? 'CANCELLED' : 'ASSIGNED';
  bool _started = false, _sent = false;
  String get teacher => _original.teacher;
  String get timezone => _zone;
}

typedef _StaffCoverOccurrence = (
  _TimetableScope scope,
  String term,
  String period,
  DateTime day,
);

typedef StaffRecordedCoverRow = ({
  DateTime day,
  String timezone,
  bool cancelled,
});
typedef StaffRecordedCoverPage = ({
  List<StaffRecordedCoverRow> rows,
  bool hasMore,
});

extension StaffCoverAssignmentDirectory on SchoolDirectory {
  bool canReadStaffCoverRecords(SchoolMembership school) =>
      school.permissions.contains('timetable_substitutions.read');

  bool canAssignStaffCover(SchoolMembership school) =>
      canReadStaffCoverRecords(school) &&
      school.permissions.contains('timetable_substitutions.publish');

  _StaffCoverOccurrence _staffCoverScope(
    SchoolMembership school,
    AssignedClass course,
    TimetablePeriod period,
    DateTime day,
    CancelToken cancel, {
    bool readOnly = false,
  }) {
    _assignedPath(school, course);
    if (cancel.isCancelled) throw _unavailable;
    final scope = _timetableScope(school, course);
    if (_session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        !(readOnly
            ? canReadStaffCoverRecords(school)
            : canAssignStaffCover(school)) ||
        period._term._scope != scope) {
      throw _forbidden;
    }
    final local = period._term.weeklyPlanDate(_schoolDatePath(day));
    if (local == null || local.weekday != period.weekday) throw _invalidDate;
    return (scope, period._term._entityId, period._entityId, local);
  }

  String _staffCoverPath(
    SchoolMembership school,
    AssignedClass course,
    _StaffCoverOccurrence scope,
  ) =>
      '/api/v1/schools/${school.id}/academic-years/${course.yearId}'
      '/classes/${course.classId}/terms/${scope.$2}/timetable/${scope.$3}'
      '/substitutions/${_schoolDatePath(scope.$4)}';

  Future<void> _proveStaffCover(
    SchoolMembership school,
    AssignedClass course,
    TimetablePeriod period,
    _StaffCoverOccurrence scope,
    CancelToken cancel, {
    bool readOnly = false,
  }) async {
    bool permitted(SchoolMembership entry) =>
        readOnly ? canReadStaffCoverRecords(entry) : canAssignStaffCover(entry);
    void check() {
      if (_staffCoverScope(
            school,
            course,
            period,
            scope.$4,
            cancel,
            readOnly: readOnly,
          ) !=
          scope) {
        throw _forbidden;
      }
    }

    check();
    final assignments = await _readAssignedClasses(
      school,
      cancel: cancel,
      exactReviewProof: true,
    );
    check();
    final matches = assignments.where(
      (entry) =>
          entry.yearId == course.yearId && entry.classId == course.classId,
    );
    if (readOnly && matches.length != 1) throw _forbidden;
    final current = matches.firstOrNull;
    if (current == null ||
        current.label != course.label ||
        current.section != course.section ||
        current.yearLabel != course.yearLabel ||
        scope.$4.isBefore(current.startsOn) ||
        scope.$4.isAfter(current.endsOn)) {
      throw _forbidden;
    }
    final schools = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    );
    check();
    final selected = schools.where((entry) => entry.id == school.id);
    if ((readOnly && selected.length != 1) || !selected.any(permitted)) {
      throw _forbidden;
    }
  }

  Future<T> _staffCoverGet<T>(
    String path,
    CancelToken cancel,
    T Function(_StaffCategoryWire) parse, {
    Map<String, Object>? query,
    int bytes = 4096,
  }) => _read(
    path,
    query: query,
    cancel: cancel,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: bytes,
    parse: (body) {
      if (body is! String) throw _invalid;
      final wire = _StaffCategoryWire(body);
      final value = parse(wire);
      wire._end();
      return value;
    },
  );

  Future<String> _staffCoverContext(
    String path,
    AssignedClass course,
    TimetablePeriod period,
    _StaffCoverOccurrence scope,
    CancelToken cancel,
  ) => _staffCoverGet('$path/context', cancel, (wire) {
    final row = wire._object(
      7,
      (key) => switch (key) {
        'coverOn' ||
        'startsAt' ||
        'endsAt' ||
        'timezone' ||
        'classLabel' ||
        'subjectLabel' => wire._string(),
        'canDraftHere' => wire._boolean(),
        _ => throw _invalid,
      },
    );
    if (_date(row, 'coverOn') != scope.$4 ||
        _clock(row, 'startsAt') != period.startsAt ||
        _clock(row, 'endsAt') != period.endsAt ||
        row['classLabel'] != course.label ||
        row['subjectLabel'] != period.subjectLabel) {
      throw _invalid;
    }
    return _lessonPlanZone(row, 'timezone');
  });

  /// Current recorded dispositions on one already selected timetable slot.
  /// Retained rows are not evidence that a lesson actually took place.
  Future<StaffRecordedCoverPage> staffRecordedCover(
    SchoolMembership school,
    AssignedClass course,
    TimetablePeriod period,
    DateTime day, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) {
    Future<StaffRecordedCoverPage> read() async {
      final scope = _staffCoverScope(
        school,
        course,
        period,
        day,
        request,
        readOnly: true,
      );
      final path = _staffCoverPath(school, course, scope);
      await _proveStaffCover(
        school,
        course,
        period,
        scope,
        request,
        readOnly: true,
      );
      final evidence = await _staffCoverGet(
        path,
        request,
        (wire) {
          wire._require(0x5b);
          final records = <StaffRecordedCoverRow>[];
          String? previous;
          var total = 0;
          var live = 0;
          if (!wire._take(0x5d)) {
            do {
              if (++total > _staffCoverPage + 1) throw _invalid;
              final (row, timezone) = _readStaffCoverRow(wire, scope.$4);
              if (previous != null && row._id.compareTo(previous) <= 0) {
                throw _invalid;
              }
              previous = row._id;
              if (row._state != 'CANCELLED' && ++live > 1) throw _invalid;
              final wasAssigned =
                  row._state == 'ASSIGNED' ||
                  (row._state == 'CANCELLED' && row._revision == 2);
              if (total <= _staffCoverPage && wasAssigned) {
                records.add((
                  day: scope.$4,
                  timezone: timezone,
                  cancelled: row._state == 'CANCELLED',
                ));
              }
            } while (wire._take(0x2c));
            wire._require(0x5d);
          }
          return (
            rows: List<StaffRecordedCoverRow>.unmodifiable(records),
            hasMore: total > _staffCoverPage,
          );
        },
        query: {'limit': _staffCoverPage + 1},
        bytes: 32768,
      );
      await _proveStaffCover(
        school,
        course,
        period,
        scope,
        request,
        readOnly: true,
      );
      return evidence;
    }

    return read().timeout(
      const Duration(seconds: 15),
      onTimeout: () {
        if (!request.isCancelled) request.cancel();
        throw _unavailable;
      },
    );
  });

  Future<StaffCoverAssignmentPage> staffCoverDrafts(
    SchoolMembership school,
    AssignedClass course,
    TimetablePeriod period,
    DateTime day, {
    StaffCoverAssignmentPage? nextFrom,
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final scope = _staffCoverScope(school, course, period, day, request);
    final path = _staffCoverPath(school, course, scope);
    final after = nextFrom?._cursor;
    if (nextFrom != null && (nextFrom._scope != scope || after == null)) {
      throw _forbidden;
    }
    await _proveStaffCover(school, course, period, scope, request);
    final zone = await _staffCoverContext(path, course, period, scope, request);
    if (nextFrom != null && nextFrom._zone != zone) throw _invalid;
    final rows = await _staffCoverGet(
      path,
      request,
      (wire) {
        wire._require(0x5b);
        final rows = <StaffCoverDraft>[];
        var preceding = after;
        if (!wire._take(0x5d)) {
          do {
            if (rows.length == _staffCoverPage + 1) throw _invalid;
            final row = _parseStaffCoverRow(wire, scope.$4, zone);
            if (preceding != null && row._id.compareTo(preceding) <= 0) {
              throw _invalid;
            }
            rows.add(row);
            preceding = row._id;
          } while (wire._take(0x2c));
          wire._require(0x5d);
        }
        if (rows.where((row) => row._state != 'CANCELLED').length > 1) {
          throw _invalid;
        }
        return rows;
      },
      query: {'limit': _staffCoverPage + 1, 'after': ?after},
      bytes: 32768,
    );
    await _proveStaffCover(school, course, period, scope, request);
    final visible = rows.take(_staffCoverPage);
    return StaffCoverAssignmentPage._(
      scope,
      zone,
      rows.length > _staffCoverPage ? rows[_staffCoverPage - 1]._id : null,
      List.unmodifiable(visible.where((row) => row._state == 'DRAFT')),
      List.unmodifiable(visible.where((row) => row._state == 'ASSIGNED')),
    );
  });

  Future<ReviewedStaffCoverAssignment> reviewStaffCoverDraft(
    SchoolMembership school,
    AssignedClass course,
    TimetablePeriod period,
    StaffCoverAssignmentPage page,
    StaffCoverDraft selected, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    if (!page.drafts.contains(selected)) throw _forbidden;
    final review = ReviewedStaffCoverAssignment._(
      page._scope,
      page._zone,
      selected,
    );
    await _proveReviewableStaffCover(school, course, period, review, request);
    return review;
  });

  Future<ReviewedStaffCoverAssignment> reviewStaffCoverCancellation(
    SchoolMembership school,
    AssignedClass course,
    TimetablePeriod period,
    StaffCoverAssignmentPage page,
    StaffCoverDraft selected, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    if (!page.assigned.any((row) => identical(row, selected))) throw _forbidden;
    final review = ReviewedStaffCoverAssignment._(
      page._scope,
      page._zone,
      selected,
      cancelsAssignment: true,
    );
    await _proveReviewableStaffCover(school, course, period, review, request);
    return review;
  });

  Future<void> _proveReviewableStaffCover(
    SchoolMembership school,
    AssignedClass course,
    TimetablePeriod period,
    ReviewedStaffCoverAssignment review,
    CancelToken cancel,
  ) async {
    final scope = review._scope;
    await _proveStaffCover(school, course, period, scope, cancel);
    final path = _staffCoverPath(school, course, scope);
    final zone = await _staffCoverContext(path, course, period, scope, cancel);
    if (zone != review._zone) throw _invalid;
    final row = await _staffCoverGet(
      '$path/${review._original._id}',
      cancel,
      (wire) => _parseStaffCoverRow(wire, scope.$4, zone),
    );
    if (!review._original._sameCandidate(row) ||
        row._state != (review.cancelsAssignment ? 'ASSIGNED' : 'DRAFT') ||
        row._revision != (review.cancelsAssignment ? 1 : 0) ||
        row._revision != review._original._revision) {
      throw _invalid;
    }
    await _staffCoverGet<void>('$path/${row._id}/actions', cancel, (wire) {
      final actions = wire._object(
        2,
        (key) => switch (key) {
          'canAssign' || 'canCancel' => wire._boolean(),
          _ => throw _invalid,
        },
      );
      if (actions[review.cancelsAssignment ? 'canCancel' : 'canAssign'] !=
          true) {
        throw _forbidden;
      }
    });
    await _proveStaffCover(school, course, period, scope, cancel);
  }

  Future<bool> _readReviewedCoverState(
    SchoolMembership school,
    AssignedClass course,
    TimetablePeriod period,
    ReviewedStaffCoverAssignment review,
    CancelToken cancel,
  ) async {
    final scope = review._scope;
    await _proveStaffCover(school, course, period, scope, cancel);
    final path = _staffCoverPath(school, course, scope);
    final zone = await _staffCoverContext(path, course, period, scope, cancel);
    if (zone != review._zone) throw _invalid;
    final row = await _staffCoverGet(
      '$path/${review._original._id}',
      cancel,
      (wire) => _parseStaffCoverRow(wire, scope.$4, zone),
    );
    await _proveStaffCover(school, course, period, scope, cancel);
    return review._original._sameCandidate(row) &&
        row._state == review._target &&
        row._revision == review._original._revision + 1;
  }

  Future<StaffCoverWriteOutcome> assignReviewedStaffCover(
    SchoolMembership school,
    AssignedClass course,
    TimetablePeriod period,
    ReviewedStaffCoverAssignment review, {
    required CancelToken cancel,
  }) async {
    if (review.cancelsAssignment) return StaffCoverWriteOutcome.notSent;
    return _changeReviewedStaffCover(school, course, period, review, cancel);
  }

  Future<StaffCoverWriteOutcome> cancelReviewedStaffCover(
    SchoolMembership school,
    AssignedClass course,
    TimetablePeriod period,
    ReviewedStaffCoverAssignment review, {
    required CancelToken cancel,
  }) async {
    if (!review.cancelsAssignment) return StaffCoverWriteOutcome.notSent;
    return _changeReviewedStaffCover(school, course, period, review, cancel);
  }

  Future<StaffCoverWriteOutcome> _changeReviewedStaffCover(
    SchoolMembership school,
    AssignedClass course,
    TimetablePeriod period,
    ReviewedStaffCoverAssignment review,
    CancelToken cancel,
  ) async {
    if (review._started) {
      return review._sent
          ? StaffCoverWriteOutcome.uncertain
          : StaffCoverWriteOutcome.notSent;
    }
    review._started = true;
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        await _proveReviewableStaffCover(
          school,
          course,
          period,
          review,
          request,
        );
        final lease = await _session.access();
        void current() {
          if (_staffCoverScope(
                    school,
                    course,
                    period,
                    review._scope.$4,
                    request,
                  ) !=
                  review._scope ||
              !_session.isCurrent(lease)) {
            throw _signedOut;
          }
        }

        current();
        var attempts = _staffCoverAttempts[this];
        if (attempts == null || attempts.generation != _session.generation) {
          attempts = _StaffCoverAttempts(_session.generation);
          _staffCoverAttempts[this] = attempts;
        }
        // A lost receipt cannot create a retry, including when the pane reopens.
        if (attempts.keys.length >= 512 ||
            !attempts.keys.add((
              school.id,
              review._original._id,
              review._target,
            ))) {
          return StaffCoverWriteOutcome.notSent;
        }
        review._sent = true;
        final path = _staffCoverPath(school, course, review._scope);
        final reply = await _dio.put<ResponseBody>(
          '$path/${review._original._id}/state',
          data: {
            'state': review._target,
            'expectedRevision': review._original._revision,
          },
          cancelToken: request,
          options: Options(
            followRedirects: false,
            responseType: ResponseType.stream,
            receiveDataWhenStatusError: false,
            validateStatus: (status) => status == 200,
            contentType: Headers.jsonContentType,
            headers: {
              'Authorization': 'Bearer ${lease.token}',
              'Accept': 'application/json',
              'Cache-Control': 'no-store',
            },
          ),
        );
        current();
        final body = reply.data;
        if (body == null || !_staffFollowupPrivateReceipt(reply.headers)) {
          throw _invalid;
        }
        final wire = _StaffCategoryWire(
          await readBoundedUtf8Body(
            body.stream,
            maxBytes: 2048,
            ensureCurrent: current,
            abort: request.cancel,
          ),
        );
        final receipt = wire._object(
          3,
          (key) => switch (key) {
            'id' || 'state' => wire._string(),
            'revision' => wire._revision(),
            _ => throw _invalid,
          },
        );
        wire._end();
        if (_id(receipt) != review._original._id ||
            receipt['state'] != review._target ||
            receipt['revision'] != review._original._revision + 1) {
          throw _invalid;
        }
        if (!await _readReviewedCoverState(
          school,
          course,
          period,
          review,
          request,
        )) {
          throw _invalid;
        }
        current();
        return StaffCoverWriteOutcome.recorded;
      });
    } on DirectoryFailure catch (failure) {
      if (failure.kind == DirectoryFailureKind.forbidden ||
          failure.kind == DirectoryFailureKind.signInRequired) {
        return StaffCoverWriteOutcome.denied;
      }
      return review._sent
          ? StaffCoverWriteOutcome.uncertain
          : StaffCoverWriteOutcome.notSent;
    } on DioException catch (failure) {
      final status = failure.response?.statusCode;
      if (status == 401 || status == 403 || status == 404) {
        return StaffCoverWriteOutcome.denied;
      }
      if (status == 409) return StaffCoverWriteOutcome.conflict;
      return review._sent
          ? StaffCoverWriteOutcome.uncertain
          : StaffCoverWriteOutcome.notSent;
    } catch (_) {
      return review._sent
          ? StaffCoverWriteOutcome.uncertain
          : StaffCoverWriteOutcome.notSent;
    }
  }

  Future<StaffCoverWriteOutcome> checkStaffCoverAssignment(
    SchoolMembership school,
    AssignedClass course,
    TimetablePeriod period,
    ReviewedStaffCoverAssignment review, {
    required CancelToken cancel,
  }) async {
    if (review.cancelsAssignment) return StaffCoverWriteOutcome.notSent;
    return _checkReviewedStaffCover(school, course, period, review, cancel);
  }

  Future<StaffCoverWriteOutcome> checkStaffCoverCancellation(
    SchoolMembership school,
    AssignedClass course,
    TimetablePeriod period,
    ReviewedStaffCoverAssignment review, {
    required CancelToken cancel,
  }) async {
    if (!review.cancelsAssignment) return StaffCoverWriteOutcome.notSent;
    return _checkReviewedStaffCover(school, course, period, review, cancel);
  }

  Future<StaffCoverWriteOutcome> _checkReviewedStaffCover(
    SchoolMembership school,
    AssignedClass course,
    TimetablePeriod period,
    ReviewedStaffCoverAssignment review,
    CancelToken cancel,
  ) async {
    if (!review._sent) return StaffCoverWriteOutcome.notSent;
    try {
      final observed = await _withStaffFollowupTransport(
        cancel,
        (request) =>
            _readReviewedCoverState(school, course, period, review, request),
      );
      return observed
          ? StaffCoverWriteOutcome.observed
          : StaffCoverWriteOutcome.uncertain;
    } on DirectoryFailure catch (failure) {
      if (failure.kind == DirectoryFailureKind.forbidden ||
          failure.kind == DirectoryFailureKind.signInRequired) {
        return StaffCoverWriteOutcome.denied;
      }
      return StaffCoverWriteOutcome.uncertain;
    }
  }
}

StaffCoverDraft _parseStaffCoverRow(
  _StaffCategoryWire wire,
  DateTime date,
  String zone,
) {
  final (row, savedZone) = _readStaffCoverRow(wire, date);
  if (savedZone != zone) throw _invalid;
  return row;
}

(StaffCoverDraft, String) _readStaffCoverRow(
  _StaffCategoryWire wire,
  DateTime date,
) {
  final row = wire._object(
    7,
    (key) => switch (key) {
      'id' ||
      'candidateId' ||
      'candidateLabel' ||
      'coverOn' ||
      'timezone' ||
      'state' => wire._string(),
      'revision' => wire._revision(),
      _ => throw _invalid,
    },
  );
  if (_date(row, 'coverOn') != date) throw _invalid;
  final timezone = _lessonPlanZone(row, 'timezone');
  final state = _field(row, 'state', 16);
  final revision = row['revision'];
  final known = switch ((state, revision)) {
    ('DRAFT', 0) ||
    ('ASSIGNED', 1) ||
    ('CANCELLED', 1) ||
    ('CANCELLED', 2) => true,
    _ => false,
  };
  if (!known) throw _invalid;
  return (
    StaffCoverDraft._(
      _id(row),
      _id(row, 'candidateId'),
      _field(row, 'candidateLabel', 100),
      state,
      revision as int,
    ),
    timezone,
  );
}
