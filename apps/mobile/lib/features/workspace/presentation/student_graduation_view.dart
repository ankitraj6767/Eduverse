part of 'workspace_screen.dart';

class _KnownStudentGraduationView extends StatefulWidget {
  const _KnownStudentGraduationView({
    super.key,
    required this.school,
    required this.student,
    required this.runtime,
  });

  final SchoolMembership school;
  final StudentPlacementLink student;
  final WorkspaceRuntime runtime;

  @override
  State<_KnownStudentGraduationView> createState() =>
      _KnownStudentGraduationViewState();
}

class _KnownStudentGraduationViewState
    extends State<_KnownStudentGraduationView> {
  final _cancel = CancelToken();
  late Future<(StudentGraduationRecord?, Object?)> _projection;
  StudentGraduationRecord? _releaseRecord;
  PrivateGraduationCancelReview? _cancelReview;
  PrivateGraduationCancellation? _cancelOutcome;
  bool _cancelWorking = false, _cancelUnavailable = false;

  Future<void> _reviewCancellation(StudentGraduationRecord record) async {
    if (_cancelWorking || _cancelOutcome != null) return;
    setState(() => _cancelWorking = true);
    try {
      final reviewed = await widget.runtime.directory
          .reviewPrivateGraduationCancellation(
            widget.school,
            widget.student,
            record,
            cancel: _cancel,
          );
      if (mounted && !_cancel.isCancelled) {
        setState(() => _cancelReview = reviewed);
      }
    } catch (_) {
      if (mounted && !_cancel.isCancelled) {
        setState(() => _cancelUnavailable = true);
      }
    } finally {
      if (mounted && !_cancel.isCancelled) {
        setState(() => _cancelWorking = false);
      }
    }
  }

  Future<void> _cancelDraft({required bool readOnly}) async {
    final reviewed = _cancelReview;
    if (reviewed == null ||
        _cancelWorking ||
        (readOnly
            ? _cancelOutcome != PrivateGraduationCancellation.unconfirmed
            : _cancelOutcome != null)) {
      return;
    }
    setState(() => _cancelWorking = true);
    final directory = widget.runtime.directory;
    final next = readOnly
        ? await directory.checkPrivateGraduationCancellation(
            widget.school,
            reviewed,
            cancel: _cancel,
          )
        : await directory.cancelReviewedPrivateGraduation(
            widget.school,
            reviewed,
            cancel: _cancel,
          );
    if (mounted && !_cancel.isCancelled) {
      setState(() {
        _cancelWorking = false;
        _cancelOutcome = next;
      });
    }
  }

  Widget _cancellationPane(BuildContext context) {
    final outcome = _cancelOutcome;
    if (_cancelWorking) return const _Busy();
    if (_cancelUnavailable ||
        outcome == PrivateGraduationCancellation.notSent) {
      return const _Notice(
        'This draft could not be reviewed for cancellation',
        'No new cancellation was sent from this review. Go back to the selected learner and reload the record.',
      );
    }
    if (outcome == PrivateGraduationCancellation.unconfirmed) {
      return _Notice(
        'Cancellation could not be confirmed',
        'You can check this same record without sending another cancellation.',
        actions: [
          ('Check recorded status', () => _cancelDraft(readOnly: true)),
        ],
      );
    }
    if (outcome != null) {
      return _Notice(
        'Draft cancellation recorded',
        outcome == PrivateGraduationCancellation.cancelled
            ? 'This exact private draft was cancelled. Enrollment, placements and attendance were not changed.'
            : 'The exact record is now cancelled. This status check did not send a change.',
      );
    }
    final review = _cancelReview!;
    final date = MaterialLocalizations.of(
      context,
    ).formatFullDate(review.draftedOn);
    return _Notice(
      'Confirm draft cancellation',
      'Cancel only this private draft: ${review.academicYearLabel} · '
          '${review.classLabel}${review.section.isEmpty ? '' : ' · Section ${review.section}'} · '
          'drafted on $date (school date). It will not be released or deleted, and '
          'enrollment, placements and attendance will not change.',
      actions: [
        ('Cancel this private draft', () => _cancelDraft(readOnly: false)),
        ('Keep this draft', () => setState(() => _cancelReview = null)),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    _loadProjection();
  }

  void _loadProjection() {
    _projection =
        Future<StudentGraduationRecord?>.sync(
          () => widget.runtime.directory.graduationForKnownStudent(
            widget.school,
            widget.student,
            cancel: _cancel,
          ),
        ).then<(StudentGraduationRecord?, Object?)>(
          (value) => (value, null),
          onError: (Object error, StackTrace _) => (null, error),
        );
  }

  @override
  void dispose() {
    _cancel.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _projection,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const _Busy();
      }
      final (record, error) = snapshot.requireData;
      if (error != null) {
        final kind = error is DirectoryFailure ? error.kind : null;
        return Semantics(
          liveRegion: true,
          child: switch (kind) {
            DirectoryFailureKind.signInRequired => _Notice(
              'Your session is no longer accepted',
              'Sign out before reviewing any private school records.',
              actions: [('Sign out', widget.runtime.session.signOut)],
            ),
            DirectoryFailureKind.forbidden => const _Notice(
              'Graduation record access is unavailable',
              'Access could not be verified for this school and selection.',
            ),
            _ => const _Notice(
              'Graduation record could not be loaded',
              'Go back to the selected student to leave this view.',
            ),
          },
        );
      }
      if (_releaseRecord case final selected?) {
        return _PrivateGraduationReleaseView(
          school: widget.school, runtime: widget.runtime, student: widget.student,
          record: selected, close: () => setState(() {
            _releaseRecord = null;
            _loadProjection();
          }),
        );
      }
      if (_cancelWorking || _cancelUnavailable || _cancelReview != null) {
        return _cancellationPane(context);
      }
      final mayReview =
          record != null &&
          !record.released &&
          widget.school.canReviewPrivateGraduationCancellation;
      final mayRelease = record != null && !record.released &&
          widget.school.canReviewPrivateGraduationRelease;
      final released = record?.releasedOn;
      final format = MaterialLocalizations.of(context).formatFullDate;
      return _List(
        count: record == null ? 3 : 7 + (mayReview ? 1 : 0) + (mayRelease ? 1 : 0),
        item: (_, index) => switch (index) {
          0 => _Heading('Graduation record', widget.school.displayName),
          1 => const Text(
            'Historical record only. It does not change enrollment, placements or attendance and is not a credential.',
          ),
          2 => Semantics(
            liveRegion: true,
            child: Text(
              record == null
                  ? 'No current graduation record is available.'
                  : record.released
                  ? 'Released record'
                  : 'Draft record · Not released',
            ),
          ),
          3 => Text('Recorded academic year: ${record!.academicYearLabel}'),
          4 => Text(
            record!.section.trim().isEmpty
                ? 'Recorded class: ${record.classLabel}'
                : 'Recorded class: ${record.classLabel} · Section ${record.section}',
          ),
          5 => Text('Drafted on: ${format(record!.draftedOn)} (school date)'),
          7 when mayReview => OutlinedButton(
            onPressed: () => _reviewCancellation(record),
            child: const Text('Review cancellation of this draft'),
          ),
          7 || 8 => OutlinedButton(
            onPressed: () => setState(() => _releaseRecord = record),
            child: const Text('Review independent release of this draft'),
          ),
          _ =>
            released == null
                ? const SizedBox.shrink()
                : Text('Released on: ${format(released)} (school date)'),
        },
      );
    },
  );
}
