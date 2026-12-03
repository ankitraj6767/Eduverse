import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/design_system/edu_theme.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Brightness, Color, ColorScheme, ListTile, Theme;

import 'my_children_test.dart'
    show
        activeMember,
        anotherSchoolId,
        child,
        childrenPath,
        membershipPath,
        otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _a = '/api/v1/schools/$schoolId/workspace-appearance';
const _b = '/api/v1/schools/$anotherSchoolId/workspace-appearance';
const _accentA = '#a12741';
const _accentB = '#155ee5';
const _seedA = Color(0xffa12741);
const _seedB = Color(0xff155ee5);
const _dashboard = 'School tools · Read only';

Map<String, Object?> _brand(String id, String accent) => {
  'schoolId': id,
  'schemaVersion': 1,
  'accent': accent,
};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [activeMember, otherMember]),
  _a => (200, _brand(schoolId, _accentA)),
  _b => (200, _brand(anotherSchoolId, _accentB)),
  childrenPath => (200, [child(1)]),
  _ => (404, null),
};

class _RawAccentAdapter extends DirectoryAdapter {
  _RawAccentAdapter() : super(_standard);

  String body = '';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (options.path != _a) return super.fetch(options, data, cancel);
    requests.add(options);
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(activeMember);

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> login(DirectoryAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
  }

  Future<void> mount(WidgetTester tester, DirectoryAdapter adapter) async {
    await login(adapter);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // Exact production composition seam; not a fake appearance reader.
          workspaceProvider.overrideWithValue(
            WorkspaceRuntime.withSchoolAppearance(session, directory),
          ),
        ],
        child: const EduverseApp(initialLocation: '/workspace'),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> select(WidgetTester tester, String schoolName) async {
    await tester.tap(find.text(schoolName));
    await tester.pumpAndSettle();
  }

  ColorScheme schemeAt(WidgetTester tester, String label) =>
      Theme.of(tester.element(find.text(label))).colorScheme;

  test(
    'exact selected-member GET is no-store, authenticated and does not retry or fall back',
    () async {
      var status = 200;
      final adapter = DirectoryAdapter(
        (r) => r.path == _a && status != 200 ? (status, null) : _standard(r),
      );
      await login(adapter);
      final actual = await directory.workspaceSchoolAccent(
        school,
        cancel: CancelToken(),
      );
      expect(actual, 0xffa12741);
      final request = adapter.requests.single;
      expect(request.path, _a);
      expect(request.method, 'GET');
      expect(request.queryParameters, isEmpty);
      expect(request.data, isNull);
      expect(request.headers['Authorization'], startsWith('Bearer '));
      expect(request.headers['Cache-Control'], 'no-store');
      expect(request.followRedirects, isFalse);
      for (final code in [401, 403, 404, 500]) {
        status = code;
        expect(
          await directory.workspaceSchoolAccent(school, cancel: CancelToken()),
          isNull,
        );
      }
      expect(adapter.requests.map((r) => r.path), List.filled(5, _a));
    },
  );

  test(
    'closed exact wire neutralizes wrong schema/school, duplicates and oversized data',
    () async {
      final adapter = _RawAccentAdapter();
      await login(adapter);
      const valid =
          '{"schoolId":"$schoolId","schemaVersion":1,"accent":"$_accentA"}';
      adapter.body = valid.replaceFirst('"accent"', r'"acc\u0065nt"');
      expect(
        await directory.workspaceSchoolAccent(school, cancel: CancelToken()),
        0xffa12741,
      );
      for (final bad in [
        valid.replaceFirst(schoolId, anotherSchoolId),
        valid.replaceFirst('Version":1', 'Version":2'),
        valid.replaceFirst('Version":1', 'Version":1.0'),
        valid.replaceFirst(_accentA, 'unsupported'),
        valid.replaceFirst('"accent"', '"theme"'),
        '{"accent":"$_accentB",${valid.substring(1)}',
        r'{"acc\u0065nt":"#155ee5",' + valid.substring(1),
        '[$valid]',
      ]) {
        adapter.body = bad;
        expect(
          await directory.workspaceSchoolAccent(school, cancel: CancelToken()),
          isNull,
        );
      }
      adapter.body = valid.padRight(513);
      final token = CancelToken();
      expect(
        await directory.workspaceSchoolAccent(school, cancel: token),
        isNull,
      );
      expect(token.isCancelled, isTrue);
    },
  );

