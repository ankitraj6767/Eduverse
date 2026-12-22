part of 'workspace_screen.dart';

class _CampusCatalogueView extends StatefulWidget {
  const _CampusCatalogueView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_CampusCatalogueView> createState() => _CampusCatalogueViewState();
}

class _CampusCatalogueViewState extends State<_CampusCatalogueView> {
  CampusCatalogueRecord? _selected;
  CampusCatalogueRecord? _verifiedDetail;
  CampusCatalogueRecord? _retirementSelection;
  CampusCatalogueRecord? _labelSelection;

  static const _scopeNote =
      'These are catalogue records only. Viewing a record does not change the active school or grant access to a campus.';

  bool _back() {
    if (_labelSelection != null) {
      setState(() => _labelSelection = null);
      return true;
    }
    if (_retirementSelection != null) {
      setState(() => _retirementSelection = null);
      return true;
    }
    if (_selected == null) return false;
    setState(() {
      _selected = null;
      _verifiedDetail = null;
    });
    return true;
  }

  @override
  void dispose() {
    _selected = null;
    _verifiedDetail = null;
    super.dispose();
  }

  String _state(CampusCatalogueRecord record) =>
      record.retired ? 'Catalogue status: Retired' : 'Catalogue status: Active';

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final rename = _labelSelection;
    if (rename != null) {
      return _CampusLabelChangeReview(
        school: school,
        runtime: runtime,
        selected: rename,
        close: _back,
      );
    }
    final retire = _retirementSelection;
    if (retire != null) {
      return _CampusRetirementReview(
        school: school,
        runtime: runtime,
        selected: retire,
        close: _back,
      );
    }
    final selected = _selected;
    if (selected != null) {
      return _WorkspacePager<CampusCatalogueRecord, Never>(
        load: (_, cancel) async {
          final record = await runtime.directory.exactCampusCatalogueRecord(
            school,
            _verifiedDetail ?? selected,
            cancel: cancel,
          );
          // Keep the accepted baseline only on the current detail screen.
          // A failed refresh must not revive an older list revision.
          if (mounted &&
              !cancel.isCancelled &&
              identical(_selected, selected) &&
              identical(widget.school, school) &&
              identical(widget.runtime, runtime)) {
            _verifiedDetail = record;
          }
          return record;
        },
        signOut: runtime.session.signOut,
        errorTitle: 'The exact campus record could not be verified',
        content: (record, _, refresh, _) => _List(
          count: school.canReviewCampusRetirement && record.canReviewRetirement
              ? 7
              : 5,
          item: (_, index) => switch (index) {
            0 => _Heading('Campus catalogue record', record.label),
            1 => Text('Catalogue code: ${record.code}'),
            2 => Text(_state(record)),
            3 => const Text(_scopeNote),
            4 => Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                onPressed: refresh,
                child: const Text('Refresh exact campus record'),
              ),
            ),
            5 => OutlinedButton(
              onPressed: () => setState(() => _labelSelection = record),
              child: const Text('Change campus catalogue label'),
            ),
            _ => OutlinedButton(
              onPressed: () => setState(() => _retirementSelection = record),
              child: const Text('Review terminal campus retirement'),
            ),
          },
        ),
      );
    }
    return _WorkspacePager<CampusCataloguePage, CampusCatalogueCursor>(
      load: (after, cancel) => runtime.directory.campusCatalogue(
        school,
        after: after,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'The campus catalogue could not be verified',
      content: (data, page, first, next) => _List(
        count: data.records.length + 4,
        item: (_, index) {
          if (index == 0) {
            return _Heading('Campus catalogue', school.displayName);
          }
          if (index == 1) return const Text(_scopeNote);
          if (index == 2) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh campus catalogue',
            );
          }
          if (index == data.records.length + 3) {
            return _WorkspacePageEnd(
              page: page,
              empty: data.records.isEmpty
                  ? (page == 1
                        ? 'No campus records are listed.'
                        : 'No more campus records are listed.')
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          }
          final record = data.records[index - 3];
          return Card(
            child: ListTile(
              title: Text(record.label),
              subtitle: Text('${record.code} · ${_state(record)}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() {
                _selected = record;
                _verifiedDetail = null;
              }),
            ),
          );
        },
      ),
    );
  }
}

