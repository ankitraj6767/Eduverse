import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Offset, Scrollable;

import 'academic_browse_test.dart' show firstId;
import 'assigned_classes_test.dart'
    show firstAssignment, membershipPath, myClassesPath;
import 'class_roster_test.dart' show firstClassId;
import 'workspace_directory_test.dart' show allowedSchool, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId';
const _capability = '$_root/learning-capabilities';
const _catalog =
    '$_root/academic-years/$firstId/classes/$firstClassId/learning-courses';
const _course = '887d917d-3da8-42dd-879c-000000000005';
const _peer = '887d917d-3da8-42dd-879c-000000000006';
const _detail = '$_catalog/$_course';

class _Catalogue implements HttpClientAdapter {
  final paths = <String>[];
  bool manage = true;
  bool assigned = true;
  bool enabled = true;
  bool partial = false;
  bool publicCache = false;
  bool revokedAfterDetail = false;
  bool renamedCourse = false;
  bool invalidLesson = false;
  bool paged = false;
  bool repeatCursor = false;
  RequestOptions? detailRequest;
  Completer<void>? delayedDetail;

  String rowId(int ordinal) =>
      '887d917d-3da8-42dd-879c-${ordinal.toString().padLeft(12, '0')}';
  String visibility = 'DRAFT';

  Map<String, Object?> get course => {
    'id': _course,
    'subjectId': '887d917d-3da8-42dd-879c-000000000007',
    'subjectLabel': 'Science',
    'title': 'Fictional sample course',
    'summary': 'Synthetic course description',
    'state': visibility,
    'revision': 9,
  };

  ResponseBody send(Object? body, {int status = 200, bool detail = false}) =>
      ResponseBody.fromString(
        jsonEncode(body),
        detail && partial ? 206 : status,
        headers: {
          'content-type': ['application/json; charset=utf-8'],
          'cache-control': [detail && publicCache ? 'public' : 'no-store'],
        },
      );

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancelFuture,
  ) async {
    expect(request.method, 'GET');
    expect(request.data, isNull);
    expect(request.headers['Cache-Control'], 'no-store');
    paths.add(request.path);
    switch (request.path) {
      case membershipPath:
        return send([
          {
            ...allowedSchool,
            'permissions': [
              'learning.courses.read',
              if (manage) 'learning.courses.manage',
            ],
          },
        ]);
      case myClassesPath:
        return send([if (assigned) firstAssignment]);
      case _capability:
        if (!enabled) return send(null, status: 403);
        return send({'canRead': true, 'canManage': manage});
      case _catalog:
        if (paged) {
          final after = request.queryParameters['after'];
          expect(request.queryParameters, {
            'limit': 25,
            if (after != null) 'after': rowId(24),
          });
          return send([
            for (final i
                in after == null
                    ? List.generate(25, (i) => i + 1)
                    : [if (repeatCursor) 24 else 25, 26])
              {...course, 'id': rowId(i), 'title': 'Course page row $i'},
          ]);
        }
        expect(request.queryParameters, {'limit': 25});
        return send([course]);
      case _detail:
        detailRequest = request;
        if (delayedDetail case final pending?) await pending.future;
        if (revokedAfterDetail) assigned = false;
        return send({
          'course': {...course, if (renamedCourse) 'id': _peer},
          'lessons': [
            {
              'id': '887d917d-3da8-42dd-879c-000000000008',
              'position': invalidLesson ? 2 : 1,
              'title': 'A fictional lesson',
              'body': 'The independently verified lesson body.',
            },
          ],
        }, detail: true);
      default:
        fail('The fixture allowed only exact staff class read routes.');
    }
  }

  @override
  void close({bool force = false}) {}
}

const _quizRecords = '$_detail/quizzes';
const _quizStatusCapability = '$_quizRecords/capabilities';
const _quizEntry = 'Review this course’s quiz records';
const _quizLoad = 'Load quiz records';
const _unverifiedQuiz = 'The requested quiz status could not be verified.';
const _quizTitle = 'Synthetic selected quiz';

class _QuizCatalogue extends _Catalogue {
  bool academicManager = true;
  bool quizManager = true;
  String mode = 'good';
  final queries = <Map<String, dynamic>>[];
  RequestOptions? pendingList;
  Completer<void>? deferList;

