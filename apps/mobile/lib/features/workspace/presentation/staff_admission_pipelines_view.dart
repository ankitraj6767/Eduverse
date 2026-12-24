part of 'workspace_screen.dart';

class _StaffAdmissionPipelinesView extends StatefulWidget {
  const _StaffAdmissionPipelinesView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffAdmissionPipelinesView> createState() =>
      _StaffAdmissionPipelinesViewState();
}

class _StaffAdmissionPipelinesViewState
    extends State<_StaffAdmissionPipelinesView> {
  StaffAdmissionPipelineLink? _selection;
  bool _showFormPublication = false;
  bool _showIntake = false;
  String? _summaryLabel;
  StaffAdmissionPipelineLink? _copySelection;

  @override
  void didUpdateWidget(covariant _StaffAdmissionPipelinesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if(!identical(oldWidget.school,widget.school)||!identical(oldWidget.runtime,widget.runtime)||
        !widget.school.permissions.contains('admissions.configure')){
      _copySelection=null;
    }
    if (_summaryLabel != null && (!identical(oldWidget.school,widget.school) ||
        !identical(oldWidget.runtime,widget.runtime) || !widget.school.canReadAdmissions)) {
      _summaryLabel = null;
      _selection = null;
    }
  }

  Widget _forms(SchoolMembership school, WorkspaceRuntime runtime) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
          child: TextButton(
            onPressed: () => setState(() => _showFormPublication = false),
            child: const Text('Back to admissions pipelines'),
          ),
        ),
        Expanded(
          child: _WorkspacePager<List<StaffAdmissionFormPublication>, Never>(
            load: (_, cancel) => runtime.directory.staffAdmissionFormPublication(
              school,
              cancel: cancel,
            ),
            signOut: runtime.session.signOut,
            errorTitle: 'Admission form publication states could not be loaded',
            content: (rows, page, first, _) => _List(
              count: rows.isEmpty ? 3 : rows.length + 2,
              item: (_, index) {
                if (index == 0) {
                  return const _Heading(
                    'Admission form publication',
                    'Up to 100 configured forms. Read only. '
                        'No applications or question text.',
                  );
                }
                if (index == 1) {
                  return _WorkspacePageStart(
                    page: page,
                    first: first,
                    label: 'Refresh form publication states',
                  );
                }
                if (rows.isEmpty) {
                  return const Text('No admission forms were found.');
                }
                final row = rows[index - 2];
                return Card(
                  child: ListTile(
                    title: Text(row.title),
                    subtitle: Text(
                      '${row.key} · ${row.enabled ? 'Published' : 'Unpublished'}'
                      ' · ${row.questionCount} configured '
                      '${row.questionCount == 1 ? 'question' : 'questions'}',
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final selection = _selection;
    final canInspectForms =
        school.permissions.contains('admissions.configure') &&
        runtime.session.phase == SessionPhase.signedIn &&
        !runtime.session.protectedReadsSuspended;
    if (_showFormPublication && canInspectForms) return _forms(school, runtime);
    final copying=_copySelection;
    if(copying!=null&&identical(copying,selection)&&
        runtime.directory.canReviewKnownAdmissionPipelineCopy(school,copying)){
      return _KnownAdmissionPipelineCopyReviewView(
        key:ValueKey(('pipeline-copy-review',school,runtime,copying,runtime.session.generation,runtime.session.protectedReadEpoch)),
        school:school,runtime:runtime,link:copying,onBack:()=>setState(()=>_copySelection=null));
    }
    if (_summaryLabel case final label?) {
      if (selection != null && school.canReadAdmissions) {
        return _RecordedAdmissionStageSummaryView(school:school,runtime:runtime,pipeline:selection,
          label:label,onBack:()=>setState(()=>_summaryLabel=null));
      }
    }
    if (_showIntake && selection != null && school.canReviewStaffAdmissionIntake) {
      return _StaffIntakePane(school: school, runtime: runtime, selection: selection,
          close: () => setState(() => _showIntake = false));
    }
    if (selection == null) {
      return _WorkspacePager<List<StaffAdmissionPipelineSummary>, Never>(
        load: (_, cancel) =>
            runtime.directory.staffAdmissionPipelines(school, cancel: cancel),
        signOut: runtime.session.signOut,
        errorTitle: 'Admissions pipelines could not be loaded',
        content: (items, page, first, _) => _List(
          count: (items.isEmpty ? 3 : items.length + 2) +
              (canInspectForms ? 1 : 0),
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Admissions pipelines',
                '${school.displayName} · Read only\nConfigured workflows, not applicant records.',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh pipelines',
              );
            }
            if (index == 2 && canInspectForms) {
              return Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  onPressed: () => setState(() => _showFormPublication = true),
                  child: const Text('Review form publication'),
                ),
              );
            }
            if (items.isEmpty) {
              return const Text('No admissions pipelines were found.');
            }
            final row = items[index - (canInspectForms ? 3 : 2)];
            return Card(
              child: ListTile(
                title: Text(row.label),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() { _selection = row.link; _summaryLabel = null; _copySelection=null; }),
              ),
            );
          },
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
          child: TextButton(
            onPressed: () => setState(() { _selection = null; _showIntake = false; _summaryLabel = null; _copySelection=null; }),
            child: const Text('Back to admissions pipelines'),
          ),
        ),
        Expanded(
          child: _WorkspacePager<StaffAdmissionPipeline, Never>(
            load: (_, cancel) => runtime.directory.staffAdmissionPipeline(
              school,
              selection,
              cancel: cancel,
            ),
            signOut: runtime.session.signOut,
            errorTitle: 'Admissions pipeline could not be loaded',
            content: (pipeline, page, first, _) => _List(
              count: pipeline.stages.length + 3 + (school.canReviewStaffAdmissionIntake ? 1 : 0),
              item: (context, index) {
                if (index == 0) {
                  return _Heading(
                    pipeline.label,
                    '${school.displayName} · Workflow definition · Read only',
                  );
                }
                if (index == 1) {
                  return _WorkspacePageStart(
                    page: page,
                    first: first,
                    label: 'Refresh pipeline',
                  );
                }
                if (index == 2) {
                  return Column(crossAxisAlignment:CrossAxisAlignment.start,spacing:8,children:[
                    const _Heading(
                      'Stages',
                      'Configured order and next stages. This does not show '
                          'applicant activity or let you move a case.',
                    ),
                    if(school.canReadAdmissions)
                      OutlinedButton(onPressed:()=>setState(()=>_summaryLabel=pipeline.label),
                        child:const Text('Recorded admission stage summary')),
                    if(runtime.directory.canReviewKnownAdmissionPipelineCopy(school,selection))
                      OutlinedButton(onPressed:()=>setState(()=>_copySelection=selection),
                        child:const Text('Review independent pipeline copy')),
                  ]);
                }
                if (index == pipeline.stages.length + 3) {
                  return OutlinedButton(onPressed: () => setState(() => _showIntake = true),
                      child: const Text('Open reviewed staff admission intake'));
                }
                final stage = pipeline.stages[index - 3];
                final destinations = pipeline.configuredNextStages(stage);
                final theme = Theme.of(context);
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 6,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            pipeline.stageLabel(stage),
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        Text(
                          [
                            if (stage.entry) 'Starting stage',
                            'Outcome: ${stage.outcome.label}',
                          ].join(' · '),
                        ),
                        if (destinations.isEmpty)
                          const Text('No next stage in this workflow.')
                        else ...[
                          Text(
                            'Configured next stages',
                            style: theme.textTheme.labelLarge,
                          ),
                          for (final destination in destinations)
                            Text('To ${pipeline.stageLabel(destination)}'),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _StaffIntakePane extends StatefulWidget {
  const _StaffIntakePane({required this.school, required this.runtime, required this.selection, required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StaffAdmissionPipelineLink selection;
  final VoidCallback close;
  @override
  State<_StaffIntakePane> createState() => _StaffIntakePaneState();
}
class _StaffIntakePaneState extends State<_StaffIntakePane> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _selection = widget.selection;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  final _reference = TextEditingController(), _name = TextEditingController(), _operation = TextEditingController();
  StaffIntakeScope? _scope;
  ReviewedStaffIntake? _review;
  StaffIntakeOutcome? _outcome;
  String? _attempt;
  CancelToken? _pending;
  bool _unavailable = false;
  bool get _current => mounted && identical(_school, widget.school) && identical(_runtime, widget.runtime) &&
      identical(_selection, widget.selection) && _school.canReviewStaffAdmissionIntake &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      _session.generation == _generation && _session.protectedReadEpoch == _epoch;
  @override
  void initState() {
    super.initState();
    _session.addListener(_privacy);
    unawaited(_open());
  }
  void _clear() {
    _pending?.cancel();
    _pending = null;
    _scope = null;
    _review?.forget();
    _review = null;
    _reference.clear();
    _name.clear();
    _operation.clear();
    _attempt = null;
    _outcome = null;
    _unavailable = false;
  }
  void _privacy() {
    if (mounted && !_current) setState(_clear);
  }
  @override
  void didUpdateWidget(covariant _StaffIntakePane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _clear();
  }
  @override
  void dispose() {
    _session.removeListener(_privacy);
    _clear();
    _reference.dispose();
    _name.dispose();
    _operation.dispose();
    super.dispose();
  }
  Future<void> _open() async {
    if (!_current || _pending != null) return;
    final request = CancelToken();
    setState(() => _pending = request);
    StaffIntakeScope? scope;
    try {
      scope = await _runtime.directory.openStaffIntake(_school, _selection, cancel: request);
    } catch (_) {
      // Do not render private input unless the exact native availability was proved.
    }
    if (!_current || !identical(_pending, request)) return;
    setState(() { _pending = null; _scope = scope; _unavailable = scope == null; });
  }
  Future<void> _prepare() async {
    final scope = _scope;
    if (!_current || _pending != null || scope == null || _review != null || _attempt != null) return;
    final request = CancelToken(), reference = _reference.text, name = _name.text;
    setState(() { _pending = request; _unavailable = false; _reference.clear(); _name.clear(); });
    ReviewedStaffIntake? review;
    try {
      review = await _runtime.directory.reviewStaffIntake(_school, scope, reference, name, cancel: request);
    } catch (_) {
      // No applicant text is retained on an unavailable review.
    }
    if (!_current || !identical(_pending, request)) {
      review?.forget();
      return;
    }
    setState(() { _pending = null; _review = review; _unavailable = review == null; });
  }
  Future<void> _confirm() async {
    final review = _review;
    if (!_current || _pending != null || review == null || _attempt != null) return;
    final request = CancelToken();
    setState(() { _pending = request; _attempt = review.operationId; });
    final outcome = await _runtime.directory.confirmStaffIntake(_school, review, cancel: request);
    if (!_current || !identical(_pending, request)) return;
    setState(() { _pending = null; review.forget(); _review = null; _outcome = outcome; });
  }
  Future<void> _check() async {
    final scope = _scope;
    if (!_current || _pending != null || scope == null || _review != null) return;
    final operation = _attempt ?? _operation.text;
    if (!isStaffIntakeOperation(operation)) {
      setState(() { _operation.clear(); _reference.clear(); _name.clear(); _unavailable = true; });
      return;
    }
    final request = CancelToken();
    setState(() { _pending = request; _operation.clear(); _reference.clear(); _name.clear(); _attempt = operation; });
    final outcome = await _runtime.directory.checkStaffIntakeReceipt(_school, scope, operation, cancel: request);
    if (!_current || !identical(_pending, request)) return;
    setState(() { _pending = null; _outcome = outcome; });
  }
  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final scope = _scope, review = _review, attempt = _attempt, outcome = _outcome;
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Reviewed staff admission intake'),
      const Text('Create one private case at the configured entry stage. This does not submit a public form, admit or enroll a learner, issue a fee or send a notification.'),
      if (_pending != null) const LinearProgressIndicator(semanticsLabel: 'Checking exact staff intake')
      else if (scope == null)
        const Text('The exact pipeline and current intake authority could not be verified. No private input is available.')
      else ...[
        Text(scope.pipelineLabel),
        Text('Initial stage: ${scope.entryLabel}'),
        if (outcome != null) ...[
          Semantics(liveRegion: true, child: Text(switch (outcome) {
            StaffIntakeOutcome.recorded => 'The exact original admission case creation receipt was verified.',
            StaffIntakeOutcome.observed => 'The exact historical creation receipt was observed. This does not identify which request created it.',
            StaffIntakeOutcome.notSent => 'No intake creation request was sent from this review.',
            StaffIntakeOutcome.uncertain => 'Case creation could not be confirmed. Do not resend. Check only the original receipt.',
          })),
          if (attempt != null && outcome == StaffIntakeOutcome.uncertain)
            OutlinedButton(onPressed: _check, child: const Text('Check original intake receipt only')),
          if (outcome == StaffIntakeOutcome.recorded || outcome == StaffIntakeOutcome.observed)
            const Text('Recorded entry, initial revision 0. This does not establish current stage, admission decision, enrollment or delivery.'),
        ] else if (review != null) ...[
          const Text('Confirm normalized private intake details'),
          Text('Case reference: ${review.reference}'),
          Text('Applicant name: ${review.applicantName}'),
          FilledButton(onPressed: _confirm, child: const Text('Confirm one reviewed admission case')),
          OutlinedButton(onPressed: () => setState(() { review.forget(); _review = null; }), child: const Text('Cancel intake review')),
        ] else ...[
          TextField(controller: _reference, maxLength: 40, autocorrect: false, enableSuggestions: false,
              decoration: const InputDecoration(labelText: 'Exact case reference')),
          TextField(controller: _name, maxLength: 160, autocorrect: false, enableSuggestions: false,
              decoration: const InputDecoration(labelText: 'Applicant display name')),
          FilledButton(onPressed: _prepare, child: const Text('Review normalized intake details')),
          if (_unavailable) const Text('The exact intake review could not be verified. No creation request was sent.'),
          const Text('Alternatively, check an already known opaque operation without creating a case.'),
          TextField(controller: _operation, maxLength: 36, autocorrect: false, enableSuggestions: false,
              decoration: const InputDecoration(labelText: 'Known intake operation ID')),
          OutlinedButton(onPressed: _check, child: const Text('Check original intake receipt only')),
        ],
        if (attempt != null) Text('Opaque operation ID: $attempt')
        else if (review != null) Text('Opaque operation ID: ${review.operationId}'),
      ],
      OutlinedButton(onPressed: widget.close, child: const Text('Back to admissions pipeline')),
    ]);
  }
}