class _CampusRetirementReview extends StatefulWidget {
  const _CampusRetirementReview({
    required this.school,
    required this.runtime,
    required this.selected,
    required this.close,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final CampusCatalogueRecord selected;
  final VoidCallback close;

  @override
  State<_CampusRetirementReview> createState() =>
      _CampusRetirementReviewState();
}

class _CampusRetirementReviewState extends State<_CampusRetirementReview> {
  final _life = CancelToken();
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _selected = widget.selected;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  bool _busy = true;
  ReviewedCampusRetirement? _review;
  CampusRetirementOutcome? _outcome;

  bool get _current =>
      mounted &&
      !_life.isCancelled &&
      identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) &&
      identical(widget.selected, _selected) &&
      _school.canReviewCampusRetirement &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _life.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_current) return;
    try {
      final reviewed = await _runtime.directory.reviewCampusRetirement(
        _school,
        _selected,
        cancel: _life,
      );
      if (_current) {
        setState(() {
          _review = reviewed;
          _busy = false;
        });
      }
    } on DirectoryFailure catch (error) {
      if (_current) {
        setState(() {
          _busy = false;
          _outcome =
              error.kind == DirectoryFailureKind.forbidden ||
                  error.kind == DirectoryFailureKind.signInRequired
              ? CampusRetirementOutcome.denied
              : CampusRetirementOutcome.notSent;
        });
      }
    } catch (_) {
      if (_current) {
        setState(() {
          _busy = false;
          _outcome = CampusRetirementOutcome.notSent;
        });
      }
    }
  }

  Future<void> _apply({required bool check}) async {
    final review = _review;
    if (!_current ||
        _busy ||
        review == null ||
        (check
            ? _outcome != CampusRetirementOutcome.unconfirmed
            : _outcome != null)) {
      return;
    }
    setState(() => _busy = true);
    final directory = _runtime.directory;
    final outcome = await (check
        ? directory.checkReviewedCampusRetirement(
            _school,
            review,
            cancel: _life,
          )
        : directory.retireReviewedCampus(_school, review, cancel: _life));
    if (_current) {
      setState(() {
        _busy = false;
        _outcome = outcome;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    if (_busy) return const _Busy();
    final outcome = _outcome;
    if (outcome != null) {
      final (heading, detail) = switch (outcome) {
        CampusRetirementOutcome.retired => (
          'Campus catalogue record retired',
          'This is a catalogue change, not a physical campus closure.',
        ),
        CampusRetirementOutcome.observed => (
          'This exact campus record is retired',
          'A read-only check confirmed the recorded status, not which request changed it.',
        ),
        CampusRetirementOutcome.unconfirmed => (
          'Campus retirement could not be confirmed',
          'Checking this exact record does not send another retirement request.',
        ),
        CampusRetirementOutcome.denied => (
          'This exact campus record is unavailable',
          'Current access could not be verified. No record or result is shown.',
        ),
        CampusRetirementOutcome.notSent => (
          'No new retirement request was sent',
          'The exact active revision could not be verified or was already attempted.',
        ),
      };
      return _Notice(
        heading,
        detail,
        actions: [
          if (outcome == CampusRetirementOutcome.unconfirmed)
            ('Check this exact campus record', () => _apply(check: true)),
          ('Back to campus record', widget.close),
        ],
      );
    }
    final review = _review;
    if (review == null) return const SizedBox.shrink();
    return _List(
      count: 5,
      item: (_, index) => switch (index) {
        0 => _Heading('Review retirement of this exact campus', review.label),
        1 => Text('Catalogue code: ${review.code}'),
        2 => const Text(
          'Retirement is permanent in this catalogue. Assigned-catalogue readers will no longer be able to open this campus. This does not edit users or linked records and does not close the physical campus.',
        ),
        3 => FilledButton(
          onPressed: () => _apply(check: false),
          child: const Text('Retire this exact campus record'),
        ),
        _ => OutlinedButton(
          onPressed: widget.close,
          child: const Text('Cancel campus retirement review'),
        ),
      },
    );
  }
}

class _CampusLabelChangeReview extends StatefulWidget {
  const _CampusLabelChangeReview({
    required this.school,
    required this.runtime,
    required this.selected,
    required this.close,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final CampusCatalogueRecord selected;
  final VoidCallback close;

  @override
  State<_CampusLabelChangeReview> createState() =>
      _CampusLabelChangeReviewState();
}

class _CampusLabelChangeReviewState extends State<_CampusLabelChangeReview> {
  final _life = CancelToken();
  final _label = TextEditingController();
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _selected = widget.selected;
  late final _session = _runtime.session;
  late final _account = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  ReviewedCampusLabelChange? _review;
  CampusLabelChangeOutcome? _outcome;
  bool _busy = false, _inputUnavailable = false;

  bool get _current =>
      mounted &&
      !_life.isCancelled &&
      identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) &&
      identical(widget.selected, _selected) &&
      _school.canReviewCampusRetirement &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _account &&
      _session.protectedReadEpoch == _epoch;

  @override
  void dispose() {
    _life.cancel();
    _label.dispose();
    super.dispose();
  }

  Future<void> _reviewChange() async {
    if (!_current || _busy || _review != null || _outcome != null) return;
    final proposed = _label.text;
    setState(() {
      _busy = true;
      _inputUnavailable = false;
    });
    try {
      final review = await _runtime.directory.reviewCampusLabelChange(
        _school,
        _selected,
        proposed,
        cancel: _life,
      );
      if (!_current) return;
      setState(() {
        _label.clear();
        _review = review;
        _busy = false;
      });
    } catch (_) {
      if (_current) {
        setState(() {
          _busy = false;
          _inputUnavailable = true;
        });
      }
    }
  }

  Future<void> _finish({required bool check}) async {
    final review = _review;
    if (!_current ||
        _busy ||
        review == null ||
        (check
            ? _outcome != CampusLabelChangeOutcome.unconfirmed
            : _outcome != null)) {
      return;
    }
    setState(() => _busy = true);
    final directory = _runtime.directory;
    final outcome = check
        ? await directory.checkCampusLabelChange(_school, review, cancel: _life)
        : await directory.sendCampusLabelChange(_school, review, cancel: _life);
    if (_current) {
      setState(() {
        _busy = false;
        _outcome = outcome;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    if (_busy) return const _Busy();
    final outcome = _outcome;
    if (outcome != null) {
      final (title, detail) = switch (outcome) {
        CampusLabelChangeOutcome.verified => (
          'Campus label change verified',
          'The catalogue label changed. The campus code and access are unchanged.',
        ),
        CampusLabelChangeOutcome.observed => (
          'This exact record has the reviewed label',
          'The read-only check does not identify which request changed the label.',
        ),
        CampusLabelChangeOutcome.unconfirmed => (
          'Campus label change could not be confirmed',
          'Checking never resends the change. Refresh the campus record to see its current label.',
        ),
        CampusLabelChangeOutcome.denied => (
          'This campus record is unavailable',
          'Current access could not be verified. No record or result is shown.',
        ),
        CampusLabelChangeOutcome.notSent => (
          'No new label change was sent',
          'The exact active revision could not be verified or was already attempted.',
        ),
      };
      return _Notice(
        title,
        detail,
        actions: [
          if (outcome == CampusLabelChangeOutcome.unconfirmed)
            ('Check this exact campus label', () => _finish(check: true)),
          ('Back to campus record', widget.close),
        ],
      );
    }
    final review = _review;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (review == null) ...[
          const _Heading(
            'Change campus catalogue label',
            'Only the label changes; the campus code and access stay the same.',
          ),
          TextField(
            controller: _label,
            maxLength: 100,
            decoration: const InputDecoration(labelText: 'New campus label'),
          ),
          if (_inputUnavailable)
            const Text('The new label or exact campus could not be reviewed.'),
          OutlinedButton(
            onPressed: _reviewChange,
            child: const Text('Review new label'),
          ),
        ] else ...[
          _Heading(
            'Review campus label change',
            '${review.currentLabel} → ${review.proposedLabel}',
          ),
          Text('Catalogue code: ${review.code}'),
          FilledButton(
            onPressed: () => _finish(check: false),
            child: const Text('Confirm this campus label change'),
          ),
        ],
        TextButton(
          onPressed: widget.close,
          child: const Text('Back to campus record'),
        ),
      ],
    );
  }
}

class _ExactAssignedCampusView extends StatefulWidget {
  const _ExactAssignedCampusView({
    super.key,
    required this.school,
    required this.runtime,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_ExactAssignedCampusView> createState() =>
      _ExactAssignedCampusViewState();
}

class _ExactAssignedCampusViewState extends State<_ExactAssignedCampusView> {
  final _reference = TextEditingController();
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  CancelToken? _request;
  AssignedCampusLabel? _campus;
  String? _message;

  bool get _current =>
      mounted &&
      identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) &&
      _school.canReadAssignedCampus &&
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
  void didUpdateWidget(covariant _ExactAssignedCampusView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _clear();
  }

  @override
  void dispose() {
    _session.removeListener(_scopeChanged);
    _request?.cancel();
    _reference.dispose();
    super.dispose();
  }

  void _clear() {
    _request?.cancel();
    _request = null;
    _reference.clear();
    _campus = null;
    _message = null;
  }

  void _scopeChanged() {
    if (mounted && !_current) setState(_clear);
  }

  Future<void> _check() async {
    if (!_current || _request != null) return;
    final reference = AssignedCampusReference.tryParse(_reference.text);
    if (reference == null) {
      setState(() {
        _campus = null;
        _message = 'Enter the exact campus reference from your school.';
      });
      return;
    }
    FocusScope.of(context).unfocus();
    final request = CancelToken();
    setState(() {
      _reference.clear();
      _campus = null;
      _message = null;
      _request = request;
    });
    AssignedCampusLabel? campus;
    try {
      campus = await _runtime.directory.exactAssignedCampus(
        _school,
        reference,
        cancel: request,
      );
    } catch (_) {
      // A foreign, missing, retired, denied or unusable response is neutral.
    }
    if (!_current || !identical(_request, request) || request.isCancelled) {
      return;
    }
    setState(() {
      _request = null;
      _campus = campus;
      _message = campus == null
          ? 'Assigned campus access could not be verified.'
          : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    return _List(
      count: 2,
      item: (_, index) => index == 0
          ? _Heading('My assigned campus', _school.displayName)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                const Text(
                  'Enter a campus reference your school has provided. '
                  'This checks one assigned catalogue entry without switching campuses.',
                ),
                TextField(
                  controller: _reference,
                  enabled: _request == null,
                  // Do not truncate to UUID length: the parser must reject
                  // a valid UUID followed by extra characters.
                  autocorrect: false,
                  enableSuggestions: false,
                  enableIMEPersonalizedLearning: false,
                  autofillHints: null,
                  decoration: const InputDecoration(
                    labelText: 'Campus reference',
                  ),
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _check(),
                  onChanged: (_) => setState(() {
                    _campus = null;
                    _message = null;
                  }),
                ),
                FilledButton(
                  onPressed: _request == null ? _check : null,
                  child: const Text('Check this campus'),
                ),
                if (_request != null)
                  const LinearProgressIndicator(
                    semanticsLabel: 'Checking campus',
                  ),
                if (_message case final message?)
                  Semantics(liveRegion: true, child: Text(message)),
                if (_campus case final campus?)
                  Semantics(
                    liveRegion: true,
                    child: Text('${campus.label} · ${campus.code}'),
                  ),
              ],
            ),
    );
  }
}


class _ExactCampusGrantReceiptView extends StatefulWidget {
  const _ExactCampusGrantReceiptView({
    super.key,
    required this.school,
    required this.runtime,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_ExactCampusGrantReceiptView> createState() =>
      _ExactCampusGrantReceiptViewState();
}

class _ExactCampusGrantReceiptViewState
    extends State<_ExactCampusGrantReceiptView> {
  final _campusReference = TextEditingController();
  final _grantReference = TextEditingController();
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  CancelToken? _request;
  RecordedCampusGrantRevocation? _receipt;
  String? _message;

  bool get _current =>
      mounted &&
      identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) &&
      _school.canReadCampusGrantReceipt &&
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
  void didUpdateWidget(covariant _ExactCampusGrantReceiptView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _clear();
  }

  @override
  void dispose() {
    _session.removeListener(_scopeChanged);
    _request?.cancel();
    _campusReference.dispose();
    _grantReference.dispose();
    super.dispose();
  }

  void _clear() {
    _request?.cancel();
    _request = null;
    _campusReference.clear();
    _grantReference.clear();
    _receipt = null;
    _message = null;
  }

  void _scopeChanged() {
    if (mounted && !_current) setState(_clear);
  }

  void _clearResult() {
    setState(() {
      _receipt = null;
      _message = null;
    });
  }

  Future<void> _check() async {
    if (!_current || _request != null) return;
    final reference = CampusGrantReceiptReference.tryParse(
      _campusReference.text,
      _grantReference.text,
    );
    if (reference == null) {
      setState(() {
        _receipt = null;
        _message = 'Enter both exact references provided by your school.';
      });
      return;
    }
    FocusScope.of(context).unfocus();
    final request = CancelToken();
    setState(() {
      _campusReference.clear();
      _grantReference.clear();
      _receipt = null;
      _message = null;
      _request = request;
    });
    RecordedCampusGrantRevocation? receipt;
    try {
      receipt = await _runtime.directory.exactCampusGrantReceipt(
        _school,
        reference,
        cancel: request,
      );
    } catch (_) {
      // No target, identifier, or result is inferred from a failed lookup.
    }
    if (!_current || !identical(_request, request) || request.isCancelled) {
      return;
    }
    setState(() {
      _request = null;
      _receipt = receipt;
      _message = receipt == null
          ? 'The exact campus grant receipt could not be verified.'
          : null;
    });
  }

  Widget _field(TextEditingController controller, String label) => TextField(
    controller: controller,
    enabled: _request == null,
    autocorrect: false,
    enableSuggestions: false,
    enableIMEPersonalizedLearning: false,
    autofillHints: null,
    decoration: InputDecoration(labelText: label),
    onChanged: (_) => _clearResult(),
  );

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    return _List(
      count: 2,
      item: (_, index) => index == 0
          ? _Heading('Check known campus grant receipt', _school.displayName)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                const Text(
                  'Enter an exact campus reference and an exact grant reference '
                  'provided by your school. This does not search for grants.',
                ),
                _field(_campusReference, 'Campus reference'),
                _field(_grantReference, 'Grant reference'),
                FilledButton(
                  onPressed: _request == null ? _check : null,
                  child: const Text('Check grant receipt'),
                ),
                if (_request != null)
                  const LinearProgressIndicator(
                    semanticsLabel: 'Checking exact grant receipt',
                  ),
                if (_message case final message?)
                  Semantics(liveRegion: true, child: Text(message)),
                if (_receipt case final receipt?) ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      receipt == RecordedCampusGrantRevocation.revoked
                          ? 'Revocation recorded.'
                          : 'No revocation recorded.',
                    ),
                  ),
                  const Text(
                    'This is the stored receipt status, not proof of a person’s '
                    'current access or entitlement. No change was made.',
                  ),
                ],
              ],
            ),
    );
  }
}
