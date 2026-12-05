part of 'workspace_screen.dart';

enum _EventRegistrationStage { role, own, children, linked, confirm, check }

class _EventRegistrationView extends StatefulWidget {
  const _EventRegistrationView({
    required this.school,
    required this.runtime,
    required this.event,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final PublishedCalendarEvent event;

  @override
  State<_EventRegistrationView> createState() => _EventRegistrationViewState();
}

class _EventRegistrationViewState extends State<_EventRegistrationView> {
  _EventRegistrationStage _stage = _EventRegistrationStage.role;
  EventRegistrationChild? _child;
  ReviewedEventRegistration? _reserve;
  EventRegistrationRetry? _retry;
  ReviewedEventCancellation? _cancellation;
  CancelToken? _pending;
  EventRegistrationWriteIssue? _issue;
  String? _confirmed;

  @override
  void dispose() {
    _pending?.cancel();
    _clearReview();
    _child = null;
    super.dispose();
  }

  void _clearReview() {
    _reserve = null;
    _retry = null;
    _cancellation = null;
  }

  void _lookup() => setState(() {
    _issue = null;
    _confirmed = null;
    _clearReview();
    _stage = _EventRegistrationStage.own;
  });

  bool _back() {
    if (_pending != null) {
      _pending?.cancel();
      setState(() {
        _pending = null;
        _clearReview();
        _issue = EventRegistrationWriteIssue.unconfirmed;
      });
      return true;
    }
    if (_issue != null || _confirmed != null) {
      _lookup();
      return true;
    }
    if (_stage == _EventRegistrationStage.role) return false;
    setState(() {
      if (_stage == _EventRegistrationStage.linked) {
        _child = null;
        _stage = _EventRegistrationStage.children;
      } else if (_stage == _EventRegistrationStage.confirm ||
          _stage == _EventRegistrationStage.check) {
        _clearReview();
        _stage = _EventRegistrationStage.own;
      } else {
        _child = null;
        _stage = _EventRegistrationStage.role;
      }
    });
    return true;
  }

  Future<void> _send() async {
    final reserve = _reserve;
    final retry = _retry;
    final cancellation = _cancellation;
    if (_stage != _EventRegistrationStage.confirm ||
        _pending != null ||
        _issue != null ||
        _confirmed != null ||
        (reserve == null && cancellation == null)) {
      return;
    }
    final token = CancelToken();
    final runtime = widget.runtime;
    final session = runtime.session;
    final generation = session.generation;
    final epoch = session.protectedReadEpoch;
    setState(() => _pending = token);
    bool current() =>
        mounted &&
        identical(_pending, token) &&
        !token.isCancelled &&
        session.generation == generation &&
        session.protectedReadEpoch == epoch &&
        !session.protectedReadsSuspended;
    try {
      final directory = runtime.directory;
      if (cancellation != null) {
        await directory.cancelReviewedEventRegistration(
          widget.school,
          cancellation,
          cancel: token,
        );
      } else if (retry != null) {
        await directory.retryReviewedEventRegistration(
          widget.school,
          retry,
          cancel: token,
        );
      } else {
        await directory.submitReviewedEventRegistration(
          widget.school,
          reserve!,
          cancel: token,
        );
      }
      if (!current()) return;
      setState(() {
        _pending = null;
        _clearReview();
        _confirmed = cancellation != null
            ? 'Event cancellation confirmed'
            : 'Registration request confirmed';
      });
    } on EventRegistrationWriteFailure catch (error) {
      if (!current()) return;
      setState(() {
        _pending = null;
        if (error.issue != EventRegistrationWriteIssue.unconfirmed ||
            retry != null ||
            cancellation != null) {
          _clearReview();
        }
        _issue = error.issue;
      });
    } catch (_) {
      if (!current()) return;
      setState(() {
        _pending = null;
        _clearReview();
        _issue = EventRegistrationWriteIssue.unconfirmed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_pending != null) return const _Busy();
    if (_issue case final issue?) return _failure(issue);
    if (_confirmed case final message?) {
      return Semantics(
        liveRegion: true,
        child: _Notice(
          message,
          'Check the event for your current registration status.',
          actions: [('View current registration', _lookup)],
        ),
      );
    }
    return KeyedSubtree(
      key: ValueKey(_stage),
      child: switch (_stage) {
        _EventRegistrationStage.role => _role(),
        _EventRegistrationStage.own => _seat(),
        _EventRegistrationStage.children => _children(),
        _EventRegistrationStage.linked => _seat(child: _child!),
        _EventRegistrationStage.confirm => _confirmation(),
        _EventRegistrationStage.check => _check(_reserve!),
      },
    );
  }

  Widget _role() => _WorkspacePager<EventRegistrationAccess, Never>(
    load: (_, cancel) => widget.runtime.directory.eventRegistrationAccess(
      widget.school,
      widget.event,
      cancel: cancel,
    ),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Event registration access could not be verified',
    content: (flags, page, first, _) => _List(
      count: 3,
      item: (_, index) => switch (index) {
        0 => _Heading('Event registration', widget.event.title),
        1 => _WorkspacePageStart(
          page: page,
          first: first,
          label: 'Refresh event access',
        ),
        _ => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            if (!flags.own && !flags.linked)
              const Text(
                'Event registration is not available for this account.',
              ),
            if (flags.own)
              OutlinedButton(
                onPressed: () =>
                    setState(() => _stage = _EventRegistrationStage.own),
                child: const Text('My event registration'),
              ),
            if (flags.linked)
              OutlinedButton(
                onPressed: () =>
                    setState(() => _stage = _EventRegistrationStage.children),
                child: const Text('Linked child registration'),
              ),
          ],
        ),
      },
    ),
  );

  Widget _children() =>
      _WorkspacePager<
        EventRegistrationChildrenPage,
        EventRegistrationChildCursor
      >(
        load: (after, cancel) =>
            widget.runtime.directory.eventRegistrationChildren(
              widget.school,
              widget.event,
              after: after,
              cancel: cancel,
            ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'Linked children could not be verified for this event',
        content: (data, page, first, next) => _List(
          count: data.children.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading('Choose a linked child', widget.event.title);
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh linked children',
              );
            }
            if (index == data.children.length + 2) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.children.isEmpty
                    ? (page == 1
                          ? 'No children are currently linked.'
                          : 'No further linked children were found.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final child = data.children[index - 2];
            return Card(
              child: ListTile(
                title: Text(child.displayName),
                subtitle: const Text('View registration for this event'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() {
                  _child = child;
                  _stage = _EventRegistrationStage.linked;
                }),
              ),
            );
          },
        ),
      );

  Widget _seat({EventRegistrationChild? child}) =>
      _WorkspacePager<({EventRegistrationSnapshot? snapshot}), Never>(
        load: (_, cancel) async {
          try {
            final snapshot = await widget.runtime.directory.eventRegistration(
              widget.school,
              widget.event,
              child: child,
              cancel: cancel,
            );
            return (snapshot: snapshot);
          } on LinkedEventRegistrationUnavailable {
            return (snapshot: null);
          }
        },
        signOut: widget.runtime.session.signOut,
        errorTitle: 'This event registration could not be verified',
        content: (value, page, first, _) {
          final snapshot = value.snapshot;
          if (snapshot == null) return _linkedUnavailable(first);
          return _List(
            count: 4,
            item: (_, index) => switch (index) {
              0 => _Heading(
                child == null
                    ? 'My event registration'
                    : 'Linked event registration',
                snapshot.event.title,
              ),
              1 => _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh event registration',
              ),
              2 => _EventSeatSummary(snapshot, guardian: child != null),
              _ =>
                child != null
                    ? const SizedBox.shrink()
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (snapshot.canRegister)
                            OutlinedButton(
                              onPressed: () {
                                final review = ReviewedEventRegistration.review(
                                  snapshot,
                                );
                                if (review == null) return;
                                setState(() {
                                  _reserve = review;
                                  _stage = _EventRegistrationStage.confirm;
                                });
                              },
                              child: const Text('Review event registration'),
                            ),
                          if (snapshot.canCancel)
                            OutlinedButton(
                              onPressed: () {
                                final review = ReviewedEventCancellation.review(
                                  snapshot,
                                );
                                if (review == null) return;
                                setState(() {
                                  _cancellation = review;
                                  _stage = _EventRegistrationStage.confirm;
                                });
                              },
                              child: const Text('Review event cancellation'),
                            ),
                        ],
                      ),
            },
          );
        },
      );

  Widget _linkedUnavailable(VoidCallback retry) => _List(
    count: 2,
    item: (_, index) => index == 0
        ? _Heading('Linked event registration', widget.event.title)
        : Semantics(
            liveRegion: true,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _Heading(
                      'Linked registration could not be verified',
                      'No eligibility or registration status was confirmed for this linked child and event.',
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonal(
                          onPressed: retry,
                          child: const Text('Check this linked registration again'),
                        ),
                        FilledButton.tonal(
                          onPressed: () {
                            _back();
                          },
                          child: const Text('Choose another linked child'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
  );

  Widget _confirmation() {
    final cancelling = _cancellation != null;
    final snapshot = _cancellation?.selection ?? _reserve!.selection;
    return _List(
      count: 4,
      item: (_, index) => switch (index) {
        0 => _Heading(
          cancelling
              ? 'Review event cancellation'
              : _retry == null
              ? 'Review event registration'
              : 'Review original registration',
          widget.school.displayName,
        ),
        1 => _EventSeatSummary(snapshot, guardian: false),
        2 => Text(
          cancelling
              ? 'Confirm cancellation of only your current seat for this event.'
              : _retry != null
              ? 'This retries the original unchanged request, not a new registration.'
              : 'Confirm one seat request for your own account. The school checks availability again.',
        ),
        _ => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FilledButton(
              onPressed: _send,
              child: Text(
                cancelling
                    ? 'Confirm event cancellation'
                    : _retry == null
                    ? 'Confirm event registration'
                    : 'Retry original event registration',
              ),
            ),
            TextButton(
              onPressed: _back,
              child: const Text('Go back without sending'),
            ),
          ],
        ),
      },
    );
  }

  Widget _check(ReviewedEventRegistration review) =>
      _WorkspacePager<EventRegistrationCheck, Never>(
        load: (_, cancel) => widget.runtime.directory
            .checkEventRegistrationRetry(widget.school, review, cancel: cancel),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'Current event registration could not be checked',
        content: (result, _, _, _) => _List(
          count: 3,
          item: (_, index) => switch (index) {
            0 => _Heading('Current event registration', widget.event.title),
            1 => _EventSeatSummary(result.snapshot, guardian: false),
            _ =>
              result.retry == null
                  ? OutlinedButton(
                      onPressed: _lookup,
                      child: const Text('Return to my registration'),
                    )
                  : OutlinedButton(
                      onPressed: () => setState(() {
                        _retry = result.retry;
                        _stage = _EventRegistrationStage.confirm;
                      }),
                      child: const Text('Review original request'),
                    ),
          },
        ),
      );

  Widget _failure(EventRegistrationWriteIssue issue) {
    final (title, copy) = switch (issue) {
      EventRegistrationWriteIssue.denied => (
        'Event registration access is no longer available',
        'The school could not verify your eligibility for this event.',
      ),
      EventRegistrationWriteIssue.signedOut => (
        'Your session is no longer accepted',
        'Sign in again to check your event registration.',
      ),
      EventRegistrationWriteIssue.stale => (
        'The event registration change was not accepted',
        'The event, availability or registration may have changed. Check the current status.',
      ),
      EventRegistrationWriteIssue.notSent => (
        'The registration change could not be verified',
        'Nothing was sent. Check the current status before reviewing again.',
      ),
      EventRegistrationWriteIssue.unconfirmed => (
        'The event registration change could not be confirmed',
        'The school may have received it. Check your current registration first.',
      ),
    };
    return Semantics(
      liveRegion: true,
      child: _Notice(
        title,
        copy,
        actions: [
          if (issue == EventRegistrationWriteIssue.signedOut)
            ('Sign out', widget.runtime.session.signOut)
          else
            (
              'Check current registration',
              () {
                if (_reserve == null) {
                  _lookup();
                } else {
                  setState(() {
                    _issue = null;
                    _stage = _EventRegistrationStage.check;
                  });
                }
              },
            ),
        ],
      ),
    );
  }
}

class _EventSeatSummary extends StatelessWidget {
  const _EventSeatSummary(this.snapshot, {required this.guardian});
  final EventRegistrationSnapshot snapshot;
  final bool guardian;

  @override
  Widget build(BuildContext context) {
    final event = snapshot.event;
    final open = snapshot.opensOn;
    final close = snapshot.closesOn;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Semantics(
              header: true,
              child: Text(
                event.title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Text(
              'School event date: ${_labelDateRange(context, event.startsOn, event.endsOn)}',
            ),
            Semantics(
              container: true,
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Text(
                    snapshot.state == null
                        ? (guardian
                              ? 'No registration is visible for this linked child and event.'
                              : 'No registration is recorded.')
                        : 'Status: ${snapshot.state!.label}',
                  ),
                  if (!guardian)
                    Text(
                      ownEventIntakeStatus(
                        enabled: snapshot.enabled,
                        accepting: snapshot.accepting,
                        seatAvailable: snapshot.seatAvailable,
                        schoolToday: snapshot.schoolToday,
                        opensOn: open,
                        closesOn: close,
                      ),
                    ),
                ],
              ),
            ),
            if (!guardian && open != null && close != null)
              Text('Intake dates: ${_labelDateRange(context, open, close)}'),
          ],
        ),
      ),
    );
  }
}
