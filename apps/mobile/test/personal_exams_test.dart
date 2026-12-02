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
    show activeMember, otherMember, child, childrenPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _memberships = '/api/v1/me/schools';
const _proof = '/api/v1/schools/$schoolId/my-student';
const _exams = '/api/v1/schools/$schoolId/my-exams';

Map<String, Object?> _exam(int i) => {
  'id': '255a1079-aa9d-4b29-b69b-${i.toString().padLeft(12, '0')}',
  'title': 'Geometry examination $i',
  'classLabel': 'Seventh class',
  'section': 'C',
  'subjectLabel': 'Mathematics',
  'examOn': '2028-02-29',
  'startsAt': '13:05',
  'endsAt': '14:25',
  'room': i == 1 ? 'West room' : null,
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(activeMember);
  final other = SchoolMembership.fromJson(otherMember);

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

  Future<void> mountTools(WidgetTester tester, DirectoryAdapter adapter) async {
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
  }

  Future<void> tapInList(
    WidgetTester tester,
    String text, [
    double step = 120,
  ]) async {
    final entry = find.text(text).hitTestable();
    await tester.scrollUntilVisible(
      entry,
      step,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(entry);
    await tester.pumpAndSettle();
  }

  test(
    'student proof, opaque UUID pagination and local chronology per page',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _proof => (200, {'displayName': 'Verified student'}),
          _exams =>
            r.queryParameters['after'] == null
                ? (
                    200,
                    [
                      ...List.generate(49, (i) => _exam(i + 1)),
                      {..._exam(50), 'examOn': '2028-02-28'},
                    ],
                  )
                : (200, [_exam(51)]),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final page = await directory.myExams(school);
      final next = await directory.myExams(school, after: page.next);
      expect(page.exams.first.title, 'Geometry examination 50');
      expect(page.exams.first.examOn, DateTime.utc(2028, 2, 28));
      expect(page.exams[1].startsAt, '13:05');
      expect(page.exams[1].endsAt, '14:25');
      expect(page.exams[1].room, 'West room');
      expect(next.exams.single.title, 'Geometry examination 51');
      expect(next.exams.single.room, isNull);
      expect(next.next, isNull);
      expect(adapter.requests.map((r) => r.path), [
        _proof,
        _exams,
        _proof,
        _exams,
      ]);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': _exam(50)['id'],
      });
      for (final request in adapter.requests) {
        expect(request.method, 'GET');
        expect(request.headers['Authorization'], 'Bearer access-initial');
        expect(request.headers['Cache-Control'], 'no-store');
        expect(request.followRedirects, isFalse);
        expect(request.data, isNull);
      }
    },
  );

  test(
    'uses linked guardian only when student proof returns missing',
    () async {
      var guardian = true;
      var studentStatus = 404;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _proof => (studentStatus, null),
          childrenPath => (200, guardian ? [child(1)] : []),
          _exams => (200, [_exam(1)]),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      expect((await directory.myExams(school)).exams, hasLength(1));
      expect(adapter.requests.map((r) => r.path), [
        _proof,
        childrenPath,
        _exams,
      ]);
      adapter.requests.clear();
      guardian = false;
      await expectLater(
        directory.myExams(school),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests.map((r) => r.path), [_proof, childrenPath]);
      adapter.requests.clear();
      studentStatus = 403;
      await expectLater(
        directory.myExams(school),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests.map((r) => r.path), [_proof]);
    },
  );

  test(
    'cursor binds school, directory, current linked role and lifecycle epoch',
    () async {
      var guardian = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _proof => guardian ? (404, null) : (200, {'displayName': 'Student'}),
          childrenPath => (200, [child(1)]),
          _exams => (200, List.generate(50, (i) => _exam(i + 1))),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final first = await directory.myExams(school);
      final forbidden = failure(DirectoryFailureKind.forbidden);
      await expectLater(directory.myExams(other, after: first.next), forbidden);
      await expectLater(
        SchoolDirectory(dio, session).myExams(school, after: first.next),
        forbidden,
      );
      expect(adapter.requests, hasLength(2));
      guardian = true;
      await expectLater(
        directory.myExams(school, after: first.next),
        forbidden,
      );
      expect(adapter.requests, hasLength(4));
      session.suspendProtectedReads();
      await expectLater(
        directory.myExams(school, after: first.next),
        forbidden,
      );
      expect(adapter.requests, hasLength(4));
    },
  );

  test(
    'malformed dates, school times, rooms, unpublished and duplicate records fail closed',
    () async {
      await signIn();
      for (final rows in [
        [_exam(1), _exam(1)],
        [_exam(2), _exam(1)],
        [
          {..._exam(1), 'examOn': '2027-02-29'},
        ],
        [
          {..._exam(1), 'startsAt': '24:00'},
        ],
        [
          {..._exam(1), 'endsAt': '14:25Z'},
        ],
        [
          {..._exam(1), 'endsAt': '13:05'},
        ],
        [
          {..._exam(1), 'room': '  '},
        ],
        [
          {..._exam(1), 'state': 'CANCELLED'},
        ],
        [
          {..._exam(1)}..remove('room'),
        ],
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _proof
              ? (200, {'displayName': 'Student'})
              : (200, rows),
        );
        await expectLater(
          directory.myExams(school),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
    },
  );

  test('only a complete 200 establishes a published schedule page', () async {
    await signIn();
    var status = 200;
    var ranged = false;
    var rows = <Map<String, Object?>>[];
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        _proof => (200, {'displayName': 'Student'}),
        _exams => (status, rows),
        _ => (404, null),
      },
    );
    dio.httpClientAdapter = adapter;
    dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
          if (ranged && response.requestOptions.path == _exams) {
            response.headers.set('Content-Range', 'items 0-0/2');
          }
          handler.next(response);
        },
      ),
    );

    for (final (code, range) in [(202, false), (206, false), (200, true)]) {
      status = code;
      ranged = range;
      for (final fixture in [<Map<String, Object?>>[], [_exam(1)]]) {
        rows = fixture;
        adapter.requests.clear();
        await expectLater(
          directory.myExams(school),
          failure(DirectoryFailureKind.invalidResponse),
        );
        expect(adapter.requests.map((r) => r.path), [_proof, _exams]);
        expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      }
    }

    status = 200;
    ranged = false;
    expect((await directory.myExams(school)).exams, hasLength(1));
    rows = [];
    expect((await directory.myExams(school)).exams, isEmpty);
  });

  testWidgets(
    'a partial refresh replaces the old schedule with a manual retry',
    (tester) async {
      var stage = 0;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _memberships => (200, [activeMember]),
          _proof => (200, {'displayName': 'Student'}),
          _exams when stage == 0 => (200, [_exam(1)]),
          _exams when stage == 1 => (206, []),
          _exams => (200, []),
          _ => (404, null),
        },
      );
      await mountTools(tester, adapter);
      await tapInList(tester, 'Examinations');
      expect(find.text('Geometry examination 1'), findsOneWidget);

      stage = 1;
      await tapInList(tester, 'Refresh examinations');
      expect(find.text('Examinations could not be loaded'), findsOneWidget);
      expect(find.text('Geometry examination 1'), findsNothing);
      expect(
        find.text('No published examinations are shared with this account.'),
        findsNothing,
      );
      expect(adapter.requests.where((r) => r.path == _exams), hasLength(2));

      stage = 2;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(
        find.text('No published examinations are shared with this account.'),
        findsOneWidget,
      );
      expect(adapter.requests.where((r) => r.path == _exams), hasLength(3));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'linked guardian schedule at large text shows exact time and revokes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 670);
      tester.platformDispatcher.textScaleFactorTestValue = 1.55;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _memberships => (200, [activeMember]),
          _proof => (404, null),
          childrenPath => (200, [child(1)]),
          _exams when !revoked => (
            200,
            [
              {..._exam(1), 'studentName': 'Never show this', 'score': 1},
            ],
          ),
          _exams => (403, null),
          _ => (404, null),
        },
      );
      await mountTools(tester, adapter);
      await tapInList(tester, 'Examinations');
      expect(find.textContaining('local to the school'), findsOneWidget);
      final room = find.text('Room: West room').hitTestable();
      await tester.scrollUntilVisible(room, 120);
      expect(find.text('13:05 to 14:25'), findsOneWidget);
      expect(find.textContaining('February 29, 2028'), findsOneWidget);
      expect(find.textContaining('Never show this'), findsNothing);
      expect(find.text(_exam(1)['id'] as String), findsNothing);
      expect(find.textContaining('Score'), findsNothing);
      revoked = true;
      await tapInList(tester, 'Refresh examinations', -120);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Geometry examination 1'), findsNothing);
      expect(find.text('Room: West room'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('verified empty schedule is distinct from unlinked access', (
    tester,
  ) async {
    var linked = true;
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        _memberships => (200, [activeMember]),
        _proof => linked ? (200, {'displayName': 'Student'}) : (404, null),
        childrenPath => (200, []),
        _exams => (200, []),
        _ => (404, null),
      },
    );
    await mountTools(tester, adapter);
    await tapInList(tester, 'Examinations');
    expect(
      find.text('No published examinations are shared with this account.'),
      findsOneWidget,
    );
    linked = false;
    await tapInList(tester, 'Refresh examinations');
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(
      find.text('No published examinations are shared with this account.'),
      findsNothing,
    );
    expect(adapter.requests.where((r) => r.path == _exams), hasLength(1));
  });

  testWidgets(
    'backgrounding cancels reads and late exam data cannot resurface',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _memberships => (200, [activeMember]),
          _proof => (200, {'displayName': 'Student'}),
          _exams => pending.future,
          _ => (404, null),
        },
      );
      await mountTools(tester, adapter);
      final button = find.text('Examinations').hitTestable();
      await tester.scrollUntilVisible(button, 120);
      await tester.tap(button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      final old = adapter.requests.last;
      expect(old.path, _exams);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, [_exam(1)]));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Geometry examination 1'), findsNothing);
      expect(find.text('Room: West room'), findsNothing);
    },
  );
}
