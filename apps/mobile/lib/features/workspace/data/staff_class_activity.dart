part of 'school_directory.dart';

extension ClassActivityMembership on SchoolMembership {
  bool get canReadClassActivity =>
      permissions.contains('class_activities.read');

  bool get canRecordClassActivity =>
      canReadClassActivity && permissions.contains('class_activities.record');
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
  const StaffClassActivityDay._(
    this.day,
    this.timezone,
    this.labels,
    this._assigned,
    this.canRecord,
  );

  final String day;
  final String timezone;
  final List<String> labels;
  final AssignedClass _assigned;
  final bool canRecord;

  Iterable<String> get availableLabels => canRecord
      ? _classActivityLabels.values.where((label) => !labels.contains(label))
      : const <String>[];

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

StaffClassActivityDay _parseClassActivityDay(
  Object? raw,
  String day,
  AssignedClass assigned,
) {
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
    assigned,
    false,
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

enum StaffClassActivityRecordIssue { notSent, rejected, uncertain }

extension AssignedClassActivityDirectory on SchoolDirectory {
  Future<StaffClassActivityDay> readAssignedClassActivity(
    SchoolMembership school,
    AssignedClass assigned,
    String day, {
    required CancelToken cancel,
  }) => _readClassActivity(school, assigned, day, cancel, writing: false);

  Future<StaffClassActivityDay> _readClassActivity(
    SchoolMembership school,
    AssignedClass assigned,
    String day,
    CancelToken cancel, {
    required bool writing,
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
          (writing && !school.canRecordClassActivity) ||
          _assignedPath(school, assigned) != path) {
        throw _forbidden;
      }
    }

    Future<bool> verifyAssignment() async {
      current();
      final schools = (await _readMemberships(
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      )).where((row) => row.id == school.id).toList();
      current();
      if (schools.length != 1 ||
          schools.single.displayName != school.displayName ||
          !schools.single.canReadClassActivity ||
          (writing && !schools.single.canRecordClassActivity)) {
        throw _forbidden;
      }
      final currentSchool = schools.single;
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
      return currentSchool.canRecordClassActivity;
    }

    final before = await verifyAssignment();
    final result = await _read(
      '$path/activity-log/$day',
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 2048,
      parse: (raw) => _parseClassActivityDay(raw, day, assigned),
    );
    final after = await verifyAssignment();
    return StaffClassActivityDay._(
      result.day,
      result.timezone,
      result.labels,
      assigned,
      school.canRecordClassActivity && before && after,
    );
  });

  /// A reviewed, same-scope operation. There is no automatic PUT retry.
  Future<StaffClassActivityDay> recordAssignedClassActivity(
    SchoolMembership school,
    AssignedClass assigned,
    StaffClassActivityDay review,
    String label, {
    required CancelToken cancel,
  }) async {
    final category = _classActivityLabels.entries
        .where((entry) => entry.value == label)
        .firstOrNull
        ?.key;
    var started = false;
    try {
      final path = _assignedPath(school, assigned);
      if (category == null ||
          !identical(review._assigned, assigned) ||
          !review.availableLabels.contains(label)) {
        throw StaffClassActivityRecordIssue.notSent;
      }
      if (cancel.isCancelled) throw StaffClassActivityRecordIssue.notSent;
      final lease = await _session.access();
      final before = await _readClassActivity(
        school,
        assigned,
        review.day,
        cancel,
        writing: true,
      );
      if (!_session.isCurrent(lease) ||
          before.timezone != review.timezone ||
          !before.availableLabels.contains(label)) {
        throw StaffClassActivityRecordIssue.notSent;
      }
      await _boundedStaffQuizStatus(cancel, (request) async {
        void current() {
          if (cancel.isCancelled ||
              request.isCancelled ||
              _session.protectedReadsSuspended ||
              !_session.isCurrent(lease) ||
              _assignedPath(school, assigned) != path) {
            throw _unavailable;
          }
        }

        current();
        started = true;
        final response = await _dio.put<ResponseBody>(
          '$path/activity-log/${review.day}/$category',
          data: const <String, Object>{},
          cancelToken: request,
          options: Options(
            followRedirects: false,
            responseType: ResponseType.stream,
            receiveDataWhenStatusError: false,
            validateStatus: (code) => code == 204,
            contentType: Headers.jsonContentType,
            headers: {
              'Authorization': 'Bearer ${lease.token}',
              'Cache-Control': 'no-store',
            },
          ),
        );
        current();
        final cache = response.headers.map.entries
            .where((entry) => entry.key.toLowerCase() == 'cache-control')
            .expand((entry) => entry.value)
            .expand((value) => value.split(','))
            .map((part) => part.trim().toLowerCase())
            .toList();
        const allowed = {
          'no-store',
          'private',
          'no-cache',
          'max-age=0',
          'must-revalidate',
        };
        final body = response.data;
        if (body == null ||
            response.headers.map.keys.any(
              (key) => key.toLowerCase() == 'content-range',
            ) ||
            !cache.contains('no-store') ||
            !cache.every(allowed.contains)) {
          throw _invalid;
        }
        final wire = await readBoundedUtf8Body(
          body.stream,
          maxBytes: 1,
          ensureCurrent: current,
          abort: () => request.cancel(),
        );
        if (wire.isNotEmpty) throw _invalid;
      });
      final after = await _readClassActivity(
        school,
        assigned,
        review.day,
        cancel,
        writing: true,
      );
      if (!_session.isCurrent(lease) ||
          after.timezone != review.timezone ||
          !after.labels.contains(label)) {
        throw StaffClassActivityRecordIssue.uncertain;
      }
      return after;
    } on StaffClassActivityRecordIssue {
      rethrow;
    } catch (error) {
      if (!started) throw StaffClassActivityRecordIssue.notSent;
      if (error is DioException &&
          const {
            400,
            401,
            403,
            404,
            415,
          }.contains(error.response?.statusCode)) {
        throw StaffClassActivityRecordIssue.rejected;
      }
      throw StaffClassActivityRecordIssue.uncertain;
    }
  }
}
