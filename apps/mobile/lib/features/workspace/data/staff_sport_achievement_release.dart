part of 'school_directory.dart';

const _sportPageLimit = 16;
const _sportKinds = {
  'ACADEMIC', 'SPORT', 'ARTS', 'SERVICE', 'TEAMWORK', 'OTHER_POSITIVE',
};
const _sportStateRevisions = {
  'DRAFT': 0, 'APPROVED': 1, 'DECLINED': 1, 'RELEASED': 2, 'WITHDRAWN': 3,
};

typedef _SportAttempt = (String, String, String, int);
final _sportLifetimes = Expando<_SportLifetime>();

class _SportLifetime {
  _SportLifetime(this.generation);
  final int generation;
  final attempts = <_SportAttempt>{};
}

typedef _SportScope = (SchoolDirectory, String, int, int);

extension StaffSportReleaseGrant on SchoolMembership {
  bool get canReleaseSportAchievements =>
      canReadStudents &&
      permissions.contains('recognition.records.read') &&
      permissions.contains('recognition.publish');
}

final class StaffSportStudent {
  const StaffSportStudent._(this._scope, this._id, this.displayName, this.number);

  final _SportScope _scope;
  final String _id;
  final String displayName;
  final String number;
}

final class StaffSportStudentsCursor {
  const StaffSportStudentsCursor._(this._scope, this._number);
  final _SportScope _scope;
  final String _number;
}

typedef StaffSportStudentsPage = ({
  List<StaffSportStudent> students,
  StaffSportStudentsCursor? next,
});

final class StaffSportChoice {
  const StaffSportChoice._(this._student, this._id, this.title);
  final StaffSportStudent _student;
  final String _id;
  final String title;
}

final class StaffSportCursor {
  const StaffSportCursor._(this._student, this._id);
  final StaffSportStudent _student;
  final String _id;
}

typedef StaffSportAwardsPage = ({
  List<StaffSportChoice> awards,
  StaffSportCursor? next,
});

enum ReviewedSportState { approved, released, withdrawn }

final class ReviewedSportAward {
  const ReviewedSportAward._(this._choice, this._revision, {
    required this.title,
    required this.year,
    required this.classLabel,
    required this.section,
    required this.recordedOn,
    required this.releasedOn,
    required this.state,
    required this.canRelease,
  });

  final StaffSportChoice _choice;
  final int _revision;
  final String title;
  final String year;
  final String classLabel;
  final String section;
  final DateTime recordedOn;
  final DateTime? releasedOn;
  final ReviewedSportState state;
  final bool canRelease;

  bool _sameReview(ReviewedSportAward next) =>
      identical(_choice, next._choice) &&
      _revision == next._revision &&
      state == ReviewedSportState.approved &&
      next.state == ReviewedSportState.approved &&
      next.canRelease &&
      title == next.title &&
      year == next.year &&
      classLabel == next.classLabel &&
      section == next.section &&
      recordedOn == next.recordedOn;
}

enum SportReleaseIssue { staleReview, alreadyAttempted, unconfirmed }

final class SportReleaseFailure implements Exception {
  const SportReleaseFailure(this.issue);
  final SportReleaseIssue issue;
}

extension StaffSportReleaseDirectory on SchoolDirectory {
  _SportScope _sportScope(SchoolMembership school) =>
      (this, school.id, _session.generation, _session.protectedReadEpoch);

  void _requireSportScope(
    SchoolMembership school,
    _SportScope scope,
    CancelToken cancel,
  ) {
    if (!school.canReleaseSportAchievements || scope != _sportScope(school)) {
      throw _forbidden;
    }
    if (cancel.isCancelled ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended) {
      throw _signedOut;
    }
  }

  String _sportBase(SchoolMembership school) => '/api/v1/schools/${school.id}';

  String _sportRoot(SchoolMembership school, StaffSportStudent student) =>
      '${_sportBase(school)}/students/${student._id}/recognition';

