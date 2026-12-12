part of 'school_directory.dart';

extension PrivateGraduationDraftGrant on SchoolMembership {
  bool get canReviewPrivateGraduationDraft =>
      canReadKnownStudentGraduation && permissions.contains('graduation.draft');
}

typedef _GraduationDraftContext = ({
  String year,
  String course,
  String yearLabel,
  String classLabel,
  String section,
  DateTime day,
  String zone,
});

enum PrivateGraduationDraftOutcome { notSent, uncertain, recorded, observed }

/// Opaque review of an existing recorded placement, not a roster or release.
final class PrivateGraduationDraftReview {
  PrivateGraduationDraftReview._(this._placement, this._context);

  final StudentPlacement _placement;
  final _GraduationDraftContext _context;
  bool _started = false;
  bool _sent = false;
  String? _receiptId;

  String get yearLabel => _context.yearLabel;
  String get classLabel => _context.classLabel;
  String get section => _context.section;
  DateTime get schoolDay => _context.day;
  String get timezone => _context.zone;
}

// Retained within the authenticated generation, including foreground relock.
// This is not a durable operation receipt; the server owns uniqueness.
final class _GraduationDraftAttempts {
  _GraduationDraftAttempts(this.generation);
  final int generation;
  final learners = <(String, String)>{};
}

final _graduationDraftAttempts = Expando<_GraduationDraftAttempts>();

_StaffCategoryWire _graduationDraftWire(Object? raw) {
  if (raw is! String) throw _invalid;
  return _StaffCategoryWire(raw);
}

extension PrivateGraduationDraftDirectory on SchoolDirectory {
  String _privateGraduationPath(
    SchoolMembership school,
    StudentPlacement placement,
  ) =>
      '/api/v1/schools/${school.id}/students/'
      '${placement._student._studentId}/graduation';

