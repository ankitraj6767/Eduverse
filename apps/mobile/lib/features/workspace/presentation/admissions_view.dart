part of 'workspace_screen.dart';

class _AdmissionCasesView extends StatelessWidget {
  const _AdmissionCasesView({
    required this.school,
    required this.runtime,
    required this.select,
    super.key,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ValueChanged<AdmissionCaseLink> select;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<AdmissionCasesPage, AdmissionCaseCursor>(
        load: (after, cancel) => runtime.directory.admissionCases(
          school,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Admissions cases could not be loaded',
        content: (data, page, first, next) => _List(
          count: data.cases.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Admissions cases',
                '${school.displayName} · Read only',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh cases',
              );
            }
            if (index < data.cases.length + 2) {
              final item = data.cases[index - 2];
              return Card(
                child: InkWell(
                  onTap: () => select(item.link),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.applicantName,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text('Reference: ${item.reference}'),
                        Text('Stage: ${item.stageLabel}'),
                        Text('Decision: ${item.outcome.label}'),
                      ],
                    ),
                  ),
                ),
              );
            }
            return _WorkspacePageEnd(
              page: page,
              empty: data.cases.isEmpty
                  ? 'No admissions cases were found on this page.'
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          },
        ),
      );
}

class _AdmissionDetailView extends StatefulWidget {
  const _AdmissionDetailView({
    required this.school,
    required this.selection,
    required this.runtime,
    super.key,
  });
  final SchoolMembership school;
  final AdmissionCaseLink selection;
  final WorkspaceRuntime runtime;

  @override
  State<_AdmissionDetailView> createState() => _AdmissionDetailViewState();
}

class _AdmissionDetailViewState extends State<_AdmissionDetailView> {
  AdmissionCase? _moving;
  AdmissionCase? _enrolling;

  @override
  void didUpdateWidget(covariant _AdmissionDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.school, widget.school) ||
        !identical(oldWidget.runtime, widget.runtime) ||
        !identical(oldWidget.selection, widget.selection)) {
      _enrolling = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school, selection = widget.selection, runtime = widget.runtime;
    final enrolling = _enrolling;
    if (enrolling != null) {
      return _ReviewedAdmissionEnrollmentPane(
        key: ObjectKey(enrolling), school: school, runtime: runtime,
        selected: enrolling, close: () => setState(() => _enrolling = null),
      );
    }
    final moving = _moving;
    if (moving != null) {
      return _AdmissionMovePane(key: ObjectKey(moving), school: school, runtime: runtime,
          selected: moving, close: () => setState(() => _moving = null));
    }
    return _WorkspacePager<AdmissionProgressPage, AdmissionHistoryCursor>(
      load: (after, cancel) => runtime.directory.admissionProgress(
        school,
        selection,
        after: after,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Admission case could not be loaded',
      content: (data, page, first, next) {
        final (detail, stages, history) = data;
        return _List(
          count: history.records.length + 4,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                detail.applicantName,
                'Reference: ${detail.reference}',
              );
            }
            if (index == 1) {
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Stage: ${detail.stageLabel}'),
                      Text('Decision: ${detail.outcome.label}'),
                      const SizedBox(height: 8),
                      const Text(
                        'An admission decision is not an enrollment confirmation.',
                      ),
                      if (runtime.directory.canPrepareAdmissionMove(school, detail))
                        OutlinedButton(onPressed: () => setState(() => _moving = detail),
                            child: const Text('Review configured admission stage move')),
                      if (runtime.directory.canOpenReviewedAdmissionEnrollment(school, detail))
                        OutlinedButton(
                          onPressed: () => setState(() => _enrolling = detail),
                          child: const Text('Review exact new enrollment'),
                        ),
                      if (school.canReadAdmissionDocumentStatus)
                        _AdmissionDocumentStatusCheck(
                          key: ObjectKey(detail.link),
                          school: school,
                          runtime: runtime,
                          selection: detail.link,
                        ),
                      if (school.canReadAdmissions &&
                          school.canReadStudents &&
                          detail.outcome == AdmissionOutcome.admitted)
                        _AdmissionEnrollmentCheck(
                          key: ObjectKey(detail.link),
                          school: school,
                          runtime: runtime,
                          selection: detail.link,
                        ),
                      if (school.canReadAdmissions)
                        _AdmissionSubmittedChoicesCheck(
                          key: ValueKey(('submitted-choices', detail.link)),
                          school: school,
                          runtime: runtime,
                          selected: detail,
                        ),
                    ],
                  ),
                ),
              );
            }
            if (index == 2) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _Heading(
                    'Stage history',
                    'Times shown in this device’s time zone.',
                  ),
                  _WorkspacePageStart(
                    page: page,
                    first: first,
                    label: 'Refresh case',
                  ),
                ],
              );
            }
            if (index < history.records.length + 3) {
              final record = history.records[index - 3];
              final when = record.occurredAt.toLocal();
              final locale = MaterialLocalizations.of(context);
              final date = locale.formatFullDate(when);
              final time = locale.formatTimeOfDay(TimeOfDay.fromDateTime(when));
              final previous = record.previousStage;
              final stage = stages[record.nextStage]!;
              return Card(
                child: ListTile(
                  title: Text(
                    previous == null
                        ? 'Started in $stage'
                        : 'From ${stages[previous]} to $stage',
                  ),
                  subtitle: Text('$date · $time'),
                ),
              );
            }
            return _WorkspacePageEnd(
              page: page,
              empty: history.records.isEmpty
                  ? 'No stage changes were found on this page.'
                  : null,
              onNext: history.next == null ? null : () => next(history.next!),
            );
          },
        );
      },
    );
  }
}

