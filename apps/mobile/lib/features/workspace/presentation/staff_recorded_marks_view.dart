part of 'workspace_screen.dart';

class _StaffRecordedMarksView extends StatefulWidget {
  const _StaffRecordedMarksView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffRecordedMarksView> createState() =>
      _StaffRecordedMarksViewState();
}

class _StaffRecordedMarksViewState extends State<_StaffRecordedMarksView> {
  StaffMarkExam? _exam;
  StaffMarkStudent? _student;
  StaffMarkStudent? _correction;
  StaffMarkStudent? _approval;
  StaffMarkStudent? _release;
  ({StaffRecordedMarkCursor after, int page})? _examPosition, _rosterPosition;

  @override
  void didUpdateWidget(covariant _StaffRecordedMarksView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((_correction != null || _approval != null || _release != null) &&
        (!identical(oldWidget.school, widget.school) ||
         !identical(oldWidget.runtime, widget.runtime))) {
      _correction = null;
      _approval = null;
      _release = null;
      _student = null;
      _exam = null;
      _examPosition = null;
      _rosterPosition = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final exam = _exam;
    final student = _student;
    final release = _release;
    if (release != null && identical(release, student)) {
      if (!runtime.directory.canReviewStaffRecordedMarkRelease(school, release)) {
        return const SizedBox.shrink();
      }
      return _StaffRecordedMarkReleaseView(
        key: ValueKey(('recorded-mark-release',school,runtime,release,
          runtime.session.generation,runtime.session.protectedReadEpoch)),
        school:school,runtime:runtime,student:release,
        onBack:()=>setState(() {
          _release=null;
          _student=null;
        }),
      );
    }
    final approval = _approval;
    if (approval != null && identical(approval, student)) {
      if (!runtime.directory.canReviewStaffRecordedMarkApproval(school, approval)) {
        return const SizedBox.shrink();
      }
      return _StaffRecordedMarkApprovalView(
        key: ValueKey(('recorded-mark-approval',school,runtime,approval,
          runtime.session.generation,runtime.session.protectedReadEpoch)),
        school:school,runtime:runtime,student:approval,
        onBack:()=>setState(() {
          _approval=null;
          _student=null;
        }),
      );
    }
    final correction = _correction;
    if (correction != null && identical(correction, student)) {
      if (!runtime.directory.canReviewStaffMarkCorrection(school, correction)) {
        return const SizedBox.shrink();
      }
      return _StaffMarkCorrectionView(
        key: ValueKey(('recorded-mark-correction',school,runtime,correction,
          runtime.session.generation,runtime.session.protectedReadEpoch)),
        school:school,runtime:runtime,student:correction,
        onBack:()=>setState(() {
          _correction=null;
          _student=null;
        }),
      );
    }
    if (student != null) {
      return _withBack(
        'Back to this exam roster',
        () => setState(() { _student = null; _correction = null; _approval = null; _release = null; }),
        _WorkspacePager<StaffRecordedMark, Never>(
          key: ObjectKey(student),
          load: (_, cancel) => runtime.directory.staffRecordedMark(
            school,
            student,
            cancel: cancel,
          ),
          signOut: runtime.session.signOut,
          errorTitle: 'This exact recorded mark could not be verified',
          content: (mark, page, first, _) {
            final canCorrect = runtime.directory.canReviewStaffMarkCorrection(school,student);
            final canApprove = !mark.approved &&
                runtime.directory.canReviewStaffRecordedMarkApproval(school,student);
            final canRelease = mark.approved && mark.releasedVersion != mark.version &&
                runtime.directory.canReviewStaffRecordedMarkRelease(school,student);
            return _List(
            count: 7 + (canCorrect ? 1 : 0) + (canApprove ? 1 : 0) + (canRelease ? 1 : 0),
            item: (_, index) => switch (index) {
              0 => _Heading(
                'Recorded mark',
                '${mark.studentName} · ${mark.exam.title} · Read only',
              ),
              1 => Text(
                'Exam date: ${MaterialLocalizations.of(context).formatFullDate(mark.exam.day)}'
                '\n${mark.exam.classLabel} · Section ${mark.exam.section} · ${mark.exam.subject}',
              ),
              2 => _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Check this exact mark again',
              ),
              3 => Text('Version ${mark.version} · ${mark.status.label}'),
              4 => Text(
                mark.points == null
                    ? 'Permanent maximum: ${mark.maximum} points'
                    : '${mark.points} / ${mark.maximum} points',
              ),
              5 => Text(
                mark.approved
                    ? 'Current version approved'
                    : 'Current version not approved',
              ),
              6 => Text(
                mark.releasedVersion == null
                    ? 'No release recorded'
                    : mark.releasedVersion == mark.version
                    ? 'Current version recorded as released'
                    : 'Version ${mark.releasedVersion} remains recorded as released; current version is private',
              ),
              7 when canCorrect => OutlinedButton(
                onPressed: () => setState(() => _correction = student),
                child: const Text('Review existing mark correction'),
              ),
              _ when canApprove => OutlinedButton(
                onPressed: () => setState(() => _approval = student),
                child: const Text('Review existing mark approval'),
              ),
              _ => OutlinedButton(
                onPressed: () => setState(() => _release = student),
                child: const Text('Review existing approved mark release'),
              ),
            },
          );
          },
        ),
      );
    }
    if (exam != null) {
      return _withBack(
        'Back to exam list',
        () => setState(() {
          _exam = null;
          _correction = null;
          _approval = null;
          _release = null;
          _rosterPosition = null;
        }),
        _WorkspacePager<
          StaffRecordedMarkPage<StaffMarkStudent>,
          StaffRecordedMarkCursor
        >(
          key: ObjectKey(exam),
          initialPosition: _rosterPosition,
          load: (after, cancel) => runtime.directory.staffMarkRoster(
            school,
            exam,
            after: after,
            cancel: cancel,
          ),
          signOut: runtime.session.signOut,
          errorTitle: 'This exam roster could not be verified',
          content: (data, page, first, next) => _List(
            count: data.rows.length + 3,
            item: (_, index) {
              if (index == 0) {
                return _Heading(
                  data.recordedOnly ? 'Recorded-mark roster' : 'Exam roster',
                  data.recordedOnly
                      ? 'Choose one existing mark. This is not attendance or a sitting record.'
                      : 'Choose one student to check for a recorded mark. Roster presence does not prove a mark or sitting.',
                );
              }
              if (index == 1) {
                return _WorkspacePageStart(
                  page: page,
                  first: () {
                    _rosterPosition = null;
                    first();
                  },
                  label: 'Refresh this roster',
                );
              }
              if (index == data.rows.length + 2) {
                return _WorkspacePageEnd(
                  page: page,
                  empty: data.rows.isEmpty
                      ? 'No students on this verified roster page.'
                      : null,
                  onNext: data.next == null
                      ? null
                      : () {
                          final cursor = data.next!;
                          _rosterPosition = (after: cursor, page: page + 1);
                          next(cursor);
                        },
                );
              }
              final row = data.rows[index - 2];
              return Card(
                child: ListTile(
                  title: Text(row.name),
                  subtitle: const Text('Read recorded mark'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => setState(() { _student = row; _correction = null; _approval = null; _release = null; }),
                ),
              );
            },
          ),
        ),
      );
    }
    return _WorkspacePager<
      StaffRecordedMarkPage<StaffMarkExam>,
      StaffRecordedMarkCursor
    >(
      key: const ValueKey('recorded-mark-exams'),
      initialPosition: _examPosition,
      load: (after, cancel) => runtime.directory.staffMarkExams(
        school,
        after: after,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Exam sessions could not be verified',
      content: (data, page, first, next) => _List(
        count: data.rows.length + 3,
        item: (_, index) {
          if (index == 0) {
            return _Heading(
              'Read recorded exam marks',
              '${school.displayName} · Private staff records',
            );
          }
          if (index == 1) {
            return _WorkspacePageStart(
              page: page,
              first: () {
                _examPosition = null;
                first();
              },
              label: 'Refresh exams',
            );
          }
          if (index == data.rows.length + 2) {
            return _WorkspacePageEnd(
              page: page,
              empty: data.rows.isEmpty
                  ? 'No sessions on this verified exam page.'
                  : null,
              onNext: data.next == null
                  ? null
                  : () {
                      final cursor = data.next!;
                      _examPosition = (after: cursor, page: page + 1);
                      next(cursor);
                    },
            );
          }
          final row = data.rows[index - 2];
          return Card(
            child: ListTile(
              title: Text(row.title),
              subtitle: Text(
                '${row.classLabel} · ${row.section} · ${row.subject}\n'
                '${row.state.label} · ${MaterialLocalizations.of(context).formatFullDate(row.day)}'
                '${row.hasPolicy ? '' : '\nNo permanent mark maximum is set'}',
              ),
              trailing: row.hasPolicy ? const Icon(Icons.chevron_right) : null,
              onTap: row.hasPolicy ? () => setState(() => _exam = row) : null,
            ),
          );
        },
      ),
    );
  }

  Widget _withBack(String label, VoidCallback back, Widget content) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
        child: TextButton(onPressed: back, child: Text(label)),
      ),
      Expanded(child: content),
    ],
  );
}
