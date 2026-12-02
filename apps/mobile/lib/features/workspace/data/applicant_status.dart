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
      (transport) => _readVerifiedApplicantStatus(
        address,
        scope,
        transport,
        active,
      ),
    );
    if (!active()) throw _signedOut;
    if (cancel?.isCancelled ?? false) throw _unavailable;
    return status;
  }

  Future<ApplicantStatus?> _readVerifiedApplicantStatus(
    ApplicantStatusAddress address,
    _ApplicantStatusScope scope,
    CancelToken transport,
    bool Function() active,
  ) async {
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    } catch (_) {
      throw _unavailable;
    }

    void ensureCurrent() {
      if (!active() || !_session.isCurrent(lease)) {
        if (!transport.isCancelled) transport.cancel();
        throw _signedOut;
      }
      if (transport.isCancelled) throw _unavailable;
    }

    ensureCurrent();
    try {
      final response = await _dio.get<ResponseBody>(
        '${_applicantApplicationPath(address)}/verified-status',
        cancelToken: transport,
        options: Options(
          responseType: ResponseType.stream,
          receiveDataWhenStatusError: false,
          followRedirects: false,
          validateStatus: (status) =>
              status != null && status >= 200 && status < 300,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      ensureCurrent();
      final body = response.data;
      final type = response.headers[Headers.contentTypeHeader];
      final cache = response.headers['cache-control'];
      // The audited native proof requires a bare no-store response directive.
      // Do not interpret commas inside quoted extension/directive values.
      if (response.statusCode != 200 ||
          response.headers.map.keys.any(
            (name) => name.toLowerCase() == 'content-range',
          ) ||
          type == null ||
          type.length != 1 ||
          !RegExp(
            r'^application/json(?:\s*;|$)',
            caseSensitive: false,
          ).hasMatch(type.single) ||
          cache == null ||
          cache.any((value) => value.contains('"')) ||
          !cache
              .expand((value) => value.split(','))
              .any((value) => value.trim().toLowerCase() == 'no-store') ||
          body == null) {
        transport.cancel();
        throw _invalid;
      }
      final raw = await readBoundedUtf8Body(
        body.stream,
        maxBytes: verifiedApplicantStatusMaxBytes,
        ensureCurrent: ensureCurrent,
        abort: () {
          if (!transport.isCancelled) transport.cancel();
        },
      );
      ensureCurrent();
      final proof = decodeVerifiedApplicantStatus(raw);
      final outcome = ApplicantStatusOutcome._parse(proof.outcome);
      final fields = {'submittedAt': proof.submittedAt};
      _directoryInstant(fields, 'submittedAt');
      return ApplicantStatus._(
        scope,
        outcome,
        _field(fields, 'submittedAt', 48),
      );
    } on DioException catch (error) {
      ensureCurrent();
      return switch (error.response?.statusCode) {
        404 => null,
        401 => throw _signedOut,
        403 => throw _forbidden,
        _ => throw _unavailable,
      };
    } on FormatException {
      throw _invalid;
    }
  }
}