class _AdmissionMovePane extends StatefulWidget {
  const _AdmissionMovePane({super.key, required this.school, required this.runtime, required this.selected, required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final AdmissionCase selected;
  final VoidCallback close;
  @override
  State<_AdmissionMovePane> createState() => _AdmissionMovePaneState();
}

class _AdmissionMovePaneState extends State<_AdmissionMovePane> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  late final _selected = widget.selected;
  AdmissionMoveOptions? _options;
  ReviewedAdmissionMove? _review;
  AdmissionMoveOutcome? _outcome;
  CancelToken? _pending;
  bool _failed = false;

  bool get _current => mounted && identical(_school, widget.school) && identical(_runtime, widget.runtime) &&
      identical(_selected, widget.selected) && _school.canReviewAdmissionMove &&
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
    _options = null;
    _review?.forget();
    _review = null;
    _outcome = null;
    _failed = false;
  }
  void _privacyChanged() {
    if (mounted && !_current) setState(_forget);
  }
  @override
  void didUpdateWidget(covariant _AdmissionMovePane oldWidget) {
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
    AdmissionMoveOptions? options;
    try {
      options = await _runtime.directory.openAdmissionMove(_school, _selected, cancel: request);
    } catch (_) {
      // A stale or unavailable exact configured graph offers no action.
    }
    if (!_current || !identical(_pending, request)) return;
    setState(() { _pending = null; _options = options; _failed = options == null; });
  }
  Future<void> _prepare(StaffAdmissionStage target) async {
    final options = _options;
    if (!_current || _pending != null || options == null || _review != null) return;
    final request = CancelToken();
    setState(() => _pending = request);
    ReviewedAdmissionMove? review;
    try {
      review = await _runtime.directory.prepareAdmissionMove(_school, options, target, cancel: request);
    } catch (_) {
      // Never retain an action after scope/revision/decision authority loss.
    }
    if (!_current || !identical(_pending, request)) {
      review?.forget();
      return;
    }
    setState(() {
      _pending = null;
      _review = review;
      if (review == null) { _options = null; _failed = true; }
    });
  }
  Future<void> _confirm({bool checkOnly = false}) async {
    final review = _review;
    if (!_current || _pending != null || review == null ||
        (checkOnly ? _outcome != AdmissionMoveOutcome.uncertain : _outcome != null)) {
      return;
    }
    final request = CancelToken();
    setState(() => _pending = request);
    final outcome = checkOnly
        ? await _runtime.directory.checkAdmissionMove(_school, review, cancel: request)
        : await _runtime.directory.confirmAdmissionMove(_school, review, cancel: request);
    if (!_current || !identical(_pending, request)) return;
    setState(() {
      _pending = null;
      _options = null;
      _outcome = outcome;
      if (outcome != AdmissionMoveOutcome.uncertain) {
        review.forget();
        _review = null;
      }
    });
  }
  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final options = _options, review = _review, outcome = _outcome;
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Exact configured admission stage move'),
      const Text('Only the selected case and its configured pipeline are reviewed. '
          'A decision does not create an enrollment, issue an invoice or change fees.'),
      if (_pending != null)
        const LinearProgressIndicator(semanticsLabel: 'Checking exact admission stage')
      else if (outcome != null) ...[
        Semantics(liveRegion: true, child: Text(switch (outcome) {
          AdmissionMoveOutcome.recorded => 'The exact reviewed stage transition receipt and immutable history were verified.',
          AdmissionMoveOutcome.observed => 'The exact immutable stage transition was observed. This does not prove which attempt recorded it.',
          AdmissionMoveOutcome.notSent => 'The exact current case or required authority could not be verified. No transition was sent.',
          AdmissionMoveOutcome.uncertain => 'The transition could not be confirmed. It may already be recorded. Check the exact history only; do not resend.',
        })),
        if (outcome == AdmissionMoveOutcome.uncertain)
          OutlinedButton(onPressed: () => _confirm(checkOnly: true),
              child: const Text('Check exact recorded stage transition only'))
        else if (outcome != AdmissionMoveOutcome.notSent)
          const Text('Recorded history does not prove the current case stage, enrollment or fee status.'),
      ] else if (options != null && review != null) ...[
        Text('Case reference: ${options.reference}'),
        Text('Reviewed current stage: ${options.sourceLabel} · Revision ${options.sourceRevision}'),
        Text('Requested stage: ${options.labelFor(review.target)}'),
        Text('Configured outcome: ${review.target.outcome.label}'),
        const Text('Confirm only this exact configured transition for this case revision.'),
        FilledButton(onPressed: _confirm, child: const Text('Confirm exact admission stage move')),
        OutlinedButton(onPressed: _load, child: const Text('Cancel and recheck exact case')),
      ] else if (options != null) ...[
        Text('Reviewed current stage: ${options.sourceLabel} · Revision ${options.sourceRevision}'),
        if (options.targets.isEmpty)
          const Text('No currently authorized configured destination is available.'),
        for (final target in options.targets)
          OutlinedButton(onPressed: () => _prepare(target),
              child: Text('Review move to ${options.labelFor(target)} · ${target.outcome.label}')),
      ] else if (_failed)
        const Text('The exact current case and configured destinations could not be verified. No transition was sent.'),
      OutlinedButton(onPressed: widget.close, child: const Text('Back to refreshed admission case')),
    ]);
  }
}

