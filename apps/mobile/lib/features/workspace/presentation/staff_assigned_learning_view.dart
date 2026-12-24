part of 'workspace_screen.dart';

class _StaffAssignedLearningView extends StatefulWidget {
  const _StaffAssignedLearningView({
    super.key,
    required this.school,
    required this.assigned,
    required this.runtime,
    required this.onRawScopeLost,
  });

  final SchoolMembership school;
  final AssignedClass assigned;
  final WorkspaceRuntime runtime;
  final VoidCallback onRawScopeLost;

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
  bool _browsingQuizAuthor = false;
  AccessLease? _quizAuthorEntryLease;
  AccessLease? _quizAuthorOwner;
  VoidCallback? _quizAuthorUnregister;
  bool _editingPrivateDraft = false;
  bool _publishingPrivateDraft = false;
  bool _appendingPrivateDraft = false;
  bool _correctingPrivateLesson = false;
  bool _archivingPublishedCourse = false;
  AccessLease? _archiveEntryLease;
  AccessLease? _archiveOwner;
  VoidCallback? _archiveUnregister;
  bool _creatingPrivateCourse = false;
  AccessLease? _courseCreationEntryLease;
  AccessLease? _courseCreationOwner;
  VoidCallback? _courseCreationUnregister;
  AccessLease? _correctionEntryLease;
  AccessLease? _correctionOwner;
  VoidCallback? _correctionUnregister;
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
    if ((_browsingQuizAuthor || _editingPrivateDraft || _publishingPrivateDraft || _appendingPrivateDraft || _correctingPrivateLesson || _archivingPublishedCourse || _creatingPrivateCourse) &&
        (!identical(widget.school, oldWidget.school) ||
         !identical(widget.assigned, oldWidget.assigned) ||
         !identical(widget.runtime, oldWidget.runtime))) {
      _clearEditReturn();
    }
  }

  @override
  void dispose() {
    _releaseQuizAuthorOwner();
    _releaseArchiveOwner();
    _releaseCourseCreationOwner();
    _releaseLessonCorrectionOwner();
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
      _releaseQuizAuthorOwner();
      _releaseArchiveOwner();
      _releaseCourseCreationOwner();
      _releaseLessonCorrectionOwner();
      _busy = true;
      _selection = null;
      _detail = null;
      _browsingQuizStatus = false;
      _browsingQuizAuthor = false;
      _editingPrivateDraft = false;
      _publishingPrivateDraft = false;
      _appendingPrivateDraft = false;
      _correctingPrivateLesson = false;
      _archivingPublishedCourse = false;
      _creatingPrivateCourse = false;
      _freshAfterEdit = false;
      _page = null;
    });
    StaffAssignedCoursesPage? loaded;
    AccessLease? creationLease;
    if(widget.runtime.directory.canReviewAssignedCourseCreation(widget.school,widget.assigned)){
      try{creationLease=await widget.runtime.session.access();}catch(_){
        // The ordinary list is unchanged; creation needs the exact current lease.
      }
      if(!_accept(request)){return;}
    }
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
      if(loaded!=null&&creationLease!=null&&widget.runtime.session.isCurrentBearer(creationLease)){
        _courseCreationEntryLease=creationLease;
      }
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
      _correctionEntryLease = null;
      _archiveEntryLease = null;
      _courseCreationEntryLease = null;
      _quizAuthorEntryLease = null;
    });
    StaffAssignedCourseDetail? loaded;
    AccessLease? quizAuthorLease;
    if (widget.school.canReadAssignedQuizAuthorPaper &&
        selection.state != StaffCourseState.archived) {
      try {
        quizAuthorLease = await widget.runtime.session.access();
      } catch (_) {
        // Ordinary course reading remains independent of the author lane.
      }
      if (!_accept(request)) return;
    }
    AccessLease? correctionLease;
    if(widget.runtime.directory.canReviewAssignedLessonCorrection(widget.school,widget.assigned,selection)){
      try{correctionLease=await widget.runtime.session.access();}catch(_){
        // An ordinary view may still load; no correction can open without its own current lease.
      }
      if(!_accept(request)){return;}
    }
    AccessLease? archiveLease;
    if(widget.runtime.directory.canReviewAssignedCourseArchive(widget.school,widget.assigned,selection)){
      try{archiveLease=await widget.runtime.session.access();}catch(_){
        // Ordinary read may remain available, but archive needs an owned lease.
      }
      if(!_accept(request)){return;}
    }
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
      if (loaded != null && loaded.state != StaffCourseState.archived &&
          quizAuthorLease != null &&
          widget.runtime.session.isCurrentBearer(quizAuthorLease)) {
        _quizAuthorEntryLease = quizAuthorLease;
      }
      if(loaded!=null&&loaded.state==StaffCourseState.draft&&correctionLease!=null&&
          widget.runtime.session.isCurrentBearer(correctionLease)){
        _correctionEntryLease=correctionLease;
      }
      if(loaded!=null&&loaded.state==StaffCourseState.published&&archiveLease!=null&&
          widget.runtime.session.isCurrentBearer(archiveLease)){
        _archiveEntryLease=archiveLease;
      }
    });
  }

  void _releaseLessonCorrectionOwner(){
    _correctionUnregister?.call();_correctionUnregister=null;
    _correctionEntryLease=null;_correctionOwner=null;
  }

  void _releaseArchiveOwner(){
    _archiveUnregister?.call();_archiveUnregister=null;
    _archiveEntryLease=null;_archiveOwner=null;
  }

  void _releaseCourseCreationOwner(){
    _courseCreationUnregister?.call();_courseCreationUnregister=null;
    _courseCreationEntryLease=null;_courseCreationOwner=null;
  }

  void _releaseQuizAuthorOwner() {
    _quizAuthorUnregister?.call();
    _quizAuthorUnregister = null;
    _quizAuthorEntryLease = null;
    _quizAuthorOwner = null;
  }

  void _openQuizAuthor() {
    final selected = _selection;
    final detail = _detail;
    final lease = _quizAuthorEntryLease;
    if (!_current || _busy || selected == null || detail == null ||
        detail.state == StaffCourseState.archived ||
        !widget.school.canReadAssignedQuizAuthorPaper ||
        _browsingQuizAuthor || _browsingQuizStatus ||
        _editingPrivateDraft || _publishingPrivateDraft ||
        _appendingPrivateDraft || _correctingPrivateLesson ||
        _archivingPublishedCourse || _creatingPrivateCourse) {
      return;
    }
    final school = widget.school, assigned = widget.assigned, runtime = widget.runtime;
    final session = runtime.session;
    final generation = session.generation;
    bool sameScope() => mounted && identical(widget.school, school) &&
        identical(widget.assigned, assigned) && identical(widget.runtime, runtime) &&
        generation == session.generation;
    void clearOwned() {
      if (!mounted) return;
      final leave = sameScope();
      setState(_clearEditReturn);
      // Require a new assigned class and course after any bearer/raw change.
      if (leave) widget.onRawScopeLost();
    }
    if (lease == null || !session.isCurrentBearer(lease)) {
      clearOwned();
      return;
    }
    try {
      _quizAuthorOwner = lease;
      _quizAuthorUnregister = session.registerAccessCleanup(lease, () {
        if (mounted && identical(_quizAuthorOwner, lease)) clearOwned();
      });
      setState(() {
        _request?.cancel();
        _request = null;
        _detail = null;
        _page = null;
        _browsingQuizAuthor = true;
      });
    } on NoWorkspaceSession {
      clearOwned();
    }
  }

  void _clearEditReturn() {
    _releaseQuizAuthorOwner();
    _releaseArchiveOwner();
    _releaseCourseCreationOwner();
    _releaseLessonCorrectionOwner();
    _request?.cancel();
    _request = null;
    _editingPrivateDraft = false;
    _publishingPrivateDraft = false;
    _appendingPrivateDraft = false;
    _correctingPrivateLesson = false;
    _archivingPublishedCourse = false;
    _creatingPrivateCourse = false;
    _browsingQuizStatus = false;
    _browsingQuizAuthor = false;
    _selection = null;
    _detail = null;
    _page = null;
    _pages
      ..clear()
      ..add(null);
    _busy = false;
    _freshAfterEdit = true;
  }

  void _openLessonCorrection(){
    final selected=_selection,detail=_detail,lease=_correctionEntryLease;
    if(!_current||_busy||selected==null||detail==null||detail.state!=StaffCourseState.draft||
        detail.lessons.isEmpty||_correctingPrivateLesson||
        !widget.runtime.directory.canReviewAssignedLessonCorrection(widget.school,widget.assigned,selected)){
      return;
    }
    final school=widget.school,assigned=widget.assigned,runtime=widget.runtime,session=runtime.session;
    final generation=session.generation;
    bool sameScope()=>mounted&&identical(widget.school,school)&&identical(widget.assigned,assigned)&&
      identical(widget.runtime,runtime)&&session.generation==generation;
    void clearOwned(){
      if(!mounted){return;}
      final rawScopeLost=sameScope()&&session.protectedReadEpoch!=_epoch;
      setState(_clearEditReturn);
      // AssignedClass is an opaque read-epoch bound choice. Never adopt a
      // newer epoch while retaining it; leave for a deliberate fresh selection.
      if(rawScopeLost){widget.onRawScopeLost();}
    }
    // Never await access with a private selected detail still retained before
    // its cleanup is owned. The exact lease captured before the point read
    // must remain current; if it has rotated, require a fresh explicit page.
    if(lease==null||!session.isCurrentBearer(lease)){clearOwned();return;}
    if(_editingPrivateDraft||_publishingPrivateDraft||_appendingPrivateDraft||_browsingQuizStatus){return;}
    try{
      _correctionOwner=lease;
      _correctionUnregister=session.registerAccessCleanup(lease,(){
        if(mounted&&identical(_correctionOwner,lease)){clearOwned();}
      });
      setState(()=>_correctingPrivateLesson=true);
    }on NoWorkspaceSession{clearOwned();}
  }

  void _openPublishedArchive(){
    final selected=_selection,detail=_detail,lease=_archiveEntryLease;
    if(!_current||_busy||selected==null||detail==null||detail.state!=StaffCourseState.published||
        _archivingPublishedCourse||_editingPrivateDraft||_publishingPrivateDraft||
        _appendingPrivateDraft||_correctingPrivateLesson||_browsingQuizStatus||
        !widget.runtime.directory.canReviewAssignedCourseArchive(widget.school,widget.assigned,selected)){
      return;
    }
    final school=widget.school,assigned=widget.assigned,runtime=widget.runtime,session=runtime.session;
    final generation=session.generation;
    bool sameScope()=>mounted&&identical(widget.school,school)&&identical(widget.assigned,assigned)&&
      identical(widget.runtime,runtime)&&session.generation==generation;
    void clearOwned(){
      if(!mounted){return;}
      final leave=sameScope();
      setState(_clearEditReturn);
      // A raw epoch or bearer change must not keep the previous opaque class
      // or any selected private course. Explicit school/class reselect only.
      if(leave){widget.onRawScopeLost();}
    }
    if(lease==null||!session.isCurrentBearer(lease)){clearOwned();return;}
    try{
      _archiveOwner=lease;
      _archiveUnregister=session.registerAccessCleanup(lease,(){
        if(mounted&&identical(_archiveOwner,lease)){clearOwned();}
      });
      setState(()=>_archivingPublishedCourse=true);
    }on NoWorkspaceSession{clearOwned();}
  }

  void _openCourseCreation(){
    final lease=_courseCreationEntryLease;
    if(!_current||_busy||_page==null||_selection!=null||_detail!=null||
        _creatingPrivateCourse||!widget.runtime.directory.canReviewAssignedCourseCreation(widget.school,widget.assigned)){
      return;
    }
    final school=widget.school,assigned=widget.assigned,runtime=widget.runtime,session=runtime.session;
    final generation=session.generation;
    bool sameScope()=>mounted&&identical(widget.school,school)&&identical(widget.assigned,assigned)&&
      identical(widget.runtime,runtime)&&session.generation==generation;
    void clearOwned(){
      if(!mounted){return;}
      final leave=sameScope();
      setState(_clearEditReturn);
      if(leave){widget.onRawScopeLost();}
    }
    if(lease==null||!session.isCurrentBearer(lease)){clearOwned();return;}
    try{
      _courseCreationOwner=lease;
      _courseCreationUnregister=session.registerAccessCleanup(lease,(){
        if(mounted&&identical(_courseCreationOwner,lease)){clearOwned();}
      });
      setState((){
        _request?.cancel();_request=null;_page=null;
        _pages..clear()..add(null);
        _creatingPrivateCourse=true;
      });
    }on NoWorkspaceSession{clearOwned();}
  }

  void _leavePrivateDraftEdit() {
    if (!mounted) return;
    setState(_clearEditReturn);
  }

  bool _back() {
    if (!_current) return false;
    if (_editingPrivateDraft || _publishingPrivateDraft || _appendingPrivateDraft || _correctingPrivateLesson || _archivingPublishedCourse || _creatingPrivateCourse) {
      _leavePrivateDraftEdit();
      return true;
    }
    if (_browsingQuizAuthor) {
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
    if (_creatingPrivateCourse) {
      final owner=_courseCreationOwner;
      if(owner==null||!widget.runtime.session.isCurrentBearer(owner)){
        return ListView(padding:const EdgeInsets.all(16),children:[
          const Text('The private course creation scope is no longer current.'),
          OutlinedButton(onPressed:_leavePrivateDraftEdit,child:const Text('Return to class courses')),
        ]);
      }
      return _AssignedCourseCreationView(
        key:ValueKey(('assigned-course-creation',widget.school,widget.assigned,widget.runtime,_epoch)),
        school:widget.school,assigned:widget.assigned,runtime:widget.runtime,lease:owner,
        onBack:_leavePrivateDraftEdit,
      );
    }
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
    if (_correctingPrivateLesson && selection != null && detail != null) {
      final owner=_correctionOwner;
      if(owner==null||!widget.runtime.session.isCurrentBearer(owner)){
        return ListView(padding:const EdgeInsets.all(16),children:[
          const Text('The private course review is no longer current.'),
          OutlinedButton(onPressed:_leavePrivateDraftEdit,child:const Text('Return to class courses')),
        ]);
      }
      return _AssignedLessonCorrectionView(
        key:ValueKey(('assigned-lesson-correction',widget.school,widget.assigned,widget.runtime,selection,_epoch)),
        school:widget.school,assigned:widget.assigned,choice:selection,
        runtime:widget.runtime,onBack:_leavePrivateDraftEdit,
      );
    }
    if (_archivingPublishedCourse && selection != null && detail != null) {
      final owner=_archiveOwner;
      if(owner==null||!widget.runtime.session.isCurrentBearer(owner)){
        return ListView(padding:const EdgeInsets.all(16),children:[
          const Text('The private course review is no longer current.'),
          OutlinedButton(onPressed:_leavePrivateDraftEdit,child:const Text('Return to class courses')),
        ]);
      }
      return _AssignedCourseArchiveView(
        key:ValueKey(('assigned-course-archive',widget.school,widget.assigned,widget.runtime,selection,_epoch)),
        school:widget.school,assigned:widget.assigned,choice:selection,runtime:widget.runtime,
        lease:owner,onBack:_leavePrivateDraftEdit,
      );
    }
    if (_browsingQuizAuthor && selection != null) {
      final lease = _quizAuthorOwner;
      if (lease == null || !widget.runtime.session.isCurrentBearer(lease)) {
        return ListView(padding: const EdgeInsets.all(16), children: [
          const Text('The private quiz author scope is no longer current.'),
          OutlinedButton(onPressed: _leavePrivateDraftEdit,
            child: const Text('Return to class courses')),
        ]);
      }
      return _AssignedQuizAuthorView(
        key: ValueKey(('quiz-author', widget.school, widget.assigned,
          widget.runtime, selection, _epoch)),
        school: widget.school,
        runtime: widget.runtime,
        course: selection,
        lease: lease,
        onBack: _leavePrivateDraftEdit,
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
        if (selection != null && detail.state != StaffCourseState.archived &&
            widget.school.canReadAssignedQuizAuthorPaper &&
            _quizAuthorEntryLease != null &&
            widget.runtime.session.isCurrentBearer(_quizAuthorEntryLease!))
          OutlinedButton(
            onPressed: _openQuizAuthor,
            child: const Text('Open private quiz author review'),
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
        if (selection != null && detail.state == StaffCourseState.draft && detail.lessons.isNotEmpty &&
            widget.runtime.directory.canReviewAssignedLessonCorrection(widget.school,widget.assigned,selection))
          OutlinedButton(
            onPressed:_openLessonCorrection,
            child:const Text('Review correction of one existing lesson'),
          ),
        if (selection != null && detail.state == StaffCourseState.published &&
            widget.runtime.directory.canReviewAssignedCourseArchive(widget.school,widget.assigned,selection))
          OutlinedButton(
            onPressed:_openPublishedArchive,
            child:const Text('Review archiving this published course'),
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
        if (page != null && !opened &&
            widget.runtime.directory.canReviewAssignedCourseCreation(widget.school,widget.assigned))
          OutlinedButton(onPressed:_openCourseCreation,child:const Text('Review creation of a private course')),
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
