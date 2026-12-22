part of 'school_directory.dart';

const _classStaffReviewMax = 4096;
const _classStaffMaxRevision = 9007199254740991;
const _classStaffZeroId = '00000000-0000-0000-0000-000000000000';
final _classStaffUnsafeText = RegExp(r'[\p{Cc}\p{Cs}\p{Cf}]', unicode: true);

extension ReviewedClassStaffGrant on SchoolMembership {
  bool get canInspectReviewedClassStaff => const {
    'academics.class-staff.manage',
    'academics.manage',
    'academics.read',
    'schools.roles.manage',
  }.every(permissions.contains);

  bool canReviewClassStaffState(ClassStaffStoredState desired) =>
      canInspectReviewedClassStaff &&
      (desired == ClassStaffStoredState.absent ||
          (permissions.contains('students.read') &&
              permissions.contains('attendance.read') &&
              (desired != ClassStaffStoredState.mark ||
                  permissions.contains('attendance.manage'))));
}

enum ClassStaffStoredState {
  absent('ABSENT', 'No stored assignment'),
  view('VIEW', 'Stored view assignment'),
  mark('MARK', 'Stored marking assignment');

  const ClassStaffStoredState(this._wire, this.label);
  final String _wire;
  final String label;
  static ClassStaffStoredState _parse(Object? value) =>
      values.where((state) => state._wire == value).firstOrNull ??
      (throw _invalid);
}

bool _validClassStaffSubject(String value) =>
    value.isNotEmpty && value.length <= 255 &&
    value.trim() == value && !_classStaffUnsafeText.hasMatch(value);

bool _canonicalClassStaffId(String value) =>
    value.length == 36 && _uuid.stringMatch(value) == value &&
    value != _classStaffZeroId;

typedef _ClassStaffScope = (
  _AcademicDiscoveryScope academic,
  String year,
  String course,
  String subject,
);

/// Exact stored assignment only. No assignment or effective authority is
/// inferred from a member subject, school role, or academic directory.
final class ClassStaffReviewedInspection {
  const ClassStaffReviewedInspection._(
    this._scope, this._year, this._course, this._lifetime, this.revision, this.state,
  );
  final _ClassStaffScope _scope;
  final AcademicYear _year;
  final AcademicClass _course;
  final CancelToken _lifetime;
  final int revision;
  final ClassStaffStoredState state;
  String get subject => _scope.$4;
  String get yearLabel => _year.label;
  String get classLabel => _course.label;
  String get section => _course.section;
}

enum _ClassStaffSendStage { reviewed, busy, check, finished }

/// One immutable explicit review. No public constructor accepts a posted
/// operation id, different scope, expected revision, or expected state.
final class ReviewedClassStaffChange {
  ReviewedClassStaffChange._(this.inspection, this.desired)
    : _operation = _newReviewedOperation();
  final ClassStaffReviewedInspection inspection;
  final ClassStaffStoredState desired;
  final String _operation;
  var _stage = _ClassStaffSendStage.reviewed;
  bool get mayCheckReceipt => _stage == _ClassStaffSendStage.check;
}

enum ReviewedClassStaffIssue implements Exception {
  denied, stale, notSent, attempted, unconfirmed,
}

enum ReviewedClassStaffReceiptDisposition {
  recorded, previouslyRecorded, exactHistoricalCheck,
}

final class ReviewedClassStaffReceipt {
  const ReviewedClassStaffReceipt._(
    this.disposition, this.expectedRevision, this.expectedState,
    this.desiredState, this.resultRevision,
  );
  final ReviewedClassStaffReceiptDisposition disposition;
  final int expectedRevision;
  final ClassStaffStoredState expectedState;
  final ClassStaffStoredState desiredState;
  final int resultRevision;
}

/// Account-generation fence survives pane disposal and foreground relock.
/// Only salted opaque hashes are retained, never raw member/class identifiers
/// or operation receipts. Collision and exhaustion refuse rather than resend.
final class _ClassStaffAttemptFence {
  _ClassStaffAttemptFence(this.generation);
  final int generation;
  final Object salt = Object();
  final attempted = <int>{};
}

