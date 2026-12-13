part of 'school_directory.dart';

enum StaffLibraryReturnOutcome {
  notSent,
  denied,
  uncertain,
  confirmed,
  observed,
}

final class StaffLibraryReturnResult {
  const StaffLibraryReturnResult._(this.outcome, [this.loan]);
  final StaffLibraryReturnOutcome outcome;
  final StaffCirculationLoan? loan;
}

/// The exact private loan confirmed in the physical review. This handle is
/// single-use for mutation; after uncertainty it can only read this loan.
final class StaffLibraryReturnReview {
  StaffLibraryReturnReview._(this.loan);
  final StaffCirculationLoan loan;
  bool _started = false;
  bool _mayHaveSent = false;
  bool _mayCheck = false;
  bool get mayHaveSent => _mayHaveSent;
  StaffLibraryReturnFence get fence =>
      StaffLibraryReturnFence._(loan._scope, loan._identity.$1);
}

/// Ephemeral no-replay marker for a single exact loan in this visit.
final class StaffLibraryReturnFence {
  const StaffLibraryReturnFence._(this._scope, this._id);
  final _StaffCirculationScope _scope;
  final String _id;

  bool matches(StaffCirculationLoan loan) =>
      _scope == loan._scope && _id == loan._identity.$1;
}

bool _staffReturnPrivateJson(Headers headers) {
  Iterable<String> values(String name) => headers.map.entries
      .where((entry) => entry.key.toLowerCase() == name)
      .expand((entry) => entry.value);
  final media = values('content-type').toList(growable: false);
  final directives = values('cache-control')
      .expand((value) => value.split(','))
      .map((value) => value.trim().toLowerCase())
      .toList(growable: false);
  return media.length == 1 &&
      media.single.split(';').first.trim().toLowerCase() ==
          Headers.jsonContentType &&
      !headers.map.keys.any((key) => key.toLowerCase() == 'content-range') &&
      directives.contains('no-store') &&
      directives.every(
        const {
          'private',
          'no-store',
          'no-cache',
          'max-age=0',
          'must-revalidate',
        }.contains,
      );
}

bool _sameStaffLibraryReturnLoan(
  StaffCirculationLoan expected,
  StaffCirculationLoan actual,
) =>
    expected._scope == actual._scope &&
    expected._identity == actual._identity &&
    expected.accessionCode == actual.accessionCode &&
    expected.issuedOn == actual.issuedOn &&
    expected.dueOn == actual.dueOn;

bool _staffLibraryReturnDenied(DirectoryFailure error) =>
    error.kind == DirectoryFailureKind.forbidden ||
    error.kind == DirectoryFailureKind.signInRequired;

Future<T> _withStaffLibraryReturnTransport<T>(
  CancelToken lifetime,
  Future<T> Function(CancelToken) run,
) async {
  if (lifetime.isCancelled) throw _unavailable;
  final cancel = CancelToken();
  CancelToken? forward = cancel;
  unawaited(lifetime.whenCancel.then((_) => forward?.cancel()));
  try {
    return await run(cancel);
  } finally {
    forward = null;
  }
}

extension StaffLibraryReturnDirectory on SchoolDirectory {
  Future<StaffCirculationLoan> _strictStaffLibraryReturnRead(
    SchoolMembership school,
    StaffCirculationLoan selected,
    CancelToken lifetime,
  ) => _withStaffLibraryReturnTransport(lifetime, (cancel) async {
    final scope = _staffCirculationScope(school);
    if (selected._scope != scope || !school.canManageStaffCirculation) {
      throw _forbidden;
    }
    await _proveStaffCirculation(
      school,
      scope,
      cancel,
      requireReturnAuthority: true,
    );
    final next = await _readStaffCirculationWire(
      '${_staffCirculationRoot(school)}/loans/${selected._identity.$1}',
      school,
      scope,
      _StaffCirculationWire.detail,
      cancel: cancel,
      exactPrivateEnvelope: true,
      parse: (wire) => StaffCirculationLoan._parse(scope, wire),
    );
    if (!_sameStaffLibraryReturnLoan(selected, next) ||
        (selected.returnedOn != null &&
            selected.returnedOn != next.returnedOn)) {
      throw _invalid;
    }
    await _proveStaffCirculation(
      school,
      scope,
      cancel,
      requireReturnAuthority: true,
    );
    if (lifetime.isCancelled) throw _unavailable;
    return next;
  });

