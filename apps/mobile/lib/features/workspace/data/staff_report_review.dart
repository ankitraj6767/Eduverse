part of 'school_directory.dart';

typedef _StaffReviewScope = (SchoolDirectory, SchoolMembership, int, int);
typedef _StaffReviewPosition = (String, String);

const _staffReviewPageSize = 15;
// Fits 15 rows even at the maximum supported escaped label lengths.
const _staffReviewWireMax = 128 * 1024;
const _staffReviewVersionMax = 9007199254740991;
final _staffReviewControls = RegExp(
  r'[\p{Cc}\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]',
  unicode: true,
);

final class StaffReviewCohort {
  const StaffReviewCohort._(
    this._scope,
    this._position,
    this._year,
    this.yearLabel,
    this.termLabel,
    this.classLabel,
    this.section,
  );
  final _StaffReviewScope _scope;
  final _StaffReviewPosition _position;
  final String _year;
  final String yearLabel;
  final String termLabel;
  final String classLabel;
  final String section;
}

final class StaffReviewLearner {
  const StaffReviewLearner._(this._cohort, this._id, this.displayName);
  final StaffReviewCohort _cohort;
  final String _id;
  final String displayName;
}

typedef StaffReviewCohortPage = ({
  List<StaffReviewCohort> rows,
  StaffReviewCohort? next,
});
typedef StaffReviewLearnerPage = ({
  List<StaffReviewLearner> rows,
  StaffReviewLearner? next,
});
typedef StaffReviewPointers = ({
  int draft,
  int revision,
  int? approved,
  int? released,
});

enum StaffReportReviewIntent {
  approval('APPROVE', 'reports.cards.approve', 'approval'),
  release('RELEASE', 'reports.cards.publish', 'release');

  const StaffReportReviewIntent(this._wire, this._permission, this.label);
  final String _wire;
  final String _permission;
  final String label;
}

enum StaffReleasedAttendanceSource {
  notIncluded,
  notVersioned,
  unavailable,
  capturedRowsMatch,
  capturedRowsDiffer,
}

enum StaffReleasedExamSource {
  notIncluded,
  noCapturedReferences,
  unavailable,
  withdrawnReference,
  newerReleasedReference,
  capturedReferencesDeliverable,
}

extension StaffReleasedExamGrant on SchoolMembership {
  bool get canCheckReleasedExamSource =>
      permissions.contains('reports.cards.publish') &&
      permissions.contains('academics.manage') &&
      permissions.contains('exams.manage') &&
      permissions.contains('exams.marks.publish');
}

const _staffReleasedExamSourceMarkers = {
  'NOT_INCLUDED',
  'NO_CAPTURED_REFERENCES',
  'UNAVAILABLE',
  'WITHDRAWN_REFERENCE',
  'NEWER_RELEASED_REFERENCE',
  'CAPTURED_REFERENCES_DELIVERABLE',
};

extension StaffReleasedAttendanceGrant on SchoolMembership {
  bool get canCheckReleasedAttendanceSource =>
      permissions.contains('reports.cards.publish') &&
      permissions.contains('academics.manage') &&
      permissions.contains('attendance.read');
}

/// An in-memory comparison point, not access authority.
final class StaffReportReviewContinuity {
  const StaffReportReviewContinuity._(
    this._learner,
    this._card,
    this._pointers,
  );

  final StaffReviewLearner _learner;
  final String _card;
  final StaffReviewPointers _pointers;
}

final class StaffReportReviewObservation {
  const StaffReportReviewObservation._(
    this._learner,
    this._card,
    this.pointers,
    this._allowed,
  );
  final StaffReviewLearner _learner;
  final String _card;
  final StaffReviewPointers pointers;
  final Set<String> _allowed;

  StaffReportReviewContinuity? continuationOf(
    StaffReportReviewContinuity? previous,
  ) {
    if (previous != null) {
      final prior = previous._pointers;
      if (!identical(_learner, previous._learner) ||
          _card != previous._card ||
          pointers.draft < prior.draft ||
          pointers.revision < prior.revision ||
          (pointers.revision == prior.revision &&
              (pointers.approved != prior.approved ||
                  pointers.released != prior.released))) {
        return null;
      }
    }
    return StaffReportReviewContinuity._(_learner, _card, pointers);
  }

  bool get canCheckSchedule =>
      _allowed.contains(StaffReportReviewIntent.release._permission);

  bool get canPreviewDraft =>
      _allowed.contains(StaffReportReviewIntent.approval._permission);

