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

class _MemberLibraryLoansView extends StatelessWidget {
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
  Widget build(BuildContext context) =>
      _WorkspacePager<MemberLibraryLoansPage, LibraryLoanCursor>(
        load: (after, cancel) => runtime.directory.memberLibraryLoans(
          school,
          access,
          child: child,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Library loans could not be loaded',
        content: (data, page, first, next) => _List(
          count: data.loans.length + 3,
          item: (context, index) {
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
            final format = MaterialLocalizations.of(context).formatFullDate;
            final returned = loan.returnedOn;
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
                    Text(
                      returned == null
                          ? 'Status: On loan'
                          : 'Returned: ${format(returned)}',
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
}
