part of 'workspace_screen.dart';

enum _RolloverStep { sourceYear, sourceClass, targetYear, targetClass }

class _AcademicRolloverView extends StatefulWidget {
  const _AcademicRolloverView({
    super.key,
    required this.school,
    required this.runtime,
    this.knownSource,
    this.knownPlacement,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final RolloverClass? knownSource;
  final StudentPlacement? knownPlacement;

  @override
  State<_AcademicRolloverView> createState() => _AcademicRolloverViewState();
}

class _AcademicRolloverViewState extends State<_AcademicRolloverView> {
  RolloverYear? _sourceYear;
  RolloverClass? _sourceClass;
  RolloverYear? _targetYear;
  RolloverClass? _targetClass;
  RolloverSelection? _selection;
  ReviewedLearnerRollover? _reviewedLearner;
  RolloverSelection? _singleReadyReview;
  RolloverSelection? _applyReadySelection;
  RolloverSelection? _selectedCohort;
  RolloverSelection? _recordedPromotionSelection;

  @override
  void didUpdateWidget(covariant _AcademicRolloverView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((_selectedCohort != null || _recordedPromotionSelection != null) &&
        (!identical(oldWidget.school, widget.school) ||
        !identical(oldWidget.runtime, widget.runtime) ||
        !identical(oldWidget.knownSource, widget.knownSource) ||
        !identical(oldWidget.knownPlacement, widget.knownPlacement) ||
        !widget.school.canPreviewAcademicRollover)) {
      _selectedCohort = null;
      _recordedPromotionSelection = null;
      _selection = null;
      _sourceYear = null;
      _sourceClass = widget.knownSource;
      _targetYear = null;
      _targetClass = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _sourceClass = widget.knownSource;
  }

  bool _back() {
    if (_selectedCohort != null) {
      setState(() => _selectedCohort = null);
    } else if (_recordedPromotionSelection != null) {
      setState(() => _recordedPromotionSelection = null);
    } else if (_applyReadySelection != null) {
      setState(() => _applyReadySelection = null);
    } else if (_singleReadyReview != null) {
      setState(() => _singleReadyReview = null);
    } else if (_reviewedLearner != null) {
      setState(() => _reviewedLearner = null);
    } else if (_selection != null) {
      setState(() => _selection = null);
    } else if (_targetClass != null) {
      setState(() => _targetClass = null);
    } else if (_targetYear != null) {
      setState(() => _targetYear = null);
    } else if (_sourceClass != null && widget.knownSource == null) {
      setState(() => _sourceClass = null);
    } else if (_sourceYear != null) {
      setState(() => _sourceYear = null);
    } else {
      return false;
    }
    return true;
  }

  void _startAgain() => setState(() {
    _selection = null;
    _targetClass = null;
    _targetYear = null;
    _sourceClass = widget.knownSource;
    _sourceYear = null;
    _reviewedLearner = null;
    _singleReadyReview = null;
    _applyReadySelection = null;
    _selectedCohort = null;
    _recordedPromotionSelection = null;
  });

  @override
  Widget build(BuildContext context) {
    if (_selectedCohort case final selected?) {
      return _SelectedAcademicRolloverPreviewView(
        school: widget.school, runtime: widget.runtime, selection: selected,
        onBack: _back,
      );
    }
    if (_recordedPromotionSelection case final selected?) {
      final placement = widget.knownPlacement;
      if (placement == null || !widget.school.canPreviewAcademicRollover) {
        return const SizedBox.shrink();
      }
      return _RecordedPromotionObservationView(
        key: ObjectKey(selected), school: widget.school, runtime: widget.runtime,
        placement: placement, selection: selected, onBack: _back,
      );
    }
    if (_applyReadySelection case final selected?) {
      return _ReviewedLearnerRolloverApplyView(
        school: widget.school, runtime: widget.runtime,
        placement: widget.knownPlacement!, selection: selected, close: _back,
      );
    }
    if (_singleReadyReview case final selected?) {
      return _readyLearnerReview(selected, widget.knownPlacement!);
    }
    if (_reviewedLearner case final reviewed?) {
      return _learnerResult(reviewed);
    }
    if (_selection case final selection?) {
      final placement = widget.knownPlacement;
      return placement == null
          ? _preview(selection)
          : _reviewLearner(selection, placement);
    }
    if (_targetClass case final target?) {
      final source = _sourceClass!;
      final selection = RolloverSelection.review(source, target);
      return _List(
        count: widget.knownPlacement == null ?
            (widget.school.canPreviewAcademicRollover ? 6 : 5) :
            widget.school.canApplyReviewedLearnerRollover ? 8 : 7,
        item: (context, index) => switch (index) {
          0 => _Heading('Review preview selection', widget.school.displayName),
          1 => _RolloverClassLabel(source, descriptor: 'Source class'),
          2 => _RolloverClassLabel(target, descriptor: 'Target class'),
          3 => Text(
            widget.knownPlacement == null
                ? 'This is a counts-only preview. It will not move or enroll anyone.'
                : 'Read only for this recorded placement and the selected target. '
                      'It will not move or enroll anyone.',
          ),
          4 => FilledButton(
            onPressed: selection == null
                ? null
                : () => setState(() => _selection = selection),
            child: Text(
              widget.knownPlacement == null
                  ? 'Run cohort preview'
                  : 'Review this rollover context',
            ),
          ),
          5 when widget.knownPlacement == null => OutlinedButton(
            onPressed: selection == null ? null : () {
              final session = widget.runtime.session;
              if (mounted && widget.knownPlacement == null &&
                  widget.school.canPreviewAcademicRollover &&
                  identical(_sourceClass, source) && identical(_targetClass, target) &&
                  session.phase == SessionPhase.signedIn && !session.protectedReadsSuspended) {
                setState(() => _selectedCohort = selection);
              }
            },
            child: const Text('Review selected known learner reasons'),
          ),
          5 => OutlinedButton(
            onPressed: selection == null
                ? null
                : () => setState(() => _singleReadyReview = selection),
            child: const Text('Read exact single-learner review'),
          ),
          6 when widget.school.canApplyReviewedLearnerRollover => OutlinedButton(
            onPressed: selection == null
                ? null
                : () => setState(() => _applyReadySelection = selection),
            child: const Text('Review exact single-learner apply'),
          ),
          _ => OutlinedButton(
            onPressed: selection == null ? null : () {
              final session = widget.runtime.session;
              if (mounted && widget.knownPlacement != null &&
                  widget.school.canPreviewAcademicRollover &&
                  identical(_sourceClass,source) && identical(_targetClass,target) &&
                  session.phase == SessionPhase.signedIn && !session.protectedReadsSuspended) {
                setState(() => _recordedPromotionSelection = selection);
              }
            },
            child: const Text('Observe recorded promotion independently'),
          ),
        },
      );
    }
    if (_targetYear case final targetYear?) {
      return _classPicker(targetYear, target: true);
    }
    if (_sourceClass case final source?) {
      return _yearPicker(source: source);
    }
    if (_sourceYear case final sourceYear?) {
      return _classPicker(sourceYear, target: false);
    }
    return _yearPicker();
  }

  Widget _yearPicker({RolloverClass? source}) => _AcademicBrowse<RolloverYear>(
    key: ValueKey(
      source == null ? _RolloverStep.sourceYear : _RolloverStep.targetYear,
    ),
    title: source == null
        ? 'Choose source academic year'
        : 'Choose target academic year',
    subtitle: source == null
        ? '${widget.school.displayName} · Read-only rollover preview'
        : 'Source: ${_rolloverClassName(source)} · ${source.year.label}',
    empty: source == null
        ? 'No authorized academic years were found.'
        : 'No other authorized academic years were found.',
    refreshLabel: 'Refresh academic years',
    load: (cancel) => widget.runtime.directory.rolloverYears(
      widget.school,
      source: source,
      cancel: cancel,
    ),
    signOut: widget.runtime.session.signOut,
    row: (context, year) => Card(
      child: ListTile(
        title: Text(year.label),
        subtitle: Text(_labelDateRange(context, year.startsOn, year.endsOn)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => setState(() {
          if (source == null) {
            _sourceYear = year;
          } else {
            _targetYear = year;
          }
        }),
      ),
    ),
  );

  Widget _classPicker(RolloverYear year, {required bool target}) =>
      _AcademicBrowse<RolloverClass>(
        key: ValueKey(
          target ? _RolloverStep.targetClass : _RolloverStep.sourceClass,
        ),
        title: target ? 'Choose target class' : 'Choose source class',
        subtitle: '${widget.school.displayName} · ${year.label}',
        empty: 'No classes were found in this academic year.',
        refreshLabel: 'Refresh classes',
        load: (cancel) => widget.runtime.directory.rolloverClasses(
          widget.school,
          year,
          cancel: cancel,
        ),
        signOut: widget.runtime.session.signOut,
        row: (_, course) => Card(
          child: ListTile(
            title: Text(_rolloverClassName(course)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() {
              if (target) {
                _targetClass = course;
              } else {
                _sourceClass = course;
              }
            }),
          ),
        ),
      );

  Widget _readyLearnerReview(
    RolloverSelection selection,
    StudentPlacement placement,
  ) => _WorkspacePager<
    ({AcademicRolloverReadyReview? observation}),
    Never
  >(
    key: ObjectKey(selection),
    load: (_, cancel) async {
      try {
        return (
          observation: await widget.runtime.directory
              .exactLearnerReadyRolloverReview(
                widget.school,
                placement,
                selection,
                cancel: cancel,
              ),
        );
      } on RolloverPreviewIssue {
        return (observation: null);
      } on DirectoryFailure catch (error) {
        if (error.kind == DirectoryFailureKind.signInRequired) rethrow;
        return (observation: null);
      }
    },
    signOut: widget.runtime.session.signOut,
    errorTitle: 'The exact ready review could not be verified',
    content: (result, _, refresh, _) {
      final observation = result.observation;
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _Heading('Exact single-learner review', widget.school.displayName),
          _RolloverClassLabel(selection.source, descriptor: 'Source class'),
          _RolloverClassLabel(selection.target, descriptor: 'Target class'),
          if (observation == null)
            const Text(
              'The exact ready review could not be verified. No reason is shown.',
            )
          else ...[
            Text(
              'School date: ${MaterialLocalizations.of(context).formatFullDate(observation.schoolDay)}',
            ),
            Text('School timezone: ${observation.schoolTimezone}'),
            Semantics(liveRegion: true, child: Text(observation.reason.label)),
          ],
          const Text(
            'This is a read-only observation, not approval, enrollment, or confirmation of any placement change.',
          ),
          OutlinedButton(
            onPressed: refresh,
            child: const Text('Check exact ready review again'),
          ),
          OutlinedButton(
            onPressed: _back,
            child: const Text('Back to review selection'),
          ),
        ],
      );
    },
  );

  Widget _reviewLearner(
    RolloverSelection selection,
    StudentPlacement placement,
  ) => _WorkspacePager<({ReviewedLearnerRollover? basis}), Never>(
    key: ObjectKey(selection),
    load: (_, cancel) async {
      try {
        return (
          basis: await widget.runtime.directory.reviewLearnerRollover(
            widget.school,
            placement,
            selection,
            cancel: cancel,
          ),
        );
      } on RolloverPreviewIssue {
        return (basis: null);
      } on DirectoryFailure catch (error) {
        if (error.kind == DirectoryFailureKind.signInRequired) rethrow;
        return (basis: null);
      }
    },
    signOut: widget.runtime.session.signOut,
    errorTitle: 'The rollover context could not be verified',
    content: (result, _, refresh, _) {
      final basis = result.basis;
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _Heading('Review this rollover context', widget.school.displayName),
          _RolloverClassLabel(selection.source, descriptor: 'Source class'),
          _RolloverClassLabel(selection.target, descriptor: 'Target class'),
          if (basis == null) ...[
            const Text('The current rollover context could not be verified.'),
            OutlinedButton(
              onPressed: refresh,
              child: const Text('Check context again'),
            ),
          ] else ...[
            Text(
              'School date: ${MaterialLocalizations.of(context).formatFullDate(basis.schoolToday)}',
            ),
            OutlinedButton(
              onPressed: () => setState(() => _reviewedLearner = basis),
              child: const Text('Check this learner’s rollover record'),
            ),
          ],
          OutlinedButton(
            onPressed: _startAgain,
            child: const Text('Change target class'),
          ),
        ],
      );
    },
  );

