part of 'workspace_screen.dart';

class _GuardianConferenceView extends StatefulWidget {
  const _GuardianConferenceView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_GuardianConferenceView> createState() =>
      _GuardianConferenceViewState();
}

class _GuardianConferenceViewState extends State<_GuardianConferenceView> {
  ({GuardianConferenceAccess access, ConferenceChild child})? _audience;
  ConferenceLane? _lane;
  ConferenceChoice? _review;
  ConferenceChoice? _checking;
  ({ConferenceCursor after, int page})? _reservationReturn;
  String? _reviewChildName;
  String? _message;
  ConferenceActionIssue? _error;
  CancelToken? _pending;

  bool _back() {
    if (_audience == null) return false;
    if (_pending != null) {
      _pending?.cancel();
      setState(() {
        _pending = null;
        _error = ConferenceActionIssue.unconfirmed;
        _review = null;
        _reviewChildName = null;
      });
      return true;
    }
    setState(() {
      if (_error != null) {
        _error = null;
        _lane = ConferenceLane.reservations;
        _message = null;
      } else if (_checking != null) {
        _checking = null;
      } else if (_review != null) {
        _review = null;
        _reviewChildName = null;
      } else if (_lane != null) {
        _lane = null;
        _reservationReturn = null;
        _message = null;
      } else {
        _audience = null;
      }
    });
    return true;
  }

  @override
  void dispose() {
    _pending?.cancel();
    super.dispose();
  }

  Future<void> _confirm() async {
    final audience = _audience;
    final reviewed = _review;
    final lane = _lane;
    if (audience == null ||
        reviewed == null ||
        lane == null ||
        _pending != null) {
      return;
    }
    final runtime = widget.runtime;
    final session = runtime.session;
    final epoch = session.protectedReadEpoch;
    final account = session.generation;
    final cancel = CancelToken();
    setState(() => _pending = cancel);
    bool active() =>
        mounted &&
        identical(cancel, _pending) &&
        !cancel.isCancelled &&
        epoch == session.protectedReadEpoch &&
        account == session.generation &&
        !session.protectedReadsSuspended;
    try {
      await runtime.directory.applyGuardianConferenceAction(
        widget.school,
        audience.access,
        audience.child,
        reviewed,
        cancel: cancel,
      );
      if (!active()) return;
      setState(() {
        _pending = null;
        _review = null;
        _reviewChildName = null;
        _lane = ConferenceLane.reservations;
        _reservationReturn = null;
        _message = lane == ConferenceLane.slots
            ? 'The school confirmed your reservation.'
            : 'The school confirmed your cancellation.';
      });
    } on ConferenceActionFailure catch (failure) {
      if (!active()) return;
      _failed(failure.issue);
    } catch (_) {
      if (!active()) return;
      _failed(ConferenceActionIssue.unconfirmed);
    }
  }

