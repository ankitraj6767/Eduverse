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
  bool _browsingQuizStatus = false;
  bool _editingPrivateDraft = false;
  bool _publishingPrivateDraft = false;
  bool _appendingPrivateDraft = false;
  bool _freshAfterEdit = false;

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
  void didUpdateWidget(covariant _StaffAssignedLearningView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((_editingPrivateDraft || _publishingPrivateDraft || _appendingPrivateDraft) &&
        (!identical(widget.school, oldWidget.school) ||
         !identical(widget.assigned, oldWidget.assigned) ||
         !identical(widget.runtime, oldWidget.runtime))) {
      _clearEditReturn();
    }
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
      _browsingQuizStatus = false;
      _editingPrivateDraft = false;
      _publishingPrivateDraft = false;
      _appendingPrivateDraft = false;
      _freshAfterEdit = false;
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

  void _clearEditReturn() {
    _request?.cancel();
    _request = null;
    _editingPrivateDraft = false;
    _publishingPrivateDraft = false;
    _appendingPrivateDraft = false;
    _browsingQuizStatus = false;
    _selection = null;
    _detail = null;
    _page = null;
    _pages
      ..clear()
      ..add(null);
    _busy = false;
    _freshAfterEdit = true;
  }

  void _leavePrivateDraftEdit() {
    if (!mounted) return;
    setState(_clearEditReturn);
  }

  bool _back() {
    if (!_current) return false;
    if (_editingPrivateDraft || _publishingPrivateDraft || _appendingPrivateDraft) {
      _leavePrivateDraftEdit();
      return true;
    }
    if (_browsingQuizStatus) {
      setState(() => _browsingQuizStatus = false);
      return true;
    }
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
    final selection = _selection;
    final opened = selection != null;
    if (_editingPrivateDraft && selection != null && detail != null) {
      return _AssignedCourseDraftEditView(
        key: ValueKey(('assigned-course-draft-edit', widget.school,
          widget.assigned, widget.runtime, selection)),
        school: widget.school,
        assigned: widget.assigned,
        choice: selection,
        runtime: widget.runtime,
        onBack: _leavePrivateDraftEdit,
      );
    }
    if (_publishingPrivateDraft && selection != null && detail != null) {
      return _AssignedCoursePublicationView(
        key: ValueKey(('assigned-course-publication', widget.school,
          widget.assigned, widget.runtime, selection)),
        school: widget.school,
        assigned: widget.assigned,
        choice: selection,
        runtime: widget.runtime,
        onBack: _leavePrivateDraftEdit,
      );
    }
    if (_appendingPrivateDraft && selection != null && detail != null) {
      return _AssignedCourseAppendView(
        key: ValueKey(('assigned-course-append', widget.school, widget.assigned, widget.runtime, selection, _epoch)),
        school: widget.school, assigned: widget.assigned, choice: selection,
        runtime: widget.runtime, onBack: _leavePrivateDraftEdit,
      );
    }
    if (_browsingQuizStatus && selection != null && detail != null) {
      return _ManagedCourseQuizStatusView(
        school: widget.school,
        runtime: widget.runtime,
        course: selection,
        close: () => setState(() => _browsingQuizStatus = false),
      );
    }
    final children = <Widget>[
      if (detail != null) ...[
        _Heading(
          detail.title,
          '${detail.subject} · ${_stateLabel(detail.state)}',
        ),
        Text(detail.summary),
        if (selection != null &&
            detail.state != StaffCourseState.archived &&
            widget.school.canReviewManagedCourseQuizStatus)
          OutlinedButton(
            onPressed: () => setState(() => _browsingQuizStatus = true),
            child: const Text('Review this course’s quiz records'),
          ),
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
        if (selection != null &&
            widget.runtime.directory.canReviewAssignedCourseDraft(
              widget.school, widget.assigned, selection,
            ))
          OutlinedButton(
            onPressed: () => setState(() => _editingPrivateDraft = true),
            child: const Text('Review private course title and summary edit'),
          ),
        if (selection != null &&
            detail.lessons.isNotEmpty &&
            widget.runtime.directory.canReviewAssignedCoursePublication(
              widget.school, widget.assigned, selection,
            ))
          OutlinedButton(
            onPressed: () => setState(() => _publishingPrivateDraft = true),
            child: const Text('Review private course publication'),
          ),
        if (selection != null && detail.state == StaffCourseState.draft && detail.lessons.length < 200 &&
            widget.runtime.directory.canReviewAssignedCourseAppend(widget.school, widget.assigned, selection))
          OutlinedButton(
            onPressed: () => setState(() => _appendingPrivateDraft = true),
            child: const Text('Review one new private lesson'),
          ),
        TextButton(onPressed: _loadPage, child: const Text('Back to courses')),
      ] else ...[
        const _Heading('Class courses', 'Read-only review'),
        if (opened)
          const Text('This course could not be verified. Reload its list.'),
        if (_freshAfterEdit)
          const Text('Load a fresh course page before reviewing another private course.'),
        if (!_freshAfterEdit && !opened && page == null)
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
            child: Text(_freshAfterEdit ? 'Load fresh course page' :
              opened ? 'Back to courses' : 'Retry this page'),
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

class _ManagedCourseQuizStatusView extends StatefulWidget {
  const _ManagedCourseQuizStatusView({
    required this.school,
    required this.runtime,
    required this.course,
    required this.close,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StaffAssignedCourse course;
  final VoidCallback close;

  @override
  State<_ManagedCourseQuizStatusView> createState() =>
      _ManagedCourseQuizStatusViewState();
}

class _ManagedCourseQuizStatusViewState
    extends State<_ManagedCourseQuizStatusView> {
  late final SchoolMembership _school;
  late final WorkspaceRuntime _runtime;
  late final StaffAssignedCourse _course;
  late final WorkspaceSession _session;
  late final int _account;
  late final int _epoch;
  final _positions = <StaffCourseQuizStatusCursor?>[null];
  CancelToken? _pending;
  StaffCourseQuizStatusPage? _page;
  StaffCourseQuizStatus? _checked;
  bool _point = false;
  bool _failed = false;

  bool get _current =>
      mounted &&
      identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) &&
      identical(widget.course, _course) &&
      _school.canReviewManagedCourseQuizStatus &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _account == _session.generation &&
      _epoch == _session.protectedReadEpoch;

  @override
  void initState() {
    super.initState();
    _school = widget.school;
    _runtime = widget.runtime;
    _course = widget.course;
    _session = _runtime.session;
    _account = _session.generation;
    _epoch = _session.protectedReadEpoch;
    _session.addListener(_changed);
  }

  void _changed() {
    if (_current || !mounted) return;
    _pending?.cancel();
    setState(() {
      _pending = null;
      _page = null;
      _checked = null;
      _positions
        ..clear()
        ..add(null);
      _point = false;
      _failed = false;
    });
  }

  @override
  void dispose() {
    _session.removeListener(_changed);
    _pending?.cancel();
    super.dispose();
  }

  Future<void> _load({StaffCourseQuizStatus? selected}) async {
    if (!_current || _pending != null) return;
    if (selected != null && !(_page?.rows.contains(selected) ?? false)) return;
    final cancel = CancelToken();
    final after = _positions.last;
    setState(() {
      _pending = cancel;
      _point = selected != null;
      _page = null;
      _checked = null;
      _failed = false;
    });
    StaffCourseQuizStatusPage? page;
    StaffCourseQuizStatus? checked;
    try {
      if (selected == null) {
        page = await _runtime.directory.managedCourseQuizStatuses(
          _school,
          _course,
          after: after,
          cancel: cancel,
        );
      } else {
        checked = await _runtime.directory.verifyManagedCourseQuizStatus(
          _school,
          _course,
          selected,
          cancel: cancel,
        );
      }
    } on DirectoryFailure {
      // Refused or incomplete status is neither empty nor an observed draft.
    }
    if (!_current || !identical(_pending, cancel)) return;
    setState(() {
      _pending = null;
      _page = page;
      _checked = checked;
      _failed = page == null && checked == null;
    });
  }

  void _leavePoint() => setState(() {
    _pending?.cancel();
    _pending = null;
    _point = false;
    _checked = null;
    _failed = false;
  });

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final page = _page;
    final checked = _checked;
    return ListView(
      children: [
        const _Heading(
          'Course quiz records',
          'Course-owned records · Private manager review',
        ),
        if (_pending != null)
          const LinearProgressIndicator(
            semanticsLabel: 'Checking quiz records',
          ),
        if (_failed)
          const Text('The requested quiz status could not be verified.'),
        if (_point) ...[
          if (checked != null) ...[
            Text(checked.title),
            Text(
              checked.published
                  ? 'Recorded status: Published'
                  : 'Recorded status: Draft',
            ),
          ],
          TextButton(
            onPressed: _leavePoint,
            child: const Text('Back to quiz records'),
          ),
        ] else ...[
          if (_pending == null)
            OutlinedButton(
              onPressed: () => _load(),
              child: Text(
                page == null ? 'Load quiz records' : 'Refresh quiz records',
              ),
            ),
          if (page != null) ...[
            if (page.rows.isEmpty)
              const Text('No quiz records on this verified page.'),
            for (final quiz in page.rows)
              ListTile(
                title: Text(quiz.title),
                subtitle: Text(quiz.published ? 'Published' : 'Draft'),
                onTap: () => _load(selected: quiz),
              ),
            if (page.next case final next?)
              TextButton(
                onPressed: () {
                  if (_pending != null) return;
                  if (_positions.length == 64) _positions.removeAt(0);
                  _positions.add(next);
                  _load();
                },
                child: const Text('Next quiz page'),
              ),
            if (_positions.length > 1)
              TextButton(
                onPressed: () {
                  if (_pending != null) return;
                  _positions.removeLast();
                  _load();
                },
                child: const Text('Previous quiz page'),
              ),
          ],
        ],
        TextButton(
          onPressed: widget.close,
          child: const Text('Back to selected course'),
        ),
      ],
    );
  }
}
