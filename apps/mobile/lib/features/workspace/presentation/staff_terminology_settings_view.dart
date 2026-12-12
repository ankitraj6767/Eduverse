part of 'workspace_screen.dart';

class _StaffTerminologySettingsView extends StatefulWidget {
  const _StaffTerminologySettingsView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffTerminologySettingsView> createState() =>
      _StaffTerminologySettingsViewState();
}

class _StaffTerminologySettingsViewState
    extends State<_StaffTerminologySettingsView> {
  final _life = CancelToken();
  late final _session = widget.runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  StaffTerminologySettings? _currentSettings;
  StaffClassLabelChoice? _classTerm;
  StaffSectionLabelChoice? _sectionTerm;
  ReviewedStaffTerminology? _review;
  TerminologyWriteOutcome? _outcome;
  bool _busy = true;

  bool get _current =>
      mounted &&
      !_life.isCancelled &&
      identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) &&
      _school.canConfigureStaffTerminology &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _life.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_current) return;
    setState(() {
      _busy = true;
      _currentSettings = null;
      _review = null;
      _outcome = null;
    });
    try {
      final row = await _runtime.directory.staffTerminologySettings(
        _school,
        cancel: _life,
      );
      if (!_current) return;
      setState(() {
        _currentSettings = row;
        _classTerm = row.classTerm;
        _sectionTerm = row.sectionTerm;
      });
    } on DirectoryFailure catch (error) {
      if (_current) {
        setState(
          () => _outcome =
              error.kind == DirectoryFailureKind.forbidden ||
                  error.kind == DirectoryFailureKind.signInRequired
              ? TerminologyWriteOutcome.denied
              : TerminologyWriteOutcome.notSent,
        );
      }
    } catch (_) {
      if (_current) setState(() => _outcome = TerminologyWriteOutcome.notSent);
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  Future<void> _prepare() async {
    final row = _currentSettings;
    final selectedClass = _classTerm, section = _sectionTerm;
    if (!_current ||
        _busy ||
        row == null ||
        selectedClass == null ||
        section == null) {
      return;
    }
    setState(() => _busy = true);
    try {
      final review = await _runtime.directory.reviewStaffTerminologySettings(
        _school,
        row,
        selectedClass,
        section,
        cancel: _life,
      );
      if (_current) setState(() => _review = review);
    } on DirectoryFailure catch (error) {
      if (_current) {
        setState(
          () => _outcome =
              error.kind == DirectoryFailureKind.forbidden ||
                  error.kind == DirectoryFailureKind.signInRequired
              ? TerminologyWriteOutcome.denied
              : TerminologyWriteOutcome.notSent,
        );
      }
    } catch (_) {
      if (_current) setState(() => _outcome = TerminologyWriteOutcome.notSent);
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  Future<void> _confirm({required bool check}) async {
    final reviewed = _review;
    if (!_current ||
        _busy ||
        reviewed == null ||
        (check
            ? _outcome != TerminologyWriteOutcome.uncertain
            : _outcome != null)) {
      return;
    }
    setState(() => _busy = true);
    final directory = _runtime.directory;
    final result = await (check
        ? directory.checkStaffTerminologySettings(
            _school,
            reviewed,
            cancel: _life,
          )
        : directory.saveReviewedStaffTerminology(
            _school,
            reviewed,
            cancel: _life,
          ));
    if (!_current) return;
    setState(() {
      _busy = false;
      _outcome = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    if (_busy) return const _Busy();
    final outcome = _outcome;
    final reviewed = _review;
    if (outcome != null) {
      final (title, body) = switch (outcome) {
        TerminologyWriteOutcome.saved => (
          'Staff academic labels saved',
          reviewed?.appliesToLocale == true
              ? 'The reviewed staff display terms were recorded. Actual class data and the school language were not changed.'
              : 'The choices were recorded but will not be applied for this school locale. Built-in labels are still used.',
        ),
        TerminologyWriteOutcome.observed => (
          'The reviewed labels are recorded',
          reviewed?.appliesToLocale == true
              ? 'This read-only check confirms the recorded choices, not which request saved them.'
              : 'This read-only check found the choices. Built-in labels still apply for this school locale.',
        ),
        TerminologyWriteOutcome.uncertain => (
          'The label update is unconfirmed',
          'Check the exact recorded settings without sending another update.',
        ),
        TerminologyWriteOutcome.denied => (
          'Staff label settings are unavailable',
          'Current access to these settings could not be verified.',
        ),
        TerminologyWriteOutcome.notSent => (
          'The terminology review could not be verified',
          'No new update was sent from this review. Reload current settings before reviewing another change.',
        ),
      };
      return _Notice(
        title,
        body,
        actions: [
          if (outcome == TerminologyWriteOutcome.uncertain && reviewed != null)
            ('Check recorded labels', () => _confirm(check: true)),
          if (outcome == TerminologyWriteOutcome.notSent)
            ('Reload terminology settings', _load),
        ],
      );
    }
    if (reviewed != null) {
      return _Notice(
        'Review staff display labels',
        'School locale: ${reviewed.schoolLocale}. Class label: ${reviewed.classTerm.label}; section label: ${reviewed.sectionTerm.label}. '
            '${reviewed.appliesToLocale ? 'Only staff display labels change.' : 'Your choices will be saved, but built-in labels stay in use for this locale.'}',
        actions: [
          ('Confirm staff labels', () => _confirm(check: false)),
          ('Edit choices', () => setState(() => _review = null)),
        ],
      );
    }
    final row = _currentSettings!;
    final changed =
        row.classTerm != _classTerm || row.sectionTerm != _sectionTerm;
    return _List(
      count: 5,
      item: (_, index) => switch (index) {
        0 => _Heading(
          'Configure staff academic labels',
          'School locale: ${row.schoolLocale}',
        ),
        1 => Text(
          row.applied
              ? 'Choose the words that staff see for classes and sections. This does not change any academic record.'
              : 'This school locale uses built-in labels. Saved choices stay inactive while this locale is in use.',
        ),
        2 => _labelChoices('Class label', [
          for (final option in StaffClassLabelChoice.values)
            ChoiceChip(
              label: Text(option.label),
              selected: option == _classTerm,
              onSelected: (_) => setState(() => _classTerm = option),
            ),
        ]),
        3 => _labelChoices('Section label', [
          for (final option in StaffSectionLabelChoice.values)
            ChoiceChip(
              label: Text(option.label),
              selected: option == _sectionTerm,
              onSelected: (_) => setState(() => _sectionTerm = option),
            ),
        ]),
        _ => FilledButton(
          onPressed: changed ? _prepare : null,
          child: const Text('Review staff labels'),
        ),
      },
    );
  }

  Widget _labelChoices(String heading, List<Widget> options) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(header: true, child: Text(heading)),
      Wrap(spacing: 8, runSpacing: 8, children: options),
    ],
  );
}
