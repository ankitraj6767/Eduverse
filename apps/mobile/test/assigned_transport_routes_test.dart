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

const _base = '/api/v1/schools/$schoolId/transport';
const _caps = '$_base/route-capabilities';
const _routes = '$_base/routes';
final _exact = '$_routes/${_id(1)}';
const _zone = 'Asia/Kathmandu';
const _entry = 'Assigned transport routes';
const _permission = 'transport.routes.assigned';
const _manage = 'transport.routes.manage';
const _read = 'transport.routes.read';
const _tripGrant = 'transport.trips.assigned';
const _tripManage = 'transport.trips.manage';
const _tripCaps = '$_base/assigned-trip-capabilities';
final _selectedTrips = '$_base/assigned-routes/${_id(1)}/trips';
const _viewTrips = 'Check today’s trip records';
const _today = '2028-02-29';
const _tomorrow = '2028-03-01';
const _scheduledStop = 'Synthetic North stop';
String _id(int n) => 'fca98bf2-815e-4a6a-a5b7-${n.toString().padLeft(12, '0')}';

Map<String, Object?> _member([List<String> grants = const [_permission]]) => {
  ...activeMember,
  'permissions': grants,
};

Map<String, Object?> _route(int n, {String state = 'PUBLISHED'}) => {
  'id': _id(n),
  'code': 'RUN_$n',
  'label': 'Synthetic route $n',
  'state': state,
  'revision': 3,
};

Map<String, Object?> _stop(
  int pos, {
  int? id,
  String? pickup = '08:20',
  String? drop = '15:30',
}) => {
  'id': _id(id ?? (80 + pos)),
  'position': pos,
  'label': pos == 1 ? _scheduledStop : 'Synthetic stop $pos',
  'pickup': pickup,
  'dropOff': drop,
};

Map<String, Object?> _detail({
  Map<String, Object?>? route,
  List<Object?>? stops,
}) => {
  'route': route ?? _route(1),
  'stops': stops ?? [_stop(1, drop: null), _stop(2, pickup: null)],
};

Map<String, Object?> _capability({
  bool read = true,
  bool manage = false,
  String zone = _zone,
}) => {'canRead': read, 'canManage': manage, 'timezone': zone};

(int, Object?) _ordinary(RequestOptions r) {
  if (r.path == membershipPath) return (200, [_member()]);
  if (r.queryParameters['assignedOnly'] != 'true') return (404, null);
  return switch (r.path) {
    _caps => (200, _capability()),
    _routes => (200, [_route(1)]),
    _ when r.path == _exact => (200, _detail()),
    _ => (404, null),
  };
}

Map<String, Object?> _trip(int n, String direction, String state) => {
  'id': _id(120 + n),
  'serviceOn': _today,
  'direction': direction,
  'state': state,
  'revision': state == 'READY' ? 0 : 2,
};

