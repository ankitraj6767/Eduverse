part of 'workspace_screen.dart';

class _CurriculumObjectivesView extends StatefulWidget {
  const _CurriculumObjectivesView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_CurriculumObjectivesView> createState() =>
      _CurriculumObjectivesViewState();
}

class _CurriculumObjectivesViewState extends State<_CurriculumObjectivesView> {
  CurriculumYear? _year;
  CurriculumClass? _course;
  CurriculumTerm? _term;
  CurriculumSubject? _subject;
  CurriculumSelection? _selection;
  bool _draft = false;

  bool _back() {
    if (_selection != null) {
      setState(() {
        _selection = null;
        _draft = false;
      });
    } else if (_subject != null) {
      setState(() => _subject = null);
    } else if (_term != null) {
      setState(() => _term = null);
    } else if (_course != null) {
      setState(() => _course = null);
    } else if (_year != null) {
      setState(() => _year = null);
    } else {
      return false;
    }
    return true;
  }

  String _classLabel(CurriculumClass course) => course.section.trim().isEmpty
      ? course.label
      : '${course.label} · Section ${course.section}';

  static const _notice =
      'Planning objectives only. This selection does not confirm subject allocation, delivery, attendance, or learner progress.';

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final directory = runtime.directory;
    if (_selection case final selection?) {
      if (_draft) return _draftReview(selection);
      return _published(selection);
    }
    final year = _year;
    final course = _course;
    final term = _term;
    final subject = _subject;
    if (course != null && term != null && subject != null) {
      final selected = CurriculumSelection.review(course, term, subject);
      return _List(
        count: school.canReviewCurriculumDraft ? 6 : 5,
        item: (_, index) => switch (index) {
          0 => _Heading('Review curriculum selection', school.displayName),
          1 => _contextCard(course, term, subject),
          2 => const Text(_notice),
          3 => FilledButton(
            onPressed: selected == null
                ? null
                : () => setState(() => _selection = selected),
            child: const Text('View published objectives'),
          ),
          4 when school.canReviewCurriculumDraft => OutlinedButton(
            onPressed: selected == null
                ? null
                : () => setState(() {
                    _draft = true;
                    _selection = selected;
                  }),
            child: const Text('Review exact staff draft'),
          ),
          _ => OutlinedButton(
            onPressed: _back,
            child: const Text('Change subject'),
          ),
        },
      );
    }
    if (course != null && term != null) {
      return _AcademicBrowse<CurriculumSubject>(
        title: 'Choose configured subject',
        subtitle: '${course.year.label} · ${term.label}',
        empty: 'No subjects are configured for this academic year.',
        load: (cancel) =>
            directory.curriculumSubjects(school, course, term, cancel: cancel),
        signOut: runtime.session.signOut,
        row: (_, item) =>
            _pick(item.label, item.code, () => setState(() => _subject = item)),
      );
    }
    if (course != null) {
      return _AcademicBrowse<CurriculumTerm>(
        title: 'Choose academic term',
        subtitle: '${course.year.label} · ${_classLabel(course)}',
        empty: 'No terms are configured for this academic year.',
        load: (cancel) =>
            directory.curriculumTerms(school, course, cancel: cancel),
        signOut: runtime.session.signOut,
        row: (context, item) => _pick(
          item.label,
          _labelDateRange(context, item.startsOn, item.endsOn),
          () => setState(() => _term = item),
        ),
      );
    }
    if (year != null) {
      return _AcademicBrowse<CurriculumClass>(
        title: 'Choose configured class',
        subtitle: '${school.displayName} · ${year.label}',
        empty: 'No classes are configured for this academic year.',
        load: (cancel) =>
            directory.curriculumClasses(school, year, cancel: cancel),
        signOut: runtime.session.signOut,
        row: (_, item) => _pick(
          _classLabel(item),
          null,
          () => setState(() => _course = item),
        ),
      );
    }
    return _AcademicBrowse<CurriculumYear>(
      title: 'Choose academic year',
      subtitle: '${school.displayName} · Published curriculum objectives',
      empty: 'No academic years are configured for this school.',
      load: (cancel) => directory.curriculumYears(school, cancel: cancel),
      signOut: runtime.session.signOut,
      row: (context, item) => _pick(
        item.label,
        _labelDateRange(context, item.startsOn, item.endsOn),
        () => setState(() => _year = item),
      ),
    );
  }

  Widget _pick(String label, String? subtitle, VoidCallback open) => Card(
    child: ListTile(
      title: Text(label),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: open,
    ),
  );

  Widget _contextCard(
    CurriculumClass course,
    CurriculumTerm term,
    CurriculumSubject subject,
  ) => Card(
    child: ListTile(
      title: Text('${subject.label} · ${subject.code}'),
      subtitle: Text(
        '${course.year.label} · ${term.label}\n${_classLabel(course)}',
      ),
    ),
  );

  Widget _published(
    CurriculumSelection selection,
  ) => _WorkspacePager<({PublishedCurriculumObjectives? snapshot}), Never>(
    load: (_, cancel) async => (
      snapshot: await widget.runtime.directory.publishedCurriculumObjectives(
        widget.school,
        selection,
        cancel: cancel,
      ),
    ),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Published curriculum objectives could not be verified',
    content: (result, page, first, _) {
      final texts = result.snapshot?.text ?? const <String>[];
      return _List(
        count: texts.isEmpty ? 5 : 4 + texts.length,
        item: (_, index) {
          if (index == 0) {
            return _Heading(
              'Published curriculum objectives',
              widget.school.displayName,
            );
          }
          if (index == 1) {
            return _contextCard(
              selection.course,
              selection.term,
              selection.subject,
            );
          }
          if (index == 2) return const Text(_notice);
          if (index == 3) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh published objectives',
            );
          }
          if (texts.isEmpty) {
            return const Text(
              'No published objectives are available for this exact selection.',
            );
          }
          final number = index - 3;
          return Card(
            child: ListTile(title: Text('$number. ${texts[index - 4]}')),
          );
        },
      );
    },
  );

  Widget _draftReview(CurriculumSelection selection) =>
      _WorkspacePager<CurriculumDraftReview, Never>(
        load: (_, cancel) => widget.runtime.directory.reviewCurriculumDraft(
          widget.school,
          selection,
          cancel: cancel,
        ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'A staff draft could not be verified',
        content: (draft, page, first, _) => _List(
          count: 4 + draft.objectives.length,
          item: (_, index) => switch (index) {
            0 => _Heading('Staff curriculum draft', widget.school.displayName),
            1 => _contextCard(
              selection.course,
              selection.term,
              selection.subject,
            ),
            2 => Text(
              draft.matchesPublished
                  ? 'This draft matches the currently published snapshot.'
                  : 'This draft is not the currently published snapshot.',
            ),
            3 => _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh staff draft',
            ),
            _ => Card(
              child: ListTile(
                title: Text('${index - 3}. ${draft.objectives[index - 4]}'),
              ),
            ),
          },
        ),
      );
}