  test(
    'pre-existing cancellation or suspension cannot probe appearance',
    () async {
      final adapter = DirectoryAdapter(_standard);
      await login(adapter);
      expect(
        await directory.workspaceSchoolAccent(
          school,
          cancel: CancelToken()..cancel(),
        ),
        isNull,
      );
      final epoch = session.suspendProtectedReads();
      expect(
        await directory.workspaceSchoolAccent(school, cancel: CancelToken()),
        isNull,
      );
      await session.resumeProtectedReads(epoch, revalidate: true);
      expect(adapter.requests, isEmpty);
    },
  );

  testWidgets(
    'switch cancels delayed A and only B gets themed, then Back is immediately neutral',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _a ? pending.future : _standard(r),
      );
      await mount(tester, adapter);
      expect(adapter.requests.map((r) => r.path), [membershipPath]);
      final base = schemeAt(tester, 'Oak Grove');
      await select(tester, 'Oak Grove');
      expect(schemeAt(tester, _dashboard), base);
      final oldA = adapter.requests.last;
      expect(oldA.path, _a);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(oldA.cancelToken?.isCancelled, isTrue);
      await select(tester, 'Cedar Creek');
      final onlyB = EduTheme.build(base.brightness, brand: _seedB).colorScheme;
      expect(schemeAt(tester, _dashboard), onlyB);

