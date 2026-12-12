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
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/inventory/stock';
const _cap = '$_root/capabilities';
const _lookup = '$_root/code-lookup';
const _id = '5f54066f-c5b9-4dbd-a299-000000000071';
const _detail = '$_root/items/$_id';
const _code = 'CONES.71';
const _label = 'Synthetic archived sports cones';
const _openLookup = 'Find a stock item by code';
const _check = 'Check exact stock code';
const _openItem = 'Open verified stock item';
const _unavailable = 'No stock item could be verified.';
final _member = {
  ...activeMember,
  'permissions': ['inventory.stock.read'],
};
final _retired = {
  'id': _id,
  'code': _code,
  'label': _label,
  'unitLabel': 'cones',
  'quantity': 0,
  'active': false,
  'revision': 5,
};

class _StockWire extends DirectoryAdapter {
  _StockWire() : super((_) => (404, null));

  late FutureOr<(int, Object?)> Function(RequestOptions) fixture = standard;
  bool rangeLookup = false;
  bool detailPrivate = true;
  bool partialMembership = false;

  (int, Object?) standard(RequestOptions r) => switch (r.path) {
    membershipPath => (partialMembership ? 206 : 200, [_member]),
    _cap => (200, {'canRead': true, 'canManage': false}),
    _lookup || _detail => (200, _retired),
    _ => (404, null),
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final (status, body) = await fixture(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        if (options.path != _detail || detailPrivate)
          'cache-control': ['no-store'],
        if (options.path == _lookup && rangeLookup)
          'content-range': ['bytes 0-80/120'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
  });

  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      105,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> enterRegister(WidgetTester tester, _StockWire wire) async {
    dio.httpClientAdapter = wire;
    await session.restore();
    await session.signIn();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWithValue(
            WorkspaceRuntime(session, SchoolDirectory(dio, session)),
          ),
        ],
        child: const EduverseApp(initialLocation: '/workspace'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oak Grove'));
    await tester.pumpAndSettle();
    await tap(tester, 'Stock register');
    expect(find.text('Browse stock items'), findsOneWidget);
  }

  Future<void> check(
    WidgetTester tester,
    String code, {
    bool settle = true,
  }) async {
    final field = find.byType(TextField).hitTestable();
    await tester.ensureVisible(field);
    await tester.enterText(field, code);
    await tap(tester, _check, settle: settle);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'clerk finds exact retired stock without paging and returns to an empty lookup',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final wire = _StockWire();
      await enterRegister(tester, wire);

      // Named stock witness: ordinary register has browse but no code lookup.
      expect(find.text(_openLookup), findsOneWidget);
      expect(wire.requests.where((r) => r.path == _lookup), isEmpty);
      await tap(tester, _openLookup);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.obscureText, isTrue);
      expect(field.enableInteractiveSelection, isFalse);
      expect(field.enableIMEPersonalizedLearning, isFalse);
      expect(field.autofillHints, isNull);
      final before = wire.requests.length;
      await check(tester, ' cones.71 ');
      final trace = wire.requests.skip(before).toList();
      expect(trace.map((r) => (r.method, r.path)), [
        ('GET', membershipPath),
        ('GET', _cap),
        ('POST', _lookup),
        ('GET', _detail),
        ('GET', membershipPath),
        ('GET', _cap),
      ]);
      expect(trace[2].data, {'code': _code});
      expect(trace[2].queryParameters, isEmpty);
      expect(trace[2].uri.toString(), isNot(contains(_code)));
      expect(trace[2].headers['Cache-Control'], 'no-store');
      expect(trace[2].followRedirects, isFalse);
      expect(find.text(_id), findsNothing);
      expect(field.controller?.text, isEmpty);
      await tester.scrollUntilVisible(
        find.textContaining('On hand at last check: 0 cones').hitTestable(),
        105,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(_label), findsOneWidget);
      expect(find.textContaining('Retired'), findsOneWidget);

      final beforeOpen = wire.requests.length;
      await tap(tester, _openItem);
      expect(find.textContaining('Status: Retired'), findsOneWidget);
      expect(find.textContaining('Item code: $_code'), findsOneWidget);
      expect(wire.requests.skip(beforeOpen).map((r) => r.path), [
        membershipPath,
        _cap,
        _detail,
        membershipPath,
        _cap,
      ]);
      await back(tester);
      expect(find.text(_openLookup), findsOneWidget);
      expect(find.text(_openItem), findsNothing);
      expect(find.text(_label), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        isEmpty,
      );
      await back(tester);
      expect(find.text('Browse stock items'), findsOneWidget);
      expect(find.text(_openLookup), findsOneWidget);
      expect(wire.requests.where((r) => r.method != 'GET').map((r) => r.path), [
        _lookup,
      ]);
      expect(wire.requests.any((r) => r.path == '$_root/items'), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'foreign or unavailable code, incomplete or contradictory receipt never opens a record',
    (tester) async {
      var mode = '';
      final wire = _StockWire();
      wire.fixture = (r) => switch ((mode, r.path)) {
        ('foreign', _lookup) => (404, null),
        ('wrong-code', _lookup) => (200, {..._retired, 'code': 'FOREIGN.71'}),
        ('changed', _detail) => (200, {..._retired, 'revision': 6}),
        ('known-active', _lookup || _detail) => (
          200,
          {..._retired, 'active': true, 'quantity': 15},
        ),
        _ => wire.standard(r),
      };
      await enterRegister(tester, wire);
      await tap(tester, _openLookup);
      await check(tester, 'CONES/71');
      expect(wire.requests.where((r) => r.path == _lookup), isEmpty);
      expect(find.textContaining('up to 40 characters'), findsOneWidget);
      for (final bad in [
        'foreign',
        'wrong-code',
        'ranged',
        'changed',
        'unprivate',
      ]) {
        mode = bad;
        wire.rangeLookup = bad == 'ranged';
        wire.detailPrivate = bad != 'unprivate';
        final before = wire.requests.length;
        await check(tester, _code);
        expect(find.text(_unavailable), findsOneWidget);
        expect(find.text(_label), findsNothing);
        expect(find.text(_openItem), findsNothing);
        expect(find.textContaining('FOREIGN.71'), findsNothing);
        final expected = [
          membershipPath,
          _cap,
          _lookup,
          if (bad == 'changed' || bad == 'unprivate') _detail,
        ];
        expect(wire.requests.skip(before).map((r) => r.path), expected);
      }
      mode = 'known-active';
      wire.detailPrivate = true;
      await check(tester, _code);
      expect(find.text(_openItem), findsOneWidget);
      expect(
        find.textContaining('Active · On hand at last check: 15 cones'),
        findsOneWidget,
      );
      expect(
        wire.requests.where((r) => r.method != 'GET').map((r) => r.path),
        List.filled(6, _lookup),
      );
    },
  );

  testWidgets(
    'another school or lost grant stops before lookup or discards the exact receipt',
    (tester) async {
      var membership = 'exact';
      var loseAfterDetail = false;
      final wire = _StockWire();
      wire.fixture = (r) {
        if (r.path == membershipPath && membership != 'exact') {
          return (
            200,
            membership == 'foreign'
                ? [
                    {
                      ...otherMember,
                      'permissions': ['inventory.stock.read'],
                    },
                  ]
                : [
                    {
                      ..._member,
                      'permissions': ['inventory.stock.manage'],
                    },
                  ],
          );
        }
        if (r.path == _detail && loseAfterDetail) membership = 'manage-only';
        return wire.standard(r);
      };
      await enterRegister(tester, wire);
      await tap(tester, _openLookup);
      int from = wire.requests.length;
      membership = 'foreign';
      await check(tester, _code);
      expect(find.text(_unavailable), findsOneWidget);
      expect(wire.requests.skip(from).map((r) => r.path), [membershipPath]);

      membership = 'manage-only';
      from = wire.requests.length;
      await check(tester, _code);
      expect(find.text(_unavailable), findsOneWidget);
      expect(wire.requests.skip(from).map((r) => r.path), [membershipPath]);

      membership = 'exact';
      wire.partialMembership = true;
      from = wire.requests.length;
      await check(tester, _code);
      expect(find.text(_unavailable), findsOneWidget);
      expect(wire.requests.skip(from).map((r) => r.path), [membershipPath]);
      wire.partialMembership = false;

      from = wire.requests.length;
      loseAfterDetail = true;
      await check(tester, _code);
      expect(find.text(_unavailable), findsOneWidget);
      expect(find.text(_openItem), findsNothing);
      expect(find.text(_label), findsNothing);
      expect(wire.requests.skip(from).map((r) => r.path), [
        membershipPath,
        _cap,
        _lookup,
        _detail,
        membershipPath,
      ]);
      expect(wire.requests.where((r) => r.method != 'GET').map((r) => r.path), [
        _lookup,
      ]);
    },
  );

  testWidgets(
    'lock cancels a late read-only request, clears input, and never opens the hit',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final wire = _StockWire();
      wire.fixture = (r) =>
          r.path == _lookup ? pending.future : wire.standard(r);
      await enterRegister(tester, wire);
      await tap(tester, _openLookup);
      await check(tester, _code, settle: false);
      for (var i = 0; i < 20 && wire.requests.last.path != _lookup; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final old = wire.requests.last;
      expect(old.path, _lookup);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _retired));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(_openItem), findsNothing);
      expect(find.text(_label), findsNothing);
      expect(find.text(_code), findsNothing);
      expect(wire.requests.any((r) => r.path == _detail), isFalse);
      expect(wire.requests.where((r) => r.path == _lookup), hasLength(1));
    },
  );
}
