import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/workspace_session.dart';
import '../data/school_directory.dart';
import '../data/workspace_providers.dart';

/// Separate exact-known-member panel. The parent may offer it only from a
/// current academic class selection and current manager capability. It has
/// no member roster, search, teacher-name lookup or legacy mutation fallback.
class ReviewedClassStaffView extends StatefulWidget {
  const ReviewedClassStaffView({
    super.key,
    required this.school,
    required this.year,
    required this.course,
    required this.runtime,
  });

  final SchoolMembership school;
  final AcademicYear year;
  final AcademicClass course;
  final WorkspaceRuntime runtime;

  @override
  State<ReviewedClassStaffView> createState() => _ReviewedClassStaffViewState();
}

class _ReviewedClassStaffViewState extends State<ReviewedClassStaffView>
    with WidgetsBindingObserver {
  final _subject = TextEditingController();
  CancelToken? _lifetime;
  ClassStaffReviewedInspection? _inspection;
  ReviewedClassStaffChange? _review;
  ReviewedClassStaffReceipt? _receipt;
  String? _notice;
  bool _busy = false;
  bool _locked = false;
  late int _generation;
  late int _epoch;

  @override
  void initState() {
    super.initState();
    _bindSession();
    WidgetsBinding.instance.addObserver(this);
  }

  void _bindSession() {
    final session = widget.runtime.session;
    _generation = session.generation;
    _epoch = session.protectedReadEpoch;
    session.addListener(_sessionChanged);
  }

  bool get _currentSession {
    final session = widget.runtime.session;
    return !_locked && session.phase == SessionPhase.signedIn &&
        !session.protectedReadsSuspended && session.generation == _generation &&
        session.protectedReadEpoch == _epoch;
  }

  void _sessionChanged() {
    if (!_currentSession) _lockPane();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _lockPane();
  }

  void _lockPane() {
    if (!mounted || _locked) return;
    _lifetime?.cancel();
    _subject.clear();
    setState(() {
      _locked = true;
      _busy = false;
      _inspection = null;
      _review = null;
      _receipt = null;
      _notice = null;
      _lifetime = null;
    });
  }

  @override
  void didUpdateWidget(covariant ReviewedClassStaffView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.runtime, widget.runtime)) {
      oldWidget.runtime.session.removeListener(_sessionChanged);
      _bindSession();
    }
    if (!identical(oldWidget.runtime, widget.runtime) ||
        !identical(oldWidget.school, widget.school) ||
        !identical(oldWidget.year, widget.year) ||
        !identical(oldWidget.course, widget.course)) {
      _lifetime?.cancel();
      _lifetime = null;
      _subject.clear();
      _inspection = null;
      _review = null;
      _receipt = null;
      _notice = null;
      _busy = false;
      _locked = false;
      _generation = widget.runtime.session.generation;
      _epoch = widget.runtime.session.protectedReadEpoch;
    }
  }

  bool _stillOn(CancelToken lifetime) =>
      mounted && _currentSession && identical(_lifetime, lifetime) &&
      !lifetime.isCancelled;

  void _changed(String _) {
    if (_busy || _locked) return;
    _lifetime?.cancel();
    setState(() {
      _lifetime = null;
      _inspection = null;
      _review = null;
      _receipt = null;
      _notice = null;
    });
  }

  Future<void> _inspect() async {
    if (_busy || !_currentSession || !widget.school.canInspectReviewedClassStaff) return;
    _lifetime?.cancel();
    final lifetime = CancelToken();
    final known = _subject.text;
    FocusScope.of(context).unfocus();
    setState(() {
      _lifetime = lifetime;
      _busy = true;
      _inspection = null;
      _review = null;
      _receipt = null;
      _notice = null;
    });
    ClassStaffReviewedInspection? inspection;
    String? notice;
    try {
      inspection = await widget.runtime.directory.inspectReviewedClassStaff(
        widget.school, widget.year, widget.course, known, lifetime: lifetime,
      );
    } on DirectoryFailure catch (failure) {
      notice = switch (failure.kind) {
        DirectoryFailureKind.invalidResponse =>
          'Enter one exact known member identifier, or check the private response.',
        DirectoryFailureKind.forbidden =>
          'Reviewed assignment access or the exact scope is unavailable. No legacy fallback.',
        _ => 'The exact reviewed assignment could not be verified. No changes were sent.',
      };
    } catch (_) {
      notice = 'The exact reviewed assignment could not be verified. No changes were sent.';
    }
    if (!_stillOn(lifetime)) return;
    setState(() {
      _inspection = inspection;
      _notice = notice;
      _busy = false;
    });
  }

  void _choose(ClassStaffStoredState desired) {
    final inspection = _inspection;
    if (_busy || inspection == null || !_currentSession) return;
    final reviewed = widget.runtime.directory.reviewClassStaffChange(
      widget.school, inspection, desired,
    );
    setState(() {
      _review = reviewed;
      _notice = reviewed == null
        ? 'This exact revision is unavailable for a new change. Refresh the record; do not resend an attempted change.'
        : null;
    });
  }

  Future<void> _confirm({bool checkOnly = false}) async {
    final review = _review;
    final lifetime = _lifetime;
    if (_busy || review == null || lifetime == null || !_stillOn(lifetime)) return;
    if (checkOnly && !review.mayCheckReceipt) return;
    setState(() { _busy = true; _notice = null; });
    ReviewedClassStaffReceipt? receipt;
    String? notice;
    try {
      receipt = checkOnly
          ? await widget.runtime.directory.checkReviewedClassStaffReceipt(widget.school, review)
          : await widget.runtime.directory.confirmReviewedClassStaff(widget.school, review);
    } on ReviewedClassStaffIssue catch (issue) {
      notice = switch (issue) {
        ReviewedClassStaffIssue.denied =>
          'Current review authority is unavailable. No transition was sent.',
        ReviewedClassStaffIssue.stale =>
          'The stored assignment or revision changed. No transition was sent.',
        ReviewedClassStaffIssue.notSent =>
          'The exact review could not be reverified. No transition was sent.',
        ReviewedClassStaffIssue.attempted =>
          'This transition was already attempted or is unavailable. Do not resend.',
        ReviewedClassStaffIssue.unconfirmed =>
          'The recorded transition could not be verified. Do not resend. Check the exact receipt only.',
      };
    } catch (_) {
      notice = 'The recorded transition could not be verified. Do not resend.';
    }
    if (!_stillOn(lifetime)||!identical(_review,review)) return;
    setState(() {
      _busy = false;
      _notice = notice;
      _receipt = receipt;
      if (receipt != null || !review.mayCheckReceipt) {
        _inspection = null;
        _review = null;
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.runtime.session.removeListener(_sessionChanged);
    _lifetime?.cancel();
    _subject.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_currentSession || !widget.school.canInspectReviewedClassStaff) {
      return const Center(
        child: Text('Reviewed assignment access is unavailable. Reopen an authorized class.'),
      );
    }
    final scope = '${widget.course.label} · Section: ${widget.course.section} · ${widget.year.label}';
    final inspection = _inspection;
    final review = _review;
    final receipt = _receipt;
    final attempted = inspection != null &&
        widget.runtime.directory.hasAttemptedReviewedClassStaff(widget.school, inspection);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Reviewed class staff assignment', style: Theme.of(context).textTheme.titleLarge),
        Text(scope),
        const SizedBox(height: 12),
        const Text('Use a known exact member identifier. This is stored assignment intent, not effective permission or attendance authority. No roster or member search is provided.'),
        const SizedBox(height: 12),
        TextField(
          controller: _subject,
          enabled: !_busy && review == null,
          maxLength: 255,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(labelText: 'Known member identifier'),
          onChanged: _changed,
        ),
        if (review == null) FilledButton(
          onPressed: _busy ? null : _inspect,
          child: const Text('Inspect exact assignment'),
        ),
        if (_busy) const Center(child: CircularProgressIndicator()),
        if (_notice != null) Semantics(liveRegion: true, child: Text(_notice!)),
        if (receipt != null) ...[
          const SizedBox(height: 12),
          Text(switch (receipt.disposition) {
            ReviewedClassStaffReceiptDisposition.recorded => 'Recorded transition verified.',
            ReviewedClassStaffReceiptDisposition.previouslyRecorded => 'Previously recorded transition verified.',
            ReviewedClassStaffReceiptDisposition.exactHistoricalCheck => 'Exact historical receipt verified.',
          }),
          Text('From revision ${receipt.expectedRevision}: ${receipt.expectedState.label}'),
          Text('Recorded result revision ${receipt.resultRevision}: ${receipt.desiredState.label}'),
          const Text('This is a historical receipt, not a current assignment or effective entitlement.'),
        ],
        if (inspection != null && review == null) ...[
          const SizedBox(height: 12),
          Text('Stored revision: ${inspection.revision}'),
          Text(inspection.state.label),
          if (attempted) const Text('This exact revision was already attempted in this account session. Do not resend.'),
          if (!attempted && !_busy)
            for (final desired in ClassStaffStoredState.values.where(
              (state) => state != inspection.state && widget.school.canReviewClassStaffState(state),
            ))
              OutlinedButton(onPressed: () => _choose(desired), child: Text('Review ${desired.label}')),
        ],
        if (review != null) ...[
          const SizedBox(height: 12),
          Text('Review exact transition: ${review.inspection.subject}'),
          Text('Expected revision ${review.inspection.revision}: ${review.inspection.state.label}'),
          Text('Proposed stored assignment: ${review.desired.label}'),
          if (review.mayCheckReceipt)
            FilledButton(
              onPressed: _busy ? null : () => _confirm(checkOnly: true),
              child: const Text('Check exact historical receipt'),
            )
          else
            FilledButton(
              onPressed: _busy ? null : () => _confirm(),
              child: const Text('Confirm reviewed transition'),
            ),
          TextButton(
            onPressed: _busy ? null : () => setState(() {
              _review = null;
              _inspection = null;
            }),
            child: const Text('Cancel review'),
          ),
        ],
      ],
    );
  }
}