  void _requirePrivateGraduationDraft(
    SchoolMembership school,
    StudentPlacement placement,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled) throw _unavailable;
    if (_session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        !school.canReviewPrivateGraduationDraft ||
        placement._student._scope != _placementScope(school)) {
      throw _forbidden;
    }
  }

  Future<DateTime> _provePrivateGraduationDraft(
    SchoolMembership school,
    StudentPlacement placement,
    CancelToken cancel,
  ) async {
    _requirePrivateGraduationDraft(school, placement, cancel);
    final memberships = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    );
    _requirePrivateGraduationDraft(school, placement, cancel);
    final matches = memberships.where((member) => member.id == school.id);
    if (matches.length != 1 ||
        !matches.single.canReviewPrivateGraduationDraft) {
      throw _forbidden;
    }
    final today = await _read(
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
        if (row['canRead'] != true || row['canDraft'] != true) throw _forbidden;
        return _date(row, 'schoolToday');
      },
    );
    _requirePrivateGraduationDraft(school, placement, cancel);
    return today;
  }

  Future<Map<String, Object?>?> _readPrivateGraduationRecord(
    SchoolMembership school,
    StudentPlacement placement,
    CancelToken cancel, {
    String? exactId,
  }) => _read<Map<String, Object?>?>(
    _privateGraduationPath(school, placement) +
        (exactId == null ? '' : '/$exactId'),
    cancel: cancel,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: 4096,
    onNotFound: () => null,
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
      if (identical(row['releasedOn'], _staffClaimNull)) {
        row['releasedOn'] = null;
      }
      StudentGraduationRecord._parse(row);
      return row;
    },
  );

  Future<_GraduationDraftContext> _exactGraduationDraftContext(
    SchoolMembership school,
    StudentPlacement placement,
    CancelToken cancel,
  ) async {
    final beforeDay = await _provePrivateGraduationDraft(
      school,
      placement,
      cancel,
    );
    final context = await _read(
      '${_privateGraduationPath(school, placement)}/context',
      query: {
        'academicYearId': placement._yearId,
        'classId': placement._classId,
      },
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 4096,
      parse: (raw) {
        final wire = _graduationDraftWire(raw);
        final row = wire._object(
          7,
          (key) => switch (key) {
            'academicYearId' ||
            'classId' ||
            'academicYearLabel' ||
            'classLabel' ||
            'section' ||
            'schoolToday' ||
            'timezone' => wire._string(),
            _ => throw _invalid,
          },
        );
        wire._end();
        return (
          year: _id(row, 'academicYearId'),
          course: _id(row, 'classId'),
          yearLabel: _graduationLabel(row['academicYearLabel'], 100),
          classLabel: _graduationLabel(row['classLabel'], 100),
          section: _graduationLabel(row['section'], 80, optional: true),
          day: _date(row, 'schoolToday'),
          zone: _staffTimeZone(row),
        );
      },
    );
    if (context.year != placement._yearId ||
        context.course != placement._classId ||
        context.yearLabel != placement.yearLabel ||
        context.classLabel != placement.classLabel ||
        context.section != placement.section ||
        context.day != beforeDay ||
        context.day.isBefore(placement.startsOn) ||
        context.day.isAfter(placement.endsOn)) {
      throw _invalid;
    }
    final current = await _readPrivateGraduationRecord(
      school,
      placement,
      cancel,
    );
    // This is a precondition, not a displayed assertion of absence. The
    // native transaction separately rejects a concurrently created record.
    if (current != null) throw _invalid;
    final afterDay = await _provePrivateGraduationDraft(
      school,
      placement,
      cancel,
    );
    if (context.day != afterDay) throw _invalid;
    return context;
  }

  Future<PrivateGraduationDraftReview> reviewPrivateGraduationDraft(
    SchoolMembership school,
    StudentPlacement placement, {
    required CancelToken cancel,
  }) async {
    final proof = await _withStaffFollowupTransport(
      cancel,
      (request) => _exactGraduationDraftContext(school, placement, request),
    );
    _requirePrivateGraduationDraft(school, placement, cancel);
    return PrivateGraduationDraftReview._(placement, proof);
  }

  Future<bool> _observePrivateGraduationDraft(
    SchoolMembership school,
    PrivateGraduationDraftReview review,
    CancelToken cancel,
  ) async {
    final placement = review._placement;
    await _provePrivateGraduationDraft(school, placement, cancel);
    final row = await _readPrivateGraduationRecord(
      school,
      placement,
      cancel,
      exactId: review._receiptId,
    );
    await _provePrivateGraduationDraft(school, placement, cancel);
    if (row == null ||
        row['state'] != 'DRAFT' ||
        row['releasedOn'] != null ||
        row['revision'] != 1) {
      return false;
    }
    final expected = review._context;
    return (review._receiptId == null || row['id'] == review._receiptId) &&
        row['academicYearId'] == expected.year &&
        row['classId'] == expected.course &&
        row['academicYearLabel'] == expected.yearLabel &&
        row['classLabel'] == expected.classLabel &&
        row['section'] == expected.section &&
        _date(row, 'draftedOn') == expected.day;
  }

  Future<PrivateGraduationDraftOutcome> savePrivateGraduationDraft(
    SchoolMembership school,
    PrivateGraduationDraftReview review, {
    required CancelToken cancel,
  }) async {
    if (review._started) {
      return review._sent
          ? PrivateGraduationDraftOutcome.uncertain
          : PrivateGraduationDraftOutcome.notSent;
    }
    review._started = true;
    final placement = review._placement;
    final key = (school.id, placement._student._studentId);
    try {
      await _withStaffFollowupTransport(cancel, (request) async {
        final fresh = await _exactGraduationDraftContext(
          school,
          placement,
          request,
        );
        if (fresh != review._context) throw _invalid;
        final lease = await _session.access();
        void live() {
          _requirePrivateGraduationDraft(school, placement, cancel);
          _requirePrivateGraduationDraft(school, placement, request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        }

        live();
        var history = _graduationDraftAttempts[this];
        if (history == null || history.generation != _session.generation) {
          history = _GraduationDraftAttempts(_session.generation);
          _graduationDraftAttempts[this] = history;
        }
        if (!history.learners.add(key)) throw _invalid;
        review._sent = true;
        final response = await _dio.post<ResponseBody>(
          _privateGraduationPath(school, placement),
          data: {
            'academicYearId': fresh.year,
            'classId': fresh.course,
            'expectedSchoolDay': _schoolDatePath(fresh.day),
            'expectedTimezone': fresh.zone,
          },
          cancelToken: request,
          options: Options(
            followRedirects: false,
            responseType: ResponseType.stream,
            receiveDataWhenStatusError: false,
            validateStatus: (status) => status == 201,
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
        final receiptFrame = await readBoundedUtf8Body(
          body.stream,
          maxBytes: 1024,
          ensureCurrent: live,
          abort: () => request.cancel(),
        );
        final wire = _graduationDraftWire(receiptFrame);
        final row = wire._object(
          3,
          (key) => switch (key) {
            'id' || 'state' => wire._string(),
            'revision' => wire._revision(),
            _ => throw _invalid,
          },
        );
        wire._end();
        if (row['state'] != 'DRAFT' || row['revision'] != 1) throw _invalid;
        review._receiptId = _id(row);
        if (!await _observePrivateGraduationDraft(school, review, request)) {
          throw _invalid;
        }
      });
      _requirePrivateGraduationDraft(school, placement, cancel);
      return PrivateGraduationDraftOutcome.recorded;
    } catch (_) {
      return review._sent
          ? PrivateGraduationDraftOutcome.uncertain
          : PrivateGraduationDraftOutcome.notSent;
    }
  }

  Future<PrivateGraduationDraftOutcome> checkPrivateGraduationDraft(
    SchoolMembership school,
    PrivateGraduationDraftReview review, {
    required CancelToken cancel,
  }) async {
    if (!review._sent) return PrivateGraduationDraftOutcome.notSent;
    try {
      final matched = await _withStaffFollowupTransport(
        cancel,
        (request) => _observePrivateGraduationDraft(school, review, request),
      );
      _requirePrivateGraduationDraft(school, review._placement, cancel);
      return matched
          ? PrivateGraduationDraftOutcome.observed
          : PrivateGraduationDraftOutcome.uncertain;
    } catch (_) {
      return PrivateGraduationDraftOutcome.uncertain;
    }
  }
}
