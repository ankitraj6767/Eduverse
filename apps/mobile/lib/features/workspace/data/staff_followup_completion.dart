part of 'school_directory.dart';

enum _StaffFollowupTerminalStage { reviewed, busy, check, finished }

enum _StaffFollowupTerminalChoice {
  complete(StaffFollowupState.completed),
  dismiss(StaffFollowupState.dismissed);

  const _StaffFollowupTerminalChoice(this.state);
  final StaffFollowupState state;
}

final class _ReviewedStaffFollowupTerminal {
  _ReviewedStaffFollowupTerminal(this.record, this._lifetime, this.choice) {
    final pending = WeakReference(this);
    _lifetime.whenCancel.then<void>((_) => pending.target?._finish());
  }

  final StaffFollowupRecord record;
  final CancelToken _lifetime;
  final _StaffFollowupTerminalChoice choice;
  var _stage = _StaffFollowupTerminalStage.reviewed;

  void _finish() => _stage = _StaffFollowupTerminalStage.finished;
}

/// An exact own open row reviewed specifically for completion.
final class ReviewedStaffFollowupCompletion {
  const ReviewedStaffFollowupCompletion._(this._terminal);
  final _ReviewedStaffFollowupTerminal _terminal;
  StaffFollowupRecord get record => _terminal.record;
}

/// An exact own open row reviewed specifically for dismissal, never deletion.
/// There is no public factory that selects a different terminal state.
final class ReviewedStaffFollowupDismissal {
  const ReviewedStaffFollowupDismissal._(this._terminal);
  final _ReviewedStaffFollowupTerminal _terminal;
  StaffFollowupRecord get record => _terminal.record;
}

typedef _StaffFollowupTerminalResult = ({
  bool receiptVerified,
  StaffFollowupRecord record,
});

enum StaffFollowupCompletionIssue implements Exception {
  denied,
  stale,
  notSent,
  checkExactFollowup,
  unconfirmed,
}

enum StaffFollowupCompletionDisposition { markedComplete, observedCurrentState }

final class StaffFollowupCompletionResult {
  const StaffFollowupCompletionResult._(this.disposition, this.record);
  final StaffFollowupCompletionDisposition disposition;
  final StaffFollowupRecord record;
}

enum StaffFollowupDismissalIssue implements Exception {
  denied,
  stale,
  notSent,
  checkExactFollowup,
  unconfirmed,
}

enum StaffFollowupDismissalDisposition { dismissed, observedCurrentState }

final class StaffFollowupDismissalResult {
  const StaffFollowupDismissalResult._(this.disposition, this.record);
  final StaffFollowupDismissalDisposition disposition;
  final StaffFollowupRecord record;
}

Future<T> _asStaffFollowupDismissal<T>(Future<T> Function() action) async {
  try {
    return await action();
  } on StaffFollowupCompletionIssue catch (error) {
    throw switch (error) {
      StaffFollowupCompletionIssue.denied => StaffFollowupDismissalIssue.denied,
      StaffFollowupCompletionIssue.stale => StaffFollowupDismissalIssue.stale,
      StaffFollowupCompletionIssue.notSent =>
        StaffFollowupDismissalIssue.notSent,
      StaffFollowupCompletionIssue.checkExactFollowup =>
        StaffFollowupDismissalIssue.checkExactFollowup,
      StaffFollowupCompletionIssue.unconfirmed =>
        StaffFollowupDismissalIssue.unconfirmed,
    };
  }
}

extension _StaffFollowupTerminalWire on _StaffCategoryWire {
  void _terminalReceipt(String id, _StaffFollowupTerminalChoice choice) {
    final map = _object(
      3,
      (key) => switch (key) {
        'id' || 'state' => _string(),
        'revision' => _revision(),
        _ => throw _invalid,
      },
    );
    _end();
    if (_id(map) != id ||
        map['state'] != choice.state._wire ||
        map['revision'] != choice.state._revision) {
      throw _invalid;
    }
  }
}