  Widget _learnerResult(ReviewedLearnerRollover reviewed) =>
      _WorkspacePager<({RecordedLearnerRolloverReason? reason}), Never>(
        key: ObjectKey(reviewed),
        load: (_, cancel) async {
          try {
            return (
              reason: await widget.runtime.directory.readLearnerRollover(
                widget.school,
                reviewed,
                cancel: cancel,
              ),
            );
          } on DirectoryFailure catch (error) {
            if (error.kind == DirectoryFailureKind.signInRequired) rethrow;
            return (reason: null);
          }
        },
        signOut: widget.runtime.session.signOut,
        errorTitle: 'The exact rollover record could not be verified',
        content: (data, _, _, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _Heading('Recorded rollover context', widget.school.displayName),
            Semantics(
              liveRegion: true,
              child: Text(
                data.reason?.label ??
                    'The exact rollover record could not be verified. '
                        'No reason is shown.',
              ),
            ),
            const Text(
              'This is a read-only preview, not eligibility, enrollment or a '
              'confirmation of a change.',
            ),
            OutlinedButton(
              onPressed: _back,
              child: const Text('Back to review this rollover context'),
            ),
          ],
        ),
      );

  Widget _preview(RolloverSelection selection) =>
      _WorkspacePager<
        ({AcademicRolloverCohortPreview? preview, RolloverPreviewIssue? issue}),
        Never
      >(
        load: (_, cancel) async {
          try {
            final preview = await widget.runtime.directory
                .previewAcademicRollover(
                  widget.school,
                  selection,
                  cancel: cancel,
                );
            return (preview: preview, issue: null);
          } on RolloverPreviewIssue catch (issue) {
            return (preview: null, issue: issue);
          }
        },
        signOut: widget.runtime.session.signOut,
        errorTitle: 'Rollover preview could not be loaded',
        content: (result, page, first, _) {
          if (result.issue case final issue?) {
            final overLimit = issue == RolloverPreviewIssue.cohortTooLarge;
            return Semantics(
              liveRegion: true,
              child: _Notice(
                overLimit
                    ? 'Source cohort is too large'
                    : 'Academic selection changed',
                overLimit
                    ? 'This preview supports up to 1,000 learners. No partial result was returned.'
                    : 'Choose the source and target again to review the current setup.',
                actions: [('Start a new preview', _startAgain)],
              ),
            );
          }
          final preview = result.preview!;
          final counts = preview.counts;
          final rows = <(String, int)>[
            ('Total in source class', counts.total),
            ('Ready for a new target placement', counts.readyNew),
            (
              'Ready with an existing exact target placement',
              counts.readyExisting,
            ),
            ('Already promoted to this exact target', counts.alreadyRecorded),
            ('Already promoted to a different target', counts.otherDestination),
            (
              'Assigned to a different class in the target year',
              counts.targetClassConflict,
            ),
            (
              'Blocked because the target is not the next academic year',
              counts.targetNotNextYear,
            ),
          ];
          return _List(
            count: rows.length + 6,
            item: (context, index) {
              if (index == 0) {
                final day = MaterialLocalizations.of(
                  context,
                ).formatFullDate(preview.schoolToday);
                return _Heading(
                  'Rollover preview',
                  '${widget.school.displayName} · $day (school date)',
                );
              }
              if (index == 1) {
                return _RolloverClassLabel(
                  selection.source,
                  descriptor: 'Source class',
                );
              }
              if (index == 2) {
                return _RolloverClassLabel(
                  selection.target,
                  descriptor: 'Target class',
                );
              }
              if (index == 3) {
                return Text(
                  preview.targetIsNextYear
                      ? 'The target meets the next-academic-year rule. No learner was moved or enrolled.'
                      : 'The target does not meet the next-academic-year rule. Any already-recorded promotions are still counted. No learner was moved or enrolled.',
                );
              }
              if (index == 4) {
                return _WorkspacePageStart(
                  page: page,
                  first: first,
                  label: 'Refresh counts',
                );
              }
              if (index == rows.length + 5) {
                return Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton(
                    onPressed: _startAgain,
                    child: const Text('Start a new preview'),
                  ),
                );
              }
              final (label, count) = rows[index - 5];
              return Card(
                child: ListTile(title: Text(label), subtitle: Text('$count')),
              );
            },
          );
        },
      );
}

String _rolloverClassName(RolloverClass course) => course.section.trim().isEmpty
    ? course.label
    : '${course.label} · Section ${course.section}';

class _RolloverClassLabel extends StatelessWidget {
  const _RolloverClassLabel(this.course, {required this.descriptor});
  final RolloverClass course;
  final String descriptor;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      title: Text('$descriptor: ${_rolloverClassName(course)}'),
      subtitle: Text(
        '${course.year.label}\n${_labelDateRange(context, course.year.startsOn, course.year.endsOn)}',
      ),
    ),
  );
}