  bool get canCheckReleasedAttendanceSource =>
      pointers.released != null &&
      _allowed.contains(StaffReportReviewIntent.release._permission);

  bool get canCheckReleasedExamSource =>
      pointers.released != null &&
      _allowed.contains(StaffReportReviewIntent.release._permission);

  List<StaffReportReviewIntent> get checkableIntents =>
      pointers.revision == _staffReviewVersionMax
      ? const []
      : StaffReportReviewIntent.values
            .where((intent) => _allowed.contains(intent._permission))
            .toList();
}

final class _StaffReportSelectionRead {
  const _StaffReportSelectionRead(this.path, this.intent, this.selected);
  final String path;
  final StaffReportReviewIntent? intent;
  final StaffReportReviewObservation selected;

  String get permission =>
      (intent ?? StaffReportReviewIntent.approval)._permission;
  bool get isDraftPreview => intent == null;

  Map<String, String> get headers => {
    if (intent case final selectedIntent?)
      'X-Eduverse-Report-Review-Intent': selectedIntent._wire,
    'X-Eduverse-Report-Card': selected._card,
    'X-Eduverse-Report-Version': selected.pointers.draft.toString(),
    'X-Eduverse-Review-Revision': selected.pointers.revision.toString(),
  };
}

enum StaffDraftPreviewSection {
  results,
  attendance,
  teacherRemarks,
  principalRemarks,
}

typedef StaffDraftPreview = ({
  String templateLabel,
  List<({StaffDraftPreviewSection kind, String heading})> sections,
  List<
    ({
      String examTitle,
      String subjectLabel,
      String status,
      String? points,
      String maximumPoints,
      String? gradeLabel,
    })
  >
  exams,
  List<({String status, int recordedDays})> attendance,
  String? teacherRemarks,
  String? principalRemarks,
});

extension StaffReportReviewDirectory on SchoolDirectory {
  _StaffReviewScope _staffReviewScope(SchoolMembership school) =>
      (this, school, _session.generation, _session.protectedReadEpoch);

  Future<StaffReviewCohortPage> staffReportReviewCohorts(
    SchoolMembership school, {
    StaffReviewCohort? after,
    required CancelToken cancel,
  }) async {
    final scope = _staffReviewScope(school);
    if (after != null && after._scope != scope) throw _forbidden;
    return _readStaffReview(
      school,
      scope,
      '/api/v1/schools/${school.id}/assigned-report-review-cohorts',
      cancel,
      query: {
        'limit': _staffReviewPageSize,
        if (after != null)
          'after': '${after._position.$1}~${after._position.$2}',
      },
      parse: (data, _) {
        if (data is! List<Object?> || data.length > _staffReviewPageSize) {
          throw _invalid;
        }
        var previous = after?._position;
        final rows = <StaffReviewCohort>[];
        for (final record in data) {
          final row = _staffReviewFields(record, const {
            'schoolId',
            'cursor',
            'yearId',
            'yearLabel',
            'termId',
            'termLabel',
            'classId',
            'classLabel',
            'section',
          });
          final term = _id(row, 'termId');
          final cls = _id(row, 'classId');
          if (_id(row, 'schoolId') != school.id ||
              row['cursor'] != '$term~$cls' ||
              (previous != null &&
                  (term.compareTo(previous.$1) < 0 ||
                      (term == previous.$1 &&
                          cls.compareTo(previous.$2) <= 0)))) {
            throw _invalid;
          }
          final position = (term, cls);
          previous = position;
          rows.add(
            StaffReviewCohort._(
              scope,
              position,
              _id(row, 'yearId'),
              _staffReviewLabel(row['yearLabel']),
              _staffReviewLabel(row['termLabel']),
              _staffReviewLabel(row['classLabel']),
              _staffReviewLabel(row['section'], empty: true),
            ),
          );
        }
        return (
          rows: List<StaffReviewCohort>.unmodifiable(rows),
          next: rows.length == _staffReviewPageSize ? rows.last : null,
        );
      },
    );
  }

