import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show FocusManager;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show
        AppLifecycleState,
        ChoiceChip,
        FilledButton,
        ListTile,
        Scrollable,
        Size,
        TextField;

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
  String? Function(RequestOptions)? rawResponse;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final (code, value) = await reply(options);
    return ResponseBody.fromString(
      rawResponse?.call(options) ?? jsonEncode(value),
      code,
      headers: headers(options),
    );
  }
}

const _reviewService = 'Review taking this asset out of service';
const _confirmService = 'Confirm out of service';
const _recordedService = 'Out-of-service change recorded';
const _uncertainService = 'Could not confirm the out-of-service change';
const _reviewRestore = 'Review restoring availability';
const _confirmRestore = 'Confirm available in register';
const _ackRestore = 'I understand that only the inventory status will change';
const _reviewRetire = 'Review permanent retirement';
const _confirmRetire = 'Confirm permanent retirement';
const _ackRetire =
    'I understand this register retirement is permanent and does not physically dispose of the asset';
final _assetManager = {
  ..._member,
  'permissions': [_permission, 'inventory.assets.manage'],
};

class _AssetServiceFixture {
  int posts = 0;
  int revision = 4;
  bool manager = true;
  bool ledgerRead = false;
  bool revokeAfterLedger = false;
  bool changed = false;
  bool restores = false,
      retired = false,
      wrongExact = false,
      retirement = false;
  String writeCase = 'accepted';
  String ledgerCase = 'exact';
  Completer<(int, Object?)>? pendingMembership;
  Completer<(int, Object?)>? pendingWrite;

  late final _AssetAdapter adapter = _createAdapter();

  _AssetAdapter _createAdapter() {
    final wire = _AssetAdapter(reply);
    wire.alterEnvelope = (r) => r.method == 'POST' && writeCase == 'ranged'
        ? {
            'content-range': ['bytes 0-80/140'],
          }
        : const {};
    wire.rawResponse = (r) => r.method == 'POST' && writeCase == 'tainted'
        ? '{"id":"${_eventId(91)}","id":"${_eventId(92)}","assetRevision":5}'
        : null;
    return wire;
  }

