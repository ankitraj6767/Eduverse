part of 'school_directory.dart';

extension ReviewedTransportIssueGrant on SchoolMembership {
  bool get canReviewTransportIssue => canReadTransportIssueReceipt &&
      (permissions.contains('transport.routes.read') ||
          permissions.contains('transport.routes.manage'));
}

typedef _TransportIssueScope = (SchoolDirectory, String, int, int);
typedef _TransportIssueStop = ({String id, String label, String? pickup, String? dropOff});

final class ReviewedTransportIssue {
  ReviewedTransportIssue._(
    this._scope, this._route, this._subject, this.operationId,
    this.routeLabel, this.routeCode, this.routeRevision, this._stops,
  );
  final _TransportIssueScope _scope;
  final String _route;
  String? _subject;
  final String operationId, routeLabel, routeCode;
  final int routeRevision;
  final List<_TransportIssueStop> _stops;
  bool _used = false;
  String? get reviewedSubject => _subject;
  String get routeReference => _route;
  int get stopCount => _stops.length;
  List<({String label, String? pickup, String? dropOff})> get stops =>
      List.unmodifiable(_stops.map((s) => (label: s.label, pickup: s.pickup, dropOff: s.dropOff)));

  /// Forget private transient target immediately when a review ends.
  void forget() { _subject = null; }
}

enum ReviewedTransportIssueOutcome { notSent, uncertain, recorded, recordedRevoked }

final class _TransportIssueFence {
  _TransportIssueFence(this.account);
  final int account;
  // Conservative route-wide hold after uncertain send; no target retained.
  final held = <(String, String)>{};
}
final _transportIssueFences = Expando<_TransportIssueFence>();

final _transportIssueRouteCode = RegExp(r'^[A-Z0-9][A-Z0-9_-]{0,29}$');
final _transportIssueClock = RegExp(r'^(?:[01][0-9]|2[0-3]):[0-5][0-9]$');

bool validReviewedTransportIssueSubject(String value) =>
    value.isNotEmpty && value.length <= 255 && value.trim() == value &&
    !_transportIssueSubjectControls.hasMatch(value) && !value.contains('\uFFFD');

String _newTransportIssueOperation() {
  final rng = Random.secure();
  final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0,8)}-${hex.substring(8,12)}-${hex.substring(12,16)}-'
      '${hex.substring(16,20)}-${hex.substring(20)}';
}

typedef _TransportIssuePlan = ({
  String id, String code, String label, int revision, List<_TransportIssueStop> stops,
});
typedef _TransportIssueRecorded = ({
  String operation, String grant, String subject, int revision, bool revoked,
});

String _issueLabel(String raw) {
  if (raw.isEmpty || raw.trim() != raw || raw.length > 120 ||
      _transportIssueSubjectControls.hasMatch(raw)) {
    throw _invalid;
  }
  return raw;
}

extension _ReviewedTransportIssueWire on _StaffCategoryWire {
  String? _issueClockValue() {
    _space();
    if (_wire.startsWith('null', _at)) {
      _at += 4;
      return null;
    }
    final value = _string();
    if (_transportIssueClock.stringMatch(value) != value) throw _invalid;
    return value;
  }

  List<_TransportIssueStop> _issueStops() {
    _require(0x5b);
    final rows = <_TransportIssueStop>[];
    final ids = <String>{};
    if (!_take(0x5d)) {
      do {
        if (rows.length == 80) throw _invalid;
        final missing = Object();
        final row = _object(5, (key) => switch (key) {
          'id' || 'label' => _string(),
          'position' => _revision(),
          'pickup' || 'dropOff' => _issueClockValue() ?? missing,
          _ => throw _invalid,
        });
        final id = row['id'] as String;
        final pickup = row['pickup'] == missing ? null : row['pickup'] as String;
        final dropOff = row['dropOff'] == missing ? null : row['dropOff'] as String;
        if (!_transportIssueCanonicalId(id) || !ids.add(id) ||
            row['position'] != rows.length + 1 || (pickup == null && dropOff == null)) {
          throw _invalid;
        }
        rows.add((id:id, label:_issueLabel(row['label'] as String), pickup:pickup, dropOff:dropOff));
      } while (_take(0x2c));
      _require(0x5d);
    }
    return List.unmodifiable(rows);
  }