final _classStaffAttemptFences = Expando<_ClassStaffAttemptFence>();

extension _ClassStaffReviewWire on _StaffCategoryWire {
  (int, ClassStaffStoredState) _classStaffInspection() {
    final fields = _object(2, (name) => switch (name) {
      'revision' => _revision(),
      'state' => _string(),
      _ => throw _invalid,
    });
    _end();
    return (fields['revision']! as int, ClassStaffStoredState._parse(fields['state']));
  }

  void _classStaffReceipt(ReviewedClassStaffChange review) {
    final fields = _object(6, (name) => switch (name) {
      'operationId' || 'subject' || 'expectedState' || 'desiredState' => _string(),
      'expectedRevision' || 'resultRevision' => _revision(),
      _ => throw _invalid,
    });
    _end();
    final selected = review.inspection;
    if (fields['operationId'] != review._operation ||
        fields['subject'] != selected.subject ||
        fields['expectedRevision'] != selected.revision ||
        fields['expectedState'] != selected.state._wire ||
        fields['desiredState'] != review.desired._wire ||
        fields['resultRevision'] != selected.revision + 1) {
      throw _invalid;
    }
  }
}

extension ReviewedClassStaffDirectory on SchoolDirectory {
  _ClassStaffAttemptFence _classStaffFence() {
    final generation = _session.generation;
    final prior = _classStaffAttemptFences[this];
    if (prior != null && prior.generation == generation) return prior;
    final next = _ClassStaffAttemptFence(generation);
    _classStaffAttemptFences[this] = next;
    return next;
  }

  int _classStaffAttemptKey(
    _ClassStaffAttemptFence fence, ClassStaffReviewedInspection inspection,
  ) => Object.hash(fence.salt, inspection._scope.$1.$2, inspection._scope.$2,
      inspection._scope.$3, inspection._scope.$4, inspection.revision);

  _ClassStaffScope _knownClassStaffScope(
    SchoolMembership school, AcademicYear year, AcademicClass course, String subject,
  ) {
    final academic = _academicDiscoveryScope(school);
    if (!school.canInspectReviewedClassStaff ||
        !_matchesClass(school, year, course) ||
        !identical(course._selectedYear, year) || year._discoveryScope != academic ||
        _session.phase != SessionPhase.signedIn || _session.protectedReadsSuspended) {
      throw _forbidden;
    }
    if (!_canonicalClassStaffId(school.id) || !_canonicalClassStaffId(year.id) ||
        !_canonicalClassStaffId(course.id) || !_validClassStaffSubject(subject)) {
      throw _invalid;
    }
    return (academic, year.id, course.id, subject);
  }

  bool _classStaffCurrent(
    SchoolMembership school, ClassStaffReviewedInspection inspection,
  ) => !inspection._lifetime.isCancelled &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      school.canInspectReviewedClassStaff &&
      inspection._scope.$1 == _academicDiscoveryScope(school);

  String _classStaffPath(_ClassStaffScope scope) =>
      '/api/v1/schools/${scope.$1.$2}/academic-years/${scope.$2}/classes/${scope.$3}/staff/reviewed';

  Future<void> _proveReviewedClassStaff(
    SchoolMembership school, _ClassStaffScope scope, CancelToken lifetime,
    CancelToken request, {ClassStaffStoredState? desired}
  ) async {
    void current() {
      if (lifetime.isCancelled || request.isCancelled) throw _unavailable;
      if (_session.protectedReadsSuspended || _session.phase != SessionPhase.signedIn ||
          scope.$1 != _academicDiscoveryScope(school) ||
          !school.canInspectReviewedClassStaff ||
          (desired != null && !school.canReviewClassStaffState(desired))) {
        throw _forbidden;
      }
    }
    current();
    final members = await _readMemberships(
      cancel: request, retryUnauthorized: false, requireCompleteResponse: true,
      exactPrivateJson: true,
    );
    current();
    final exact = members.where((member) => member.id == school.id);
    if (exact.length != 1 || !exact.single.canInspectReviewedClassStaff ||
        (desired != null && !exact.single.canReviewClassStaffState(desired))) {
      throw _forbidden;
    }
  }

