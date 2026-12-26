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


// One exact, positive participation marker. This is not attendance or assessment.
extension ActivityParticipationMembership on SchoolMembership {
  bool get canReadActivityParticipation =>
      canReadStudents && canReadClassActivity &&
      permissions.contains('class_activity_participation.read');
  bool get canRecordActivityParticipation =>
      canReadActivityParticipation && permissions.contains('class_activity_participation.record');
}

enum ActivityParticipationOutcome { notSent, recorded, uncertain }

final class ActivityParticipationRoster {
  ActivityParticipationRoster._(this._directory, this._school, this._assigned,
      this._day, this._category, this._after, this._lease, this._rows, this._next);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  AssignedClass? _assigned;
  StaffClassActivityDay? _day;
  String? _category;
  String? _after;
  AccessLease? _lease;
  List<StudentSummary> _rows;
  String? _next;
  void Function()? _unregister;

  bool get current {
    final lease = _lease;
    if (lease == null || !_directory._session.isCurrentBearer(lease)) forget();
    return _lease != null;
  }
  List<StudentSummary> get students => current ? _rows : const [];
  String? get next => current ? _next : null;
  void forget() {
    _unregister?.call();
    _unregister = null;
    _school = null;
    _assigned = null;
    _day = null;
    _category = null;
    _after = null;
    _lease = null;
    _rows = const [];
    _next = null;
  }
}

typedef _ParticipationKey = (String, String, String, String, String, String);

final class ReviewedActivityParticipation {
  ReviewedActivityParticipation._(this._directory, this._school, this._assigned,
      this._day, this._category, this._after, this._student, this._lease, this._lifetime);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  AssignedClass? _assigned;
  StaffClassActivityDay? _day;
  String? _category;
  String? _after;
  StudentSummary? _student;
  AccessLease? _lease;
  final CancelToken _lifetime;
  CancelToken? _operation;
  void Function()? _unregister;
  void Function()? _detachLifetime;
  bool? _recorded;
  bool _canWrite = false;
  bool _attempted = false, _busy = false;

  bool get current {
    final lease = _lease;
    if (_lifetime.isCancelled || lease == null ||
        !_directory._session.isCurrentBearer(lease)) {
      forget();
    }
    return _lease != null;
  }
  String? get studentName => current ? _student?.displayName : null;
  bool? get recorded => current ? _recorded : null;
  bool get mayConfirm => current && !_attempted && !_busy && _canWrite &&
      _recorded == false && _directory._participationFenceAvailable(_key);
  bool get mayObserve => current && _attempted && !_busy && _recorded != true;
  _ParticipationKey get _key => (_school!.id, _assigned!.yearId,
      _assigned!.classId, _day!.day, _category!, _student!.id);

  void _watch() {
    _unregister = _directory._session.registerAccessCleanup(_lease!, forget);
    void Function()? forward = forget;
    _detachLifetime = () { forward = null; };
    unawaited(_lifetime.whenCancel.then<void>((_) => forward?.call()));
  }
  void forget() {
    _unregister?.call();
    _unregister = null;
    _detachLifetime?.call();
    _detachLifetime = null;
    _lease = null;
    _school = null;
    _assigned = null;
    _day = null;
    _category = null;
    _after = null;
    _student = null;
    _recorded = null;
    _canWrite = false;
    final op = _operation;
    _operation = null;
    if (op != null && !op.isCancelled) op.cancel();
  }
  Future<T> _run<T>(CancelToken caller, Future<T> Function(_ParticipationReader) action) async {
    if (caller.isCancelled || !current || _operation != null) throw _forbidden;
    final op = _operation = CancelToken();
    CancelToken? forward = op;
    unawaited(caller.whenCancel.then<void>((_) => forward?.cancel()));
    try {
      final reader = _ParticipationReader(_directory, _school!, _assigned!,
          _day!, _category!, _lease!, op, forget);
      return await Future.any<T>([
        action(reader),
        op.whenCancel.then<T>((_) => throw _signedOut),
      ]).timeout(const Duration(seconds: 30), onTimeout: () {
        if (!op.isCancelled) op.cancel();
        throw _unavailable;
      });
    } finally {
      forward = null;
      if (identical(_operation, op)) _operation = null;
    }
  }
}

extension ActivityParticipationDirectory on SchoolDirectory {
  bool _participationFenceAvailable(_ParticipationKey key) {
    if (_activityParticipationFenceGeneration != _session.generation) {
      _activityParticipationFences.clear();
      _activityParticipationFenceGeneration = _session.generation;
    }
    return _activityParticipationFences.length < 4096 &&
        !_activityParticipationFences.contains(key);
  }

