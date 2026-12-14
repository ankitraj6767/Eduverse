part of 'workspace_screen.dart';

typedef _ReportChildPage = ({ReportCardChildCursor after, int page});

Future<T> _reportRead<T>(
  Future<T> request,
  VoidCallback forgetChildPage,
) async {
  try {
    return await request;
  } on DirectoryFailure catch (error) {
    if (error.kind == DirectoryFailureKind.forbidden ||
        error.kind == DirectoryFailureKind.signInRequired) {
      forgetChildPage();
    }
    rethrow;
  }
}

class _ReportCardChildrenView extends StatelessWidget {
  const _ReportCardChildrenView({
    required this.school,
    required this.runtime,
    required this.returnPage,
    required this.forgetChildPage,
    required this.select,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final _ReportChildPage? returnPage;
  final VoidCallback forgetChildPage;
  final void Function(ReportCardChild, _ReportChildPage?) select;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<ReportCardChildrenPage, ReportCardChildCursor>(
        load: (after, cancel) => _reportRead(
          runtime.directory.reportCardChildren(
            school,
            after: after,
            cancel: cancel,
          ),
          forgetChildPage,
        ),
        initialPosition: returnPage,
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
                  onTap: () => select(
                    child,
                    releasedReportReturnPage(data.sourcePageCursor, page),
                  ),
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
    required this.returnPage,
    required this.select,
    required this.checkAvailability,
    required this.forgetChildPage,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ReportCardChild? child;
  final ({ReportCardCursor after, int page})? returnPage;
  final VoidCallback forgetChildPage;
  final void Function(ReportCardSelection, int) select;
  final void Function(
    ReportAvailabilityAccess,
    ({ReportCardCursor after, int page})?,
  )
  checkAvailability;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<ReportCardsPage, ReportCardCursor>(
        load: (after, cancel) => _reportRead(
          runtime.directory.releasedReportCards(
            school,
            child: child,
            after: after,
            cancel: cancel,
          ),
          forgetChildPage,
        ),
        initialPosition: returnPage,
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
                  onPressed: () => checkAvailability(
                    data.availabilityAccess,
                    releasedReportReturnPage(data.sourcePageCursor, page),
                  ),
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
                  onTap: () => select(card, page),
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

typedef _ReportDetailState = ({
  ReleasedReportCard? card,
  ReportCardSelection? newer,
});

class _ReleasedReportCardView extends StatefulWidget {
  const _ReleasedReportCardView({
    required this.school,
    required this.runtime,
    required this.child,
    required this.selection,
    required this.backToList,
    required this.openReplacement,
    required this.offerReplacement,
    required this.forgetChildPage,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ReportCardChild? child;
  final ReportCardSelection selection;
  final VoidCallback backToList;
  final ValueChanged<ReportCardSelection> openReplacement;
  final bool offerReplacement;
  final VoidCallback forgetChildPage;

  @override
  State<_ReleasedReportCardView> createState() =>
      _ReleasedReportCardViewState();
}

class _ReleasedReportCardViewState extends State<_ReleasedReportCardView> {
  // A local display preference for this exact own-report view, not report data.
  ReleasedReportSectionKind? _ownReading;

  @override
  Widget build(
    BuildContext context,
  ) => _WorkspacePager<_ReportDetailState, Never>(
    load: (_, cancel) => _reportRead(
      widget.runtime.directory.openReleasedReportCard(
        widget.school,
        widget.selection,
        child: widget.child,
        cancel: cancel,
        offerReplacement: widget.offerReplacement,
      ),
      widget.forgetChildPage,
    ),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Report card could not be verified',
    content: (data, page, first, _) {
      final card = data.card;
      if (data.newer case final newer?) {
        return _Notice(
          'A newer report version is available',
          'This selection is no longer current. Choose whether to open the newly released version.',
          actions: [
            (
              'Open newly released version',
              () => widget.openReplacement(newer),
            ),
            ('Back to report cards', widget.backToList),
          ],
          announceTitle: true,
        );
      }
      if (card == null) {
        return _Notice(
          'Released report card not available',
          'This version may have changed or been withdrawn. Go back to refresh the list.',
          actions: [('Back to report cards', widget.backToList)],
          announceTitle: true,
        );
      }
      return _ReleasedReportContents(
        card: card,
        schoolName: widget.school.displayName,
        page: page,
        refresh: first,
        initialReading: widget.child == null ? _ownReading : null,
        rememberReading: widget.child == null
            ? (kind) => _ownReading = kind
            : null,
      );
    },
  );
}

class _ReleasedReportContents extends StatefulWidget {
  const _ReleasedReportContents({
    required this.card,
    required this.schoolName,
    required this.page,
    required this.refresh,
    this.initialReading,
    this.rememberReading,
  });

  final ReleasedReportCard card;
  final String schoolName;
  final int page;
  final VoidCallback refresh;
  final ReleasedReportSectionKind? initialReading;
  final ValueChanged<ReleasedReportSectionKind?>? rememberReading;

  @override
  State<_ReleasedReportContents> createState() =>
      _ReleasedReportContentsState();
}

class _ReleasedReportContentsState extends State<_ReleasedReportContents> {
  late ReleasedReportSectionKind? _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialReading;
  }

  @override
  void didUpdateWidget(covariant _ReleasedReportContents oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.card, widget.card)) {
      _selected = widget.initialReading;
    }
  }

  Widget _readingChoices(List<ReleasedReportSection> sections) {
    Widget choice(ReleasedReportSectionKind? kind, String label) => ChoiceChip(
      label: Text(label),
      selected: _selected == kind,
      onSelected: (selected) {
        if (!selected) return;
        setState(() => _selected = kind);
        widget.rememberReading?.call(kind);
      },
    );

    final selected = _selected;
    final missing =
        selected != null &&
        !sections.any((section) => section.kind == selected);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              missing
                  ? 'That section is not present in this report. Choose what to read.'
                  : switch (selected) {
                      final section? => 'Reading: ${section.readingLabel}',
                      null => 'Choose what to read',
                    },
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              choice(null, 'Full report'),
              for (final section in sections)
                choice(section.kind, '${section.kind.readingLabel} only'),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final visibleSections = releasedReportSectionsForReading(
      card.sections,
      _selected,
      (section) => section.kind,
    );
    final rows = <Widget>[
      _Heading(card.templateLabel, '${card.termLabel} · ${card.studentName}'),
      Text(
        '${widget.schoolName} · ${card.classLabel} · Section ${card.section}\n'
        'Released version: ${card.version}',
      ),
      _WorkspacePageStart(
        page: widget.page,
        first: widget.refresh,
        label: 'Refresh report card',
      ),
      if (card.sections.length > 1 || _selected != null)
        _readingChoices(card.sections),
      for (final section in visibleSections) ...[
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
  }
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
