part of 'school_directory.dart';

enum MemberInvitationOutcome { notSent, uncertain, issued }

/// Conservative address grammar; the server performs its own validation and
/// binds redemption to the recipient's verified account email.
String? reviewMemberInvitationEmail(String raw) {
  final value = raw.trim();
  if (value.length > 254 ||
      !RegExp(r"^[A-Za-z0-9!#$%&'*+/=?^_`{|}~-]+(?:\.[A-Za-z0-9!#$%&'*+/=?^_`{|}~-]+)*@[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$").hasMatch(value)) {
    return null;
  }
  final split = value.lastIndexOf('@');
  if (split > 64 || RegExp(r'[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]', unicode: true).hasMatch(raw)) {
    return null;
  }
  return value.substring(0, split + 1) + value.substring(split + 1).toLowerCase();
}

final class _MemberInviteAttempts {
  _MemberInviteAttempts(this.generation);
  final int generation;
  final Object salt = Object();
  final Set<int> claims = {};
}
final _memberInviteAttempts = Expando<_MemberInviteAttempts>();

// Native UUID.randomUUID and 32 cryptographically random bytes encoded as
// unpadded base64url. Re-encoding also rejects noncanonical final bits.
final _ordinaryInviteUuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);
bool _canonicalOrdinaryInviteCode(String value) {
  if (value.length != 43 ||
      RegExp(r'^[A-Za-z0-9_-]{43}$').stringMatch(value) != value) {
    return false;
  }
  final bytes = base64Url.decode('$value=');
  return bytes.length == 32 && base64UrlEncode(bytes) == '$value=';
}

bool _validOrdinaryInviteExpiry(DateTime expiry) {
  // Native V8 expiry is 24 hours from DB time. Allow at most five minutes
  // positive server/device clock skew, never a locally expired receipt.
  final now = DateTime.now();
  return expiry.isAfter(now) &&
      !expiry.isAfter(now.add(const Duration(hours: 24, minutes: 5)));
}

final class ReviewedMemberInvitation {
  ReviewedMemberInvitation._(this._directory, this._school, this._lease, this._fence, this._lifetime);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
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
    return _lease != null && _school != null;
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

extension ReviewedMemberInvitationDirectory on SchoolDirectory {
  bool canIssueOrdinaryMemberInvitation(SchoolMembership school) =>
      school.canReadSchoolRoleCapabilities && _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended;

  _MemberInviteAttempts _inviteFence() {
    var fence = _memberInviteAttempts[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _MemberInviteAttempts(_session.generation);
      _memberInviteAttempts[this] = fence;
    }
    return fence;
  }

  Future<ReviewedMemberInvitation> openMemberInvitation(
      SchoolMembership school, AccessLease lease, {required CancelToken lifetime}) async {
    if (lifetime.isCancelled || !canIssueOrdinaryMemberInvitation(school) || !_session.isCurrentBearer(lease)) {
      throw _forbidden;
    }
    final review = ReviewedMemberInvitation._(this, school, lease, _inviteFence(), lifetime);
    try {
      review._unregister = _session.registerAccessCleanup(lease, review.forget);
      void Function()? forward = review.forget;
      review._detachLifetime = () => forward = null;
      unawaited(lifetime.whenCancel.then((_) => forward?.call()));
      await _runMemberInvite(review, lifetime, (reader) => reader.prove());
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

  Future<MemberInvitationOutcome> confirmMemberInvitation(
      SchoolMembership school, ReviewedMemberInvitation review,
      {required bool confirmed, required CancelToken cancel}) async {
    if (!confirmed || cancel.isCancelled || !identical(review._directory, this) ||
        !identical(review._school, school) || !review.isCurrent || review._started ||
        !identical(review._fence, _inviteFence()) || review._operation != null ||
        !canIssueOrdinaryMemberInvitation(school) || review._email == null) {
      return MemberInvitationOutcome.notSent;
    }
    final address = review._email!;
    final fence = review._fence;
    final key = Object.hash(fence.salt, school.id, address);
    review._started = true;
    review._email = null;
    try {
      final receipt = await _runMemberInvite(review, cancel, (reader) async {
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

  Future<T> _runMemberInvite<T>(ReviewedMemberInvitation review, CancelToken caller,
      Future<T> Function(_MemberInviteReader) task) async {
    final school = review._school, lease = review._lease;
    if (school == null || lease == null || caller.isCancelled ||
        !review.isCurrent || review._operation != null) {
      throw _forbidden;
    }
    final request = CancelToken();
    review._operation = request;
    void Function()? forward = request.cancel;
    unawaited(caller.whenCancel.then((_) => forward?.call()));
    try {
      return await Future.any<T>([
        task(_MemberInviteReader(this, school, lease, review, caller, request)).timeout(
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

final class _MemberInviteReader {
  _MemberInviteReader(this.directory, this.school, this.lease, this.review, this.caller, this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final AccessLease lease;
  final ReviewedMemberInvitation review;
  final CancelToken caller, request;
  String get path => '/api/v1/schools/${school.id}/member-invites';

  void current() {
    if (request.isCancelled || caller.isCancelled || !review.isCurrent ||
        !directory._session.isCurrentBearer(lease) ||
        !directory.canIssueOrdinaryMemberInvitation(school)) {
      throw _forbidden;
    }
  }

  Future<void> prove() async {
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
        !exact.single.canReadSchoolRoleCapabilities) {
      throw _forbidden;
    }
    current();
  }

  Future<String> read(String endpoint, {Map<String,Object>? body,
      void Function()? beforeSend, int expected = 200, int bound = 4096}) async {
    ResponseBody? remaining;
    try {
      current();
      if (body != null) {
        if (endpoint != path || expected != 201 || beforeSend == null) {
          throw _invalid;
        }
        beforeSend();
      }
      final reply = await directory._dio.request<ResponseBody>(endpoint, data: body,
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
