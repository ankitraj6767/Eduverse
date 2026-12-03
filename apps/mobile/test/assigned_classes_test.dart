import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, DatePickerDialog, EditableText;

import 'academic_browse_test.dart' show firstId, secondId;
import 'class_attendance_test.dart'
    show
        day28,
        day29,
        entry,
        projection28,
        projection29,
        pickFirstAttendanceDay;
import 'class_roster_test.dart'
    show
        firstClassId,
        firstRosterPath,
        secondClassId,
        secondRosterPath,
        studentAt;
import 'workspace_directory_test.dart'
    show DirectoryAdapter, allowedSchool, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const myClassesPath = '/api/v1/schools/$schoolId/my-classes';
const membershipPath = '/api/v1/me/schools';
final staffMember = {...allowedSchool, 'permissions': <String>[]};
const firstAssignment = {
  'yearId': firstId,
  'yearLabel': 'Assigned year',
  'startsOn': day28,
  'endsOn': day29,
  'classId': firstClassId,
  'label': 'My assigned Grade One',
  'section': 'A',
  'attendanceAvailable': true,
  'canMarkAttendance': true,
};
final secondAssignment = {
  ...firstAssignment,
  'classId': secondClassId,
  'label': 'My assigned Grade Two',
  'section': 'B',
  'attendanceAvailable': false,
  'canMarkAttendance': false,
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(staffMember);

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

  Future<void> openMyClasses(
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
    expect(find.text('Access not assigned to your account.'), findsNWidgets(2));
    await tester.tap(find.text('My classes'));
    await tester.pumpAndSettle();
  }

  test(
    'GET assigned classes and exact recorded roster/attendance scope with no broad permissions',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          myClassesPath => (200, [firstAssignment]),
          firstRosterPath => (200, [studentAt(5)]),
          projection28 => (200, [entry(5, status: 'LATE', revision: 2)]),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await expectLater(
        directory.myClasses(school),
        failure(DirectoryFailureKind.signInRequired),
      );
      await signIn();
      expect(school.permissions, isEmpty);
      final assigned = (await directory.myClasses(school)).single;
      expect(assigned.label, 'My assigned Grade One');
      expect(assigned.yearId, firstId);
      expect(assigned.startsOn, DateTime.utc(2028, 2, 28));
      expect(assigned.canMarkAttendance, isTrue);
      final roster = await directory.assignedClassRoster(
        school,
        assigned,
        after: 'S-004',
      );
      final attendance = await directory.assignedClassAttendance(
        school,
        assigned,
        DateTime(2028, 2, 28, 15),
      );
      expect(roster.students.single.displayName, 'Synthetic student 005');
      expect(attendance.entries.single.status, AttendanceStatus.late);
      expect(adapter.requests.map((r) => r.path), [
        myClassesPath,
        firstRosterPath,
        projection28,
      ]);
      expect(adapter.requests[1].queryParameters, {
        'limit': 50,
        'after': 'S-004',
      });
      expect(adapter.requests[2].queryParameters, {'limit': 50});
      for (final request in adapter.requests) {
        expect(request.method, 'GET');
        expect(request.headers['Authorization'], 'Bearer access-initial');
        expect(request.followRedirects, isFalse);
      }
    },
  );

  test(
    'invalid assignment wire fields, duplicate scope and inconsistent dates fail closed',
    () async {
      await signIn();
      for (final rows in [
        [
          {...firstAssignment, 'classId': 'unsafe/path'},
        ],
        [
          {...firstAssignment, 'attendanceAvailable': 'true'},
        ],
        [
          {...firstAssignment, 'attendanceAvailable': false},
        ],
        [
          {...firstAssignment, 'startsOn': '2028-01-50'},
        ],
        [firstAssignment, firstAssignment],
        [
          firstAssignment,
          {...secondAssignment, 'endsOn': '2028-03-01'},
        ],
      ]) {
        dio.httpClientAdapter = DirectoryAdapter((_) => (200, rows));
        await expectLater(
          directory.myClasses(school),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      dio.httpClientAdapter = DirectoryAdapter(
        (_) => (
          200,
          [
            firstAssignment,
            {...firstAssignment, 'yearId': secondId},
          ],
        ),
      );
      expect(await directory.myClasses(school), hasLength(2));
    },
  );

  test(
    'forbids tenant mismatch, disabled attendance and selections from a prior account session',
    () async {
      final adapter = DirectoryAdapter((_) => (200, [secondAssignment]));
      dio.httpClientAdapter = adapter;
      await signIn();
      final assigned = (await directory.myClasses(school)).single;
      final other = SchoolMembership.fromJson({
        ...staffMember,
        'id': 'd5e1a489-c304-4f3b-87b7-89fafcf0e9ed',
      });
      await expectLater(
        directory.assignedClassRoster(other, assigned),
        failure(DirectoryFailureKind.forbidden),
      );
      await expectLater(
        directory.assignedClassAttendance(
          school,
          assigned,
          DateTime(2028, 2, 28),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      final unrelatedDirectory = SchoolDirectory(dio, session);
      await expectLater(
        unrelatedDirectory.assignedClassRoster(school, assigned),
        failure(DirectoryFailureKind.forbidden),
      );
      await session.signOut();
      await session.signIn();
      await expectLater(
        directory.assignedClassRoster(school, assigned),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests.single.path, myClassesPath);
    },
  );

  testWidgets(
    'first attendance requires an explicit school date before any read',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [staffMember]),
          myClassesPath => (200, [firstAssignment]),
          projection28 => (200, [entry(8, status: 'ABSENT', revision: 1)]),
          projection29 => (200, [entry(9, status: 'LATE', revision: 2)]),
          _ => (404, null),
        },
      );
      await openMyClasses(tester, adapter);
      await tester.tap(find.text('My assigned Grade One'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Class attendance'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Choose date'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        myClassesPath,
      ]);

      // Even a calendar date valid in the locale must fit this academic year.
      await tester.enterText(find.byType(EditableText), '02/27/2028');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        myClassesPath,
      ]);

      await tester.enterText(find.byType(EditableText), '02/29/2028');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        myClassesPath,
        myClassesPath,
        projection29,
      ]);
      expect(find.text('Synthetic student 009'), findsOneWidget);
      expect(find.text('Synthetic student 008'), findsNothing);
      expect(find.textContaining('Feb 29'), findsOneWidget);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'read-only class assignments can see marks but cannot open marking',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [staffMember]),
          myClassesPath => (
            200,
            [
              {...firstAssignment, 'canMarkAttendance': false},
            ],
          ),
          projection28 => (200, [entry(8, status: 'LATE', revision: 1)]),
          _ => (404, null),
        },
      );
      await openMyClasses(tester, adapter);
      await tester.tap(find.text('My assigned Grade One'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Class attendance'));
      await tester.pumpAndSettle();
      await pickFirstAttendanceDay(tester, '28');
      expect(find.text('Synthetic student 008'), findsOneWidget);
      expect(find.text('Attendance: Late'), findsOneWidget);
      expect(find.textContaining('Mark attendance'), findsNothing);
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        myClassesPath,
        myClassesPath,
        projection28,
      ]);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'My Classes clears ordinary marks when its exact assignment is removed',
    (tester) async {
      var removed = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [staffMember]),
          myClassesPath => (
            200,
            removed ? [secondAssignment] : [firstAssignment],
          ),
          // The dated roster is independently readable; do not use it as a
          // fallback after losing the selected My Classes assignment.
          projection28 => (200, [entry(8, status: 'LATE', revision: 1)]),
          _ => (404, null),
        },
      );
      await openMyClasses(tester, adapter);
      await tester.tap(find.text('My assigned Grade One'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Class attendance'));
      await tester.pumpAndSettle();
      await pickFirstAttendanceDay(tester, '28');
      expect(find.text('Synthetic student 008'), findsOneWidget);
      expect(find.text('Attendance: Late'), findsOneWidget);
      final before = adapter.requests.length;
      removed = true;
      final refresh = find.text('Refresh official attendance');
      await tester.ensureVisible(refresh);
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      expect(
        find.text('Attendance access is no longer available.'),
        findsOneWidget,
      );
      expect(find.text('Synthetic student 008'), findsNothing);
      expect(find.text('Attendance: Late'), findsNothing);
      expect(find.text('No students are placed in this class.'), findsNothing);
      expect(
        adapter.requests.skip(before).map((r) => (r.method, r.path)),
        [('GET', myClassesPath)],
      );
    },
  );

  test(
    'ordinary assigned reads require complete fresh availability and a current epoch',
    () async {
      var state = 'ready';
      final pending = Completer<(int, Object?)>();
      final started = Completer<void>();
      final adapter = DirectoryAdapter((r) {
        if (r.path == myClassesPath) {
          return switch (state) {
            'disabled' => (200, [
              {
                ...firstAssignment,
                'attendanceAvailable': false,
                'canMarkAttendance': false,
              },
            ]),
            'partial' => (206, [firstAssignment]),
            _ => (200, [firstAssignment]),
          };
        }
        if (r.path == projection28) {
          started.complete();
          return pending.future;
        }
        return (404, null);
      });
      dio.httpClientAdapter = adapter;
      await signIn();
      final selection = (await directory.myClasses(school)).single;
      final day = DateTime.utc(2028, 2, 28);
      state = 'disabled';
      await expectLater(
        directory.currentAssignedClassAttendance(school, selection, day),
        failure(DirectoryFailureKind.forbidden),
      );
      state = 'partial';
      await expectLater(
        directory.currentAssignedClassAttendance(school, selection, day),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(adapter.requests.map((r) => r.path), [
        myClassesPath,
        myClassesPath,
        myClassesPath,
      ]);

      state = 'ready';
      final task = expectLater(
        directory.currentAssignedClassAttendance(school, selection, day),
        failure(DirectoryFailureKind.signInRequired),
      );
      await started.future;
      session.suspendProtectedReads();
      pending.complete((200, [entry(8, status: 'LATE', revision: 1)]));
      await task;
      expect(adapter.requests.skip(3).map((r) => (r.method, r.path)), [
        ('GET', myClassesPath),
        ('GET', projection28),
      ]);
    },
  );

  testWidgets(
    'changing classes cancels pending roster; disabled attendance sends no request',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [staffMember]),
          myClassesPath => (200, [firstAssignment, secondAssignment]),
          firstRosterPath => pending.future,
          secondRosterPath => (200, [studentAt(11)]),
          _ => (404, null),
        },
      );
      await openMyClasses(tester, adapter);
      await tester.tap(find.text('My assigned Grade One'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Class roster'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      final request = adapter.requests.last;
      expect(request.path, firstRosterPath);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(request.cancelToken?.isCancelled, isTrue);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('My assigned Grade Two'));
      await tester.pumpAndSettle();
      expect(
        find.text('Attendance is disabled for this class.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Class attendance'));
      await tester.pumpAndSettle();
      expect(
        adapter.requests.every((r) => !r.path.contains('/attendance/')),
        isTrue,
      );
      await tester.tap(find.text('Class roster'));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic student 011'), findsOneWidget);
      pending.complete((200, [studentAt(10)]));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic student 010'), findsNothing);
    },
  );

  testWidgets(
    'resume dismisses only the old workspace attendance dialog before choosing a different school',
    (tester) async {
      const otherSchoolId = '1cb2f973-f312-4234-b392-cd2a7ff69c6a';
      final otherAssignmentPath = myClassesPath.replaceFirst(
        schoolId,
        otherSchoolId,
      );
      final otherProjectionPath = projection29.replaceFirst(
        schoolId,
        otherSchoolId,
      );
      final otherSchool = {
        ...staffMember,
        'id': otherSchoolId,
        'slug': 'birch-academy',
        'displayName': 'Birch Academy',
      };
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [staffMember, otherSchool]),
          myClassesPath => (200, [firstAssignment]),
          _ when r.path == otherAssignmentPath => (
            200,
            [
              {
                ...firstAssignment,
                'label': 'Birch assigned class',
                'canMarkAttendance': false,
              },
            ],
          ),
          _ when r.path == otherProjectionPath => (
            200,
            [entry(9, status: 'LATE', revision: 2)],
          ),
          _ => (404, null),
        },
      );
      await openMyClasses(tester, adapter);
      await tester.tap(find.text('My assigned Grade One'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Class attendance'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose date'));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
      expect(
        adapter.requests.where((r) => r.path.contains('/attendance/')),
        isEmpty,
      );

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsNothing);
      expect(find.text('Birch Academy'), findsOneWidget);
      expect(
        adapter.requests.where((r) => r.path.contains('/attendance/')),
        isEmpty,
      );
      await tester.tap(find.text('Birch Academy'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('My classes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Birch assigned class'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Class attendance'));
      await tester.pumpAndSettle();
      await pickFirstAttendanceDay(tester, '29');
      await tester.pumpAndSettle();
      expect(find.text('Synthetic student 009'), findsOneWidget);
      expect(
        adapter.requests
            .where((r) => r.path.contains('/attendance/'))
            .map((r) => r.path),
        [otherProjectionPath],
      );
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets('empty assignment state and server policy errors are distinct', (
    tester,
  ) async {
    var blocked = false;
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        membershipPath => (200, [staffMember]),
        myClassesPath => blocked ? (403, null) : (200, []),
        _ => (404, null),
      },
    );
    await openMyClasses(tester, adapter);
    expect(
      find.text('No classes are assigned to your account at this school.'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    blocked = true;
    await tester.tap(find.text('My classes'));
    await tester.pumpAndSettle();
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(
      find.text('No classes are assigned to your account at this school.'),
      findsNothing,
    );
  });
}
