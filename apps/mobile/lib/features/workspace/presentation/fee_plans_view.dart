part of 'workspace_screen.dart';

class _FeePlansWithReceiptSummary extends StatefulWidget {
  const _FeePlansWithReceiptSummary({
    required super.key, required this.school, required this.runtime, required this.select,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ValueChanged<FeePlanLink> select;
  @override
  State<_FeePlansWithReceiptSummary> createState() => _FeePlansWithReceiptSummaryState();
}

class _FeePlansWithReceiptSummaryState extends State<_FeePlansWithReceiptSummary> {
  bool _showSummary = false;

  @override
  void didUpdateWidget(covariant _FeePlansWithReceiptSummary oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.school,widget.school) ||
        !identical(oldWidget.runtime,widget.runtime) || !widget.school.permissions.contains('fees.read')) {
      _showSummary = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school, runtime = widget.runtime;
    if (_showSummary && school.permissions.contains('fees.read')) {
      return _RecordedFeeReceiptSummaryView(school:school,runtime:runtime,
        onBack:()=>setState(()=>_showSummary=false));
    }
    return _FeePlansView(
      key:ValueKey(('fee-plans',school.id)),
      school:school,runtime:runtime,select:widget.select,
      openSummary:school.permissions.contains('fees.read')
        ?()=>setState(()=>_showSummary=true):null);
  }
}

class _FeePlansView extends StatelessWidget {
  const _FeePlansView({
    required this.school,
    required this.runtime,
    required this.select,
    required this.openSummary,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ValueChanged<FeePlanLink> select;
  final VoidCallback? openSummary;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<FeePlansPage, FeePlanCursor>(
        load: (after, cancel) =>
            runtime.directory.feePlans(school, after: after, cancel: cancel),
        signOut: runtime.session.signOut,
        errorTitle: 'Fee plans could not be loaded',
        content: (data, page, first, next) => _List(
          count: data.plans.length + 3,
          item: (_, index) {
            if (index == 0) {
              if (openSummary == null) {
                return _Heading('Fee plans', '${school.displayName} · Read only');
              }
              return Column(crossAxisAlignment:CrossAxisAlignment.start,spacing:8,children:[
                _Heading('Fee plans', '${school.displayName} · Read only'),
                if(openSummary!=null)
                  OutlinedButton(onPressed:openSummary,child:const Text('Recorded offline receipt summary')),
              ]);
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh fee plans',
              );
            }
            if (index < data.plans.length + 2) {
              final plan = data.plans[index - 2];
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.receipt_long_outlined),
                  title: Text(plan.label),
                  subtitle: Text('${plan.status}\n${plan.academicScope}'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => select(plan.link),
                ),
              );
            }
            return _WorkspacePageEnd(
              page: page,
              empty: data.plans.isEmpty
                  ? (page == 1
                        ? 'No fee plans are listed.'
                        : 'No more fee plans are listed.')
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          },
        ),
      );
}

class _FeePlanDetailView extends StatefulWidget {
  const _FeePlanDetailView({
    required this.school,
    required this.selection,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final FeePlanLink selection;
  final WorkspaceRuntime runtime;

  @override
  State<_FeePlanDetailView> createState() => _FeePlanDetailViewState();
}

class _FeePlanDetailViewState extends State<_FeePlanDetailView> {
  FeePlanDetails? _reviewed;
  int _refresh = 0;
  SchoolMembership get school => widget.school;
  FeePlanLink get selection => widget.selection;
  WorkspaceRuntime get runtime => widget.runtime;
  @override
  void initState() {
    super.initState();
    runtime.session.addListener(_privacyChanged);
  }
  void _privacyChanged() {
    if (_reviewed != null && (runtime.session.phase != SessionPhase.signedIn || runtime.session.protectedReadsSuspended)) {
      setState(() { _reviewed = null; _refresh++; });
    }
  }
  @override
  void didUpdateWidget(covariant _FeePlanDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.runtime, runtime)) {
      oldWidget.runtime.session.removeListener(_privacyChanged);
      runtime.session.addListener(_privacyChanged);
    }
    if (!identical(oldWidget.runtime, runtime) || !identical(oldWidget.school, school) ||
        !identical(oldWidget.selection, selection)) {
      _reviewed = null;
      _refresh++;
    }
  }
  @override
  void dispose() {
    runtime.session.removeListener(_privacyChanged);
    _reviewed = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reviewed = _reviewed;
    if (reviewed != null) {
      return _FeePublicationPane(school: school, runtime: runtime, basis: reviewed,
        close: () => setState(() { _reviewed = null; _refresh++; }));
    }
    return _WorkspacePager<FeePlanDetails, Never>(
    key: ValueKey(_refresh),
    load: (_, cancel) =>
        runtime.directory.readFeePlan(school, selection, cancel: cancel),
    signOut: runtime.session.signOut,
    errorTitle: 'Fee plan could not be loaded',
    content: (data, page, first, _) => _List(
      count: data.lines.length + 4 + (runtime.directory.canReviewFeePublication(school, data) ? 1 : 0),
      item: (context, index) {
        if (index == 0) {
          return _Heading(data.plan.label, '${school.displayName} · Fee plan');
        }
        if (index == 1) {
          return _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh fee plan',
          );
        }
        if (index == 2) {
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                spacing: 8,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Status: ${data.plan.status}'),
                  Text(data.plan.academicScope),
                  Text('Planned total: ${data.formattedTotal}'),
                  const Text(
                    'This is a planned schedule, not a student balance or a bill.',
                  ),
                ],
              ),
            ),
          );
        }
        if (index == 3) {
          return const _Heading('Planned dues', 'Dates set by the school.');
        }
        if (index == data.lines.length + 4) {
          return OutlinedButton(onPressed: () => setState(() => _reviewed = data),
              child: const Text('Review exact fee plan publication change'));
        }
        final line = data.lines[index - 4];
        final date = MaterialLocalizations.of(
          context,
        ).formatFullDate(line.dueOn);
        return Card(
          child: ListTile(
            title: Text(line.label),
            subtitle: Text('Due: $date\n${data.formattedAmount(line)}'),
          ),
        );
      },
    ),
  );
  }
}

