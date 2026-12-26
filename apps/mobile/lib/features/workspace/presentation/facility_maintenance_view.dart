part of 'workspace_screen.dart';

enum _FacilityMaintenanceStage { history, compose, review, detail, cancel }

class _FacilityMaintenanceView extends StatefulWidget {
  const _FacilityMaintenanceView({
    required this.school,
    required this.runtime,
    required this.room,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final PrivateFacility room;

  @override
  State<_FacilityMaintenanceView> createState() =>
      _FacilityMaintenanceViewState();
}

class _FacilityMaintenanceViewState extends State<_FacilityMaintenanceView> {
  final _summary = TextEditingController();
  _FacilityMaintenanceStage _stage = _FacilityMaintenanceStage.history;
  FacilityMaintenanceKind? _kind;
  PrivateFacility? _reviewRoom;
  ReviewedMaintenanceReport? _report;
  OwnFacilityMaintenanceRequest? _record;
  MaintenanceWriteIssue? _issue;
  CancelToken? _pending;
  bool _invalid = false;
  String? _confirmed;
  ReviewedMaintenanceReport? _observation;
  Timer? _observationTimer;
  bool _checkingObservation = false, _reportUnknown = false;

  void _retireObservation() {
    _observationTimer?.cancel();
    _observationTimer = null;
    _observation?.forgetObservation();
    _observation = null;
    if (_checkingObservation) {
      _pending?.cancel();
      _pending = null;
      _checkingObservation = false;
    }
  }

  bool _watchObservation() {
    final review = _observation;
    if (review == null || review.observationCurrent) return false;
    _retireObservation();
    _issue = MaintenanceWriteIssue.unconfirmed;
    return true;
  }

  @override
  void dispose() {
    _pending?.cancel();
    _retireObservation();
    _summary.dispose();
    _report = null;
    _record = null;
    super.dispose();
  }

  void _clearReport() {
    _summary.clear();
    _kind = null;
    _reviewRoom = null;
    _report = null;
    _invalid = false;
  }

  void _reloadHistory() => setState(() {
    _retireObservation();
    _reportUnknown = false;
    _clearReport();
    _issue = null;
    _confirmed = null;
    _record = null;
    _stage = _FacilityMaintenanceStage.history;
  });

  bool _back() {
    if (_pending != null) {
      _pending?.cancel();
      setState(() {
        _pending = null;
        _reportUnknown = _reportUnknown || _checkingObservation ||
            _stage == _FacilityMaintenanceStage.review;
        _retireObservation();
        _clearReport();
        _record = null;
        _issue = MaintenanceWriteIssue.unconfirmed;
      });
      return true;
    }
    if (_confirmed != null || _issue != null || _observation != null) {
      _reloadHistory();
      return true;
    }
    if (_stage == _FacilityMaintenanceStage.history) return false;
    setState(() {
      switch (_stage) {
        case _FacilityMaintenanceStage.history:
          break;
        case _FacilityMaintenanceStage.compose:
          _clearReport();
          _stage = _FacilityMaintenanceStage.history;
        case _FacilityMaintenanceStage.review:
          _report = null;
          _stage = _FacilityMaintenanceStage.compose;
        case _FacilityMaintenanceStage.detail:
          _record = null;
          _stage = _FacilityMaintenanceStage.history;
        case _FacilityMaintenanceStage.cancel:
          _stage = _FacilityMaintenanceStage.detail;
      }
    });
    return true;
  }

  void _review() {
    final kind = _kind;
    final room = _reviewRoom;
    final review = kind == null || room == null
        ? null
        : ReviewedMaintenanceReport.review(room, kind, _summary.text);
    if (review == null) {
      setState(() => _invalid = true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _invalid = false;
      _report = review;
      _stage = _FacilityMaintenanceStage.review;
    });
  }

  Future<void> _send() async {
    if (_pending != null || _issue != null || _confirmed != null) return;
    final report = _report;
    final record = _record;
    final reporting = _stage == _FacilityMaintenanceStage.review;
    if (reporting
        ? report == null
        : (_stage != _FacilityMaintenanceStage.cancel || record == null)) {
      return;
    }
    final token = CancelToken();
    final runtime = widget.runtime;
    final session = runtime.session;
    final epoch = session.protectedReadEpoch;
    final generation = session.generation;
    setState(() {
      _pending = token;
      _clearReport();
      _record = null;
    });
    bool current() =>
        mounted &&
        identical(_pending, token) &&
        !token.isCancelled &&
        session.generation == generation &&
        session.protectedReadEpoch == epoch &&
        !session.protectedReadsSuspended;
    try {
      if (reporting) {
        await runtime.directory.submitReviewedFacilityMaintenance(
          widget.school,
          report!,
          cancel: token,
        );
      } else {
        await runtime.directory.cancelReviewedFacilityMaintenance(
          widget.school,
          widget.room,
          record!,
          cancel: token,
        );
      }
      if (!current()) return;
      setState(() {
        _pending = null;
        _confirmed = reporting
            ? 'Maintenance report confirmed'
            : 'Cancellation confirmed';
      });
    } on MaintenanceWriteFailure catch (error) {
      if (current()) {
        setState(() {
          _pending = null;
          _issue = error.issue;
          if (reporting && error.issue == MaintenanceWriteIssue.unconfirmed) {
            _reportUnknown = true;
            if (report!.canObserve) {
              _observation = report;
              _observationTimer?.cancel();
              _observationTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
                if (mounted && _watchObservation()) setState(() {});
              });
            }
          }
        });
      }
    } catch (_) {
      if (current()) {
        setState(() {
          _pending = null;
          _issue = MaintenanceWriteIssue.unconfirmed;
          _reportUnknown = reporting;
        });
      }
    }
  }

