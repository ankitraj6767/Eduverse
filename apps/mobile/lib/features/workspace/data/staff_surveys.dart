part of 'school_directory.dart';

typedef _SurveyScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);

class StaffSurveyCursor {
  const StaffSurveyCursor._(this._scope, this._last);
  final _SurveyScope _scope;
  final String _last;
}

class StaffSurveyInvitation {
  const StaffSurveyInvitation._(this._scope, this._key, this.title);
  final _SurveyScope _scope;
  final String _key;
  final String title;
}

class StaffSurveyPage {
  const StaffSurveyPage._(this.notice, this.invitations, this.next);
  final String notice;
  final List<StaffSurveyInvitation> invitations;
  final StaffSurveyCursor? next;
}

final _surveyHidden = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\p{Cf}\p{Zl}\p{Zp}]',
  unicode: true,
);

String _surveyPlain(Map<String, Object?> json, String key, int limit) {
  final text = _field(json, key, limit);
  if (_surveyHidden.hasMatch(text)) throw _invalid;
  return text;
}

String _surveyNotice(Map<String, Object?> json) {
  final notice = _surveyPlain(json, 'privacyNotice', 300);
  if (!notice.toLowerCase().startsWith('confidential, not anonymous.')) {
    throw _invalid;
  }
  return notice;
}

class StaffSurveyQuestion {
  const StaffSurveyQuestion._(this.prompt, this.choices);
  final String prompt;
  final List<String> choices;

  static StaffSurveyQuestion _parse(Object? value) {
    if (value is! Map<String, Object?> || value.length != 2) throw _invalid;
    final choices = value['choices'];
    if (choices is! List || choices.length < 2 || choices.length > 5) {
      throw _invalid;
    }
    final seen = <String>{};
    final labels = <String>[];
    for (final raw in choices) {
      final label = _surveyPlain({'choice': raw}, 'choice', 80);
      if (!seen.add(label.trim().toLowerCase())) throw _invalid;
      labels.add(label);
    }
    return StaffSurveyQuestion._(
      _surveyPlain(value, 'prompt', 200),
      List.unmodifiable(labels),
    );
  }
}

class StaffSurveyBallot {
  const StaffSurveyBallot._(
    this.invitation,
    this.open,
    this.submitted,
    this.notice,
    this.questions,
  );
  final StaffSurveyInvitation invitation;
  final bool open;
  final bool submitted;
  final String notice;

  /// Only a current, unsubmitted open ballot exposes its question list here.
  final List<StaffSurveyQuestion> questions;

  static StaffSurveyBallot _parse(
    StaffSurveyInvitation invitation,
    String notice,
    Map<String, Object?> json,
  ) {
    if (json.length != 6 ||
        _id(json) != invitation._key ||
        _surveyPlain(json, 'title', 120) != invitation.title ||
        _surveyNotice(json) != notice) {
      throw _invalid;
    }
    final open = switch (json['state']) {
      'OPEN' => true,
      'CLOSED' => false,
      _ => throw _invalid,
    };
    final submitted = json['submitted'];
    final questions = json['questions'];
    if (submitted is! bool ||
        questions is! List ||
        questions.length > 8 ||
        (open ? questions.isEmpty : questions.isNotEmpty)) {
      throw _invalid;
    }
    final frozen = questions
        .map(StaffSurveyQuestion._parse)
        .toList(growable: false);
    return StaffSurveyBallot._(
      invitation,
      open,
      submitted,
      notice,
      open && !submitted ? List.unmodifiable(frozen) : const [],
    );
  }

  bool _sameOpenForm(StaffSurveyBallot fresh) {
    if (!fresh.open ||
        fresh.submitted ||
        notice != fresh.notice ||
        questions.length != fresh.questions.length ||
        invitation._scope != fresh.invitation._scope ||
        invitation._key != fresh.invitation._key ||
        invitation.title != fresh.invitation.title) {
      return false;
    }
    for (var i = 0; i < questions.length; i++) {
      final before = questions[i];
      final after = fresh.questions[i];
      if (before.prompt != after.prompt ||
          before.choices.length != after.choices.length) {
        return false;
      }
      for (var j = 0; j < before.choices.length; j++) {
        if (before.choices[j] != after.choices[j]) return false;
      }
    }
    return questions.isNotEmpty;
  }
}

