part of 'workspace_screen.dart';

class _HostelEntryView extends StatelessWidget {
  const _HostelEntryView({
    required this.school,
    required this.runtime,
    required this.open,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final void Function(MemberHostelAccess, {required bool guardian}) open;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<MemberHostelAccess, Never>(
        load: (_, cancel) =>
            runtime.directory.hostelAccess(school, cancel: cancel),
        signOut: runtime.session.signOut,
        errorTitle: 'Hostel access could not be verified',
        content: (access, _, _, _) => _List(
          count: 3,
          item: (_, index) => switch (index) {
            0 => _Heading(
              'Hostel allocation',
              '${school.displayName} · Current boarding bed',
            ),
            1 => Card(
              child: ListTile(
                title: const Text('My boarding bed'),
                subtitle: const Text('View your current allocation.'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(access, guardian: false),
              ),
            ),
            _ => Card(
              child: ListTile(
                title: const Text('Linked child’s boarding bed'),
                subtitle: const Text('Choose a child linked to your account.'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(access, guardian: true),
              ),
            ),
          },
        ),
      );
}

class _HostelChildrenView extends StatelessWidget {
  const _HostelChildrenView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.select,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final MemberHostelAccess access;
  final ValueChanged<HostelChild> select;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<HostelChildrenPage, HostelChildCursor>(
        load: (after, cancel) => runtime.directory.hostelChildren(
          school,
          access,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Linked hostel access could not be verified',
        content: (data, page, first, next) => _List(
          count: data.children.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Choose a linked child',
                '${school.displayName} · Hostel allocation',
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
                          ? 'No active children are linked to your account.'
                          : 'No more linked children were found.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final child = data.children[index - 2];
            return Card(
              child: ListTile(
                title: Text(child.displayName),
                subtitle: const Text('View current allocation'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => select(child),
              ),
            );
          },
        ),
      );
}

class _MemberHostelAllocationView extends StatelessWidget {
  const _MemberHostelAllocationView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.child,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final MemberHostelAccess access;
  final HostelChild? child;

  @override
  Widget build(
    BuildContext context,
  ) => _WorkspacePager<({MemberHostelAllocation? allocation}), Never>(
    load: (_, cancel) async => (
      allocation: await runtime.directory.memberHostelAllocation(
        school,
        access,
        child: child,
        cancel: cancel,
      ),
    ),
    signOut: runtime.session.signOut,
    errorTitle: 'Boarding bed could not be loaded',
    content: (data, page, first, _) => _List(
      count: 3,
      item: (context, index) {
        if (index == 0) {
          return _Heading(
            child == null ? 'My boarding bed' : 'Linked child’s boarding bed',
            school.displayName,
          );
        }
        if (index == 1) {
          return _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh allocation',
          );
        }
        final assignment = data.allocation;
        if (assignment == null) {
          return Semantics(
            liveRegion: true,
            child: const Text('A current bed allocation is not available.'),
          );
        }
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Text('Building: ${assignment.buildingLabel}'),
                Text('Room: ${assignment.roomLabel}'),
                Text('Bed: ${assignment.bedCode}'),
                Text(
                  'Allocated on: ${MaterialLocalizations.of(context).formatFullDate(assignment.allocatedOn)} (school date)',
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
