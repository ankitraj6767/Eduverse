import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable, Size;

import 'my_children_test.dart' show activeMember, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/inventory/stock/low-stock';
const _cap = '$_root/capabilities';
const _permission = 'inventory.stock.alerts.read';
const _label = 'Synthetic meter sticks';
const _empty = 'No configured items currently meet their low-stock cutoff.';
final _member = {
  ...activeMember,
  'permissions': [_permission],
};
String _itemId(int n) =>
    'ab7b541f-84c7-4363-aaa2-${n.toString().padLeft(12, '0')}';

Map<String, Object?> _row(int n, {int quantity = 0, int threshold = 0}) => {
  'itemId': _itemId(n),
  'code': 'METER.$n',
  'label': n == 1 ? _label : 'Synthetic item $n',
  'unitLabel': 'sticks',
  'quantity': quantity,
  'threshold': threshold,
};

(int, Object?) _standard(RequestOptions request) => switch (request.path) {
  membershipPath => (200, [_member]),
  _cap => (200, {'canRead': true, 'canManage': false}),
  _root => (200, [_row(1)]),
  _ => (404, null),
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_member);
  final denied = failure(DirectoryFailureKind.forbidden);
  final invalid = failure(DirectoryFailureKind.invalidResponse);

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

  Future<void> tap(
    WidgetTester tester,
    String text, {
    bool settle = true,
  }) async {
    final target = find.text(text).hitTestable();
    await tester.scrollUntilVisible(
      target,
      135,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester,
    DirectoryAdapter adapter, {
    bool enter = true,
    bool settle = true,
  }) async {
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
    if (enter) await tap(tester, 'Low-stock queue', settle: settle);
  }

  test(
    'stock read/manage and alerts manage do not grant queue reads',
    () async {
      var allowed = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == _cap
            ? (200, {'canRead': allowed, 'canManage': true})
            : _standard(r),
      );
      await signIn(adapter);
      for (final permission in [
        'inventory.stock.read',
        'inventory.stock.manage',
        'inventory.assets.read',
        'inventory.stock.alerts.manage',
      ]) {
        final disallowed = SchoolMembership.fromJson({
          ..._member,
          'permissions': [permission],
        });
        await expectLater(directory.schoolLowStockAlerts(disallowed), denied);
      }
      expect(adapter.requests, isEmpty);
      await expectLater(directory.schoolLowStockAlerts(school), denied);
      expect(adapter.requests.map((r) => r.path), [_cap]);
      allowed = true;
      final queue = await directory.schoolLowStockAlerts(school);
      expect(queue.alerts.single.quantity, 0);
      expect(queue.alerts.single.threshold, 0);
      expect(adapter.requests.map((r) => r.path), [_cap, _cap, _root, _cap]);
    },
  );

  test(
    'only dedicated queue GETs; exact bounded cursor tied to school, authority and epoch',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _root
            ? (
                200,
                r.queryParameters.containsKey('after')
                    ? [_row(51)]
                    : List.generate(50, (i) => _row(i + 1)),
              )
            : _standard(r),
      );
      await signIn(adapter);
      final first = await directory.schoolLowStockAlerts(school);
      final before = adapter.requests.length;
      final other = SchoolMembership.fromJson({
        ...otherMember,
        'permissions': [_permission],
      });
      await expectLater(
        directory.schoolLowStockAlerts(other, after: first.next),
        denied,
      );
      final independent = SchoolDirectory(dio, session);
      await expectLater(
        independent.schoolLowStockAlerts(school, after: first.next),
        denied,
      );
      expect(adapter.requests.length, before);
      final next = await directory.schoolLowStockAlerts(
        school,
        after: first.next,
      );
      expect(next.alerts.single.code, 'METER.51');
      expect(next.next, isNull);
      expect(adapter.requests.map((r) => r.path), [
        _cap,
        _root,
        _cap,
        _cap,
        _root,
        _cap,
      ]);
      expect(adapter.requests[4].queryParameters, {
        'limit': 50,
        'after': _itemId(50),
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
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      await expectLater(
        directory.schoolLowStockAlerts(school, after: first.next),
        denied,
      );
      expect(adapter.requests.length, 6);
    },
  );

  test(
    'exact cutoff boundary accepted and invalid or extraneous fields fail closed',
    () async {
      var row = _row(1);
      var badCapability = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _cap when badCapability => (200, {'canRead': true}),
          _root => (200, [row]),
          _ => _standard(r),
        },
      );
      await signIn(adapter);
      for (final bad in <Map<String, Object?>>[
        {'itemId': 'malformed'},
        {'quantity': '1', 'threshold': 2},
        {'quantity': 1.25, 'threshold': 2},
        {'quantity': -1},
        {'quantity': 6, 'threshold': 5},
        {'threshold': null},
        {'threshold': 1000000001},
        {'label': 'Bad\nlabel'},
        {'unitLabel': ''},
        {'code': 'mixedCase'},
        {'actorId': _itemId(1)},
      ]) {
        row = {..._row(1), ...bad};
        await expectLater(directory.schoolLowStockAlerts(school), invalid);
      }
      row = _row(1, quantity: 1000000000, threshold: 1000000000);
      final same = (await directory.schoolLowStockAlerts(school)).alerts.single;
      expect(same.quantity, same.threshold);
      badCapability = true;
      final before = adapter.requests.length;
      await expectLater(directory.schoolLowStockAlerts(school), invalid);
      expect(adapter.requests.skip(before).map((r) => r.path), [_cap]);
    },
  );

  test(
    'oversized, non-monotone, duplicate, and nonexclusive pages are rejected',
    () async {
      List<Map<String, Object?>> first = List.generate(50, (i) => _row(i + 1));
      final adapter = DirectoryAdapter(
        (r) => r.path == _root
            ? (200, r.queryParameters.containsKey('after') ? [_row(50)] : first)
            : _standard(r),
      );
      await signIn(adapter);
      final page = await directory.schoolLowStockAlerts(school);
      await expectLater(
        directory.schoolLowStockAlerts(school, after: page.next),
        invalid,
      );
      for (final list in [
        List.generate(51, (i) => _row(i + 1)),
        [_row(3), _row(2)],
        [_row(3), _row(3)],
      ]) {
        first = list;
        await expectLater(directory.schoolLowStockAlerts(school), invalid);
      }
    },
  );

  test(
    'incomplete grant or queue cannot furnish a low-stock page or terminal cursor',
    () async {
      var statusPath = '';
      var rangePath = '';
      final adapter = DirectoryAdapter((r) {
        final (code, body) = _standard(r);
        if (r.path == _root && r.queryParameters['after'] == null) {
          return (code, List.generate(50, (i) => _row(i + 1)));
        }
        if (r.path == _root) {
          return (r.path == statusPath ? 206 : 200, [_row(51)]);
        }
        return (r.path == statusPath ? 206 : code, body);
      });
      dio.interceptors.add(
        InterceptorsWrapper(
          onResponse: (response, handler) {
            if (response.requestOptions.path == rangePath) {
              response.headers.set('Content-Range', 'items 0-0/2');
            }
            handler.next(response);
          },
        ),
      );
      await signIn(adapter);
      final first = await directory.schoolLowStockAlerts(school);
      Future<SchoolStockAlertPage> next() =>
          directory.schoolLowStockAlerts(school, after: first.next);

      final before = adapter.requests.length;
      statusPath = _cap;
      await expectLater(next(), invalid);
      statusPath = '';
      rangePath = _cap;
      await expectLater(next(), invalid);
      rangePath = '';
      statusPath = _root;
      await expectLater(next(), invalid);
      statusPath = '';
      rangePath = _root;
      await expectLater(next(), invalid);
      rangePath = '';
      final good = await next();
      expect(good.alerts.single.code, 'METER.51');
      expect(good.next, isNull);
      final attempts = adapter.requests.skip(before).toList();
      expect(attempts.map((r) => r.path), [
        _cap,
        _cap,
        _cap,
        _root,
        _cap,
        _root,
        _cap,
        _root,
        _cap,
      ]);
      for (final request in attempts.where((r) => r.path == _root)) {
        expect(request.queryParameters, {'limit': 50, 'after': _itemId(50)});
      }
    },
  );

  testWidgets(
    'at large text shows zero cutoff and refresh removes an item no longer matched',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var matched = true;
      final adapter = DirectoryAdapter(
        (r) => r.path == _root && !matched ? (200, []) : _standard(r),
      );
      await open(tester, adapter);
      await tester.scrollUntilVisible(
        find.text('Low-stock cutoff: 0 sticks').hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('On hand: 0 sticks'), findsOneWidget);
      expect(find.text(_itemId(1)), findsNothing);
      expect(find.text('Stock register'), findsNothing);
      expect(find.text('Set cutoff'), findsNothing);
      await tester.ensureVisible(find.text('Refresh low-stock queue'));
      matched = false;
      await tester.tap(find.text('Refresh low-stock queue'));
      await tester.pumpAndSettle();
      expect(find.text(_label), findsNothing);
      expect(find.text(_empty), findsOneWidget);
      expect(
        adapter.requests
            .where((r) => r.path.startsWith(_root))
            .map((r) => r.path),
        [_cap, _root, _cap, _cap, _root, _cap],
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'revoked capability clears current rows without showing successful empty',
    (tester) async {
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == _cap && revoked ? (403, null) : _standard(r),
      );
      await open(tester, adapter);
      expect(find.text(_label), findsOneWidget);
      final before = adapter.requests.length;
      revoked = true;
      await tap(tester, 'Refresh low-stock queue');
      expect(find.text(_label), findsNothing);
      expect(find.text('Low-stock cutoff: 0 sticks'), findsNothing);
      expect(find.text(_empty), findsNothing);
      expect(adapter.requests.skip(before).map((r) => r.path), [_cap]);
    },
  );

  testWidgets(
    'an observed loss of queue read after a pending refresh hides old and new rows',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      var waiting = false;
      var readRevoked = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _cap when readRevoked => (
            200,
            {'canRead': false, 'canManage': true},
          ),
          _root when waiting => pending.future,
          _ => _standard(r),
        },
      );
      await open(tester, adapter);
      expect(find.text(_label), findsOneWidget);
      final before = adapter.requests.length;
      waiting = true;
      await tap(tester, 'Refresh low-stock queue', settle: false);
      for (var i = 0; i < 10 && adapter.requests.length < before + 2; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(adapter.requests.skip(before).map((r) => r.path), [_cap, _root]);
      expect(find.text(_label), findsNothing);

      readRevoked = true;
      pending.complete((200, [_row(2)]));
      await tester.pumpAndSettle();
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _cap,
        _root,
        _cap,
      ]);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Synthetic item 2'), findsNothing);
      expect(find.text(_label), findsNothing);
      expect(find.text(_empty), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'ordinary stock and alerts-manage users are not offered the queue',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == membershipPath
            ? (
                200,
                [
                  {
                    ..._member,
                    'permissions': [
                      'inventory.stock.read',
                      'inventory.stock.alerts.manage',
                    ],
                  },
                ],
              )
            : _standard(r),
      );
      await open(tester, adapter, enter: false);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -2500));
      await tester.pumpAndSettle();
      expect(find.text('Low-stock queue'), findsNothing);
      expect(find.text('Stock register'), findsOneWidget);
      expect(adapter.requests.map((r) => r.path), [membershipPath]);
    },
  );

  testWidgets(
    'app lock cancels queue read, late data never reappears on resume',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final started = Completer<void>();
      final adapter = DirectoryAdapter((r) {
        if (r.path == _root) {
          started.complete();
          return pending.future;
        }
        return _standard(r);
      });
      await open(tester, adapter, settle: false);
      await tester.pump();
      for (var i = 0; i < 30 && !started.isCompleted; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(started.isCompleted, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      pending.complete((200, [_row(1)]));
      await tester.pump();
      expect(find.text(_label), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Oak Grove'), findsOneWidget);
      expect(find.text(_label), findsNothing);
      expect(adapter.requests.where((r) => r.path == _root), hasLength(1));
    },
  );
}
