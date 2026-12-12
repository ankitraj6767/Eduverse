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
