part of 'school_directory.dart';

extension SchoolModuleOverviewGrant on SchoolMembership {
  bool get canReadSchoolModuleOverview =>
      permissions.contains('schools.modules.manage');
}

typedef SchoolModuleSetting = ({String key, bool enabled, int revision});

final _overviewModuleKey = RegExp(r'^[a-z][a-z0-9_-]{0,39}$');

List<SchoolModuleSetting> _readSchoolModuleSettings(String raw) {
  final wire = _StaffCategoryWire(raw);
  final settings = <SchoolModuleSetting>[];
  final keys = <String>{};
  wire._require(0x5b);
  if (!wire._take(0x5d)) {
    do {
      if (settings.length == 100) throw _invalid;
      final fields = wire._object(
        3,
        (name) => switch (name) {
          'key' => wire._string(),
          'enabled' => wire._boolean(),
          'revision' => wire._revision(),
          _ => throw _invalid,
        },
      );
      final key = fields['key']! as String;
      if (_overviewModuleKey.stringMatch(key) != key || !keys.add(key)) {
        throw _invalid;
      }
      settings.add((
        key: key,
        enabled: fields['enabled']! as bool,
        revision: fields['revision']! as int,
      ));
    } while (wire._take(0x2c));
    wire._require(0x5d);
  }
  wire._end();
  return List.unmodifiable(settings);
}

extension SchoolModuleOverviewDirectory on SchoolDirectory {
  Future<List<SchoolModuleSetting>> readSchoolModuleOverview(
    SchoolMembership school, {
    required CancelToken cancel,
  }) async {
    final account = _session.generation;
    final foreground = _session.protectedReadEpoch;
    void ensureCurrent() {
      if (cancel.isCancelled) throw _unavailable;
      if (!school.canReadSchoolModuleOverview ||
          _session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          _session.generation != account ||
          _session.protectedReadEpoch != foreground) {
        throw _forbidden;
      }
    }

    Future<void> reprove() async {
      ensureCurrent();
      final memberships = await _readMemberships(
        cancel: cancel,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      );
      ensureCurrent();
      final target = memberships.where((member) => member.id == school.id);
      if (target.length != 1 || !target.single.canReadSchoolModuleOverview) {
        throw _forbidden;
      }
    }

    await reprove();
    final settings = await _read(
      '/api/v1/schools/${school.id}/modules',
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 16 * 1024,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        return _readSchoolModuleSettings(raw);
      },
    );
    await reprove();
    return settings;
  }
}
