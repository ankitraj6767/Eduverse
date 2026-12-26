part of 'workspace_screen.dart';

class _OwnStaffFollowupsView extends StatefulWidget {
  const _OwnStaffFollowupsView({
    super.key,
    required this.school,
    required this.runtime,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_OwnStaffFollowupsView> createState() => _OwnStaffFollowupsViewState();
}

enum _FollowupCreationStage {
  preparing,
  editor,
  review,
  sending,
  unknown,
  exactRetry,
  checking,
  recorded,
  notSent,
  stale,
  denied,
  unconfirmed,
}

class _OwnStaffFollowupsViewState extends State<_OwnStaffFollowupsView> {
  StaffFollowupState? _filter;
  StaffFollowupRecord? _selected;

  final _completionPane = GlobalKey<_StaffFollowupCompletionViewState>();
  StaffFollowupRecord? _completionRecord;
  _FollowupTerminalIntent? _terminalIntent;
  bool _completionReviewBlocked = false;

  bool get _canReviewCompletion {
    final session = widget.runtime.session;
    return !_completionReviewBlocked &&
        widget.school.canReadOwnStaffFollowups &&
        session.phase == SessionPhase.signedIn &&
        !session.protectedReadsSuspended;
  }

  void _startCompletion(
    StaffFollowupRecord selection,
    StaffFollowupRecord exact,
    _FollowupTerminalIntent intent,
  ) {
    if (!mounted ||
        !identical(_selected, selection) ||
        !_canReviewCompletion ||
        _completionRecord != null ||
        _stage != null ||
        exact.state != StaffFollowupState.open) {
      return;
    }
    setState(() {
      _completionRecord = exact;
      _terminalIntent = intent;
    });
  }

  void _leaveCompletion(bool unresolved, {bool keepDetail = false}) {
    if (!mounted || _completionRecord == null) return;
    setState(() {
      _completionRecord = null;
      _terminalIntent = null;
      if (unresolved) {
        _completionReviewBlocked = true;
        if (!keepDetail) {
          _selected = null;
          _filter = null;
        }
      }
    });
  }

  _FollowupCreationStage? _stage;
  CancelToken? _creation;
  int? _generation;
  int? _epoch;
  StaffFollowupCreateWindow? _window;
  ReviewedStaffFollowupCreate? _review;
  StaffFollowupCreateResult? _recorded;
  StaffFollowupKind? _kind;
  StaffFollowupPriority? _priority;
  final _due = TextEditingController();
  final _dueFocus = FocusNode();
  String? _validation;
  bool _leaveWarning = false;
  bool _attemptMayHaveSent = false;
  bool _abandoned = false;

  Timer? _observationExpiry;
  bool _observingCreation = false;
  bool get _observationStale =>
      (_stage == _FollowupCreationStage.unknown || _observingCreation) && !(_review?.observationCurrent ?? false) ||
      _stage == _FollowupCreationStage.recorded && !(_recorded?.isCurrent ?? false);
  void _retireObservationIfStale() {
    final stale = _observationStale;
    if (stale) {
      _observingCreation = false;
      _review = null; _recorded?.forget(); _recorded = null; _window = null;
      _kind = null; _priority = null; _due.clear();
      _stage = _FollowupCreationStage.unconfirmed;
      _attemptMayHaveSent = true;
      _observationExpiry?.cancel(); _observationExpiry = null;
    }
  }
  void _watchObservation() {
    _observationExpiry?.cancel();
    _observationExpiry = Timer.periodic(const Duration(seconds:1), (_) {
      if (!mounted) return;
      if (_stage != _FollowupCreationStage.unknown && _stage != _FollowupCreationStage.recorded && _stage != _FollowupCreationStage.checking) {
        _observationExpiry?.cancel(); _observationExpiry = null;
        return;
      }
      if (_observationStale) {
        setState(_retireObservationIfStale);
      }
    });
  }

  void _forgetCreation({bool clearInput = true}) {
    _observationExpiry?.cancel(); _observationExpiry=null;
    _observingCreation=false;
    _recorded?.forget();
    _creation?.cancel();
    _creation = null;
    _stage = null;
    _generation = null;
    _epoch = null;
    _window = null;
    _review = null;
    _recorded = null;
    _kind = null;
    _priority = null;
    _validation = null;
    _leaveWarning = false;
    _attemptMayHaveSent = false;
    if (clearInput) _due.clear();
  }

  bool _createCurrent(CancelToken lifetime) {
    final session = widget.runtime.session;
    return mounted &&
        identical(_creation, lifetime) &&
        !lifetime.isCancelled &&
        widget.school.canReadOwnStaffFollowups &&
        session.phase == SessionPhase.signedIn &&
        !session.protectedReadsSuspended &&
        session.generation == _generation &&
        session.protectedReadEpoch == _epoch;
  }

  bool _back() {
    if (_completionRecord != null) {
      final pane = _completionPane.currentState;
      if (pane != null) {
        pane._requestExit();
      } else {
        _leaveCompletion(false);
      }
      return true;
    }
    if (_stage != null) {
      if (_leaveWarning) {
        setState(() => _leaveWarning = false);
      } else if (_attemptMayHaveSent) {
        setState(() => _leaveWarning = true);
      } else {
        setState(_forgetCreation);
      }
      return true;
    }
    if (_selected == null) return false;
    setState(() => _selected = null);
    return true;
  }

  @override
  void didUpdateWidget(covariant _OwnStaffFollowupsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.runtime != widget.runtime ||
        oldWidget.school.id != widget.school.id ||
        oldWidget.school.canReadOwnStaffFollowups !=
            widget.school.canReadOwnStaffFollowups) {
      _selected = null;
      _completionRecord = null;
      _terminalIntent = null;
      _completionReviewBlocked = false;
      _abandoned = false;
      _forgetCreation();
    }
  }

  @override
  void dispose() {
    // WorkspaceLifecycle discards the protected subtree on relock/resume.
    _selected = null;
    _completionRecord = null;
    _terminalIntent = null;
    _forgetCreation(clearInput: false);
    _due.dispose();
    _dueFocus.dispose();
    super.dispose();
  }

  Future<void> _startCreation() async {
    if (_stage != null ||
        _selected != null ||
        _completionRecord != null ||
        _abandoned ||
        !widget.school.canReadOwnStaffFollowups) {
      return;
    }
    final session = widget.runtime.session;
    if (session.phase != SessionPhase.signedIn ||
        session.protectedReadsSuspended) {
      return;
    }
    final lifetime = CancelToken();
    setState(() {
      _creation = lifetime;
      _generation = session.generation;
      _epoch = session.protectedReadEpoch;
      _stage = _FollowupCreationStage.preparing;
    });
    try {
      final window = await widget.runtime.directory
          .prepareOwnStaffFollowupCreate(widget.school, lifetime: lifetime);
      if (!_createCurrent(lifetime)) return;
      setState(() {
        _window = window;
        _stage = _FollowupCreationStage.editor;
      });
    } on DirectoryFailure catch (error) {
      if (!_createCurrent(lifetime)) return;
      setState(() {
        _stage = switch (error.kind) {
          DirectoryFailureKind.forbidden ||
          DirectoryFailureKind.signInRequired => _FollowupCreationStage.denied,
          _ => _FollowupCreationStage.notSent,
        };
      });
    } catch (_) {
      if (!_createCurrent(lifetime)) return;
      setState(() => _stage = _FollowupCreationStage.notSent);
    }
  }

  void _reviewCreation() {
    final token = _creation;
    final window = _window;
    if (_stage != _FollowupCreationStage.editor ||
        token == null ||
        !_createCurrent(token) ||
        window == null) {
      return;
    }
    final kind = _kind;
    final priority = _priority;
    if (kind == null || priority == null) {
      setState(
        () => _validation = 'Choose a category and priority before reviewing.',
      );
      return;
    }
    final review = ReviewedStaffFollowupCreate.review(
      window,
      kind: kind,
      priority: priority,
      dueOn: _due.text,
    );
    if (review == null) {
      setState(
        () => _validation =
            'Enter a valid school date in the displayed range (YYYY-MM-DD).',
      );
      _dueFocus.requestFocus();
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _review = review;
      _validation = null;
      _stage = _FollowupCreationStage.review;
    });
  }