class _FeePublicationPane extends StatefulWidget {
  const _FeePublicationPane({required this.school, required this.runtime, required this.basis, required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final FeePlanDetails basis;
  final VoidCallback close;
  @override
  State<_FeePublicationPane> createState() => _FeePublicationPaneState();
}

class _FeePublicationPaneState extends State<_FeePublicationPane> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _basis = widget.basis;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  ReviewedFeePublication? _review;
  FeePublicationOutcome? _outcome;
  CancelToken? _pending;
  bool _unavailable = false;

  bool get _current => mounted && identical(_school, widget.school) && identical(_runtime, widget.runtime) &&
      identical(_basis, widget.basis) && _school.permissions.contains('fees.manage') &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      _session.generation == _generation && _session.protectedReadEpoch == _epoch;
  @override
  void initState() {
    super.initState();
    _session.addListener(_privacyChanged);
    unawaited(_load());
  }
  void _forget() {
    _pending?.cancel();
    _pending = null;
    _review?.forget();
    _review = null;
    _outcome = null;
    _unavailable = false;
  }
  void _privacyChanged() {
    if (mounted && !_current) setState(_forget);
  }
  @override
  void didUpdateWidget(covariant _FeePublicationPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _forget();
  }
  @override
  void dispose() {
    _session.removeListener(_privacyChanged);
    _forget();
    super.dispose();
  }
  Future<void> _load() async {
    if (!_current || _pending != null) return;
    final request = CancelToken();
    setState(() { _forget(); _pending = request; });
    ReviewedFeePublication? review;
    try {
      review = await _runtime.directory.prepareFeePublication(_school, _basis, cancel: request);
    } catch (_) {
      // Stale, unavailable or unauthorized data cannot offer a confirmation.
    }
    if (!_current || !identical(_pending, request)) {
      review?.forget();
      return;
    }
    setState(() { _pending = null; _review = review; _unavailable = review == null; });
  }
  Future<void> _confirm({bool checkOnly = false}) async {
    final review = _review;
    if (!_current || _pending != null || review == null ||
        (checkOnly ? _outcome != FeePublicationOutcome.uncertain : _outcome != null)) {
      return;
    }
    final request = CancelToken();
    setState(() => _pending = request);
    final outcome = checkOnly
      ? await _runtime.directory.checkFeePublication(_school, review, cancel: request)
      : await _runtime.directory.confirmFeePublication(_school, review, cancel: request);
    if (!_current || !identical(_pending, request)) return;
    setState(() {
      _pending = null;
      _outcome = outcome;
      if (outcome != FeePublicationOutcome.uncertain) {
        review.forget();
        _review = null;
      }
    });
  }
  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final review = _review, outcome = _outcome;
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Exact fee plan publication change'),
      const Text('Only the selected planned schedule publication status changes. No amounts, due dates, invoices, payments or student balances are changed by this action.'),
      if (_pending != null)
        const LinearProgressIndicator(semanticsLabel: 'Checking exact fee plan publication')
      else if (outcome != null) ...[
        Semantics(liveRegion: true, child: Text(switch (outcome) {
          FeePublicationOutcome.recorded => 'The exact reviewed publication change and matching read-back were verified.',
          FeePublicationOutcome.observed => 'The exact expected next plan revision was observed. This does not prove which attempt changed it.',
          FeePublicationOutcome.notSent => 'The exact plan or current authority could not be verified. No publication change was sent.',
          FeePublicationOutcome.uncertain => 'The publication change could not be confirmed. It may already be recorded. Check the exact next revision only; do not resend.',
        })),
        if (outcome == FeePublicationOutcome.uncertain)
          OutlinedButton(onPressed: () => _confirm(checkOnly: true),
              child: const Text('Check exact fee plan revision only'))
        else if (outcome != FeePublicationOutcome.notSent)
          const Text('This is evidence of the reviewed revision, not a promise of ongoing publication, billing or student access.'),
      ] else if (review != null) ...[
        Text(review.label),
        Text('Reviewed revision: ${review.revision}'),
        Text('Current reviewed status: ${review.targetPublished ? 'Draft / unpublished' : 'Published'}'),
        Text('Requested status: ${review.targetPublished ? 'Published' : 'Draft / unpublished'}'),
        Text('Unchanged planned total: ${review.formattedTotal}'),
        for (final line in _basis.lines)
          Text('${line.label} · ${_basis.formattedAmount(line)} · ${MaterialLocalizations.of(context).formatFullDate(line.dueOn)}'),
        FilledButton(onPressed: _confirm, child: const Text('Confirm exact fee plan publication change')),
      ] else if (_unavailable)
        const Text('The exact current plan and publication authority could not be verified. No publication change was sent.'),
      OutlinedButton(onPressed: widget.close, child: const Text('Back to refreshed fee plan')),
    ]);
  }
}
