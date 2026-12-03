part of 'workspace_screen.dart';

class _LibraryLoanChildrenView extends StatelessWidget {
  const _LibraryLoanChildrenView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.select,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final LibraryCatalogAccess access;
  final ValueChanged<LibraryLoanChild> select;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<LibraryLoanChildrenPage, LibraryLoanChildCursor>(
        load: (after, cancel) => runtime.directory.libraryLoanChildren(
          school,
          access,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Linked library access could not be verified',
        content: (data, page, first, next) => _List(
          count: data.children.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Choose a linked child',
                '${school.displayName} · Library loans',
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
                          ? 'No active children are linked to this account.'
                          : 'No more linked children were found.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final child = data.children[index - 2];
            return Card(
              child: ListTile(
                title: Text(child.displayName),
                subtitle: const Text('View library loan history'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => select(child),
              ),
            );
          },
        ),
      );
}

class _MemberLibraryLoansView extends StatefulWidget {
  const _MemberLibraryLoansView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.child,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final LibraryCatalogAccess access;
  final LibraryLoanChild? child;

  @override
  State<_MemberLibraryLoansView> createState() => _MemberLibraryLoansViewState();
}

class _MemberLibraryLoansViewState extends State<_MemberLibraryLoansView> {
  MemberLibraryLoan? _selected;
  MemberLibraryLoan? _lastObserved;
  ({LibraryLoanCursor after, int page})? _position;

  @override
  void didUpdateWidget(covariant _MemberLibraryLoansView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.school.id != widget.school.id ||
        !identical(oldWidget.runtime, widget.runtime) ||
        !identical(oldWidget.access, widget.access) ||
        !identical(oldWidget.child, widget.child)) {
      _selected = null;
      _lastObserved = null;
      _position = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final access = widget.access;
    final child = widget.child;
    if (_selected case final selected?) {
      return Column(
        key: ObjectKey(selected),
        children: [
          Expanded(
            child: _AcademicBrowse<MemberLibraryLoan>(
              title: 'Current recorded loan',
              subtitle: school.displayName,
              empty: 'This exact loan could not be verified.',
              load: (cancel) async {
                final current = await runtime.directory.recheckMemberLibraryLoan(
                  school,
                  access,
                  _lastObserved ?? selected,
                  child: child,
                  cancel: cancel,
                );
                if (current != null &&
                    mounted &&
                    !cancel.isCancelled &&
                    identical(_selected, selected)) {
                  _lastObserved = current;
                }
                return [?current];
              },
              signOut: runtime.session.signOut,
              refreshLabel: 'Recheck this loan',
              row: (context, current) =>
                  _memberLibraryLoanCard(context, current, exact: true),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: () => setState(() {
                _selected = null;
                _lastObserved = null;
              }),
              child: const Text('Back to loan history'),
            ),
          ),
        ],
      );
    }

    return _WorkspacePager<
      ({MemberLibraryLoansPage data, LibraryLoanCursor? after}),
      LibraryLoanCursor
    >(
      initialPosition: _position,
      load: (after, cancel) async => (
        data: await runtime.directory.memberLibraryLoans(
          school,
          access,
          child: child,
          after: after,
          cancel: cancel,
        ),
        after: after,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Library loans could not be loaded',
      content: (loaded, page, first, next) => _List(
        count: loaded.data.loans.length + 3,
        item: (context, index) {
          final data = loaded.data;
          if (index == 0) {
            final name = data.verifiedChildName;
            return _Heading(
              'Library loan history',
              name == null
                  ? '${school.displayName} · Your loans'
                  : '${school.displayName} · $name',
            );
          }
          if (index == 1) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh library loans',
            );
          }
          if (index == data.loans.length + 2) {
            return _WorkspacePageEnd(
              page: page,
              empty: data.loans.isEmpty
                  ? (page == 1
                        ? 'No library loans are listed.'
                        : 'No more library loans were found.')
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          }
          final loan = data.loans[index - 2];
          return _memberLibraryLoanCard(
            context,
            loan,
            check: () => setState(() {
              final after = loaded.after;
              _position = after == null ? null : (after: after, page: page);
              _selected = loan;
              _lastObserved = null;
            }),
          );
        },
      ),
    );
  }
}

Widget _memberLibraryLoanCard(
  BuildContext context,
  MemberLibraryLoan loan, {
  VoidCallback? check,
  bool exact = false,
}) {
  final format = MaterialLocalizations.of(context).formatFullDate;
  final returned = loan.returnedOn;
  final status = returned == null
      ? (exact ? 'Recorded status: On loan' : 'Status: On loan')
      : '${exact ? 'Return recorded' : 'Returned'}: ${format(returned)}';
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
              loan.title,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (loan.author case final author?) Text('Author: $author'),
          Text('Issued: ${format(loan.issuedOn)}'),
          Text('Due: ${format(loan.dueOn)}'),
          Text(status),
          if (exact)
            const Text(
              'This check only shows the school’s record for this loan.',
            ),
          if (check != null)
            OutlinedButton(
              onPressed: check,
              child: const Text('Check this loan'),
            ),
        ],
      ),
    ),
  );
}