class ReviewedStaffSurveyBallot {
  ReviewedStaffSurveyBallot._(this.ballot, this.picks, this._operation);
  final StaffSurveyBallot ballot;
  final List<int> picks;
  final String _operation;
  bool _sent = false;
  bool _uncertain = false;
  bool _retryUsed = false;

  static ReviewedStaffSurveyBallot? review(
    StaffSurveyBallot ballot,
    List<int> picks,
  ) {
    if (!ballot.open ||
        ballot.submitted ||
        ballot.questions.isEmpty ||
        picks.length != ballot.questions.length) {
      return null;
    }
    for (var index = 0; index < picks.length; index++) {
      if (picks[index] < 0 ||
          picks[index] >= ballot.questions[index].choices.length) {
        return null;
      }
    }
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
    final op =
        '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
    return ReviewedStaffSurveyBallot._(ballot, List.unmodifiable(picks), op);
  }
}

class StaffSurveyRetry {
  const StaffSurveyRetry._(this._review);
  final ReviewedStaffSurveyBallot _review;
}

class StaffSurveyCheck {
  const StaffSurveyCheck._(this.submitted, this.open, this.retry);
  final bool submitted;
  final bool open;
  final StaffSurveyRetry? retry;
}

enum StaffSurveyWriteIssue { denied, signedOut, stale, notSent, unconfirmed }

class StaffSurveyWriteFailure implements Exception {
  const StaffSurveyWriteFailure(this.issue);
  final StaffSurveyWriteIssue issue;
}

const _surveyDenied = StaffSurveyWriteFailure(StaffSurveyWriteIssue.denied);
const _surveyStale = StaffSurveyWriteFailure(StaffSurveyWriteIssue.stale);