extension StaffFollowupCompletionDirectory on SchoolDirectory {
  bool _sameStaffFollowupIdentity(
    StaffFollowupRecord a,
    StaffFollowupRecord b,
  ) =>
      a._key == b._key &&
      a._scope == b._scope &&
      a.kind == b.kind &&
      a.priority == b.priority &&
      a.dueOn == b.dueOn &&
      a.recordedZone == b.recordedZone;

  Future<StaffFollowupRecord> _readStaffFollowupForCompletion(
    SchoolMembership school,
    StaffFollowupRecord exact,
    CancelToken lifetime,
  ) => _readProtectedStaffFollowup(
    school,
    exact._scope,
    lifetime,
    'mine/${exact._key}',
    (wire) => wire._followupExactRecord(exact._scope),
  );

  /// Keeps the existing C / exact GET / C count. Only the OPEN detail that
  /// can authorize a review requires the stricter private response envelope.
  Future<StaffFollowupRecord> readVerifiedOwnStaffFollowupDetail(
    SchoolMembership school,
    StaffFollowupRecord selected, {
    required CancelToken cancel,
  }) async {
    if (selected.state != StaffFollowupState.open) {
      return readOwnStaffFollowup(school, selected, cancel: cancel);
    }
    final scope = selected._scope;
    await _readStaffFollowupCreateWindow(school, scope, cancel);
    final row = await _readStaffFollowupForCompletion(school, selected, cancel);
    if (!_sameStaffFollowupIdentity(row, selected)) throw _invalid;
    await _readStaffFollowupCreateWindow(school, scope, cancel);
    return row;
  }

  Future<ReviewedStaffFollowupCompletion> prepareOwnStaffFollowupCompletion(
    SchoolMembership school,
    StaffFollowupRecord selected, {
    required CancelToken lifetime,
  }) async => ReviewedStaffFollowupCompletion._(
    await _prepareReviewedOwnStaffFollowupTerminal(
      school,
      selected,
      lifetime,
      _StaffFollowupTerminalChoice.complete,
    ),
  );

  /// Preparation itself is read-only. No authority or clock is inferred from
  /// a list row, a device date, or the school's previously recorded zone.
  Future<_ReviewedStaffFollowupTerminal>
  _prepareReviewedOwnStaffFollowupTerminal(
    SchoolMembership school,
    StaffFollowupRecord selected,
    CancelToken lifetime,
    _StaffFollowupTerminalChoice choice,
  ) async {
    if (!_staffFollowupActionCurrent(school, selected._scope, lifetime)) {
      throw StaffFollowupCompletionIssue.denied;
    }
    if (selected.state != StaffFollowupState.open) {
      throw StaffFollowupCompletionIssue.stale;
    }
    final StaffFollowupRecord current;
    try {
      await _readStaffFollowupCreateWindow(school, selected._scope, lifetime);
      current = await _readStaffFollowupForCompletion(
        school,
        selected,
        lifetime,
      );
      if (!_sameStaffFollowupIdentity(current, selected) ||
          current.state != StaffFollowupState.open) {
        throw StaffFollowupCompletionIssue.stale;
      }
      await _readStaffFollowupCreateWindow(school, selected._scope, lifetime);
    } catch (error) {
      if (!_staffFollowupActionCurrent(school, selected._scope, lifetime) ||
          _staffFollowupActionDenied(error)) {
        throw StaffFollowupCompletionIssue.denied;
      }
      if (error == StaffFollowupCompletionIssue.stale) rethrow;
      throw StaffFollowupCompletionIssue.notSent;
    }
    if (!_staffFollowupActionCurrent(school, selected._scope, lifetime)) {
      throw StaffFollowupCompletionIssue.denied;
    }
    return _ReviewedStaffFollowupTerminal(current, lifetime, choice);
  }

  void _claimStaffFollowupTerminal(
    SchoolMembership school,
    _ReviewedStaffFollowupTerminal review,
    _StaffFollowupTerminalStage stage,
  ) {
    final scope = review.record._scope;
    if (!_staffFollowupActionCurrent(school, scope, review._lifetime)) {
      if (scope.$1 == _staffFollowupAuthority && scope.$2 == school.id) {
        review._finish();
      }
      throw StaffFollowupCompletionIssue.denied;
    }
    if (review._stage != stage) throw StaffFollowupCompletionIssue.unconfirmed;
    review._stage = _StaffFollowupTerminalStage.busy;
  }

