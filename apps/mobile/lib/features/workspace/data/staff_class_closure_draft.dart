part of 'school_directory.dart';

/// Exact academic class chosen from the current school and discovery scope.
final class StaffClassClosureAccess {
  const StaffClassClosureAccess._(this._agenda);

  final StaffClassAgendaAccess _agenda;
  String get classLabel => _agenda.classLabel;
  String get section => _agenda.section;
  String get yearLabel => _agenda.yearLabel;
  DateTime get startsOn => _agenda.startsOn;
  DateTime get endsOn => _agenda.endsOn;

  DateTime? date(String value) {
    final range = StaffClassAgendaRange.review(_agenda, value, value);
    return range?.from;
  }
}

enum StaffClassClosureResult { notSent, denied, uncertain, recorded }

final class StaffClassClosureReview {
  StaffClassClosureReview._(this._access, this.title, this.day);

  final StaffClassClosureAccess _access;
  final String title;
  final DateTime day;
  bool _started = false;
  bool _sent = false;
  bool _mayCheck = false;
  String? _candidate;

  bool get mayHaveSent => _sent;
  bool get mayCheck => _mayCheck;

  StaffClassClosureFence get fence => StaffClassClosureFence._(_access, day);
}

/// In-memory one-day duplicate caution for a possibly recorded draft.
final class StaffClassClosureFence {
  const StaffClassClosureFence._(this._access, this._day);
  final StaffClassClosureAccess _access;
  final DateTime _day;

  bool matches(StaffClassClosureAccess other, DateTime day) =>
      _access._agenda._scope == other._agenda._scope &&
      _access._agenda._year.id == other._agenda._year.id &&
      _access._agenda._course.id == other._agenda._course.id &&
      _day == day;
}

bool _closureDenied(DirectoryFailure failure) =>
    failure.kind == DirectoryFailureKind.forbidden ||
    failure.kind == DirectoryFailureKind.signInRequired;

String? _classClosurePredecessor(String id) {
  final value = BigInt.parse(id.replaceAll('-', ''), radix: 16);
  if (value == BigInt.zero) return null;
  final digits = (value - BigInt.one).toRadixString(16).padLeft(32, '0');
  return '${digits.substring(0, 8)}-${digits.substring(8, 12)}'
      '-${digits.substring(12, 16)}-${digits.substring(16, 20)}'
      '-${digits.substring(20)}';
}

extension StaffClassClosureDraftDirectory on SchoolDirectory {
  StaffClassClosureAccess staffClassClosureAccess(
    SchoolMembership school,
    AcademicYear year,
    AcademicClass course,
  ) {
    if (!school.canDraftClassClosure) throw _forbidden;
    return StaffClassClosureAccess._(
      staffClassAgendaAccess(school, year, course),
    );
  }

