part of 'workspace_screen.dart';

class _ReportCardChildrenView extends StatelessWidget {
  const _ReportCardChildrenView({
    required this.school,
    required this.runtime,
    required this.select,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ValueChanged<ReportCardChild> select;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<ReportCardChildrenPage, ReportCardChildCursor>(
        load: (after, cancel) => runtime.directory.reportCardChildren(
          school,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Linked children could not be verified',
        content: (data, page, first, next) => _List(
          count: data.children.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Choose a linked child',
                '${school.displayName} · Released report cards',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh linked children',
              );
            }
            if (index < data.children.length + 2) {
              final child = data.children[index - 2];
              return Card(
                child: ListTile(
                  title: Text(child.displayName),
                  subtitle: const Text('View released report cards'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => select(child),
                ),
              );
            }
            return _WorkspacePageEnd(
              page: page,
              empty: data.children.isEmpty
                  ? (page == 1
                        ? 'No active children are linked to your account.'
                        : 'No more linked children were found.')
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          },
        ),
      );
}

class _ReleasedReportCardsView extends StatelessWidget {
  const _ReleasedReportCardsView({
    required this.school,
    required this.runtime,
    required this.child,
    required this.select,
    required this.checkAvailability,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ReportCardChild? child;
  final ValueChanged<ReportCardSelection> select;
  final ValueChanged<ReportAvailabilityAccess> checkAvailability;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<ReportCardsPage, ReportCardCursor>(
        load: (after, cancel) => runtime.directory.releasedReportCards(
          school,
          child: child,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Report cards could not be verified',
        content: (data, page, first, next) => _List(
          count: data.cards.length + 4,
          item: (_, index) {
            if (index == 0) {
              final name = data.verifiedChildName;
              return _Heading(
                'Released report cards',
                name == null
                    ? '${school.displayName} · Your reports'
                    : '${school.displayName} · $name',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh report cards',
              );
            }
            if (index == 2) {
              return Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  onPressed: () => checkAvailability(data.availabilityAccess),
                  child: const Text('Check report availability'),
                ),
              );
            }
            if (index < data.cards.length + 3) {
              final card = data.cards[index - 3];
              return Card(
                child: ListTile(
                  title: Text(card.termLabel),
                  subtitle: Text(
                    '${card.templateLabel} · Released version ${card.version}',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => select(card),
                ),
              );
            }
            return _WorkspacePageEnd(
              page: page,
              empty: data.cards.isEmpty
                  ? (page == 1
                        ? 'No released report cards are available.'
                        : 'No more released report cards were found.')
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          },
        ),
      );
}

typedef _ReportDetailState = ({ReleasedReportCard? card});

class _ReleasedReportCardView extends StatelessWidget {
  const _ReleasedReportCardView({
    required this.school,
    required this.runtime,
    required this.child,
    required this.selection,
    required this.backToList,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ReportCardChild? child;
  final ReportCardSelection selection;
  final VoidCallback backToList;

  @override
  Widget build(
    BuildContext context,
  ) => _WorkspacePager<_ReportDetailState, Never>(
    load: (_, cancel) async => (
      card: await runtime.directory.releasedReportCard(
        school,
        selection,
        child: child,
        cancel: cancel,
      ),
    ),
    signOut: runtime.session.signOut,
    errorTitle: 'Report card could not be verified',
    content: (data, page, first, _) {
      final card = data.card;
      if (card == null) {
        return _Notice(
          'Released report card not available',
          'This version may have changed or been withdrawn. Go back to refresh the list.',
          actions: [('Back to report cards', backToList)],
        );
      }
      final rows = <Widget>[
        _Heading(card.templateLabel, '${card.termLabel} · ${card.studentName}'),
        Text(
          '${school.displayName} · ${card.classLabel} · Section ${card.section}\n'
          'Released version: ${card.version}',
        ),
        _WorkspacePageStart(
          page: page,
          first: first,
          label: 'Refresh report card',
        ),
        for (final section in card.sections) ...[
          _ReportSectionHeading(section.heading),
          ...switch (section.kind) {
            ReleasedReportSectionKind.exams =>
              card.exams.isEmpty
                  ? [const Text('No released exam marks are listed.')]
                  : [for (final exam in card.exams) _ReportExamRow(exam)],
            ReleasedReportSectionKind.attendance =>
              card.attendance.isEmpty
                  ? [const Text('No attendance totals are listed.')]
                  : [
                      for (final total in card.attendance)
                        Text(
                          '${total.status.label}: ${total.recordedDays} '
                          '${total.recordedDays == 1 ? 'recorded day' : 'recorded days'}',
                        ),
                    ],
            ReleasedReportSectionKind.teacher => [
              Text(card.teacherRemarks ?? 'No remarks included.'),
            ],
            ReleasedReportSectionKind.principal => [
              Text(card.principalRemarks ?? 'No remarks included.'),
            ],
          },
        ],
      ];
      return _List(count: rows.length, item: (_, index) => rows[index]);
    },
  );
}

class _ReportSectionHeading extends StatelessWidget {
  const _ReportSectionHeading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 6),
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.titleLarge),
    ),
  );
}

class _ReportExamRow extends StatelessWidget {
  const _ReportExamRow(this.exam);
  final ReleasedReportExam exam;

  @override
  Widget build(BuildContext context) {
    final points = exam.points;
    final grade = exam.gradeLabel;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          spacing: 5,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(exam.title, style: Theme.of(context).textTheme.titleMedium),
            Text(exam.subject),
            Text('Status: ${exam.status.label}'),
            if (points != null)
              Text('Points: $points out of ${exam.maximumPoints}')
            else
              Text('Maximum points: ${exam.maximumPoints}'),
            if (grade != null) Text('Grade: $grade'),
          ],
        ),
      ),
    );
  }
}