extension StaffSurveysDirectory on SchoolDirectory {
  _SurveyScope _surveyScope(SchoolMembership school) => (
    _staffSurveyAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  String _staffSurveyPath(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/my-staff-surveys';

  Future<String> _proveSurveyRespondent(
    SchoolMembership school,
    _SurveyScope scope,
    CancelToken? cancel,
  ) async {
    if (!school.canRespondStaffSurveys || scope != _surveyScope(school)) {
      throw _forbidden;
    }
    final (canRespond, notice) = await _getObject(
      '/api/v1/schools/${school.id}/staff-surveys/capabilities',
      cancel: cancel,
      parse: (row) {
        final respond = row['canRespond'];
        if (row.length != 5 ||
            respond is! bool ||
            row['canManage'] is! bool ||
            row['canReadResults'] is! bool) {
          throw _invalid;
        }
        _surveyPlain(row, 'authorGuidance', 300);
        return (respond, _surveyNotice(row));
      },
    );
    if (scope != _surveyScope(school) || !canRespond) throw _forbidden;
    return notice;
  }

  Future<StaffSurveyPage> staffSurveyInvitations(
    SchoolMembership school, {
    StaffSurveyCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _surveyScope(school);
    if (after != null && after._scope != scope) throw _forbidden;
    final notice = await _proveSurveyRespondent(school, scope, cancel);
    final rows = await _get(
      _staffSurveyPath(school),
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      cancel: cancel,
      parse: (row) {
        if (row.length != 2) throw _invalid;
        return StaffSurveyInvitation._(
          scope,
          _id(row),
          _surveyPlain(row, 'title', 120),
        );
      },
    );
    if (scope != _surveyScope(school)) throw _forbidden;
    if (rows.length > SchoolDirectory.pageSize) throw _invalid;
    var last = after?._last;
    for (final row in rows) {
      if (last != null && row._key.compareTo(last) <= 0) throw _invalid;
      last = row._key;
    }
    return StaffSurveyPage._(
      notice,
      List.unmodifiable(rows),
      rows.length == SchoolDirectory.pageSize
          ? StaffSurveyCursor._(scope, rows.last._key)
          : null,
    );
  }

  Future<StaffSurveyBallot> staffSurveyBallot(
    SchoolMembership school,
    StaffSurveyInvitation invitation, {
    CancelToken? cancel,
  }) async {
    final scope = _surveyScope(school);
    if (invitation._scope != scope) throw _forbidden;
    final notice = await _proveSurveyRespondent(school, scope, cancel);
    final result = await _getObject(
      '${_staffSurveyPath(school)}/${invitation._key}',
      cancel: cancel,
      parse: (row) => StaffSurveyBallot._parse(invitation, notice, row),
    );
    if (scope != _surveyScope(school)) throw _forbidden;
    return result;
  }

  Future<void> submitReviewedStaffSurvey(
    SchoolMembership school,
    ReviewedStaffSurveyBallot review, {
    required CancelToken cancel,
  }) async {
    if (review._sent) throw _surveyDenied;
    review._sent = true;
    try {
      await _postStaffSurvey(school, review, cancel);
    } on StaffSurveyWriteFailure catch (error) {
      review._uncertain = error.issue == StaffSurveyWriteIssue.unconfirmed;
      rethrow;
    }
  }

  Future<StaffSurveyCheck> checkStaffSurveySubmission(
    SchoolMembership school,
    ReviewedStaffSurveyBallot review, {
    CancelToken? cancel,
  }) async {
    final current = await staffSurveyBallot(
      school,
      review.ballot.invitation,
      cancel: cancel,
    );
    // A true bit is enough after close or a previous successful send. Never
    // request even an idempotent POST merely to identify who sent the ballot.
    if (!review.ballot._sameOpenForm(current)) {
      review._uncertain = false;
    }
    final eligible = review._sent && review._uncertain && !review._retryUsed;
    return StaffSurveyCheck._(
      current.submitted,
      current.open,
      eligible ? StaffSurveyRetry._(review) : null,
    );
  }

  Future<void> retryReviewedStaffSurvey(
    SchoolMembership school,
    StaffSurveyRetry retry, {
    required CancelToken cancel,
  }) {
    final review = retry._review;
    if (!review._uncertain || review._retryUsed) {
      return Future.error(_surveyDenied);
    }
    review._retryUsed = true;
    return _postStaffSurvey(school, review, cancel);
  }

  Future<void> _postStaffSurvey(
    SchoolMembership school,
    ReviewedStaffSurveyBallot review,
    CancelToken cancel,
  ) async {
    final scope = _surveyScope(school);
    final invitation = review.ballot.invitation;
    const signedOut = StaffSurveyWriteFailure(StaffSurveyWriteIssue.signedOut);
    const notSent = StaffSurveyWriteFailure(StaffSurveyWriteIssue.notSent);
    const unknown = StaffSurveyWriteFailure(StaffSurveyWriteIssue.unconfirmed);
    final AccessLease lease;
    try {
      if (scope != invitation._scope || !school.canRespondStaffSurveys) {
        throw _surveyDenied;
      }
      if (cancel.isCancelled) throw signedOut;
      final current = await staffSurveyBallot(
        school,
        invitation,
        cancel: cancel,
      );
      if (!review.ballot._sameOpenForm(current)) throw _surveyStale;
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw signedOut;
    } on DirectoryFailure catch (error) {
      throw switch (error.kind) {
        DirectoryFailureKind.forbidden => _surveyDenied,
        DirectoryFailureKind.signInRequired => signedOut,
        DirectoryFailureKind.invalidResponse => _surveyStale,
        _ => notSent,
      };
    } on StaffSurveyWriteFailure {
      rethrow;
    } catch (_) {
      throw notSent;
    }
    bool current() =>
        !cancel.isCancelled &&
        _session.isCurrent(lease) &&
        scope == _surveyScope(school);
    if (!current()) throw signedOut;
    try {
      final reply = await _dio.post<Object?>(
        '${_staffSurveyPath(school)}/${invitation._key}/responses',
        data: {'operationId': review._operation, 'picks': review.picks},
        cancelToken: cancel,
        options: Options(
          contentType: Headers.jsonContentType,
          followRedirects: false,
          validateStatus: (code) => code == 200 || code == 201,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      if (!current()) throw signedOut;
      final body = reply.data;
      if (body is! Map<String, Object?> ||
          body.length != 1 ||
          body['submitted'] != true) {
        throw unknown;
      }
    } on DioException catch (error) {
      if (!current()) throw signedOut;
      throw switch (error.response?.statusCode) {
        400 || 404 || 409 => _surveyStale,
        401 => signedOut,
        403 => _surveyDenied,
        _ => unknown,
      };
    } on StaffSurveyWriteFailure {
      rethrow;
    } catch (_) {
      if (!current()) throw signedOut;
      throw unknown;
    }
  }
}
