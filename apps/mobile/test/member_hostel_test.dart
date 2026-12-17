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

const _root = '/api/v1/schools/$schoolId/my-hostel';
const _capability = '$_root/capabilities';
const _student = '/api/v1/schools/$schoolId/my-student';
const _own = '$_root/allocation';
const _allocation = {
  'buildingLabel': 'Synthetic building',
  'roomLabel': 'Synthetic room',
  'bedCode': 'BED-A_07',
  'allocatedOn': '2028-02-29',
};
String _linked(int n) => '$_root/children/${child(n)['studentId']}/allocation';

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [activeMember]),
  _capability => (200, {'enabled': true}),
  _student => (200, {'displayName': 'Synthetic learner'}),
  childrenPath => (200, [child(1), child(2)]),
  _own => (200, _allocation),
  _ when r.path == _linked(1) => (200, _allocation),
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
    dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
          final path = response.requestOptions.path;
          if ((path == _capability || path == _student) &&
              response.headers.value('cache-control') == null) {
            response.headers.set('Cache-Control', 'no-store');
          }
          handler.next(response);
        },
      ),
    );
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
      140,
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
    await tapList(tester, 'Hostel allocation');
  }

  test(
    'own allocation uses module/member and own link proofs, GET only with no query',
    () async {
      final adapter = DirectoryAdapter(_standard);
      dio.httpClientAdapter = adapter;
      await signIn();
      final pass = await directory.hostelAccess(school);
      final allocation = await directory.memberHostelAllocation(school, pass);
      expect(allocation?.buildingLabel, 'Synthetic building');
      expect(allocation?.roomLabel, 'Synthetic room');
      expect(allocation?.bedCode, 'BED-A_07');
      expect(allocation?.allocatedOn, DateTime.utc(2028, 2, 29));
      expect(adapter.requests.map((r) => r.path), [
        _capability,
        _capability,
        _student,
        _own,
        _capability,
        _student,
      ]);
      expect(
        adapter.requests.every((r) => r.method == 'GET' && !r.followRedirects),
        isTrue,
      );
      expect(adapter.requests.last.queryParameters, isEmpty);
      expect(adapter.requests.last.headers['Cache-Control'], 'no-store');
    },
  );

  test(
    'exact second-page child proof comes from the selected page; revocation avoids allocation read',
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
          _ when r.path == endpoint => (200, _allocation),
          _ => _standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final pass = await directory.hostelAccess(school);
      final first = await directory.hostelChildren(school, pass);
      final selection = (await directory.hostelChildren(
        school,
        pass,
        after: first.next,
      )).children.single;
      expect(
        (await directory.memberHostelAllocation(
          school,
          pass,
          child: selection,
        ))?.bedCode,
        'BED-A_07',
      );
      revoked = true;
      await expectLater(
        directory.memberHostelAllocation(school, pass, child: selection),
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
    'foreign school, directory, privacy epoch and wrong module cannot use handles',
    () async {
      var off = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == _capability && off
            ? (200, {'enabled': false})
            : _standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final pass = await directory.hostelAccess(school);
      final chosen = (await directory.hostelChildren(
        school,
        pass,
      )).children.first;
      final count = adapter.requests.length;
      final deny = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.memberHostelAllocation(
          SchoolMembership.fromJson(otherMember),
          pass,
          child: chosen,
        ),
        deny,
      );
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).memberHostelAllocation(school, pass, child: chosen),
        deny,
      );
      expect(adapter.requests.length, count);
      off = true;
      await expectLater(
        directory.memberHostelAllocation(school, pass, child: chosen),
        deny,
      );
      expect(adapter.requests.last.path, _capability);
      session.suspendProtectedReads();
      await expectLater(
        directory.memberHostelAllocation(school, pass, child: chosen),
        deny,
      );
      expect(adapter.requests.length, count + 1);
    },
  );

  test(
    'missing own link forbids probing; allocation 404 indistinguishable from unavailable',
    () async {
      var unlinked = true;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _student when unlinked => (404, null),
          _own => (404, null),
          _ => _standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final pass = await directory.hostelAccess(school);
      await expectLater(
        directory.memberHostelAllocation(school, pass),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests.where((r) => r.path == _own), isEmpty);
      unlinked = false;
      expect(await directory.memberHostelAllocation(school, pass), isNull);
      expect(adapter.requests.where((r) => r.path == _own), hasLength(1));
    },
  );

  test('malformed labels, allocation date and bed code are rejected', () async {
    dio.httpClientAdapter = DirectoryAdapter(_standard);
    await signIn();
    final pass = await directory.hostelAccess(school);
    for (final payload in [
      {..._allocation, 'allocatedOn': '2027-02-29'},
      {..._allocation, 'allocatedOn': '2028-02-29T00:50:57Z'},
      {..._allocation, 'buildingLabel': 'Bad\u202elabel'},
      {..._allocation, 'roomLabel': ' '},
      {..._allocation, 'bedCode': 'BED/A'},
      {..._allocation, 'bedCode': 'bed-11'},
      {..._allocation, 'bedCode': 'BED-12\n'},
    ]) {
      dio.httpClientAdapter = DirectoryAdapter(
        (r) => r.path == _own ? (200, payload) : _standard(r),
      );
      await expectLater(
        directory.memberHostelAllocation(school, pass),
        failure(DirectoryFailureKind.invalidResponse),
      );
    }
  });

  testWidgets(
    'default-off hides own/linked controls and sends no private allocation read',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _capability ? (200, {'enabled': false}) : _standard(r),
      );
      await open(tester, adapter);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('My boarding bed'), findsNothing);
      expect(find.text('Linked child’s boarding bed'), findsNothing);
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        _capability,
      ]);
    },
  );

  testWidgets(
    'linked allocation shows only labels and a school date under narrow layout',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _linked(1)
            ? (
                200,
                {
                  ..._allocation,
                  'bedId': 'Private ID',
                  'address': 'Private address',
                  'otherResidents': ['Private resident'],
                },
              )
            : _standard(r),
      );
      await open(tester, adapter);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 680);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      await tapList(tester, 'Linked child’s boarding bed');
      expect(find.text('Choose a linked child'), findsOneWidget);
      expect(
        adapter.requests.where((r) => r.path.endsWith('/allocation')),
        isEmpty,
      );
      await tapList(tester, 'Linked child 1');
      expect(find.text('Building: Synthetic building'), findsOneWidget);
      expect(find.text('Room: Synthetic room'), findsOneWidget);
      expect(find.text('Bed: BED-A_07'), findsOneWidget);
      expect(
        find.textContaining('February 29, 2028 (school date)'),
        findsOneWidget,
      );
      expect(find.text('Private ID'), findsNothing);
      expect(find.text('Private address'), findsNothing);
      expect(find.text('Private resident'), findsNothing);
      expect(find.text('Linked child 1'), findsNothing);
      expect(
        adapter.requests
            .where((r) => r.path.endsWith('/allocation'))
            .map((r) => r.path),
        [_linked(1)],
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'released allocation or revoked rights replace previously visible bed',
    (tester) async {
      var mode = 0;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _own when mode == 1 => (404, null),
          _capability when mode == 2 => (403, null),
          _ => _standard(r),
        },
      );
      await open(tester, adapter);
      await tapList(tester, 'My boarding bed');
      expect(find.text('Bed: BED-A_07'), findsOneWidget);
      mode = 1;
      await tapList(tester, 'Refresh allocation');
      expect(
        find.text('A current bed allocation is not available.'),
        findsOneWidget,
      );
      expect(find.text('Bed: BED-A_07'), findsNothing);
      mode = 2;
      await tapList(tester, 'Refresh allocation');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(
        find.text('A current bed allocation is not available.'),
        findsNothing,
      );
      expect(adapter.requests.where((r) => r.path == _own), hasLength(2));
    },
  );

  for (final proofPath in [_capability, _student]) {
    for (final cacheable in [false, true]) {
      test('own bed rejects cached or partial late proof: $proofPath $cacheable',
          () async {
        var allocationRead = false;
        final adapter = DirectoryAdapter((request) {
          if (request.path == _own) {
            allocationRead = true;
            return (200, _allocation);
          }
          if (allocationRead && request.path == proofPath && !cacheable) {
            return (206, _standard(request).$2);
          }
          return _standard(request);
        });
        dio.httpClientAdapter = adapter;
        dio.interceptors.add(
          InterceptorsWrapper(
            onResponse: (response, handler) {
              if (allocationRead &&
                  cacheable &&
                  response.requestOptions.path == proofPath) {
                response.headers.set('Cache-Control', 'public, max-age=60');
              }
              handler.next(response);
            },
          ),
        );
        await signIn();
        final pass = await directory.hostelAccess(school);
        await expectLater(
          directory.memberHostelAllocation(school, pass),
          failure(DirectoryFailureKind.invalidResponse),
        );
        expect(adapter.requests.map((r) => (r.method, r.path)), [
          ('GET', _capability),
          ('GET', _capability),
          ('GET', _student),
          ('GET', _own),
          ('GET', _capability),
          if (proofPath == _student) ('GET', _student),
        ]);
        expect(adapter.requests.every((r) => r.data == null), isTrue);
      });
    }
  }

  for (final moduleDisabled in [false, true]) {
    final permission = moduleDisabled ? 'hostel module' : 'own student link';
    testWidgets(
      'same-session $permission loss withholds a pending own bed',
      (tester) async {
        final pending = Completer<(int, Object?)>();
        var revoked = false;
        final adapter = DirectoryAdapter(
          (r) => switch (r.path) {
            _own => pending.future,
            _capability when revoked && moduleDisabled => (
              200,
              {'enabled': false},
            ),
            _student when revoked && !moduleDisabled => (404, null),
            _ => _standard(r),
          },
        );
        await open(tester, adapter);
        await tapList(tester, 'My boarding bed', settle: false);
        for (var i = 0; i < 15 && adapter.requests.last.path != _own; i++) {
          await tester.pump(const Duration(milliseconds: 30));
        }
        expect(adapter.requests.last.path, _own);
        final before = adapter.requests.length;
        expect(find.text('Bed: BED-A_07'), findsNothing);
        revoked = true;
        pending.complete((200, _allocation));
        await tester.pumpAndSettle();
        expect(find.text('Access no longer available'), findsOneWidget);
        for (final privateLabel in [
          'Building: Synthetic building',
          'Room: Synthetic room',
          'Bed: BED-A_07',
        ]) {
          expect(find.text(privateLabel), findsNothing);
        }
        final proof = adapter.requests.skip(before);
        expect(proof.map((r) => (r.method, r.path)), [
          ('GET', _capability),
          if (!moduleDisabled) ('GET', _student),
        ]);
        expect(proof.every((r) => r.data == null), isTrue);
        expect(adapter.requests.where((r) => r.path == _own), hasLength(1));
      },
    );
  }

  for (final moduleDisabled in [false, true]) {
    final permission = moduleDisabled ? 'hostel module' : 'selected child link';
    testWidgets(
      'same-session $permission loss discards an already requested bed',
      (tester) async {
        final pending = Completer<(int, Object?)>();
        var noLongerAuthorized = false;
        final adapter = DirectoryAdapter(
          (r) => switch (r.path) {
            _capability when noLongerAuthorized && moduleDisabled => (
              200,
              {'enabled': false},
            ),
            childrenPath when noLongerAuthorized && !moduleDisabled => (
              200,
              [child(2)],
            ),
            _ when r.path == _linked(1) => pending.future,
            _ => _standard(r),
          },
        );
        await open(tester, adapter);
        await tapList(tester, 'Linked child’s boarding bed');
        await tapList(tester, 'Linked child 1', settle: false);
        for (var i = 0; i < 7; i++) {
          await tester.pump(const Duration(milliseconds: 30));
        }
        expect(adapter.requests.last.path, _linked(1));
        expect(find.text('Bed: BED-A_07'), findsNothing);

        final deliveryStart = adapter.requests.length;
        noLongerAuthorized = true;
        pending.complete((200, _allocation));
        await tester.pumpAndSettle();

        expect(find.text('Access no longer available'), findsOneWidget);
        expect(find.text('Bed: BED-A_07'), findsNothing);
        expect(find.text('Room: Synthetic room'), findsNothing);
        expect(
          find.text('A current bed allocation is not available.'),
          findsNothing,
        );
        expect(
          adapter.requests.skip(deliveryStart).map((r) => r.path),
          [_capability, if (!moduleDisabled) childrenPath],
        );
        expect(
          adapter.requests.where((r) => r.path.endsWith('/allocation')).map(
            (r) => (r.method, r.path),
          ),
          [('GET', _linked(1))],
        );
        expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      },
    );
  }

  testWidgets(
    'lock cancels outstanding exact allocation and clears selection without refetch',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _linked(1) ? pending.future : _standard(r),
      );
      await open(tester, adapter);
      await tapList(tester, 'Linked child’s boarding bed');
      await tapList(tester, 'Linked child 1', settle: false);
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final old = adapter.requests.last;
      expect(old.path, _linked(1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _allocation));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Bed: BED-A_07'), findsNothing);
      expect(find.text('Linked child 1'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path.endsWith('/allocation')),
        hasLength(1),
      );
    },
  );
}