  _TransportIssuePlan _issuePlan(String route) {
    final top = _object(2, (key) => switch (key) {
      'route' => _object(5, (key) => switch (key) {
        'id' || 'label' || 'code' || 'state' => _string(),
        'revision' => _revision(),
        _ => throw _invalid,
      }),
      'stops' => _issueStops(),
      _ => throw _invalid,
    });
    _end();
    final row = top['route'] as Map<String,Object?>;
    final id = row['id'] as String, code = row['code'] as String;
    if (id != route || !_transportIssueCanonicalId(id) ||
        row['state'] != 'PUBLISHED' || _transportIssueRouteCode.stringMatch(code) != code) {
      throw _invalid;
    }
    final stops = top['stops'] as List<_TransportIssueStop>;
    if (stops.isEmpty) throw _invalid;
    return (id:id, code:code, label:_issueLabel(row['label'] as String),
        revision:row['revision'] as int, stops:stops);
  }

  _TransportIssueRecorded _issueRecorded() {
    final row = _object(5, (key) => switch (key) {
      'operationId' || 'grantId' || 'subject' => _string(),
      'expectedRouteRevision' => _revision(),
      'revoked' => _boolean(),
      _ => throw _invalid,
    });
    _end();
    final operation = row['operationId'] as String, grant = row['grantId'] as String;
    final subject = row['subject'] as String;
    if (!_transportIssueCanonicalId(operation) || !_transportIssueCanonicalId(grant) ||
        !validReviewedTransportIssueSubject(subject)) {
      throw _invalid;
    }
    return (operation:operation, grant:grant, subject:subject,
        revision:row['expectedRouteRevision'] as int, revoked:row['revoked'] as bool);
  }
}

extension ReviewedTransportSupervisorIssueDirectory on SchoolDirectory {
  _TransportIssueScope _reviewIssueScope(SchoolMembership school) =>
      (this, school.id, _session.generation, _session.protectedReadEpoch);

  _TransportIssueFence _issueFence() {
    var fence = _transportIssueFences[this];
    if (fence == null || fence.account != _session.generation) {
      fence = _TransportIssueFence(_session.generation);
      _transportIssueFences[this] = fence;
    }
    return fence;
  }

  void _requireReviewedIssue(
    SchoolMembership school, _TransportIssueScope scope, CancelToken cancel,
    {bool issuing = true}
  ) {
    if (cancel.isCancelled) throw _unavailable;
    if (scope != _reviewIssueScope(school) || _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        !(issuing ? school.canReviewTransportIssue : school.canReadTransportIssueReceipt)) {
      throw _forbidden;
    }
  }

  Future<void> _proveReviewedIssue(
    SchoolMembership school, _TransportIssueScope scope, CancelToken cancel,
    {bool issuing = true}
  ) async {
    _requireReviewedIssue(school, scope, cancel, issuing: issuing);
    final members = await _readMemberships(
      cancel: cancel, retryUnauthorized:false,
      requireCompleteResponse:true, exactPrivateJson:true,
    );
    _requireReviewedIssue(school, scope, cancel, issuing: issuing);
    final exact = members.where((row) => row.id == school.id);
    if (exact.length != 1 ||
        !(issuing ? exact.single.canReviewTransportIssue : exact.single.canReadTransportIssueReceipt)) {
      throw _forbidden;
    }
  }

  String _issuePath(SchoolMembership school, String route) =>
      '/api/v1/schools/${school.id}/transport/routes/$route';

  Future<_TransportIssuePlan> _readIssuePlan(
    SchoolMembership school, _TransportIssueScope scope, String route, CancelToken cancel,
  ) async {
    await _proveReviewedIssue(school, scope, cancel);
    final result = await _read<_TransportIssuePlan>(
      _issuePath(school, route),
      cancel:cancel, retryUnauthorized:false, requireCompleteResponse:true,
      requirePrivateNoStore:true, requireExactUtf8JsonMediaType:true, rawJsonByteLimit:65536,
      parse:(raw) => raw is String
          ? _StaffCategoryWire(raw)._issuePlan(route) : throw _invalid,
    );
    await _proveReviewedIssue(school, scope, cancel);
    return result;
  }

  Future<ReviewedTransportIssue> reviewKnownTransportIssue(
    SchoolMembership school, String route, String subject,
    {required CancelToken cancel}
  ) => _withStaffFollowupTransport(cancel, (request) async {
    if (!_transportIssueCanonicalId(route) || !validReviewedTransportIssueSubject(subject)) {
      throw _invalid;
    }
    final scope = _reviewIssueScope(school);
    _requireReviewedIssue(school, scope, request);
    if (_issueFence().held.contains((school.id, route))) throw _forbidden;
    final plan = await _readIssuePlan(school, scope, route, request);
    _requireReviewedIssue(school, scope, request);
    if (_issueFence().held.contains((school.id, route))) throw _forbidden;
    return ReviewedTransportIssue._(
      scope, route, subject, _newTransportIssueOperation(),
      plan.label, plan.code, plan.revision, plan.stops,
    );
  });

