part of 'workspace_screen.dart';

class _MyChildrenView extends StatefulWidget {
  const _MyChildrenView({
    required this.school,
    required this.runtime,
    required this.openFees,
    required this.openHomework,
    required this.openExams,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ValueChanged<FamilyAccess> openFees;
  final ValueChanged<FamilyAccess> openHomework;
  final ValueChanged<FamilyAccess> openExams;

  @override
  State<_MyChildrenView> createState() => _MyChildrenViewState();
}

class _MyChildrenViewState extends State<_MyChildrenView> {
  List<LinkedChild> _children = const [];
  LinkedChildCursor? _next;
  FamilyAccess? _familyAccess;
  LinkedChildCursor? _requestedAfter;
  Object? _error;
  CancelToken? _request;
  int _page = 1;

  @override
  void initState() {
    super.initState();
    _load(null, 1);
  }

  @override
  void dispose() {
    _request?.cancel();
    _children = const [];
    _next = null;
    _familyAccess = null;
    _requestedAfter = null;
    super.dispose();
  }

  Future<void> _load(LinkedChildCursor? after, int page) async {
    if (_request != null) return;
    final request = CancelToken();
    final session = widget.runtime.session;
    final generation = session.generation;
    final readEpoch = session.protectedReadEpoch;
    setState(() {
      // Do not keep older pages visible: a link may have been revoked.
      _children = const [];
      _next = null;
      _familyAccess = null;
      _error = null;
      _requestedAfter = after;
      _page = page;
      _request = request;
    });
    bool current() =>
        mounted &&
        identical(request, _request) &&
        !request.isCancelled &&
        session.generation == generation &&
        session.protectedReadEpoch == readEpoch &&
        !session.protectedReadsSuspended;
    try {
      final result = await widget.runtime.directory.myChildren(
        widget.school,
        after: after,
        cancel: request,
      );
      if (!current()) return;
      setState(() {
        _children = result.children;
        _next = result.next;
        _familyAccess = result.familyAccess;
        _request = null;
      });
    } catch (error) {
      if (!current()) return;
      setState(() {
        if (error is DirectoryFailure &&
            (error.kind == DirectoryFailureKind.forbidden ||
                error.kind == DirectoryFailureKind.signInRequired)) {
          _requestedAfter = null;
        }
        _error = error;
        _request = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_request != null) return const _Busy();
    final error = _error;
    if (error != null) {
      return Semantics(
        liveRegion: true,
        child: _ErrorNotice(
          error,
          retry: () => _load(_requestedAfter, _page),
          signOut: widget.runtime.session.signOut,
          unavailableTitle: 'My children could not be loaded',
        ),
      );
    }
    final next = _next;
    final family = _familyAccess;
    final childOffset = family == null ? 2 : 5;
    return KeyedSubtree(
      key: ValueKey(_page),
      child: _List(
        count: _children.length + childOffset + 1,
        item: (_, index) {
          if (index == 0) {
            return _Heading(
              'My children',
              '${widget.school.displayName} · Read only',
            );
          }
          if (index == 1) {
            return Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                onPressed: () => _load(null, 1),
                child: Text(
                  _page == 1 ? 'Refresh children' : 'Return to first page',
                ),
              ),
            );
          }
          if (index == 2 && family != null) {
            return Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                onPressed: () => widget.openFees(family),
                icon: const Icon(Icons.receipt_long_outlined),
                label: const Text('View family invoices'),
              ),
            );
          }
          if (index == 3 && family != null) {
            return Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                onPressed: () => widget.openHomework(family),
                icon: const Icon(Icons.assignment_outlined),
                label: const Text('View family homework'),
              ),
            );
          }
          if (index == 4 && family != null) {
            return Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                onPressed: () => widget.openExams(family),
                icon: const Icon(Icons.event_note_outlined),
                label: const Text('View examinations'),
              ),
            );
          }
          if (index < _children.length + childOffset) {
            return Card(
              child: ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(_children[index - childOffset].displayName),
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  _children.isEmpty
                      ? _page == 1
                            ? 'No children are linked to your account at this school.'
                            : 'No more linked children were found.'
                      : 'Page $_page',
                ),
              ),
              if (next != null)
                FilledButton(
                  onPressed: () => _load(next, _page + 1),
                  child: const Text('Next page'),
                ),
            ],
          );
        },
      ),
    );
  }
}