  Future<StaffReviewLearnerPage> staffReportReviewLearners(
    SchoolMembership school,
    StaffReviewCohort cohort, {
    StaffReviewLearner? after,
    required CancelToken cancel,
  }) async {
    final scope = _staffReviewScope(school);
    if (cohort._scope != scope ||
        (after != null && !identical(after._cohort, cohort))) {
      throw _forbidden;
    }
    return _readStaffReview(
      school,
      scope,
      '/api/v1/schools/${school.id}/assigned-report-review-cohorts/'
      '${cohort._year}/terms/${cohort._position.$1}/classes/'
      '${cohort._position.$2}/existing-report-learners',
      cancel,
      query: {'limit': _staffReviewPageSize, 'after': ?after?._id},
      parse: (data, _) {
        final response = _staffReviewFields(data, const {
          'schoolId',
          'yearId',
          'termId',
          'classId',
          'learners',
        });
        _checkStaffReviewIdentity(response, school, cohort);
        final records = response['learners'];
        if (records is! List<Object?> ||
            records.length > _staffReviewPageSize) {
          throw _invalid;
        }
        var previous = after?._id;
        final rows = <StaffReviewLearner>[];
        for (final record in records) {
          final row = _staffReviewFields(record, const {
            'studentId',
            'displayName',
          });
          final id = _id(row, 'studentId');
          if (previous != null && id.compareTo(previous) <= 0) throw _invalid;
          previous = id;
          rows.add(
            StaffReviewLearner._(
              cohort,
              id,
              _staffReviewLabel(row['displayName']),
            ),
          );
        }
        return (
          rows: List<StaffReviewLearner>.unmodifiable(rows),
          next: rows.length == _staffReviewPageSize ? rows.last : null,
        );
      },
    );
  }

  Future<StaffReportReviewObservation> staffReportReviewStatus(
    SchoolMembership school,
    StaffReviewCohort cohort,
    StaffReviewLearner learner, {
    required CancelToken cancel,
  }) async {
    final scope = _staffReviewScope(school);
    if (cohort._scope != scope || !identical(learner._cohort, cohort)) {
      throw _forbidden;
    }
    return _readStaffReview(
      school,
      scope,
      '/api/v1/schools/${school.id}/academic-years/${cohort._year}/terms/'
      '${cohort._position.$1}/classes/${cohort._position.$2}/students/'
      '${learner._id}/report-review-status',
      cancel,
      parse: (data, allowed) {
        final response = _staffReviewFields(data, const {
          'schoolId',
          'yearId',
          'termId',
          'classId',
          'studentId',
          'cardId',
          'currentDraftVersion',
          'reviewRevision',
          'approvedVersion',
          'releasedVersion',
        });
        _checkStaffReviewIdentity(response, school, cohort);
        final card = _id(response, 'cardId');
        if (_id(response, 'studentId') != learner._id) throw _invalid;
        final draft = _staffReviewVersion(response['currentDraftVersion']);
        final revision = _staffReviewVersion(
          response['reviewRevision'],
          min: 0,
        );
        final approved = response['approvedVersion'] == null
            ? null
            : _staffReviewVersion(response['approvedVersion']);
        final released = response['releasedVersion'] == null
            ? null
            : _staffReviewVersion(response['releasedVersion']);
        if ((approved != null && approved > draft) ||
            (released != null && released > draft)) {
          throw _invalid;
        }
        return StaffReportReviewObservation._(learner, card, (
          draft: draft,
          revision: revision,
          approved: approved,
          released: released,
        ), allowed);
      },
    );
  }

  Future<bool> checkStaffReportReviewIntent(
    SchoolMembership school,
    StaffReviewCohort cohort,
    StaffReviewLearner learner,
    StaffReportReviewObservation selected,
    StaffReportReviewIntent intent, {
    required CancelToken cancel,
  }) async {
    final scope = _staffReviewScope(school);
    if (cohort._scope != scope ||
        !identical(learner._cohort, cohort) ||
        !identical(selected._learner, learner) ||
        !selected.checkableIntents.contains(intent)) {
      throw _forbidden;
    }
    final path =
        '/api/v1/schools/${school.id}/academic-years/${cohort._year}/terms/'
        '${cohort._position.$1}/classes/${cohort._position.$2}/students/'
        '${learner._id}/report-review-status/preflight';
    return _readStaffReview(
      school,
      scope,
      path,
      cancel,
      exactSelection: _StaffReportSelectionRead(path, intent, selected),
      parse: (data, _) {
        final response = _staffReviewFields(data, const {
          'schoolId',
          'yearId',
          'termId',
          'classId',
          'studentId',
          'cardId',
          'currentDraftVersion',
          'reviewRevision',
          'intent',
          'observedState',
        });
        _checkStaffReviewIdentity(response, school, cohort);
        final pointers = selected.pointers;
        if (_id(response, 'studentId') != learner._id ||
            _id(response, 'cardId') != selected._card ||
            response['intent'] != intent._wire ||
            _staffReviewVersion(response['currentDraftVersion']) !=
                pointers.draft ||
            _staffReviewVersion(response['reviewRevision'], min: 0) !=
                pointers.revision) {
          throw _invalid;
        }
        final matched = switch (response['observedState']) {
          'MATCHES_RECORDED_STATE' => true,
          'DOES_NOT_MATCH_RECORDED_STATE' => false,
          _ => throw _invalid,
        };
        final agrees = switch (intent) {
          StaffReportReviewIntent.approval =>
            pointers.approved != pointers.draft,
          StaffReportReviewIntent.release =>
            pointers.approved == pointers.draft &&
                pointers.released != pointers.draft,
        };
        if (matched != agrees) throw _invalid;
        return matched;
      },
    );
  }

