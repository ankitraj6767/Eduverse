import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/own_course_exam_wire.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable, Text, TextOverflow;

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
  _
      when r.path == '$_courses/${_courseId(1)}/progress' ||
          r.path == '${_childCourses(1)}/${_courseId(1)}/progress' =>
    (200, {'lessonCount': 2, 'completed': []}),
  _ => (404, null),
};

const _schoolDay = '2028-02-29';
const _exactExamTitle = 'Synthetic published examination';
const _examAction = 'Check class and subject exams';
const _neutralExam = 'Published examinations could not be verified';
const _emptyExam = 'No published examinations were returned in this schedule.';
String get _examRead => '$_courses/${_courseId(1)}/published-exams';
String _resultRead(int n) =>
    '/api/v1/schools/$schoolId/my-exams/${_examRow(n)['id']}/result';
const _checkResult = 'Check my released result for this exam';
const _retryResult = 'Check this exact result again';
const _unverifiedResult =
    'The released result could not be verified. No result is shown.';
const _missingResult = 'No released result was available when checked.';
const _releasedWire = {
  'version': 2,
  'status': 'SCORED',
  'points': 34.25,
  'maximumPoints': 40,
  'gradeLabel': 'Synthetic verified grade',
};

Map<String, Object?> _examRow([int n = 1]) => {
  'id': '90283ddb-f8a0-45b2-992d-${n.toString().padLeft(12, '0')}',
  'title': _exactExamTitle,
  'subjectLabel': 'Synthetic subject',
  'examOn': _schoolDay,
  'startsAt': '11:00',
  'endsAt': '11:40',
};

Map<String, Object?> _examWire({
  List<Map<String, Object?>>? rows,
  bool truncated = false,
}) => {
  'courseId': _courseId(1),
  'fromSchoolDay': _schoolDay,
  'exams': rows ?? [_examRow()],
  'truncated': truncated,
};

class _ExactExamAdapter extends DirectoryAdapter {
  _ExactExamAdapter(
    super.reply, {
    this.examHeaders = const {
      'content-type': ['application/json'],
      'cache-control': ['no-store'],
    },
  });

