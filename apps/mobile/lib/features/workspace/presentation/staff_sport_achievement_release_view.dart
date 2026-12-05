part of 'workspace_screen.dart';

class _StaffSportAchievementReleaseView extends StatefulWidget {
  const _StaffSportAchievementReleaseView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffSportAchievementReleaseView> createState() =>
      _StaffSportAchievementReleaseViewState();
}

class _StaffSportAchievementReleaseViewState
    extends State<_StaffSportAchievementReleaseView> {
  late final int _epoch = widget.runtime.session.protectedReadEpoch;
  late final int _generation = widget.runtime.session.generation;
  StaffSportStudent? _student;
  StaffSportChoice? _selected;
  ReviewedSportAward? _review;
  CancelToken? _request;
  String? _status;
  bool _busy = false;
  bool _confirmed = false;

  bool get _current =>
      mounted &&
      widget.runtime.session.phase == SessionPhase.signedIn &&
      !widget.runtime.session.protectedReadsSuspended &&
      widget.runtime.session.protectedReadEpoch == _epoch &&
      widget.runtime.session.generation == _generation;

  void _resetReview() {
    _request?.cancel();
    _request = null;
    _selected = null;
    _review = null;
    _status = null;
    _busy = false;
    _confirmed = false;
  }

  bool _back() {
    if (_selected != null) {
      setState(_resetReview);
      return true;
    }
    if (_student != null) {
      setState(() {
        _resetReview();
        _student = null;
      });
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    _request?.cancel();
    super.dispose();
  }

  Future<void> _check(StaffSportStudent student, StaffSportChoice choice) async {
    if (!_current || !identical(student, _student) || _busy) return;
    _request?.cancel();
    final cancel = _request = CancelToken();
    setState(() {
      _selected = choice;
      _review = null;
      _status = null;
      _confirmed = false;
      _busy = true;
    });
    ReviewedSportAward? found;
    try {
      found = await widget.runtime.directory.checkStaffSportAward(
        widget.school, student, choice, cancel: cancel,
      );
    } catch (_) {
      // Never leave prior private review fields visible after a failed check.
    }
    if (!_current || !identical(_request, cancel)) return;
    setState(() {
      _review = found;
      _busy = false;
      _status = found == null ? 'This sports achievement could not be verified.' : null;
    });
  }

  Future<void> _release(StaffSportStudent student, ReviewedSportAward reviewed) async {
    if (!_current || _busy || !_confirmed || !identical(reviewed, _review)) return;
    _request?.cancel();
    final cancel = _request = CancelToken();
    setState(() {
      _review = null;
      _status = null;
      _confirmed = false;
      _busy = true;
    });
    String status;
    try {
      await widget.runtime.directory.releaseReviewedSportAward(
        widget.school, student, reviewed, cancel: cancel,
      );
      status = 'Released privately in Eduverse. No external notification was sent.';
    } on SportReleaseFailure catch (error) {
      status = switch (error.issue) {
        SportReleaseIssue.staleReview =>
          'The approved record changed. Check this exact achievement again.',
        SportReleaseIssue.alreadyAttempted =>
          'This revision cannot be sent again in this session. Check its recorded status.',
        SportReleaseIssue.unconfirmed =>
          'Release could not be confirmed. You can check this exact achievement without sending it again.',
      };
    } catch (_) {
      status = 'This sports achievement could not be released with current access.';
    }
    if (!_current || !identical(_request, cancel)) return;
    setState(() {
      _status = status;
      _busy = false;
    });
  }

  Widget _page(List<Widget> rows) =>
      _List(count: rows.length, item: (_, index) => rows[index]);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.runtime.session,
    builder: (context, _) {
      final school = widget.school;
      if (!_current || !school.canReleaseSportAchievements) {
        return const _Notice(
          'Sports achievement review closed',
          'Return to the school workspace to check your current access.',
        );
      }
      final directory = widget.runtime.directory;
      final student = _student;
      if (student == null) {
        return _WorkspacePager<StaffSportStudentsPage, StaffSportStudentsCursor>(
          load: (after, cancel) => directory.staffSportStudents(
            school, after: after, cancel: cancel,
          ),
          signOut: widget.runtime.session.signOut,
          errorTitle: 'Learner selection could not be verified',
          content: (page, number, first, next) => _page([
            _Heading('Release a sports achievement', school.displayName),
            const Text('Choose the exact learner. Only previously approved sports achievements are eligible.'),
            for (final learner in page.students)
              ListTile(
                title: Text(learner.displayName),
                subtitle: Text(learner.number),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() => _student = learner),
              ),
            _WorkspacePageStart(page: number, first: first, label: 'Refresh learners'),
            _WorkspacePageEnd(
              page: number,
              empty: page.students.isEmpty ? 'No learner records on this page.' : null,
              onNext: page.next == null ? null : () => next(page.next!),
            ),
          ]),
        );
      }
      final choice = _selected;
      final identity = '${student.displayName} · ${student.number} · ${school.displayName}';
      if (choice == null) {
        return _WorkspacePager<StaffSportAwardsPage, StaffSportCursor>(
          load: (after, cancel) => directory.staffApprovedSportAwards(
            school, student, after: after, cancel: cancel,
          ),
          signOut: widget.runtime.session.signOut,
          errorTitle: 'Approved sports achievements could not be verified',
          content: (page, number, first, next) => _page([
            _Heading('Approved sports achievements', identity),
            for (final award in page.awards)
              ListTile(
                title: Text(award.title),
                subtitle: const Text('Review this already approved achievement'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _check(student, award),
              ),
            _WorkspacePageStart(page: number, first: first, label: 'Refresh achievements'),
            _WorkspacePageEnd(
              page: number,
              empty: page.awards.isEmpty ? 'No approved sports achievements on this page.' : null,
              onNext: page.next == null ? null : () => next(page.next!),
            ),
          ]),
        );
      }
      if (_busy) return const _Busy();
      final award = _review;
      final status = _status;
      final dates = MaterialLocalizations.of(context);
      return _page([
        _Heading('Review sports achievement release', identity),
        if (status != null) Semantics(liveRegion: true, child: Text(status)),
        if (award != null) ...[
          Text(award.title, style: Theme.of(context).textTheme.titleLarge),
          Text('${award.year} · ${award.classLabel} · Section ${award.section}'),
          Text('Recorded on ${dates.formatFullDate(award.recordedOn)} (school date)'),
          Text(switch (award.state) {
            ReviewedSportState.approved => 'Current status: approved, not released',
            ReviewedSportState.released => 'Current status: released privately',
            ReviewedSportState.withdrawn => 'Current status: withdrawn',
          }),
          if (directory.canConfirmSportRelease(school, award)) ...[
            const Text('The achievement becomes visible only in authorized Eduverse recognition views.'),
            FilterChip(
              label: const Text('I reviewed this exact learner and achievement.'),
              selected: _confirmed,
              onSelected: (value) => setState(() => _confirmed = value),
            ),
            FilledButton(
              onPressed: _confirmed ? () => _release(student, award) : null,
              child: const Text('Release sports achievement'),
            ),
          ],
        ],
        OutlinedButton(
          onPressed: () => _check(student, choice),
          child: const Text('Check this achievement'),
        ),
      ]);
    },
  );
}
