part of 'workspace_screen.dart';

class _FacilityUnavailableConfirm extends StatefulWidget {
  const _FacilityUnavailableConfirm({
    required this.school,
    required this.runtime,
    required this.review,
    required this.leave,
    super.key,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final FacilityUnavailableReview review;
  final VoidCallback leave;

  @override
  State<_FacilityUnavailableConfirm> createState() =>
      _FacilityUnavailableConfirmState();
}

class _FacilityUnavailableConfirmState
    extends State<_FacilityUnavailableConfirm> {
  final _lifetime = CancelToken();
  late final _review = widget.review;
  late final _generation = widget.runtime.session.generation;
  late final _epoch = widget.runtime.session.protectedReadEpoch;
  FacilityUnavailableOutcome? _outcome;
  bool _busy = false, _warning = false;

  bool get _current {
    final session = widget.runtime.session;
    return mounted &&
        !_lifetime.isCancelled &&
        identical(widget.review, _review) &&
        session.phase == SessionPhase.signedIn &&
        !session.protectedReadsSuspended &&
        session.generation == _generation &&
        session.protectedReadEpoch == _epoch &&
        widget.school.canReviewFacilityUnavailable;
  }

  bool get _settled =>
      _outcome == FacilityUnavailableOutcome.recorded ||
      _outcome == FacilityUnavailableOutcome.observed ||
      _outcome == FacilityUnavailableOutcome.blocked;

  @override
  void dispose() {
    _lifetime.cancel();
    super.dispose();
  }

  bool _warnBeforeLeaving() {
    if (!_current || _settled || (!_busy && !_review.mayHaveSent)) return false;
    setState(() => _warning = true);
    return true;
  }

  Future<void> _submit({bool observe = false}) async {
    if (!_current || _busy) return;
    if (observe
        ? _outcome != FacilityUnavailableOutcome.uncertain ||
              !_review.mayHaveSent
        : _outcome != null) {
      return;
    }
    setState(() => _busy = true);
    final result = await widget.runtime.directory.settleFacilityUnavailable(
      widget.school,
      _review,
      cancel: _lifetime,
      observe: observe,
    );
    if (!_current) return;
    setState(() {
      _busy = false;
      _outcome = result;
      if (_settled || !_review.mayHaveSent) _warning = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    if (_warning) {
      return _Notice(
        'Leave this availability review?',
        'The change may already have been recorded. Leaving does not undo or repeat it.',
        actions: [
          ('Stay here', () => setState(() => _warning = false)),
          (
            'Leave review',
            () {
              if (_current && _warning) widget.leave();
            },
          ),
        ],
      );
    }
    if (_busy) return const _Busy();
    final outcome = _outcome;
    final leave = [('Back to facility details', widget.leave)];
    if (outcome != null) {
      return switch (outcome) {
        FacilityUnavailableOutcome.recorded => _Notice(
          'Room marked unavailable',
          'The catalogue confirmed this exact room as unavailable. While unavailable, it cannot be newly booked. This did not cancel any reservations.',
          actions: leave,
        ),
        FacilityUnavailableOutcome.observed => _Notice(
          'Room was found unavailable',
          'The current room matched the reviewed state and revision. This does not establish which request recorded it.',
          actions: leave,
        ),
        FacilityUnavailableOutcome.blocked => _Notice(
          'The room could not be marked unavailable',
          'The school rejected this change. The room record or booking conditions may have changed. This did not cancel any reservations.',
          actions: leave,
        ),
        FacilityUnavailableOutcome.denied => _Notice(
          'Access could not be verified',
          _review.mayHaveSent
              ? 'The change may already have been recorded. No updated state is shown.'
              : 'No availability change was sent.',
          actions: leave,
        ),
        FacilityUnavailableOutcome.notSent => _Notice(
          'No availability change was sent',
          'The selected room or current review could not be verified.',
          actions: leave,
        ),
        FacilityUnavailableOutcome.uncertain => _Notice(
          'Could not confirm room availability change',
          'It may already have been recorded. Do not submit it again.',
          actions: [
            ('Check this exact room', () => _submit(observe: true)),
            ...leave,
          ],
        ),
      };
    }
    final room = _review.room;
    final rows = <Widget>[
      _Heading('Review making room unavailable', room.label),
      Text('Facility code: ${room.code}'),
      const Text(
        'An unavailable room cannot be newly booked. This does not cancel existing reservations, change maintenance requests, or retire the room. The school can refuse the change when a booking blocks it.',
      ),
      FilledButton(
        onPressed: () => _submit(),
        child: const Text('Confirm room unavailable'),
      ),
      OutlinedButton(
        onPressed: widget.leave,
        child: const Text('Return without changing room'),
      ),
    ];
    return _List(count: rows.length, item: (_, index) => rows[index]);
  }
}
