import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'academic_browse_test.dart'
    show
        firstClass,
        firstClassesPath,
        firstYear,
        firstId,
        secondYear,
        yearsPath;
import 'workspace_directory_test.dart'
    show DirectoryAdapter, allowedSchool, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const firstClassId = 'c6d4b6e2-9fab-45f3-b7cd-264d30f54a40';
const secondClassId = '7e433470-2966-42b9-b488-c2bf12ed87ae';
const firstRosterPath = '$firstClassesPath/$firstClassId/students';
const secondRosterPath = '$firstClassesPath/$secondClassId/students';
final secondCourse = {
  ...firstClass,
  'id': secondClassId,
  'label': 'Grade One East',
  'section': 'B',
};
final member = {
  ...allowedSchool,
  'permissions': ['academics.read', 'students.read'],
};

Map<String, String> studentAt(int i) {
  final n = i.toString().padLeft(3, '0');
  return {
    'id': 'fe44ee17-853f-4174-8fee-${n.padLeft(12, '0')}',
    'studentNumber': 'S-$n',
    'displayName': 'Synthetic student $n',
  };
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(member);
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

  Future<void> openClasses(
    WidgetTester tester,
    DirectoryAdapter adapter,
  ) async {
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
    await tester.tap(find.text('Year One'));
    await tester.pumpAndSettle();
  }

  test(
    'uses exact school, year, class and cursor; requires both permissions',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          yearsPath => (200, [firstYear, secondYear]),
          firstClassesPath => (200, [firstClass]),
          firstRosterPath =>
            r.queryParameters['after'] == null
                ? (200, List.generate(50, (i) => studentAt(i + 1)))
                : (200, [studentAt(51)]),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final years = await directory.academicYears(school);
      final course = (await directory.academicClasses(
        school,
        years.first,
      )).single;
      for (final rights in [
        ['academics.read'],
        ['students.read'],
        <String>[],
      ]) {
        final limited = SchoolMembership.fromJson({
          ...allowedSchool,
          'permissions': rights,
        });
        await expectLater(
          directory.classRoster(limited, years.first, course),
          failure(DirectoryFailureKind.forbidden),
        );
      }
      await expectLater(
        directory.classRoster(school, years.last, course),
        failure(DirectoryFailureKind.forbidden),
      );
      final another = SchoolMembership.fromJson({
        ...member,
        'id': '31830fa0-dd85-4ee2-8efa-989a76a6bd02',
        'slug': 'another-school',
      });
      await expectLater(
        directory.classRoster(another, years.first, course),
        failure(DirectoryFailureKind.forbidden),
      );
      await expectLater(
        directory.classRoster(school, years.first, course, after: '../'),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(adapter.requests, hasLength(2));

      final first = await directory.classRoster(school, years.first, course);
      final second = await directory.classRoster(
        school,
        years.first,
        course,
        after: first.next,
      );
      expect(first.next, 'S-050');
      expect(second.students.single.number, 'S-051');
      expect(second.next, isNull);
      final rosterRequests = adapter.requests.skip(2);
      expect(rosterRequests.map((r) => r.uri.toString()).toList(), [
        'https://api.example.test/api/v1/schools/$schoolId/academic-years/$firstId/classes/$firstClassId/students?limit=50',
        'https://api.example.test$firstRosterPath?limit=50&after=S-050',
      ]);
      for (final request in rosterRequests) {
        expect(request.method, 'GET');
        expect(request.headers['Authorization'], 'Bearer access-initial');
        expect(request.headers['Cache-Control'], 'no-store');
        expect(request.followRedirects, isFalse);
      }
    },
  );

  test(
    'roster IDs cannot cross a tenant even when tenant-local year ID matches',
    () async {
      const anotherId = '31830fa0-dd85-4ee2-8efa-989a76a6bd02';
      const anotherYearPath = '/api/v1/schools/$anotherId/academic-years';
      final another = SchoolMembership.fromJson({
        ...member,
        'id': anotherId,
        'slug': 'another-school',
      });
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          yearsPath || anotherYearPath => (200, [firstYear]),
          firstClassesPath => (200, [firstClass]),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final first = (await directory.academicYears(school)).single;
      final second = (await directory.academicYears(another)).single;
      final course = (await directory.academicClasses(school, first)).single;
      await expectLater(
        directory.classRoster(another, second, course),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, hasLength(3));
    },
  );

  testWidgets(
    'academics-only classes can be read without permitting roster requests',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          '/api/v1/me/schools' => (
            200,
            [
              {
                ...member,
                'permissions': ['academics.read'],
              },
            ],
          ),
          yearsPath => (200, [firstYear]),
          firstClassesPath => (200, [firstClass]),
          _ => (404, null),
        },
      );
      await openClasses(tester, adapter);
      expect(find.text('Class roster access not assigned.'), findsOneWidget);
      await tester.tap(find.text('Grade One'));
      await tester.pumpAndSettle();
      expect(
        adapter.requests.every((r) => !r.path.endsWith('/students')),
        isTrue,
      );
    },
  );

  testWidgets('class switch ignores late roster and shows empty state', (
    tester,
  ) async {
    final pending = Completer<(int, Object?)>();
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        '/api/v1/me/schools' => (200, [member]),
        yearsPath => (200, [firstYear]),
        firstClassesPath => (200, [firstClass, secondCourse]),
        firstRosterPath => pending.future,
        secondRosterPath => (200, []),
        _ => (404, null),
      },
    );
    await openClasses(tester, adapter);
    await tester.tap(find.text('Grade One'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Class roster'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(adapter.requests.any((r) => r.path == firstRosterPath), isTrue);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Grade One East'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Class roster'));
    await tester.pumpAndSettle();
    expect(find.text('No students are placed in this class.'), findsOneWidget);
    pending.complete((200, [studentAt(1)]));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic student 001'), findsNothing);
    expect(find.text('No students are placed in this class.'), findsOneWidget);
  });

  testWidgets(
    'load more retries network error and clears old students when access is revoked',
    (tester) async {
      var nextCalls = 0;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          '/api/v1/me/schools' => (200, [member]),
          yearsPath => (200, [firstYear]),
          firstClassesPath => (200, [firstClass]),
          firstRosterPath =>
            r.queryParameters['after'] == null
                ? (200, List.generate(50, (i) => studentAt(i + 1)))
                : (++nextCalls == 1 ? (503, null) : (403, null)),
          _ => (404, null),
        },
      );
      await openClasses(tester, adapter);
      await tester.tap(find.text('Grade One'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Class roster'));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic student 001'), findsOneWidget);
      final more = find.text('Load more students');
      await tester.scrollUntilVisible(more, 240);
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(find.text('More students could not be loaded.'), findsOneWidget);
      await tester.tap(find.text('Retry next page'));
      await tester.pumpAndSettle();
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Synthetic student 050'), findsNothing);
      expect(
        adapter.requests
            .where((r) => r.path == firstRosterPath)
            .map((r) => r.queryParameters['after']),
        [null, 'S-050', 'S-050'],
      );
    },
  );
}
