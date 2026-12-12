part of 'school_directory.dart';

extension PrivateGraduationCancellationGrant on SchoolMembership {
  bool get canReviewPrivateGraduationCancellation =>
      canReadKnownStudentGraduation &&
      (permissions.contains('graduation.draft') ||
          permissions.contains('graduation.release'));
}

enum PrivateGraduationCancellation { notSent, unconfirmed, cancelled, observed }

/// The exact pending record reviewed in this authenticated learner pane.
final class PrivateGraduationCancelReview {
  PrivateGraduationCancelReview._(this._student, this._record);
  final StudentPlacementLink _student;
  final StudentGraduationRecord _record;
  bool _started = false, _sent = false;

  String get academicYearLabel => _record.academicYearLabel;
  String get classLabel => _record.classLabel;
  String get section => _record.section;
  DateTime get draftedOn => _record.draftedOn;
}

final class _GraduationCancelAttempts {
  _GraduationCancelAttempts(this.generation);
  final int generation;
  final records = <(String, String, String)>{};
}

final _graduationCancelAttempts = Expando<_GraduationCancelAttempts>();

extension PrivateGraduationCancellationDirectory on SchoolDirectory {
  String _graduationCancelPath(
    SchoolMembership school,
    StudentPlacementLink student,
  ) => '/api/v1/schools/${school.id}/students/${student._studentId}/graduation';

