import 'dart:async';
import 'dart:convert';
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
    show AppLifecycleState, Scrollable, SizedBox, TextField;

import 'my_children_test.dart' show activeMember, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const _memberships = '/api/v1/me/schools';
const _student = '/api/v1/schools/$schoolId/my-student';
const _tasks = '/api/v1/schools/$schoolId/my-student-homework';
const _id = '255a1079-aa9d-4b29-b69b-000000000001';
const _otherId = '255a1079-aa9d-4b29-b69b-000000000002';
const _submit = '$_tasks/$_id/submission';
const _feedback = '$_tasks/$_id/feedback';
const _comment =
    'Your explanation is clear. <b>Improve citations.</b> https://example.test/not-a-link';
const _grade = {
  'submissionRevision': 3,
  'score': 8,
  'maxScore': 10,
  'comment': _comment,
  'published': true,
  'revision': 4,
  'gradedAt': '2028-02-28T09:30:00+05:30',
};
const _task = {
  'id': _id,
  'classLabel': 'Primary science',
  'section': 'A',
  'subjectLabel': 'Science',
  'title': 'Graph interpretation',
  'instructions': 'Describe your findings.',
  'dueOn': '2028-02-29',
  'submissionRevision': 3,
};

Map<String, Object?> _answer(int revision) => {
  'answer': 'My saved answer $revision',
  'revision': revision,
  'submittedAt': '2028-02-28T09:30:00+05:30',
};

class _PrivateFeedbackAdapter extends DirectoryAdapter {
  _PrivateFeedbackAdapter(super.reply);
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? data,
      Future<void>? cancel) async {
    final result = await super.fetch(options, data, cancel);
    if (options.path == _submit || options.path == _feedback) {
      result.headers['cache-control'] = ['no-cache, no-store, max-age=0, must-revalidate'];
    }
    return result;
  }
}

class _HeldStudentFeedbackAdapter extends _PrivateFeedbackAdapter {
  _HeldStudentFeedbackAdapter(super.reply, this.held);
  final Stream<Uint8List> held;
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? data,
      Future<void>? cancel) async {
    if (options.path == _feedback) {
      requests.add(options);
      return ResponseBody(held, 200, headers: {
        Headers.contentTypeHeader: ['application/json'], 'cache-control': ['no-store'],
      });
    }
    return super.fetch(options, data, cancel);
  }
}

class _FeedbackEnvelopeAdapter extends _PrivateFeedbackAdapter {
  _FeedbackEnvelopeAdapter(super.reply, {required this.ranged});

  final bool Function() ranged;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    final result = await super.fetch(options, data, cancel);
    if (options.path == _feedback && ranged()) {
      result.headers['Content-Range'] = ['bytes 0-49/99'];
    }
    return result;
  }
}

