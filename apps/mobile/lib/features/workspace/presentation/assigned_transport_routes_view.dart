part of 'workspace_screen.dart';

class _AssignedTransportRoutesView extends StatefulWidget {
  const _AssignedTransportRoutesView({
    required this.school,
    required this.runtime,
    super.key,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_AssignedTransportRoutesView> createState() =>
      _AssignedTransportRoutesViewState();
}

class _AssignedTransportRoutesViewState
    extends State<_AssignedTransportRoutesView> {
  AssignedTransportRoute? _selected;

  bool _back() {
    if (_selected == null) return false;
    setState(() => _selected = null);
    return true;
  }

  @override
  void dispose() {
    _selected = null;
    super.dispose();
  }

  static const _description =
      'Published route plans only. These are scheduled stops, not live tracking.';

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final school = widget.school;
    final runtime = widget.runtime;
    if (selected != null) {
      return _WorkspacePager<AssignedTransportRouteDetail, Never>(
        load: (_, cancel) => runtime.directory.assignedTransportRouteDetail(
          school,
          selected,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'The exact assigned route could not be verified',
        content: (detail, _, refresh, _) => _List(
          count: detail.stops.isEmpty ? 4 : 3 + detail.stops.length,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                detail.route.label,
                '${detail.route.code} · Published route',
              );
            }
            if (index == 1) {
              return Text('Scheduled school wall time: ${detail.timezone}');
            }
            if (index == 2) {
              return Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  onPressed: refresh,
                  child: const Text('Refresh assigned route'),
                ),
              );
            }
            if (detail.stops.isEmpty) {
              return const Text('No scheduled stops are listed.');
            }
            final stop = detail.stops[index - 3];
            return Card(
              child: ListTile(
                title: Text('${index - 2}. ${stop.label}'),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (stop.pickup case final pickup?)
                      Text('Scheduled pickup: $pickup'),
                    if (stop.dropOff case final dropOff?)
                      Text('Scheduled drop-off: $dropOff'),
                  ],
                ),
              ),
            );
          },
        ),
      );
    }
    return _WorkspacePager<
      AssignedTransportRoutesPage,
      AssignedTransportRouteCursor
    >(
      load: (after, cancel) => runtime.directory.assignedTransportRoutes(
        school,
        after: after,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Assigned transport routes could not be verified',
      content: (data, page, first, next) => _List(
        count: data.routes.length + 4,
        item: (_, index) {
          if (index == 0) {
            return _Heading('Assigned transport routes', school.displayName);
          }
          if (index == 1) return const Text(_description);
          if (index == 2) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh assigned routes',
            );
          }
          if (index == data.routes.length + 3) {
            return _WorkspacePageEnd(
              page: page,
              empty: data.routes.isEmpty
                  ? 'No assigned published routes are listed.'
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          }
          final route = data.routes[index - 3];
          return Card(
            child: ListTile(
              title: Text(route.label),
              subtitle: Text('${route.code} · Published'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() => _selected = route),
            ),
          );
        },
      ),
    );
  }
}