  Future<void> _confirmCreation(_FollowupCreationStage from) async {
    final token = _creation;
    final review = _review;
    if (_stage != from ||
        _leaveWarning ||
        token == null ||
        !_createCurrent(token) ||
        review == null) {
      return;
    }
    final school = widget.school;
    final directory = widget.runtime.directory;
    final observing = from == _FollowupCreationStage.unknown;
    bool stillCurrent() => _createCurrent(token) && (!observing || (_observingCreation && identical(_review,review)));
    setState(() {
      _observingCreation = observing;
      _recorded?.forget();
      _recorded = null;
      // A denial can arrive either before dispatch or after the write.
      // The presentation stage alone cannot distinguish those outcomes.
      if (from != _FollowupCreationStage.exactRetry) _attemptMayHaveSent = true;
      _stage = from != _FollowupCreationStage.review
          ? _FollowupCreationStage.checking
          : _FollowupCreationStage.sending;
    });
    try {
      final verified = await (switch (from) {
        _FollowupCreationStage.review =>
          directory.createReviewedOwnStaffFollowup(school, review),
        _FollowupCreationStage.unknown =>
          directory.observeReviewedOwnStaffFollowupCreation(school, review),
        _FollowupCreationStage.exactRetry =>
          directory.checkReviewedOwnStaffFollowup(school, review),
        _ => throw StateError('Unsupported follow-up action'),
      });
      if (!stillCurrent() || !verified.isCurrent) { verified.forget(); return; }
      setState(() {
        _observingCreation = false;
        _stage = _FollowupCreationStage.recorded;
        _attemptMayHaveSent = false;
        _leaveWarning = false;
        _recorded = verified;
        if (from == _FollowupCreationStage.unknown) _watchObservation();
        _review = null;
        _window = null;
        _kind = null;
        _priority = null;
        _due.clear();
      });
    } on StaffFollowupCreateIssue catch (error) {
      if (!stillCurrent()) return;
      setState(() {
        _observingCreation = false;
        if (error == StaffFollowupCreateIssue.notSent &&
            from == _FollowupCreationStage.review) {
          _attemptMayHaveSent = false;
          _leaveWarning = false;
        }
        _stage = switch (error) {
          StaffFollowupCreateIssue.denied => _FollowupCreationStage.denied,
          StaffFollowupCreateIssue.stale => _FollowupCreationStage.stale,
          StaffFollowupCreateIssue.notSent => _FollowupCreationStage.notSent,
          StaffFollowupCreateIssue.observeRecordedOperation =>
            _FollowupCreationStage.unknown,
          StaffFollowupCreateIssue.checkExactFollowup =>
            _FollowupCreationStage.exactRetry,
          StaffFollowupCreateIssue.unconfirmed =>
            _FollowupCreationStage.unconfirmed,
        };
        if (_stage == _FollowupCreationStage.unknown) _watchObservation();
        if (_stage != _FollowupCreationStage.unknown &&
            _stage != _FollowupCreationStage.exactRetry) {
          _review = null;
          _window = null;
          _kind = null;
          _priority = null;
          _due.clear();
        }
        if (_stage == _FollowupCreationStage.denied) _leaveWarning = false;
      });
    } catch (_) {
      if (!stillCurrent()) return;
      setState(() {
        _observingCreation = false;
        _stage = _FollowupCreationStage.unconfirmed;
        _review = null;
        _window = null;
        _kind = null;
        _priority = null;
        _due.clear();
      });
    }
  }