class _AdmissionEnrollmentCheck extends StatefulWidget {
  const _AdmissionEnrollmentCheck({
    required this.school,
    required this.runtime,
    required this.selection,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final AdmissionCaseLink selection;

  @override
  State<_AdmissionEnrollmentCheck> createState() =>
      _AdmissionEnrollmentCheckState();
}

class _AdmissionEnrollmentCheckState extends State<_AdmissionEnrollmentCheck> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _selection = widget.selection;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;

  CancelToken? _operation;
  bool? _confirmed;
  ConfirmedAdmissionEnrollment? _enrollment;
  CancelToken? _placementsRequest;
  List<AdmissionRecordedPlacement>? _placements;
  bool _placementsUnverified = false;
  CancelToken? _detailsRequest;
  AdmissionRecordedPlacement? _detailsRow;
  PlacementProvenance? _details;

  bool get _current =>
      mounted &&
      identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) &&
      identical(widget.selection, _selection) &&
      _session.phase == SessionPhase.signedIn &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch &&
      !_session.protectedReadsSuspended;

  @override
  void initState() {
    super.initState();
    _session.addListener(_sessionChanged);
  }

  void _sessionChanged() {
    if (!_current &&
        (_operation != null ||
            _confirmed != null ||
            _placementsRequest != null ||
            _placements != null)) {
      setState(_clear);
    }
  }

