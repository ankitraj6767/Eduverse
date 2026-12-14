part of 'workspace_screen.dart';

class _OwnStaffTimeScreen extends StatefulWidget {
  const _OwnStaffTimeScreen({
    super.key,
    required this.school,
    required this.runtime,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_OwnStaffTimeScreen> createState() => _OwnStaffTimeScreenState();
}

class _OwnStaffTimeScreenState extends State<_OwnStaffTimeScreen> {
  StaffTimeDate? _date;
  StaffTimeWindow? _historyWindow;
  StaffTimeWindow? _recordedWindow;
  StaffTimeDate? _recordedDate;
  OwnStaffTimeView? _observed;
  ReviewedStaffTime? _review;
  StaffTimeRetry? _retry;
  StaffTimeUnconfirmed? _unknown;
  StaffTimeIssue? _issue;
  CancelToken? _request;
  int _readEpoch = 0;

  bool _back() {
    if (_request != null) {
      _request?.cancel();
      setState(() {
        _request = null;
        _review = null;
        _retry = null;
        _unknown = null;
        _observed = null;
        _issue = StaffTimeIssue.unconfirmed;
      });
      return true;
    }
    if (_recordedWindow != null) {
      _backFromRecordedDays();
      return true;
    }
    if (_historyWindow != null ||
        _review != null ||
        _retry != null ||
        _unknown != null ||
        _issue != null) {
      _reload();
      return true;
    }
    if (_date?.isToday == false) {
      _today();
      return true;
    }
    return false;
  }

  void _clearPrivateStage() {
    _observed = null;
    _review = null;
    _retry = null;
    _unknown = null;
    _issue = null;
    _historyWindow = null;
    _recordedWindow = null;
    _recordedDate = null;
    _readEpoch++;
  }

  void _today() => setState(() {
    _clearPrivateStage();
    _date = null;
  });

  void _backFromRecordedDays() => setState(() {
    if (_recordedDate != null) {
      _recordedDate = null;
    } else {
      _clearPrivateStage();
    }
  });

  void _reload() => setState(_clearPrivateStage);

  @override
  void dispose() {
    _request?.cancel();
    _clearPrivateStage();
    super.dispose();
  }

  bool Function() _begin(CancelToken request) {
    final session = widget.runtime.session;
    final generation = session.generation;
    final epoch = session.protectedReadEpoch;
    setState(() => _request = request);
    return () =>
        mounted &&
        identical(_request, request) &&
        !request.isCancelled &&
        generation == session.generation &&
        epoch == session.protectedReadEpoch &&
        !session.protectedReadsSuspended;
  }

  Future<void> _send() async {
    final review = _review;
    final retry = _retry;
    if (_request != null || (review == null && retry == null)) return;
    final request = CancelToken();
    final current = _begin(request);
    try {
      final directory = widget.runtime.directory;
      final result = retry == null
          ? await directory.sendStaffTime(
              widget.school,
              review!,
              cancel: request,
            )
          : await directory.retryStaffTime(
              widget.school,
              retry,
              cancel: request,
            );
      if (!current()) return;
      setState(() {
        _request = null;
        _clearPrivateStage();
        _observed = result;
      });
    } on StaffTimeUnconfirmed catch (error) {
      if (!current()) return;
      setState(() {
        _request = null;
        _clearPrivateStage();
        _unknown = error;
      });
    } on StaffTimeIssue catch (error) {
      if (current()) _failed(error);
    } catch (_) {
      if (current()) _failed(StaffTimeIssue.unconfirmed);
    }
  }

  Future<void> _check() async {
    final unknown = _unknown;
    if (_request != null || unknown == null) return;
    final request = CancelToken();
    final current = _begin(request);
    try {
      final checked = await widget.runtime.directory.recheckStaffTime(
        widget.school,
        unknown,
        cancel: request,
      );
      if (!current()) return;
      setState(() {
        _request = null;
        _clearPrivateStage();
        _retry = checked.retry;
        _observed = checked.retry == null ? checked.current : null;
      });
    } on DirectoryFailure catch (error) {
      if (!current()) return;
      if (error.kind == DirectoryFailureKind.unavailable) {
        setState(() {
          _request = null;
          _issue = StaffTimeIssue.unconfirmed;
        });
      } else {
        _failed(switch (error.kind) {
          DirectoryFailureKind.forbidden ||
          DirectoryFailureKind.signInRequired => StaffTimeIssue.denied,
          DirectoryFailureKind.invalidDate => StaffTimeIssue.unconfirmed,
          _ => StaffTimeIssue.unconfirmed,
        });
      }
    } catch (_) {
      if (current()) _failed(StaffTimeIssue.unconfirmed);
    }
  }

  void _failed(StaffTimeIssue issue) => setState(() {
    _request = null;
    _clearPrivateStage();
    _issue = issue;
  });

  @override
  Widget build(BuildContext context) {
    if (_request != null) return const _Busy();
    if (_unknown != null) {
      return Semantics(
        liveRegion: true,
        child: _Notice(
          'Staff time action is unconfirmed',
          _issue == null
              ? 'Check your current school-day entry before considering any further action.'
              : 'The entry could not be checked now. The earlier action remains unconfirmed.',
          actions: [
            ('Check current entry', _check),
            ('Return to school day', _today),
          ],
        ),
      );
    }
    if (_issue case final issue?) {
      final (title, details) = switch (issue) {
        StaffTimeIssue.denied => (
          'Staff time access is unavailable',
          'Reopen staff time to verify your current school access.',
        ),
        StaffTimeIssue.stale => (
          'School day or entry changed',
          'Reopen the current school day and inspect the school’s record before reviewing another action.',
        ),
        StaffTimeIssue.notSent => (
          'Could not recheck staff time',
          'No new action was sent. Reopen your current school day before reviewing again.',
        ),
        StaffTimeIssue.unconfirmed => (
          'Staff time action is unconfirmed',
          'The action will not be resent. Reopen your current entry to check the school’s record.',
        ),
      };
      return Semantics(
        liveRegion: true,
        child: _Notice(
          title,
          details,
          actions: [('Reopen current school day', _today)],
        ),
      );
    }
    if (_retry case final retry?) {
      return _reviewScreen(retry.date, retry.action, repeat: true);
    }
    if (_review case final review?) {
      return _reviewScreen(review.view.date, review.action);
    }
    if (_historyWindow case final window?) {
      return _StaffTimeHistoryPicker(
        window: window,
        open: (date) => setState(() {
          _clearPrivateStage();
          _date = date;
        }),
      );
    }
    if (_recordedWindow case final window?) {
      final selected = _recordedDate;
      return selected == null
          ? _recordedDays(window)
          : _recordedEntry(selected);
    }
    if (_observed case final result?) return _entryScreen(result, _reload);
    return KeyedSubtree(
      key: ValueKey(_readEpoch),
      child: _WorkspacePager<({OwnStaffTimeView? view}), Never>(
        load: (_, cancel) async {
          try {
            final directory = widget.runtime.directory;
            final date =
                _date ??
                StaffTimeDate.today(
                  await directory.staffTimeWindow(
                    widget.school,
                    cancel: cancel,
                  ),
                );
            final view = await directory.ownStaffTime(
              widget.school,
              date,
              cancel: cancel,
            );
            return (view: view);
          } on DirectoryFailure catch (error) {
            if (error.kind != DirectoryFailureKind.invalidDate) rethrow;
            return (view: null);
          }
        },
        signOut: widget.runtime.session.signOut,
        errorTitle: 'Staff time could not be loaded',
        content: (result, _, first, _) => result.view == null
            ? _Notice(
                'School day or time zone changed',
                'Reopen staff time using the school’s current day.',
                actions: [('Reopen current school day', _today)],
              )
            : _entryScreen(result.view!, first),
      ),
    );
  }

  Widget _recordedDays(StaffTimeWindow window) =>
      _WorkspacePager<List<StaffTimeDate>, Never>(
        key: ValueKey(window),
        load: (_, cancel) => widget.runtime.directory.recordedStaffTimeDays(
          widget.school,
          window,
          cancel: cancel,
        ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'Recorded school dates could not be loaded',
        content: (days, _, _, _) => _List(
          count: days.isEmpty ? 4 : days.length + 3,
          item: (context, index) {
            if (index == 0) {
              return const _Heading('Recorded school dates', 'My staff time');
            }
            if (index == 1) {
              return const Text(
                'Only school dates with a recorded check-in are shown.',
              );
            }
            if (index == 2) {
              return Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: _backFromRecordedDays,
                  child: const Text('Back to staff time'),
                ),
              );
            }
            if (days.isEmpty) {
              return const Text(
                'No check-in dates are recorded in this window.',
              );
            }
            final date = days[index - 3];
            return ListTile(
              title: Text(_schoolDate(context, date.day)),
              onTap: () {
                if (!identical(_recordedWindow, window) ||
                    _recordedDate != null ||
                    widget.runtime.session.protectedReadsSuspended) {
                  return;
                }
                setState(() => _recordedDate = date);
              },
            );
          },
        ),
      );

  Widget _recordedEntry(StaffTimeDate date) =>
      _WorkspacePager<({OwnStaffTimeView view}), Never>(
        key: ValueKey(date),
        load: (_, cancel) async {
          final view = await widget.runtime.directory.ownStaffTime(
            widget.school,
            date,
            cancel: cancel,
          );
          return (view: view);
        },
        signOut: widget.runtime.session.signOut,
        errorTitle: 'The recorded entry could not be loaded',
        content: (result, _, first, _) => result.view.entry == null
            ? _Notice(
                'Recorded entry unavailable',
                'The selected school date could not be verified.',
                actions: [('Back to recorded dates', _backFromRecordedDays)],
              )
            : _entryScreen(result.view, first, recordedReadOnly: true),
      );

  String _schoolDate(BuildContext context, DateTime day) =>
      '${MaterialLocalizations.of(context).formatFullDate(day)} (school date)';

  String _instant(BuildContext context, DateTime when) {
    final utc = when.toUtc();
    String unit(int value) => value.toString().padLeft(2, '0');
    return '${MaterialLocalizations.of(context).formatFullDate(utc)}, '
        '${unit(utc.hour)}:${unit(utc.minute)}:${unit(utc.second)} UTC';
  }

  Widget _entryScreen(
    OwnStaffTimeView view,
    VoidCallback refresh, {
    bool recordedReadOnly = false,
  }) {
    final entry = view.entry;
    final action = view.canCheckIn
        ? StaffTimeAction.checkIn
        : view.canCheckOut
        ? StaffTimeAction.checkOut
        : null;
    return _List(
      count: recordedReadOnly ? 6 : 8,
      item: (context, index) => switch (index) {
        0 => _Heading(
          'My staff time',
          '${widget.school.displayName} · ${_schoolDate(context, view.date.day)}',
        ),
        1 => Text(
          entry == null
              ? 'No time entry is recorded for this school day.'
              : entry.closed
              ? 'Checked in and out'
              : 'Check-in recorded; no checkout recorded',
        ),
        2 =>
          entry == null
              ? const SizedBox.shrink()
              : Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        Text(
                          'Check-in: ${_instant(context, entry.checkedInAt)}',
                        ),
                        if (entry.checkedOutAt case final end?)
                          Text('Check-out: ${_instant(context, end)}'),
                        Text('Recorded school time zone: ${entry.timezone}'),
                      ],
                    ),
                  ),
                ),
        3 when recordedReadOnly => const Text(
          'This recorded entry is read-only.',
        ),
        3 =>
          !view.date.isToday
              ? const Text('Earlier school dates are read-only.')
              : entry != null &&
                    !entry.closed &&
                    entry.timezone != view.currentZone
              ? const Text(
                  'Checkout is unavailable because the school time zone changed.',
                )
              : action != null
              ? Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton(
                    onPressed: () => setState(() {
                      _date = view.date;
                      _observed = null;
                      _review = ReviewedStaffTime.review(view, action);
                    }),
                    child: Text('Review ${action.label}'),
                  ),
                )
              : const SizedBox.shrink(),
        4 => _WorkspacePageStart(
          page: 1,
          first: refresh,
          label: 'Refresh staff time',
        ),
        5 when recordedReadOnly => Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: _backFromRecordedDays,
            child: const Text('Back to recorded dates'),
          ),
        ),
        5 => Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            onPressed: () => setState(() {
              _date = view.date;
              _observed = null;
              _historyWindow = view.date.window;
            }),
            child: const Text('Read another school date'),
          ),
        ),
        6 => Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            onPressed: () {
              if (_recordedWindow != null ||
                  widget.runtime.session.protectedReadsSuspended) {
                return;
              }
              setState(() {
                _date = view.date;
                _observed = null;
                _recordedWindow = view.date.window;
              });
            },
            child: const Text('Find recorded school dates'),
          ),
        ),
        _ => const Text(
          'Only actions you explicitly confirm are recorded. The school server supplies the time.',
        ),
      },
    );
  }

  Widget _reviewScreen(
    StaffTimeDate date,
    StaffTimeAction action, {
    bool repeat = false,
  }) => _List(
    count: 4,
    item: (context, index) => switch (index) {
      0 => _Heading(
        repeat
            ? 'Review the same ${action.label} again'
            : 'Review ${action.label}',
        widget.school.displayName,
      ),
      1 => Text(_schoolDate(context, date.day)),
      2 => Text(
        repeat
            ? 'The original action remains unconfirmed and the school entry is unchanged. You can explicitly confirm the same request once. It cannot create a second punch.'
            : 'Confirm to ${action.label} for this school day. The school server records the time.',
      ),
      _ => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FilledButton(
            onPressed: _send,
            child: Text(
              repeat
                  ? 'Confirm same ${action.label} once'
                  : 'Confirm ${action.label}',
            ),
          ),
          TextButton(
            onPressed: _reload,
            child: const Text('Back to current entry'),
          ),
        ],
      ),
    },
  );
}

