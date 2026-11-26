import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, FilledButton, Scrollable;

import 'my_children_test.dart'
    show activeMember, child, childrenPath, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/my-learning';
const _cap = '$_root/capabilities';
const _student = '/api/v1/schools/$schoolId/my-student';
const _courseId = 'ee6aca59-dac3-4b33-b283-af7a06813c26';
const _subjectId = 'f0575f35-219a-4fbf-8bef-bfea3a910eca';
const _courses = '$_root/courses';
const _coursePath = '$_courses/$_courseId';
const _quizzes = '$_coursePath/quizzes';
String _quizId(int i) =>
    '46ce8381-9340-4978-ac83-${i.toString().padLeft(12, '0')}';
String _questionId(int i) =>
    '1be47cb5-dee8-411f-bbe3-${i.toString().padLeft(12, '0')}';
String _childCourses(int i) =>
    '$_root/children/${child(i)['studentId']}/courses';
String _scores(int i) => '${_childCourses(i)}/$_courseId/quiz-scores';
final _paperPath = '$_quizzes/${_quizId(1)}';
final _attempt = '$_paperPath/attempt';

const _course = {
  'id': _courseId,
  'subjectId': _subjectId,
  'subjectLabel': 'Synthetic subject',
  'title': 'Synthetic practice course',
  'summary': 'Synthetic description',
  'state': 'PUBLISHED',
  'revision': 2,
};
const _courseDetail = {
  'course': _course,
  'lessons': [
    {
      'id': 'b73ade68-79c9-4394-b87a-32b398730d37',
      'position': 1,
      'title': 'Synthetic lesson',
      'body': 'Example lesson body',
    },
  ],
};
const _learningProgress = {'lessonCount': 1, 'completed': []};
const _score = {'score': 1, 'total': 2};

Map<String, Object?> quiz(int i) => {
  'id': _quizId(i),
  'title': 'Synthetic quiz $i',
  'state': 'PUBLISHED',
  'revision': 3,
};

Map<String, Object?> question(int i) => {
  'id': _questionId(i),
  'position': i,
  'prompt': 'Synthetic question $i',
  'choices': ['Choice ${i}A', 'Choice ${i}B'],
};
Map<String, Object?> paper() => {
  'quiz': quiz(1),
  'questions': [question(1), question(2)],
};

(int, Object?) standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [activeMember]),
  _cap => (200, {'enabled': true}),
  _student => (200, {'displayName': 'Synthetic learner'}),
  childrenPath => (200, [child(1), child(2)]),
  _courses => (200, [_course]),
  _coursePath => (200, _courseDetail),
  '$_coursePath/progress' => (200, _learningProgress),
  _quizzes => (200, [quiz(1)]),
  _ when r.path == _childCourses(1) => (200, [_course]),
  _ when r.path == '${_childCourses(1)}/$_courseId' => (200, _courseDetail),
  _ when r.path == '${_childCourses(1)}/$_courseId/progress' => (
    200,
    _learningProgress,
  ),
  _ when r.path == _scores(1) => (
    200,
    [
      {
        'id': _quizId(1),
        'title': 'Synthetic quiz 1',
        ..._score,
        'answerKey': 'Not for guardians',
      },
    ],
  ),
  _ when r.path == _paperPath => (200, paper()),
  _ when r.path == _attempt && r.method == 'POST' => (201, _score),
  _ => (404, null),
};

