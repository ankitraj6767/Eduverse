part of 'workspace_screen.dart';

class _OperationalChecklistsView extends StatefulWidget {
  const _OperationalChecklistsView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_OperationalChecklistsView> createState() =>
      _OperationalChecklistsViewState();
}

class _OperationalChecklistsViewState
    extends State<_OperationalChecklistsView> {
  static const _notice = 'Routine completion is not safety certification.';
  RoutineTemplate? _selected, _ordering, _earlier;
  (RoutineCatalogue, AccessLease)? _configurationCatalogue;
  (RoutineTemplate, AccessLease)? _configuration;
  VoidCallback? _unregisterConfiguration;
  Timer? _configurationExpiry;
  final _configurationPane = GlobalKey<_OperationalTemplateConfigurationViewState>();
  final _earlierInput = TextEditingController();
  CancelToken? _earlierRequest;
  PastRoutineDay? _earlierDay;
  bool _showEarlierHistory = false;
  bool _earlierChecked = false;
  bool _earlierUnverified = false;
  final _orderPane = GlobalKey<_OperationalTemplateOrderViewState>();
  RoutineDayView? _history;
  ReviewedRoutineChange? _review;
  RoutineReceipt? _receipt;
  RoutineWriteIssue? _problem;
  CancelToken? _request;
  CancelToken? _closeRequest;
  ReviewedRoutineClosure? _close;
  RoutineCloseOutcome? _closeOutcome;

  Future<void> _closeFlow({RoutineDayView? pick, bool check = false}) async {
    final review = _close;
    if (_request != null ||
        _closeRequest != null ||
        (pick == null &&
            (review == null ||
                (check
                    ? _closeOutcome != RoutineCloseOutcome.uncertain
                    : _closeOutcome != null)))) {
      return;
    }
    final token = CancelToken();
    final runtime = widget.runtime;
    final school = widget.school;
    final session = runtime.session;
    final generation = session.generation;
    final epoch = session.protectedReadEpoch;
    bool current() =>
        mounted &&
        identical(widget.runtime, runtime) &&
        identical(widget.school, school) &&
        identical(_closeRequest, token) &&
        !token.isCancelled &&
        session.generation == generation &&
        session.protectedReadEpoch == epoch &&
        !session.protectedReadsSuspended;
    setState(() => _closeRequest = token);
    try {
      if (pick != null) {
        final confirmed = await runtime.directory
            .reviewOperationalRoutineClosure(school, pick, cancel: token);
        if (current()) setState(() => _close = confirmed);
      } else if (review != null) {
        final result = await (check
            ? runtime.directory.checkOperationalRoutineClosure(
                school,
                review,
                cancel: token,
              )
            : runtime.directory.closeReviewedOperationalRoutine(
                school,
                review,
                cancel: token,
              ));
        if (current()) setState(() => _closeOutcome = result);
      }
    } on DirectoryFailure catch (issue) {
      if (current()) {
        setState(
          () => _closeOutcome =
              issue.kind == DirectoryFailureKind.forbidden ||
                  issue.kind == DirectoryFailureKind.signInRequired
              ? RoutineCloseOutcome.denied
              : RoutineCloseOutcome.notSent,
        );
      }
    } catch (_) {
      if (current()) {
        setState(
          () => _closeOutcome = review?.mayHaveSent == true
              ? RoutineCloseOutcome.uncertain
              : RoutineCloseOutcome.notSent,
        );
      }
    } finally {
      if (current()) setState(() => _closeRequest = null);
    }
  }

  void _clearClose() {
    _closeRequest?.cancel();
    _closeRequest = null;
    _close = null;
    _closeOutcome = null;
  }

  Widget _closePane(BuildContext context) {
    final outcome = _closeOutcome;
    final review = _close;
    if (outcome == null && review != null) {
      return _List(
        count: 5 + review.checkedItems.length,
        item: (_, index) => switch (index) {
          0 => _Heading('Review closing this routine', review.kind.label),
          1 => Text(_schoolDay(context, review.schoolDay)),
          2 => Text('Frozen template version ${review.templateVersion}'),
          3 => const Text(
            'Closing permanently locks this exact daily checklist. It does not certify safety or send a notice.',
          ),
          _ when index < 4 + review.checkedItems.length => Text(
            '${review.checkedItems[index - 4].code.label} · Checked',
          ),
          _ => FilledButton(
            onPressed: () => _closeFlow(),
            child: const Text('Confirm close routine'),
          ),
        },
      );
    }
    final (title, body) = switch (outcome) {
      RoutineCloseOutcome.closed => (
        'Routine closure recorded',
        'The exact reviewed checklist is closed and read-only.',
      ),
      RoutineCloseOutcome.observed => (
        'This exact routine is recorded as closed',
        'The read-only check confirmed the recorded state, not which request closed it.',
      ),
      RoutineCloseOutcome.uncertain => (
        'Routine closure is unconfirmed',
        'The request may have reached the school. Check this exact record without sending another request to close it.',
      ),
      RoutineCloseOutcome.denied => (
        'Routine access could not be verified',
        'No closure outcome is available to show.',
      ),
      _ => (
        'The routine could not be verified for closure',
        'No new closure request was sent from this review.',
      ),
    };
    return _Notice(
      title,
      body,
      actions: [
        if (outcome == RoutineCloseOutcome.uncertain &&
            review?.mayHaveSent == true)
          ('Check this exact routine', () => _closeFlow(check: true)),
        if (outcome != RoutineCloseOutcome.denied)
          ('Back to current routine', _reloadDay),
        if (outcome == RoutineCloseOutcome.denied)
          ('Return to routines', _catalogue),
      ],
    );
  }

  void _forgetConfiguration() {
    _configurationExpiry?.cancel();
    _configurationExpiry = null;
    _unregisterConfiguration?.call();
    _unregisterConfiguration = null;
    _configurationCatalogue = null;
    _configuration = null;
  }

  Future<RoutineCatalogue> _loadCatalogue(CancelToken cancel) async {
    _forgetConfiguration();
    final runtime = widget.runtime;
    final school = widget.school;
    AccessLease? lease;
    if (school.canReorderRoutineTemplates) {
      // Capture the exact bearer before the existing catalogue read. If that
      // read refreshed or replaced the bearer, no configuration selection is
      // offered from its old lease. Daily and reorder-only paths are intact.
      try {
        lease = await runtime.session.access();
      } on NoWorkspaceSession {
        // Existing catalogue reader remains responsible for its failure.
      }
    }
    final catalogue = await runtime.directory.operationalRoutines(school, cancel: cancel);
    if (mounted && !cancel.isCancelled && identical(runtime, widget.runtime) &&
        identical(school, widget.school) && lease != null &&
        runtime.session.isCurrentBearer(lease)) {
      try {
        _unregisterConfiguration = runtime.session.registerAccessCleanup(lease, () {
          _configurationPane.currentState?._forget();
          _forgetConfiguration();
          if (mounted) setState(() {});
        });
        _configurationCatalogue = (catalogue, lease);
        _configurationExpiry = Timer.periodic(const Duration(seconds: 1), (_) {
          final exact = _configurationCatalogue;
          if (exact == null || !runtime.session.isCurrentBearer(exact.$2)) {
            _configurationPane.currentState?._forget();
            _forgetConfiguration();
            if (mounted) setState(() {});
          }
        });
      } on NoWorkspaceSession {
        _forgetConfiguration();
      }
    }
    return catalogue;
  }

  bool _canConfigure(RoutineCatalogue catalogue, RoutineTemplate template) {
    final selected = _configurationCatalogue;
    return selected != null && identical(selected.$1, catalogue) &&
        widget.runtime.session.isCurrentBearer(selected.$2) &&
        widget.runtime.directory.canReviewRoutineTemplateConfiguration(widget.school, template);
  }

  void _openConfiguration(RoutineCatalogue catalogue, RoutineTemplate template) {
    final selected = _configurationCatalogue;
    if (selected == null || !_canConfigure(catalogue, template)) return;
    setState(() => _configuration = (template, selected.$2));
  }

  @override
  void didUpdateWidget(covariant _OperationalChecklistsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.runtime, widget.runtime) ||
        !identical(oldWidget.school, widget.school)) {
      _forgetConfiguration();
    }
  }

  bool _back() {
    if (_configuration != null) {
      if (!(_configurationPane.currentState?._back() ?? false)) _catalogue();
      return true;
    }
    if (_earlier != null) {
      if (_showEarlierHistory) {
        _returnToEarlierDate();
      } else {
        _catalogue();
      }
      return true;
    }
    if (_ordering != null) {
      if (!(_orderPane.currentState?._back() ?? false)) _catalogue();
      return true;
    }
    if (_closeRequest != null) {
      setState(() {
        if (_close?.mayHaveSent == true) {
          _closeRequest!.cancel();
          _closeRequest = null;
          _closeOutcome = RoutineCloseOutcome.uncertain;
        } else {
          _clearClose();
        }
      });
      return true;
    }
    if (_close != null || _closeOutcome != null) {
      if (_closeOutcome == RoutineCloseOutcome.denied) {
        _catalogue();
      } else {
        _reloadDay();
      }
      return true;
    }
    if (_request != null) {
      _request?.cancel();
      setState(() {
        _request = null;
        _review = null;
        _receipt = null;
        _problem = RoutineWriteIssue.unconfirmed;
      });
      return true;
    }
    if (_history != null || _review != null) {
      _reloadDay();
      return true;
    }
    if (_selected != null) {
      _catalogue();
      return true;
    }
    return false;
  }

  void _catalogue() => setState(() {
    _forgetConfiguration();
    _clearEarlier();
    _earlier = null;
    _earlierInput.clear();
    _clearClose();
    _history = null;
    _selected = null;
    _ordering = null;
    _review = null;
    _receipt = null;
    _problem = null;
  });

  void _reloadDay() => setState(() {
    _clearClose();
    _history = null;
    _review = null;
    _receipt = null;
    _problem = null;
  });

  @override
  void dispose() {
    _forgetConfiguration();
    _clearEarlier();
    _earlierInput.dispose();
    _clearClose();
    _history = null;
    _request?.cancel();
    _review = null;
    _receipt = null;
    super.dispose();
  }

  Future<void> _save() async {
    final change = _review;
    if (_request != null || change == null) return;
    final request = CancelToken();
    final session = widget.runtime.session;
    final account = session.generation;
    final epoch = session.protectedReadEpoch;
    bool current() =>
        mounted &&
        identical(_request, request) &&
        !request.isCancelled &&
        account == session.generation &&
        epoch == session.protectedReadEpoch &&
        !session.protectedReadsSuspended;
    setState(() => _request = request);
    try {
      final receipt = await widget.runtime.directory
          .saveOperationalRoutineChange(widget.school, change, cancel: request);
      if (!current()) return;
      setState(() {
        _request = null;
        _review = null;
        _selected = change.view.template;
        _receipt = receipt;
        _problem = null;
      });
    } on RoutineWriteIssue catch (error) {
      if (!current()) return;
      _failed(error);
    } catch (_) {
      if (!current()) return;
      _failed(RoutineWriteIssue.unconfirmed);
    }
  }

  void _failed(RoutineWriteIssue issue) => setState(() {
    _request = null;
    _review = null;
    _receipt = null;
    _problem = issue;
  });

  String _schoolDay(BuildContext context, DateTime day) =>
      '${MaterialLocalizations.of(context).formatFullDate(day)} (school date)';

  @override
  Widget build(BuildContext context) {
    if (_request != null || _closeRequest != null) return const _Busy();
    if (_close != null || _closeOutcome != null) return _closePane(context);
    if (_problem case final issue?) {
      final (title, body, recheck) = switch (issue) {
        RoutineWriteIssue.denied => (
          'Routine access could not be verified',
          'Return to the current school routines before viewing or changing this checklist.',
          false,
        ),
        RoutineWriteIssue.stale => (
          'The routine changed',
          'Nothing was changed by this request. Reload the current routine before reviewing another change.',
          true,
        ),
        RoutineWriteIssue.notSent => (
          'Could not verify the routine before sending',
          'No update was sent. Reload the routine before trying a new review.',
          true,
        ),
        RoutineWriteIssue.unconfirmed => (
          'Routine change is unconfirmed',
          'The request may have reached the school. Reload the official routine; the change will not be resent.',
          true,
        ),
      };
      return Semantics(
        liveRegion: true,
        child: _Notice(
          title,
          body,
          actions: [
            if (recheck) ('Reload routine', _reloadDay),
            ('Return to routines', _catalogue),
          ],
        ),
      );
    }
    if (_configuration case (final template, final lease)) {
      return _OperationalTemplateConfigurationView(
        key: _configurationPane, school: widget.school, runtime: widget.runtime,
        template: template, lease: lease, done: _catalogue,
      );
    }
    if (_ordering case final template?) {
      return _OperationalTemplateOrderView(
        key: _orderPane,
        school: widget.school,
        runtime: widget.runtime,
        template: template,
        done: _catalogue,
      );
    }
    if (_earlier case final earlier?) {
      final day = _earlierDay;
      if (_showEarlierHistory && day != null) {
        return _historyScreen(
          template: earlier,
          date: day.schoolDay,
          previous: _returnToEarlierDate,
          previousLabel: 'Back to the past date',
          isPast: true,
          read: (after, cancel) =>
              widget.runtime.directory.pastOperationalRoutineHistory(
                widget.school,
                day,
                after: after,
                cancel: cancel,
              ),
        );
      }
      return _earlierScreen(earlier);
    }
    if (_history case final history?) {
      return _historyScreen(
        template: history.template,
        date: history.template.schoolDay,
        previous: _reloadDay,
        previousLabel: 'Back to current routine',
        read: (after, cancel) =>
            widget.runtime.directory.operationalRoutineHistory(
              widget.school,
              history,
              after: after,
              cancel: cancel,
            ),
      );
    }
    if (_review case final review?) return _reviewScreen(review);
    if (_selected case final template?) return _dayScreen(template);
    return _WorkspacePager<RoutineCatalogue, Never>(
      load: (_, cancel) => _loadCatalogue(cancel),
      signOut: widget.runtime.session.signOut,
      errorTitle: 'Operational checklists could not be verified',
      content: (catalogue, page, first, _) => _List(
        count: 4 + catalogue.templates.length,
        item: (context, index) {
          if (index == 0) {
            return _Heading(
              'Operational checklists',
              '${widget.school.displayName} · ${_schoolDay(context, catalogue.schoolDay)}',
            );
          }
          if (index == 1) return const Text(_notice);
          if (index == 2) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh routines',
            );
          }
          if (index == 3) {
            return catalogue.templates.isEmpty
                ? const Text('No school routines are configured.')
                : const SizedBox.shrink();
          }
          final template = catalogue.templates[index - 4];
          return Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(
                  title: Text(template.kind.label),
                  subtitle: Text(
                    template.active
                        ? 'View today’s routine'
                        : 'Retired · View today’s existing routine, if available',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => setState(() {
                    _forgetConfiguration();
                    _selected = template;
                  }),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _forgetConfiguration();
                    _earlier = template;
                  }),
                  child: Text('Check a past school day · ${template.kind.label}'),
                ),
                if (template.active &&
                    template.orderedCodes.length > 1 &&
                    widget.school.canReorderRoutineTemplates)
                  TextButton(
                    onPressed: () => setState(() {
                      _forgetConfiguration();
                      _ordering = template;
                    }),
                    child: Text('Reorder ${template.kind.label}'),
                  ),
                if (_canConfigure(catalogue, template))
                  TextButton(
                    onPressed: () => _openConfiguration(catalogue, template),
                    child: Text('Change items · ${template.kind.label}'),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  // Never reveal the previously cached snapshot after a denied or stale
  // history read. Keep the date input, but require an explicit new check.
  void _returnToEarlierDate() => setState(_clearEarlier);

  void _clearEarlier() {
    _showEarlierHistory = false;
    _earlierRequest?.cancel();
    _earlierRequest = null;
    _earlierDay = null;
    _earlierChecked = false;
    _earlierUnverified = false;
  }

  DateTime? _pastSchoolDay(RoutineTemplate template) {
    final input = _earlierInput.text;
    final parts = RegExp(
      r'^([0-9]{4})-([0-9]{2})-([0-9]{2})$',
    ).firstMatch(input);
    if (parts == null || parts.end != input.length) return null;
    final year = int.parse(parts[1]!);
    final month = int.parse(parts[2]!);
    final day = int.parse(parts[3]!);
    final result = DateTime.utc(year, month, day);
    return year > 0 &&
            result.month == month &&
            result.day == day &&
            result.isBefore(template.schoolDay)
        ? result
        : null;
  }

  Future<void> _checkEarlier(RoutineTemplate template) async {
    final day = _pastSchoolDay(template);
    if (_earlierRequest != null ||
        !identical(_earlier, template) ||
        day == null) {
      return;
    }
    final cancel = CancelToken();
    final runtime = widget.runtime;
    final school = widget.school;
    final generation = runtime.session.generation;
    final epoch = runtime.session.protectedReadEpoch;
    bool current() =>
        mounted &&
        identical(widget.runtime, runtime) &&
        identical(widget.school, school) &&
        identical(_earlier, template) &&
        identical(_earlierRequest, cancel) &&
        !cancel.isCancelled &&
        runtime.session.generation == generation &&
        runtime.session.protectedReadEpoch == epoch &&
        !runtime.session.protectedReadsSuspended;
    setState(() {
      _clearEarlier();
      _earlierRequest = cancel;
    });
    try {
      final result = await runtime.directory.pastOperationalRoutineDay(
        school,
        template,
        day,
        cancel: cancel,
      );
      if (!current()) return;
      setState(() {
        _earlierRequest = null;
        _earlierChecked = true;
        _earlierDay = result;
      });
    } catch (_) {
      if (!current()) return;
      setState(() {
        _earlierRequest = null;
        _earlierUnverified = true;
      });
    }
  }

  Widget _earlierScreen(RoutineTemplate template) {
    final verified = _earlierDay;
    final result = verified?.day;
    final rows = result?.items ?? const <RoutineItem>[];
    final runtime = widget.runtime;
    final school = widget.school;
    final session = runtime.session;
    final generation = session.generation;
    final epoch = session.protectedReadEpoch;
    return _List(
      count: 6 + rows.length + (verified == null ? 0 : 1),
      item: (context, index) => switch (index) {
        0 => _Heading('Past school-day checklist', template.kind.label),
        1 => Text(
          'Choose a date before ${_schoolDay(context, template.schoolDay)}. '
          'Past checklists are read-only.',
        ),
        2 => TextField(
          controller: _earlierInput,
          decoration: const InputDecoration(
            labelText: 'School date (YYYY-MM-DD)',
          ),
          onChanged: (_) => setState(_clearEarlier),
        ),
        3 => FilledButton(
          onPressed: _earlierRequest == null && _pastSchoolDay(template) != null
              ? () => _checkEarlier(template)
              : null,
          child: const Text('Check recorded checklist'),
        ),
        4 => Semantics(
          liveRegion: true,
          child: Text(
            _earlierRequest != null
                ? 'Checking this school date.'
                : _earlierUnverified
                ? 'This checklist could not be verified. No record is shown.'
                : result != null
                ? 'Frozen template version ${result.templateVersion} · '
                      '${result.closed ? 'Closed' : 'Not closed'}'
                : _earlierChecked
                ? 'No routine was opened for this exact school date.'
                : _notice,
          ),
        ),
        5 => TextButton(
          onPressed: _catalogue,
          child: const Text('Back to routines'),
        ),
        6 when verified != null => TextButton(
          onPressed: () {
            if (!mounted ||
                !identical(widget.runtime, runtime) ||
                !identical(widget.school, school) ||
                !identical(_earlier, template) ||
                !identical(_earlierDay, verified) ||
                !school.canReadOperationalChecklists ||
                session.phase != SessionPhase.signedIn ||
                session.protectedReadsSuspended ||
                session.generation != generation ||
                session.protectedReadEpoch != epoch) {
              return;
            }
            setState(() => _showEarlierHistory = true);
          },
          child: const Text('View recorded item changes for this date'),
        ),
        _ => ListTile(
          title: Text(rows[index - 7].code.label),
          subtitle: Text(rows[index - 7].checked ? 'Checked' : 'Not checked'),
        ),
      },
    );
  }

  Widget _dayScreen(
    RoutineTemplate template,
  ) => _WorkspacePager<({RoutineDayView? view}), Never>(
    load: (_, cancel) async {
      try {
        final current = await widget.runtime.directory.operationalRoutineDay(
          widget.school,
          template,
          receipt: _receipt,
          cancel: cancel,
        );
        return (view: current);
      } on DirectoryFailure catch (error) {
        if (error.kind != DirectoryFailureKind.invalidDate) rethrow;
        return (view: null);
      }
    },
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Current routine could not be loaded',
    content: (result, page, first, _) {
      final view = result.view;
      if (view == null) {
        return _Notice(
          'School date changed',
          'Return to the current school day before opening a routine.',
          actions: [('Return to routines', _catalogue)],
        );
      }
      final day = view.day;
      final rows = day?.items ?? const <RoutineItem>[];
      final mayClose =
          widget.school.canCloseOperationalRoutine &&
          ReviewedRoutineClosure.isEligible(view);
      return _List(
        count: 6 + rows.length + (mayClose ? 1 : 0),
        item: (context, index) {
          if (index == 0) {
            return _Heading(
              view.template.kind.label,
              _schoolDay(context, view.template.schoolDay),
            );
          }
          if (index == 1) return const Text(_notice);
          if (index == 2) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh routine',
            );
          }
          if (index == 3) {
            if (day == null) {
              return Text(
                view.template.active
                    ? 'Not started for this school day.'
                    : 'Retired. No routine was started for this school day.',
              );
            }
            return Text(
              '${day.closed ? 'Closed · Read-only' : 'Open'}'
              ' · Frozen template version ${day.templateVersion}',
            );
          }
          if (index == 4) {
            final review = ReviewedRoutineChange.start(view);
            return review == null
                ? const SizedBox.shrink()
                : Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton(
                      onPressed: () => setState(() => _review = review),
                      child: const Text('Review start routine'),
                    ),
                  );
          }
          if (index == 5) {
            return day == null
                ? const SizedBox.shrink()
                : Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton(
                      onPressed: () => setState(() => _history = view),
                      child: const Text('View recorded item changes'),
                    ),
                  );
          }
          if (index == 6 + rows.length && mayClose) {
            return Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                onPressed: () => _closeFlow(pick: view),
                child: const Text('Review close routine'),
              ),
            );
          }
          final item = rows[index - 6];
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
                      item.code.label,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  Text(item.checked ? 'Checked' : 'Not checked'),
                  if (view.canEdit)
                    OutlinedButton(
                      onPressed: () => setState(
                        () =>
                            _review = ReviewedRoutineChange.change(view, item),
                      ),
                      child: Text(
                        item.checked
                            ? 'Review undo · ${item.code.label}'
                            : 'Review check · ${item.code.label}',
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      );
    },
  );

  Widget _historyScreen({
    required RoutineTemplate template,
    required DateTime date,
    required VoidCallback previous,
    required String previousLabel,
    bool isPast = false,
    required Future<RoutineHistoryPage> Function(
      RoutineHistoryCursor?,
      CancelToken,
    ) read,
  }) => _WorkspacePager<({RoutineHistoryPage? history}), RoutineHistoryCursor>(
    load: (after, cancel) async {
      try {
        return (
          history: await read(after, cancel),
        );
      } on DirectoryFailure catch (error) {
        if (error.kind == DirectoryFailureKind.signInRequired) rethrow;
        return (history: null);
      }
    },
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Recorded item changes could not be loaded',
    content: (result, page, _, next) {
      final history = result.history;
      if (history == null) {
        return Semantics(
          liveRegion: true,
          child: _Notice(
            'Recorded item changes could not be verified',
            isPast
                ? 'Recheck this school day to see whether its history is '
                      'available. This view does not change checklist items.'
                : 'Reopen the current routine to check its available history. '
                      'This view does not change checklist items.',
            actions: [(previousLabel, previous)],
          ),
        );
      }
      return _List(
        count: history.changes.length + 3,
        item: (context, index) {
          if (index == 0) {
            return _Heading(
              'Recorded item changes',
              '${template.kind.label} · ${_schoolDay(context, date)}',
              announceTitle: true,
            );
          }
          if (index == 1) {
            return Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                onPressed: previous,
                child: Text(previousLabel),
              ),
            );
          }
          if (index == history.changes.length + 2) {
            return _WorkspacePageEnd(
              page: page,
              empty: history.changes.isEmpty
                  ? 'No item checks or undos were recorded.'
                  : null,
              onNext: history.next == null ? null : () => next(history.next!),
            );
          }
          final change = history.changes[index - 2];
          return Card(
            child: ListTile(
              title: Text(change.code.label),
              subtitle: Text(
                '${change.checked ? 'Checked' : 'Undone'} · Revision ${change.revision}',
              ),
            ),
          );
        },
      );
    },
  );

  Widget _reviewScreen(ReviewedRoutineChange review) {
    final item = review.item;
    final markUndo = item?.checked == true;
    final intent = item == null
        ? 'Start today’s routine'
        : markUndo
        ? 'Undo checked item'
        : 'Mark item checked';
    return _List(
      count: 5,
      item: (context, index) => switch (index) {
        0 => _Heading('Review routine change', review.view.template.kind.label),
        1 => Text(_schoolDay(context, review.view.template.schoolDay)),
        2 =>
          item == null
              ? const Text(
                  'Start this routine using the current configured template.',
                )
              : Text(
                  '${item.code.label}: ${markUndo ? 'Checked → Not checked' : 'Not checked → Checked'}',
                ),
        3 => const Text(_notice),
        _ => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FilledButton(onPressed: _save, child: Text('Confirm: $intent')),
            TextButton(
              onPressed: _reloadDay,
              child: const Text('Back to current routine'),
            ),
          ],
        ),
      },
    );
  }
}
