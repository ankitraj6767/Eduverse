part of 'school_directory.dart';

extension SchoolRoleCapabilitiesGrant on SchoolMembership {
  bool get canReadSchoolRoleCapabilities =>
      permissions.contains('schools.roles.manage');
}

typedef SchoolRoleCapability = ({String key, String groupName, String label});

final _roleCapabilityKey = RegExp(
  r'^[a-z][a-z0-9_-]*(?:\.[a-z][a-z0-9_-]*)+$',
);
final _roleCapabilityControls = RegExp(
  r'[<>\p{Cc}\p{Cf}\p{Cs}\p{Zl}\p{Zp}]',
  unicode: true,
);

String _roleCapabilityText(Object? value, int maximum) {
  if (value is! String ||
      value.isEmpty ||
      value.length > maximum ||
      value.trim() != value ||
      _roleCapabilityControls.hasMatch(value)) {
    throw _invalid;
  }
  return value;
}

List<SchoolRoleCapability> _readSchoolRoleCapabilities(String raw) {
  final wire = _StaffCategoryWire(raw);
  final rows = <SchoolRoleCapability>[];
  final keys = <String>{};
  wire._require(0x5b);
  if (!wire._take(0x5d)) {
    do {
      if (rows.length >= 200) throw _invalid;
      final row = wire._object(
        3,
        (name) => switch (name) {
          'key' || 'groupName' || 'label' => wire._string(),
          _ => throw _invalid,
        },
      );
      final key = _roleCapabilityText(row['key'], 80);
      if (_roleCapabilityKey.stringMatch(key) != key ||
          key == 'schools.roles.manage' ||
          !keys.add(key)) {
        throw _invalid;
      }
      rows.add((
        key: key,
        groupName: _roleCapabilityText(row['groupName'], 80),
        label: _roleCapabilityText(row['label'], 100),
      ));
    } while (wire._take(0x2c));
    wire._require(0x5d);
  }
  wire._end();
  return List.unmodifiable(rows);
}

extension SchoolRoleCapabilitiesDirectory on SchoolDirectory {
  Future<List<SchoolRoleCapability>> readSchoolRoleCapabilities(
    SchoolMembership school, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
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

    Future<SchoolMembership> prove() async {
      current();
      final memberships = await _readMemberships(
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      );
      current();
      final target = memberships.where((row) => row.id == school.id);
      if (target.length != 1 || !target.single.canReadSchoolRoleCapabilities) {
        throw _forbidden;
      }
      return target.single;
    }

    final before = await prove();
    final rows = await _read<List<SchoolRoleCapability>>(
      '/api/v1/schools/${school.id}/role-capabilities',
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 512 * 1024,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        final result = _readSchoolRoleCapabilities(raw);
        for (final row in result) {
          if (!school.permissions.contains(row.key) ||
              !before.permissions.contains(row.key)) {
            throw _forbidden;
          }
        }
        return result;
      },
    );
    final after = await prove();
    if (!after.permissions.containsAll(rows.map((row) => row.key))) {
      throw _forbidden;
    }
    current();
    return rows;
  });
}
