part of 'workspace_screen.dart';

List<Widget> _staffCirculationLoanDetails(
  StaffCirculationLoan loan,
  String Function(DateTime) date, {
  String? status,
}) => [
  _Heading('Recorded library loan', loan.title),
  Text('Borrower: ${loan.borrower}'),
  Text('Accession code: ${loan.accessionCode}'),
  if (status != null) Text('Status: $status'),
  Text('Issued: ${date(loan.issuedOn)}'),
  Text('Due: ${date(loan.dueOn)}'),
  Text(
    loan.returnedOn == null
        ? 'No return is recorded.'
        : 'Returned: ${date(loan.returnedOn!)}',
  ),
];

class _StaffCirculationView extends StatefulWidget {
  const _StaffCirculationView({
    required this.school,
    required this.runtime,
    required this.returnFences,
    this.catalogueSelection,
    this.onCatalogueExit,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final List<StaffLibraryReturnFence> returnFences;
  final ({StaffCatalogCopyLoan pointer, StaffCirculationLoan loan})?
  catalogueSelection;
  final VoidCallback? onCatalogueExit;

  @override
  State<_StaffCirculationView> createState() => _StaffCirculationViewState();
}

class _StaffCirculationViewState extends State<_StaffCirculationView> {
  StaffCirculationLoan? _selected;
  StaffCirculationLoan? _latest;
  StaffCirculationLoan? _returnLoan;
  final _returnForm = GlobalKey<_PhysicalLibraryReturnViewState>();
  bool _catalogueDenied = false;
  DateTime? _issueSchoolDay;
  final _issueForm = GlobalKey<_PhysicalLibraryIssueViewState>();
  final _issueFences = <StaffLibraryIssueCopy>[];

  bool _returnFenced(StaffCirculationLoan loan) =>
      widget.returnFences.any((fence) => fence.matches(loan));

  void _openReturn(StaffCirculationLoan loan) {
    if (!mounted ||
        !identical(_latest, loan) ||
        !loan.canReviewReturn ||
        _returnLoan != null ||
        _returnFenced(loan)) {
      return;
    }
    setState(() => _returnLoan = loan);
  }

  bool _back() {
    if (_issueSchoolDay != null) {
      _issueForm.currentState?._back();
      return true;
    }
    if (_returnLoan != null) {
      final form = _returnForm.currentState;
      if (form == null) {
        setState(() => _returnLoan = null);
      } else {
        form._requestClose();
      }
      return true;
    }
    if (widget.onCatalogueExit case final leave?) {
      leave();
      return true;
    }
    if (_selected == null) return false;
    setState(() {
      _selected = null;
      _latest = null;
    });
    return true;
  }

  @override
  void dispose() {
    _selected = null;
    _latest = null;
    _returnLoan = null;
    _issueFences.clear();
    super.dispose();
  }

  String _status(StaffCirculationLoan loan, DateTime schoolToday) =>
      loan.returnedOn != null
      ? 'Returned'
      : loan.dueOn.isBefore(schoolToday)
      ? 'On loan, past due'
      : 'On loan';

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final origin = widget.catalogueSelection;
    final selected = origin?.loan ?? _selected;
    final date = MaterialLocalizations.of(context).formatFullDate;
    if (_issueSchoolDay case final day?) {
      return _PhysicalLibraryIssueView(
        key: _issueForm,
        school: school,
        runtime: runtime,
        day: day,
        fenced: (copy) => _issueFences.any(copy.samePhysicalCopy),
        remember: _issueFences.add,
        close: () {
          if (mounted &&
              identical(widget.school, school) &&
              identical(widget.runtime, runtime)) {
            setState(() => _issueSchoolDay = null);
          }
        },
      );
    }
    if (_returnLoan case final returnLoan?) {
      return _PhysicalLibraryReturnView(
        key: _returnForm,
        school: school,
        runtime: runtime,
        selected: returnLoan,
        rememberDispatch: widget.returnFences.add,
        close: (known, denied) {
          if (!mounted ||
              !identical(_returnLoan, returnLoan) ||
              !identical(widget.school, school) ||
              !identical(widget.runtime, runtime)) {
            return;
          }
          setState(() {
            _returnLoan = null;
            if (denied) {
              _catalogueDenied = origin != null;
              _selected = null;
              _latest = null;
            } else if (known?.returnedOn != null) {
              _latest = known;
            }
          });
        },
      );
    }
    if (_catalogueDenied) {
      return const _Notice(
        'This exact library loan could not be verified',
        'Go back to the selected physical copy to start a new check.',
      );
    }
    if (selected != null) {
      return _WorkspacePager<
        ({StaffCirculationLoan loan, DateTime schoolToday}),
        Never
      >(
        load: (_, cancel) async {
          final current = await runtime.directory.exactStaffCirculationLoan(
            school,
            _latest ?? selected,
            cancel: cancel,
            fromCatalog: origin?.pointer,
          );
          if (mounted &&
              !cancel.isCancelled &&
              identical(
                widget.catalogueSelection?.loan ?? _selected,
                selected,
              ) &&
              identical(widget.school, school) &&
              identical(widget.runtime, runtime)) {
            // Keep a returned loan from reverting to open on stale refresh.
            _latest = current.loan;
          }
          return current;
        },
        signOut: runtime.session.signOut,
        errorTitle: 'This exact library loan could not be verified',
        content: (record, _, refresh, _) {
          final loan = record.loan;
          final returned = loan.returnedOn;
          final fenced = _returnFenced(loan);
          final mayReview = loan.canReviewReturn && !fenced;
          final details = _staffCirculationLoanDetails(
            loan,
            date,
            status: _status(loan, record.schoolToday),
          );
          if (origin != null) {
            details.insertAll(1, [
              const Text('Staff library circulation'),
              OutlinedButton(
                onPressed: _back,
                child: const Text('Back to this physical copy'),
              ),
            ]);
          }
          return _List(
            count:
                details.length +
                1 +
                (mayReview || (fenced && returned == null) ? 1 : 0),
            item: (_, index) => switch (index) {
              _ when index < details.length => details[index],
              _ when index == details.length => Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  onPressed: refresh,
                  child: const Text('Refresh exact library loan'),
                ),
              ),
              _ =>
                mayReview
                    ? Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: OutlinedButton(
                          onPressed: () => _openReturn(loan),
                          child: const Text('Review physical return'),
                        ),
                      )
                    : const Text(
                        'A previous return may already be recorded. Refresh this exact loan to check its status. This visit will not send it again.',
                      ),
            },
          );
        },
      );
    }

    return _WorkspacePager<StaffCirculationPage, StaffCirculationCursor>(
      load: (after, cancel) => runtime.directory.staffCirculationLoans(
        school,
        after: after,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Staff library circulation could not be verified',
      content: (data, page, first, next) {
        final extra = data.canReviewIssue ? 1 : 0;
        return _List(
          count: data.loans.length + 4 + extra,
          item: (_, index) {
            if (index == 0) {
              return _Heading('Staff library circulation', school.displayName);
            }
            if (index == 1) {
              return Text(
                'Recorded loans only. Status uses the school date: ${date(data.schoolToday)}.',
              );
            }
            if (index == 2) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh staff library circulation',
              );
            }
            if (extra == 1 && index == 3) {
              return Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  onPressed: () =>
                      setState(() => _issueSchoolDay = data.schoolToday),
                  child: const Text('Start physical library issue'),
                ),
              );
            }
            if (index == data.loans.length + 3 + extra) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.loans.isEmpty
                    ? (page == 1
                          ? 'No library loans are recorded.'
                          : 'No more library loans are recorded.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final row = data.loans[index - 3 - extra];
            return Card(
              child: ListTile(
                title: Text(row.title),
                subtitle: Text(
                  '${row.accessionCode} · ${row.borrower}\n'
                  '${_status(row, data.schoolToday)} · Due ${date(row.dueOn)}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() {
                  _latest = null;
                  _selected = row;
                }),
              ),
            );
          },
        );
      },
    );
  }
}
