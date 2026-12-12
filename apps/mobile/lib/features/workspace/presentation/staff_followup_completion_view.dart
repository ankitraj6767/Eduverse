part of 'workspace_screen.dart';

enum _FollowupTerminalIntent {
  complete(
    'Review marking complete',
    'Mark complete in list',
    'Marked complete in your list',
    'Marking this complete changes your list; it does not verify that the work was done.',
    'This is a list status, not a record of completed physical work.',
  ),
  dismiss(
    'Review dismissal',
    'Dismiss in list',
    'Dismissed in your list',
    'Dismissal keeps the follow-up in your history and does not mark it complete.',
    'This follow-up stays in your history. It was not deleted or marked complete.',
  );

  const _FollowupTerminalIntent(
    this.reviewLabel,
    this.confirmLabel,
    this.successLabel,
    this.reviewExplanation,
    this.successExplanation,
  );

  final String reviewLabel;
  final String confirmLabel;
  final String successLabel;
  final String reviewExplanation;
  final String successExplanation;
}

typedef _FollowupTerminalPaneResult = ({
  bool confirmed,
  StaffFollowupRecord record,
});

typedef _FollowupTerminalPaneReview = ({
  StaffFollowupRecord record,
  Future<_FollowupTerminalPaneResult> Function({required bool readingOnly}) act,
});

enum _FollowupCompletionStage {
  preparing,
  review,
  sending,
  check,
  checking,
  result,
  denied,
  notSent,
  stale,
  unconfirmed,
}

