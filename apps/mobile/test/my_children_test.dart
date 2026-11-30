import 'dart:async';
import 'dart:ui' show Size;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/design_system/edu_theme.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Color, ListTile, OutlinedButton, Theme;

import 'workspace_directory_test.dart'
    show DirectoryAdapter, allowedSchool, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const anotherSchoolId = 'c9e8f72a-a3ae-48ed-82e2-54e7db25225e';
const membershipPath = '/api/v1/me/schools';
const childrenPath = '/api/v1/schools/$schoolId/my-children';
const otherChildrenPath = '/api/v1/schools/$anotherSchoolId/my-children';
final activeMember = {...allowedSchool, 'permissions': <String>[]};
final otherMember = {
  ...activeMember,
  'id': anotherSchoolId,
  'slug': 'cedar-creek',
  'displayName': 'Cedar Creek',
};

Map<String, String> child(int i) {
  final suffix = i.toString().padLeft(12, '0');
  return {
    'studentId': '8cb0ef04-16c8-4ba1-be24-$suffix',
    'displayName': 'Linked child $i',
  };
}

List<Map<String, String>> fullPage() => List.generate(50, (i) => child(i + 1));

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(activeMember);
  final other = SchoolMembership.fromJson(otherMember);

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

  Future<void> mount(
    WidgetTester tester,
    DirectoryAdapter adapter, {
    bool withAppearance = false,
  }) async {
    dio.httpClientAdapter = adapter;
    await signIn();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWithValue(
            withAppearance
                ? WorkspaceRuntime.forSchoolWorkspace(dio, session)
                : WorkspaceRuntime(session, directory),
          ),
        ],
        child: const EduverseApp(initialLocation: '/workspace'),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, String name) async {
    await tester.tap(find.text(name));
    await tester.pumpAndSettle();
    final button = find.text('My children');
    await tester.scrollUntilVisible(button, 140);
    await tester.tap(button);
    await tester.pump();
  }

  test(
    'uses scope-specific GET, no broad roles and the exact ordered UUID cursor',
    () async {
      final adapter = DirectoryAdapter(
        (r) => (
          200,
          r.queryParameters['after'] == null ? fullPage() : [child(51)],
        ),
      );
      dio.httpClientAdapter = adapter;
      await expectLater(
        directory.myChildren(school),
        failure(DirectoryFailureKind.signInRequired),
      );
      expect(adapter.requests, isEmpty);
      await signIn();
      expect(school.permissions, isEmpty);
      final first = await directory.myChildren(school);
      expect(first.children.first.displayName, 'Linked child 1');
      final second = await directory.myChildren(school, after: first.next);
      expect(second.children.single.displayName, 'Linked child 51');
      expect(second.next, isNull);
      for (final request in adapter.requests) {
        expect(request.method, 'GET');
        expect(request.path, childrenPath);
        expect(request.headers['Authorization'], 'Bearer access-initial');
        expect(request.headers['Cache-Control'], 'no-store');
        expect(request.followRedirects, isFalse);
        expect(request.data, isNull);
      }
      expect(adapter.requests.first.queryParameters, {'limit': 50});
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': child(50)['studentId'],
      });
    },
  );

  test(
    'cursors are rejected across school, directory, privacy epoch or signed-in generation',
    () async {
      final adapter = DirectoryAdapter((_) => (200, fullPage()));
      dio.httpClientAdapter = adapter;
      await signIn();
      final first = (await directory.myChildren(school)).next!;
      await expectLater(
        directory.myChildren(other, after: first),
        failure(DirectoryFailureKind.forbidden),
      );
      await expectLater(
        SchoolDirectory(dio, session).myChildren(school, after: first),
        failure(DirectoryFailureKind.forbidden),
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      await expectLater(
        directory.myChildren(school, after: first),
        failure(DirectoryFailureKind.forbidden),
      );
      final second = (await directory.myChildren(school)).next!;
      await session.signOut();
      await session.signIn();
      await expectLater(
        directory.myChildren(school, after: second),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, hasLength(2));
    },
  );

  test(
    'rejects malformed UUIDs, duplicate or backwards rows and oversized pages',
    () async {
      await signIn();
      for (final badRows in [
        [
          {...child(1), 'studentId': 'not-a-uuid'},
        ],
        [child(1), child(1)],
        [child(2), child(1)],
        List.generate(51, (i) => child(i + 1)),
      ]) {
        dio.httpClientAdapter = DirectoryAdapter((_) => (200, badRows));
        await expectLater(
          directory.myChildren(school),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      dio.httpClientAdapter = DirectoryAdapter(
        (r) => (
          200,
          r.queryParameters['after'] == null ? fullPage() : [child(50)],
        ),
      );
      final first = await directory.myChildren(school);
      await expectLater(
        directory.myChildren(school, after: first.next),
        failure(DirectoryFailureKind.invalidResponse),
      );
    },
  );

  testWidgets(
    'family view at large text displays names only and supports revocation refresh',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [activeMember]),
          childrenPath => (200, revoked ? [] : [child(1)]),
          _ => (404, null),
        },
      );
      await mount(tester, adapter);
      await open(tester, 'Oak Grove');
      await tester.pumpAndSettle();
      expect(find.text('Linked child 1'), findsOneWidget);
      expect(find.text(child(1)['studentId']!), findsNothing);
      final row = tester.widget<ListTile>(
        find.ancestor(
          of: find.text('Linked child 1'),
          matching: find.byType(ListTile),
        ),
      );
      expect(row.onTap, isNull);
      revoked = true;
      await tester.tap(find.text('Refresh children'));
      await tester.pumpAndSettle();
      expect(find.text('Linked child 1'), findsNothing);
      expect(
        find.text('No children are linked to your account at this school.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        childrenPath,
        childrenPath,
      ]);
    },
  );

  testWidgets(
    'family shortcuts from a retired child page cannot start protected reads',
    (tester) async {
      const homeworkPath = '/api/v1/schools/$schoolId/my-homework';
      final pending = Completer<(int, Object?)>();
      var refresh = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [activeMember]),
          childrenPath => refresh ? pending.future : (200, [child(1)]),
          homeworkPath => (200, []),
          _ => (404, null),
        },
      );
      await mount(tester, adapter);
      await open(tester, 'Oak Grove');
      await tester.pumpAndSettle();

      void Function() shortcut(String label) => tester
          .widget<OutlinedButton>(
            find.ancestor(
              of: find.text(label),
              matching: find.byWidgetPredicate(
                (widget) => widget is OutlinedButton,
              ),
            ),
          )
          .onPressed!;
      final retired = [
        shortcut('View family invoices'),
        shortcut('View family homework'),
        shortcut('View examinations'),
      ];
      refresh = true;
      await tester.tap(find.text('Refresh children'));
      for (final action in retired) {
        action();
      }
      await tester.pump();
      pending.complete((200, [child(2)]));
      await tester.pumpAndSettle();
      for (final action in retired) {
        action();
      }
      await tester.pumpAndSettle();
      expect(find.text('Linked child 2'), findsOneWidget);
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        childrenPath,
        childrenPath,
      ]);

      await tester.tap(find.text('View family homework'));
      await tester.pumpAndSettle();
      expect(find.text('Family homework'), findsOneWidget);
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        childrenPath,
        childrenPath,
        homeworkPath,
        childrenPath, // Empty homework requires current same-school proof.
      ]);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'a shortcut cannot dispatch after the workspace privacy scope is retired',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [activeMember]),
          childrenPath => (200, [child(1)]),
          _ => (404, null),
        },
      );
      await mount(tester, adapter);
      await open(tester, 'Oak Grove');
      await tester.pumpAndSettle();
      final action = tester
          .widget<OutlinedButton>(
            find.ancestor(
              of: find.text('View family homework'),
              matching: find.byWidgetPredicate(
                (widget) => widget is OutlinedButton,
              ),
            ),
          )
          .onPressed!;
      session.suspendProtectedReads();
      action();
      await tester.pump();
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        childrenPath,
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'next page removes the prior names before response; 403 is not empty',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [activeMember]),
          childrenPath =>
            r.queryParameters['after'] == null
                ? (200, fullPage())
                : pending.future,
          _ => (404, null),
        },
      );
      await mount(tester, adapter);
      await open(tester, 'Oak Grove');
      await tester.pumpAndSettle();
      final next = find.text('Next page').hitTestable();
      await tester.scrollUntilVisible(next, 240);
      expect(find.text('Linked child 50'), findsOneWidget);
      await tester.tap(next);
      await tester.pump();
      expect(find.text('Linked child 50'), findsNothing);
      pending.complete((403, null));
      await tester.pumpAndSettle();
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(
        find.text('No children are linked to your account at this school.'),
        findsNothing,
      );
      expect(find.text('Linked child 50'), findsNothing);
    },
  );

  testWidgets(
    'direct switch cancels old child load, restores neutral picker, and waits for B selection',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      const appearanceA = '/api/v1/schools/$schoolId/workspace-appearance';
      const appearanceB =
          '/api/v1/schools/$anotherSchoolId/workspace-appearance';
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [activeMember, otherMember]),
          appearanceA => (
            200,
            {'schoolId': schoolId, 'schemaVersion': 1, 'accent': '#A12741'},
          ),
          appearanceB => (
            200,
            {
              'schoolId': anotherSchoolId,
              'schemaVersion': 1,
              'accent': '#155EE5',
            },
          ),
          childrenPath => pending.future,
          otherChildrenPath => (200, [child(2)]),
          _ => (404, null),
        },
      );
      await mount(tester, adapter, withAppearance: true);
      final account = session.generation;
      final epoch = session.protectedReadEpoch;
      final neutral = Theme.of(
        tester.element(find.text('Oak Grove')),
      ).colorScheme;
      await open(tester, 'Oak Grove');
      await tester.pump(const Duration(milliseconds: 30));

      final switchAction = find.text('Choose another school').hitTestable();
      expect(switchAction, findsOneWidget);
      expect(
        Theme.of(tester.element(switchAction)).colorScheme,
        EduTheme.build(
          neutral.brightness,
          brand: const Color(0xffa12741),
        ).colorScheme,
      );
      final old = adapter.requests.singleWhere((r) => r.path == childrenPath);
      await tester.tap(switchAction);
      expect(old.cancelToken?.isCancelled, isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Your schools'), findsOneWidget);
      expect(find.text('Choose another school'), findsNothing);
      expect(
        Theme.of(tester.element(find.text('Oak Grove'))).colorScheme,
        neutral,
      );
      expect(
        adapter.requests.where((r) => r.path == membershipPath),
        hasLength(2),
      );
      expect(
        adapter.requests.where(
          (r) => r.path == appearanceB || r.path == otherChildrenPath,
        ),
        isEmpty,
      );

      await open(tester, 'Cedar Creek');
      await tester.pumpAndSettle();
      final linkedB = find.text('Linked child 2');
      expect(linkedB, findsOneWidget);
      final brandB = EduTheme.build(
        neutral.brightness,
        brand: const Color(0xff155ee5),
      ).colorScheme;
      expect(Theme.of(tester.element(linkedB)).colorScheme, brandB);

      // The adapter completes A even though its transport token was cancelled.
      pending.complete((200, [child(1)]));
      await tester.pumpAndSettle();
      expect(find.text('Linked child 1'), findsNothing);
      expect(Theme.of(tester.element(linkedB)).colorScheme, brandB);
      expect(session.phase, SessionPhase.signedIn);
      expect(session.generation, account);
      expect(session.protectedReadEpoch, epoch);
      expect(
        adapter.requests.where((r) => r.path == childrenPath),
        hasLength(1),
      );
      expect(
        adapter.requests.where((r) => r.path == otherChildrenPath),
        hasLength(1),
      );
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'school switch cancels the old child request and cannot show its late results',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [activeMember, otherMember]),
          childrenPath => pending.future,
          otherChildrenPath => (200, [child(2)]),
          _ => (404, null),
        },
      );
      await mount(tester, adapter);
      await open(tester, 'Oak Grove');
      await tester.pump(const Duration(milliseconds: 30));
      final old = adapter.requests.last;
      expect(old.path, childrenPath);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await open(tester, 'Cedar Creek');
      await tester.pumpAndSettle();
      expect(find.text('Linked child 2'), findsOneWidget);
      pending.complete((200, [child(1)]));
      await tester.pumpAndSettle();
      expect(find.text('Linked child 1'), findsNothing);
      await tester.tap(find.byTooltip('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Linked child 2'), findsNothing);
    },
  );

  testWidgets(
    'one guardian reads both school lists and returning does not restore cancelled children',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(420, 850);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      const oakInitial = 'Oak original synthetic child';
      const oakFresh = 'Oak fresh synthetic child';
      const oakRetired = 'Oak cancelled synthetic result';
      const cedarChild = 'Cedar synthetic child';
      const cedarPeer = 'Cedar second synthetic child';
      const cedarRetired = 'Cedar cancelled synthetic result';
      final lateOak = Completer<(int, Object?)>();
      final lateCedar = Completer<(int, Object?)>();
      final reopenedOak = Completer<(int, Object?)>();
      // An ID is only school-local. This intentionally recurs in both schools,
      // while the fresh responses carry different authorized display names.
      final repeatedId = child(1)['studentId']!;
      Map<String, String> named(String name) => {
        'studentId': repeatedId,
        'displayName': name,
      };
      var oakReads = 0;
      var cedarReads = 0;
      final wire = DirectoryAdapter((r) {
        if (r.path == membershipPath) {
          return (200, [activeMember, otherMember]);
        }
        if (r.path == childrenPath) {
          return switch (++oakReads) {
            1 => (200, [named(oakInitial)]),
            2 => lateOak.future,
            3 => reopenedOak.future,
            _ => (500, null),
          };
        }
        if (r.path == otherChildrenPath) {
          return switch (++cedarReads) {
            1 => (
              200,
              [
                named(cedarChild),
                {...child(2), 'displayName': cedarPeer},
              ],
            ),
            2 => lateCedar.future,
            _ => (500, null),
          };
        }
        return (404, null);
      });
      await mount(tester, wire);
      final generation = session.generation;
      final epoch = session.protectedReadEpoch;

      Future<RequestOptions> nextRead(int before, String path) async {
        for (var i = 0; i < 25 && wire.requests.length == before; i++) {
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(wire.requests, hasLength(before + 1));
        expect(wire.requests.last.path, path);
        return wire.requests.last;
      }

      Future<RequestOptions> refresh(String path) async {
        final before = wire.requests.length;
        await tester.tap(find.text('Refresh children').hitTestable());
        await tester.pump();
        return nextRead(before, path);
      }

      Future<void> chooseAnother(RequestOptions pending) async {
        final before = wire.requests.length;
        final choose = find.text('Choose another school').hitTestable();
        expect(choose, findsOneWidget);
        await tester.tap(choose);
        await tester.pumpAndSettle();
        expect(pending.cancelToken?.isCancelled, isTrue);
        expect(find.text('Your schools'), findsOneWidget);
        expect(wire.requests.skip(before).map((r) => r.path), [membershipPath]);
      }

      await open(tester, 'Oak Grove');
      await tester.pumpAndSettle();
      expect(find.text(oakInitial), findsOneWidget);
      expect(find.text(cedarChild), findsNothing);
      final retiredOak = await refresh(childrenPath);
      expect(find.text(oakInitial), findsNothing);
      await chooseAnother(retiredOak);

      await open(tester, 'Cedar Creek');
      await tester.pumpAndSettle();
      expect(find.text(cedarChild), findsOneWidget);
      expect(find.text(cedarPeer), findsOneWidget);
      expect(find.text(oakInitial), findsNothing);
      final retiredCedar = await refresh(otherChildrenPath);
      expect(find.text(cedarChild), findsNothing);
      expect(find.text(cedarPeer), findsNothing);
      await chooseAnother(retiredCedar);

      final beforeReopen = wire.requests.length;
      await open(tester, 'Oak Grove');
      final currentOak = await nextRead(beforeReopen, childrenPath);
      // Deliver an older result for the same school while the reopened page is
      // still waiting, then deliver the old other-school response after it loads.
      lateOak.complete((200, [named(oakRetired)]));
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        expect(find.text(oakRetired), findsNothing);
        expect(find.text(oakInitial), findsNothing);
        expect(find.text(oakFresh), findsNothing);
      }
      expect(currentOak.cancelToken?.isCancelled, isFalse);

      reopenedOak.complete((200, [named(oakFresh)]));
      await tester.pumpAndSettle();
      expect(find.text(oakFresh), findsOneWidget);
      lateCedar.complete((200, [named(cedarRetired)]));
      await tester.pumpAndSettle();
      expect(find.text(oakFresh), findsOneWidget);
      for (final retired in [
        oakInitial,
        oakRetired,
        cedarChild,
        cedarPeer,
        cedarRetired,
      ]) {
        expect(find.text(retired), findsNothing);
      }
      expect(find.text(repeatedId), findsNothing);
      expect(session.phase, SessionPhase.signedIn);
      expect(session.generation, generation);
      expect(session.protectedReadEpoch, epoch);
      expect(wire.requests.map((r) => r.path), [
        membershipPath,
        childrenPath,
        childrenPath,
        membershipPath,
        otherChildrenPath,
        otherChildrenPath,
        membershipPath,
        childrenPath,
      ]);
      for (final request in wire.requests) {
        expect(request.method, 'GET');
        expect(request.data, isNull);
        expect(request.headers['Authorization'], 'Bearer access-initial');
        expect(request.headers['Cache-Control'], 'no-store');
        expect(request.followRedirects, isFalse);
        if (request.path != membershipPath) {
          expect(request.queryParameters, {'limit': 50});
        }
      }
      expect(tester.takeException(), isNull);
    },
  );
}