  Future<Object?> _sportWire(
    SchoolMembership school,
    _SportScope scope,
    String path,
    CancelToken cancel, {
    Map<String, Object>? query,
    Map<String, Object>? release,
    required int byteLimit,
    void Function()? reserve,
  }) async {
    _requireSportScope(school, scope, cancel);
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    void ensureCurrent() {
      _requireSportScope(school, scope, cancel);
      if (!_session.isCurrent(lease)) throw _signedOut;
    }

    ensureCurrent();
    reserve?.call();
    final options = Options(
      followRedirects: false,
      receiveDataWhenStatusError: false,
      responseType: ResponseType.stream,
      validateStatus: (code) => code == 200,
      contentType: release == null ? null : Headers.jsonContentType,
      headers: {
        'Authorization': 'Bearer ${lease.token}',
        'Accept': 'application/json',
        'Cache-Control': 'no-store',
      },
    );
    try {
      final response = release == null
          ? await _dio.get<ResponseBody>(path,
              queryParameters: query, cancelToken: cancel, options: options)
          : await _dio.put<ResponseBody>(path,
              data: release, cancelToken: cancel, options: options);
      ensureCurrent();
      if (!_wholeSportJson(response) || response.data == null) {
        await response.data?.stream.listen((_) {}).cancel();
        throw _invalid;
      }
      final raw = await readBoundedUtf8Body(
        response.data!.stream,
        maxBytes: byteLimit,
        ensureCurrent: ensureCurrent,
        abort: () {
          if (!cancel.isCancelled) cancel.cancel();
        },
      );
      ensureCurrent();
      // Preserve raw field identity for the bounded flat write receipt only.
      return release == null
          ? jsonDecode(raw)
          : _FlatAssignedTripJson.object(raw);
    } on DioException catch (error) {
      ensureCurrent();
      final status = error.response?.statusCode;
      if (release != null && status == 409) {
        throw const SportReleaseFailure(SportReleaseIssue.staleReview);
      }
      if (status == 401) throw _signedOut;
      if (status == 403 || status == 404) throw _forbidden;
      throw _unavailable;
    } on FormatException {
      throw _invalid;
    }
  }

