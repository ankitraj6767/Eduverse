part of 'school_directory.dart';

final class SchoolRoleDefinition {
  const SchoolRoleDefinition._(this.label, this.revision, this.permissions);
  final String label;
  final int revision;
  final List<String> permissions;
}

final _schoolRoleDefinitionUuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

List<SchoolRoleDefinition> _readSchoolRoleDefinitions(String raw) {
  final wire = _StaffCategoryWire(raw);
  final rows = <SchoolRoleDefinition>[];
  final ids = <String>{};
  final labels = <String>{};
  List<String> permissionKeys() {
    wire._require(0x5b);
    final values = <String>[];
    final unique = <String>{};
    if (!wire._take(0x5d)) {
      do {
        if (values.length == 200) throw _invalid;
        final key = _roleCapabilityText(wire._string(), 80);
        if (_roleCapabilityKey.stringMatch(key) != key || !unique.add(key)) {
          throw _invalid;
        }
        values.add(key);
      } while (wire._take(0x2c));
      wire._require(0x5d);
    }
    return List<String>.unmodifiable(values);
  }

  wire._require(0x5b);
  if (!wire._take(0x5d)) {
    do {
      if (rows.length == 200) throw _invalid;
      final row = wire._object(4, (key) => switch (key) {
        'id' || 'label' => wire._string(),
        'revision' => wire._revision(),
        'permissions' => permissionKeys(),
        _ => throw _invalid,
      });
      final id = row['id'] as String;
      final label = _roleCapabilityText(row['label'], 100);
      if (id.length != 36 ||
          _schoolRoleDefinitionUuid.stringMatch(id) != id ||
          id == '00000000-0000-0000-0000-000000000000' ||
          !ids.add(id) || !labels.add(label)) {
        throw _invalid;
      }
      // IDs are needed only to validate the bounded directory. No member,
      // assignment or role mutation locator is returned to the client UI.
      rows.add(SchoolRoleDefinition._(
        label, row['revision'] as int, row['permissions'] as List<String>,
      ));
    } while (wire._take(0x2c));
    wire._require(0x5d);
  }
  wire._end();
  return List<SchoolRoleDefinition>.unmodifiable(rows);
}

extension SchoolRoleDefinitionsDirectory on SchoolDirectory {
  Future<List<SchoolRoleDefinition>> readSchoolRoleDefinitions(
    SchoolMembership school, {required CancelToken cancel}
  ) => _withStaffFollowupTransport(cancel, (request) async {
    final generation = _session.generation;
    final foreground = _session.protectedReadEpoch;
    void current() {
      if (cancel.isCancelled || request.isCancelled) throw _unavailable;
      if (!school.canReadSchoolRoleCapabilities ||
          _session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          _session.generation != generation ||
          _session.protectedReadEpoch != foreground) {
        throw _forbidden;
      }
    }

    Future<void> prove() async {
      current();
      final memberships = await _readMemberships(
        cancel: request, retryUnauthorized: false,
        requireCompleteResponse: true, exactPrivateJson: true,
      );
      current();
      final exact = memberships.where((row) => row.id == school.id);
      if (exact.length != 1 || !exact.single.canReadSchoolRoleCapabilities) {
        throw _forbidden;
      }
    }

    await prove();
    final rows = await _read<List<SchoolRoleDefinition>>(
      '/api/v1/schools/${school.id}/roles',
      cancel: request, retryUnauthorized: false,
      requireCompleteResponse: true, requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true, rawJsonByteLimit: 4 * 1024 * 1024,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        return _readSchoolRoleDefinitions(raw);
      },
    );
    await prove();
    current();
    // Configured role definitions deliberately may include permissions the
    // current manager cannot delegate. They are not effective account grants.
    return rows;
  });
}