/// Mounted only from the successful, exact own OPEN detail. No list-row
/// gesture, bulk action, deletion or raw row/operation identifier.
class _StaffFollowupCompletionView extends StatefulWidget {
  const _StaffFollowupCompletionView({
    super.key,
    required this.school,
    required this.runtime,
    required this.selected,
    required this.intent,
    required this.leave,
    required this.leaveObservedOpen,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StaffFollowupRecord selected;
  final _FollowupTerminalIntent intent;
  final ValueChanged<bool> leave;
  final VoidCallback leaveObservedOpen;

  @override
  State<_StaffFollowupCompletionView> createState() =>
      _StaffFollowupCompletionViewState();
}

class _StaffFollowupCompletionViewState
    extends State<_StaffFollowupCompletionView> {
  final _lifetime = CancelToken();
  late final WorkspaceRuntime _runtime;
  late final String _school;
  late final _FollowupTerminalIntent _intent;
  late final int _generation;
  late final int _epoch;
  var _stage = _FollowupCompletionStage.preparing;
  _FollowupTerminalPaneReview? _review;
  _FollowupTerminalPaneResult? _result;
  bool _warning = false;
  bool _mayHaveSent = false;

  bool get _current {
    final session = widget.runtime.session;
    return mounted &&
        !_lifetime.isCancelled &&
        identical(widget.runtime, _runtime) &&
        widget.school.id == _school &&
        widget.intent == _intent &&
        widget.school.canReadOwnStaffFollowups &&
        session.phase == SessionPhase.signedIn &&
        !session.protectedReadsSuspended &&
        session.generation == _generation &&
        session.protectedReadEpoch == _epoch;
  }

  @override
  void initState() {
    super.initState();
    _runtime = widget.runtime;
    _school = widget.school.id;
    _intent = widget.intent;
    final session = _runtime.session;
    _generation = session.generation;
    _epoch = session.protectedReadEpoch;
    _prepare();
  }

  @override
  void dispose() {
    _lifetime.cancel();
    _review = null;
    _result = null;
    super.dispose();
  }

  Future<_FollowupTerminalPaneReview> _prepareExactReview() async {
    final directory = _runtime.directory;
    final school = widget.school;
    final selected = widget.selected;
    switch (_intent) {
      case _FollowupTerminalIntent.complete:
        final review = await directory.prepareOwnStaffFollowupCompletion(
          school,
          selected,
          lifetime: _lifetime,
        );
        return (
          record: review.record,
          act: ({required bool readingOnly}) async {
            final result = await (readingOnly
                ? directory.checkReviewedOwnStaffFollowupCompletion(
                    school,
                    review,
                  )
                : directory.completeReviewedOwnStaffFollowup(school, review));
            return (
              confirmed:
                  result.disposition ==
                  StaffFollowupCompletionDisposition.markedComplete,
              record: result.record,
            );
          },
        );
      case _FollowupTerminalIntent.dismiss:
        final review = await directory.prepareOwnStaffFollowupDismissal(
          school,
          selected,
          lifetime: _lifetime,
        );
        return (
          record: review.record,
          act: ({required bool readingOnly}) async {
            final result = await (readingOnly
                ? directory.checkReviewedOwnStaffFollowupDismissal(
                    school,
                    review,
                  )
                : directory.dismissReviewedOwnStaffFollowup(school, review));
            return (
              confirmed:
                  result.disposition ==
                  StaffFollowupDismissalDisposition.dismissed,
              record: result.record,
            );
          },
        );
    }
  }

  Future<void> _prepare() async {
    if (!_current) return;
    try {
      final review = await _prepareExactReview();
      if (!_current) return;
      setState(() {
        _review = review;
        _stage = _FollowupCompletionStage.review;
      });
    } on StaffFollowupCompletionIssue catch (error) {
      _showIssue(error, readingOnly: false);
    } on StaffFollowupDismissalIssue catch (error) {
      _showIssue(error, readingOnly: false);
    } catch (_) {
      if (!_current) return;
      setState(() => _stage = _FollowupCompletionStage.notSent);
    }
  }

  bool _isObservedOpen(_FollowupTerminalPaneResult? result) =>
      result != null &&
      !result.confirmed &&
      result.record.state == StaffFollowupState.open;

  void _requestExit() {
    if (!_current) return;
    if (_stage == _FollowupCompletionStage.result &&
        _mayHaveSent &&
        _isObservedOpen(_result)) {
      _lifetime.cancel();
      widget.leaveObservedOpen();
    } else if (_warning) {
      setState(() => _warning = false);
    } else if (_mayHaveSent) {
      setState(() => _warning = true);
    } else {
      _leave(false);
    }
  }

  void _leave(bool unresolved) {
    if (!_current) return;
    if (unresolved && (!_warning || !_mayHaveSent)) return;
    _lifetime.cancel();
    widget.leave(unresolved);
  }

  Future<void> _act({required bool readingOnly}) async {
    final review = _review;
    if (!_current ||
        _warning ||
        review == null ||
        _stage !=
            (readingOnly
                ? _FollowupCompletionStage.check
                : _FollowupCompletionStage.review)) {
      return;
    }
    setState(() {
      _stage = readingOnly
          ? _FollowupCompletionStage.checking
          : _FollowupCompletionStage.sending;
      if (!readingOnly) _mayHaveSent = true;
    });
    try {
      final result = await review.act(readingOnly: readingOnly);
      if (!_current) return;
      setState(() {
        _result = result;
        _review = null;
        // A read observed OPEN but did not settle a prior uncertain write.
        // Leaving this result may retain exact read access, never a new PUT.
        _mayHaveSent = _mayHaveSent && _isObservedOpen(result);
        _warning = false;
        _stage = _FollowupCompletionStage.result;
      });
    } on StaffFollowupCompletionIssue catch (error) {
      _showIssue(error, readingOnly: readingOnly);
    } on StaffFollowupDismissalIssue catch (error) {
      _showIssue(error, readingOnly: readingOnly);
    } catch (_) {
      _showIssue(
        StaffFollowupCompletionIssue.unconfirmed,
        readingOnly: readingOnly,
      );
    }
  }

  void _showIssue(Object error, {required bool readingOnly}) {
    if (!_current) return;
    setState(() {
      _result = null;
      _stage = switch (error) {
        StaffFollowupCompletionIssue.denied ||
        StaffFollowupDismissalIssue.denied => _FollowupCompletionStage.denied,
        StaffFollowupCompletionIssue.stale ||
        StaffFollowupDismissalIssue.stale => _FollowupCompletionStage.stale,
        StaffFollowupCompletionIssue.notSent ||
        StaffFollowupDismissalIssue.notSent => _FollowupCompletionStage.notSent,
        StaffFollowupCompletionIssue.checkExactFollowup ||
        StaffFollowupDismissalIssue.checkExactFollowup =>
          _FollowupCompletionStage.check,
        _ => _FollowupCompletionStage.unconfirmed,
      };
      if (_stage != _FollowupCompletionStage.check) _review = null;
      if (!readingOnly && _stage == _FollowupCompletionStage.notSent) {
        _mayHaveSent = false;
        _warning = false;
      }
      if (_stage == _FollowupCompletionStage.denied) _warning = false;
    });
  }

  Widget _status(String text) => Semantics(liveRegion: true, child: Text(text));

  @override
  Widget build(BuildContext context) {
    if (!_current) {
      return const _Heading(
        'Follow-up update unavailable',
        'Current access could not be verified.',
      );
    }
    final school = widget.school.displayName;
    final stage = _stage;
    final review = _review;
    final result = _result;
    final items = <Widget>[
      if (_warning) ...[
        _Heading('Leave this update?', school, announceTitle: true),
        const Text(
          'The update may already be recorded. Leaving does not undo it. Check your existing follow-ups.',
        ),
        OutlinedButton(
          onPressed: () {
            if (_current && _warning) setState(() => _warning = false);
          },
          child: const Text('Stay here'),
        ),
        FilledButton(
          onPressed: () => _leave(true),
          child: const Text('Leave and check my follow-ups'),
        ),
      ] else ...[
        _Heading(
          switch (stage) {
            _FollowupCompletionStage.review => _intent.reviewLabel,
            _FollowupCompletionStage.result =>
              result!.confirmed
                  ? _intent.successLabel
                  : 'Current recorded follow-up',
            _FollowupCompletionStage.denied => 'Follow-up update unavailable',
            _ => 'Private follow-up update',
          },
          school,
          announceTitle: true,
        ),
        if (stage == _FollowupCompletionStage.preparing)
          _status('Checking this follow-up and current access.'),
        if (stage == _FollowupCompletionStage.review && review != null) ...[
          _FollowupCard(review.record),
          Text(_intent.reviewExplanation),
          FilledButton(
            onPressed: () => _act(readingOnly: false),
            child: Text(_intent.confirmLabel),
          ),
        ],
        if (stage == _FollowupCompletionStage.sending)
          _status('Saving and checking the recorded state.'),
        if (stage == _FollowupCompletionStage.checking)
          _status('Checking this exact follow-up.'),
        if (stage == _FollowupCompletionStage.check) ...[
          _status(
            'We could not confirm the update. You can check the current recorded state without sending it again.',
          ),
          FilledButton(
            onPressed: () => _act(readingOnly: true),
            child: const Text('Check this exact follow-up'),
          ),
        ],
        if (stage == _FollowupCompletionStage.result && result != null) ...[
          _FollowupCard(result.record),
          if (!result.confirmed)
            const Text(
              'This is the state currently recorded, not confirmation that your previous update changed it.',
            )
          else
            Text(_intent.successExplanation),
        ],
        if (stage == _FollowupCompletionStage.denied)
          _status(
            'Current access could not be verified. No follow-up will be shown here.',
          ),
        if (stage == _FollowupCompletionStage.notSent)
          _status(
            'This update was not sent. Return to the exact follow-up to check current access and state.',
          ),
        if (stage == _FollowupCompletionStage.stale)
          _status(
            'The reviewed state is no longer current. Return to the exact follow-up to check its recorded state.',
          ),
        if (stage == _FollowupCompletionStage.unconfirmed)
          _status(
            'We could not confirm the update. No follow-up will be shown here.',
          ),
        OutlinedButton(
          onPressed: _requestExit,
          child: const Text('Back to follow-up details'),
        ),
      ],
    ];
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: ListView(
          key: ValueKey((stage, _warning)),
          padding: const EdgeInsets.all(20),
          children: [
            for (final item in items)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: item),
          ],
        ),
      ),
    );
  }
}
