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

  static const _scopeNote =
      'These are catalogue records only. Viewing a record does not change the active school or grant access to a campus.';

  bool _back() {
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
              ? 6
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
