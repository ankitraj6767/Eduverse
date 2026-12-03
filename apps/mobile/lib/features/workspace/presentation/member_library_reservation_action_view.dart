part of 'workspace_screen.dart';

enum _LibraryReservationActionStage {
  search,
  books,
  confirmation,
  inspectHistory,
}

class _MemberLibraryReservationActionView extends StatefulWidget {
  const _MemberLibraryReservationActionView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.onReturn,
    this.cancellation,
    super.key,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final LibraryCatalogAccess access;
  final VoidCallback onReturn;
  final ReviewedLibraryCancellation? cancellation;

  @override
  State<_MemberLibraryReservationActionView> createState() =>
      _MemberLibraryReservationActionViewState();
}

class _MemberLibraryReservationActionViewState
    extends State<_MemberLibraryReservationActionView> {
  final _searchText = TextEditingController();
  LibraryCatalogSearch? _search;
  ReviewedLibraryReserve? _reserve;
  CancelToken? _pending;
  LibraryReservationWriteIssue? _error;
  bool _invalidSearch = false;
  bool _retrying = false;
  bool _confirmed = false;
  bool _inspectCancellation = false;
  late _LibraryReservationActionStage _stage;

  @override
  void initState() {
    super.initState();
    _stage = widget.cancellation == null
        ? _LibraryReservationActionStage.search
        : _LibraryReservationActionStage.confirmation;
  }

  @override
  void dispose() {
    _pending?.cancel();
    _searchText.dispose();
    _reserve = null;
    super.dispose();
  }

  bool _back() {
    if (_pending != null) {
      _pending?.cancel();
      setState(() {
        _pending = null;
        _error = LibraryReservationWriteIssue.unconfirmed;
      });
      return true;
    }
    if (_confirmed ||
        _error != null ||
        widget.cancellation != null ||
        _stage == _LibraryReservationActionStage.search ||
        _stage == _LibraryReservationActionStage.inspectHistory) {
      widget.onReturn();
      return true;
    }
    setState(() {
      if (_stage == _LibraryReservationActionStage.confirmation) {
        _stage = _retrying
            ? _LibraryReservationActionStage.inspectHistory
            : _LibraryReservationActionStage.books;
        if (!_retrying) _reserve = null;
      } else {
        _search = null;
        _stage = _LibraryReservationActionStage.search;
      }
    });
    return true;
  }

  void _browse() {
    final query = LibraryCatalogSearch.tryParse(_searchText.text);
    if (query == null) {
      setState(() => _invalidSearch = true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _invalidSearch = false;
      _search = query;
      _stage = _LibraryReservationActionStage.books;
    });
  }

  Future<void> _send() async {
    final reserve = _reserve;
    final cancellation = widget.cancellation;
    if (_pending != null ||
        _confirmed ||
        _error != null ||
        _stage != _LibraryReservationActionStage.confirmation ||
        (reserve == null && cancellation == null)) {
      return;
    }
    final token = CancelToken();
    final runtime = widget.runtime;
    final session = runtime.session;
    final epoch = session.protectedReadEpoch;
    final generation = session.generation;
    setState(() => _pending = token);
    bool current() =>
        mounted &&
        identical(token, _pending) &&
        !token.isCancelled &&
        session.generation == generation &&
        session.protectedReadEpoch == epoch &&
        !session.protectedReadsSuspended;
    try {
      if (cancellation case final review?) {
        await runtime.directory.cancelMemberLibraryReservation(
          widget.school,
          widget.access,
          review,
          cancel: token,
        );
      } else {
        await runtime.directory.reserveMemberLibraryBook(
          widget.school,
          widget.access,
          reserve!,
          cancel: token,
        );
      }
      if (!current()) return;
      setState(() {
        _pending = null;
        _confirmed = true;
        _reserve = null;
      });
    } on LibraryReservationWriteFailure catch (error) {
      if (current()) _failed(error.issue);
    } catch (_) {
      if (current()) _failed(LibraryReservationWriteIssue.unconfirmed);
    }
  }

  void _failed(LibraryReservationWriteIssue issue) => setState(() {
    _pending = null;
    _error = issue;
    if (issue != LibraryReservationWriteIssue.unconfirmed &&
        issue != LibraryReservationWriteIssue.notSent) {
      _reserve = null;
    }
  });

  @override
  Widget build(BuildContext context) {
    if (_pending != null) return const _Busy();
    final cancellation = widget.cancellation;
    if (_inspectCancellation && cancellation != null) {
      return _cancellationRecord(cancellation);
    }
    if (_error case final issue?) return _failure(issue);
    if (_confirmed) {
      return Semantics(
        liveRegion: true,
        child: _Notice(
          widget.cancellation == null
              ? 'Reservation request confirmed'
              : 'Reservation cancellation confirmed',
          'Check your current reservation status in the library.',
          actions: [('View my reservations', widget.onReturn)],
        ),
      );
    }
    return KeyedSubtree(
      key: ValueKey(_stage),
      child: switch (_stage) {
        _LibraryReservationActionStage.search => _searchForm(),
        _LibraryReservationActionStage.books => _books(_search!),
        _LibraryReservationActionStage.confirmation => _confirmation(),
        _LibraryReservationActionStage.inspectHistory => _inspectHistory(),
      },
    );
  }

  Widget _searchForm() => _List(
    count: 2,
    item: (_, index) => index == 0
        ? _Heading('Find a book to reserve', widget.school.displayName)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              const Text(
                'Search published books by title, author or ISBN, or leave blank to browse.',
              ),
              TextField(
                controller: _searchText,
                maxLength: 80,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _browse(),
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: null,
                decoration: const InputDecoration(
                  labelText: 'Title, author or ISBN',
                ),
              ),
              if (_invalidSearch)
                Semantics(
                  liveRegion: true,
                  child: const Text(
                    'Use at most 80 characters without hidden formatting.',
                  ),
                ),
              FilledButton(
                onPressed: _browse,
                child: const Text('Search reservation catalogue'),
              ),
            ],
          ),
  );

  Widget _books(LibraryCatalogSearch search) =>
      _WorkspacePager<LibraryReservableBooksPage, LibraryCatalogCursor>(
        load: (after, cancel) =>
            widget.runtime.directory.libraryReservableBooks(
              widget.school,
              widget.access,
              search,
              after: after,
              cancel: cancel,
            ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'Reservable books could not be loaded',
        content: (data, page, first, next) => _List(
          count: data.rows.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Choose a published book',
                widget.school.displayName,
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh published books',
              );
            }
            if (index == data.rows.length + 2) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.rows.isEmpty
                    ? (page == 1
                          ? 'No published books match this search.'
                          : 'No further published books were found.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final row = data.rows[index - 2];
            final book = row.book;
            return Card(
              child: ListTile(
                title: Text(book.title),
                subtitle: Text(
                  [
                    ?book.author,
                    if (book.isbn case final isbn?) 'ISBN: $isbn',
                    if (book.activeCopies == 0) 'No active copies to reserve',
                  ].join('\n'),
                ),
                trailing: book.activeCopies > 0
                    ? const Icon(Icons.chevron_right)
                    : null,
                onTap: book.activeCopies == 0
                    ? null
                    : () {
                        final sealed = ReviewedLibraryReserve.review(row);
                        if (sealed == null) return;
                        setState(() {
                          _reserve = sealed;
                          _stage = _LibraryReservationActionStage.confirmation;
                        });
                      },
              ),
            );
          },
        ),
      );

  Widget _confirmation() {
    final cancellation = widget.cancellation;
    final book = _reserve?.selection.book;
    return _List(
      count: 4,
      item: (_, index) => switch (index) {
        0 => _Heading(
          cancellation == null
              ? (_retrying
                    ? 'Review original reservation'
                    : 'Review reservation')
              : 'Review cancellation',
          widget.school.displayName,
        ),
        1 =>
          cancellation != null
              ? _LibraryReservationCard(cancellation.reservation)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Text(book!.title),
                    if (book.author case final author?) Text('Author: $author'),
                    if (book.isbn case final isbn?) Text('ISBN: $isbn'),
                  ],
                ),
        2 => Text(
          cancellation != null
              ? 'Confirm to cancel only this reservation. The school will check it has not changed.'
              : _retrying
              ? 'This submits the original unchanged request for the same edition, not a new hold.'
              : 'Request a place in the queue for your own account. This does not assign a specific copy.',
        ),
        _ => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FilledButton(
              onPressed: _send,
              child: Text(
                cancellation != null
                    ? 'Confirm reservation cancellation'
                    : _retrying
                    ? 'Retry original reservation'
                    : 'Confirm reservation request',
              ),
            ),
            TextButton(
              onPressed: _back,
              child: Text(
                cancellation != null
                    ? 'Keep reservation'
                    : 'Go back without sending',
              ),
            ),
          ],
        ),
      },
    );
  }

  Widget _inspectHistory() =>
      _WorkspacePager<MemberLibraryReservationsPage, LibraryReservationCursor>(
        load: (after, cancel) =>
            widget.runtime.directory.memberLibraryReservations(
              widget.school,
              widget.access,
              after: after,
              cancel: cancel,
            ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'Your reservations could not be checked',
        content: (data, page, first, next) {
          final currentHold = _reserve?.hasCurrentHoldOn(data) ?? false;
          return _List(
            count: data.rows.length + 4,
            item: (_, index) {
              if (index == 0) {
                return _Heading(
                  'Check my reservations',
                  widget.school.displayName,
                );
              }
              if (index == 1) {
                if (currentHold) {
                  return Semantics(
                    liveRegion: true,
                    child: const Text(
                      'The school lists a current hold for this edition. This does not confirm which request created it.',
                    ),
                  );
                }
                return _WorkspacePageStart(
                  page: page,
                  first: first,
                  label: 'Refresh my reservation check',
                );
              }
              if (index == data.rows.length + 2) {
                return _WorkspacePageEnd(
                  page: page,
                  empty: data.rows.isEmpty
                      ? 'No reservations are shown on this page.'
                      : null,
                  onNext: currentHold || data.next == null
                      ? null
                      : () => next(data.next!),
                );
              }
              if (index == data.rows.length + 3) {
                if (currentHold) {
                  return OutlinedButton(
                    onPressed: widget.onReturn,
                    child: const Text('View my reservations'),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'If you still cannot confirm the request, you can review and retry the original unchanged request.',
                    ),
                    OutlinedButton(
                      onPressed: () => setState(() {
                        _retrying = true;
                        _stage = _LibraryReservationActionStage.confirmation;
                      }),
                      child: const Text('Review original request'),
                    ),
                  ],
                );
              }
              return _LibraryReservationCard(data.rows[index - 2]);
            },
          );
        },
      );

  Widget _cancellationRecord(ReviewedLibraryCancellation cancellation) =>
      _WorkspacePager<({MemberLibraryReservation? record}), Never>(
        load: (_, cancel) async => (
          record: await widget.runtime.directory.ownCancellationRecord(
            widget.school,
            widget.access,
            cancellation,
            cancel: cancel,
          ),
        ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'The selected reservation could not be verified',
        content: (data, page, refresh, _) {
          final record = data.record;
          return _List(
            count: 4,
            item: (_, index) => switch (index) {
              0 => _Heading(
                'Check the selected reservation',
                widget.school.displayName,
              ),
              1 => Semantics(
                liveRegion: true,
                child: record != null
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(record.title),
                          Text('School record: ${record.state.label}'),
                          const Text(
                            'This is the current school record, not proof of which request changed it.',
                          ),
                        ],
                      )
                    : const Text(
                        'The selected reservation could not be verified. This does not confirm cancellation.',
                      ),
              ),
              2 => _WorkspacePageStart(
                page: page,
                first: refresh,
                label: 'Recheck this reservation',
              ),
              _ => OutlinedButton(
                onPressed: widget.onReturn,
                child: const Text('View my reservations'),
              ),
            },
          );
        },
      );

  Widget _failure(LibraryReservationWriteIssue issue) {
    final (title, copy) = switch (issue) {
      LibraryReservationWriteIssue.denied => (
        'Reservation access is no longer available',
        'Only the current verified learner can request or cancel their own hold.',
      ),
      LibraryReservationWriteIssue.signedOut => (
        'Your session is no longer accepted',
        'Sign in again to check your reservations.',
      ),
      LibraryReservationWriteIssue.stale => (
        'The reservation change was not accepted',
        'The book, reservation, or eligibility may have changed. Check your current reservations.',
      ),
      LibraryReservationWriteIssue.notSent => (
        'The reservation change could not be verified',
        'No change was sent this time. Check your current reservations before trying again.',
      ),
      LibraryReservationWriteIssue.unconfirmed => (
        'The reservation change could not be confirmed',
        'The school may have received it. Check your current reservations.',
      ),
    };
    return Semantics(
      liveRegion: true,
      child: _Notice(
        title,
        copy,
        actions: [
          if (issue == LibraryReservationWriteIssue.signedOut)
            ('Sign out', widget.runtime.session.signOut)
          else
            (
              'Check my reservations',
              () {
                if (_reserve == null || widget.cancellation != null) {
                  widget.onReturn();
                } else {
                  setState(() {
                    _error = null;
                    _stage = _LibraryReservationActionStage.inspectHistory;
                  });
                }
              },
            ),
          if (issue == LibraryReservationWriteIssue.unconfirmed &&
              widget.cancellation != null)
            (
              'Check this reservation',
              () => setState(() => _inspectCancellation = true),
            ),
        ],
      ),
    );
  }
}
