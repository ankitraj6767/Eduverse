part of 'workspace_screen.dart';

class _TransportEntryView extends StatelessWidget {
  const _TransportEntryView({
    required this.school,
    required this.runtime,
    required this.open,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final void Function(
    MemberTransportAccess, {
    required bool guardian,
    required bool history,
  })
  open;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<MemberTransportAccess, Never>(
        load: (_, cancel) =>
            runtime.directory.transportAccess(school, cancel: cancel),
        signOut: runtime.session.signOut,
        errorTitle: 'Transport access could not be verified',
        content: (access, _, _, _) => _List(
          count: 5,
          item: (_, index) => switch (index) {
            0 => _Heading(
              'School transport',
              '${school.displayName} · Schedules and recorded trips',
            ),
            1 => Card(
              child: ListTile(
                title: const Text('My assigned stop'),
                subtitle: const Text('Check your school transport schedule.'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(access, guardian: false, history: false),
              ),
            ),
            2 => Card(
              child: ListTile(
                title: const Text('Linked child’s assigned stop'),
                subtitle: const Text('Choose a child linked to your account.'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(access, guardian: true, history: false),
              ),
            ),
            3 => Card(
              child: ListTile(
                title: const Text('My recorded trips'),
                subtitle: const Text(
                  'Check your records for one school service date.',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(access, guardian: false, history: true),
              ),
            ),
            _ => Card(
              child: ListTile(
                title: const Text('Linked child’s recorded trips'),
                subtitle: const Text(
                  'Choose a linked child and school service date.',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(access, guardian: true, history: true),
              ),
            ),
          },
        ),
      );
}

class _TransportChildrenView extends StatelessWidget {
  const _TransportChildrenView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.select,
    required this.history,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final MemberTransportAccess access;
  final ValueChanged<TransportChild> select;
  final bool history;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<TransportChildrenPage, TransportChildCursor>(
        load: (after, cancel) => runtime.directory.transportChildren(
          school,
          access,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Linked transport access could not be verified',
        content: (data, page, first, next) => _List(
          count: data.children.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Choose a linked child',
                '${school.displayName} · School transport',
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
                subtitle: Text(
                  history
                      ? 'Choose a service date'
                      : 'Check assigned stop schedule',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => select(child),
              ),
            );
          },
        ),
      );
}

class _TransportStopView extends StatelessWidget {
  const _TransportStopView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.child,
    this.openRecordedTripsToday,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final MemberTransportAccess access;
  final TransportChild? child;
  final VoidCallback? openRecordedTripsToday;

  @override
  Widget build(
    BuildContext context,
  ) => _WorkspacePager<({ScheduledTransportStop? stop}), Never>(
    load: (_, cancel) async => (
      stop: await runtime.directory.transportAssignment(
        school,
        access,
        child: child,
        cancel: cancel,
      ),
    ),
    signOut: runtime.session.signOut,
    errorTitle: 'Assigned stop schedule could not be loaded',
    content: (data, page, first, _) {
      final stop = data.stop;
      final childName = stop?.verifiedChildName;
      final openTrips = childName == null ? null : openRecordedTripsToday;
      return _List(
        count: openTrips == null ? 3 : 4,
        item: (_, index) {
          if (index == 0) {
            return _Heading(
              'Assigned stop schedule',
              childName == null
                  ? school.displayName
                  : '${school.displayName} · $childName',
            );
          }
          if (index == 1) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh assigned stop',
            );
          }
          if (index == 3) {
            return OutlinedButton(
              onPressed: openTrips,
              child: const Text('Check today’s recorded trips for this child'),
            );
          }
          if (stop == null) {
            return Semantics(
              liveRegion: true,
              child: const Text('An assigned stop is not currently available.'),
            );
          }
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      stop.stopLabel,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  Text('Route: ${stop.routeLabel}'),
                  Text('Scheduled pickup: ${stop.pickup ?? 'Not listed'}'),
                  Text('Scheduled drop-off: ${stop.dropOff ?? 'Not listed'}'),
                  Text('School time zone: ${stop.timezone}'),
                  const Text(
                    'These are scheduled school-local times, not live updates.',
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}
