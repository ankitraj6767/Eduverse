part of 'school_directory.dart';

extension ClassActivityMembership on SchoolMembership {
  bool get canReadClassActivity =>
      permissions.contains('class_activities.read');
}

const _classActivityLabels = {
  'ART': 'Art',
  'GROUP_PLAY': 'Group play',
  'MOVEMENT': 'Movement',
  'MUSIC': 'Music',
  'OUTDOOR_PLAY': 'Outdoor play',
  'STORY_TIME': 'Story time',
};

class StaffClassActivityDay {
  const StaffClassActivityDay._(this.day, this.timezone, this.labels);

  final String day;
  final String timezone;
  final List<String> labels;

  // Validate a civil date without interpreting it as the device's local instant.
  static String? reviewDate(AssignedClass assigned, String value) {
    try {
      final day = _date({'day': value}, 'day');
      return day.isBefore(assigned.startsOn) || day.isAfter(assigned.endsOn)
          ? null
          : value;
    } on DirectoryFailure {
      return null;
    }
  }
}

StaffClassActivityDay _parseClassActivityDay(Object? raw, String day) {
  if (raw is! String) throw _invalid;
  final wire = _StaffCategoryWire(raw);
  final fields = wire._object(
    3,
    (key) => switch (key) {
      'day' || 'timezone' => wire._string(),
      'categories' => _parseClassActivityLabels(wire),
      _ => throw _invalid,
    },
  );
  wire._end();
  if (fields['day'] != day) throw _invalid;
  return StaffClassActivityDay._(
    day,
    _managedConferenceZone(fields),
    fields['categories']! as List<String>,
  );
}

List<String> _parseClassActivityLabels(_StaffCategoryWire wire) {
  wire._require(0x5b);
  final labels = <String>[];
  String? previous;
  if (!wire._take(0x5d)) {
    do {
      final code = wire._string();
      final label = _classActivityLabels[code];
      if (label == null ||
          labels.length == _classActivityLabels.length ||
          (previous != null && previous.compareTo(code) >= 0)) {
        throw _invalid;
      }
      labels.add(label);
      previous = code;
    } while (wire._take(0x2c));
    wire._require(0x5d);
  }
  return List.unmodifiable(labels);
}

extension AssignedClassActivityDirectory on SchoolDirectory {
  Future<StaffClassActivityDay> readAssignedClassActivity(
    SchoolMembership school,
    AssignedClass assigned,
    String day, {
    required CancelToken cancel,
  }) => _boundedStaffQuizStatus(cancel, (request) async {
    final path = _assignedPath(school, assigned);
    if (StaffClassActivityDay.reviewDate(assigned, day) == null) {
      throw _invalidDate;
    }

    void current() {
      if (cancel.isCancelled || request.isCancelled) throw _unavailable;
      if (_session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          !school.canReadClassActivity ||
          _assignedPath(school, assigned) != path) {
        throw _forbidden;
      }
    }

    Future<void> verifyAssignment() async {
      current();
      final currentSchool = (await _readMemberships(
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      )).where((row) => row.id == school.id).firstOrNull;
      current();
      if (currentSchool == null ||
          !currentSchool.canReadClassActivity ||
          currentSchool.displayName != school.displayName) {
        throw _forbidden;
      }
      final assignments = await _readAssignedClasses(
        currentSchool,
        cancel: request,
        exactReviewProof: true,
      );
      current();
      final exact = assignments
          .where(
            (row) =>
                row.yearId == assigned.yearId &&
                row.classId == assigned.classId,
          )
          .firstOrNull;
      if (exact == null ||
          exact.yearLabel != assigned.yearLabel ||
          exact.label != assigned.label ||
          exact.section != assigned.section ||
          exact.startsOn != assigned.startsOn ||
          exact.endsOn != assigned.endsOn) {
        throw _forbidden;
      }
    }

    await verifyAssignment();
    final result = await _read(
      '$path/activity-log/$day',
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 2048,
      parse: (raw) => _parseClassActivityDay(raw, day),
    );
    await verifyAssignment();
    return result;
  });
}
