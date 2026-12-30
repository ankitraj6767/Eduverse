part of 'workspace_screen.dart';

enum _ClassTool { roster, attendance, recordedSummary }

class _ClassTools extends StatelessWidget {
  const _ClassTools({
    required this.title,
    required this.section,
    required this.rosterAvailable,
    required this.attendanceAvailable,
    this.recordedSummaryAvailable = false,
    required this.open,
    this.openTimetable,
    this.openAgenda,
    this.agendaSubtitle = 'Browse published calendar entries and exams.',
    this.openAnnouncements,
    this.openHomeworkDraftRelease,
    this.openPrivateHomework,
    this.openStaffCourses,
    this.openClosureDraft,
    this.openCorrectionReview,
    this.correctionReviewSubtitle = 'Read requests for this assigned class and school date.',
    this.openConferenceSchedule,
    this.ownConferenceSchedule,
    this.openClassActivity,
    this.openReviewedClassStaff,
    this.sectionLabel = 'Section',
    this.attendanceDeniedMessage = 'Access not assigned to your account.',
  });
  final String title;
  final String section;
  final bool rosterAvailable;
  final bool attendanceAvailable;
  final bool recordedSummaryAvailable;
  final String attendanceDeniedMessage;
  final ValueChanged<_ClassTool> open;
  final VoidCallback? openTimetable;
  final VoidCallback? openAgenda;
  final String agendaSubtitle;
  final VoidCallback? openAnnouncements;
  final VoidCallback? openHomeworkDraftRelease;
  final VoidCallback? openPrivateHomework;
  final VoidCallback? openStaffCourses;
  final VoidCallback? openClosureDraft;
  final VoidCallback? openCorrectionReview;
  final String correctionReviewSubtitle;
  final VoidCallback? openConferenceSchedule;
  final VoidCallback? ownConferenceSchedule;
  final VoidCallback? openClassActivity;
  final VoidCallback? openReviewedClassStaff;
  final String sectionLabel;

  int get _announcementPosition =>
      3 + (openTimetable == null ? 0 : 1) + (openAgenda == null ? 0 : 1);

  int get _homeworkDraftPosition =>
      _announcementPosition + (openAnnouncements == null ? 0 : 1);

  int get _privateHomeworkPosition =>
      _homeworkDraftPosition + (openHomeworkDraftRelease == null ? 0 : 1);

  int get _closurePosition =>
      _privateHomeworkPosition + (openPrivateHomework == null ? 0 : 1);

  int get _correctionReviewPosition =>
      _closurePosition + (openClosureDraft == null ? 0 : 1);

  int get _staffCoursesPosition =>
      _correctionReviewPosition + (openCorrectionReview == null ? 0 : 1);

  int get _conferencePosition =>
      _staffCoursesPosition + (openStaffCourses == null ? 0 : 1);

