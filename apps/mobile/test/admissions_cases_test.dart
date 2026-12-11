import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/widgets.dart' show Scrollable, Offset;
import 'package:flutter_test/flutter_test.dart';

import 'workspace_directory_test.dart'
    show DirectoryAdapter, allowedSchool, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const membershipPath = '/api/v1/me/schools';
const casesPath = '/api/v1/schools/$schoolId/admission-cases';
const firstCaseId = 'ba011fe8-75a3-4fd1-8ab1-000000000001';
const secondCaseId = 'ba011fe8-75a3-4fd1-8ab1-000000000002';
const firstCasePath = '$casesPath/$firstCaseId';
const secondCasePath = '$casesPath/$secondCaseId';
const historyPath = '$firstCasePath/history';
const pipelineId = 'c33f0baa-5d2d-4430-861a-e864231b1a95';
const pipelinePath =
    '/api/v1/schools/$schoolId/admission-pipelines/$pipelineId';
const pipeline = {
  'id': pipelineId,
  'stages': [
    {'key': 'evidence', 'label': 'Documents requested'},
    {'key': 'committee', 'label': 'Panel review'},
    {'key': 'offer', 'label': 'Offer issued'},
  ],
};
final admissionsMember = {
  ...allowedSchool,
  'permissions': ['admissions.read'],
};

const enrollmentPath = '$firstCasePath/enrollment';
const syntheticStudentId = '4fa13c69-86ba-4d87-b013-5892d5f2161f';
const syntheticStudentNumber = 'SYN-42';

class _EnrollmentWidgetAdapter extends DirectoryAdapter {
  _EnrollmentWidgetAdapter({this.students = true}) : super((_) => (404, null));

  final bool students;
  FutureOr<(int, Object?)> Function()? enrollmentReply;

  Future<(int, Object?)> _readEnrollment() async {
    final reply = enrollmentReply;
    return reply == null ? (200, _enrollmentReceipt) : await reply();
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions r,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(r);
    final (code, body) = switch (r.path) {
      membershipPath => (
        200,
        [
          {
            ...admissionsMember,
            'permissions': ['admissions.read', if (students) 'students.read'],
          },
        ],
      ),
      casesPath => (200, [caseAt(1, decided: true, revision: 1), caseAt(2)]),
      // The exact selected revision comes from the visible coherent detail
      // (revision 2), not the earlier case list (revision 1).
      firstCasePath => (200, caseAt(1, decided: true, revision: 2)),
      secondCasePath => (200, caseAt(2)),
      pipelinePath => (200, pipeline),
      historyPath => (200, [event(0), event(1), event(2)]),
      '$secondCasePath/history' => (200, [event(0)]),
      enrollmentPath => await _readEnrollment(),
      _ => (404, null),
    };
    return ResponseBody.fromString(
      jsonEncode(body),
      code,
      headers: {
        'content-type': ['application/json'],
        'cache-control': ['no-cache, no-store, max-age=0, must-revalidate'],
      },
    );
  }
}

const _enrollmentReceipt = {
  'caseId': firstCaseId,
  'studentId': syntheticStudentId,
  'studentNumber': syntheticStudentNumber,
  'enrolledAt': '2026-11-25T10:15:00+05:30',
};

Map<String, Object?> caseAt(int i, {bool decided = false, int revision = 0}) =>
    {
      'id': 'ba011fe8-75a3-4fd1-8ab1-${i.toString().padLeft(12, '0')}',
      'pipelineId': pipelineId,
      'reference': 'CASE-$i',
      'applicantName': 'Synthetic applicant $i',
      'stageKey': decided ? 'offer' : 'evidence',
      'stageLabel': decided ? 'Offer issued' : 'Documents requested',
      'outcome': decided ? 'ADMITTED' : 'OPEN',
      'revision': revision,
    };

