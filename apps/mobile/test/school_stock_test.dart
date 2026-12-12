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
    show AppLifecycleState, Scrollable, Size, TextField;

import 'my_children_test.dart' show activeMember, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/inventory/stock';
const _cap = '$_root/capabilities';
const _items = '$_root/items';
const _label = 'Synthetic sports cones';
const _renamed = 'Synthetic cones, archived';
final _member = {
  ...activeMember,
  'permissions': ['inventory.stock.read'],
};
String _itemId(int n) =>
    '5f54066f-c5b9-4dbd-a299-${n.toString().padLeft(12, '0')}';
String _moveId(int n) =>
    '25280f71-068b-43e6-86fc-${n.toString().padLeft(12, '0')}';
final _detail = '$_items/${_itemId(1)}';
final _detailsTwo = '$_items/${_itemId(2)}';
final _moves = '$_detail/movements';

Map<String, Object?> _item(
  int n, {
  bool active = true,
  int balance = 0,
  int revision = 4,
  String? label,
}) => {
  'id': _itemId(n),
  'code': 'CONES.$n',
  'label': label ?? (n == 1 ? _label : 'Synthetic item $n'),
  'unitLabel': 'cones',
  'quantity': balance,
  'active': active,
  'revision': revision,
};

Map<String, Object?> _receipt(int n) => {
  'id': _moveId(n),
  'itemRevision': 2 * n,
  'direction': 'RECEIPT',
  'amount': 1000,
  'previousQuantity': (n - 1) * 1000,
  'resultingQuantity': n * 1000,
  'movedOn': '2028-02-29',
  // Actual UTC day differs from the server-captured school day.
  'movedAt': '2028-03-01T00:30:42.4201Z',
};

final _used = {
  ..._receipt(2),
  'direction': 'USED',
  'resultingQuantity': 0,
  'movedOn': '2028-03-02',
  'movedAt': '2028-03-02T10:40:45+05:30',
};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [_member]),
  _cap => (200, {'canRead': true, 'canManage': false}),
  _items => (200, [_item(1), _item(2)]),
  _ when r.path == _detail => (
    200,
    _item(1, active: false, revision: 5, label: _renamed),
  ),
  _ when r.path == _detailsTwo => (200, _item(2)),
  _ when r.path == _moves => (200, [_receipt(1), _used]),
  _ => (404, null),
};

final _threshold = '$_detail/low-stock-threshold';
const _thresholdCap = '$_root/low-stock/capabilities';

