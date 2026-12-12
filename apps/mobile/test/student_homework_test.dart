import 'dart:async';
import 'dart:typed_data' show Uint8List;
import 'dart:ui' show Size;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable, ScrollableState, TextField;

import 'my_children_test.dart' show activeMember, anotherSchoolId, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _memberships = '/api/v1/me/schools';
const _proof = '/api/v1/schools/$schoolId/my-student';
const _tasks = '/api/v1/schools/$schoolId/my-student-homework';
const _taskId = '13fe0681-530d-4175-9752-000000000001';
const _submission = '$_tasks/$_taskId/submission';
const _student = {'displayName': 'Synthetic verified student'};

Map<String, Object?> _task(int i, {int? revision}) => {
  'id': '13fe0681-530d-4175-9752-${i.toString().padLeft(12, '0')}',
  'classLabel': 'Primary science',
  'section': 'C',
  'subjectLabel': 'Biology',
  'title': 'Seed observation $i',
  'instructions': '<b>Plain text</b> https://example.test/instructions',
  'dueOn': '2028-02-29',
  'submissionRevision': revision,
};

Map<String, Object?> _answer(int revision, String answer) => {
  'answer': answer,
  'revision': revision,
  'submittedAt': '2028-02-28T09:30:00+05:30',
};

class _HomeworkEnvelopeAdapter extends DirectoryAdapter {
  _HomeworkEnvelopeAdapter(super.reply, {required this.isRanged});

  final bool Function(RequestOptions) isRanged;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    final response = await super.fetch(options, data, cancel);
    if (isRanged(options)) {
      response.headers['Content-Range'] = ['bytes 0-49/99'];
    }
    return response;
  }
}

