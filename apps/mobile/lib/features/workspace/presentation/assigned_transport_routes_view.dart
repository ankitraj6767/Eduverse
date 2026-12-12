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
  AssignedTransportRouteDetail? _dayRoute;

  bool get _canReadDay =>
      widget.school.canReadAssignedTransportRoutes &&
      widget.school.canCloseAssignedTransportTrip;

  @override
  void didUpdateWidget(covariant _AssignedTransportRoutesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.school.id != widget.school.id ||
        !identical(oldWidget.runtime, widget.runtime) ||
        !widget.school.canReadAssignedTransportRoutes) {
      _dayRoute = null;
      _selected = null;
    } else if (!_canReadDay) {
      _dayRoute = null;
    }
  }

  bool _back() {
    if (_dayRoute != null) {
      setState(() => _dayRoute = null);
      return true;
    }
    if (_selected == null) return false;
    setState(() => _selected = null);
    return true;
  }

  @override
  void dispose() {
    _dayRoute = null;
    _selected = null;
    super.dispose();
  }

  Widget _dayRecord(AssignedTransportDayRecord record) {
    final state = switch (record.state) {
      'READY' => 'Ready',
      'STARTED' => 'Started',
      'ENDED' => 'Ended',
      'CANCELLED' => 'Cancelled',
      _ => throw StateError('Unrecognized recorded trip state'),
    };
    return Card(
      child: ListTile(
        title: Text(record.direction == 'PICKUP' ? 'Pickup' : 'Drop-off'),
        subtitle: Text(state),
      ),
    );
  }

  static const _description =
      'Published route plans only. These are scheduled stops, not live tracking.';

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final school = widget.school;
    final runtime = widget.runtime;
    final dayRoute = _dayRoute;
    if (dayRoute != null && _canReadDay) {
      return _WorkspacePager<AssignedTransportDay, Never>(
        load: (_, cancel) => runtime.directory.readAssignedTransportDay(
          school,
          dayRoute,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Today’s trip records could not be verified',
        content: (data, _, refresh, _) => _List(
          count: 4 + (data.records.isEmpty ? 1 : data.records.length),
          item: (_, index) => switch (index) {
            0 => _Heading('Recorded trip states', dayRoute.route.label),
            1 => Text('School day: ${data.date} · ${data.timezone}'),
            2 => const Text(
              'These are recorded states, not live locations or proof of rider pickup or drop-off.',
            ),
            3 => Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                onPressed: refresh,
                child: const Text('Check today’s records again'),
              ),
            ),
            _ when data.records.isEmpty => const Text(
              'No trip records are available for this route and school day.',
            ),
            _ => _dayRecord(data.records[index - 4]),
          },
        ),
      );
    }
    if (selected != null) {
      return _WorkspacePager<AssignedTransportRouteDetail, Never>(
        load: (_, cancel) => runtime.directory.assignedTransportRouteDetail(
          school,
          selected,
          cancel: cancel,
          requireCompletePlan: _canReadDay,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'The exact assigned route could not be verified',
        content: (detail, _, refresh, _) => _List(
          count:
              3 +
              (_canReadDay ? 1 : 0) +
              (detail.stops.isEmpty ? 1 : detail.stops.length),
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
            if (index == 3 && _canReadDay) {
              return Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  onPressed: () {
                    if (mounted &&
                        identical(_selected, selected) &&
                        _canReadDay) {
                      setState(() => _dayRoute = detail);
                    }
                  },
                  child: const Text('Check today’s trip records'),
                ),
              );
            }
            if (detail.stops.isEmpty) {
              return const Text('No scheduled stops are listed.');
            }
            final stopIndex = index - (_canReadDay ? 4 : 3);
            final stop = detail.stops[stopIndex];
            return Card(
              child: ListTile(
                title: Text('${stopIndex + 1}. ${stop.label}'),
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
