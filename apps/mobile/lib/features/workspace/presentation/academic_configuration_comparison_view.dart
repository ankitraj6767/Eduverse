part of 'workspace_screen.dart';

class _AcademicConfigurationComparisonView extends StatefulWidget {
  const _AcademicConfigurationComparisonView({
    required this.school, required this.source, required this.runtime,
  });
  final SchoolMembership school;
  final AcademicYear source;
  final WorkspaceRuntime runtime;

  @override
  State<_AcademicConfigurationComparisonView> createState() =>
      _AcademicConfigurationComparisonViewState();
}

class _AcademicConfigurationComparisonViewState
    extends State<_AcademicConfigurationComparisonView> {
  late final _school = widget.school;
  late final _source = widget.source;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  CancelToken? _request;
  List<AcademicYear>? _targets;
  AcademicConfigurationComparison? _result;
  bool _failed = false;
  bool _showReviewedSubject = false;
  bool _showReviewedClass = false;
  bool _showReviewedTerm = false;

  bool get _current =>
      mounted && identical(widget.school, _school) &&
      identical(widget.source, _source) &&
      identical(widget.runtime, _runtime) &&
      _school.canCompareAcademicConfiguration &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_scopeChanged);
  }

  @override
  void didUpdateWidget(covariant _AcademicConfigurationComparisonView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _clear();
  }

  @override
  void dispose() {
    _session.removeListener(_scopeChanged);
    _request?.cancel();
    super.dispose();
  }

  void _clear() {
    _request?.cancel();
    _request = null;
    _targets = null;
    _result = null;
    _failed = false;
    _showReviewedSubject = false;
    _showReviewedClass = false;
    _showReviewedTerm = false;
  }

  void _scopeChanged() {
    if (mounted && !_current) setState(_clear);
  }

  Future<void> _load([AcademicYear? target]) async {
    if (!_current || _request != null) return;
    if (target != null && !(_targets?.contains(target) ?? false)) return;
    final request = CancelToken();
    setState(() {
      _targets = null;
      _result = null;
      _failed = false;
      _showReviewedSubject = false;
      _showReviewedClass = false;
      _showReviewedTerm = false;
      _request = request;
    });
    List<AcademicYear>? targets;
    AcademicConfigurationComparison? result;
    try {
      if (target == null) {
        targets = await _runtime.directory.academicConfigurationTargets(
          _school, _source, cancel: request,
        );
      } else {
        result = await _runtime.directory.compareAcademicConfiguration(
          _school, _source, target, cancel: request,
        );
      }
    } catch (_) {
      // No partial or earlier comparison is rendered after a failed read.
    }
    if (!_current || !identical(_request, request) || request.isCancelled) {
      return;
    }
    setState(() {
      _request = null;
      _targets = targets;
      _result = result;
      _failed = targets == null && result == null;
    });
  }

  String _window(DateTime? start, DateTime? end) =>
      start == null || end == null
      ? 'Not configured'
      : '${MaterialLocalizations.of(context).formatMediumDate(start)} to '
        '${MaterialLocalizations.of(context).formatMediumDate(end)}';

  Widget _record(String label, String detail, AcademicConfigurationStatus status) =>
      Card(child: ListTile(title: Text(label), subtitle: Text('$detail\n${status.label}')));

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final result = _result;
    final targets = _targets;
    if (result != null && _showReviewedSubject && _school.canCopyReviewedSubjectCatalogue &&
        _runtime.directory.reviewedSubjectCatalogueAvailable) {
      return _ReviewedSubjectCatalogueView(school: _school, source: result.source,
        target: result.target, runtime: _runtime,
        onBack: () => setState(() => _showReviewedSubject = false));
    }
    if (result != null && _showReviewedClass && _school.canCopyReviewedClassCatalogue &&
        _runtime.directory.reviewedClassCatalogueAvailable) {
      return _ReviewedClassCatalogueView(school: _school, source: result.source,
        target: result.target, runtime: _runtime,
        onBack: () => setState(() => _showReviewedClass = false));
    }
    if (result != null && _showReviewedTerm && _school.canPlanReviewedTermCatalogue &&
        _runtime.directory.reviewedTermPlanAvailable) {
      return _ReviewedTermPlanView(school: _school, source: result.source,
        target: result.target, runtime: _runtime,
        onBack: () => setState(() => _showReviewedTerm = false));
    }
    if (result == null) {
      return _List(
        count: 2 + (targets?.length ?? 0),
        item: (_, index) {
          if (index == 0) {
            return _Heading('Compare academic year configuration', 'Source: ${_source.label}');
          }
          if (index == 1) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                const Text('Choose a distinct target year in this school. '
                    'This reads existing configuration only, not a copy or rollover action.'),
                if (_failed)
                  Semantics(liveRegion: true, child: const Text(
                    'A complete current comparison or year selection could not be verified. '
                    'No partial configuration is shown.',
                  )),
                if (_request != null)
                  const LinearProgressIndicator(semanticsLabel: 'Checking academic configuration')
                else if (targets == null)
                  FilledButton(onPressed: () => _load(), child: const Text('Choose target academic year'))
                else if (targets.isEmpty)
                  const Text('No other academic year is available in the bounded catalogue.'),
              ],
            );
          }
          final target = targets![index - 2];
          return Card(child: ListTile(
            title: Text('Compare with ${target.label}'),
            subtitle: Text(_window(target.startsOn, target.endsOn)),
            onTap: () => _load(target),
          ));
        },
      );
    }

    final classes = result.classes, subjects = result.subjects, terms = result.terms;
    final subjectHeading = 3 + classes.length;
    final termHeading = subjectHeading + 1 + subjects.length;
    return _List(
      count: termHeading + 1 + terms.length,
      item: (_, index) {
        if (index == 0) return _Heading('Exact year configuration comparison', _school.displayName);
        if (index == 1) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Text('Source: ${result.source.label} · ${_window(result.source.startsOn, result.source.endsOn)}'),
              Text('Target: ${result.target.label} · ${_window(result.target.startsOn, result.target.endsOn)}'),
              const Text('Read-only stored configuration. Differences are not necessarily errors. '
                  'Nothing is copied, date-shifted, approved or reserved. '
                  'This does not establish enrollment or rollover eligibility.'),
              OutlinedButton(onPressed: () => _load(), child: const Text('Choose another target year')),
              if (_school.canCopyReviewedSubjectCatalogue && _runtime.directory.reviewedSubjectCatalogueAvailable)
                OutlinedButton(onPressed: () => setState(() => _showReviewedSubject = true),
                  child: const Text('Review subject catalogue generation or recorded receipt')),
              if (_school.canCopyReviewedClassCatalogue && _runtime.directory.reviewedClassCatalogueAvailable)
                OutlinedButton(onPressed: () => setState(() => _showReviewedClass = true),
                  child: const Text('Review class catalogue generation or recorded receipt')),
              if (_school.canPlanReviewedTermCatalogue && _runtime.directory.reviewedTermPlanAvailable)
                OutlinedButton(onPressed: () => setState(() => _showReviewedTerm = true),
                  child: const Text('Review explicit term plan or recorded receipt')),
            ],
          );
        }
        if (index == 2) return Text(classes.isEmpty ? 'Classes and sections: none configured' : 'Classes and sections');
        if (index < subjectHeading) {
          final row = classes[index - 3];
          return _record(row.label, 'Section: ${row.section}', row.status);
        }
        if (index == subjectHeading) return Text(subjects.isEmpty ? 'Subjects: none configured' : 'Subjects by exact code');
        if (index < termHeading) {
          final row = subjects[index - subjectHeading - 1];
          return _record(row.code,
              'Source: ${row.sourceLabel ?? 'Not configured'}\n'
              'Target: ${row.targetLabel ?? 'Not configured'}', row.status);
        }
        if (index == termHeading) return Text(terms.isEmpty ? 'Terms: none configured' : 'Terms by exact label');
        final row = terms[index - termHeading - 1];
        return _record(row.label,
            'Source: ${_window(row.sourceStartsOn, row.sourceEndsOn)}\n'
            'Target: ${_window(row.targetStartsOn, row.targetEndsOn)}', row.status);
      },
    );
  }
}