  /// A deliberate review refresh; no state is changed.
  Future<StaffLibraryReturnReview> reviewPhysicalLibraryReturn(
    SchoolMembership school,
    StaffCirculationLoan selected, {
    required CancelToken cancel,
  }) async => StaffLibraryReturnReview._(
    await _strictStaffLibraryReturnRead(school, selected, cancel),
  );

  /// One bodyless PUT only after an explicit physical confirmation. A lost or
  /// unusable receipt can never lead to a second PUT from this review.
  Future<StaffLibraryReturnResult> recordReviewedPhysicalLibraryReturn(
    SchoolMembership school,
    StaffLibraryReturnReview review, {
    required CancelToken cancel,
    void Function(StaffLibraryReturnFence)? onDispatch,
  }) async {
    const notSent = StaffLibraryReturnResult._(
      StaffLibraryReturnOutcome.notSent,
    );
    const denied = StaffLibraryReturnResult._(StaffLibraryReturnOutcome.denied);
    const uncertain = StaffLibraryReturnResult._(
      StaffLibraryReturnOutcome.uncertain,
    );
    final scope = _staffCirculationScope(school);
    if (review._started || cancel.isCancelled) return denied;
    if (review.loan._scope != scope || !school.canManageStaffCirculation) {
      return denied;
    }
    review._started = true;
    try {
      final fresh = await _strictStaffLibraryReturnRead(
        school,
        review.loan,
        cancel,
      );
      if (fresh.returnedOn != null) {
        return StaffLibraryReturnResult._(
          StaffLibraryReturnOutcome.observed,
          fresh,
        );
      }
      final receipt = await _withStaffLibraryReturnTransport(
        cancel,
        (request) => _readStaffCirculationWire(
          '${_staffCirculationRoot(school)}/loans/${fresh._identity.$1}/return',
          school,
          scope,
          _StaffCirculationWire.detail,
          cancel: request,
          exactPrivateEnvelope: true,
          beforeReturnSend: () {
            if (cancel.isCancelled ||
                !_currentStaffCirculation(school, scope, request)) {
              throw _forbidden;
            }
            review._mayHaveSent = true;
            onDispatch?.call(review.fence);
          },
          parse: (wire) => StaffCirculationLoan._parse(scope, wire),
        ),
      );
      if (!_sameStaffLibraryReturnLoan(fresh, receipt) ||
          receipt.returnedOn == null) {
        throw _invalid;
      }
      final verified = await _strictStaffLibraryReturnRead(
        school,
        receipt,
        cancel,
      );
      return StaffLibraryReturnResult._(
        StaffLibraryReturnOutcome.confirmed,
        verified,
      );
    } on DirectoryFailure catch (error) {
      if (cancel.isCancelled || _staffLibraryReturnDenied(error)) return denied;
      if (!review._mayHaveSent) return notSent;
      review._mayCheck = true;
      return uncertain;
    }
  }

  /// Explicit read-only observation after uncertainty, with no causality claim.
  Future<StaffLibraryReturnResult> checkReviewedPhysicalLibraryReturn(
    SchoolMembership school,
    StaffLibraryReturnReview review, {
    required CancelToken cancel,
  }) async {
    const denied = StaffLibraryReturnResult._(StaffLibraryReturnOutcome.denied);
    const uncertain = StaffLibraryReturnResult._(
      StaffLibraryReturnOutcome.uncertain,
    );
    if (!review._mayCheck || cancel.isCancelled) return denied;
    try {
      final current = await _strictStaffLibraryReturnRead(
        school,
        review.loan,
        cancel,
      );
      if (current.returnedOn != null) review._mayCheck = false;
      return StaffLibraryReturnResult._(
        StaffLibraryReturnOutcome.observed,
        current,
      );
    } on DirectoryFailure catch (error) {
      if (cancel.isCancelled || _staffLibraryReturnDenied(error)) {
        review._mayCheck = false;
        return denied;
      }
      return uncertain;
    }
  }
}
