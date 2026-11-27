part of 'school_directory.dart';

const applicantDraftLifetime = Duration(minutes: 4);
const _maxAttemptedApplicantForms = 16;
const _maxApplicantReceiptBytes = 2048;

final class ApplicantSubmissionAccess {
  ApplicantSubmissionAccess._(this._scope, this.form);

  final _ApplicantStatusScope _scope;
  final PublicAdmissionForm form;
  final _elapsed = Stopwatch()..start();

  Duration get remaining => applicantDraftLifetime - _elapsed.elapsed;
}

final class ReviewedApplicantSubmission {
  ReviewedApplicantSubmission._(this._access, this.applicantName, this.answers);

  final ApplicantSubmissionAccess _access;
  final String applicantName;
  final Map<String, String> answers;
  bool _consumed = false;
}

enum ApplicantSubmissionIssue { notSent, unconfirmed }

final class ApplicantSubmissionFailure implements Exception {
  const ApplicantSubmissionFailure(this.issue);

  final ApplicantSubmissionIssue issue;
}

const _applicantSubmissionNotSent = ApplicantSubmissionFailure(
  ApplicantSubmissionIssue.notSent,
);
const _applicantSubmissionUnconfirmed = ApplicantSubmissionFailure(
  ApplicantSubmissionIssue.unconfirmed,
);

extension ApplicantSubmissionDirectory on SchoolDirectory {
  (SchoolSlug, PublicFormKey) _attemptedForm(ApplicantStatusAddress address) =>
      (address.slug, address.formKey);

  bool _canAttempt(ApplicantStatusAddress address) =>
      _attemptedApplicantForms.length < _maxAttemptedApplicantForms &&
      !_attemptedApplicantForms.contains(_attemptedForm(address));

  bool _currentApplicantApplication(
    ApplicantStatusAddress address,
    _ApplicantStatusScope scope,
    CancelToken cancel,
  ) =>
      !cancel.isCancelled &&
      !_session.protectedReadsSuspended &&
      _session.phase == SessionPhase.signedIn &&
      scope == _applicantStatusScope(address);

  Future<PublicAdmissionForm> _publishedApplication(
    ApplicantStatusAddress address,
    _ApplicantStatusScope scope,
    CancelToken cancel,
  ) async {
    if (!_currentApplicantApplication(address, scope, cancel) ||
        !_canAttempt(address)) {
      throw _applicantSubmissionNotSent;
    }
    // The existing verified-status service verifies server-side email
    // authority before finding a receipt. Null is only absence at this read.
    if (await verifiedApplicantStatus(address, cancel: cancel) != null ||
        !_currentApplicantApplication(address, scope, cancel) ||
        !_canAttempt(address)) {
      throw _applicantSubmissionNotSent;
    }
    // Fetch the currently published exact form, without the account token.
    final form = await DioPublicAdmissionFormsRepository(
      _dio,
    ).detail(address.slug, address.formKey, cancelToken: cancel);
    if (!_currentApplicantApplication(address, scope, cancel) ||
        !_canAttempt(address)) {
      throw _applicantSubmissionNotSent;
    }
    return form;
  }

  Future<ApplicantSubmissionAccess> openApplicantSubmission(
    ApplicantStatusAddress address, {
    required CancelToken cancel,
  }) async {
    final scope = _applicantStatusScope(address);
    try {
      final form = await _publishedApplication(address, scope, cancel);
      return ApplicantSubmissionAccess._(scope, form);
    } catch (_) {
      throw _applicantSubmissionNotSent;
    }
  }

