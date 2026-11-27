part of 'workspace_screen.dart';

enum _RolloverStep { sourceYear, sourceClass, targetYear, targetClass }

class _AcademicRolloverView extends StatefulWidget {
  const _AcademicRolloverView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_AcademicRolloverView> createState() => _AcademicRolloverViewState();
}

class _AcademicRolloverViewState extends State<_AcademicRolloverView> {
  RolloverYear? _sourceYear;
  RolloverClass? _sourceClass;
  RolloverYear? _targetYear;
  RolloverClass? _targetClass;
  RolloverSelection? _selection;

  bool _back() {
    if (_selection != null) {
      setState(() => _selection = null);
    } else if (_targetClass != null) {
      setState(() => _targetClass = null);
    } else if (_targetYear != null) {
      setState(() => _targetYear = null);
    } else if (_sourceClass != null) {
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
    _sourceClass = null;
    _sourceYear = null;
  });

  @override
  Widget build(BuildContext context) {
    if (_selection case final selection?) {
      return _preview(selection);
    }
    if (_targetClass case final target?) {
      final source = _sourceClass!;
      final selection = RolloverSelection.review(source, target);
      return _List(
        count: 5,
        item: (context, index) => switch (index) {
          0 => _Heading('Review preview selection', widget.school.displayName),
          1 => _RolloverClassLabel(source, descriptor: 'Source class'),
          2 => _RolloverClassLabel(target, descriptor: 'Target class'),
          3 => const Text(
            'This is a counts-only preview. It will not move or enroll anyone.',
          ),
          _ => FilledButton(
            onPressed: selection == null
                ? null
                : () => setState(() => _selection = selection),
            child: const Text('Run cohort preview'),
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
