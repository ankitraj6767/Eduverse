part of 'workspace_screen.dart';

class _MyChildrenView extends StatefulWidget {
  const _MyChildrenView({
    required this.school,
    required this.runtime,
    required this.chooseAnotherSchool,
    required this.openFees,
    required this.openHomework,
    required this.openExams,
    required this.openReports,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback chooseAnotherSchool;
  final ValueChanged<FamilyAccess> openFees;
  final ValueChanged<FamilyAccess> openHomework;
  final ValueChanged<FamilyAccess> openExams;
  final ValueChanged<ReportCardChild> openReports;

  @override
  State<_MyChildrenView> createState() => _MyChildrenViewState();
}

class _MyChildrenViewState extends State<_MyChildrenView> {
  LinkedChildPage? _linked;
  LinkedChildCursor? _requestedAfter;
  Object? _error;
  CancelToken? _request;
  int _page = 1;
  bool _pointMode = false, _pointUnavailable = false;
  CancelToken? _pointRequest;
  AccessLease? _pointLease;
  VoidCallback? _pointCleanup;
  Timer? _pointExpiry;
  String? _pointName;

  void _clearPoint({bool unavailable = false}) {
    _pointRequest?.cancel();
    _pointRequest = null;
    _pointCleanup?.call();
    _pointCleanup = null;
    _pointExpiry?.cancel();
    _pointExpiry = null;
    _pointLease = null;
    _pointName = null;
    _pointUnavailable = unavailable;
    _pointMode = unavailable;
  }

  void _pointRetired() {
    if (mounted && _pointMode) {
      setState(() => _clearPoint(unavailable: true));
    }
  }

  Future<void> _checkLink(LinkedChildPage page, LinkedChild child) async {
    if (!_isCurrentPage(page) || _pointMode) return;
    final runtime = widget.runtime;
    final school = widget.school;
    final session = runtime.session;
    if (session.phase != SessionPhase.signedIn ||
        session.protectedReadsSuspended) {
      return;
    }
    final generation = session.generation, epoch = session.protectedReadEpoch;
    final request = CancelToken();
    setState(() {
      _clearPoint();
      // Do not show stale page names or family controls during the point check.
      _linked = null;
      _pointMode = true;
      _pointRequest = request;
    });

    bool current() =>
        mounted && _pointMode &&
        identical(runtime, widget.runtime) &&
        identical(school, widget.school) &&
        identical(request, _pointRequest) &&
        !request.isCancelled &&
        session.phase == SessionPhase.signedIn &&
        session.generation == generation &&
        session.protectedReadEpoch == epoch &&
        !session.protectedReadsSuspended;

    try {
      final lease = await session.access();
      if (!current() || !session.isCurrentBearer(lease)) {
        if (mounted && identical(request, _pointRequest)) _pointRetired();
        return;
      }
      _pointLease = lease;
      _pointCleanup = session.registerAccessCleanup(lease, _pointRetired);
      _pointExpiry = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (!session.isCurrentBearer(lease) ||
            !identical(runtime, widget.runtime) ||
            !identical(school, widget.school)) {
          _pointRetired();
        }
      });
      final name = await runtime.directory.confirmLinkedChild(
        school, page, child, lease, cancel: request,
      );
      if (!current() || !session.isCurrentBearer(lease)) {
        if (mounted && identical(request, _pointRequest)) _pointRetired();
        return;
      }
      setState(() {
        _pointRequest = null;
        _pointName = name;
      });
    } catch (_) {
      if (mounted && identical(request, _pointRequest)) _pointRetired();
    }
  }

  void _backToLinkedChildren() {
    if (!_pointMode) return;
    final after = _requestedAfter, page = _page;
    setState(_clearPoint);
    // A deliberate return refreshes the original list; never reuse hidden names
    // or automatically scan for the selected child after an unavailable point.
    unawaited(_load(after, page));
  }

  Widget _pointContent() {
    final lease = _pointLease;
    if (lease != null && !widget.runtime.session.isCurrentBearer(lease)) {
      _clearPoint(unavailable: true);
    }
    final name = _pointName;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _Heading('Current linked child', '${widget.school.displayName} · Read only'),
        if (_pointRequest != null) const _Busy(),
        if (_pointUnavailable)
          Semantics(
            liveRegion: true,
            child: const Text('This exact link could not be verified. No link status was inferred.'),
          ),
        if (name != null) ...[
          Text(name),
          const Text('Current link confirmed by the school. This is a read-only check, not a change to your access.'),
        ],
        OutlinedButton(
          onPressed: _backToLinkedChildren,
          child: const Text('Back to linked children'),
        ),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    _load(null, 1);
  }

