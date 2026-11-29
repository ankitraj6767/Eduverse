import 'dart:async';
import 'dart:ui' show Size;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assigned_classes_test.dart'
    show firstAssignment, myClassesPath, secondAssignment, staffMember;
import 'class_roster_test.dart' show firstClassId;
import 'academic_browse_test.dart' show firstId;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const schoolClasses =
    '/api/v1/schools/$schoolId/academic-years/$firstId/classes/$firstClassId';
const termsPath = '$schoolClasses/timetable-terms';
const firstTermId = '738620a4-e0d8-4ce0-bc86-d50771235873';
const nextTermId = 'a9e6e0e3-87a9-4e72-b0f4-a1e5a13e2444';
const firstTable = '$schoolClasses/terms/$firstTermId/timetable';
const nextTable = '$schoolClasses/terms/$nextTermId/timetable';
const earlyTerm = {
  'id': firstTermId,
  'label': 'Early term',
  'startsOn': '2028-02-28',
  'endsOn': '2028-02-28',
};
const laterTerm = {
  'id': nextTermId,
  'label': 'Later term',
  'startsOn': '2028-02-29',
  'endsOn': '2028-02-29',
};
const mathematics = {
  'id': '29c75a92-959c-4f9b-ac30-4a4c17aacd59',
  'subjectId': '54caec5b-72c1-4249-b03a-890a4c9ba566',
  'subjectCode': 'MATH1',
  'subjectLabel': 'Mathematics',
  'weekday': 1,
  'startsAt': '09:00',
  'endsAt': '09:45',
  'room': 'R-12',
};
final literature = {
  ...mathematics,
  'id': '335d2c0e-65e7-4388-bfcd-1764479bcba5',
  'subjectId': '25fca501-e230-415b-9ada-9ac4be00e522',
  'subjectCode': 'LIT',
  'subjectLabel': 'Literature',
  'weekday': 7,
  'room': null,
};

