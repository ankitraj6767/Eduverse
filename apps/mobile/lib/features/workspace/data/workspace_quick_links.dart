part of 'school_directory.dart';

enum StaffWorkspacePin { academicSetup, examSchedule }

extension WorkspaceQuickLinksDirectory on SchoolDirectory {
  /// Presentation shortcuts only. Destination APIs still authorize reads.
  Future<List<StaffWorkspacePin>> staffWorkspacePins(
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
    bool canRead(SchoolMembership member) =>
        member.permissions.contains('workspace_quick_links.read') &&
        (member.canReadAcademics || member.canReadStaffExamSchedule);
    if (!active() || !canRead(school)) return const [];
    Future<SchoolMembership?> current() async {
      final members = await _readMemberships(
        cancel: cancel,
        retryUnauthorized: false,
        requireCompleteResponse: true,
      );
      final exact = members.where((member) => member.id == school.id);
      if (!active() || exact.length != 1 || !canRead(exact.single)) {
        return null;
      }
      return exact.single;
    }

    try {
      final before = await current();
      if (before == null) return const [];
      final codes = await _read<List<String>>(
        '/api/v1/schools/${school.id}/workspace-quick-links',
        cancel: cancel,
        retryUnauthorized: false,
        rawJsonByteLimit: 512,
        requireCompleteResponse: true,
        requirePrivateNoStore: true,
        requireJsonMediaType: true,
        parse: (body) =>
            body is String ? decodeWorkspaceQuickLinks(body) : const [],
      );
      if (codes.isEmpty || !active()) return const [];
      final after = await current();
      if (after == null) return const [];
      return List.unmodifiable([
        for (final code in codes)
          if (code == 'ACADEMIC_SETUP' &&
              school.canReadAcademics &&
              before.canReadAcademics &&
              after.canReadAcademics)
            StaffWorkspacePin.academicSetup
          else if (code == 'EXAM_CALENDAR' &&
              school.canReadStaffExamSchedule &&
              before.canReadStaffExamSchedule &&
              after.canReadStaffExamSchedule)
            StaffWorkspacePin.examSchedule,
      ]);
    } catch (_) {
      // Absent, inaccessible or malformed pins leave normal tools unchanged.
      return const [];
    }
  }

  Future<bool> pinnedStaffExamSchedule(
    SchoolMembership school, {
    required CancelToken cancel,
  }) async =>
      (await staffWorkspacePins(school, cancel: cancel))
          .contains(StaffWorkspacePin.examSchedule);
}
