import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Offset, Scrollable, Size;

import 'my_children_test.dart' show activeMember, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/hostel';
const _inventory = '$_root/inventory-capabilities';
const _buildings = '$_root/buildings';
const _main = 'Synthetic West building';
const _roomName = 'Synthetic loft';
const _zone = 'Asia/Kolkata';
const _memberPermissions = ['hostel.inventory.read', 'hostel.attendance.read'];
final _member = {...activeMember, 'permissions': _memberPermissions};
String _buildingId(int n) =>
    '001b72aa-7f51-4af3-9de7-${n.toString().padLeft(12, '0')}';
String _roomId(int n) =>
    '0149c6fb-df57-44e6-a15e-${n.toString().padLeft(12, '0')}';
String _allocationId(int n) =>
    '0269c6fb-df57-44e6-a15e-${n.toString().padLeft(12, '0')}';
String _markId(int n) =>
    '0359c6fb-df57-44e6-a15e-${n.toString().padLeft(12, '0')}';
final _rooms = '$_buildings/${_buildingId(1)}/rooms';
final _exact = '$_rooms/${_roomId(1)}';
final _exactTwo = '$_rooms/${_roomId(2)}';
final _history = '$_exact/attendance';
final _cap = '$_history/capabilities';
final _roster = '$_history/roster';
final _today = DateTime.utc(2028, 3, 30);
final _oldest = DateTime.utc(2028, 2, 29);

Map<String, Object?> _building(int n) => {
  'id': _buildingId(n),
  'code': 'BLDG-$n',
  'label': n == 1 ? _main : 'Synthetic extra building $n',
  'active': true,
  'revision': 0,
};
Map<String, Object?> _room(int n) => {
  'id': _roomId(n),
  'buildingId': _buildingId(1),
  'code': 'ROOM-$n',
  'label': n == 1 ? _roomName : 'Synthetic extra room $n',
  'floorLabel': 'Level 1',
  'capacity': 30,
  'active': true,
  'revision': 0,
};
Map<String, Object?> _window({
  bool read = true,
  bool rollover = false,
  String timezone = _zone,
}) => {
  'canRead': read,
  'canManage': true,
  'schoolToday': rollover ? '2028-03-31' : '2028-03-30',
  'earliestDay': rollover ? '2028-03-01' : '2028-02-29',
  'timezone': timezone,
};
Map<String, Object?> _bed(int n, String status) => {
  'allocationId': _allocationId(n),
  'bedCode': 'BED-$n',
  'status': status,
};

Map<String, Object?> _mark(int n, String day, {String status = 'PRESENT'}) => {
  ..._bed(n, status),
  'id': _markId(n),
  'attendanceDay': day,
  'recordedAt': '2028-02-28T20:10:00Z',
};

(int, Object?) _standard(RequestOptions req) => switch (req.path) {
  membershipPath => (200, [_member]),
  _inventory => (200, {'canRead': true, 'canManage': false}),
  _buildings => (200, [_building(1), _building(2)]),
  _ when req.path == _rooms => (200, [_room(1), _room(2)]),
  _ when req.path == _exact => (200, _room(1)),
  _ when req.path == _exactTwo => (200, _room(2)),
  _ when req.path == _cap => (200, _window()),
  _ when req.path == _roster => (
    200,
    [_bed(1, 'MARKED_ELSEWHERE'), _bed(2, 'UNMARKED')],
  ),
  _ when req.path == _history => (
    200,
    [_mark(1, req.queryParameters['day']!.toString())],
  ),
  _ => (404, null),
};

final _inventoryRoom = '$_rooms/${_roomId(51)}';
final _inventoryBeds = '$_inventoryRoom/beds';
final _selectedAttendance = '$_inventoryRoom/attendance';
final _selectedRoster = '$_selectedAttendance/roster';
final _selectedCap = '$_selectedAttendance/capabilities';