  @override
  void didUpdateWidget(covariant _AdmissionEnrollmentCheck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _clear();
  }

  void _clear() {
    _operation?.cancel();
    _operation = null;
    _confirmed = null;
    _enrollment = null;
    _clearPlacements();
  }

  void _clearPlacements() {
    _placementsRequest?.cancel();
    _placementsRequest = null;
    _placements = null;
    _placementsUnverified = false;
    _clearDetails();
  }

  void _clearDetails() {
    _detailsRequest?.cancel();
    _detailsRequest = null;
    _detailsRow = null;
    _details = null;
  }

  @override
  void dispose() {
    _session.removeListener(_sessionChanged);
    _clear();
    super.dispose();
  }

  Future<void> _check() async {
    if (!_current ||
        _operation != null ||
        _placementsRequest != null ||
        _detailsRequest != null) {
      return;
    }
    final token = CancelToken();
    setState(() {
      _confirmed = null;
      _enrollment = null;
      _clearPlacements();
      _operation = token;
    });
    ConfirmedAdmissionEnrollment? receipt;
    try {
      receipt = await _runtime.directory.checkExactRecordedEnrollment(
        _school,
        _selection,
        cancel: token,
      );
    } on DirectoryFailure {
      // A denial or incomplete proof must not imply absence of enrollment.
    }
    if (!_current || !identical(_operation, token)) return;
    setState(() {
      _operation = null;
      _confirmed = receipt != null;
      _enrollment = receipt;
    });
  }

  Future<void> _checkPlacements(ConfirmedAdmissionEnrollment receipt) async {
    if (!_current ||
        !identical(_enrollment, receipt) ||
        !receipt.canReadRecordedPlacements ||
        _placementsRequest != null ||
        _detailsRequest != null ||
        _operation != null) {
      return;
    }
    final request = CancelToken();
    setState(() {
      _clearPlacements();
      _placementsRequest = request;
    });
    List<AdmissionRecordedPlacement>? rows;
    try {
      rows = await _runtime.directory.admissionRecordedPlacements(
        _school,
        receipt,
        cancel: request,
      );
    } on DirectoryFailure {
      // An unavailable or changed scope is not an empty placement history.
    }
    if (!_current ||
        !identical(_enrollment, receipt) ||
        !identical(_placementsRequest, request)) {
      return;
    }
    setState(() {
      _placementsRequest = null;
      _placements = rows;
      _placementsUnverified = rows == null;
    });
  }

  Future<void> _checkPlacementDetails(
    ConfirmedAdmissionEnrollment receipt,
    AdmissionRecordedPlacement row,
  ) async {
    if (!_current ||
        !identical(_enrollment, receipt) ||
        !receipt.canReadRecordedPlacementDetails ||
        _placements?.contains(row) != true ||
        _operation != null ||
        _placementsRequest != null ||
        _detailsRequest != null) {
      return;
    }
    final request = CancelToken();
    setState(() {
      _clearDetails();
      _detailsRow = row;
      _detailsRequest = request;
    });
    PlacementProvenance? proof;
    try {
      proof = await _runtime.directory.admissionRecordedPlacementDetails(
        _school,
        receipt,
        row,
        cancel: request,
      );
    } on DirectoryFailure {
      // No detail or current placement can be inferred from an uncertain read.
    }
    if (!_current ||
        request.isCancelled ||
        !identical(_detailsRequest, request) ||
        !identical(_enrollment, receipt) ||
        !identical(_detailsRow, row)) {
      return;
    }
    setState(() {
      _detailsRequest = null;
      _details = proof;
    });
  }

