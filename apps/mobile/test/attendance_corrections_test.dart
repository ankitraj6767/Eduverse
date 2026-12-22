import 'dart:async';
import 'dart:ui' show Size;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable, TextField;

import 'assigned_classes_test.dart' show firstAssignment, myClassesPath;
import 'class_attendance_test.dart'
    show entry, projection28, projection29, pickFirstAttendanceDay;
import 'workspace_directory_test.dart'
    show DirectoryAdapter, allowedSchool, restrictedSchool, failure;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _membership = '/api/v1/me/schools';
final _corrections = projection28.replaceFirst('/roster', '/corrections');
final _capabilities = '$_corrections/capabilities';
final _school = {
  ...allowedSchool,
  'permissions': ['attendance.corrections.request'],
};
final _recorded = entry(1, status: 'LATE', revision: 7);
final _unmarked = entry(2);
const _reason = 'Clock log confirms arrival. <b>Not markup</b>';
const _proof = {
  'canRequest': true,
  'canDecide': false,
  'requiresApprovalForExisting': true,
};

Map<String, Object?> _request(int i, {String? name}) => {
  'id': 'e9c506ab-30ed-48a3-b509-${i.toString().padLeft(12, '0')}',
  'studentId': _recorded['studentId'],
  'studentName': ?name,
  'originalStatus': 'LATE',
  'requestedStatus': 'PRESENT',
  'originalRevision': 7,
  'state': 'PENDING',
  'revision': 0,
  'reason': _reason,
  'decisionReason': null,
  'canDecide': false,
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_school);
  final day = DateTime.utc(2028, 2, 28);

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

  Future<void> tapInList(
    WidgetTester tester,
    String text, [
    double step = 100,
  ]) async {
    final button = find.text(text).hitTestable();
    await tester.scrollUntilVisible(
      button,
      step,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<void> mount(WidgetTester tester, DirectoryAdapter adapter) async {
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
    await tapInList(tester, 'My classes');
    await tapInList(tester, 'My assigned Grade One');
    await tapInList(tester, 'Class attendance');
    await pickFirstAttendanceDay(tester, '28');
  }

  Future<void> fill(WidgetTester tester) async {
    final button = find
        .byTooltip('Request correction for Synthetic student 001')
        .hitTestable();
    await tester.scrollUntilVisible(button, 110);
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tapInList(tester, 'Requested attendance');
    await tester.tap(find.text('Present').last);
    await tester.pumpAndSettle();
    final field = find.byType(TextField).hitTestable();
    await tester.scrollUntilVisible(
      field,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(field, _reason);
    await tester.pumpAndSettle();
  }

  (int, Object?) standard(RequestOptions r) => switch (r.path) {
    _membership => (200, [_school]),
    myClassesPath => (200, [firstAssignment]),
    projection28 || projection29 => (200, [_recorded, _unmarked]),
    _ when r.path == _capabilities => (200, _proof),
    _ when r.path == _corrections && r.method == 'POST' => (201, _request(1)),
    _ when r.path == _corrections => (200, [_request(1)]),
    _ => (404, null),
  };

  Future<(AssignedClass, AttendancePage)> setup(
    DirectoryAdapter adapter,
  ) async {
    dio.httpClientAdapter = adapter;
    await signIn();
    final assigned = (await directory.myClasses(school)).single;
    final attendance = await directory.assignedClassAttendance(
      school,
      assigned,
      day,
    );
    return (assigned, attendance);
  }

  test(
    'validates reasons before any traffic (no control or format characters)',
    () {
      expect(validAttendanceCorrectionReason(_reason), isTrue);
      expect(validAttendanceCorrectionReason(' '), isFalse);
      expect(
        validAttendanceCorrectionReason('reason ${String.fromCharCode(0xd800)}'),
        isFalse,
      );
      expect(
        validAttendanceCorrectionReason('reason ${String.fromCharCode(0xdc00)}'),
        isFalse,
      );
      expect(
        validAttendanceCorrectionReason('reason ${String.fromCharCode(0x1f600)}'),
        isTrue,
      );
      expect(validAttendanceCorrectionReason('a' * 401), isFalse);
      expect(validAttendanceCorrectionReason('x\nline'), isFalse);
      expect(validAttendanceCorrectionReason('redacted\u202Etext'), isFalse);
    },
  );

  test(
    'exact assigned day uses capability, opaque pagination and original revision',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _corrections && r.method == 'GET'
            ? (
                200,
                r.queryParameters['after'] == null
                    ? List.generate(50, (i) => _request(i + 1))
                    : [_request(51)],
              )
            : standard(r),
      );
      final (assigned, official) = await setup(adapter);
      expect(official.entries[1].correctionMark, isNull);
      final date = official.correctionDay!;
      final first = await directory.assignedAttendanceCorrections(
        school,
        assigned,
        date,
      );
      final next = await directory.assignedAttendanceCorrections(
        school,
        assigned,
        date,
        after: first.next,
      );
      expect(next.requests.single.state, AttendanceCorrectionState.pending);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': _request(50)['id'],
      });
      await directory.requestAssignedAttendanceCorrection(
        school,
        assigned,
        official.entries.first.correctionMark!,
        AttendanceStatus.present,
        _reason,
        cancel: CancelToken(),
      );
      expect(adapter.requests.last.path, _corrections);
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.data, {
        'studentId': _recorded['studentId'],
        'expectedMarkRevision': 7,
        'requestedStatus': 'PRESENT',
        'reason': _reason,
      });
      expect(official.entries.first.status, AttendanceStatus.late);
      for (final request in adapter.requests) {
        expect(request.headers['Authorization'], 'Bearer access-initial');
        expect(request.headers['Cache-Control'], 'no-store');
        expect(request.followRedirects, isFalse);
        expect(request.path, isNot(contains('/decision')));
      }
    },
  );

  test(
    'scope and current request capability fail closed, including decision-only',
    () async {
      var allowed = true;
      final adapter = DirectoryAdapter(
        (r) => r.path == _capabilities && !allowed
            ? (200, {..._proof, 'canRequest': false, 'canDecide': true})
            : standard(r),
      );
      final (assigned, official) = await setup(adapter);
      final date = official.correctionDay!;
      final deny = failure(DirectoryFailureKind.forbidden);
      final deniedSchool = SchoolMembership.fromJson({
        ..._school,
        'permissions': ['attendance.corrections.decide'],
      });
      await expectLater(
        directory.assignedAttendanceCorrections(deniedSchool, assigned, date),
        deny,
      );
      await expectLater(
        directory.assignedAttendanceCorrections(
          SchoolMembership.fromJson(restrictedSchool),
          assigned,
          date,
        ),
        deny,
      );
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).assignedAttendanceCorrections(school, assigned, date),
        deny,
      );
      expect(adapter.requests, hasLength(2));
      allowed = false;
      await expectLater(
        directory.assignedAttendanceCorrections(school, assigned, date),
        deny,
      );
      expect(adapter.requests.last.path, _capabilities);
      session.suspendProtectedReads();
      await expectLater(
        directory.assignedAttendanceCorrections(school, assigned, date),
        deny,
      );
      expect(adapter.requests.where((r) => r.path == _corrections), isEmpty);
    },
  );

  test(
    'a correction cursor cannot switch dates or survive assignment revocation',
    () async {
      var revoked = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _corrections) {
          return (200, List.generate(50, (i) => _request(i + 1)));
        }
        if (r.path == myClassesPath && revoked) return (200, []);
        return standard(r);
      });
      final (assigned, first) = await setup(adapter);
      final list = await directory.assignedAttendanceCorrections(
        school,
        assigned,
        first.correctionDay!,
      );
      final nextDay = await directory.assignedClassAttendance(
        school,
        assigned,
        DateTime.utc(2028, 2, 29),
      );
      final denied = failure(DirectoryFailureKind.forbidden);
      final before = adapter.requests.length;
      await expectLater(
        directory.assignedAttendanceCorrections(
          school,
          assigned,
          nextDay.correctionDay!,
          after: list.next,
        ),
        denied,
      );
      expect(adapter.requests, hasLength(before));
      revoked = true;
      await expectLater(
        directory.assignedAttendanceCorrections(
          school,
          assigned,
          first.correctionDay!,
        ),
        denied,
      );
      expect(adapter.requests.last.path, myClassesPath);
      expect(
        adapter.requests.where((r) => r.path == _corrections),
        hasLength(1),
      );
    },
  );

  test(
    'stale status is not replayed, and no reason from a server error escapes',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _corrections && r.method == 'POST'
            ? (409, {'message': 'not forwarded'})
            : standard(r),
      );
      final (assigned, official) = await setup(adapter);
      await expectLater(
        directory.requestAssignedAttendanceCorrection(
          school,
          assigned,
          official.entries.first.correctionMark!,
          AttendanceStatus.present,
          _reason,
          cancel: CancelToken(),
        ),
        throwsA(
          isA<AttendanceCorrectionFailure>().having(
            (e) => e.kind,
            'kind',
            AttendanceCorrectionFailureKind.stale,
          ),
        ),
      );
      expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    },
  );

  testWidgets(
    'without request permission official attendance is the only view',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _membership
            ? (
                200,
                [
                  {
                    ..._school,
                    'permissions': ['attendance.corrections.decide'],
                  },
                ],
              )
            : standard(r),
      );
      await mount(tester, adapter);
      expect(find.text('Attendance: Late'), findsOneWidget);
      expect(find.text('Attendance correction requests'), findsNothing);
      expect(
        find.byTooltip('Request correction for Synthetic student 001'),
        findsNothing,
      );
    },
  );

  testWidgets(
    'a later roster outage keeps last-loaded marks read-only until the same page is verified',
    (tester) async {
      var laterReads = 0;
      final adapter = DirectoryAdapter((r) {
        if (r.path != projection28) return standard(r);
        if (r.queryParameters['after'] == null) {
          return (
            200,
            [_recorded, ...List.generate(49, (index) => entry(index + 2))],
          );
        }
        laterReads++;
        return laterReads == 1 ? (503, null) : (200, [entry(51)]);
      });
      await mount(tester, adapter);
      expect(find.text('Attendance correction requests'), findsOneWidget);
      await tapInList(tester, 'Load more students');

      expect(find.text('Attendance correction requests'), findsNothing);
      expect(find.text('More students could not be loaded.'), findsOneWidget);
      expect(find.textContaining('previously loaded marks'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Attendance: Late').hitTestable(),
        110,
      );
      expect(find.text('Attendance: Late'), findsOneWidget);
      expect(
        find.byTooltip('Request correction for Synthetic student 001'),
        findsNothing,
      );

      await tapInList(tester, 'Retry next page', -110);
      expect(find.text('Attendance correction requests'), findsOneWidget);
      expect(find.textContaining('previously loaded marks'), findsNothing);
      expect(
        adapter.requests
            .where((r) => r.path == projection28)
            .map((r) => r.queryParameters['after']),
        [null, 'S-050', 'S-050'],
      );
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('explicit request, pending list and unchanged official mark', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 680);
    tester.platformDispatcher.textScaleFactorTestValue = 1.45;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final adapter = DirectoryAdapter(standard);
    await mount(tester, adapter);
    expect(
      find.byTooltip('Request correction for Synthetic student 002'),
      findsNothing,
    );
    await fill(tester);
    expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
    await tapInList(tester, 'Submit correction request');
    final status = find.text('Status: Pending review').hitTestable();
    await tester.scrollUntilVisible(status, 120);
    expect(
      find.textContaining('The official attendance mark did not change.'),
      findsOneWidget,
    );
    expect(find.text('Reason: $_reason'), findsOneWidget);
    expect(find.text('Approve'), findsNothing);
    expect(find.text(_recorded['studentId'] as String), findsNothing);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Attendance: Late').hitTestable(),
      110,
    );
    expect(find.text('Attendance: Late'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (label, status, uncertainSubmit) in [
    ('206', 206, false),
    ('200 with range', 200, true),
  ]) {
    testWidgets(
      'partial requester history ($label) retries the same day without a write',
      (tester) async {
        var reads = 0;
        final adapter = DirectoryAdapter((r) {
          if (r.path != _corrections) return standard(r);
          if (r.method == 'POST') return (503, null);
          reads++;
          return reads == 1 ? (status, []) : (200, [_request(1)]);
        });
        dio.interceptors.add(
          InterceptorsWrapper(
            onResponse: (response, handler) {
              final request = response.requestOptions;
              if (request.path == _corrections && request.method == 'GET') {
                response.headers.set('Cache-Control', 'no-store');
                if (reads == 1 && status == 200) {
                  response.headers.set('Content-Range', 'items 0-0/1');
                }
              }
              handler.next(response);
            },
          ),
        );
        await mount(tester, adapter);
        if (uncertainSubmit) {
          await fill(tester);
          await tapInList(tester, 'Submit correction request');
          expect(find.text('Request could not be confirmed'), findsOneWidget);
          await tapInList(tester, 'Review correction requests');
        } else {
          await tapInList(tester, 'Attendance correction requests');
        }
        expect(
          find.text('Correction requests could not be verified'),
          findsOneWidget,
        );
        expect(
          find.text(
            'No correction requests are available for this class and date.',
          ),
          findsNothing,
        );
        expect(find.text('Reason: $_reason'), findsNothing);
        expect(reads, 1);
        await tester.tap(find.text('Try again'));
        await tester.pumpAndSettle();
        final pending = find.text('Status: Pending review').hitTestable();
        await tester.scrollUntilVisible(pending, 110);
        expect(pending, findsOneWidget);
        expect(
          find.textContaining('Request submitted for review.'),
          findsNothing,
        );
        expect(find.text('Approve'), findsNothing);
        final history = adapter.requests
            .where((r) => r.path.endsWith('/corrections') && r.method == 'GET')
            .toList();
        expect(history.map((r) => r.path), [_corrections, _corrections]);
        for (final request in history) {
          expect(request.queryParameters, {'limit': 50});
        }
        expect(
          adapter.requests.where((r) => r.method != 'GET'),
          hasLength(uncertainSubmit ? 1 : 0),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('request history denial never displays rows or an empty result', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) => r.path == _corrections && r.method == 'GET'
          ? (403, [_request(1)])
          : standard(r),
    );
    await mount(tester, adapter);
    await tapInList(tester, 'Attendance correction requests');
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.text('Status: Pending review'), findsNothing);
    expect(find.text('Reason: $_reason'), findsNothing);
    expect(find.textContaining('No correction requests'), findsNothing);
    expect(find.text('Try again'), findsNothing);
    expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stale result clears form and requires roster reload', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) => r.path == _corrections && r.method == 'POST'
          ? (409, null)
          : standard(r),
    );
    await mount(tester, adapter);
    await fill(tester);
    await tapInList(tester, 'Submit correction request');
    expect(find.text('Correction not submitted'), findsOneWidget);
    expect(find.text(_reason), findsNothing);
    await tester.tap(find.text('Refresh official marks'));
    await tester.pumpAndSettle();
    expect(find.text('Attendance: Late'), findsOneWidget);
    expect(adapter.requests.where((r) => r.path == projection28), hasLength(2));
    expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
  });

  testWidgets('backgrounding clears reason synchronously before any request', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(standard);
    await mount(tester, adapter);
    await fill(tester);
    final controller = tester
        .widget<TextField>(find.byType(TextField))
        .controller!;
    expect(controller.text, _reason);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(controller.text, isEmpty);
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(_reason), findsNothing);
    expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
  });

  testWidgets('leaving list cancels the exact class/date request', (
    tester,
  ) async {
    final pending = Completer<(int, Object?)>();
    final adapter = DirectoryAdapter(
      (r) => r.path == _corrections && r.method == 'GET'
          ? pending.future
          : standard(r),
    );
    await mount(tester, adapter);
    final button = find.text('Attendance correction requests').hitTestable();
    await tester.scrollUntilVisible(button, 110);
    await tester.tap(button);
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
    final old = adapter.requests.last;
    expect(old.path, _corrections);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(old.cancelToken?.isCancelled, isTrue);
    pending.complete((200, [_request(1)]));
    await tester.pumpAndSettle();
    expect(find.text('Reason: $_reason'), findsNothing);
    expect(find.text('Attendance: Late'), findsOneWidget);
  });
}
