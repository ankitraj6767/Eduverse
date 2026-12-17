import 'dart:async';
import 'dart:typed_data';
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
    show activeMember, otherMember, child, childrenPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _memberships = '/api/v1/me/schools';
const _proof = '/api/v1/schools/$schoolId/my-student';
const _exams = '/api/v1/schools/$schoolId/my-exams';
const _examId = '137f23e1-d23e-4cb7-bd9e-81ec88d24451';
const _examOtherId = '137f23e1-d23e-4cb7-bd9e-81ec88d24452';
final _result = '$_exams/$_examId/children/${child(1)['studentId']}/result';
const _ownResult = '$_exams/$_examId/result';
const _exam = {
  'id': _examId,
  'title': 'Synthetic geometry exam',
  'classLabel': 'Seventh class',
  'section': 'C',
  'subjectLabel': 'Geometry',
  'examOn': '2028-02-29',
  'startsAt': '09:15',
  'endsAt': '10:45',
  'room': null,
};

const _mark = {
  'version': 2,
  'status': 'SCORED',
  'points': 78.08,
  'maximumPoints': 80.5,
  'gradeLabel': 'A+',
};

class _LinkedMarkAdapter extends DirectoryAdapter {
  _LinkedMarkAdapter(super.reply);

  bool markContentRange = false;
  bool childContentRange = false;
  bool childPublicCache = false;
  bool markPublicCache = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    final reply = await super.fetch(options, data, cancel);
    if (options.path == childrenPath ||
        (options.path.contains('/children/') &&
            options.path.endsWith('/result'))) {
      reply.headers['cache-control'] = ['no-store'];
    }
    if ((markPublicCache && options.path == _result) ||
        (childPublicCache && options.path == childrenPath)) {
      reply.headers['cache-control'] = ['public, no-store'];
    }
    if (markContentRange && options.path == _result) {
      reply.headers['content-range'] = ['bytes 0-83/160'];
    }
    if (childContentRange && options.path == childrenPath) {
      reply.headers['content-range'] = ['bytes 0-12/96'];
    }
    return reply;
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(activeMember);
  final other = SchoolMembership.fromJson(otherMember);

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
    String title, [
    double step = 120,
    int maxScrolls = 50,
  ]) async {
    final button = find.text(title).hitTestable();
    await tester.scrollUntilVisible(
      button,
      step,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: maxScrolls,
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
  }

  (int, Object?) standard(RequestOptions r) => switch (r.path) {
    _memberships => (200, [activeMember]),
    _proof => (404, null),
    childrenPath => (200, [child(1), child(2)]),
    _exams => (200, [_exam]),
    _ when r.path == _result => (200, _mark),
    _ => (404, null),
  };

  test(
    'revalidates exact selected child and exam before the only result GET',
    () async {
      var renamed = false;
      final adapter = _LinkedMarkAdapter(
        (r) => switch (r.path) {
          childrenPath when renamed => (
            200,
            [
              {...child(1), 'displayName': 'Current linked name'},
              child(2),
            ],
          ),
          _ => standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final exam = (await directory.myExams(school)).exams.single;
      expect(exam.resultSelection, isNull);
      final selected = exam.guardianResultSelection!;
      final children = (await directory.guardianExamChildren(
        school,
        selected,
      )).children;
      expect(children.map((c) => c.displayName), [
        'Linked child 1',
        'Linked child 2',
      ]);
      renamed = true;
      final released = await directory.guardianExamResult(
        school,
        selected,
        children.first,
      );
      expect(released.childName, 'Current linked name');
      expect(released.result!.points, '78.08');
      expect(released.result!.maximumPoints, '80.50');
      expect(released.result!.gradeLabel, 'A+');
      final exact = adapter.requests.singleWhere((r) => r.path == _result);
      expect(exact.responseType, ResponseType.stream);
      expect(exact.receiveDataWhenStatusError, isFalse);
      expect(adapter.requests.map((r) => r.path), [
        _proof,
        childrenPath,
        _exams,
        childrenPath,
        childrenPath,
        _exams,
        _result,
        childrenPath,
      ]);
      for (final request in adapter.requests) {
        expect(request.method, 'GET');
        expect(request.headers['Authorization'], 'Bearer access-initial');
        expect(request.headers['Cache-Control'], 'no-store');
        expect(request.followRedirects, isFalse);
        expect(request.data, isNull);
      }
    },
  );

  test(
    'linked result rejects oversized UTF-8 bytes and cancels the body',
    () async {
      final adapter = _LinkedMarkAdapter(
        (r) => r.path == _result
            ? (200, {..._mark, 'unexpectedNotes': 'é' * 2100})
            : standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final selected = (await directory.myExams(
        school,
      )).exams.single.guardianResultSelection!;
      final linked = (await directory.guardianExamChildren(
        school,
        selected,
      )).children.first;
      final cancel = CancelToken();
      final before = adapter.requests.length;
      await expectLater(
        directory.guardianExamResult(school, selected, linked, cancel: cancel),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(cancel.isCancelled, isTrue);
      expect(adapter.requests.skip(before).map((r) => r.path), [
        childrenPath,
        _exams,
        _result,
      ]);
      expect(adapter.requests.last.responseType, ResponseType.stream);
    },
  );

  test(
    'matches child pages and schedule pages by opaque cursor before exact read',
    () async {
      final laterExam = {
        ..._exam,
        'id': _examOtherId,
        'title': 'Later page exam',
      };
      final earlier = List.generate(
        50,
        (i) => {
          ..._exam,
          'id': '00000000-d23e-4cb7-bd9e-${i.toString().padLeft(12, '0')}',
        },
      );
      final manyChildren = List.generate(50, (i) => child(i + 1));
      final adapter = _LinkedMarkAdapter(
        (r) => switch (r.path) {
          _proof => (404, null),
          childrenPath =>
            r.queryParameters['after'] == null
                ? (200, manyChildren)
                : (200, [child(51)]),
          _exams =>
            r.queryParameters['after'] == null
                ? (200, earlier)
                : (200, [laterExam]),
          _ when r.path.endsWith('/result') => (404, null),
          _ => (403, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final schedule = await directory.myExams(school);
      final second = await directory.myExams(school, after: schedule.next);
      final exam = second.exams.single.guardianResultSelection!;
      final linked = await directory.guardianExamChildren(school, exam);
      final next = await directory.guardianExamChildren(
        school,
        exam,
        after: linked.next,
      );
      final selectedChild = next.children.single;
      final result = await directory.guardianExamResult(
        school,
        exam,
        selectedChild,
      );
      expect(result.result, isNull);
      expect(result.examTitle, isNull);
      expect(result.childName, isNull);
      final recently = adapter.requests.reversed
          .take(3)
          .toList()
          .reversed
          .toList();
      expect(recently.map((r) => r.path), [
        childrenPath,
        _exams,
        '$_exams/$_examOtherId/children/${child(51)['studentId']}/result',
      ]);
      expect(recently.first.queryParameters['after'], child(50)['studentId']);
      expect(recently[1].queryParameters['after'], earlier.last['id']);
      expect(recently.last.queryParameters, isEmpty);
    },
  );

  test(
    'revoked exact child, removed exam, wrong school and epoch block the GET',
    () async {
      var unlinked = false;
      var withdrawn = false;
      final adapter = _LinkedMarkAdapter(
        (r) => switch (r.path) {
          childrenPath when unlinked => (200, [child(2)]),
          _exams when withdrawn => (200, []),
          _exams => (
            200,
            [
              _exam,
              {..._exam, 'id': _examOtherId},
            ],
          ),
          _ => standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final schedule = await directory.myExams(school);
      final exam = schedule.exams.first.guardianResultSelection!;
      final otherExam = schedule.exams.last.guardianResultSelection!;
      final children = await directory.guardianExamChildren(school, exam);
      final linked = children.children.first;
      final forbidden = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.guardianExamResult(school, otherExam, linked),
        forbidden,
      );
      await expectLater(
        directory.guardianExamResult(other, exam, linked),
        forbidden,
      );
      await expectLater(
        SchoolDirectory(dio, session).guardianExamResult(school, exam, linked),
        forbidden,
      );
      unlinked = true;
      await expectLater(
        directory.guardianExamResult(school, exam, linked),
        forbidden,
      );
      expect(adapter.requests.last.path, childrenPath);
      unlinked = false;
      withdrawn = true;
      await expectLater(
        directory.guardianExamResult(school, exam, linked),
        forbidden,
      );
      expect(adapter.requests.last.path, _exams);
      session.suspendProtectedReads();
      final before = adapter.requests.length;
      await expectLater(
        directory.guardianExamResult(school, exam, linked),
        forbidden,
      );
      await expectLater(
        directory.guardianExamChildren(school, exam),
        forbidden,
      );
      expect(adapter.requests.length, before);
      expect(
        adapter.requests.where((r) => r.path.endsWith('/result')),
        isEmpty,
      );
    },
  );

  testWidgets(
    'schedule has no child names or marks; explicit result checks show only one child',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 670);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      var withheld = false;
      final adapter = _LinkedMarkAdapter(
        (r) => r.path == _result && withheld ? (404, null) : standard(r),
      );
      await mount(tester, adapter);
      await tapInList(tester, 'Examinations');
      expect(find.text('Linked child 1'), findsNothing);
      expect(find.text('Points: 78.08 out of 80.50'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _result), isEmpty);
      await tapInList(tester, 'View linked result');
      expect(find.text('Choose a linked child'), findsOneWidget);
      expect(find.text('Linked child 1'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _result), isEmpty);
      await tapInList(tester, 'Linked child 1');
      final grade = find.text('Grade: A+').hitTestable();
      await tester.scrollUntilVisible(grade, 120);
      expect(find.text('Points: 78.08 out of 80.50'), findsOneWidget);
      expect(find.text('Linked child 2'), findsNothing);
      expect(find.text(_examId), findsNothing);
      expect(find.text(child(1)['studentId']!), findsNothing);
      withheld = true;
      await tapInList(tester, 'Refresh result', -120);
      expect(
        find.text('No released result is available for this examination.'),
        findsOneWidget,
      );
      expect(find.text('Grade: A+'), findsNothing);
      expect(find.textContaining('Linked child 1'), findsNothing);
      expect(find.text(_exam['title']!), findsNothing);
      expect(find.text('Linked examination result'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'guardian link revocation removes the old result without another result call',
    (tester) async {
      var revoked = false;
      final adapter = _LinkedMarkAdapter(
        (r) =>
            r.path == childrenPath && revoked ? (200, [child(2)]) : standard(r),
      );
      await mount(tester, adapter);
      await tapInList(tester, 'Examinations');
      await tapInList(tester, 'View linked result');
      await tapInList(tester, 'Linked child 1');
      expect(find.text('Grade: A+'), findsOneWidget);
      revoked = true;
      await tapInList(tester, 'Refresh result');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Grade: A+'), findsNothing);
      expect(find.textContaining('Linked child 1'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _result), hasLength(1));
    },
  );

  testWidgets(
    'late exact result 404 does not restore preflight child or exam titles',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      var refreshing = false;
      var revoked = false;
      final adapter = _LinkedMarkAdapter((r) {
        if (r.path == childrenPath && revoked) return (200, [child(2)]);
        if (r.path == _result && refreshing) return pending.future;
        return standard(r);
      });
      await mount(tester, adapter);
      await tapInList(tester, 'Examinations');
      await tapInList(tester, 'View linked result');
      await tapInList(tester, 'Linked child 1');
      expect(find.text('Grade: A+'), findsOneWidget);
      expect(find.textContaining('Linked child 1'), findsOneWidget);
      expect(find.text(_exam['title']!), findsOneWidget);

      refreshing = true;
      final refresh = find.text('Refresh result').hitTestable();
      await tester.scrollUntilVisible(refresh, -120);
      await tester.tap(refresh);
      bool refreshIssued() =>
          adapter.requests.where((r) => r.path == _result).length == 2;
      for (var i = 0; i < 25 && !refreshIssued(); i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      await tester.pump();
      final beforeDenial = adapter.requests.toList();
      expect(beforeDenial.last.path, _result);
      expect(beforeDenial.where((r) => r.path == _result), hasLength(2));
      expect(find.text('Grade: A+'), findsNothing);
      expect(find.textContaining('Linked child 1'), findsNothing);

      // The child was verified at preflight, but the API's exact result read
      // intentionally does not distinguish this late revocation from no mark.
      revoked = true;
      pending.complete((404, null));
      await tester.pumpAndSettle();
      expect(find.text('Linked examination result'), findsOneWidget);
      expect(
        find.text('No released result is available for this examination.'),
        findsOneWidget,
      );
      expect(find.textContaining('Linked child 1'), findsNothing);
      expect(find.textContaining('Linked child 2'), findsNothing);
      expect(find.text(_exam['title']!), findsNothing);
      expect(find.text('Grade: A+'), findsNothing);
      expect(adapter.requests, beforeDenial);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  for (final publicProof in [false, true]) {
    testWidgets(
      'late result 200 fails a lost or public child proof ($publicProof)',
      (tester) async {
        final pending = Completer<(int, Object?)>();
        var revoked = false;
        var refresh = false;
        final adapter = _LinkedMarkAdapter((r) {
          if (r.path == childrenPath && revoked) return (200, [child(2)]);
          if (r.path == _result && refresh) return pending.future;
          return standard(r);
        });
        await mount(tester, adapter);
        await tapInList(tester, 'Examinations');
        await tapInList(tester, 'View linked result');
        await tapInList(tester, 'Linked child 1');
        expect(find.text('Grade: A+'), findsOneWidget);

        final before = adapter.requests.length;
        refresh = true;
        final action = find.text('Refresh result').hitTestable();
        await tester.scrollUntilVisible(action, -120);
        await tester.tap(action);
        for (var i = 0; i < 25 && adapter.requests.length < before + 3; i++) {
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(adapter.requests.skip(before).map((r) => r.path), [
          childrenPath,
          _exams,
          _result,
        ]);
        expect(find.text('Grade: A+'), findsNothing);

        revoked = !publicProof;
        adapter.childPublicCache = publicProof;
        pending.complete((200, _mark));
        await tester.pumpAndSettle();
        expect(
          find.text(
            publicProof
                ? 'Linked result could not be verified'
                : 'Access no longer available',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Linked child 1'), findsNothing);
        expect(find.textContaining('Linked child 2'), findsNothing);
        expect(find.text(_exam['title']!), findsNothing);
        expect(find.textContaining('Points:'), findsNothing);
        expect(find.textContaining('Grade:'), findsNothing);
        expect(find.textContaining('Released version:'), findsNothing);
        final calls = adapter.requests.skip(before).toList();
        expect(calls.map((r) => r.path), [
          childrenPath,
          _exams,
          _result,
          childrenPath,
        ]);
        expect(calls.first.queryParameters, calls.last.queryParameters);
        expect(calls.every((r) => r.method == 'GET'), isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }

  test('cacheable result stops before final child proof', () async {
    final adapter = _LinkedMarkAdapter(standard)..markPublicCache = true;
    dio.httpClientAdapter = adapter;
    await signIn();
    final selected = (await directory.myExams(
      school,
    )).exams.single.guardianResultSelection!;
    final linked = (await directory.guardianExamChildren(
      school,
      selected,
    )).children.first;
    final before = adapter.requests.length;
    await expectLater(
      directory.guardianExamResult(school, selected, linked),
      failure(DirectoryFailureKind.invalidResponse),
    );
    expect(adapter.requests.skip(before).map((r) => r.path), [
      childrenPath,
      _exams,
      _result,
    ]);
  });

  testWidgets(
    'dual roles can choose their guardian path without showing own result controls',
    (tester) async {
      final adapter = _LinkedMarkAdapter(
        (r) => r.path == _proof
            ? (200, {'displayName': 'Synthetic dual account'})
            : standard(r),
      );
      await mount(tester, adapter);
      await tapInList(tester, 'Examinations');
      expect(find.text('View result'), findsOneWidget);
      expect(find.text('View linked result'), findsNothing);
      expect(adapter.requests.where((r) => r.path == childrenPath), isEmpty);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tapInList(tester, 'My children');
      await tapInList(tester, 'View examinations');
      expect(find.text('View result'), findsNothing);
      await tapInList(tester, 'View linked result');
      await tapInList(tester, 'Linked child 1');
      expect(find.text('Grade: A+'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _ownResult), isEmpty);
    },
  );

  testWidgets(
    'backgrounding cancels linked result and discards late response',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = _LinkedMarkAdapter(
        (r) => r.path == _result ? pending.future : standard(r),
      );
      await mount(tester, adapter);
      await tapInList(tester, 'Examinations');
      await tapInList(tester, 'View linked result');
      final openAt = adapter.requests.length;
      final selection = find.text('Linked child 1').hitTestable();
      await tester.scrollUntilVisible(selection, 130);
      await tester.tap(selection);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final request = adapter.requests.last;
      expect(request.path, _result);
      final opening = adapter.requests.skip(openAt).toList();
      expect(opening.map((r) => r.path), [childrenPath, _exams, _result]);
      // No cursor on first-page proof is legitimate, not a missing scope.
      expect(opening.first.queryParameters, {'limit': 50});
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(request.cancelToken?.isCancelled, isTrue);
      final atRelock = adapter.requests.length;
      pending.complete((200, _mark));
      await tester.pumpAndSettle();
      expect(adapter.requests, hasLength(atRelock));
      expect(find.textContaining('Released version:'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Grade: A+'), findsNothing);
      expect(find.textContaining('Linked child 1'), findsNothing);
    },
  );

  testWidgets(
    'linked refresh hides incomplete marks and accepts a complete fresh revision',
    (tester) async {
      var status = 200;
      var mark = _mark;
      final adapter = _LinkedMarkAdapter(
        (r) => r.path == _result ? (status, mark) : standard(r),
      );
      await mount(tester, adapter);
      await tapInList(tester, 'Examinations');
      await tapInList(tester, 'View linked result');
      await tapInList(tester, 'Linked child 1');
      expect(find.text('Released version: 2'), findsOneWidget);

      status = 206;
      mark = {..._mark, 'version': 3, 'points': 77.5, 'gradeLabel': 'A'};
      await tapInList(tester, 'Refresh result');
      expect(find.text('Linked result could not be verified'), findsOneWidget);
      expect(find.textContaining('Released version:'), findsNothing);
      expect(find.textContaining('Points:'), findsNothing);
      expect(find.textContaining('Linked child 1'), findsNothing);

      status = 200;
      adapter.markContentRange = true;
      await tapInList(tester, 'Try again');
      expect(find.text('Linked result could not be verified'), findsOneWidget);
      expect(find.textContaining('Released version:'), findsNothing);
      expect(find.textContaining('Grade:'), findsNothing);

      adapter.markContentRange = false;
      await tapInList(tester, 'Try again');
      expect(find.text('Released version: 3'), findsOneWidget);
      expect(find.text('Points: 77.50 out of 80.50'), findsOneWidget);
      expect(find.text('Released version: 2'), findsNothing);
      final marks = adapter.requests.where((r) => r.path.endsWith('/result'));
      expect(
        marks.map((r) => (r.method, r.path)),
        List.filled(4, ('GET', _result)),
      );
    },
  );

  test(
    'incomplete selected-child proof cannot reach a guardian result read',
    () async {
      var childStatus = 200;
      final adapter = _LinkedMarkAdapter(
        (r) => r.path == childrenPath
            ? (childStatus, [child(1), child(2)])
            : standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final selected = (await directory.myExams(
        school,
      )).exams.single.guardianResultSelection!;
      final linked = (await directory.guardianExamChildren(
        school,
        selected,
      )).children.first;

      for (final (status, ranged) in [(206, false), (200, true)]) {
        childStatus = status;
        adapter.childContentRange = ranged;
        final before = adapter.requests.length;
        await expectLater(
          directory.guardianExamResult(school, selected, linked),
          failure(DirectoryFailureKind.invalidResponse),
        );
        expect(adapter.requests.skip(before).map((r) => (r.method, r.path)), [
          ('GET', childrenPath),
        ]);
      }

      childStatus = 200;
      adapter.childContentRange = false;
      final before = adapter.requests.length;
      final recovered = await directory.guardianExamResult(
        school,
        selected,
        linked,
      );
      expect(recovered.childName, 'Linked child 1');
      expect(recovered.result!.gradeLabel, 'A+');
      expect(adapter.requests.skip(before).map((r) => (r.method, r.path)), [
        ('GET', childrenPath),
        ('GET', _exams),
        ('GET', _result),
        ('GET', childrenPath),
      ]);
    },
  );

  testWidgets(
    'guardian back restores both opaque pages with fresh reads and no result',
    (tester) async {
      final earlier = List.generate(
        50,
        (i) => {
          ..._exam,
          'id': '00000000-d23e-4cb7-bd9e-${i.toString().padLeft(12, '0')}',
          'title': 'First page exam ${i + 1}',
        },
      );
      final manyChildren = List.generate(50, (i) => child(i + 1));
      final exactResult =
          '$_exams/$_examOtherId/children/${child(51)['studentId']}/result';
      var returned = false;
      final adapter = _LinkedMarkAdapter(
        (r) => switch (r.path) {
          childrenPath => r.queryParameters['after'] == null
              ? (200, manyChildren)
              : (
                  200,
                  [
                    {
                      ...child(51),
                      if (returned) 'displayName': 'Fresh linked child',
                    },
                  ],
                ),
          _exams => r.queryParameters['after'] == null
              ? (200, earlier)
              : (
                  200,
                  [
                    {
                      ..._exam,
                      'id': _examOtherId,
                      'title': returned ? 'Fresh second page exam' : 'Later exam',
                    },
                  ],
                ),
          _ when r.path == exactResult => (200, _mark),
          _ => standard(r),
        },
      );
      await mount(tester, adapter);
      await tapInList(tester, 'Examinations');
      // The footer follows fifty full exam cards on the first page.
      await tapInList(tester, 'Next page', 120, 150);
      expect(find.text('Later exam'), findsOneWidget);
      await tapInList(tester, 'View linked result');
      await tapInList(tester, 'Next page');
      final openAt = adapter.requests.length;
      await tapInList(tester, 'Linked child 51');
      expect(find.text('Released version: 2'), findsOneWidget);
      final opened = adapter.requests.skip(openAt).toList();
      expect(opened.map((r) => r.path), [
        childrenPath,
        _exams,
        exactResult,
        childrenPath,
      ]);
      expect(opened.first.queryParameters, {
        'limit': 50,
        'after': child(50)['studentId'],
      });
      expect(opened.last.queryParameters, opened.first.queryParameters);
      expect(opened[1].queryParameters['after'], earlier.last['id']);
      expect(opened[2].queryParameters, isEmpty);
      returned = true;

      var before = adapter.requests.length;
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Fresh linked child'), findsOneWidget);
      expect(find.text('Linked child 51'), findsNothing);
      expect(find.text('Later exam'), findsNothing);
      expect(find.text('Return to first page'), findsOneWidget);
      expect(
        adapter.requests.skip(before).map(
          (r) => (r.method, r.path, r.queryParameters['after']),
        ),
        [('GET', childrenPath, child(50)['studentId'])],
      );

      before = adapter.requests.length;
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Fresh second page exam'), findsOneWidget);
      expect(find.text('View linked result'), findsOneWidget);
      expect(find.text('View result'), findsNothing);
      expect(find.text('First page exam 1'), findsNothing);
      expect(
        adapter.requests.skip(before).map(
          (r) => (r.method, r.path, r.queryParameters['after']),
        ),
        [
          ('GET', childrenPath, null),
          ('GET', _exams, earlier.last['id']),
        ],
      );
      expect(adapter.requests.where((r) => r.path == exactResult), hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'partial empty child picker cannot claim there are no active links',
    (tester) async {
      var partial = false;
      final adapter = _LinkedMarkAdapter(
        (r) => r.path == childrenPath && partial
            ? (206, <Object?>[])
            : standard(r),
      );
      await mount(tester, adapter);
      await tapInList(tester, 'Examinations');
      partial = true;
      await tapInList(tester, 'View linked result');
      expect(
        find.text('Linked children could not be verified'),
        findsOneWidget,
      );
      expect(
        find.text('No active children are linked to your account.'),
        findsNothing,
      );
      expect(find.text('Linked child 1'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _result), isEmpty);

      partial = false;
      await tapInList(tester, 'Try again');
      expect(find.text('Choose a linked child'), findsOneWidget);
      expect(find.text('Linked child 1'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _result), isEmpty);
    },
  );
}
