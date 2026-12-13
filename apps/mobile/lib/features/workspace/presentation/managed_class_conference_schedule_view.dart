part of 'workspace_screen.dart';

class _ManagedClassConferenceScheduleView extends StatefulWidget {
  const _ManagedClassConferenceScheduleView({
    required super.key,
    required this.school,
    required this.runtime,
    required this.access,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ManagedClassConferenceScheduleAccess access;

  @override
  State<_ManagedClassConferenceScheduleView> createState() =>
      _ManagedClassConferenceScheduleViewState();
}

class _ManagedClassConferenceScheduleViewState
    extends State<_ManagedClassConferenceScheduleView> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _account = _session.generation;
  late final _epoch = _session.protectedReadEpoch;

  String _utc(DateTime value) =>
      '${value.toIso8601String().substring(0, 16).replaceFirst('T', ' ')} UTC';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _session,
    builder: (context, _) {
      if (!identical(_school, widget.school) ||
          !identical(_runtime, widget.runtime) ||
          !_school.canReadManagedClassConferenceSchedule ||
          _session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          _session.generation != _account ||
          _session.protectedReadEpoch != _epoch) {
        return const SizedBox.shrink();
      }
      final access = widget.access;
      return _WorkspacePager<
        ManagedClassConferenceSchedulePage,
        ManagedClassConferenceCursor
      >(
        load: (after, cancel) =>
            _runtime.directory.readManagedConferenceSchedule(
              _school,
              access,
              after: after,
              cancel: cancel,
            ),
        signOut: _session.signOut,
        errorTitle:
            'The selected class conference records could not be verified',
        content: (data, page, first, next) => _List(
          count: data.slots.length + 4,
          item: (_, i) {
            if (i == 0) {
              return _Heading(
                'Recorded class conference slots',
                '${access.label} · Section: ${access.section} · ${access.yearLabel}',
              );
            }
            if (i == 1) {
              return const Text(
                'These are the records returned for this class, one page at a time. '
                'Times shown in UTC. A recorded state does not confirm a current '
                'booking opportunity or that a meeting took place.',
              );
            }
            if (i == 2) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh conference records',
              );
            }
            if (i == data.slots.length + 3) {
              final cursor = data.next;
              return _WorkspacePageEnd(
                page: page,
                empty: data.slots.isEmpty
                    ? 'No conference records were returned on this page.'
                    : null,
                onNext: cursor == null ? null : () => next(cursor),
              );
            }
            final row = data.slots[i - 3];
            final status = switch (row.state) {
              ManagedConferenceSlotState.recordedOpen => 'Recorded open',
              ManagedConferenceSlotState.recordedReserved =>
                'Recorded reserved',
              ManagedConferenceSlotState.cancelled => 'Recorded cancelled',
            };
            return Card(
              child: ListTile(
                title: Text(
                  '${_utc(row.startsAtUtc)} to ${_utc(row.endsAtUtc)}',
                ),
                subtitle: Text('$status · Recorded zone: ${row.recordedZone}'),
              ),
            );
          },
        ),
      );
    },
  );
}
