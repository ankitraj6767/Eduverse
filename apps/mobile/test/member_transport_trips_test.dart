import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable, TextField;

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
const _cap = '$_root/capabilities';
const _windowPath = '$_root/trip-window';
const _ownTrips = '$_root/trips';
const _student = '/api/v1/schools/$schoolId/my-student';
const _day = '2028-02-29';
const _zone = 'Asia/Kolkata';
const _window = {
  'schoolToday': '2028-03-01',
  'earliestDay': '2028-01-30',
  'timezone': _zone,
};
const _trip = {
  'serviceOn': _day,
  'routeLabel': 'Earlier synthetic route',
  'stopLabel': 'Earlier synthetic stop',
  'direction': 'PICKUP',
  'state': 'ENDED',
  'attendance': 'BOARDED',
  'scheduledTime': '07:20',
  'timezone': _zone,
};

String _childTrips(int n) => '$_root/children/${child(n)['studentId']}/trips';

(int, Object?) standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [activeMember]),
  _cap => (200, {'enabled': true}),
  _windowPath => (200, _window),
  _student => (200, {'displayName': 'Synthetic Student'}),
  childrenPath => (200, [child(1), child(2)]),
  _ownTrips => (200, [_trip]),
  _ when r.path == _childTrips(1) => (200, [_trip]),
  _ => (404, null), // No current assignment. Prior service still exists.
};

class _TripAudienceEnvelopeAdapter extends DirectoryAdapter {
  _TripAudienceEnvelopeAdapter(super.reply, this.ranged);

  final bool Function(RequestOptions) ranged;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    final reply = await super.fetch(options, data, cancel);
    if (ranged(options)) reply.headers['content-range'] = ['bytes 0-63/90'];
    return reply;
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(activeMember);
  final chosen = DateTime.utc(2028, 2, 29);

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

  Future<void> open(
    WidgetTester tester,
    DirectoryAdapter adapter, {
    bool linked = false,
    bool linkedStop = false,
  }) async {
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
    await tapList(
      tester,
      linkedStop
          ? 'Linked child’s assigned stop'
          : linked
          ? 'Linked child’s recorded trips'
          : 'My recorded trips',
    );
  }

  Future<void> fill(WidgetTester tester, String date) async {
    await tester.enterText(find.byType(TextField), date);
    await tester.pump();
  }

  test(
    'window uses school-local calendar and only explicit exact day reads prior route without assignment',
    () async {
      final adapter = DirectoryAdapter(standard);
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.transportAccess(school);
      final window = await directory.transportTripWindow(school, access);
      expect(window.schoolToday, DateTime.utc(2028, 3, 1));
      expect(window.earliestDay, DateTime.utc(2028, 1, 30));
      expect(window.timezone, _zone);
      expect(window.parseServiceDay('2028-01-29'), isNull);
      expect(window.parseServiceDay('2028-01-30'), window.earliestDay);
      expect(window.parseServiceDay('2028-03-02'), isNull);
      expect(window.parseServiceDay('2028-2-29'), isNull);
      expect(window.parseServiceDay('2028-02-30'), isNull);
      expect(
        await directory
            .memberTransportTrips(school, access, window, chosen)
            .then((r) => r.trips.single.routeLabel),
        'Earlier synthetic route',
      );
      expect(adapter.requests.map((r) => r.path), [
        _cap,
        _windowPath,
        _cap,
        _student,
        _ownTrips,
        _cap,
        _student,
      ]);
      expect(
        adapter.requests.every((r) => r.method == 'GET' && !r.followRedirects),
        isTrue,
      );
      final dated = adapter.requests.singleWhere((r) => r.path == _ownTrips);
      expect(dated.headers['Cache-Control'], 'no-store');
      expect(dated.queryParameters, {'day': _day});
    },
  );

