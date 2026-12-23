part of 'workspace_screen.dart';

class _ReviewedAdmissionEnrollmentPane extends StatefulWidget {
  const _ReviewedAdmissionEnrollmentPane({super.key, required this.school,
    required this.runtime, required this.selected, required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final AdmissionCase selected;
  final VoidCallback close;

  @override
  State<_ReviewedAdmissionEnrollmentPane> createState() =>
      _ReviewedAdmissionEnrollmentPaneState();
}

class _ReviewedAdmissionEnrollmentPaneState extends State<_ReviewedAdmissionEnrollmentPane> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _selected = widget.selected;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  final _number = TextEditingController();
  CancelToken? _pending;
  ReviewedAdmissionEnrollment? _review;
  ReviewedAdmissionEnrollmentOutcome? _outcome;
  bool _failed = false, _attempted = false;

  bool get _current => mounted && identical(_school, widget.school) &&
      identical(_runtime, widget.runtime) && identical(_selected, widget.selected) &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      _session.generation == _generation && _session.protectedReadEpoch == _epoch &&
      _runtime.directory.canOpenReviewedAdmissionEnrollment(_school, _selected);

  @override
  void initState() {
    super.initState();
    _session.addListener(_privacyChanged);
  }
  void _clear() {
    _pending?.cancel();
    _pending = null;
    _review?.forget();
    _review = null;
    _outcome = null;
    _failed = false;
    _number.clear();
  }
  void _privacyChanged() {
    if (mounted && !_current) setState(_clear);
  }
  @override
  void didUpdateWidget(covariant _ReviewedAdmissionEnrollmentPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _clear();
  }
  @override
  void dispose() {
    _session.removeListener(_privacyChanged);
    _clear();
    _number.dispose();
    super.dispose();
  }

  Future<void> _prepare() async {
    if (!_current || _pending != null || _review != null || _attempted ||
        !_runtime.directory.canPrepareReviewedAdmissionEnrollment(_school, _selected)) {
      return;
    }
    final number = _number.text;
    if (!validReviewedEnrollmentNumber(number)) return;
    final request = CancelToken();
    FocusScope.of(context).unfocus();
    setState(() { _pending = request; _outcome = null; _failed = false; });
    ReviewedAdmissionEnrollment? review;
    try {
      review = await _runtime.directory.prepareReviewedAdmissionEnrollment(
          _school, _selected, number, cancel: request);
    } catch (_) {
      // Old or unavailable native capability is not an absent receipt.
    }
    if (!_current || !identical(_pending, request) || request.isCancelled) {
      review?.forget();
      return;
    }
    setState(() { _pending = null; _review = review; _failed = review == null; });
  }

  Future<void> _confirm() async {
    final review = _review;
    if (!_current || _pending != null || _attempted || review == null ||
        review.studentNumber != _number.text) {
      return;
    }
    final request = CancelToken();
    setState(() { _pending = request; _outcome = null; _failed = false; });
    final result = await _runtime.directory.confirmReviewedAdmissionEnrollment(
        _school, review, cancel: request);
    if (!_current || !identical(_pending, request) || request.isCancelled) return;
    setState(() {
      _pending = null;
      _outcome = result;
      _attempted = result != ReviewedAdmissionEnrollmentOutcome.notSent;
      review.forget();
      _review = null;
    });
  }

  Future<void> _checkKnown() async {
    if (!_current || _pending != null || _review != null ||
        !validReviewedEnrollmentNumber(_number.text)) {
      return;
    }
    final number = _number.text, request = CancelToken();
    FocusScope.of(context).unfocus();
    setState(() { _pending = request; _outcome = null; _failed = false; });
    final result = await _runtime.directory.checkKnownReviewedAdmissionEnrollment(
        _school, _selected, number, cancel: request);
    if (!_current || !identical(_pending, request) || request.isCancelled) return;
    setState(() { _pending = null; _outcome = result; });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final review = _review, outcome = _outcome, pending = _pending != null;
    final recorded = outcome == ReviewedAdmissionEnrollmentOutcome.recorded ||
        outcome == ReviewedAdmissionEnrollmentOutcome.observed;
    final prepareAllowed = !_attempted &&
        _runtime.directory.canPrepareReviewedAdmissionEnrollment(_school, _selected);
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Exact admitted-case enrollment'),
      Text('Case reference: ${_selected.reference}'),
      const Text('This records only the exact admitted case-to-student link. It does not allocate a class, link guardians, generate fees or prove attendance.'),
      if (!recorded) TextField(
        controller: _number,
        enabled: !pending && review == null,
        maxLength: 40,
        autocorrect: false,
        enableSuggestions: false,
        decoration: const InputDecoration(labelText: 'Reviewed student number', hintText: 'Exact student number'),
        onChanged: (_) => setState(() { _outcome = null; _failed = false; }),
      ),
      if (pending)
        const LinearProgressIndicator(semanticsLabel: 'Checking exact enrollment')
      else if (review != null) ...[
        Text('Reviewed admitted case revision: ${review.revision}'),
        Text('Student number: ${review.studentNumber}'),
        const Text('Confirm one enrollment for this exact admitted case and student number. The school checks the current authorization and case again.'),
        FilledButton(onPressed: _confirm, child: const Text('Confirm exact enrollment')),
        OutlinedButton(onPressed: () => setState(() { review.forget(); _review = null; }),
            child: const Text('Cancel enrollment review')),
      ] else if (recorded) ...[
        Semantics(liveRegion: true, child: Text(
            outcome == ReviewedAdmissionEnrollmentOutcome.recorded
                ? 'The exact recorded enrollment receipt was verified against a fresh authorized read.'
                : 'The exact recorded enrollment receipt was observed. This does not prove which attempt recorded it.')),
        const Text('This is historical enrollment evidence, not current placement, guardian access, fees or attendance.'),
      ] else ...[
        if (_failed)
          const Text('The exact admitted case, upgraded enrollment capability or absent receipt could not be verified. No enrollment was sent.'),
        if (outcome == ReviewedAdmissionEnrollmentOutcome.notSent)
          const Text('The exact current review could not be verified. No enrollment was sent.'),
        if (outcome == ReviewedAdmissionEnrollmentOutcome.uncertain)
          Semantics(liveRegion: true, child: Text(prepareAllowed
              ? 'The exact recorded receipt could not be verified. This does not prove absence of enrollment.'
              : 'The enrollment could not be confirmed. It may already be recorded. Check the exact receipt only; do not resend.')),
        if (!prepareAllowed)
          const Text('A new enrollment review is unavailable here. Use the read-only exact receipt check if needed.'),
        if (prepareAllowed)
          FilledButton(onPressed: validReviewedEnrollmentNumber(_number.text) ? _prepare : null,
              child: const Text('Review new enrollment')),
        OutlinedButton(onPressed: validReviewedEnrollmentNumber(_number.text) ? _checkKnown : null,
            child: const Text('Check exact recorded enrollment only')),
      ],
      OutlinedButton(onPressed: widget.close, child: const Text('Back to refreshed admission case')),
    ]);
  }
}
