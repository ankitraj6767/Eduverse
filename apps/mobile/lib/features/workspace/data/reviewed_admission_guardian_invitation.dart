part of 'school_directory.dart';

final _admissionGuardianInviteAttempts = Expando<_MemberInviteAttempts>();
enum RecordedEnrollmentGuardianLinkState { activeLinkObserved, noActiveLinkObserved }

final class ReviewedAdmissionGuardianInvitation {
  ReviewedAdmissionGuardianInvitation._(this._directory, this._school, this._enrollment, this._lease, this._fence, this._lifetime);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  ConfirmedAdmissionEnrollment? _enrollment;
  AccessLease? _lease;
  final _MemberInviteAttempts _fence;
  CancelToken? _operation, _lifetime;
  void Function()? _unregister, _detachLifetime;
  bool _started = false, _sent = false, _priorClaim = false;
  String? _email, _code;
  DateTime? _expires;
  bool get mayHaveSent => _sent || _priorClaim;
  bool get isCurrent {
    final lease = _lease;
    final expiry = _expires;
    if (lease == null || _lifetime == null || _lifetime!.isCancelled ||
        !_directory._session.isCurrentBearer(lease) ||
        (expiry != null && !_validOrdinaryInviteExpiry(expiry))) {
      forget();
    }
    return _lease != null && _school != null && _enrollment != null;
  }
  ({bool current, String? email, String? code, DateTime? expires}) get snapshot {
    final current = isCurrent;
    return (current: current, email: current ? _email : null,
      code: current ? _code : null, expires: current && _code != null ? _expires : null);
  }
  String? get reviewedEmail => isCurrent ? _email : null;
  String? get invitationCode => isCurrent ? _code : null;
  DateTime? get codeExpiresAt => isCurrent && _code != null ? _expires : null;
  bool reviewEmail(String raw) {
    if (!isCurrent || _started || _operation != null) {
      return false;
    }
    final address = reviewMemberInvitationEmail(raw);
    _email = address;
    return address != null;
  }
  void discardEmail() {
    if (isCurrent && !_started && _operation == null) {
      _email = null;
    }
  }
  void forget() {
    _lease = null;
    _school = null;
    _enrollment = null;
    _email = null;
    _code = null;
    _expires = null;
    _lifetime = null;
    _operation?.cancel();
    _operation = null;
    _unregister?.call();
    _unregister = null;
    _detachLifetime?.call();
    _detachLifetime = null;
  }
}

extension ReviewedAdmissionGuardianInvitationDirectory on SchoolDirectory {
  bool canOpenAdmissionGuardianInvitation(SchoolMembership school, ConfirmedAdmissionEnrollment enrollment) =>
      school.canReadAdmissions && school.canReadStudents &&
      school.permissions.contains('students.guardians.manage') &&
      enrollment._selection._scope == _admissionScope(school) &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended;

  _MemberInviteAttempts _admissionGuardianInviteFence() {
    var fence = _admissionGuardianInviteAttempts[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _MemberInviteAttempts(_session.generation);
      _admissionGuardianInviteAttempts[this] = fence;
    }
    return fence;
  }

  Future<ReviewedAdmissionGuardianInvitation> openAdmissionGuardianInvitation(
      SchoolMembership school, ConfirmedAdmissionEnrollment enrollment, AccessLease lease, {required CancelToken lifetime}) async {
    if (lifetime.isCancelled || !canOpenAdmissionGuardianInvitation(school, enrollment) || !_session.isCurrentBearer(lease)) {
      throw _forbidden;
    }
    final review = ReviewedAdmissionGuardianInvitation._(this, school, enrollment, lease, _admissionGuardianInviteFence(), lifetime);
    try {
      review._unregister = _session.registerAccessCleanup(lease, review.forget);
      void Function()? forward = review.forget;
      review._detachLifetime = () => forward = null;
      unawaited(lifetime.whenCancel.then((_) => forward?.call()));
      await _runAdmissionGuardianInvite(review, lifetime, (reader) => reader.prove());
      if (lifetime.isCancelled || !review.isCurrent) {
        throw _forbidden;
      }
      return review;
    } on DirectoryFailure {
      review.forget();
      rethrow;
    } catch (_) {
      review.forget();
      throw _unavailable;
    }
  }


