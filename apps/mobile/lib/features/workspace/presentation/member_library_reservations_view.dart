part of 'workspace_screen.dart';

enum _LibraryReservationStage { entry, own, children, linked, check, action }

class _MemberLibraryReservationsView extends StatefulWidget {
  const _MemberLibraryReservationsView({
    required this.school,
    required this.runtime,
    required this.access,
    super.key,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final LibraryCatalogAccess access;

  @override
  State<_MemberLibraryReservationsView> createState() =>
      _MemberLibraryReservationsViewState();
}

class _MemberLibraryReservationsViewState
    extends State<_MemberLibraryReservationsView> {
  _LibraryReservationStage _stage = _LibraryReservationStage.entry;
  LibraryLoanChild? _child;
  MemberLibraryReservation? _selectedHold;
  ({LibraryReservationCursor after, int page})? _ownReturn;
  ReviewedLibraryCancellation? _cancellation;
  final _action = GlobalKey<_MemberLibraryReservationActionViewState>();

  void _returnFromAction() => setState(() {
    _cancellation = null;
    _ownReturn = null;
    _stage = _LibraryReservationStage.own;
  });

  void _returnFromCheck() => setState(() {
    _selectedHold = null;
    _stage = _LibraryReservationStage.own;
  });

  bool _back() {
    if (_stage == _LibraryReservationStage.entry) return false;
    if (_stage == _LibraryReservationStage.check) {
      _returnFromCheck();
      return true;
    }
    if (_stage == _LibraryReservationStage.action) {
      return _action.currentState?._back() ?? true;
    }
    setState(() {
      if (_stage == _LibraryReservationStage.linked) {
        _stage = _LibraryReservationStage.children;
      } else {
        _stage = _LibraryReservationStage.entry;
      }
      _child = null;
      _ownReturn = null;
    });
    return true;
  }

  @override
  Widget build(BuildContext context) => KeyedSubtree(
    key: ValueKey(_stage),
    child: switch (_stage) {
      _LibraryReservationStage.entry => _entry(),
      _LibraryReservationStage.own => _history(),
      _LibraryReservationStage.children => _children(),
      _LibraryReservationStage.linked => _history(child: _child!),
      _LibraryReservationStage.check => _check(_selectedHold!),
      _LibraryReservationStage.action => _MemberLibraryReservationActionView(
        key: _action,
        school: widget.school,
        runtime: widget.runtime,
        access: widget.access,
        cancellation: _cancellation,
        onReturn: _returnFromAction,
      ),
    },
  );

  Widget _entry() => _WorkspacePager<LibraryReservationAccess, Never>(
    load: (_, cancel) => widget.runtime.directory.libraryReservationAccess(
      widget.school,
      widget.access,
      cancel: cancel,
    ),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Library reservation access could not be verified',
    content: (access, page, first, _) => _List(
      count: 3,
      item: (_, index) => switch (index) {
        0 => _Heading('Library reservations', widget.school.displayName),
        1 => _WorkspacePageStart(
          page: page,
          first: first,
          label: 'Refresh reservation access',
        ),
        _ => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            if (!access.canReadOwn && !access.canReadLinked)
              const Text(
                'Library reservations are not available for this account.',
              ),
            if (access.canReadOwn)
              OutlinedButton(
                onPressed: () =>
                    setState(() => _stage = _LibraryReservationStage.own),
                child: const Text('My reservations'),
              ),
            if (access.canReadLinked)
              OutlinedButton(
                onPressed: () =>
                    setState(() => _stage = _LibraryReservationStage.children),
                child: const Text('Linked child reservations'),
              ),
          ],
        ),
      },
    ),
  );

  Widget _children() =>
      _WorkspacePager<LibraryLoanChildrenPage, LibraryLoanChildCursor>(
        load: (after, cancel) =>
            widget.runtime.directory.libraryReservationChildren(
              widget.school,
              widget.access,
              after: after,
              cancel: cancel,
            ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'Linked reservation access could not be verified',
        content: (data, page, first, next) => _List(
          count: data.children.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Choose a linked child',
                widget.school.displayName,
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
                          : 'No further linked children were found.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final child = data.children[index - 2];
            return Card(
              child: ListTile(
                title: Text(child.displayName),
                subtitle: const Text('View reservation history'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() {
                  _child = child;
                  _stage = _LibraryReservationStage.linked;
                }),
              ),
            );
          },
        ),
      );

