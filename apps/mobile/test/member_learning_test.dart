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
    show AppLifecycleState, Scrollable;

import 'my_children_test.dart'
    show
        activeMember,
        child,
        childrenPath,
        fullPage,
        membershipPath,
        otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _learning = '/api/v1/schools/$schoolId/my-learning';
const _cap = '$_learning/capabilities';
const _courses = '$_learning/courses';
const _student = '/api/v1/schools/$schoolId/my-student';
const _subject = '80a65308-17f1-485d-8851-5daa3dd65c51';
const _lessonBody = 'Line one\nhttps://example.invalid/plain <b>plain text</b>';
String _childCourses(int n) =>
    '$_learning/children/${child(n)['studentId']}/courses';
String _courseId(int n) =>
    '3fd16974-de69-4687-9bbe-${n.toString().padLeft(12, '0')}';

Map<String, Object?> _course(int n) => {
  'id': _courseId(n),
  'subjectId': _subject,
  'subjectLabel': 'Synthetic subject',
  'title': 'Synthetic course $n',
  'summary': 'Synthetic course summary',
  'state': 'PUBLISHED',
  'revision': 3,
};

Map<String, Object?> _lesson(int n) => {
  'id': 'c7e91c93-6775-4c72-8488-${n.toString().padLeft(12, '0')}',
  'position': n,
  'title': 'Synthetic lesson $n',
  'body': n == 1 ? _lessonBody : 'Second lesson body',
};

