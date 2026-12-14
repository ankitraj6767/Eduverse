part of 'workspace_screen.dart';

class _StaffClassAnnouncementsView extends StatefulWidget {
  const _StaffClassAnnouncementsView({
    super.key,
    required this.school,
    required this.assigned,
    required this.runtime,
  });

  final SchoolMembership school;
  final AssignedClass assigned;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffClassAnnouncementsView> createState() =>
      _StaffClassAnnouncementsViewState();
}

class _StaffClassAnnouncementsViewState
    extends State<_StaffClassAnnouncementsView> {
  late final int _epoch = widget.runtime.session.protectedReadEpoch;
  StaffClassNoticeChoice? _choice;
  StaffClassNotice? _exact;
  CancelToken? _request;
  bool _busy = false;
  bool _confirm = false;
  String? _result;

  bool get _current =>
      mounted &&
      widget.runtime.session.phase == SessionPhase.signedIn &&
      !widget.runtime.session.protectedReadsSuspended &&
      widget.runtime.session.protectedReadEpoch == _epoch;

  bool _back() {
    if (_choice == null) return false;
    _request?.cancel();
    setState(() {
      _choice = null;
      _exact = null;
      _busy = false;
      _confirm = false;
      _result = null;
    });
    return true;
  }

  @override
  void dispose() {
    _request?.cancel();
    super.dispose();
  }

  Future<void> _check(StaffClassNoticeChoice choice) async {
    if (!_current) return;
    _request?.cancel();
    final cancel = _request = CancelToken();
    setState(() {
      _choice = choice;
      _exact = null;
      _confirm = false;
      _busy = true;
      _result = null;
    });
    StaffClassNotice? exact;
    try {
      exact = await widget.runtime.directory.checkStaffClassNotice(
        widget.school,
        widget.assigned,
        choice,
        cancel: cancel,
      );
    } catch (_) {
      // Do not retain an older copy of the notice when this check fails.
    }
    if (cancel.isCancelled || !_current) return;
    setState(() {
      _exact = exact;
      _busy = false;
      _result = exact == null ? 'This announcement could not be verified.' : null;
    });
  }

  Future<void> _publish(StaffClassNotice reviewed) async {
    if (!_current || _busy || !_confirm || !identical(_exact, reviewed)) return;
    final cancel = _request = CancelToken();
    setState(() {
      _busy = true;
      _confirm = false;
      _exact = null;
    });
    String result;
    try {
      await widget.runtime.directory.publishReviewedStaffClassNotice(
        widget.school,
        widget.assigned,
        reviewed,
        cancel: cancel,
      );
      result = 'Published in Eduverse. No external notification was sent.';
    } on ClassNoticePublicationFailure catch (failure) {
      result = switch (failure.issue) {
        ClassNoticePublicationIssue.stale =>
          'The draft changed. Check this announcement and review its latest text.',
        ClassNoticePublicationIssue.alreadyAttempted =>
          'This draft revision has already been attempted. Check its current status.',
        ClassNoticePublicationIssue.unconfirmed =>
          'Publication could not be confirmed. Check this exact announcement without sending it again.',
      };
    } catch (_) {
      result = 'Publication could not be confirmed for this class.';
    }
    if (cancel.isCancelled || !_current) return;
    setState(() {
      _busy = false;
      _result = result;
    });
  }

  String get _audience =>
      '${widget.school.displayName} · ${widget.assigned.label} · '
      'Section ${widget.assigned.section} · ${widget.assigned.yearLabel}';

  Widget _page(List<Widget> rows) =>
      _List(count: rows.length, item: (_, index) => rows[index]);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.runtime.session,
    builder: (_, _) {
      if (!_current) {
        return const _Notice(
          'Class announcement review closed',
          'Return to My classes and choose the class again to review current access.',
        );
      }
      final choice = _choice;
      final school = widget.school;
      final assigned = widget.assigned;
      final directory = widget.runtime.directory;
      if (choice == null) {
        return _WorkspacePager<StaffClassNoticePage, StaffClassNoticeCursor>(
          load: (after, cancel) => directory.staffClassNoticeDrafts(
            school,
            assigned,
            after: after,
            cancel: cancel,
          ),
          signOut: widget.runtime.session.signOut,
          errorTitle: 'Class drafts could not be verified',
          content: (page, number, first, next) => _page([
            _Heading('Class announcement drafts', _audience),
            const Text(
              'Review an existing draft. Use the web workspace to create or edit drafts.',
            ),
            for (final row in page.drafts)
              ListTile(
                title: Text(row.title),
                subtitle: const Text('Review class draft'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _check(row),
              ),
            _WorkspacePageStart(
              page: number,
              first: first,
              label: 'Refresh drafts',
            ),
            _WorkspacePageEnd(
              page: number,
              empty: page.drafts.isEmpty ? 'No drafts on this page.' : null,
              onNext: page.next == null ? null : () => next(page.next!),
            ),
          ]),
        );
      }
      if (_busy) return const _Busy();
      final exact = _exact;
      final result = _result;
      final publishedAt = exact?.firstPublishedAt;
      final firstPublishedAt = publishedAt
          ?.toUtc()
          .toIso8601String()
          .replaceFirst('T', ' ')
          .replaceFirst('Z', ' UTC');
      final canPublish = exact != null &&
          directory.canOfferStaffClassPublication(school, assigned, exact);
      return _page([
        _Heading('Review class announcement', _audience),
        if (result != null)
          Semantics(liveRegion: true, child: Text(result)),
        if (exact != null) ...[
          Text(switch (exact.state) {
            StaffClassNoticeState.draft => 'Current status: private draft',
            StaffClassNoticeState.published => 'Current status: published in Eduverse',
            StaffClassNoticeState.withdrawn => 'Current status: withdrawn',
          }),
          if (firstPublishedAt != null)
            Text('First published in Eduverse: $firstPublishedAt'),
          Text(exact.title, style: Theme.of(context).textTheme.titleLarge),
          Text(exact.body),
          if (canPublish) ...[
            const Text(
              'Only this class is selected. Publishing shows the notice in Eduverse; it does not send external notifications.',
            ),
            FilterChip(
              label: const Text('I reviewed this exact announcement and class.'),
              selected: _confirm,
              onSelected: (checked) => setState(() => _confirm = checked),
            ),
            FilledButton(
              onPressed: _confirm ? () => _publish(exact) : null,
              child: const Text('Publish class announcement'),
            ),
          ] else if (exact.state == StaffClassNoticeState.draft)
            const Text('This draft revision cannot be sent again in this session.'),
        ],
        OutlinedButton(
          onPressed: () => _check(choice),
          child: const Text('Check this announcement'),
        ),
      ]);
    },
  );
}
