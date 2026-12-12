part of 'workspace_screen.dart';

enum _PhysicalIssueStep { copy, borrower, date, review }

class _PhysicalLibraryIssueView extends StatefulWidget {
  const _PhysicalLibraryIssueView({
    required this.school,
    required this.runtime,
    required this.day,
    required this.fenced,
    required this.remember,
    required this.close,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final DateTime day;
  final bool Function(StaffLibraryIssueCopy) fenced;
  final ValueChanged<StaffLibraryIssueCopy> remember;
  final VoidCallback close;

  @override
  State<_PhysicalLibraryIssueView> createState() =>
      _PhysicalLibraryIssueViewState();
}

class _PhysicalLibraryIssueViewState extends State<_PhysicalLibraryIssueView> {
  late final _runtime = widget.runtime;
  late final _school = widget.school;
  late final _session = _runtime.session;
  late final _account = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  final _lifetime = CancelToken();
  final _date = TextEditingController();
  _PhysicalIssueStep _step = _PhysicalIssueStep.copy;
  StaffLibraryIssueCopy? _copy;
  StaffLibraryIssueBorrower? _borrower;
  StaffLibraryIssueReview? _active;
  DateTime? _due;
  String? _dateError;
  bool _physicalCheck = false;
  bool _busy = false;
  bool _attempted = false;
  bool _mayHaveSent = false;
  bool _leaveWarning = false;
  StaffLibraryIssueOutcome? _outcome;

  bool get _current =>
      mounted &&
      identical(widget.runtime, _runtime) &&
      identical(widget.school, _school) &&
      !_lifetime.isCancelled &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _account == _session.generation &&
      _epoch == _session.protectedReadEpoch;

  @override
  void dispose() {
    _lifetime.cancel();
    _date.dispose();
    super.dispose();
  }

  void _back() {
    if (!_current) return;
    if (_attempted) {
      if (_outcome != StaffLibraryIssueOutcome.recorded &&
          (_busy || _mayHaveSent)) {
        setState(() => _leaveWarning = true);
      } else {
        widget.close();
      }
      return;
    }
    switch (_step) {
      case _PhysicalIssueStep.copy:
        widget.close();
      case _PhysicalIssueStep.borrower:
        setState(() {
          _copy = null;
          _step = _PhysicalIssueStep.copy;
        });
      case _PhysicalIssueStep.date:
        setState(() {
          _borrower = null;
          _due = null;
          _date.clear();
          _dateError = null;
          _step = _PhysicalIssueStep.borrower;
        });
      case _PhysicalIssueStep.review:
        setState(() {
          _active = null;
          _physicalCheck = false;
          _step = _PhysicalIssueStep.date;
        });
    }
  }

  Widget _copies() =>
      _WorkspacePager<
        StaffLibraryIssuePage<StaffLibraryIssueCopy>,
        StaffLibraryIssueCursor
      >(
        key: const ValueKey(_PhysicalIssueStep.copy),
        load: (after, cancel) => _runtime.directory.staffLibraryIssueCopies(
          _school,
          after: after,
          cancel: cancel,
        ),
        signOut: _session.signOut,
        errorTitle: 'Lendable copies could not be verified',
        content: (data, page, first, next) => _List(
          count: data.rows.length + 3,
          item: (_, index) {
            if (index == 0) {
              return const _Heading(
                'Choose the physical copy',
                'Match the full accession code on the book in front of you.',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh lendable copies',
              );
            }
            if (index == data.rows.length + 2) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.rows.isEmpty
                    ? 'No lendable copies on this page.'
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final item = data.rows[index - 2];
            final fenced = widget.fenced(item);
            return Card(
              child: ListTile(
                title: Text(item.title),
                subtitle: Text(
                  fenced
                      ? '${item.accession} · Check the loan list before another issue'
                      : 'Accession: ${item.accession}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: fenced
                    ? null
                    : () {
                        if (!_current ||
                            _step != _PhysicalIssueStep.copy ||
                            widget.fenced(item)) {
                          return;
                        }
                        setState(() {
                          _copy = item;
                          _step = _PhysicalIssueStep.borrower;
                        });
                      },
              ),
            );
          },
        ),
      );

  Widget _borrowers() =>
      _WorkspacePager<
        StaffLibraryIssuePage<StaffLibraryIssueBorrower>,
        StaffLibraryIssueCursor
      >(
        key: const ValueKey(_PhysicalIssueStep.borrower),
        load: (after, cancel) => _runtime.directory.staffLibraryIssueBorrowers(
          _school,
          after: after,
          cancel: cancel,
        ),
        signOut: _session.signOut,
        errorTitle: 'Eligible borrowers could not be verified',
        content: (data, page, first, next) => _List(
          count: data.rows.length + 3,
          item: (_, index) {
            if (index == 0) {
              return const _Heading(
                'Choose the borrower',
                'Use the name and school borrower reference. If you cannot match both, stop.',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh eligible borrowers',
              );
            }
            if (index == data.rows.length + 2) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.rows.isEmpty
                    ? 'No eligible borrowers on this page.'
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final row = data.rows[index - 2];
            final unique =
                data.rows
                    .where(
                      (entry) =>
                          entry.name == row.name &&
                          entry.reference == row.reference,
                    )
                    .length ==
                1;
            return Card(
              child: ListTile(
                title: Text(row.name),
                subtitle: Text(
                  unique
                      ? 'Borrower reference: ${row.reference}'
                      : 'This name and reference do not identify one borrower.',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: !unique
                    ? null
                    : () {
                        if (!_current || _step != _PhysicalIssueStep.borrower) {
                          return;
                        }
                        setState(() {
                          _borrower = row;
                          _step = _PhysicalIssueStep.date;
                        });
                      },
              ),
            );
          },
        ),
      );

  void _prepare() {
    if (!_current || _step != _PhysicalIssueStep.date) return;
    final literal = _date.text.trim();
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(literal);
    DateTime? parsed;
    if (match != null && match.group(0) == literal) {
      final y = int.parse(match[1]!);
      final m = int.parse(match[2]!);
      final d = int.parse(match[3]!);
      final normalized = DateTime.utc(y, m, d);
      if (normalized.year == y &&
          normalized.month == m &&
          normalized.day == d) {
        parsed = normalized;
      }
    }
    if (parsed == null ||
        parsed.isBefore(widget.day) ||
        parsed.isAfter(widget.day.add(const Duration(days: 365)))) {
      setState(() => _dateError = 'Enter a school date in the shown range.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _due = parsed;
      _dateError = null;
      _step = _PhysicalIssueStep.review;
    });
  }

  Widget _chooseDate(BuildContext context) {
    final day = widget.day;
    final last = day.add(const Duration(days: 365));
    final readable = MaterialLocalizations.of(context).formatFullDate;
    return _List(
      count: 5,
      item: (_, index) => switch (index) {
        0 => const _Heading(
          'Choose the due date',
          'The date follows the school calendar.',
        ),
        1 => Text('Choose from ${readable(day)} through ${readable(last)}.'),
        2 => TextField(
          controller: _date,
          maxLength: 10,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: 'Due date (YYYY-MM-DD)',
            errorText: _dateError,
          ),
        ),
        3 => Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            onPressed: _prepare,
            child: const Text('Review physical library issue'),
          ),
        ),
        _ => TextButton(
          onPressed: _back,
          child: const Text('Back to borrower'),
        ),
      },
    );
  }

  Future<void> _submit(
    StaffLibraryIssueReview review, {
    required bool check,
  }) async {
    if (!_current ||
        _busy ||
        !identical(_active, review) ||
        (check
            ? !review.canCheckRecordedLoan
            : _attempted || !_physicalCheck || widget.fenced(review.copy))) {
      return;
    }
    if (!check) widget.remember(review.copy);
    setState(() {
      _busy = true;
      _attempted = true;
    });
    final result = check
        ? await _runtime.directory.checkRecordedLibraryIssue(
            _school,
            review,
            cancel: _lifetime,
          )
        : await _runtime.directory.recordReviewedPhysicalLibraryIssue(
            _school,
            review,
            cancel: _lifetime,
          );
    if (!_current || !identical(_active, review)) return;
    setState(() {
      _busy = false;
      _mayHaveSent = review.mayHaveSent;
      _outcome = result;
      if (result == StaffLibraryIssueOutcome.denied) {
        _active = null;
        _copy = null;
        _borrower = null;
      }
      if (result == StaffLibraryIssueOutcome.recorded || !_mayHaveSent) {
        _leaveWarning = false;
      }
    });
  }

  Widget _review(
    BuildContext context,
  ) => _WorkspacePager<StaffLibraryIssueReview, Never>(
    key: const ValueKey(_PhysicalIssueStep.review),
    load: (_, cancel) => _runtime.directory.reviewPhysicalLibraryIssue(
      _school,
      _copy!,
      _borrower!,
      dueOn: _due!,
      cancel: cancel,
    ),
    signOut: _session.signOut,
    errorTitle: 'The selected copy, borrower and date could not be verified',
    content: (review, _, _, _) {
      _active = review;
      final showDate = MaterialLocalizations.of(context).formatFullDate;
      return _List(
        count: 7,
        item: (_, index) => switch (index) {
          0 => const _Heading(
            'Review the physical handover',
            'No loan has been sent yet.',
          ),
          1 => Text(
            '${review.copy.title} · Accession: ${review.copy.accession}',
          ),
          2 => Text(
            '${review.borrower.name} · Borrower reference: ${review.borrower.reference}',
          ),
          3 => Text('Due: ${showDate(review.dueOn)}'),
          4 => const Text(
            'The existing school copy and reservation rules still apply.',
          ),
          5 => CheckboxListTile(
            value: _physicalCheck,
            onChanged: (value) {
              if (_current && !_attempted && identical(_active, review)) {
                setState(() => _physicalCheck = value == true);
              }
            },
            title: const Text(
              'I matched the physical accession and borrower reference.',
            ),
          ),
          _ => Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton(
              onPressed: !_physicalCheck || _attempted
                  ? null
                  : () => _submit(review, check: false),
              child: const Text('Confirm physical library issue'),
            ),
          ),
        },
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    if (_leaveWarning) {
      return _Notice(
        'Leave this checkout review?',
        'A loan may already be recorded. Leaving does not undo it or send it again.',
        actions: [
          ('Stay here', () => setState(() => _leaveWarning = false)),
          (
            'Leave checkout review',
            () {
              if (_current && _leaveWarning) widget.close();
            },
          ),
        ],
      );
    }
    if (_busy) return const _Busy();
    switch (_outcome) {
      case StaffLibraryIssueOutcome.recorded:
        return _Notice(
          'Physical library loan recorded',
          'The exact recorded loan was verified. Open the circulation list for current status.',
          actions: [('Back to circulation', widget.close)],
        );
      case StaffLibraryIssueOutcome.notSent:
        return _Notice(
          'No library issue was sent',
          'The current copy, borrower or school date could not be verified.',
          actions: [('Back to circulation', widget.close)],
        );
      case StaffLibraryIssueOutcome.denied:
        return _Notice(
          'Checkout access could not be verified',
          _mayHaveSent
              ? 'A loan may already be recorded. No record is shown here.'
              : 'No library issue was sent.',
          actions: [('Back to circulation', widget.close)],
        );
      case StaffLibraryIssueOutcome.uncertain:
        return _Notice(
          'Could not confirm this physical library loan',
          'A loan may already be recorded. Do not issue this copy again from this visit.',
          actions: [
            if (_active case final review? when review.canCheckRecordedLoan)
              ('Check exact recorded loan', () => _submit(review, check: true)),
            ('Back to circulation', widget.close),
          ],
        );
      case null:
        return switch (_step) {
          _PhysicalIssueStep.copy => _copies(),
          _PhysicalIssueStep.borrower => _borrowers(),
          _PhysicalIssueStep.date => _chooseDate(context),
          _PhysicalIssueStep.review => _review(context),
        };
    }
  }
}