  FutureOr<(int, Object?)> reply(RequestOptions r) {
    if (r.path == membershipPath) {
      if (pendingMembership case final pending? when ledgerRead) {
        return pending.future;
      }
      return (200, [manager ? _assetManager : _member]);
    }
    if (r.path == _cap) return (200, {'canRead': true, 'canManage': manager});
    final asset = _asset(
      1,
      state: retired || (retirement && changed)
          ? 'RETIRED'
          : (changed == restores ? 'AVAILABLE' : 'OUT_OF_SERVICE'),
      revision: revision,
    );
    if (r.path == _items) return (200, [asset]);
    if (r.path == _exact) {
      return (
        200,
        wrongExact
            ? _asset(2, state: 'OUT_OF_SERVICE', revision: revision)
            : asset,
      );
    }
    if (r.path == _history && r.method == 'POST') {
      posts++;
      if (pendingWrite case final pending?) return pending.future;
      if (writeCase == 'unavailable') return (503, null);
      if (writeCase == 'conflict') return (409, null);
      if (writeCase == 'accepted' || writeCase == 'lost-committed') {
        changed = true;
        revision = 5;
      }
      if (writeCase == 'lost-committed') return (503, null);
      return (201, {'id': _eventId(91), 'assetRevision': 5});
    }
    if (r.path == _history) {
      ledgerRead = true;
      if (revokeAfterLedger) manager = false;
      return (
        200,
        [
          {
            'id': _eventId(ledgerCase == 'different-event' ? 92 : 91),
            'assetRevision': 5,
            'beforeState':
                retirement || (ledgerCase == 'different-state') != restores
                ? 'OUT_OF_SERVICE'
                : 'AVAILABLE',
            'afterState': retirement
                ? (ledgerCase == 'different-state' ? 'AVAILABLE' : 'RETIRED')
                : (ledgerCase == 'different-state') != restores
                ? 'AVAILABLE'
                : 'OUT_OF_SERVICE',
            'changedOn': '2028-02-29',
            'changedAt': '2028-03-01T00:02:03Z',
          },
        ],
      );
    }
    return _standard(r);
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

  const lookup = '$_root/tag-lookup';
  const hint = 'Verified matching asset.';
  const unavailable = 'No asset could be verified for this tag.';
  Map<String, Object?> exactHint() => {
    'id': _assetId(1),
    'categoryId': _catId(1),
    'state': 'RETIRED',
  };

  testWidgets('explicit fixed asset tag lookup is a private exact read', (
    tester,
  ) async {
    final adapter = _AssetAdapter(
      (r) => r.path == lookup ? (200, exactHint()) : _standard(r),
    );
    await open(tester, adapter);
    final initial = adapter.requests.length;
    await tap(tester, 'Find an asset by tag');
    await tester.enterText(find.byType(TextField), ' optic.1 ');
    await tester.pumpAndSettle();
    expect(adapter.requests, hasLength(initial));
    await tap(tester, 'Check exact asset tag');
    expect(find.text(hint), findsOneWidget);
    expect(find.text(_label), findsOneWidget);
    expect(find.text('State at last check: Retired'), findsOneWidget);
    expect(find.text(_assetId(1)), findsNothing);
    expect(find.text(_catId(1)), findsNothing);
    expect(find.textContaining('optic.1'), findsNothing);
    final requests = adapter.requests.skip(initial).toList();
    expect(
      requests.map((r) => (r.method, r.path)),
      [
        ('GET', membershipPath),
        ('GET', _cap),
        ('POST', lookup),
        ('GET', _exact),
        ('GET', membershipPath),
        ('GET', _cap),
      ],
    );
    expect(requests[2].data, {'tag': 'OPTIC.1'});
    expect(requests.every((r) => r.queryParameters.isEmpty), isTrue);
    await tester.enterText(find.byType(TextField), 'different');
    await tester.pumpAndSettle();
    expect(find.text(hint), findsNothing);
    expect(find.text(_label), findsNothing);
    expect(adapter.requests, hasLength(initial + 6));
  });

  testWidgets('tag lookup late membership loss withholds the exact asset', (
    tester,
  ) async {
    var readPoint = false;
    final adapter = _AssetAdapter((r) {
      if (r.path == lookup) return (200, exactHint());
      if (r.path == _exact) readPoint = true;
      if (r.path == membershipPath && readPoint) return (200, [activeMember]);
      return _standard(r);
    });
    await open(tester, adapter);
    final initial = adapter.requests.length;
    await tap(tester, 'Find an asset by tag');
    await tester.enterText(find.byType(TextField), 'OPTIC.1');
    await tap(tester, 'Check exact asset tag');
    expect(find.text(unavailable), findsOneWidget);
    expect(find.text(hint), findsNothing);
    expect(find.text(_label), findsNothing);
    expect(adapter.requests.skip(initial).map((r) => r.path), [
      membershipPath,
      _cap,
      lookup,
      _exact,
      membershipPath,
    ]);
  });

  test(
    'tag lookup rejects range and mismatched identity without fallback',
    () async {
      var range = true;
      final adapter = _AssetAdapter((r) {
        if (r.path == lookup) return (200, exactHint());
        if (r.path == _exact) {
          return (200, {..._asset(1), 'id': _assetId(2)});
        }
        return _standard(r);
      });
      adapter.alterEnvelope = (r) => range && r.path == lookup
          ? {'content-range': ['bytes 0-49/90']}
          : const {};
      await signIn(adapter);
      await expectLater(
        directory.findAssetByTag(school, 'OPTIC.1', cancel: CancelToken()),
        invalid,
      );
      expect(adapter.requests.map((r) => r.path), [membershipPath, _cap, lookup]);
      adapter.requests.clear();
      range = false;
      await expectLater(
        directory.findAssetByTag(school, 'OPTIC.1', cancel: CancelToken()),
        invalid,
      );
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        _cap,
        lookup,
        _exact,
      ]);
    },
  );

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
    'local asset state filter preserves the full cursor and rejects a hidden row',
    (tester) async {
      const firstLabel = 'Synthetic first-page retired asset';
      const nextLabel = 'Synthetic later available asset';
      const otherLabel = 'Synthetic later retired asset';
      final after = _assetId(50);
      final nextPoint = '$_items/${_assetId(51)}';
      final firstRows = List.generate(
        50,
        (i) => _asset(i + 1, label: i == 0 ? firstLabel : null),
      );
      final nextRow = _asset(
        51,
        state: 'AVAILABLE',
        revision: 0,
        label: nextLabel,
      );
      final adapter = _AssetAdapter((request) {
        if (request.path == _items) {
          final cursor = request.queryParameters['after'];
          if (cursor == null) return (200, firstRows);
          if (cursor == after) {
            return (200, [nextRow, _asset(52, label: otherLabel)]);
          }
          return (400, null);
        }
        if (request.path == nextPoint) return (200, nextRow);
        return _standard(request);
      });
      await open(tester, adapter);
      await tap(tester, _category);
      final beforeFilter = adapter.requests.length;
      final staleFirstRow = tester
          .widget<ListTile>(
            find.ancestor(
              of: find.text(firstLabel),
              matching: find.byType(ListTile),
            ),
          )
          .onTap!;

      await tap(tester, 'Out of service');
      expect(find.text(firstLabel), findsNothing);
      staleFirstRow();
      await tester.pumpAndSettle();
      expect(find.text('Assets in category'), findsOneWidget);
      expect(
        find.text('No assets on this page match the selected state.'),
        findsOneWidget,
      );
      expect(adapter.requests, hasLength(beforeFilter));

      await tap(tester, 'All');
      expect(find.text(firstLabel), findsOneWidget);
      await tap(tester, 'Available');
      expect(find.text(firstLabel), findsNothing);
      expect(
        find.text('No assets on this page match the selected state.'),
        findsOneWidget,
      );
      expect(adapter.requests, hasLength(beforeFilter));
      await tap(tester, 'Next page');
      expect(find.text(nextLabel), findsOneWidget);
      expect(find.text(otherLabel), findsNothing);
      expect(find.text('Return to first page'), findsOneWidget);

      final openAt = adapter.requests.length;
      await tap(tester, nextLabel);
      expect(
        find.textContaining('State at last check: Available'),
        findsOneWidget,
      );
      expect(adapter.requests.skip(openAt).map((r) => r.path), [
        _cap,
        nextPoint,
      ]);

      final backAt = adapter.requests.length;
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text(nextLabel), findsOneWidget);
      expect(find.text(firstLabel), findsNothing);
      expect(find.text(otherLabel), findsNothing);
      expect(find.text('Return to first page'), findsOneWidget);
      expect(adapter.requests.skip(backAt).map((r) => r.path), [_cap, _items]);
      final afterBack = adapter.requests.length;
      final retiredChip = find.widgetWithText(ChoiceChip, 'Retired');
      bool retiredHasKeyboardFocus() {
        final focused = FocusManager.instance.primaryFocus?.context;
        if (focused == null) return false;
        final chip = retiredChip.evaluate().single;
        if (identical(chip, focused)) return true;
        var insideChip = false;
        focused.visitAncestorElements((element) {
          insideChip = identical(element, chip);
          return !insideChip;
        });
        return insideChip;
      }

      for (var i = 0; i < 16 && !retiredHasKeyboardFocus(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }
      expect(retiredHasKeyboardFocus(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(retiredChip).selected, isTrue);
      expect(find.text(otherLabel), findsOneWidget);
      expect(find.text(nextLabel), findsNothing);
      expect(adapter.requests, hasLength(afterBack));
      expect(
        adapter.requests.where((r) => r.path == _items).map(
          (r) => r.queryParameters,
        ),
        [
          {'limit': 50},
          {'limit': 50, 'after': after},
          {'limit': 50, 'after': after},
        ],
      );
      expect(adapter.requests.where((r) => r.path == nextPoint), hasLength(1));
      expect(
        adapter.requests.every((r) => r.method == 'GET' && r.data == null),
        isTrue,
      );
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

  testWidgets(
    'exact out-of-service asset can be reviewed and restored in the register',
    (tester) async {
      final state = _AssetServiceFixture()..restores = true;
      await open(tester, state.adapter);
      await detail(tester);
      expect(
        find.textContaining('State at last check: Out of service'),
        findsOneWidget,
      );
      expect(find.text(_reviewRestore), findsOneWidget);
      expect(find.text(_reviewService), findsNothing);
      await tap(tester, _reviewRestore);
      expect(state.posts, 0);
      expect(find.textContaining('does not certify safety'), findsOneWidget);
      final button = find.widgetWithText(FilledButton, _confirmRestore);
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      await tap(tester, _ackRestore);
      expect(state.posts, 0);
      await tap(tester, _confirmRestore);
      expect(state.posts, 1);
      expect(find.text('Availability change recorded'), findsOneWidget);
      expect(
        find.textContaining(
          'does not establish the asset’s current state or physical condition',
        ),
        findsOneWidget,
      );
      final post = state.adapter.requests
          .where((r) => r.method == 'POST')
          .single;
      expect(post.path, _history);
      expect((post.data as Map).keys.toSet(), {
        'state',
        'expectedRevision',
        'operationId',
      });
      expect(post.data['state'], 'AVAILABLE');
      expect(post.data['expectedRevision'], 4);
      final history = state.adapter.requests
          .where((r) => r.method == 'GET' && r.path == _history)
          .single;
      expect(history.queryParameters, {'limit': 1, 'after': 4});
    },
  );

  testWidgets(
    'authorized out-of-service asset can be permanently retired only after exact review and acknowledgement',
    (tester) async {
      final state = _AssetServiceFixture()
        ..restores = true
        ..retirement = true;
      await open(tester, state.adapter);
      await detail(tester);
      expect(find.text(_reviewRestore), findsOneWidget);
      // Stock witness: the real authorised out-of-service detail and restore
      // action are both visible, but permanent retirement did not exist.
      expect(find.text(_reviewRetire), findsOneWidget);
      await tap(tester, _reviewRetire);
      expect(
        find.textContaining('does not delete or physically dispose'),
        findsOneWidget,
      );
      final button = find.widgetWithText(FilledButton, _confirmRetire);
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      expect(state.posts, 0);
      await tap(tester, _ackRetire);
      expect(state.posts, 0);
      await tap(tester, _confirmRetire);
      expect(find.text('Register retirement recorded'), findsOneWidget);
      final post = state.adapter.requests
          .where((r) => r.method == 'POST')
          .single;
      expect(post.path, _history);
      expect((post.data as Map).keys.toSet(), {
        'state',
        'expectedRevision',
        'operationId',
      });
      expect(post.data['state'], 'RETIRED');
      expect(post.data['expectedRevision'], 4);
      final recorded = state.adapter.requests
          .where((r) => r.method == 'GET' && r.path == _history)
          .single;
      expect(recorded.queryParameters, {'limit': 1, 'after': 4});
      expect(
        state.adapter.requests.every(
          (r) => r.method == 'GET' || r.method == 'POST',
        ),
        isTrue,
      );
      await tap(tester, 'Back to asset details');
      expect(find.textContaining('Retired'), findsOneWidget);
      expect(find.text(_reviewRetire), findsNothing);
      expect(find.text(_reviewRestore), findsNothing);
    },
  );

  testWidgets(
    'unknown retirement observes only the same ledger event and never resends',
    (tester) async {
      final state = _AssetServiceFixture()
        ..restores = true
        ..retirement = true
        ..writeCase = 'lost-committed';
      await open(tester, state.adapter);
      await detail(tester);
      await tap(tester, _reviewRetire);
      await tap(tester, _ackRetire);
      await tap(tester, _confirmRetire);
      expect(find.text('Could not confirm retirement'), findsOneWidget);
      expect(find.text(_confirmRetire), findsNothing);
      expect(state.ledgerRead, isFalse);
      state.ledgerCase = 'different-state';
      await tap(tester, 'Check recorded change');
      expect(find.text('Could not confirm retirement'), findsOneWidget);
      expect(find.text('A recorded retirement was found'), findsNothing);
      state.ledgerCase = 'exact';
      await tap(tester, 'Check recorded change');
      expect(find.text('A recorded retirement was found'), findsOneWidget);
      expect(
        find.textContaining('does not confirm which request'),
        findsOneWidget,
      );
      expect(find.text('Register retirement recorded'), findsNothing);
      expect(state.posts, 1);
    },
  );

  testWidgets(
    'unknown retirement cannot offer a second or opposite change in the same visit',
    (tester) async {
      final state = _AssetServiceFixture()
        ..restores = true
        ..retirement = true
        ..writeCase = 'unavailable';
      await open(tester, state.adapter);
      await detail(tester);
      await tap(tester, _reviewRetire);
      await tap(tester, _ackRetire);
      await tap(tester, _confirmRetire);
      expect(find.text('Could not confirm retirement'), findsOneWidget);
      await tap(tester, 'Back to asset details');
      expect(find.textContaining('Out of service'), findsOneWidget);
      expect(find.text(_reviewRetire), findsNothing);
      expect(find.text(_reviewRestore), findsNothing);
      expect(state.posts, 1);
    },
  );

  testWidgets('retirement refuses a changed revision before POST', (
    tester,
  ) async {
    final state = _AssetServiceFixture()
      ..restores = true
      ..retirement = true;
    await open(tester, state.adapter);
    await detail(tester);
    await tap(tester, _reviewRetire);
    await tap(tester, _ackRetire);
    state.revision = 6;
    await tap(tester, _confirmRetire);
    expect(find.text('No change was sent'), findsOneWidget);
    expect(state.posts, 0);
  });

  testWidgets(
    'retirement loses its read confirmation if access is revoked after the ledger read',
    (tester) async {
      final state = _AssetServiceFixture()
        ..restores = true
        ..retirement = true
        ..revokeAfterLedger = true;
      await open(tester, state.adapter);
      await detail(tester);
      await tap(tester, _reviewRetire);
      await tap(tester, _ackRetire);
      await tap(tester, _confirmRetire);
      expect(find.text('Access could not be verified'), findsOneWidget);
      expect(find.text('Register retirement recorded'), findsNothing);
      expect(find.text('A recorded retirement was found'), findsNothing);
      expect(find.text(_confirmRetire), findsNothing);
      expect(state.posts, 1);
    },
  );

  testWidgets(
    'unknown return only checks the recorded exact event, without attributing the request',
    (tester) async {
      final state = _AssetServiceFixture()
        ..restores = true
        ..writeCase = 'lost-committed';
      await open(tester, state.adapter);
      await detail(tester);
      await tap(tester, _reviewRestore);
      await tap(tester, _ackRestore);
      await tap(tester, _confirmRestore);
      expect(
        find.text('Could not confirm the availability change'),
        findsOneWidget,
      );
      expect(find.text(_confirmRestore), findsNothing);
      state.ledgerCase = 'different-state';
      await tap(tester, 'Check recorded change');
      expect(
        find.text('Could not confirm the availability change'),
        findsOneWidget,
      );
      expect(
        find.text('A recorded availability change was found'),
        findsNothing,
      );
      state.ledgerCase = 'exact';
      await tap(tester, 'Check recorded change');
      expect(
        find.text('A recorded availability change was found'),
        findsOneWidget,
      );
      expect(
        find.textContaining('does not confirm which request'),
        findsOneWidget,
      );
      expect(state.posts, 1);
    },
  );

  for (final stop in ['permission', 'revision', 'target', 'retired']) {
    testWidgets('return confirmation does not send after changed $stop', (
      tester,
    ) async {
      final state = _AssetServiceFixture()..restores = true;
      await open(tester, state.adapter);
      await detail(tester);
      await tap(tester, _reviewRestore);
      await tap(tester, _ackRestore);
      if (stop == 'permission') state.manager = false;
      if (stop == 'revision') state.revision++;
      if (stop == 'target') state.wrongExact = true;
      if (stop == 'retired') state.retired = true;
      await tap(tester, _confirmRestore);
      expect(
        find.text(
          stop == 'permission'
              ? 'Access could not be verified'
              : 'No change was sent',
        ),
        findsOneWidget,
      );
      expect(state.posts, 0);
    });
  }

  test(
    'same exact restoration revision cannot dispatch from two reviewed handles',
    () async {
      final state = _AssetServiceFixture()
        ..restores = true
        ..writeCase = 'unavailable';
      final manager = SchoolMembership.fromJson(_assetManager);
      await signIn(state.adapter);
      final category = (await directory.schoolAssetCategories(manager))
          .rows
          .singleWhere((entry) => entry.label == _category);
      final asset = (await directory.schoolAssets(
        manager,
        category,
      )).rows.single;
      final cancel = CancelToken();
      final first = await directory.reviewAssetReturnToService(
        manager,
        asset,
        cancel: cancel,
      );
      final second = await directory.reviewAssetReturnToService(
        manager,
        asset,
        cancel: cancel,
      );
      final results = await Future.wait([
        directory.recordAssetReturnToService(manager, first, cancel: cancel),
        directory.recordAssetReturnToService(manager, second, cancel: cancel),
      ]);
      expect(state.posts, 1);
      expect(
        results.map((r) => r.outcome),
        unorderedEquals([
          AssetOutOfServiceOutcome.notSent,
          AssetOutOfServiceOutcome.uncertain,
        ]),
      );
    },
  );

  testWidgets(
    'late permission loss during event reproof shows no availability confirmation',
    (tester) async {
      final state = _AssetServiceFixture()
        ..restores = true
        ..revokeAfterLedger = true;
      await open(tester, state.adapter);
      await detail(tester);
      await tap(tester, _reviewRestore);
      await tap(tester, _ackRestore);
      await tap(tester, _confirmRestore);
      expect(find.text('Access could not be verified'), findsOneWidget);
      expect(find.text('Availability change recorded'), findsNothing);
      expect(
        find.text('A recorded availability change was found'),
        findsNothing,
      );
      expect(state.posts, 1);
    },
  );

  for (final retired in [false, true]) {
    testWidgets(
      '${retired ? 'retired' : 'read-only'} assets never offer return to service',
      (tester) async {
        final state = _AssetServiceFixture()
          ..restores = true
          ..retired = retired
          ..manager = retired;
        await open(tester, state.adapter);
        await detail(tester);
        expect(find.text(_reviewRestore), findsNothing);
        expect(find.text(_reviewService), findsNothing);
        expect(state.posts, 0);
      },
    );
  }

  testWidgets(
    'lock cancels the pending restoration without showing late status',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final state = _AssetServiceFixture()
        ..restores = true
        ..pendingWrite = pending;
      await open(tester, state.adapter);
      await detail(tester);
      await tap(tester, _reviewRestore);
      await tap(tester, _ackRestore);
      await tap(tester, _confirmRestore, settle: false);
      for (var i = 0; i < 25 && state.posts == 0; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final request = state.adapter.requests
          .where((r) => r.method == 'POST')
          .single;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(request.cancelToken?.isCancelled, isTrue);
      pending.complete((201, {'id': _eventId(91), 'assetRevision': 5}));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Availability change recorded'), findsNothing);
      expect(find.text(_confirmRestore), findsNothing);
      expect(state.ledgerRead, isFalse);
      expect(state.posts, 1);
    },
  );

  testWidgets(
    'exact available asset review sends only one out of service change and checks the ledger',
    (tester) async {
      final state = _AssetServiceFixture();
      await open(tester, state.adapter);
      await detail(tester);
      // Stock's valid current asset detail offers history but no field review.
      expect(find.text(_reviewService), findsOneWidget);
      expect(find.text('View state history'), findsOneWidget);
      expect(state.posts, 0);

      final before = state.adapter.requests.length;
      await tap(tester, _reviewService);
      expect(state.posts, 0);
      expect(find.text('Asset tag: OPTIC.1'), findsOneWidget);
      expect(state.adapter.requests.skip(before).map((r) => r.path), [
        membershipPath,
        _cap,
        _exact,
        membershipPath,
        _cap,
      ]);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(state.posts, 0);
      await tap(tester, _reviewService);
      final preconfirm = state.adapter.requests.length;
      await tap(tester, _confirmService);
      expect(state.posts, 1);
      expect(find.text(_recordedService), findsOneWidget);
      expect(
        find.textContaining('does not establish the asset’s current state'),
        findsOneWidget,
      );
      final trace = state.adapter.requests.skip(preconfirm).toList();
      expect(trace.map((r) => (r.method, r.path)), [
        ('GET', membershipPath),
        ('GET', _cap),
        ('GET', _exact),
        ('GET', membershipPath),
        ('GET', _cap),
        ('POST', _history),
        ('GET', _history),
        ('GET', membershipPath),
        ('GET', _cap),
      ]);
      final payload = trace[5].data as Map;
      expect(payload.keys.toSet(), {
        'state',
        'expectedRevision',
        'operationId',
      });
      expect(payload['state'], 'OUT_OF_SERVICE');
      expect(payload['expectedRevision'], 4);
      expect(
        payload['operationId'],
        matches(
          RegExp(
            r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$',
          ),
        ),
      );
      expect(trace[5].followRedirects, isFalse);
      expect(trace[5].headers['Cache-Control'], 'no-store');
      expect(trace[6].queryParameters, {'limit': 1, 'after': 4});
      expect(find.text(_eventId(91)), findsNothing);
      expect(find.text(payload['operationId'] as String), findsNothing);

      await tap(tester, 'Back to asset details');
      expect(
        find.textContaining('State at last check: Out of service'),
        findsOneWidget,
      );
      expect(find.text(_reviewService), findsNothing);
      expect(find.text('View state history'), findsOneWidget);
      expect(state.posts, 1);
    },
  );

  for (final envelope in ['ranged', 'tainted', 'unavailable', 'conflict']) {
    testWidgets(
      '$envelope receipt is uncertain and never dispatches a second state change',
      (tester) async {
        final state = _AssetServiceFixture()..writeCase = envelope;
        await open(tester, state.adapter);
        await detail(tester);
        await tap(tester, _reviewService);
        await tap(tester, _confirmService);
        expect(state.posts, 1);
        expect(find.text(_uncertainService), findsOneWidget);
        expect(
          find.textContaining('may already have been recorded'),
          findsOneWidget,
        );
        expect(find.text(_recordedService), findsNothing);
        expect(find.text(_confirmService), findsNothing);
        expect(find.text('Check recorded change'), findsNothing);
        expect(
          state.adapter.requests.any(
            (r) => r.path == _history && r.method == 'GET',
          ),
          isFalse,
        );

        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(find.text('Leave this asset review?'), findsOneWidget);
        await tap(tester, 'Leave review');
        expect(
          find.textContaining('State at last check: Available'),
          findsOneWidget,
        );
        expect(find.text(_reviewService), findsNothing);
        expect(state.posts, 1);
      },
    );
  }

  testWidgets(
    'only the matching independently recorded event confirms; manual check never resends',
    (tester) async {
      final state = _AssetServiceFixture()..ledgerCase = 'different-event';
      await open(tester, state.adapter);
      await detail(tester);
      await tap(tester, _reviewService);
      await tap(tester, _confirmService);
      expect(find.text(_uncertainService), findsOneWidget);
      expect(find.text(_recordedService), findsNothing);
      expect(find.text('Check recorded change'), findsOneWidget);

      state.ledgerCase = 'different-state';
      await tap(tester, 'Check recorded change');
      expect(find.text(_uncertainService), findsOneWidget);
      expect(find.text(_recordedService), findsNothing);
      state.ledgerCase = 'exact';
      final before = state.adapter.requests.length;
      await tap(tester, 'Check recorded change');
      expect(find.text(_recordedService), findsOneWidget);
      expect(state.posts, 1);
      expect(
        state.adapter.requests.skip(before).map((r) => (r.method, r.path)),
        [
          ('GET', membershipPath),
          ('GET', _cap),
          ('GET', _history),
          ('GET', membershipPath),
          ('GET', _cap),
        ],
      );
      expect(
        state.adapter.requests
            .where((r) => r.path == _history && r.method == 'GET')
            .every(
              (r) =>
                  r.queryParameters['after'] == 4 &&
                  r.queryParameters['limit'] == 1,
            ),
        isTrue,
      );
    },
  );

  testWidgets('review rechecks the exact current revision before a mutation', (
    tester,
  ) async {
    final state = _AssetServiceFixture();
    await open(tester, state.adapter);
    await detail(tester);
    await tap(tester, _reviewService);
    state.revision = 5;
    final before = state.adapter.requests.length;
    await tap(tester, _confirmService);
    expect(find.text('No change was sent'), findsOneWidget);
    expect(find.text(_recordedService), findsNothing);
    expect(state.posts, 0);
    expect(state.adapter.requests.skip(before).map((r) => r.path), [
      membershipPath,
      _cap,
      _exact,
    ]);
  });

  testWidgets('lost management before confirmation sends nothing', (
    tester,
  ) async {
    final state = _AssetServiceFixture();
    await open(tester, state.adapter);
    await detail(tester);
    await tap(tester, _reviewService);
    state.manager = false;
    final before = state.adapter.requests.length;
    await tap(tester, _confirmService);
    expect(find.text('Access could not be verified'), findsOneWidget);
    expect(find.text('No change was sent.'), findsOneWidget);
    expect(state.posts, 0);
    expect(state.adapter.requests.skip(before).map((r) => r.path), [
      membershipPath,
    ]);
  });

  testWidgets(
    'late revoked management after ledger proof exposes no asset receipt and no replay',
    (tester) async {
      final state = _AssetServiceFixture()..revokeAfterLedger = true;
      await open(tester, state.adapter);
      await detail(tester);
      await tap(tester, _reviewService);
      await tap(tester, _confirmService);
      expect(find.text('Access could not be verified'), findsOneWidget);
      expect(
        find.textContaining('may already have been recorded'),
        findsOneWidget,
      );
      expect(find.text(_recordedService), findsNothing);
      expect(find.text('Check recorded change'), findsNothing);
      expect(find.text(_label), findsNothing);
      expect(state.posts, 1);

      await tap(tester, 'Back to asset details');
      expect(find.text(_reviewService), findsNothing);
      expect(state.posts, 1);
    },
  );

  testWidgets(
    'read only grant sees exact available asset without management action',
    (tester) async {
      final state = _AssetServiceFixture()..manager = false;
      await open(tester, state.adapter);
      await detail(tester);
      expect(
        find.textContaining('State at last check: Available'),
        findsOneWidget,
      );
      expect(find.text(_reviewService), findsNothing);
      expect(state.posts, 0);
    },
  );

  testWidgets(
    'a late recorded receipt clears the warning that leaving may not undo the action',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final state = _AssetServiceFixture()..pendingMembership = pending;
      await open(tester, state.adapter);
      await detail(tester);
      await tap(tester, _reviewService);
      await tap(tester, _confirmService, settle: false);
      for (var i = 0; i < 25 && !state.ledgerRead; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(state.ledgerRead, isTrue);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Leave this asset review?'), findsOneWidget);
      pending.complete((200, [_assetManager]));
      await tester.pumpAndSettle();
      expect(find.text(_recordedService), findsOneWidget);
      expect(find.text('Leave review'), findsNothing);
      expect(state.posts, 1);
    },
  );

  testWidgets(
    'app lock cancels the pending exact state request and never restores its receipt',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final state = _AssetServiceFixture()..pendingWrite = pending;
      await open(tester, state.adapter);
      await detail(tester);
      await tap(tester, _reviewService);
      await tap(tester, _confirmService, settle: false);
      for (var i = 0; i < 25 && state.posts == 0; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final request = state.adapter.requests
          .where((r) => r.method == 'POST')
          .single;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(request.cancelToken?.isCancelled, isTrue);
      pending.complete((201, {'id': _eventId(91), 'assetRevision': 5}));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(_recordedService), findsNothing);
      expect(find.text(_confirmService), findsNothing);
      expect(find.text(_assetId(1)), findsNothing);
      expect(state.ledgerRead, isFalse);
      expect(state.posts, 1);
    },
  );
}
