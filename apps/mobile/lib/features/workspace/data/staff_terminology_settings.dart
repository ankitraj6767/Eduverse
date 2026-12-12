part of 'school_directory.dart';

extension StaffTerminologySettingsGrant on SchoolMembership {
  bool get canConfigureStaffTerminology =>
      canReadStaffTerminology &&
      permissions.contains('staff_terminology.configure');
}

enum StaffClassLabelChoice {
  classLabel('CLASS'),
  grade('GRADE'),
  yearGroup('YEAR_GROUP'),
  cohort('COHORT');

  const StaffClassLabelChoice(this._wire);
  final String _wire;
  String get label => StaffAcademicLabels._classes[_wire]!.$1;
}

enum StaffSectionLabelChoice {
  section('SECTION'),
  division('DIVISION'),
  group('GROUP');

  const StaffSectionLabelChoice(this._wire);
  final String _wire;
  String get label => StaffAcademicLabels._sections[_wire]!.$1;
}

typedef _TerminologyProfile = (StaffClassLabelChoice, StaffSectionLabelChoice);

final class StaffTerminologySettings {
  const StaffTerminologySettings._(
    this._scope,
    this.schoolLocale,
    this.applied,
    this._revision,
    this._profile,
  );

  final _AcademicDiscoveryScope _scope;
  final String schoolLocale;
  final bool applied;
  final int _revision;
  final _TerminologyProfile _profile;

  StaffClassLabelChoice get classTerm => _profile.$1;
  StaffSectionLabelChoice get sectionTerm => _profile.$2;

  bool _same(StaffTerminologySettings other) =>
      _scope == other._scope &&
      schoolLocale == other.schoolLocale &&
      applied == other.applied &&
      _revision == other._revision &&
      _profile == other._profile;
}

enum TerminologyWriteOutcome { notSent, denied, uncertain, saved, observed }

final class ReviewedStaffTerminology {
  ReviewedStaffTerminology._(this._base, this._desired);
  final StaffTerminologySettings _base;
  final _TerminologyProfile _desired;
  bool _started = false, _sent = false;

  String get schoolLocale => _base.schoolLocale;
  bool get appliesToLocale => _base.applied;
  StaffClassLabelChoice get classTerm => _desired.$1;
  StaffSectionLabelChoice get sectionTerm => _desired.$2;
}

final class _TerminologyAttempts {
  _TerminologyAttempts(this.generation);
  final int generation;
  final keys = <(String, int, String)>{};
}

final _terminologyAttempts = Expando<_TerminologyAttempts>();

StaffTerminologySettings _terminologySettingsWire(
  _AcademicDiscoveryScope scope,
  _StaffCategoryWire wire,
) {
  final row = wire._object(
    5,
    (field) => switch (field) {
      'revision' => wire._revision(),
      'schoolLocale' => wire._string(),
      'appliesToLocale' => wire._boolean(),
      'profile' => wire._object(
        2,
        (key) => switch (key) {
          'classTerm' || 'sectionTerm' => wire._string(),
          _ => throw _invalid,
        },
      ),
      'labels' => wire._object(
        4,
        (key) => switch (key) {
          'classSingular' ||
          'classPlural' ||
          'sectionSingular' ||
          'sectionPlural' => wire._string(),
          _ => throw _invalid,
        },
      ),
      _ => throw _invalid,
    },
  );
  wire._end();
  StaffAcademicLabels._parse(row);
  final profile = row['profile'] as Map<String, Object?>;
  return StaffTerminologySettings._(
    scope,
    row['schoolLocale'] as String,
    row['appliesToLocale'] as bool,
    row['revision'] as int,
    (
      StaffClassLabelChoice.values.singleWhere(
        (value) => value._wire == profile['classTerm'],
      ),
      StaffSectionLabelChoice.values.singleWhere(
        (value) => value._wire == profile['sectionTerm'],
      ),
    ),
  );
}

extension ExactStaffTerminologySettings on SchoolDirectory {
  String _termSettingsPath(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/staff-terminology';

  void _assertTermSettings(
    SchoolMembership school,
    _AcademicDiscoveryScope scope,
    CancelToken request,
  ) {
    if (request.isCancelled) throw _unavailable;
    if (!school.canConfigureStaffTerminology ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        scope != _academicDiscoveryScope(school)) {
      throw _forbidden;
    }
  }

  Future<void> _proveTermSettings(
    SchoolMembership school,
    _AcademicDiscoveryScope scope,
    CancelToken request,
  ) async {
    _assertTermSettings(school, scope, request);
    final members = (await _readMemberships(
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    )).where((entry) => entry.id == school.id);
    _assertTermSettings(school, scope, request);
    if (members.length != 1 || !members.single.canConfigureStaffTerminology) {
      throw _forbidden;
    }
  }

  Future<StaffTerminologySettings> _readTermSettings(
    SchoolMembership school,
    _AcademicDiscoveryScope scope,
    CancelToken request,
  ) async {
    await _proveTermSettings(school, scope, request);
    final observed = await _read(
      _termSettingsPath(school),
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 4096,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        return _terminologySettingsWire(scope, _StaffCategoryWire(raw));
      },
    );
    await _proveTermSettings(school, scope, request);
    return observed;
  }

