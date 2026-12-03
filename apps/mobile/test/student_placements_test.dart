import 'dart:async';
import 'dart:ui' show Size;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'academic_browse_test.dart'
    show firstYear, firstClass, yearsPath, firstClassesPath, firstId;
import 'assigned_classes_test.dart' show firstAssignment, myClassesPath;
import 'class_roster_test.dart'
    show firstClassId, firstRosterPath, member, studentAt;
import 'workspace_directory_test.dart'
    show DirectoryAdapter, allowedSchool, restrictedSchool, schoolId, failure;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _memberships = '/api/v1/me/schools';
const _students = '/api/v1/schools/$schoolId/students';
final _student = studentAt(1);
final _secondStudent = studentAt(2);
final _placementPath = '$_students/${_student['id']}/placements';
final _secondPath = '$_students/${_secondStudent['id']}/placements';
const _entry = {
  'yearId': firstId,
  'yearLabel': 'Transition year',
  'startsOn': '2028-02-29',
  'endsOn': '2028-12-31',
  'classId': firstClassId,
  'classLabel': 'Senior primary',
  'section': 'East',
};
final _older = {
  ..._entry,
  'yearId': '39d5232e-2090-49ec-b04d-00dac69ce903',
  'classId': 'c322ca4f-dbb2-4aa8-bf0a-aa9cc2fc2679',
  'yearLabel': 'Previous year',
  'startsOn': '2027-02-28',
  'endsOn': '2027-12-31',
  'classLabel': 'Junior primary',
  'section': 'West',
};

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

  Future<void> openDirectory(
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
    await tester.tap(find.text('Student directory'));
    await tester.pumpAndSettle();
  }

  test(
    'uses exact authorized school and student path and reads newest first',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _students => (200, [_student]),
          _ when r.path == _placementPath => (200, [_entry, _older]),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final link = (await directory.students(
        school,
      )).students.single.placement!;
      final records = await directory.studentPlacements(school, link);
      expect(link.displayName, _student['displayName']);
      expect(records.map((r) => r.yearLabel), [
        'Transition year',
        'Previous year',
      ]);
      expect(records.first.startsOn, DateTime.utc(2028, 2, 29));
      expect(records.first.classLabel, 'Senior primary');
      expect(records.last.section, 'West');
      final request = adapter.requests.last;
      expect(request.path, _placementPath);
      expect(request.method, 'GET');
      expect(request.headers['Authorization'], 'Bearer access-initial');
      expect(request.headers['Cache-Control'], 'no-store');
      expect(request.followRedirects, isFalse);
      expect(request.queryParameters, isEmpty);
      expect(request.data, isNull);
    },
  );

  test(
    'roster reads do not issue placement links, even with both permissions',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _students || firstRosterPath => (200, [_student]),
          yearsPath => (200, [firstYear]),
          firstClassesPath => (200, [firstClass]),
          myClassesPath => (200, [firstAssignment]),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final year = (await directory.academicYears(school)).single;
      final course = (await directory.academicClasses(school, year)).single;
      final assigned = (await directory.myClasses(school)).single;
      final broad = await directory.classRoster(school, year, course);
      final scoped = await directory.assignedClassRoster(school, assigned);
      expect(broad.students.single.placement, isNull);
      expect(scoped.students.single.placement, isNull);
      final restricted = SchoolMembership.fromJson(allowedSchool);
      expect(
        (await directory.students(restricted)).students.single.placement,
        isNull,
      );
    },
  );

  test('invalid links are rejected before requesting history', () async {
    final adapter = DirectoryAdapter((_) => (200, [_student]));
    dio.httpClientAdapter = adapter;
    await signIn();
    final link = (await directory.students(school)).students.single.placement!;
    final forbidden = failure(DirectoryFailureKind.forbidden);
    final noAcademics = SchoolMembership.fromJson(allowedSchool);
    final noStudents = SchoolMembership.fromJson({
      ...allowedSchool,
      'permissions': ['academics.read'],
    });
    final other = SchoolMembership.fromJson({
      ...restrictedSchool,
      'permissions': ['academics.read', 'students.read'],
    });
    for (final member in [noAcademics, noStudents, other]) {
      await expectLater(directory.studentPlacements(member, link), forbidden);
    }
    await expectLater(
      SchoolDirectory(dio, session).studentPlacements(school, link),
      forbidden,
    );
    session.suspendProtectedReads();
    await expectLater(directory.studentPlacements(school, link), forbidden);
    expect(adapter.requests, hasLength(1));
  });

  test(
    'invalid dates, IDs, duplicate class or year and result ordering fail closed',
    () async {
      await signIn();
      dio.httpClientAdapter = DirectoryAdapter((_) => (200, [_student]));
      final link = (await directory.students(
        school,
      )).students.single.placement!;
      final invalid = failure(DirectoryFailureKind.invalidResponse);
      for (final reply in [
        [_older, _entry],
        [_entry, _entry],
        [
          _entry,
          {..._older, 'classId': firstClassId},
        ],
        [
          {..._entry, 'classId': 'not-an-id'},
        ],
        [
          {..._entry, 'endsOn': '2028-02-28'},
        ],
        [
          {..._entry, 'startsOn': '2027-02-29'},
        ],
        List.filled(101, _entry),
      ]) {
        dio.httpClientAdapter = DirectoryAdapter((_) => (200, reply));
        await expectLater(directory.studentPlacements(school, link), invalid);
      }
    },
  );

  testWidgets(
    'directory remains available with no history for students.read alone',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) =>
            r.path == _memberships ? (200, [allowedSchool]) : (200, [_student]),
      );
      await openDirectory(tester, adapter);
      expect(find.text('Synthetic student 001'), findsOneWidget);
      expect(find.textContaining('View placement history'), findsNothing);
      await tester.tap(find.text('Synthetic student 001'));
      await tester.pumpAndSettle();
      expect(adapter.requests.map((r) => r.path), [
        _memberships,
        _memberships,
        _students,
        _memberships,
      ]);
    },
  );

  testWidgets(
    'shows history at large text, and refresh removes rows on revocation',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 650);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _memberships => (200, [member]),
          _students => (200, [_student]),
          _ when r.path == _placementPath && !revoked => (
            200,
            [_entry, _older],
          ),
          _ => (403, null),
        },
      );
      await openDirectory(tester, adapter);
      expect(find.textContaining('View placement history'), findsOneWidget);
      await tester.tap(find.text('Synthetic student 001'));
      await tester.pumpAndSettle();
      expect(find.text('Placement history'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Senior primary · Section East').hitTestable(),
        100,
      );
      expect(find.text('Senior primary · Section East'), findsOneWidget);
      expect(find.textContaining('Academic year dates:'), findsWidgets);
      expect(find.textContaining('not enrollment periods'), findsOneWidget);
      expect(find.textContaining('February 29, 2028'), findsOneWidget);
      final older = find.text('Previous year').hitTestable();
      await tester.scrollUntilVisible(older, 130);
      expect(find.text('Junior primary · Section West'), findsOneWidget);
      expect(find.text(firstClassId), findsNothing);
      revoked = true;
      final refresh = find.text('Refresh placement history').hitTestable();
      await tester.scrollUntilVisible(refresh, -130);
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Senior primary · Section East'), findsNothing);
      expect(find.text('Synthetic student 001'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'changes student without stale history and shows the empty state',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _memberships => (200, [member]),
          _students => (200, [_student, _secondStudent]),
          _ when r.path == _placementPath => pending.future,
          _ when r.path == _secondPath => (200, []),
          _ => (404, null),
        },
      );
      await openDirectory(tester, adapter);
      await tester.tap(find.text('Synthetic student 001'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      final request = adapter.requests.last;
      expect(request.path, _placementPath);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(request.cancelToken?.isCancelled, isTrue);
      await tester.tap(find.text('Synthetic student 002'));
      await tester.pumpAndSettle();
      pending.complete((200, [_entry]));
      await tester.pumpAndSettle();
      expect(adapter.requests.last.path, _secondPath);
      expect(
        find.text('No placements are recorded for this student.'),
        findsOneWidget,
      );
      expect(find.text('Senior primary · Section East'), findsNothing);
      expect(find.textContaining('Synthetic student 002'), findsOneWidget);
    },
  );
}