  final Map<String, List<String>> examHeaders;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (options.path != _examRead &&
        options.path != _resultRead(1) &&
        options.path != _resultRead(2)) {
      return super.fetch(options, data, cancel);
    }
    requests.add(options);
    expect(options.method, 'GET');
    expect(options.followRedirects, isFalse);
    expect(options.queryParameters, isEmpty);
    expect(options.headers['Cache-Control'], 'no-store');
    expect(options.responseType, ResponseType.stream);
    expect(data, isNull);
    final (status, result) = await reply(options);
    return ResponseBody.fromString(
      result is String
          ? result
          : result == null
          ? ''
          : jsonEncode(result),
      status,
      headers: examHeaders,
    );
  }
}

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
    'own selected course rejects a foreign or guardian selection locally',
    () async {
      final adapter = _ExactExamAdapter(_standard);
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.learningAccess(school);
      final own = (await directory.learningCourses(
        school,
        access,
      )).courses.single;
      final linked = (await directory.learningChildren(
        school,
        access,
      )).children.first;
      final linkedCourse = (await directory.learningCourses(
        school,
        access,
        child: linked,
      )).courses.single;
      final denied = failure(DirectoryFailureKind.forbidden);
      final count = adapter.requests.length;
      await expectLater(
        directory.ownCourseExamSchedule(
          school,
          access,
          linkedCourse,
          cancel: CancelToken(),
        ),
        denied,
      );
      await expectLater(
        directory.ownCourseExamSchedule(
          SchoolMembership.fromJson(otherMember),
          access,
          own,
          cancel: CancelToken(),
        ),
        denied,
      );
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).ownCourseExamSchedule(school, access, own, cancel: CancelToken()),
        denied,
      );
      await expectLater(
        directory.ownCourseExamSchedule(
          school,
          access,
          own,
          cancel: CancelToken()..cancel(),
        ),
        denied,
      );
      expect(adapter.requests, hasLength(count));
    },
  );

  test(
    'a sealed current course result rejects foreign and expired scope',
    () async {
      final adapter = _ExactExamAdapter((r) {
        if (r.path == _courses) return (200, [_course(1), _course(2)]);
        if (r.path == _examRead) return (200, _examWire());
        return _standard(r);
      });
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.learningAccess(school);
      final courses = (await directory.learningCourses(school, access)).courses;
      final exact = (await directory.ownCourseExamSchedule(
        school,
        access,
        courses.first,
        cancel: CancelToken(),
      ))!;
      final exam = exact.exams.single;
      final before = adapter.requests.length;
      final denied = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.readOwnCourseExamResult(
          school,
          access,
          courses.last,
          exact,
          exam,
          cancel: CancelToken(),
        ),
        denied,
      );
      await expectLater(
        directory.readOwnCourseExamResult(
          SchoolMembership.fromJson(otherMember),
          access,
          courses.first,
          exact,
          exam,
          cancel: CancelToken(),
        ),
        denied,
      );
      session.suspendProtectedReads();
      await expectLater(
        directory.readOwnCourseExamResult(
          school,
          access,
          courses.first,
          exact,
          exam,
          cancel: CancelToken(),
        ),
        denied,
      );
      expect(adapter.requests, hasLength(before));
    },
  );

  testWidgets('own course exam deliberately checks the exact released result', (
    tester,
  ) async {
    final first = _examRow();
    final second = {..._examRow(2), 'startsAt': '12:00', 'endsAt': '12:40'};
    const chooseSecond =
        'Check published exam 2: $_exactExamTitle, $_schoolDay, 12:00–12:40';
    var status = 200;
    var resultSeen = false;
    var rollAfterResult = false;
    var denyAfterResult = false;
    var wrongBeforeResult = false;
    Object? release = _releasedWire;
    Completer<(int, Object?)>? pending;
    final adapter = _ExactExamAdapter((r) {
      if (r.path == _student && denyAfterResult && resultSeen) {
        return (403, null);
      }
      if (r.path == _examRead) {
        return (
          200,
          wrongBeforeResult
              ? _examWire(rows: [first])
              : rollAfterResult && resultSeen
              ? {..._examWire(rows: []), 'fromSchoolDay': '2028-03-01'}
              : _examWire(rows: [first, second]),
        );
      }
      if (r.path == _resultRead(2)) {
        resultSeen = true;
        return pending?.future ?? (status, status == 404 ? null : release);
      }
      return _standard(r);
    });
    List<RequestOptions> resultReads() =>
        adapter.requests.where((r) => r.path.contains('/my-exams/')).toList();
    List<String> since(int offset) =>
        adapter.requests.skip(offset).map((r) => r.path).toList();

    await open(tester, adapter);
    await tapList(tester, 'My learning courses');
    await tapList(tester, 'Synthetic course 1');
    await tapList(tester, _examAction);
    expect(find.text(_checkResult), findsNothing);
    await tapList(tester, chooseSecond);
    expect(find.text(_exactExamTitle), findsOneWidget);
    expect(resultReads(), isEmpty);
    expect(find.text(_checkResult), findsOneWidget);
    final at = adapter.requests.length;
    await tapList(tester, _checkResult);
    expect(find.text('Points: 34.25 out of 40.00'), findsOneWidget);
    expect(find.text('Grade: Synthetic verified grade'), findsOneWidget);
    expect(find.text('Released version: 2'), findsOneWidget);
    expect(since(at), [
      _student,
      _examRead,
      _student,
      _resultRead(2),
      _student,
      _examRead,
      _student,
    ]);

    status = 404;
    final atMissing = adapter.requests.length;
    await tapList(tester, _retryResult);
    expect(find.text(_missingResult), findsOneWidget);
    expect(find.text('Grade: Synthetic verified grade'), findsNothing);
    expect(since(atMissing).where((p) => p == _examRead), hasLength(2));

    status = 206;
    await tapList(tester, _retryResult);
    expect(find.text(_unverifiedResult), findsOneWidget);
    expect(find.text(_missingResult), findsNothing);
    status = 200;
    release = {..._releasedWire, 'studentId': 'must-not-be-exposed'};
    await tapList(tester, _retryResult);
    expect(find.text(_unverifiedResult), findsOneWidget);
    expect(find.text('must-not-be-exposed'), findsNothing);
    release = _releasedWire;

    resultSeen = false;
    rollAfterResult = true;
    await tapList(tester, _retryResult);
    expect(find.text(_unverifiedResult), findsOneWidget);
    expect(find.text('Grade: Synthetic verified grade'), findsNothing);
    rollAfterResult = false;

    resultSeen = false;
    denyAfterResult = true;
    await tapList(tester, _retryResult);
    expect(find.text(_unverifiedResult), findsOneWidget);
    expect(find.text('Grade: Synthetic verified grade'), findsNothing);
    denyAfterResult = false;

    final previous = resultReads().length;
    wrongBeforeResult = true;
    await tapList(tester, _retryResult);
    expect(find.text(_unverifiedResult), findsOneWidget);
    expect(resultReads(), hasLength(previous));
    wrongBeforeResult = false;
    await tapList(tester, 'Back to the selected exam schedule');
    expect(find.text(_checkResult), findsOneWidget);
    expect(find.text('Grade: Synthetic verified grade'), findsNothing);
    expect(resultReads().every((r) => r.path == _resultRead(2)), isTrue);

    final late = Completer<(int, Object?)>();
    pending = late;
    await tapList(tester, _checkResult, settle: false);
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
    final blockedRead = resultReads().last;
    expect(adapter.requests.last, same(blockedRead));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(blockedRead.cancelToken?.isCancelled, isTrue);
    late.complete((200, _releasedWire));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Grade: Synthetic verified grade'), findsNothing);
    expect(find.text(_retryResult), findsNothing);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

  test(
    'selected learner exam requires complete private JSON and does not substitute other routes',
    () async {
      final response = _ExactExamAdapter(
        (r) => r.path == _examRead ? (200, _examWire()) : _standard(r),
      );
      dio.httpClientAdapter = response;
      await signIn();
      final access = await directory.learningAccess(school);
      final own = (await directory.learningCourses(
        school,
        access,
      )).courses.single;
      final result = await directory.ownCourseExamSchedule(
        school,
        access,
        own,
        cancel: CancelToken(),
      );
      expect(result!.exams.single.title, _exactExamTitle);
      expect(response.requests.map((r) => r.path).skip(3), [
        _student,
        _examRead,
        _student,
      ]);
      for (final (status, headers) in [
        (
          200,
          const {
            'cache-control': ['public, no-store'],
            'content-type': ['application/json'],
          },
        ),
        (
          200,
          const {
            'cache-control': ['no-store'],
            'content-type': ['text/plain'],
          },
        ),
        (
          200,
          const {
            'cache-control': ['no-store'],
            'content-type': ['application/json'],
            'content-range': ['bytes 0-20/40'],
          },
        ),
        (
          206,
          const {
            'cache-control': ['no-store'],
            'content-type': ['application/json'],
          },
        ),
      ]) {
        final invalid = _ExactExamAdapter(
          (r) => r.path == _examRead ? (status, _examWire()) : _standard(r),
          examHeaders: headers,
        );
        dio.httpClientAdapter = invalid;
        await expectLater(
          directory.ownCourseExamSchedule(
            school,
            access,
            own,
            cancel: CancelToken(),
          ),
          failure(DirectoryFailureKind.invalidResponse),
        );
        expect(invalid.requests.map((r) => r.path), [_student, _examRead]);
      }
    },
  );

  testWidgets(
    'opens one exact exam schedule, drops stale rows on refresh and retries the same course',
    (tester) async {
      var mode = 0;
      final adapter = _ExactExamAdapter((r) {
        if (r.path == _student && mode == 2) return (403, null);
        if (r.path != _examRead) return _standard(r);
        if (mode == 0) return (200, _examWire());
        if (mode == 1) {
          mode =
              2; // Access disappears before returning the positive payload to UI.
          return (200, _examWire());
        }
        if (mode == 3) return (404, null);
        return (200, _examWire(rows: []));
      });
      await open(tester, adapter);
      await tapList(tester, 'My learning courses');
      await tapList(tester, 'Synthetic course 1');
      expect(
        adapter.requests.where((r) => r.path.endsWith('/published-exams')),
        isEmpty,
      );
      await tapList(tester, _examAction);
      expect(find.text(_exactExamTitle), findsOneWidget);
      expect(find.text(_emptyExam), findsNothing);
      expect(
        adapter.requests.map((r) => r.path).skip(adapter.requests.length - 3),
        [_student, _examRead, _student],
      );
      mode = 1;
      await tapList(tester, 'Refresh published examinations');
      expect(find.text(_neutralExam), findsOneWidget);
      expect(find.text(_exactExamTitle), findsNothing);
      expect(find.text(_emptyExam), findsNothing);
      mode = 3;
      await tapList(tester, 'Retry published examinations');
      expect(find.text(_neutralExam), findsOneWidget);
      expect(find.text(_emptyExam), findsNothing);
      mode = 4;
      await tapList(tester, 'Retry published examinations');
      expect(find.text(_emptyExam), findsOneWidget);
      expect(find.text(_exactExamTitle), findsNothing);
      expect(
        adapter.requests
            .where((r) => r.path.endsWith('/published-exams'))
            .map((r) => r.path),
        List.filled(4, _examRead),
      );
      await tapList(tester, 'Back to course');
      expect(find.text('Synthetic course 1'), findsOneWidget);
    },
  );

  testWidgets(
    'same-title course exams recheck only the deliberately selected exact examination',
    (tester) async {
      final first = _examRow();
      final second = {..._examRow(2), 'startsAt': '12:00', 'endsAt': '12:40'};
      var mode = 0;
      final adapter = _ExactExamAdapter((r) {
        if (r.path == _student && mode == 4) return (403, null);
        if (r.path != _examRead) return _standard(r);
        return switch (mode) {
          1 => (200, _examWire(rows: [first])),
          2 => (206, _examWire(rows: [first, second])),
          3 => (
            200,
            _examWire(
              rows: List.generate(30, (i) => _examRow(i + 3)),
              truncated: true,
            ),
          ),
          _ => (200, _examWire(rows: [first, second])),
        };
      });
      const chooseSecond =
          'Check published exam 2: $_exactExamTitle, $_schoolDay, 12:00–12:40';
      const again = 'Check this exact exam again';
      const neutral =
          'The selected exam could not be verified. '
          'No exam details are shown.';
      const firstTime = '$_schoolDay · 11:00–11:40';
      const secondTime = '$_schoolDay · 12:00–12:40';
      List<String> since(int offset) =>
          adapter.requests.skip(offset).map((r) => r.path).toList();

      await open(tester, adapter);
      await tapList(tester, 'My learning courses');
      await tapList(tester, 'Synthetic course 1');
      expect(adapter.requests.where((r) => r.path == _examRead), isEmpty);
      await tapList(tester, _examAction);
      expect(find.text(chooseSecond), findsOneWidget);
      final selectAt = adapter.requests.length;
      await tapList(tester, chooseSecond);
      expect(find.text('Selected exam schedule check'), findsOneWidget);
      expect(find.text(_exactExamTitle), findsOneWidget);
      expect(find.text(firstTime), findsNothing);
      expect(find.text(secondTime), findsOneWidget);
      expect(since(selectAt), [_student, _examRead, _student]);

      mode = 1;
      final missingAt = adapter.requests.length;
      await tapList(tester, again);
      expect(find.text(_exactExamTitle), findsNothing);
      expect(find.text(firstTime), findsNothing);
      expect(find.text(secondTime), findsNothing);
      expect(
        find.textContaining('This does not confirm cancellation.'),
        findsOneWidget,
      );
      expect(since(missingAt), [_student, _examRead, _student]);

      mode = 2;
      final rangedAt = adapter.requests.length;
      await tapList(tester, again);
      expect(find.text(neutral), findsOneWidget);
      expect(find.text(_exactExamTitle), findsNothing);
      expect(find.text(secondTime), findsNothing);
      expect(since(rangedAt), [_student, _examRead]);

      mode = 3;
      await tapList(tester, again);
      expect(find.textContaining('among the first 30'), findsOneWidget);
      expect(
        find.textContaining('This does not confirm cancellation.'),
        findsOneWidget,
      );
      expect(find.text(_exactExamTitle), findsNothing);

      mode = 4;
      final denyAt = adapter.requests.length;
      await tapList(tester, again);
      expect(find.text(neutral), findsOneWidget);
      expect(find.text(secondTime), findsNothing);
      expect(since(denyAt), [_student]);

      mode = 0;
      final returnAt = adapter.requests.length;
      await tapList(tester, again);
      expect(find.text(secondTime), findsOneWidget);
      expect(find.text(firstTime), findsNothing);
      expect(since(returnAt), [_student, _examRead, _student]);
      expect(find.textContaining(second['id']! as String), findsNothing);
      await tapList(tester, 'Back to this course’s published exams');
      expect(find.text(chooseSecond), findsOneWidget);
      expect(find.text('Selected exam schedule check'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'late revoked learner does not see previously selected course examination',
    (tester) async {
      var activateLateDeny = false;
      var denied = false;
      final adapter = _ExactExamAdapter((r) {
        if (r.path == _student && denied) return (403, null);
        if (r.path != _examRead) return _standard(r);
        if (activateLateDeny) denied = true;
        return (200, _examWire());
      });
      await open(tester, adapter);
      await tapList(tester, 'My learning courses');
      await tapList(tester, 'Synthetic course 1');
      await tapList(tester, _examAction);
      activateLateDeny = true;
      const choose =
          'Check published exam 1: $_exactExamTitle, $_schoolDay, 11:00–11:40';
      final before = adapter.requests.length;
      await tapList(tester, choose);
      expect(
        find.text(
          'The selected exam could not be verified. '
          'No exam details are shown.',
        ),
        findsOneWidget,
      );
      expect(find.text(_exactExamTitle), findsNothing);
      expect(find.text('$_schoolDay · 11:00–11:40'), findsNothing);
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _student,
        _examRead,
        _student,
      ]);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  test(
    'exam wire accepts the closed projection and refuses invalid date, order, shape or scope',
    () {
      OwnCourseExamSchedule read(String raw) => parseOwnCourseExamSchedule(
        raw,
        courseId: _courseId(1),
        subjectLabel: 'Synthetic subject',
      );
      expect(read(jsonEncode(_examWire())).exams.single.examOn, _schoolDay);
      expect(read(jsonEncode(_examWire(rows: []))).exams, isEmpty);
      final thirty = List.generate(30, (i) => _examRow(i + 1));
      final capped = read(jsonEncode(_examWire(rows: thirty, truncated: true)));
      expect(capped.truncated, isTrue);
      expect(capped.exams, hasLength(30));
      expect(() => capped.exams.clear(), throwsUnsupportedError);
      for (final data in [
        {..._examWire(), 'courseId': _courseId(2)},
        {..._examWire(), 'fromSchoolDay': '2027-02-29'},
        _examWire(
          rows: [
            {..._examRow(), 'subjectLabel': 'Other subject'},
          ],
        ),
        _examWire(
          rows: [
            {..._examRow(), 'examOn': '2028-02-28'},
          ],
        ),
        _examWire(
          rows: [
            {..._examRow(), 'startsAt': '11:40'},
          ],
        ),
        _examWire(
          rows: [
            {..._examRow(), 'endsAt': '24:00'},
          ],
        ),
        _examWire(
          rows: [
            {..._examRow(), 'title': 'Invalid\u202e title'},
          ],
        ),
        _examWire(
          rows: [
            {..._examRow(), 'title': ''},
          ],
        ),
        _examWire(
          rows: [
            {..._examRow(), 'room': 'Not in this projection'},
          ],
        ),
        _examWire(rows: [_examRow(), _examRow()]),
        _examWire(rows: [_examRow(2), _examRow()]),
        _examWire(rows: thirty.take(29).toList(), truncated: true),
        _examWire(rows: [...thirty, _examRow(31)]),
      ]) {
        expect(() => read(jsonEncode(data)), throwsFormatException);
      }
      final canonical = jsonEncode(_examWire());
      for (final invalid in [
        '$canonical false',
        ' ${List.filled(maxOwnCourseExamWireBytes, ' ').join()}$canonical',
        canonical.replaceFirst('"truncated":false', '"truncated":0'),
        canonical.replaceFirst('"title":', '"title":"spoof","title":'),
        canonical.replaceFirst('"title":', r'"\u0074itle":"spoof","title":'),
      ]) {
        expect(() => read(invalid), throwsFormatException);
      }
    },
  );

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

  testWidgets('course browsing shows bounded published summaries without detail requests', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 680);
    tester.platformDispatcher.textScaleFactorTestValue = 1.35;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final adapter = DirectoryAdapter(_standard);
    await open(tester, adapter);
    await tapList(tester, 'My learning courses');
    expect(find.text('Synthetic subject'), findsOneWidget);
    final summary = find.text('Synthetic course summary');
    expect(summary, findsOneWidget);
    expect(tester.widget<Text>(summary).maxLines, 2);
    expect(tester.widget<Text>(summary).overflow, TextOverflow.ellipsis);
    expect(
      adapter.requests.where((r) => r.path.contains('/courses')).map((r) => r.path),
      [_courses],
    );
    await tapList(tester, 'Synthetic course 1');
    expect(adapter.requests.where((r) => r.path == ownDetail), hasLength(1));
    expect(tester.takeException(), isNull);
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
      expect(find.text('Synthetic course summary'), findsOneWidget);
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
      expect(find.text('Mark lesson complete'), findsNothing);
      expect(find.text(_examAction), findsNothing);
      expect(
        adapter.requests.where((r) => r.path.endsWith('/published-exams')),
        isEmpty,
      );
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

  test(
    'exact own or linked learner progress validates lesson count, ordering and dates',
    () async {
      final record = {
        'lessonId': _lesson(1)['id'],
        'completedOn': '2028-02-29',
      };
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _
              when r.path == '$ownDetail/progress' ||
                  r.path == '$linkedDetail/progress' =>
            (
              200,
              {
                'lessonCount': 2,
                'completed': [record],
              },
            ),
          _ => _standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.learningAccess(school);
      final course = (await directory.learningCourses(
        school,
        access,
      )).courses.single;
      final detail = await directory.learningCourseDetail(
        school,
        access,
        course,
      );
      final progress = await directory.learningProgress(school, access, detail);
      expect(progress.lessonCount, 2);
      expect(progress.completedCount, 1);
      expect(
        progress.completedOn(detail.lessons.first),
        DateTime.utc(2028, 2, 29),
      );
      expect(progress.completedOn(detail.lessons.last), isNull);
      final linked = (await directory.learningChildren(
        school,
        access,
      )).children.first;
      final linkedCourse = (await directory.learningCourses(
        school,
        access,
        child: linked,
      )).courses.single;
      final linkedLessons = await directory.learningCourseDetail(
        school,
        access,
        linkedCourse,
        child: linked,
      );
      final linkedProgress = await directory.learningProgress(
        school,
        access,
        linkedLessons,
        child: linked,
      );
      expect(linkedProgress.completedCount, 1);
      expect(
        adapter.requests
            .where((r) => r.path.endsWith('/progress'))
            .map((r) => r.path),
        ['$ownDetail/progress', '$linkedDetail/progress'],
      );
      expect(adapter.requests[adapter.requests.length - 2].path, childrenPath);
      for (final wire in [
        {
          'lessonCount': 1,
          'completed': [record],
        },
        {
          'lessonCount': 2,
          'completed': [record, record],
        },
        {
          'lessonCount': 2,
          'completed': [
            {...record, 'lessonId': _subject},
          ],
        },
        {
          'lessonCount': 2,
          'completed': [
            {...record, 'completedOn': '2027-02-29'},
          ],
        },
        {
          'lessonCount': 2,
          'completed': [
            {...record, 'lessonId': _lesson(2)['id']},
            record,
          ],
        },
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == '$ownDetail/progress' ? (200, wire) : _standard(r),
        );
        await expectLater(
          directory.learningProgress(school, access, detail),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
    },
  );

  test(
    'write uses exactly own published lesson after fresh proof and no body',
    () async {
      final path = '$ownDetail/lessons/${_lesson(1)['id']}/completion';
      final adapter = DirectoryAdapter(
        (r) => r.path == path
            ? (200, {'lessonId': _lesson(1)['id'], 'completedOn': '2028-02-29'})
            : _standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.learningAccess(school);
      final course = (await directory.learningCourses(
        school,
        access,
      )).courses.single;
      final detail = await directory.learningCourseDetail(
        school,
        access,
        course,
      );
      await directory.completeLearningLesson(
        school,
        access,
        detail,
        detail.lessons.first,
        cancel: CancelToken(),
      );
      expect(
        adapter.requests.skip(adapter.requests.length - 2).map((r) => r.path),
        [_student, path],
      );
      final request = adapter.requests.last;
      expect(request.method, 'PUT');
      expect(request.data, isNull);
      expect(request.followRedirects, isFalse);
      expect(request.headers['Cache-Control'], 'no-store');
    },
  );

  test(
    'linked detail, forged lesson from another detail and old privacy epoch are refused locally',
    () async {
      final adapter = DirectoryAdapter(_standard);
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.learningAccess(school);
      final own = (await directory.learningCourses(
        school,
        access,
      )).courses.single;
      final ownLessons = await directory.learningCourseDetail(
        school,
        access,
        own,
      );
      final linked = (await directory.learningChildren(
        school,
        access,
      )).children.first;
      final linkedCourse = (await directory.learningCourses(
        school,
        access,
        child: linked,
      )).courses.single;
      final linkedLessons = await directory.learningCourseDetail(
        school,
        access,
        linkedCourse,
        child: linked,
      );
      final count = adapter.requests.length;
      final deny = throwsA(
        isA<LearningCompletionFailure>().having(
          (err) => err.issue,
          'issue',
          LearningCompletionIssue.denied,
        ),
      );
      await expectLater(
        directory.completeLearningLesson(
          school,
          access,
          linkedLessons,
          linkedLessons.lessons.first,
          cancel: CancelToken(),
        ),
        deny,
      );
      await expectLater(
        directory.completeLearningLesson(
          school,
          access,
          ownLessons,
          linkedLessons.lessons.first,
          cancel: CancelToken(),
        ),
        deny,
      );
      await expectLater(
        directory.learningProgress(school, access, ownLessons, child: linked),
        failure(DirectoryFailureKind.forbidden),
      );
      session.suspendProtectedReads();
      await expectLater(
        directory.completeLearningLesson(
          school,
          access,
          ownLessons,
          ownLessons.lessons.first,
          cancel: CancelToken(),
        ),
        deny,
      );
      expect(adapter.requests.length, count);
    },
  );

  test(
    'link revocation during preflight or 401/403/malformed write never replay a completion',
    () async {
      var status = 401;
      var loseLink = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _student && loseLink) return (404, null);
        if (r.method == 'PUT') {
          return (status, {'lessonId': _subject, 'completedOn': '2028-02-29'});
        }
        return _standard(r);
      });
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.learningAccess(school);
      final own = (await directory.learningCourses(
        school,
        access,
      )).courses.single;
      final detail = await directory.learningCourseDetail(school, access, own);
      Matcher issue(LearningCompletionIssue problem) => throwsA(
        isA<LearningCompletionFailure>().having(
          (err) => err.issue,
          'issue',
          problem,
        ),
      );
      Future<void> attempt() => directory.completeLearningLesson(
        school,
        access,
        detail,
        detail.lessons.first,
        cancel: CancelToken(),
      );
      loseLink = true;
      await expectLater(attempt(), issue(LearningCompletionIssue.denied));
      expect(adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
      loseLink = false;
      for (final (code, result) in [
        (401, LearningCompletionIssue.signedOut),
        (403, LearningCompletionIssue.denied),
        (404, LearningCompletionIssue.denied),
        (503, LearningCompletionIssue.unconfirmed),
        (200, LearningCompletionIssue.unconfirmed),
      ]) {
        status = code;
        final count = adapter.requests.where((r) => r.method == 'PUT').length;
        await expectLater(attempt(), issue(result));
        expect(
          adapter.requests.where((r) => r.method == 'PUT').length,
          count + 1,
        );
      }
    },
  );

  testWidgets(
    'own button does not update progress until authoritative reload finishes',
    (tester) async {
      var sent = false;
      final waiting = Completer<(int, Object?)>();
      final receipt = {
        'lessonId': _lesson(1)['id'],
        'completedOn': '2028-02-29',
      };
      final adapter = DirectoryAdapter((r) {
        if (r.method == 'PUT') {
          sent = true;
          return (200, receipt);
        }
        if (r.path == '$ownDetail/progress' && sent) return waiting.future;
        return _standard(r);
      });
      await open(tester, adapter);
      await tapList(tester, 'My learning courses');
      await tapList(tester, 'Synthetic course 1');
      expect(find.text('0 of 2 lessons completed'), findsOneWidget);
      await tapList(tester, 'Lesson 1: Synthetic lesson 1');
      expect(adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
      await tapList(tester, 'Mark lesson complete', settle: false);
      await tester.pump();
      for (var i = 0; i < 7; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(sent, isTrue);
      expect(adapter.requests.last.path, '$ownDetail/progress');
      expect(find.text('1 of 2 lessons completed'), findsNothing);
      waiting.complete((
        200,
        {
          'lessonCount': 2,
          'completed': [receipt],
        },
      ));
      await tester.pumpAndSettle();
      expect(find.text('1 of 2 lessons completed'), findsOneWidget);
      expect(
        find.textContaining('February 29, 2028 (school date)'),
        findsOneWidget,
      );
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
    },
  );

  testWidgets(
    'own published lessons can be read after a progress outage, by explicit fresh read',
    (tester) async {
      final waiting = Completer<(int, Object?)>();
      var detailReads = 0;
      final adapter = DirectoryAdapter((r) {
        if (r.path == ownDetail && ++detailReads == 2) return waiting.future;
        if (r.path == '$ownDetail/progress') return (503, null);
        return _standard(r);
      });
      await open(tester, adapter);
      await tapList(tester, 'My learning courses');
      await tapList(tester, 'Synthetic course 1');

      expect(detailReads, 1);
      expect(find.text('Course progress is unavailable'), findsOneWidget);
      expect(find.text('Lesson 1: Synthetic lesson 1'), findsNothing);
      expect(find.text(_lessonBody), findsNothing);
      final recoveryStart = adapter.requests.length;
      await tapList(tester, 'Read published lessons', settle: false);
      for (var i = 0; i < 7; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(detailReads, 2);
      expect(find.text('Lesson 1: Synthetic lesson 1'), findsNothing);
      expect(find.text(_lessonBody), findsNothing);
      waiting.complete((200, _detail()));
      await tester.pumpAndSettle();

      expect(
        find.text('Read-only lessons. Completion status is unknown.'),
        findsOneWidget,
      );
      await tapList(tester, 'Lesson 1: Synthetic lesson 1');
      expect(find.text(_lessonBody), findsOneWidget);
      expect(find.text('Not completed'), findsNothing);
      expect(find.text('Mark lesson complete'), findsNothing);
      expect(find.text('View course quizzes'), findsNothing);
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      expect(adapter.requests.skip(recoveryStart).map((r) => r.path), [
        _student,
        ownDetail,
        _student,
        _cap,
      ]);
    },
  );

  testWidgets(
    'normal own course progress opens read-only focus and returns to fresh progress',
    (tester) async {
      var completedElsewhere = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == '$ownDetail/progress' && completedElsewhere) {
          return (
            200,
            {
              'lessonCount': 2,
              'completed': [
                {'lessonId': _lesson(1)['id'], 'completedOn': '2028-02-29'},
              ],
            },
          );
        }
        return _standard(r);
      });
      await open(tester, adapter);
      await tapList(tester, 'My learning courses');
      await tapList(tester, 'Synthetic course 1');
      expect(find.text('0 of 2 lessons completed'), findsOneWidget);
      expect(find.text('Read published lessons'), findsNothing);
      await tapList(tester, 'Lesson 1: Synthetic lesson 1');

      final before = adapter.requests.length;
      await tapList(tester, 'Open focused lesson reader');
      expect(
        find.text('Read-only lesson. Reading does not change completion.'),
        findsOneWidget,
      );
      expect(find.text('Mark lesson complete'), findsNothing);
      expect(find.text(_lessonBody), findsOneWidget);
      expect(find.text('Second lesson body'), findsNothing);

      await tapList(tester, 'Next lesson');
      expect(find.text(_lessonBody), findsNothing);
      expect(find.text('Second lesson body'), findsOneWidget);
      expect(adapter.requests.skip(before).map((r) => r.path), [
        for (var read = 0; read < 2; read++) ...[
          _student,
          ownDetail,
          _student,
          _cap,
        ],
      ]);

      completedElsewhere = true;
      await tapList(tester, 'Back to course progress');
      expect(find.text('1 of 2 lessons completed'), findsOneWidget);
      expect(find.text('Second lesson body'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path == '$ownDetail/progress'),
        hasLength(2),
      );
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'next lesson needs an explicit own read and freshly matched published content',
    (tester) async {
      final lookup = '$ownDetail/first-unmarked-lesson';
      var status = 206;
      var ranged = false;
      var denyFreshCourse = false;
      var candidate = <String, Object?>{
        'state': 'FIRST_NOT_MARKED',
        'lessonId': _lesson(2)['id'],
        'position': 2,
      };
      final adapter = DirectoryAdapter((r) {
        if (r.path == lookup) return (status, candidate);
        if (r.path == ownDetail && denyFreshCourse) return (404, null);
        return _standard(r);
      });
      dio.interceptors.add(
        InterceptorsWrapper(
          onResponse: (response, handler) {
            if (ranged && response.requestOptions.path == lookup) {
              response.headers.set('Content-Range', 'items 0-0/2');
            }
            handler.next(response);
          },
        ),
      );

      await open(tester, adapter);
      await tapList(tester, 'My learning courses');
      await tapList(tester, 'Synthetic course 1');
      expect(adapter.requests.where((r) => r.path == lookup), isEmpty);

      var start = adapter.requests.length;
      await tapList(tester, 'Find next lesson');
      expect(find.text('Next lesson could not be verified'), findsOneWidget);
      expect(find.text('Second lesson body'), findsNothing);
      expect(adapter.requests.skip(start).map((r) => r.path), [
        _student,
        lookup,
      ]);

      status = 200;
      ranged = true;
      start = adapter.requests.length;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Next lesson could not be verified'), findsOneWidget);
      expect(find.text('Second lesson body'), findsNothing);
      expect(adapter.requests.skip(start).map((r) => r.path), [
        _student,
        lookup,
      ]);

      ranged = false;
      candidate = {...candidate, 'position': 1};
      final verified = [_student, lookup, _student, ownDetail, _student, _cap];
      start = adapter.requests.length;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Next lesson could not be verified'), findsOneWidget);
      expect(find.text(_lessonBody), findsNothing);
      expect(find.text('Second lesson body'), findsNothing);
      expect(adapter.requests.skip(start).map((r) => r.path), verified);

      candidate = {...candidate, 'position': 2};
      start = adapter.requests.length;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Lesson 2: Synthetic lesson 2'), findsOneWidget);
      expect(find.text('Second lesson body'), findsOneWidget);
      expect(find.text(_lessonBody), findsNothing);
      expect(find.text('Mark lesson complete'), findsNothing);
      expect(find.text('View course quizzes'), findsNothing);
      expect(adapter.requests.skip(start).map((r) => r.path), verified);

      await tester.tap(find.text('Back to course progress'));
      await tester.pumpAndSettle();
      expect(adapter.requests.where((r) => r.path == lookup), hasLength(4));

      candidate = {
        'state': 'ALL_MARKED_COMPLETE',
        'lessonId': null,
        'position': null,
      };
      start = adapter.requests.length;
      await tapList(tester, 'Find next lesson');
      expect(find.text('All lessons are marked complete'), findsOneWidget);
      expect(find.text('Second lesson body'), findsNothing);
      expect(adapter.requests.skip(start).map((r) => r.path), verified);

      await tester.tap(find.text('Back to course progress'));
      await tester.pumpAndSettle();
      candidate = {
        'state': 'FIRST_NOT_MARKED',
        'lessonId': _lesson(2)['id'],
        'position': 2,
      };
      denyFreshCourse = true;
      start = adapter.requests.length;
      await tapList(tester, 'Find next lesson');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Second lesson body'), findsNothing);
      expect(find.text('All lessons are marked complete'), findsNothing);
      expect(adapter.requests.skip(start).map((r) => r.path), verified.take(4));
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      expect(
        adapter.requests.where((r) => r.path.contains('/children/')),
        isEmpty,
      );
    },
  );

  testWidgets(
    'small-screen learner can open the focused reader before a long lesson',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final body = List.filled(
        64,
        'Synthetic reading passage about observing rainfall and recording evidence.',
      ).join('\n\n');
      final lessonBody = '$body\n\nFinal synthetic reading paragraph.';
      final adapter = DirectoryAdapter((request) {
        if (request.path == ownDetail) {
          return (
            200,
            {
              ..._detail(),
              'lessons': [
                {..._lesson(1), 'body': lessonBody},
                _lesson(2),
              ],
            },
          );
        }
        if (request.path == '$ownDetail/progress') return (503, null);
        return _standard(request);
      });
      await open(tester, adapter);
      await tapList(tester, 'My learning courses');
      await tapList(tester, 'Synthetic course 1');
      await tapList(tester, 'Read published lessons');
      await tapList(tester, 'Lesson 1: Synthetic lesson 1');

      final cta = find.text('Open focused lesson reader').hitTestable();
      expect(cta, findsOneWidget);
      final before = adapter.requests.length;
      await tester.tap(cta);
      await tester.pumpAndSettle();

      final paragraph = find.text(lessonBody);
      final viewport = find.byType(Scrollable).first;
      expect(paragraph, findsOneWidget);
      expect(find.text('Next lesson').hitTestable(), findsOneWidget);
      expect(find.text('Second lesson body'), findsNothing);
      final position = Scrollable.of(tester.element(paragraph)).position;
      expect(position.maxScrollExtent, greaterThan(position.viewportDimension));
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      final bottom = tester.getRect(paragraph).bottom;
      final bounds = tester.getRect(viewport);
      expect(bottom, greaterThan(bounds.top));
      expect(bottom, lessThanOrEqualTo(bounds.bottom));
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _student,
        ownDetail,
        _student,
        _cap,
      ]);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  for (final back in ['explicit', 'app bar', 'system']) {
    testWidgets(
      'own focused published lesson rechecks each move ($back Back)',
      (tester) async {
        var detailReads = 0;
        final adapter = DirectoryAdapter((r) {
          if (r.path == ownDetail) detailReads++;
          if (r.path == '$ownDetail/progress') return (503, null);
          return _standard(r);
        });
        await open(tester, adapter);
        await tapList(tester, 'My learning courses');
        await tapList(tester, 'Synthetic course 1');
        await tapList(tester, 'Read published lessons');
        final before = adapter.requests.length;
        await tapList(tester, 'Lesson 1: Synthetic lesson 1');
        await tapList(tester, 'Open focused lesson reader');
        expect(detailReads, 3);
        expect(find.text(_lessonBody), findsOneWidget);
        expect(find.text('Second lesson body'), findsNothing);
        expect(find.text('Previous lesson'), findsNothing);
        expect(find.text('Mark lesson complete'), findsNothing);
        expect(find.text('View course quizzes'), findsNothing);

        await tapList(tester, 'Next lesson');
        expect(detailReads, 4);
        expect(find.text(_lessonBody), findsNothing);
        expect(find.text('Second lesson body'), findsOneWidget);
        expect(find.text('Next lesson'), findsNothing);

        if (back == 'system') {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        } else if (back == 'app bar') {
          await tester.tap(find.byTooltip('Back'));
          await tester.pumpAndSettle();
        } else {
          await tapList(tester, 'Back to published lessons');
        }
        expect(detailReads, 5);
        expect(
          find.text('Read-only lessons. Completion status is unknown.'),
          findsOneWidget,
        );
        expect(find.text(_lessonBody), findsNothing);
        expect(find.text('Second lesson body'), findsNothing);
        expect(adapter.requests.skip(before).map((r) => r.path), [
          for (var read = 0; read < 3; read++) ...[
            _student,
            ownDetail,
            _student,
            _cap,
          ],
        ]);
        expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      },
    );
  }

  testWidgets(
    'focused lesson movement never reveals old or newly denied content',
    (tester) async {
      var detailReads = 0;
      final adapter = DirectoryAdapter((r) {
        if (r.path == ownDetail && ++detailReads == 4) return (404, null);
        if (r.path == '$ownDetail/progress') return (503, null);
        return _standard(r);
      });
      await open(tester, adapter);
      await tapList(tester, 'My learning courses');
      await tapList(tester, 'Synthetic course 1');
      await tapList(tester, 'Read published lessons');
      await tapList(tester, 'Lesson 1: Synthetic lesson 1');
      await tapList(tester, 'Open focused lesson reader');
      expect(find.text(_lessonBody), findsOneWidget);

      final before = adapter.requests.length;
      await tapList(tester, 'Next lesson');
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _student,
        ownDetail,
      ]);
      expect(find.text(_lessonBody), findsNothing);
      expect(find.text('Second lesson body'), findsNothing);
      expect(find.text('Previous lesson'), findsNothing);
      expect(find.text('Next lesson'), findsNothing);
      expect(find.text('Mark lesson complete'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  for (final blockedBy in ['partial', 'new revision', 'removed own link']) {
    testWidgets(
      'own lesson recovery refuses $blockedBy rather than using the old release',
      (tester) async {
        var detailReads = 0;
        final adapter = DirectoryAdapter((r) {
          if (r.path == '$ownDetail/progress') return (503, null);
          if (r.path == ownDetail && ++detailReads == 2) {
            if (blockedBy == 'partial') return (206, _detail());
            if (blockedBy == 'new revision') {
              return (
                200,
                {
                  ..._detail(),
                  'course': {..._course(1), 'revision': 4},
                },
              );
            }
          }
          if (r.path == _student &&
              detailReads == 2 &&
              blockedBy == 'removed own link') {
            return (404, null);
          }
          return _standard(r);
        });
        await open(tester, adapter);
        await tapList(tester, 'My learning courses');
        await tapList(tester, 'Synthetic course 1');
        await tapList(tester, 'Read published lessons');

        expect(detailReads, 2);
        expect(find.text('Lesson 1: Synthetic lesson 1'), findsNothing);
        expect(find.text(_lessonBody), findsNothing);
        expect(find.text('Not completed'), findsNothing);
        expect(find.text('Mark lesson complete'), findsNothing);
        expect(find.text('View course quizzes'), findsNothing);
        expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
        expect(
          adapter.requests.where((r) => r.path == '$ownDetail/progress'),
          hasLength(1),
        );
      },
    );
  }

  testWidgets(
    'explicit progress denial does not offer the own lesson recovery',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == '$ownDetail/progress' ? (403, null) : _standard(r),
      );
      await open(tester, adapter);
      await tapList(tester, 'My learning courses');
      await tapList(tester, 'Synthetic course 1');

      expect(find.text('Read published lessons'), findsNothing);
      expect(find.text('Lesson 1: Synthetic lesson 1'), findsNothing);
      expect(find.text(_lessonBody), findsNothing);
      expect(adapter.requests.where((r) => r.path == ownDetail), hasLength(1));
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    },
  );

  testWidgets(
    'linked child shows school progress without any completion action',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == '$linkedDetail/progress'
            ? (
                200,
                {
                  'lessonCount': 2,
                  'completed': [
                    {'lessonId': _lesson(1)['id'], 'completedOn': '2028-02-29'},
                  ],
                },
              )
            : _standard(r),
      );
      await open(tester, adapter);
      await tapList(tester, 'Linked learning courses');
      await tapList(tester, 'Linked child 1');
      await tapList(tester, 'Synthetic course 1');
      expect(find.text('1 of 2 lessons completed'), findsOneWidget);
      await tapList(tester, 'Lesson 2: Synthetic lesson 2');
      expect(find.text('Mark lesson complete'), findsNothing);
      expect(find.text('Open focused lesson reader'), findsNothing);
      expect(find.text('Find next lesson'), findsNothing);
      expect(
        adapter.requests.where(
          (r) => r.path.endsWith('/first-unmarked-lesson'),
        ),
        isEmpty,
      );
      expect(adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
    },
  );

  testWidgets(
    'unconfirmed save shows verify-only refresh and does not replay',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.method == 'PUT' ? (503, null) : _standard(r),
      );
      await open(tester, adapter);
      await tapList(tester, 'My learning courses');
      await tapList(tester, 'Synthetic course 1');
      await tapList(tester, 'Lesson 1: Synthetic lesson 1');
      await tapList(tester, 'Mark lesson complete');
      expect(
        find.text('Lesson completion could not be confirmed'),
        findsOneWidget,
      );
      expect(find.text('Mark lesson complete'), findsNothing);
      expect(find.text('0 of 2 lessons completed'), findsNothing);
      await tapList(tester, 'Refresh course');
      expect(find.text('0 of 2 lessons completed'), findsOneWidget);
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
    },
  );

  testWidgets(
    'app lock cancels in-flight completion and ignores late response without replay',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.method == 'PUT' ? pending.future : _standard(r),
      );
      await open(tester, adapter);
      await tapList(tester, 'My learning courses');
      await tapList(tester, 'Synthetic course 1');
      await tapList(tester, 'Lesson 1: Synthetic lesson 1');
      await tapList(tester, 'Mark lesson complete', settle: false);
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final request = adapter.requests.last;
      expect(request.method, 'PUT');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(request.cancelToken?.isCancelled, isTrue);
      pending.complete((
        200,
        {'lessonId': _lesson(1)['id'], 'completedOn': '2028-02-29'},
      ));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Synthetic course 1'), findsNothing);
      expect(find.text('1 of 2 lessons completed'), findsNothing);
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
      expect(
        adapter.requests.where((r) => r.path == '$ownDetail/progress'),
        hasLength(1),
      );
    },
  );
}
