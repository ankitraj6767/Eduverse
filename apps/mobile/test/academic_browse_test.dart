import 'dart:async';
import 'dart:ui' show Size;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'workspace_directory_test.dart'
    show DirectoryAdapter, allowedSchool, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const firstId = '9da7cfea-653e-4451-8c66-2957e69e9738';
const secondId = 'cec86e7a-e872-4d2f-9c34-a77b47c428a2';
const otherSchoolId = 'bee3e01f-171e-4555-8ea3-97cfb8f37015';
const yearsPath = '/api/v1/schools/$schoolId/academic-years';
const firstClassesPath = '$yearsPath/$firstId/classes';
const secondClassesPath = '$yearsPath/$secondId/classes';
final membership = {
  ...allowedSchool,
  'permissions': ['academics.read'],
};
const firstYear = {
  'id': firstId,
  'label': 'Year One',
  'startsOn': '2028-02-29',
  'endsOn': '2029-02-28',
};
const secondYear = {
  'id': secondId,
  'label': 'Year Two',
  'startsOn': '2029-03-01',
  'endsOn': '2030-02-28',
};
const firstClass = {
  'id': 'c6d4b6e2-9fab-45f3-b7cd-264d30f54a40',
  'yearId': firstId,
  'label': 'Grade One',
  'section': 'A',
};
final secondClass = {
  ...firstClass,
  'id': '3501b5af-2a40-4f02-af7e-7242503a5a56',
  'yearId': secondId,
  'label': 'Grade Two',
  'section': 'B',
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(membership);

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

  test(
    'academics contract uses exact school/year paths, GET and access token',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          yearsPath => (200, [firstYear]),
          firstClassesPath => (200, [firstClass]),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await expectLater(
        directory.academicYears(school),
        failure(DirectoryFailureKind.signInRequired),
      );
      await signIn();
      final year = (await directory.academicYears(school)).single;
      expect(year.startsOn, DateTime.utc(2028, 2, 29));
      expect(year.endsOn, DateTime.utc(2029, 2, 28));
      final result = await directory.academicClasses(school, year);
      expect(result.single.label, 'Grade One');
      expect(result.single.section, 'A');
      expect(adapter.requests.map((r) => r.path), [
        yearsPath,
        firstClassesPath,
      ]);
      for (final request in adapter.requests) {
        expect(request.method, 'GET');
        expect(request.headers['Authorization'], 'Bearer access-initial');
        expect(request.headers['Cache-Control'], 'no-store');
        expect(request.followRedirects, isFalse);
      }
    },
  );

  test(
    'permissions are checked before traffic and year cannot move schools',
    () async {
      final adapter = DirectoryAdapter((_) => (200, [firstYear]));
      dio.httpClientAdapter = adapter;
      await signIn();
      final denied = SchoolMembership.fromJson(allowedSchool);
      await expectLater(
        directory.academicYears(denied),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, isEmpty);
      final year = (await directory.academicYears(school)).single;
      await expectLater(
        directory.academicClasses(denied, year),
        failure(DirectoryFailureKind.forbidden),
      );
      final otherSchool = SchoolMembership.fromJson({
        ...membership,
        'id': otherSchoolId,
        'slug': 'other-school',
      });
      await expectLater(
        directory.academicClasses(otherSchool, year),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests.single.path, yearsPath);
    },
  );

  test(
    'invalid calendar date, range, duplicate IDs and mismatched year fail closed',
    () async {
      await signIn();
      for (final body in [
        [
          {...firstYear, 'startsOn': '2027-02-29'},
        ],
        [
          {...firstYear, 'endsOn': '2028-02-28'},
        ],
        [firstYear, firstYear],
      ]) {
        dio.httpClientAdapter = DirectoryAdapter((_) => (200, body));
        await expectLater(
          directory.academicYears(school),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      dio.httpClientAdapter = DirectoryAdapter(
        (r) => r.path == yearsPath ? (200, [firstYear]) : (200, [secondClass]),
      );
      final year = (await directory.academicYears(school)).single;
      await expectLater(
        directory.academicClasses(school, year),
        failure(DirectoryFailureKind.invalidResponse),
      );
    },
  );

  test(
    'old academic response is discarded across a sign-out and new sign-in',
    () async {
      await signIn();
      final response = Completer<(int, Object?)>();
      final started = Completer<void>();
      dio.httpClientAdapter = DirectoryAdapter((_) {
        started.complete();
        return response.future;
      });
      final outcome = expectLater(
        directory.academicYears(school),
        failure(DirectoryFailureKind.signInRequired),
      );
      await started.future;
      await session.signOut();
      await session.signIn();
      response.complete((200, [firstYear]));
      await outcome;
    },
  );

  testWidgets(
    'accessible browse switches years without showing stale class data',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final pendingClass = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          '/api/v1/me/schools' => (200, [membership]),
          yearsPath => (200, [firstYear, secondYear]),
          firstClassesPath => pendingClass.future,
          secondClassesPath => (200, [secondClass]),
          _ => (404, null),
        },
      );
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
      await tester.tap(find.text('Academic years and classes'));
      await tester.pumpAndSettle();
      expect(find.text('Academic years'), findsOneWidget);
      await tester.tap(find.text('Year One'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(adapter.requests.any((r) => r.path == firstClassesPath), isTrue);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Year Two'));
      await tester.pumpAndSettle();
      expect(find.text('Grade Two'), findsOneWidget);
      pendingClass.complete((200, [firstClass]));
      await tester.pumpAndSettle();
      expect(find.text('Grade One'), findsNothing);
      expect(find.text('Section: B'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Grade Two'), findsNothing);
      expect(find.text('Sign in to your workspace'), findsOneWidget);
    },
  );
}