      pending.complete((200, _brand(schoolId, _accentA)));
      await tester.pumpAndSettle();
      expect(schemeAt(tester, _dashboard), onlyB);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(schemeAt(tester, 'Oak Grove'), base);
      expect(adapter.requests.where((r) => r.path == _a), hasLength(1));
      expect(adapter.requests.where((r) => r.path == _b), hasLength(1));
    },
  );

  testWidgets(
    'lock purges applied accent; fresh exact reopen observes new admin accent',
    (tester) async {
      var accent = _accentA;
      final adapter = DirectoryAdapter(
        (r) => r.path == _a ? (200, _brand(schoolId, accent)) : _standard(r),
      );
      await mount(tester, adapter);
      final neutral = schemeAt(tester, 'Oak Grove');
      await select(tester, 'Oak Grove');
      expect(
        schemeAt(tester, _dashboard),
        EduTheme.build(neutral.brightness, brand: _seedA).colorScheme,
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(find.text(_dashboard), findsNothing);
      expect(schemeAt(tester, 'Workspace hidden'), neutral);
      accent = _accentB;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(schemeAt(tester, 'Oak Grove'), neutral);
      expect(adapter.requests.where((r) => r.path == _a), hasLength(1));
      await select(tester, 'Oak Grove');
      expect(
        schemeAt(tester, _dashboard),
        EduTheme.build(neutral.brightness, brand: _seedB).colorScheme,
      );
      expect(adapter.requests.where((r) => r.path == _a), hasLength(2));
    },
  );

  testWidgets(
    'incompatible appearance falls back while a revoked school tool stays locked after recovery',
    (tester) async {
      var mayReadStudents = true;
      var appearance = _brand(schoolId, _accentA);
      final adapter = DirectoryAdapter((r) {
        if (r.path == membershipPath) {
          return (
            200,
            [
              {
                ...activeMember,
                'permissions': [if (mayReadStudents) 'students.read'],
              },
              otherMember,
            ],
          );
        }
        if (r.path == _a) return (200, appearance);
        return _standard(r);
      });
      await mount(tester, adapter);
      final neutral = schemeAt(tester, 'Oak Grove');
      final studentLabel = find.text('Student directory');
      ListTile studentTool() => tester.widget<ListTile>(
        find.ancestor(of: studentLabel, matching: find.byType(ListTile)),
      );

      Future<void> reopen() async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pumpAndSettle();
        expect(find.text(_dashboard), findsNothing);
        expect(schemeAt(tester, 'Workspace hidden'), neutral);
        final before = adapter.requests.length;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        await select(tester, 'Oak Grove');
        final paths = adapter.requests.skip(before).map((r) => r.path).toList();
        expect(paths, containsAllInOrder([membershipPath, _a]));
      }

      await select(tester, 'Oak Grove');
      final first = EduTheme.build(
        neutral.brightness,
        brand: _seedA,
      ).colorScheme;
      expect(schemeAt(tester, _dashboard), first);
      expect(studentTool().enabled, isTrue);
      expect(studentTool().onTap, isNotNull);

      mayReadStudents = false;
      appearance = {
        ..._brand(schoolId, _accentB),
        'schemaVersion': 2,
        'permissions': ['students.read'],
      };
      await reopen();
      expect(schemeAt(tester, _dashboard), neutral);
      expect(studentTool().enabled, isFalse);
      expect(studentTool().onTap, isNull);
      await tester.tap(studentLabel);
      await tester.pumpAndSettle();
      expect(find.text(_dashboard), findsOneWidget);

      appearance = _brand(schoolId, _accentB);
      await reopen();
      final restored = EduTheme.build(
        neutral.brightness,
        brand: _seedB,
      ).colorScheme;
      expect(schemeAt(tester, _dashboard), restored);
      expect(studentTool().enabled, isFalse);
      expect(studentTool().onTap, isNull);
      await tester.tap(studentLabel);
      await tester.pumpAndSettle();
      expect(find.text(_dashboard), findsOneWidget);
      expect(
        adapter.requests.where((r) => r.path.endsWith('/students')),
        isEmpty,
      );
      expect(adapter.requests.where((r) => r.path == _a), hasLength(3));
    },
  );

  testWidgets(
    'relayed response after epoch suspension is cancelled and cannot recolor picker',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _a ? pending.future : _standard(r),
      );
      await mount(tester, adapter);
      final neutral = schemeAt(tester, 'Oak Grove');
      await select(tester, 'Oak Grove');
      final request = adapter.requests.last;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(request.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _brand(schoolId, _accentA)));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(schemeAt(tester, 'Oak Grove'), neutral);
      expect(adapter.requests.where((r) => r.path == _a), hasLength(1));
    },
  );

  testWidgets(
    'appearance arrival does not remount current school data or change navigation',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _a ? pending.future : _standard(r),
      );
      await mount(tester, adapter);
      final neutral = schemeAt(tester, 'Oak Grove');
      await select(tester, 'Oak Grove');
      await tester.tap(find.text('My children'));
      await tester.pumpAndSettle();
      expect(schemeAt(tester, 'Linked child 1'), neutral);
      pending.complete((200, _brand(schoolId, _accentA)));
      await tester.pumpAndSettle();
      expect(
        schemeAt(tester, 'Linked child 1'),
        EduTheme.build(neutral.brightness, brand: _seedA).colorScheme,
      );
      expect(
        adapter.requests.where((r) => r.path == childrenPath),
        hasLength(1),
      );
    },
  );

  testWidgets(
    'unavailable appearance stays neutral and own tools remain usable',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _a ? (404, null) : _standard(r),
      );
      await mount(tester, adapter);
      final neutral = schemeAt(tester, 'Oak Grove');
      await select(tester, 'Oak Grove');
      expect(schemeAt(tester, _dashboard), neutral);
      await tester.tap(find.text('My children'));
      await tester.pumpAndSettle();
      expect(find.text('Linked child 1'), findsOneWidget);
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        _a,
        childrenPath,
      ]);
    },
  );

  test(
    'selected seeds retain readable light and dark contrast through existing design tokens',
    () {
      for (final b in [Brightness.light, Brightness.dark]) {
        final a = EduTheme.build(b, brand: _seedA).colorScheme;
        final c = EduTheme.build(b, brand: _seedB).colorScheme;
        expect(a.primary, isNot(c.primary));
        for (final s in [a, c]) {
          for (final pair in [
            (s.primary, s.onPrimary),
            (s.surface, s.onSurface),
          ]) {
            final x = pair.$1.computeLuminance();
            final y = pair.$2.computeLuminance();
            final ratio = x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
            expect(ratio, greaterThanOrEqualTo(4.5));
          }
        }
      }
    },
  );
}
