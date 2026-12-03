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
    show AppLifecycleState, Scrollable, Size;

import 'my_children_test.dart' show activeMember, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/inventory/assets';
const _cap = '$_root/capabilities';
const _cats = '$_root/categories';
const _label = 'Synthetic optical scope';
const _frozen = 'Original lab tools';
const _category = 'Synthetic science equipment';
const _permission = 'inventory.assets.read';
final _member = {
  ...activeMember,
  'permissions': [_permission],
};
String _catId(int n) =>
    '78eac912-24e2-4041-a000-${n.toString().padLeft(12, '0')}';
String _assetId(int n) =>
    '888ac912-24e3-4042-a112-${n.toString().padLeft(12, '0')}';
String _eventId(int n) =>
    '98bac812-24e5-4854-b223-${n.toString().padLeft(12, '0')}';
final _items = '$_cats/${_catId(1)}/items';
final _exact = '$_items/${_assetId(1)}';
final _second = '$_items/${_assetId(2)}';
final _history = '$_exact/state-events';

Map<String, Object?> _categoryRow(int n) => {
  'id': _catId(n),
  'code': 'CAT_$n',
  'label': n == 1 ? _category : 'Synthetic category $n',
  'enabled': n != 1,
  'revision': 2,
};
Map<String, Object?> _asset(
  int n, {
  String state = 'RETIRED',
  int revision = 4,
  String? label,
}) => {
  'id': _assetId(n),
  'categoryId': _catId(1),
  'tag': 'OPTIC.$n',
  'label': label ?? (n == 1 ? _label : 'Synthetic asset $n'),
  'categoryLabel': _frozen,
  'state': state,
  'registeredOn': '2028-02-28',
  'revision': revision,
};
Map<String, Object?> _event(int n, {String? after, String? before}) => {
  'id': _eventId(n),
  'assetRevision': n * 2,
  'beforeState': before ?? (n.isOdd ? 'AVAILABLE' : 'OUT_OF_SERVICE'),
  'afterState': after ?? (n.isOdd ? 'OUT_OF_SERVICE' : 'AVAILABLE'),
  'changedOn': '2028-02-29',
  // The server’s school calendar day is intentionally different to the UTC instant.
  'changedAt': '2028-03-01T00:02:03.000142Z',
};

(int, Object?) _standard(RequestOptions req) => switch (req.path) {
  membershipPath => (200, [_member]),
  _cap => (200, {'canRead': true, 'canManage': false}),
  _cats => (200, [_categoryRow(1), _categoryRow(2)]),
  _ when req.path == _items => (
    200,
    [_asset(1), _asset(2, state: 'AVAILABLE', revision: 0)],
  ),
  _ when req.path == _exact => (200, _asset(1)),
  _ when req.path == _second => (
    200,
    _asset(2, state: 'AVAILABLE', revision: 0),
  ),
  _ when req.path == _history => (
    200,
    [_event(1), _event(2, after: 'RETIRED')],
  ),
  _ => (404, null),
};

final class _AssetAdapter extends DirectoryAdapter {
  _AssetAdapter(super.reply);

  Map<String, List<String>> headers(RequestOptions request) => {
    Headers.contentTypeHeader: ['application/json'],
    'cache-control': ['no-store'],
    ...?alterEnvelope?.call(request),
  };

