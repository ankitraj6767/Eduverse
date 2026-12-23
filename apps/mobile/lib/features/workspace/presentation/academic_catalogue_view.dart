part of 'workspace_screen.dart';

enum _AcademicCatalogueArea { terms, subjects, configurationComparison }

class _AcademicCatalogueView extends StatelessWidget {
  const _AcademicCatalogueView({
    required this.school,
    required this.year,
    required this.runtime,
    required this.area,
    this.reviewManualTerm,
    this.reviewManualSubject,
    super.key,
  });

  final SchoolMembership school;
  final AcademicYear year;
  final WorkspaceRuntime runtime;
  final _AcademicCatalogueArea area;
  final VoidCallback? reviewManualTerm;
  final VoidCallback? reviewManualSubject;

  @override
  Widget build(BuildContext context) => switch (area) {
    _AcademicCatalogueArea.configurationComparison =>
      _AcademicConfigurationComparisonView(
        school: school, source: year, runtime: runtime,
      ),
    _AcademicCatalogueArea.terms => _AcademicBrowse<AcademicCatalogueTerm>(
      title: 'Academic terms',
      subtitle: '${year.label} · Read only · School dates',
      empty: 'No academic terms were found for this academic year.',
      refreshLabel: 'Refresh academic terms',
      headerAction: reviewManualTerm == null ? null : Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton(
          onPressed: reviewManualTerm,
          child: const Text('Review creation of a new academic term'),
        ),
      ),
      load: (cancel) => runtime.directory.academicCatalogueTerms(
        school,
        year,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      row: (context, term) {
        final labels = MaterialLocalizations.of(context);
        return Card(
          child: ListTile(
            title: Text(term.label),
            subtitle: Text(
              '${labels.formatFullDate(term.startsOn)} to '
              '${labels.formatFullDate(term.endsOn)}',
            ),
          ),
        );
      },
    ),
    _AcademicCatalogueArea.subjects =>
      _AcademicBrowse<AcademicCatalogueSubject>(
        title: 'Academic subjects',
        subtitle: '${year.label} · Read only · Not class assignments',
        empty: 'No academic subjects were found for this academic year.',
        refreshLabel: 'Refresh academic subjects',
        headerAction: reviewManualSubject == null ? null : Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            onPressed: reviewManualSubject,
            child: const Text('Review creation of a new academic subject'),
          ),
        ),
        load: (cancel) => runtime.directory.academicCatalogueSubjects(
          school,
          year,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        row: (_, subject) => Card(
          child: ListTile(
            title: Text(subject.label),
            subtitle: Text('Code: ${subject.code}'),
          ),
        ),
      ),
  };
}