class _ActiveRoomInventoryAdapter extends DirectoryAdapter {
  _ActiveRoomInventoryAdapter() : super(_standard);
  List<String> permissions = const ['hostel.inventory.read'];
  String? bad;
  int exactReads = 0;
  bool observedBeds = false;
  bool observedRollCall = false;
  String? attendanceFault;
  Completer<void>? waitForRollCall, rollCallSent;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final path = options.path;
    if (path == _selectedRoster && waitForRollCall != null) {
      rollCallSent?.complete();
      await waitForRollCall!.future;
    }
    final (status, body) = switch (path) {
      membershipPath => (
        200,
        [
          {
            ..._member,
            'permissions': bad == 'access-lost' && observedBeds
                ? const <String>[]
                : permissions,
          },
        ],
      ),
      _inventory => (200, {'canRead': true, 'canManage': false}),
      _buildings => (200, [_building(1)]),
      _ when path == '$_buildings/${_buildingId(1)}' => (200, _building(1)),
      _ when path == _rooms => (
        200,
        options.queryParameters['after'] == null
            ? List.generate(50, (i) => _room(i + 1))
            : [_room(51)],
      ),
      _ when path == _inventoryRoom => (
        200,
        {
          ..._room(51),
          'revision': ++exactReads > 1 && bad == 'changed-room' ? 1 : 0,
        },
      ),
      _ when path == _inventoryBeds => (
        bad == 'partial' ? 206 : 200,
        [
          {
            'id': _allocationId(1),
            'buildingId': _buildingId(1),
            'roomId': _roomId(bad == 'other-room' ? 52 : 51),
            'code': 'INV-BED-1',
            'active': true,
            'revision': 0,
          },
        ],
      ),
      _ when path == _selectedCap => (
        200,
        _window(
          read:
              attendanceFault != 'denied' &&
              !(observedRollCall && attendanceFault == 'late-denied'),
        ),
      ),
      _ when path == _selectedRoster => (
        attendanceFault == 'partial' ? 206 : 200,
        [_bed(51, 'PRESENT')],
      ),
      _ when path == _selectedAttendance => (
        200,
        [_mark(51, options.queryParameters['day']!.toString())],
      ),
      _ => _standard(options),
    };
    if (path == _inventoryBeds) observedBeds = true;
    if (path == _selectedRoster) observedRollCall = true;
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        'cache-control': ['no-store'],
        if (path == _inventoryBeds && bad == 'ranged')
          'content-range': ['items 0-0/2'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_member);
  final denied = failure(DirectoryFailureKind.forbidden);
  final invalid = failure(DirectoryFailureKind.invalidResponse);
  final invalidDate = failure(DirectoryFailureKind.invalidDate);

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> signIn(DirectoryAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
  }

  Future<StaffHostelRoom> scoped(DirectoryAdapter adapter) async {
    await signIn(adapter);
    final buildings = await directory.staffHostelBuildings(school);
    final rooms = await directory.staffHostelRooms(
      school,
      buildings.rows.first,
    );
    return rooms.rows.first;
  }