  /// Explicit, bounded observation for one already proved recorded enrollment.
  /// No identity, timestamp or implication of a specific redeemed invitation
  /// leaves this adapter. It does not acquire invitation send intent.
  Future<RecordedEnrollmentGuardianLinkState> observeRecordedEnrollmentGuardianLink(
      SchoolMembership school, ConfirmedAdmissionEnrollment enrollment, AccessLease lease,
      {required CancelToken cancel}) async {
    final observation = await openAdmissionGuardianInvitation(school, enrollment, lease, lifetime: cancel);
    try {
      return await _runAdmissionGuardianInvite(observation, cancel, (reader) async {
        final raw = await reader.read(reader.guardianPointPath, guardianPoint: true, bound: 4096);
        final wire = _StaffCategoryWire(raw);
        wire._require(0x5b);
        final exists = !wire._take(0x5d);
        if (exists) {
          final fields = wire._object(2, (name) => switch (name) {
            'subject' || 'verifiedAt' => wire._string(),
            _ => throw _invalid,
          });
          final subject = _field(fields, 'subject', 255);
          if (RegExp(r'[\u0000-\u001f\u007f-\u009f\p{Cf}\p{Cs}\p{Zl}\p{Zp}]', unicode: true).hasMatch(subject)) {
            throw _invalid;
          }
          _directoryInstant(fields, 'verifiedAt');
          // Exactly zero or one row, no next cursor or retained subject.
          wire._require(0x5d);
        }
        wire._end();
        await reader.prove();
        reader.current();
        return exists ? RecordedEnrollmentGuardianLinkState.activeLinkObserved :
          RecordedEnrollmentGuardianLinkState.noActiveLinkObserved;
      });
    } finally {
      observation.forget();
    }
  }

  Future<MemberInvitationOutcome> confirmAdmissionGuardianInvitation(
      SchoolMembership school, ConfirmedAdmissionEnrollment enrollment, ReviewedAdmissionGuardianInvitation review,
      {required bool confirmed, required CancelToken cancel}) async {
    if (!confirmed || cancel.isCancelled || !identical(review._directory, this) ||
        !identical(review._school, school) || !identical(review._enrollment, enrollment) || !review.isCurrent || review._started ||
        !identical(review._fence, _admissionGuardianInviteFence()) || review._operation != null ||
        !canOpenAdmissionGuardianInvitation(school, enrollment) || review._email == null) {
      return MemberInvitationOutcome.notSent;
    }
    final address = review._email!;
    final fence = review._fence;
    final key = Object.hash(fence.salt, school.id, enrollment._studentId, address);
    review._started = true;
    review._email = null;
    try {
      final receipt = await _runAdmissionGuardianInvite(review, cancel, (reader) async {
        await reader.prove();
        final raw = await reader.read(reader.path, body: {'email': address},
          expected: 201, beforeSend: () {
            if (fence.claims.contains(key)) {
              review._priorClaim = true;
              throw _forbidden;
            }
            if (fence.claims.length >= 2048 || !fence.claims.add(key)) {
              throw _forbidden;
            }
            review._sent = true;
          });
        final wire = _StaffCategoryWire(raw);
        final row = wire._object(3, (name) => switch (name) {
          'id' || 'expiresAt' || 'token' => wire._string(),
          _ => throw _invalid,
        });
        wire._end();
        final id = _id(row, 'id'), token = row['token'] as String;
        if (_ordinaryInviteUuid.stringMatch(id) != id ||
            !_canonicalOrdinaryInviteCode(token)) {
          throw _invalid;
        }
        final expiry = _directoryInstant(row, 'expiresAt');
        if (!_validOrdinaryInviteExpiry(expiry)) {
          throw _invalid;
        }
        await reader.prove();
        reader.current();
        return (token: token, expiry: expiry);
      });
      if (cancel.isCancelled || !review.isCurrent || !_validOrdinaryInviteExpiry(receipt.expiry)) {
        throw _forbidden;
      }
      review._expires = receipt.expiry;
      review._code = receipt.token;
      return MemberInvitationOutcome.issued;
    } catch (_) {
      final sent = review.mayHaveSent;
      review.forget();
      return sent ? MemberInvitationOutcome.uncertain : MemberInvitationOutcome.notSent;
    }
  }

  Future<T> _runAdmissionGuardianInvite<T>(ReviewedAdmissionGuardianInvitation review, CancelToken caller,
      Future<T> Function(_AdmissionGuardianInviteReader) task) async {
    final school = review._school, lease = review._lease, enrollment = review._enrollment;
    if (school == null || lease == null || enrollment == null || caller.isCancelled ||
        !review.isCurrent || review._operation != null) {
      throw _forbidden;
    }
    final request = CancelToken();
    review._operation = request;
    void Function()? forward = request.cancel;
    unawaited(caller.whenCancel.then((_) => forward?.call()));
    try {
      return await Future.any<T>([
        task(_AdmissionGuardianInviteReader(this, school, enrollment, lease, review, caller, request)).timeout(
          const Duration(seconds: 30), onTimeout: () {
            request.cancel();
            throw _unavailable;
          }),
        request.whenCancel.then<T>((_) => throw _unavailable),
      ]);
    } finally {
      forward = null;
      if (identical(review._operation, request)) {
        review._operation = null;
      }
    }
  }
}

