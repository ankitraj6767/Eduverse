part of 'school_directory.dart';

extension StaffSurveyResultsGrant on SchoolMembership {
  bool get canReadClosedStaffSurveyResults =>
      permissions.contains('surveys.results.read');
}

typedef StaffSurveyPublishedCell = ({String label, int count});

final class ClosedStaffSurveyQuestion {
  const ClosedStaffSurveyQuestion._(this.prompt, this.counts);
  final String prompt;

  /// An explicit null means the server suppressed the entire question.
  final List<StaffSurveyPublishedCell>? counts;
}

final class ClosedStaffSurveyResults {
  const ClosedStaffSurveyResults._(this.title, this.notice, this.questions);
  final String title, notice;
  final List<ClosedStaffSurveyQuestion> questions;
}

extension StaffSurveyResultsDirectory on SchoolDirectory {
  void _assertSurveyResults(
    SchoolMembership school,
    _SurveyScope scope,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled) throw _unavailable;
    if (!school.canReadClosedStaffSurveyResults ||
        scope != _surveyScope(school) ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended) {
      throw _forbidden;
    }
  }

  Future<T> _surveyResultsWire<T>(
    String path,
    CancelToken cancel,
    T Function(_StaffCategoryWire) parse,
  ) => _read(
    path,
    cancel: cancel,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: 32 * 1024,
    parse: (raw) {
      final wire = _surveyAuthorWire(raw);
      final parsed = parse(wire);
      wire._end();
      return parsed;
    },
  );

  Future<String> _proveSurveyResults(
    SchoolMembership school,
    _SurveyScope scope,
    CancelToken cancel,
  ) async {
    _assertSurveyResults(school, scope, cancel);
    final memberships = (await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    )).where((row) => row.id == school.id);
    if (memberships.length != 1 ||
        !memberships.single.canReadClosedStaffSurveyResults) {
      throw _forbidden;
    }
    final caps = await _surveyResultsWire(
      '/api/v1/schools/${school.id}/staff-surveys/capabilities',
      cancel,
      (wire) => wire._object(
        5,
        (key) => switch (key) {
          'canManage' || 'canRespond' || 'canReadResults' => wire._boolean(),
          'privacyNotice' || 'authorGuidance' => wire._string(),
          _ => throw _invalid,
        },
      ),
    );
    _assertSurveyResults(school, scope, cancel);
    if (caps['canReadResults'] != true) throw _forbidden;
    _surveyPlain(caps, 'authorGuidance', 300);
    return _surveyNotice(caps);
  }

  Future<ClosedStaffSurveyResults> readKnownClosedStaffSurveyResults(
    SchoolMembership school,
    String reference, {
    required CancelToken cancel,
  }) async {
    final id = reference.trim().toLowerCase();
    if (id.length != 36 || !_uuid.hasMatch(id)) throw _invalid;
    final scope = _surveyScope(school);
    final result = await _withStaffFollowupTransport(cancel, (request) async {
      final notice = await _proveSurveyResults(school, scope, request);
      final read = await _surveyResultsWire(
        '/api/v1/schools/${school.id}/staff-surveys/$id/results',
        request,
        (wire) => wire._closedSurveyResults(id, notice),
      );
      if (await _proveSurveyResults(school, scope, request) != notice) {
        throw _invalid;
      }
      return read;
    });
    _assertSurveyResults(school, scope, cancel);
    return result;
  }
}

extension _ClosedStaffSurveyResultsWire on _StaffCategoryWire {
  List<T> _surveyResultsList<T>(int limit, T Function(int) parse) {
    _require(0x5b);
    final rows = <T>[];
    if (!_take(0x5d)) {
      do {
        if (rows.length == limit) throw _invalid;
        rows.add(parse(rows.length));
      } while (_take(0x2c));
      _require(0x5d);
    }
    return List.unmodifiable(rows);
  }

  Object _publishedSurveyCells() {
    _space();
    if (_wire.startsWith('null', _at)) {
      _at += 4;
      return _staffClaimNull;
    }
    final cells = _surveyResultsList<StaffSurveyPublishedCell>(5, (index) {
      final row = _object(
        3,
        (key) => switch (key) {
          'choiceIndex' || 'count' => _revision(),
          'label' => _string(),
          _ => throw _invalid,
        },
      );
      final count = row['count'] as int;
      if (row['choiceIndex'] != index || (count > 0 && count < 5)) {
        throw _invalid;
      }
      return (label: _surveyPlain(row, 'label', 80), count: count);
    });
    if (cells.length < 2 ||
        cells.where((cell) => cell.count > 0).length < 2 ||
        cells.map((cell) => cell.label.toLowerCase()).toSet().length !=
            cells.length) {
      throw _invalid;
    }
    return cells;
  }

  ClosedStaffSurveyQuestion _surveyResultQuestion(int index) {
    final row = _object(
      4,
      (key) => switch (key) {
        'questionIndex' => _revision(),
        'prompt' || 'status' => _string(),
        'counts' => _publishedSurveyCells(),
        _ => throw _invalid,
      },
    );
    final counts = row['counts'];
    if (row['questionIndex'] != index) throw _invalid;
    final prompt = _surveyPlain(row, 'prompt', 200);
    return switch (row['status']) {
      'SUPPRESSED' when identical(counts, _staffClaimNull) =>
        ClosedStaffSurveyQuestion._(prompt, null),
      'AVAILABLE' when counts is List<StaffSurveyPublishedCell> =>
        ClosedStaffSurveyQuestion._(prompt, counts),
      _ => throw _invalid,
    };
  }

  ClosedStaffSurveyResults _closedSurveyResults(String id, String notice) {
    final row = _object(
      4,
      (key) => switch (key) {
        'id' || 'title' || 'privacyNotice' => _string(),
        'questions' => _surveyResultsList<ClosedStaffSurveyQuestion>(
          8,
          _surveyResultQuestion,
        ),
        _ => throw _invalid,
      },
    );
    final questions = row['questions'] as List<ClosedStaffSurveyQuestion>;
    if (_id(row) != id || _surveyNotice(row) != notice || questions.isEmpty) {
      throw _invalid;
    }
    return ClosedStaffSurveyResults._(
      _surveyPlain(row, 'title', 120),
      notice,
      questions,
    );
  }
}
