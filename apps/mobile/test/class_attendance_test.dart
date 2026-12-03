import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show EditableText;

import 'academic_browse_test.dart'
    show firstClassesPath, firstYear, firstClass, yearsPath;
import 'class_roster_test.dart' show firstClassId, member, studentAt;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const day28 = '2028-02-28';
const day29 = '2028-02-29';
const projection28 = '$firstClassesPath/$firstClassId/attendance/$day28/roster';
const projection29 = '$firstClassesPath/$firstClassId/attendance/$day29/roster';
final attendanceYear = {...firstYear, 'startsOn': day28, 'endsOn': day29};
final attendanceMember = {
  ...member,
  'permissions': ['academics.read', 'students.read', 'attendance.read'],
};

Map<String, Object?> entry(int i, {String? status, int? revision}) {
  final student = studentAt(i);
  return {
    'studentId': student['id'],
    'studentNumber': student['studentNumber'],
    'displayName': student['displayName'],
    'status': status,
    'revision': revision,
  };
}

/// First selection intentionally requires an explicit, localized date.
Future<void> pickFirstAttendanceDay(WidgetTester tester, String day) async {
  await tester.tap(find.text('Choose date'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(EditableText), '02/$day/2028');
  await tester.tap(find.text('OK'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(attendanceMember);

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

  Future<(AcademicYear, AcademicClass)> schoolClass() async {
    final year = (await directory.academicYears(school)).single;
    final course = (await directory.academicClasses(school, year)).single;
    return (year, course);
  }

  Future<void> openClass(WidgetTester tester, DirectoryAdapter adapter) async {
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
    for (final label in [
      'Oak Grove',
      'Academic years and classes',
      'Year One',
      'Grade One',
    ]) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
  }

  Future<void> pick(
    WidgetTester tester,
    String day, {
    bool changing = false,
  }) async {
    if (!changing) {
      await pickFirstAttendanceDay(tester, day);
      return;
    }
    await tester.tap(find.textContaining('Change date:'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text(day));
    await tester.pump();
    await tester.tap(find.text('OK'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  test(
    'reads projected names and nullable marks with exact date and student-number cursor',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          yearsPath => (200, [attendanceYear]),
          firstClassesPath => (200, [firstClass]),
          projection29 =>
            r.queryParameters['after'] == null
                ? (
                    200,
                    List.generate(
                      50,
                      (i) => entry(
                        i + 1,
                        status: i == 0 ? 'ABSENT' : null,
                        revision: i == 0 ? 1 : null,
                      ),
                    ),
                  )
                : (200, [entry(51, status: 'PRESENT', revision: 2)]),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final (year, course) = await schoolClass();
      final day = DateTime(2028, 2, 29, 20, 31);
      final first = await directory.classAttendance(school, year, course, day);
      expect(first.next, 'S-050');
      expect(first.entries.first.status, AttendanceStatus.absent);
      expect(first.entries[1].status, isNull);
      expect(first.entries.first.displayName, 'Synthetic student 001');
      final last = await directory.classAttendance(
        school,
        year,
        course,
        day,
        after: first.next,
      );
      expect(last.next, isNull);
      expect(last.entries.single.status, AttendanceStatus.present);
      for (final request in adapter.requests.skip(2)) {
        expect(request.method, 'GET');
        expect(request.path, projection29);
        expect(request.queryParameters['limit'], 50);
        expect(request.headers['Authorization'], 'Bearer access-initial');
        expect(request.headers['Cache-Control'], 'no-store');
        expect(request.followRedirects, isFalse);
      }
      expect(adapter.requests.last.queryParameters['after'], 'S-050');
    },
  );

  test(
    'rejects unavailable permissions and scope and trusts server 400 on date bounds',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          yearsPath => (200, [attendanceYear]),
          firstClassesPath => (200, [firstClass]),
          projection28 => (400, null),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final (year, course) = await schoolClass();
      final day = DateTime.utc(2028, 2, 28);
      for (final rights in [
        ['academics.read', 'students.read'],
        ['academics.read', 'attendance.read'],
        ['students.read', 'attendance.read'],
      ]) {
        final limited = SchoolMembership.fromJson({
          ...member,
          'permissions': rights,
        });
        await expectLater(
          directory.classAttendance(limited, year, course, day),
          failure(DirectoryFailureKind.forbidden),
        );
      }
      final otherTenant = SchoolMembership.fromJson({
        ...attendanceMember,
        'id': '7fc4f733-d977-4eed-8bd0-cc5f52654e6b',
      });
      await expectLater(
        directory.classAttendance(otherTenant, year, course, day),
        failure(DirectoryFailureKind.forbidden),
      );
      await expectLater(
        directory.classAttendance(
          school,
          year,
          course,
          DateTime.utc(2028, 3, 1),
        ),
        failure(DirectoryFailureKind.invalidDate),
      );
      await expectLater(
        directory.classAttendance(school, year, course, day, after: 'x/y'),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(adapter.requests, hasLength(2));
      await expectLater(
        directory.classAttendance(school, year, course, day),
        failure(DirectoryFailureKind.invalidDate),
      );
      expect(adapter.requests.last.path, projection28);
    },
  );

  test(
    'fails closed for unknown status, missing pair fields, bad revision and duplicates',
    () async {
      late List<Map<String, Object?>> rows;
      dio.httpClientAdapter = DirectoryAdapter(
        (r) => switch (r.path) {
          yearsPath => (200, [attendanceYear]),
          firstClassesPath => (200, [firstClass]),
          projection28 => (200, rows),
          _ => (404, null),
        },
      );
      await signIn();
      final (year, course) = await schoolClass();
      for (final bad in [
        [entry(1, status: 'UNKNOWN', revision: 1)],
        [entry(1, status: 'PRESENT')],
        [entry(1, revision: 1)],
        [entry(1, status: 'ABSENT', revision: 0)],
        [entry(1)..remove('status')],
        [entry(1), entry(1)],
      ]) {
        rows = bad;
        await expectLater(
          directory.classAttendance(
            school,
            year,
            course,
            DateTime.utc(2028, 2, 28),
          ),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
    },
  );

  testWidgets(
    'without attendance.read, the attendance tool cannot send an API request',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          '/api/v1/me/schools' => (200, [member]),
          yearsPath => (200, [attendanceYear]),
          firstClassesPath => (200, [firstClass]),
          _ => (404, null),
        },
      );
      await openClass(tester, adapter);
      await tester.tap(find.text('Class attendance'));
      await tester.pumpAndSettle();
      expect(find.text('Choose date'), findsNothing);
      expect(
        adapter.requests.every((r) => !r.path.contains('/attendance/')),
        isTrue,
      );
    },
  );

  testWidgets(
    'switching date suppresses late rows and distinguishes absent from not marked',
    (tester) async {
      final old = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          '/api/v1/me/schools' => (200, [attendanceMember]),
          yearsPath => (200, [attendanceYear]),
          firstClassesPath => (200, [firstClass]),
          projection28 => old.future,
          projection29 => (
            200,
            [entry(2), entry(3, status: 'ABSENT', revision: 1)],
          ),
          _ => (404, null),
        },
      );
      await openClass(tester, adapter);
      await tester.tap(find.text('Class attendance'));
      await tester.pumpAndSettle();
      await pick(tester, '28');
      expect(adapter.requests.any((r) => r.path == projection28), isTrue);
      await pick(tester, '29', changing: true);
      await tester.pumpAndSettle();
      expect(find.text('Attendance: Not marked'), findsOneWidget);
      expect(find.text('Attendance: Absent'), findsOneWidget);
      expect(find.text('Students in this roster: 2'), findsOneWidget);
      expect(find.text(studentAt(2)['id']!), findsNothing);
      old.complete((200, [entry(1, status: 'PRESENT', revision: 1)]));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic student 001'), findsNothing);
      await tester.tap(find.byTooltip('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic student 003'), findsNothing);
      expect(find.text('Sign in to your workspace'), findsOneWidget);
    },
  );

  testWidgets(
    'ordinary read-only roster refreshes the same selected date without writing',
    (tester) async {
      var marked = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          '/api/v1/me/schools' => (200, [attendanceMember]),
          yearsPath => (200, [attendanceYear]),
          firstClassesPath => (200, [firstClass]),
          projection28 => (
            200,
            [marked ? entry(1, status: 'PRESENT', revision: 1) : entry(1)],
          ),
          _ => (404, null),
        },
      );
      await openClass(tester, adapter);
      await tester.tap(find.text('Class attendance'));
      await tester.pumpAndSettle();
      expect(find.text('Refresh official attendance'), findsNothing);
      await pick(tester, '28');
      await tester.pumpAndSettle();
      expect(find.text('Attendance: Not marked'), findsOneWidget);
      final refresh = find.text('Refresh official attendance');
      expect(refresh, findsOneWidget);
      marked = true;
      await tester.ensureVisible(refresh);
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      expect(find.text('Attendance: Present'), findsOneWidget);
      expect(find.text('Attendance: Not marked'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path == projection28),
        hasLength(2),
      );
      expect(adapter.requests.last.queryParameters, {'limit': 50});
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'incomplete official roster never becomes an empty or substituted exact page',
    (tester) async {
      var mode = 0;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          '/api/v1/me/schools' => (200, [attendanceMember]),
          yearsPath => (200, [attendanceYear]),
          firstClassesPath => (200, [firstClass]),
          projection28 when mode == 1 => (206, []),
          projection28 when mode == 2 => (
            200,
            [entry(2, status: 'ABSENT', revision: 1)],
          ),
          projection28 when mode == 3 => (
            200,
            [entry(3, status: 'LATE', revision: 1)],
          ),
          projection28 => (200, [entry(1, status: 'PRESENT', revision: 1)]),
          _ => (404, null),
        },
      );
      dio.interceptors.add(
        InterceptorsWrapper(
          onResponse: (response, handler) {
            if (mode == 2 && response.requestOptions.path == projection28) {
              response.headers.set('Content-Range', 'items 0-0/2');
            }
            handler.next(response);
          },
        ),
      );
      await openClass(tester, adapter);
      await tester.tap(find.text('Class attendance'));
      await tester.pumpAndSettle();
      await pick(tester, '28');
      await tester.pumpAndSettle();
      expect(find.text('Attendance: Present'), findsOneWidget);
      final refresh = find.text('Refresh official attendance');
      await tester.ensureVisible(refresh);

      mode = 1;
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      final retry = find.text('Try again');
      expect(find.text('Class attendance could not be loaded.'), findsOneWidget);
      expect(find.text('No students are placed in this class.'), findsNothing);
      expect(find.text('Attendance: Present'), findsNothing);

      mode = 2;
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.text('Class attendance could not be loaded.'), findsOneWidget);
      expect(find.text('Synthetic student 002'), findsNothing);
      expect(find.text('Attendance: Absent'), findsNothing);

      mode = 3;
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.text('Attendance: Late'), findsOneWidget);
      expect(find.text('Attendance: Present'), findsNothing);
      expect(find.text('Attendance: Absent'), findsNothing);
      final exact = adapter.requests.where((r) => r.path == projection28);
      expect(exact, hasLength(4));
      expect(
        exact.map((r) => r.headers['Authorization']),
        everyElement('Bearer access-initial'),
      );
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'unmarked roster filter is local, preserves counts and resets on date change',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          '/api/v1/me/schools' => (200, [attendanceMember]),
          yearsPath => (200, [attendanceYear]),
          firstClassesPath => (200, [firstClass]),
          projection28 => (
            200,
            [entry(1), entry(2, status: 'ABSENT', revision: 1)],
          ),
          projection29 => (200, [entry(3, status: 'EXCUSED', revision: 1)]),
          _ => (404, null),
        },
      );
      await openClass(tester, adapter);
      await tester.tap(find.text('Class attendance'));
      await tester.pumpAndSettle();
      await pick(tester, '28');
      await tester.pumpAndSettle();
      final filter = find.text('Show only unmarked students');
      final before = adapter.requests.length;
      expect(find.text('Attendance: Absent'), findsOneWidget);
      await tester.ensureVisible(filter);
      await tester.tap(filter);
      await tester.pumpAndSettle();
      expect(find.text('Attendance: Absent'), findsNothing);
      expect(find.text('Attendance: Not marked'), findsOneWidget);
      expect(find.text('Absent: 1'), findsOneWidget);
      expect(find.textContaining('loaded records only'), findsOneWidget);
      expect(adapter.requests, hasLength(before));

      await tester.ensureVisible(find.textContaining('Change date:'));
      await pick(tester, '29', changing: true);
      await tester.pumpAndSettle();
      expect(find.text('Attendance: Excused'), findsOneWidget);
      expect(find.textContaining('loaded records only'), findsNothing);
      expect(adapter.requests, hasLength(before + 1));
      expect(adapter.requests.last.path, projection29);
      await tester.ensureVisible(filter);
      await tester.tap(filter);
      await tester.pumpAndSettle();
      expect(find.text('Attendance: Excused'), findsNothing);
      expect(
        find.text('No unmarked students among the loaded records.'),
        findsOneWidget,
      );
      expect(adapter.requests, hasLength(before + 1));
    },
  );

  testWidgets(
    'a server-rejected date shows a recoverable error and empty class is distinct',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          '/api/v1/me/schools' => (200, [attendanceMember]),
          yearsPath => (200, [attendanceYear]),
          firstClassesPath => (200, [firstClass]),
          projection28 => (400, null),
          projection29 => (200, []),
          _ => (404, null),
        },
      );
      await openClass(tester, adapter);
      await tester.tap(find.text('Class attendance'));
      await tester.pumpAndSettle();
      await pick(tester, '28');
      await tester.pumpAndSettle();
      expect(
        find.text('This date is not available for this academic year.'),
        findsOneWidget,
      );
      expect(find.text('Choose another date'), findsOneWidget);
      await pick(tester, '29', changing: true);
      await tester.pumpAndSettle();
      expect(
        find.text('No students are placed in this class.'),
        findsOneWidget,
      );
    },
  );
}
