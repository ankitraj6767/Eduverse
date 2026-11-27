import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable, Size;

import 'my_children_test.dart'
    show activeMember, anotherSchoolId, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _a = '/api/v1/schools/$schoolId/my-library/capability';
const _b = '/api/v1/schools/$anotherSchoolId/my-library/capability';
const _tile = 'Library catalog';
const _staffTile = 'Staff library circulation';
const _near = 'Learning courses';
const _yes = (200, {'enabled': true});

void main() {
  late Dio dio;
  late WorkspaceSession session;

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
  });
  tearDown(() {
    dio.close(force: true);
    session.dispose();
  });

  Future<void> mount(WidgetTester tester, DirectoryAdapter adapter) async {
    await tester.binding.setSurfaceSize(const Size(720, 920));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWithValue(
            WorkspaceRuntime.forSchoolWorkspace(dio, session),
          ),
        ],
        child: const EduverseApp(initialLocation: '/workspace'),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> select(WidgetTester tester, String school) async {
    await tester.tap(find.text(school));
    await tester.pumpAndSettle();
  }

  Future<void> nearLibrary(WidgetTester tester) async {
    final nearby = find.text(_near).hitTestable();
    await tester.scrollUntilVisible(
      nearby,
      125,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(nearby, findsOneWidget);
  }

  Iterable<String> libraryRequests(DirectoryAdapter adapter) => adapter.requests
      .map((r) => r.path)
      .where((path) => path.contains('library'));

  testWidgets(
    'disabled member capability hides catalogue without opening data',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [activeMember]),
          _a => (403, null),
          _ => (404, null),
        },
      );
      await mount(tester, adapter);
      expect(libraryRequests(adapter), isEmpty);
      await select(tester, 'Oak Grove');
      await nearLibrary(tester);
      expect(find.text(_tile), findsNothing);
      expect(libraryRequests(adapter), [_a]);
    },
  );

  testWidgets(
    'member probe failure leaves independently granted staff tile intact',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (
            200,
            [
              {
                ...activeMember,
                'permissions': ['library.loans.read'],
              },
            ],
          ),
          _a => (503, null),
          _ => (404, null),
        },
      );
      await mount(tester, adapter);
      await select(tester, 'Oak Grove');
      await nearLibrary(tester);
      expect(find.text(_tile), findsNothing);
      expect(find.text(_staffTile), findsOneWidget);
      expect(libraryRequests(adapter), [_a]);
    },
  );

  testWidgets(
    'late A cannot affect B and catalogue reauthorizes after the B tap',
    (tester) async {
      final pendingA = Completer<(int, Object?)>();
      final pendingB = Completer<(int, Object?)>();
      var bEnabled = true;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [activeMember, otherMember]),
          _a => pendingA.future,
          _b => bEnabled ? pendingB.future : (403, null),
          _ => (404, null),
        },
      );
      await mount(tester, adapter);
      await select(tester, 'Oak Grove');
      await nearLibrary(tester);
      expect(find.text(_tile), findsNothing);
      final old = adapter.requests.singleWhere((r) => r.path == _a);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      await select(tester, 'Cedar Creek');
      expect(find.text('Cedar Creek').hitTestable(), findsOneWidget);
      expect(find.text('Oak Grove'), findsNothing);
      await nearLibrary(tester);
      expect(find.text(_tile), findsNothing);
      pendingA.complete(_yes);
      await tester.pumpAndSettle();
      // A's late affirmative response must not make B's tile visible.
      expect(find.text(_tile), findsNothing);
      expect(libraryRequests(adapter), [_a, _b]);
      pendingB.complete(_yes);
      await tester.pumpAndSettle();
      expect(find.text(_tile), findsOneWidget);

      bEnabled = false;
      final visible = find.text(_tile).hitTestable();
      await tester.scrollUntilVisible(
        visible,
        -100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(visible);
      await tester.pumpAndSettle();
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(libraryRequests(adapter), [_a, _b, _b]);
    },
  );

  testWidgets(
    'foreground lock cancels pending module read before a new school selection',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      var fresh = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [activeMember]),
          _a => fresh ? _yes : pending.future,
          _ => (404, null),
        },
      );
      await mount(tester, adapter);
      await select(tester, 'Oak Grove');
      await nearLibrary(tester);
      final request = adapter.requests.singleWhere((r) => r.path == _a);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(request.cancelToken?.isCancelled, isTrue);
      pending.complete(_yes);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(_tile), findsNothing);
      expect(libraryRequests(adapter), [_a]);
      fresh = true;
      await select(tester, 'Oak Grove');
      await nearLibrary(tester);
      expect(find.text(_tile), findsOneWidget);
      expect(libraryRequests(adapter), [_a, _a]);
    },
  );
}