void main() {
  late FakeAuth auth;
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(activeMember);

  setUp(() {
    auth = FakeAuth();
    session = WorkspaceSession(auth, MemoryVault(), now: () => now);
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
    final entry = find.text(text).hitTestable();
    await tester.scrollUntilVisible(
      entry,
      step,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(entry);
    await tester.pumpAndSettle();
  }

  Future<void> openHomework(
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
    await tapInList(tester, 'My homework');
  }

  Future<void> edit(
    WidgetTester tester,
    String answer, {
    String button = 'Write answer',
  }) async {
    await tapInList(tester, button);
    final field = find.byType(TextField).hitTestable();
    await tester.scrollUntilVisible(
      field,
      110,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(field, answer);
    await tester.pumpAndSettle();
  }

  test(
    'uses proof, protected pagination, own answer GET and exact PUT revisions',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _proof => (200, _student),
          _tasks =>
            r.queryParameters['after'] == null
                ? (200, List.generate(50, (i) => _task(i + 1)))
                : (200, [_task(51)]),
          _submission when r.method == 'PUT' => (
            200,
            _answer(
              (r.data['expectedRevision'] as int) + 1,
              r.data['answer'] as String,
            ),
          ),
          _submission => (200, _answer(1, 'first')),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final me = await directory.myStudent(school);
      final page = await directory.myStudentHomework(school, me);
      final next = await directory.myStudentHomework(
        school,
        me,
        after: page.next,
      );
      expect(next.tasks.single.assignment.title, 'Seed observation 51');
      expect(next.next, isNull);
      final item = page.tasks.first;
      final first = await directory.submitWrittenHomework(
        school,
        me,
        item,
        ' first ',
        cancel: CancelToken(),
      );
      final existing = await directory.myHomeworkAnswer(school, me, item);
      final second = await directory.submitWrittenHomework(
        school,
        me,
        item,
        'revised',
        replacing: existing,
        cancel: CancelToken(),
      );
      expect(me.displayName, _student['displayName']);
      expect(first.revision, 1);
      expect(second.revision, 2);
      expect(second.answer, 'revised');
      expect(adapter.requests.map((r) => r.path), [
        _proof,
        _tasks,
        _tasks,
        _submission,
        _submission,
        _submission,
      ]);
      expect(adapter.requests[2].queryParameters, {
        'limit': 50,
        'after': _task(50)['id'],
      });
      expect(adapter.requests[3].data, {
        'answer': 'first',
        'expectedRevision': 0,
      });
      expect(adapter.requests[5].data, {
        'answer': 'revised',
        'expectedRevision': 1,
      });
      for (final request in adapter.requests) {
        expect(request.headers['Authorization'], 'Bearer access-initial');
        expect(request.headers['Cache-Control'], 'no-store');
        expect(request.followRedirects, isFalse);
        if (request.method == 'GET') expect(request.data, isNull);
      }
    },
  );

  test(
    'does not retry a write on validation, auth, conflict, deadline or server errors',
    () async {
      var status = 401;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _proof => (200, _student),
          _tasks => (200, [_task(1)]),
          _submission => (status, null),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final me = await directory.myStudent(school);
      final task = (await directory.myStudentHomework(school, me)).tasks.single;
      for (final (http, kind) in [
        (400, HomeworkSubmitFailureKind.invalidInput),
        (401, HomeworkSubmitFailureKind.signInRequired),
        (409, HomeworkSubmitFailureKind.conflict),
        (422, HomeworkSubmitFailureKind.deadline),
        (500, HomeworkSubmitFailureKind.unconfirmed),
      ]) {
        status = http;
        await expectLater(
          directory.submitWrittenHomework(
            school,
            me,
            task,
            'attempt',
            cancel: CancelToken(),
          ),
          throwsA(
            isA<HomeworkSubmitFailure>().having((e) => e.kind, 'kind', kind),
          ),
        );
      }
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(5));
      expect(auth.refreshes, isEmpty);
    },
  );

  test('scope and returned revisions fail closed', () async {
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        _proof => (200, _student),
        _tasks => (200, [_task(1, revision: 3), _task(2)]),
        _submission => (200, _answer(2, 'unexpected lower or wrong revision')),
        _ => (404, null),
      },
    );
    dio.httpClientAdapter = adapter;
    await signIn();
    final me = await directory.myStudent(school);
    final task = (await directory.myStudentHomework(school, me)).tasks.first;
    final forbidden = failure(DirectoryFailureKind.forbidden);
    await expectLater(
      directory.myStudentHomework(SchoolMembership.fromJson(otherMember), me),
      forbidden,
    );
    await expectLater(
      directory.myHomeworkAnswer(school, me, task),
      failure(DirectoryFailureKind.invalidResponse),
    );
    await expectLater(
      directory.submitWrittenHomework(
        school,
        me,
        task,
        'missing saved version',
        cancel: CancelToken(),
      ),
      throwsA(
        isA<HomeworkSubmitFailure>().having(
          (e) => e.kind,
          'kind',
          HomeworkSubmitFailureKind.denied,
        ),
      ),
    );
    session.suspendProtectedReads();
    await expectLater(directory.myStudentHomework(school, me), forbidden);
    expect(adapter.requests.map((r) => r.path), [_proof, _tasks, _submission]);
  });

  testWidgets('non-student never loads homework or editor', (tester) async {
    final adapter = DirectoryAdapter(
      (r) => r.path == _memberships ? (200, [activeMember]) : (404, null),
    );
    await openHomework(tester, adapter);
    expect(adapter.requests.map((r) => r.path), [_memberships, _proof]);
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets(
    'school switch discards pending own-account proof; retry gates assignment',
    (tester) async {
      const cedarProof = '/api/v1/schools/$anotherSchoolId/my-student';
      const cedarTasks = '/api/v1/schools/$anotherSchoolId/my-student-homework';
      const cedarStudent = 'Synthetic Cedar verified student';
      final pendingOak = Completer<(int, Object?)>();
      final pendingCedar = Completer<(int, Object?)>();
      var cedarAttempts = 0;
      final adapter = DirectoryAdapter((r) {
        switch (r.path) {
          case _memberships:
            return (200, [activeMember, otherMember]);
          case _proof:
            return pendingOak.future;
          case cedarProof:
            cedarAttempts++;
            return switch (cedarAttempts) {
              1 => (503, null),
              2 => pendingCedar.future,
              _ => (404, null),
            };
          case cedarTasks:
            return (200, [_task(2)]);
          default:
            return (404, null);
        }
      });

      Future<void> openProof(String name) async {
        await tester.tap(find.text(name));
        await tester.pumpAndSettle();
        final homework = find.text('My homework').hitTestable();
        await tester.scrollUntilVisible(
          homework,
          100,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(homework);
        await tester.pump();
      }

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
      await openProof('Oak Grove');
      await tester.pump(const Duration(milliseconds: 30));
      final oak = adapter.requests.last;
      expect(oak.path, _proof);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(oak.cancelToken?.isCancelled, isTrue);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      await openProof('Cedar Creek');
      await tester.pumpAndSettle();
      expect(find.text('Student homework could not be loaded'), findsOneWidget);
      expect(cedarAttempts, 1);
      expect(adapter.requests.where((r) => r.path == cedarTasks), isEmpty);
      await tester.tap(find.text('Try again'));
      await tester.pump(const Duration(milliseconds: 30));
      expect(adapter.requests.last.path, cedarProof);
      expect(cedarAttempts, 2);
      // Complete A despite cancellation. Neither the old identity nor any
      // assignments can appear while B's own verification is still pending.
      pendingOak.complete((200, _student));
      await tester.pump(const Duration(milliseconds: 30));
      expect(find.textContaining(_student['displayName']!), findsNothing);
      expect(find.textContaining(cedarStudent), findsNothing);
      expect(find.text('Seed observation 2'), findsNothing);
      expect(adapter.requests.where((r) => r.path == cedarTasks), isEmpty);

      pendingCedar.complete((200, {'displayName': cedarStudent}));
      await tester.pumpAndSettle();
      expect(find.text('$cedarStudent · Cedar Creek'), findsOneWidget);
      expect(find.text('Seed observation 2'), findsOneWidget);
      expect(find.textContaining(_student['displayName']!), findsNothing);

      // Re-enter after the student's school link disappears. A 404 is not
      // transient; it may not fall back to the former identity or assignment.
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tapInList(tester, 'My homework');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(find.textContaining(cedarStudent), findsNothing);
      expect(find.text('Seed observation 2'), findsNothing);
      expect(adapter.requests.map((r) => r.path), [
        _memberships,
        _proof,
        _memberships,
        cedarProof,
        cedarProof,
        cedarTasks,
        cedarProof,
      ]);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets('large text: only confirmation sends an answer', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 680);
    tester.platformDispatcher.textScaleFactorTestValue = 1.45;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        _memberships => (200, [activeMember]),
        _proof => (200, _student),
        _tasks => (200, [_task(1)]),
        _submission => (200, _answer(1, 'My own plain answer')),
        _ => (404, null),
      },
    );
    await openHomework(tester, adapter);
    await tapInList(tester, 'Seed observation 1');
    await edit(tester, 'My own plain answer');
    expect(adapter.requests.where((r) => r.path == _submission), isEmpty);
    await tapInList(tester, 'Review answer');
    expect(find.text('Confirm submission'), findsOneWidget);
    expect(adapter.requests.where((r) => r.path == _submission), isEmpty);
    await tapInList(tester, 'Submit answer');
    expect(
      adapter.requests.where((r) => r.path == _submission).single.method,
      'PUT',
    );
    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(0);
    await tester.pumpAndSettle();
    final success = find.text('Your answer was submitted.').hitTestable();
    await tester.scrollUntilVisible(success, 100);
    expect(find.text('My own plain answer'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a definite input rejection preserves draft for a new explicit review only',
    (tester) async {
      const original = '  First line.\nSecond line.  ';
      const corrected = 'Corrected answer';
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _memberships => (200, [activeMember]),
          _proof => (200, _student),
          _tasks => (200, [_task(1)]),
          _submission when r.data['answer'] == original.trim() => (400, null),
          _submission => (200, _answer(1, corrected)),
          _ => (404, null),
        },
      );
      await openHomework(tester, adapter);
      await tapInList(tester, 'Seed observation 1');
      await edit(tester, original);
      await tapInList(tester, 'Review answer');
      await tapInList(tester, 'Submit answer');

      final field = find.byType(TextField);
      await tester.scrollUntilVisible(
        field,
        125,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.widget<TextField>(field).controller!.text, original);
      expect(find.text('Submit answer'), findsNothing);
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
      await tester.enterText(field, corrected);
      await tester.pump();
      await tapInList(tester, 'Review answer');
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
      await tapInList(tester, 'Submit answer');
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(2));
      expect(adapter.requests.last.data['expectedRevision'], 0);
      expect(adapter.requests.last.data['answer'], corrected);
    },
  );

  testWidgets(
    '409 reloads existing answer; next explicit edit uses revision and 422 locks it',
    (tester) async {
      var puts = 0;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _memberships => (200, [activeMember]),
          _proof => (200, _student),
          _tasks => (200, [_task(1)]),
          _submission when r.method == 'PUT' => (++puts == 1 ? 409 : 422, null),
          _submission => (200, _answer(7, 'Saved elsewhere')),
          _ => (404, null),
        },
      );
      await openHomework(tester, adapter);
      await tapInList(tester, 'Seed observation 1');
      await edit(tester, 'First attempt');
      await tapInList(tester, 'Review answer');
      await tapInList(tester, 'Submit answer');
      expect(
        find.textContaining('The answer changed elsewhere'),
        findsOneWidget,
      );
      expect(find.text('Saved elsewhere'), findsOneWidget);
      expect(
        adapter.requests
            .where((r) => r.path == _submission)
            .map((r) => r.method),
        ['PUT', 'GET'],
      );
      await edit(tester, 'Second explicit attempt', button: 'Revise answer');
      await tapInList(tester, 'Review answer');
      await tapInList(tester, 'Submit answer');
      expect(adapter.requests.last.data['expectedRevision'], 7);
      expect(
        find.textContaining('submission deadline has passed'),
        findsOneWidget,
      );
      expect(find.text('Revise answer'), findsNothing);
      expect(find.text('Second explicit attempt'), findsNothing);
      expect(puts, 2);
    },
  );

  testWidgets(
    'backgrounding clears draft synchronously and performs no write',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _memberships => (200, [activeMember]),
          _proof => (200, _student),
          _tasks => (200, [_task(1)]),
          _ => (404, null),
        },
      );
      await openHomework(tester, adapter);
      await tapInList(tester, 'Seed observation 1');
      await edit(tester, 'private unsent text');
      final controller = tester
          .widget<TextField>(find.byType(TextField))
          .controller!;
      expect(controller.text, 'private unsent text');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(controller.text, isEmpty);
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('private unsent text'), findsNothing);
      expect(adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
    },
  );

  testWidgets(
    'leaving cancels an in-flight PUT and cannot show late confirmation',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _memberships => (200, [activeMember]),
          _proof => (200, _student),
          _tasks => (200, [_task(1)]),
          _submission => pending.future,
          _ => (404, null),
        },
      );
      await openHomework(tester, adapter);
      await tapInList(tester, 'Seed observation 1');
      await edit(tester, 'draft once');
      await tapInList(tester, 'Review answer');
      final submit = find.text('Submit answer').hitTestable();
      await tester.scrollUntilVisible(submit, 100);
      await tester.tap(submit);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      final request = adapter.requests.last;
      expect(request.method, 'PUT');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(request.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _answer(1, 'draft once')));
      await tester.pumpAndSettle();
      expect(find.text('Your answer was submitted.'), findsNothing);
      expect(find.text('draft once'), findsNothing);
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
    },
  );

  testWidgets('uncertain send closes editing and never replays the answer', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        _memberships => (200, [activeMember]),
        _proof => (200, _student),
        _tasks => (200, [_task(1)]),
        _submission => (500, {'message': 'do not display backend raw error'}),
        _ => (404, null),
      },
    );
    await openHomework(tester, adapter);
    await tapInList(tester, 'Seed observation 1');
    await edit(tester, 'uncertain private answer');
    await tapInList(tester, 'Review answer');
    await tapInList(tester, 'Submit answer');
    expect(
      find.textContaining('The submission could not be confirmed'),
      findsOneWidget,
    );
    expect(find.text('Write answer'), findsNothing);
    expect(find.text('uncertain private answer'), findsNothing);
    expect(find.textContaining('backend raw error'), findsNothing);
    expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
  });

  const recordedCheck = 'Check whether an answer is recorded';
  const submitted = 'A private envelope attempt';
  const partialSaved = 'A partial answer must remain private';
  const peerSaved = 'A separate recorded answer must remain private';

  testWidgets('ranged successful PUT stays unconfirmed and never resends', (
    tester,
  ) async {
    final adapter = _HomeworkEnvelopeAdapter(
      (request) => switch (request.path) {
        _memberships => (200, [activeMember]),
        _proof => (200, _student),
        _tasks => (200, [_task(1)]),
        _submission when request.method == 'PUT' => (
          200,
          _answer(1, submitted),
        ),
        _submission => (200, _answer(2, peerSaved)),
        _ => (404, null),
      },
      isRanged: (request) =>
          request.path == _submission && request.method == 'PUT',
    );
    await openHomework(tester, adapter);
    await tapInList(tester, 'Seed observation 1');
    await edit(tester, submitted);
    await tapInList(tester, 'Review answer');
    await tapInList(tester, 'Submit answer');
    expect(
      find.textContaining('The submission could not be confirmed'),
      findsOneWidget,
    );
    expect(find.text(submitted), findsNothing);
    expect(find.text('Revise answer'), findsNothing);
    expect(
      adapter.requests.where((r) => r.path == _submission).map((r) => r.method),
      ['PUT'],
    );
    await tapInList(tester, recordedCheck);
    expect(
      find.textContaining('This does not confirm which attempt was saved'),
      findsOneWidget,
    );
    expect(find.text(peerSaved), findsNothing);
    expect(find.text('Write answer'), findsNothing);
    expect(find.text('Revise answer'), findsNothing);
    expect(
      adapter.requests.where((r) => r.path == _submission).map((r) => r.method),
      ['PUT', 'GET'],
    );
  });

  for (final status in [206, 200]) {
    testWidgets(
      'partial $status exact GET stays neutral until a manual full read',
      (tester) async {
        var complete = false;
        final adapter = _HomeworkEnvelopeAdapter(
          (request) => switch (request.path) {
            _memberships => (200, [activeMember]),
            _proof => (200, _student),
            _tasks => (200, [_task(1)]),
            _submission when request.method == 'PUT' => (500, null),
            _submission =>
              complete
                  ? (200, _answer(2, peerSaved))
                  : (status, _answer(2, partialSaved)),
            _ => (404, null),
          },
          isRanged: (request) =>
              !complete &&
              status == 200 &&
              request.path == _submission &&
              request.method == 'GET',
        );
        await openHomework(tester, adapter);
        await tapInList(tester, 'Seed observation 1');
        await edit(tester, submitted);
        await tapInList(tester, 'Review answer');
        await tapInList(tester, 'Submit answer');
        await tapInList(tester, recordedCheck);
        expect(
          find.text(
            'A recorded answer could not be verified. Nothing was sent again.',
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('The school has a recorded answer'),
          findsNothing,
        );
        expect(find.text(partialSaved), findsNothing);
        expect(find.text(submitted), findsNothing);
        expect(find.text('Write answer'), findsNothing);
        expect(find.text('Revise answer'), findsNothing);
        final trace = adapter.requests.where((r) => r.path == _submission);
        expect(trace.map((r) => r.method), ['PUT', 'GET']);

        complete = true;
        await tapInList(tester, recordedCheck);
        expect(
          find.textContaining('This does not confirm which attempt was saved'),
          findsOneWidget,
        );
        expect(find.text(peerSaved), findsNothing);
        expect(find.text(partialSaved), findsNothing);
        expect(find.text('Write answer'), findsNothing);
        expect(find.text('Revise answer'), findsNothing);
        expect(trace.map((r) => r.method), ['PUT', 'GET', 'GET']);
        for (final request in trace.skip(1)) {
          expect(request.data, isNull);
          expect(request.queryParameters, isEmpty);
          expect(request.followRedirects, isFalse);
        }
      },
    );
  }

  testWidgets('relock cancels pending manual verification after one PUT', (
    tester,
  ) async {
    final pending = Completer<(int, Object?)>();
    final adapter = DirectoryAdapter(
      (request) => switch (request.path) {
        _memberships => (200, [activeMember]),
        _proof => (200, _student),
        _tasks => (200, [_task(1)]),
        _submission when request.method == 'PUT' => (500, null),
        _submission => pending.future,
        _ => (404, null),
      },
    );
    await openHomework(tester, adapter);
    await tapInList(tester, 'Seed observation 1');
    await edit(tester, submitted);
    await tapInList(tester, 'Review answer');
    await tapInList(tester, 'Submit answer');
    final check = find.text(recordedCheck).hitTestable();
    await tester.scrollUntilVisible(
      check,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(check);
    for (var i = 0; i < 25 && adapter.requests.last.method != 'GET'; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
    final request = adapter.requests.last;
    expect(request.path, _submission);
    expect(request.method, 'GET');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(request.cancelToken?.isCancelled, isTrue);
    pending.complete((200, _answer(2, peerSaved)));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('The school has a recorded answer'),
      findsNothing,
    );
    expect(find.text(submitted), findsNothing);
    expect(find.text(peerSaved), findsNothing);
    expect(
      adapter.requests.where((r) => r.path == _submission).map((r) => r.method),
      ['PUT', 'GET'],
    );
  });

  for (final readable in [true, false]) {
    testWidgets(
      'uncertain homework uses only optional exact read and keeps editing blocked (${readable ? 'recorded' : 'unavailable'})',
      (tester) async {
        const check = 'Check whether an answer is recorded';
        const attempted = 'A private uncertain attempt';
        const existing = 'A distinct private recorded answer';
        final adapter = DirectoryAdapter(
          (r) => switch (r.path) {
            _memberships => (200, [activeMember]),
            _proof => (200, _student),
            _tasks => (200, [_task(1)]),
            _submission when r.method == 'PUT' => (500, null),
            _submission => readable ? (200, _answer(2, existing)) : (404, null),
            _ => (404, null),
          },
        );
        await openHomework(tester, adapter);
        await tapInList(tester, 'Seed observation 1');
        await edit(tester, attempted);
        await tapInList(tester, 'Review answer');
        await tapInList(tester, 'Submit answer');
        expect(
          adapter.requests
              .where((r) => r.path == _submission)
              .map((r) => r.method),
          ['PUT'],
        );
        expect(find.text('Write answer'), findsNothing);
        await tapInList(tester, check);
        expect(
          adapter.requests
              .where((r) => r.path == _submission)
              .map((r) => r.method),
          ['PUT', 'GET'],
        );
        if (readable) {
          expect(
            find.textContaining(
              'This does not confirm which attempt was saved',
            ),
            findsOneWidget,
          );
        } else {
          expect(find.text('Access no longer available'), findsOneWidget);
          expect(
            find.textContaining('The school has a recorded answer'),
            findsNothing,
          );
        }
        expect(find.text(check), findsNothing);
        expect(find.text('Write answer'), findsNothing);
        expect(find.text('Revise answer'), findsNothing);
        expect(find.text('Submit answer'), findsNothing);
        expect(find.text(attempted), findsNothing);
        expect(find.text(existing), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('signing out clears draft before the form leaves view', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        _memberships => (200, [activeMember]),
        _proof => (200, _student),
        _tasks => (200, [_task(1)]),
        _ => (404, null),
      },
    );
    await openHomework(tester, adapter);
    await tapInList(tester, 'Seed observation 1');
    await edit(tester, 'unfinished signout draft');
    final controller = tester
        .widget<TextField>(find.byType(TextField))
        .controller!;
    expect(controller.text, 'unfinished signout draft');
    await tester.tap(find.byTooltip('Sign out'));
    expect(controller.text, isEmpty);
    await tester.pumpAndSettle();
    expect(find.text('unfinished signout draft'), findsNothing);
    expect(find.text('Sign in to your workspace'), findsOneWidget);
    expect(adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
  });

  test(
    'own status verifies exact immutable key and distinguishes null from unavailable',
    () async {
      Object? rows = [_task(1)];
      var code = 200;
      var revokeDuringRead = false;
      var canRead = true;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _proof) return canRead ? (200, _student) : (404, null);
        if (r.path == _tasks && r.queryParameters['limit'] == 1) {
          if (revokeDuringRead) canRead = false;
          return (code, rows);
        }
        return r.path == _tasks ? (200, [_task(1)]) : (404, null);
      });
      dio.httpClientAdapter = adapter;
      await signIn();
      final student = await directory.myStudent(school);
      final selected = (await directory.myStudentHomework(
        school,
        student,
      )).tasks.single;
      Future<bool> check() => directory.recheckOwnHomeworkRecordedStatus(
        school,
        student,
        selected,
        cancel: CancelToken(),
      );
      final before = adapter.requests.length;
      expect(await check(), isFalse);
      final calls = adapter.requests.skip(before).toList();
      expect(calls.map((r) => r.path), [_proof, _tasks, _proof]);
      expect(calls[1].queryParameters, {'limit': 1, 'after': _task(0)['id']});
      expect(calls[1].followRedirects, isFalse);

      rows = [_task(1, revision: 4)];
      expect(await check(), isTrue);
      final invalid = failure(DirectoryFailureKind.invalidResponse);
      final unavailable = failure(DirectoryFailureKind.forbidden);
      rows = [_task(2)];
      await expectLater(check(), unavailable);
      rows = <Object?>[];
      await expectLater(check(), unavailable);
      rows = [_task(1)..remove('submissionRevision')];
      await expectLater(check(), invalid);
      rows = [_task(1)];
      code = 404;
      await expectLater(check(), unavailable);
      code = 206;
      await expectLater(check(), invalid);
      code = 200;
      revokeDuringRead = true;
      await expectLater(check(), unavailable);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(adapter.requests.where((r) => r.path == _submission), isEmpty);
    },
  );

  testWidgets(
    'previously unsubmitted homework checks current status without sending an answer',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 850));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var recorded = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _memberships => (200, [activeMember]),
          _proof => (200, _student),
          _tasks => (
            200,
            [
              _task(
                1,
                revision: recorded && r.queryParameters['limit'] == 1
                    ? 4
                    : null,
              ),
            ],
          ),
          _ => (404, null),
        },
      );
      await openHomework(tester, adapter);
      await tapInList(tester, 'Seed observation 1');
      final status = find.text('Check current submission status');
      expect(status, findsOneWidget);
      expect(
        find.textContaining('No submitted answer was listed'),
        findsOneWidget,
      );
      expect(
        adapter.requests.where((r) => r.queryParameters['limit'] == 1),
        isEmpty,
      );

      await tapInList(tester, 'Check current submission status');
      expect(
        find.text('No submitted answer was recorded at the last check.'),
        findsOneWidget,
      );
      expect(find.text('Write answer'), findsOneWidget);
      recorded = true;
      await tapInList(tester, 'Check current submission status');
      expect(
        find.textContaining('A submitted answer is recorded.'),
        findsOneWidget,
      );
      expect(find.text('Write answer'), findsNothing);
      expect(find.text('Revise answer'), findsNothing);
      expect(find.text('Your submitted answer'), findsNothing);
      expect(find.text('Released feedback'), findsNothing);
      expect(status, findsNothing);
      expect(
        adapter.requests
            .where((r) => r.queryParameters['limit'] == 1)
            .map((r) => r.path),
        [_tasks, _tasks],
      );
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(adapter.requests.where((r) => r.path == _submission), isEmpty);
    },
  );

  testWidgets(
    'opening previously submitted work reads the current saved answer',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _memberships => (200, [activeMember]),
          _proof => (200, _student),
          _tasks => (200, [_task(1, revision: 5)]),
          _submission => (200, _answer(6, 'Currently recorded')),
          _ => (404, null),
        },
      );
      await openHomework(tester, adapter);
      expect(find.textContaining('Submitted'), findsOneWidget);
      await tapInList(tester, 'Seed observation 1');
      expect(find.text('Your submitted answer'), findsOneWidget);
      expect(find.text('Currently recorded'), findsOneWidget);
      expect(find.text('Check current submission status'), findsNothing);
      expect(adapter.requests.last.method, 'GET');
      expect(find.text('Write answer'), findsNothing);
      expect(find.text('Revise answer'), findsOneWidget);
    },
  );
}
