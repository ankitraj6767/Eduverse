part of 'workspace_screen.dart';

class _StaffAssignedLearningView extends StatefulWidget {
  const _StaffAssignedLearningView({
    super.key,
    required this.school,
    required this.assigned,
    required this.runtime,
  });

  final SchoolMembership school;
  final AssignedClass assigned;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffAssignedLearningView> createState() =>
      _StaffAssignedLearningViewState();
}

class _StaffAssignedLearningViewState
    extends State<_StaffAssignedLearningView> {
  late final int _epoch = widget.runtime.session.protectedReadEpoch;
  final _pages = <StaffAssignedCourseCursor?>[null];
  StaffAssignedCoursesPage? _page;
  StaffAssignedCourse? _selection;
  StaffAssignedCourseDetail? _detail;
  CancelToken? _request;
  bool _busy = true;

  bool get _current =>
      mounted &&
      widget.runtime.session.phase == SessionPhase.signedIn &&
      !widget.runtime.session.protectedReadsSuspended &&
      widget.runtime.session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _loadPage();
  }

  @override
  void dispose() {
    _request?.cancel();
    super.dispose();
  }

  CancelToken _freshRequest() {
    _request?.cancel();
    return _request = CancelToken();
  }

  bool _accept(CancelToken request) => _current && identical(_request, request);

  Future<void> _loadPage() async {
    if (!_current) return;
    final request = _freshRequest();
    setState(() {
      _busy = true;
      _selection = null;
      _detail = null;
      _page = null;
    });
    StaffAssignedCoursesPage? loaded;
    try {
      loaded = await widget.runtime.directory.assignedStaffCourses(
        widget.school,
        widget.assigned,
        after: _pages.last,
        cancel: request,
      );
    } catch (_) {
      // An unverified page is neither an empty class nor retained content.
    }
    if (!_accept(request)) return;
    setState(() {
      _page = loaded;
      _busy = false;
    });
  }

  Future<void> _openCourse(StaffAssignedCourse selection) async {
    if (!_current || _busy) return;
    final request = _freshRequest();
    setState(() {
      _busy = true;
      _page = null;
      _selection = selection;
      _detail = null;
    });
    StaffAssignedCourseDetail? loaded;
    try {
      loaded = await widget.runtime.directory.checkAssignedStaffCourse(
        widget.school,
        widget.assigned,
        selection,
        cancel: request,
      );
    } catch (_) {
      // Never leave prior lesson content visible after an uncertain read.
    }
    if (!_accept(request)) return;
    setState(() {
      _detail = loaded;
      _busy = false;
    });
  }

  bool _back() {
    if (!_current) return false;
    if (_selection != null) {
      _loadPage();
      return true;
    }
    if (_pages.length == 1) return false;
    _pages.removeLast();
    _loadPage();
    return true;
  }

  static String _stateLabel(StaffCourseState state) => switch (state) {
    StaffCourseState.draft => 'Draft · Not released',
    StaffCourseState.published => 'Published',
    StaffCourseState.archived => 'Archived',
  };

  @override
  Widget build(BuildContext context) {
    if (!_current) {
      return const Center(child: Text('Class courses could not be verified.'));
    }
    if (_busy) return const _Busy();
    final detail = _detail;
    final page = _page;
    final opened = _selection != null;
    final children = <Widget>[
      if (detail != null) ...[
        _Heading(
          detail.title,
          '${detail.subject} · ${_stateLabel(detail.state)}',
        ),
        Text(detail.summary),
        if (detail.lessons.isEmpty) const Text('No lessons were returned.'),
        for (final lesson in detail.lessons)
          Card(
            child: ExpansionTile(
              title: Text(lesson.title),
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(lesson.body),
                ),
              ],
            ),
          ),
        TextButton(onPressed: _loadPage, child: const Text('Back to courses')),
      ] else ...[
        const _Heading('Class courses', 'Read-only review'),
        if (opened)
          const Text('This course could not be verified. Reload its list.'),
        if (!opened && page == null)
          const Text('This class course page could not be verified.'),
        if (!opened && page?.items.isEmpty == true)
          const Text('No courses are available on this page.'),
        if (page != null)
          for (final course in page.items)
            Card(
              child: ListTile(
                title: Text(course.title),
                subtitle: Text(
                  '${course.subject} · ${_stateLabel(course.state)}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _openCourse(course),
              ),
            ),
        if (opened || page == null)
          TextButton(
            onPressed: _loadPage,
            child: Text(opened ? 'Back to courses' : 'Retry this page'),
          ),
        if (page?.next case final next?)
          TextButton(
            onPressed: () {
              if (_busy) return;
              _pages.add(next);
              _loadPage();
            },
            child: const Text('Next page'),
          ),
        if (!opened && _pages.length > 1)
          TextButton(onPressed: _back, child: const Text('Previous page')),
      ],
    ];
    return _List(count: children.length, item: (_, i) => children[i]);
  }
}
