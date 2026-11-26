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
}