  String _day(DateTime day) => day.toIso8601String().substring(0, 10);

  Widget _createContent(_FollowupCreationStage stage) {
    _retireObservationIfStale();
    stage = _stage ?? stage;
    final token = _creation;
    if (token == null || !_createCurrent(token)) {
      return const _Heading(
        'Follow-up unavailable',
        'Current access could not be verified.',
      );
    }
    final school = widget.school;
    final window = _window;
    final review = _review;
    final receipt = _recorded;
    final items = <Widget>[
      if (_leaveWarning) ...[
        _Heading(
          'Leave this follow-up?',
          school.displayName,
          announceTitle: true,
        ),
        const Text(
          'The follow-up may already be recorded. Leaving does not undo the request. Check your existing follow-ups before starting another.',
        ),
        OutlinedButton(
          onPressed: () {
            if (_createCurrent(token) && _leaveWarning) {
              setState(() => _leaveWarning = false);
            }
          },
          child: const Text('Stay here'),
        ),
        FilledButton(
          onPressed: () {
            if (!_createCurrent(token) ||
                !_leaveWarning ||
                !_attemptMayHaveSent) {
              return;
            }
            setState(() {
              _abandoned = true;
              _filter = null;
              _forgetCreation();
            });
          },
          child: const Text('Leave and check my follow-ups'),
        ),
      ] else ...[
        _Heading(
          switch (stage) {
            _FollowupCreationStage.editor => 'New private follow-up',
            _FollowupCreationStage.review => 'Review private follow-up',
            _FollowupCreationStage.recorded =>
              receipt!.disposition == StaffFollowupCreateDisposition.recorded
                  ? 'Follow-up recorded'
                  : 'This follow-up was already recorded',
            _FollowupCreationStage.denied => 'Follow-up unavailable',
            _ => 'Private follow-up',
          },
          school.displayName,
          announceTitle: true,
        ),
        if (stage == _FollowupCreationStage.preparing)
          Semantics(
            liveRegion: true,
            child: const Text('Checking the school date and access.'),
          ),
        if (stage == _FollowupCreationStage.editor && window != null) ...[
          Text(
            'School date: ${_day(window.schoolToday)}. School time zone: ${window.timezone}.',
          ),
          const Text('Category'),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final choice in StaffFollowupKind.values)
                ChoiceChip(
                  label: Text(choice.label),
                  selected: _kind == choice,
                  onSelected: (selected) => setState(() {
                    _kind = selected ? choice : null;
                    _validation = null;
                  }),
                ),
            ],
          ),
          const Text('Priority'),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final choice in StaffFollowupPriority.values)
                ChoiceChip(
                  label: Text(choice.label),
                  selected: _priority == choice,
                  onSelected: (selected) => setState(() {
                    _priority = selected ? choice : null;
                    _validation = null;
                  }),
                ),
            ],
          ),
          Text(
            'Choose a due date from ${_day(window.schoolToday)} through ${_day(window.latestDueOn)}, inclusive.',
          ),
          TextField(
            controller: _due,
            focusNode: _dueFocus,
            maxLength: 10,
            decoration: const InputDecoration(
              labelText: 'Due school date',
              hintText: 'YYYY-MM-DD',
            ),
            keyboardType: TextInputType.datetime,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _reviewCreation(),
            autocorrect: false,
            enableSuggestions: false,
            autofillHints: null,
          ),
          if (_validation case final error?)
            Semantics(liveRegion: true, child: Text(error)),
          FilledButton(
            onPressed: _reviewCreation,
            child: const Text('Review follow-up'),
          ),
        ],
        if (stage == _FollowupCreationStage.review && review != null) ...[
          Text('Category: ${review.kind.label}'),
          Text('Priority: ${review.priority.label}'),
          Text('Due school date: ${_day(review.dueOn)}'),
          Text('School date: ${_day(review.window.schoolToday)}'),
          Text('School time zone: ${review.window.timezone}'),
          FilledButton(
            onPressed: () => _confirmCreation(_FollowupCreationStage.review),
            child: const Text('Create follow-up'),
          ),
          OutlinedButton(
            onPressed: () {
              if (_stage != _FollowupCreationStage.review ||
                  !_createCurrent(token)) {
                return;
              }
              setState(() {
                _review = null;
                _stage = _FollowupCreationStage.editor;
              });
            },
            child: const Text('Edit choices'),
          ),
        ],
        if (stage == _FollowupCreationStage.sending)
          Semantics(
            liveRegion: true,
            child: const Text('Saving and checking the follow-up.'),
          ),
        if (stage == _FollowupCreationStage.checking)
          Semantics(
            liveRegion: true,
            child: const Text('Checking this exact follow-up.'),
          ),
        if (stage == _FollowupCreationStage.unknown ||
            stage == _FollowupCreationStage.unconfirmed)
          Semantics(
            liveRegion: true,
            child: const Text(
              'We could not confirm whether this follow-up was recorded.',
            ),
          ),
        if (stage == _FollowupCreationStage.unknown) ...[
          const Text(
            'This checks the original operation without sending it again. An unavailable observation does not prove that it was not recorded.',
          ),
          FilledButton(
            onPressed: () => _confirmCreation(_FollowupCreationStage.unknown),
            child: const Text('Check whether this follow-up was recorded'),
          ),
        ],
        if (stage == _FollowupCreationStage.exactRetry) ...[
          Semantics(
            liveRegion: true,
            child: const Text(
              'The exact follow-up could not yet be verified. Checking again does not send it again.',
            ),
          ),
          FilledButton(
            onPressed: () =>
                _confirmCreation(_FollowupCreationStage.exactRetry),
            child: const Text('Check this exact follow-up'),
          ),
        ],
        if (stage == _FollowupCreationStage.denied)
          Semantics(
            liveRegion: true,
            child: const Text(
              'Current access could not be verified. No follow-up will be shown here.',
            ),
          ),
        if (stage == _FollowupCreationStage.notSent)
          Semantics(
            liveRegion: true,
            child: const Text(
              'This request was not sent. Check the current school dates and access before reviewing again.',
            ),
          ),
        if (stage == _FollowupCreationStage.stale)
          Semantics(
            liveRegion: true,
            child: const Text(
              'The reviewed school information could not be accepted. This follow-up was not confirmed. Check your existing follow-ups before reviewing again.',
            ),
          ),
        if (stage == _FollowupCreationStage.recorded && receipt != null)
          _FollowupCard(receipt.record),
        OutlinedButton(
          onPressed: _back,
          child: const Text('Back to my follow-ups'),
        ),
      ],
    ];
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: ListView(
          key: ValueKey((stage, _leaveWarning)),
          padding: const EdgeInsets.all(20),
          children: [
            for (final item in items)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: item),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    if (!school.canReadOwnStaffFollowups) {
      return const _Heading(
        'Follow-up unavailable',
        'Current access could not be verified.',
      );
    }
    if (_completionRecord case final record?) {
      return _StaffFollowupCompletionView(
        key: _completionPane,
        school: school,
        runtime: runtime,
        selected: record,
        intent: _terminalIntent!,
        leave: _leaveCompletion,
        leaveObservedOpen: () => _leaveCompletion(true, keepDetail: true),
      );
    }
    if (_stage case final stage?) return _createContent(stage);
    final selected = _selected;
    if (selected != null) {
      return _WorkspacePager<StaffFollowupRecord, Never>(
        load: (_, cancel) =>
            runtime.directory.readVerifiedOwnStaffFollowupDetail(
              school,
              selected,
              cancel: cancel,
            ),
        signOut: runtime.session.signOut,
        errorTitle: 'The exact follow-up could not be verified',
        content: (record, _, refresh, _) {
          final canReview =
              _canReviewCompletion &&
              selected.state == StaffFollowupState.open &&
              record.state == StaffFollowupState.open;
          final blockedOpen =
              _completionReviewBlocked &&
              record.state == StaffFollowupState.open;
          return _List(
            count: canReview ? 6 : (blockedOpen ? 5 : 4),
            item: (context, index) => switch (index) {
              0 => _Heading('My follow-up details', school.displayName),
              1 => _FollowupCard(record),
              2 => const Text(
                'This is your private operational record. Its status is not evidence that a check was independently verified.',
              ),
              3 => Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  onPressed: refresh,
                  child: const Text('Refresh exact follow-up'),
                ),
              ),
              _ when blockedOpen => Semantics(
                liveRegion: true,
                child: const Text(
                  'Completion review is paused for this visit while an earlier update is unconfirmed. Dismissal is paused too.',
                ),
              ),
              4 => Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton(
                  onPressed: () => _startCompletion(
                    selected,
                    record,
                    _FollowupTerminalIntent.complete,
                  ),
                  child: Text(_FollowupTerminalIntent.complete.reviewLabel),
                ),
              ),
              _ => Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  onPressed: () => _startCompletion(
                    selected,
                    record,
                    _FollowupTerminalIntent.dismiss,
                  ),
                  child: Text(_FollowupTerminalIntent.dismiss.reviewLabel),
                ),
              ),
            },
          );
        },
      );
    }
    final filter = _filter;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Semantics(
            label: 'Filter my follow-ups by recorded state',
            child: Wrap(
              spacing: 8,
              children: [
                for (final choice in [null, ...StaffFollowupState.values])
                  ChoiceChip(
                    label: Text(choice?.label ?? 'All states'),
                    selected: filter == choice,
                    onSelected: (change) {
                      if (change) setState(() => _filter = choice);
                    },
                  ),
              ],
            ),
          ),
        ),
        if (_completionReviewBlocked)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Semantics(
              liveRegion: true,
              child: const Text(
                'The previous update may already be recorded. Check your follow-ups before trying again in a new visit.',
              ),
            ),
          ),
        Expanded(
          child: KeyedSubtree(
            key: ValueKey(('own-followups', filter)),
            child: _WorkspacePager<StaffFollowupPage, StaffFollowupCursor>(
              load: (after, cancel) => runtime.directory.ownStaffFollowups(
                school,
                state: filter,
                after: after,
                cancel: cancel,
              ),
              signOut: runtime.session.signOut,
              errorTitle: 'My follow-ups could not be verified',
              content: (data, page, first, next) => _List(
                count: data.records.length + 4,
                item: (context, index) {
                  if (index == 0) {
                    return _Heading(
                      'My operational follow-ups',
                      school.displayName,
                    );
                  }
                  if (index == 1) {
                    return _WorkspacePageStart(
                      page: page,
                      first: first,
                      label: 'Refresh my follow-ups',
                    );
                  }
                  if (index == 2) {
                    return _abandoned
                        ? Semantics(
                            liveRegion: true,
                            child: const Text(
                              'The previous request may already be recorded. Check these follow-ups before starting another.',
                            ),
                          )
                        : Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: FilledButton(
                              onPressed: _startCreation,
                              child: const Text('New follow-up'),
                            ),
                          );
                  }
                  if (index == data.records.length + 3) {
                    return _WorkspacePageEnd(
                      page: page,
                      empty: data.records.isEmpty
                          ? (page == 1
                                ? 'No follow-ups match this view.'
                                : 'No more matching follow-ups.')
                          : null,
                      onNext: data.next == null ? null : () => next(data.next!),
                    );
                  }
                  final row = data.records[index - 3];
                  return _FollowupCard(
                    row,
                    open: () => setState(() => _selected = row),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FollowupCard extends StatelessWidget {
  const _FollowupCard(this.record, {this.open});

  final StaffFollowupRecord record;
  final VoidCallback? open;

  @override
  Widget build(BuildContext context) {
    final due = MaterialLocalizations.of(context).formatFullDate(record.dueOn);
    return Card(
      child: ListTile(
        title: Text(record.kind.label),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Recorded state: ${record.state.label}'),
            Text('Priority: ${record.priority.label}'),
            Text('Due school date: $due'),
            Text('Recorded time zone: ${record.recordedZone}'),
          ],
        ),
        trailing: open == null ? null : const Icon(Icons.chevron_right),
        onTap: open,
      ),
    );
  }
}
