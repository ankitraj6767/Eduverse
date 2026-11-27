part of 'workspace_screen.dart';

class _MemberLibraryView extends StatefulWidget {
  const _MemberLibraryView({
    required this.school,
    required this.runtime,
    required this.openLoans,
    required this.openReservations,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final void Function(LibraryCatalogAccess, {required bool guardian}) openLoans;
  final ValueChanged<LibraryCatalogAccess> openReservations;

  @override
  State<_MemberLibraryView> createState() => _MemberLibraryViewState();
}

class _MemberLibraryViewState extends State<_MemberLibraryView> {
  final _entry = TextEditingController();
  LibraryCatalogSearch? _search;
  LibraryCatalogAccess? _access;
  bool _invalidSearch = false;

  bool _returnToSearch() {
    if (_search == null) return false;
    // Rebuilding the capability gate on every return prevents a stale form
    // from authorizing an additional request after the catalog is disabled.
    setState(() {
      _search = null;
      _access = null;
      _invalidSearch = false;
    });
    return true;
  }

  void _show(LibraryCatalogAccess access) {
    final search = LibraryCatalogSearch.tryParse(_entry.text);
    if (search == null) {
      setState(() => _invalidSearch = true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _invalidSearch = false;
      _access = access;
      _search = search;
    });
  }

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final runtime = widget.runtime;
    final school = widget.school;
    final search = _search;
    final access = _access;
    if (search == null || access == null) {
      return _WorkspacePager<LibraryCatalogAccess, Never>(
        load: (_, cancel) =>
            runtime.directory.libraryCatalogAccess(school, cancel: cancel),
        signOut: runtime.session.signOut,
        errorTitle: 'Library access could not be verified',
        content: (available, _, _, _) => _List(
          count: 2,
          item: (_, index) => index == 0
              ? _Heading('Library catalog', school.displayName)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    const Text(
                      'Search by the beginning of a title, author name or ISBN. Leave blank to browse all published books.',
                    ),
                    TextField(
                      controller: _entry,
                      maxLength: 80,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _show(available),
                      autofillHints: null,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(
                        labelText: 'Title, author or ISBN',
                      ),
                    ),
                    if (_invalidSearch)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          'Use at most 80 characters without hidden formatting.',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    FilledButton(
                      onPressed: () => _show(available),
                      child: const Text('Search or browse catalog'),
                    ),
                    OutlinedButton(
                      onPressed: () =>
                          widget.openLoans(available, guardian: false),
                      child: const Text('My library loans'),
                    ),
                    OutlinedButton(
                      onPressed: () =>
                          widget.openLoans(available, guardian: true),
                      child: const Text('Linked library loans'),
                    ),
                    OutlinedButton(
                      onPressed: () => widget.openReservations(available),
                      child: const Text('Library reservations'),
                    ),
                  ],
                ),
        ),
      );
    }
    return _WorkspacePager<LibraryCatalogPage, LibraryCatalogCursor>(
      load: (after, cancel) => runtime.directory.memberLibraryCatalog(
        school,
        access,
        search,
        after: after,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Library catalog could not be loaded',
      content: (data, page, first, next) => _List(
        count: data.books.length + 4,
        item: (_, index) {
          if (index == 0) {
            return _Heading(
              'Library catalog',
              search.isEmpty
                  ? '${school.displayName} · Published books'
                  : '${school.displayName} · Search results',
            );
          }
          if (index == 1) {
            return Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                onPressed: _returnToSearch,
                child: const Text('Change catalog search'),
              ),
            );
          }
          if (index == 2) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh catalog',
            );
          }
          if (index == data.books.length + 3) {
            return _WorkspacePageEnd(
              page: page,
              empty: data.books.isEmpty
                  ? (page > 1
                        ? 'No more books were found.'
                        : search.isEmpty
                        ? 'No published books are listed.'
                        : 'No published books match this search.')
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          }
          final book = data.books[index - 3];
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
                      book.title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (book.author case final author?) Text('Author: $author'),
                  if (book.isbn case final isbn?) Text('ISBN: $isbn'),
                  Text('Active copies: ${book.activeCopies}'),
                  if (book.availableCopies case final available?)
                    Text('Available copies: $available'),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
