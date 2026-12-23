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

import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const schoolId = '1cb2f972-f312-4234-b392-cd2a7ff69c6a';
const allowedSchool = {
  'id': schoolId,
  'slug': 'oak-grove',
  'displayName': 'Oak Grove',
  'permissions': ['students.read'],
};
const restrictedSchool = {
  'id': '1cb2f973-f312-4234-b392-cd2a7ff69c6a',
  'slug': 'stone-slide',
  'displayName': 'Stone Slide',
  'permissions': ['branding.read'],
};
const student = {
  'id': '37aaf772-e312-4234-b392-cd2a7ff69c6a',
  'studentNumber': 'C-42',
  'displayName': 'Example Student',
};

class DirectoryAdapter implements HttpClientAdapter {
  DirectoryAdapter(this.reply);
  final FutureOr<(int, Object?)> Function(RequestOptions) reply;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final (code, body) = await reply(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      code,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Matcher failure(DirectoryFailureKind kind) =>
    throwsA(isA<DirectoryFailure>().having((err) => err.kind, 'kind', kind));

void main() {
  late FakeAuth auth;
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  setUp(() {
    auth = FakeAuth();
    session = WorkspaceSession(auth, MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  test(
    'uses GET, exact school UUID and cursor, with no-store and redirects off',
    () async {
      final adapter = DirectoryAdapter(
        (options) => options.path == '/api/v1/me/schools'
            ? (200, [allowedSchool, restrictedSchool])
            : (200, [student]),
      );
      dio.httpClientAdapter = adapter;
      await session.restore();
      await expectLater(
        directory.memberships(),
        failure(DirectoryFailureKind.signInRequired),
      );
      expect(adapter.requests, isEmpty);
      await session.signIn();
      final schools = await directory.memberships();
      expect(schools.map((school) => school.canReadStudents), [true, false]);
      await expectLater(
        directory.students(schools.last),
        failure(DirectoryFailureKind.forbidden),
      );
      final page = await directory.students(schools.first, after: 'C-40');
      expect(page.students.single.displayName, 'Example Student');
      expect(page.next, isNull);
      expect(adapter.requests, hasLength(2));
      expect(
        adapter.requests.last.uri.toString(),
        'https://api.example.test/api/v1/schools/$schoolId/students?limit=50&after=C-40',
      );
      for (final request in adapter.requests) {
        expect(request.method, 'GET');
        expect(request.headers['Authorization'], 'Bearer access-initial');
        expect(request.headers['Cache-Control'], 'no-store');
        expect(request.followRedirects, isFalse);
      }
    },
  );

  test(
    'retries 401 exactly once with a refreshed access token and not 403',
    () async {
      var status = 401;
      final adapter = DirectoryAdapter((_) => (status, null));
      dio.httpClientAdapter = adapter;
      await session.restore();
      await session.signIn();
      await expectLater(
        directory.memberships(),
        failure(DirectoryFailureKind.signInRequired),
      );
      expect(adapter.requests.map((r) => r.headers['Authorization']), [
        'Bearer access-initial',
        'Bearer access-refresh',
      ]);
      expect(auth.refreshes, ['refresh-initial']);
      status = 403;
      await expectLater(
        directory.memberships(),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, hasLength(3));
    },
  );

  test(
    'malformed IDs and schemas fail closed; logout discards pending response',
    () async {
      dio.httpClientAdapter = DirectoryAdapter(
        (_) => (
          200,
          [
            {...allowedSchool, 'id': 'not-a-uuid'},
          ],
        ),
      );
      await session.restore();
      await session.signIn();
      await expectLater(
        directory.memberships(),
        failure(DirectoryFailureKind.invalidResponse),
      );

      final started = Completer<void>();
      final reply = Completer<(int, Object?)>();
      dio.httpClientAdapter = DirectoryAdapter((_) {
        started.complete();
        return reply.future;
      });
      final outcome = expectLater(
        directory.memberships(),
        failure(DirectoryFailureKind.signInRequired),
      );
      await started.future;
      await session.signOut();
      reply.complete((200, [allowedSchool]));
      await outcome;
    },
  );

  test(
    'ordinary Directory proves the exact school grant around a complete page',
    () async {
      const memberships = '/api/v1/me/schools';
      const students = '/api/v1/schools/$schoolId/students';
      final school = SchoolMembership.fromJson(allowedSchool);
      List<Map<String, Object?>> grants = [allowedSchool, restrictedSchool];
      var membershipStatus = 200;
      var rangeHeader = false;
      var studentStatus = 200;
      final firstPageRows = List.generate(50, (i) {
        final suffix = (i + 1).toString().padLeft(12, '0');
        return {
          'id': '37aaf772-e312-4234-b392-$suffix',
          'studentNumber': 'C-$suffix',
          'displayName': 'Synthetic directory learner ${i + 1}',
        };
      });
      final adapter = DirectoryAdapter(
        (r) => r.path == memberships
            ? (membershipStatus, grants)
            : (
                studentStatus,
                r.queryParameters.containsKey('after')
                    ? [
                        {...student, 'studentNumber': 'C-000000000051'},
                      ]
                    : firstPageRows,
              ),
      );
      dio.httpClientAdapter = adapter;
      dio.interceptors.add(
        InterceptorsWrapper(
          onResponse: (response, handler) {
            if (rangeHeader && response.requestOptions.path == memberships) {
              response.headers.set('Content-Range', 'items 0-0/2');
            }
            handler.next(response);
          },
        ),
      );
      await session.restore();
      await session.signIn();
      await expectLater(
        directory.currentStudentDirectory(
          SchoolMembership.fromJson(restrictedSchool),
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, isEmpty);
      final first = await directory.currentStudentDirectory(
        school,
        cancel: CancelToken(),
      );
      final cursor = first.next!;
      expect(cursor, firstPageRows.last['studentNumber']);
      expect(first.students, hasLength(50));
      Future<StudentPage> read() => directory.currentStudentDirectory(
        school,
        after: cursor,
        cancel: CancelToken(),
      );
      final page = await read();
      expect(page.students.single.displayName, 'Example Student');
      expect(page.students.single.placement, isNull);
      expect(page.next, isNull);
      expect(
        adapter.requests.map((r) => r.path),
        [memberships, students, memberships, memberships, students, memberships],
      );
      expect(adapter.requests[1].queryParameters, {'limit': 50});
      expect(adapter.requests[4].queryParameters, {
        'limit': 50,
        'after': cursor,
      });
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);

      final beforeDenied = adapter.requests.length;
      grants = [
        {...allowedSchool, 'permissions': ['branding.read']},
        {...restrictedSchool, 'permissions': ['students.read']},
      ];
      await expectLater(read(), failure(DirectoryFailureKind.forbidden));
      expect(adapter.requests.skip(beforeDenied).map((r) => r.path), [
        memberships,
      ]);

      grants = [allowedSchool];
      final bad = failure(DirectoryFailureKind.invalidResponse);
      final beforePartial = adapter.requests.length;
      membershipStatus = 206;
      await expectLater(read(), bad);
      membershipStatus = 200;
      rangeHeader = true;
      await expectLater(read(), bad);
      rangeHeader = false;
      studentStatus = 206;
      await expectLater(read(), bad);
      expect(adapter.requests.skip(beforePartial).map((r) => r.path), [
        memberships,
        memberships,
        memberships,
        students,
      ]);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': cursor,
      });
      studentStatus = 200;
      expect((await read()).students.single.number, 'C-000000000051');
      expect(adapter.requests[adapter.requests.length - 2].queryParameters, {
        'limit': 50,
        'after': cursor,
      });
    },
  );

  testWidgets(
    'Directory clears prior rows and discards the late page on observed grant loss',
    (tester) async {
      const memberships = '/api/v1/me/schools';
      const students = '/api/v1/schools/$schoolId/students';
      final pending = Completer<(int, Object?)>();
      var permitted = true;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          memberships => (
            200,
            [
              permitted
                  ? allowedSchool
                  : {...allowedSchool, 'permissions': ['branding.read']},
            ],
          ),
          students when r.queryParameters.containsKey('after') => pending.future,
          students => (
            200,
            List.generate(50, (i) {
              final suffix = (i + 1).toString().padLeft(12, '0');
              return {
                'id': '37aaf772-e312-4234-b392-$suffix',
                'studentNumber': 'C-$suffix',
                'displayName': 'Prior synthetic learner ${i + 1}',
              };
            }),
          ),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await session.restore();
      await session.signIn();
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
      await tester.tap(find.text('Student directory'));
      await tester.pumpAndSettle();
      expect(find.text('Prior synthetic learner 1'), findsOneWidget);
      final more = find.text('Load more students').hitTestable();
      await tester.scrollUntilVisible(
        more,
        350,
        scrollable: find.byType(Scrollable).first,
      );
      final beforeLater = adapter.requests.length;
      await tester.tap(more);
      for (var i = 0; i < 10 && adapter.requests.length < beforeLater + 2; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(adapter.requests.skip(beforeLater).map((r) => r.path), [
        memberships,
        students,
      ]);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': 'C-000000000050',
      });

      permitted = false;
      pending.complete((
        200,
        [
          {...student, 'studentNumber': 'C-000000000051'},
        ],
      ));
      await tester.pumpAndSettle();
      expect(adapter.requests.skip(beforeLater).map((r) => r.path), [
        memberships,
        students,
        memberships,
      ]);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.textContaining('Prior synthetic learner'), findsNothing);
      expect(find.text('Example Student'), findsNothing);
      expect(find.text('Load more students'), findsNothing);
    },
  );

  testWidgets(
    'signed-out screen, school permission, student list and privacy on logout',
    (tester) async {
      final adapter = DirectoryAdapter(
        (options) => options.path == '/api/v1/me/schools'
            ? (200, [allowedSchool, restrictedSchool])
            : (200, [student]),
      );
      dio.httpClientAdapter = adapter;
      await session.restore();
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
      expect(find.text('Sign in to your workspace'), findsOneWidget);
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stone Slide'));
      await tester.pumpAndSettle();
      expect(
        find.text('Access not assigned to your account.'),
        findsNWidgets(2),
      );
      expect(
        adapter.requests.any((r) => r.path.endsWith('/students')),
        isFalse,
      );
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Oak Grove'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Student directory'));
      await tester.pumpAndSettle();
      expect(find.text('Example Student'), findsOneWidget);
      await tester.tap(find.byTooltip('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to your workspace'), findsOneWidget);
      expect(find.text('Example Student'), findsNothing);
    },
  );
  test('held old-bearer success is denied after same-generation rotation without retry', () async {
    final started = Completer<void>();
    final reply = Completer<(int, Object?)>();
    final adapter = DirectoryAdapter((_) {
      started.complete();
      return reply.future;
    });
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
    final old = await session.access();
    final generation = session.generation;
    final pending = expectLater(directory.memberships(),
        failure(DirectoryFailureKind.signInRequired));
    await started.future;
    final rotated = await session.access(rejected: old);
    expect(session.generation, generation);
    expect(rotated.token, 'access-refresh');
    expect(session.isCurrent(old), isTrue);
    expect(session.isCurrentBearer(old), isFalse);
    reply.complete((200, [allowedSchool]));
    await pending;
    expect(adapter.requests, hasLength(1));
    expect(auth.refreshes, ['refresh-initial']);
  });

  test('held old-bearer 401 may retry once with already rotated current token', () async {
    final started = Completer<void>();
    final reply = Completer<(int, Object?)>();
    final adapter = DirectoryAdapter((r) {
      if (r.headers['Authorization'] == 'Bearer access-initial') {
        started.complete();
        return reply.future;
      }
      expect(r.headers['Authorization'], 'Bearer access-refresh');
      return (200, [allowedSchool]);
    });
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
    final old = await session.access();
    final pending = directory.memberships();
    await started.future;
    await session.access(rejected: old);
    reply.complete((401, null));
    expect((await pending).single.id, schoolId);
    expect(adapter.requests.map((r) => r.headers['Authorization']),
        ['Bearer access-initial', 'Bearer access-refresh']);
    expect(auth.refreshes, ['refresh-initial']);
  });

  test('held response after its bearer expiry is denied without automatic refresh', () async {
    session.dispose();
    var clock = now;
    session = WorkspaceSession(auth, MemoryVault(), now: () => clock);
    directory = SchoolDirectory(dio, session);
    final started = Completer<void>();
    final reply = Completer<(int, Object?)>();
    final adapter = DirectoryAdapter((_) {
      started.complete();
      return reply.future;
    });
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
    final lease = await session.access();
    final pending = expectLater(directory.memberships(),
        failure(DirectoryFailureKind.signInRequired));
    await started.future;
    clock = now.add(const Duration(seconds: 300));
    expect(session.isCurrent(lease), isTrue);
    expect(session.isCurrentBearer(lease), isFalse);
    reply.complete((200, [allowedSchool]));
    await pending;
    expect(adapter.requests, hasLength(1));
    expect(auth.refreshes, isEmpty);
  });

}