  Future<void> _proveSportPublisher(
    SchoolMembership school,
    _SportScope scope,
    CancelToken cancel,
  ) async {
    _requireSportScope(school, scope, cancel);
    final memberships = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
    );
    if (!memberships.any((item) =>
        item.id == school.id &&
        item.displayName == school.displayName &&
        item.canReleaseSportAchievements)) {
      throw _forbidden;
    }
    final caps = _sportObject(
      await _sportWire(
        school, scope, '${_sportBase(school)}/recognition/capabilities',
        cancel, byteLimit: 4096,
      ),
      const {'canRead', 'canDraft', 'canReview', 'canPublish',
        'schoolToday', 'titleGuidance'},
    );
    if (caps['canRead'] != true || caps['canPublish'] != true ||
        caps['canDraft'] is! bool || caps['canReview'] is! bool) {
      throw _forbidden;
    }
    _date(caps, 'schoolToday');
    _field(caps, 'titleGuidance', 1024);
    _requireSportScope(school, scope, cancel);
  }

  Future<StaffSportStudentsPage> staffSportStudents(
    SchoolMembership school, {
    StaffSportStudentsCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _sportScope(school);
    if (after != null && after._scope != scope) throw _forbidden;
    await _proveSportPublisher(school, scope, cancel);
    final page = await _studentPage(
      '${_sportBase(school)}/students',
      after: after?._number,
      cancel: cancel,
      requireCompleteResponse: true,
    );
    await _proveSportPublisher(school, scope, cancel);
    return (
      students: List<StaffSportStudent>.unmodifiable(page.students.map(
        (row) => StaffSportStudent._(scope, row.id, row.displayName, row.number),
      )),
      next: page.next == null
          ? null : StaffSportStudentsCursor._(scope, page.next!),
    );
  }

  Future<StaffSportAwardsPage> staffApprovedSportAwards(
    SchoolMembership school,
    StaffSportStudent student, {
    StaffSportCursor? after,
    required CancelToken cancel,
  }) async {
    if (after != null && !identical(after._student, student)) throw _forbidden;
    final scope = student._scope;
    await _proveSportPublisher(school, scope, cancel);
    final raw = await _sportWire(
      school, scope, _sportRoot(school, student), cancel,
      query: {'limit': _sportPageLimit, 'after': ?after?._id},
      byteLimit: 64 * 1024,
    );
    if (raw is! List<Object?> || raw.length > _sportPageLimit) throw _invalid;
    var last = after?._id;
    final awards = <StaffSportChoice>[];
    for (final item in raw) {
      final row = _sportRow(item);
      if (last != null && row.id.compareTo(last) <= 0) throw _invalid;
      last = row.id;
      if (row.kind == 'SPORT' && row.state == 'APPROVED') {
        awards.add(StaffSportChoice._(student, row.id, row.title));
      }
    }
    await _proveSportPublisher(school, scope, cancel);
    return (
      awards: List<StaffSportChoice>.unmodifiable(awards),
      next: raw.length == _sportPageLimit ? StaffSportCursor._(student, last!) : null,
    );
  }

  Future<ReviewedSportAward> checkStaffSportAward(
    SchoolMembership school,
    StaffSportStudent student,
    StaffSportChoice choice, {
    required CancelToken cancel,
  }) async {
    if (!identical(choice._student, student)) throw _forbidden;
    final scope = student._scope;
    await _proveSportPublisher(school, scope, cancel);
    final path = '${_sportRoot(school, student)}/${choice._id}';
    final row = _sportRow(await _sportWire(
      school, scope, path, cancel, byteLimit: 4096,
    ));
    if (row.id != choice._id || row.kind != 'SPORT' || row.title != choice.title) {
      throw _invalid;
    }
    final state = switch (row.state) {
      'APPROVED' => ReviewedSportState.approved,
      'RELEASED' => ReviewedSportState.released,
      'WITHDRAWN' => ReviewedSportState.withdrawn,
      _ => throw _invalid,
    };
    var canRelease = false;
    if (state == ReviewedSportState.approved) {
      final action = _sportObject(
        await _sportWire(school, scope, '$path/actions', cancel, byteLimit: 1024),
        const {'canApprove', 'canDecline', 'canRelease', 'canWithdraw'},
      );
      if (action.values.any((value) => value is! bool) ||
          action['canApprove'] == true || action['canDecline'] == true ||
          action['canWithdraw'] == true) {
        throw _invalid;
      }
      canRelease = action['canRelease'] == true;
    }
    await _proveSportPublisher(school, scope, cancel);
    return ReviewedSportAward._(
      choice, row.revision, title: row.title, year: row.year,
      classLabel: row.classLabel, section: row.section, recordedOn: row.recorded,
      releasedOn: row.released, state: state, canRelease: canRelease,
    );
  }

  _SportAttempt _sportAttempt(SchoolMembership school, ReviewedSportAward award) =>
      (school.id, award._choice._student._id, award._choice._id, award._revision);

  bool canConfirmSportRelease(SchoolMembership school, ReviewedSportAward award) {
    final scope = award._choice._student._scope;
    if (scope != _sportScope(school) || !school.canReleaseSportAchievements ||
        _session.phase != SessionPhase.signedIn || _session.protectedReadsSuspended ||
        award.state != ReviewedSportState.approved || !award.canRelease) {
      return false;
    }
    final history = _sportLifetimes[this];
    return history == null || history.generation != _session.generation ||
        !history.attempts.contains(_sportAttempt(school, award));
  }

  Future<void> releaseReviewedSportAward(
    SchoolMembership school,
    StaffSportStudent student,
    ReviewedSportAward award, {
    required CancelToken cancel,
  }) async {
    if (!identical(student, award._choice._student)) throw _forbidden;
    final scope = student._scope;
    _requireSportScope(school, scope, cancel);
    const attempted = SportReleaseFailure(SportReleaseIssue.alreadyAttempted);
    const unconfirmed = SportReleaseFailure(SportReleaseIssue.unconfirmed);
    if (!canConfirmSportRelease(school, award)) throw attempted;
    final rechecked = await checkStaffSportAward(
      school, student, award._choice, cancel: cancel,
    );
    if (!award._sameReview(rechecked)) {
      throw const SportReleaseFailure(SportReleaseIssue.staleReview);
    }
    var handedOff = false;
    try {
      final receipt = _sportObject(
        await _sportWire(
          school, scope, '${_sportRoot(school, student)}/${award._choice._id}/state',
          cancel,
          release: {'state': 'RELEASED', 'expectedRevision': award._revision},
          byteLimit: 1024,
          reserve: () {
            var history = _sportLifetimes[this];
            if (history == null || history.generation != _session.generation) {
              history = _SportLifetime(_session.generation);
              _sportLifetimes[this] = history;
            }
            if (!history.attempts.add(_sportAttempt(school, award))) throw attempted;
            handedOff = true;
          },
        ),
        const {'id', 'state', 'revision'},
      );
      if (_id(receipt) != award._choice._id || receipt['state'] != 'RELEASED' ||
          receipt['revision'] is! int || receipt['revision'] != award._revision + 1) {
        throw unconfirmed;
      }
      await _proveSportPublisher(school, scope, cancel);
    } on SportReleaseFailure {
      rethrow;
    } catch (_) {
      if (handedOff) throw unconfirmed;
      rethrow;
    }
  }
}