  Future<void> _observe() async {
    final review = _observation;
    if (_pending != null || review == null || !review.canObserve) return;
    final token = CancelToken();
    setState(() { _pending = token; _checkingObservation = true; });
    try {
      await widget.runtime.directory.observeReviewedFacilityMaintenance(widget.school, review, cancel: token);
      if (!mounted || !identical(_pending, token) || !identical(_observation, review)) return;
      setState(() { _pending = null; _checkingObservation = false;
        _watchObservation();
        _issue = MaintenanceWriteIssue.unconfirmed;
      });
    } catch (_) {
      if (!mounted || !identical(_pending, token)) return;
      setState(() { _pending = null; _checkingObservation = false;
        _retireObservation(); _issue = MaintenanceWriteIssue.unconfirmed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Unknown creation (including its recorded-observation result) is a
    // terminal presentation branch. Never fall through to the cleared review
    // if the exact lease expires during this build.
    if (_reportUnknown) {
      final snapshot = _observation?.observationSnapshot;
      if (snapshot?.current != true) {
        _retireObservation();
        _issue = MaintenanceWriteIssue.unconfirmed;
        return _failure(MaintenanceWriteIssue.unconfirmed);
      }
      if (_checkingObservation && _pending != null) return const _Busy();
      if (snapshot?.recorded case final recorded?) {
        return Semantics(liveRegion: true, child: _Notice(
          'Recorded maintenance report observed',
          'Current recorded status: ${recorded.label}. This is not a confirmation of physical repairs or conditions.',
          actions: [('View my maintenance requests', _reloadHistory)],
        ));
      }
      return _failure(MaintenanceWriteIssue.unconfirmed,
        canObserve: snapshot?.canObserve ?? false);
    }
    if (_pending != null) return const _Busy();
    if (_issue case final issue?) return _failure(issue);
    if (_confirmed case final confirmed?) {
      return Semantics(
        liveRegion: true,
        child: _Notice(
          confirmed,
          'Check your own reports for their current status.',
          actions: [('View my maintenance requests', _reloadHistory)],
        ),
      );
    }
    return KeyedSubtree(
      key: ValueKey(_stage),
      child: switch (_stage) {
        _FacilityMaintenanceStage.history => _history(),
        _FacilityMaintenanceStage.compose => _form(),
        _FacilityMaintenanceStage.review => _confirmation(),
        _FacilityMaintenanceStage.detail => _detail(_record!),
        _FacilityMaintenanceStage.cancel => _confirmation(),
      },
    );
  }

  Widget _history() =>
      _WorkspacePager<OwnMaintenancePage, FacilityMaintenanceCursor>(
        load: (after, cancel) =>
            widget.runtime.directory.ownFacilityMaintenance(
              widget.school,
              widget.room,
              after: after,
              cancel: cancel,
            ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'Your maintenance requests could not be loaded',
        content: (data, page, first, next) => _List(
          count: data.rows.length + 4,
          item: (_, index) {
            if (index == 0) {
              return _Heading('My maintenance requests', data.facility.label);
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh maintenance requests',
              );
            }
            if (index == 2) {
              return data.facility.state == FacilityState.retired
                  ? const Text(
                      'New reports are not accepted for this retired facility.',
                    )
                  : Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: OutlinedButton(
                        onPressed: () => setState(() {
                          _reviewRoom = data.facility;
                          _stage = _FacilityMaintenanceStage.compose;
                        }),
                        child: const Text('Report a physical issue'),
                      ),
                    );
            }
            if (index == data.rows.length + 3) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.rows.isEmpty
                    ? (page == 1
                          ? 'You have no reports for this facility.'
                          : 'No further reports were found.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final row = data.rows[index - 3];
            return Card(
              child: ListTile(
                title: Text(row.summary),
                subtitle: Text('${row.kind.label} · ${row.state.label}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() {
                  _record = row;
                  _stage = _FacilityMaintenanceStage.detail;
                }),
              ),
            );
          },
        ),
      );

  Widget _form() => _List(
    count: 2,
    item: (_, index) => index == 0
        ? _Heading('Report a physical issue', _reviewRoom!.label)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              const Text(
                'For non-urgent room maintenance only. Do not enter names, contact details, health information, or other personal details.',
              ),
              const Text('Choose an issue type'),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: FacilityMaintenanceKind.values
                    .map(
                      (kind) => ChoiceChip(
                        label: Text(kind.label),
                        selected: _kind == kind,
                        onSelected: (chosen) =>
                            setState(() => _kind = chosen ? kind : null),
                      ),
                    )
                    .toList(growable: false),
              ),
              TextField(
                controller: _summary,
                maxLength: 120,
                decoration: const InputDecoration(
                  labelText: 'Physical issue summary',
                ),
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: null,
              ),
              if (_invalid)
                Semantics(
                  liveRegion: true,
                  child: const Text(
                    'Choose a type and enter one short line about the physical issue, without links or contact details.',
                  ),
                ),
              FilledButton(
                onPressed: _review,
                child: const Text('Review maintenance report'),
              ),
            ],
          ),
  );

  Widget _detail(OwnFacilityMaintenanceRequest selected) =>
      _WorkspacePager<OwnFacilityMaintenanceRequest, Never>(
        load: (_, cancel) =>
            widget.runtime.directory.ownFacilityMaintenanceRequest(
              widget.school,
              widget.room,
              selected,
              cancel: cancel,
            ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'Your maintenance request could not be verified',
        content: (record, page, first, _) => _List(
          count: 4,
          item: (_, index) => switch (index) {
            0 => _Heading('Maintenance request', widget.room.label),
            1 => _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh request',
            ),
            2 => _MaintenanceRecordCard(record),
            _ =>
              !record.canCancel
                  ? const SizedBox.shrink()
                  : Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: OutlinedButton(
                        onPressed: () => setState(() {
                          _record = record;
                          _stage = _FacilityMaintenanceStage.cancel;
                        }),
                        child: const Text('Review maintenance cancellation'),
                      ),
                    ),
          },
        ),
      );

  Widget _confirmation() {
    final cancelling = _stage == _FacilityMaintenanceStage.cancel;
    final report = _report;
    return _List(
      count: 4,
      item: (_, index) => switch (index) {
        0 => _Heading(
          cancelling
              ? 'Review maintenance cancellation'
              : 'Review maintenance report',
          '${report?.facility.label ?? widget.room.label} · ${widget.school.displayName}',
        ),
        1 =>
          cancelling
              ? _MaintenanceRecordCard(_record!)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [Text(report!.kind.label), Text(report.summary)],
                ),
        2 => Text(
          cancelling
              ? 'Cancel only this open report. The school checks that it hasn’t changed.'
              : 'Confirm this non-urgent report. It does not close the room or send an outside message.',
        ),
        _ => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FilledButton(
              onPressed: _send,
              child: Text(
                cancelling
                    ? 'Confirm maintenance cancellation'
                    : 'Submit maintenance report',
              ),
            ),
            TextButton(
              onPressed: _back,
              child: Text(
                cancelling ? 'Keep maintenance request' : 'Edit the report',
              ),
            ),
          ],
        ),
      },
    );
  }

  Widget _failure(MaintenanceWriteIssue issue, {bool canObserve = false}) {
    final (title, copy) = switch (issue) {
      MaintenanceWriteIssue.denied => (
        'Maintenance access is unavailable',
        'The school does not currently allow this action.',
      ),
      MaintenanceWriteIssue.signedOut => (
        'Your session is no longer accepted',
        'Sign in again to check your own requests.',
      ),
      MaintenanceWriteIssue.stale => (
        'The maintenance change was not accepted',
        'The room or the request may have changed. Check before reviewing again.',
      ),
      MaintenanceWriteIssue.notSent => (
        'The maintenance change could not be verified',
        'No change was sent. Check your current requests.',
      ),
      MaintenanceWriteIssue.unconfirmed => (
        'The maintenance change could not be confirmed',
        _reportUnknown
            ? 'The school may have received the original report. Missing evidence does not mean it was not saved. Do not resend it.'
            : 'The school may have received it. Check your requests before sending anything again.',
      ),
    };
    return Semantics(
      liveRegion: true,
      child: _Notice(
        title,
        copy,
        actions: [
          if (issue == MaintenanceWriteIssue.signedOut)
            ('Sign out', widget.runtime.session.signOut)
          else if (_reportUnknown && canObserve)
            ('Check original recorded report', _observe)
          else if (_reportUnknown)
            ('Return to maintenance history', _reloadHistory)
          else
            ('Check my maintenance requests', _reloadHistory),
        ],
      ),
    );
  }
}

class _MaintenanceRecordCard extends StatelessWidget {
  const _MaintenanceRecordCard(this.record);
  final OwnFacilityMaintenanceRequest record;

  @override
  Widget build(BuildContext context) {
    final locale = MaterialLocalizations.of(context);
    String timestamp(DateTime time) =>
        '${locale.formatMediumDate(time)} ${locale.formatTimeOfDay(TimeOfDay.fromDateTime(time))} UTC';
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
                record.kind.label,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Text(record.summary),
            Text('Status: ${record.state.label}'),
            Text('Reported: ${timestamp(record.reportedAt)}'),
            if (record.changedAt != record.reportedAt)
              Text('Last changed: ${timestamp(record.changedAt)}'),
          ],
        ),
      ),
    );
  }
}