  Future<ReviewedTransportIssueOutcome> issueReviewedTransportSupervisor(
    SchoolMembership school, ReviewedTransportIssue review,
    {required CancelToken cancel}
  ) async {
    final subject = review._subject;
    if (review._used || subject == null) return ReviewedTransportIssueOutcome.notSent;
    review._used = true;
    // The review remains transient and is never reusable. Only this local
    // call needs the subject to match the exact response and readback.
    review.forget();
    var sent = false;
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        final scope = review._scope;
        _requireReviewedIssue(school, scope, request);
        final key = (school.id, review._route);
        if (_issueFence().held.contains(key)) return ReviewedTransportIssueOutcome.notSent;
        final fresh = await _readIssuePlan(school, scope, review._route, request);
        if (fresh.revision != review.routeRevision || fresh.label != review.routeLabel ||
            fresh.code != review.routeCode || fresh.stops.length != review._stops.length) {
          return ReviewedTransportIssueOutcome.notSent;
        }
        for (var i = 0; i < fresh.stops.length; i++) {
          if (fresh.stops[i] != review._stops[i]) return ReviewedTransportIssueOutcome.notSent;
        }
        final lease = await _session.access();
        void current({bool issuing = true}) {
          _requireReviewedIssue(school, scope, request, issuing: issuing);
          if (cancel.isCancelled || !_session.isCurrent(lease)) throw _signedOut;
        }
        current();
        final fence = _issueFence();
        if (!fence.held.add(key)) return ReviewedTransportIssueOutcome.notSent;
        sent = true;
        final path = '${_issuePath(school, review._route)}/supervisor-issues';
        final reply = await _dio.post<ResponseBody>(
          path,
          data: {'operationId':review.operationId, 'subject':subject,
            'expectedRouteRevision':review.routeRevision},
          cancelToken:request,
          options: Options(
            followRedirects:false, responseType:ResponseType.stream,
            receiveDataWhenStatusError:false, validateStatus:(status) => status == 201,
            contentType:Headers.jsonContentType,
            headers:{'Authorization':'Bearer ${lease.token}', 'Accept':'application/json',
              'Cache-Control':'no-store'},
          ),
        );
        current();
        final body = reply.data;
        if (reply.statusCode != 201 || body == null ||
            !_staffFollowupPrivateReceipt(reply.headers)) {
          request.cancel();
          throw _invalid;
        }
        final wire = await readBoundedUtf8Body(
          body.stream, maxBytes:4096, ensureCurrent:() => current(),
          abort:request.cancel,
        );
        final length = reply.headers.value('content-length');
        if (length != null && reply.headers.value('content-encoding') == null &&
            int.tryParse(length) != utf8.encode(wire).length) {
          throw _invalid;
        }
        final posted = _StaffCategoryWire(wire)._issueRecorded();
        bool matches(_TransportIssueRecorded value) =>
            value.operation == review.operationId && value.subject == subject &&
            value.revision == review.routeRevision;
        if (!matches(posted) || posted.revoked) throw _invalid;

        // Historical recovery never needs a fresh published route or target
        // entitlement, only the original issuer's current manager authority.
        await _proveReviewedIssue(school, scope, request, issuing:false);
        final observed = await _read<_TransportIssueRecorded>(
          '$path/${review.operationId}',
          cancel:request, retryUnauthorized:false, requireCompleteResponse:true,
          requirePrivateNoStore:true, requireExactUtf8JsonMediaType:true, rawJsonByteLimit:4096,
          parse:(raw) => raw is String ? _StaffCategoryWire(raw)._issueRecorded() : throw _invalid,
        );
        await _proveReviewedIssue(school, scope, request, issuing:false);
        current(issuing:false);
        if (!matches(observed) || observed.grant != posted.grant) throw _invalid;
        fence.held.remove(key);
        return observed.revoked
            ? ReviewedTransportIssueOutcome.recordedRevoked
            : ReviewedTransportIssueOutcome.recorded;
      });
    } catch (_) {
      // A dispatched operation cannot be known absent, even on a transport
      // failure. Known-operation recovery is read-only and never resends.
      return sent ? ReviewedTransportIssueOutcome.uncertain : ReviewedTransportIssueOutcome.notSent;
    }
  }
}