  Future<StaffFollowupCompletionResult> completeReviewedOwnStaffFollowup(
    SchoolMembership school,
    ReviewedStaffFollowupCompletion review,
  ) async {
    return _completionResult(
      await _sendReviewedOwnStaffFollowupTerminal(school, review._terminal),
    );
  }

  Future<_StaffFollowupTerminalResult> _sendReviewedOwnStaffFollowupTerminal(
    SchoolMembership school,
    _ReviewedStaffFollowupTerminal review,
  ) async {
    _claimStaffFollowupTerminal(
      school,
      review,
      _StaffFollowupTerminalStage.reviewed,
    );
    final selected = review.record;
    final scope = selected._scope;
    final lifetime = review._lifetime;
    bool current() => _staffFollowupActionCurrent(school, scope, lifetime);
    final AccessLease lease;
    try {
      await _readStaffFollowupCreateWindow(school, scope, lifetime);
      final latest = await _readStaffFollowupForCompletion(
        school,
        selected,
        lifetime,
      );
      if (!_sameStaffFollowupIdentity(latest, selected) ||
          latest.state != StaffFollowupState.open) {
        throw StaffFollowupCompletionIssue.stale;
      }
      lease = await _session.access();
    } catch (error) {
      review._finish();
      if (!current() || _staffFollowupActionDenied(error)) {
        throw StaffFollowupCompletionIssue.denied;
      }
      if (error == StaffFollowupCompletionIssue.stale) rethrow;
      throw StaffFollowupCompletionIssue.notSent;
    }
    if (!current() || !_session.isCurrent(lease)) {
      review._finish();
      throw StaffFollowupCompletionIssue.denied;
    }

    try {
      await _withStaffFollowupTransport(lifetime, (request) async {
        void ensureCurrent() {
          if (!current() || !_session.isCurrent(lease) || request.isCancelled) {
            throw _signedOut;
          }
        }

        ensureCurrent();
        final response = await _dio.put<ResponseBody>(
          '${_staffFollowupRoot(school)}/mine/${selected._key}/state',
          data: {
            'expectedRevision': StaffFollowupState.open._revision,
            'state': review.choice.state._wire,
          },
          cancelToken: request,
          options: Options(
            followRedirects: false,
            responseType: ResponseType.stream,
            receiveDataWhenStatusError: false,
            validateStatus: (code) => code == 200,
            contentType: Headers.jsonContentType,
            headers: {
              'Authorization': 'Bearer ${lease.token}',
              'Accept': 'application/json',
              'Cache-Control': 'no-store',
            },
          ),
        );
        ensureCurrent();
        final body = response.data;
        if (body == null || !_staffFollowupPrivateReceipt(response.headers)) {
          throw _invalid;
        }
        final wire = await readBoundedUtf8Body(
          body.stream,
          maxBytes: _staffFollowupActionMaxBytes,
          ensureCurrent: ensureCurrent,
          abort: () => request.cancel(),
        );
        _StaffCategoryWire(wire)._terminalReceipt(selected._key, review.choice);
      });
    } catch (error) {
      if (!current() || _staffFollowupActionDenied(error)) {
        review._finish();
        throw StaffFollowupCompletionIssue.denied;
      }
      // This includes 409: another actor/session may have changed the exact
      // row. There is no mutation retry, only a fresh observation on request.
      review._stage = _StaffFollowupTerminalStage.check;
      throw StaffFollowupCompletionIssue.checkExactFollowup;
    }
    return _verifyStaffFollowupTerminal(school, review, receiptValid: true);
  }

  /// An explicit GET-only recovery, with no attribution to the prior PUT
  /// even if the latest recorded state is now Completed.
  Future<StaffFollowupCompletionResult> checkReviewedOwnStaffFollowupCompletion(
    SchoolMembership school,
    ReviewedStaffFollowupCompletion review,
  ) async {
    return _completionResult(
      await _checkReviewedOwnStaffFollowupTerminal(school, review._terminal),
    );
  }

