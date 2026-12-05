part of 'school_directory.dart';

extension WorkspaceQuickLinksDirectory on SchoolDirectory {
  /// A presentation shortcut, never a grant or a destination response.
  Future<bool> pinnedStaffExamSchedule(
    SchoolMembership school, {
    required CancelToken cancel,
  }) async {
    final account = _session.generation;
    final foreground = _session.protectedReadEpoch;
    bool active() =>
        !cancel.isCancelled &&
        _session.phase == SessionPhase.signedIn &&
        !_session.protectedReadsSuspended &&
        _session.generation == account &&
        _session.protectedReadEpoch == foreground;
    if (!active() || !school.canReadPinnedStaffExamSchedule) return false;
    try {
      // This optional shortcut must not proceed from a partial member list.
      // The original schedule continues to use its independent permissions.
      final current = await _readMemberships(
        cancel: cancel,
        retryUnauthorized: false,
        requireCompleteResponse: true,
      );
      final selected = current.where((member) => member.id == school.id);
      if (!active() ||
          selected.length != 1 ||
          !selected.single.canReadPinnedStaffExamSchedule) {
        return false;
      }
      final pinned = await _read(
        '/api/v1/schools/${school.id}/workspace-quick-links',
        cancel: cancel,
        retryUnauthorized: false,
        rawJsonByteLimit: 512,
        requireCompleteResponse: true,
        requirePrivateNoStore: true,
        requireJsonMediaType: true,
        parse: (body) => body is String && hasPinnedStaffExamSchedule(body),
      );
      return active() && pinned;
    } catch (_) {
      // Unavailable/malformed configuration never substitutes another school,
      // grants, a dashboard section, or an alternative destination.
      return false;
    }
  }
}
