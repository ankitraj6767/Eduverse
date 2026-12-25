part of 'workspace_screen.dart';

extension _AssignedClassesRoutes on _SchoolPickerState {
  Widget _assignedPage(SchoolMembership school) {
    final assigned = _assigned;
    final runtime = widget.runtime;
    if (assigned == null) {
      return _AcademicBrowse<AssignedClass>(
        key: ValueKey(('assigned-classes', school.id)),
        title: 'My classes',
        subtitle: school.displayName,
        empty: 'No classes are assigned to your account at this school.',
        load: (cancel) => runtime.directory.myClasses(school, cancel: cancel),
        signOut: runtime.session.signOut,
        row: (_, record) => Card(
          child: ListTile(
            leading: const Icon(Icons.class_outlined),
            title: Text(record.label),
            subtitle: Text('${record.yearLabel} · Section: ${record.section}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _selectAssigned(record),
          ),
        ),
      );
    }
    if (_showOwnConferenceSchedule) {
      return _OwnAssignedConferenceScheduleView(
        key: _ownConferenceSchedule, school: school, assigned: assigned, runtime: runtime,
        onScopeLost: () => _loseOwnConferenceScope(school, assigned, runtime),
      );
    }
    if (_showClassAnnouncements && school.canPublishClassNotices) {
      return _StaffClassAnnouncementsView(
        key: _classAnnouncements,
        school: school,
        assigned: assigned,
        runtime: runtime,
      );
    }
    if (_showClassActivity && school.canReadClassActivity) {
      return _StaffClassActivityView(
        key: ValueKey((school.id, assigned.yearId, assigned.classId)),
        school: school,
        assigned: assigned,
        runtime: runtime,
      );
    }
    if (_showStaffAssignedLearning && school.canReviewAssignedLearning) {
      return _StaffAssignedLearningView(
        key: _staffAssignedLearning,
        school: school,
        assigned: assigned,
        runtime: runtime,
        onRawScopeLost: () => _clearAssignedLearningScopeAfterRawLock(school,assigned,runtime),
      );
    }
    if (_showAssignedPrivateHomework && school.canReviewAssignedPrivateHomework) {
      return _AssignedPrivateHomeworkView(
        key: ValueKey(('assigned-private-homework', school, assigned, runtime)),
        school: school,
        assigned: assigned,
        runtime: runtime,
        onRawScopeLost: () => _clearAssignedHomeworkScopeAfterRawLock(school,assigned,runtime),
        onBack: () {
          if (identical(_school, school) && identical(_assigned, assigned) &&
              _showAssignedPrivateHomework) {
            _setAssignedPrivateHomework(false);
          }
        },
      );
    }
    if (_showStaffHomeworkDraftRelease && school.canEditPrivateHomeworkDraft) {
      return _StaffHomeworkDraftReleaseView(
        key: _staffHomeworkDraftRelease,
        school: school,
        assigned: assigned,
        runtime: runtime,
      );
    }
    if (_showCorrectionReview) {
      return _AttendanceCorrectionReviewView(
        key: _correctionReview,
        school: school,
        assigned: assigned,
        runtime: runtime,
      );
    }
    if (_showTimetable) return _assignedTimetablePage(school, assigned);
    return switch (_classTool) {
      _ClassTool.roster => _PagedStudents(
        key: ValueKey((
          'assigned-roster',
          school.id,
          assigned.yearId,
          assigned.classId,
        )),
        title: assigned.label,
        subtitle:
            'Section: ${assigned.section} · ${assigned.yearLabel} · Class roster',
        empty: 'No students are placed in this class.',
        unavailableTitle: 'Class roster unavailable',
        signOut: runtime.session.signOut,
        load: (after, cancel) => runtime.directory.assignedClassRoster(
          school,
          assigned,
          after: after,
          cancel: cancel,
        ),
      ),
      _ClassTool.recordedSummary => _RecordedClassAttendanceView(
        key: ValueKey(('assigned-recorded-attendance', school, assigned)),
        title: assigned.label, section: assigned.section,
        startsOn: assigned.startsOn, endsOn: assigned.endsOn, session: runtime.session,
        load: (from, to, cancel) => runtime.directory.recordedAssignedClassAttendance(
          school, assigned, from, to, cancel: cancel),
      ),
      _ClassTool.attendance => _ClassAttendanceView(
        key: _assignedAttendance,
        title: assigned.label,
        section: assigned.section,
        startsOn: assigned.startsOn,
        endsOn: assigned.endsOn,
        session: runtime.session,
        batch: assigned.canMarkAttendance
            ? (
                load: (date, after, cancel) =>
                    runtime.directory.assignedAttendanceBatchSheet(
                      school,
                      assigned,
                      date,
                      after: after,
                      cancel: cancel,
                    ),
                save: (sheet, draft, cancel, onDispatch) =>
                    runtime.directory.saveAssignedAttendanceBatch(
                      school,
                      assigned,
                      sheet,
                      draft,
                      cancel: cancel,
                      onDispatch: onDispatch,
                    ),
                official: (date, saved, cancel) =>
                    runtime.directory.currentRosterAfterOrdinaryAttendance(
                      school,
                      assigned,
                      date,
                      saved,
                      cancel: cancel,
                    ),
              )
            : null,
        reviewedAttendance: assigned.canMarkAttendance
            ? (
                discover: (date, cancel) =>
                    runtime.directory.reviewedAttendanceAccess(
                      school,
                      assigned,
                      date,
                      cancel: cancel,
                    ),
                forAccess: (access) => (
                  load: (date, after, cancel) =>
                      runtime.directory.reviewedAttendanceSheet(
                        school,
                        assigned,
                        access,
                        date,
                        after: after,
                        cancel: cancel,
                      ),
                  save: (sheet, draft, cancel, onDispatch) {
                    final plan = runtime.directory.sealReviewedAttendance(
                      school,
                      assigned,
                      access,
                      sheet,
                      draft,
                    );
                    if (plan == null) {
                      throw const AttendanceBatchFailure(
                        AttendanceBatchIssue.invalidDraft,
                      );
                    }
                    return runtime.directory.sendReviewedAttendance(
                      school,
                      assigned,
                      plan,
                      cancel: cancel,
                      onDispatch: onDispatch,
                    );
                  },
                  verify: (pending, cancel) =>
                      runtime.directory.verifyReviewedAttendance(
                        school,
                        assigned,
                        pending,
                        cancel: cancel,
                      ),
                ),
                official: (date, receipt, cancel) =>
                    runtime.directory.currentRosterAfterReviewedAttendance(
                      school,
                      assigned,
                      date,
                      receipt,
                      cancel: cancel,
                    ),
              )
            : null,
        corrections:
            runtime.directory.canRequestAssignedCorrection(school, assigned)
            ? (
                list: (day, after, cancel) =>
                    runtime.directory.assignedAttendanceCorrections(
                      school,
                      assigned,
                      day,
                      after: after,
                      cancel: cancel,
                    ),
                send: (mark, status, reason, cancel) =>
                    runtime.directory.requestAssignedAttendanceCorrection(
                      school,
                      assigned,
                      mark,
                      status,
                      reason,
                      cancel: cancel,
                    ),
              )
            : null,
        recoverInterrupted: (date,lease,cancel) async {
          final recovered=await runtime.directory.recoverInterruptedAssignedAttendance(
            school,assigned,date,lease,cancel:cancel);
          if(!mounted||cancel.isCancelled||!runtime.session.isCurrentBearer(lease)||
              !identical(widget.runtime,runtime)||!identical(_school,school)||
              !identical(_assigned,assigned)||_classTool!=_ClassTool.attendance){
            throw const DirectoryFailure(DirectoryFailureKind.forbidden);
          }
          _selectAssigned(recovered.assignment);
          return recovered.page;
        },
        load: (date, after, cancel) =>
            runtime.directory.currentAssignedClassAttendance(
              school,
              assigned,
              date,
              after: after,
              cancel: cancel,
            ),
      ),
      null => _ClassTools(
        title: assigned.label,
        section: assigned.section,
        rosterAvailable: true,
        attendanceAvailable: assigned.attendanceAvailable,
        recordedSummaryAvailable: assigned.attendanceAvailable,
        attendanceDeniedMessage: 'Attendance is disabled for this class.',
        open: _selectClassTool,
        openTimetable: _openAssignedTimetable,
        ownConferenceSchedule: runtime.directory.canReadOwnConferenceSchedule(school, assigned)
            ? () => _openOwnConferenceSchedule(school, assigned, runtime) : null,
        openCorrectionReview:
            runtime.directory.canReviewAssignedCorrections(school, assigned)
            ? _openCorrectionReview
            : null,
        openAnnouncements: school.canPublishClassNotices
            ? _openStaffClassAnnouncements
            : null,
        openClassActivity: school.canReadClassActivity
            ? _openClassActivity
            : null,
        openStaffCourses: school.canReviewAssignedLearning
            ? _openStaffAssignedLearning
            : null,
        openHomeworkDraftRelease: school.canEditPrivateHomeworkDraft
            ? _openStaffHomeworkDraftRelease
            : null,
        openPrivateHomework: school.canReviewAssignedPrivateHomework ? () {
          if (identical(_school, school) && identical(_assigned, assigned) &&
              _classTool == null && runtime.session.phase == SessionPhase.signedIn &&
              !runtime.session.protectedReadsSuspended) {
            _setAssignedPrivateHomework(true);
          }
        } : null,
      ),
    };
  }
}