  Future<ActivityParticipationRoster> readParticipationRoster(
      SchoolMembership school, AssignedClass assigned, StaffClassActivityDay day,
      String label, {String? after, required CancelToken cancel}) async {
    final category = _classActivityLabels.entries
        .where((entry) => entry.value == label).firstOrNull?.key;
    if (category == null || !day.labels.contains(label) ||
        !identical(day._assigned, assigned) || !school.canReadActivityParticipation ||
        (after != null && !_studentNumber.hasMatch(after)) || cancel.isCancelled) {
      throw _forbidden;
    }
    final lease = await _session.access();
    final op = CancelToken();
    CancelToken? forward = op;
    unawaited(cancel.whenCancel.then<void>((_) => forward?.cancel()));
    void Function()? unregister;
    try {
      unregister = _session.registerAccessCleanup(lease, op.cancel);
      final reader = _ParticipationReader(this, school, assigned, day, category,
          lease, op, op.cancel);
      final rows = await Future.any<List<StudentSummary>>([
        () async {
          await reader.prove();
          final rows = await reader.roster(after);
          await reader.prove();
          return rows;
        }(),
        op.whenCancel.then<List<StudentSummary>>((_) => throw _signedOut),
      ]).timeout(const Duration(seconds: 30), onTimeout: () {
        if (!op.isCancelled) op.cancel();
        throw _unavailable;
      });
      reader.current();
      final page = ActivityParticipationRoster._(this, school, assigned, day,
          category, after, lease, rows,
          rows.length == SchoolDirectory.pageSize ? rows.last.number : null);
      page._unregister = _session.registerAccessCleanup(lease, page.forget);
      return page;
    } finally {
      forward = null;
      unregister?.call();
    }
  }

  Future<ReviewedActivityParticipation> openActivityParticipation(
      ActivityParticipationRoster page, StudentSummary student,
      {required CancelToken cancel}) async {
    if (!identical(page._directory, this) || !page.current ||
        !page._rows.any((row) => identical(row, student)) || cancel.isCancelled) {
      throw _forbidden;
    }
    final after = page._after;
    final review = ReviewedActivityParticipation._(this, page._school!, page._assigned!,
        page._day!, page._category!, after, student, page._lease!, cancel);
    try {
      review._watch();
      final result = await review._run(cancel,
          (reader) => reader.marker(student, after));
      if (!review.current) throw _forbidden;
      review._recorded = result.recorded;
      review._canWrite = result.canWrite;
      return review;
    } catch (_) {
      review.forget();
      rethrow;
    }
  }

  Future<ActivityParticipationOutcome> confirmActivityParticipation(
      ReviewedActivityParticipation review, {required bool confirmed,
      required CancelToken cancel}) async {
    if (!identical(review._directory, this) || !confirmed || cancel.isCancelled ||
        !review.mayConfirm) {
      return ActivityParticipationOutcome.notSent;
    }
    final student = review._student!, after = review._after, key = review._key;
    review._busy = true;
    try {
      await review._run(cancel, (reader) async {
        final before = await reader.marker(student, after, writing: true);
        if (before.recorded || !before.canWrite || !review.current ||
            !_participationFenceAvailable(key) || !_activityParticipationFences.add(key)) {
          throw _forbidden;
        }
        review._attempted = true;
        review._recorded = null;
        await reader.put(student);
        final afterResult = await reader.marker(student, after, writing: true);
        if (!afterResult.recorded || !review.current) throw _invalid;
        review._recorded = true;
      });
      return review.current && review._recorded == true
          ? ActivityParticipationOutcome.recorded : ActivityParticipationOutcome.uncertain;
    } catch (_) {
      final attempted = review._attempted;
      if (!attempted) review.forget();
      return attempted ? ActivityParticipationOutcome.uncertain : ActivityParticipationOutcome.notSent;
    } finally {
      review._busy = false;
    }
  }

  Future<bool?> observeActivityParticipation(ReviewedActivityParticipation review,
      {required CancelToken cancel}) async {
    if (!identical(review._directory, this) || !review.mayObserve ||
        cancel.isCancelled) {
      return null;
    }
    final student = review._student!, after = review._after;
    review._busy = true;
    review._recorded = null;
    try {
      final result = await review._run(cancel, (reader) => reader.marker(student, after));
      if (!review.current) return null;
      review._recorded = result.recorded;
      return result.recorded;
    } catch (_) {
      return null;
    } finally {
      review._busy = false;
    }
  }
}

final class _ParticipationReader {
  _ParticipationReader(this.directory, this.school, this.assigned, this.day,
      this.category, this.lease, this.request, this.onDenied);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final AssignedClass assigned;
  final StaffClassActivityDay day;
  final String category;
  final AccessLease lease;
  final CancelToken request;
  final void Function() onDenied;
  String get root => directory._assignedPath(school, assigned);
  String path(StudentSummary student) =>
      '$root/activity-log/${day.day}/$category/students/${_comparisonId(student.id)}/participation';

  void current() {
    if (request.isCancelled || !directory._session.isCurrentBearer(lease) ||
        !school.canReadActivityParticipation) {
      onDenied();
      throw _forbidden;
    }
    directory._assignedPath(school, assigned);
  }