  void _clearScope() {
    _clearPoint();
    _request?.cancel();
    _linked = null;
    _requestedAfter = null;
    _error = null;
  }

  void _chooseAnotherSchool() {
    _clearScope();
    widget.chooseAnotherSchool();
  }

  @override
  void didUpdateWidget(covariant _MyChildrenView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_pointMode && (!identical(oldWidget.school, widget.school) ||
        !identical(oldWidget.runtime, widget.runtime))) {
      _clearPoint(unavailable: true);
      _requestedAfter = null;
      _page = 1;
    }
  }

  @override
  void dispose() {
    _clearScope();
    super.dispose();
  }

  Future<void> _load(LinkedChildCursor? after, int page) async {
    if (_request != null || _pointMode) return;
    final request = CancelToken();
    final session = widget.runtime.session;
    final generation = session.generation;
    final readEpoch = session.protectedReadEpoch;
    setState(() {
      // Do not keep older pages visible: a link may have been revoked.
      _linked = null;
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
        _linked = result;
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

  bool _isCurrentPage(LinkedChildPage page) => !_pointMode && canUseLinkedChildrenShortcut(
    mounted: mounted,
    requestInFlight: _request != null,
    issuedPage: page,
    displayedPage: _linked,
  );

  void _openFamily(
    LinkedChildPage page,
    FamilyAccess family,
    ValueChanged<FamilyAccess> open,
  ) {
    // A refresh, pagination or a school switch may have retired this page
    // before its old control is rebuilt. The workspace also rechecks scope.
    if (_isCurrentPage(page)) open(family);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            onPressed: _chooseAnotherSchool,
            icon: const Icon(Icons.swap_horiz_rounded),
            label: const Text('Choose another school'),
          ),
        ),
      ),
      Expanded(child: _content()),
    ],
  );

  Widget _content() {
    if (_pointMode) return _pointContent();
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
    final page = _linked;
    if (page == null) return const _Busy();
    final next = page.next;
    final family = page.familyAccess;
    final children = page.children;
    final childOffset = family == null ? 2 : 5;
    return KeyedSubtree(
      key: ValueKey(_page),
      child: _List(
        count: children.length + childOffset + 1,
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
                onPressed: () {
                  if (_isCurrentPage(page)) _load(null, 1);
                },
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
                onPressed: () => _openFamily(page, family, widget.openFees),
                icon: const Icon(Icons.receipt_long_outlined),
                label: const Text('View family invoices'),
              ),
            );
          }
          if (index == 3 && family != null) {
            return Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                onPressed: () => _openFamily(page, family, widget.openHomework),
                icon: const Icon(Icons.assignment_outlined),
                label: const Text('View family homework'),
              ),
            );
          }
          if (index == 4 && family != null) {
            return Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                onPressed: () => _openFamily(page, family, widget.openExams),
                icon: const Icon(Icons.event_note_outlined),
                label: const Text('View examinations'),
              ),
            );
          }
          if (index < children.length + childOffset) {
            final child = children[index - childOffset];
            return Card(
              child: ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(child.displayName),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextButton(
                      onPressed: () {
                        if (!_isCurrentPage(page)) return;
                        final reportChild = widget.runtime.directory
                            .reportCardChildFromLinkedPage(
                              widget.school,
                              page,
                              child,
                            );
                        if (reportChild != null) widget.openReports(reportChild);
                      },
                      child: const Text('View released report cards'),
                    ),
                    TextButton(
                      onPressed: () => _checkLink(page, child),
                      child: const Text('Check this link'),
                    ),
                  ],
                ),
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  children.isEmpty
                      ? _page == 1
                            ? 'No children are linked to your account at this school.'
                            : 'No more linked children were found.'
                      : 'Page $_page',
                ),
              ),
              if (next != null)
                FilledButton(
                  onPressed: () {
                    if (_isCurrentPage(page)) _load(next, _page + 1);
                  },
                  child: const Text('Next page'),
                ),
            ],
          );
        },
      ),
    );
  }
}
