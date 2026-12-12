part of 'workspace_screen.dart';

class _AssetOutOfServiceConfirm extends StatefulWidget {
  const _AssetOutOfServiceConfirm({
    required this.school,
    required this.runtime,
    required this.review,
    required this.rememberAttempt,
    required this.leave,
    super.key,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final AssetOutOfServiceReview review;
  final ValueChanged<AssetOutOfServiceFence> rememberAttempt;
  final VoidCallback leave;

  @override
  State<_AssetOutOfServiceConfirm> createState() =>
      _AssetOutOfServiceConfirmState();
}

class _AssetOutOfServiceConfirmState extends State<_AssetOutOfServiceConfirm> {
  final CancelToken _lifetime = CancelToken();
  late final _runtime = widget.runtime;
  late final _school = widget.school;
  late final _session = _runtime.session;
  late final _account = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  late final _review = widget.review;
  bool _busy = false;
  bool _sentToController = false;
  bool _leaveWarning = false;
  AssetOutOfServiceResult? _result;

  bool get _current =>
      mounted &&
      identical(widget.review, _review) &&
      identical(widget.runtime, _runtime) &&
      identical(widget.school, _school) &&
      !_lifetime.isCancelled &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _account &&
      _session.protectedReadEpoch == _epoch;

  @override
  void dispose() {
    _lifetime.cancel();
    super.dispose();
  }

  bool _warnBeforeLeaving() {
    if (!_sentToController ||
        _result?.outcome == AssetOutOfServiceOutcome.recorded ||
        (!_busy && !_review.mayHaveSent)) {
      return false;
    }
    setState(() => _leaveWarning = true);
    return true;
  }

  Future<void> _submit({required bool check}) async {
    if (!_current || _busy) return;
    if (check) {
      if (!_review.canCheckRecordedEvent) return;
    } else {
      if (_sentToController) return;
      // Fence before any async work, so leaving cannot start another review
      // for this same asset while a submission could still be settling.
      widget.rememberAttempt(_review.fence);
    }
    setState(() {
      _sentToController = true;
      _busy = true;
    });
    final directory = _runtime.directory;
    final result = check
        ? await directory.checkRecordedAssetOutOfService(
            _school,
            _review,
            cancel: _lifetime,
          )
        : await directory.recordAssetOutOfService(
            _school,
            _review,
            cancel: _lifetime,
          );
    if (!_current) return;
    setState(() {
      _busy = false;
      _result = result;
      if (result.outcome == AssetOutOfServiceOutcome.recorded ||
          !_review.mayHaveSent) {
        _leaveWarning = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final result = _result;
    if (_leaveWarning) {
      return _Notice(
        'Leave this asset review?',
        'The change may already have been recorded. Leaving does not undo or resend it.',
        actions: [
          ('Stay here', () => setState(() => _leaveWarning = false)),
          (
            'Leave review',
            () {
              if (_current && _leaveWarning) widget.leave();
            },
          ),
        ],
      );
    }
    if (_busy) return const _Busy();
    if (result != null) return _outcome(context, result);

    final asset = _review.asset;
    return _List(
      count: 4,
      item: (_, index) => switch (index) {
        0 => _Heading('Review taking this asset out of service', asset.label),
        1 => Text('Asset tag: ${asset.tag}'),
        2 => const Text(
          'Record this exact asset as out of service. This does not schedule a repair or retire the asset.',
        ),
        _ => Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton(
            onPressed: _sentToController ? null : () => _submit(check: false),
            child: const Text('Confirm out of service'),
          ),
        ),
      },
    );
  }

  Widget _outcome(BuildContext context, AssetOutOfServiceResult result) {
    final day = result.schoolDay;
    return switch (result.outcome) {
      AssetOutOfServiceOutcome.recorded when day != null => _Notice(
        'Out-of-service change recorded',
        'The school recorded this change on ${MaterialLocalizations.of(context).formatFullDate(day)}. This does not establish the asset’s current state.',
        actions: [('Back to asset details', widget.leave)],
      ),
      AssetOutOfServiceOutcome.notSent => _Notice(
        'No change was sent',
        'The exact asset or your current access could not be verified.',
        actions: [('Back to asset details', widget.leave)],
      ),
      AssetOutOfServiceOutcome.denied => _Notice(
        'Access could not be verified',
        _review.mayHaveSent
            ? 'The change may already have been recorded. No record is shown here.'
            : 'No change was sent.',
        actions: [('Back to asset details', widget.leave)],
      ),
      _ => _Notice(
        'Could not confirm the out-of-service change',
        'It may already have been recorded. Do not submit it again from this review.',
        actions: [
          if (_review.canCheckRecordedEvent)
            ('Check recorded change', () => _submit(check: true)),
          ('Back to asset details', widget.leave),
        ],
      ),
    };
  }
}