  Future<StaffDraftPreview> staffReportDraftPreview(
    SchoolMembership school,
    StaffReviewCohort cohort,
    StaffReviewLearner learner,
    StaffReportReviewObservation selected, {
    required CancelToken cancel,
  }) async {
    final scope = _staffReviewScope(school);
    if (cohort._scope != scope ||
        !identical(learner._cohort, cohort) ||
        !identical(selected._learner, learner) ||
        !selected.canPreviewDraft) {
      throw _forbidden;
    }
    final path =
        '/api/v1/schools/${school.id}/academic-years/${cohort._year}/terms/'
        '${cohort._position.$1}/classes/${cohort._position.$2}/students/'
        '${learner._id}/report-review-status/draft-preview';
    return _readStaffReview(
      school,
      scope,
      path,
      cancel,
      exactSelection: _StaffReportSelectionRead(path, null, selected),
      parse: (data, _) {
        final record = _staffReviewFields(data, const {
          'schoolId',
          'yearId',
          'termId',
          'classId',
          'studentId',
          'cardId',
          'currentDraftVersion',
          'reviewRevision',
          'content',
        });
        _checkStaffReviewIdentity(record, school, cohort);
        if (_id(record, 'studentId') != learner._id ||
            _id(record, 'cardId') != selected._card ||
            _staffReviewVersion(record['currentDraftVersion']) !=
                selected.pointers.draft ||
            _staffReviewVersion(record['reviewRevision'], min: 0) !=
                selected.pointers.revision) {
          throw _invalid;
        }
        return _parseStaffDraftPreview(record['content']);
      },
    );
  }

