part of 'school_directory.dart';

enum InvitationFailureKind {
  invalidInput,
  signInRequired,
  denied,
  unavailable,
  unconfirmed,
}

class InvitationFailure implements Exception {
  const InvitationFailure(this.kind);
  final InvitationFailureKind kind;
}

final _inviteCode = RegExp(r'^[A-Za-z0-9_-]{43}$');

bool isInvitationSchoolId(String input) =>
    input.length == 36 && _uuid.hasMatch(input);

bool isSchoolInvitationCode(String input) =>
    input.length == 43 && _inviteCode.hasMatch(input);

extension SchoolInvitationDirectory on SchoolDirectory {
  /// One write attempt only. A transport failure may occur after the server
  /// consumes the invitation; never retry the request automatically.
  Future<void> redeemInvitation(
    String schoolId,
    String code, {
    CancelToken? cancel,
  }) async {
    if (!isInvitationSchoolId(schoolId) || !isSchoolInvitationCode(code)) {
      throw const InvitationFailure(InvitationFailureKind.invalidInput);
    }

    if (cancel?.isCancelled ?? false) {
      throw const InvitationFailure(InvitationFailureKind.signInRequired);
    }
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw const InvitationFailure(InvitationFailureKind.signInRequired);
    } catch (_) {
      throw const InvitationFailure(InvitationFailureKind.unconfirmed);
    }
    bool current() =>
        _session.isCurrent(lease) && !(cancel?.isCancelled ?? false);
    if (!current()) {
      throw const InvitationFailure(InvitationFailureKind.signInRequired);
    }
    try {
      await _dio.post<void>(
        '/api/v1/schools/$schoolId/member-invites/redeem',
        data: {'token': code},
        cancelToken: cancel,
        options: Options(
          followRedirects: false,
          responseType: ResponseType.plain,
          validateStatus: (status) => status == 204,
          contentType: Headers.jsonContentType,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Cache-Control': 'no-store',
          },
        ),
      );
    } on DioException catch (error) {
      // Do not let error objects carrying request data leave this boundary.
      final kind = switch (error.response?.statusCode) {
        400 => InvitationFailureKind.invalidInput,
        401 => InvitationFailureKind.signInRequired,
        403 => InvitationFailureKind.denied,
        404 => InvitationFailureKind.unavailable,
        _ => InvitationFailureKind.unconfirmed,
      };
      if (!current()) {
        throw const InvitationFailure(InvitationFailureKind.signInRequired);
      }
      throw InvitationFailure(kind);
    } catch (_) {
      throw const InvitationFailure(InvitationFailureKind.unconfirmed);
    }
    if (!current()) {
      throw const InvitationFailure(InvitationFailureKind.signInRequired);
    }
  }
}
