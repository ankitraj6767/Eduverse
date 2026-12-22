part of 'school_directory.dart';

extension TransportIssueReceiptGrant on SchoolMembership {
  bool get canReadTransportIssueReceipt =>
      permissions.contains('transport.supervisors.manage');
}

final _transportIssueUuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);
bool _transportIssueCanonicalId(String value) =>
    value.length == 36 &&
    _transportIssueUuid.stringMatch(value) == value &&
    value != '00000000-0000-0000-0000-000000000000';

final _transportIssueSubjectControls = RegExp(
  r'[\p{Cc}\p{Cs}\p{Cf}]',
  unicode: true,
);

final class TransportIssueReceiptReference {
  const TransportIssueReceiptReference._(this._route, this._operation);
  final String _route;
  final String _operation;

  static TransportIssueReceiptReference? tryParse(String route, String operation) {
    final first = _transportIssueCanonicalId(route);
    final second = _transportIssueCanonicalId(operation);
    if (!first || !second) return null;
    return TransportIssueReceiptReference._(route, operation);
  }
}

/// Stored revocation flag only; a non-revoked receipt is not an entitlement.
enum RecordedTransportIssueRevocation { revoked, notRecorded }

extension ExactTransportIssueReceiptDirectory on SchoolDirectory {
  Future<RecordedTransportIssueRevocation> exactTransportIssueReceipt(
    SchoolMembership school,
    TransportIssueReceiptReference reference, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final scope = (this, school.id, _session.generation, _session.protectedReadEpoch);
    void ensureCurrent() {
      if (request.isCancelled) throw _unavailable;
      if (!school.canReadTransportIssueReceipt ||
          scope != (this, school.id, _session.generation, _session.protectedReadEpoch) ||
          _session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended) {
        throw _forbidden;
      }
    }

    Future<void> proveManager() async {
      ensureCurrent();
      final memberships = await _readMemberships(
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      );
      ensureCurrent();
      final exact = memberships.where((row) => row.id == school.id);
      if (exact.length != 1 || !exact.single.canReadTransportIssueReceipt) {
        throw _forbidden;
      }
    }

    await proveManager();
    // The exact native route checks the current school manager and original issuer in
    // the same snapshot as the recorded operation. No discovery route is needed.
    final result = await _read<RecordedTransportIssueRevocation>(
      '/api/v1/schools/${school.id}/transport/routes/${reference._route}'
      '/supervisor-issues/${reference._operation}',
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 4096,
      parse: (wire) {
        if (wire is! String) throw _invalid;
        final decoder = _StaffCategoryWire(wire);
        final row = decoder._object(
          5,
          (key) => switch (key) {
            'operationId' || 'grantId' || 'subject' => decoder._string(),
            'expectedRouteRevision' => decoder._revision(),
            'revoked' => decoder._boolean(),
            _ => throw _invalid,
          },
        );
        decoder._end();
        final operationId = row['operationId'] as String;
        final grantId = row['grantId'] as String;
        final subject = row['subject'] as String;
        if (!_transportIssueCanonicalId(operationId) ||
            !_transportIssueCanonicalId(grantId) ||
            subject.isEmpty || subject.length > 255 ||
            subject.trim() != subject || _transportIssueSubjectControls.hasMatch(subject)) {
          throw _invalid;
        }
        if (operationId != reference._operation) throw _forbidden;
        // The raw target subject, grant ID and revision are validated but not retained.
        return row['revoked'] == true
            ? RecordedTransportIssueRevocation.revoked
            : RecordedTransportIssueRevocation.notRecorded;
      },
    );
    await proveManager();
    return result;
  });
}