  Future<StaffReleasedAttendanceSource> checkStaffReleasedAttendanceSource(
    SchoolMembership school,
    StaffReviewCohort cohort,
    StaffReviewLearner learner,
    StaffReportReviewObservation selected, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final scope = _staffReviewScope(school);
    final version = selected.pointers.released;
    if (cohort._scope != scope ||
        !identical(learner._cohort, cohort) ||
        !identical(selected._learner, learner) ||
        !selected.canCheckReleasedAttendanceSource ||
        version == null) {
      throw _forbidden;
    }

    void current() {
      if (request.isCancelled || cancel.isCancelled) throw _unavailable;
      if (!school.canCheckReleasedAttendanceSource ||
          _session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          _staffReviewScope(school) != scope) {
        throw _forbidden;
      }
    }

    Future<void> prove() async {
      current();
      final schools = await _readMemberships(
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      );
      current();
      if (!schools.any(
        (row) =>
            row.id == school.id && row.canCheckReleasedAttendanceSource,
      )) {
        throw _forbidden;
      }
    }

    Future<StaffReleasedAttendanceSource> read() async {
      await prove();
      current();
      final result = await _read<StaffReleasedAttendanceSource>(
        '/api/v1/schools/${school.id}/academic-years/${cohort._year}/terms/'
        '${cohort._position.$1}/students/${learner._id}/report-card/source-review',
        query: {'version': version, 'compareAttendance': 'true'},
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        requirePrivateNoStore: true,
        requireExactUtf8JsonMediaType: true,
        rawJsonByteLimit: 1024,
        parse: (wire) {
          current();
          if (wire is! String) throw _invalid;
          final data = _staffReviewFields(_decodeStaffReview(wire), const {
            'version',
            'examSources',
            'attendanceSources',
          });
          if (_staffReviewVersion(data['version']) != version ||
              !_staffReleasedExamSourceMarkers.contains(
                data['examSources'],
              )) {
            throw _invalid;
          }
          return switch (data['attendanceSources']) {
            'NOT_INCLUDED' => StaffReleasedAttendanceSource.notIncluded,
            'NOT_VERSIONED' => StaffReleasedAttendanceSource.notVersioned,
            'UNAVAILABLE' => StaffReleasedAttendanceSource.unavailable,
            'CAPTURED_ROWS_MATCH' =>
              StaffReleasedAttendanceSource.capturedRowsMatch,
            'CAPTURED_ROWS_DIFFER' =>
              StaffReleasedAttendanceSource.capturedRowsDiffer,
            _ => throw _invalid,
          };
        },
      );
      current();
      await prove();
      current();
      return result;
    }

    return read().timeout(
      const Duration(seconds: 15),
      onTimeout: () {
        request.cancel();
        throw _unavailable;
      },
    );
  });

  Future<StaffReleasedExamSource> checkStaffReleasedExamSource(
    SchoolMembership school,
    StaffReviewCohort cohort,
    StaffReviewLearner learner,
    StaffReportReviewObservation selected, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final scope = _staffReviewScope(school);
    final version = selected.pointers.released;
    if (cohort._scope != scope ||
        !identical(learner._cohort, cohort) ||
        !identical(selected._learner, learner) ||
        !selected.canCheckReleasedExamSource ||
        version == null) {
      throw _forbidden;
    }

    void current() {
      if (request.isCancelled || cancel.isCancelled) throw _unavailable;
      if (!school.canCheckReleasedExamSource ||
          _session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          _staffReviewScope(school) != scope) {
        throw _forbidden;
      }
    }

    Future<void> prove() async {
      current();
      final schools = await _readMemberships(
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      );
      current();
      final exact = schools.where((row) => row.id == school.id);
      if (exact.length != 1 || !exact.single.canCheckReleasedExamSource) {
        throw _forbidden;
      }
    }

    Future<StaffReleasedExamSource> read() async {
      await prove();
      current();
      final result = await _read<StaffReleasedExamSource>(
        '/api/v1/schools/${school.id}/academic-years/${cohort._year}/terms/'
        '${cohort._position.$1}/students/${learner._id}/report-card/source-review',
        // Explicitly do not request attendance source evidence.
        query: {'version': version, 'compareAttendance': 'false'},
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        requirePrivateNoStore: true,
        requireExactUtf8JsonMediaType: true,
        rawJsonByteLimit: 1024,
        parse: (wire) {
          current();
          if (wire is! String) throw _invalid;
          final data = _staffReviewFields(_decodeStaffReview(wire), const {
            'version',
            'examSources',
            'attendanceSources',
          });
          if (_staffReviewVersion(data['version']) != version ||
              !const {'NOT_INCLUDED', 'NOT_VERSIONED'}.contains(
                data['attendanceSources'],
              )) {
            throw _invalid;
          }
          return switch (data['examSources']) {
            'NOT_INCLUDED' => StaffReleasedExamSource.notIncluded,
            'NO_CAPTURED_REFERENCES' =>
              StaffReleasedExamSource.noCapturedReferences,
            'UNAVAILABLE' => StaffReleasedExamSource.unavailable,
            'WITHDRAWN_REFERENCE' =>
              StaffReleasedExamSource.withdrawnReference,
            'NEWER_RELEASED_REFERENCE' =>
              StaffReleasedExamSource.newerReleasedReference,
            'CAPTURED_REFERENCES_DELIVERABLE' =>
              StaffReleasedExamSource.capturedReferencesDeliverable,
            _ => throw _invalid,
          };
        },
      );
      current();
      await prove();
      current();
      return result;
    }

    return read().timeout(
      const Duration(seconds: 15),
      onTimeout: () {
        request.cancel();
        throw _unavailable;
      },
    );
  });

  Future<StaffReportScheduleObservation> checkStaffReportSchedule(
    SchoolMembership school,
    StaffReviewCohort cohort,
    StaffReviewLearner learner,
    StaffReportReviewObservation selected, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final scope = _staffReviewScope(school);
    const permission = 'reports.cards.publish';
    if (cohort._scope != scope ||
        !identical(learner._cohort, cohort) ||
        !identical(selected._learner, learner) ||
        !selected.canCheckSchedule ||
        !school.permissions.contains(permission)) {
      throw _forbidden;
    }

    void current() {
      if (request.isCancelled || cancel.isCancelled ||
          _session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          _staffReviewScope(school) != scope) {
        throw _unavailable;
      }
    }

    Future<StaffReportReviewObservation> prove() async {
      current();
      final schools = await _readMemberships(
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      );
      current();
      final exact = schools.where((row) => row.id == school.id);
      if (exact.length != 1 || !exact.single.permissions.contains(permission)) {
        throw _forbidden;
      }
      final fresh = await staffReportReviewStatus(
        school, cohort, learner, cancel: request,
      );
      current();
      if (!fresh.canCheckSchedule || fresh._card != selected._card ||
          fresh.continuationOf(selected.continuationOf(null)) == null) {
        throw _forbidden;
      }
      return fresh;
    }

    final path =
        '/api/v1/schools/${school.id}/academic-years/${cohort._year}/terms/'
        '${cohort._position.$1}/students/${learner._id}/report-card/schedule';

    Future<StaffReportScheduleObservation> read() async {
      await prove();
      await _read<bool>(
        '$path/availability',
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        requirePrivateNoStore: true,
        requireExactUtf8JsonMediaType: true,
        rawJsonByteLimit: 256,
        parse: (wire) {
          current();
          if (wire is! String) throw _invalid;
          final data = _staffReviewFields(_decodeStaffReview(wire), const {'enabled'});
          if (data['enabled'] != true) throw _invalid;
          return true;
        },
      );
      final before = await prove();
      final result = await _read<StaffReportScheduleObservation>(
        path,
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        requirePrivateNoStore: true,
        requireExactUtf8JsonMediaType: true,
        rawJsonByteLimit: 1024,
        parse: (wire) {
          current();
          if (wire is! String) throw _invalid;
          return _parseStaffReportSchedule(_decodeStaffReview(wire));
        },
      );
      final after = await prove();
      current();
      if (result.cardVersion > before.pointers.draft ||
          after.continuationOf(before.continuationOf(null)) == null) {
        throw _invalid;
      }
      return result;
    }

    try {
      return await read().timeout(const Duration(seconds: 15), onTimeout: () {
        request.cancel();
        throw _unavailable;
      });
    } on DirectoryFailure {
      throw _unavailable;
    }
  });

  Future<T> _readStaffReview<T>(
    SchoolMembership school,
    _StaffReviewScope scope,
    String path,
    CancelToken cancel, {
    Map<String, Object>? query,
    _StaffReportSelectionRead? exactSelection,
    required T Function(Object?, Set<String>) parse,
  }) async {
    void ensureCurrent() {
      if (_session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          _staffReviewScope(school) != scope) {
        throw _signedOut;
      }
      if (cancel.isCancelled) throw _unavailable;
    }

    if (!school.canReadStaffReportReview) throw _forbidden;
    ensureCurrent();
    final request = CancelToken();
    CancelToken? forward = request;
    unawaited(cancel.whenCancel.then<void>((_) => forward?.cancel()));
    Future<T> read() async {
      final current = await memberships(
        cancel: request,
        retryUnauthorized: false,
      );
      ensureCurrent();
      if (request.isCancelled) throw _unavailable;
      final allowed = <String>{
        for (final member in current)
          if (member.id == school.id)
            for (final intent in StaffReportReviewIntent.values)
              if (school.permissions.contains(intent._permission) &&
                  member.permissions.contains(intent._permission))
                intent._permission,
      };
      final permission = exactSelection?.permission;
      if (allowed.isEmpty ||
          (permission != null && !allowed.contains(permission))) {
        throw _forbidden;
      }
      final result = await _read<T>(
        path,
        query: query,
        cancel: request,
        retryUnauthorized: false,
        rawJsonByteLimit: exactSelection?.isDraftPreview == true
            ? 264 * 1024
            : _staffReviewWireMax,
        requireCompleteResponse: true,
        requirePrivateNoStore: true,
        requireExactUtf8JsonMediaType: true,
        exactStaffReportSelection: exactSelection,
        parse: (data) {
          ensureCurrent();
          if (data is! String) throw _invalid;
          return parse(_decodeStaffReview(data), Set.unmodifiable(allowed));
        },
      );
      ensureCurrent();
      return result;
    }

    try {
      return await read().timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          request.cancel();
          ensureCurrent();
          throw _unavailable;
        },
      );
    } finally {
      forward = null;
      if (!request.isCancelled) request.cancel();
    }
  }
}

