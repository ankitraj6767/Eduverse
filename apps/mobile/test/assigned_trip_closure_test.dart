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
import 'package:material_ui/material_ui.dart' show Scrollable;

import 'workspace_directory_test.dart' show allowedSchool, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _schoolRoot = '/api/v1/schools/$schoolId/transport';
const _route = '10000000-0000-4000-8000-000000000002';
const _trip = '10000000-0000-4000-8000-000000000003';
const _other = '10000000-0000-4000-8000-000000000004';
const _tripRoutes = '$_schoolRoot/assigned-trip-routes';
const _capabilities = '$_schoolRoot/assigned-trip-capabilities';
const _trips = '$_schoolRoot/assigned-routes/$_route/trips';
const _exact = '$_trips/$_trip';
const _mutation = '$_exact/end';
const _date = '2026-11-26';
const _entry = 'End an assigned trip record';

class _AssignedTripAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  bool assigned = true;
  bool broad = false;
  bool capabilityBroad = false;
  bool oldServer = false;
  bool routeDenied = false;
  bool listTrips = true;
  bool ranged = false;
  bool withoutNoStore = false;
  bool foreign = false;
  bool duplicate = false;
  bool loseReply = false;
  bool ended = false;
  int revision = 1;
  String schoolDay = _date;
  Completer<void>? entered;
  Completer<void>? finish;

  Iterable<RequestOptions> get writes =>
      requests.where((request) => request.method == 'PUT');

  Map<String, Object?> get row => {
    'id': foreign ? _other : _trip,
    'serviceOn': _date,
    'direction': 'DROP_OFF',
    'state': ended ? 'ENDED' : 'STARTED',
    'revision': revision,
  };

  ResponseBody _reply(
    Object? data, {
    int status = 200,
    bool partial = false,
    bool private = true,
    String? raw,
  }) => ResponseBody.fromString(
    raw ?? jsonEncode(data),
    status,
    headers: {
      'content-type': ['application/json'],
      'cache-control': [private ? 'no-store' : 'public'],
      if (partial) 'content-range': ['bytes 0-1/150'],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancelFuture,
  ) async {
    requests.add(request);
    switch (request.path) {
      case '/api/v1/me/schools':
        return _reply([
          {
            ...allowedSchool,
            'permissions': [
              if (assigned) 'transport.trips.assigned',
              if (broad) 'transport.trips.manage',
            ],
          },
        ]);
      case _capabilities:
        if (oldServer) return _reply(null, status: 404);
        return _reply({
          'canRead': true,
          'canPlan': capabilityBroad,
          'schoolToday': schoolDay,
          'timezone': 'Asia/Kolkata',
        });
      case _tripRoutes:
        return _reply([
          {
            'id': _route,
            'code': 'R02',
            'label': 'Synthetic hill route',
            'state': 'PUBLISHED',
          },
        ]);
      case _trips:
        if (routeDenied) return _reply(null, status: 404);
        return _reply(listTrips ? [row] : []);
      case _exact:
        if (routeDenied) return _reply(null, status: 404);
        if (duplicate) {
          return _reply(
            null,
            raw: '{"r\\u0065vision":1,${jsonEncode(row).substring(1)}',
          );
        }
        return _reply(row, partial: ranged, private: !withoutNoStore);
      case _mutation:
        if (request.method != 'PUT') throw StateError('Expected one PUT.');
        ended = true;
        revision++;
        entered?.complete();
        await finish?.future;
        if (loseReply) {
          throw DioException.connectionError(
            requestOptions: request,
            reason: 'Simulated response lost after recorded change',
          );
        }
        return _reply(row);
      default:
        throw StateError('Unexpected path: ${request.path}');
    }
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late WorkspaceSession session;
  late _AssignedTripAdapter adapter;
  late Dio dio;
  late SchoolDirectory directory;
  late SchoolMembership school;

  setUp(() async {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    await session.restore();
    await session.signIn();
    adapter = _AssignedTripAdapter();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = adapter;
    directory = SchoolDirectory(dio, session);
    school = (await directory.memberships()).single;
  });

  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<AssignedTripClosureRoute> route() async =>
      (await directory.assignedTripClosureRoutes(
        school,
        cancel: CancelToken(),
      )).routes.single;

  Future<AssignedTripClosureChoice> choice() async =>
      (await directory.startedAssignedTrips(
        school,
        await route(),
        cancel: CancelToken(),
      )).single;

  Future<AssignedTripClosureReview> review() async => directory
      .reviewAssignedTripClosure(school, await choice(), cancel: CancelToken());

  const forbidden = TypeMatcher<DirectoryFailure>();

  test(
    'same-day explicit route, exact review and one private end with readback',
    () async {
      final selected = await review();
      expect(selected.choice.schoolDay, _date);
      expect(selected.choice.direction, RecordedTransportDirection.dropOff);
      expect(
        adapter.requests
            .firstWhere((row) => row.path == _trips)
            .queryParameters,
        {'from': _date, 'to': _date, 'limit': 3},
      );
      expect(adapter.writes, isEmpty);
      expect(
        await directory.endReviewedAssignedTrip(
          school,
          selected,
          cancel: CancelToken(),
        ),
        AssignedTripClosureStatus.endRecorded,
      );
      final write = adapter.writes.single;
      expect(write.path, _mutation);
      expect(write.data, {'expectedRevision': 1});
      expect(write.followRedirects, isFalse);
      expect(write.headers['Authorization'], 'Bearer access-initial');
      expect(write.headers['Cache-Control'], 'no-store');
      expect(adapter.requests.last.path, _capabilities);
      expect(
        adapter.requests.map((r) => r.path).any((p) => p.contains('/riders')),
        false,
      );
    },
  );

  test(
    'broad access or missing exact route proof does not reach a mutation',
    () async {
      adapter.broad = true;
      await expectLater(route(), throwsA(forbidden));
      expect(adapter.requests.any((r) => r.path == _tripRoutes), false);
      adapter.broad = false;
      adapter.capabilityBroad = true;
      await expectLater(route(), throwsA(forbidden));
      expect(adapter.requests.any((r) => r.path == _tripRoutes), false);
      adapter.capabilityBroad = false;
      final selected = await route();
      adapter.routeDenied = true;
      await expectLater(
        directory.startedAssignedTrips(school, selected, cancel: CancelToken()),
        throwsA(forbidden),
      );
      expect(adapter.writes, isEmpty);
    },
  );

  test('wrong, ranged, cached or duplicate exact bodies and stale revision are denied', () async {
    final selected = await choice();
    Future<AssignedTripClosureReview> load() => directory
        .reviewAssignedTripClosure(school, selected, cancel: CancelToken());
    adapter.foreign = true;
    await expectLater(load(), throwsA(forbidden));
    adapter.foreign = false;
    adapter.ranged = true;
    await expectLater(load(), throwsA(forbidden));
    adapter.ranged = false;
    adapter.withoutNoStore = true;
    await expectLater(load(), throwsA(forbidden));
    adapter.withoutNoStore = false;
    adapter.duplicate = true;
    await expectLater(load(), throwsA(forbidden));
    adapter.duplicate = false;
    final confirmed = await load();
    adapter.revision++;
    await expectLater(
      directory.endReviewedAssignedTrip(
        school,
        confirmed,
        cancel: CancelToken(),
      ),
      throwsA(forbidden),
    );
    expect(adapter.writes, isEmpty);
  });

  test('older server fails closed without probing generic dispatch', () async {
    adapter.oldServer = true;
    await expectLater(route(), throwsA(forbidden));
    expect(adapter.requests.last.path, _capabilities);
    expect(adapter.requests.any((r) => r.path.endsWith('/trip-routes')), false);
    expect(adapter.writes, isEmpty);
  });

  test('day rolls over before sending; no write on earlier evidence', () async {
    final selected = await review();
    adapter.schoolDay = '2026-11-27';
    await expectLater(
      directory.endReviewedAssignedTrip(
        school,
        selected,
        cancel: CancelToken(),
      ),
      throwsA(forbidden),
    );
    expect(adapter.writes, isEmpty);
  });

  test(
    'revoking access while response is pending suppresses confirmation',
    () async {
      final selected = await review();
      adapter.entered = Completer<void>();
      adapter.finish = Completer<void>();
      final uploading = directory.endReviewedAssignedTrip(
        school,
        selected,
        cancel: CancelToken(),
      );
      await adapter.entered!.future;
      adapter.assigned = false;
      adapter.finish!.complete();
      expect(await uploading, AssignedTripClosureStatus.unconfirmed);
      await expectLater(
        directory.checkAttemptedAssignedTripClosure(
          school,
          selected.choice,
          cancel: CancelToken(),
        ),
        throwsA(forbidden),
      );
      expect(adapter.writes, hasLength(1));
    },
  );

  test('unknown outcome permits a same-record GET but never resends', () async {
    final selected = await review();
    expect(
      directory.wasAssignedTripClosureAttempted(school, selected.choice),
      false,
    );
    adapter.loseReply = true;
    expect(
      await directory.endReviewedAssignedTrip(
        school,
        selected,
        cancel: CancelToken(),
      ),
      AssignedTripClosureStatus.unconfirmed,
    );
    expect(
      await directory.endReviewedAssignedTrip(
        school,
        selected,
        cancel: CancelToken(),
      ),
      AssignedTripClosureStatus.unconfirmed,
    );
    final second = await directory.checkAttemptedAssignedTripClosure(
      school,
      selected.choice,
      cancel: CancelToken(),
    );
    expect(second, AssignedTripClosureStatus.endRecorded);
    expect(adapter.writes, hasLength(1));
  });

  testWidgets(
    'an empty assigned route can refresh when its first trip starts',
    (tester) async {
      adapter.listTrips = false;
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

      Future<void> tap(String text) async {
        final target = find.text(text);
        await tester.scrollUntilVisible(
          target,
          120,
          maxScrolls: 100,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(_entry);
      await tap('Check today’s assigned trips');
      await tap('Synthetic hill route');
      expect(
        find.text('No started trips are listed for this route today.'),
        findsOneWidget,
      );
      expect(
        adapter.requests.where((request) => request.path == _trips),
        hasLength(1),
      );

      adapter.listTrips = true;
      final beforeRefresh = adapter.requests.length;
      expect(find.text('Refresh started trips'), findsOneWidget);
      await tap('Refresh started trips');

      expect(find.text('Started trips'), findsOneWidget);
      expect(find.text('Synthetic hill route'), findsOneWidget);
      expect(find.text('Drop-off'), findsOneWidget);
      expect(
        find.text('No started trips are listed for this route today.'),
        findsNothing,
      );
      expect(
        adapter.requests
            .skip(beforeRefresh)
            .map((request) => (request.method, request.path)),
        [
          ('GET', '/api/v1/me/schools'),
          ('GET', _capabilities),
          ('GET', _trips),
          ('GET', '/api/v1/me/schools'),
          ('GET', _capabilities),
        ],
      );
      final list = adapter.requests.lastWhere((item) => item.path == _trips);
      expect(list.queryParameters, {'from': _date, 'to': _date, 'limit': 3});
      expect(adapter.writes, isEmpty);
      expect(find.text('Confirm ending this trip record'), findsNothing);
    },
  );

  testWidgets(
    'normal workspace entry requires explicit review and one confirm',
    (tester) async {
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
      Future<void> tap(String text) async {
        final target = find.text(text);
        await tester.scrollUntilVisible(
          target,
          120,
          maxScrolls: 100,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(_entry);
      expect(adapter.requests.any((r) => r.path == _tripRoutes), false);
      await tap('Check today’s assigned trips');
      await tap('Synthetic hill route');
      await tap('Drop-off');
      expect(find.text('Confirm ending this trip record'), findsNothing);
      await tap('Review this exact trip');
      expect(adapter.writes, isEmpty);
      adapter.loseReply = true;
      await tap('Confirm ending this trip record');
      expect(find.text('Confirm ending this trip record'), findsNothing);
      await tap('Check this exact trip without resending');
      expect(
        find.text(
          'The exact trip record is ended. This does not verify who ended it.',
        ),
        findsOneWidget,
      );
      expect(adapter.writes, hasLength(1));
      expect(adapter.requests.any((r) => r.path.contains('/riders')), false);
    },
  );
}