Matcher issue(QuizSubmitIssue value) => throwsA(
  isA<QuizSubmitFailure>().having((result) => result.issue, 'issue', value),
);

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(activeMember);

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

  Future<(LearningAccess, PublishedLearningCourse, LearnerQuizPaper)> own(
    DirectoryAdapter adapter,
  ) async {
    dio.httpClientAdapter = adapter;
    await signIn();
    final access = await directory.learningAccess(school);
    final course = (await directory.learningCourses(
      school,
      access,
    )).courses.single;
    final quiz = (await directory.learnerQuizzes(
      school,
      access,
      course,
    )).quizzes.single;
    final state = await directory.readLearnerQuiz(school, access, course, quiz);
    return (access, course, state.paper!);
  }

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
    double step = 115,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      step,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester,
    DirectoryAdapter adapter, {
    bool family = false,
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
    await tap(tester, 'Learning courses');
    await tap(
      tester,
      family ? 'Linked learning courses' : 'My learning courses',
    );
    if (family) await tap(tester, 'Linked child 1');
    await tap(tester, 'Synthetic practice course');
    await tap(tester, family ? 'View quiz scores' : 'View course quizzes');
    if (!family) await tap(tester, 'Synthetic quiz 1');
  }

  Future<void> answer(WidgetTester tester) async {
    await tap(tester, 'Choice 1B');
    await tap(tester, 'Choice 2A');
    await tap(tester, 'Review quiz answers', step: -110);
  }

  test(
    'own paper is exact and checked after missing score; complete answers yield opaque UUID',
    () async {
      final adapter = DirectoryAdapter(standard);
      final (access, course, sheet) = await own(adapter);
      final questions = sheet.questions;
      expect(sheet.review({questions.first: 0}), isNull);
      expect(sheet.review({questions.first: -1, questions.last: 1}), isNull);
      expect(sheet.review({questions.first: 0, questions.last: 2}), isNull);
      final review = sheet.review({questions.last: 1, questions.first: 0})!;
      await directory.submitReviewedLearnerQuiz(
        school,
        access,
        course,
        review,
        cancel: CancelToken(),
      );
      expect(
        adapter.requests.skip(adapter.requests.length - 3).map((r) => r.path),
        [_student, _paperPath, _attempt],
      );
      final write = adapter.requests.last;
      expect(write.method, 'POST');
      final wire = write.data as Map;
      expect(
        wire['operationId'],
        matches(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      );
      expect(wire['answers'], [
        {'questionId': _questionId(1), 'choiceIndex': 0},
        {'questionId': _questionId(2), 'choiceIndex': 1},
      ]);
      expect(write.followRedirects, isFalse);
      expect(write.headers['Cache-Control'], 'no-store');
    },
  );

  test(
    'server-only score rendering does not need a second paper or allow another attempt',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _attempt ? (200, _score) : standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.learningAccess(school);
      final course = (await directory.learningCourses(
        school,
        access,
      )).courses.single;
      final quiz = (await directory.learnerQuizzes(
        school,
        access,
        course,
      )).quizzes.single;
      final data = await directory.readLearnerQuiz(
        school,
        access,
        course,
        quiz,
      );
      expect(data.score?.score, 1);
      expect(data.paper, isNull);
      expect(adapter.requests.where((r) => r.path == _paperPath), isEmpty);
    },
  );

  test(
    'guardian exact course uses only score list; foreign child/course/epoch forbids reuse',
    () async {
      final adapter = DirectoryAdapter(standard);
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.learningAccess(school);
      final linked = (await directory.learningChildren(
        school,
        access,
      )).children;
      final course = (await directory.learningCourses(
        school,
        access,
        child: linked.first,
      )).courses.single;
      final page = await directory.guardianQuizScores(
        school,
        access,
        course,
        linked.first,
      );
      expect(page.scores.single.result.score, 1);
      expect(page.verifiedChildName, 'Linked child 1');
      expect(adapter.requests.last.path, _scores(1));
      expect(adapter.requests[adapter.requests.length - 2].path, childrenPath);
      final count = adapter.requests.length;
      final deny = failure(DirectoryFailureKind.forbidden);
      await expectLater(directory.learnerQuizzes(school, access, course), deny);
      await expectLater(
        directory.guardianQuizScores(school, access, course, linked.last),
        deny,
      );
      await expectLater(
        directory.guardianQuizScores(
          SchoolMembership.fromJson(otherMember),
          access,
          course,
          linked.first,
        ),
        deny,
      );
      session.suspendProtectedReads();
      await expectLater(
        directory.guardianQuizScores(school, access, course, linked.first),
        deny,
      );
      expect(adapter.requests.length, count);
      expect(
        adapter.requests.where(
          (r) =>
              r.path == _paperPath || r.path == _attempt || r.path == _quizzes,
        ),
        isEmpty,
      );
    },
  );

  test(
    'strict learner paper rejects answer key, wrong quiz revision and malformed choices',
    () async {
      final (access, course, _) = await own(DirectoryAdapter(standard));
      final link = (await directory.learnerQuizzes(
        school,
        access,
        course,
      )).quizzes.single;
      for (final (payload, error) in [
        (
          {
            ...paper(),
            'questions': [
              {...question(1), 'correctIndex': 0},
            ],
          },
          DirectoryFailureKind.invalidResponse,
        ),
        (
          {
            ...paper(),
            'questions': [
              {
                ...question(1),
                'choices': ['A', ' a '],
              },
            ],
          },
          DirectoryFailureKind.invalidResponse,
        ),
        (
          {
            ...paper(),
            'questions': [question(2), question(1)],
          },
          DirectoryFailureKind.invalidResponse,
        ),
        (
          {
            ...paper(),
            'quiz': {...quiz(1), 'revision': 99},
          },
          DirectoryFailureKind.forbidden,
        ),
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _paperPath ? (200, payload) : standard(r),
        );
        await expectLater(
          directory.readLearnerQuiz(school, access, course, link),
          failure(error),
        );
      }
    },
  );

  test(
    'ambiguous retries use byte-identical answers and UUID after read-only verification',
    () async {
      var attempts = 0;
      final adapter = DirectoryAdapter(
        (r) => r.method == 'POST' && r.path == _attempt
            ? (++attempts == 1 ? (503, null) : (200, _score))
            : standard(r),
      );
      final (access, course, sheet) = await own(adapter);
      final picked = {for (final q in sheet.questions) q: 1};
      final reviewed = sheet.review(picked)!;
      picked
          .clear(); // The sealed review is not a reference to editable UI data.
      Future<LearningQuizScore> send() => directory.submitReviewedLearnerQuiz(
        school,
        access,
        course,
        reviewed,
        cancel: CancelToken(),
      );
      await expectLater(send(), issue(QuizSubmitIssue.unconfirmed));
      expect(attempts, 1);
      expect(
        (await directory.verifyReviewedQuizOutcome(
          school,
          access,
          course,
          reviewed,
        )).score,
        isNull,
      );
      expect(attempts, 1);
      expect((await send()).score, 1);
      final writes = adapter.requests.where((r) => r.method == 'POST').toList();
      expect(writes, hasLength(2));
      expect(jsonEncode(writes[0].data), jsonEncode(writes[1].data));
    },
  );

  test(
    'changed paper, stale account or revoked link prevents sending',
    () async {
      var mode = 0;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _student when mode == 2 => (404, null),
          _ when r.path == _paperPath && mode == 1 => (
            200,
            {
              ...paper(),
              'questions': [
                {
                  ...question(1),
                  'choices': ['Changed option', 'Other option'],
                },
                question(2),
              ],
            },
          ),
          _ => standard(r),
        },
      );
      final (access, course, sheet) = await own(adapter);
      final draft = sheet.review({for (final q in sheet.questions) q: 0})!;
      Future<LearningQuizScore> send() => directory.submitReviewedLearnerQuiz(
        school,
        access,
        course,
        draft,
        cancel: CancelToken(),
      );
      mode = 1;
      await expectLater(send(), issue(QuizSubmitIssue.stalePaper));
      mode = 2;
      await expectLater(send(), issue(QuizSubmitIssue.denied));
      session.suspendProtectedReads();
      await expectLater(send(), issue(QuizSubmitIssue.denied));
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
    },
  );

  testWidgets(
    'one explicit review and confirm; no writes from selecting, reviewing or back',
    (tester) async {
      final adapter = DirectoryAdapter(standard);
      await open(tester, adapter);
      final review = find.widgetWithText(FilledButton, 'Review quiz answers');
      expect(tester.widget<FilledButton>(review).onPressed, isNull);
      await answer(tester);
      expect(find.text('Your choice: Choice 1B'), findsOneWidget);
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Answered 2 of 2 questions'), findsOneWidget);
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
      await tap(tester, 'Review quiz answers');
      await tap(tester, 'Confirm quiz submission');
      expect(find.text('Score: 1 of 2'), findsOneWidget);
      expect(find.text('Confirm quiz submission'), findsNothing);
      expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    },
  );

  testWidgets(
    'after uncertainty, requires score check and explicit immutable retry',
    (tester) async {
      var writes = 0;
      final adapter = DirectoryAdapter(
        (r) => r.method == 'POST'
            ? (++writes == 1 ? (503, null) : (200, _score))
            : standard(r),
      );
      await open(tester, adapter);
      await answer(tester);
      await tap(tester, 'Confirm quiz submission');
      expect(
        find.text('Quiz submission could not be confirmed'),
        findsOneWidget,
      );
      expect(find.text('Retry same submission'), findsNothing);
      await tester.tap(find.text('Check saved quiz score'));
      await tester.pumpAndSettle();
      expect(writes, 1);
      expect(find.text('Edit my answers'), findsNothing);
      await tap(tester, 'Retry same submission');
      expect(find.text('Score: 1 of 2'), findsOneWidget);
      final sent = adapter.requests.where((r) => r.method == 'POST').toList();
      expect(sent, hasLength(2));
      expect(jsonEncode(sent.first.data), jsonEncode(sent.last.data));
    },
  );

  testWidgets(
    'guardian can see only score and never queries the paper or attempt',
    (tester) async {
      final adapter = DirectoryAdapter(standard);
      await open(tester, adapter, family: true);
      expect(find.text('Linked child’s quiz scores'), findsOneWidget);
      expect(find.text('Score: 1 of 2'), findsOneWidget);
      expect(find.text('Not for guardians'), findsNothing);
      expect(find.text('Synthetic question 1'), findsNothing);
      expect(find.text('Confirm quiz submission'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _scores(1)), hasLength(1));
      expect(
        adapter.requests.where(
          (r) =>
              r.path == _quizzes ||
              r.path == _paperPath ||
              r.path == _attempt ||
              r.method == 'POST',
        ),
        isEmpty,
      );
    },
  );

  testWidgets(
    'app lock cancels in-flight quiz submission and never shows late score or retries',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.method == 'POST' ? pending.future : standard(r),
      );
      await open(tester, adapter);
      await answer(tester);
      await tap(tester, 'Confirm quiz submission', settle: false);
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final old = adapter.requests.last;
      expect(old.method, 'POST');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((201, _score));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Score: 1 of 2'), findsNothing);
      expect(find.text('Retry same submission'), findsNothing);
      expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    },
  );
}
