part of 'school_directory.dart';

extension StaffSurveyAuthorGrant on SchoolMembership {
  bool get canEditStaffSurveyDrafts => permissions.contains('surveys.manage');
}

const _surveyAuthorPageSize = 12;
const _surveyAuthorMaxExpectedRevision = 9007199254740990;

final class StaffSurveyDraftListEntry {
  const StaffSurveyDraftListEntry._(
    this._scope,
    this._id,
    this.title,
    this.revision,
    this._state,
  );
  final _SurveyScope _scope;
  final String _id, title, _state;
  final int revision;
}

final class StaffSurveyDraftList {
  const StaffSurveyDraftList._(this._scope, this._next, this.drafts);
  final _SurveyScope _scope;
  final String? _next;
  final List<StaffSurveyDraftListEntry> drafts;
  bool get hasNext => _next != null;
}

final class StaffSurveyDraftDefinition {
  const StaffSurveyDraftDefinition._(
    this._entry,
    this.questions,
    this.guidance,
  );
  final StaffSurveyDraftListEntry _entry;
  final List<StaffSurveyQuestion> questions;
  final String guidance;
  String get title => _entry.title;
  int get revision => _entry.revision;
}

final class StaffSurveyDraftEditReview {
  StaffSurveyDraftEditReview._(this._saved, this.title, this.questions);
  final StaffSurveyDraftDefinition _saved;
  final String title;
  final List<StaffSurveyQuestion> questions;
  int get expectedRevision => _saved.revision;
  String get guidance => _saved.guidance;
  bool _started = false;
  bool _sent = false;
}

enum StaffSurveyDraftEditResult { notSent, uncertain, recorded, observed }

final class _StaffSurveyEdits {
  _StaffSurveyEdits(this.generation);
  final int generation;
  final dispatched = <(String, String, int)>{};
}

final _surveyDraftEdits = Expando<_StaffSurveyEdits>();

_StaffCategoryWire _surveyAuthorWire(Object? raw) {
  if (raw is! String) throw _invalid;
  return _StaffCategoryWire(raw);
}

String _surveyAuthorInput(String value, int limit) {
  if (value.length > limit || _surveyHidden.hasMatch(value)) throw _invalid;
  return _surveyPlain({'value': value}, 'value', limit);
}

bool _sameSurveyDraftContent(
  String leftTitle,
  List<StaffSurveyQuestion> left,
  String rightTitle,
  List<StaffSurveyQuestion> right,
) {
  if (leftTitle != rightTitle || left.length != right.length) return false;
  for (var i = 0; i < left.length; i++) {
    final a = left[i], b = right[i];
    if (a.prompt != b.prompt || a.choices.length != b.choices.length) {
      return false;
    }
    for (var j = 0; j < a.choices.length; j++) {
      if (a.choices[j] != b.choices[j]) return false;
    }
  }
  return true;
}

bool _sameSurveyDraftEntry(
  StaffSurveyDraftListEntry compared,
  StaffSurveyDraftListEntry expected,
) =>
    compared._scope == expected._scope &&
    compared._id == expected._id &&
    compared._state == expected._state &&
    compared.title == expected.title &&
    compared.revision == expected.revision;

extension _StaffSurveyDraftWire on _StaffCategoryWire {
  List<String> _surveyAuthorChoices() {
    final choices = <String>[];
    _require(0x5b);
    if (!_take(0x5d)) {
      do {
        if (choices.length == 5) throw _invalid;
        choices.add(_string());
      } while (_take(0x2c));
      _require(0x5d);
    }
    return choices;
  }

  List<StaffSurveyQuestion> _surveyAuthorQuestions() {
    final questions = <StaffSurveyQuestion>[];
    _require(0x5b);
    do {
      if (questions.length == 8) throw _invalid;
      final row = _object(
        2,
        (key) => switch (key) {
          'prompt' => _string(),
          'choices' => _surveyAuthorChoices(),
          _ => throw _invalid,
        },
      );
      questions.add(StaffSurveyQuestion._parse(row));
    } while (_take(0x2c));
    _require(0x5d);
    return List.unmodifiable(questions);
  }

  Object _surveyAuthorRowField(String key) => switch (key) {
    'id' || 'title' || 'state' => _string(),
    'revision' => _revision(),
    _ => throw _invalid,
  };
}

StaffSurveyDraftListEntry _surveyAuthorEntry(
  _SurveyScope scope,
  Map<String, Object?> row,
) {
  final state = row['state'];
  if (state is! String || !const {'DRAFT', 'OPEN', 'CLOSED'}.contains(state)) {
    throw _invalid;
  }
  return StaffSurveyDraftListEntry._(
    scope,
    _id(row),
    _surveyPlain(row, 'title', 120),
    row['revision']! as int,
    state,
  );
}

extension StaffSurveyDraftEditorDirectory on SchoolDirectory {
  String _staffSurveyAuthorPath(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/staff-surveys';

  void _requireSurveyDraftAuthor(
    SchoolMembership school,
    _SurveyScope scope,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled) throw _unavailable;
    if (_session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        !school.canEditStaffSurveyDrafts ||
        scope != _surveyScope(school)) {
      throw _forbidden;
    }
  }