Object? _decodeStaffReview(String wire) {
  final scopes = <Set<String>?>[];
  var previous = '';
  for (final match in releasedResultJsonToken.allMatches(wire)) {
    final token = match[0]!;
    if (token == '{' || token == '[') {
      if (scopes.length >= 4) throw _invalid;
      scopes.add(token == '{' ? <String>{} : null);
    } else if (token == '}' || token == ']') {
      if (scopes.isEmpty) throw _invalid;
      scopes.removeLast();
    } else if (token == ':') {
      if (scopes.isEmpty || !previous.startsWith('"')) throw _invalid;
      final keys = scopes.last;
      if (keys == null || !keys.add(jsonDecode(previous) as String)) {
        throw _invalid;
      }
    }
    previous = token;
  }
  if (scopes.isNotEmpty) throw _invalid;
  return jsonDecode(wire);
}

Map<String, Object?> _staffReviewFields(Object? value, Set<String> keys) {
  if (value is! Map<String, Object?> ||
      value.length != keys.length ||
      !value.keys.every(keys.contains)) {
    throw _invalid;
  }
  return value;
}

String _staffReviewLabel(Object? value, {bool empty = false}) {
  if (value is! String ||
      (!empty && value.trim().isEmpty) ||
      value.length > 200 ||
      _staffReviewControls.hasMatch(value)) {
    throw _invalid;
  }
  return value;
}