bool _wholeSportJson(Response<Object?> response) {
  if (response.statusCode != 200 || response.headers.map.keys.any(
    (name) => name.toLowerCase() == 'content-range',
  )) {
    return false;
  }
  List<String> values(String header) => response.headers.map.entries
      .where((row) => row.key.toLowerCase() == header)
      .expand((row) => row.value).toList(growable: false);
  final media = values('content-type');
  final cache = values('cache-control').expand((row) => row.split(','))
      .map((item) => item.trim().toLowerCase()).toSet();
  const allowed = {'private', 'no-store', 'no-cache', 'max-age=0', 'must-revalidate'};
  return media.length == 1 &&
      media.single.split(';').first.trim().toLowerCase() == Headers.jsonContentType &&
      cache.contains('no-store') && cache.every(allowed.contains);
}

Map<String, Object?> _sportObject(Object? raw, Set<String> keys) {
  if (raw is! Map<String, Object?> || raw.length != keys.length ||
      !keys.every(raw.containsKey)) {
    throw _invalid;
  }
  return raw;
}

typedef _SportRow = ({String id, String kind, String title, String year,
  String classLabel, String section, DateTime recorded, DateTime? released,
  String state, int revision});

_SportRow _sportRow(Object? raw) {
  final row = _sportObject(raw, const {
    'id', 'kind', 'title', 'academicYearLabel', 'classLabel', 'section',
    'recordedOn', 'releasedOn', 'state', 'revision',
  });
  final kind = _field(row, 'kind', 20);
  final state = _field(row, 'state', 12);
  final revision = row['revision'];
  final recorded = _date(row, 'recordedOn');
  final released = row['releasedOn'] == null ? null : _date(row, 'releasedOn');
  final title = _field(row, 'title', 100);
  if (!_sportKinds.contains(kind) || revision is! int ||
      revision != _sportStateRevisions[state] ||
      ((state == 'RELEASED' || state == 'WITHDRAWN') != (released != null)) ||
      _honourControls.hasMatch(title)) {
    throw _invalid;
  }
  return (id: _id(row), kind: kind, title: title,
    year: _field(row, 'academicYearLabel', 100),
    classLabel: _field(row, 'classLabel', 100), section: _field(row, 'section', 80),
    recorded: recorded, released: released, state: state, revision: revision);
}
