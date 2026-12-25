import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show
        AppLifecycleState,
        Card,
        ChoiceChip,
        FilledButton,
        Scrollable,
        ScrollableState;

import 'assigned_classes_test.dart'
    show firstAssignment, membershipPath, myClassesPath, staffMember;
import 'class_attendance_test.dart'
    show entry, projection28, pickFirstAttendanceDay;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

final _batch = projection28.replaceFirst('/roster', '/batch');
final _cap = '$_batch/capabilities';
const _open = {'closed': false, 'requiresApprovalForExisting': false};
final _sample = [entry(1), entry(2, status: 'LATE', revision: 7), entry(3)];

(int, Object?) setupResponse(RequestOptions r) {
  if (r.path == membershipPath) return (200, [staffMember]);
  if (r.path == myClassesPath) return (200, [firstAssignment]);
  if (r.path == projection28) return (200, _sample);
  if (r.path == _cap) return (200, _open);
  if (r.path == _batch && r.method == 'PUT') {
    final marks = (r.data as Map)['marks'] as List;
    return (
      200,
      {
        'marks': [
          for (final row in marks.cast<Map>())
            {
              'studentId': row['studentId'],
              'status': row['status'],
              'revision': (row['expectedRevision'] as int) + 1,
            },
        ],
      },
    );
  }
  return (404, null);
}