void main() {
  late Dio dio;
  late WorkspaceSession session;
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

  Future<void> openTimetable(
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
    for (final label in [
      'Oak Grove',
      'My classes',
      'My assigned Grade One',
      'Weekly timetable',
    ]) {
      final button = find.text(label).hitTestable();
      await tester.scrollUntilVisible(button, 140);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
  }

  test(
    'active assigned staff uses exact GET routes and school-local fields with no broad permissions',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          myClassesPath => (200, [firstAssignment]),
          termsPath => (200, [earlyTerm, laterTerm]),
          firstTable => (200, [mathematics, literature]),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      expect(school.permissions, isEmpty);
      final course = (await directory.myClasses(school)).single;
      final terms = await directory.assignedTimetableTerms(school, course);
      expect(terms.first.label, 'Early term');
      expect(terms.last.startsOn, DateTime.utc(2028, 2, 29));
      final periods = await directory.assignedWeeklyTimetable(
        school,
        course,
        terms.first,
      );
      expect(periods.map((p) => p.weekday), [1, 7]);
      expect(periods.first.startsAt, '09:00');
      expect(periods.first.endsAt, '09:45');
      expect(periods.first.room, 'R-12');
      expect(periods.last.room, isNull);
      expect(adapter.requests.map((r) => r.path), [
        myClassesPath,
        termsPath,
        firstTable,
      ]);
      for (final request in adapter.requests) {
        expect(request.method, 'GET');
        expect(request.data, isNull);
        expect(request.queryParameters, isEmpty);
        expect(request.headers['Authorization'], 'Bearer access-initial');
        expect(request.headers['Cache-Control'], 'no-store');
        expect(request.followRedirects, isFalse);
      }
    },
  );

  test(
    'opaque terms and classes cannot cross another scope, directory or privacy epoch',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          myClassesPath => (200, [firstAssignment, secondAssignment]),
          termsPath => (200, [earlyTerm]),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final courses = await directory.myClasses(school);
      final first = courses.first;
      final term = (await directory.assignedTimetableTerms(
        school,
        first,
      )).single;
      await expectLater(
        directory.assignedWeeklyTimetable(school, courses.last, term),
        failure(DirectoryFailureKind.forbidden),
      );
      final otherSchool = SchoolMembership.fromJson({
        ...staffMember,
        'id': '9afccf99-2b0a-4ad5-b447-e71086542023',
      });
      await expectLater(
        directory.assignedTimetableTerms(otherSchool, first),
        failure(DirectoryFailureKind.forbidden),
      );
      await expectLater(
        SchoolDirectory(dio, session).assignedTimetableTerms(school, first),
        failure(DirectoryFailureKind.forbidden),
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      await expectLater(
        directory.assignedTimetableTerms(school, first),
        failure(DirectoryFailureKind.forbidden),
      );
      await expectLater(
        directory.assignedWeeklyTimetable(school, first, term),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, hasLength(2));
    },
  );

  test(
    'fails closed for impossible term ranges, unknown codes, invalid hours and overlaps',
    () async {
      var termRows = <Object>[earlyTerm];
      var periodRows = <Object>[mathematics];
      dio.httpClientAdapter = DirectoryAdapter(
        (r) => switch (r.path) {
          myClassesPath => (200, [firstAssignment]),
          termsPath => (200, termRows),
          firstTable => (200, periodRows),
          _ => (404, null),
        },
      );
      await signIn();
      final course = (await directory.myClasses(school)).single;
      for (final invalidTerms in [
        [
          {...earlyTerm, 'startsOn': '2028-02-27'},
        ],
        [
          {...earlyTerm, 'startsOn': '2028-02-29'},
        ],
        [earlyTerm, earlyTerm],
      ]) {
        termRows = invalidTerms;
        await expectLater(
          directory.assignedTimetableTerms(school, course),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      termRows = [earlyTerm];
      final term = (await directory.assignedTimetableTerms(
        school,
        course,
      )).single;
      for (final invalidPeriods in [
        [
          {...mathematics, 'weekday': 8},
        ],
        [
          {...mathematics, 'subjectId': 'fake-identity'},
        ],
        [
          {...mathematics, 'subjectCode': 'malformed code'},
        ],
        [
          {...mathematics, 'startsAt': '9:00'},
        ],
        [
          {...mathematics, 'endsAt': '08:59'},
        ],
        [
          {...mathematics}..remove('room'),
        ],
        [mathematics, mathematics],
        [
          mathematics,
          {...literature, 'weekday': 1, 'startsAt': '09:30'},
        ],
      ]) {
        periodRows = invalidPeriods;
        await expectLater(
          directory.assignedWeeklyTimetable(school, course, term),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
    },
  );

  test(
    'weekly timetable binds exact subject codes without merging valid periods',
    () async {
      final repeated = {
        ...literature,
        'subjectId': mathematics['subjectId'],
        'subjectCode': mathematics['subjectCode'],
        'subjectLabel': mathematics['subjectLabel'],
      };
      var nextPeriod = repeated;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          myClassesPath => (200, [firstAssignment]),
          termsPath => (200, [earlyTerm]),
          firstTable => (200, [mathematics, nextPeriod]),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final course = (await directory.myClasses(school)).single;
      final term = (await directory.assignedTimetableTerms(
        school,
        course,
      )).single;
      Future<List<TimetablePeriod>> read() =>
          directory.assignedWeeklyTimetable(school, course, term);
      final periods = await read();
      expect(periods.map((period) => period.subjectCode), ['MATH1', 'MATH1']);
      expect(periods.map((period) => period.weekday), [1, 7]);

      nextPeriod = {...repeated, 'subjectLabel': 'Another title'};
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
      nextPeriod = {...repeated, 'subjectCode': 'OTHER'};
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
      nextPeriod = {...literature, 'subjectCode': mathematics['subjectCode']};
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
      nextPeriod = {...literature, 'subjectLabel': mathematics['subjectLabel']};
      expect((await read()).map((period) => period.subjectCode), [
        'MATH1',
        'LIT',
      ]);
      expect(
        adapter.requests
            .skip(2)
            .every((r) => r.path == firstTable && r.method == 'GET'),
        isTrue,
      );
    },
  );

  testWidgets(
    'render recurring weekday and times without teacher identities or writes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          '/api/v1/me/schools' => (200, [staffMember]),
          myClassesPath => (200, [firstAssignment]),
          termsPath => (200, [earlyTerm]),
          firstTable => (
            200,
            [
              {...mathematics, 'teacherSubject': 'sensitive-server-regression'},
              literature,
            ],
          ),
          _ => (404, null),
        },
      );
      await openTimetable(tester, adapter);
      await tester.tap(find.text('Early term'));
      await tester.pumpAndSettle();
      expect(find.text('Early term weekly timetable'), findsOneWidget);
      expect(
        find.textContaining('Times are local to the school.'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(find.text('Monday').hitTestable(), 120);
      expect(find.text('Monday'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Room: R-12').hitTestable(),
        120,
      );
      expect(find.text('Mathematics'), findsOneWidget);
      expect(find.text('MATH1 · 09:00 to 09:45'), findsOneWidget);
      expect(find.text('Room: R-12'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Literature').hitTestable(),
        140,
      );
      expect(find.text('Sunday'), findsOneWidget);
      expect(find.text('Room: null'), findsNothing);
      expect(find.text('sensitive-server-regression'), findsNothing);
      expect(tester.takeException(), isNull);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'changing term cancels late requests; current revocation displays no private rows',
    (tester) async {
      final old = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          '/api/v1/me/schools' => (200, [staffMember]),
          myClassesPath => (200, [firstAssignment]),
          termsPath => (200, [earlyTerm, laterTerm]),
          firstTable => old.future,
          nextTable => (403, null),
          _ => (404, null),
        },
      );
      await openTimetable(tester, adapter);
      await tester.tap(find.text('Early term'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      final former = adapter.requests.last;
      expect(former.path, firstTable);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(former.cancelToken?.isCancelled, isTrue);
      await tester.tap(find.text('Later term'));
      await tester.pumpAndSettle();
      expect(find.text('Access no longer available'), findsOneWidget);
      old.complete((200, [mathematics]));
      await tester.pumpAndSettle();
      expect(find.text('Mathematics'), findsNothing);
      expect(
        find.text('No periods are scheduled for this term.'),
        findsNothing,
      );
    },
  );

  testWidgets('empty terms and empty timetable have distinct states', (
    tester,
  ) async {
    var scheduledTerm = false;
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        '/api/v1/me/schools' => (200, [staffMember]),
        myClassesPath => (200, [firstAssignment]),
        termsPath => (200, scheduledTerm ? [earlyTerm] : []),
        firstTable => (200, []),
        _ => (404, null),
      },
    );
    await openTimetable(tester, adapter);
    expect(
      find.text('No timetable terms are available for this class.'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    scheduledTerm = true;
    await tester.tap(find.text('Weekly timetable'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Early term'));
    await tester.pumpAndSettle();
    expect(
      find.text('No periods are scheduled for this term.'),
      findsOneWidget,
    );
  });
  testWidgets('refresh revalidates permission and removes old periods on 403', (
    tester,
  ) async {
    var revoked = false;
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        '/api/v1/me/schools' => (200, [staffMember]),
        myClassesPath => (200, [firstAssignment]),
        termsPath => (200, [earlyTerm]),
        firstTable => revoked ? (403, null) : (200, [mathematics]),
        _ => (404, null),
      },
    );
    await openTimetable(tester, adapter);
    await tester.tap(find.text('Early term'));
    await tester.pumpAndSettle();
    expect(find.text('Mathematics'), findsOneWidget);
    revoked = true;
    await tester.tap(find.text('Refresh timetable'));
    await tester.pumpAndSettle();
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.text('Mathematics'), findsNothing);
  });
}