  test(
    'exact second-page guardian child is freshly reverified, with no unrelated requests',
    () async {
      var revoked = false;
      final route = _childTrips(51);
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          childrenPath when r.queryParameters['after'] == null => (
            200,
            fullPage(),
          ),
          childrenPath => (200, revoked ? [child(52)] : [child(51)]),
          _ when r.path == route => (200, [_trip]),
          _ => standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.transportAccess(school);
      final window = await directory.transportTripWindow(school, access);
      final first = await directory.transportChildren(school, access);
      final target = (await directory.transportChildren(
        school,
        access,
        after: first.next,
      )).children.single;
      final result = await directory.memberTransportTrips(
        school,
        access,
        window,
        chosen,
        child: target,
      );
      expect(result.verifiedChildName, 'Linked child 51');
      expect(result.trips.single.attendance, RecordedRiderStatus.boarded);
      revoked = true;
      await expectLater(
        directory.memberTransportTrips(
          school,
          access,
          window,
          chosen,
          child: target,
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests.where((r) => r.path == route), hasLength(1));
      expect(adapter.requests.last.path, childrenPath);
      expect(
        adapter.requests.last.queryParameters['after'],
        child(50)['studentId'],
      );
      expect(
        adapter.requests.where(
          (r) => r.path == _student || r.path == _ownTrips,
        ),
        isEmpty,
      );
    },
  );

  test(
    'foreign school/directory/epoch and impossible dates send no probe',
    () async {
      final adapter = DirectoryAdapter(standard);
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.transportAccess(school);
      final window = await directory.transportTripWindow(school, access);
      final count = adapter.requests.length;
      final deny = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.memberTransportTrips(
          SchoolMembership.fromJson(otherMember),
          access,
          window,
          chosen,
        ),
        deny,
      );
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).memberTransportTrips(school, access, window, chosen),
        deny,
      );
      await expectLater(
        directory.memberTransportTrips(
          school,
          access,
          window,
          chosen.add(const Duration(hours: 1)),
        ),
        failure(DirectoryFailureKind.invalidDate),
      );
      await expectLater(
        directory.memberTransportTrips(
          school,
          access,
          window,
          DateTime.utc(2028, 3, 2),
        ),
        failure(DirectoryFailureKind.invalidDate),
      );
      session.suspendProtectedReads();
      await expectLater(
        directory.memberTransportTrips(school, access, window, chosen),
        deny,
      );
      expect(adapter.requests.length, count);
    },
  );

  test(
    'invalid clock/date/zone/state/rider pairing and unbounded payload fail closed',
    () async {
      dio.httpClientAdapter = DirectoryAdapter(standard);
      await signIn();
      final access = await directory.transportAccess(school);
      final window = await directory.transportTripWindow(school, access);
      for (final wire in [
        [
          {..._trip, 'serviceOn': '2028-02-28'},
        ],
        [
          {..._trip, 'timezone': 'UTC'},
        ],
        [
          {..._trip, 'scheduledTime': '7:20'},
        ],
        [
          {..._trip, 'state': 'READY'},
        ],
        [
          {..._trip, 'direction': 'DROP_OFF'},
        ],
        [
          {..._trip, 'attendance': 'DROPPED_OFF'},
        ],
        [
          {..._trip, 'routeLabel': 'invalid\u0000'},
        ],
        List.filled(101, _trip),
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _ownTrips ? (200, wire) : standard(r),
        );
        await expectLater(
          directory.memberTransportTrips(school, access, window, chosen),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      for (final body in [
        {..._window, 'earliestDay': '2028-01-29'},
        {..._window, 'schoolToday': '2028-01-28'},
        {..._window, 'timezone': 'UTC+05:30'},
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _windowPath ? (200, body) : standard(r),
        );
        await expectLater(
          directory.transportTripWindow(school, access),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
    },
  );

  test(
    'disabled module or lost own link prevents trips; server rejects former date without fallback',
    () async {
      var mode = 0;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _cap when mode == 1 => (403, null),
          _student when mode == 2 => (404, null),
          _ownTrips when mode == 3 => (400, null),
          _ => standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.transportAccess(school);
      final window = await directory.transportTripWindow(school, access);
      final deny = failure(DirectoryFailureKind.forbidden);
      mode = 1;
      await expectLater(
        directory.memberTransportTrips(school, access, window, chosen),
        deny,
      );
      mode = 2;
      await expectLater(
        directory.memberTransportTrips(school, access, window, chosen),
        deny,
      );
      expect(adapter.requests.where((r) => r.path == _ownTrips), isEmpty);
      mode = 3;
      await expectLater(
        directory.memberTransportTrips(school, access, window, chosen),
        failure(DirectoryFailureKind.invalidDate),
      );
      expect(adapter.requests.where((r) => r.path == _ownTrips), hasLength(1));
    },
  );

  test(
    'linked school-today rejects incomplete pages and child revoked after response',
    () async {
      var status = 200;
      var windowStatus = 200;
      Object? wire = <Object?>[];
      var revoked = false;
      var revokeOnExactRead = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _windowPath) return (windowStatus, _window);
        if (r.path == childrenPath && revoked) return (200, [child(2)]);
        if (r.path == _childTrips(1)) {
          if (revokeOnExactRead) revoked = true;
          return (status, wire);
        }
        return standard(r);
      });
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.transportAccess(school);
      final selected = (await directory.transportChildren(school, access))
          .children
          .first;
      Future<LinkedChildSchoolTodayTrips> read() =>
          directory.linkedChildRecordedTripsToday(
            school,
            access,
            selected,
            cancel: CancelToken(),
          );

      final invalid = failure(DirectoryFailureKind.invalidResponse);
      windowStatus = 206;
      await expectLater(read(), invalid);
      expect(adapter.requests.where((r) => r.path == _childTrips(1)), isEmpty);
      windowStatus = 200;
      status = 206;
      await expectLater(read(), invalid);
      status = 200;
      wire = null;
      await expectLater(read(), invalid);
      wire = <Object?>[];
      final verified = await read();
      expect(verified.window.schoolToday, DateTime.utc(2028, 3, 1));
      expect(verified.data.verifiedChildName, 'Linked child 1');
      expect(verified.data.trips, isEmpty);
      revokeOnExactRead = true;
      await expectLater(read(), failure(DirectoryFailureKind.forbidden));
      expect(adapter.requests.last.path, childrenPath);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  for (final proofPath in [_cap, childrenPath]) {
    for (final afterTrip in [false, true]) {
      test(
        'linked school-today rejects partial $proofPath proof (final: $afterTrip)',
        () async {
          var inject = false;
          var exactTripSeen = false;
          bool corrupts(RequestOptions request) =>
              inject && request.path == proofPath && exactTripSeen == afterTrip;
          final target = _childTrips(1);
          final adapter = _TripAudienceEnvelopeAdapter((request) {
            if (request.path == target) {
              exactTripSeen = true;
              return (
                200,
                [
                  {
                    ..._trip,
                    'serviceOn': '2028-03-01',
                    'routeLabel': 'Synthetic current route',
                    'attendance': 'UNMARKED',
                  },
                ],
              );
            }
            final (status, body) = standard(request);
            return (corrupts(request) && !afterTrip ? 206 : status, body);
          }, (request) => corrupts(request) && afterTrip);
          dio.httpClientAdapter = adapter;
          await signIn();
          final access = await directory.transportAccess(school);
          final selected = (await directory.transportChildren(school, access))
              .children
              .first;
          Future<LinkedChildSchoolTodayTrips> read() =>
              directory.linkedChildRecordedTripsToday(
                school,
                access,
                selected,
                cancel: CancelToken(),
              );

          final beforeDenial = adapter.requests.length;
          inject = true;
          await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
          expect(adapter.requests.skip(beforeDenial).map((r) => r.path), [
            _windowPath,
            _cap,
            if (proofPath == childrenPath || afterTrip) childrenPath,
            if (afterTrip) ...[
              target,
              _cap,
              if (proofPath == childrenPath) childrenPath,
            ],
          ]);
          expect(exactTripSeen, afterTrip);

          // A separate deliberate request can recover, with the same child.
          final beforeRetry = adapter.requests.length;
          inject = false;
          exactTripSeen = false;
          final result = await read();
          expect(result.window.schoolToday, DateTime.utc(2028, 3, 1));
          expect(result.data.verifiedChildName, 'Linked child 1');
          expect(result.data.trips.single.routeLabel, 'Synthetic current route');
          final retried = adapter.requests.skip(beforeRetry).toList();
          expect(retried.map((r) => r.path), [
            _windowPath,
            _cap,
            childrenPath,
            target,
            _cap,
            childrenPath,
          ]);
          expect(retried[3].queryParameters, {'day': '2028-03-01'});
          final pointReads = adapter.requests
              .where((request) => request.path.endsWith('/trips'))
              .map((request) => request.path);
          expect(pointReads, [if (afterTrip) target, target]);
          expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
        },
      );
    }
  }

  test(
    'manual own date requires complete rows and fresh learner proof',
    () async {
      dio.httpClientAdapter = DirectoryAdapter(standard);
      await signIn();
      final access = await directory.transportAccess(school);
      final window = await directory.transportTripWindow(school, access);
      const steps = [_cap, _student, _ownTrips, _cap, _student];

      for (final index in [2, 4]) {
        for (final ranged in [false, true]) {
          var count = 0;
          final adapter = _TripAudienceEnvelopeAdapter((r) {
            final position = count++;
            final reply = r.path == _ownTrips ? (200, <Object?>[]) : standard(r);
            return position == index && !ranged ? (206, reply.$2) : reply;
          }, (_) => ranged && count == index + 1);
          dio.httpClientAdapter = adapter;
          await expectLater(
            directory.memberTransportTrips(school, access, window, chosen),
            failure(DirectoryFailureKind.invalidResponse),
          );
          expect(adapter.requests.map((r) => r.path), steps.take(index + 1));
          expect(adapter.requests[2].queryParameters, {'day': _day});
        }
      }

      final clean = DirectoryAdapter(
        (r) => r.path == _ownTrips ? (200, <Object?>[]) : standard(r),
      );
      dio.httpClientAdapter = clean;
      final result = await directory.memberTransportTrips(
        school,
        access,
        window,
        chosen,
      );
      expect(result.trips, isEmpty);
      expect(result.verifiedChildName, isNull);
      expect(clean.requests.map((r) => r.path), steps);
      expect(clean.requests[2].queryParameters, {'day': _day});
    },
  );

  test(
    'own today rejects incomplete window, own proof, or rows at the exact step',
    () async {
      dio.httpClientAdapter = DirectoryAdapter(standard);
      await signIn();
      final access = await directory.transportAccess(school);
      const paths = [_windowPath, _cap, _student, _ownTrips, _cap, _student];
      (int, Object?) exactReply(RequestOptions request) =>
          request.path == _ownTrips
          ? (200, [{..._trip, 'serviceOn': _window['schoolToday']}])
          : standard(request);

      for (final (index, path) in paths.indexed) {
        for (final ranged in [false, true]) {
          var count = 0;
          final adapter = _TripAudienceEnvelopeAdapter((request) {
            final position = count++;
            final reply = exactReply(request);
            return position == index && !ranged ? (206, reply.$2) : reply;
          }, (_) => ranged && count == index + 1);
          dio.httpClientAdapter = adapter;
          await expectLater(
            directory.ownRecordedTripsToday(school, access, cancel: CancelToken()),
            failure(DirectoryFailureKind.invalidResponse),
          );
          expect(adapter.requests.map((r) => r.path), paths.take(index + 1));
          expect(adapter.requests.last.path, path);
          expect(
            adapter.requests.every((r) => r.method == 'GET' && r.data == null),
            isTrue,
          );
        }
      }

      final clean = DirectoryAdapter(exactReply);
      dio.httpClientAdapter = clean;
      final result = await directory.ownRecordedTripsToday(
        school,
        access,
        cancel: CancelToken(),
      );
      expect(result.window.schoolToday, DateTime.utc(2028, 3, 1));
      expect(result.data.verifiedChildName, isNull);
      expect(result.data.trips.single.routeLabel, _trip['routeLabel']);
      expect(clean.requests.map((r) => r.path), paths);
      expect(clean.requests[3].queryParameters, {'day': _window['schoolToday']});
    },
  );

  testWidgets(
    'learner explicitly checks fresh school today and keeps the typed older day',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 850));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var today = '2028-03-01';
      var earliest = '2028-01-30';
      final adapter = DirectoryAdapter((r) {
        if (r.path == _windowPath) {
          return (
            200,
            {..._window, 'schoolToday': today, 'earliestDay': earliest},
          );
        }
        if (r.path == _ownTrips && r.queryParameters['day'] == '2028-03-02') {
          return (
            200,
            [
              {
                ..._trip,
                'serviceOn': '2028-03-02',
                'routeLabel': 'Synthetic own school-today route',
                'attendance': 'UNMARKED',
              },
            ],
          );
        }
        if (r.path == _ownTrips && r.queryParameters['day'] == '2028-03-03') {
          return (200, <Object>[]);
        }
        return standard(r);
      });
      void expectTodayRead(int start, String day) {
        final reads = adapter.requests.skip(start).toList();
        expect(reads.map((r) => r.path), [
          _windowPath,
          _cap,
          _student,
          _ownTrips,
          _cap,
          _student,
        ]);
        expect(reads[3].queryParameters, {'day': day});
      }

      await open(tester, adapter);
      await fill(tester, _day);
      expect(adapter.requests.where((r) => r.path == _ownTrips), isEmpty);
      today = '2028-03-02';
      earliest = '2028-01-31';
      final beforeToday = adapter.requests.length;
      await tapList(tester, 'Check today’s recorded trips');
      expectTodayRead(beforeToday, today);
      expect(find.textContaining('March 2, 2028'), findsOneWidget);
      expect(
        find.text('Pickup · Synthetic own school-today route'),
        findsOneWidget,
      );
      expect(find.text('Recorded attendance: Not marked'), findsOneWidget);
      expect(find.textContaining('not live updates'), findsOneWidget);

      today = '2028-03-03';
      earliest = '2028-02-01';
      final beforeRefresh = adapter.requests.length;
      await tapList(tester, 'Refresh today’s recorded trips');
      expectTodayRead(beforeRefresh, today);
      expect(find.textContaining('March 3, 2028'), findsOneWidget);
      expect(
        find.text('No recorded trips are available for this school date.'),
        findsOneWidget,
      );
      expect(
        find.text('Pickup · Synthetic own school-today route'),
        findsNothing,
      );

      await tapList(tester, 'Change service date');
      expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, _day);
      final beforeManual = adapter.requests.length;
      await tapList(tester, 'Show recorded trips');
      final manualReads = adapter.requests.skip(beforeManual).toList();
      expect(manualReads.map((r) => r.path), [
        _cap,
        _student,
        _ownTrips,
        _cap,
        _student,
      ]);
      expect(manualReads[2].queryParameters, {'day': _day});
      expect(find.text('Pickup · Earlier synthetic route'), findsOneWidget);
      expect(find.text('Recorded attendance: Boarded'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == childrenPath), isEmpty);
      expect(
        adapter.requests.every(
          (r) =>
              r.method == 'GET' &&
              r.data == null &&
              !r.path.startsWith('$_root/children/'),
        ),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'manual own trip date withholds received rows if the own link is removed',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      addTearDown(() {
        if (!pending.isCompleted) pending.complete((404, null));
      });
      var linked = true;
      final adapter = DirectoryAdapter((r) {
        if (!linked && r.path == _student) return (404, null);
        if (r.path == _ownTrips) return pending.future;
        return standard(r);
      });
      await open(tester, adapter);
      await fill(tester, _day);

      final before = adapter.requests.length;
      await tapList(tester, 'Show recorded trips', settle: false);
      for (var i = 0; i < 10 && adapter.requests.length < before + 3; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _cap,
        _student,
        _ownTrips,
      ]);

      linked = false;
      pending.complete((200, [_trip]));
      await tester.pumpAndSettle();
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _cap,
        _student,
        _ownTrips,
        _cap,
        _student,
      ]);
      expect(adapter.requests[before + 2].queryParameters, {'day': _day});
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Pickup · Earlier synthetic route'), findsNothing);
      expect(find.textContaining('No trips were recorded'), findsNothing);
      expect(adapter.requests.where((r) => r.path == childrenPath), isEmpty);
    },
  );

  for (final timedOut in [true, false]) {
    testWidgets(
      timedOut
          ? 'manual own trip final-proof timeout needs an explicit same-date retry'
          : 'manual own trip final-proof 401 requires sign-in without history replay',
      (tester) async {
        var historyReads = 0;
        var failFinalProof = true;
        final adapter = DirectoryAdapter((r) {
          if (r.path == _ownTrips) {
            historyReads++;
            return (
              200,
              [
                {
                  ..._trip,
                  'routeLabel': failFinalProof
                      ? 'Unconfirmed synthetic route'
                      : 'Fresh synthetic route',
                },
              ],
            );
          }
          if (r.path == _student && historyReads > 0 && failFinalProof) {
            if (timedOut) {
              throw DioException(
                requestOptions: r,
                type: DioExceptionType.receiveTimeout,
              );
            }
            return (401, null);
          }
          return standard(r);
        });
        await open(tester, adapter);
        await fill(tester, _day);

        final before = adapter.requests.length;
        await tapList(tester, 'Show recorded trips');
        final first = adapter.requests.skip(before).toList();
        expect(first.map((r) => r.path), [
          _cap,
          _student,
          _ownTrips,
          _cap,
          _student,
          if (!timedOut) _student,
        ]);
        expect(first[2].queryParameters, {'day': _day});
        expect(historyReads, 1);
        expect(find.textContaining('Unconfirmed synthetic route'), findsNothing);
        expect(find.textContaining('No trips were recorded'), findsNothing);

        if (!timedOut) {
          expect(first[4].headers['Authorization'], 'Bearer access-initial');
          expect(first[5].headers['Authorization'], 'Bearer access-refresh');
          expect(find.text('Sign in again'), findsOneWidget);
          expect(find.text('Try again'), findsNothing);
          return;
        }

        expect(find.text('Recorded trips could not be loaded'), findsOneWidget);
        failFinalProof = false;
        await tester.pumpAndSettle();
        expect(adapter.requests.length, before + first.length);
        await tapList(tester, 'Try again');
        final retry = adapter.requests.skip(before + first.length).toList();
        expect(retry.map((r) => r.path), [
          _cap,
          _student,
          _ownTrips,
          _cap,
          _student,
        ]);
        expect(retry[2].queryParameters, {'day': _day});
        expect(historyReads, 2);
        expect(find.text('Pickup · Fresh synthetic route'), findsOneWidget);
        expect(find.textContaining('Unconfirmed synthetic route'), findsNothing);
        expect(
          adapter.requests.where((r) => r.path == _windowPath),
          hasLength(1),
        );
        expect(adapter.requests.where((r) => r.path == childrenPath), isEmpty);
      },
    );
  }

  testWidgets(
    'learner today withholds received rows after losing the current own link',
    (tester) async {
      var ownDayRead = false;
      final adapter = DirectoryAdapter((r) {
        if (ownDayRead && r.path == _student) return (404, null);
        if (r.path == _ownTrips) {
          ownDayRead = true;
          return (
            200,
            [
              {
                ..._trip,
                'serviceOn': _window['schoolToday'],
                'routeLabel': 'Route hidden after own link loss',
              },
            ],
          );
        }
        return standard(r);
      });
      await open(tester, adapter);
      final beforeToday = adapter.requests.length;
      await tapList(tester, 'Check today’s recorded trips');
      expect(adapter.requests.skip(beforeToday).map((r) => r.path), [
        _windowPath,
        _cap,
        _student,
        _ownTrips,
        _cap,
        _student,
      ]);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.textContaining('Route hidden after own link loss'), findsNothing);
      expect(
        find.text('No recorded trips are available for this school date.'),
        findsNothing,
      );
      expect(adapter.requests.where((r) => r.path == childrenPath), isEmpty);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'linked guardian chooses server school-today without typing or automatic reads',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 850));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var windowReads = 0;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _windowPath && ++windowReads > 1) {
          return (
            200,
            {
              ..._window,
              'schoolToday': '2028-03-02',
              'earliestDay': '2028-01-31',
            },
          );
        }
        if (r.path == _childTrips(1) &&
            r.queryParameters['day'] == '2028-03-02') {
          return (
            200,
            [
              {
                ..._trip,
                'serviceOn': '2028-03-02',
                'attendance': 'UNMARKED',
                'routeLabel': 'Synthetic school-today route',
              },
            ],
          );
        }
        return standard(r);
      });
      await open(tester, adapter, linked: true);
      await tapList(tester, 'Linked child 1');
      expect(windowReads, 1);
      expect(adapter.requests.where((r) => r.path.endsWith('/trips')), isEmpty);
      final before = adapter.requests.length;

      await tapList(tester, 'Check today’s recorded trips');
      expect(windowReads, 2);
      expect(find.textContaining('March 2, 2028'), findsOneWidget);
      expect(find.text('Pickup · Synthetic school-today route'), findsOneWidget);
      expect(find.text('Recorded attendance: Not marked'), findsOneWidget);
      expect(find.text('Recorded attendance: Boarded'), findsNothing);
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _windowPath,
        _cap,
        childrenPath,
        _childTrips(1),
        _cap,
        childrenPath,
      ]);
      expect(adapter.requests[before + 3].queryParameters, {
        'day': '2028-03-02',
      });
      await tapList(tester, 'Change service date');
      await fill(tester, _day);
      await tapList(tester, 'Show recorded trips');
      expect(find.text('Pickup · Earlier synthetic route'), findsOneWidget);
      expect(find.text('Refresh recorded trips'), findsOneWidget);
      final dated = adapter.requests.lastWhere((r) => r.path == _childTrips(1));
      expect(dated.queryParameters, {'day': _day});
      expect(adapter.requests.last.path, childrenPath);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'no trip query before explicit valid day; exact guardian history is low leak',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _childTrips(1)
            ? (
                200,
                [
                  {
                    ..._trip,
                    'livePosition': 'Sensitive GPS',
                    'id': 'Internal ID',
                    'vehicle': 'Internal vehicle',
                  },
                ],
              )
            : standard(r),
      );
      await open(tester, adapter, linked: true);
      expect(find.text('Choose a linked child'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _windowPath), isEmpty);
      await tapList(tester, 'Linked child 1');
      expect(find.text('Recorded transport trips'), findsOneWidget);
      expect(
        find.textContaining('School time zone: Asia/Kolkata'),
        findsOneWidget,
      );
      expect(adapter.requests.where((r) => r.path.endsWith('/trips')), isEmpty);
      await fill(tester, '2028-02-30');
      await tapList(tester, 'Show recorded trips');
      expect(find.textContaining('Enter a school date within'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path.endsWith('/trips')), isEmpty);
      await fill(tester, _day);
      await tapList(tester, 'Show recorded trips');
      expect(find.text('Oak Grove · Linked child 1'), findsOneWidget);
      expect(find.text('Pickup · Earlier synthetic route'), findsOneWidget);
      expect(find.text('Scheduled time: 07:20'), findsOneWidget);
      expect(find.text('Recorded trip state: Ended'), findsOneWidget);
      expect(find.text('Recorded attendance: Boarded'), findsOneWidget);
      expect(find.textContaining('not live updates'), findsOneWidget);
      expect(find.text('Sensitive GPS'), findsNothing);
      expect(find.text('Internal ID'), findsNothing);
      expect(find.text('Internal vehicle'), findsNothing);
      expect(
        adapter.requests
            .where((r) => r.path.endsWith('/trips'))
            .map((r) => r.path),
        [_childTrips(1)],
      );
    },
  );

  testWidgets(
    'manual child date rejects partial history and hides late data after unlink',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 850));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final waiting = Completer<(int, Object?)>();
      var stage = 0;
      var linked = true;
      final adapter = DirectoryAdapter((r) {
        if (r.path == childrenPath && !linked) return (200, [child(2)]);
        if (r.path == _childTrips(1)) {
          if (stage == 0) return (206, <Object?>[]);
          if (stage == 2) return waiting.future;
        }
        return standard(r);
      });
      await open(tester, adapter, linked: true);
      await tapList(tester, 'Linked child 1');
      await fill(tester, _day);
      await tapList(tester, 'Show recorded trips');
      expect(find.text('Recorded trips could not be loaded'), findsOneWidget);
      expect(find.text('Pickup · Earlier synthetic route'), findsNothing);
      expect(
        find.textContaining('No recorded trips are available'),
        findsNothing,
      );

      stage = 1;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Pickup · Earlier synthetic route'), findsOneWidget);

      stage = 2;
      await tapList(tester, 'Refresh recorded trips', settle: false);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(adapter.requests.last.path, _childTrips(1));
      expect(find.text('Pickup · Earlier synthetic route'), findsNothing);
      linked = false;
      waiting.complete((200, [_trip]));
      await tester.pumpAndSettle();
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Pickup · Earlier synthetic route'), findsNothing);
      expect(
        find.textContaining('No recorded trips are available'),
        findsNothing,
      );
      expect(adapter.requests.last.path, childrenPath);
      final trips = adapter.requests.where((r) => r.path.endsWith('/trips'));
      expect(trips.map((r) => r.path), List.filled(3, _childTrips(1)));
      expect(
        trips.map((r) => r.queryParameters['day']),
        List.filled(3, _day),
      );
      expect(adapter.requests.where((r) => r.path == _windowPath), hasLength(1));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'school moves the window: date error is not no trips, and reopens a fresh window',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _ownTrips ? (400, null) : standard(r),
      );
      await open(tester, adapter);
      await fill(tester, _day);
      await tapList(tester, 'Show recorded trips');
      expect(find.text('Service date is no longer available'), findsOneWidget);
      expect(
        find.text('No trips were recorded for this service date.'),
        findsNothing,
      );
      await tester.tap(find.text('Change service date'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(
        adapter.requests.where((r) => r.path == _windowPath),
        hasLength(2),
      );
    },
  );

  testWidgets(
    'changing date cancels previous response and later empty day cannot show stale trip',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path != _ownTrips
            ? standard(r)
            : r.queryParameters['day'] == _day
            ? pending.future
            : (200, []),
      );
      await open(tester, adapter);
      await fill(tester, _day);
      await tapList(tester, 'Show recorded trips', settle: false);
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final old = adapter.requests.last;
      expect(old.path, _ownTrips);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      await fill(tester, '2028-03-01');
      await tapList(tester, 'Show recorded trips');
      pending.complete((200, [_trip]));
      await tester.pumpAndSettle();
      expect(
        find.text('No trips were recorded for this service date.'),
        findsOneWidget,
      );
      expect(find.text('Pickup · Earlier synthetic route'), findsNothing);
      final fresh = adapter.requests.lastWhere((r) => r.path == _ownTrips);
      expect(fresh.queryParameters, {'day': '2028-03-01'});
    },
  );

  testWidgets(
    'verified linked stop opens today’s exact recorded trips and Back rereads the same stop',
    (tester) async {
      const callToAction = 'Check today’s recorded trips for this child';
      final assignment = '$_root/children/${child(2)['studentId']}/assignment';
      final exactTrips = _childTrips(2);
      final adapter = DirectoryAdapter((r) {
        if (r.path == assignment) {
          return (
            200,
            const {
              'routeLabel': 'Assigned route',
              'stopLabel': 'Assigned stop',
              'pickup': '08:00',
              'dropOff': null,
              'timezone': _zone,
            },
          );
        }
        if (r.path == exactTrips) {
          return (
            200,
            [
              {..._trip, 'serviceOn': _window['schoolToday']},
            ],
          );
        }
        return standard(r);
      });
      bool isHistory(RequestOptions r) =>
          r.path == _windowPath || r.path.endsWith('/trips');
      await open(tester, adapter, linkedStop: true);
      await tapList(tester, 'Linked child 2');
      expect(find.text('Assigned stop'), findsOneWidget);
      expect(find.text(callToAction), findsOneWidget);
      expect(adapter.requests.where(isHistory), isEmpty);
      final start = adapter.requests.length;

      await tapList(tester, callToAction);
      expect(find.text('Recorded transport trips'), findsOneWidget);
      expect(find.text('Oak Grove · Linked child 2'), findsOneWidget);
      expect(find.text('Pickup · Earlier synthetic route'), findsOneWidget);
      expect(find.text('Assigned stop'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      final trace = adapter.requests.skip(start).toList();
      expect(trace.last.path, childrenPath);
      expect(trace.where(isHistory).map((r) => r.path), [
        _windowPath,
        exactTrips,
      ]);
      expect(trace.singleWhere((r) => r.path == exactTrips).queryParameters, {
        'day': _window['schoolToday'],
      });

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Assigned stop'), findsOneWidget);
      expect(find.text('Oak Grove · Linked child 2'), findsOneWidget);
      expect(find.text('Pickup · Earlier synthetic route'), findsNothing);
      expect(adapter.requests.where((r) => r.path == assignment), hasLength(2));
      expect(adapter.requests.where(isHistory), hasLength(2));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets('unavailable linked stop cannot open a history handoff', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(standard);
    await open(tester, adapter, linkedStop: true);
    await tapList(tester, 'Linked child 2');
    expect(
      find.text('An assigned stop is not currently available.'),
      findsOneWidget,
    );
    expect(
      find.text('Check today’s recorded trips for this child'),
      findsNothing,
    );
    expect(
      adapter.requests.where(
        (r) => r.path == _windowPath || r.path.endsWith('/trips'),
      ),
      isEmpty,
    );
  });

  for (final revokeAfterTrip in [false, true]) {
    testWidgets(
      'linked stop handoff withholds rows on revocation after trip: $revokeAfterTrip',
      (tester) async {
        const callToAction = 'Check today’s recorded trips for this child';
        final assignment =
            '$_root/children/${child(2)['studentId']}/assignment';
        final exactTrips = _childTrips(2);
        var revoked = false;
        final adapter = DirectoryAdapter((r) {
          if (r.path == childrenPath && revoked) return (200, [child(1)]);
          if (r.path == assignment) {
            return (
              200,
              const {
                'routeLabel': 'Assigned route',
                'stopLabel': 'Assigned stop',
                'pickup': '08:00',
                'dropOff': null,
                'timezone': _zone,
              },
            );
          }
          if (r.path == exactTrips) {
            revoked = true;
            return (
              200,
              [
                {
                  ..._trip,
                  'serviceOn': _window['schoolToday'],
                  'routeLabel': 'Private proof canary',
                },
              ],
            );
          }
          return standard(r);
        });
        await open(tester, adapter, linkedStop: true);
        await tapList(tester, 'Linked child 2');
        expect(find.text('Assigned stop'), findsOneWidget);
        expect(adapter.requests.where((r) => r.path == _windowPath), isEmpty);
        if (!revokeAfterTrip) revoked = true;

        await tapList(tester, callToAction);
        expect(find.textContaining('Private proof canary'), findsNothing);
        expect(find.text('Oak Grove · Linked child 2'), findsNothing);
        expect(find.text('Assigned stop'), findsNothing);
        expect(
          adapter.requests
              .where((r) => r.path.endsWith('/trips'))
              .map((r) => r.path),
          revokeAfterTrip ? [exactTrips] : isEmpty,
        );
        expect(adapter.requests.last.path, childrenPath);

        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(find.text(callToAction), findsNothing);
        expect(find.text('Assigned stop'), findsNothing);
        expect(
          adapter.requests.where((r) => r.path == assignment),
          hasLength(1),
        );
        expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      },
    );
  }

  testWidgets(
    'app lock cancels history and clears service date without auto-query',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _ownTrips ? pending.future : standard(r),
      );
      await open(tester, adapter);
      await fill(tester, _day);
      await tapList(tester, 'Show recorded trips', settle: false);
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final old = adapter.requests.last;
      expect(old.path, _ownTrips);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, [_trip]));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Pickup · Earlier synthetic route'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(adapter.requests.where((r) => r.path == _ownTrips), hasLength(1));
    },
  );
}