  List<Widget> _placementDetails(
    BuildContext context,
    ConfirmedAdmissionEnrollment receipt,
    AdmissionRecordedPlacement row,
  ) {
    final selected = identical(_detailsRow, row);
    final proof = selected ? _details : null;
    final pending = selected && _detailsRequest != null;
    final schoolDay = proof == null
        ? null
        : MaterialLocalizations.of(context).formatFullDate(proof.schoolToday);
    return [
      OutlinedButton(
        onPressed: _detailsRequest == null
            ? () => _checkPlacementDetails(receipt, row)
            : null,
        child: Text(
          selected
              ? 'Check placement details again for ${row.yearLabel}'
              : 'Check placement details for ${row.yearLabel}',
        ),
      ),
      if (pending)
        Semantics(
          liveRegion: true,
          child: const Text('Checking exact placement details…'),
        )
      else if (proof != null) ...[
        Text(
          'School date at lookup: $schoolDay · School zone: ${proof.timezone}',
        ),
        _PlanTextCard(
          'Placement recorded at (timestamp with offset)',
          proof.placementTimestamp,
        ),
        _PlanTextCard(
          'Outgoing promotion record',
          proof.outgoingPromotionTimestamp ??
              'No outgoing promotion record was found for this placement.',
        ),
        const Text(
          'These recorded details do not establish current enrollment, an effective enrollment date or attendance.',
        ),
      ] else if (selected)
        Semantics(
          liveRegion: true,
          child: const Text('Exact placement details could not be verified.'),
        ),
      if (selected)
        TextButton(
          onPressed: () => setState(_clearDetails),
          child: const Text('Hide placement details'),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final message = switch ((_operation != null, _confirmed)) {
      (true, _) => 'Checking recorded enrollment…',
      (false, true) => 'Recorded enrollment confirmed.',
      (false, false) => 'Recorded enrollment could not be verified.',
      _ => null,
    };
    final enrollment = _enrollment;
    final placements = _placements;
    final localizations = MaterialLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton(
          onPressed:
              _operation == null &&
                  _placementsRequest == null &&
                  _detailsRequest == null
              ? _check
              : null,
          child: const Text('Check recorded enrollment'),
        ),
        if (message != null) Semantics(liveRegion: true, child: Text(message)),
        if (enrollment != null && enrollment.canReadRecordedPlacements) ...[
          OutlinedButton(
            onPressed:
                _placementsRequest == null &&
                    _operation == null &&
                    _detailsRequest == null
                ? () => _checkPlacements(enrollment)
                : null,
            child: Text(
              _placementsUnverified
                  ? 'Try checking recorded placements again'
                  : placements == null
                  ? 'View recorded placements'
                  : 'Check recorded placements again',
            ),
          ),
          if (_placementsRequest != null)
            Semantics(
              liveRegion: true,
              child: const Text('Checking recorded placements…'),
            ),
          if (_placementsUnverified)
            Semantics(
              liveRegion: true,
              child: const Text('Recorded placements could not be verified.'),
            ),
          if (placements != null) ...[
            Text(
              'Recorded placements',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Text('These records do not identify a current class.'),
            if (placements.isEmpty)
              const Text(
                'No placement records were returned for this enrolled student.',
              ),
            if (placements.length == 100)
              const Text('Showing up to 100 recorded placements.'),
            for (final row in placements)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.yearLabel,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    Text('${row.classLabel} · ${row.section}'),
                    Text(
                      '${localizations.formatFullDate(row.startsOn)} to '
                      '${localizations.formatFullDate(row.endsOn)}',
                    ),
                    if (enrollment.canReadRecordedPlacementDetails)
                      ..._placementDetails(context, enrollment, row),
                  ],
                ),
              ),
            TextButton(
              onPressed: () => setState(_clearPlacements),
              child: const Text('Hide recorded placements'),
            ),
          ],
        ],
        if (enrollment != null &&
            _runtime.directory.canOpenAdmissionGuardianInvitation(_school, enrollment))
          _ReviewedAdmissionGuardianInvitationView(
            key: ValueKey(('guardianInvitation', enrollment)),
            school: _school,
            runtime: _runtime,
            enrollment: enrollment,
            current: () => _current && identical(_enrollment, enrollment),
          ),
        if (enrollment != null && enrollment.canCheckIssuedInvoice)
          _AdmissionInvoiceOwnershipView(
            key: ValueKey(('issuedInvoiceOwnership', enrollment)),
            school: _school,
            directory: _runtime.directory,
            enrollment: enrollment,
            current: () => _current && identical(_enrollment, enrollment),
          ),
        if (enrollment != null && enrollment.canReviewBonafideRecords)
          _AdmissionBonafideReview(
            key: ObjectKey(enrollment),
            school: _school,
            directory: _runtime.directory,
            enrollment: enrollment,
            current: () => _current && identical(_enrollment, enrollment),
          ),
      ],
    );
  }
}