class _StaffTimeHistoryPicker extends StatefulWidget {
  const _StaffTimeHistoryPicker({required this.window, required this.open});
  final StaffTimeWindow window;
  final ValueChanged<StaffTimeDate> open;

  @override
  State<_StaffTimeHistoryPicker> createState() =>
      _StaffTimeHistoryPickerState();
}

class _StaffTimeHistoryPickerState extends State<_StaffTimeHistoryPicker> {
  late final _date = TextEditingController(text: widget.window.todayInput);
  bool _invalid = false;

  void _openDay() {
    final date = StaffTimeDate.review(widget.window, _date.text);
    if (date == null) {
      setState(() => _invalid = true);
      return;
    }
    FocusScope.of(context).unfocus();
    widget.open(date);
  }

  @override
  void dispose() {
    _date.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _List(
    count: 5,
    item: (context, index) => switch (index) {
      0 => const _Heading('Read own staff time by date', 'School dates'),
      1 => Text(
        '${_labelDateRange(context, widget.window.earliest, widget.window.schoolToday)}. Earlier dates are read-only.',
      ),
      2 => TextField(
        controller: _date,
        maxLength: 10,
        decoration: const InputDecoration(
          labelText: 'School date',
          hintText: 'YYYY-MM-DD',
        ),
        keyboardType: TextInputType.datetime,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _openDay(),
        autocorrect: false,
        enableSuggestions: false,
        autofillHints: null,
      ),
      3 =>
        _invalid
            ? Semantics(
                liveRegion: true,
                child: const Text(
                  'Enter a school date within the displayed range.',
                ),
              )
            : const SizedBox.shrink(),
      _ => FilledButton(
        onPressed: _openDay,
        child: const Text('Read this date'),
      ),
    },
  );
}
