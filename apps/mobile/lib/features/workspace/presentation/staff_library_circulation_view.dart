part of 'workspace_screen.dart';

class _StaffCirculationView extends StatefulWidget {
  const _StaffCirculationView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffCirculationView> createState() => _StaffCirculationViewState();
}

class _StaffCirculationViewState extends State<_StaffCirculationView> {
  StaffCirculationLoan? _selected;
  StaffCirculationLoan? _latest;

  bool _back() {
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
    final selected = _selected;
    final date = MaterialLocalizations.of(context).formatFullDate;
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
          );
          if (mounted &&
              !cancel.isCancelled &&
              identical(_selected, selected) &&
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
          return _List(
            count: 8,
            item: (_, index) => switch (index) {
              0 => _Heading('Recorded library loan', loan.title),
              1 => Text('Borrower: ${loan.borrower}'),
              2 => Text('Accession code: ${loan.accessionCode}'),
              3 => Text('Status: ${_status(loan, record.schoolToday)}'),
              4 => Text('Issued: ${date(loan.issuedOn)}'),
              5 => Text('Due: ${date(loan.dueOn)}'),
              6 => Text(
                returned == null
                    ? 'No return is recorded.'
                    : 'Returned: ${date(returned)}',
              ),
              _ => Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  onPressed: refresh,
                  child: const Text('Refresh exact library loan'),
                ),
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
      content: (data, page, first, next) => _List(
        count: data.loans.length + 4,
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
          if (index == data.loans.length + 3) {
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
          final row = data.loans[index - 3];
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
      ),
    );
  }
}
