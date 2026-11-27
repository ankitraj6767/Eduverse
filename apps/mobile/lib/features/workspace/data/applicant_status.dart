part of 'school_directory.dart';

/// Exact public form address. This is a locator, not applicant ownership.
class ApplicantStatusAddress {
  const ApplicantStatusAddress._(this.slug, this.formKey);
  final SchoolSlug slug;
  final PublicFormKey formKey;

  static ApplicantStatusAddress? tryParse(String rawSlug, String rawFormKey) {
    final slug = SchoolSlug.tryParse(rawSlug);
    final form = PublicFormKey.tryParse(rawFormKey);
    if (slug == null || slug.value != rawSlug || form == null) return null;
    return ApplicantStatusAddress._(slug, form);
  }

  String get publicPreview =>
      '/schools/${slug.value}/admission-forms/${formKey.value}';
}

enum ApplicantStatusOutcome {
  open('Under review'),
  admitted('Approved'),
  rejected('Not approved'),
  withdrawn('Withdrawn');

  const ApplicantStatusOutcome(this.label);
  final String label;

  static ApplicantStatusOutcome _parse(Object? value) => switch (value) {
    'OPEN' => open,
    'ADMITTED' => admitted,
    'REJECTED' => rejected,
    'WITHDRAWN' => withdrawn,
    _ => throw _invalid,
  };
}

class ApplicantStatus {
  const ApplicantStatus._(this.outcome, this.submittedAt);
  final ApplicantStatusOutcome outcome;
  final String submittedAt;
}

extension ApplicantStatusDirectory on SchoolDirectory {
  Future<ApplicantStatus?> verifiedApplicantStatus(
    ApplicantStatusAddress address, {
    CancelToken? cancel,
  }) async {
    final generation = _session.generation;
    final epoch = _session.protectedReadEpoch;
    bool active() =>
        _session.phase == SessionPhase.signedIn &&
        _session.generation == generation &&
        _session.protectedReadEpoch == epoch &&
        !_session.protectedReadsSuspended;
    if (!active()) throw _signedOut;
    final status = await _read<ApplicantStatus?>(
      '/api/v1/public/schools/${address.slug.value}'
      '/admission-forms/${address.formKey.value}/my-application/verified-status',
      cancel: cancel,
      retryUnauthorized: false,
      onNotFound: () => null,
      parse: (raw) {
        if (raw is! Map<String, Object?> || raw.length != 2) throw _invalid;
        final outcome = ApplicantStatusOutcome._parse(raw['outcome']);
        _directoryInstant(raw, 'submittedAt');
        return ApplicantStatus._(outcome, _field(raw, 'submittedAt', 48));
      },
    );
    if (!active()) throw _signedOut;
    if (cancel?.isCancelled ?? false) throw _unavailable;
    return status;
  }
}
