part of 'school_directory.dart';

extension WorkspaceQuickLinkConfigurationGrant on SchoolMembership {
  bool get canReadWorkspaceQuickLinkConfiguration =>
      permissions.contains('workspace_quick_links.configure');
}

enum ConfiguredWorkspaceTool {
  academicSetup('Academic setup'),
  curriculum('Curriculum'),
  examCalendar('School exam calendar'),
  schoolCalendar('School calendar events');

  const ConfiguredWorkspaceTool(this.label);
  final String label;
}

typedef WorkspaceQuickLinkConfiguration = ({
  int revision,
  List<ConfiguredWorkspaceTool> links,
});

List<ConfiguredWorkspaceTool> _readConfiguredTools(_StaffCategoryWire wire) {
  wire._require(0x5b);
  final selected = <ConfiguredWorkspaceTool>{};
  if (!wire._take(0x5d)) {
    do {
      final tool = switch (wire._string()) {
        'ACADEMIC_SETUP' => ConfiguredWorkspaceTool.academicSetup,
        'CURRICULUM' => ConfiguredWorkspaceTool.curriculum,
        'EXAM_CALENDAR' => ConfiguredWorkspaceTool.examCalendar,
        'SCHOOL_CALENDAR' => ConfiguredWorkspaceTool.schoolCalendar,
        _ => throw _invalid,
      };
      if (!selected.add(tool)) throw _invalid;
    } while (wire._take(0x2c));
    wire._require(0x5d);
  }
  return List.unmodifiable(selected);
}

WorkspaceQuickLinkConfiguration _readQuickLinkConfiguration(String raw) {
  final wire = _StaffCategoryWire(raw);
  final fields = wire._object(
    2,
    (key) => switch (key) {
      'revision' => wire._revision(),
      'links' => _readConfiguredTools(wire),
      _ => throw _invalid,
    },
  );
  wire._end();
  final revision = fields['revision']! as int;
  final links = fields['links']! as List<ConfiguredWorkspaceTool>;
  if (revision == 0 && links.isNotEmpty) throw _invalid;
  return (revision: revision, links: links);
}

extension WorkspaceQuickLinkConfigurationDirectory on SchoolDirectory {
  Future<WorkspaceQuickLinkConfiguration> readWorkspaceQuickLinkConfiguration(
    SchoolMembership school, {
    required CancelToken cancel,
  }) async {
    final account = _session.generation;
    final foreground = _session.protectedReadEpoch;
    void ensureCurrent() {
      if (cancel.isCancelled) throw _unavailable;
      if (!school.canReadWorkspaceQuickLinkConfiguration ||
          _session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          _session.generation != account ||
          _session.protectedReadEpoch != foreground) {
        throw _forbidden;
      }
    }

    Future<void> prove() async {
      ensureCurrent();
      final members = await _readMemberships(
        cancel: cancel,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      );
      ensureCurrent();
      final exact = members.where((member) => member.id == school.id);
      if (exact.length != 1 ||
          !exact.single.canReadWorkspaceQuickLinkConfiguration) {
        throw _forbidden;
      }
    }

    await prove();
    final result = await _read(
      '/api/v1/schools/${school.id}/workspace-quick-links/configuration',
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 1024,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        return _readQuickLinkConfiguration(raw);
      },
    );
    await prove();
    return result;
  }
}