  StaffFollowupCompletionResult _completionResult(
    _StaffFollowupTerminalResult result,
  ) => StaffFollowupCompletionResult._(
    result.receiptVerified
        ? StaffFollowupCompletionDisposition.markedComplete
        : StaffFollowupCompletionDisposition.observedCurrentState,
    result.record,
  );

  Future<_StaffFollowupTerminalResult> _checkReviewedOwnStaffFollowupTerminal(
    SchoolMembership school,
    _ReviewedStaffFollowupTerminal review,
  ) async {
    _claimStaffFollowupTerminal(
      school,
      review,
      _StaffFollowupTerminalStage.check,
    );
    return _verifyStaffFollowupTerminal(school, review, receiptValid: false);
  }

  Future<_StaffFollowupTerminalResult> _verifyStaffFollowupTerminal(
    SchoolMembership school,
    _ReviewedStaffFollowupTerminal review, {
    required bool receiptValid,
  }) async {
    final selected = review.record;
    final scope = selected._scope;
    final lifetime = review._lifetime;
    bool current() => _staffFollowupActionCurrent(school, scope, lifetime);
    final StaffFollowupRecord observed;
    try {
      observed = await _readStaffFollowupForCompletion(
        school,
        selected,
        lifetime,
      );
      if (!_sameStaffFollowupIdentity(observed, selected)) {
        review._finish();
        throw StaffFollowupCompletionIssue.unconfirmed;
      }
      if (receiptValid && observed.state != review.choice.state) {
        throw _invalid;
      }
      await _readStaffFollowupCreateWindow(school, scope, lifetime);
      if (!current()) throw _forbidden;
    } catch (error) {
      if (!current() || _staffFollowupActionDenied(error)) {
        review._finish();
        throw StaffFollowupCompletionIssue.denied;
      }
      if (error == StaffFollowupCompletionIssue.unconfirmed) rethrow;
      review._stage = _StaffFollowupTerminalStage.check;
      throw StaffFollowupCompletionIssue.checkExactFollowup;
    }
    review._finish();
    return (receiptVerified: receiptValid, record: observed);
  }
}

extension StaffFollowupDismissalDirectory on SchoolDirectory {
  Future<ReviewedStaffFollowupDismissal> prepareOwnStaffFollowupDismissal(
    SchoolMembership school,
    StaffFollowupRecord selected, {
    required CancelToken lifetime,
  }) => _asStaffFollowupDismissal(
    () async => ReviewedStaffFollowupDismissal._(
      await _prepareReviewedOwnStaffFollowupTerminal(
        school,
        selected,
        lifetime,
        _StaffFollowupTerminalChoice.dismiss,
      ),
    ),
  );

  Future<StaffFollowupDismissalResult> dismissReviewedOwnStaffFollowup(
    SchoolMembership school,
    ReviewedStaffFollowupDismissal review,
  ) => _asStaffFollowupDismissal(
    () async => _dismissalResult(
      await _sendReviewedOwnStaffFollowupTerminal(school, review._terminal),
    ),
  );

  /// An ambiguous transition permits only a separately attributed current
  /// read of the same own record. Dismissal can never be retried here.
  Future<StaffFollowupDismissalResult> checkReviewedOwnStaffFollowupDismissal(
    SchoolMembership school,
    ReviewedStaffFollowupDismissal review,
  ) => _asStaffFollowupDismissal(
    () async => _dismissalResult(
      await _checkReviewedOwnStaffFollowupTerminal(school, review._terminal),
    ),
  );

  StaffFollowupDismissalResult _dismissalResult(
    _StaffFollowupTerminalResult result,
  ) => StaffFollowupDismissalResult._(
    result.receiptVerified
        ? StaffFollowupDismissalDisposition.dismissed
        : StaffFollowupDismissalDisposition.observedCurrentState,
    result.record,
  );
}