class _AdmissionBonafideReview extends StatefulWidget {
  const _AdmissionBonafideReview({
    required this.school,
    required this.directory,
    required this.enrollment,
    required this.current,
    super.key,
  });

  final SchoolMembership school;
  final SchoolDirectory directory;
  final ConfirmedAdmissionEnrollment enrollment;
  final bool Function() current;

  @override
  State<_AdmissionBonafideReview> createState() =>
      _AdmissionBonafideReviewState();
}

class _AdmissionBonafideReviewState extends State<_AdmissionBonafideReview> {
  CancelToken? _pending;
  AdmissionBonafideCursor? _after;
  AdmissionBonafidePage? _page;
  int _pageNumber = 1;
  bool _unavailable = false;
  bool _denied = false;

  void _clear() {
    _pending?.cancel();
    _pending = null;
    _after = null;
    _page = null;
    _pageNumber = 1;
    _unavailable = false;
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  Future<void> _open([
    AdmissionBonafideCursor? after,
    int pageNumber = 1,
  ]) async {
    if (!widget.current() || _pending != null || _denied) return;
    if (_page != null) {
      // Replacing a long inline page can otherwise move its case card outside
      // the outer lazy list and discard this explicitly requested result.
      await Scrollable.ensureVisible(context);
      if (!mounted || !widget.current() || _pending != null || _denied) return;
    }
    final request = CancelToken();
    setState(() {
      _page = null;
      _unavailable = false;
      _after = after;
      _pageNumber = pageNumber;
      _pending = request;
    });
    AdmissionBonafidePage? page;
    var denied = false;
    try {
      page = await widget.directory.admissionBonafideRecords(
        widget.school,
        widget.enrollment,
        after: after,
        cancel: request,
      );
    } on DirectoryFailure catch (error) {
      denied =
          error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired;
    }
    if (!mounted || !widget.current() || !identical(_pending, request)) return;
    setState(() {
      _pending = null;
      _page = page;
      _denied = denied;
      _unavailable = page == null && !denied;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.current()) return const SizedBox.shrink();
    final page = _page;
    final next = page?.next;
    final busy = _pending != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_denied)
          Semantics(
            liveRegion: true,
            child: const Text(
              'Bonafide records are no longer available for review.',
            ),
          )
        else if (busy)
          Semantics(
            liveRegion: true,
            child: const Text('Checking Bonafide certificate records…'),
          )
        else if (_unavailable) ...[
          Semantics(
            liveRegion: true,
            child: const Text(
              'Bonafide certificate records could not be verified.',
            ),
          ),
          OutlinedButton(
            onPressed: () => _open(_after, _pageNumber),
            child: const Text('Try checking Bonafide records again'),
          ),
        ] else if (page == null)
          OutlinedButton(
            onPressed: () => _open(),
            child: const Text('Review Bonafide certificate records'),
          )
        else ...[
          Semantics(
            header: true,
            liveRegion: true,
            child: Text(
              'Bonafide certificate records · Page $_pageNumber',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          const Text('Recorded metadata, not a downloadable certificate.'),
          if (page.records.isEmpty)
            const Text('No Bonafide certificate records on this page.'),
          for (final row in page.records)
            ListTile(
              dense: true,
              title: Text(row.reference),
              subtitle: Text(switch (row.state) {
                AdmissionBonafideState.draft => 'Private draft',
                AdmissionBonafideState.approved => 'Approved, still private',
                AdmissionBonafideState.released => 'Released in Eduverse',
                AdmissionBonafideState.withdrawn => 'Withdrawn',
              }),
            ),
          if (_after != null)
            TextButton(
              onPressed: () => _open(),
              child: const Text('First Bonafide records page'),
            ),
          if (next != null)
            OutlinedButton(
              onPressed: () => _open(next, _pageNumber + 1),
              child: const Text('Next Bonafide records page'),
            ),
        ],
        if (busy || _unavailable || page != null)
          TextButton(
            onPressed: () => setState(_clear),
            child: const Text('Hide Bonafide certificate records'),
          ),
      ],
    );
  }
}

class _AdmissionDocumentStatusCheck extends StatefulWidget {
  const _AdmissionDocumentStatusCheck({
    super.key,
    required this.school,
    required this.runtime,
    required this.selection,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final AdmissionCaseLink selection;

  @override
  State<_AdmissionDocumentStatusCheck> createState() =>
      _AdmissionDocumentStatusCheckState();
}

class _AdmissionDocumentStatusCheckState
    extends State<_AdmissionDocumentStatusCheck> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _selection = widget.selection;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;

  CancelToken? _request;
  AdmissionDocumentStatusPage? _result;
  AdmissionDocumentStatusCursor? _position;
  int _page = 1;
  bool _unverified = false;

  bool get _current =>
      mounted &&
      identical(_school, widget.school) &&
      identical(_runtime, widget.runtime) &&
      identical(_selection, widget.selection) &&
      _school.canReadAdmissionDocumentStatus &&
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
  void didUpdateWidget(covariant _AdmissionDocumentStatusCheck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _clear();
  }

  @override
  void dispose() {
    _session.removeListener(_scopeChanged);
    _clear();
    super.dispose();
  }

  void _clear() {
    _request?.cancel();
    _request = null;
    _result = null;
    _position = null;
    _page = 1;
    _unverified = false;
  }

  void _scopeChanged() {
    if (mounted && !_current) setState(_clear);
  }

  Future<void> _load({
    AdmissionDocumentStatusCursor? after,
    int page = 1,
  }) async {
    if (!_current || _request != null) return;
    final request = CancelToken();
    setState(() {
      _request = request;
      _position = after;
      _page = page;
      _result = null;
      _unverified = false;
    });
    AdmissionDocumentStatusPage? result;
    try {
      result = await _runtime.directory.admissionDocumentStatus(
        _school,
        _selection,
        after: after,
        cancel: request,
      );
    } catch (_) {
      // No count is inferred from a permission or transport failure.
    }
    if (!_current || !identical(_request, request) || request.isCancelled) {
      return;
    }
    setState(() {
      _request = null;
      _result = result;
      _unverified = result == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final result = _result;
    return Column(
      spacing: 8,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_request != null)
          const LinearProgressIndicator(semanticsLabel: 'Checking scan status')
        else ...[
          if (result != null) ...[
            Semantics(
              header: true,
              child: Text('Document scan states · Page $_page only'),
            ),
            Semantics(
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (result.counts.values.every((count) => count == 0))
                    const Text('No document records returned on this page.')
                  else
                    for (final state in AdmissionDocumentScanState.values)
                      Text('${state.label}: ${result.counts[state]}'),
                ],
              ),
            ),
            const Text(
              'A clean scan is not approval of the document or application.',
            ),
          ],
          if (_unverified)
            Semantics(
              liveRegion: true,
              child: const Text(
                'Document scan status could not be verified for this case.',
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: () => _load(after: _position, page: _page),
                child: Text(
                  result == null && !_unverified
                      ? 'Check document scan status'
                      : 'Recheck this document status page',
                ),
              ),
              if (result?.next case final cursor?)
                OutlinedButton(
                  onPressed: () => _load(after: cursor, page: _page + 1),
                  child: const Text('Next document status page'),
                ),
              if (_page > 1)
                TextButton(
                  onPressed: () => _load(),
                  child: const Text('First document status page'),
                ),
            ],
          ),
        ],
      ],
    );
  }
}


