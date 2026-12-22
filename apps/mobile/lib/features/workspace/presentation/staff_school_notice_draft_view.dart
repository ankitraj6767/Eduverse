part of 'workspace_screen.dart';

class _StaffSchoolNoticeDraftView extends StatefulWidget {
  const _StaffSchoolNoticeDraftView({
    super.key,
    required this.school,
    required this.runtime,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffSchoolNoticeDraftView> createState() =>
      _StaffSchoolNoticeDraftViewState();
}

class _StaffSchoolNoticeDraftViewState
    extends State<_StaffSchoolNoticeDraftView> {
  final _life = CancelToken();
  final _reference = TextEditingController();
  final _title = TextEditingController();
  final _body = TextEditingController();
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  StaffSchoolNoticeDraft? _draft;
  ReviewedSchoolNoticeDraft? _review;
  SchoolNoticeDraftOutcome? _outcome;
  ReviewedSchoolNoticePublication? _publication;
  SchoolNoticePublicationResult? _publicationResult;
  bool _cannotReviewPublication = false;
  ReviewedSchoolNoticeWithdrawal? _withdrawal;
  SchoolNoticeWithdrawalOutcome? _withdrawalOutcome;

  bool get _isSavedText {
    final draft = _draft;
    return draft != null &&
        _title.text == draft.title &&
        _body.text == draft.body;
  }

  bool _lookupFailed = false, _cannotReview = false, _busy = false;

  bool get _current =>
      mounted &&
      !_life.isCancelled &&
      identical(_school, widget.school) &&
      identical(_runtime, widget.runtime) &&
      _school.canEditSchoolNoticeDraft &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  @override
  void dispose() {
    _life.cancel();
    _reference.dispose();
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    if (!_current || _busy || _draft != null) return;
    final reference = _reference.text;
    setState(() {
      _busy = true;
      _lookupFailed = false;
    });
    try {
      final draft = await _runtime.directory.openKnownSchoolNoticeDraft(
        _school,
        reference,
        cancel: _life,
      );
      if (!_current) return;
      setState(() {
        _draft = draft;
        _reference.clear();
        _title.text = draft.title;
        _body.text = draft.body;
      });
    } catch (_) {
      if (_current) setState(() => _lookupFailed = true);
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  Future<void> _prepare() async {
    final draft = _draft;
    if (!_current || _busy || draft == null || _outcome != null) return;
    setState(() {
      _busy = true;
      _cannotReview = false;
    });
    try {
      final confirmed = await _runtime.directory.reviewSchoolNoticeDraftEdit(
        _school,
        draft,
        _title.text,
        _body.text,
        cancel: _life,
      );
      if (_current) setState(() => _review = confirmed);
    } on DirectoryFailure catch (error) {
      if (!_current) return;
      setState(() {
        if (error.kind == DirectoryFailureKind.forbidden ||
            error.kind == DirectoryFailureKind.signInRequired) {
          _outcome = SchoolNoticeDraftOutcome.denied;
        } else {
          _cannotReview = true;
        }
      });
    } catch (_) {
      if (_current) setState(() => _cannotReview = true);
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  Future<void> _apply({required bool check}) async {
    final reviewed = _review;
    if (!_current ||
        _busy ||
        reviewed == null ||
        (check
            ? _outcome != SchoolNoticeDraftOutcome.unconfirmed
            : _outcome != null)) {
      return;
    }
    setState(() => _busy = true);
    final directory = _runtime.directory;
    final outcome = await (check
        ? directory.checkReviewedSchoolNoticeDraft(
            _school,
            reviewed,
            cancel: _life,
          )
        : directory.saveReviewedSchoolNoticeDraft(
            _school,
            reviewed,
            cancel: _life,
          ));
    if (!_current) return;
    setState(() {
      _busy = false;
      _outcome = outcome;
    });
  }

  Future<void> _preparePublication() async {
    final draft = _draft;
    if (!_current || _busy || !_isSavedText || draft == null) return;
    setState(() {
      _busy = true;
      _cannotReviewPublication = false;
    });
    try {
      final fresh = await _runtime.directory.reviewSchoolNoticePublication(
        _school,
        draft,
        cancel: _life,
      );
      if (_current && _isSavedText) setState(() => _publication = fresh);
    } on DirectoryFailure catch (error) {
      if (!_current) return;
      setState(() {
        if (error.kind == DirectoryFailureKind.forbidden ||
            error.kind == DirectoryFailureKind.signInRequired) {
          _publicationResult = (
            outcome: SchoolNoticePublicationOutcome.denied,
            publishedAt: null,
          );
        } else {
          _cannotReviewPublication = true;
        }
      });
    } catch (_) {
      if (_current) setState(() => _cannotReviewPublication = true);
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  Future<void> _applyPublication({required bool check}) async {
    final reviewed = _publication;
    if (!_current ||
        _busy ||
        reviewed == null ||
        (check
            ? _publicationResult?.outcome !=
                  SchoolNoticePublicationOutcome.unconfirmed
            : _publicationResult != null || !_isSavedText)) {
      return;
    }
    setState(() => _busy = true);
    final directory = _runtime.directory;
    final outcome = await (check
        ? directory.checkReviewedSchoolNoticePublication(
            _school,
            reviewed,
            cancel: _life,
          )
        : directory.publishReviewedSchoolNotice(
            _school,
            reviewed,
            cancel: _life,
          ));
    if (!_current) return;
    setState(() {
      _busy = false;
      _publicationResult = outcome;
    });
  }

  Widget? _publicationView() {
    final result = _publicationResult;
    final outcome = result?.outcome;
    final reviewed = _publication;
    if (outcome != null) {
      final (heading, detail) = switch (outcome) {
        SchoolNoticePublicationOutcome.published => (
          'Published in Eduverse',
          'This announcement was published to the school-wide audience. No notification was sent.',
        ),
        SchoolNoticePublicationOutcome.observed => (
          'This exact school-wide notice is published',
          'This was a read-only check. It does not identify which request published the notice.',
        ),
        SchoolNoticePublicationOutcome.unconfirmed => (
          'Publication could not be confirmed',
          'Check the same school-wide notice without sending another publication request.',
        ),
        SchoolNoticePublicationOutcome.denied => (
          'This exact school-wide notice is unavailable',
          'Current access could not be verified. No text or result is shown.',
        ),
        SchoolNoticePublicationOutcome.notSent => (
          'No new publication request was sent',
          'The reviewed draft changed or this revision was already attempted.',
        ),
      };
      final publishedAt = result?.publishedAt;
      final utc = publishedAt
          ?.toUtc()
          .toIso8601String()
          .replaceFirst('T', ' ')
          .replaceFirst('Z', ' UTC');
      return _Notice(
        heading,
        utc != null &&
                (outcome == SchoolNoticePublicationOutcome.published ||
                    outcome == SchoolNoticePublicationOutcome.observed)
            ? '$detail\nRecorded publication time: $utc.'
            : detail,
        actions: [
          if (outcome == SchoolNoticePublicationOutcome.unconfirmed &&
              reviewed != null)
            ('Check this exact notice', () => _applyPublication(check: true)),
        ],
      );
    }
    if (reviewed == null) return null;
    return _List(
      count: 5,
      item: (_, index) => switch (index) {
        0 => const _Heading(
          'Review school-wide publication',
          'Audience: school-wide. This publishes the exact saved text in Eduverse only. No notification will be sent.',
        ),
        1 => Text(reviewed.title),
        2 => Text(reviewed.body),
        3 => FilledButton(
          onPressed: () => _applyPublication(check: false),
          child: const Text('Publish in Eduverse'),
        ),
        _ => OutlinedButton(
          onPressed: () => setState(() => _publication = null),
          child: const Text('Cancel publication review'),
        ),
      },
    );
  }

  Future<void> _lookupWithdrawal() async {
    if (!_current || _busy || _draft != null) return;
    final reference = _reference.text;
    setState(() { _busy = true; _lookupFailed = false; _reference.clear(); });
    try {
      final review = await _runtime.directory.reviewKnownSchoolNoticeWithdrawal(_school, reference, cancel: _life);
      if (_current) setState(() => _withdrawal = review);
    } catch (_) {
      if (_current) setState(() => _lookupFailed = true);
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }
  Future<void> _applyWithdrawal({required bool check}) async {
    final review = _withdrawal;
    if (!_current || _busy || review == null ||
        (check ? _withdrawalOutcome != SchoolNoticeWithdrawalOutcome.uncertain : _withdrawalOutcome != null)) {
      return;
    }
    setState(() => _busy = true);
    final outcome = check
      ? await _runtime.directory.checkSchoolNoticeWithdrawal(_school, review, cancel: _life)
      : await _runtime.directory.confirmSchoolNoticeWithdrawal(_school, review, cancel: _life);
    if (!_current) return;
    setState(() {
      _busy = false;
      _withdrawalOutcome = outcome;
      if (outcome != SchoolNoticeWithdrawalOutcome.uncertain) _withdrawal = null;
    });
  }
  Widget? _withdrawalView() {
    final outcome = _withdrawalOutcome, review = _withdrawal;
    if (outcome != null) {
      final text = switch (outcome) {
        SchoolNoticeWithdrawalOutcome.notSent => 'No new withdrawal request was sent.',
        SchoolNoticeWithdrawalOutcome.uncertain => 'Withdrawal could not be confirmed. Check this exact notice without resending.',
        SchoolNoticeWithdrawalOutcome.recorded => 'The exact reviewed school-wide withdrawal and matching read-back were verified.',
        SchoolNoticeWithdrawalOutcome.observed => 'The exact next withdrawn revision was observed. This does not identify which request recorded it.',
      };
      return _Notice('School-wide withdrawal', text, actions: [
        if (outcome == SchoolNoticeWithdrawalOutcome.uncertain && review != null)
          ('Check exact school-wide withdrawal', () => _applyWithdrawal(check: true)),
      ]);
    }
    if (review == null) return null;
    return _List(count: 6, item: (_, index) => switch(index) {
      0 => const _Heading('Review exact school-wide withdrawal', 'This changes only the selected notice in Eduverse. No external notification or delivery status is implied.'),
      1 => Text(review.title),
      2 => Text(review.body),
      3 => Text('Recorded publication: ${review.publishedAt.toUtc().toIso8601String()}'),
      4 => FilledButton(onPressed: () => _applyWithdrawal(check: false), child: const Text('Confirm school-wide withdrawal')),
      _ => OutlinedButton(onPressed: () => setState(() => _withdrawal = null), child: const Text('Cancel withdrawal review')),
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    if (_busy) return const _Busy();
    final withdrawal = _withdrawalView();
    if (withdrawal != null) return withdrawal;
    final publication = _publicationView();
    if (publication != null) return publication;
    final outcome = _outcome;
    final reviewed = _review;
    if (outcome != null) {
      final (heading, detail) = switch (outcome) {
        SchoolNoticeDraftOutcome.saved => (
          'Private draft edit saved',
          'Only the school-wide draft was edited. Nothing was published or sent.',
        ),
        SchoolNoticeDraftOutcome.observed => (
          'These exact changes are recorded on the private draft',
          'This was a read-only check. It does not identify which request saved the changes.',
        ),
        SchoolNoticeDraftOutcome.unconfirmed => (
          'Draft edit could not be confirmed',
          'Your text is kept in this review. You can check the same draft without sending another edit.',
        ),
        SchoolNoticeDraftOutcome.denied => (
          'This exact school-wide draft is unavailable',
          'Current access could not be verified. No record or result is shown.',
        ),
        SchoolNoticeDraftOutcome.notSent => (
          'The reviewed draft changed',
          'No new edit was sent from this review. Reopen the current draft before making a new review.',
        ),
      };
      return _Notice(
        heading,
        detail,
        actions: [
          if (outcome == SchoolNoticeDraftOutcome.unconfirmed &&
              reviewed != null)
            ('Check this exact draft', () => _apply(check: true)),
        ],
      );
    }
    if (reviewed != null) {
      return _List(
        count: 5,
        item: (_, index) => switch (index) {
          0 => const _Heading(
            'Review private school-wide draft',
            'Nothing will be published or sent.',
          ),
          1 => Text(reviewed.title),
          2 => Text(reviewed.body),
          3 => FilledButton(
            onPressed: () => _apply(check: false),
            child: const Text('Confirm private draft edit'),
          ),
          _ => OutlinedButton(
            onPressed: () => setState(() => _review = null),
            child: const Text('Keep editing draft text'),
          ),
        },
      );
    }
    if (_draft == null) {
      return _List(
        count: 5,
        item: (_, index) => switch (index) {
          0 => const _Heading(
            'Edit a known school-wide draft',
            'Private drafts only',
          ),
          1 => TextField(
            controller: _reference,
            maxLength: 36,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Existing draft reference',
            ),
            onSubmitted: (_) => _lookup(),
          ),
          2 => FilledButton(
            onPressed: _lookup,
            child: const Text('Open exact private draft'),
          ),
          3 => OutlinedButton(onPressed: _lookupWithdrawal,
            child: const Text('Review exact published notice withdrawal')),
          _ =>
            _lookupFailed
                ? const Text(
                    'This exact school-wide draft could not be verified.',
                  )
                : const Text(
                    'Use the exact draft reference already available in the school staff workspace.',
                  ),
        },
      );
    }
    return _List(
      count: 6,
      item: (_, index) => switch (index) {
        0 => const _Heading(
          'Edit private draft text',
          'School-wide draft only · Not published',
        ),
        1 => TextField(
          controller: _title,
          onChanged: (_) => setState(() {}),
          maxLength: 160,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(labelText: 'Draft title'),
        ),
        2 => TextField(
          controller: _body,
          onChanged: (_) => setState(() {}),
          maxLength: 8000,
          minLines: 3,
          maxLines: 8,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(labelText: 'Draft text'),
        ),
        3 => FilledButton(
          onPressed: _prepare,
          child: const Text('Review draft edit'),
        ),
        4 => OutlinedButton(
          onPressed: _isSavedText ? _preparePublication : null,
          child: const Text('Review school-wide publication'),
        ),
        _ =>
          _cannotReviewPublication
              ? const Text(
                  'The exact saved school-wide draft could not be verified. No publication request was sent.',
                )
              : _cannotReview
              ? const Text(
                  'The exact draft or proposed plain text could not be verified. No edit was sent.',
                )
              : const Text(
                  'This does not change the audience, publish the draft or send a notification.',
                ),
      },
    );
  }
}
