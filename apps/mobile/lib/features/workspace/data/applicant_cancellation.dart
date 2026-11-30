part of 'school_directory.dart';

const _maxApplicantExpectedRevision = 9007199254740990;

class ReviewedApplicantCancellation {
  ReviewedApplicantCancellation._(this._provedOpen, this._revision);
  final ApplicantStatus _provedOpen;
  final int _revision;
  bool _consumed = false;
}

enum ApplicantCancellationIssue {
  unavailable,
  signInRequired,
  stale,
  notSent,
  unconfirmed,
}

class ApplicantCancellationFailure implements Exception {
  const ApplicantCancellationFailure(this.issue, {this.beforeSubmit = false});
  final ApplicantCancellationIssue issue;

  /// Confirmation stopped before invoking the cancellation PUT.
  final bool beforeSubmit;
}

const _applicantCancelUnavailable = ApplicantCancellationFailure(
  ApplicantCancellationIssue.unavailable,
);
const _applicantCancelSignIn = ApplicantCancellationFailure(
  ApplicantCancellationIssue.signInRequired,
);
const _applicantCancelStale = ApplicantCancellationFailure(
  ApplicantCancellationIssue.stale,
);
const _applicantCancelNotSent = ApplicantCancellationFailure(
  ApplicantCancellationIssue.notSent,
);
const _applicantCancelUnconfirmed = ApplicantCancellationFailure(
  ApplicantCancellationIssue.unconfirmed,
);

extension ApplicantCancellationDirectory on SchoolDirectory {
  String _applicantCancellationPath(ApplicantStatusAddress address) =>
      '${_applicantApplicationPath(address)}/cancellation';

  Future<ReviewedApplicantCancellation> reviewApplicantCancellation(
    ApplicantStatusAddress address,
    ApplicantStatus opened, {
    required CancelToken cancel,
  }) async {
    _checkApplicantOwnerScope(address, opened, cancel);
    try {
      final current = await verifiedApplicantStatus(address, cancel: cancel);
      if (current == null ||
          current.outcome != ApplicantStatusOutcome.open ||
          current.submittedAt != opened.submittedAt) {
        throw _applicantCancelStale;
      }
      final revision = await _read<int>(
        _applicantCancellationPath(address),
        cancel: cancel,
        retryUnauthorized: false,
        parse: (raw) {
          if (raw is! Map<String, Object?> ||
              raw.length != 3 ||
              raw['canCancel'] is! bool) {
            throw _invalid;
          }
          final revision = raw['revision'];
          final outcome = ApplicantStatusOutcome._parse(raw['outcome']);
          if (revision is! int ||
              revision < 0 ||
              revision > 9007199254740991 ||
              (raw['canCancel'] == true &&
                  (outcome != ApplicantStatusOutcome.open ||
                      revision > _maxApplicantExpectedRevision))) {
            throw _invalid;
          }
          if (outcome != ApplicantStatusOutcome.open) {
            throw _applicantCancelStale;
          }
          if (raw['canCancel'] != true) throw _applicantCancelUnavailable;
          return revision;
        },
      );
      _checkApplicantOwnerScope(address, current, cancel);
      return ReviewedApplicantCancellation._(current, revision);
    } on DirectoryFailure catch (failure) {
      throw switch (failure.kind) {
        DirectoryFailureKind.forbidden => _applicantCancelUnavailable,
        DirectoryFailureKind.signInRequired => _applicantCancelSignIn,
        _ => _applicantCancelNotSent,
      };
    } on ApplicantCancellationFailure {
      rethrow;
    } catch (_) {
      throw _applicantCancelNotSent;
    }
  }

  void _checkApplicantOwnerScope(
    ApplicantStatusAddress address,
    ApplicantStatus opened,
    CancelToken cancel,
  ) {
    if (_session.protectedReadsSuspended ||
        _session.phase != SessionPhase.signedIn ||
        opened._scope.account != _session.generation ||
        opened._scope.epoch != _session.protectedReadEpoch) {
      throw _applicantCancelSignIn;
    }
    if (cancel.isCancelled) throw _applicantCancelNotSent;
    if (opened.outcome != ApplicantStatusOutcome.open ||
        opened._scope != _applicantStatusScope(address)) {
      throw _applicantCancelUnavailable;
    }
  }

  Future<void> confirmApplicantCancellation(
    ApplicantStatusAddress address,
    ReviewedApplicantCancellation reviewed, {
    required CancelToken cancel,
  }) async {
    if (reviewed._consumed) throw _applicantCancelStale;
    // A reviewed request is strictly single-use, even across concurrent taps
    // or an uncertain response. A fresh check/review is always required.
    reviewed._consumed = true;
    final AccessLease lease;
    try {
      final current = await reviewApplicantCancellation(
        address,
        reviewed._provedOpen,
        cancel: cancel,
      );
      if (current._revision != reviewed._revision) throw _applicantCancelStale;
      try {
        lease = await _session.access();
      } on NoWorkspaceSession {
        throw _applicantCancelSignIn;
      } catch (_) {
        throw _applicantCancelNotSent;
      }
      _checkApplicantOwnerScope(address, reviewed._provedOpen, cancel);
      if (!_session.isCurrent(lease)) throw _applicantCancelSignIn;
    } on ApplicantCancellationFailure catch (failure) {
      throw ApplicantCancellationFailure(failure.issue, beforeSubmit: true);
    }
    bool stillCurrent() =>
        !cancel.isCancelled &&
        _session.isCurrent(lease) &&
        reviewed._provedOpen._scope == _applicantStatusScope(address);

    try {
      final response = await _dio.put<Object?>(
        _applicantCancellationPath(address),
        data: {'expectedRevision': reviewed._revision},
        cancelToken: cancel,
        options: Options(
          followRedirects: false,
          contentType: Headers.jsonContentType,
          validateStatus: (status) => status == 200,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      if (!stillCurrent()) throw _applicantCancelUnconfirmed;
      final raw = response.data;
      if (raw is! Map<String, Object?> ||
          raw.length != 2 ||
          raw['outcome'] != 'WITHDRAWN' ||
          raw['revision'] is! int ||
          raw['revision'] != reviewed._revision + 1) {
        throw _applicantCancelUnconfirmed;
      }
    } on DioException catch (failure) {
      if (!stillCurrent()) throw _applicantCancelUnconfirmed;
      throw switch (failure.response?.statusCode) {
        409 => _applicantCancelStale,
        400 => _applicantCancelNotSent,
        401 => _applicantCancelSignIn,
        403 || 404 => _applicantCancelUnavailable,
        _ => _applicantCancelUnconfirmed,
      };
    } on ApplicantCancellationFailure {
      rethrow;
    } catch (_) {
      throw _applicantCancelUnconfirmed;
    }
  }
}