  Future<StaffTerminologySettings> staffTerminologySettings(
    SchoolMembership school, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(
    cancel,
    (request) =>
        _readTermSettings(school, _academicDiscoveryScope(school), request),
  );

  Future<ReviewedStaffTerminology> reviewStaffTerminologySettings(
    SchoolMembership school,
    StaffTerminologySettings prior,
    StaffClassLabelChoice schoolClass,
    StaffSectionLabelChoice section, {
    required CancelToken cancel,
  }) async {
    final desired = (schoolClass, section);
    if (prior._revision >= 9007199254740991 || prior._profile == desired) {
      throw _invalid;
    }
    final fresh = await _withStaffFollowupTransport(
      cancel,
      (request) => _readTermSettings(school, prior._scope, request),
    );
    _assertTermSettings(school, prior._scope, cancel);
    if (!prior._same(fresh)) throw _invalid;
    return ReviewedStaffTerminology._(prior, desired);
  }

  bool _matchesTermReview(
    ReviewedStaffTerminology review,
    StaffTerminologySettings row,
  ) =>
      row._scope == review._base._scope &&
      row.schoolLocale == review._base.schoolLocale &&
      row.applied == review._base.applied &&
      row._revision == review._base._revision + 1 &&
      row._profile == review._desired;

  Future<TerminologyWriteOutcome> saveReviewedStaffTerminology(
    SchoolMembership school,
    ReviewedStaffTerminology review, {
    required CancelToken cancel,
  }) async {
    if (review._started) {
      return review._sent
          ? TerminologyWriteOutcome.uncertain
          : TerminologyWriteOutcome.notSent;
    }
    review._started = true;
    final scope = review._base._scope;
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        if (!review._base._same(
          await _readTermSettings(school, scope, request),
        )) {
          return TerminologyWriteOutcome.notSent;
        }
        final lease = await _session.access();
        void live() {
          _assertTermSettings(school, scope, cancel);
          _assertTermSettings(school, scope, request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        }

        live();
        var attempts = _terminologyAttempts[this];
        if (attempts == null || attempts.generation != _session.generation) {
          attempts = _TerminologyAttempts(_session.generation);
          _terminologyAttempts[this] = attempts;
        }
        if (!attempts.keys.add((
          school.id,
          review._base._revision,
          review.schoolLocale,
        ))) {
          return TerminologyWriteOutcome.notSent;
        }
        review._sent = true;
        final reply = await _dio.put<ResponseBody>(
          _termSettingsPath(school),
          data: {
            'expectedRevision': review._base._revision,
            'expectedSchoolLocale': review.schoolLocale,
            'classTerm': review.classTerm._wire,
            'sectionTerm': review.sectionTerm._wire,
          },
          cancelToken: request,
          options: Options(
            followRedirects: false,
            responseType: ResponseType.stream,
            receiveDataWhenStatusError: false,
            validateStatus: (status) => status == 200,
            contentType: Headers.jsonContentType,
            headers: {
              'Authorization': 'Bearer ${lease.token}',
              'Accept': 'application/json',
              'Cache-Control': 'no-store',
            },
          ),
        );
        live();
        final body = reply.data;
        if (body == null || !_staffFollowupPrivateReceipt(reply.headers)) {
          // Do not wait for a rejected receipt body to close its stream.
          request.cancel();
          throw _invalid;
        }
        final raw = await readBoundedUtf8Body(
          body.stream,
          maxBytes: 4096,
          ensureCurrent: live,
          abort: request.cancel,
        );
        if (!_matchesTermReview(
              review,
              _terminologySettingsWire(scope, _StaffCategoryWire(raw)),
            ) ||
            !_matchesTermReview(
              review,
              await _readTermSettings(school, scope, request),
            )) {
          throw _invalid;
        }
        live();
        return TerminologyWriteOutcome.saved;
      });
    } on DirectoryFailure catch (issue) {
      if (issue.kind == DirectoryFailureKind.forbidden ||
          issue.kind == DirectoryFailureKind.signInRequired) {
        return TerminologyWriteOutcome.denied;
      }
      return review._sent
          ? TerminologyWriteOutcome.uncertain
          : TerminologyWriteOutcome.notSent;
    } on DioException catch (issue) {
      final status = issue.response?.statusCode;
      if (status == 401 || status == 403 || status == 404) {
        return TerminologyWriteOutcome.denied;
      }
      return review._sent
          ? TerminologyWriteOutcome.uncertain
          : TerminologyWriteOutcome.notSent;
    } catch (_) {
      return review._sent
          ? TerminologyWriteOutcome.uncertain
          : TerminologyWriteOutcome.notSent;
    }
  }

  Future<TerminologyWriteOutcome> checkStaffTerminologySettings(
    SchoolMembership school,
    ReviewedStaffTerminology review, {
    required CancelToken cancel,
  }) async {
    if (!review._sent) return TerminologyWriteOutcome.notSent;
    try {
      final current = await _withStaffFollowupTransport(
        cancel,
        (request) => _readTermSettings(school, review._base._scope, request),
      );
      _assertTermSettings(school, review._base._scope, cancel);
      return _matchesTermReview(review, current)
          ? TerminologyWriteOutcome.observed
          : TerminologyWriteOutcome.uncertain;
    } on DirectoryFailure catch (issue) {
      if (issue.kind == DirectoryFailureKind.forbidden ||
          issue.kind == DirectoryFailureKind.signInRequired) {
        return TerminologyWriteOutcome.denied;
      }
      return TerminologyWriteOutcome.uncertain;
    } catch (_) {
      return TerminologyWriteOutcome.uncertain;
    }
  }
}