  ReviewedApplicantSubmission? reviewApplicantSubmission(
    ApplicantStatusAddress address,
    ApplicantSubmissionAccess access, {
    required String applicantName,
    required Map<String, String> answers,
  }) {
    final name = applicantName.trim();
    if (access._scope != _applicantStatusScope(address) ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        access.remaining <= Duration.zero ||
        !_canAttempt(address) ||
        name.isEmpty ||
        name.length > 160 ||
        _curriculumControls.hasMatch(name) ||
        answers.length > 8) {
      return null;
    }
    final accepted = <String, String>{};
    for (final question in access.form.questions) {
      final selected = answers[question.key];
      if (selected == null) {
        if (question.required) return null;
      } else {
        if (!question.options.contains(selected)) return null;
        accepted[question.key] = selected;
      }
    }
    if (accepted.length != answers.length) return null;
    return ReviewedApplicantSubmission._(
      access,
      name,
      Map.unmodifiable(accepted),
    );
  }

  Future<void> confirmApplicantSubmission(
    ApplicantStatusAddress address,
    ReviewedApplicantSubmission reviewed, {
    required CancelToken cancel,
  }) async {
    final access = reviewed._access;
    final scope = access._scope;
    if (reviewed._consumed ||
        !_currentApplicantApplication(address, scope, cancel) ||
        access.remaining <= Duration.zero ||
        !_canAttempt(address)) {
      throw _applicantSubmissionNotSent;
    }
    reviewed._consumed = true;
    final AccessLease lease;
    try {
      final form = await _publishedApplication(address, scope, cancel);
      if (!_sameApplicantForm(form, access.form)) {
        throw _applicantSubmissionNotSent;
      }
      lease = await _session.access();
    } catch (_) {
      throw _applicantSubmissionNotSent;
    }
    bool current() =>
        _currentApplicantApplication(address, scope, cancel) &&
        _session.isCurrent(lease) &&
        access.remaining > Duration.zero;
    if (!current() || !_canAttempt(address)) throw _applicantSubmissionNotSent;

    // Only the opaque public address remains. No account ID or drafted
    // content is held by the runtime. A second route/tap cannot send again
    // while the runtime survives, even after lock, handoff, or HTTP error.
    // Capacity fails closed, never evicts an unresolved address.
    _attemptedApplicantForms.add(_attemptedForm(address));
    final path =
        '/api/v1/public/schools/${address.slug.value}'
        '/admission-forms/${address.formKey.value}/applications';
    try {
      final response = await _dio.post<ResponseBody>(
        path,
        data: {
          'applicantName': reviewed.applicantName,
          'answers': reviewed.answers,
        },
        cancelToken: cancel,
        options: Options(
          responseType: ResponseType.stream,
          contentType: Headers.jsonContentType,
          followRedirects: false,
          receiveDataWhenStatusError: false,
          validateStatus: (status) => status == 200,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      final body = response.data;
      if (body == null) throw _applicantSubmissionUnconfirmed;
      // A first save and server replay use the same successful response.
      // Consume but do not decode, surface, store or distinguish either body.
      var count = 0;
      await for (final chunk in body.stream) {
        if (!current() || chunk.length > _maxApplicantReceiptBytes - count) {
          if (!cancel.isCancelled) cancel.cancel();
          throw _applicantSubmissionUnconfirmed;
        }
        count += chunk.length;
      }
      if (!current() || count == 0) throw _applicantSubmissionUnconfirmed;
    } catch (_) {
      // After invoking the POST no transport error is permission to replay.
      throw _applicantSubmissionUnconfirmed;
    }
  }
}

bool _sameApplicantForm(PublicAdmissionForm first, PublicAdmissionForm second) {
  if (first.title != second.title ||
      first.guidance != second.guidance ||
      first.questions.length != second.questions.length) {
    return false;
  }
  for (var i = 0; i < first.questions.length; i++) {
    final a = first.questions[i];
    final b = second.questions[i];
    if (a.key != b.key ||
        a.label != b.label ||
        a.required != b.required ||
        a.options.length != b.options.length) {
      return false;
    }
    for (var option = 0; option < a.options.length; option++) {
      if (a.options[option] != b.options[option]) return false;
    }
  }
  return true;
}