int _staffReviewVersion(Object? value, {int min = 1}) {
  if (value is! int || value < min || value > _staffReviewVersionMax) {
    throw _invalid;
  }
  return value;
}

void _checkStaffReviewIdentity(
  Map<String, Object?> response,
  SchoolMembership school,
  StaffReviewCohort cohort,
) {
  if (_id(response, 'schoolId') != school.id ||
      _id(response, 'yearId') != cohort._year ||
      _id(response, 'termId') != cohort._position.$1 ||
      _id(response, 'classId') != cohort._position.$2) {
    throw _invalid;
  }
}

final _staffDraftDecimal = RegExp(r'^(?:0|[1-9][0-9]{0,5})(?:\.[0-9]{1,2})?$');

List<Object?> _staffDraftRows(Object? value, int max) {
  if (value is! List<Object?> || value.length > max) throw _invalid;
  return value;
}

String _staffDraftText(Object? value, int max, {bool paragraph = false}) {
  if (value is! String || value.trim().isEmpty || value.length > max) {
    throw _invalid;
  }
  final inspected = paragraph ? value.replaceAll(RegExp(r'[\r\n]'), '') : value;
  if (_staffReviewControls.hasMatch(inspected)) throw _invalid;
  return value;
}

String _staffDraftAmount(Object? amount, {bool positive = false}) {
  if (amount is! num ||
      !amount.isFinite ||
      (positive ? amount < 0.01 : amount < 0) ||
      amount > 999999.99 ||
      !_staffDraftDecimal.hasMatch(amount.toString())) {
    throw _invalid;
  }
  return amount.toString();
}

