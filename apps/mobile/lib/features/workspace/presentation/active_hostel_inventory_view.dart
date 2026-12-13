part of 'workspace_screen.dart';

class _ActiveHostelInventoryView extends StatefulWidget {
  const _ActiveHostelInventoryView({
    required this.school,
    required this.runtime,
    super.key,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_ActiveHostelInventoryView> createState() =>
      _ActiveHostelInventoryViewState();
}

class _ActiveHostelInventoryViewState
    extends State<_ActiveHostelInventoryView> {
  StaffHostelBuilding? _building;
  StaffHostelRoom? _room;
  StaffHostelRoom? _attendanceRoom;
  final _roomAttendance = GlobalKey<_StaffHostelAttendanceViewState>();
  ({ActiveHostelInventoryCursor after, int page})? _buildingPage, _roomPage;

  bool _back() {
    if (_attendanceRoom != null) {
      if (_roomAttendance.currentState?._back() ?? false) return true;
      setState(() => _attendanceRoom = null);
      return true;
    }
    if (_room != null) {
      setState(() => _room = null);
      return true;
    }
    if (_building != null) {
      setState(() {
        _building = null;
        _roomPage = null;
      });
      return true;
    }
    return false;
  }

  @override
  void didUpdateWidget(covariant _ActiveHostelInventoryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.runtime, widget.runtime) ||
        !identical(oldWidget.school, widget.school)) {
      _attendanceRoom = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    if (!school.canReadActiveHostelInventory) return const SizedBox.shrink();
    if (_attendanceRoom case final selected?
        when school.canBrowseHostelAttendance) {
      return _StaffHostelAttendanceView(
        key: _roomAttendance,
        school: school,
        runtime: runtime,
        verifiedInventoryRoom: selected,
      );
    }
    final building = _building;
    final room = _room;
    final directory = runtime.directory;
    if (building == null) {
      return _WorkspacePager<
        ActiveHostelBuildingPage,
        ActiveHostelInventoryCursor
      >(
        initialPosition: _buildingPage,
        load: (after, cancel) => directory.activeHostelInventoryBuildings(
          school,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Hostel inventory buildings could not be verified',
        content: (data, page, first, next) => _choices(
          'Hostel room inventory',
          'Active buildings · Private staff inventory',
          data.rows,
          page,
          () {
            _buildingPage = null;
            first();
          },
          data.next == null
              ? null
              : () {
                  _buildingPage = (after: data.next!, page: page + 1);
                  next(data.next!);
                },
          (row) => _hostelStaffChoice(row.label, row.code, () {
            setState(() => _building = row);
          }),
        ),
      );
    }
    if (room == null) {
      return _WorkspacePager<ActiveHostelRoomPage, ActiveHostelInventoryCursor>(
        initialPosition: _roomPage,
        load: (after, cancel) => directory.activeHostelInventoryRooms(
          school,
          building,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Hostel inventory rooms could not be verified',
        content: (data, page, first, next) => _choices(
          'Active hostel rooms',
          'Building code: ${building.code}',
          data.rows,
          page,
          () {
            _roomPage = null;
            first();
          },
          data.next == null
              ? null
              : () {
                  _roomPage = (after: data.next!, page: page + 1);
                  next(data.next!);
                },
          (row) => _hostelStaffChoice(
            row.label,
            '${row.code} · ${row.floorLabel}',
            () {
              setState(() => _room = row);
            },
          ),
        ),
      );
    }
    return _WorkspacePager<ActiveHostelRoomInventory, Never>(
      load: (_, cancel) => directory.activeHostelRoomInventory(
        school,
        building,
        room,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'The exact room inventory could not be verified',
      content: (data, _, refresh, _) {
        final canOpenAttendance = school.canBrowseHostelAttendance;
        return _List(
          count: data.bedCodes.length + 5 + (canOpenAttendance ? 1 : 0),
          item: (_, i) => switch (i) {
            0 => _Heading(
              data.room.label,
              '${data.room.code} · ${data.room.floorLabel}',
            ),
            1 => Text('Configured room capacity: ${data.configuredCapacity}'),
            2 => const Text(
              'Active bed register only. This does not show vacancies, assignments or occupancy.',
            ),
            3 => _WorkspacePageStart(
              page: 1,
              first: refresh,
              label: 'Refresh this room inventory',
            ),
            4 => Semantics(
              liveRegion: true,
              child: Text(
                data.bedCodes.isEmpty
                    ? 'No active bed records are listed.'
                    : 'Active bed codes',
              ),
            ),
            5 when canOpenAttendance => OutlinedButton(
              onPressed: () => setState(() => _attendanceRoom = data.room),
              child: const Text('Check roll call for this room'),
            ),
            _ => Text(
              'Bed code: ${data.bedCodes[i - (canOpenAttendance ? 6 : 5)]}',
            ),
          },
        );
      },
    );
  }

  Widget _choices<T>(
    String title,
    String subtitle,
    List<T> rows,
    int page,
    VoidCallback first,
    VoidCallback? next,
    Widget Function(T) tile,
  ) => _List(
    count: rows.length + 3,
    item: (_, i) {
      if (i == 0) return _Heading(title, subtitle);
      if (i == 1) {
        return _WorkspacePageStart(
          page: page,
          first: first,
          label: 'Refresh inventory',
        );
      }
      if (i == rows.length + 2) {
        return _WorkspacePageEnd(
          page: page,
          empty: rows.isEmpty
              ? 'No active inventory records on this page.'
              : null,
          onNext: next,
        );
      }
      return tile(rows[i - 2]);
    },
  );
}
