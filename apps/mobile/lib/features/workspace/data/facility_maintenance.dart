part of 'school_directory.dart';

enum FacilityMaintenanceKind {
  lighting('LIGHTING', 'Lighting'),
  plumbing('PLUMBING', 'Plumbing'),
  hvac('HVAC', 'Heating or cooling'),
  equipment('EQUIPMENT', 'Equipment'),
  furnishings('FURNISHINGS', 'Furnishings'),
  surface('SURFACE', 'Surface'),
  other('OTHER', 'Other physical issue');

  const FacilityMaintenanceKind(this._wire, this.label);
  final String _wire;
  final String label;
}

enum FacilityMaintenanceState {
  open('OPEN', 'Open'),
  triaged('TRIAGED', 'Triaged'),
  inProgress('IN_PROGRESS', 'In progress'),
  resolved('RESOLVED', 'Resolved'),
  declined('DECLINED', 'Declined'),
  cancelled('CANCELLED', 'Cancelled');

  const FacilityMaintenanceState(this._wire, this.label);
  final String _wire;
  final String label;

  bool _accepts(int revision) => switch (this) {
    open => revision == 0,
    triaged || cancelled => revision == 1,
    inProgress => revision == 2,
    resolved => revision == 3,
    declined => revision == 1 || revision == 2,
  };
}

final _maintenanceHidden = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\p{Cf}\p{Zl}\p{Zp}]',
  unicode: true,
);
final _maintenanceContacts = RegExp(
  r'(?:https?://|www\.|mailto:|\S+@\S+|(?:\+?\d[ .()\-]*){7,})',
  caseSensitive: false,
);

bool _isMaintenancePlain(String input) =>
    input.length <= 120 &&
    input.trim().isNotEmpty &&
    !_maintenanceHidden.hasMatch(input);

class FacilityMaintenanceCursor {
  const FacilityMaintenanceCursor._(this._scope, this._facility, this._last);
  final _FacilityScope _scope;
  final _FacilityId _facility;
  final String _last;
}

class OwnFacilityMaintenanceRequest {
  const OwnFacilityMaintenanceRequest._(
    this._scope,
    this._facility,
    this._key,
    this.kind,
    this.summary,
    this.state,
    this._revision,
    this.reportedAt,
    this.changedAt,
  );
  final _FacilityScope _scope;
  final _FacilityId _facility;
  final String _key;
  final FacilityMaintenanceKind kind;
  final String summary;
  final FacilityMaintenanceState state;
  final int _revision;
  final DateTime reportedAt;
  final DateTime changedAt;
  bool get canCancel =>
      state == FacilityMaintenanceState.open && _revision == 0;

  static OwnFacilityMaintenanceRequest _parse(
    _FacilityScope scope,
    _FacilityId facility,
    Map<String, Object?> json,
  ) {
    if (json.length != 7) throw _invalid;
    final kind = FacilityMaintenanceKind.values
        .where((kind) => kind._wire == json['kind'])
        .firstOrNull;
    final state = FacilityMaintenanceState.values
        .where((state) => state._wire == json['state'])
        .firstOrNull;
    final revision = json['revision'];
    final text = _field(json, 'summary', 120);
    final reported = _directoryInstant(json, 'reportedAt').toUtc();
    final changed = _directoryInstant(json, 'changedAt').toUtc();
    if (kind == null ||
        state == null ||
        revision is! int ||
        !state._accepts(revision) ||
        !_isMaintenancePlain(text) ||
        changed.isBefore(reported) ||
        (revision == 0 && changed != reported)) {
      throw _invalid;
    }
    return OwnFacilityMaintenanceRequest._(
      scope,
      facility,
      _id(json),
      kind,
      text,
      state,
      revision,
      reported,
      changed,
    );
  }

  bool _sameRequest(OwnFacilityMaintenanceRequest other) =>
      _key == other._key &&
      _facility == other._facility &&
      _scope == other._scope &&
      kind == other.kind &&
      summary == other.summary &&
      reportedAt == other.reportedAt;
}

class OwnMaintenancePage {
  const OwnMaintenancePage._(this.facility, this.rows, this.next);
  final PrivateFacility facility;
  final List<OwnFacilityMaintenanceRequest> rows;
  final FacilityMaintenanceCursor? next;
}