  Future<T> _readSurveyAuthor<T>(
    String path,
    CancelToken cancel,
    T Function(Object?) parse, {
    Map<String, Object>? query,
    int bound = 32 * 1024,
  }) => _read(
    path,
    cancel: cancel,
    query: query,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: bound,
    parse: parse,
  );

  Future<String> _proveSurveyDraftAuthor(
    SchoolMembership school,
    _SurveyScope scope,
    CancelToken cancel,
  ) async {
    _requireSurveyDraftAuthor(school, scope, cancel);
    final members = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    );
    _requireSurveyDraftAuthor(school, scope, cancel);
    final matches = members.where((member) => member.id == school.id);
    if (matches.length != 1 || !matches.single.canEditStaffSurveyDrafts) {
      throw _forbidden;
    }
    final guidance = await _readSurveyAuthor(
      '${_staffSurveyAuthorPath(school)}/capabilities',
      cancel,
      (raw) {
        final wire = _surveyAuthorWire(raw);
        final values = wire._object(
          5,
          (key) => switch (key) {
            'canManage' || 'canRespond' || 'canReadResults' => wire._boolean(),
            'privacyNotice' || 'authorGuidance' => wire._string(),
            _ => throw _invalid,
          },
        );
        wire._end();
        _surveyNotice(values);
        if (values['canManage'] != true) throw _forbidden;
        return _surveyPlain(values, 'authorGuidance', 300);
      },
      bound: 2048,
    );
    _requireSurveyDraftAuthor(school, scope, cancel);
    return guidance;
  }

  Future<StaffSurveyDraftList> staffSurveyDraftsForEdit(
    SchoolMembership school, {
    StaffSurveyDraftList? nextFrom,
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
    return StaffSurveyDraftList._(
      scope,
      next,
      List.unmodifiable(
        rows.where(
          (entry) =>
              entry._state == 'DRAFT' &&
              entry.revision <= _surveyAuthorMaxExpectedRevision,
        ),
      ),
    );
  });

  Future<(List<StaffSurveyDraftListEntry>, String?)> _readSurveyAuthorPage(
    SchoolMembership school,
    _SurveyScope scope,
    String? afterId,
    CancelToken request,
  ) async {
    await _proveSurveyDraftAuthor(school, scope, request);
    final rows = await _readSurveyAuthor(
      _staffSurveyAuthorPath(school),
      request,
      (raw) {
        final wire = _surveyAuthorWire(raw);
        final rows = <StaffSurveyDraftListEntry>[];
        var after = afterId;
        wire._require(0x5b);
        if (!wire._take(0x5d)) {
          do {
            if (rows.length > _surveyAuthorPageSize) throw _invalid;
            final entry = _surveyAuthorEntry(
              scope,
              wire._object(4, wire._surveyAuthorRowField),
            );
            if (after != null && entry._id.compareTo(after) <= 0) {
              throw _invalid;
            }
            rows.add(entry);
            after = entry._id;
          } while (wire._take(0x2c));
          wire._require(0x5d);
        }
        wire._end();
        return rows;
      },
      query: {'limit': _surveyAuthorPageSize + 1, 'after': ?afterId},
      bound: 16 * 1024,
    );
    await _proveSurveyDraftAuthor(school, scope, request);
    return (
      rows.take(_surveyAuthorPageSize).toList(growable: false),
      rows.length > _surveyAuthorPageSize
          ? rows[_surveyAuthorPageSize - 1]._id
          : null,
    );
  }

  Future<StaffSurveyDraftDefinition> _readExactSurveyDraft(
    SchoolMembership school,
    StaffSurveyDraftListEntry entry,
    CancelToken cancel,
  ) => _readExactSurveyDefinition(school, entry, cancel, state: 'DRAFT');

  Future<StaffSurveyDraftDefinition> _readExactSurveyDefinition(
    SchoolMembership school,
    StaffSurveyDraftListEntry entry,
    CancelToken cancel, {
    String? state,
  }) async {
    await _proveSurveyDraftAuthor(school, entry._scope, cancel);
    final (after, questions) = await _readSurveyAuthor(
      '${_staffSurveyAuthorPath(school)}/${entry._id}',
      cancel,
      (raw) {
        final wire = _surveyAuthorWire(raw);
        final row = wire._object(
          5,
          (key) => key == 'questions'
              ? wire._surveyAuthorQuestions()
              : wire._surveyAuthorRowField(key),
        );
        wire._end();
        return (
          _surveyAuthorEntry(entry._scope, row),
          row['questions']! as List<StaffSurveyQuestion>,
        );
      },
    );
    final guidance = await _proveSurveyDraftAuthor(
      school,
      entry._scope,
      cancel,
    );
    if (after._id != entry._id || (state != null && after._state != state)) {
      throw _invalid;
    }
    return StaffSurveyDraftDefinition._(after, questions, guidance);
  }

  Future<StaffSurveyDraftDefinition> openStaffSurveyDraftEditor(
    SchoolMembership school,
    StaffSurveyDraftListEntry entry, {
    required CancelToken cancel,
  }) async {
    final saved = await _withStaffFollowupTransport(
      cancel,
      (request) => _readExactSurveyDraft(school, entry, request),
    );
    if (!_sameSurveyDraftEntry(saved._entry, entry)) throw _invalid;
    return saved;
  }

  StaffSurveyDraftEditReview reviewStaffSurveyDraftEdit(
    SchoolMembership school,
    StaffSurveyDraftDefinition saved,
    String title,
    List<({String prompt, List<String> choices})> questions,
  ) {
    _requireSurveyDraftAuthor(school, saved._entry._scope, CancelToken());
    if (saved.revision > _surveyAuthorMaxExpectedRevision ||
        questions.isEmpty ||
        questions.length > 8 ||
        questions.any(
          (item) => item.choices.length < 2 || item.choices.length > 5,
        )) {
      throw _invalid;
    }
    final label = _surveyAuthorInput(title, 120);
    final content = [
      for (final item in questions)
        StaffSurveyQuestion._parse({
          'prompt': _surveyAuthorInput(item.prompt, 200),
          'choices': [
            for (final choice in item.choices) _surveyAuthorInput(choice, 80),
          ],
        }),
    ];
    if (_sameSurveyDraftContent(saved.title, saved.questions, label, content)) {
      throw _invalid;
    }
    return StaffSurveyDraftEditReview._(
      saved,
      label,
      List.unmodifiable(content),
    );
  }

  Future<bool> _observeStaffSurveyDraftEdit(
    SchoolMembership school,
    StaffSurveyDraftEditReview review,
    CancelToken cancel,
  ) async {
    final stored = await _readExactSurveyDraft(
      school,
      review._saved._entry,
      cancel,
    );
    return stored.revision == review.expectedRevision + 1 &&
        _sameSurveyDraftContent(
          stored.title,
          stored.questions,
          review.title,
          review.questions,
        );
  }

  Future<StaffSurveyDraftEditResult> saveReviewedStaffSurveyDraftEdit(
    SchoolMembership school,
    StaffSurveyDraftEditReview review, {
    required CancelToken cancel,
  }) async {
    if (review._started) {
      return review._sent
          ? StaffSurveyDraftEditResult.uncertain
          : StaffSurveyDraftEditResult.notSent;
    }
    review._started = true;
    final before = review._saved;
    final entry = before._entry;
    final key = (school.id, entry._id, entry.revision);
    try {
      await _withStaffFollowupTransport(cancel, (request) async {
        final exact = await _readExactSurveyDraft(school, entry, request);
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
        void live() {
          _requireSurveyDraftAuthor(school, entry._scope, cancel);
          _requireSurveyDraftAuthor(school, entry._scope, request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        }

        live();
        var history = _surveyDraftEdits[this];
        if (history == null || history.generation != _session.generation) {
          history = _StaffSurveyEdits(_session.generation);
          _surveyDraftEdits[this] = history;
        }
        if (!history.dispatched.add(key)) throw _invalid;
        review._sent = true;
        final reply = await _dio.put<ResponseBody>(
          '${_staffSurveyAuthorPath(school)}/${entry._id}',
          data: {
            'title': review.title,
            'questions': [
              for (final q in review.questions)
                {'prompt': q.prompt, 'choices': q.choices},
            ],
            'expectedRevision': entry.revision,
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
          if (body != null) await body.stream.listen((_) {}).cancel();
          throw _invalid;
        }
        final frame = await readBoundedUtf8Body(
          body.stream,
          maxBytes: 1024,
          ensureCurrent: live,
          abort: () => request.cancel(),
        );
        final wire = _surveyAuthorWire(frame);
        final receipt = wire._object(
          3,
          (field) => switch (field) {
            'id' || 'state' => wire._string(),
            'revision' => wire._revision(),
            _ => throw _invalid,
          },
        );
        wire._end();
        if (_id(receipt) != entry._id ||
            receipt['state'] != 'DRAFT' ||
            receipt['revision'] != entry.revision + 1 ||
            !await _observeStaffSurveyDraftEdit(school, review, request)) {
          throw _invalid;
        }
      });
      _requireSurveyDraftAuthor(school, entry._scope, cancel);
      return StaffSurveyDraftEditResult.recorded;
    } catch (_) {
      return review._sent
          ? StaffSurveyDraftEditResult.uncertain
          : StaffSurveyDraftEditResult.notSent;
    }
  }

  Future<StaffSurveyDraftEditResult> checkReviewedStaffSurveyDraftEdit(
    SchoolMembership school,
    StaffSurveyDraftEditReview review, {
    required CancelToken cancel,
  }) async {
    if (!review._sent) return StaffSurveyDraftEditResult.notSent;
    try {
      final match = await _withStaffFollowupTransport(
        cancel,
        (request) => _observeStaffSurveyDraftEdit(school, review, request),
      );
      _requireSurveyDraftAuthor(school, review._saved._entry._scope, cancel);
      return match
          ? StaffSurveyDraftEditResult.observed
          : StaffSurveyDraftEditResult.uncertain;
    } catch (_) {
      return StaffSurveyDraftEditResult.uncertain;
    }
  }
}
