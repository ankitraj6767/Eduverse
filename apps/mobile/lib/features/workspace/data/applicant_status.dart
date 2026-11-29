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

typedef _ApplicantStatusScope = ({
  Object authority,
  SchoolSlug slug,
  PublicFormKey form,
  int account,
  int epoch,
});

class ApplicantStatus {
  const ApplicantStatus._(this._scope, this.outcome, this.submittedAt);
  final _ApplicantStatusScope _scope;
  final ApplicantStatusOutcome outcome;
  final String submittedAt;
}

extension ApplicantStatusDirectory on SchoolDirectory {
  _ApplicantStatusScope _applicantStatusScope(ApplicantStatusAddress address) =>
      (
        authority: _applicantStatusAuthority,
        slug: address.slug,
        form: address.formKey,
        account: _session.generation,
        epoch: _session.protectedReadEpoch,
      );

  String _applicantApplicationPath(ApplicantStatusAddress address) =>
      '/api/v1/public/schools/${address.slug.value}'
      '/admission-forms/${address.formKey.value}/my-application';
  Future<ApplicantStatus?> verifiedApplicantStatus(
    ApplicantStatusAddress address, {
    CancelToken? cancel,
  }) async {
    final scope = _applicantStatusScope(address);
    bool active() =>
        _session.phase == SessionPhase.signedIn &&
        scope == _applicantStatusScope(address) &&
        !_session.protectedReadsSuspended;
    if (!active()) throw _signedOut;
    if (cancel?.isCancelled ?? false) throw _unavailable;

    final status = await withApplicantStatusTransport(
      cancel,
      (transport) => _read<ApplicantStatus?>(
        '${_applicantApplicationPath(address)}/verified-status',
        cancel: transport,
        retryUnauthorized: false,
        onNotFound: () => null,
        rawJsonByteLimit: verifiedApplicantStatusMaxBytes,
        parse: (raw) {
          final proof = decodeVerifiedApplicantStatus(raw);
          final outcome = ApplicantStatusOutcome._parse(proof.outcome);
          final fields = {'submittedAt': proof.submittedAt};
          _directoryInstant(fields, 'submittedAt');
          return ApplicantStatus._(
            scope,
            outcome,
            _field(fields, 'submittedAt', 48),
          );
        },
      ),
    );
    if (!active()) throw _signedOut;
    if (cancel?.isCancelled ?? false) throw _unavailable;
    return status;
  }
}
