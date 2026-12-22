part of 'workspace_screen.dart';

enum _StaffHostelScreen { buildings, rooms, room, today, dates, history }

class _StaffHostelAttendanceView extends StatefulWidget {
  const _StaffHostelAttendanceView({
    required this.school,
    required this.runtime,
    this.verifiedInventoryRoom,
    super.key,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StaffHostelRoom? verifiedInventoryRoom;

  @override
  State<_StaffHostelAttendanceView> createState() =>
      _StaffHostelAttendanceViewState();
}

class _StaffHostelAttendanceViewState
    extends State<_StaffHostelAttendanceView> {
  _StaffHostelScreen _screen = _StaffHostelScreen.buildings;
  StaffHostelBuilding? _building;
  StaffHostelRoom? _room;
  DateTime? _chosen;
  StaffHostelAttendancePage? _markPage;
  StaffHostelAttendanceEntry? _markEntry;

  @override
  void initState() {
    super.initState();
    if (widget.verifiedInventoryRoom case final room?) {
      _room = room;
      _screen = _StaffHostelScreen.room;
    }
  }

  bool _back() {
    if (_markPage != null) {
      setState(() { _markPage = null; _markEntry = null; });
      return true;
    }
    if (_screen == _StaffHostelScreen.buildings ||
        (_screen == _StaffHostelScreen.room &&
            widget.verifiedInventoryRoom != null)) {
      return false;
    }
    setState(() {
      switch (_screen) {
        case _StaffHostelScreen.buildings:
          break;
        case _StaffHostelScreen.rooms:
          _building = null;
          _screen = _StaffHostelScreen.buildings;
        case _StaffHostelScreen.room:
          _room = null;
          _screen = _StaffHostelScreen.rooms;
        case _StaffHostelScreen.today:
        case _StaffHostelScreen.dates:
          _screen = _StaffHostelScreen.room;
        case _StaffHostelScreen.history:
          _chosen = null;
          _screen = _StaffHostelScreen.dates;
      }
    });
    return true;
  }

  @override
  Widget build(BuildContext context) => _markPage != null
      ? _ReviewedHostelMarkView(
          school: widget.school, runtime: widget.runtime,
          page: _markPage!, entry: _markEntry!, close: _back,
        )
      : KeyedSubtree(
    // Disposes the current data, page and request even when two sibling
    // stages happen to use an identical pager type.
    key: ValueKey(_screen),
    child: switch (_screen) {
      _StaffHostelScreen.buildings => _buildings(),
      _StaffHostelScreen.rooms => _rooms(_building!),
      _StaffHostelScreen.room => _roomActions(_room!),
      _StaffHostelScreen.dates => _dates(_room!),
      _StaffHostelScreen.today => _attendance(_room!),
      _StaffHostelScreen.history => _attendance(_room!, history: _chosen!),
    },
  );

  Widget _buildings() =>
      _WorkspacePager<
        StaffHostelInventoryPage<StaffHostelBuilding>,
        StaffHostelInventoryCursor
      >(
        load: (after, cancel) => widget.runtime.directory.staffHostelBuildings(
          widget.school,
          after: after,
          cancel: cancel,
        ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'Hostel buildings could not be loaded',
        content: (data, page, first, next) => _inventory(
          title: 'Hostel roll call',
          contextLabel: widget.school.displayName,
          refresh: 'Refresh hostel buildings',
          empty: page == 1
              ? 'No active hostel buildings are available.'
              : 'No more active hostel buildings were found.',
          rows: data.rows,
          page: page,
          first: first,
          next: data.next == null ? null : () => next(data.next!),
          tile: (building) => _hostelStaffChoice(
            building.label,
            building.code,
            () => setState(() {
              _building = building;
              _screen = _StaffHostelScreen.rooms;
            }),
          ),
        ),
      );

  Widget _rooms(StaffHostelBuilding building) =>
      _WorkspacePager<
        StaffHostelInventoryPage<StaffHostelRoom>,
        StaffHostelInventoryCursor
      >(
        load: (after, cancel) => widget.runtime.directory.staffHostelRooms(
          widget.school,
          building,
          after: after,
          cancel: cancel,
        ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'Hostel rooms could not be loaded',
        content: (data, page, first, next) => _inventory(
          title: 'Choose a hostel room',
          contextLabel: building.label,
          refresh: 'Refresh hostel rooms',
          empty: page == 1
              ? 'No active rooms are available in this building.'
              : 'No more active rooms were found.',
          rows: data.rows,
          page: page,
          first: first,
          next: data.next == null ? null : () => next(data.next!),
          tile: (room) => _hostelStaffChoice(
            room.label,
            '${room.code} · ${room.floorLabel}',
            () => setState(() {
              _room = room;
              _screen = _StaffHostelScreen.room;
            }),
          ),
        ),
      );

  Widget _inventory<T>({
    required String title,
    required String contextLabel,
    required String refresh,
    required String empty,
    required List<T> rows,
    required int page,
    required VoidCallback first,
    required VoidCallback? next,
    required Widget Function(T) tile,
  }) => _List(
    count: rows.length + 3,
    item: (_, index) {
      if (index == 0) return _Heading(title, contextLabel);
      if (index == 1) {
        return _WorkspacePageStart(page: page, first: first, label: refresh);
      }
      if (index == rows.length + 2) {
        return _WorkspacePageEnd(
          page: page,
          empty: rows.isEmpty ? empty : null,
          onNext: next,
        );
      }
      return tile(rows[index - 2]);
    },
  );

  Widget _roomProof(
    StaffHostelRoom selected,
    Widget Function(StaffHostelAttendanceWindow) content,
  ) => _WorkspacePager<StaffHostelAttendanceWindow, Never>(
    load: (_, cancel) => widget.runtime.directory.staffHostelAttendanceWindow(
      widget.school,
      selected,
      cancel: cancel,
      fromVerifiedInventory: widget.verifiedInventoryRoom != null,
    ),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Room attendance access could not be verified',
    content: (window, _, _, _) => content(window),
  );

  Widget _roomActions(StaffHostelRoom selected) => _roomProof(
    selected,
    (window) => _List(
      count: 3,
      item: (_, index) => switch (index) {
        0 => _Heading('Room roll call', window.room.label),
        1 => _hostelStaffChoice(
          'Today’s roll call',
          'Read attendance status for currently allocated beds.',
          () => setState(() => _screen = _StaffHostelScreen.today),
        ),
        _ => _hostelStaffChoice(
          'Recorded attendance history',
          'Choose a recent school calendar date.',
          () => setState(() => _screen = _StaffHostelScreen.dates),
        ),
      },
    ),
  );

  Widget _dates(StaffHostelRoom selected) => _roomProof(
    selected,
    (window) => _List(
      count: 33,
      item: (context, index) {
        final format = MaterialLocalizations.of(context).formatFullDate;
        if (index == 0) {
          return _Heading('Choose a school date', window.room.label);
        }
        if (index == 1) {
          return Text(
            'Recorded marks from ${format(window.earliestDay)} through ${format(window.schoolToday)}.\n'
            'School time zone: ${window.timezone}',
          );
        }
        final day = window.schoolToday.subtract(Duration(days: index - 2));
        return Card(
          child: ListTile(
            title: Text(format(day)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() {
              _chosen = day;
              _screen = _StaffHostelScreen.history;
            }),
          ),
        );
      },
    ),
  );

  Widget _attendance(StaffHostelRoom room, {DateTime? history}) {
    final today = history == null;
    final title = today ? 'Today’s roll call' : 'Recorded attendance history';
    return _WorkspacePager<
      ({StaffHostelAttendancePage? page}),
      StaffHostelAttendanceCursor
    >(
      load: (after, cancel) async {
        try {
          final data = await widget.runtime.directory.staffHostelAttendance(
            widget.school,
            room,
            historyDay: history,
            after: after,
            fromVerifiedInventory: widget.verifiedInventoryRoom != null,
            cancel: cancel,
          );
          return (page: data);
        } on DirectoryFailure catch (failure) {
          if (failure.kind != DirectoryFailureKind.invalidDate) rethrow;
          return (page: null);
        }
      },
      signOut: widget.runtime.session.signOut,
      errorTitle: 'Room attendance could not be loaded',
      content: (result, page, first, next) {
        final data = result.page;
        if (data == null) {
          return Semantics(
            liveRegion: true,
            child: _Notice(
              'The school attendance date needs a fresh check',
              today
                  ? 'The school day or time zone may have changed. Check today’s roll call again.'
                  : 'Choose a date from the school’s current history window.',
              actions: today
                  ? [('Refresh today’s roll call', first)]
                  : [('Choose another date', _back)],
            ),
          );
        }
        return _List(
          count: data.entries.length + 4,
          item: (context, index) {
            if (index == 0) return _Heading(title, data.window.room.label);
            if (index == 1) {
              final format = MaterialLocalizations.of(context).formatFullDate;
              return Text(
                '${format(data.chosenDay)} · ${data.window.timezone}\n'
                '${today ? 'Status for current bed allocations, not live location.' : 'Recorded marks only. This does not show who occupied the room.'}',
              );
            }
            if (index == 2) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: today
                    ? 'Refresh today’s roll call'
                    : 'Refresh recorded marks',
              );
            }
            if (index == data.entries.length + 3) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.entries.isEmpty
                    ? (page > 1
                          ? 'No further entries were found.'
                          : today
                          ? 'No current bed allocations are shown for this room.'
                          : 'No marks are recorded in this room on that date.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final row = data.entries[index - 3];
            return Card(
              child: ListTile(
                title: Text('Bed ${row.bedCode}'),
                subtitle: Text(row.status.label),
                trailing: today && widget.school.canReviewHostelMark &&
                    row.status == StaffHostelRollCallStatus.unmarked
                    ? const Icon(Icons.chevron_right) : null,
                onTap: today && widget.school.canReviewHostelMark &&
                    row.status == StaffHostelRollCallStatus.unmarked
                    ? () => setState(() { _markPage = data; _markEntry = row; })
                    : null,
              ),
            );
          },
        );
      },
    );
  }
}

Widget _hostelStaffChoice(String label, String description, VoidCallback tap) =>
    Card(
      child: ListTile(
        title: Text(label),
        subtitle: Text(description),
        trailing: const Icon(Icons.chevron_right),
        onTap: tap,
      ),
    );