Map<String, Object?> _detail([int n = 1]) => {
  'course': _course(n),
  'lessons': [_lesson(1), _lesson(2)],
};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [activeMember]),
  _cap => (200, {'enabled': true}),
  _student => (200, {'displayName': 'Verified student'}),
  childrenPath => (200, [child(1), child(2)]),
  _courses => (200, [_course(1)]),
  _ when r.path == _childCourses(1) => (200, [_course(1)]),
  _
      when r.path == '$_courses/${_courseId(1)}' ||
          r.path == '${_childCourses(1)}/${_courseId(1)}' =>
    (200, _detail()),
  _ => (404, null),
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(activeMember);
  final ownDetail = '$_courses/${_courseId(1)}';
  final linkedDetail = '${_childCourses(1)}/${_courseId(1)}';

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

  Future<void> tapList(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      105,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, DirectoryAdapter adapter) async {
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
    await tapList(tester, 'Learning courses');
  }

  test(
    'own student proof per page and detail; exact page token and ordered lessons',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _courses
            ? (
                200,
                r.queryParameters['after'] == null
                    ? List.generate(50, (index) => _course(index + 1))
                    : [_course(51)],
              )
            : _standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final pass = await directory.learningAccess(school);
      final first = await directory.learningCourses(school, pass);
      final second = await directory.learningCourses(
        school,
        pass,
        after: first.next!,
      );
      expect(second.courses.single.title, 'Synthetic course 51');
      final detail = await directory.learningCourseDetail(
        school,
        pass,
        first.courses.first,
      );
      expect(detail.lessons.map((lesson) => lesson.position), [1, 2]);
      expect(detail.lessons.first.body, _lessonBody);
      expect(detail.verifiedChildName, isNull);
      expect(adapter.requests.map((r) => r.path), [
        _cap,
        _student,
        _courses,
        _student,
        _courses,
        _student,
        ownDetail,
      ]);
      expect(adapter.requests[4].queryParameters, {
        'limit': 50,
        'after': _courseId(50),
      });
      expect(
        adapter.requests.every((r) => r.method == 'GET' && !r.followRedirects),
        isTrue,
      );
      expect(adapter.requests.last.headers['Cache-Control'], 'no-store');
    },
  );

  test(
    'exact guardian child from second page is repeatedly verified; revocation avoids detail fetch',
    () async {
      var removed = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          childrenPath when r.queryParameters['after'] == null => (
            200,
            fullPage(),
          ),
          childrenPath => (200, removed ? [child(52)] : [child(51)]),
          _ when r.path == _childCourses(51) => (200, [_course(1)]),
          _ => _standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.learningAccess(school);
      final page = await directory.learningChildren(school, access);
      final chosen = (await directory.learningChildren(
        school,
        access,
        after: page.next,
      )).children.single;
      final courses = await directory.learningCourses(
        school,
        access,
        child: chosen,
      );
      expect(courses.verifiedChildName, 'Linked child 51');
      removed = true;
      await expectLater(
        directory.learningCourseDetail(
          school,
          access,
          courses.courses.single,
          child: chosen,
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests.map((r) => r.path), [
        _cap,
        _cap,
        childrenPath,
        _cap,
        childrenPath,
        childrenPath,
        _childCourses(51),
        childrenPath,
      ]);
      expect(
        adapter.requests.last.queryParameters['after'],
        child(50)['studentId'],
      );
    },
  );

  test(
    'foreign school, child, directory or privacy epoch reject old handles before requests',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _childCourses(1)
            ? (200, List.generate(50, (index) => _course(index + 1)))
            : _standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.learningAccess(school);
      final children = (await directory.learningChildren(
        school,
        access,
      )).children;
      final courses = await directory.learningCourses(
        school,
        access,
        child: children.first,
      );
      final course = courses.courses.first;
      final count = adapter.requests.length;
      final denied = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.learningCourses(
          school,
          access,
          child: children.last,
          after: courses.next,
        ),
        denied,
      );
      await expectLater(
        directory.learningCourseDetail(school, access, course),
        denied,
      );
      await expectLater(
        directory.learningCourseDetail(
          school,
          access,
          course,
          child: children.last,
        ),
        denied,
      );
      await expectLater(
        directory.learningCourses(
          SchoolMembership.fromJson(otherMember),
          access,
          child: children.first,
        ),
        denied,
      );
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).learningCourseDetail(school, access, course, child: children.first),
        denied,
      );
      session.suspendProtectedReads();
      await expectLater(
        directory.learningCourseDetail(
          school,
          access,
          course,
          child: children.first,
        ),
        denied,
      );
      expect(adapter.requests.length, count);
    },
  );

  test(
    'nonpublished and duplicate rows, or an incorrect revision and malformed lessons, are never released',
    () async {
      dio.httpClientAdapter = DirectoryAdapter(_standard);
      await signIn();
      final access = await directory.learningAccess(school);
      final selected = (await directory.learningCourses(
        school,
        access,
      )).courses.single;
      for (final rows in [
        [_course(1), _course(1)],
        [_course(2), _course(1)],
        [
          {..._course(1), 'state': 'DRAFT'},
        ],
        [
          {..._course(1), 'state': 'ARCHIVED'},
        ],
        [
          {..._course(1), 'subjectId': '<id>'},
        ],
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _courses ? (200, rows) : _standard(r),
        );
        await expectLater(
          directory.learningCourses(school, access),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      for (final (data, reason) in [
        (
          {
            ..._detail(),
            'course': {..._course(1), 'revision': 4},
          },
          DirectoryFailureKind.forbidden,
        ),
        (_detail(2), DirectoryFailureKind.forbidden),
        (
          {
            ..._detail(),
            'lessons': [_lesson(2), _lesson(1)],
          },
          DirectoryFailureKind.invalidResponse,
        ),
        (
          {
            ..._detail(),
            'lessons': [
              _lesson(1),
              {..._lesson(1), 'position': 2},
            ],
          },
          DirectoryFailureKind.invalidResponse,
        ),
        (
          {
            ..._detail(),
            'lessons': [
              _lesson(1),
              {..._lesson(2), 'body': 'invalid\u0000'},
            ],
          },
          DirectoryFailureKind.invalidResponse,
        ),
        ({..._detail(), 'lessons': []}, DirectoryFailureKind.invalidResponse),
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == ownDetail ? (200, data) : _standard(r),
        );
        await expectLater(
          directory.learningCourseDetail(school, access, selected),
          failure(reason),
        );
      }
    },
  );

  testWidgets('disabled module offers no course or linked-child browsing', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) => r.path == _cap ? (200, {'enabled': false}) : _standard(r),
    );
    await open(tester, adapter);
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.text('My learning courses'), findsNothing);
    expect(find.text('Linked learning courses'), findsNothing);
    expect(adapter.requests.map((r) => r.path), [membershipPath, _cap]);
  });

  testWidgets(
    'guardian chooses exact child and expands plain text lesson; no broad functions',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 680);
      tester.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final adapter = DirectoryAdapter(_standard);
      await open(tester, adapter);
      expect(adapter.requests.map((r) => r.path), [membershipPath, _cap]);
      await tapList(tester, 'Linked learning courses');
      expect(
        adapter.requests.where((r) => r.path.contains('/courses')),
        isEmpty,
      );
      await tapList(tester, 'Linked child 1');
      expect(find.text('Published courses'), findsOneWidget);
      expect(
        adapter.requests
            .where((r) => r.path.contains('/courses'))
            .map((r) => r.path),
        [_childCourses(1)],
      );
      await tapList(tester, 'Synthetic course 1');
      expect(find.text('Synthetic subject · Linked child 1'), findsOneWidget);
      expect(find.text(_lessonBody), findsNothing);
      await tapList(tester, 'Lesson 1: Synthetic lesson 1');
      await tester.scrollUntilVisible(find.text(_lessonBody).hitTestable(), 90);
      expect(find.text(_lessonBody), findsOneWidget);
      expect(find.text(_subject), findsNothing);
      expect(find.text('Mark complete'), findsNothing);
      expect(find.text('Edit'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path == linkedDetail),
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'archived detail clears previous lesson body rather than showing an empty release',
    (tester) async {
      var archived = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == ownDetail && archived ? (404, null) : _standard(r),
      );
      await open(tester, adapter);
      await tapList(tester, 'My learning courses');
      await tapList(tester, 'Synthetic course 1');
      await tapList(tester, 'Lesson 1: Synthetic lesson 1');
      expect(find.text(_lessonBody), findsOneWidget);
      archived = true;
      await tapList(tester, 'Refresh course');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text(_lessonBody), findsNothing);
      expect(find.text('Lesson 1: Synthetic lesson 1'), findsNothing);
    },
  );

  testWidgets(
    'app lock cancels outstanding detail and discards the previous route and lesson',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == ownDetail ? pending.future : _standard(r),
      );
      await open(tester, adapter);
      await tapList(tester, 'My learning courses');
      await tapList(tester, 'Synthetic course 1', settle: false);
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final old = adapter.requests.last;
      expect(old.path, ownDetail);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _detail()));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Synthetic course 1'), findsNothing);
      expect(find.text(_lessonBody), findsNothing);
      expect(adapter.requests.where((r) => r.path == ownDetail), hasLength(1));
    },
  );
}
