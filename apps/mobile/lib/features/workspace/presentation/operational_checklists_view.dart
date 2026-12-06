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
  RoutineTemplate? _selected;
  RoutineDayView? _history;
  ReviewedRoutineChange? _review;
  RoutineReceipt? _receipt;
  RoutineWriteIssue? _problem;
  CancelToken? _request;

  bool _back() {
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
    _history = null;
    _selected = null;
    _review = null;
    _receipt = null;
    _problem = null;
  });

  void _reloadDay() => setState(() {
    _history = null;
    _review = null;
    _receipt = null;
    _problem = null;
  });

  @override
  void dispose() {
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
    if (_request != null) return const _Busy();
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
    if (_history case final history?) return _historyScreen(history);
    if (_review case final review?) return _reviewScreen(review);
    if (_selected case final template?) return _dayScreen(template);
    return _WorkspacePager<RoutineCatalogue, Never>(
      load: (_, cancel) => widget.runtime.directory.operationalRoutines(
        widget.school,
        cancel: cancel,
      ),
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
            child: ListTile(
              title: Text(template.kind.label),
              subtitle: Text(
                template.active
                    ? 'View today’s routine'
                    : 'Retired · View today’s existing routine, if available',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() => _selected = template),
            ),
          );
        },
      ),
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
      return _List(
        count: 6 + rows.length,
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

  Widget _historyScreen(
    RoutineDayView view,
  ) => _WorkspacePager<({RoutineHistoryPage? history}), RoutineHistoryCursor>(
    load: (after, cancel) async {
      try {
        return (
          history: await widget.runtime.directory.operationalRoutineHistory(
            widget.school,
            view,
            after: after,
            cancel: cancel,
          ),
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
            'Reopen the current routine to check its available history. This view does not change checklist items.',
            actions: [('Back to current routine', _reloadDay)],
          ),
        );
      }
      return _List(
        count: history.changes.length + 3,
        item: (context, index) {
          if (index == 0) {
            return _Heading(
              'Recorded item changes',
              '${view.template.kind.label} · ${_schoolDay(context, view.template.schoolDay)}',
              announceTitle: true,
            );
          }
          if (index == 1) {
            return Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                onPressed: _reloadDay,
                child: const Text('Back to current routine'),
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