  Map<String, Object?> quiz(int i) => {
    'id': rowId(100 + i),
    'title': i == 2 ? _quizTitle : 'Synthetic course quiz $i',
    'state': i == 2 ? 'PUBLISHED' : 'DRAFT',
    'revision': i == 2 ? 3 : 0,
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancelFuture,
  ) async {
    if (!{
      membershipPath,
      _quizStatusCapability,
      _quizRecords,
    }.contains(request.path)) {
      return super.fetch(request, data, cancelFuture);
    }
    expect(request.method, 'GET');
    expect(request.data, isNull);
    expect(request.headers['Cache-Control'], 'no-store');
    paths.add(request.path);
    if (request.path == membershipPath) {
      return send([
        {
          ...allowedSchool,
          'permissions': [
            'learning.courses.read',
            if (manage) 'learning.courses.manage',
            if (academicManager) 'academics.manage',
            if (quizManager) 'learning.quizzes.manage',
          ],
        },
      ]);
    }
    if (request.path == _quizStatusCapability) {
      if (mode == 'archived course') return send(null, status: 404);
      return send({
        'courseTitle': course['title'],
        'courseState': visibility,
        'classLabel': firstAssignment['label'],
        'section': firstAssignment['section'],
        'yearLabel': firstAssignment['yearLabel'],
      });
    }
    queries.add(request.queryParameters);
    final after = request.queryParameters['after'];
    final limit = request.queryParameters['limit'];
    if (limit == 1) {
      expect(after, rowId(101));
      if (mode == 'point grant lost') quizManager = false;
      return send([
        {
          ...quiz(2),
          if (mode == 'new revision') 'revision': 4,
          if (mode == 'same-title sibling') 'id': rowId(103),
        },
      ]);
    }
    expect(limit, 9);
    if (mode == 'late grant loss') academicManager = false;
    pendingList = request;
    await deferList?.future;
    if (mode == 'forbidden list') return send(null, status: 403);
    if (mode == 'partial list') return send([quiz(2)], status: 206);
    if (mode == 'ranged list') {
      return ResponseBody.fromString(
        jsonEncode([quiz(2)]),
        200,
        headers: {
          'content-type': ['application/json'],
          'cache-control': ['no-store'],
          'content-range': ['bytes 0-49/100'],
        },
      );
    }
    if (mode == 'paging') {
      expect(after == null || after == rowId(108), isTrue);
      return send([
        for (var i = after == null ? 1 : 9; i <= (after == null ? 9 : 10); i++)
          quiz(i),
      ]);
    }
    if (mode == 'bad lookahead') {
      return send([
        for (var i = 1; i < 9; i++) quiz(i),
        {...quiz(9), 'questions': []},
      ]);
    }
    expect(after, isNull);
    return send([quiz(1), quiz(2)]);
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _Catalogue fixture;
  late SchoolMembership school;
  late AssignedClass assigned;

  setUp(() async {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    await session.restore();
    await session.signIn();
    fixture = _Catalogue();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = fixture;
    directory = SchoolDirectory(dio, session);
    school = (await directory.memberships()).single;
    assigned = (await directory.myClasses(school)).single;
    fixture.paths.clear();
  });

  tearDown(() {
    dio.close(force: true);
    session.dispose();
  });

  Future<StaffAssignedCoursesPage> catalogue() =>
      directory.assignedStaffCourses(school, assigned, cancel: CancelToken());

  Future<StaffAssignedCourseDetail> detail(StaffAssignedCourse choice) =>
      directory.checkAssignedStaffCourse(
        school,
        assigned,
        choice,
        cancel: CancelToken(),
      );

  const proof = [membershipPath, myClassesPath, _capability];

  test(
    'only deliberately opened exact author draft loads ordered lessons',
    () async {
      final page = await catalogue();
      expect(fixture.paths, [...proof, _catalog, ...proof]);
      final course = page.items.single;
      expect(course.state, StaffCourseState.draft);
      final result = await detail(course);
      expect(result.title, 'Fictional sample course');
      expect(
        result.lessons.single.body,
        'The independently verified lesson body.',
      );
      expect(fixture.paths, [
        ...proof,
        _catalog,
        ...proof,
        ...proof,
        _detail,
        ...proof,
      ]);
    },
  );

  test(
    'a published-only reader cannot display draft metadata or fetch it',
    () async {
      fixture.manage = false;
      await expectLater(catalogue(), throwsA(isA<DirectoryFailure>()));
      expect(fixture.paths, [...proof, _catalog]);
      fixture.visibility = 'PUBLISHED';
      final row = (await catalogue()).items.single;
      expect((await detail(row)).state, StaffCourseState.published);
    },
  );

  test(
    'module denial and missing assignment stop before any class content',
    () async {
      fixture.enabled = false;
      await expectLater(catalogue(), throwsA(isA<DirectoryFailure>()));
      expect(fixture.paths, proof);
      fixture.paths.clear();
      fixture.assigned = false;
      await expectLater(catalogue(), throwsA(isA<DirectoryFailure>()));
      expect(fixture.paths, [membershipPath, myClassesPath]);
    },
  );

  test(
    'wrong identity, incomplete wire, or malformed lessons yield no detail',
    () async {
      final selected = (await catalogue()).items.single;
      for (final mode in ['wrong', 'partial', 'cached', 'order']) {
        fixture.renamedCourse = mode == 'wrong';
        fixture.partial = mode == 'partial';
        fixture.publicCache = mode == 'cached';
        fixture.invalidLesson = mode == 'order';
        fixture.paths.clear();
        await expectLater(detail(selected), throwsA(isA<DirectoryFailure>()));
        expect(fixture.paths, [...proof, _detail]);
      }
    },
  );

  test('late assignment loss closes the exact read before display', () async {
    final selected = (await catalogue()).items.single;
    fixture.revokedAfterDetail = true;
    fixture.paths.clear();
    await expectLater(detail(selected), throwsA(isA<DirectoryFailure>()));
    expect(fixture.paths, [...proof, _detail, membershipPath, myClassesPath]);
  });

  test(
    'only a forward same-class page cursor can disclose page records',
    () async {
      fixture.paged = true;
      final page = await catalogue();
      expect(page.items, hasLength(24));
      expect(page.items.last.title, 'Course page row 24');
      final after = page.next!;
      Future<StaffAssignedCoursesPage> following(AssignedClass cls) =>
          directory.assignedStaffCourses(
            school,
            cls,
            after: after,
            cancel: CancelToken(),
          );
      final next = await following(assigned);
      expect(next.items.map((row) => row.title), [
        'Course page row 25',
        'Course page row 26',
      ]);
      expect(next.next, isNull);
      fixture.repeatCursor = true;
      await expectLater(following(assigned), throwsA(isA<DirectoryFailure>()));
      final otherSelection = (await directory.myClasses(school)).single;
      fixture.paths.clear();
      await expectLater(
        following(otherSelection),
        throwsA(isA<DirectoryFailure>()),
      );
      expect(fixture.paths, isEmpty);
    },
  );

  Future<void> openReview(WidgetTester tester) async {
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
    await tester.tap(find.text('My classes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('My assigned Grade One'));
    await tester.pumpAndSettle();
    expect(fixture.paths, isNot(contains(_catalog)));
    final tool = find.text('Review class courses');
    for (var i = 0; i < 8 && tool.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -140));
      await tester.pumpAndSettle();
    }
    expect(tool, findsOneWidget);
    await tester.ensureVisible(tool);
    await tester.tap(tool);
    await tester.pumpAndSettle();
    expect(find.text('Science · Draft · Not released'), findsOneWidget);
    expect(fixture.paths, isNot(contains(_detail)));
  }

  testWidgets('My Classes deliberately opens the exact read-only draft', (
    tester,
  ) async {
    await openReview(tester);
    await tester.tap(find.text('Fictional sample course'));
    await tester.pumpAndSettle();
    expect(find.text('A fictional lesson'), findsOneWidget);
    expect(find.text('Publish course'), findsNothing);
    expect(find.text('Edit course'), findsNothing);
    expect(fixture.paths.where((path) => path == _detail), hasLength(1));
  });

  _QuizCatalogue useQuizFixture() {
    final quizFixture = _QuizCatalogue();
    fixture = quizFixture;
    dio.httpClientAdapter = quizFixture;
    return quizFixture;
  }

  Future<void> tapQuizText(WidgetTester tester, String text) async {
    final target = find.text(text);
    for (var i = 0; i < 10 && target.hitTestable().evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -140));
      await tester.pumpAndSettle();
    }
    expect(target.hitTestable(), findsOneWidget);
    await tester.tap(target.hitTestable());
    await tester.pumpAndSettle();
  }

  Future<void> openCourseForQuiz(WidgetTester tester) async {
    await openReview(tester);
    await tester.tap(find.text('Fictional sample course'));
    await tester.pumpAndSettle();
    expect(fixture.paths.where((p) => p.startsWith(_quizRecords)), isEmpty);
  }

  testWidgets('manager can verify exact course quiz via metadata only', (
    tester,
  ) async {
    final quizzes = useQuizFixture();
    await openCourseForQuiz(tester);
    await tapQuizText(tester, _quizEntry);
    expect(quizzes.queries, isEmpty);
    await tapQuizText(tester, _quizLoad);
    expect(find.text('Synthetic course quiz 1'), findsOneWidget);
    expect(find.text(_quizTitle), findsOneWidget);
    await tapQuizText(tester, _quizTitle);
    expect(find.text('Recorded status: Published'), findsOneWidget);
    expect(find.text('Synthetic course quiz 1'), findsNothing);
    expect(find.text(quizzes.rowId(102)), findsNothing);
    expect(quizzes.queries, [
      {'limit': 9},
      {'limit': 1, 'after': quizzes.rowId(101)},
    ]);
    expect(quizzes.paths.where((p) => p.startsWith('$_quizRecords/')), [
      _quizStatusCapability,
      _quizStatusCapability,
      _quizStatusCapability,
      _quizStatusCapability,
    ]);
    await tapQuizText(tester, 'Back to selected course');
    expect(find.text('A fictional lesson'), findsOneWidget);
    expect(quizzes.queries, hasLength(2));
  });

  for (final oneGrant in ['academic only', 'quiz only']) {
    testWidgets('quiz status requires both independent grants: $oneGrant', (
      tester,
    ) async {
      final quizzes = useQuizFixture()
        ..academicManager = oneGrant == 'academic only'
        ..quizManager = oneGrant == 'quiz only';
      await openCourseForQuiz(tester);
      expect(find.text(_quizEntry), findsNothing);
      expect(quizzes.queries, isEmpty);
    });
  }

  for (final mode in [
    'archived course',
    'forbidden list',
    'partial list',
    'ranged list',
    'bad lookahead',
    'late grant loss',
    'point grant lost',
    'same-title sibling',
    'new revision',
  ]) {
    testWidgets('unverified quiz metadata conceals the selected row: $mode', (
      tester,
    ) async {
      final quizzes = useQuizFixture()..mode = mode;
      await openCourseForQuiz(tester);
      await tapQuizText(tester, _quizEntry);
      await tapQuizText(tester, _quizLoad);
      if ([
        'point grant lost',
        'same-title sibling',
        'new revision',
      ].contains(mode)) {
        await tapQuizText(tester, _quizTitle);
      }
      expect(find.text(_unverifiedQuiz), findsOneWidget);
      if (mode == 'archived course') expect(quizzes.queries, isEmpty);
      expect(find.text(_quizTitle), findsNothing);
      expect(find.text('Recorded status: Published'), findsNothing);
      expect(find.text('No quiz records on this verified page.'), findsNothing);
      expect(
        quizzes.paths.where(
          (p) => p.startsWith('$_quizRecords/') && p != _quizStatusCapability,
        ),
        isEmpty,
      );
    });
  }

  testWidgets('verified course quiz pages preserve the exact native prefix', (
    tester,
  ) async {
    final quizzes = useQuizFixture()..mode = 'paging';
    await openCourseForQuiz(tester);
    await tapQuizText(tester, _quizEntry);
    await tapQuizText(tester, _quizLoad);
    expect(find.text('Synthetic course quiz 9'), findsNothing);
    await tapQuizText(tester, 'Next quiz page');
    expect(find.text('Synthetic course quiz 9'), findsOneWidget);
    await tapQuizText(tester, 'Previous quiz page');
    expect(find.text('Synthetic course quiz 9'), findsNothing);
    expect(quizzes.queries, [
      {'limit': 9},
      {'limit': 9, 'after': quizzes.rowId(108)},
      {'limit': 9},
    ]);
  });

  testWidgets('relock cancels the course quiz list and drops late metadata', (
    tester,
  ) async {
    final gate = Completer<void>();
    final quizzes = useQuizFixture()..deferList = gate;
    addTearDown(() {
      if (!gate.isCompleted) gate.complete();
    });
    await openCourseForQuiz(tester);
    await tapQuizText(tester, _quizEntry);
    await tester.tap(find.text(_quizLoad));
    for (var i = 0; i < 40 && quizzes.pendingList == null; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final pending = quizzes.pendingList;
    expect(pending, isNotNull);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(pending?.cancelToken?.isCancelled, isTrue);
    gate.complete();
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(_quizTitle), findsNothing);
    expect(quizzes.queries, hasLength(1));
  });

  testWidgets('actual lifecycle relock cancels an in-flight exact course', (
    tester,
  ) async {
    fixture.delayedDetail = Completer<void>();
    await openReview(tester);
    await tester.tap(find.text('Fictional sample course'));
    for (var i = 0; i < 40 && fixture.detailRequest == null; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final attempted = fixture.detailRequest;
    expect(attempted, isNotNull);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(attempted?.cancelToken?.isCancelled, isTrue);
    fixture.delayedDetail!.complete();
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Fictional sample course'), findsNothing);
    expect(find.text('A fictional lesson'), findsNothing);
    expect(fixture.paths.where((path) => path == _detail), hasLength(1));
  });
}