class _AdmissionSubmittedChoicesCheck extends StatefulWidget {
  const _AdmissionSubmittedChoicesCheck({
    super.key,
    required this.school,
    required this.runtime,
    required this.selected,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final AdmissionCase selected;

  @override
  State<_AdmissionSubmittedChoicesCheck> createState() =>
      _AdmissionSubmittedChoicesCheckState();
}

class _AdmissionSubmittedChoicesCheckState
    extends State<_AdmissionSubmittedChoicesCheck> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _selected = widget.selected;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  AccessLease? _lease;
  CancelToken? _request;
  VoidCallback? _cleanup;
  Timer? _expiry;
  List<AdmissionSubmittedChoice>? _result;
  bool _retired = false, _unverified = false;

  bool get _scope =>
      mounted && !_retired &&
      identical(_school, widget.school) &&
      identical(_runtime, widget.runtime) &&
      identical(_selected, widget.selected) &&
      _school.canReadAdmissions &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  bool get _current => _scope && _lease != null &&
      _session.isCurrentBearer(_lease!);

  void _clear() {
    _request?.cancel();
    _request = null;
    _result = null;
    _unverified = false;
  }

  void _retire() {
    if (_retired) return;
    _retired = true;
    _clear();
    _expiry?.cancel();
    _expiry = null;
    _cleanup?.call();
    _cleanup = null;
    _lease = null;
  }

  void _changed() {
    if (mounted && !_retired && (!_scope || (_lease != null && !_current))) {
      setState(_retire);
    }
  }

  @override
  void initState() {
    super.initState();
    _session.addListener(_changed);
  }

  @override
  void didUpdateWidget(covariant _AdmissionSubmittedChoicesCheck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_scope) _retire();
  }

