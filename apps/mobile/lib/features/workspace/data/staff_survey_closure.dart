part of 'school_directory.dart';

/// A page from the existing private manager list, never a member ballot list.
final class OpenStaffSurveyPage {
  const OpenStaffSurveyPage._(
    this._scope,
    this._next,
    this.surveys,
    this.hasUnresolvedAttempt,
  );
  final _SurveyScope _scope;
  final String? _next;
  final List<StaffSurveyDraftListEntry> surveys;
  final bool hasUnresolvedAttempt;
  bool get hasNext => _next != null;
}

/// This cannot be passed to the draft editor or used to publish a survey.
final class ExactOpenStaffSurvey {
  const ExactOpenStaffSurvey._(this._definition);
  final StaffSurveyDraftDefinition _definition;
  String get title => _definition.title;
  int get revision => _definition.revision;
  Iterable<String> get prompts => _definition.questions.map((q) => q.prompt);
}

final class ReviewedStaffSurveyClosure {
  ReviewedStaffSurveyClosure._(this._definition);
  final StaffSurveyDraftDefinition _definition;
  bool _started = false;
  bool _sent = false;
}

enum StaffSurveyClosureStatus {
  notSent,
  unconfirmed,
  recorded,
  observedClosed,
  observedStillOpen,
  deniedAfterPossibleSend,
}

// Exact revision attempts remain blocked for this current authenticated
// directory generation, including a relock. No identifiers are persisted.
final _surveyClosures = Expando<_StaffSurveyEdits>();

bool _surveyClosureDenied(Object error) => switch (error) {
  DirectoryFailure(:final kind) =>
    kind == DirectoryFailureKind.forbidden ||
        kind == DirectoryFailureKind.signInRequired,
  DioException(:final response) => const {
    401,
    403,
    404,
  }.contains(response?.statusCode),
  _ => false,
};

extension StaffSurveyClosureDirectory on SchoolDirectory {
  Future<OpenStaffSurveyPage> readOpenStaffSurveysForClosure(
    SchoolMembership school, {
    OpenStaffSurveyPage? nextFrom,
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final scope = _surveyScope(school);
    if (nextFrom != null && (nextFrom._scope != scope || !nextFrom.hasNext)) {
      throw _forbidden;
    }
    final (rows, next) = await _readSurveyAuthorPage(
      school,
      scope,
      nextFrom?._next,
      request,
    );
    final prior = _surveyClosures[this];
    final open = rows.where(
      (entry) =>
          entry._state == 'OPEN' &&
          entry.revision <= _surveyAuthorMaxExpectedRevision,
    );
    bool alreadyDispatched(StaffSurveyDraftListEntry row) =>
        prior != null &&
        prior.generation == _session.generation &&
        prior.dispatched.contains((school.id, row._id, row.revision));
    return OpenStaffSurveyPage._(
      scope,
      next,
      List.unmodifiable(open.where((entry) => !alreadyDispatched(entry))),
      open.any(alreadyDispatched),
    );
  });

  Future<ExactOpenStaffSurvey> readExactOpenStaffSurvey(
    SchoolMembership school,
    StaffSurveyDraftListEntry entry, {
    required CancelToken cancel,
  }) async {
    if (entry._state != 'OPEN' ||
        entry.revision > _surveyAuthorMaxExpectedRevision) {
      throw _invalid;
    }
    final exact = await _withStaffFollowupTransport(
      cancel,
      (request) =>
          _readExactSurveyDefinition(school, entry, request, state: 'OPEN'),
    );
    if (!_sameSurveyDraftEntry(exact._entry, entry)) throw _invalid;
    return ExactOpenStaffSurvey._(exact);
  }

  ReviewedStaffSurveyClosure reviewOpenStaffSurveyClosure(
    SchoolMembership school,
    ExactOpenStaffSurvey saved,
  ) {
    final exact = saved._definition;
    _requireSurveyDraftAuthor(school, exact._entry._scope, CancelToken());
    if (exact._entry._state != 'OPEN' ||
        exact.revision > _surveyAuthorMaxExpectedRevision) {
      throw _invalid;
    }
    return ReviewedStaffSurveyClosure._(exact);
  }