  void _failed(ConferenceActionIssue issue) {
    setState(() {
      _pending = null;
      _review = null;
      _reviewChildName = null;
      _error = issue;
      _message = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_pending != null) return const _Busy();
    final runtime = widget.runtime;
    final school = widget.school;
    final audience = _audience;
    if (_error case final issue?) return _problem(issue);
    final review = _review;
    final lane = _lane;
    if (review != null && lane != null) return _reviewPage(review, lane);
    final checking = _checking;
    if (audience != null && checking != null) {
      return _reservationStatus(audience, checking);
    }
    if (audience == null) {
      return _WorkspacePager<GuardianConferenceAccess, Never>(
        load: (_, cancel) =>
            runtime.directory.conferenceAccess(school, cancel: cancel),
        signOut: runtime.session.signOut,
        errorTitle: 'Conference access could not be verified',
        content: (access, _, _, _) => _ConferenceChildrenView(
          school: school,
          runtime: runtime,
          access: access,
          select: (child) =>
              setState(() => _audience = (access: access, child: child)),
        ),
      );
    }
    if (lane == null) return _menu();
    return _WorkspacePager<ConferencePage, ConferenceCursor>(
      initialPosition: lane == ConferenceLane.reservations
          ? _reservationReturn
          : null,
      load: (after, cancel) => runtime.directory.guardianConferencePage(
        school,
        audience.access,
        audience.child,
        lane,
        after: after,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Conferences could not be loaded',
      content: (data, page, first, next) {
        final slot = lane == ConferenceLane.slots;
        return _List(
          count: data.choices.length + 4,
          item: (context, index) {
            if (index == 0) {
              return _Heading(
                slot ? 'Available conference slots' : 'My reservations',
                '${school.displayName} · ${data.verifiedChildName}',
              );
            }
            if (index == 1) {
              return Semantics(
                liveRegion: true,
                child: Text(
                  _message ??
                      (slot
                          ? 'A slot is not reserved until the school confirms it.'
                          : 'Only upcoming reservations can be cancelled.'),
                ),
              );
            }
            if (index == 2) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: slot ? 'Refresh slots' : 'Refresh reservations',
              );
            }
            if (index == data.choices.length + 3) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.choices.isEmpty
                    ? (page > 1
                          ? 'No more conferences were found.'
                          : slot
                          ? 'No available conference slots are listed.'
                          : 'No current reservations are listed.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final choice = data.choices[index - 3];
            final reviewAction = slot || choice.canCancel
                ? OutlinedButton(
                    onPressed: () => setState(() {
                      _message = null;
                      _review = choice;
                      _reviewChildName = data.verifiedChildName;
                    }),
                    child: Text(
                      slot ? 'Review reservation' : 'Review cancellation',
                    ),
                  )
                : null;
            return _ConferenceScheduleCard(
              choice.schedule,
              action: slot
                  ? reviewAction
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        OutlinedButton(
                          onPressed: () => setState(() {
                            _message = null;
                            _checking = choice;
                            final after = choice.previousPage;
                            _reservationReturn = after == null
                                ? null
                                : (after: after, page: page);
                          }),
                          child: const Text('Check reservation'),
                        ),
                        ?reviewAction,
                      ],
                    ),
            );
          },
        );
      },
    );
  }

  Widget _reservationStatus(
    ({GuardianConferenceAccess access, ConferenceChild child}) audience,
    ConferenceChoice selected,
  ) => _WorkspacePager<GuardianConferenceReservationStatus, Never>(
    load: (_, cancel) => widget.runtime.directory
        .checkGuardianConferenceReservation(
          widget.school,
          audience.access,
          audience.child,
          selected,
          cancel: cancel,
        ),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Reservation could not be verified',
    content: (value, _, refresh, _) {
      final schedule = value.schedule;
      return _List(
        count: schedule == null ? 3 : 4,
        item: (_, index) {
          if (index == 0) {
            return _Heading(
              'Current reservation status',
              '${widget.school.displayName} · ${value.verifiedChildName}',
            );
          }
          if (index == 1) {
            return Text(
              schedule == null
                  ? 'This exact reservation could not be verified as current.'
                  : value.canCancel
                  ? 'The school lists this reservation as current and allows cancellation.'
                  : 'The school lists this reservation as current. Cancellation is not available.',
            );
          }
          if (index == 2 && schedule != null) {
            return _ConferenceScheduleCard(schedule);
          }
          return Wrap(
            spacing: 8,
            children: [
              OutlinedButton(
                onPressed: refresh,
                child: const Text('Check this reservation again'),
              ),
              TextButton(
                onPressed: _back,
                child: const Text('Back to reservations'),
              ),
            ],
          );
        },
      );
    },
  );

  Widget _menu() => _List(
    count: 3,
    item: (_, index) => switch (index) {
      0 => _Heading('Class conferences', widget.school.displayName),
      1 => Card(
        child: ListTile(
          title: const Text('Available conference slots'),
          subtitle: const Text(
            'Browse slots the school has opened for your linked child.',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => setState(() => _lane = ConferenceLane.slots),
        ),
      ),
      _ => Card(
        child: ListTile(
          title: const Text('My reservations'),
          subtitle: const Text(
            'Check or cancel your own upcoming reservations.',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => setState(() => _lane = ConferenceLane.reservations),
        ),
      ),
    },
  );

  Widget _reviewPage(ConferenceChoice choice, ConferenceLane lane) {
    final book = lane == ConferenceLane.slots;
    return _List(
      count: 4,
      item: (_, index) => switch (index) {
        0 => _Heading(
          book ? 'Review reservation' : 'Review cancellation',
          '${widget.school.displayName} · $_reviewChildName',
        ),
        1 => _ConferenceScheduleCard(choice.schedule),
        2 => Text(
          book
              ? 'Confirm this exact school conference time for the selected child.'
              : 'Confirm that you want to cancel only this reservation.',
        ),
        _ => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FilledButton(
              onPressed: _confirm,
              child: Text(
                book ? 'Confirm reservation' : 'Confirm cancellation',
              ),
            ),
            TextButton(
              onPressed: _back,
              child: const Text('Back without changes'),
            ),
          ],
        ),
      },
    );
  }

  Widget _problem(ConferenceActionIssue issue) {
    final (title, message) = switch (issue) {
      ConferenceActionIssue.denied => (
        'Access no longer available',
        'The school no longer allows this conference action.',
      ),
      ConferenceActionIssue.signedOut => (
        'Your session is no longer accepted',
        'Sign in again to check your reservations.',
      ),
      ConferenceActionIssue.stale => (
        'This conference could not be changed',
        'The appointment may have changed, become unavailable or overlapped another reservation. Refresh before reviewing again.',
      ),
      ConferenceActionIssue.notSent => (
        'This conference could not be verified',
        'No request was sent. Refresh before reviewing again.',
      ),
      ConferenceActionIssue.unconfirmed => (
        'The conference change could not be confirmed',
        'Check your reservations before trying again. The school may have received the request.',
      ),
    };
    return Semantics(
      liveRegion: true,
      child: _Notice(
        title,
        message,
        actions: [
          if (issue == ConferenceActionIssue.signedOut)
            ('Sign out', widget.runtime.session.signOut)
          else
            ('Check my reservations', _back),
        ],
      ),
    );
  }
}

class _ConferenceChildrenView extends StatelessWidget {
  const _ConferenceChildrenView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.select,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final GuardianConferenceAccess access;
  final ValueChanged<ConferenceChild> select;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<ConferenceChildPage, ConferenceChildCursor>(
        load: (after, cancel) => runtime.directory.conferenceChildren(
          school,
          access,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Linked conference access could not be verified',
        content: (data, page, first, next) => _List(
          count: data.children.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Choose a linked child',
                '${school.displayName} · Class conferences',
              );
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
                          ? 'No active children are linked to your account.'
                          : 'No more linked children were found.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final child = data.children[index - 2];
            return Card(
              child: ListTile(
                title: Text(child.displayName),
                subtitle: const Text('Open class conferences'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => select(child),
              ),
            );
          },
        ),
      );
}

class _ConferenceScheduleCard extends StatelessWidget {
  const _ConferenceScheduleCard(this.schedule, {this.action});
  final ConferenceSchedule schedule;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final date = MaterialLocalizations.of(
      context,
    ).formatFullDate(schedule.serviceOn);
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
                schedule.label,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Text('With: ${schedule.facilitator}'),
            Text(date),
            Text(
              '${schedule.localStart} to ${schedule.localEnd} · ${schedule.timezone}',
            ),
            Text(schedule.utcOffsetLabel),
            ?action,
          ],
        ),
      ),
    );
  }
}