  @override
  Widget build(BuildContext context) => _List(
    count:
        _conferencePosition +
        (openConferenceSchedule == null ? 0 : 1) +
        (ownConferenceSchedule == null ? 0 : 1) +
        (openClassActivity == null ? 0 : 1) +
        (openReviewedClassStaff == null ? 0 : 1) +
        (recordedSummaryAvailable ? 1 : 0),
    item: (_, i) => switch (i) {
      0 => _Heading(title, '$sectionLabel: $section'),
      1 => _option(
        Icons.people_outline,
        'Class roster',
        'Browse students in this class.',
        rosterAvailable,
        _ClassTool.roster,
      ),
      2 => _option(
        Icons.fact_check_outlined,
        'Class attendance',
        'Check recorded marks for a date.',
        attendanceAvailable,
        _ClassTool.attendance,
        denied: attendanceDeniedMessage,
      ),
      3 when openTimetable != null => Card(
        child: ListTile(
          leading: const Icon(Icons.calendar_month_outlined),
          title: const Text('Weekly timetable'),
          subtitle: const Text('See scheduled periods in school local time.'),
          trailing: const Icon(Icons.chevron_right),
          onTap: openTimetable,
        ),
      ),
      _ when openAnnouncements != null && i == _announcementPosition => Card(
        child: ListTile(
          leading: const Icon(Icons.campaign_outlined),
          title: const Text('Class announcement drafts'),
          subtitle: const Text(
            'Review and publish an existing draft for this class.',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: openAnnouncements,
        ),
      ),
      _ when openHomeworkDraftRelease != null && i == _homeworkDraftPosition =>
        Card(
          child: ListTile(
            leading: const Icon(Icons.assignment_outlined),
            title: const Text('Review homework feedback drafts'),
            subtitle: const Text(
              'Open existing private feedback for this class.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: openHomeworkDraftRelease,
          ),
        ),
      _ when openPrivateHomework != null && i == _privateHomeworkPosition =>
        Card(
          child: ListTile(
            leading: const Icon(Icons.assignment_outlined),
            title: const Text('Review private homework drafts'),
            subtitle: const Text('Read existing unpublished assignments for this class.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: openPrivateHomework,
          ),
        ),
      _ when openClosureDraft != null && i == _closurePosition => Card(
        child: ListTile(
          leading: const Icon(Icons.edit_calendar_outlined),
          title: const Text('Draft class closure'),
          subtitle: const Text('Prepare one private date for this class only.'),
          trailing: const Icon(Icons.chevron_right),
          onTap: openClosureDraft,
        ),
      ),
      _ when openStaffCourses != null && i == _staffCoursesPosition => Card(
        child: ListTile(
          leading: const Icon(Icons.menu_book_outlined),
          title: const Text('Review class courses'),
          subtitle: const Text(
            'Read currently authorized course and lesson content.',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: openStaffCourses,
        ),
      ),
      _ when openCorrectionReview != null && i == _correctionReviewPosition =>
        Card(
          child: ListTile(
            leading: const Icon(Icons.rule_outlined),
            title: const Text('Attendance correction review'),
            subtitle: Text(correctionReviewSubtitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: openCorrectionReview,
          ),
        ),
      _ when openConferenceSchedule != null && i == _conferencePosition => Card(
        child: ListTile(
          leading: const Icon(Icons.event_note_outlined),
          title: const Text('Review recorded conference slots'),
          subtitle: const Text('Read the conference schedule for this class.'),
          trailing: const Icon(Icons.chevron_right),
          onTap: openConferenceSchedule,
        ),
      ),
      _ when ownConferenceSchedule != null &&
          i == _conferencePosition + (openConferenceSchedule == null ? 0 : 1) => Card(
        child: ListTile(
          leading: const Icon(Icons.event_note_outlined),
          title: const Text('My conference schedule'),
          subtitle: const Text('Read only your recorded slots for this assigned class.'),
          trailing: const Icon(Icons.chevron_right),
          onTap: ownConferenceSchedule,
        ),
      ),
      _
          when openClassActivity != null &&
              i ==
                  _conferencePosition +
                      (openConferenceSchedule == null ? 0 : 1) +
                      (ownConferenceSchedule == null ? 0 : 1) =>
        Card(
          child: ListTile(
            leading: const Icon(Icons.interests_outlined),
            title: const Text('Group activities'),
            subtitle: const Text(
              'Read categories recorded for this assigned class.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: openClassActivity,
          ),
        ),
      _
          when openReviewedClassStaff != null &&
              i ==
                  _conferencePosition +
                      (openConferenceSchedule == null ? 0 : 1) +
                      (ownConferenceSchedule == null ? 0 : 1) +
                      (openClassActivity == null ? 0 : 1) =>
        Card(
          child: ListTile(
            leading: const Icon(Icons.admin_panel_settings_outlined),
            title: const Text('Review class staff assignment'),
            subtitle: const Text('Inspect one known member for this class.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: openReviewedClassStaff,
          ),
        ),
      _ when recordedSummaryAvailable &&
          i == _conferencePosition + (openConferenceSchedule == null ? 0 : 1) +
              (ownConferenceSchedule == null ? 0 : 1) +
              (openClassActivity == null ? 0 : 1) +
              (openReviewedClassStaff == null ? 0 : 1) => _option(
        Icons.fact_check_outlined, 'Recorded attendance summary',
        'Read stored historical counts, not a roster.', true, _ClassTool.recordedSummary),
      _ => Card(
        child: ListTile(
          leading: const Icon(Icons.date_range_outlined),
          title: const Text('Class agenda'),
          subtitle: Text(agendaSubtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: openAgenda,
        ),
      ),
    },
  );

  Widget _option(
    IconData icon,
    String name,
    String detail,
    bool allowed,
    _ClassTool tool, {
    String denied = 'Access not assigned to your account.',
  }) => Card(
    child: ListTile(
      enabled: allowed,
      leading: Icon(allowed ? icon : Icons.lock_outline),
      title: Text(name),
      subtitle: Text(allowed ? detail : denied),
      trailing: allowed ? const Icon(Icons.chevron_right) : null,
      onTap: allowed ? () => open(tool) : null,
    ),
  );
}

class _ClassAttendanceView extends StatefulWidget {
  const _ClassAttendanceView({
    required this.title,
    required this.section,
    required this.startsOn,
    required this.endsOn,
    required this.session,
    required this.load,
    this.recoverInterrupted,
    this.corrections,
    this.batch,
    this.reviewedAttendance,
    super.key,
  });

  final String title;
  final String section;
  final DateTime startsOn;
  final DateTime endsOn;
  final WorkspaceSession session;
  final Future<AttendancePage> Function(DateTime, String?, CancelToken) load;
  final Future<AttendancePage> Function(DateTime,AccessLease,CancelToken)? recoverInterrupted;
  final _AssignedCorrectionTools? corrections;
  final _BatchTools? batch;
  final _ReviewedAttendanceTools? reviewedAttendance;

  @override
  State<_ClassAttendanceView> createState() => _ClassAttendanceViewState();
}

class _ClassAttendanceViewState extends State<_ClassAttendanceView> {
  final _entries = <AttendanceEntry>[];
  final _ids = <String>{};
  final _numbers = <String>{};
  AttendanceRosterFilter _rosterFilter = AttendanceRosterFilter.all;
  DateTime? _date;
  Object? _datePickerInteraction;
  ModalRoute<DateTime>? _datePickerRoute;
  String? _cursor;
  Object? _error;
  CancelToken? _request;
  AccessLease? _rosterLease;
  VoidCallback? _rosterCleanup;
  bool _rosterAccessChanged = false;
  bool _recoverInterrupted = false;
  int? _historicalConfirmationGeneration;
  AttendanceCorrectionDay? _correctionDay;
  AttendanceEntry? _chosenCorrection;
  bool _showCorrectionRequests = false;
  bool _correctionSent = false;
  bool _showBatch = false;
  OrdinaryAttendanceSave? _ordinarySave;
  bool _reloadOrdinaryPage = false;
  ReviewedAttendanceAccess? _reviewedMode;
  ReviewedAttendanceReceipt? _reviewedReceipt;
  bool _reloadReviewedPage = false;
  final _batchForm = GlobalKey<_AttendanceBatchViewState>();

  bool _closeBatch() {
    if (!_showBatch) return false;
    final form = _batchForm.currentState;
    // Leaving the batch would fetch official marks with a rejected session.
    if (form?._receiptRequiresSignIn ?? false) return true;
    if (form?._handleBack() ?? false) return true;
    _leaveBatch();
    return true;
  }

  void _leaveBatch({
    OrdinaryAttendanceSave? saved,
    ReviewedAttendanceReceipt? receipt,
  }) {
    _batchForm.currentState?._forget();
    setState(() {
      _showBatch = false;
      _reviewedMode = null;
    });
    _refreshOfficialMarks(saved: saved, receipt: receipt);
  }

  void _leaveInterruptedBatch(){
    if(widget.recoverInterrupted==null)return;
    _recoverInterrupted=true;
    _leaveBatch();
  }

  void _enterBatch({ReviewedAttendanceAccess? reviewed}) {
    if (!_rosterLeaseCurrent) {
      setState(_clearRosterAccess);
      return;
    }
    setState(() {
      _historicalConfirmationGeneration = null;
      _ordinarySave = null;
      _reloadOrdinaryPage = false;
      _reviewedReceipt = null;
      _reloadReviewedPage = false;
      _showBatch = true;
      _reviewedMode = reviewed;
    });
  }

  final _correctionForm = GlobalKey<_AttendanceCorrectionFormState>();

  bool _closeCorrections() {
    if (_chosenCorrection == null && !_showCorrectionRequests) return false;
    _correctionForm.currentState?._forget();
    setState(() {
      _chosenCorrection = null;
      _showCorrectionRequests = false;
      _correctionSent = false;
      if (_rosterAccessChanged) _correctionDay = null;
    });
    return true;
  }

  bool get _correctionActionsReady =>
      _rosterLeaseCurrent &&
      widget.corrections != null &&
      _correctionDay != null &&
      _request == null &&
      _error == null;

  void _openCorrectionRequests({bool sent = false}) {
    _correctionForm.currentState?._forget();
    setState(() {
      _chosenCorrection = null;
      _showCorrectionRequests = true;
      _correctionSent = sent;
    });
  }

  bool _canRefreshOrdinary(DateTime? selected) => ordinaryAttendanceCanRefresh(
    sameSelectedDay: selected != null && _date == selected,
    current:
        mounted &&
        widget.session.phase == SessionPhase.signedIn &&
        !widget.session.protectedReadsSuspended &&
        _rosterLeaseCurrent,
    ready:
        _request == null &&
        _error == null &&
        !_showBatch &&
        _chosenCorrection == null &&
        !_showCorrectionRequests,
    hasCorrectionRefresh: widget.corrections != null && _correctionDay != null,
    hasReviewedReceipt: _reviewedReceipt != null,
  );

  Future<void> _refreshOfficialMarks({
    OrdinaryAttendanceSave? saved,
    ReviewedAttendanceReceipt? receipt,
  }) async {
    _closeCorrections();
    _request?.cancel();
    _releaseRosterLease();
    final available = widget.session.phase == SessionPhase.signedIn &&
        !widget.session.protectedReadsSuspended;
    setState(() {
      _request = null;
      _error = null;
      _clear();
      _rosterAccessChanged = !available;
      if ((saved != null || receipt != null) &&
          widget.session.phase == SessionPhase.signedIn) {
        _historicalConfirmationGeneration = widget.session.generation;
      }
      _ordinarySave = available ? saved : null;
      _reloadOrdinaryPage = available && saved != null;
      _reviewedReceipt = available ? receipt : null;
      _reloadReviewedPage = available && receipt != null;
    });
    if (available) await _load();
  }

  void _dismissDatePicker(ModalRoute<DateTime> route) {
    // The owning workspace can be removed while its root dialog still exists.
    // Remove only that route, after the Navigator is out of this build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (route.isActive) route.navigator?.removeRoute(route);
    });
  }

  @override
  void dispose() {
    _datePickerInteraction = null;
    if (_datePickerRoute case final route?) _dismissDatePicker(route);
    _datePickerRoute = null;
    _request?.cancel();
    _releaseRosterLease();
    _clear();
    super.dispose();
  }

  bool get _rosterLeaseCurrent {
    final lease = _rosterLease;
    return lease != null && widget.session.isCurrentBearer(lease);
  }

  void _releaseRosterLease() {
    _rosterCleanup?.call();
    _rosterCleanup = null;
    _rosterLease = null;
  }

  // Only the official-roster read owner is invalidated here. An already
  // entered correction/batch child retains its independent result handling;
  // returning from it cannot redisplay the old roster.
  void _clearRosterAccess() {
    final generation = _rosterLease?.generation;
    if ((_ordinarySave != null || _reviewedReceipt != null) &&
        generation != null &&
        generation == widget.session.generation) {
      _historicalConfirmationGeneration = generation;
    }
    if (_historicalConfirmationGeneration != widget.session.generation) {
      _historicalConfirmationGeneration = null;
    }
    _releaseRosterLease();
    _request?.cancel();
    _request = null;
    _error = null;
    final activeCorrection =
        _chosenCorrection != null || _showCorrectionRequests;
    _clear(preserveCorrection: activeCorrection);
    _ordinarySave = null;
    _reviewedReceipt = null;
    _reloadOrdinaryPage = false;
    _reloadReviewedPage = false;
    _rosterAccessChanged = true;
  }

  Future<void> _reloadRosterAfterAccessChange() async {
    if (!_rosterAccessChanged ||
        _date == null ||
        widget.session.phase != SessionPhase.signedIn ||
        widget.session.protectedReadsSuspended) {
      return;
    }
    setState(() {
      _clear();
      _rosterAccessChanged = false;
    });
    await _load();
  }

  void _clear({bool preserveCorrection = false}) {
    _rosterFilter = AttendanceRosterFilter.all;
    _entries.clear();
    _ids.clear();
    _numbers.clear();
    _cursor = null;
    if (!preserveCorrection) _correctionDay = null;
  }

  DateTime _localDate(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  Future<void> _chooseDate() async {
    final session = widget.session;
    if (_datePickerInteraction != null ||
        session.phase != SessionPhase.signedIn ||
        session.protectedReadsSuspended) {
      return;
    }
    final generation = session.generation;
    final epoch = session.protectedReadEpoch;
    final interaction = _datePickerInteraction = Object();
    final first = _localDate(widget.startsOn);
    final last = _localDate(widget.endsOn);
    final previous = _date;
    // The attendance API takes a school calendar date but does not provide
    // a current school day here. Never preselect the device's "today".
    final DateTime? selected;
    try {
      selected = await showDatePicker(
        context: context,
        initialDate: previous,
        firstDate: first,
        lastDate: last,
        initialEntryMode: previous == null
            ? DatePickerEntryMode.inputOnly
            : DatePickerEntryMode.calendar,
        helpText: 'Choose school attendance date',
        fieldLabelText: 'School calendar date',
        builder: (context, dialog) {
          if (ModalRoute.of<DateTime>(context) case final route?) {
            if (mounted && identical(_datePickerInteraction, interaction)) {
              _datePickerRoute = route;
            } else {
              _dismissDatePicker(route);
            }
          }
          return dialog!;
        },
      );
    } finally {
      if (identical(_datePickerInteraction, interaction)) {
        _datePickerInteraction = null;
        _datePickerRoute = null;
      }
    }
    if (!mounted ||
        !identical(widget.session, session) ||
        session.phase != SessionPhase.signedIn ||
        generation != session.generation ||
        epoch != session.protectedReadEpoch ||
        session.protectedReadsSuspended ||
        selected == null ||
        selected == _date) {
      return;
    }
    _request?.cancel();
    _releaseRosterLease();
    setState(() {
      _request = null;
      _date = selected;
      _rosterAccessChanged = false;
      _historicalConfirmationGeneration = null;
      _ordinarySave = null;
      _reloadOrdinaryPage = false;
      _reviewedReceipt = null;
      _reloadReviewedPage = false;
      _error = null;
      _clear();
    });
    await _load();
  }

  Future<void> _load() async {
    final date = _date;
    if (_request != null || date == null || _rosterAccessChanged) return;
    if (widget.session.phase != SessionPhase.signedIn ||
        widget.session.protectedReadsSuspended ||
        (_rosterLease != null && !_rosterLeaseCurrent)) {
      setState(_clearRosterAccess);
      return;
    }
    final request = CancelToken();
    final generation = widget.session.generation;
    final epoch = widget.session.protectedReadEpoch;
    bool isCurrent() =>
        mounted &&
        !request.isCancelled &&
        identical(request, _request) &&
        generation == widget.session.generation &&
        epoch == widget.session.protectedReadEpoch &&
        widget.session.phase == SessionPhase.signedIn &&
        !widget.session.protectedReadsSuspended;
    setState(() {
      _request = request;
      _error = null;
    });
    try {
      final lease = await widget.session.access();
      if (!isCurrent()) return;
      if (!widget.session.isCurrentBearer(lease) ||
          (_rosterLease != null && !_rosterLeaseCurrent)) {
        setState(_clearRosterAccess);
        return;
      }
      _releaseRosterLease();
      _rosterLease = lease;
      _rosterCleanup = widget.session.registerAccessCleanup(lease, () {
        if (mounted && identical(_rosterLease, lease)) {
          setState(_clearRosterAccess);
        }
      });
      final receipt = _reloadReviewedPage ? _reviewedReceipt : null;
      final saved = _reloadOrdinaryPage ? _ordinarySave : null;
      final recovering=_recoverInterrupted;
      final page = recovering
        ? await widget.recoverInterrupted!(date,lease,request)
        : switch ((receipt, saved)) {
        (final receipt?, _) => await widget.reviewedAttendance!.official(
          date,
          receipt,
          request,
        ),
        (_, final saved?) => await widget.batch!.official(date, saved, request),
        _ => await widget.load(date, _cursor, request),
      };
      if (!isCurrent()) return;
      if (!_rosterLeaseCurrent) {
        setState(_clearRosterAccess);
        return;
      }
      if (page.entries.any(
        (entry) =>
            _ids.contains(entry.studentId) ||
            _numbers.contains(entry.studentNumber),
      )) {
        throw const DirectoryFailure(DirectoryFailureKind.invalidResponse);
      }
      setState(() {
        _recoverInterrupted=false;
        _reloadReviewedPage = false;
        _reloadOrdinaryPage = false;
        _entries.addAll(page.entries);
        _ids.addAll(page.entries.map((entry) => entry.studentId));
        _numbers.addAll(page.entries.map((entry) => entry.studentNumber));
        _cursor = page.next;
        _correctionDay = page.correctionDay;
        _request = null;
      });
    } catch (error) {
      if (!isCurrent()) return;
      if (_rosterLease != null && !_rosterLeaseCurrent) {
        setState(_clearRosterAccess);
        return;
      }
      setState(() {
        if (error is DirectoryFailure &&
            (error.kind == DirectoryFailureKind.signInRequired ||
                error.kind == DirectoryFailureKind.forbidden ||
                error.kind == DirectoryFailureKind.invalidDate)) {
          _releaseRosterLease();
          _clear();
          _historicalConfirmationGeneration = null;
          _ordinarySave = null;
          _reloadOrdinaryPage = false;
          _reviewedReceipt = null;
          _reloadReviewedPage = false;
        }
        _error = error;
        _request = null;
      });
    } finally {
      if (mounted && identical(_request, request) && !isCurrent()) {
        setState(_clearRosterAccess);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_rosterLease != null && !_rosterLeaseCurrent) _clearRosterAccess();
    final selectedDate = _date;
    final batch = widget.batch;
    if (_showBatch && selectedDate != null && batch != null) {
      return _AttendanceBatchView(
        key: _batchForm,
        tools: batch,
        session: widget.session,
        title: widget.title,
        section: widget.section,
        date: selectedDate,
        reviewed: _reviewedMode == null
            ? null
            : widget.reviewedAttendance!.forAccess(_reviewedMode!),
        onReviewedSaved: (receipt) => _leaveBatch(receipt: receipt),
        onSaved: (count) => _leaveBatch(saved: count),
        exitAndRefresh: _leaveBatch,
        exitAfterInterrupted: _leaveInterruptedBatch,
      );
    }
    final tools = widget.corrections;
    final correctionDay = _correctionDay;
    final chosen = _chosenCorrection;
    final mark = chosen?.correctionMark;
    if (tools != null && correctionDay != null) {
      if (chosen != null && mark != null) {
        return _AttendanceCorrectionForm(
          key: _correctionForm,
          student: chosen.displayName,
          title: widget.title,
          day: correctionDay,
          mark: mark,
          session: widget.session,
          tools: tools,
          onSent: () => _openCorrectionRequests(sent: true),
          onRefresh: _refreshOfficialMarks,
          onReviewRequests: _openCorrectionRequests,
        );
      }
      if (_showCorrectionRequests) {
        return _AttendanceCorrectionsView(
          day: correctionDay,
          title: widget.title,
          tools: tools,
          rosterNames: {
            for (final entry in _entries) entry.studentId: entry.displayName,
          },
          signOut: widget.session.signOut,
          justSent: _correctionSent,
        );
      }
    }
    final date = _date;
    final error = _error;
    final labels = MaterialLocalizations.of(context);
    final counts = <AttendanceStatus?, int>{
      for (final status in AttendanceStatus.values) status: 0,
      null: 0,
    };
    for (final entry in _entries) {
      counts[entry.status] = counts[entry.status]! + 1;
    }
    final visibleEntries = _rosterFilter.visibleRows(
      _entries,
      (entry) => entry.status,
    );
    return _List(
      count: 3 + visibleEntries.length,
      item: (_, i) {
        if (i == 0) {
          return _Heading(
            widget.title,
            'Section: ${widget.section} · Class attendance',
          );
        }
        if (i == 1) {
          return Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: _chooseDate,
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(
                date == null
                    ? 'Choose date'
                    : 'Change date: ${labels.formatMediumDate(date)}',
              ),
            ),
          );
        }
        if (i == 2) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_ordinarySave case final saved?)
                Semantics(
                  liveRegion: true,
                  child: Text(_ordinarySaveMessage(saved.appliedCount, error)),
                ),
              if (_reviewedReceipt case final receipt?)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error == null
                        ? 'Receipt confirmed for ${receipt.appliedCount} attendance ${receipt.appliedCount == 1 ? 'mark' : 'marks'} in the submitted batch.'
                        : 'Receipt confirmed for the submitted batch. Current attendance could not be refreshed.',
                  ),
                ),
              if (_historicalConfirmationGeneration ==
                      widget.session.generation &&
                  _ordinarySave == null &&
                  _reviewedReceipt == null &&
                  _rosterLeaseCurrent &&
                  _request == null &&
                  error == null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    'An earlier attendance save was confirmed. These are '
                    'freshly loaded official records.',
                  ),
                ),
              _summary(date, error, counts),
              if (batch != null &&
                  _rosterLeaseCurrent &&
                  date != null &&
                  _request == null &&
                  error == null &&
                  _entries.isNotEmpty)
                OutlinedButton(
                  onPressed: _enterBatch,
                  child: const Text('Mark attendance'),
                ),
              if (widget.reviewedAttendance != null &&
                  _rosterLeaseCurrent &&
                  date != null &&
                  _request == null &&
                  error == null &&
                  _entries.isNotEmpty)
                _ReviewedAttendanceEntry(
                  key: ValueKey(date),
                  session: widget.session,
                  discover: (cancel) =>
                      widget.reviewedAttendance!.discover(date, cancel),
                  open: (access) => _enterBatch(reviewed: access),
                ),
              if (_correctionActionsReady)
                OutlinedButton(
                  onPressed: () {
                    if (_correctionActionsReady) _openCorrectionRequests();
                  },
                  child: const Text('Attendance correction requests'),
                ),
              if (tools != null &&
                  correctionDay != null &&
                  _rosterLeaseCurrent &&
                  _request == null)
                TextButton(
                  onPressed: () {
                    if (_rosterLeaseCurrent) {
                      _refreshOfficialMarks(saved: _ordinarySave);
                    }
                  },
                  child: const Text('Refresh official attendance'),
                ),
              if (_canRefreshOrdinary(date))
                TextButton(
                  onPressed: () {
                    if (_canRefreshOrdinary(date)) {
                      _refreshOfficialMarks(saved: _ordinarySave);
                    }
                  },
                  child: const Text('Refresh official attendance'),
                ),
              if (_entries.isNotEmpty) ...[
                FilterChip(
                  label: const Text('Show only unmarked students'),
                  selected: _rosterFilter == AttendanceRosterFilter.unmarked,
                  onSelected: (enabled) => setState(() {
                    _rosterFilter = enabled
                        ? AttendanceRosterFilter.unmarked
                        : AttendanceRosterFilter.all;
                  }),
                ),
                if (_rosterFilter == AttendanceRosterFilter.unmarked)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      visibleEntries.isEmpty
                          ? 'No unmarked students among the loaded records.'
                          : 'Showing unmarked students from the loaded records only.',
                    ),
                  ),
              ],
            ],
          );
        }
        final entry = visibleEntries[i - 3];
        return Card(
          child: ListTile(
            leading: const Icon(Icons.person_outline),
            title: Text(entry.displayName),
            subtitle: Text(
              'Attendance: ${entry.status?.label ?? 'Not marked'}',
            ),
            trailing: _correctionActionsReady && entry.correctionMark != null
                ? IconButton(
                    tooltip: 'Request correction for ${entry.displayName}',
                    icon: const Icon(Icons.edit_note_outlined),
                    onPressed: () {
                      if (_correctionActionsReady) {
                        setState(() => _chosenCorrection = entry);
                      }
                    },
                  )
                : null,
          ),
        );
      },
    );
  }

  String _ordinarySaveMessage(int count, Object? error) {
    final marks = '$count attendance ${count == 1 ? 'mark' : 'marks'}';
    if (error != null) {
      return 'Save confirmed for $marks. Current attendance could not be refreshed.';
    }
    return _reloadOrdinaryPage
        ? 'Save confirmed for $marks. Checking current attendance.'
        : 'Saved $marks.';
  }

  Widget _summary(
    DateTime? date,
    Object? error,
    Map<AttendanceStatus?, int> counts,
  ) {
    if (date == null) return const Text('Choose a date in the academic year.');
    if (_rosterAccessChanged) {
      return Semantics(
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Attendance access changed. Reload the roster online.'),
            OutlinedButton(
              onPressed: _reloadRosterAfterAccessChange,
              child: const Text('Reload official attendance'),
            ),
          ],
        ),
      );
    }
    if (_entries.isEmpty) {
      if (_request != null) return const _Busy();
      if (error != null) return _attendanceError(error);
      return Semantics(
        liveRegion: true,
        child: Text(
          _reviewedReceipt?.fromLaterRosterPage == true
              ? 'No students remain on the reviewed roster page.'
              : 'No students are placed in this class.',
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            _reviewedReceipt?.fromLaterRosterPage == true
                ? 'Students loaded from the reviewed roster page: ${_entries.length}.'
                : _ordinarySave?.fromLaterRosterPage == true
                ? 'Students loaded from the saved roster page onward: ${_entries.length}.'
                : _cursor == null
                ? 'Students in this roster: ${_entries.length}'
                : 'Students loaded: ${_entries.length}. More students may be available.',
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final status in AttendanceStatus.values)
              Chip(label: Text('${status.label}: ${counts[status]}')),
            Chip(label: Text('Not marked: ${counts[null]}')),
          ],
        ),
        if (_request != null)
          const _Busy()
        else if (error != null)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                liveRegion: true,
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('More students could not be loaded.'),
                    Text(
                      'Only previously loaded marks are shown. Retry online before making changes.',
                    ),
                  ],
                ),
              ),
              OutlinedButton(
                onPressed: _load,
                child: const Text('Retry next page'),
              ),
            ],
          )
        else if (_cursor != null)
          OutlinedButton(
            onPressed: _load,
            child: const Text('Load more students'),
          ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _attendanceError(Object error) {
    if (error is AttendanceSavedRosterChanged) {
      return Semantics(
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'The saved roster page changed. No current marks are shown.',
            ),
            OutlinedButton(onPressed: _load, child: const Text('Try again')),
            OutlinedButton(
              onPressed: _refreshOfficialMarks,
              child: const Text('Open first roster page'),
            ),
          ],
        ),
      );
    }
    final kind = error is DirectoryFailure
        ? error.kind
        : DirectoryFailureKind.unavailable;
    final session = widget.session;
    final (message, action, label) = switch (kind) {
      DirectoryFailureKind.invalidDate => (
        'This date is not available for this academic year.',
        _chooseDate,
        'Choose another date',
      ),
      DirectoryFailureKind.forbidden => (
        'Attendance access is no longer available.',
        null,
        null,
      ),
      DirectoryFailureKind.signInRequired => (
        'Your session is no longer accepted.',
        session.signOut,
        'Sign out',
      ),
      _ => ('Class attendance could not be loaded.', _load, 'Try again'),
    };
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message),
          if (action != null)
            OutlinedButton(onPressed: action, child: Text(label!)),
        ],
      ),
    );
  }
}