  @override
  void dispose() {
    _session.removeListener(_changed);
    _retire();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_scope || _request != null) return;
    final request = CancelToken();
    setState(() {
      _clear();
      _request = request;
    });
    try {
      final lease = _lease ?? await _session.access();
      if (!_scope || !identical(_request, request) ||
          request.isCancelled || !_session.isCurrentBearer(lease)) {
        throw const NoWorkspaceSession();
      }
      if (_lease == null) {
        _lease = lease;
        _cleanup = _session.registerAccessCleanup(lease, () {
          if (mounted && !_retired) setState(_retire);
        });
        _expiry = Timer.periodic(const Duration(milliseconds: 250), (_) => _changed());
      }
      final result = await _runtime.directory.readAdmissionSubmittedChoices(
        _school, _selected, lease, cancel: request,
      );
      if (!_current || !identical(_request, request) || request.isCancelled) return;
      setState(() {
        _request = null;
        _result = result;
      });
    } catch (_) {
      if (!_scope || !identical(_request, request)) return;
      if (_lease != null && !_current) {
        setState(_retire);
        return;
      }
      setState(() {
        _request = null;
        _result = null;
        _unverified = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_retired && (!_scope || (_lease != null && !_current))) _retire();
    if (_retired) return const SizedBox.shrink();
    final result = _result;
    return Column(
      spacing: 8,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_request != null)
          const LinearProgressIndicator(semanticsLabel: 'Checking submitted form choices'),
        if (_unverified)
          const Text('Submitted form choices are unavailable for this exact case. No answer status was inferred.'),
        if (result != null) ...[
          const Text('Recorded submitted form choices · Read only'),
          if (result.isEmpty)
            const Text('A recorded submission contains no selected choices.')
          else
            for (var index = 0; index < result.length; index++)
              Card(
                child: ListTile(
                  title: Text('${index + 1}. ${result[index].label}'),
                  subtitle: Text(result[index].selected),
                ),
              ),
          const Text('These choices are not an admission decision, document approval or enrollment confirmation.'),
        ],
        if (_request == null)
          OutlinedButton(
            onPressed: _load,
            child: Text(result == null && !_unverified
                ? 'Check submitted form choices'
                : 'Recheck submitted form choices'),
          ),
        if (_request != null || result != null || _unverified)
          TextButton(
            onPressed: () => setState(_clear),
            child: const Text('Hide submitted form choices'),
          ),
      ],
    );
  }
}
