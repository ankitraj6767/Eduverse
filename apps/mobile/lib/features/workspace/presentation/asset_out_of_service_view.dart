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
  bool _acknowledgedInventoryOnly = false;
  bool get _isSettled =>
      _result?.outcome == AssetOutOfServiceOutcome.recorded ||
      _result?.outcome == AssetOutOfServiceOutcome.observed;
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
    if (!_sentToController || _isSettled || (!_busy && !_review.mayHaveSent)) {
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
      if (_sentToController ||
          ((_review.restoresAvailability || _review.retiresAsset) &&
              !_acknowledgedInventoryOnly)) {
        return;
      }
      // Fence before any async work, so leaving cannot start another review
      // for this same asset while a submission could still be settling.
      widget.rememberAttempt(_review.fence);
    }
    setState(() {
      _sentToController = true;
      _busy = true;
    });
    final directory = _runtime.directory;
    final restore = _review.restoresAvailability;
    final retire = _review.retiresAsset;
    final result = await (switch ((retire, restore, check)) {
      (true, _, false) => directory.recordAssetRetirement(
        _school,
        _review,
        cancel: _lifetime,
      ),
      (true, _, true) => directory.checkRecordedAssetRetirement(
        _school,
        _review,
        cancel: _lifetime,
      ),
      (false, false, false) => directory.recordAssetOutOfService(
        _school,
        _review,
        cancel: _lifetime,
      ),
      (false, false, true) => directory.checkRecordedAssetOutOfService(
        _school,
        _review,
        cancel: _lifetime,
      ),
      (false, true, false) => directory.recordAssetReturnToService(
        _school,
        _review,
        cancel: _lifetime,
      ),
      (false, true, true) => directory.checkRecordedAssetReturnToService(
        _school,
        _review,
        cancel: _lifetime,
      ),
    });
    if (!_current) return;
    setState(() {
      _busy = false;
      _result = result;
      if (_isSettled || !_review.mayHaveSent) {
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
    final restore = _review.restoresAvailability;
    final retire = _review.retiresAsset;
    final requiresAcknowledgement = restore || retire;
    return _List(
      count: requiresAcknowledgement ? 5 : 4,
      item: (_, index) => switch (index) {
        0 => _Heading(
          retire
              ? 'Review permanent retirement'
              : restore
              ? 'Review restoring availability'
              : 'Review taking this asset out of service',
          asset.label,
        ),
        1 => Text('Asset tag: ${asset.tag}'),
        2 => Text(
          retire
              ? 'Permanently retire this exact out-of-service asset in the school register. This does not delete or physically dispose of it.'
              : restore
              ? 'Record this exact asset as available in the school register. This does not certify safety, confirm repair, or close a maintenance request.'
              : 'Record this exact asset as out of service. This does not schedule a repair or retire the asset.',
        ),
        3 when requiresAcknowledgement => CheckboxListTile(
          value: _acknowledgedInventoryOnly,
          title: Text(
            retire
                ? 'I understand this register retirement is permanent and does not physically dispose of the asset'
                : 'I understand that only the inventory status will change',
          ),
          onChanged: (value) =>
              setState(() => _acknowledgedInventoryOnly = value == true),
        ),
        _ => Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton(
            onPressed:
                _sentToController ||
                    (requiresAcknowledgement && !_acknowledgedInventoryOnly)
                ? null
                : () => _submit(check: false),
            child: Text(
              retire
                  ? 'Confirm permanent retirement'
                  : restore
                  ? 'Confirm available in register'
                  : 'Confirm out of service',
            ),
          ),
        ),
      },
    );
  }

  Widget _outcome(BuildContext context, AssetOutOfServiceResult result) {
    final day = result.schoolDay;
    final restore = _review.restoresAvailability;
    final retire = _review.retiresAsset;
    return switch (result.outcome) {
      AssetOutOfServiceOutcome.recorded when day != null => _Notice(
        retire
            ? 'Register retirement recorded'
            : restore
            ? 'Availability change recorded'
            : 'Out-of-service change recorded',
        'The school recorded this change on ${MaterialLocalizations.of(context).formatFullDate(day)}. This does not establish the asset’s current state${restore ? ' or physical condition' : ''}.',
        actions: [('Back to asset details', widget.leave)],
      ),
      AssetOutOfServiceOutcome.observed when day != null => _Notice(
        retire
            ? 'A recorded retirement was found'
            : 'A recorded availability change was found',
        'The same asset’s history shows this change on ${MaterialLocalizations.of(context).formatFullDate(day)}. It does not confirm which request recorded it, the asset’s current status, or its physical condition.',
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
        retire
            ? 'Could not confirm retirement'
            : restore
            ? 'Could not confirm the availability change'
            : 'Could not confirm the out-of-service change',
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