  Future<bool> prove({bool writing = false}) async {
    current();
    final List<SchoolMembership> members;
    try {
      members = await directory._readMemberships(cancel: request,
          retryUnauthorized: false, requireCompleteResponse: true, exactPrivateJson: true);
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        onDenied();
      }
      rethrow;
    }
    current();
    final matches = members.where((member) => member.id == school.id);
    if (matches.length != 1 || matches.single.slug.value != school.slug.value ||
        matches.single.displayName != school.displayName ||
        !matches.single.canReadActivityParticipation ||
        (writing && !matches.single.canRecordActivityParticipation)) {
      onDenied();
      throw _forbidden;
    }
    final StaffClassActivityDay group;
    try {
      group = await directory._readClassActivity(school, assigned, day.day,
          request, writing: false);
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        onDenied();
      }
      rethrow;
    }
    current();
    if (group.timezone != day.timezone ||
        !group.labels.contains(_classActivityLabels[category])) {
      onDenied();
      throw _forbidden;
    }
    return school.canRecordActivityParticipation && matches.single.canRecordActivityParticipation;
  }

  Future<List<StudentSummary>> roster(String? after) async {
    final raw = await read('$root/students', query: {'limit': SchoolDirectory.pageSize, 'after': ?after});
    final wire = _StaffCategoryWire(raw);
    final rows = wire._boundedRoutineList(SchoolDirectory.pageSize, () {
      final row = wire._object(3, (key) => switch (key) {
        'id' || 'displayName' || 'studentNumber' => wire._string(), _ => throw _invalid,
      });
      final student = StudentSummary._parse(row);
      _comparisonId(student.id);
      return student;
    });
    wire._end();
    if (rows.any((row) => row.number == after) ||
        rows.map((row) => row.id).toSet().length != rows.length ||
        rows.map((row) => row.number).toSet().length != rows.length) {
      throw _invalid;
    }
    return List.unmodifiable(rows);
  }

  Future<void> proveStudent(StudentSummary student, String? after) async {
    final rows = await roster(after);
    final matches = rows.where((row) => row.id == student.id);
    if (matches.length != 1 || matches.single.number != student.number ||
        matches.single.displayName != student.displayName) {
      onDenied();
      throw _forbidden;
    }
  }

  Future<({bool recorded, bool canWrite})> marker(StudentSummary student,
      String? after, {bool writing = false}) async {
    final before = await prove(writing: writing);
    await proveStudent(student, after);
    final wire = _StaffCategoryWire(await read(path(student)));
    final fields = wire._object(1, (key) => switch (key) {
      'recorded' => wire._boolean(), _ => throw _invalid,
    });
    wire._end();
    await proveStudent(student, after);
    final afterProof = await prove(writing: writing);
    current();
    return (recorded: fields['recorded'] as bool, canWrite: before && afterProof);
  }

  Future<void> put(StudentSummary student) async {
    final result = await read(path(student), writing: true);
    if (result.isNotEmpty) throw _invalid;
  }

  Future<String> read(String route, {Map<String, Object>? query, bool writing = false}) async {
    ResponseBody? remaining;
    final bound = writing ? 1 : (query == null ? 128 : 32768);
    try {
      current();
      final reply = await directory._dio.request<ResponseBody>(route,
          queryParameters: query, data: writing ? const <String, Object>{} : null,
          cancelToken: request,
          options: Options(method: writing ? 'PUT' : 'GET', responseType: ResponseType.stream,
              followRedirects: false, receiveDataWhenStatusError: false,
              validateStatus: (code) => code == (writing ? 204 : 200),
              contentType: writing ? Headers.jsonContentType : null,
              headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json',
                'Cache-Control': 'no-store'}));
      remaining = reply.data;
      current();
      final body = remaining;
      if (body == null || reply.statusCode != (writing ? 204 : 200)) throw _invalid;
      if (writing) {
        final cache = reply.headers.map.entries
            .where((entry) => entry.key.toLowerCase() == 'cache-control')
            .expand((entry) => entry.value).expand((value) => value.split(','))
            .map((value) => value.trim().toLowerCase()).toList();
        const allowed = {'no-store', 'private', 'no-cache', 'max-age=0', 'must-revalidate'};
        if (!cache.contains('no-store') || !cache.every(allowed.contains) ||
            reply.headers.map.keys.any((key) => key.toLowerCase() == 'content-range')) {
          throw _invalid;
        }
        remaining = null;
        return await _readRoutineConfigurationBody(body.stream, bound, request, current);
      }
      final envelope = _assignedCourseDraftEnvelope(reply.headers, bound);
      remaining = null;
      final raw = await _readRoutineConfigurationBody(body.stream, bound, request, current);
      if (envelope.identity && envelope.length != null &&
          utf8.encode(raw).length != envelope.length) {
        throw _invalid;
      }
      current();
      return raw;
    } on DioException catch (error) {
      current();
      if (const [400, 401, 403, 404].contains(error.response?.statusCode)) onDenied();
      throw _unavailable;
    } on FormatException {
      throw _invalid;
    } finally {
      final body = remaining;
      if (body != null) {
        if (!request.isCancelled) request.cancel();
        unawaited(_detachRoutineConfigurationBody(body));
      }
    }
  }
}
