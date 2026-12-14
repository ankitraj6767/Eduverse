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
      if (_learner != null) {
        _learner = null;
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
    if (cohort == null) return _cohorts();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
          child: TextButton(
            onPressed: _back,
            child: Text(
              learner == null
                  ? 'Back to report cohorts'
                  : 'Back to report learners',
            ),
          ),
        ),
        Expanded(
          child: learner == null ? _learners(cohort) : _status(cohort, learner),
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
                  if (current()) setState(() => _learner = row);
                },
              ),
            );
          },
        );
      },
    );
  }

  Widget _status(StaffReviewCohort cohort, StaffReviewLearner learner) {
    return _WorkspacePager<StaffReviewPointers, Never>(
      key: ObjectKey(learner),
      load: (_, cancel) => widget.runtime.directory.staffReportReviewStatus(
        widget.school,
        cohort,
        learner,
        cancel: cancel,
      ),
      signOut: _session.signOut,
      errorTitle: 'Report review status could not be loaded',
      content: (status, _, refresh, _) => _List(
        count: 6,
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
          _ => ListTile(
            title: const Text('Released version'),
            subtitle: Text(status.released?.toString() ?? 'Not recorded'),
          ),
        },
      ),
    );
  }
}