class _AssignedDayAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  List<String> grants = [_permission, _tripGrant];
  String today = _today;
  int exactStatus = 200;
  bool exactRanged = false;
  int listStatus = 200;
  bool listingRanged = false;
  bool listingShared = false;
  List<Map<String, Object?>> records = [
    _trip(1, 'PICKUP', 'ENDED'),
    _trip(2, 'DROP_OFF', 'READY'),
  ];
  Future<void> Function()? listResponse;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final path = options.path;
    final isTripList = path == _selectedTrips;
    if (isTripList) await listResponse?.call();
    final (status, body) = switch (path) {
      membershipPath => (200, [_member(grants)]),
      _tripCaps => (
        200,
        {
          'canRead': true,
          'canPlan': false,
          'schoolToday': today,
          'timezone': _zone,
        },
      ),
      _ when isTripList => (listStatus, records),
      _ when path == _exact && exactStatus != 200 => (exactStatus, null),
      _ => _ordinary(options),
    };
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        'cache-control': [isTripList && listingShared ? 'public' : 'no-store'],
        if ((isTripList && listingRanged) || (path == _exact && exactRanged))
          'content-range': ['bytes 0-10/499'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _managerArchivePath = '$_base/archived-trip-routes';
const _managerArchiveClockPath = '$_base/trip-capabilities';
final _archiveExactDay = '$_base/routes/${_id(2)}/trips';
const _managerArchiveEntry = 'Archived transport routes';

class _ManagerArchiveAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  List<String> grants = [_tripManage];
  bool removeRouteAfterRead = false;
  bool ranged = false;
  bool dropGrantAfterRead = false;
  bool changeZoneAfterRead = false;
  bool omitManagerBranch = false;
  bool archiveRanged = false;
  bool ignoreArchiveBound = false;
  Future<void> Function()? pauseTripResponse;
  int tripReads = 0;
  List<Map<String, Object?>> routes = [
    {'id': _id(2), 'label': 'Synthetic archived route'},
  ];
  List<Map<String, Object?>> records = [_trip(1, 'PICKUP', 'ENDED')];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final path = options.path;
    final cursor = options.queryParameters['after'] as String?;
    if (path == _archiveExactDay) {
      tripReads++;
      await pauseTripResponse?.call();
    }
    final (status, body) = switch (path) {
      membershipPath => (
        200,
        [
          _member(tripReads > 0 && dropGrantAfterRead ? [_tripGrant] : grants),
        ],
      ),
      _managerArchivePath => (
        200,
        tripReads > 0 && removeRouteAfterRead
            ? []
            : ignoreArchiveBound
            ? routes
            : routes
                  .where(
                    (row) =>
                        cursor == null ||
                        (row['id'] as String).compareTo(cursor) > 0,
                  )
                  .take(20)
                  .toList(),
      ),
      _managerArchiveClockPath => (
        200,
        {
          'canRead': true,
          'canPlan': !omitManagerBranch,
          'schoolToday': _today,
          'timezone': changeZoneAfterRead && tripReads > 0 ? 'UTC' : _zone,
        },
      ),
      _ when path == _archiveExactDay => (200, records),
      _ => (404, null),
    };
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        'cache-control': ['no-store'],
        if ((path == _archiveExactDay && ranged) ||
            (path == _managerArchivePath && archiveRanged))
          'content-range': ['bytes 0-7/100'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}


class _ManagerRouteCatalogueAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  List<String> grants = [_manage];
  List<Map<String, Object?>> routes = [
    _route(1, state: 'DRAFT'),
    _route(2, state: 'ARCHIVED'),
  ];
  Object point = _detail(route: _route(1, state: 'DRAFT'));
  bool allowManager = true, loseGrantOnPoint = false, sharedPage = false;
  Future<void> Function()? pausePoint;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? data,
      Future<void>? cancel) async {
    requests.add(options);
    expect(options.method, 'GET');
    expect(options.queryParameters.containsKey('assignedOnly'), isFalse);
    final path = options.path;
    if (path == _exact) {
      await pausePoint?.call();
      if (loseGrantOnPoint) grants = [_read];
    }
    final cursor = options.queryParameters['after'] as String?;
    final (status, body) = switch (path) {
      membershipPath => (200, [_member(grants)]),
      _caps => (200, _capability(manage: allowManager)),
      _routes => (200, routes.where((row) =>
          cursor == null || (row['id'] as String).compareTo(cursor) > 0)
          .take(24).toList()),
      _ when path == _exact => (200, point),
      _ => (404, null),
    };
    return ResponseBody.fromString(jsonEncode(body), status, headers: {
      Headers.contentTypeHeader: ['application/json'],
      'cache-control': [sharedPage && path == _routes ? 'public' : 'no-store'],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_member());
  final forbidden = failure(DirectoryFailureKind.forbidden);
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

  Future<void> start(HttpClientAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
  }

  Future<AssignedTransportRoutesPage> page() =>
      directory.assignedTransportRoutes(school, cancel: CancelToken());

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      140,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester,
    HttpClientAdapter adapter, {
    bool choose = true,
  }) async {
    await start(adapter);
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
    if (choose) await tap(tester, _entry);
  }


  final catalogueManager = SchoolMembership.fromJson(_member([_manage]));

  test('manager catalogue reads bounded pages and only an exact selected point', () async {
    final adapter = _ManagerRouteCatalogueAdapter();
    await start(adapter);
    final lease = await session.access();
    final page = await directory.managerRouteCatalogue(catalogueManager, lease,
        cancel: CancelToken());
    expect(page.routes.map((r) => r.state), ['DRAFT', 'ARCHIVED']);
    expect(page.next, isNull);
    expect(adapter.requests.where((r) => r.path == _exact), isEmpty);
    expect(adapter.requests.singleWhere((r) => r.path == _routes).queryParameters,
        {'limit': 24});
    final detail = await directory.managerRouteDetail(catalogueManager, lease,
        page.routes.first, cancel: CancelToken());
    expect(detail.route.label, 'Synthetic route 1');
    expect(detail.timezone, _zone);
    expect(detail.stops.map((stop) => stop.pickup), ['08:20', null]);
    expect(adapter.requests.where((r) => r.path == _exact), hasLength(1));
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    adapter.routes = [for (var i = 1; i <= 25; i++) _route(i, state: 'DRAFT')];
    final first = await directory.managerRouteCatalogue(catalogueManager, lease,
        cancel: CancelToken());
    expect(first.routes, hasLength(24));
    final next = await directory.managerRouteCatalogue(catalogueManager, lease,
        after: first.next, cancel: CancelToken());
    expect(next.routes.single.code, 'RUN_25');
    expect(adapter.requests.lastWhere((r) => r.path == _routes).queryParameters,
        {'limit': 24, 'after': _id(24)});
  });

  test('manager route catalogue rejects wrong local grant or stale native grant', () async {
    final adapter = _ManagerRouteCatalogueAdapter();
    await start(adapter);
    final lease = await session.access();
    await expectLater(directory.managerRouteCatalogue(school, lease,
        cancel: CancelToken()), forbidden);
    expect(adapter.requests, isEmpty);
    adapter.allowManager = false;
    await expectLater(directory.managerRouteCatalogue(catalogueManager, lease,
        cancel: CancelToken()), forbidden);
    expect(adapter.requests.where((r) => r.path == _routes), isEmpty);
  });

  test('manager catalogue rejects duplicate rows and shared storage framing', () async {
    final adapter = _ManagerRouteCatalogueAdapter()
      ..routes = [_route(1), _route(1)];
    await start(adapter);
    final lease = await session.access();
    await expectLater(directory.managerRouteCatalogue(catalogueManager, lease,
        cancel: CancelToken()), invalid);
    adapter.routes = [_route(1)];
    adapter.sharedPage = true;
    await expectLater(directory.managerRouteCatalogue(catalogueManager, lease,
        cancel: CancelToken()), invalid);
  });

  test('manager exact detail rejects a changed revision, malformed stops and late grant loss', () async {
    final adapter = _ManagerRouteCatalogueAdapter();
    await start(adapter);
    final lease = await session.access();
    final page = await directory.managerRouteCatalogue(catalogueManager, lease,
        cancel: CancelToken());
    Future<ManagerRouteDetail> selected() => directory.managerRouteDetail(
        catalogueManager, lease, page.routes.first, cancel: CancelToken());
    adapter.point = _detail(route: {..._route(1, state: 'DRAFT'), 'revision': 4});
    await expectLater(selected(), forbidden);
    adapter.point = _detail(route: _route(1, state: 'DRAFT'), stops: [_stop(2)]);
    await expectLater(selected(), invalid);
    adapter.point = _detail(route: _route(1, state: 'DRAFT'));
    adapter.loseGrantOnPoint = true;
    await expectLater(selected(), forbidden);
    expect(adapter.requests.where((r) => r.path == _exact), hasLength(3));
  });

  test('manager point cannot retain a result or reuse selection after protected suspension', () async {
    final entered = Completer<void>(), release = Completer<void>();
    final adapter = _ManagerRouteCatalogueAdapter()..pausePoint = () async {
      entered.complete();
      await release.future;
    };
    await start(adapter);
    final lease = await session.access();
    final page = await directory.managerRouteCatalogue(catalogueManager, lease,
        cancel: CancelToken());
    final pending = directory.managerRouteDetail(catalogueManager, lease,
        page.routes.first, cancel: CancelToken());
    final checked = expectLater(pending, throwsA(isA<DirectoryFailure>()));
    await entered.future.timeout(const Duration(seconds: 2));
    final epoch = session.suspendProtectedReads();
    release.complete();
    await checked;
    await session.resumeProtectedReads(epoch, revalidate: true);
    final fresh = await session.access();
    final before = adapter.requests.where((r) => r.path == _exact).length;
    await expectLater(directory.managerRouteDetail(catalogueManager, fresh,
        page.routes.first, cancel: CancelToken()), forbidden);
    expect(adapter.requests.where((r) => r.path == _exact), hasLength(before));
  });

  testWidgets('manager explicitly visits catalogue and opens exact route without writes', (tester) async {
    final adapter = _ManagerRouteCatalogueAdapter();
    await open(tester, adapter, choose: false);
    Future<void> pressAndShow(String button, String label) async {
      final target = find.text(button);
      if (target.hitTestable().evaluate().isEmpty) {
        await tester.scrollUntilVisible(target, 140,
            scrollable: find.byType(Scrollable).first);
        await tester.pump();
      }
      await tester.runAsync(() async { await tester.tap(target.hitTestable()); });
      for (var attempt = 0; attempt < 100; attempt++) {
        await tester.runAsync(() async { await Future<void>.delayed(const Duration(milliseconds: 10)); });
        await tester.pump(const Duration(milliseconds: 20));
        if (find.text(label).evaluate().isNotEmpty) break;
      }
      expect(find.text(label), findsOneWidget);
    }
    expect(adapter.requests.where((r) => r.path == _routes), isEmpty);
    await pressAndShow('Create private transport route draft', 'Transport route draft code');
    expect(adapter.requests.where((r) => r.path == _routes), isEmpty);
    await pressAndShow('Browse private route catalogue', 'Read private route catalogue');
    await pressAndShow('Read private route catalogue', 'Synthetic route 1');
    await pressAndShow('Synthetic route 1', _scheduledStop);
    expect(find.text(_id(1)), findsNothing);
    expect(adapter.requests.where((r) => r.path == _exact), hasLength(1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text(_scheduledStop), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(_scheduledStop), findsNothing);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

  final archiveManager = SchoolMembership.fromJson(_member([_tripManage]));

  testWidgets('manager deliberately opens the exact archived day from Mobile', (
    tester,
  ) async {
    final adapter = _ManagerArchiveAdapter();
    await open(tester, adapter, choose: false);
    expect(
      adapter.requests.where((r) => r.path == _managerArchivePath),
      isEmpty,
    );
    await tap(tester, _managerArchiveEntry);
    expect(find.text('Synthetic archived route'), findsOneWidget);
    expect(adapter.tripReads, 0);
    await tap(tester, 'Synthetic archived route');
    expect(adapter.tripReads, 0);
    await tester.enterText(find.byType(TextField), _today);
    await tap(tester, 'Read archived trips for this date');
    expect(find.text('Pickup · Recorded as Ended'), findsOneWidget);
    expect(
      find.text(
        'Recorded service date: $_today\nCurrent school timezone: $_zone',
      ),
      findsOneWidget,
    );
    expect(find.text(_id(2)), findsNothing);
    expect(find.text(_id(121)), findsNothing);
    expect(adapter.tripReads, 1);
    expect(
      adapter.requests
          .singleWhere((r) => r.path == _archiveExactDay)
          .queryParameters,
      {'from': _today, 'to': _today, 'limit': 3},
    );
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    expect(
      adapter.requests.where(
        (r) =>
            r.path == _routes ||
            r.path == '$_base/trip-routes' ||
            r.path.contains('/riders'),
      ),
      isEmpty,
    );

    adapter.tripReads = 0;
    adapter.changeZoneAfterRead = true;
    await tap(tester, 'Check the same school date again');
    expect(
      find.text('Archived trip records could not be verified'),
      findsOneWidget,
    );
    expect(find.text('Pickup · Recorded as Ended'), findsNothing);
    expect(
      find.text('No trip records for this exact school date.'),
      findsNothing,
    );
  });

  testWidgets('a late manager archive page cannot survive workspace relock', (
    tester,
  ) async {
    final entered = Completer<void>();
    final release = Completer<void>();
    final adapter = _ManagerArchiveAdapter()
      ..pauseTripResponse = () async {
        entered.complete();
        await release.future;
      };
    await open(tester, adapter, choose: false);
    await tap(tester, _managerArchiveEntry);
    await tap(tester, 'Synthetic archived route');
    await tester.enterText(find.byType(TextField), _today);
    await tap(tester, 'Read archived trips for this date', settle: false);
    for (var i = 0; i < 40 && !entered.isCompleted; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(entered.isCompleted, isTrue);
    final old = adapter.requests.singleWhere((r) => r.path == _archiveExactDay);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(old.cancelToken?.isCancelled, isTrue);
    release.complete();
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Pickup · Recorded as Ended'), findsNothing);
    expect(find.text('Synthetic archived route'), findsNothing);
    expect(adapter.tripReads, 1);
  });

  testWidgets('assigned-only staff never open manager archive discovery', (
    tester,
  ) async {
    final adapter = _ManagerArchiveAdapter()
      ..grants = [_permission, _tripGrant];
    await open(tester, adapter, choose: false);
    expect(find.text(_managerArchiveEntry), findsNothing);
    expect(
      adapter.requests.where((r) => r.path == _managerArchivePath),
      isEmpty,
    );
    expect(adapter.tripReads, 0);
  });

  test('archive cursor is typed, bounded, and keeps empty distinct', () async {
    final adapter = _ManagerArchiveAdapter()
      ..routes = [
        for (var i = 1; i <= 21; i++)
          {'id': _id(i), 'label': 'Synthetic archive $i'},
      ];
    await start(adapter);
    final first = await directory.managerArchivedRoutes(
      archiveManager,
      cancel: CancelToken(),
    );
    expect(first.routes, hasLength(20));
    expect(first.next, isNotNull);
    final second = await directory.managerArchivedRoutes(
      archiveManager,
      after: first.next,
      cancel: CancelToken(),
    );
    expect(second.routes.single.label, 'Synthetic archive 21');
    expect(second.next, isNull);
    expect(
      adapter.requests
          .where((r) => r.path == _managerArchivePath)
          .last
          .queryParameters,
      {'limit': 20, 'after': _id(20)},
    );
    adapter.routes = [];
    final empty = await directory.managerArchivedRoutes(
      archiveManager,
      after: first.next,
      cancel: CancelToken(),
    );
    expect(empty.routes, isEmpty);
    expect(empty.next, isNull);
    final calls = adapter.requests.length;
    await expectLater(
      directory.managerArchivedRoutes(
        SchoolMembership.fromJson(otherMember),
        after: first.next,
        cancel: CancelToken(),
      ),
      forbidden,
    );
    expect(adapter.requests.length, calls);
    expect(adapter.tripReads, 0);
  });

  test(
    'manager archive refuses partial, foreign shape, overflow, and cursor reuse',
    () async {
      final adapter = _ManagerArchiveAdapter()
        ..routes = [
          for (var i = 1; i <= 21; i++)
            {'id': _id(i), 'label': 'Synthetic archive $i'},
        ];
      await start(adapter);
      Future<ManagerArchivedRoutePage> read({
        ManagerArchivedRouteCursor? after,
      }) => directory.managerArchivedRoutes(
        archiveManager,
        after: after,
        cancel: CancelToken(),
      );
      final first = await read();
      adapter.archiveRanged = true;
      await expectLater(read(), invalid);
      adapter.archiveRanged = false;
      adapter.ignoreArchiveBound = true;
      await expectLater(read(), invalid); // 21 rows is not a valid native page.
      adapter.routes = [
        {'id': _id(20), 'label': 'Repeated selected boundary'},
      ];
      await expectLater(read(after: first.next), invalid);
      adapter.routes = [
        {'id': _id(2), 'label': 'Later route'},
        {'id': _id(1), 'label': 'Earlier route'},
      ];
      await expectLater(read(), invalid);
      adapter.routes = [
        {'id': _id(2), 'label': 'Synthetic archive', 'state': 'PUBLISHED'},
      ];
      await expectLater(read(), invalid);
      expect(adapter.tripReads, 0);
    },
  );

  test(
    'manager exact day denies lost scope and refuses partial or foreign date',
    () async {
      final adapter = _ManagerArchiveAdapter();
      await start(adapter);
      final page = await directory.managerArchivedRoutes(
        archiveManager,
        cancel: CancelToken(),
      );
      final route = page.routes.single;
      Future<ManagerArchivedTripDay> read() => directory.managerArchivedTripDay(
        archiveManager,
        route,
        _today,
        cancel: CancelToken(),
      );
      adapter.omitManagerBranch = true;
      await expectLater(read(), forbidden);
      expect(adapter.tripReads, 0);
      adapter.omitManagerBranch = false;
      adapter.ranged = true;
      await expectLater(read(), invalid);
      adapter.ranged = false;
      adapter.records = [
        {..._trip(1, 'PICKUP', 'ENDED'), 'serviceOn': _tomorrow},
      ];
      await expectLater(read(), invalid);
      adapter.records = [_trip(1, 'PICKUP', 'READY')];
      await expectLater(read(), invalid);
      adapter.records = [
        _trip(1, 'PICKUP', 'ENDED'),
        _trip(2, 'PICKUP', 'CANCELLED'),
      ];
      await expectLater(read(), invalid);
      adapter.records = [
        _trip(2, 'PICKUP', 'ENDED'),
        _trip(1, 'DROP_OFF', 'CANCELLED'),
      ];
      await expectLater(read(), invalid);
      adapter.records = [
        _trip(1, 'PICKUP', 'ENDED'),
        _trip(2, 'DROP_OFF', 'CANCELLED'),
        _trip(3, 'DROP_OFF', 'ENDED'),
      ];
      await expectLater(read(), invalid);
      adapter.records = [
        _trip(1, 'PICKUP', 'ENDED'),
        _trip(2, 'DROP_OFF', 'CANCELLED'),
      ];
      expect((await read()).records, [
        (direction: 'PICKUP', state: 'ENDED'),
        (direction: 'DROP_OFF', state: 'CANCELLED'),
      ]);
      adapter.records = [];
      expect((await read()).records, isEmpty);
      adapter.removeRouteAfterRead = true;
      adapter.tripReads = 0;
      await expectLater(read(), forbidden);
      expect(adapter.tripReads, 1);
      adapter.removeRouteAfterRead = false;
      adapter.dropGrantAfterRead = true;
      adapter.tripReads = 0;
      await expectLater(read(), forbidden);
      expect(adapter.tripReads, 1);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  test(
    'strict assignedOnly on all three transport paths, including transient broad server grant',
    () async {
      var transientBroad = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _routes || r.path == _exact) {
          transientBroad = true;
          // This models why client-side membership snapshots alone are not
          // proof: only the strict wire flag keeps the broad branch closed.
          if (r.queryParameters['assignedOnly'] != 'true') {
            return r.path == _routes
                ? (200, [_route(1), _route(2)])
                : (
                    200,
                    _detail(
                      stops: [
                        {..._stop(1), 'label': 'Unscoped stop'},
                      ],
                    ),
                  );
          }
        }
        if (r.path == membershipPath) transientBroad = false;
        return _ordinary(r);
      });
      await start(adapter);
      final selected = (await page()).routes.single;
      expect(selected.label, 'Synthetic route 1');
      final detail = await directory.assignedTransportRouteDetail(
        school,
        selected,
        cancel: CancelToken(),
      );
      expect(detail.timezone, _zone);
      expect(detail.stops.first.label, _scheduledStop);
      expect(detail.stops.first.pickup, '08:20');
      expect(detail.stops.first.dropOff, isNull);
      expect(detail.stops.last.pickup, isNull);
      expect(transientBroad, isFalse); // never seen by membership reproof
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        _caps,
        _routes,
        membershipPath,
        _caps,
        membershipPath,
        _caps,
        _exact,
        membershipPath,
        _caps,
      ]);
      for (final request in adapter.requests.where(
        (r) => r.path.startsWith(_base),
      )) {
        expect(request.method, 'GET');
        expect(request.queryParameters['assignedOnly'], 'true');
        expect(request.data, isNull);
        expect(request.followRedirects, isFalse);
        expect(request.headers['Cache-Control'], 'no-store');
      }
      expect(adapter.requests[2].queryParameters, {
        'assignedOnly': 'true',
        'limit': 24,
      });
    },
  );

  test(
    'no published list or detail before current assigned-only permission and strict capability',
    () async {
      var enabled = false;
      var grants = [_permission];
      var caps = _capability();
      final adapter = DirectoryAdapter((r) {
        if (r.path == membershipPath) return (200, [_member(grants)]);
        if (r.path == _caps) return enabled ? (200, caps) : (403, null);
        return _ordinary(r);
      });
      await start(adapter);
      for (final permissions in [
        <String>[],
        [_read],
        [_manage],
        [_permission, _read],
        [_permission, _manage],
      ]) {
        await expectLater(
          directory.assignedTransportRoutes(
            SchoolMembership.fromJson(_member(permissions)),
            cancel: CancelToken(),
          ),
          forbidden,
        );
      }
      expect(adapter.requests, isEmpty);
      await expectLater(page(), forbidden);
      expect(adapter.requests.map((r) => r.path), [membershipPath, _caps]);
      enabled = true;
      final selection = (await page()).routes.single;
      for (final type in [
        _capability(read: false),
        _capability(manage: true),
      ]) {
        caps = type;
        await expectLater(
          directory.assignedTransportRouteDetail(
            school,
            selection,
            cancel: CancelToken(),
          ),
          forbidden,
        );
      }
      caps = _capability();
      grants = [_permission, _read];
      await expectLater(
        directory.assignedTransportRouteDetail(
          school,
          selection,
          cancel: CancelToken(),
        ),
        forbidden,
      );
      expect(adapter.requests.where((r) => r.path == _exact), isEmpty);
      expect(adapter.requests.where((r) => r.path == _routes), hasLength(1));
    },
  );

  test(
    'cursor and handle cannot cross directory, school or lock epoch',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _routes
            ? (
                200,
                r.queryParameters.containsKey('after')
                    ? [_route(25)]
                    : List.generate(24, (i) => _route(i + 1)),
              )
            : _ordinary(r),
      );
      await start(adapter);
      final first = await page();
      final other = SchoolMembership.fromJson({
        ...otherMember,
        'permissions': [_permission],
      });
      await expectLater(
        directory.assignedTransportRoutes(
          other,
          after: first.next,
          cancel: CancelToken(),
        ),
        forbidden,
      );
      await expectLater(
        directory.assignedTransportRouteDetail(
          other,
          first.routes.first,
          cancel: CancelToken(),
        ),
        forbidden,
      );
      await expectLater(
        SchoolDirectory(dio, session).assignedTransportRouteDetail(
          school,
          first.routes.first,
          cancel: CancelToken(),
        ),
        forbidden,
      );
      final next = await directory.assignedTransportRoutes(
        school,
        after: first.next,
        cancel: CancelToken(),
      );
      expect(next.routes.single.code, 'RUN_25');
      expect(
        adapter.requests.where((r) => r.path == _routes).last.queryParameters,
        {'assignedOnly': 'true', 'limit': 24, 'after': _id(24)},
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      await expectLater(
        directory.assignedTransportRouteDetail(
          school,
          first.routes.first,
          cancel: CancelToken(),
        ),
        forbidden,
      );
      await expectLater(
        directory.assignedTransportRoutes(
          school,
          after: first.next,
          cancel: CancelToken(),
        ),
        forbidden,
      );
      expect(adapter.requests.where((r) => r.path == _routes), hasLength(2));
      expect(adapter.requests.where((r) => r.path == _exact), isEmpty);
    },
  );

  test(
    'strict projection and post-proof rejects malformed, denied, or changed schedule metadata',
    () async {
      Object rows = [_route(1)];
      Object exact = _detail();
      var allowed = true;
      var timezone = _zone;
      var after = false;
      var sawExact = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _routes => (200, rows),
          _caps when sawExact && !allowed => (403, null),
          _caps => (
            200,
            _capability(zone: sawExact && after ? timezone : _zone),
          ),
          _ when r.path == _exact => (() {
            sawExact = true;
            return (200, exact);
          })(),
          _ => _ordinary(r),
        },
      );
      await start(adapter);
      for (final wrong in [
        [_route(1, state: 'DRAFT')],
        [_route(1, state: 'ARCHIVED')],
        [_route(2), _route(1)],
        [_route(1), _route(1)],
        [
          {..._route(1), 'driverName': 'Hidden'},
        ],
        [
          {..._route(1), 'code': 'lower'},
        ],
        List.generate(25, (i) => _route(i + 1)),
      ]) {
        rows = wrong;
        await expectLater(page(), invalid);
      }
      rows = [_route(1)];
      final selected = (await page()).routes.single;
      Future<AssignedTransportRouteDetail> readDetail() =>
          directory.assignedTransportRouteDetail(
            school,
            selected,
            cancel: CancelToken(),
          );
      for (final wrong in [
        _detail(route: _route(2)),
        _detail(route: {..._route(1), 'revision': 4}),
      ]) {
        exact = wrong;
        await expectLater(readDetail(), forbidden);
      }
      for (final wrong in [
        _detail(stops: [_stop(2)]),
        _detail(stops: [_stop(1, id: 4), _stop(2, id: 4)]),
        _detail(stops: [_stop(1, pickup: '24:00')]),
        _detail(stops: [_stop(1, pickup: null, drop: null)]),
        _detail(
          stops: [
            {..._stop(1), 'rider': 'Hidden'},
          ],
        ),
        _detail(stops: List.generate(81, (i) => _stop(i + 1))),
      ]) {
        exact = wrong;
        await expectLater(readDetail(), invalid);
      }
      exact = _detail();
      sawExact = false;
      allowed = false;
      await expectLater(readDetail(), forbidden);
      sawExact = false;
      allowed = true;
      after = true;
      timezone = 'Asia/Kolkata';
      await expectLater(readDetail(), forbidden);
    },
  );

  testWidgets(
    'dedicated read-only staff surface at large text leaves member transport separate',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(_ordinary);
      await open(tester, adapter);
      expect(find.textContaining('not live tracking'), findsOneWidget);
      expect(find.text(_viewTrips), findsNothing);
      expect(adapter.requests.where((r) => r.path == _exact), isEmpty);
      await tap(tester, 'Synthetic route 1');
      expect(find.text('Scheduled school wall time: $_zone'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining(_scheduledStop).hitTestable(),
        90,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Scheduled pickup: 08:20'), findsOneWidget);
      expect(find.textContaining(_id(81)), findsNothing);
      expect(find.text('Edit route'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path.contains('/my-transport')),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'capability denial cannot probe any route and late exact detail cancels on lock',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      var block = true;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _caps && block) return (403, null);
        if (r.path == _exact) return pending.future;
        return _ordinary(r);
      });
      await open(tester, adapter);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(
        adapter.requests.where((r) => r.path == _routes || r.path == _exact),
        isEmpty,
      );
      block = false;
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tap(tester, _entry);
      await tap(tester, 'Synthetic route 1', settle: false);
      for (var i = 0; i < 25 && adapter.requests.last.path != _exact; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final old = adapter.requests.last;
      expect(old.path, _exact);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _detail()));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.textContaining(_scheduledStop), findsNothing);
      expect(adapter.requests.where((r) => r.path == _exact), hasLength(1));
    },
  );

  testWidgets(
    'read exact current trip states with no write or roster request',
    (tester) async {
      final adapter = _AssignedDayAdapter();
      await open(tester, adapter);
      await tap(tester, 'Synthetic route 1');
      expect(find.textContaining(_scheduledStop), findsOneWidget);
      expect(
        adapter.requests.where(
          (r) => r.path == _tripCaps || r.path == _selectedTrips,
        ),
        isEmpty,
      );

      expect(find.text(_viewTrips), findsOneWidget);
      await tap(tester, _viewTrips);
      expect(find.text('Recorded trip states'), findsOneWidget);
      expect(find.text('School day: $_today · $_zone'), findsOneWidget);
      expect(find.text('Ended'), findsOneWidget);
      expect(find.text('Ready'), findsOneWidget);
      expect(find.textContaining(_id(121)), findsNothing);
      expect(find.text('Confirm ending this trip record'), findsNothing);
      expect(find.textContaining(_scheduledStop), findsNothing);
      final list = adapter.requests.singleWhere(
        (r) => r.path == _selectedTrips,
      );
      expect(list.queryParameters, {'from': _today, 'to': _today, 'limit': 3});
      expect(
        adapter.requests
            .skip(adapter.requests.indexOf(list) + 1)
            .map((r) => r.path),
        containsAllInOrder([_exact, _tripCaps]),
      );
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(adapter.requests.any((r) => r.path.contains('/riders')), isFalse);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.textContaining(_scheduledStop), findsOneWidget);
      expect(find.text('Recorded trip states'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path == _selectedTrips),
        hasLength(1),
      );
    },
  );

  testWidgets('no dated action for plan-only or broad-dispatch staff', (
    tester,
  ) async {
    final adapter = _AssignedDayAdapter()
      ..grants = [_permission, _tripGrant, _tripManage];
    await open(tester, adapter);
    await tap(tester, 'Synthetic route 1');
    expect(find.textContaining(_scheduledStop), findsOneWidget);
    expect(find.text(_viewTrips), findsNothing);
    expect(
      adapter.requests.where(
        (r) => r.path == _tripCaps || r.path == _selectedTrips,
      ),
      isEmpty,
    );
  });

  testWidgets('incomplete source plan cannot offer the dated read', (
    tester,
  ) async {
    final adapter = _AssignedDayAdapter()..exactRanged = true;
    await open(tester, adapter);
    await tap(tester, 'Synthetic route 1');
    expect(find.text(_viewTrips), findsNothing);
    expect(find.textContaining(_scheduledStop), findsNothing);
    expect(
      adapter.requests.where(
        (r) => r.path == _tripCaps || r.path == _selectedTrips,
      ),
      isEmpty,
    );
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

  testWidgets('lost exact plan on refresh hides old states without write', (
    tester,
  ) async {
    final adapter = _AssignedDayAdapter();
    await open(tester, adapter);
    await tap(tester, 'Synthetic route 1');
    await tap(tester, _viewTrips);
    expect(find.text('Ended'), findsOneWidget);
    adapter.exactStatus = 404;
    await tap(tester, 'Check today’s records again');
    expect(find.text('Ended'), findsNothing);
    expect(find.text('Ready'), findsNothing);
    expect(find.text('Recorded trip states'), findsNothing);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

  test(
    'rejects partial or shared list and date rollover before delivery',
    () async {
      final adapter = _AssignedDayAdapter();
      await start(adapter);
      final permitted = SchoolMembership.fromJson(
        _member([_permission, _tripGrant]),
      );
      final page = await directory.assignedTransportRoutes(
        permitted,
        cancel: CancelToken(),
      );
      final plan = await directory.assignedTransportRouteDetail(
        permitted,
        page.routes.single,
        cancel: CancelToken(),
      );
      Future<AssignedTransportDay> read() => directory.readAssignedTransportDay(
        permitted,
        plan,
        cancel: CancelToken(),
      );

      adapter.listStatus = 206;
      await expectLater(read(), invalid);
      adapter.listStatus = 200;
      adapter.listingRanged = true;
      await expectLater(read(), invalid);
      adapter.listingRanged = false;
      adapter.listingShared = true;
      await expectLater(read(), invalid);
      adapter.listingShared = false;
      adapter.listResponse = () async {
        adapter.today = _tomorrow;
      };
      await expectLater(read(), forbidden);

      adapter.today = _today;
      adapter.listResponse = null;
      adapter.records = [
        {..._trip(1, 'PICKUP', 'ENDED'), 'serviceOn': _tomorrow},
      ];
      await expectLater(read(), invalid);
      adapter.records = [];
      expect((await read()).records, isEmpty);
      adapter.grants = [_permission];
      final before = adapter.requests
          .where((r) => r.path == _selectedTrips)
          .length;
      await expectLater(read(), forbidden);
      expect(
        adapter.requests.where((r) => r.path == _selectedTrips),
        hasLength(before),
      );
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets('late trip completion after lock does not display old states', (
    tester,
  ) async {
    final entered = Completer<void>();
    final release = Completer<void>();
    final adapter = _AssignedDayAdapter()
      ..listResponse = () async {
        entered.complete();
        await release.future;
      };
    await open(tester, adapter);
    await tap(tester, 'Synthetic route 1');
    await tap(tester, _viewTrips, settle: false);
    for (var i = 0; i < 40 && !entered.isCompleted; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(entered.isCompleted, isTrue);
    final old = adapter.requests.singleWhere((r) => r.path == _selectedTrips);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(old.cancelToken?.isCancelled, isTrue);
    release.complete();
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Recorded trip states'), findsNothing);
    expect(find.text('Ended'), findsNothing);
    expect(
      adapter.requests.where((r) => r.path == _selectedTrips),
      hasLength(1),
    );
  });
}
