part of 'workspace_screen.dart';

class _LibraryWorkspaceEntry extends StatefulWidget {
  const _LibraryWorkspaceEntry({
    super.key,
    required this.school,
    required this.runtime,
    required this.openLoans,
    required this.openReservations,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final void Function(LibraryCatalogAccess, {required bool guardian}) openLoans;
  final ValueChanged<LibraryCatalogAccess> openReservations;

  @override
  State<_LibraryWorkspaceEntry> createState() => _LibraryWorkspaceEntryState();
}

class _LibraryWorkspaceEntryState extends State<_LibraryWorkspaceEntry> {
  final _member = GlobalKey<_MemberLibraryViewState>();
  final _staff = GlobalKey<_StaffLibraryCatalogViewState>();
  bool _showRegister = false;

  bool _returnToSearch() {
    if (!_showRegister) return _member.currentState?._returnToSearch() ?? false;
    if (_staff.currentState?._back() ?? false) return true;
    setState(() => _showRegister = false);
    return true;
  }

  @override
  void didUpdateWidget(covariant _LibraryWorkspaceEntry oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.school, widget.school) ||
        !identical(oldWidget.runtime, widget.runtime) ||
        !widget.school.canReadStaffLibraryCatalog) {
      _showRegister = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    if (_showRegister && school.canReadStaffLibraryCatalog) {
      return _StaffLibraryCatalogView(
        key: _staff,
        school: school,
        runtime: runtime,
      );
    }
    final member = _MemberLibraryView(
      key: _member,
      school: school,
      runtime: runtime,
      openLoans: widget.openLoans,
      openReservations: widget.openReservations,
    );
    if (!school.canReadStaffLibraryCatalog) return member;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton(
          onPressed: () => setState(() => _showRegister = true),
          child: const Text('Review staff book register'),
        ),
        Expanded(child: member),
      ],
    );
  }
}

class _StaffLibraryCatalogView extends StatefulWidget {
  const _StaffLibraryCatalogView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffLibraryCatalogView> createState() =>
      _StaffLibraryCatalogViewState();
}

class _StaffLibraryCatalogViewState extends State<_StaffLibraryCatalogView> {
  StaffCatalogBook? _book;
  bool _showCopies = false;
  ({StaffCatalogCursor after, int page})? _bookPosition;

  // Keep only an opaque navigation position, never a prior page's rows.
  Future<T> _readPage<T>(CancelToken cancel, Future<T> Function() read) async {
    try {
      return await read();
    } on DirectoryFailure catch (failure) {
      if (mounted &&
          !cancel.isCancelled &&
          (failure.kind == DirectoryFailureKind.forbidden ||
              failure.kind == DirectoryFailureKind.signInRequired)) {
        _bookPosition = null;
      }
      rethrow;
    }
  }


  bool _back() {
    if (_showCopies) {
      setState(() => _showCopies = false);
    } else if (_book != null) {
      setState(() => _book = null);
    } else {
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final selected = _book;
    final Widget content;
    if (selected == null) {
      content = _WorkspacePager<StaffCatalogPage<StaffCatalogBook>, StaffCatalogCursor>(
        initialPosition: _bookPosition,
        load: (after, cancel) => _readPage(
          cancel,
          () => runtime.directory.staffLibraryBooks(
            school,
            after: after,
            cancel: cancel,
          ),
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Staff book register could not be verified',
        content: (page, number, first, next) => SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Choose an exact book to review its record.'),
              for (final book in page.rows)
                ListTile(
                  title: Text(book.title),
                  subtitle: Text(book.state.label),
                  onTap: () => setState(() => _book = book),
                ),
              _WorkspacePageStart(
                page: number,
                first: () {
                  _bookPosition = null;
                  first();
                },
                label: 'Refresh book register',
              ),
              _WorkspacePageEnd(
                page: number,
                empty: page.rows.isEmpty ? 'No books on this page.' : null,
                onNext: page.next == null
                    ? null
                    : () {
                        final after = page.next!;
                        _bookPosition = (after: after, page: number + 1);
                        next(after);
                      },
              ),
            ],
          ),
        ),
      );
    } else if (!_showCopies) {
      content = _WorkspacePager<StaffCatalogBook, Never>(
        load: (_, cancel) => _readPage(
          cancel,
          () => runtime.directory.staffLibraryBook(
            school,
            selected,
            cancel: cancel,
          ),
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'That exact book could not be verified',
        content: (book, _, _, _) => SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(book.title),
              Text(book.state.label),
              if (book.author case final author?) Text('Author: $author'),
              if (book.isbn case final isbn?) Text('ISBN: $isbn'),
              OutlinedButton(
                onPressed: () => setState(() => _showCopies = true),
                child: const Text('Review this book’s physical copies'),
              ),
            ],
          ),
        ),
      );
    } else {
      content = _WorkspacePager<StaffCatalogPage<StaffCatalogCopy>, StaffCatalogCursor>(
        load: (after, cancel) => _readPage(
          cancel,
          () => runtime.directory.staffLibraryCopyPage(
            school,
            selected,
            after: after,
            cancel: cancel,
          ),
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'This book’s copy inventory could not be verified',
        content: (page, number, first, next) => SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Physical copy register'),
              const Text('Recorded accession status only.'),
              for (final copy in page.rows)
                ListTile(
                  title: Text(copy.accession),
                  subtitle: Text(copy.retired ? 'Retired' : 'Active record'),
                ),
              _WorkspacePageStart(page: number, first: first, label: 'Refresh copy register'),
              _WorkspacePageEnd(
                page: number,
                empty: page.rows.isEmpty ? 'No copies on this page.' : null,
                onNext: page.next == null ? null : () => next(page.next!),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Staff book register'),
        const Text('Read-only book and accession records.'),
        if (selected != null)
          OutlinedButton(
            onPressed: _back,
            child: Text(_showCopies ? 'Back to exact book' : 'Back to books'),
          ),
        Expanded(child: content),
      ],
    );
  }
}
