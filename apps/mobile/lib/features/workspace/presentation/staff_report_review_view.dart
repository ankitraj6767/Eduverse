part of 'workspace_screen.dart';

class _StaffReportReviewView extends StatefulWidget {
  const _StaffReportReviewView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffReportReviewView> createState() => _StaffReportReviewViewState();
}

class _StaffReportReviewViewState extends State<_StaffReportReviewView> {
  StaffReviewCohort? _cohort;
  StaffReviewLearner? _learner;
  ({StaffReportReviewObservation status, StaffReportReviewIntent intent})?
  _check;
  StaffReportReviewObservation? _draftPreview;
  StaffReportReviewObservation? _approval;
  StaffReportReviewObservation? _release;
  StaffReportReviewObservation? _attendanceSource;
  StaffReportReviewObservation? _examSource;
  StaffReportReviewObservation? _schedule;
  StaffReportReviewContinuity? _statusContinuity;
  ({StaffReviewCohort after, int page})? _cohortPosition;
  ({StaffReviewLearner after, int page})? _learnerPosition;
  late final int _generation;
  late final int _epoch;

  WorkspaceSession get _session => widget.runtime.session;

  bool get _current =>
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _generation = _session.generation;
    _epoch = _session.protectedReadEpoch;
    _session.addListener(_guard);
  }

  void _guard() {
    if (!mounted || _current) return;
    setState(() {
      _check = null;
      _draftPreview = null;
      _approval = null;
      _release = null;
      _attendanceSource = null;
      _examSource = null;
      _schedule = null;
      _statusContinuity = null;
      _learner = null;
      _cohort = null;
      _learnerPosition = null;
      _cohortPosition = null;
    });
  }

  @override
  void dispose() {
    _session.removeListener(_guard);
    super.dispose();
  }

  bool _back() {
    if (!_current || _cohort == null) return false;
    setState(() {
      if (_schedule != null) {
        _schedule = null;
      } else if (_release != null) {
        _release = null;
      } else if (_approval != null) {
        _approval = null;
      } else if (_examSource != null) {
        _examSource = null;
      } else if (_attendanceSource != null) {
        _attendanceSource = null;
      } else if (_draftPreview != null) {
        _draftPreview = null;
      } else if (_check != null) {
        _check = null;
      } else if (_learner != null) {
        _learner = null;
        _statusContinuity = null;
      } else {
        _cohort = null;
        _learnerPosition = null;
      }
    });
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (!_current || !widget.school.canReadStaffReportReview) {
      return const _Notice(
        'Report review unavailable',
        'No report was opened.',
      );
    }
    final cohort = _cohort;
    final learner = _learner;
    final check = _check;
    final preview = _draftPreview;
    final source = _attendanceSource;
    final exam = _examSource;
    final schedule = _schedule;
    if (cohort == null) return _cohorts();
    final release = _release;
    if (release != null && learner != null && widget.runtime.directory.canReviewAssignedReportRelease(widget.school, cohort, learner, release)) {
      return _AssignedReportReleaseView(
        key: ValueKey(('assigned-report-release', widget.school, widget.runtime, cohort, learner, release, _generation, _epoch)),
        school: widget.school, cohort: cohort, learner: learner, selection: release, runtime: widget.runtime,
        onBack: () { _back(); },
      );
    }
    final approval = _approval;
    if (approval != null && learner != null && widget.runtime.directory.canReviewAssignedReportApproval(widget.school,cohort,learner,approval)) {
      return _AssignedReportApprovalView(
        key: ValueKey(('assigned-report-approval',widget.school,widget.runtime,cohort,learner,approval,_generation,_epoch)),
        school: widget.school,cohort: cohort,learner: learner,selection: approval,runtime: widget.runtime,
        onBack: () { _back(); },
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
          child: TextButton(
            onPressed: _back,
            child: Text(
              check != null || preview != null || source != null || exam != null || schedule != null
                  ? 'Back to recorded report status'
                  : learner == null
                  ? 'Back to report cohorts'
                  : 'Back to report learners',
            ),
          ),
        ),
        Expanded(
          child: learner == null
              ? _learners(cohort)
              : schedule != null
              ? _scheduleEvidence(cohort, learner, schedule)
              : exam != null
              ? _examSourceEvidence(cohort, learner, exam)
              : source != null
              ? _sourceEvidence(cohort, learner, source)
              : preview != null
              ? _preview(cohort, learner, preview)
              : check == null
              ? _status(cohort, learner)
              : _intentEvidence(cohort, learner, check.status, check.intent),
        ),
      ],
    );
  }

  Widget _cohorts() {
    final position = _cohortPosition;
    return _WorkspacePager<StaffReviewCohortPage, StaffReviewCohort>(
      key: ValueKey(('review-cohorts', position)),
      initialPosition: position,
      load: (after, cancel) =>
          widget.runtime.directory.staffReportReviewCohorts(
            widget.school,
            after: after,
            cancel: cancel,
          ),
      signOut: _session.signOut,
      errorTitle: 'Report review cohorts could not be loaded',
      content: (data, page, refresh, _) {
        bool current() =>
            mounted &&
            _current &&
            _cohort == null &&
            _cohortPosition == position;
        return _List(
          count: data.rows.length + 3,
          item: (_, index) {
            if (index == 0) {
              return const _Heading(
                'Assigned report review',
                'Choose a class and term with existing reports. Read only.',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: position == null
                    ? refresh
                    : () {
                        if (current()) setState(() => _cohortPosition = null);
                      },
                label: 'Refresh report cohorts',
              );
            }
            if (index == data.rows.length + 2) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.rows.isEmpty
                    ? 'No assigned report cohorts on this page.'
                    : null,
                onNext: data.next == null
                    ? null
                    : () {
                        if (current()) {
                          setState(
                            () => _cohortPosition = (
                              after: data.next!,
                              page: page + 1,
                            ),
                          );
                        }
                      },
              );
            }
            final row = data.rows[index - 2];
            return Card(
              child: ListTile(
                title: Text(
                  row.section.isEmpty
                      ? row.classLabel
                      : '${row.classLabel} · ${row.section}',
                ),
                subtitle: Text('${row.yearLabel} · ${row.termLabel}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  if (current()) setState(() => _cohort = row);
                },
              ),
            );
          },
        );
      },
    );
  }

  Widget _learners(StaffReviewCohort cohort) {
    final position = _learnerPosition;
    return _WorkspacePager<StaffReviewLearnerPage, StaffReviewLearner>(
      key: ValueKey(('review-learners', cohort, position)),
      initialPosition: position,
      load: (after, cancel) =>
          widget.runtime.directory.staffReportReviewLearners(
            widget.school,
            cohort,
            after: after,
            cancel: cancel,
          ),
      signOut: _session.signOut,
      errorTitle: 'Report learners could not be loaded',
      content: (data, page, refresh, _) {
        bool current() =>
            mounted &&
            _current &&
            identical(_cohort, cohort) &&
            _learner == null &&
            _learnerPosition == position;
        return _List(
          count: data.rows.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Learners with existing reports',
                '${cohort.yearLabel} · ${cohort.termLabel} · ${cohort.classLabel}',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: position == null
                    ? refresh
                    : () {
                        if (current()) setState(() => _learnerPosition = null);
                      },
                label: 'Refresh report learners',
              );
            }
            if (index == data.rows.length + 2) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.rows.isEmpty
                    ? 'No report learners on this page.'
                    : null,
                onNext: data.next == null
                    ? null
                    : () {
                        if (current()) {
                          setState(
                            () => _learnerPosition = (
                              after: data.next!,
                              page: page + 1,
                            ),
                          );
                        }
                      },
              );
            }
            final row = data.rows[index - 2];
            return Card(
              child: ListTile(
                title: Text(row.displayName),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  if (current()) {
                    setState(() {
                      _statusContinuity = null;
                      _learner = row;
                    });
                  }
                },
              ),
            );
          },
        );
      },
    );
  }

  Widget _status(StaffReviewCohort cohort, StaffReviewLearner learner) {
    final school = widget.school;
    final runtime = widget.runtime;
    return _WorkspacePager<StaffReportReviewObservation, Never>(
      key: ObjectKey(learner),
      load: (_, cancel) async {
        final observed = await runtime.directory.staffReportReviewStatus(
          school,
          cohort,
          learner,
          cancel: cancel,
        );
        if (!mounted ||
            !_current ||
            cancel.isCancelled ||
            !identical(widget.school, school) ||
            !identical(widget.runtime, runtime) ||
            !identical(_cohort, cohort) ||
            !identical(_learner, learner)) {
          throw const DirectoryFailure(DirectoryFailureKind.forbidden);
        }
        final next = observed.continuationOf(_statusContinuity);
        if (next == null) {
          throw const DirectoryFailure(DirectoryFailureKind.invalidResponse);
        }
        _statusContinuity = next;
        return observed;
      },
      signOut: _session.signOut,
      errorTitle: 'Report review status could not be loaded',
      content: (observed, _, refresh, _) {
        final status = observed.pointers;
        final intents = observed.checkableIntents;
        final showPreview = observed.canPreviewDraft;
        final showSource =
            school.canCheckReleasedAttendanceSource &&
            observed.canCheckReleasedAttendanceSource;
        final showExam =
            school.canCheckReleasedExamSource &&
            observed.canCheckReleasedExamSource;
        final showApproval = runtime.directory.canReviewAssignedReportApproval(school,cohort,learner,observed);
        final showRelease = runtime.directory.canReviewAssignedReportRelease(school, cohort, learner, observed);
        final showSchedule = observed.canCheckSchedule && school.permissions.contains('reports.cards.publish');
        final firstIntent = 6 + (showPreview ? 1 : 0) + (showApproval ? 1 : 0) + (showRelease ? 1 : 0);
        bool current() =>
            mounted &&
            _current &&
            _check == null &&
            _draftPreview == null &&
            _approval == null &&
            _release == null &&
            _attendanceSource == null &&
            _examSource == null &&
            _schedule == null &&
            identical(_cohort, cohort) &&
            identical(_learner, learner);
        return _List(
          count: firstIntent +
              intents.length +
              (showSource ? 1 : 0) +
              (showExam ? 1 : 0) +
              (showSchedule ? 1 : 0),
          item: (_, index) => switch (index) {
            0 => _Heading(
              'Recorded report review status',
              '${learner.displayName} · ${cohort.termLabel} · Read only',
            ),
            1 => _WorkspacePageStart(
              page: 1,
              first: refresh,
              label: 'Refresh report review status',
            ),
            2 => ListTile(
              title: const Text('Current draft version'),
              subtitle: Text('${status.draft}'),
            ),
            3 => ListTile(
              title: const Text('Recorded review revision'),
              subtitle: Text('${status.revision}'),
            ),
            4 => ListTile(
              title: const Text('Approved version'),
              subtitle: Text(status.approved?.toString() ?? 'Not recorded'),
            ),
            5 => ListTile(
              title: const Text('Released version'),
              subtitle: Text(status.released?.toString() ?? 'Not recorded'),
            ),
            6 when showPreview => OutlinedButton(
              onPressed: () {
                if (current()) setState(() => _draftPreview = observed);
              },
              child: const Text('Preview saved draft'),
            ),
            _ when showApproval && index == 6 + (showPreview ? 1 : 0) =>
              OutlinedButton(
                onPressed: () { if (current()) setState(() => _approval = observed); },
                child: const Text('Review saved draft for exact approval'),
              ),
            _ when showRelease && index == 6 + (showPreview ? 1 : 0) + (showApproval ? 1 : 0) =>
              OutlinedButton(
                onPressed: () {
                  if (current()) setState(() => _release = observed);
                },
                child: const Text('Review approved saved report for exact release'),
              ),
            _ when showSource && index == firstIntent + intents.length =>
              OutlinedButton(
                onPressed: () {
                  if (current()) setState(() => _attendanceSource = observed);
                },
                child: const Text('Check released attendance evidence'),
              ),
            _ when showExam &&
                index == firstIntent + intents.length + (showSource ? 1 : 0) =>
              OutlinedButton(
                onPressed: () {
                  if (current()) setState(() => _examSource = observed);
                },
                child: const Text('Check released exam evidence'),
              ),
            _ when showSchedule && index == firstIntent + intents.length +
                (showSource ? 1 : 0) + (showExam ? 1 : 0) =>
              OutlinedButton(
                onPressed: () {
                  if (current()) setState(() => _schedule = observed);
                },
                child: const Text('Check recorded publication schedule'),
              ),
            _ => OutlinedButton(
              onPressed: () {
                if (!current()) return;
                setState(
                  () => _check = (
                    status: observed,
                    intent: intents[index - firstIntent],
                  ),
                );
              },
              child: Text(
                'Check recorded ${intents[index - firstIntent].label} state',
              ),
            ),
          },
        );
      },
    );
  }

  Widget _preview(
    StaffReviewCohort cohort,
    StaffReviewLearner learner,
    StaffReportReviewObservation selected,
  ) => _WorkspacePager<StaffDraftPreview, Never>(
    key: ValueKey(('saved-review-draft', selected)),
    load: (_, cancel) => widget.runtime.directory.staffReportDraftPreview(
      widget.school,
      cohort,
      learner,
      selected,
      cancel: cancel,
    ),
    signOut: _session.signOut,
    errorTitle: 'Saved draft preview is unavailable',
    content: (preview, _, _, _) {
      final rows = <Widget>[
        _Heading(
          'Saved draft preview',
          '${learner.displayName} · ${cohort.termLabel} · Version ${selected.pointers.draft}\n'
              'Captured report content. Read only; this does not approve or release a report.',
        ),
        Text(preview.templateLabel),
      ];
      for (final section in preview.sections) {
        rows.add(Semantics(header: true, child: Text(section.heading)));
        switch (section.kind) {
          case StaffDraftPreviewSection.results:
            if (preview.exams.isEmpty) {
              rows.add(const Text('No exam results captured.'));
            }
            for (final exam in preview.exams) {
              rows.add(
                ListTile(
                  title: Text(exam.examTitle),
                  subtitle: Text(
                    [
                      exam.subjectLabel,
                      exam.points == null
                          ? exam.status
                          : '${exam.points} / ${exam.maximumPoints}',
                      if (exam.gradeLabel case final grade?) 'Grade: $grade',
                    ].join(' · '),
                  ),
                ),
              );
            }
          case StaffDraftPreviewSection.attendance:
            if (preview.attendance.isEmpty) {
              rows.add(const Text('No attendance totals captured.'));
            }
            for (final entry in preview.attendance) {
              rows.add(
                ListTile(
                  title: Text(entry.status),
                  subtitle: Text('${entry.recordedDays} recorded days'),
                ),
              );
            }
          case StaffDraftPreviewSection.teacherRemarks:
            rows.add(
              Text(preview.teacherRemarks ?? 'No teacher remarks captured.'),
            );
          case StaffDraftPreviewSection.principalRemarks:
            rows.add(
              Text(
                preview.principalRemarks ?? 'No principal remarks captured.',
              ),
            );
        }
      }
      return _List(count: rows.length, item: (_, i) => rows[i]);
    },
  );

  Widget _scheduleEvidence(
    StaffReviewCohort cohort,
    StaffReviewLearner learner,
    StaffReportReviewObservation selected,
  ) => _WorkspacePager<StaffReportScheduleObservation, Never>(
    key: ValueKey(('report-schedule-observation', selected)),
    load: (_, cancel) => widget.runtime.directory.checkStaffReportSchedule(
      widget.school, cohort, learner, selected, cancel: cancel,
    ),
    signOut: _session.signOut,
    errorTitle: 'Recorded publication schedule unavailable',
    content: (result, _, refresh, _) => _List(
      count: 7,
      item: (_, index) => switch (index) {
        0 => const _Heading('Recorded publication schedule', 'Exact report · Read only'),
        1 => ListTile(title: const Text('Scheduled card version'), subtitle: Text('${result.cardVersion}')),
        2 => ListTile(title: const Text('Schedule revision'), subtitle: Text('${result.scheduleRevision}')),
        3 => ListTile(title: const Text('Recorded schedule state'), subtitle: Text(result.state.name)),
        4 => ListTile(title: const Text('Scheduled instant (UTC)'), subtitle: Text(result.publishAt.toIso8601String())),
        5 => Text(result.processedAt == null ? 'Not processed' : 'Processed instant (UTC): ${result.processedAt?.toIso8601String()}'),
        _ => Column(children: [
          const Text('This recorded schedule does not confirm report availability, release readiness or family delivery. No changes made.'),
          OutlinedButton(onPressed: refresh, child: const Text('Check recorded publication schedule again')),
        ]),
      },
    ),
  );

  Widget _examSourceEvidence(
    StaffReviewCohort cohort,
    StaffReviewLearner learner,
    StaffReportReviewObservation selected,
  ) => _WorkspacePager<StaffReleasedExamSource, Never>(
    key: ValueKey(('released-exam-source', selected)),
    load: (_, cancel) =>
        widget.runtime.directory.checkStaffReleasedExamSource(
          widget.school,
          cohort,
          learner,
          selected,
          cancel: cancel,
        ),
    signOut: _session.signOut,
    errorTitle: 'Released exam evidence could not be checked',
    content: (result, _, refresh, _) => _List(
      count: 4,
      item: (_, index) => switch (index) {
        0 => _Heading(
          'Released exam evidence',
          'Recorded release version ${selected.pointers.released} · Read only',
        ),
        1 => Semantics(
          liveRegion: true,
          child: Text(
            switch (result) {
              StaffReleasedExamSource.notIncluded =>
                'Exam results are not included in this release.',
              StaffReleasedExamSource.noCapturedReferences =>
                'The included exam section has no captured references. This does not mean the term had no exams.',
              StaffReleasedExamSource.unavailable =>
                'The captured exam references could not be checked.',
              StaffReleasedExamSource.withdrawnReference =>
                'At least one captured exam reference was withdrawn.',
              StaffReleasedExamSource.newerReleasedReference =>
                'At least one captured exam reference has a newer released mark.',
              StaffReleasedExamSource.capturedReferencesDeliverable =>
                'The captured exam references passed this source-reference check.',
            },
          ),
        ),
        2 => const Text(
          'Only exam references were checked. This does not confirm full-term coverage, report readiness or family delivery, and does not change the report.',
        ),
        _ => OutlinedButton(
          onPressed: refresh,
          child: const Text('Check released exam evidence again'),
        ),
      },
    ),
  );

  Widget _sourceEvidence(
    StaffReviewCohort cohort,
    StaffReviewLearner learner,
    StaffReportReviewObservation selected,
  ) => _WorkspacePager<StaffReleasedAttendanceSource, Never>(
    key: ValueKey(('released-attendance-source', selected)),
    load: (_, cancel) =>
        widget.runtime.directory.checkStaffReleasedAttendanceSource(
          widget.school,
          cohort,
          learner,
          selected,
          cancel: cancel,
        ),
    signOut: _session.signOut,
    errorTitle: 'Released attendance evidence could not be checked',
    content: (result, _, _, _) => _List(
      count: 3,
      item: (_, index) => switch (index) {
        0 => _Heading(
          'Released attendance evidence',
          'Recorded release version ${selected.pointers.released} · Read only',
        ),
        1 => Semantics(
          liveRegion: true,
          child: Text(
            switch (result) {
              StaffReleasedAttendanceSource.notIncluded =>
                'Attendance is not included in this release.',
              StaffReleasedAttendanceSource.notVersioned =>
                'No versioned attendance evidence is available for this release.',
              StaffReleasedAttendanceSource.unavailable =>
                'The captured attendance rows could not be compared.',
              StaffReleasedAttendanceSource.capturedRowsMatch =>
                'The current recorded rows match the captured rows.',
              StaffReleasedAttendanceSource.capturedRowsDiffer =>
                'The current recorded rows differ from the captured rows.',
            },
          ),
        ),
        _ => const Text(
          'This check does not confirm full-term attendance or change the report.',
        ),
      },
    ),
  );

  Widget _intentEvidence(
    StaffReviewCohort cohort,
    StaffReviewLearner learner,
    StaffReportReviewObservation status,
    StaffReportReviewIntent intent,
  ) {
    final pointers = status.pointers;
    final explanation = switch (intent) {
      StaffReportReviewIntent.approval =>
        pointers.approved == pointers.draft
            ? 'This draft is the currently approved version.'
            : 'This draft is not the currently approved version.',
      StaffReportReviewIntent.release =>
        pointers.approved != pointers.draft
            ? 'This draft is not the currently approved version.'
            : pointers.released == pointers.draft
            ? 'This draft is the currently released version.'
            : 'This draft is approved and is not the currently released version.',
    };
    return _WorkspacePager<bool, Never>(
      key: ValueKey((status, intent)),
      load: (_, cancel) =>
          widget.runtime.directory.checkStaffReportReviewIntent(
            widget.school,
            cohort,
            learner,
            status,
            intent,
            cancel: cancel,
          ),
      signOut: _session.signOut,
      errorTitle: 'Recorded report state could not be checked',
      content: (matched, _, _, _) => _List(
        count: 1,
        item: (_, _) => Semantics(
          liveRegion: true,
          child: _Heading(
            'Recorded ${intent.label} state',
            '${learner.displayName} · ${cohort.termLabel} · Version ${status.pointers.draft}\n'
                '${matched ? 'Recorded state matches this check.' : 'Recorded state does not match this check.'}\n'
                '$explanation\n'
                'Read only. This does not approve or release a report or confirm readiness.',
          ),
        ),
      ),
    );
  }
}