final class _AdmissionGuardianInviteReader {
  _AdmissionGuardianInviteReader(this.directory, this.school, this.enrollment, this.lease, this.review, this.caller, this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final ConfirmedAdmissionEnrollment enrollment;
  final AccessLease lease;
  final ReviewedAdmissionGuardianInvitation review;
  final CancelToken caller, request;
  String get path => '/api/v1/schools/${school.id}/students/${enrollment._studentId}/guardian-invites';
  String get guardianPointPath => '/api/v1/schools/${school.id}/students/${enrollment._studentId}/guardians';

  void current() {
    if (request.isCancelled || caller.isCancelled || !review.isCurrent ||
        !directory._session.isCurrentBearer(lease) ||
        !identical(review._enrollment, enrollment) || !directory.canOpenAdmissionGuardianInvitation(school, enrollment)) {
      throw _forbidden;
    }
  }

  Future<void> prove() async {
    await member();
    await admittedCase();
    final wire = _StaffCategoryWire(await read('${directory._admissionCasePath(school, enrollment._selection)}/enrollment', bound: 2048));
    final fields = wire._object(4, (name) => switch (name) {
      'caseId' || 'studentId' || 'studentNumber' || 'enrolledAt' => wire._string(),
      _ => throw _invalid,
    });
    wire._end();
    if (_id(fields, 'caseId') != enrollment._selection._id ||
        _id(fields, 'studentId') != enrollment._studentId ||
        !_studentNumber.hasMatch(_field(fields, 'studentNumber', 40)) ||
        !_directoryInstant(fields, 'enrolledAt').isAtSameMomentAs(enrollment._enrolledAt)) {
      throw _forbidden;
    }
    await admittedCase();
    await member();
    current();
  }

  Future<void> admittedCase() async {
    final selection = enrollment._selection;
    final wire = _StaffCategoryWire(await read(directory._admissionCasePath(school, selection)));
    final fields = wire._object(8, (name) => switch (name) {
      'id' || 'pipelineId' || 'reference' || 'applicantName' || 'stageKey' || 'stageLabel' || 'outcome' => wire._string(),
      'revision' => wire._revision(),
      _ => throw _invalid,
    });
    wire._end();
    final selected = AdmissionCase._parse(selection._scope, fields);
    if (selected.link._id != selection._id || selected.link._pipelineId != selection._pipelineId ||
        selected.link._revision != selection._revision || selected.outcome != AdmissionOutcome.admitted) {
      throw _forbidden;
    }
    current();
  }

  Future<void> member() async {
    final wire = _StaffCategoryWire(await read('/api/v1/me/schools', bound: 1024 * 1024));
    final rows = <SchoolMembership>[];
    wire._require(0x5b);
    if (!wire._take(0x5d)) {
      do {
        if (rows.length >= 400) {
          throw _invalid;
        }
        final fields = wire._object(4, (name) => switch (name) {
          'id' || 'slug' || 'displayName' => wire._string(),
          'permissions' => (() {
            final values = <String>{};
            wire._require(0x5b);
            if (!wire._take(0x5d)) {
              do {
                if (values.length >= 512 || !values.add(wire._string())) {
                  throw _invalid;
                }
              } while (wire._take(0x2c));
              wire._require(0x5d);
            }
            return values.toList();
          })(),
          _ => throw _invalid,
        });
        rows.add(SchoolMembership.fromJson(fields));
      } while (wire._take(0x2c));
      wire._require(0x5d);
    }
    wire._end();
    final exact = rows.where((row) => row.id == school.id);
    if (rows.map((row) => _comparisonId(row.id)).toSet().length != rows.length ||
        exact.length != 1 || exact.single.slug.value != school.slug.value ||
        exact.single.displayName != school.displayName ||
        !directory.canOpenAdmissionGuardianInvitation(exact.single, enrollment)) {
      throw _forbidden;
    }
    current();
  }

  Future<String> read(String endpoint, {Map<String,Object>? body,
      void Function()? beforeSend, int expected = 200, int bound = 4096, bool guardianPoint = false}) async {
    ResponseBody? remaining;
    try {
      current();
      if (guardianPoint && (endpoint != guardianPointPath || body != null || expected != 200 || beforeSend != null)) {
        throw _invalid;
      }
      if (body != null) {
        if (endpoint != path || expected != 201 || beforeSend == null) {
          throw _invalid;
        }
        beforeSend();
      }
      final reply = await directory._dio.request<ResponseBody>(endpoint, data: body,
        queryParameters: guardianPoint ? const {'limit': 1} : null,
        cancelToken: request, options: Options(
          method: body == null ? 'GET' : 'POST', responseType: ResponseType.stream,
          followRedirects: false, receiveDataWhenStatusError: false,
          validateStatus: (status) => status == expected,
          contentType: body == null ? null : Headers.jsonContentType,
          headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json',
            'Cache-Control': 'no-store'}));
      remaining = reply.data;
      current();
      final received = remaining, envelope = _classCreationEnvelope(reply.headers, bound);
      if (received == null || reply.statusCode != expected) {
        throw _invalid;
      }
      remaining = null;
      final raw = await readBoundedUtf8Body(received.stream, maxBytes: bound,
        ensureCurrent: current, abort: request.cancel, cancellation: request.whenCancel);
      if (envelope.identity && envelope.length != null && utf8.encode(raw).length != envelope.length) {
        throw _invalid;
      }
      current();
      return raw;
    } finally {
      if (remaining case final body?) {
        if (!request.isCancelled) {
          request.cancel();
        }
        unawaited(_detachClassNoticeCreationBody(body));
      }
    }
  }
}