  Future<void> tap(
    WidgetTester tester,
    String text, {
    bool settle = true,
  }) async {
    final target = find.text(text).hitTestable();
    await tester.scrollUntilVisible(
      target,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, DirectoryAdapter adapter) async {
    await signIn(adapter);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWithValue(
            WorkspaceRuntime(session, directory),
          ),
        ],
        child: const EduverseApp(initialLocation: '/workspace'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oak Grove'));
    await tester.pumpAndSettle();
    await tap(tester, 'Hostel roll call');
    await tap(tester, _main);
    await tap(tester, _roomName);
  }

  Future<void> openInventorySchool(
    WidgetTester tester,
    DirectoryAdapter adapter,
  ) async {
    await signIn(adapter);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWithValue(
            WorkspaceRuntime(session, directory),
          ),
        ],
        child: const EduverseApp(initialLocation: '/workspace'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oak Grove'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'inventory-only staff can inspect exact active room and return to the same room page',
    (tester) async {
      final adapter = _ActiveRoomInventoryAdapter();
      await openInventorySchool(tester, adapter);
      expect(find.text('Hostel roll call'), findsNothing);
      expect(adapter.requests.any((r) => r.path.startsWith(_root)), isFalse);
      expect(find.text('School tools · Read only'), findsOneWidget);
      // Scroll to a stable neighboring tool so the baseline fails specifically
      // for the missing inventory affordance, not an off-screen or wrong route.
      await tester.scrollUntilVisible(
        find.text('Student recognition').hitTestable(),
        110,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 170));
      await tester.pumpAndSettle();
      final inventory = find.text('Hostel room inventory').hitTestable();
      expect(inventory, findsOneWidget);
      await tester.tap(inventory);
      await tester.pumpAndSettle();
      await tap(tester, _main);
      await tap(tester, 'Next page');
      await tap(tester, 'Synthetic extra room 51');
      expect(find.text('Configured room capacity: 30'), findsOneWidget);
      expect(find.text('Bed code: INV-BED-1'), findsOneWidget);
      expect(find.textContaining('does not show vacancies'), findsOneWidget);
      expect(find.text('Check roll call for this room'), findsNothing);
      expect(find.text(_roomId(51), skipOffstage: false), findsNothing);
      expect(
        adapter.requests
            .where((r) => r.path == '$_rooms/${_roomId(51)}')
            .length,
        2,
      );
      expect(
        adapter.requests
            .singleWhere((r) => r.path.endsWith('/beds'))
            .queryParameters,
        {'limit': 31},
      );
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic extra room 51'), findsOneWidget);
      final returns = adapter.requests.where((r) => r.path == _rooms);
      expect(returns.last.queryParameters, {'limit': 50, 'after': _roomId(50)});
      expect(
        returns.where((r) => r.queryParameters['after'] == _roomId(50)).length,
        2,
      );
      expect(adapter.requests.where((r) => r.path.endsWith('/beds')).length, 1);
      expect(
        adapter.requests.every(
          (r) => r.method == 'GET' && !r.path.contains('/attendance'),
        ),
        isTrue,
      );
    },
  );