Matcher issue(AttendanceBatchIssue kind) => throwsA(
  isA<AttendanceBatchFailure>().having((error) => error.issue, 'issue', kind),
);

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(staffMember);
  final date = DateTime.utc(2028, 2, 28);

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

  Future<(AssignedClass, AttendanceBatchSheet)> initial(
    DirectoryAdapter adapter,
  ) async {
    dio.httpClientAdapter = adapter;
    await signIn();
    final assignment = (await directory.myClasses(school)).single;
    return (
      assignment,
      await directory.assignedAttendanceBatchSheet(
        school,
        assignment,
        date,
        cancel: CancelToken(),
      ),
    );
  }

  Future<void> tapFinder(
    WidgetTester tester,
    Finder finder, {
    bool settle = true,
    double step = 110,
  }) async {
    final target = finder.hitTestable();
    await tester.scrollUntilVisible(target, step);
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label, {bool settle = true}) =>
      tapFinder(tester, find.text(label), settle: settle);

  Future<void> mount(
    WidgetTester tester,
    DirectoryAdapter adapter, {
    bool openBatch = true,
  }) async {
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
    await tap(tester, 'My classes');
    await tap(tester, 'My assigned Grade One');
    await tap(tester, 'Class attendance');
    await pickFirstAttendanceDay(tester, '28');
    if (openBatch) await tap(tester, 'Mark attendance');
  }

  test(
    'one atomic PUT after repeated assignment, policy and fresh roster proof',
    () async {
      final adapter = DirectoryAdapter(setupResponse);
      final (assignment, sheet) = await initial(adapter);
      expect(adapter.requests.map((r) => r.path), [
        myClassesPath,
        myClassesPath,
        _cap,
        projection28,
      ]);
      await directory.saveAssignedAttendanceBatch(school, assignment, sheet, {
        sheet.learners.first: AttendanceStatus.present,
        sheet.learners[1]: AttendanceStatus.absent,
      }, cancel: CancelToken());
      expect(adapter.requests.skip(4).map((r) => r.path), [
        myClassesPath,
        _cap,
        projection28,
        _batch,
      ]);
      final writes = adapter.requests.where((r) => r.method != 'GET').toList();
      expect(writes.single.method, 'PUT');
      expect(writes.single.followRedirects, isFalse);
      expect(writes.single.data, {
        'marks': [
          {
            'studentId': entry(1)['studentId'],
            'status': 'PRESENT',
            'expectedRevision': 0,
          },
          {
            'studentId': entry(2)['studentId'],
            'status': 'ABSENT',
            'expectedRevision': 7,
          },
        ],
      });
    },
  );

  test(
    'assignment revoked, closure, policy change and moved/changed learner prevent all writes',
    () async {
      var state = 0;
      final adapter = DirectoryAdapter((r) {
        if (r.path == myClassesPath && state == 1) return (200, []);
        if (r.path == _cap && state == 2) {
          return (200, {..._open, 'closed': true});
        }
        if (r.path == _cap && state == 3) {
          return (200, {..._open, 'requiresApprovalForExisting': true});
        }
        if (r.path == projection28 && state == 4) {
          return (
            200,
            [entry(1, status: 'LATE', revision: 1), ..._sample.skip(1)],
          );
        }
        if (r.path == projection28 && state == 5) {
          return (200, _sample.skip(1).toList());
        }
        return setupResponse(r);
      });
      final (assignment, sheet) = await initial(adapter);
      for (final (mode, reason) in [
        (1, AttendanceBatchIssue.accessLost),
        (2, AttendanceBatchIssue.closed),
        (3, AttendanceBatchIssue.policyChanged),
        (4, AttendanceBatchIssue.stale),
        (5, AttendanceBatchIssue.stale),
      ]) {
        state = mode;
        await expectLater(
          directory.saveAssignedAttendanceBatch(school, assignment, sheet, {
            sheet.learners.first: AttendanceStatus.present,
          }, cancel: CancelToken()),
          issue(reason),
        );
      }
      expect(adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
    },
  );

  test(
    'policy-required existing marks, empty choices, other sheet or same status cannot mutate',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _cap
            ? (200, {..._open, 'requiresApprovalForExisting': true})
            : setupResponse(r),
      );
      final (assignment, sheet) = await initial(adapter);
      final other = await directory.assignedAttendanceBatchSheet(
        school,
        assignment,
        date,
        cancel: CancelToken(),
      );
      expect(sheet.canEdit(sheet.learners.first), isTrue);
      expect(sheet.canEdit(sheet.learners[1]), isFalse);
      final before = adapter.requests.length;
      for (final draft in <Map<AttendanceBatchLearner, AttendanceStatus>>[
        {},
        {sheet.learners[1]: AttendanceStatus.present},
        {sheet.learners[1]: AttendanceStatus.late},
        {other.learners.first: AttendanceStatus.present},
      ]) {
        await expectLater(
          directory.saveAssignedAttendanceBatch(
            school,
            assignment,
            sheet,
            draft,
            cancel: CancelToken(),
          ),
          issue(AttendanceBatchIssue.invalidDraft),
        );
      }
      expect(adapter.requests.length, before);
    },
  );

  test(
    'at most one 50-learner page, exact cursor reproof and stale epoch rejection',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == projection28
            ? (
                200,
                r.queryParameters['after'] == null
                    ? List.generate(50, (i) => entry(i + 1))
                    : [entry(51)],
              )
            : setupResponse(r),
      );
      final (assignment, first) = await initial(adapter);
      final second = await directory.assignedAttendanceBatchSheet(
        school,
        assignment,
        date,
        after: first.next,
        cancel: CancelToken(),
      );
      final draft = {
        for (final row in first.learners) row: AttendanceStatus.present,
        second.learners.single: AttendanceStatus.present,
      };
      await expectLater(
        directory.saveAssignedAttendanceBatch(
          school,
          assignment,
          first,
          draft,
          cancel: CancelToken(),
        ),
        issue(AttendanceBatchIssue.invalidDraft),
      );
      await directory.saveAssignedAttendanceBatch(school, assignment, second, {
        second.learners.single: AttendanceStatus.late,
      }, cancel: CancelToken());
      expect(adapter.requests[adapter.requests.length - 2].queryParameters, {
        'limit': 50,
        'after': entry(50)['studentNumber'],
      });
      session.suspendProtectedReads();
      await expectLater(
        directory.assignedAttendanceBatchSheet(
          school,
          assignment,
          date,
          after: first.next,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
    },
  );

  test(
    'stale, policy, closed, expired and malformed save responses are never replayed',
    () async {
      var status = 409;
      final adapter = DirectoryAdapter(
        (r) => r.path == _batch ? (status, {'marks': []}) : setupResponse(r),
      );
      final (assignment, sheet) = await initial(adapter);
      for (final (code, reason) in [
        (409, AttendanceBatchIssue.stale),
        (422, AttendanceBatchIssue.policyChanged),
        (423, AttendanceBatchIssue.closed),
        (401, AttendanceBatchIssue.signedOut),
        (503, AttendanceBatchIssue.unconfirmed),
        (200, AttendanceBatchIssue.unconfirmed),
      ]) {
        status = code;
        final before = adapter.requests.where((r) => r.method == 'PUT').length;
        await expectLater(
          directory.saveAssignedAttendanceBatch(school, assignment, sheet, {
            sheet.learners.first: AttendanceStatus.present,
          }, cancel: CancelToken()),
          issue(reason),
        );
        expect(
          adapter.requests.where((r) => r.method == 'PUT').length,
          before + 1,
        );
      }
    },
  );

  test('interrupted recovery treats prior assignment only as locator and rejects lost current assignment', () async {
    var revoked=false;
    final adapter=DirectoryAdapter((r){
      if(r.path==myClassesPath&&revoked)return (200,[]);
      return setupResponse(r);
    });
    final (assigned,_)=await initial(adapter);
    final epoch=session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch,revalidate:false);
    final lease=await session.access(),before=adapter.requests.length;
    revoked=true;
    await expectLater(directory.recoverInterruptedAssignedAttendance(school,assigned,date,lease,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(adapter.requests.skip(before).map((r)=>(r.method,r.path)),[('GET',myClassesPath)]);
    expect(adapter.requests.where((r)=>r.method=='PUT'),isEmpty);
  });

  testWidgets(
    'each mark requires selection and review, Back from preview makes no write',
    (tester) async {
      final adapter = DirectoryAdapter(setupResponse);
      await mount(tester, adapter);
      final review = find.widgetWithText(FilledButton, 'Review selected marks');
      expect(tester.widget<FilledButton>(review).onPressed, isNull);
      expect(find.text('Selected: 0 of up to 50'), findsOneWidget);
      await tapFinder(tester, find.widgetWithText(ChoiceChip, 'Present').first);
      await tapFinder(tester, find.text('Review selected marks'), step: -110);
      expect(find.textContaining('Not marked → Present'), findsOneWidget);
      expect(adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Selected: 1 of up to 50'), findsOneWidget);
      expect(adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
      await tap(tester, 'Review selected marks');
      await tap(tester, 'Confirm and save 1 mark');
      expect(find.text('Saved 1 attendance mark.'), findsOneWidget);
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
      expect(adapter.requests.last.path, projection28);
    },
  );

  testWidgets(
    'confirmed ordinary later-page save retries the exact current roster without resending',
    (tester) async {
      final cursor = entry(50)['studentNumber'];
      var saved = false;
      var available = false;
      final afterSaveReads = <RequestOptions>[];
      final adapter = DirectoryAdapter((r) {
        if (r.method == 'PUT' && r.path == _batch) {
          saved = true;
          return setupResponse(r);
        }
        if (r.path != projection28) return setupResponse(r);
        if (saved) {
          afterSaveReads.add(r);
          if (!available) {
            throw DioException.connectionError(
              requestOptions: r,
              reason: 'Synthetic connection loss after the acknowledged save',
            );
          }
        }
        return (
          200,
          r.queryParameters['after'] == cursor
              ? [saved ? entry(51, status: 'LATE', revision: 2) : entry(51)]
              : List.generate(50, (i) => entry(i + 1)),
        );
      });
      await mount(tester, adapter);
      final roster = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      // The footer is beyond the existing helper's 50 short drag bound.
      for (
        var i = 0;
        i < 8 && find.text('Next roster page').hitTestable().evaluate().isEmpty;
        i++
      ) {
        roster.position.jumpTo(roster.position.maxScrollExtent);
        await tester.pumpAndSettle();
      }
      await tap(tester, 'Next roster page');
      await tapFinder(tester, find.widgetWithText(ChoiceChip, 'Present').first);
      await tapFinder(tester, find.text('Review selected marks'), step: -110);
      await tap(tester, 'Confirm and save 1 mark');

      expect(afterSaveReads, hasLength(1));
      expect(afterSaveReads.single.queryParameters['after'], cursor);
      expect(
        find.text(
          'Save confirmed for 1 attendance mark. Current attendance could not be refreshed.',
        ),
        findsOneWidget,
      );
      expect(find.text('Synthetic student 001'), findsNothing);
      expect(find.text('Synthetic student 051'), findsNothing);
      expect(find.text('Mark attendance'), findsNothing);

      available = true;
      await tap(tester, 'Try again');
      expect(afterSaveReads, hasLength(2));
      expect(afterSaveReads.last.path, projection28);
      expect(
        afterSaveReads.last.queryParameters,
        afterSaveReads.first.queryParameters,
      );
      expect(find.text('Synthetic student 051'), findsOneWidget);
      expect(find.text('Attendance: Late'), findsOneWidget);
      expect(find.text('Attendance: Present'), findsNothing);
      expect(find.text('Synthetic student 001'), findsNothing);
      final write = adapter.requests.where((r) => r.method != 'GET').single;
      expect((write.method, write.path), ('PUT', _batch));
      expect(write.data, {
        'marks': [
          {
            'studentId': entry(51)['studentId'],
            'status': 'PRESENT',
            'expectedRevision': 0,
          },
        ],
      });
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'confirmed ordinary save does not show a changed later roster page or switch pages',
    (tester) async {
      final cursor = entry(50)['studentNumber'];
      var saved = false;
      final afterSaveReads = <RequestOptions>[];
      final adapter = DirectoryAdapter((r) {
        if (r.method == 'PUT' && r.path == _batch) {
          saved = true;
          return setupResponse(r);
        }
        if (r.path != projection28) return setupResponse(r);
        if (saved) afterSaveReads.add(r);
        return (
          200,
          r.queryParameters['after'] == cursor
              ? [saved ? entry(52, status: 'LATE', revision: 3) : entry(51)]
              : List.generate(50, (i) => entry(i + 1)),
        );
      });
      await mount(tester, adapter);
      final roster = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      for (
        var i = 0;
        i < 8 && find.text('Next roster page').hitTestable().evaluate().isEmpty;
        i++
      ) {
        roster.position.jumpTo(roster.position.maxScrollExtent);
        await tester.pumpAndSettle();
      }
      await tap(tester, 'Next roster page');
      await tapFinder(tester, find.widgetWithText(ChoiceChip, 'Present').first);
      await tapFinder(tester, find.text('Review selected marks'), step: -110);
      await tap(tester, 'Confirm and save 1 mark');

      void expectChangedRoster() {
        expect(
          find.text(
            'Save confirmed for 1 attendance mark. Current attendance could not be refreshed.',
          ),
          findsOneWidget,
        );
        expect(
          find.text(
            'The saved roster page changed. No current marks are shown.',
          ),
          findsOneWidget,
        );
        expect(find.text('Open first roster page'), findsOneWidget);
        expect(find.text('Synthetic student 001'), findsNothing);
        expect(find.text('Synthetic student 051'), findsNothing);
        expect(find.text('Synthetic student 052'), findsNothing);
        expect(find.text('Saved 1 attendance mark.'), findsNothing);
        expect(find.text('Mark attendance'), findsNothing);
      }

      expect(afterSaveReads, hasLength(1));
      expect(afterSaveReads.single.queryParameters['after'], cursor);
      expectChangedRoster();
      await tap(tester, 'Try again');
      expectChangedRoster();
      expect(afterSaveReads, hasLength(2));
      expect(afterSaveReads.every((read) => read.path == projection28), isTrue);
      expect(
        afterSaveReads.last.queryParameters,
        afterSaveReads.first.queryParameters,
      );
      final write = adapter.requests.where((r) => r.method != 'GET').single;
      expect((write.method, write.path), ('PUT', _batch));
      expect(write.data, {
        'marks': [
          {
            'studentId': entry(51)['studentId'],
            'status': 'PRESENT',
            'expectedRevision': 0,
          },
        ],
      });
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('leaving selections asks before discarding and never writes', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(setupResponse);
    await mount(tester, adapter);
    await tapFinder(tester, find.widgetWithText(ChoiceChip, 'Present').first);
    final before = adapter.requests.length;
    Future<void> back() async {
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
    }

    await back();
    expect(find.text('Discard unsent selections?'), findsOneWidget);
    expect(
      find.textContaining('1 attendance selection has not been sent'),
      findsOneWidget,
    );
    expect(adapter.requests, hasLength(before));
    await back();
    expect(find.text('Selected: 1 of up to 50'), findsOneWidget);
    await back();
    await tap(tester, 'Keep selections');
    expect(find.text('Selected: 1 of up to 50'), findsOneWidget);
    await back();
    await tap(tester, 'Discard and return');
    expect(find.text('Review selected marks'), findsNothing);
    expect(find.text('Discard unsent selections?'), findsNothing);
    expect(adapter.requests.last.path, projection28);
    expect(adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
  });

  testWidgets(
    '409 refresh preserves only unchanged selected learners and requires review again',
    (tester) async {
      var rejected = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _batch) {
          rejected = true;
          return (409, null);
        }
        if (r.path == projection28 && rejected) {
          return (
            200,
            [entry(1, status: 'EXCUSED', revision: 1), ..._sample.skip(1)],
          );
        }
        return setupResponse(r);
      });
      await mount(tester, adapter);
      await tapFinder(tester, find.widgetWithText(ChoiceChip, 'Present').first);
      final learnerTwo = find.ancestor(
        of: find.text('Synthetic student 002'),
        matching: find.byType(Card),
      );
      await tapFinder(
        tester,
        find.descendant(
          of: learnerTwo,
          matching: find.widgetWithText(ChoiceChip, 'Absent'),
        ),
      );
      await tapFinder(tester, find.text('Review selected marks'), step: -110);
      await tap(tester, 'Confirm and save 2 marks');
      expect(find.text('Attendance changed'), findsOneWidget);
      await tap(tester, 'Refresh and review draft');
      expect(
        find.textContaining('1 selection(s) were cleared'),
        findsOneWidget,
      );
      expect(find.text('Selected: 1 of up to 50'), findsOneWidget);
      expect(find.text('Confirm and save 1 mark'), findsNothing);
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
    },
  );

  testWidgets('published closure blocks controls; reading is still available', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) =>
          r.path == _cap ? (200, {..._open, 'closed': true}) : setupResponse(r),
    );
    await mount(tester, adapter);
    expect(find.text('Attendance marking is closed'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(adapter.requests.where((r) => r.path == projection28), hasLength(1));
    expect(adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
  });

  for (final outcome in [
    'closed before write',
    'closed at write',
    'stale write acknowledgement',
    'accepted before closure',
  ]) {
    testWidgets('ordinary confirmation distinguishes $outcome', (tester) async {
      var closed = false;
      var committed = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _cap) return (200, {..._open, 'closed': closed});
        if (r.path == _batch && r.method == 'PUT') {
          closed = true;
          if (outcome == 'closed at write') return (423, null);
          if (outcome == 'stale write acknowledgement') {
            return (
              200,
              {
                'marks': [
                  {
                    'studentId': entry(2)['studentId'],
                    'status': 'ABSENT',
                    'revision': 7,
                  },
                ],
              },
            );
          }
          committed = true;
          return setupResponse(r);
        }
        if (r.path == projection28 && committed) {
          return (
            200,
            [entry(1), entry(2, status: 'ABSENT', revision: 8), entry(3)],
          );
        }
        return setupResponse(r);
      });
      await mount(tester, adapter);
      final beforePreview = adapter.requests.length;
      final learner = find.ancestor(
        of: find.text('Synthetic student 002'),
        matching: find.byType(Card),
      );
      await tapFinder(
        tester,
        find.descendant(
          of: learner,
          matching: find.widgetWithText(ChoiceChip, 'Absent'),
        ),
      );
      await tapFinder(tester, find.text('Review selected marks'), step: -110);
      expect(find.textContaining('Late → Absent'), findsOneWidget);
      // Editing the retained exact roster is not itself an HTTP mutation.
      expect(adapter.requests, hasLength(beforePreview));
      if (outcome == 'closed before write') closed = true;
      await tap(tester, 'Confirm and save 1 mark');

      List<String> pathsSincePreview() =>
          adapter.requests.skip(beforePreview).map((r) => r.path).toList();
      Iterable<RequestOptions> writes() =>
          adapter.requests.where((r) => r.method != 'GET');
      if (outcome == 'closed before write') {
        expect(pathsSincePreview(), [myClassesPath, _cap]);
        expect(writes(), isEmpty);
      } else {
        expect(writes().single.method, 'PUT');
        expect(writes().single.data, {
          'marks': [
            {
              'studentId': entry(2)['studentId'],
              'status': 'ABSENT',
              'expectedRevision': 7,
            },
          ],
        });
      }

      const saved = 'Saved 1 attendance mark.';
      if (outcome == 'accepted before closure') {
        expect(pathsSincePreview(), [
          myClassesPath,
          _cap,
          projection28,
          _batch,
          myClassesPath,
          projection28,
        ]);
        expect(find.text(saved), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Synthetic student 002'),
          110,
        );
        expect(find.text('Attendance: Absent'), findsOneWidget);
        expect(find.text('Attendance: Late'), findsNothing);
        // The official roster remains readable. Re-entering the ordinary
        // editor doesn't turn that accepted save into fresh write authority.
        await tapFinder(tester, find.text('Mark attendance'), step: -110);
        expect(find.text('Attendance marking is closed'), findsOneWidget);
        expect(find.byType(ChoiceChip), findsNothing);
        expect(writes(), hasLength(1));
        return;
      }

      if (outcome == 'stale write acknowledgement') {
        expect(
          find.text('Attendance save could not be confirmed'),
          findsOneWidget,
        );
        expect(find.textContaining('Nothing was saved'), findsNothing);
      } else {
        expect(find.text('Attendance marking is closed'), findsOneWidget);
        expect(find.textContaining('Nothing was saved'), findsOneWidget);
      }
      expect(find.text(saved), findsNothing);
      expect(find.text('Confirm and save 1 mark'), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      if (outcome != 'closed before write') {
        expect(pathsSincePreview(), [
          myClassesPath,
          _cap,
          projection28,
          _batch,
        ]);
      }
      final beforeReadback = adapter.requests.length;
      await tap(tester, 'Return to official attendance');
      expect(
        adapter.requests.skip(beforeReadback).map((r) => (r.method, r.path)),
        [('GET', myClassesPath), ('GET', projection28)],
      );
      await tester.scrollUntilVisible(find.text('Synthetic student 002'), 110);
      expect(find.text('Attendance: Late'), findsOneWidget);
      expect(find.text('Attendance: Absent'), findsNothing);
      expect(find.text(saved), findsNothing);
    });
  }

  testWidgets(
    'reconnect and reopen after a failed preflight never sends the old edit',
    (tester) async {
      var disconnected = false;
      final adapter = DirectoryAdapter((request) {
        if (disconnected && request.path == _cap && request.method == 'GET') {
          throw DioException.connectionError(
            requestOptions: request,
            reason: 'Synthetic connection loss before attendance save',
          );
        }
        return setupResponse(request);
      });
      Iterable<(String, String)> since(int checkpoint) => adapter.requests
          .skip(checkpoint)
          .map((request) => (request.method, request.path));
      Iterable<RequestOptions> writes() =>
          adapter.requests.where((request) => request.method != 'GET');

      await mount(tester, adapter);
      expect(
        find.textContaining('Online only. Unsaved selections'),
        findsOneWidget,
      );
      await tapFinder(tester, find.widgetWithText(ChoiceChip, 'Present').first);
      await tapFinder(tester, find.text('Review selected marks'), step: -110);
      expect(find.textContaining('Not marked → Present'), findsOneWidget);
      expect(
        find.textContaining('Online only. Unsaved selections'),
        findsOneWidget,
      );
      final beforeFailure = adapter.requests.length;
      disconnected = true;
      await tap(tester, 'Confirm and save 1 mark');
      expect(since(beforeFailure), [('GET', myClassesPath), ('GET', _cap)]);
      expect(writes(), isEmpty);
      expect(find.text('Attendance could not be verified'), findsOneWidget);
      expect(find.textContaining('No save was attempted'), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('Synthetic student 001'), findsNothing);

      final afterFailure = adapter.requests.length;
      disconnected = false;
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(since(afterFailure), isEmpty);

      // Both Back controls and the explicit Return action protect only this
      // proven unsent selection. Keeping it returns to the failure screen.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Discard unsent selections?'), findsOneWidget);
      expect(since(afterFailure), isEmpty);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Attendance could not be verified'), findsOneWidget);
      expect(since(afterFailure), isEmpty);
      await tap(tester, 'Return to official attendance');
      expect(find.text('Discard unsent selections?'), findsOneWidget);
      await tap(tester, 'Keep selections');
      expect(find.text('Attendance could not be verified'), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(since(afterFailure), isEmpty);

      // Explicit discard disposes the original editor. Re-entry mounts a
      // fresh editor for the same scope instead of continuing the old review.
      await tap(tester, 'Return to official attendance');
      await tap(tester, 'Discard and return');
      expect(since(afterFailure), [
        ('GET', myClassesPath),
        ('GET', projection28),
      ]);
      final beforeReopen = adapter.requests.length;
      await tap(tester, 'Mark attendance');
      expect(since(beforeReopen), [
        ('GET', myClassesPath),
        ('GET', _cap),
        ('GET', projection28),
      ]);
      expect(find.text('Selected: 0 of up to 50'), findsOneWidget);
      final review = find.widgetWithText(FilledButton, 'Review selected marks');
      expect(tester.widget<FilledButton>(review).onPressed, isNull);
      expect(find.text('Confirm and save 1 mark'), findsNothing);
      expect(find.text('Check whether saved'), findsNothing);
      expect(writes(), isEmpty);

      final beforeFreshReview = adapter.requests.length;
      await tapFinder(tester, find.widgetWithText(ChoiceChip, 'Absent').first);
      await tapFinder(tester, find.text('Review selected marks'), step: -110);
      expect(find.textContaining('Not marked → Absent'), findsOneWidget);
      expect(find.textContaining('Not marked → Present'), findsNothing);
      expect(since(beforeFreshReview), isEmpty);
      await tap(tester, 'Confirm and save 1 mark');
      final write = writes().single;
      expect((write.method, write.path), ('PUT', _batch));
      expect(write.data, {
        'marks': [
          {
            'studentId': entry(1)['studentId'],
            'status': 'ABSENT',
            'expectedRevision': 0,
          },
        ],
      });
      expect(find.text('Saved 1 attendance mark.'), findsOneWidget);
    },
  );

  testWidgets(
    'same-generation bearer change scrubs the open pre-dispatch discard prompt',
    (tester) async {
      var disconnected = false;
      final adapter = DirectoryAdapter((r) {
        if (disconnected && r.path == _cap && r.method == 'GET') {
          throw DioException.connectionError(
            requestOptions: r,
            reason: 'Synthetic pre-dispatch connection loss',
          );
        }
        return setupResponse(r);
      });
      await mount(tester, adapter);
      await tapFinder(tester, find.widgetWithText(ChoiceChip, 'Present').first);
      await tapFinder(tester, find.text('Review selected marks'), step: -110);
      disconnected = true;
      await tap(tester, 'Confirm and save 1 mark');
      await tap(tester, 'Return to official attendance');
      expect(find.text('Discard unsent selections?'), findsOneWidget);
      final generation = session.generation;
      final epoch = session.protectedReadEpoch;
      final old = await session.access();
      final before = adapter.requests.length;
      final replacement = await session.access(rejected: old);
      expect(session.generation, generation);
      expect(session.protectedReadEpoch, epoch);
      expect(session.isCurrentBearer(old), isFalse);
      expect(session.isCurrentBearer(replacement), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Discard unsent selections?'), findsNothing);
      expect(find.text('Keep selections'), findsNothing);
      expect(find.textContaining('selection has not been sent'), findsNothing);
      expect(find.text('Synthetic student 001'), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(
        find.text('Attendance selections are no longer available'),
        findsOneWidget,
      );
      expect(adapter.requests, hasLength(before));
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'access denial before write never offers to keep an unsent draft',
    (tester) async {
      var denied = false;
      final adapter = DirectoryAdapter((r) {
        if (denied && r.path == _cap && r.method == 'GET') {
          return (403, null);
        }
        return setupResponse(r);
      });
      await mount(tester, adapter);
      await tapFinder(tester, find.widgetWithText(ChoiceChip, 'Present').first);
      await tapFinder(tester, find.text('Review selected marks'), step: -110);
      denied = true;
      await tap(tester, 'Confirm and save 1 mark');
      expect(
        find.text('Attendance access is no longer available'),
        findsOneWidget,
      );
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('Synthetic student 001'), findsNothing);
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      final before = adapter.requests.length;
      await tap(tester, 'Return to official attendance');
      expect(find.text('Discard unsent selections?'), findsNothing);
      expect(
        adapter.requests.skip(before).map((r) => (r.method, r.path)),
        [('GET', myClassesPath), ('GET', projection28)],
      );
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    },
  );

  for (final (rotateFirst, settleEarly) in [
    (false, false),
    (true, false),
    (true, true),
  ]) {
    testWidgets(
      'raw suspension after ordinary PUT detaches the unknown outcome without resend (rotate first: $rotateFirst, settle before tick: $settleEarly)',
      (tester) async {
        final wire = Completer<(int, Object?)>();
        var committed = false;
        final adapter = DirectoryAdapter((r) {
          if (r.path == _batch && r.method == 'PUT') return wire.future;
          if (r.path == projection28 && committed) {
            return (200, [entry(1, status: 'PRESENT', revision: 1)]);
          }
          return setupResponse(r);
        });
        await mount(tester, adapter);
        await tapFinder(
          tester,
          find.widgetWithText(ChoiceChip, 'Present').first,
        );
        await tapFinder(tester, find.text('Review selected marks'), step: -110);
        await tap(tester, 'Confirm and save 1 mark', settle: false);
        for (var i = 0; i < 25 && adapter.requests.last.path != _batch; i++) {
          await tester.pump(const Duration(milliseconds: 25));
        }
        final write = adapter.requests.last;
        expect((write.method, write.path), ('PUT', _batch));
        final before = adapter.requests.length;
        if (rotateFirst) {
          final generation = session.generation;
          final old = await session.access();
          await session.access(rejected: old);
          expect(session.generation, generation);
          expect(session.isCurrentBearer(old), isFalse);
          await tester.pump();
          expect(write.cancelToken?.isCancelled, isFalse);
          expect(adapter.requests, hasLength(before));
        }
        final epoch = session.suspendProtectedReads();

        void expectUnknown() {
          expect(
            find.text('Attendance save outcome unavailable'),
            findsOneWidget,
          );
          expect(
            find.textContaining('may have reached the school'),
            findsOneWidget,
          );
          expect(
            find.textContaining('Current marks do not prove'),
            findsOneWidget,
          );
          expect(find.text('Synthetic student 001'), findsNothing);
          expect(find.byType(ChoiceChip), findsNothing);
          expect(find.textContaining('Saved 1 attendance'), findsNothing);
          expect(find.textContaining('Nothing was saved'), findsNothing);
          expect(find.text('Check whether saved'), findsNothing);
          expect(find.text('Confirm and save 1 mark'), findsNothing);
        }

        if (settleEarly) {
          // No fake time advances after the raw epoch changes. The held PUT
          // settles before the next periodic tick, after raw resume.
          expect(write.cancelToken?.isCancelled, isFalse);
          await session.resumeProtectedReads(epoch, revalidate: false);
          committed = true;
          wire.complete(setupResponse(write));
          for (var i = 0; i < 5; i++) {
            await tester.pump();
          }
          expectUnknown();
          expect(adapter.requests, hasLength(before));
        } else {
          await tester.pump(const Duration(milliseconds: 150));
          await tester.pumpAndSettle();
          expectUnknown();
          expect(write.cancelToken?.isCancelled, isFalse);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          await tap(tester, 'Return to official attendance');
          expectUnknown();
          expect(adapter.requests, hasLength(before));
          expect(write.cancelToken?.isCancelled, isFalse);

          // Late successful server acknowledgement cannot reattach to a lost
          // presentation epoch or prove the original outcome to this screen.
          committed = true;
          wire.complete(setupResponse(write));
          await tester.pumpAndSettle();
          expectUnknown();
          expect(adapter.requests, hasLength(before));
          await session.resumeProtectedReads(epoch, revalidate: false);
          await tester.pumpAndSettle();
          expectUnknown();
          expect(adapter.requests, hasLength(before));
        }
        await tap(tester, 'Return to official attendance');
        expect(
          adapter.requests.skip(before).map((r) => (r.method, r.path)),
          [('GET', myClassesPath), ('GET', projection28)],
        );
        expect(find.text('Attendance: Present'), findsOneWidget);
        expect(find.textContaining('Saved 1 attendance'), findsNothing);
        expect(adapter.requests.where((r) => r.method != 'GET'), hasLength(1));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'app background during confirmation preflight cancels and makes no write',
    (tester) async {
      var capLoads = 0;
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter((r) {
        if (r.path == _cap && ++capLoads == 2) return pending.future;
        return setupResponse(r);
      });
      await mount(tester, adapter);
      await tapFinder(tester, find.widgetWithText(ChoiceChip, 'Present').first);
      await tapFinder(tester, find.text('Review selected marks'), step: -110);
      await tap(tester, 'Confirm and save 1 mark', settle: false);
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final preflight = adapter.requests.last;
      expect(preflight.path, _cap);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(preflight.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _open));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Review attendance changes'), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
    },
  );
}
