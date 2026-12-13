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
import 'package:material_ui/material_ui.dart' show Scrollable, TextField;

import 'assigned_classes_test.dart'
    show firstAssignment, membershipPath, myClassesPath, staffMember;
import 'assigned_timetable_test.dart'
    show earlyTerm, firstTable, mathematics, termsPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _day = '2028-02-28';
const _snapshot = '10274131-70d2-43c0-9c66-384276b91c25';
const _curriculumCapability =
    '/api/v1/schools/$schoolId/curriculum-objectives/capabilities';
final _lesson = '$firstTable/${mathematics['id']}/lesson-plans/$_day';
final _lessonContext = '$_lesson/context';
final _curriculum =
    '/api/v1/schools/$schoolId'
    '/academic-years/${firstAssignment['yearId']}/terms/${earlyTerm['id']}'
    '/classes/${firstAssignment['classId']}/subjects/${mathematics['subjectId']}'
    '/curriculum-objectives';
final _curriculumContext = '$_curriculum/context';
final _published = '$_curriculum/published';
const _first = 'Compare two geometric models.';
const _second = 'Identify the shared properties.';
const _openObjectives = 'Review published curriculum objectives';
const _curriculumGrants = ['academics.read', 'curriculum_objectives.read'];

class _ObjectivesWire extends DirectoryAdapter {
  _ObjectivesWire() : super((_) => (404, null));
  bool hasCurriculum = true,
      original = true,
      closed = false,
      noPublication = false;
  bool wrongSubject = false, range = false, lateLoseAssignment = false;
  bool lateLoseCurriculum = false, broadLessonRead = false;
  Completer<void>? pendingPublication;
  Map<String, Object?> get member => {
    ...staffMember,
    'permissions': [
      'lesson_plans.assigned',
      if (broadLessonRead) 'lesson_plans.read',
      if (hasCurriculum) ..._curriculumGrants,
    ],
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    final path = request.path;
    var status = 200;
    Object? result;
    if (path == membershipPath) {
      result = [member];
    } else if (path == myClassesPath) {
      result = [firstAssignment];
    } else if (path == termsPath) {
      result = [earlyTerm];
    } else if (path == firstTable) {
      result = [mathematics];
    } else if (path == _lessonContext) {
      final exactOriginal =
          request.queryParameters['originalAssignmentOnly'] == 'true';
      status = original || (broadLessonRead && !exactOriginal) ? 200 : 404;
      result = {
        'lessonOn': _day,
        'startsAt': mathematics['startsAt'],
        'endsAt': mathematics['endsAt'],
        'timezone': 'Asia/Kolkata',
        'schoolToday': '2028-03-01',
        'classLabel': firstAssignment['label'],
        'subjectLabel': mathematics['subjectLabel'],
        'closed': closed,
        'canDraft': false,
      };
    } else if (path == _lesson) {
      result = {
        'snapshotId': _snapshot,
        'revision': 3,
        'lessonOn': _day,
        'plannedTimezone': 'Asia/Kathmandu',
        'objective': 'Private plan text is distinct.',
        'activities': ['Prepare geometric models.'],
        'wrapUp': 'Finish the examples.',
      };
    } else if (path == _curriculumCapability) {
      result = {
        'canRead': hasCurriculum,
        'canDraft': false,
        'canPublish': false,
      };
    } else if (path == _curriculumContext) {
      result = {
        'academicYearLabel': firstAssignment['yearLabel'],
        'termLabel': earlyTerm['label'],
        'classLabel': firstAssignment['label'],
        'section': firstAssignment['section'],
        'subjectCode': wrongSubject ? 'OTHER' : mathematics['subjectCode'],
        'subjectLabel': mathematics['subjectLabel'],
      };
    } else if (path == _published) {
      await pendingPublication?.future;
      if (lateLoseAssignment) original = false;
      if (lateLoseCurriculum) hasCurriculum = false;
      if (noPublication) {
        status = 404;
      } else {
        result = {
          'snapshotId': _snapshot,
          'objectives': [_first, _second],
        };
      }
    } else {
      status = 404;
    }
    return ResponseBody.fromString(
      jsonEncode(result),
      status,
      headers: {
        'content-type': ['application/json'],
        'cache-control': ['no-store'],
        if (range && path == _published) 'content-range': ['bytes 0-20/120'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> start(_ObjectivesWire fixture) async {
    dio.httpClientAdapter = fixture;
    await session.restore();
    await session.signIn();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      145,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<
    ({
      SchoolMembership school,
      AssignedClass assigned,
      AssignedLessonDate selection,
      AssignedLessonRead opened,
    })
  >
  verified(_ObjectivesWire fixture) async {
    await start(fixture);
    final school = SchoolMembership.fromJson(fixture.member);
    final assigned = (await directory.myClasses(school)).single;
    final term = (await directory.assignedTimetableTerms(
      school,
      assigned,
    )).single;
    final period = (await directory.assignedWeeklyTimetable(
      school,
      assigned,
      term,
    )).single;
    final selection = AssignedLessonDate.review(term, period, _day)!;
    final opened = await directory.assignedLessonPlan(
      school,
      assigned,
      selection,
    );
    return (
      school: school,
      assigned: assigned,
      selection: selection,
      opened: opened,
    );
  }

  testWidgets(
    'original dated lesson opens exact published term and subject objectives only on tap',
    (tester) async {
      final fixture = _ObjectivesWire();
      await start(fixture);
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
      for (final label in [
        'My classes',
        'My assigned Grade One',
        'Weekly timetable',
        'Early term',
        'Check own lesson plan',
      ]) {
        await tap(tester, label);
      }
      await tester.enterText(find.byType(TextField), _day);
      await tap(tester, 'View the exact dated plan');
      expect(
        fixture.requests.where((r) => r.path.contains('curriculum-objectives')),
        isEmpty,
      );
      expect(find.text(_openObjectives), findsOneWidget);
      final before = fixture.requests.length;
      await tap(tester, _openObjectives);
      expect(find.text('Published curriculum objectives'), findsOneWidget);
      expect(find.textContaining('Selected lesson-plan date:'), findsOneWidget);
      expect(find.text(_first), findsOneWidget);
      expect(find.text(_second), findsOneWidget);
      expect(
        find.textContaining('does not show what was taught'),
        findsOneWidget,
      );
      final requests = fixture.requests.skip(before).toList();
      expect(requests.every((r) => r.method == 'GET'), isTrue);
      expect(requests.map((r) => r.path), [
        membershipPath,
        _curriculumCapability,
        _lessonContext,
        _curriculumContext,
        _published,
        _curriculumContext,
        _lessonContext,
        membershipPath,
        _curriculumCapability,
      ]);
      expect(requests.where((r) => r.path == _published), hasLength(1));
      expect(requests.where((r) => r.path == _curriculumContext), hasLength(2));
      expect(requests.where((r) => r.path == _lessonContext), hasLength(2));
      expect(
        requests
            .where((r) => r.path == _lessonContext)
            .every(
              (r) => r.queryParameters['originalAssignmentOnly'] == 'true',
            ),
        isTrue,
      );
      expect(
        requests.any(
          (r) =>
              r.path == _lesson ||
              r.path.contains('/draft') ||
              r.path.contains('/students'),
        ),
        isFalse,
      );
      final beforeBack = fixture.requests.length;
      await tap(tester, 'Back to this lesson plan');
      expect(find.text('Private lesson plan'), findsOneWidget);
      expect(find.text(_first), findsNothing);
      expect(fixture.requests.where((r) => r.path == _published), hasLength(1));
      expect(fixture.requests.where((r) => r.path == _lesson), hasLength(2));
      final back = fixture.requests.skip(beforeBack).toList();
      expect(
        back.where((r) => r.path.contains('curriculum-objectives')),
        isEmpty,
      );
      expect(back.where((r) => r.path == _lesson), hasLength(1));
      expect(
        back
            .where((r) => r.path == _lessonContext)
            .every(
              (r) => r.queryParameters['originalAssignmentOnly'] == 'true',
            ),
        isTrue,
      );
    },
  );

  for (final failure in [
    'different-original-teacher',
    'same-title-different-subject',
    'ranged',
    'late-original',
    'late-curriculum',
  ]) {
    test('lesson objectives fail closed for $failure', () async {
      final fixture = _ObjectivesWire();
      final scope = await verified(fixture);
      fixture.broadLessonRead = true;
      fixture.original = failure != 'different-original-teacher';
      // Only the exact subject code changes. The name and all other labels match.
      fixture.wrongSubject = failure == 'same-title-different-subject';
      fixture.range = failure == 'ranged';
      fixture.lateLoseAssignment = failure == 'late-original';
      fixture.lateLoseCurriculum = failure == 'late-curriculum';
      final before = fixture.requests.length;
      await expectLater(
        directory.assignedLessonPublishedObjectives(
          scope.school,
          scope.assigned,
          scope.selection,
          scope.opened,
          cancel: CancelToken(),
        ),
        throwsA(isA<DirectoryFailure>()),
      );
      final requests = fixture.requests.skip(before).toList();
      if (failure == 'different-original-teacher' ||
          failure == 'same-title-different-subject') {
        expect(requests.where((r) => r.path == _published), isEmpty);
      }
      if (failure == 'late-original') {
        expect(requests.where((r) => r.path == _published), hasLength(1));
        expect(requests.where((r) => r.path == _lessonContext), hasLength(2));
      }
      expect(
        requests
            .where((r) => r.path == _lessonContext)
            .every(
              (r) => r.queryParameters['originalAssignmentOnly'] == 'true',
            ),
        isTrue,
      );
      expect(
        requests.every((r) => r.method == 'GET' && r.path != _lesson),
        isTrue,
      );
    });
  }

  test(
    'relock invalidates held objective read before anything can be returned',
    () async {
      final fixture = _ObjectivesWire();
      final scope = await verified(fixture);
      final pending = Completer<void>();
      fixture.pendingPublication = pending;
      final result = directory.assignedLessonPublishedObjectives(
        scope.school,
        scope.assigned,
        scope.selection,
        scope.opened,
        cancel: CancelToken(),
      );
      final check = expectLater(result, throwsA(isA<DirectoryFailure>()));
      for (
        var i = 0;
        i < 50 && !fixture.requests.any((r) => r.path == _published);
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      expect(fixture.requests.where((r) => r.path == _published), hasLength(1));
      session.suspendProtectedReads();
      pending.complete();
      await check;
      expect(fixture.requests.where((r) => r.path == _published), hasLength(1));
    },
  );

  test(
    'missing independent curriculum grant does not fetch objectives',
    () async {
      final fixture = _ObjectivesWire()..hasCurriculum = false;
      final scope = await verified(fixture);
      await expectLater(
        directory.assignedLessonPublishedObjectives(
          scope.school,
          scope.assigned,
          scope.selection,
          scope.opened,
          cancel: CancelToken(),
        ),
        throwsA(isA<DirectoryFailure>()),
      );
      expect(
        fixture.requests.where((r) => r.path.contains('curriculum-objectives')),
        isEmpty,
      );
    },
  );

  test(
    'absence of published objectives never opens a draft or another subject',
    () async {
      final fixture = _ObjectivesWire()..noPublication = true;
      final scope = await verified(fixture);
      expect(
        await directory.assignedLessonPublishedObjectives(
          scope.school,
          scope.assigned,
          scope.selection,
          scope.opened,
          cancel: CancelToken(),
        ),
        isNull,
      );
      expect(fixture.requests.where((r) => r.path.endsWith('/draft')), isEmpty);
      expect(fixture.requests.where((r) => r.path == _published), hasLength(1));
    },
  );
}