  Widget _history({
    LibraryLoanChild? child,
  }) => _WorkspacePager<MemberLibraryReservationsPage, LibraryReservationCursor>(
    load: (after, cancel) => widget.runtime.directory.memberLibraryReservations(
      widget.school,
      widget.access,
      child: child,
      after: after,
      cancel: cancel,
    ),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Library reservations could not be loaded',
    initialPosition: child == null ? _ownReturn : null,
    content: (data, page, first, next) => _List(
      count: data.rows.length + (child == null ? 5 : 4),
      item: (_, index) {
        if (index == 0) {
          return _Heading(
            child == null ? 'My reservations' : 'Linked reservation history',
            widget.school.displayName,
          );
        }
        if (index == 1) {
          return const Text(
            'Queue positions can change. A ready reservation does not promise a specific copy.',
          );
        }
        if (index == 2) {
          return _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh reservations',
          );
        }
        if (index == data.rows.length + 3) {
          return _WorkspacePageEnd(
            page: page,
            empty: data.rows.isEmpty
                ? (page == 1
                      ? 'No reservations are listed.'
                      : 'No further reservations were found.')
                : null,
            onNext: data.next == null ? null : () => next(data.next!),
          );
        }
        if (child == null && index == data.rows.length + 4) {
          return Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: () =>
                  setState(() => _stage = _LibraryReservationStage.action),
              child: const Text('Find a book to reserve'),
            ),
          );
        }
        final row = data.rows[index - 3];
        return _LibraryReservationCard(
          row,
          checkCurrentHold: child == null && row.canCheckCurrentHold
              ? () => setState(() {
                  final after = row.ownHistoryCursor;
                  _ownReturn = after == null ? null : (after: after, page: page);
                  _selectedHold = row;
                  _stage = _LibraryReservationStage.check;
                })
              : null,
          reviewCancellation: child == null && row.canReviewCancellation
              ? () {
                  final review = ReviewedLibraryCancellation.review(row);
                  if (review == null) return;
                  setState(() {
                    _cancellation = review;
                    _stage = _LibraryReservationStage.action;
                  });
                }
              : null,
        );
      },
    ),
  );

  Widget _check(MemberLibraryReservation selection) =>
      _WorkspacePager<({MemberLibraryReservation? row}), Never>(
        load: (_, cancel) async => (
          row: await widget.runtime.directory.currentOwnLibraryReservation(
            widget.school,
            widget.access,
            selection,
            cancel: cancel,
          ),
        ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'The selected reservation could not be checked',
        content: (data, page, first, _) => _List(
          count: 4,
          item: (_, index) => switch (index) {
            0 => _Heading('Selected reservation', widget.school.displayName),
            1 => OutlinedButton(
              onPressed: _returnFromCheck,
              child: const Text('Return to my reservations'),
            ),
            2 => _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Check the same reservation again',
            ),
            _ => switch (data.row) {
              final row? => _LibraryReservationCard(row),
              null => const Text(
                'This exact reservation could not be verified. '
                'No other reservation is shown.',
              ),
            },
          },
        ),
      );
}

class _LibraryReservationCard extends StatelessWidget {
  const _LibraryReservationCard(
    this.row, {
    this.checkCurrentHold,
    this.reviewCancellation,
  });
  final MemberLibraryReservation row;
  final VoidCallback? checkCurrentHold;
  final VoidCallback? reviewCancellation;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Semantics(
            header: true,
            child: Text(
              row.title,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          Text('Status: ${row.state.label}'),
          if (row.position case final position?)
            Text(
              'Current queue position: ${MaterialLocalizations.of(context).formatDecimal(position)}',
            )
          else if (row.state == LibraryReservationState.waiting)
            const Text('No current queue position'),
          Text(
            'Expiry begins on ${MaterialLocalizations.of(context).formatFullDate(row.expiresOn)} '
            '(school calendar at reservation).',
          ),
          if (checkCurrentHold case final check?)
            OutlinedButton(
              onPressed: check,
              child: const Text('Check current hold'),
            ),
          if (reviewCancellation case final review?)
            OutlinedButton(
              onPressed: review,
              child: const Text('Review reservation cancellation'),
            ),
        ],
      ),
    ),
  );
}
