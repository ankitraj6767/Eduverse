import 'dart:async';
import 'dart:ui' show Size;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show TextField;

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

  Future<void> pumpUntilWeeklyRead(
    WidgetTester tester,
    DirectoryAdapter adapter,
    int offset,
  ) async {
    for (var i = 0; i < 10; i++) {
      if (adapter.requests.skip(offset).any((r) => r.path == firstTable)) return;
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(adapter.requests.skip(offset).any((r) => r.path == firstTable), isTrue);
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
    'explicit school date filters only a fresh complete weekly plan',
    (tester) async {
      Completer<(int, Object?)>? pending;
      final adapter = DirectoryAdapter((r) {
        final wire = pending;
        return switch (r.path) {
          '/api/v1/me/schools' => (200, [staffMember]),
          myClassesPath => (200, [firstAssignment]),
          termsPath => (200, [earlyTerm, laterTerm]),
          firstTable when wire != null => wire.future,
          firstTable => (200, [mathematics, literature]),
          nextTable => (
            200,
            [{...literature, 'subjectLabel': 'Later term subject', 'weekday': 2}],
          ),
          _ => (404, null),
        };
      });
      await openTimetable(tester, adapter);
      await tester.tap(find.text('Early term'));
      await tester.pumpAndSettle();
      expect(find.text('Early term weekly timetable'), findsOneWidget);
      final before = adapter.requests.length;
      await tester.tap(find.text('Choose date for weekly plan'));
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      final showDay = find.text('Show weekly plan for date');
      await tester.enterText(field, '2028-02-29');
      await tester.ensureVisible(showDay);
      await tester.tap(showDay);
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a real date within this timetable term.'),
        findsOneWidget,
      );
      expect(adapter.requests, hasLength(before));

      await tester.enterText(field, '2028-02-28');
      await tester.ensureVisible(showDay);
      await tester.tap(showDay);
      await tester.pumpAndSettle();
      expect(find.text('Early term weekly plan'), findsOneWidget);
      expect(
        find.textContaining('Only the weekly pattern is shown.'),
        findsOneWidget,
      );
      expect(find.text('Mathematics'), findsOneWidget);
      expect(find.text('Literature'), findsNothing);
      expect(find.text('Check own lesson plan'), findsNothing);
      final reads = adapter.requests.skip(before).toList();
      expect(reads.map((r) => r.path), [myClassesPath, firstTable, myClassesPath]);
      final read = reads[1];
      expect((read.method, read.path), ('GET', firstTable));
      expect(read.queryParameters, isEmpty);

      final beforeWeek = adapter.requests.length;
      await tester.tap(find.text('Show full week'));
      await tester.pumpAndSettle();
      expect(find.text('Early term weekly timetable'), findsOneWidget);
      expect(adapter.requests.skip(beforeWeek).map((r) => r.path), [
        myClassesPath,
        firstTable,
        myClassesPath,
      ]);

      await tester.tap(find.text('Choose date for weekly plan'));
      await tester.pumpAndSettle();
      await tester.enterText(field, '2028-02-28');
      await tester.ensureVisible(showDay);
      final lateReply = Completer<(int, Object?)>();
      pending = lateReply;
      final beforeLate = adapter.requests.length;
      await tester.tap(showDay);
      await tester.pump();
      await pumpUntilWeeklyRead(tester, adapter, beforeLate);
      final started = adapter.requests.skip(beforeLate).toList();
      expect(started.map((r) => r.path), [myClassesPath, firstTable]);
      final former = started.last;
      expect(former.path, firstTable);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(former.cancelToken?.isCancelled, isTrue);
      await tester.tap(find.text('Later term'));
      await tester.pumpAndSettle();
      final beforeCanceledReply = adapter.requests.length;
      lateReply.complete((200, [mathematics]));
      await tester.pumpAndSettle();
      expect(adapter.requests, hasLength(beforeCanceledReply));
      expect(find.text('Later term weekly timetable'), findsOneWidget);
      expect(find.text('Later term subject'), findsOneWidget);
      expect(find.text('Mathematics'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'My Classes day hides broad-authorized results on either observed revocation',
    (tester) async {
      var assigned = true;
      Completer<(int, Object?)>? pending;
      final dualMember = {
        ...staffMember,
        'permissions': ['academics.read'],
      };
      final adapter = DirectoryAdapter((r) {
        final waiting = pending;
        return switch (r.path) {
          '/api/v1/me/schools' => (200, [dualMember]),
          myClassesPath => (200, [if (assigned) firstAssignment]),
          termsPath => (200, [earlyTerm, laterTerm]),
          // The shared endpoint would still return this row on the broad grant.
          firstTable when waiting != null => waiting.future,
          firstTable => (200, [mathematics]),
          _ => (404, null),
        };
      });

      Future<void> selectDate() async {
        await tester.tap(find.text('Choose date for weekly plan'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '2028-02-28');
        final show = find.text('Show weekly plan for date');
        await tester.ensureVisible(show);
        await tester.tap(show);
        await tester.pump();
      }

      await openTimetable(tester, adapter);
      await tester.tap(find.text('Early term'));
      await tester.pumpAndSettle();
      expect(find.text('Mathematics'), findsOneWidget);
      final beforeDenied = adapter.requests.length;
      assigned = false;
      await selectDate();
      await tester.pumpAndSettle();
      expect(adapter.requests.skip(beforeDenied).map((r) => r.path), [
        myClassesPath,
      ]);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Mathematics'), findsNothing);

      assigned = true;
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Early term'));
      await tester.pumpAndSettle();
      final response = Completer<(int, Object?)>();
      pending = response;
      final beforeRead = adapter.requests.length;
      await selectDate();
      await pumpUntilWeeklyRead(tester, adapter, beforeRead);
      expect(find.text('Mathematics'), findsNothing);
      expect(adapter.requests.skip(beforeRead).map((r) => r.path), [
        myClassesPath,
        firstTable,
      ]);

      assigned = false;
      response.complete((200, [mathematics]));
      await tester.pumpAndSettle();
      expect(adapter.requests.skip(beforeRead).map((r) => r.path), [
        myClassesPath,
        firstTable,
        myClassesPath,
      ]);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Mathematics'), findsNothing);
      expect(find.text('Early term weekly plan'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  test('My Classes timetable proves its exact assignment on complete pages', () async {
    final offered = {
      ...firstAssignment,
      'attendanceAvailable': false,
      'canMarkAttendance': false,
    };
    var assignments = [offered];
    var status = 200;
    var rangeHeader = false;
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        myClassesPath => (status, assignments),
        termsPath => (200, [earlyTerm]),
        firstTable => (200, [mathematics]),
        _ => (404, null),
      },
    );
    dio.httpClientAdapter = adapter;
    dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
          if (rangeHeader && response.requestOptions.path == myClassesPath) {
            response.headers.set('Content-Range', 'items 0-0/2');
          }
          handler.next(response);
        },
      ),
    );
    await signIn();
    final course = (await directory.myClasses(school)).single;
    final term = (await directory.currentAssignedTimetableTerms(
      school,
      course,
      cancel: CancelToken(),
    )).single;
    expect(adapter.requests.map((r) => r.path), [
      myClassesPath,
      myClassesPath,
      termsPath,
      myClassesPath,
    ]);
    Future<List<TimetablePeriod>> read() =>
        directory.currentAssignedWeeklyTimetable(
          school,
          course,
          term,
          weeklyPlanDay: DateTime.utc(2028, 2, 28),
          cancel: CancelToken(),
        );

    final before = adapter.requests.length;
    expect((await read()).single.subjectCode, 'MATH1');
    expect(adapter.requests.skip(before).map((r) => r.path), [
      myClassesPath,
      firstTable,
      myClassesPath,
    ]);
    final invalid = failure(DirectoryFailureKind.invalidResponse);
    final refused = adapter.requests.length;
    status = 206;
    await expectLater(read(), invalid);
    status = 200;
    rangeHeader = true;
    await expectLater(read(), invalid);
    rangeHeader = false;
    assignments = [secondAssignment];
    await expectLater(read(), failure(DirectoryFailureKind.forbidden));
    expect(adapter.requests.skip(refused).map((r) => r.path), [
      myClassesPath,
      myClassesPath,
      myClassesPath,
    ]);

    final stopped = CancelToken()..cancel();
    final beforeStopped = adapter.requests.length;
    await expectLater(
      directory.currentAssignedTimetableTerms(
        school,
        course,
        cancel: stopped,
      ),
      failure(DirectoryFailureKind.unavailable),
    );
    expect(adapter.requests, hasLength(beforeStopped));
  });

  test('partial timetable packets cannot support a weekly day projection', () async {
    var status = 200;
    var rangeHeader = false;
    var rows = [mathematics, literature];
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        myClassesPath => (200, [firstAssignment]),
        termsPath => (200, [earlyTerm]),
        firstTable => (status, rows),
        _ => (404, null),
      },
    );
    dio.httpClientAdapter = adapter;
    dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
          if (rangeHeader && response.requestOptions.path == firstTable) {
            response.headers.set('Content-Range', 'items 0-0/2');
          }
          handler.next(response);
        },
      ),
    );
    await signIn();
    final course = (await directory.myClasses(school)).single;
    final term = (await directory.assignedTimetableTerms(school, course)).single;
    Future<List<TimetablePeriod>> read(DateTime date) =>
        directory.currentAssignedWeeklyTimetable(
          school,
          course,
          term,
          weeklyPlanDay: date,
          cancel: CancelToken(),
        );
    final day = DateTime.utc(2028, 2, 28);

    await expectLater(
      read(DateTime.utc(2028, 2, 29)),
      failure(DirectoryFailureKind.invalidDate),
    );
    expect(adapter.requests.map((r) => r.path), [myClassesPath, termsPath]);
    status = 206;
    await expectLater(read(day), failure(DirectoryFailureKind.invalidResponse));
    status = 200;
    rangeHeader = true;
    await expectLater(read(day), failure(DirectoryFailureKind.invalidResponse));
    rangeHeader = false;
    expect((await read(day)).map((row) => row.subjectCode), ['MATH1']);

    String clock(int minute) =>
        '${(minute ~/ 60).toString().padLeft(2, '0')}:'
        '${(minute % 60).toString().padLeft(2, '0')}';
    rows = List.generate(500, (index) => {
      ...mathematics,
      'id': '29c75a92-959c-4f9b-ac30-${index.toString().padLeft(12, '0')}',
      'startsAt': clock(480 + index),
      'endsAt': clock(481 + index),
    });
    expect(
      await directory.assignedWeeklyTimetable(school, course, term),
      hasLength(500),
    );
    await expectLater(read(day), failure(DirectoryFailureKind.invalidResponse));
  });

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
      await pumpUntilWeeklyRead(tester, adapter, 0);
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
