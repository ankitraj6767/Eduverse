part of 'workspace_screen.dart';

class _AnnouncementsEntryView extends StatelessWidget {
  const _AnnouncementsEntryView({
    required this.school,
    required this.runtime,
    required this.open,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final void Function(MemberAnnouncementsAccess, {required bool guardian}) open;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<MemberAnnouncementsAccess, Never>(
        load: (_, cancel) =>
            runtime.directory.announcementsAccess(school, cancel: cancel),
        signOut: runtime.session.signOut,
        errorTitle: 'Notice access could not be verified',
        content: (access, _, _, _) => _List(
          count: 3,
          item: (_, index) => switch (index) {
            0 => _Heading(
              'School notices',
              '${school.displayName} · Published notices',
            ),
            1 => Card(
              child: ListTile(
                title: const Text('Notices for my account'),
                subtitle: const Text(
                  'School-wide notices and any class notices shared with you.',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(access, guardian: false),
              ),
            ),
            _ => Card(
              child: ListTile(
                title: const Text('Notices for a linked child'),
                subtitle: const Text('Choose a child linked to your account.'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(access, guardian: true),
              ),
            ),
          },
        ),
      );
}

class _AnnouncementChildrenView extends StatelessWidget {
  const _AnnouncementChildrenView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.select,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final MemberAnnouncementsAccess access;
  final ValueChanged<AnnouncementChild> select;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<AnnouncementChildrenPage, AnnouncementChildCursor>(
        load: (after, cancel) => runtime.directory.announcementChildren(
          school,
          access,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Linked notice access could not be verified',
        content: (data, page, first, next) => _List(
          count: data.children.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Choose a linked child',
                '${school.displayName} · Notices',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh linked children',
              );
            }
            if (index == data.children.length + 2) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.children.isEmpty
                    ? (page == 1
                          ? 'No active children are linked to this account.'
                          : 'No more linked children were found.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final child = data.children[index - 2];
            return Card(
              child: ListTile(
                title: Text(child.displayName),
                subtitle: const Text('View published notices'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => select(child),
              ),
            );
          },
        ),
      );
}

class _MemberAnnouncementsView extends StatefulWidget {
  const _MemberAnnouncementsView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.child,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final MemberAnnouncementsAccess access;
  final AnnouncementChild? child;

  @override
  State<_MemberAnnouncementsView> createState() =>
      _MemberAnnouncementsViewState();
}

class _MemberAnnouncementsViewState extends State<_MemberAnnouncementsView> {
  MemberAnnouncement? _selection;
  ({MemberAnnouncementCursor after, int page})? _linkedOrigin;
  Object _linkedListContext = Object();

  bool _returnToNotices() {
    if (_selection == null) return false;
    setState(() => _selection = null);
    return true;
  }

  @override
  void didUpdateWidget(covariant _MemberAnnouncementsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.school.id != widget.school.id ||
        !identical(oldWidget.access, widget.access) ||
        !identical(oldWidget.child, widget.child) ||
        (widget.child != null &&
            (!identical(oldWidget.runtime, widget.runtime) ||
                !identical(oldWidget.school, widget.school)))) {
      _selection = null;
      _linkedOrigin = null;
      _linkedListContext = Object();
    }
  }

  Widget _selectedNotice(
    AnnouncementChild? child,
    MemberAnnouncement selected,
  ) {
    final school = widget.school;
    final runtime = widget.runtime;
    final access = widget.access;
    return _AcademicBrowse<MemberAnnouncement>(
      key: ObjectKey(selected),
      title: child == null
          ? 'Check notice for my account'
          : 'Check class notice',
      subtitle: school.displayName,
      empty: child == null
          ? 'This notice could not be verified as visible to your account.'
          : 'This exact class notice could not be verified as currently visible.',
      load: (cancel) async {
        try {
          final fresh = child == null
              ? await runtime.directory.recheckOwnClassNotice(
                  school,
                  access,
                  selected,
                  cancel: cancel,
                )
              : await runtime.directory.recheckLinkedClassNotice(
                  school,
                  access,
                  child,
                  selected,
                  cancel: cancel,
                );
          return [?fresh];
        } on DirectoryFailure catch (error) {
          if (child != null &&
              mounted &&
              !cancel.isCancelled &&
              identical(_selection, selected) &&
              identical(widget.school, school) &&
              identical(widget.runtime, runtime) &&
              identical(widget.access, access) &&
              identical(widget.child, child) &&
              (error.kind == DirectoryFailureKind.forbidden ||
                  error.kind == DirectoryFailureKind.signInRequired)) {
            _linkedOrigin = null;
          }
          rethrow;
        }
      },
      signOut: runtime.session.signOut,
      refreshLabel: child == null
          ? 'Recheck notice for my account'
          : 'Recheck this class notice',
      headerAction: Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton(
          onPressed: _returnToNotices,
          child: const Text('Back to notices'),
        ),
      ),
      row: (_, fresh) => Card(
        child: ListTile(title: Text(fresh.title), subtitle: Text(fresh.body)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final child = widget.child;
    final selected = _selection;
    if (selected != null) {
      return _selectedNotice(child, selected);
    }
    final access = widget.access;
    return _WorkspacePager<MemberAnnouncementsPage, MemberAnnouncementCursor>(
      key: child == null ? null : ObjectKey(_linkedListContext),
      initialPosition: child == null ? null : _linkedOrigin,
      load: (after, cancel) => runtime.directory.memberAnnouncements(
        school,
        access,
        child: child,
        after: after,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'School notices could not be loaded',
      content: (data, page, first, next) => _List(
        count: data.notices.length + 3,
        item: (context, index) {
          if (index == 0) {
            final name = data.verifiedChildName;
            return _Heading(
              'Published notices',
              name == null
                  ? school.displayName
                  : '${school.displayName} · $name',
            );
          }
          if (index == 1) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh notices',
            );
          }
          if (index == data.notices.length + 2) {
            return _WorkspacePageEnd(
              page: page,
              empty: data.notices.isEmpty
                  ? (page == 1
                        ? 'No published notices are available for this account.'
                        : 'No more published notices were found.')
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          }
          final notice = data.notices[index - 2];
          final date = MaterialLocalizations.of(context)
              .formatFullDate(notice.publishedAt.toLocal());
          return Card(
            child: ExpansionTile(
              title: Text(notice.title),
              subtitle: Text(
                '${notice.audience.label}\nPublished (device date): $date',
              ),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              childrenPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(notice.body),
                ),
                if (notice.audience == NoticeAudience.schoolClass)
                  OutlinedButton(
                    onPressed: () => setState(() {
                      final after = data.linkedSourceCursor;
                      _linkedOrigin = child != null && page > 1 && after != null
                          ? (after: after, page: page)
                          : null;
                      _selection = notice;
                    }),
                    child: Text(
                      child == null
                          ? 'Check notice for my account'
                          : 'Check this class notice',
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