  Future<(int, ClassStaffStoredState)> _readClassStaffInspection(
    _ClassStaffScope scope, CancelToken request,
  ) => _read(
    '${_classStaffPath(scope)}/inspection',
    query: {'subject': scope.$4}, cancel: request, retryUnauthorized: false,
    requireCompleteResponse: true, requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true, rawJsonByteLimit: _classStaffReviewMax,
    parse: (raw) {
      if (raw is! String) throw _invalid;
      return _StaffCategoryWire(raw)._classStaffInspection();
    },
  );

  Future<ClassStaffReviewedInspection> inspectReviewedClassStaff(
    SchoolMembership school, AcademicYear year, AcademicClass course,
    String knownSubject, {required CancelToken lifetime}
  ) => _withStaffFollowupTransport(lifetime, (request) async {
    final scope = _knownClassStaffScope(school, year, course, knownSubject);
    await _proveReviewedClassStaff(school, scope, lifetime, request);
    final row = await _readClassStaffInspection(scope, request);
    await _proveReviewedClassStaff(school, scope, lifetime, request);
    return ClassStaffReviewedInspection._(scope, year, course, lifetime, row.$1, row.$2);
  });

  bool hasAttemptedReviewedClassStaff(
    SchoolMembership school, ClassStaffReviewedInspection inspection,
  ) {
    if (!_classStaffCurrent(school, inspection)) return true;
    final fence = _classStaffFence();
    return fence.attempted.contains(_classStaffAttemptKey(fence, inspection));
  }

  ReviewedClassStaffChange? reviewClassStaffChange(
    SchoolMembership school, ClassStaffReviewedInspection inspection,
    ClassStaffStoredState desired,
  ) {
    if (!_classStaffCurrent(school, inspection) ||
        !school.canReviewClassStaffState(desired) || desired == inspection.state ||
        inspection.revision >= _classStaffMaxRevision ||
        hasAttemptedReviewedClassStaff(school, inspection)) {
      return null;
    }
    return ReviewedClassStaffChange._(inspection, desired);
  }

