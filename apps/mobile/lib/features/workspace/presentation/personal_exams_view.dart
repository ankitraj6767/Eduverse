part of 'workspace_screen.dart';

typedef _ExamScheduleReturn = ({PersonalExamCursor? after, int page});

class _PersonalExamsView extends StatelessWidget {
  const _PersonalExamsView({
    required this.school,
    required this.runtime,
    required this.openResult,
    required this.openGuardianResult,
    this.returnFromStudentResult,
    this.returnFromGuardianResult,
    this.asGuardian,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final void Function(ExamResultSelection, _ExamScheduleReturn) openResult;
  final void Function(GuardianExamSelection, _ExamScheduleReturn)
      openGuardianResult;
  final _ExamScheduleReturn? returnFromStudentResult;
  final _ExamScheduleReturn? returnFromGuardianResult;
  final FamilyAccess? asGuardian;

  @override
  Widget build(
    BuildContext context,
  ) => _WorkspacePager<PersonalExamsPage, PersonalExamCursor>(
    load: (after, cancel) => runtime.directory.myExams(
      school,
      after: after,
      asGuardian: asGuardian,
      requireStudent: returnFromStudentResult != null,
      requireGuardian: returnFromGuardianResult != null,
      cancel: cancel,
    ),
    initialPosition: switch (returnFromGuardianResult ?? returnFromStudentResult) {
      (after: final after?, page: final page) => (after: after, page: page),
      _ => null,
    },
    signOut: runtime.session.signOut,
    errorTitle: 'Examinations could not be loaded',
    content: (data, page, first, next) => _List(
      count: data.exams.length + 4,
      item: (context, index) {
        if (index == 0) {
          return _Heading(
            'Examinations',
            '${school.displayName} · Published schedule shared with your account',
          );
        }
        if (index == 1) {
          return const Text(
            'Dates and times are local to the school (24-hour clock). '
            'Each page is sorted by date.',
          );
        }
        if (index == 2) {
          return _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh examinations',
          );
        }
        if (index == data.exams.length + 3) {
          return _WorkspacePageEnd(
            page: page,
            empty: data.exams.isEmpty
                ? (page == 1
                      ? 'No published examinations are shared with this account.'
                      : 'No more published examinations were found.')
                : null,
            onNext: data.next == null ? null : () => next(data.next!),
          );
        }
        final exam = data.exams[index - 3];
        final date = MaterialLocalizations.of(
          context,
        ).formatFullDate(exam.examOn);
        final room = exam.room;
        final selection = exam.resultSelection;
        final linked = exam.guardianResultSelection;
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              spacing: 8,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    exam.title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text(exam.subjectLabel),
                Text('${exam.classLabel} · Section ${exam.section}'),
                Text(date),
                Text('${exam.startsAt} to ${exam.endsAt}'),
                if (room != null) Text('Room: $room'),
                if (selection != null)
                  OutlinedButton(
                    onPressed: () => openResult(
                      selection,
                      (after: data.sourcePageCursor, page: page),
                    ),
                    child: const Text('View result'),
                  ),
                if (linked != null)
                  OutlinedButton(
                    onPressed: () => openGuardianResult(
                      linked,
                      (after: data.sourcePageCursor, page: page),
                    ),
                    child: const Text('View linked result'),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