void main() {
  late WorkspaceSession session;
  late FakeAuth auth;
  late DateTime clock;
  late SchoolDirectory directory;
  late Dio dio;
  final school = SchoolMembership.fromJson(activeMember);
  final another = SchoolMembership.fromJson(otherMember);

  setUp(() {
    auth = FakeAuth();
    clock = now;
    session = WorkspaceSession(auth, MemoryVault(), now: () => clock);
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

  Future<void> openHomeworkList(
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

  Future<void> openTask(WidgetTester tester, DirectoryAdapter adapter) async {
    await openHomeworkList(tester, adapter);
    await tapInList(tester, 'Graph interpretation');
  }

  (int, Object?) standard(RequestOptions r) => switch (r.path) {
    _memberships => (200, [activeMember]),
    _student => (200, {'displayName': 'Verified learner'}),
    _tasks => (
      200,
      [
        _task,
        {..._task, 'id': _otherId, 'title': 'Another own assignment'},
      ],
    ),
    _submit => (200, _answer(3)),
    _feedback => (200, _grade),
    _ => (404, null),
  };

  test(
    'reads only released feedback for a verified own answer; 404 is absent',
    () async {
      var gone = false;
      final adapter = _PrivateFeedbackAdapter(
        (r) => r.path == _feedback && gone ? (404, null) : standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final proof = await directory.myStudent(school);
      final task = (await directory.myStudentHomework(
        school,
        proof,
      )).tasks.first;
      final saved = await directory.myHomeworkAnswer(school, proof, task);
      final grade = (await directory.myHomeworkFeedback(
        school,
        proof,
        task,
        saved,
      ))!;
      expect(grade.score, 8);
      expect(grade.maxScore, 10);
      expect(grade.comment, _comment);
      expect(grade.gradedAt, DateTime.utc(2028, 2, 28, 4));
      gone = true;
      expect(
        await directory.myHomeworkFeedback(school, proof, task, saved),
        isNull,
      );
      final request = adapter.requests.last;
      expect(request.path, _feedback);
      expect(request.method, 'GET');
      expect(request.data, isNull);
      expect(request.queryParameters, isEmpty);
      expect(request.headers['Authorization'], 'Bearer access-initial');
      expect(request.headers['Cache-Control'], 'no-store');
      expect(request.followRedirects, isFalse);
    },
  );

  test(
    'rejects wrong school, answer/task, directory and old lifecycle epoch before GET',
    () async {
      final adapter = _PrivateFeedbackAdapter(standard);
      dio.httpClientAdapter = adapter;
      await signIn();
      final proof = await directory.myStudent(school);
      final page = await directory.myStudentHomework(school, proof);
      final task = page.tasks.first;
      final saved = await directory.myHomeworkAnswer(school, proof, task);
      final deny = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.myHomeworkFeedback(another, proof, task, saved),
        deny,
      );
      await expectLater(
        directory.myHomeworkFeedback(school, proof, page.tasks.last, saved),
        deny,
      );
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).myHomeworkFeedback(school, proof, task, saved),
        deny,
      );
      session.suspendProtectedReads();
      await expectLater(
        directory.myHomeworkFeedback(school, proof, task, saved),
        deny,
      );
      expect(adapter.requests.map((r) => r.path), [_student, _tasks, _submit]);
    },
  );

  test(
    'rejects drafts, stale grades, malformed scores and unsafe shapes',
    () async {
      dio.httpClientAdapter = _PrivateFeedbackAdapter(standard);
      await signIn();
      final proof = await directory.myStudent(school);
      final task = (await directory.myStudentHomework(
        school,
        proof,
      )).tasks.first;
      final saved = await directory.myHomeworkAnswer(school, proof, task);
      for (final body in [
        {..._grade, 'published': false},
        {..._grade, 'submissionRevision': 2},
        {..._grade, 'submissionRevision': 4},
        {..._grade, 'maxScore': 1001},
        {..._grade, 'score': 11},
        {..._grade, 'comment': 'a' * 2001},
        {..._grade, 'revision': 0},
        {..._grade, 'gradedAt': '2028-02-30T09:00:00Z'},
      ]) {
        dio.httpClientAdapter = _PrivateFeedbackAdapter((_) => (200, body));
        await expectLater(
          directory.myHomeworkFeedback(school, proof, task, saved),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
    },
  );

  for (final loss in ['raw suspension', 'same raw bearer reuse', 'observed expiry']) {
    test('held private feedback body detaches on $loss without final read or replay', () async {
      final listening = Completer<void>(), detached = Completer<void>();
      final body = StreamController<Uint8List>(onListen: () {
        listening.complete();
      }, onCancel: () { if (!detached.isCompleted) detached.complete(); });
      final adapter = _HeldStudentFeedbackAdapter(standard, body.stream);
      dio.httpClientAdapter = adapter;
      await signIn();
      final student = await directory.myStudent(school);
      final task = (await directory.myStudentHomework(school, student)).tasks.first;
      final shown = await directory.myHomeworkAnswer(school, student, task);
      var retired = false;
      final owner = directory.prepareStudentHomeworkFeedbackRead(school, student, task, shown,
        onRetired: () { retired = true; });
      final before = adapter.requests.length;
      await directory.startStudentHomeworkFeedbackRead(school, owner);
      final answer = await directory.readStudentFeedbackOwnerAnswer(school, owner);
      final pending = directory.readStudentFeedbackOwnerGrade(school, owner, answer);
      final refused = expectLater(pending, throwsA(isA<DirectoryFailure>()));
      await listening.future;
      final during = adapter.requests.length;
      // A held feedback step cannot be bypassed by a concurrent final
      // answer read or replayed by a second grade read.
      await expectLater(directory.readStudentFeedbackOwnerAnswer(school, owner),
        failure(DirectoryFailureKind.forbidden));
      await expectLater(directory.readStudentFeedbackOwnerGrade(school, owner, answer),
        failure(DirectoryFailureKind.forbidden));
      expect(adapter.requests, hasLength(during));
      final raw = jsonEncode(_grade);
      body.add(Uint8List.fromList(utf8.encode(raw.substring(0, 20))));
      await Future<void>.delayed(Duration.zero);
      if (loss == 'raw suspension') {
        final epoch = session.suspendProtectedReads();
        await session.resumeProtectedReads(epoch, revalidate: false);
      } else if (loss == 'same raw bearer reuse') {
        auth.onRefresh = (_) => issued('intermediate');
        final intermediate = await session.access(rejected: await session.access());
        auth.onRefresh = (_) => issued('access-initial');
        await session.access(rejected: intermediate);
      } else {
        clock = now.add(const Duration(minutes: 6));
        expect(owner.current, isFalse);
        clock = now;
      }
      await refused;
      await detached.future;
      expect(retired, isTrue);
      expect(owner.current, isFalse);
      body.add(Uint8List.fromList(utf8.encode(raw.substring(20))));
      await body.close();
      await expectLater(directory.readStudentFeedbackOwnerAnswer(school, owner),
        failure(DirectoryFailureKind.forbidden));
      expect(adapter.requests.skip(before).map((request) => request.path), [_submit, _feedback]);
    });
  }

  test('first exact answer step refuses concurrent reads and advances only after completion', () async {
    var hold = false;
    final started = Completer<void>();
    final pending = Completer<(int, Object?)>();
    final adapter = _PrivateFeedbackAdapter((r) {
      if (hold && r.path == _submit) {
        started.complete();
        return pending.future;
      }
      return standard(r);
    });
    dio.httpClientAdapter = adapter;
    await signIn();
    final student = await directory.myStudent(school);
    final task = (await directory.myStudentHomework(school, student)).tasks.first;
    final shown = await directory.myHomeworkAnswer(school, student, task);
    final owner = directory.prepareStudentHomeworkFeedbackRead(school, student, task, shown,
      onRetired: () {});
    await directory.startStudentHomeworkFeedbackRead(school, owner);
    hold = true;
    final before = adapter.requests.length;
    final first = directory.readStudentFeedbackOwnerAnswer(school, owner);
    await started.future;
    await expectLater(directory.readStudentFeedbackOwnerAnswer(school, owner),
      failure(DirectoryFailureKind.forbidden));
    await expectLater(directory.readStudentFeedbackOwnerGrade(school, owner, shown),
      failure(DirectoryFailureKind.forbidden));
    expect(adapter.requests, hasLength(before + 1));
    hold = false;
    pending.complete((200, _answer(3)));
    final answer = await first;
    expect((await directory.readStudentFeedbackOwnerGrade(school, owner, answer))?.score, 8);
    await directory.readStudentFeedbackOwnerAnswer(school, owner);
    await expectLater(directory.readStudentFeedbackOwnerAnswer(school, owner),
      failure(DirectoryFailureKind.forbidden));
    expect(adapter.requests.skip(before).map((r) => r.path), [_submit, _feedback, _submit]);
    owner.forget();
  });

  test('feedback review never refreshes or retries a rejected exact bearer', () async {
    var reject = false;
    final adapter = _PrivateFeedbackAdapter((r) =>
      reject && r.path == _submit ? (401, null) : standard(r));
    dio.httpClientAdapter = adapter;
    await signIn();
    final student = await directory.myStudent(school);
    final task = (await directory.myStudentHomework(school, student)).tasks.first;
    final shown = await directory.myHomeworkAnswer(school, student, task);
    final owner = directory.prepareStudentHomeworkFeedbackRead(school, student, task, shown,
      onRetired: () {});
    await directory.startStudentHomeworkFeedbackRead(school, owner);
    reject = true;
    final before = adapter.requests.length;
    await expectLater(directory.readStudentFeedbackOwnerAnswer(school, owner),
      failure(DirectoryFailureKind.signInRequired));
    expect(adapter.requests.skip(before).map((r) => r.path), [_submit]);
    expect(auth.refreshes, isEmpty);
    await expectLater(directory.readStudentFeedbackOwnerAnswer(school, owner),
      failure(DirectoryFailureKind.forbidden));
    expect(adapter.requests.skip(before).map((r) => r.path), [_submit]);
    owner.forget();
  });

  void rebuildFeedback(WidgetTester tester) {
    final panel = find.byWidgetPredicate((widget) => widget.runtimeType.toString() == '_StudentFeedbackPanel');
    expect(panel, findsOneWidget);
    tester.element(panel).markNeedsBuild();
  }

  for (final absent in [false, true]) {
    testWidgets('rendered feedback evidence expiry retires permanently: absent=$absent', (tester) async {
      final adapter = _PrivateFeedbackAdapter((r) =>
        absent && r.path == _feedback ? (404, null) : standard(r));
      await openTask(tester, adapter);
      await tapInList(tester, 'Check feedback');
      final evidence = absent ? 'No released feedback is available for this submission.' : _comment;
      expect(find.text(evidence), findsOneWidget);
      final before = adapter.requests.length;
      clock = now.add(const Duration(minutes: 6));
      rebuildFeedback(tester);
      await tester.pump();
      expect(find.text(evidence), findsNothing);
      expect(find.text('Score: 8 out of 10'), findsNothing);
      clock = now;
      rebuildFeedback(tester);
      await tester.pump();
      expect(find.text(evidence), findsNothing);
      expect(adapter.requests, hasLength(before));
      await tapInList(tester, 'Refresh feedback');
      expect(find.text(evidence), findsOneWidget);
      expect(adapter.requests.skip(before).map((r) => r.path), [_submit, _feedback, _submit]);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }

  for (final absent in [false, true]) {
    testWidgets('mounted result retires on raw bearer reuse without forced rebuild: absent=$absent',
        (tester) async {
      final adapter = _PrivateFeedbackAdapter((r) =>
        absent && r.path == _feedback ? (404, null) : standard(r));
      await openTask(tester, adapter);
      await tapInList(tester, 'Check feedback');
      final evidence = absent ? 'No released feedback is available for this submission.' : _comment;
      expect(find.text(evidence), findsOneWidget);
      final before = adapter.requests.length;
      auth.onRefresh = (_) => issued('intermediate');
      final intermediate = await session.access(rejected: await session.access());
      auth.onRefresh = (_) => issued('access-initial');
      await session.access(rejected: intermediate);
      // No markNeedsBuild and no advance of the 250ms fallback timer.
      await tester.pump();
      expect(find.text(evidence), findsNothing);
      expect(find.text('Score: 8 out of 10'), findsNothing);
      expect(find.text('Feedback could not be verified. Try again.'), findsOneWidget);
      expect(adapter.requests, hasLength(before));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('held feedback expiry rebuild cancels body before rollback or late suffix',
      (tester) async {
    final listening = Completer<void>(), detached = Completer<void>();
    // A cancelled single-subscription controller need not deliver a later
    // done event in this fake-async fixture. A broadcast source still proves
    // actual subscription and cancellation, and can close with no listeners.
    final body = StreamController<Uint8List>.broadcast(onListen: () {
      listening.complete();
    }, onCancel: () { if (!detached.isCompleted) detached.complete(); });
    var delivered = 0;
    final adapter = _HeldStudentFeedbackAdapter(standard, body.stream.map((chunk) {
      delivered++;
      return chunk;
    }));
    await openTask(tester, adapter);
    final before = adapter.requests.length;
    final button = find.text('Check feedback').hitTestable();
    await tester.scrollUntilVisible(button, 100, scrollable: find.byType(Scrollable).first);
    await tester.tap(button);
    for (var i = 0; i < 40 && !listening.isCompleted; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(listening.isCompleted, isTrue);
    expect(body.hasListener, isTrue);
    final raw = jsonEncode(_grade);
    body.add(Uint8List.fromList(utf8.encode(raw.substring(0, 20))));
    await tester.pump();
    expect(delivered, 1);
    clock = now.add(const Duration(minutes: 6));
    rebuildFeedback(tester);
    await tester.pump();
    expect(find.text(_comment), findsNothing);
    for (var i = 0; i < 30 && !detached.isCompleted; i++) {
      await tester.pump();
    }
    expect(detached.isCompleted, isTrue);
    expect(body.hasListener, isFalse);
    clock = now;
    // A late source event after true detachment cannot revive the owner.
    body.add(Uint8List.fromList(utf8.encode(raw.substring(20))));
    final closed = Completer<void>();
    unawaited(body.close().then<void>((_) => closed.complete()));
    for (var i = 0; i < 30 && !closed.isCompleted; i++) {
      await tester.pump();
    }
    expect(closed.isCompleted, isTrue);
    await tester.pumpAndSettle();
    expect(delivered, 1);
    expect(find.text(_comment), findsNothing);
    expect(find.text('Score: 8 out of 10'), findsNothing);
    expect(adapter.requests.skip(before).map((r) => r.path), [_submit, _feedback]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
    'plain score and comment fit enlarged text, then refresh handles revocation',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 690);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      var blocked = false;
      final adapter = _PrivateFeedbackAdapter(
        (r) => r.path == _feedback && blocked ? (403, null) : standard(r),
      );
      await openTask(tester, adapter);
      expect(adapter.requests.where((r) => r.path == _feedback), isEmpty);
      await tapInList(tester, 'Check feedback');
      final grade = find.text('Score: 8 out of 10').hitTestable();
      await tester.scrollUntilVisible(grade, 100);
      expect(find.text(_comment), findsOneWidget);
      expect(find.text(_id), findsNothing);
      expect(
        adapter.requests.skip(adapter.requests.length - 3).map((r) => r.path),
        [_submit, _feedback, _submit],
      );
      blocked = true;
      await tapInList(tester, 'Refresh feedback', -100);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text(_comment), findsNothing);
      expect(find.text('My saved answer 3'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'only whole exact released feedback can replace what the learner saw',
    (tester) async {
      const unverifiedComment = 'Incomplete or mismatched synthetic feedback';
      const verifiedComment = 'Newly verified synthetic feedback';
      var code = 200;
      var ranged = false;
      var response = _grade;
      var revokeOnFeedback = false;
      var revoked = false;
      final adapter = _FeedbackEnvelopeAdapter((r) {
        if (r.path == _feedback) {
          revoked = revokeOnFeedback;
          return (code, response);
        }
        if (r.path == _submit && revoked) return (403, null);
        return standard(r);
      }, ranged: () => ranged);
      await openTask(tester, adapter);
      expect(adapter.requests.where((r) => r.path == _feedback), isEmpty);
      await tapInList(tester, 'Check feedback');
      expect(find.text('Score: 8 out of 10'), findsOneWidget);

      for (final (status, hasRange, revision) in [
        (206, false, 3),
        (200, true, 3),
        (200, false, 4),
      ]) {
        code = status;
        ranged = hasRange;
        response = {
          ..._grade,
          'comment': unverifiedComment,
          'score': 9,
          'submissionRevision': revision,
          'revision': 5,
        };
        final before = adapter.requests.length;
        await tapInList(tester, 'Refresh feedback');
        expect(
          find.text('Feedback could not be verified. Try again.'),
          findsOneWidget,
        );
        expect(
          find.text('No released feedback is available for this submission.'),
          findsNothing,
        );
        expect(find.text('My saved answer 3'), findsOneWidget);
        expect(find.text('Score: 8 out of 10'), findsNothing);
        expect(find.text('Score: 9 out of 10'), findsNothing);
        expect(find.text(_comment), findsNothing);
        expect(find.text(unverifiedComment), findsNothing);
        expect(adapter.requests.skip(before).map((r) => (r.method, r.path)), [
          ('GET', _submit),
          ('GET', _feedback),
        ]);
      }

      response = {
        ..._grade,
        'comment': verifiedComment,
        'score': 7,
        'revision': 5,
      };
      final retry = adapter.requests.length;
      await tapInList(tester, 'Refresh feedback');
      expect(find.text('Score: 7 out of 10'), findsOneWidget);
      expect(find.text(verifiedComment), findsOneWidget);
      expect(adapter.requests.skip(retry).map((r) => (r.method, r.path)), [
        ('GET', _submit),
        ('GET', _feedback),
        ('GET', _submit),
      ]);

      revokeOnFeedback = true;
      final access = adapter.requests.length;
      await tapInList(tester, 'Refresh feedback');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('My saved answer 3'), findsNothing);
      expect(find.text('Score: 7 out of 10'), findsNothing);
      expect(find.text(verifiedComment), findsNothing);
      expect(adapter.requests.skip(access).map((r) => (r.method, r.path)), [
        ('GET', _submit),
        ('GET', _feedback),
        ('GET', _submit),
      ]);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('empty feedback clears an earlier grade and is not an error', (
    tester,
  ) async {
    var withdrawn = false;
    final adapter = _PrivateFeedbackAdapter(
      (r) => r.path == _feedback && withdrawn ? (404, null) : standard(r),
    );
    await openTask(tester, adapter);
    await tapInList(tester, 'Check feedback');
    expect(find.text('Score: 8 out of 10'), findsOneWidget);
    withdrawn = true;
    await tapInList(tester, 'Refresh feedback');
    expect(
      find.text('No released feedback is available for this submission.'),
      findsOneWidget,
    );
    expect(find.text('Score: 8 out of 10'), findsNothing);
    expect(find.text('My saved answer 3'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
    'released feedback is discarded when the same owned answer changes during read',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      var ownRevision = 3;
      final adapter = _PrivateFeedbackAdapter(
        (request) => switch (request.path) {
          _submit => (200, _answer(ownRevision)),
          _feedback => pending.future,
          _ => standard(request),
        },
      );
      await openTask(tester, adapter);
      final start = adapter.requests.length;
      final button = find.text('Check feedback').hitTestable();
      await tester.scrollUntilVisible(button, 100);
      await tester.tap(button);
      for (var i = 0; i < 25 && adapter.requests.last.path != _feedback; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(adapter.requests.last.path, _feedback);
      expect(find.text(_comment), findsNothing);
      ownRevision = 4;
      pending.complete((200, _grade));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('The submitted answer changed elsewhere'),
        findsOneWidget,
      );
      expect(find.text('My saved answer 4'), findsOneWidget);
      expect(find.text('My saved answer 3'), findsNothing);
      expect(find.text('Score: 8 out of 10'), findsNothing);
      expect(find.text(_comment), findsNothing);
      expect(adapter.requests.skip(start).map((r) => (r.method, r.path)), [
        ('GET', _submit),
        ('GET', _feedback),
        ('GET', _submit),
      ]);
    },
  );

  for (final status in [206, 200]) {
    testWidgets(
      'final same answer proof must have complete matching stamp $status',
      (tester) async {
        var checkCount = 0;
        var feedbackAnswered = false;
        var repair = false;
        final adapter = _PrivateFeedbackAdapter((request) {
          if (request.path == _feedback) {
            feedbackAnswered = true;
            return (200, _grade);
          }
          if (request.path == _submit) {
            checkCount++;
            if (!repair && feedbackAnswered) {
              return status == 206
                  ? (206, _answer(3))
                  : (
                      200,
                      {..._answer(3), 'answer': 'Inconsistent synthetic stamp'},
                    );
            }
            return (200, _answer(3));
          }
          return standard(request);
        });
        await openTask(tester, adapter);
        final start = adapter.requests.length;
        await tapInList(tester, 'Check feedback');
        expect(
          find.text('Feedback could not be verified. Try again.'),
          findsOneWidget,
        );
        expect(find.text(_comment), findsNothing);
        expect(find.text('Score: 8 out of 10'), findsNothing);
        expect(find.text('Inconsistent synthetic stamp'), findsNothing);
        expect(find.text('My saved answer 3'), findsOneWidget);
        repair = true;
        await tapInList(tester, 'Refresh feedback');
        expect(find.text('Score: 8 out of 10'), findsOneWidget);
        expect(find.text(_comment), findsOneWidget);
        expect(checkCount, 5);
        expect(adapter.requests.skip(start).map((r) => (r.method, r.path)), [
          ('GET', _submit),
          ('GET', _feedback),
          ('GET', _submit),
          ('GET', _submit),
          ('GET', _feedback),
          ('GET', _submit),
        ]);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  }

  testWidgets(
    'relock cancels final positive answer proof before any grade appears',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      var feedbackRead = false;
      final adapter = _PrivateFeedbackAdapter((request) {
        if (request.path == _feedback) {
          feedbackRead = true;
          return (200, _grade);
        }
        if (request.path == _submit && feedbackRead) return pending.future;
        return standard(request);
      });
      await openTask(tester, adapter);
      final start = adapter.requests.length;
      final button = find.text('Check feedback').hitTestable();
      await tester.scrollUntilVisible(button, 100);
      await tester.tap(button);
      for (var i = 0; i < 25 && adapter.requests.length < start + 3; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(adapter.requests.skip(start).map((r) => (r.method, r.path)), [
        ('GET', _submit),
        ('GET', _feedback),
        ('GET', _submit),
      ]);
      final finalRead = adapter.requests.last;
      expect(find.text(_comment), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(finalRead.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _answer(3)));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(_comment), findsNothing);
      expect(find.text('Score: 8 out of 10'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'feedback 404 rechecks exact answer and surfaces a concurrent revision instead',
    (tester) async {
      var changed = false;
      final adapter = _PrivateFeedbackAdapter((r) {
        if (r.path == _submit) return (200, _answer(changed ? 4 : 3));
        if (r.path == _feedback) {
          changed = true;
          return (404, null);
        }
        return standard(r);
      });
      await openTask(tester, adapter);
      final before = adapter.requests.length;
      await tapInList(tester, 'Check feedback');
      expect(
        find.textContaining('The submitted answer changed elsewhere'),
        findsOneWidget,
      );
      expect(find.text('My saved answer 4'), findsOneWidget);
      expect(find.text('My saved answer 3'), findsNothing);
      expect(
        find.text('No released feedback is available for this submission.'),
        findsNothing,
      );
      expect(adapter.requests.skip(before).map((r) => (r.method, r.path)), [
        ('GET', _submit),
        ('GET', _feedback),
        ('GET', _submit),
      ]);
    },
  );

  testWidgets(
    'feedback 404 with revoked exact answer clears old private content',
    (tester) async {
      var blocked = false;
      final adapter = _PrivateFeedbackAdapter((r) {
        if (r.path == _submit && blocked) return (404, null);
        if (r.path == _feedback) {
          blocked = true;
          return (404, null);
        }
        return standard(r);
      });
      await openTask(tester, adapter);
      await tapInList(tester, 'Check feedback');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('My saved answer 3'), findsNothing);
      expect(
        find.text('No released feedback is available for this submission.'),
        findsNothing,
      );
    },
  );

  testWidgets(
    'if answer changed elsewhere old feedback is cleared and no grade is read',
    (tester) async {
      var latest = 3;
      final adapter = _PrivateFeedbackAdapter(
        (r) => r.path == _submit ? (200, _answer(latest)) : standard(r),
      );
      await openTask(tester, adapter);
      await tapInList(tester, 'Check feedback');
      expect(find.text('Score: 8 out of 10'), findsOneWidget);
      latest = 4;
      await tapInList(tester, 'Refresh feedback');
      expect(
        find.textContaining('The submitted answer changed elsewhere'),
        findsOneWidget,
      );
      expect(find.text('My saved answer 4'), findsOneWidget);
      expect(find.text('Score: 8 out of 10'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _feedback), hasLength(1));
    },
  );

  testWidgets('a regressed server answer cannot verify existing feedback', (
    tester,
  ) async {
    var returned = 4;
    final adapter = _PrivateFeedbackAdapter((r) {
      if (r.path == _submit) return (200, _answer(returned));
      if (r.path == _feedback) {
        return (200, {..._grade, 'submissionRevision': 4});
      }
      return standard(r);
    });
    await openTask(tester, adapter);
    await tapInList(tester, 'Check feedback');
    expect(find.text('Score: 8 out of 10'), findsOneWidget);
    returned = 3;
    await tapInList(tester, 'Refresh feedback');
    expect(
      find.text('Feedback could not be verified. Try again.'),
      findsOneWidget,
    );
    expect(find.text('My saved answer 4'), findsOneWidget);
    expect(find.text('Score: 8 out of 10'), findsNothing);
    expect(adapter.requests.where((r) => r.path == _feedback), hasLength(1));
  });

  testWidgets('a local revision drops old displayed feedback immediately', (
    tester,
  ) async {
    var latest = 3;
    final adapter = _PrivateFeedbackAdapter((r) {
      if (r.path == _submit && r.method == 'PUT') {
        latest++;
        return (200, _answer(latest));
      }
      if (r.path == _submit) return (200, _answer(latest));
      return standard(r);
    });
    await openTask(tester, adapter);
    await tapInList(tester, 'Check feedback');
    expect(find.text('Score: 8 out of 10'), findsOneWidget);
    await tapInList(tester, 'Revise answer');
    expect(find.text('Score: 8 out of 10'), findsNothing);
    final field = find.byType(TextField).hitTestable();
    await tester.scrollUntilVisible(
      field,
      -100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(field, 'My saved answer 4');
    await tester.pumpAndSettle();
    await tapInList(tester, 'Review answer');
    await tapInList(tester, 'Submit answer');
    expect(find.text('My saved answer 4'), findsOneWidget);
    expect(find.text('Score: 8 out of 10'), findsNothing);
    expect(adapter.requests.where((r) => r.path == _feedback), hasLength(1));
  });

  testWidgets(
    'backgrounding cancels feedback and a late result never appears',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = _PrivateFeedbackAdapter(
        (r) => r.path == _feedback ? pending.future : standard(r),
      );
      await openTask(tester, adapter);
      final button = find.text('Check feedback').hitTestable();
      await tester.scrollUntilVisible(button, 100);
      await tester.tap(button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      final old = adapter.requests.last;
      expect(old.path, _feedback);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _grade));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(_comment), findsNothing);
      expect(find.text('Score: 8 out of 10'), findsNothing);
    },
  );

  String firstPageId(int number) =>
      '155a1079-aa9d-4b29-b69b-${number.toString().padLeft(12, '0')}';
  final firstPageCursor = firstPageId(SchoolDirectory.pageSize);
  final firstPage = List.generate(
    SchoolDirectory.pageSize,
    (index) => {
      ..._task,
      'id': firstPageId(index + 1),
      'title': 'Earlier assignment ${index + 1}',
      'submissionRevision': null,
    },
  );

  (int, Object?) pagedHomework(RequestOptions r) {
    if (r.path != _tasks) return standard(r);
    final after = r.queryParameters['after'];
    if (after == null) return (200, firstPage);
    expect(after, firstPageCursor);
    return (200, [_task]);
  }

  Future<void> openLaterFeedback(
    WidgetTester tester,
    DirectoryAdapter adapter,
  ) async {
    await openHomeworkList(tester, adapter);
    expect(find.text('Earlier assignment 1'), findsOneWidget);
    expect(
      adapter.requests.where((r) => r.path == _tasks).single.queryParameters,
      {'limit': SchoolDirectory.pageSize},
    );

    // The first page lazily builds 50 assignment cards before its footer.
    // Find the footer in the sliver with bounded real drags, then tap it only
    // after it has been brought into the viewport and is hit-testable.
    final list = find.byType(Scrollable);
    expect(list, findsOneWidget);
    final next = find.text('Next page');
    await tester.scrollUntilVisible(next, 320, scrollable: list);
    await tester.pumpAndSettle();
    final visibleNext = next.hitTestable();
    expect(visibleNext, findsOneWidget);
    await tester.tap(visibleNext);
    await tester.pumpAndSettle();
    expect(adapter.requests.last.queryParameters['after'], firstPageCursor);
    expect(adapter.requests.where((r) => r.path == _submit), isEmpty);
    expect(adapter.requests.where((r) => r.path == _feedback), isEmpty);
    await tapInList(tester, 'Graph interpretation');
    expect(adapter.requests.where((r) => r.path == _feedback), isEmpty);
    await tapInList(tester, 'Check feedback');
    expect(find.text(_comment), findsOneWidget);
  }

  for (final systemBack in [false, true]) {
    testWidgets(
      'returning from read feedback restores the fresh later page (system: $systemBack)',
      (tester) async {
        final pending = Completer<(int, Object?)>();
        var returning = false;
        final adapter = _PrivateFeedbackAdapter((r) {
          if (returning && r.path == _tasks) return pending.future;
          return pagedHomework(r);
        });
        await openLaterFeedback(tester, adapter);
        final before = adapter.requests.length;
        returning = true;
        if (systemBack) {
          await tester.binding.handlePopRoute();
        } else {
          final back = find.text('Return to my homework').hitTestable();
          await tester.scrollUntilVisible(back, 100);
          await tester.tap(back);
        }
        await tester.pump();
        expect(find.text(_comment), findsNothing);
        expect(find.text('Score: 8 out of 10'), findsNothing);
        pending.complete((200, [_task]));
        await tester.pumpAndSettle();
        expect(find.text('Graph interpretation'), findsOneWidget);
        expect(find.text('Page 2'), findsOneWidget);
        expect(find.text('Earlier assignment 1'), findsNothing);
        final requests = adapter.requests.skip(before).toList();
        expect(requests.map((r) => r.path), [_student, _tasks]);
        expect(requests.last.queryParameters, {
          'limit': SchoolDirectory.pageSize,
          'after': firstPageCursor,
        });
        expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      },
    );
  }

  testWidgets('revoked own link denies later-page return before a list read', (
    tester,
  ) async {
    var revoked = false;
    final adapter = _PrivateFeedbackAdapter((r) {
      if (revoked && r.path == _student) return (403, null);
      return pagedHomework(r);
    });
    await openLaterFeedback(tester, adapter);
    final before = adapter.requests.length;
    revoked = true;
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.text(_comment), findsNothing);
    expect(find.text('Graph interpretation'), findsNothing);
    expect(adapter.requests.skip(before).map((r) => r.path), [_student]);
  });

  testWidgets('stale return epoch cannot request even a first homework page', (
    tester,
  ) async {
    final adapter = _PrivateFeedbackAdapter(pagedHomework);
    await openLaterFeedback(tester, adapter);
    final before = adapter.requests.length;
    session.suspendProtectedReads();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Homework page could not be verified'), findsOneWidget);
    expect(find.text(_comment), findsNothing);
    expect(find.text('Graph interpretation'), findsNothing);
    expect(adapter.requests.length, before);
  });
}