  Future<ReviewedClassStaffReceipt> confirmReviewedClassStaff(
    SchoolMembership school, ReviewedClassStaffChange review,
  ) async {
    final selected = review.inspection;
    if (!_classStaffCurrent(school, selected) ||
        !school.canReviewClassStaffState(review.desired)) {
      throw ReviewedClassStaffIssue.denied;
    }
    final fence = _classStaffFence();
    if (review._stage != _ClassStaffSendStage.reviewed ||
        fence.attempted.length >= 256 ||
        !fence.attempted.add(_classStaffAttemptKey(fence, selected))) {
      throw ReviewedClassStaffIssue.attempted;
    }
    // Claim before the first await: two panes cannot race two POSTs.
    review._stage = _ClassStaffSendStage.busy;
    final scope = selected._scope;
    final lifetime = selected._lifetime;
    var sent = false;
    var status = 0;
    try {
      await _withStaffFollowupTransport(lifetime, (request) async {
        await _proveReviewedClassStaff(school, scope, lifetime, request, desired: review.desired);
        final fresh = await _readClassStaffInspection(scope, request);
        if (fresh.$1 != selected.revision || fresh.$2 != selected.state) {
          throw ReviewedClassStaffIssue.stale;
        }
        await _proveReviewedClassStaff(school, scope, lifetime, request, desired: review.desired);
        final AccessLease lease;
        try { lease = await _session.access(); }
        on NoWorkspaceSession { throw _signedOut; }
        catch (_) { throw _unavailable; }
        void current() {
          if (!_classStaffCurrent(school, selected) || request.isCancelled ||
              !_session.isCurrent(lease)) {
            throw _signedOut;
          }
        }
        current();
        sent = true;
        final response = await _dio.post<ResponseBody>(
          _classStaffPath(scope),
          data: {
            'operationId': review._operation,
            'subject': selected.subject,
            'expectedRevision': selected.revision,
            'expectedState': selected.state._wire,
            'desiredState': review.desired._wire,
          },
          cancelToken: request,
          options: Options(
            followRedirects: false, responseType: ResponseType.stream,
            receiveDataWhenStatusError: false,
            validateStatus: (code) => code == 201 || code == 200,
            contentType: Headers.jsonContentType,
            headers: {
              'Authorization': 'Bearer ${lease.token}',
              'Accept': 'application/json', 'Cache-Control': 'no-store',
            },
          ),
        );
        current();
        final body = response.data;
        if (body == null || !_staffFollowupPrivateReceipt(response.headers)) throw _invalid;
        status = response.statusCode ?? 0;
        if (status != 201 && status != 200) throw _invalid;
        final wire = await readBoundedUtf8Body(
          body.stream, maxBytes: _classStaffReviewMax, ensureCurrent: current,
          abort: () => request.cancel(),
        );
        _StaffCategoryWire(wire)._classStaffReceipt(review);
      });
      return await _verifyClassStaffReceipt(
        school, review, status == 201
          ? ReviewedClassStaffReceiptDisposition.recorded
          : ReviewedClassStaffReceiptDisposition.previouslyRecorded,
      );
    } catch (error) {
      if (!sent) {
        review._stage = _ClassStaffSendStage.finished;
        if (error is ReviewedClassStaffIssue) rethrow;
        if (error is DirectoryFailure && (error.kind == DirectoryFailureKind.forbidden ||
            error.kind == DirectoryFailureKind.signInRequired)) {
          throw ReviewedClassStaffIssue.denied;
        }
        throw ReviewedClassStaffIssue.notSent;
      }
      // Once POST might have been sent, only exact receipt GET is possible.
      // Current inspection authority loss or relock never returns content.
      review._stage = _classStaffCurrent(school, selected)
          ? _ClassStaffSendStage.check : _ClassStaffSendStage.finished;
      throw ReviewedClassStaffIssue.unconfirmed;
    }
  }

  Future<ReviewedClassStaffReceipt> checkReviewedClassStaffReceipt(
    SchoolMembership school, ReviewedClassStaffChange review,
  ) async {
    if (review._stage != _ClassStaffSendStage.check ||
        !_classStaffCurrent(school, review.inspection)) {
      throw ReviewedClassStaffIssue.attempted;
    }
    review._stage = _ClassStaffSendStage.busy;
    try {
      return await _verifyClassStaffReceipt(
        school, review, ReviewedClassStaffReceiptDisposition.exactHistoricalCheck,
      );
    } catch (_) {
      review._stage = _classStaffCurrent(school, review.inspection)
        ? _ClassStaffSendStage.check : _ClassStaffSendStage.finished;
      throw ReviewedClassStaffIssue.unconfirmed;
    }
  }

  Future<ReviewedClassStaffReceipt> _verifyClassStaffReceipt(
    SchoolMembership school, ReviewedClassStaffChange review,
    ReviewedClassStaffReceiptDisposition disposition,
  ) => _withStaffFollowupTransport(review.inspection._lifetime, (request) async {
    final selected = review.inspection;
    final scope = selected._scope;
    // The native historical receipt requires current inspection grants,
    // not continued marking/action grant or a still-active target.
    await _proveReviewedClassStaff(school, scope, selected._lifetime, request);
    await _read<void>(
      '${_classStaffPath(scope)}/${review._operation}',
      cancel: request, retryUnauthorized: false, requireCompleteResponse: true,
      requirePrivateNoStore: true, requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: _classStaffReviewMax,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        _StaffCategoryWire(raw)._classStaffReceipt(review);
      },
    );
    await _proveReviewedClassStaff(school, scope, selected._lifetime, request);
    if (!_classStaffCurrent(school, selected)) throw _signedOut;
    review._stage = _ClassStaffSendStage.finished;
    return ReviewedClassStaffReceipt._(disposition, selected.revision, selected.state,
      review.desired, selected.revision + 1);
  });
}