  void _requireGraduationCancel(
    SchoolMembership school,
    StudentPlacementLink student,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled) throw _unavailable;
    if (_session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        !school.canReviewPrivateGraduationCancellation ||
        student._scope != _placementScope(school)) {
      throw _forbidden;
    }
  }

  Future<void> _proveGraduationCancel(
    SchoolMembership school,
    StudentPlacementLink student,
    CancelToken cancel,
  ) async {
    _requireGraduationCancel(school, student, cancel);
    final memberships = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    );
    final matches = memberships.where((entry) => entry.id == school.id);
    if (matches.length != 1 ||
        !matches.single.canReviewPrivateGraduationCancellation) {
      throw _forbidden;
    }
    await _read(
      '/api/v1/schools/${school.id}/graduation/capabilities',
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 1024,
      parse: (raw) {
        final wire = _graduationDraftWire(raw);
        final row = wire._object(
          4,
          (key) => switch (key) {
            'canRead' || 'canDraft' || 'canRelease' => wire._boolean(),
            'schoolToday' => wire._string(),
            _ => throw _invalid,
          },
        );
        wire._end();
        _date(row, 'schoolToday');
        final member = matches.single;
        if (row['canRead'] != true ||
            !((row['canDraft'] == true &&
                    member.permissions.contains('graduation.draft')) ||
                (row['canRelease'] == true &&
                    member.permissions.contains('graduation.release')))) {
          throw _forbidden;
        }
        return true;
      },
    );
    _requireGraduationCancel(school, student, cancel);
  }

  Future<bool> _readForGraduationCancel(
    SchoolMembership school,
    StudentPlacementLink student,
    StudentGraduationRecord expected,
    CancelToken cancel, {
    bool exact = true,
    bool cancelled = false,
  }) => _read(
    _graduationCancelPath(school, student) +
        (exact ? '/${expected._recordId}' : ''),
    cancel: cancel,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: 4096,
    parse: (raw) {
      final wire = _graduationDraftWire(raw);
      final row = wire._object(
        10,
        (key) => switch (key) {
          'id' ||
          'academicYearId' ||
          'classId' ||
          'academicYearLabel' ||
          'classLabel' ||
          'section' ||
          'draftedOn' ||
          'state' => wire._string(),
          'releasedOn' => wire._staffClaimOptionalString(),
          'revision' => wire._revision(),
          _ => throw _invalid,
        },
      );
      wire._end();
      return _id(row) == expected._recordId &&
          _id(row, 'academicYearId') == expected._year &&
          _id(row, 'classId') == expected._course &&
          _graduationLabel(row['academicYearLabel'], 100) ==
              expected.academicYearLabel &&
          _graduationLabel(row['classLabel'], 100) == expected.classLabel &&
          _graduationLabel(row['section'], 80, optional: true) ==
              expected.section &&
          _date(row, 'draftedOn') == expected.draftedOn &&
          identical(row['releasedOn'], _staffClaimNull) &&
          row['state'] == (cancelled ? 'CANCELLED' : 'DRAFT') &&
          row['revision'] == (cancelled ? 2 : 1);
    },
  );

  Future<void> _reviewGraduationCancel(
    SchoolMembership school,
    StudentPlacementLink student,
    StudentGraduationRecord expected,
    CancelToken cancel,
  ) async {
    if (!identical(expected._selectedStudent, student) || expected.released) {
      throw _forbidden;
    }
    await _proveGraduationCancel(school, student, cancel);
    if (!await _readForGraduationCancel(
          school,
          student,
          expected,
          cancel,
          exact: false,
        ) ||
        !await _readForGraduationCancel(school, student, expected, cancel)) {
      throw _invalid;
    }
    final canCancel = await _read(
      '${_graduationCancelPath(school, student)}/${expected._recordId}/actions',
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 1024,
      parse: (raw) {
        final wire = _graduationDraftWire(raw);
        final row = wire._object(
          4,
          (key) => switch (key) {
            'canCancel' || 'canRelease' => wire._boolean(),
            'schoolToday' || 'timezone' => wire._staffClaimOptionalString(),
            _ => throw _invalid,
          },
        );
        wire._end();
        if (row['canRelease'] == true) {
          _date(row, 'schoolToday');
          if (row['timezone'] is! String) throw _invalid;
        } else if (!identical(row['schoolToday'], _staffClaimNull) ||
            !identical(row['timezone'], _staffClaimNull)) {
          throw _invalid;
        }
        return row['canCancel'] == true;
      },
    );
    await _proveGraduationCancel(school, student, cancel);
    if (!canCancel) throw _forbidden;
  }

  Future<PrivateGraduationCancelReview> reviewPrivateGraduationCancellation(
    SchoolMembership school,
    StudentPlacementLink student,
    StudentGraduationRecord record, {
    required CancelToken cancel,
  }) async {
    await _withStaffFollowupTransport(
      cancel,
      (request) => _reviewGraduationCancel(school, student, record, request),
    );
    _requireGraduationCancel(school, student, cancel);
    return PrivateGraduationCancelReview._(student, record);
  }

  Future<bool> _observeGraduationCancellation(
    SchoolMembership school,
    PrivateGraduationCancelReview review,
    CancelToken request,
  ) async {
    await _proveGraduationCancel(school, review._student, request);
    final matched = await _readForGraduationCancel(
      school,
      review._student,
      review._record,
      request,
      cancelled: true,
    );
    await _proveGraduationCancel(school, review._student, request);
    return matched;
  }

  Future<PrivateGraduationCancellation> cancelReviewedPrivateGraduation(
    SchoolMembership school,
    PrivateGraduationCancelReview review, {
    required CancelToken cancel,
  }) async {
    if (review._started) {
      return review._sent
          ? PrivateGraduationCancellation.unconfirmed
          : PrivateGraduationCancellation.notSent;
    }
    review._started = true;
    final student = review._student, record = review._record;
    try {
      await _withStaffFollowupTransport(cancel, (request) async {
        await _reviewGraduationCancel(school, student, record, request);
        final lease = await _session.access();
        void live() {
          _requireGraduationCancel(school, student, cancel);
          _requireGraduationCancel(school, student, request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        }

        live();
        var history = _graduationCancelAttempts[this];
        if (history == null || history.generation != _session.generation) {
          history = _GraduationCancelAttempts(_session.generation);
          _graduationCancelAttempts[this] = history;
        }
        if (!history.records.add((
          school.id,
          student._studentId,
          record._recordId,
        ))) {
          throw _invalid;
        }
        review._sent = true;
        final response = await _dio.post<ResponseBody>(
          '${_graduationCancelPath(school, student)}/${record._recordId}/cancel',
          data: {'expectedRevision': 1},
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
        live();
        final body = response.data;
        if (body == null || !_staffFollowupPrivateReceipt(response.headers)) {
          if (body != null) await body.stream.listen((_) {}).cancel();
          throw _invalid;
        }
        final frame = await readBoundedUtf8Body(
          body.stream,
          maxBytes: 1024,
          ensureCurrent: live,
          abort: () => request.cancel(),
        );
        final wire = _graduationDraftWire(frame);
        final row = wire._object(
          3,
          (key) => switch (key) {
            'id' || 'state' => wire._string(),
            'revision' => wire._revision(),
            _ => throw _invalid,
          },
        );
        wire._end();
        if (_id(row) != record._recordId ||
            row['state'] != 'CANCELLED' ||
            row['revision'] != 2 ||
            !await _observeGraduationCancellation(school, review, request)) {
          throw _invalid;
        }
        live();
      });
      _requireGraduationCancel(school, student, cancel);
      return PrivateGraduationCancellation.cancelled;
    } catch (_) {
      return review._sent
          ? PrivateGraduationCancellation.unconfirmed
          : PrivateGraduationCancellation.notSent;
    }
  }

  Future<PrivateGraduationCancellation> checkPrivateGraduationCancellation(
    SchoolMembership school,
    PrivateGraduationCancelReview review, {
    required CancelToken cancel,
  }) async {
    if (!review._sent) return PrivateGraduationCancellation.notSent;
    try {
      final found = await _withStaffFollowupTransport(
        cancel,
        (request) => _observeGraduationCancellation(school, review, request),
      );
      _requireGraduationCancel(school, review._student, cancel);
      if (found) return PrivateGraduationCancellation.observed;
    } catch (_) {
      // Missing, denied and inconsistent replies give no exact observation.
    }
    return PrivateGraduationCancellation.unconfirmed;
  }
}