class ReviewedMaintenanceReport {
  const ReviewedMaintenanceReport._(
    this.facility,
    this.kind,
    this.summary,
    this._operation,
  );
  final PrivateFacility facility;
  final FacilityMaintenanceKind kind;
  final String summary;
  final String _operation;

  static ReviewedMaintenanceReport? review(
    PrivateFacility facility,
    FacilityMaintenanceKind kind,
    String summary,
  ) {
    if (facility.state == FacilityState.retired ||
        !_isMaintenancePlain(summary) ||
        _maintenanceContacts.hasMatch(summary)) {
      return null;
    }
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
    final op =
        '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
    return ReviewedMaintenanceReport._(facility, kind, summary.trim(), op);
  }
}

enum MaintenanceWriteIssue { denied, signedOut, stale, notSent, unconfirmed }

class MaintenanceWriteFailure implements Exception {
  const MaintenanceWriteFailure(this.issue);
  final MaintenanceWriteIssue issue;
}

const _maintenanceDenied = MaintenanceWriteFailure(
  MaintenanceWriteIssue.denied,
);
const _maintenanceStale = MaintenanceWriteFailure(MaintenanceWriteIssue.stale);

extension FacilityMaintenanceDirectory on SchoolDirectory {
  String _ownMaintenancePath(SchoolMembership school, _FacilityId facility) =>
      '${_facilityPath(school, facility)}/maintenance/my-requests';

  Future<PrivateFacility> _proveMaintenanceRoom(
    SchoolMembership school,
    PrivateFacility selected,
    CancelToken? cancel,
  ) async {
    final scope = _facilityScope(school);
    if (!school.canReportFacilityMaintenance || scope != selected._scope) {
      throw _forbidden;
    }
    final exact = (await facilityDetail(
      school,
      selected,
      cancel: cancel,
    )).record;
    final allowed = await _getObject(
      '${_facilityRoot(school)}/maintenance/capabilities',
      cancel: cancel,
      parse: (json) {
        final report = json['canReport'];
        if (json.length != 3 ||
            report is! bool ||
            json['canRead'] is! bool ||
            json['canManage'] is! bool) {
          throw _invalid;
        }
        return report;
      },
    );
    if (!allowed || scope != _facilityScope(school)) throw _forbidden;
    return exact;
  }

