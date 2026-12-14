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

  List<StaffReportReviewIntent> get checkableIntents =>
      pointers.revision == _staffReviewVersionMax
      ? const []
      : StaffReportReviewIntent.values
            .where((intent) => _allowed.contains(intent._permission))
            .toList();
}

final class _StaffReportIntentRead {
  const _StaffReportIntentRead(this.path, this.intent, this.selected);
  final String path;
  final StaffReportReviewIntent intent;
  final StaffReportReviewObservation selected;

  Map<String, String> get headers => {
    'X-Eduverse-Report-Review-Intent': intent._wire,
    'X-Eduverse-Report-Card': selected._card,
    'X-Eduverse-Report-Version': selected.pointers.draft.toString(),
    'X-Eduverse-Review-Revision': selected.pointers.revision.toString(),
  };
}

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
      exactIntent: _StaffReportIntentRead(path, intent, selected),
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

  Future<T> _readStaffReview<T>(
    SchoolMembership school,
    _StaffReviewScope scope,
    String path,
    CancelToken cancel, {
    Map<String, Object>? query,
    _StaffReportIntentRead? exactIntent,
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
      final permission = exactIntent?.intent._permission;
      if (allowed.isEmpty ||
          (permission != null && !allowed.contains(permission))) {
        throw _forbidden;
      }
      final result = await _read<T>(
        path,
        query: query,
        cancel: request,
        retryUnauthorized: false,
        rawJsonByteLimit: _staffReviewWireMax,
        requireCompleteResponse: true,
        requirePrivateNoStore: true,
        requireExactUtf8JsonMediaType: true,
        exactStaffReportIntent: exactIntent,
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
