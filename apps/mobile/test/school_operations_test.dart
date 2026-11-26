import 'dart:async';
import 'dart:ui' show Size;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable, ScrollableState, TextField;

import 'my_children_test.dart' show activeMember, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/operations';
const _cap = '$_root/capabilities';
const _overview = '$_root/overview';
const _day = '2028-02-29';
const _today = '2028-03-01';
const _first = '2028-01-31';
const _clock = {
  'schoolToday': _today,
  'earliestAttendanceDay': _first,
  'timezone': 'Asia/Kolkata',
};
final _staffData = {
  ...activeMember,
  'permissions': ['analytics.overview.read'],
};

Map<String, Object?> snapshot([String day = _day]) => {
  ..._clock,
  'attendanceDay': day,
  'learners': {'rostered': 5, 'placedToday': 3},
  'attendance': {
    'marked': 2,
    'present': 1,
    'late': 0,
    'absent': 1,
    'excused': 0,
  },
  'admissions': null,
  'libraryInventory': {'publishedTitles': 0, 'physicalCopies': 0},
  'circulation': null,
  'transport': {'publishedRoutes': 1},
  'hostel': null,
};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [_staffData]),
  _cap => (200, {..._clock, 'enabled': true}),
  _overview => (200, snapshot(r.queryParameters['day'] as String)),
  _ => (404, null),
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final staff = SchoolMembership.fromJson(_staffData);
  final selected = DateTime.utc(2028, 2, 29);

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> signIn() async {
    await session.restore();
    await session.signIn();
  }

  Future<void> tapList(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      140,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> mount(WidgetTester tester, DirectoryAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await signIn();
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

  Future<void> open(WidgetTester tester, DirectoryAdapter adapter) async {
    await mount(tester, adapter);
    await tapList(tester, 'Operations overview');
  }

  Future<void> enterDate(WidgetTester tester, String day) async {
    await tester.enterText(find.byType(TextField), day);
    await tester.pump();
  }

  test(
    'exact date GET uses school window; unavailable groups are distinct from zero',
    () async {
      final adapter = DirectoryAdapter(_standard);
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.operationsAccess(staff);
      expect(access.window.schoolToday, DateTime.utc(2028, 3, 1));
      expect(access.window.earliestAttendanceDay, DateTime.utc(2028, 1, 31));
      expect(
        access.parseAttendanceDay(_first),
        access.window.earliestAttendanceDay,
      );
      expect(access.parseAttendanceDay(_today), access.window.schoolToday);
      expect(access.parseAttendanceDay('2028-01-30'), isNull);
      expect(access.parseAttendanceDay('2028-03-02'), isNull);
      expect(access.parseAttendanceDay('2028-02-30'), isNull);
      final overview = await directory.schoolOperations(
        staff,
        access,
        selected,
      );
      expect(overview.attendanceDay, selected);
      expect(overview.window.timezone, 'Asia/Kolkata');
      final groups = {
        for (final section in overview.sections) section.area: section.metrics,
      };
      expect(groups[OperationsArea.admissions], isNull);
      expect(groups[OperationsArea.circulation], isNull);
      expect(groups[OperationsArea.hostel], isNull);
      expect(
        groups[OperationsArea.libraryInventory]?.map((stat) => stat.count),
        [0, 0],
      );
      expect(groups[OperationsArea.attendance]?.map((stat) => stat.count), [
        2,
        1,
        0,
        1,
        0,
      ]);
      expect(adapter.requests.map((r) => r.path), [_cap, _cap, _overview]);
      expect(
        adapter.requests.every((r) => r.method == 'GET' && !r.followRedirects),
        isTrue,
      );
      expect(adapter.requests.last.headers['Cache-Control'], 'no-store');
      expect(adapter.requests.last.queryParameters, {'day': _day});
    },
  );

  test(
    'missing grant, cross-school handle, wrong directory and locked epoch do not probe',
    () async {
      final adapter = DirectoryAdapter(_standard);
      dio.httpClientAdapter = adapter;
      await signIn();
      final denied = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.operationsAccess(SchoolMembership.fromJson(activeMember)),
        denied,
      );
      final access = await directory.operationsAccess(staff);
      await expectLater(
        directory.schoolOperations(
          SchoolMembership.fromJson({
            ...otherMember,
            'permissions': ['analytics.overview.read'],
          }),
          access,
          selected,
        ),
        denied,
      );
      await expectLater(
        SchoolDirectory(dio, session).schoolOperations(staff, access, selected),
        denied,
      );
      session.suspendProtectedReads();
      await expectLater(
        directory.schoolOperations(staff, access, selected),
        denied,
      );
      expect(adapter.requests.map((r) => r.path), [_cap]);
    },
  );

  test(
    'module revocation, shifted capability window and invalid dates are rejected before data',
    () async {
      var mode = 0;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _cap when mode == 1 => (403, null),
          _cap when mode == 2 => (
            200,
            {
              'enabled': true,
              'schoolToday': '2028-04-01',
              'earliestAttendanceDay': '2028-03-02',
              'timezone': 'Asia/Kolkata',
            },
          ),
          _ => _standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.operationsAccess(staff);
      final badDate = failure(DirectoryFailureKind.invalidDate);
      await expectLater(
        directory.schoolOperations(staff, access, DateTime.utc(2028, 3, 2)),
        badDate,
      );
      await expectLater(
        directory.schoolOperations(
          staff,
          access,
          selected.add(const Duration(hours: 1)),
        ),
        badDate,
      );
      mode = 1;
      await expectLater(
        directory.schoolOperations(staff, access, selected),
        failure(DirectoryFailureKind.forbidden),
      );
      mode = 2;
      await expectLater(
        directory.schoolOperations(staff, access, selected),
        badDate,
      );
      expect(adapter.requests.map((r) => r.path), [_cap, _cap, _cap]);
    },
  );

  test(
    'reject malformed counts, inconsistent totals, missing scopes and date/zone conflicts',
    () async {
      dio.httpClientAdapter = DirectoryAdapter(_standard);
      await signIn();
      final access = await directory.operationsAccess(staff);
      for (final malformed in [
        {...snapshot(), 'attendanceDay': _today},
        {...snapshot(), 'timezone': 'UTC+05:30'},
        {...snapshot(), 'earliestAttendanceDay': '2028-01-30'},
        {
          ...snapshot(),
          'attendance': {
            'marked': 2,
            'present': 1,
            'late': 0,
            'absent': 0,
            'excused': 0,
          },
        },
        {
          ...snapshot(),
          'learners': {'rostered': 1, 'placedToday': 2},
        },
        {
          ...snapshot(),
          'circulation': {'openLoans': 5, 'overdueToday': 6},
        },
        {
          ...snapshot(),
          'transport': {'publishedRoutes': -1},
        },
        {
          ...snapshot(),
          'transport': {'publishedRoutes': 1.5},
        },
        {
          ...snapshot(),
          'transport': {'publishedRoutes': 9007199254740992},
        },
        snapshot()..remove('hostel'),
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _overview ? (200, malformed) : _standard(r),
        );
        await expectLater(
          directory.schoolOperations(staff, access, selected),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      for (final wire in [
        {'enabled': true},
        {..._clock, 'enabled': 'true'},
        {..._clock, 'enabled': true, 'schoolToday': '2028-02-30'},
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _cap ? (200, wire) : _standard(r),
        );
        await expectLater(
          directory.operationsAccess(staff),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
    },
  );

  testWidgets(
    'only staff with explicit grant see the operations tool; disabled gets no data',
    (tester) async {
      final ordinary = DirectoryAdapter(
        (r) => r.path == membershipPath ? (200, [activeMember]) : _standard(r),
      );
      await mount(tester, ordinary);
      final scroll = find.byType(Scrollable).first;
      final position = tester.state<ScrollableState>(scroll).position;
      for (var step = 0; step < 8; step++) {
        position.jumpTo(position.maxScrollExtent);
        await tester.pumpAndSettle();
      }
      expect(find.text('Operations overview'), findsNothing);
      expect(ordinary.requests.map((r) => r.path), [membershipPath]);
    },
  );

  testWidgets(
    'narrow view requires explicit date; labels null as not available while zero counts remain exact',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _overview
            ? (
                200,
                {
                  ...snapshot(),
                  'student': 'Private learner',
                  'studentId': 'Internal ID',
                },
              )
            : _standard(r),
      );
      await open(tester, adapter);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 680);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      await enterDate(tester, '2028-02-30');
      await tapList(tester, 'Show operations overview');
      expect(
        find.textContaining('within the displayed school range'),
        findsOneWidget,
      );
      expect(adapter.requests.where((r) => r.path == _overview), isEmpty);
      await enterDate(tester, _day);
      await tapList(tester, 'Show operations overview');
      expect(
        find.textContaining('Attendance date: Tuesday, February 29, 2028'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Current school date: Wednesday, March 1, 2028'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('Published titles: 0').hitTestable(),
        130,
      );
      expect(find.text('Not available'), findsWidgets);
      expect(find.text('Admission cases: 0'), findsNothing);
      expect(find.text('Private learner'), findsNothing);
      expect(find.text('Internal ID'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _overview), hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'server rejects moved date window; expiry and revocation clear previous counts',
    (tester) async {
      var state = 0;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _overview when state == 1 => (400, null),
          _cap when state == 2 => (200, {'enabled': false}),
          _ => _standard(r),
        },
      );
      await open(tester, adapter);
      await enterDate(tester, _day);
      await tapList(tester, 'Show operations overview');
      expect(find.text('Student records: 5'), findsOneWidget);
      state = 1;
      await tapList(tester, 'Refresh overview');
      expect(find.text('Attendance date is not available'), findsOneWidget);
      expect(find.text('Student records: 5'), findsNothing);
      state = 2;
      await tester.tap(find.text('Change attendance date'));
      await tester.pumpAndSettle();
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _overview), hasLength(2));
    },
  );

  testWidgets(
    'changing date cancels old results and locking cancels current snapshot',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final later = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path != _overview
            ? _standard(r)
            : r.queryParameters['day'] == _day
            ? pending.future
            : later.future,
      );
      await open(tester, adapter);
      await enterDate(tester, _day);
      await tapList(tester, 'Show operations overview', settle: false);
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final old = adapter.requests.last;
      expect(old.path, _overview);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      await enterDate(tester, _today);
      await tapList(tester, 'Show operations overview', settle: false);
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final current = adapter.requests.last;
      expect(current.path, _overview);
      expect(current.queryParameters, {'day': _today});
      pending.complete((200, snapshot()));
      await tester.pump();
      expect(find.text('Student records: 5'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(current.cancelToken?.isCancelled, isTrue);
      later.complete((200, snapshot(_today)));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Student records: 5'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(adapter.requests.where((r) => r.path == _overview), hasLength(2));
    },
  );
}