  void _requireClosureDraft(
    SchoolMembership school,
    StaffClassClosureAccess access,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled) throw _unavailable;
    if (_session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        !school.canDraftClassClosure ||
        access._agenda._scope != _academicDiscoveryScope(school)) {
      throw _forbidden;
    }
  }

  Future<void> _proveClosureDraftMembership(
    SchoolMembership school,
    StaffClassClosureAccess access,
    CancelToken cancel,
  ) async {
    _requireClosureDraft(school, access, cancel);
    final fresh = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
    );
    _requireClosureDraft(school, access, cancel);
    if (!fresh.any(
      (member) => member.id == school.id && member.canDraftClassClosure,
    )) {
      throw _forbidden;
    }
  }

  Future<void> _proveClosureDraftDay(
    SchoolMembership school,
    StaffClassClosureReview review,
    CancelToken cancel,
  ) async {
    final access = review._access;
    await _proveClosureDraftMembership(school, access, cancel);
    final agenda = access._agenda;
    final date = _schoolDatePath(review.day);
    final range = StaffClassAgendaRange._(agenda, review.day, review.day);
    final calendarAvailable = await _read<bool>(
      '/api/v1/schools/${school.id}/academic-years/${agenda._year.id}'
      '/classes/${agenda._course.id}/agenda',
      query: {'from': date, 'to': date},
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 96 * 1024,
      parse: (raw) =>
          raw is String &&
          _parseStaffClassAgenda(
                range,
                jsonDecode(raw),
                readCalendar: true,
                readExams: false,
              ).calendar !=
              null,
    );
    _requireClosureDraft(school, access, cancel);
    if (!calendarAvailable) throw _forbidden;
    await _proveClosureDraftMembership(school, access, cancel);
  }

  Future<StaffClassClosureReview> reviewStaffClassClosure(
    SchoolMembership school,
    StaffClassClosureAccess access, {
    required String title,
    required String date,
    required CancelToken cancel,
  }) async {
    final label = _curriculumLabel(title.trim(), 120);
    final day = access.date(date);
    if (day == null) throw _invalidDate;
    final review = StaffClassClosureReview._(access, label, day);
    await _withStaffFollowupTransport(
      cancel,
      (request) => _proveClosureDraftDay(school, review, request),
    );
    _requireClosureDraft(school, access, cancel);
    return review;
  }

  String _closureDraftReceipt(
    _StaffCategoryWire reader,
    StaffClassClosureReview review,
  ) {
    final data = reader._object(
      12,
      (key) => switch (key) {
        'revision' => reader._revision(),
        'id' ||
        'yearId' ||
        'classId' ||
        'title' ||
        'kind' ||
        'startsOn' ||
        'endsOn' ||
        'state' ||
        'yearLabel' ||
        'classLabel' ||
        'section' => reader._string(),
        _ => throw _invalid,
      },
    );
    final agenda = review._access._agenda;
    _curriculumLabel(data['yearLabel'], 100);
    _curriculumLabel(data['classLabel'], 100);
    _curriculumLabel(data['section'], 80);
    if (_id(data, 'yearId') != agenda._year.id ||
        _id(data, 'classId') != agenda._course.id ||
        data['title'] != review.title ||
        data['kind'] != 'CLOSURE' ||
        _date(data, 'startsOn') != review.day ||
        _date(data, 'endsOn') != review.day ||
        data['state'] != 'DRAFT' ||
        data['revision'] != 0) {
      throw _invalid;
    }
    return _id(data);
  }

  Future<void> _observeKnownClosureDraft(
    SchoolMembership school,
    StaffClassClosureReview review,
    CancelToken cancel,
  ) async {
    final expected = review._candidate;
    if (expected == null) throw _invalid;
    final access = review._access;
    await _proveClosureDraftMembership(school, access, cancel);
    final date = _schoolDatePath(review.day);
    await _read<void>(
      '/api/v1/schools/${school.id}/calendar-events',
      query: {
        'from': date,
        'to': date,
        'limit': 1,
        'after': ?_classClosurePredecessor(expected),
      },
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 8192,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        final reader = _StaffCategoryWire(raw).._require(0x5b);
        final actual = _closureDraftReceipt(reader, review);
        reader._require(0x5d);
        reader._end();
        if (actual != expected) throw _invalid;
      },
    );
    await _proveClosureDraftMembership(school, access, cancel);
  }

  Future<StaffClassClosureResult> saveReviewedClassClosure(
    SchoolMembership school,
    StaffClassClosureReview review, {
    required CancelToken cancel,
  }) async {
    if (review._started) return StaffClassClosureResult.denied;
    review._started = true;
    try {
      await _withStaffFollowupTransport(cancel, (request) async {
        await _proveClosureDraftDay(school, review, request);
        final lease = await _session.access();
        void ensureCurrent() {
          _requireClosureDraft(school, review._access, cancel);
          _requireClosureDraft(school, review._access, request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        }

        ensureCurrent();
        final agenda = review._access._agenda;
        final date = _schoolDatePath(review.day);
        review._sent = true;
        final response = await _dio.post<ResponseBody>(
          '/api/v1/schools/${school.id}/calendar-events',
          data: {
            'yearId': agenda._year.id,
            'classId': agenda._course.id,
            'title': review.title,
            'kind': 'CLOSURE',
            'startsOn': date,
            'endsOn': date,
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
        ensureCurrent();
        final body = response.data;
        if (body == null || !_staffFollowupPrivateReceipt(response.headers)) {
          throw _invalid;
        }
        final wire = await readBoundedUtf8Body(
          body.stream,
          maxBytes: 8192,
          ensureCurrent: ensureCurrent,
          abort: () => request.cancel(),
        );
        final reader = _StaffCategoryWire(wire);
        final id = _closureDraftReceipt(reader, review);
        reader._end();
        review._candidate = id;
        await _observeKnownClosureDraft(school, review, request);
      });
      _requireClosureDraft(school, review._access, cancel);
      return StaffClassClosureResult.recorded;
    } catch (error) {
      if (cancel.isCancelled ||
          (error is DirectoryFailure && _closureDenied(error)) ||
          (error is DioException &&
              const {401, 403, 404}.contains(error.response?.statusCode))) {
        return StaffClassClosureResult.denied;
      }
      if (!review._sent) return StaffClassClosureResult.notSent;
      review._mayCheck = review._candidate != null;
      return StaffClassClosureResult.uncertain;
    }
  }

  Future<StaffClassClosureResult> checkReviewedClassClosure(
    SchoolMembership school,
    StaffClassClosureReview review, {
    required CancelToken cancel,
  }) async {
    if (!review._mayCheck) return StaffClassClosureResult.denied;
    try {
      await _withStaffFollowupTransport(
        cancel,
        (request) => _observeKnownClosureDraft(school, review, request),
      );
      _requireClosureDraft(school, review._access, cancel);
      review._mayCheck = false;
      return StaffClassClosureResult.recorded;
    } on DirectoryFailure catch (error) {
      if (cancel.isCancelled || _closureDenied(error)) {
        review._mayCheck = false;
        return StaffClassClosureResult.denied;
      }
      return StaffClassClosureResult.uncertain;
    }
  }
}