  for (final fault in [null, 'denied', 'late-denied', 'partial']) {
    testWidgets(
      'verified inventory opens only same-room read-only roll call: ${fault ?? 'healthy'}',
      (tester) async {
        final adapter = _ActiveRoomInventoryAdapter()
          ..permissions = _memberPermissions
          ..attendanceFault = fault;
        await openInventorySchool(tester, adapter);
        await tap(tester, 'Hostel room inventory');
        await tap(tester, _main);
        await tap(tester, 'Next page');
        await tap(tester, 'Synthetic extra room 51');
        expect(find.text('Configured room capacity: 30'), findsOneWidget);
        expect(
          adapter.requests.where((r) => r.path.contains('/attendance')),
          isEmpty,
        );
        final before = adapter.requests.length;
        expect(find.text('Check roll call for this room'), findsOneWidget);
        await tap(tester, 'Check roll call for this room');
        expect(adapter.requests.skip(before).map((r) => r.path), [
          _inventoryRoom,
          _selectedCap,
        ]);
        expect(
          adapter.requests.where((r) => r.path == _selectedRoster),
          isEmpty,
        );
        if (fault == 'denied') {
          expect(find.text('Room roll call'), findsNothing);
          expect(find.text('Today’s roll call'), findsNothing);
        } else {
          await tap(tester, 'Today’s roll call');
          expect(
            adapter.requests.where((r) => r.path == _selectedRoster),
            hasLength(1),
          );
          expect(
            find.text('Bed BED-51'),
            fault == null ? findsOneWidget : findsNothing,
          );
          expect(
            find.text(_allocationId(51), skipOffstage: false),
            findsNothing,
          );
          await tester.tap(find.byTooltip('Back'));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(find.text('Configured room capacity: 30'), findsOneWidget);
        expect(find.text('Bed BED-51'), findsNothing);
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        final returned = adapter.requests.where((r) => r.path == _rooms).last;
        expect(returned.queryParameters, {'limit': 50, 'after': _roomId(50)});
        expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
        expect(
          adapter.requests.where(
            (r) =>
                r.path.contains('/attendance') &&
                !r.path.startsWith(_selectedAttendance),
          ),
          isEmpty,
        );
      },
    );
  }

  Future<void> openExactInventoryAttendance(
    WidgetTester tester,
    _ActiveRoomInventoryAdapter adapter,
  ) async {
    await openInventorySchool(tester, adapter);
    await tap(tester, 'Hostel room inventory');
    await tap(tester, _main);
    await tap(tester, 'Next page');
    await tap(tester, 'Synthetic extra room 51');
    await tap(tester, 'Check roll call for this room');
  }

  testWidgets(
    'inventory handoff uses the explicitly selected historical school date',
    (tester) async {
      final adapter = _ActiveRoomInventoryAdapter()
        ..permissions = _memberPermissions;
      await openExactInventoryAttendance(tester, adapter);
      await tap(tester, 'Recorded attendance history');
      expect(
        adapter.requests.where((r) => r.path == _selectedAttendance),
        isEmpty,
      );
      await tap(tester, 'Wednesday, March 29, 2028');
      final row = adapter.requests.singleWhere(
        (r) => r.path == _selectedAttendance,
      );
      expect(row.queryParameters['day'], '2028-03-29');
      expect(find.text('Bed BED-51'), findsOneWidget);
      expect(find.text(_allocationId(51), skipOffstage: false), findsNothing);
      expect(adapter.requests.where((r) => r.path == _selectedRoster), isEmpty);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'inactive inventory handoff discards a pending exact roster and room',
    (tester) async {
      final pending = Completer<void>();
      final sent = Completer<void>();
      final adapter = _ActiveRoomInventoryAdapter()
        ..permissions = _memberPermissions
        ..waitForRollCall = pending
        ..rollCallSent = sent;
      await openExactInventoryAttendance(tester, adapter);
      await tap(tester, 'Today’s roll call', settle: false);
      await tester.pump();
      for (var i = 0; i < 30 && !sent.isCompleted; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(sent.isCompleted, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      pending.complete();
      await tester.pump();
      expect(find.text('Bed BED-51'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Oak Grove'), findsOneWidget);
      expect(find.text('Synthetic extra room 51'), findsNothing);
      expect(find.text('Bed BED-51'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path == _selectedRoster),
        hasLength(1),
      );
    },
  );

  for (final bad in [
    'partial',
    'ranged',
    'other-room',
    'access-lost',
    'changed-room',
  ]) {
    testWidgets(
      'unverified exact room inventory does not show capacity or beds: $bad',
      (tester) async {
        final adapter = _ActiveRoomInventoryAdapter()..bad = bad;
        await openInventorySchool(tester, adapter);
        await tap(tester, 'Hostel room inventory');
        await tap(tester, _main);
        await tap(tester, 'Next page');
        await tap(tester, 'Synthetic extra room 51');
        expect(find.text('Configured room capacity: 30'), findsNothing);
        expect(find.text('Bed code: INV-BED-1'), findsNothing);
        expect(
          adapter.requests.where((r) => r.path.endsWith('/beds')).length,
          1,
        );
        expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      },
    );
  }

  testWidgets('manage-only hostel membership does not open private inventory', (
    tester,
  ) async {
    final adapter = _ActiveRoomInventoryAdapter()
      ..permissions = const ['hostel.inventory.manage'];
    await openInventorySchool(tester, adapter);
    expect(
      find.text('Hostel room inventory', skipOffstage: false),
      findsNothing,
    );
    expect(adapter.requests.any((r) => r.path.startsWith(_root)), isFalse);
  });

  test(
    'chooser requires both read permissions and denies manage-only exact window',
    () async {
      var canRead = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == _cap ? (200, _window(read: canRead)) : _standard(r),
      );
      final room = await scoped(adapter);
      final before = adapter.requests.length;
      for (final permissions in [
        ['hostel.inventory.read'],
        ['hostel.attendance.read'],
        ['hostel.inventory.read', 'hostel.attendance.manage'],
      ]) {
        final partial = SchoolMembership.fromJson({
          ..._member,
          'permissions': permissions,
        });
        await expectLater(directory.staffHostelBuildings(partial), denied);
        await expectLater(
          directory.staffHostelAttendanceWindow(partial, room),
          denied,
        );
      }
      expect(adapter.requests.length, before);
      await expectLater(directory.staffHostelAttendance(school, room), denied);
      expect(adapter.requests.skip(before).map((r) => r.path), [_exact, _cap]);
      canRead = true;
      final window = await directory.staffHostelAttendanceWindow(school, room);
      expect(window.schoolToday, _today);
      expect(window.earliestDay, _oldest);
      expect(window.timezone, _zone);
    },
  );

  test(
    'active inventory page cursor cannot move between collections/schools',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _buildings => (
            200,
            r.queryParameters.containsKey('after')
                ? [_building(51)]
                : List.generate(50, (i) => _building(i + 1)),
          ),
          _ => _standard(r),
        },
      );
      await signIn(adapter);
      final first = await directory.staffHostelBuildings(school);
      final count = adapter.requests.length;
      await expectLater(
        directory.staffHostelRooms(school, first.rows.first, after: first.next),
        denied,
      );
      final other = SchoolMembership.fromJson({
        ...otherMember,
        'permissions': _memberPermissions,
      });
      await expectLater(
        directory.staffHostelBuildings(other, after: first.next),
        denied,
      );
      expect(adapter.requests.length, count);
      final next = await directory.staffHostelBuildings(
        school,
        after: first.next,
      );
      expect(next.rows.single.code, 'BLDG-51');
      expect(next.next, isNull);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': _buildingId(50),
      });
      expect(
        adapter.requests.every(
          (r) =>
              r.method == 'GET' &&
              !r.followRedirects &&
              r.headers['Cache-Control'] == 'no-store',
        ),
        isTrue,
      );
    },
  );