  Future<OwnMaintenancePage> ownFacilityMaintenance(
    SchoolMembership school,
    PrivateFacility facility, {
    FacilityMaintenanceCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _facilityScope(school);
    if (facility._scope != scope ||
        (after != null &&
            (after._scope != scope || after._facility != facility._exact))) {
      throw _forbidden;
    }
    final exact = await _proveMaintenanceRoom(school, facility, cancel);
    final rows = await _get(
      _ownMaintenancePath(school, exact._exact),
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      cancel: cancel,
      parse: (row) =>
          OwnFacilityMaintenanceRequest._parse(scope, exact._exact, row),
    );
    if (scope != _facilityScope(school)) throw _forbidden;
    _validateFacilityOrder(rows, after?._last, (row) => row._key);
    return OwnMaintenancePage._(
      exact,
      List.unmodifiable(rows),
      rows.length == SchoolDirectory.pageSize
          ? FacilityMaintenanceCursor._(scope, exact._exact, rows.last._key)
          : null,
    );
  }

  Future<OwnFacilityMaintenanceRequest> ownFacilityMaintenanceRequest(
    SchoolMembership school,
    PrivateFacility facility,
    OwnFacilityMaintenanceRequest selected, {
    CancelToken? cancel,
  }) async {
    final scope = _facilityScope(school);
    if (facility._scope != scope ||
        selected._scope != scope ||
        selected._facility != facility._exact) {
      throw _forbidden;
    }
    await _proveMaintenanceRoom(school, facility, cancel);
    final row = await _getObject(
      '${_ownMaintenancePath(school, facility._exact)}/${selected._key}',
      cancel: cancel,
      parse: (wire) =>
          OwnFacilityMaintenanceRequest._parse(scope, facility._exact, wire),
    );
    if (scope != _facilityScope(school) || !row._sameRequest(selected)) {
      throw _forbidden;
    }
    if (row._revision < selected._revision ||
        (row._revision == selected._revision && row.state != selected.state)) {
      throw _invalid;
    }
    return row;
  }

  Future<void> submitReviewedFacilityMaintenance(
    SchoolMembership school,
    ReviewedMaintenanceReport review, {
    required CancelToken cancel,
  }) => _writeMaintenance(
    school,
    review.facility._scope,
    cancel,
    preflight: () async {
      final fresh = await _proveMaintenanceRoom(
        school,
        review.facility,
        cancel,
      );
      if (fresh.state == FacilityState.retired ||
          fresh.label != review.facility.label) {
        throw _maintenanceStale;
      }
    },
    path: _ownMaintenancePath(school, review.facility._exact),
    method: 'POST',
    body: {
      'kind': review.kind._wire,
      'summary': review.summary,
      'operationId': review._operation,
    },
    receipt: (_, state, revision) => state == 'OPEN' && revision == 0,
  );

  Future<void> cancelReviewedFacilityMaintenance(
    SchoolMembership school,
    PrivateFacility room,
    OwnFacilityMaintenanceRequest review, {
    required CancelToken cancel,
  }) async {
    final scope = _facilityScope(school);
    if (scope != room._scope ||
        scope != review._scope ||
        room._exact != review._facility ||
        !review.canCancel) {
      throw _maintenanceDenied;
    }
    await _writeMaintenance(
      school,
      scope,
      cancel,
      preflight: () async {
        final fresh = await ownFacilityMaintenanceRequest(
          school,
          room,
          review,
          cancel: cancel,
        );
        if (!fresh.canCancel || fresh._revision != review._revision) {
          throw _maintenanceStale;
        }
      },
      path:
          '${_ownMaintenancePath(school, room._exact)}/${review._key}/cancellation',
      method: 'PUT',
      body: {'expectedRevision': review._revision},
      receipt: (id, state, revision) =>
          id == review._key &&
          state == 'CANCELLED' &&
          revision == review._revision + 1,
    );
  }

  Future<void> _writeMaintenance(
    SchoolMembership school,
    _FacilityScope scope,
    CancelToken cancel, {
    required Future<void> Function() preflight,
    required String path,
    required String method,
    required Map<String, Object?> body,
    required bool Function(String id, Object? state, int revision) receipt,
  }) async {
    const signedOut = MaintenanceWriteFailure(MaintenanceWriteIssue.signedOut);
    const notSent = MaintenanceWriteFailure(MaintenanceWriteIssue.notSent);
    const unknown = MaintenanceWriteFailure(MaintenanceWriteIssue.unconfirmed);
    final AccessLease lease;
    try {
      if (scope != _facilityScope(school)) throw _maintenanceDenied;
      if (cancel.isCancelled) throw signedOut;
      await preflight();
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw signedOut;
    } on DirectoryFailure catch (error) {
      throw switch (error.kind) {
        DirectoryFailureKind.forbidden => _maintenanceDenied,
        DirectoryFailureKind.signInRequired => signedOut,
        _ => notSent,
      };
    } on MaintenanceWriteFailure {
      rethrow;
    } catch (_) {
      throw notSent;
    }
    bool current() =>
        !cancel.isCancelled &&
        _session.isCurrent(lease) &&
        scope == _facilityScope(school);
    if (!current()) throw signedOut;
    try {
      final reply = await _dio.request<Object?>(
        path,
        data: body,
        cancelToken: cancel,
        options: Options(
          method: method,
          contentType: Headers.jsonContentType,
          followRedirects: false,
          validateStatus: (code) =>
              code == 200 || (method == 'POST' && code == 201),
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      if (!current()) throw signedOut;
      final json = reply.data;
      if (json is! Map<String, Object?> || json.length != 3) throw unknown;
      final revision = json['revision'];
      if (revision is! int || !receipt(_id(json), json['state'], revision)) {
        throw unknown;
      }
    } on DioException catch (error) {
      if (!current()) throw signedOut;
      throw switch (error.response?.statusCode) {
        400 || 404 || 409 => _maintenanceStale,
        401 => signedOut,
        403 => _maintenanceDenied,
        _ => unknown,
      };
    } on MaintenanceWriteFailure {
      rethrow;
    } catch (_) {
      if (!current()) throw signedOut;
      throw unknown;
    }
  }
}