  Map<String, List<String>> Function(RequestOptions)? alterEnvelope;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final (code, value) = await reply(options);
    return ResponseBody.fromString(
      jsonEncode(value),
      code,
      headers: headers(options),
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

  Future<AssetBrowsePage<SchoolAssetRecord>> browse(
    DirectoryAdapter adapter,
  ) async {
    await signIn(adapter);
    final cats = await directory.schoolAssetCategories(school);
    return directory.schoolAssets(school, cats.rows.first);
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
    await tap(tester, 'Fixed assets');
  }

  Future<void> detail(WidgetTester tester) async {
    await tap(tester, _category);
    await tap(tester, _label);
  }

  test(
    'read is independent from consumable stock and asset management',
    () async {
      var active = true;
      final adapter = _AssetAdapter(
        (r) => r.path == _cap
            ? (200, {'canRead': active, 'canManage': true})
            : _standard(r),
      );
      await signIn(adapter);
      for (final permission in [
        'inventory.stock.read',
        'inventory.assets.manage',
      ]) {
        final disallowed = SchoolMembership.fromJson({
          ..._member,
          'permissions': [permission],
        });
        await expectLater(directory.schoolAssetCategories(disallowed), denied);
      }
      expect(adapter.requests, isEmpty);
      final category = (await directory.schoolAssetCategories(
        school,
      )).rows.first;
      expect(category.enabled, isFalse);
      active = false;
      await expectLater(directory.schoolAssets(school, category), denied);
      expect(adapter.requests.map((r) => r.path), [_cap, _cats, _cap]);
    },
  );

  test(
    'browse carries exclusive UUID cursors scoped to category and tenant',
    () async {
      final adapter = _AssetAdapter(
        (r) => switch (r.path) {
          _cats => (200, List.generate(50, (i) => _categoryRow(i + 1))),
          _ when r.path == _items => (
            200,
            r.queryParameters.containsKey('after')
                ? [_asset(51)]
                : List.generate(50, (i) => _asset(i + 1)),
          ),
          _ => _standard(r),
        },
      );
      await signIn(adapter);
      final categories = await directory.schoolAssetCategories(school);
      final category = categories.rows.first;
      final first = await directory.schoolAssets(school, category);
      final before = adapter.requests.length;
      await expectLater(
        directory.schoolAssets(school, category, after: categories.next),
        denied,
      );
      await expectLater(
        directory.schoolAssets(school, categories.rows.last, after: first.next),
        denied,
      );
      final other = SchoolMembership.fromJson({
        ...otherMember,
        'permissions': [_permission],
      });
      await expectLater(directory.schoolAssets(other, category), denied);
      expect(adapter.requests.length, before);
      final next = await directory.schoolAssets(
        school,
        category,
        after: first.next,
      );
      expect(next.rows.single.tag, 'OPTIC.51');
      expect(next.next, isNull);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': _assetId(50),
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
    'exact ancestry and immutable registration metadata before any history',
    () async {
      Map<String, Object?> exact = _asset(2);
      final adapter = _AssetAdapter(
        (r) => r.path == _exact ? (200, exact) : _standard(r),
      );
      final item = (await browse(adapter)).rows.first;
      for (final bad in [
        _asset(2),
        {..._asset(1), 'tag': 'DIFFERENT'},
        {..._asset(1), 'registeredOn': '2028-02-29'},
        {..._asset(1), 'categoryLabel': 'Changed historic label'},
      ]) {
        exact = bad;
        await expectLater(
          directory.schoolAssetStateHistory(school, item),
          denied,
        );
      }
      exact = {..._asset(1), 'categoryId': _catId(2)};
      await expectLater(
        directory.schoolAssetStateHistory(school, item),
        invalid,
      );
      expect(adapter.requests.where((r) => r.path == _history), isEmpty);
    },
  );

  test(
    'state chain bound to exact asset and carried over numeric revision gaps',
    () async {
      var brokenNext = false;
      final adapter = _AssetAdapter(
        (r) => switch (r.path) {
          _ when r.path == _items => (
            200,
            [_asset(1, state: 'RETIRED', revision: 104), _asset(2)],
          ),
          _ when r.path == _exact => (
            200,
            _asset(1, state: 'RETIRED', revision: 104),
          ),
          _ when r.path == _history => (
            200,
            r.queryParameters.containsKey('after')
                ? brokenNext
                      ? [_event(52, after: 'RETIRED')]
                      : [_event(51), _event(52, after: 'RETIRED')]
                : List.generate(50, (i) => _event(i + 1)),
          ),
          _ => _standard(r),
        },
      );
      final list = await browse(adapter);
      final item = list.rows.first;
      final first = await directory.schoolAssetStateHistory(school, item);
      expect(first.events.first.schoolDay, DateTime.utc(2028, 2, 29));
      expect(first.events.last.after, SchoolAssetState.available);
      final before = adapter.requests.length;
      await expectLater(
        directory.schoolAssetStateHistory(
          school,
          list.rows.last,
          after: first.next,
        ),
        denied,
      );
      expect(adapter.requests.length, before);
      final next = await directory.schoolAssetStateHistory(
        school,
        item,
        after: first.next,
      );
      expect(next.events.last.after, SchoolAssetState.retired);
      expect(next.next, isNull);
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _cap,
        _exact,
        _history,
      ]);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': 100,
      });
      brokenNext = true;
      await expectLater(
        directory.schoolAssetStateHistory(school, item, after: first.next),
        invalid,
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      await expectLater(
        directory.schoolAssetStateHistory(school, item, after: first.next),
        denied,
      );
    },
  );

  test(
    'rejects impossible history, post-retirement transitions and hidden wire fields',
    () async {
      List<Map<String, Object?>> events = [];
      final adapter = _AssetAdapter(
        (r) => r.path == _history ? (200, events) : _standard(r),
      );
      final item = (await browse(adapter)).rows.first;
      for (final page in [
        [_event(1, after: 'RETIRED')],
        [_event(2, after: 'RETIRED')],
        [_event(1), _event(2, after: 'RETIRED'), _event(3)],
        [
          _event(1),
          {..._event(2, after: 'RETIRED'), 'id': _eventId(1)},
        ],
        [
          _event(1),
          {..._event(2, after: 'RETIRED'), 'assetRevision': 2},
        ],
        [
          _event(1),
          {..._event(2, after: 'RETIRED'), 'changedOn': '2028-02-30'},
        ],
        [
          _event(1),
          {..._event(2, after: 'RETIRED'), 'changedAt': '2028-03-01'},
        ],
        [
          _event(1),
          {..._event(2, after: 'RETIRED'), 'actorId': 'not for this route'},
        ],
        [_event(1)],
        <Map<String, Object?>>[],
      ]) {
        events = page;
        await expectLater(
          directory.schoolAssetStateHistory(school, item),
          invalid,
        );
      }
    },
  );

  test(
    'concurrent history appends can advance the detail snapshot without contradiction',
    () async {
      var inconsistent = false;
      final adapter = _AssetAdapter(
        (r) => switch (r.path) {
          _ when r.path == _items => (
            200,
            [_asset(1, state: 'OUT_OF_SERVICE', revision: 3)],
          ),
          _ when r.path == _exact => (
            200,
            _asset(
              1,
              state: inconsistent ? 'AVAILABLE' : 'OUT_OF_SERVICE',
              revision: 4,
            ),
          ),
          _ when r.path == _history => (
            200,
            [
              _event(1),
              {..._event(2, after: 'RETIRED'), 'assetRevision': 5},
            ],
          ),
          _ => _standard(r),
        },
      );
      final item = (await browse(adapter)).rows.first;
      final result = await directory.schoolAssetStateHistory(school, item);
      expect(result.asset.state, SchoolAssetState.outOfService);
      expect(result.events.last.after, SchoolAssetState.retired);
      inconsistent = true;
      await expectLater(
        directory.schoolAssetStateHistory(school, item),
        invalid,
      );
    },
  );

  test('incomplete capability or exact detail never opens history', () async {
    String? partial;
    final adapter = _AssetAdapter((r) {
      final (code, json) = _standard(r);
      return r.path == partial ? (206, json) : (code, json);
    });
    final item = (await browse(adapter)).rows.first;
    for (final path in [_cap, _exact]) {
      partial = path;
      adapter.requests.clear();
      await expectLater(
        directory.schoolAssetStateHistory(school, item),
        invalid,
      );
      expect(
        adapter.requests.map((r) => r.path),
        path == _cap ? [_cap] : [_cap, _exact],
      );
    }
  });

  test('a shaped state history still needs a complete no-store 200', () async {
    var status = 200;
    final adapter = _AssetAdapter(
      (r) => r.path == '$_second/state-events'
          ? (status, <Object?>[])
          : _standard(r),
    );
    final item = (await browse(adapter)).rows.last;
    for (final (code, headers) in <(int, Map<String, List<String>>)>[
      (202, {}),
      (206, {}),
      (200, {'content-range': ['items 0-0/1']}),
      (200, {'cache-control': ['public, max-age=60']}),
      (200, {'cache-control': ['private="x,no-store,y"']}),
      (200, {Headers.contentTypeHeader: ['text/plain']}),
    ]) {
      status = code;
      adapter.alterEnvelope = (r) => r.path.endsWith('/state-events')
          ? headers
          : {};
      adapter.requests.clear();
      await expectLater(
        directory.schoolAssetStateHistory(school, item),
        invalid,
      );
      expect(adapter.requests.map((r) => r.path), [
        _cap,
        _second,
        '$_second/state-events',
      ]);
    }
  });

  testWidgets(
    'incomplete empty history is unavailable until a manual complete read',
    (tester) async {
      var status = 206;
      final available = _asset(1, state: 'AVAILABLE', revision: 0);
      final adapter = _AssetAdapter(
        (r) => switch (r.path) {
          _ when r.path == _items => (200, [available]),
          _ when r.path == _exact => (200, available),
          _ when r.path == _history => (status, <Object?>[]),
          _ => _standard(r),
        },
      );
      await open(tester, adapter);
      await detail(tester);
      await tap(tester, 'View state history');
      expect(
        find.text('Asset state history could not be loaded'),
        findsOneWidget,
      );
      expect(find.textContaining('No state changes are recorded'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _history), hasLength(1));

      status = 200;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('No state changes are recorded'),
        findsOneWidget,
      );
      expect(adapter.requests.where((r) => r.path == _history), hasLength(2));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'read-only disabled category and retired exact asset at large text',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = _AssetAdapter(_standard);
      await open(tester, adapter);
      expect(find.textContaining('Registration disabled'), findsOneWidget);
      await detail(tester);
      expect(
        find.textContaining('Category at registration: $_frozen'),
        findsOneWidget,
      );
      expect(
        find.textContaining('State at last check: Retired'),
        findsOneWidget,
      );
      expect(adapter.requests.where((r) => r.path == _history), isEmpty);
      await tap(tester, 'View state history');
      await tester.scrollUntilVisible(
        find.text('Available → Out of service').hitTestable(),
        110,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Tuesday, February 29, 2028'), findsWidgets);
      expect(find.text('Wednesday, March 1, 2028'), findsNothing);
      expect(find.text(_assetId(1)), findsNothing);
      expect(find.text(_eventId(1)), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'refresh after capability loss clears record and history instead of showing empty',
    (tester) async {
      var revoked = false;
      final adapter = _AssetAdapter(
        (r) => r.path == _cap && revoked ? (403, null) : _standard(r),
      );
      await open(tester, adapter);
      await detail(tester);
      await tap(tester, 'View state history');
      expect(find.text('Available → Out of service'), findsOneWidget);
      revoked = true;
      final before = adapter.requests.length;
      await tap(tester, 'Refresh state history');
      expect(find.text('Available → Out of service'), findsNothing);
      expect(find.textContaining(_label), findsNothing);
      expect(
        find.text('No state changes are recorded for this asset.'),
        findsNothing,
      );
      expect(adapter.requests.skip(before).map((r) => r.path), [_cap]);
    },
  );

  testWidgets(
    'private histories cannot reappear when a read returns after app lock',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final started = Completer<void>();
      final adapter = _AssetAdapter((r) {
        if (r.path == _history) {
          started.complete();
          return pending.future;
        }
        return _standard(r);
      });
      await open(tester, adapter);
      await detail(tester);
      await tap(tester, 'View state history', settle: false);
      await tester.pump();
      for (var i = 0; i < 30 && !started.isCompleted; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(started.isCompleted, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      pending.complete((200, [_event(1), _event(2, after: 'RETIRED')]));
      await tester.pump();
      expect(find.textContaining(_label), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Oak Grove'), findsOneWidget);
      expect(find.text('Asset state history'), findsNothing);
      expect(find.text('Available → Out of service'), findsNothing);
    },
  );
}