Map<String, Object?> event(int i) => {
  'revision': i,
  'previousStage': i == 0
      ? null
      : i == 1
      ? 'evidence'
      : 'committee',
  'nextStage': i == 0
      ? 'evidence'
      : i == 1
      ? 'committee'
      : 'offer',
  'occurredAt': '2028-02-29T09:10:12.123456+05:30',
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(admissionsMember);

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

  Future<void> openSchool(WidgetTester tester, DirectoryAdapter adapter) async {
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

  Future<void> openCases(WidgetTester tester, DirectoryAdapter adapter) async {
    await openSchool(tester, adapter);
    final button = find.text('Admissions cases');
    await tester.scrollUntilVisible(button, 140);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  test(
    'GET list, detail, configured history labels and exact UUID/revision cursors',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          casesPath =>
            r.queryParameters['after'] == null
                ? (200, List.generate(50, (i) => caseAt(i + 1)))
                : (200, [caseAt(51)]),
          firstCasePath => (200, caseAt(1, decided: true, revision: 52)),
          pipelinePath => (200, pipeline),
          historyPath =>
            r.queryParameters['after'] == null
                ? (200, List.generate(50, event))
                : (200, [event(50)]),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final first = await directory.admissionCases(school);
      final second = await directory.admissionCases(school, after: first.next);
      expect(second.cases.single.reference, 'CASE-51');
      expect(second.next, isNull);
      final link = first.cases.first.link;
      final details = await directory.readAdmissionCase(school, link);
      expect(details.outcome, AdmissionOutcome.admitted);
      expect(details.stageLabel, 'Offer issued');
      final labels = await directory.admissionStageLabels(school, link);
      expect(labels['committee'], 'Panel review');
      final history = await directory.admissionHistory(school, link);
      expect(history.records.first.previousStage, isNull);
      expect(
        history.records.first.occurredAt.toUtc(),
        DateTime.utc(2028, 2, 29, 3, 40, 12, 123, 456),
      );
      final more = await directory.admissionHistory(
        school,
        link,
        after: history.next,
      );
      expect(more.records.single.nextStage, 'offer');
      expect(more.next, isNull);
      expect(adapter.requests.map((r) => r.path), [
        casesPath,
        casesPath,
        firstCasePath,
        pipelinePath,
        historyPath,
        historyPath,
      ]);
      expect(adapter.requests[1].queryParameters, {
        'limit': 50,
        'after': caseAt(50)['id'],
      });
      expect(adapter.requests.last.queryParameters, {'limit': 50, 'after': 49});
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
    'checks read permission, school, case and privacy epoch before traffic',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          casesPath => (200, List.generate(50, (i) => caseAt(i + 1))),
          historyPath => (200, List.generate(50, event)),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      await expectLater(
        directory.admissionCases(SchoolMembership.fromJson(allowedSchool)),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, isEmpty);
      final page = await directory.admissionCases(school);
      final otherSchool = SchoolMembership.fromJson({
        ...admissionsMember,
        'id': '31d6ac26-acfc-44f0-9121-90aa09241b11',
      });
      final first = page.cases.first.link;
      final second = page.cases[1].link;
      await expectLater(
        directory.readAdmissionCase(otherSchool, first),
        failure(DirectoryFailureKind.forbidden),
      );
      await expectLater(
        directory.admissionCases(otherSchool, after: page.next),
        failure(DirectoryFailureKind.forbidden),
      );
      final history = await directory.admissionHistory(school, first);
      await expectLater(
        directory.admissionHistory(school, second, after: history.next),
        failure(DirectoryFailureKind.forbidden),
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      await expectLater(
        directory.readAdmissionCase(school, first),
        failure(DirectoryFailureKind.forbidden),
      );
      await expectLater(
        directory.admissionCases(school, after: page.next),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, hasLength(2));
    },
  );

  test(
    'invalid case, pipeline, history scope and event timestamps fail closed',
    () async {
      var detail = caseAt(2, revision: 5);
      Map<String, Object?> labels = {...pipeline, 'id': firstCaseId};
      List<Map<String, Object?>> history = [event(0)];
      dio.httpClientAdapter = DirectoryAdapter(
        (r) => switch (r.path) {
          casesPath => (200, [caseAt(1, revision: 4)]),
          firstCasePath => (200, detail),
          pipelinePath => (200, labels),
          historyPath => (200, history),
          _ => (404, null),
        },
      );
      await signIn();
      final link = (await directory.admissionCases(school)).cases.single.link;
      await expectLater(
        directory.readAdmissionCase(school, link),
        failure(DirectoryFailureKind.invalidResponse),
      );
      detail = caseAt(1, revision: 3);
      await expectLater(
        directory.readAdmissionCase(school, link),
        failure(DirectoryFailureKind.invalidResponse),
      );
      await expectLater(
        directory.admissionStageLabels(school, link),
        failure(DirectoryFailureKind.invalidResponse),
      );
      labels = {
        ...pipeline,
        'stages': [
          {'key': 'evidence', 'label': 'A'},
          {'key': 'evidence', 'label': 'B'},
        ],
      };
      await expectLater(
        directory.admissionStageLabels(school, link),
        failure(DirectoryFailureKind.invalidResponse),
      );
      for (final rows in [
        [
          {...event(0), 'occurredAt': '2028-02-30T09:00:00Z'},
        ],
        [
          {...event(0), 'occurredAt': '2028-02-29T09:00:00'},
        ],
        [
          {...event(1), 'previousStage': null},
        ],
        [event(1), event(0)],
      ]) {
        history = rows;
        await expectLater(
          directory.admissionHistory(school, link),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
    },
  );

  test(
    'admission progress makes a bounded coherent read for one exact case',
    () async {
      var detail = caseAt(1, decided: true, revision: 2);
      var history = [event(0), event(1), event(2)];
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          casesPath => (200, [caseAt(1)]),
          firstCasePath => (200, detail),
          pipelinePath => (200, pipeline),
          historyPath => (200, history),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final selection = (await directory.admissionCases(
        school,
      )).cases.single.link;
      Future<AdmissionProgressPage> progress() =>
          directory.admissionProgress(school, selection, cancel: CancelToken());
      expect((await progress()).$1.stageLabel, 'Offer issued');

      detail = {...detail, 'stageLabel': 'Other configured label'};
      await expectLater(
        progress(),
        failure(DirectoryFailureKind.invalidResponse),
      );
      detail = caseAt(1, decided: true, revision: 2);
      history = [
        event(0),
        event(1),
        {...event(2), 'nextStage': 'evidence'},
      ];
      await expectLater(
        progress(),
        failure(DirectoryFailureKind.invalidResponse),
      );
      history = [event(0), event(1), event(2), event(3)];
      await expectLater(
        progress(),
        failure(DirectoryFailureKind.invalidResponse),
      );

      history = [event(0), event(1)];
      expect((await progress()).$3.records, hasLength(2));
      expect(adapter.requests.skip(1).map((r) => r.path), [
        for (var i = 0; i < 5; i++) ...[
          firstCasePath,
          pipelinePath,
          historyPath,
        ],
      ]);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets('staff without admissions.read do not see an admissions entry', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) => r.path == membershipPath ? (200, [allowedSchool]) : (404, null),
    );
    await openSchool(tester, adapter);
    await tester.drag(find.byType(Scrollable), const Offset(0, -350));
    await tester.pumpAndSettle();
    expect(find.text('Admissions cases'), findsNothing);
    expect(adapter.requests.single.path, membershipPath);
  });

  testWidgets(
    'case detail shows configured history and decision without enrollment claims or write actions',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [admissionsMember]),
          casesPath => (200, [caseAt(1)]),
          firstCasePath => (200, caseAt(1, decided: true, revision: 2)),
          pipelinePath => (200, pipeline),
          historyPath => (200, [event(0), event(1), event(2)]),
          _ => (404, null),
        },
      );
      await openCases(tester, adapter);
      expect(find.text('Decision: Not decided'), findsOneWidget);
      await tester.tap(find.text('Synthetic applicant 1'));
      await tester.pumpAndSettle();
      expect(find.text('Reference: CASE-1'), findsOneWidget);
      expect(find.text('Stage: Offer issued'), findsOneWidget);
      expect(find.text('Decision: Admitted'), findsOneWidget);
      expect(
        find.text('An admission decision is not an enrollment confirmation.'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('From Panel review to Offer issued'),
        140,
      );
      expect(find.text('From Panel review to Offer issued'), findsOneWidget);
      expect(find.text(firstCaseId), findsNothing);
      expect(find.text('Enroll student'), findsNothing);
      expect(tester.takeException(), isNull);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'changing cases cancels late requests; revoked detail hides applicant data',
    (tester) async {
      final old = Completer<(int, Object?)>();
      var denied = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [admissionsMember]),
          casesPath => (200, [caseAt(1), caseAt(2)]),
          firstCasePath => old.future,
          secondCasePath => denied ? (403, null) : (200, caseAt(2)),
          pipelinePath => (200, pipeline),
          '$secondCasePath/history' => (200, [event(0)]),
          _ => (404, null),
        },
      );
      await openCases(tester, adapter);
      await tester.tap(find.text('Synthetic applicant 1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      final oldRequest = adapter.requests.last;
      expect(oldRequest.path, firstCasePath);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(oldRequest.cancelToken?.isCancelled, isTrue);
      await tester.tap(find.text('Synthetic applicant 2'));
      await tester.pumpAndSettle();
      expect(find.text('Stage history'), findsOneWidget);
      old.complete((200, caseAt(1, decided: true)));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic applicant 1'), findsNothing);
      denied = true;
      await tester.tap(find.text('Refresh case'));
      await tester.pumpAndSettle();
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Synthetic applicant 2'), findsNothing);
    },
  );

  const checkEnrollment = 'Check recorded enrollment';
  const confirmed = 'Recorded enrollment confirmed.';
  const failed = 'Recorded enrollment could not be verified.';

  Future<void> openAdmitted(
    WidgetTester tester,
    _EnrollmentWidgetAdapter adapter,
  ) async {
    await openCases(tester, adapter);
    await tester.tap(find.text('Synthetic applicant 1'));
    await tester.pumpAndSettle();
  }

  testWidgets('staff explicitly check the exact current enrollment status', (
    tester,
  ) async {
    final adapter = _EnrollmentWidgetAdapter();
    await openAdmitted(tester, adapter);
    expect(find.text('Decision: Admitted'), findsOneWidget);
    expect(find.text(confirmed), findsNothing);
    expect(adapter.requests.where((r) => r.path == enrollmentPath), isEmpty);

    final requestStart = adapter.requests.length;
    await tester.tap(find.text(checkEnrollment));
    await tester.pumpAndSettle();

    expect(find.text(confirmed), findsOneWidget);
    expect(find.textContaining(syntheticStudentId), findsNothing);
    expect(find.textContaining(syntheticStudentNumber), findsNothing);
    expect(find.text('Enroll student'), findsNothing);
    final reads = adapter.requests.skip(requestStart).toList();
    expect(reads.map((r) => r.path), [
      firstCasePath,
      enrollmentPath,
      firstCasePath,
      membershipPath,
    ]);
    expect(reads.every((r) => r.method == 'GET' && r.data == null), isTrue);

    await tester.tap(find.text('Refresh case'));
    await tester.pumpAndSettle();
    expect(find.text(confirmed), findsNothing);
    expect(
      adapter.requests.where((r) => r.path == enrollmentPath),
      hasLength(1),
    );
  });

  testWidgets('admissions-only staff cannot ask for recorded enrollment', (
    tester,
  ) async {
    final adapter = _EnrollmentWidgetAdapter(students: false);
    await openAdmitted(tester, adapter);
    expect(find.text('Decision: Admitted'), findsOneWidget);
    expect(find.text(checkEnrollment), findsNothing);
    expect(find.text(confirmed), findsNothing);
    expect(adapter.requests.where((r) => r.path == enrollmentPath), isEmpty);
  });

  testWidgets('denial clears previous confirmation without replacing case', (
    tester,
  ) async {
    final adapter = _EnrollmentWidgetAdapter();
    await openAdmitted(tester, adapter);
    await tester.tap(find.text(checkEnrollment));
    await tester.pumpAndSettle();
    expect(find.text(confirmed), findsOneWidget);

    final response = Completer<(int, Object?)>();
    adapter.enrollmentReply = () => response.future;
    final start = adapter.requests.length;
    await tester.tap(find.text(checkEnrollment));
    await tester.pumpAndSettle();
    expect(find.text(confirmed), findsNothing);
    expect(find.text('Checking recorded enrollment…'), findsOneWidget);
    response.complete((403, null));
    await tester.pumpAndSettle();

    expect(find.text(failed), findsOneWidget);
    expect(find.text(confirmed), findsNothing);
    expect(find.text('Decision: Admitted'), findsOneWidget);
    expect(adapter.requests.skip(start).map((r) => r.path), [
      firstCasePath,
      enrollmentPath,
    ]);
  });

  testWidgets('moving to a different case discards the delayed confirmation', (
    tester,
  ) async {
    final response = Completer<(int, Object?)>();
    final adapter = _EnrollmentWidgetAdapter()
      ..enrollmentReply = () => response.future;
    await openAdmitted(tester, adapter);
    await tester.tap(find.text(checkEnrollment));
    await tester.pumpAndSettle();
    final previous = adapter.requests.last;
    expect(previous.path, enrollmentPath);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(previous.cancelToken?.isCancelled, isTrue);
    await tester.tap(find.text('Synthetic applicant 2'));
    await tester.pumpAndSettle();
    response.complete((200, _enrollmentReceipt));
    await tester.pumpAndSettle();

    expect(find.text('Reference: CASE-2'), findsOneWidget);
    expect(find.text('Reference: CASE-1'), findsNothing);
    expect(find.text(confirmed), findsNothing);
    expect(find.text(failed), findsNothing);
    expect(find.text(checkEnrollment), findsNothing);
    expect(
      adapter.requests.where((r) => r.path == enrollmentPath),
      hasLength(1),
    );
  });
}