class _ThresholdAdapter extends DirectoryAdapter {
  _ThresholdAdapter() : super(_standard);
  bool manage = true, retired = false, loseAfterWrite = false;
  bool retireDuringCutoff = false;
  String receiptMode = 'normal';
  int? cutoff;
  int revision = 0, puts = 0;
  Map<String, Object?> get row => {
    'itemId': _itemId(1),
    'threshold': cutoff,
    'revision': revision,
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestBody,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final path = options.path;
    final write = options.method == 'PUT';
    int status = 200;
    Object? data;
    if (path == membershipPath) {
      data = [
        {
          ..._member,
          'permissions': [
            'inventory.stock.read',
            if (manage) 'inventory.stock.alerts.manage',
          ],
        },
      ];
    } else if (path == _thresholdCap) {
      data = {'canRead': false, 'canManage': manage};
    } else if (path == _detail) {
      data = _item(1, active: !retired, revision: retired ? 5 : 4);
    } else if (path == _threshold) {
      if (write) {
        puts++;
        final input = options.data as Map;
        if (receiptMode == 'no-receipt-yet') {
          status = 503;
        } else if (input['expectedRevision'] != revision || retired) {
          status = 409;
        } else {
          cutoff = input['threshold'] as int?;
          revision++;
          data = row;
          if (loseAfterWrite) manage = false;
          if (receiptMode == 'lost') {
            status = 503;
            data = null;
          }
        }
      } else {
        data = row;
        if (retireDuringCutoff) retired = true;
      }
    } else {
      (status, data) = _standard(options);
    }
    return ResponseBody.fromString(
      jsonEncode(data),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        'cache-control': ['no-store'],
        if (write && receiptMode == 'ranged') 'content-range': ['items 0-0/2'],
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
  final bad = failure(DirectoryFailureKind.invalidResponse);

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

  Future<SchoolStockAccess> authorized(DirectoryAdapter adapter) async {
    await signIn(adapter);
    return directory.schoolStockAccess(school);
  }

  Future<void> tap(
    WidgetTester tester,
    String text, {
    bool settle = true,
    double delta = 135,
  }) async {
    final target = find.text(text).hitTestable();
    await tester.scrollUntilVisible(
      target,
      delta,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester,
    DirectoryAdapter adapter, {
    bool enter = true,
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
    if (enter) await tap(tester, 'Stock register');
  }

  Future<void> detail(WidgetTester tester) async {
    await tap(tester, 'Browse stock items');
    await tap(tester, _label);
  }

  testWidgets(
    'authorized exact stock item can review a zero cutoff before one separate save',
    (tester) async {
      final adapter = _ThresholdAdapter();
      await open(tester, adapter);
      await detail(tester);
      expect(find.text('View movement history'), findsOneWidget);
      expect(find.text('Review low-stock threshold'), findsOneWidget);
      expect(adapter.requests.any((r) => r.path == _threshold), isFalse);
      await tap(tester, 'Review low-stock threshold');
      expect(find.text('Recorded cutoff: Disabled'), findsOneWidget);
      await tap(tester, 'Enter a cutoff');
      await tester.enterText(find.byType(TextField), '0');
      await tap(tester, 'Review entered cutoff');
      expect(find.text('Reviewed cutoff: 0 cones'), findsOneWidget);
      expect(adapter.puts, 0);
      await tap(tester, 'Confirm reviewed threshold');
      expect(find.text('Threshold recorded'), findsOneWidget);
      final request = adapter.requests.where((r) => r.method == 'PUT').single;
      expect(request.path, _threshold);
      expect(request.data, {'threshold': 0, 'expectedRevision': 0});
      expect(
        adapter.requests
            .where((r) => r.path == _threshold && r.method == 'GET')
            .length,
        3,
      );
      expect(adapter.requests.any((r) => r.path == _moves), isFalse);
    },
  );

  testWidgets(
    'disabling is explicit and keeps a null cutoff distinct from zero',
    (tester) async {
      final adapter = _ThresholdAdapter()
        ..cutoff = 0
        ..revision = 4;
      await open(tester, adapter);
      await detail(tester);
      await tap(tester, 'Review low-stock threshold');
      await tap(tester, 'Review disabling the cutoff');
      expect(find.text('Reviewed cutoff: Disabled'), findsOneWidget);
      expect(adapter.puts, 0);
      await tap(tester, 'Confirm reviewed threshold');
      expect(find.text('Threshold recorded'), findsOneWidget);
      expect(adapter.requests.singleWhere((r) => r.method == 'PUT').data, {
        'threshold': null,
        'expectedRevision': 4,
      });
    },
  );

  for (final mode in ['lost', 'ranged']) {
    testWidgets(
      '$mode save supports manual observation only, not another write',
      (tester) async {
        final adapter = _ThresholdAdapter()
          ..receiptMode = mode
          ..cutoff = 1
          ..revision = 3;
        await open(tester, adapter);
        await detail(tester);
        await tap(tester, 'Review low-stock threshold');
        await tap(tester, 'Review disabling the cutoff');
        await tap(tester, 'Confirm reviewed threshold');
        expect(
          find.text('Could not confirm the cutoff change'),
          findsOneWidget,
        );
        expect(find.text('Confirm reviewed threshold'), findsNothing);
        expect(adapter.puts, 1);
        await tap(tester, 'Check exact current cutoff');
        expect(find.text('Matching current cutoff found'), findsOneWidget);
        expect(
          find.textContaining('does not establish which request'),
          findsOneWidget,
        );
        expect(adapter.puts, 1);
      },
    );
  }

  testWidgets(
    'returning to the item cannot resubmit the same unresolved cutoff revision',
    (tester) async {
      final adapter = _ThresholdAdapter()
        ..receiptMode = 'no-receipt-yet'
        ..cutoff = 8
        ..revision = 3;
      await open(tester, adapter);
      await detail(tester);
      Future<void> confirm() async {
        await tap(tester, 'Review low-stock threshold');
        await tap(tester, 'Review disabling the cutoff');
        await tap(tester, 'Confirm reviewed threshold');
      }

      await confirm();
      expect(find.text('Could not confirm the cutoff change'), findsOneWidget);
      await tap(tester, 'Check exact current cutoff');
      expect(find.text('Could not confirm the cutoff change'), findsOneWidget);
      expect(adapter.puts, 1);
      await tap(tester, 'Back to stock item');
      await confirm();
      expect(find.text('No cutoff change was sent'), findsOneWidget);
      expect(adapter.puts, 1);
    },
  );

  testWidgets(
    'permission loss after response never displays cutoff confirmation',
    (tester) async {
      final adapter = _ThresholdAdapter()
        ..loseAfterWrite = true
        ..cutoff = 2
        ..revision = 1;
      await open(tester, adapter);
      await detail(tester);
      await tap(tester, 'Review low-stock threshold');
      await tap(tester, 'Review disabling the cutoff');
      await tap(tester, 'Confirm reviewed threshold');
      expect(find.text('Access could not be verified'), findsOneWidget);
      expect(find.text('Threshold recorded'), findsNothing);
      expect(find.text('Check exact current cutoff'), findsNothing);
      expect(adapter.puts, 1);
    },
  );

  testWidgets('changed cutoff revision sends nothing from the stale review', (
    tester,
  ) async {
    final adapter = _ThresholdAdapter()
      ..cutoff = 2
      ..revision = 1;
    await open(tester, adapter);
    await detail(tester);
    await tap(tester, 'Review low-stock threshold');
    await tap(tester, 'Review disabling the cutoff');
    adapter.revision = 2;
    await tap(tester, 'Confirm reviewed threshold');
    expect(find.text('No cutoff change was sent'), findsOneWidget);
    expect(adapter.puts, 0);
  });

  testWidgets(
    'retirement during cutoff read hides the cutoff before any review or write',
    (tester) async {
      final adapter = _ThresholdAdapter()
        ..retireDuringCutoff = true
        ..cutoff = 23
        ..revision = 1;
      await open(tester, adapter);
      await detail(tester);
      adapter.requests.clear();
      await tap(tester, 'Review low-stock threshold');
      expect(find.text('Recorded cutoff: 23 cones'), findsNothing);
      expect(find.text('Confirm reviewed threshold'), findsNothing);
      expect(
        adapter.requests
            .where((r) => r.path == _detail || r.path == _threshold)
            .map((r) => r.path),
        [_detail, _threshold, _detail],
      );
      expect(adapter.puts, 0);
    },
  );

  for (final state in ['retired', 'read-only']) {
    testWidgets('$state has no exact cutoff review affordance', (tester) async {
      final adapter = _ThresholdAdapter()
        ..retired = state == 'retired'
        ..manage = state != 'read-only';
      await open(tester, adapter);
      await detail(tester);
      expect(find.text('View movement history'), findsOneWidget);
      expect(find.text('Review low-stock threshold'), findsNothing);
      expect(adapter.requests.any((r) => r.path == _threshold), isFalse);
      expect(adapter.puts, 0);
    });
  }

  test('management-only and revoked stock read cannot reveal items', () async {
    var active = true;
    final adapter = DirectoryAdapter(
      (r) => r.path == _cap
          ? (200, {'canRead': active, 'canManage': true})
          : _standard(r),
    );
    await signIn(adapter);
    final manager = SchoolMembership.fromJson({
      ..._member,
      'permissions': ['inventory.stock.manage'],
    });
    await expectLater(directory.schoolStockAccess(manager), denied);
    expect(adapter.requests, isEmpty);
    final access = await directory.schoolStockAccess(school);
    active = false;
    await expectLater(directory.schoolStockItems(school, access), denied);
    expect(adapter.requests.map((r) => r.path), [_cap, _cap]);
  });

  test(
    'UUID pagination and exact detail refresh enforce scope and no-store',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _items
            ? (
                200,
                r.queryParameters.containsKey('after')
                    ? [_item(51)]
                    : List.generate(50, (i) => _item(i + 1)),
              )
            : _standard(r),
      );
      final access = await authorized(adapter);
      final page = await directory.schoolStockItems(school, access);
      final other = SchoolMembership.fromJson({
        ...otherMember,
        'permissions': ['inventory.stock.read'],
      });
      final count = adapter.requests.length;
      await expectLater(
        directory.schoolStockItems(other, access, after: page.next),
        denied,
      );
      expect(adapter.requests.length, count);
      final more = await directory.schoolStockItems(
        school,
        access,
        after: page.next,
      );
      expect(more.items.single.code, 'CONES.51');
      expect(more.next, isNull);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': _itemId(50),
      });
      final current = await directory.schoolStockItem(
        school,
        access,
        page.items.first,
      );
      expect(current.active, isFalse);
      expect(current.label, _renamed);
      expect(adapter.requests.last.path, _detail);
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
    'numeric revision cursor, gaps, balance continuation, and exact item binding',
    () async {
      var skipAnEntry = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _ when r.path == _detail => (
            200,
            _item(1, balance: 51000, revision: 102),
          ),
          _ when r.path == _moves => (
            200,
            r.queryParameters.containsKey('after')
                ? [_receipt(skipAnEntry ? 52 : 51)]
                : List.generate(50, (i) => _receipt(i + 1)),
          ),
          _ => _standard(r),
        },
      );
      final access = await authorized(adapter);
      final items = await directory.schoolStockItems(school, access);
      final first = await directory.schoolStockMovements(
        school,
        access,
        items.items.first,
      );
      expect(first.movements.first.schoolDay, DateTime.utc(2028, 2, 29));
      expect(first.movements.first.direction, SchoolStockDirection.receipt);
      expect(first.movements.last.resultingQuantity, 50000);
      expect(first.item.quantity, 51000);
      final count = adapter.requests.length;
      await expectLater(
        directory.schoolStockMovements(
          school,
          access,
          items.items.last,
          after: first.next,
        ),
        denied,
      );
      expect(adapter.requests.length, count);
      final more = await directory.schoolStockMovements(
        school,
        access,
        items.items.first,
        after: first.next,
      );
      expect(more.movements.single.previousQuantity, 50000);
      expect(more.movements.single.resultingQuantity, 51000);
      expect(more.next, isNull);
      expect(adapter.requests.skip(count).map((r) => r.path), [
        _cap,
        _detail,
        _moves,
      ]);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': 100,
      });
      skipAnEntry = true;
      await expectLater(
        directory.schoolStockMovements(
          school,
          access,
          items.items.first,
          after: first.next,
        ),
        bad,
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      final previous = adapter.requests.length;
      await expectLater(
        directory.schoolStockMovements(
          school,
          access,
          items.items.first,
          after: first.next,
        ),
        denied,
      );
      expect(adapter.requests.length, previous);
    },
  );

  test('untrusted item or capability fields fail closed', () async {
    Map<String, Object?> override = {};
    var malformedCapability = false;
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        _cap when malformedCapability => (200, {'canRead': true}),
        _items => (
          200,
          [
            {..._item(1), ...override},
          ],
        ),
        _ => _standard(r),
      },
    );
    final access = await authorized(adapter);
    final cases = <Map<String, Object?>>[
      {'quantity': 1.5},
      {'quantity': 1000000001},
      {'quantity': 1, 'active': false},
      {'label': 'Invalid\nlabel'},
      {'code': 'noncanonical'},
      {'revision': -1},
    ];
    for (final item in cases) {
      override = item;
      await expectLater(directory.schoolStockItems(school, access), bad);
    }
    malformedCapability = true;
    final last = adapter.requests.length;
    await expectLater(directory.schoolStockItems(school, access), bad);
    expect(adapter.requests.length, last + 1);
    expect(adapter.requests.last.path, _cap);
  });

  test(
    'wrong identity or changed immutable unit prevents fetching the ledger',
    () async {
      Map<String, Object?> exact = _item(2);
      final adapter = DirectoryAdapter(
        (r) => r.path == _detail ? (200, exact) : _standard(r),
      );
      final access = await authorized(adapter);
      final row = (await directory.schoolStockItems(
        school,
        access,
      )).items.first;
      await expectLater(
        directory.schoolStockMovements(school, access, row),
        denied,
      );
      exact = {..._item(1), 'unitLabel': 'boxes'};
      await expectLater(
        directory.schoolStockMovements(school, access, row),
        denied,
      );
      expect(adapter.requests.where((r) => r.path == _moves), isEmpty);
    },
  );

  test(
    'ledger rejects bad arithmetic, date, direction, order, and history continuity',
    () async {
      List<Map<String, Object?>> movements = [];
      final adapter = DirectoryAdapter(
        (r) => r.path == _moves ? (200, movements) : _standard(r),
      );
      final access = await authorized(adapter);
      final row = (await directory.schoolStockItems(
        school,
        access,
      )).items.first;
      final cases = <List<Map<String, Object?>>>[
        [
          {..._receipt(1), 'resultingQuantity': 50},
        ],
        [
          {..._receipt(1), 'movedOn': '2028-02-30'},
        ],
        [
          {..._receipt(1), 'movedAt': '2028-03-01T00:30:42'},
        ],
        [
          {..._receipt(1), 'direction': 'ADJUST'},
        ],
        [
          _receipt(1),
          {..._used, 'itemRevision': 2},
        ],
        [
          _receipt(1),
          {..._used, 'id': _moveId(1)},
        ],
        [_receipt(1), _receipt(3)],
      ];
      for (final page in cases) {
        movements = page;
        await expectLater(
          directory.schoolStockMovements(school, access, row),
          bad,
        );
      }
      movements = [_receipt(1), _used];
      final valid = await directory.schoolStockMovements(school, access, row);
      expect(valid.movements.last.direction, SchoolStockDirection.used);
      expect(valid.movements.last.resultingQuantity, 0);
    },
  );

  testWidgets(
    'read-only retired item and movedOn day, not movedAt converted to device',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(360, 690));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(_standard);
      await open(tester, adapter);
      expect(adapter.requests.where((r) => r.path == _items), isEmpty);
      await detail(tester);
      expect(find.textContaining('Status: Retired'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _moves), isEmpty);
      await tap(tester, 'View movement history');
      await tester.scrollUntilVisible(
        find.text('Tuesday, February 29, 2028').hitTestable(),
        115,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Tuesday, February 29, 2028'), findsOneWidget);
      expect(find.text('Wednesday, March 1, 2028'), findsNothing);
      expect(find.text('Received: 1,000 cones'), findsOneWidget);
      expect(find.text('After: 1,000 cones'), findsOneWidget);
      expect(find.text(_itemId(1)), findsNothing);
      expect(find.text(_moveId(1)), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'access revocation on refresh removes already visible balances and descriptions',
    (tester) async {
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == _cap && revoked ? (403, null) : _standard(r),
      );
      await open(tester, adapter);
      await detail(tester);
      await tap(tester, 'View movement history');
      expect(find.text('Received: 1,000 cones'), findsOneWidget);
      final previous = adapter.requests.length;
      revoked = true;
      await tap(tester, 'Refresh movement history');
      expect(find.text('Received: 1,000 cones'), findsNothing);
      expect(find.textContaining(_renamed), findsNothing);
      expect(
        find.text('No movements are recorded for this item.'),
        findsNothing,
      );
      expect(adapter.requests.skip(previous).map((r) => r.path), [_cap]);
    },
  );

  testWidgets(
    'check one historical stock movement without substituting a later revision',
    (tester) async {
      var matching = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _moves && r.queryParameters['limit'] == 1) {
          return (200, [matching ? _receipt(1) : _used]);
        }
        return r.path == _moves ? (200, [_receipt(1)]) : _standard(r);
      });
      await open(tester, adapter);
      await detail(tester);
      await tap(tester, 'View movement history');
      expect(
        adapter.requests.where((r) => r.queryParameters['limit'] == 1),
        isEmpty,
      );
      final before = adapter.requests.length;
      await tap(tester, 'Check recorded movement');

      expect(
        find.textContaining('does not mean it was never recorded'),
        findsOneWidget,
      );
      expect(find.text('Received: 1,000 cones'), findsNothing);
      expect(find.text('Used: 1,000 cones'), findsNothing);
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _cap,
        _detail,
        _moves,
        _cap,
      ]);
      final point = adapter.requests[before + 2];
      expect(point.queryParameters, {'limit': 1, 'after': 1});
      expect(point.headers['Authorization'], 'Bearer access-initial');

      matching = true;
      await tap(tester, 'Recheck this movement');
      expect(find.text('Recorded movement check'), findsOneWidget);
      expect(find.text('Tuesday, February 29, 2028'), findsOneWidget);
      expect(find.text('Received: 1,000 cones'), findsOneWidget);
      expect(find.text('After this movement: 1,000 cones'), findsOneWidget);
      expect(
        find.text('These are historical balances, not current stock.'),
        findsOneWidget,
      );
      expect(find.textContaining('On hand at last check'), findsNothing);
      await tap(tester, 'Back to movement history');
      expect(find.text('Movement history'), findsOneWidget);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  test(
    'stock movement proof fails closed for another school, partial or changed rows, and late denial',
    () async {
      var pointStatus = 206;
      var record = _receipt(1);
      var revokeOnRecord = false;
      var revoked = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _moves && r.queryParameters['limit'] == 1) {
          if (revokeOnRecord) revoked = true;
          return (pointStatus, [record]);
        }
        if (r.path == _cap && revoked) return (403, null);
        return _standard(r);
      });
      final access = await authorized(adapter);
      final items = await directory.schoolStockItems(school, access);
      final item = items.items.first;
      final original = await directory.schoolStockMovements(
        school,
        access,
        item,
      );
      final selected = original.select(original.movements.first)!;
      final other = SchoolMembership.fromJson({
        ...otherMember,
        'permissions': ['inventory.stock.read'],
      });
      final before = adapter.requests.length;
      await expectLater(
        directory.schoolStockMovementRecord(
          other,
          access,
          selected,
          cancel: CancelToken(),
        ),
        denied,
      );
      expect(adapter.requests, hasLength(before));

      Future<RecordedStockMovement> check() =>
          directory.schoolStockMovementRecord(
            school,
            access,
            selected,
            cancel: CancelToken(),
          );
      await expectLater(check(), bad);
      pointStatus = 200;
      record = {..._receipt(1), 'movedOn': '2028-03-01'};
      await expectLater(check(), bad);
      record = _receipt(1);
      revokeOnRecord = true;
      await expectLater(check(), denied);
      expect(
        adapter.requests.where((r) => r.queryParameters['limit'] == 1),
        hasLength(3),
      );
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'exact stock check restores a later page and a locked workspace drops the pending record',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var advanced = false;
      var holdPoint = false;
      final started = Completer<void>();
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter((r) {
        if (r.path == _detail) {
          return (
            200,
            _item(
              1,
              revision: advanced ? 104 : 102,
              balance: advanced ? 0 : 51000,
            ),
          );
        }
        if (r.path != _moves) return _standard(r);
        if (r.queryParameters['limit'] == 1) {
          if (holdPoint) {
            started.complete();
            return pending.future;
          }
          return (200, [_receipt(51)]);
        }
        if (r.queryParameters['after'] == 100) {
          return (200, [_receipt(51)]);
        }
        return (200, List.generate(50, (index) => _receipt(index + 1)));
      });
      await open(tester, adapter);
      await detail(tester);
      await tap(tester, 'View movement history');
      final next = find.text('Next page').hitTestable();
      await tester.scrollUntilVisible(
        next,
        400,
        maxScrolls: 100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(adapter.requests.last.path, _moves);
      expect(adapter.requests.last.queryParameters['after'], 100);

      // A subsequent issue consumes the current balance without rewriting the
      // selected original receipt's historical before and after values.
      advanced = true;
      await tap(tester, 'Check recorded movement');
      expect(find.text('After this movement: 51,000 cones'), findsOneWidget);
      expect(find.text('Before this movement: 50,000 cones'), findsOneWidget);
      expect(find.textContaining('On hand at last check'), findsNothing);

      await tap(tester, 'Back to movement history');
      expect(find.text('After: 51,000 cones'), findsOneWidget);
      expect(adapter.requests.last.path, _moves);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': 100,
      });

      holdPoint = true;
      await tap(tester, 'Check recorded movement', settle: false);
      for (var i = 0; i < 30 && !started.isCompleted; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(started.isCompleted, isTrue);
      final protectedRead = adapter.requests.last;
      expect(protectedRead.path, _moves);
      expect(protectedRead.queryParameters, {'limit': 1, 'after': 101});
      expect(find.text('After this movement: 51,000 cones'), findsNothing);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(protectedRead.cancelToken?.isCancelled, isTrue);
      pending.complete((200, [_receipt(51)]));
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Recorded movement check'), findsNothing);
      expect(find.text('After this movement: 51,000 cones'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'inactive workspace cancels private ledger and ignores its late response',
    (tester) async {
      final gate = Completer<(int, Object?)>();
      final started = Completer<void>();
      final adapter = DirectoryAdapter((r) {
        if (r.path == _moves) {
          started.complete();
          return gate.future;
        }
        return _standard(r);
      });
      await open(tester, adapter);
      await detail(tester);
      await tap(tester, 'View movement history', settle: false);
      await tester.pump();
      for (var i = 0; i < 30 && !started.isCompleted; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(started.isCompleted, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      gate.complete((200, [_receipt(1)]));
      await tester.pump();
      expect(find.text('Received: 1,000 cones'), findsNothing);
      expect(find.textContaining(_renamed), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Oak Grove'), findsOneWidget);
      expect(find.text('Movement history'), findsNothing);
      expect(
        adapter.requests.where((request) => request.path == _moves),
        hasLength(1),
      );
    },
  );
}