  test(
    'a foreign room or inactive exact proof cannot fetch attendance',
    () async {
      var exact = _room(2);
      final adapter = DirectoryAdapter(
        (r) => r.path == _exact ? (200, exact) : _standard(r),
      );
      final room = await scoped(adapter);
      await expectLater(directory.staffHostelAttendance(school, room), denied);
      exact = {..._room(1), 'buildingId': _buildingId(2)};
      await expectLater(directory.staffHostelAttendance(school, room), invalid);
      exact = {..._room(1), 'active': false};
      await expectLater(directory.staffHostelAttendance(school, room), invalid);
      expect(
        adapter.requests.where((r) => r.path.startsWith(_history)),
        isEmpty,
      );
    },
  );

  test(
    'today reads exact proof twice around undated roster and rejects rollover',
    () async {
      var capCalls = 0;
      var rolls = true;
      final adapter = DirectoryAdapter(
        (r) => r.path == _cap
            ? (200, _window(rollover: rolls && ++capCalls == 2))
            : _standard(r),
      );
      final room = await scoped(adapter);
      final before = adapter.requests.length;
      await expectLater(
        directory.staffHostelAttendance(school, room),
        invalidDate,
      );
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _exact,
        _cap,
        _roster,
        _cap,
      ]);
      expect(adapter.requests[before + 2].queryParameters, {'limit': 50});
      rolls = false;
      final data = await directory.staffHostelAttendance(school, room);
      expect(data.chosenDay, _today);
      expect(
        data.entries.first.status,
        StaffHostelRollCallStatus.markedElsewhere,
      );
      expect(data.entries.last.status, StaffHostelRollCallStatus.unmarked);
    },
  );

  test(
    'history queries one reviewed calendar date and its scoped allocation cursor',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _history
            ? (
                200,
                r.queryParameters.containsKey('after')
                    ? [_mark(51, '2028-02-29')]
                    : List.generate(50, (i) => _mark(i + 1, '2028-02-29')),
              )
            : _standard(r),
      );
      final room = await scoped(adapter);
      await expectLater(
        directory.staffHostelAttendance(
          school,
          room,
          historyDay: _oldest.subtract(const Duration(days: 1)),
        ),
        invalidDate,
      );
      expect(adapter.requests.where((r) => r.path == _history), isEmpty);
      final first = await directory.staffHostelAttendance(
        school,
        room,
        historyDay: _oldest,
      );
      expect(first.chosenDay, _oldest);
      final buildings = await directory.staffHostelBuildings(school);
      final rooms = await directory.staffHostelRooms(
        school,
        buildings.rows.first,
      );
      final before = adapter.requests.length;
      await expectLater(
        directory.staffHostelAttendance(school, room, after: first.next),
        denied,
      );
      await expectLater(
        directory.staffHostelAttendance(
          school,
          room,
          historyDay: _today,
          after: first.next,
        ),
        denied,
      );
      await expectLater(
        directory.staffHostelAttendance(
          school,
          rooms.rows.last,
          historyDay: _oldest,
          after: first.next,
        ),
        denied,
      );
      expect(adapter.requests.length, before);
      final next = await directory.staffHostelAttendance(
        school,
        room,
        historyDay: _oldest,
        after: first.next,
      );
      expect(next.entries.single.bedCode, 'BED-51');
      expect(next.next, isNull);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': _allocationId(50),
        'day': '2028-02-29',
      });
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      await expectLater(
        directory.staffHostelAttendanceWindow(school, room),
        denied,
      );
    },
  );

  test(
    'privacy expansions, malformed labels/date and invalid states reject entire page',
    () async {
      var current = [_bed(1, 'PRESENT')];
      var history = [_mark(1, '2028-02-29')];
      final adapter = DirectoryAdapter((r) {
        if (r.path == _roster) return (200, current);
        if (r.path == _history) return (200, history);
        return _standard(r);
      });
      final room = await scoped(adapter);
      for (final row in [
        {..._bed(1, 'MARKED_ELSEWHERE'), 'previousBedCode': 'WRONG-ROOM'},
        {
          ..._bed(1, 'PRESENT'),
          'residentName': 'Synthetic confidential person',
        },
        {..._bed(1, 'PRESENT'), 'bedCode': 'invalid\ncode'},
        _bed(1, 'UNKNOWN'),
      ]) {
        current = [row];
        await expectLater(
          directory.staffHostelAttendance(school, room),
          invalid,
        );
      }
      for (final row in [
        _mark(1, '2028-02-28'),
        _mark(1, '2028-02-29', status: 'MARKED_ELSEWHERE'),
        {..._mark(1, '2028-02-29'), 'studentId': _markId(3)},
      ]) {
        history = [row];
        await expectLater(
          directory.staffHostelAttendance(school, room, historyDay: _oldest),
          invalid,
        );
      }
    },
  );

  testWidgets(
    'large text roster shows safe status and separately chosen history shows saved marks',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.55;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(_standard);
      await open(tester, adapter);
      expect(
        adapter.requests.where((r) => r.path == _history || r.path == _roster),
        isEmpty,
      );
      await tap(tester, 'Today’s roll call');
      expect(find.text('Already marked on another allocation'), findsOneWidget);
      expect(find.text(_allocationId(1)), findsNothing);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tap(tester, 'Recorded attendance history');
      expect(adapter.requests.where((r) => r.path == _history), isEmpty);
      await tap(tester, 'Tuesday, February 29, 2028');
      expect(find.textContaining('Recorded marks only.'), findsOneWidget);
      expect(find.textContaining('February 28, 2028'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Present').hitTestable(),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Present'), findsOneWidget);
      expect(find.text('Already marked on another allocation'), findsNothing);
      expect(find.text(_markId(1)), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'revocation while refreshing clears roster and does not issue another read',
    (tester) async {
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == _cap && revoked
            ? (200, _window(read: false))
            : _standard(r),
      );
      await open(tester, adapter);
      await tap(tester, 'Today’s roll call');
      expect(find.text('Bed BED-1'), findsOneWidget);
      final count = adapter.requests.length;
      revoked = true;
      await tap(tester, 'Refresh today’s roll call');
      expect(find.text('Bed BED-1'), findsNothing);
      expect(find.text('Already marked on another allocation'), findsNothing);
      expect(adapter.requests.skip(count).map((r) => r.path), [_exact, _cap]);
    },
  );

  testWidgets(
    'inactive workspace cancels roster; late rows and exact room never resurface',
    (tester) async {
      final wait = Completer<(int, Object?)>();
      final sent = Completer<void>();
      final adapter = DirectoryAdapter((r) {
        if (r.path == _roster) {
          sent.complete();
          return wait.future;
        }
        return _standard(r);
      });
      await open(tester, adapter);
      await tap(tester, 'Today’s roll call', settle: false);
      await tester.pump();
      for (var i = 0; i < 30 && !sent.isCompleted; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(sent.isCompleted, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      wait.complete((200, [_bed(1, 'PRESENT')]));
      await tester.pump();
      expect(find.text('Bed BED-1'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Oak Grove'), findsOneWidget);
      expect(find.text(_roomName), findsNothing);
      expect(find.text('Bed BED-1'), findsNothing);
    },
  );
}
