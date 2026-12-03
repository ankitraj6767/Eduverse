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
    show AppLifecycleState, Scrollable;

import 'my_children_test.dart'
    show
        activeMember,
        child,
        childrenPath,
        fullPage,
        membershipPath,
        otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/my-transport';
const _capability = '$_root/capabilities';
const _own = '$_root/assignment';
const _student = '/api/v1/schools/$schoolId/my-student';
const _enabled = {'enabled': true};
const _stop = {
  'routeLabel': 'Synthetic route',
  'stopLabel': 'Synthetic stop',
  'pickup': '06:40',
  'dropOff': null,
  'timezone': 'Asia/Kolkata',
};
String _linked(int n) => '$_root/children/${child(n)['studentId']}/assignment';

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [activeMember]),
  _capability => (200, _enabled),
  _student => (200, {'displayName': 'Synthetic student'}),
  childrenPath => (200, [child(1), child(2)]),
  _own => (200, _stop),
  _ when r.path == _linked(1) => (200, _stop),
  _ => (404, null),
};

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
      110,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, DirectoryAdapter adapter) async {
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
    await tapList(tester, 'School transport');
  }

  test(
    'own scope uses GET and recovers exact scheduled clock strings with no query',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _own
            ? (
                200,
                {
                  ..._stop,
                  'pickup': '23:55',
                  'dropOff': '00:20',
                  'timezone': 'Etc/GMT+5',
                },
              )
            : _standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.transportAccess(school);
      final stop = await directory.transportAssignment(school, access);
      expect(stop?.pickup, '23:55');
      expect(stop?.dropOff, '00:20');
      expect(stop?.timezone, 'Etc/GMT+5');
      expect(stop?.verifiedChildName, isNull);
      expect(adapter.requests.map((r) => r.path), [
        _capability,
        _capability,
        _student,
        _own,
      ]);
      expect(
        adapter.requests.every((r) => r.method == 'GET' && !r.followRedirects),
        isTrue,
      );
      expect(adapter.requests.last.headers['Cache-Control'], 'no-store');
      expect(adapter.requests.last.queryParameters, isEmpty);
    },
  );

  test(
    'exact child on a later page is reverified; revoked link never tries assignment',
    () async {
      var revoked = false;
      final endpoint = _linked(51);
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          childrenPath when r.queryParameters['after'] == null => (
            200,
            fullPage(),
          ),
          childrenPath => (200, revoked ? [child(52)] : [child(51)]),
          _ when r.path == endpoint => (200, _stop),
          _ => _standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.transportAccess(school);
      final first = await directory.transportChildren(school, access);
      final second = await directory.transportChildren(
        school,
        access,
        after: first.next,
      );
      final candidate = second.children.single;
      final before = adapter.requests.length;
      final result = await directory.transportAssignment(
        school,
        access,
        child: candidate,
      );
      expect(result?.verifiedChildName, 'Linked child 51');
      final read = adapter.requests.skip(before).toList();
      expect(read.map((r) => r.path), [
        _capability,
        childrenPath,
        endpoint,
        _capability,
        childrenPath,
      ]);
      for (final proof in [read[1], read[4]]) {
        expect(proof.queryParameters['after'], child(50)['studentId']);
      }
      expect(read[2].queryParameters, isEmpty);
      revoked = true;
      await expectLater(
        directory.transportAssignment(school, access, child: candidate),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests.where((r) => r.path == endpoint), hasLength(1));
      expect(adapter.requests.last.path, childrenPath);
      expect(
        adapter.requests.last.queryParameters['after'],
        child(50)['studentId'],
      );
      expect(
        adapter.requests.where((r) => r.path == _student || r.path == _own),
        isEmpty,
      );
    },
  );

  test(
    'disabled gate or removed student link cannot send own or unrelated GET',
    () async {
      var mode = 0;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _capability when mode == 1 => (200, {'enabled': false}),
          _student when mode == 2 => (404, null),
          _ => _standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.transportAccess(school);
      final deny = failure(DirectoryFailureKind.forbidden);
      mode = 1;
      await expectLater(directory.transportAssignment(school, access), deny);
      await expectLater(directory.transportChildren(school, access), deny);
      mode = 2;
      await expectLater(directory.transportAssignment(school, access), deny);
      expect(adapter.requests.map((r) => r.path), [
        _capability,
        _capability,
        _capability,
        _capability,
        _student,
      ]);
    },
  );

  test(
    'foreign school, directory and app lock invalidate scoped handles locally',
    () async {
      final adapter = DirectoryAdapter(_standard);
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.transportAccess(school);
      final candidate = (await directory.transportChildren(
        school,
        access,
      )).children.first;
      final count = adapter.requests.length;
      final deny = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.transportAssignment(
          SchoolMembership.fromJson(otherMember),
          access,
          child: candidate,
        ),
        deny,
      );
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).transportAssignment(school, access, child: candidate),
        deny,
      );
      session.suspendProtectedReads();
      await expectLater(
        directory.transportAssignment(school, access, child: candidate),
        deny,
      );
      expect(adapter.requests.length, count);
    },
  );

  test(
    'invalid clock, missing pickup/dropoff, unsafe label and malformed time zone fail closed',
    () async {
      dio.httpClientAdapter = DirectoryAdapter(_standard);
      await signIn();
      final access = await directory.transportAccess(school);
      for (final wire in [
        {..._stop, 'pickup': '24:00'},
        {..._stop, 'pickup': '06:40:00'},
        {..._stop, 'pickup': '6:40'},
        {..._stop, 'pickup': null},
        {..._stop}..remove('dropOff'),
        {..._stop, 'timezone': '../Asia/Kolkata'},
        {..._stop, 'timezone': 'Asia/Kolkata\n'},
        {..._stop, 'routeLabel': 'Not\u202ea safe label'},
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _own ? (200, wire) : _standard(r),
        );
        await expectLater(
          directory.transportAssignment(school, access),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      dio.httpClientAdapter = DirectoryAdapter(
        (r) => r.path == _own ? (404, null) : _standard(r),
      );
      expect(await directory.transportAssignment(school, access), isNull);
    },
  );

  test('complete stop and child proof are necessary before display', () async {
    var incomplete = '';
    final endpoint = _linked(1);
    final adapter = DirectoryAdapter((request) {
      if (request.path == incomplete) {
        final (_, body) = _standard(request);
        return (206, body);
      }
      if (request.path == endpoint && incomplete == 'absent') {
        return (404, null);
      }
      return _standard(request);
    });
    var range = false;
    dio.httpClientAdapter = adapter;
    dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
          if (range && response.requestOptions.path == endpoint) {
            response.headers.set('Content-Range', 'items 0-0/2');
          }
          handler.next(response);
        },
      ),
    );
    await signIn();
    final access = await directory.transportAccess(school);
    final linked = (await directory.transportChildren(school, access))
        .children
        .first;
    Future<ScheduledTransportStop?> read() =>
        directory.transportAssignment(school, access, child: linked);
    final bad = failure(DirectoryFailureKind.invalidResponse);
    final beforeIncompleteProof = adapter.requests.length;
    for (final path in [_capability, childrenPath]) {
      incomplete = path;
      await expectLater(read(), bad);
    }
    expect(
      adapter.requests.skip(beforeIncompleteProof).map((r) => r.path),
      [_capability, _capability, childrenPath],
    );

    incomplete = endpoint;
    await expectLater(read(), bad);
    incomplete = '';
    range = true;
    await expectLater(read(), bad);
    range = false;
    expect((await read())?.stopLabel, 'Synthetic stop');
    incomplete = 'absent';
    final beforeNotFound = adapter.requests.length;
    expect(await read(), isNull);
    expect(adapter.requests.skip(beforeNotFound).map((r) => r.path), [
      _capability,
      childrenPath,
      endpoint,
      _capability,
      childrenPath,
    ]);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

  testWidgets('optional off gate hides own and guardian path without probing', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) => r.path == _capability ? (200, {'enabled': false}) : _standard(r),
    );
    await open(tester, adapter);
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.text('My assigned stop'), findsNothing);
    expect(find.text('Linked child’s assigned stop'), findsNothing);
    expect(adapter.requests.map((r) => r.path), [membershipPath, _capability]);
  });

  testWidgets(
    'exact child schedule shows school times and no location or other-stop metadata',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 680);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final adapter = DirectoryAdapter(
        (r) => r.path == _linked(1)
            ? (
                200,
                {
                  ..._stop,
                  'studentId': child(1)['studentId'],
                  'liveLocation': 'Secret map',
                  'nearbyStops': ['Another stop'],
                },
              )
            : _standard(r),
      );
      await open(tester, adapter);
      await tapList(tester, 'Linked child’s assigned stop');
      expect(find.text('Choose a linked child'), findsOneWidget);
      expect(
        adapter.requests.where((r) => r.path.endsWith('/assignment')),
        isEmpty,
      );
      await tapList(tester, 'Linked child 1');
      await tester.scrollUntilVisible(
        find.text('Scheduled pickup: 06:40').hitTestable(),
        100,
      );
      expect(find.text('Synthetic stop'), findsOneWidget);
      expect(find.text('Route: Synthetic route'), findsOneWidget);
      expect(find.text('Scheduled drop-off: Not listed'), findsOneWidget);
      expect(find.text('School time zone: Asia/Kolkata'), findsOneWidget);
      expect(find.text(child(1)['studentId']!), findsNothing);
      expect(find.text('Secret map'), findsNothing);
      expect(find.text('Another stop'), findsNothing);
      expect(
        adapter.requests
            .where((r) => r.path.endsWith('/assignment'))
            .map((r) => r.path),
        [_linked(1)],
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'refresh clears a revoked stop; persistent unavailability is truthful and retry is requested',
    (tester) async {
      var mode = 0;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _own when mode == 1 => (404, null),
          _own when mode == 2 => (503, null),
          _ => _standard(r),
        },
      );
      await open(tester, adapter);
      await tapList(tester, 'My assigned stop');
      expect(find.text('Synthetic stop'), findsOneWidget);
      mode = 1;
      await tapList(tester, 'Refresh assigned stop');
      expect(
        find.text('An assigned stop is not currently available.'),
        findsOneWidget,
      );
      expect(find.text('Synthetic stop'), findsNothing);
      mode = 2;
      await tapList(tester, 'Refresh assigned stop');
      expect(
        find.text('Assigned stop schedule could not be loaded'),
        findsOneWidget,
      );
      expect(find.text('Synthetic stop'), findsNothing);
      await tester.pump(const Duration(minutes: 5));
      expect(adapter.requests.where((r) => r.path == _own), hasLength(3));
    },
  );

  for (final status in [200, 404]) {
    testWidgets(
      'linked stop $status stays hidden when the exact child link is removed during refresh',
      (tester) async {
        final pending = Completer<(int, Object?)>();
        var waiting = false;
        var revoked = false;
        final endpoint = _linked(1);
        final adapter = DirectoryAdapter(
          (r) => switch (r.path) {
            childrenPath when revoked => (200, [child(2)]),
            _ when r.path == endpoint && waiting => pending.future,
            _ => _standard(r),
          },
        );
        await open(tester, adapter);
        await tapList(tester, 'Linked child’s assigned stop');
        await tapList(tester, 'Linked child 1');
        expect(find.text('Synthetic stop'), findsOneWidget);
        expect(find.text('Oak Grove · Linked child 1'), findsOneWidget);

        waiting = true;
        final before = adapter.requests.length;
        await tapList(tester, 'Refresh assigned stop', settle: false);
        for (var i = 0; i < 10 && adapter.requests.length < before + 3; i++) {
          await tester.pump(const Duration(milliseconds: 30));
        }
        expect(adapter.requests.skip(before).map((r) => r.path), [
          _capability,
          childrenPath,
          endpoint,
        ]);
        expect(find.text('Synthetic stop'), findsNothing);
        revoked = true;
        pending.complete((status, status == 200 ? _stop : null));
        await tester.pumpAndSettle();
        expect(adapter.requests.skip(before).map((r) => r.path), [
          _capability,
          childrenPath,
          endpoint,
          _capability,
          childrenPath,
        ]);
        expect(find.text('Access no longer available'), findsOneWidget);
        expect(find.text('Synthetic stop'), findsNothing);
        expect(find.text('Oak Grove · Linked child 1'), findsNothing);
        expect(
          find.text('An assigned stop is not currently available.'),
          findsNothing,
        );
        expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      },
    );
  }

  testWidgets(
    'app lock cancels stale stop responses, clears child selection and does not refetch',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _linked(1) ? pending.future : _standard(r),
      );
      await open(tester, adapter);
      await tapList(tester, 'Linked child’s assigned stop');
      await tapList(tester, 'Linked child 1', settle: false);
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final lateRequest = adapter.requests.last;
      expect(lateRequest.path, _linked(1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(lateRequest.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _stop));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Synthetic stop'), findsNothing);
      expect(find.text('Linked child 1'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path.endsWith('/assignment')),
        hasLength(1),
      );
    },
  );
}