StaffDraftPreview _parseStaffDraftPreview(Object? value) {
  final content = _staffReviewFields(value, const {
    'templateLabel',
    'sections',
    'exams',
    'attendance',
    'teacherRemarks',
    'principalRemarks',
  });
  final kinds = <StaffDraftPreviewSection>{};
  final sections = _staffDraftRows(content['sections'], 4)
      .map((value) {
        final row = _staffReviewFields(value, const {'kind', 'heading'});
        final kind = switch (row['kind']) {
          'EXAM_RESULTS' => StaffDraftPreviewSection.results,
          'ATTENDANCE_SUMMARY' => StaffDraftPreviewSection.attendance,
          'TEACHER_REMARKS' => StaffDraftPreviewSection.teacherRemarks,
          'PRINCIPAL_REMARKS' => StaffDraftPreviewSection.principalRemarks,
          _ => throw _invalid,
        };
        if (!kinds.add(kind)) throw _invalid;
        return (kind: kind, heading: _staffDraftText(row['heading'], 90));
      })
      .toList(growable: false);
  if (sections.isEmpty) throw _invalid;

  final exams = _staffDraftRows(content['exams'], 100)
      .map((value) {
        if (!kinds.contains(StaffDraftPreviewSection.results)) throw _invalid;
        final row = _staffReviewFields(value, const {
          'examTitle',
          'subjectLabel',
          'status',
          'points',
          'maximumPoints',
          'gradeLabel',
        });
        final status = switch (row['status']) {
          'SCORED' => 'Scored',
          'ABSENT' => 'Absent',
          'EXEMPT' => 'Exempt',
          _ => throw _invalid,
        };
        final points = row['points'];
        final maximum = _staffDraftAmount(row['maximumPoints'], positive: true);
        final grade = row['gradeLabel'];
        if (row['status'] == 'SCORED'
            ? points is! num || points > num.parse(maximum)
            : points != null || grade != null) {
          throw _invalid;
        }
        return (
          examTitle: _staffDraftText(row['examTitle'], 140),
          subjectLabel: _staffDraftText(row['subjectLabel'], 100),
          status: status,
          points: points == null ? null : _staffDraftAmount(points),
          maximumPoints: maximum,
          gradeLabel: grade == null || grade == ''
              ? null
              : _staffDraftText(grade, 80),
        );
      })
      .toList(growable: false);

  final attendanceStates = <String>{};
  final attendance = _staffDraftRows(content['attendance'], 4)
      .map((value) {
        if (!kinds.contains(StaffDraftPreviewSection.attendance)) {
          throw _invalid;
        }
        final row = _staffReviewFields(value, const {'status', 'recordedDays'});
        final status = switch (row['status']) {
          'PRESENT' => 'Present',
          'ABSENT' => 'Absent',
          'LATE' => 'Late',
          'EXCUSED' => 'Excused',
          _ => throw _invalid,
        };
        final days = row['recordedDays'];
        if (days is! int ||
            days < 1 ||
            days > 2147483647 ||
            !attendanceStates.add(status)) {
          throw _invalid;
        }
        return (status: status, recordedDays: days);
      })
      .toList(growable: false);

  String? remarks(String key, StaffDraftPreviewSection kind) {
    final value = content[key];
    if (value == null) return null;
    if (!kinds.contains(kind)) throw _invalid;
    return _staffDraftText(value, 1600, paragraph: true);
  }

  return (
    templateLabel: _staffDraftText(content['templateLabel'], 120),
    sections: List.unmodifiable(sections),
    exams: List.unmodifiable(exams),
    attendance: List.unmodifiable(attendance),
    teacherRemarks: remarks(
      'teacherRemarks',
      StaffDraftPreviewSection.teacherRemarks,
    ),
    principalRemarks: remarks(
      'principalRemarks',
      StaffDraftPreviewSection.principalRemarks,
    ),
  );
}

enum StaffReportScheduleState { pending, cancelled, released, blocked }

typedef StaffReportScheduleObservation = ({
  int scheduleRevision,
  int cardVersion,
  DateTime publishAt,
  StaffReportScheduleState state,
  DateTime? processedAt,
});

final _staffScheduleInstant = RegExp(
  r'^([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})(?:\.[0-9]{1,6})?(Z|[+-][0-9]{2}:[0-9]{2})$',
);

DateTime _parseStaffScheduleInstant(Object? value) {
  if (value is! String) throw _invalid;
  final match = _staffScheduleInstant.firstMatch(value);
  if (match == null || match.end != value.length) throw _invalid;
  int part(int index) => int.parse(match.group(index)!);
  final year = part(1), month = part(2), day = part(3);
  if (year == 0 || month < 1 || month > 12 || day < 1 ||
      DateTime.utc(year, month, day).month != month ||
      part(4) > 23 || part(5) > 59 || part(6) > 59) {
    throw _invalid;
  }
  final offset = match.group(7)!;
  if (offset != 'Z') {
    final hours = int.parse(offset.substring(1, 3));
    final minutes = int.parse(offset.substring(4));
    if (hours > 18 || minutes > 59 || (hours == 18 && minutes != 0)) {
      throw _invalid;
    }
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null || !parsed.isUtc) throw _invalid;
  return parsed;
}

StaffReportScheduleObservation _parseStaffReportSchedule(Object? wire) {
  final data = _staffReviewFields(wire, const {
    'scheduleRevision', 'cardVersion', 'publishAt', 'state', 'processedAt',
  });
  final state = switch (data['state']) {
    'PENDING' => StaffReportScheduleState.pending,
    'CANCELLED' => StaffReportScheduleState.cancelled,
    'RELEASED' => StaffReportScheduleState.released,
    'BLOCKED' => StaffReportScheduleState.blocked,
    _ => throw _invalid,
  };
  final processed = data['processedAt'] == null
      ? null : _parseStaffScheduleInstant(data['processedAt']);
  if ((state == StaffReportScheduleState.pending) != (processed == null)) {
    throw _invalid;
  }
  return (
    scheduleRevision: _staffReviewVersion(data['scheduleRevision']),
    cardVersion: _staffReviewVersion(data['cardVersion']),
    publishAt: _parseStaffScheduleInstant(data['publishAt']),
    state: state,
    processedAt: processed,
  );
}
