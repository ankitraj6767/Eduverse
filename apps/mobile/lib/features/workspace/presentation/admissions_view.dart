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

class _AdmissionDetailView extends StatelessWidget {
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
  Widget build(BuildContext context) {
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
                      if (school.canReadAdmissions &&
                          school.canReadStudents &&
                          detail.outcome == AdmissionOutcome.admitted)
                        _AdmissionEnrollmentCheck(
                          key: ObjectKey(detail.link),
                          school: school,
                          runtime: runtime,
                          selection: detail.link,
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
  }

  @override
  void dispose() {
    _session.removeListener(_sessionChanged);
    _clear();
    super.dispose();
  }

  Future<void> _check() async {
    if (!_current || _operation != null || _placementsRequest != null) return;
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
          onPressed: _operation == null && _placementsRequest == null
              ? _check
              : null,
          child: const Text('Check recorded enrollment'),
        ),
        if (message != null) Semantics(liveRegion: true, child: Text(message)),
        if (enrollment != null && enrollment.canReadRecordedPlacements) ...[
          OutlinedButton(
            onPressed: _placementsRequest == null && _operation == null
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
                  ],
                ),
              ),
            TextButton(
              onPressed: () => setState(_clearPlacements),
              child: const Text('Hide recorded placements'),
            ),
          ],
        ],
      ],
    );
  }
}