  Future<StaffSurveyClosureStatus> _observeSurveyClosure(
    SchoolMembership school,
    ReviewedStaffSurveyClosure review,
    CancelToken cancel,
  ) async {
    final before = review._definition;
    final observed = await _readExactSurveyDefinition(
      school,
      before._entry,
      cancel,
    );
    if (!_sameSurveyDraftContent(
      observed.title,
      observed.questions,
      before.title,
      before.questions,
    )) {
      return StaffSurveyClosureStatus.unconfirmed;
    }
    return switch ((observed._entry._state, observed.revision)) {
      ('CLOSED', final revision) when revision == before.revision + 1 =>
        StaffSurveyClosureStatus.observedClosed,
      ('OPEN', final revision) when revision == before.revision =>
        StaffSurveyClosureStatus.observedStillOpen,
      _ => StaffSurveyClosureStatus.unconfirmed,
    };
  }

  Future<StaffSurveyClosureStatus> closeReviewedOpenStaffSurvey(
    SchoolMembership school,
    ReviewedStaffSurveyClosure review, {
    required CancelToken cancel,
  }) async {
    if (review._started) {
      return review._sent
          ? StaffSurveyClosureStatus.unconfirmed
          : StaffSurveyClosureStatus.notSent;
    }
    review._started = true;
    final before = review._definition;
    final entry = before._entry;
    try {
      final verified = await _withStaffFollowupTransport(cancel, (
        request,
      ) async {
        final exact = await _readExactSurveyDefinition(
          school,
          entry,
          request,
          state: 'OPEN',
        );
        if (!_sameSurveyDraftEntry(exact._entry, entry) ||
            !_sameSurveyDraftContent(
              exact.title,
              exact.questions,
              before.title,
              before.questions,
            )) {
          throw _invalid;
        }
        final lease = await _session.access();
        void checkCurrent() {
          _requireSurveyDraftAuthor(school, entry._scope, cancel);
          _requireSurveyDraftAuthor(school, entry._scope, request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        }

        checkCurrent();
        var prior = _surveyClosures[this];
        if (prior == null || prior.generation != _session.generation) {
          prior = _StaffSurveyEdits(_session.generation);
          _surveyClosures[this] = prior;
        }
        if (!prior.dispatched.add((school.id, entry._id, entry.revision))) {
          throw _invalid;
        }
        review._sent = true;
        final response = await _dio.put<ResponseBody>(
          '${_staffSurveyAuthorPath(school)}/${entry._id}/state',
          data: {'state': 'CLOSED', 'expectedRevision': entry.revision},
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
        checkCurrent();
        final body = response.data;
        if (body == null || !_staffFollowupPrivateReceipt(response.headers)) {
          // The transport wrapper cancels the rejected response.
          throw _invalid;
        }
        final frame = await readBoundedUtf8Body(
          body.stream,
          maxBytes: 1024,
          ensureCurrent: checkCurrent,
          abort: () => request.cancel(),
        );
        final wire = _surveyAuthorWire(frame);
        final receipt = wire._object(
          3,
          (name) => switch (name) {
            'id' || 'state' => wire._string(),
            'revision' => wire._revision(),
            _ => throw _invalid,
          },
        );
        wire._end();
        if (_id(receipt) != entry._id ||
            receipt['state'] != 'CLOSED' ||
            receipt['revision'] != entry.revision + 1) {
          throw _invalid;
        }
        return await _observeSurveyClosure(school, review, request) ==
            StaffSurveyClosureStatus.observedClosed;
      });
      _requireSurveyDraftAuthor(school, entry._scope, cancel);
      return verified
          ? StaffSurveyClosureStatus.recorded
          : StaffSurveyClosureStatus.unconfirmed;
    } catch (error) {
      if (!review._sent) return StaffSurveyClosureStatus.notSent;
      return _surveyClosureDenied(error)
          ? StaffSurveyClosureStatus.deniedAfterPossibleSend
          : StaffSurveyClosureStatus.unconfirmed;
    }
  }

  Future<StaffSurveyClosureStatus> checkReviewedStaffSurveyClosure(
    SchoolMembership school,
    ReviewedStaffSurveyClosure review, {
    required CancelToken cancel,
  }) async {
    if (!review._sent) return StaffSurveyClosureStatus.notSent;
    try {
      final observed = await _withStaffFollowupTransport(
        cancel,
        (request) => _observeSurveyClosure(school, review, request),
      );
      _requireSurveyDraftAuthor(
        school,
        review._definition._entry._scope,
        cancel,
      );
      return observed;
    } catch (error) {
      return _surveyClosureDenied(error)
          ? StaffSurveyClosureStatus.deniedAfterPossibleSend
          : StaffSurveyClosureStatus.unconfirmed;
    }
  }
}
