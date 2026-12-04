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
const _examId = 'ec5a1921-0d45-4d30-8913-a037f1360cce';
const _result = '$_exams/$_examId/result';
const _exam = {
  'id': _examId,
  'title': 'Algebra assessment',
  'classLabel': 'Eighth class',
  'section': 'B',
  'subjectLabel': 'Algebra',
  'examOn': '2028-02-29',
  'startsAt': '09:15',
  'endsAt': '10:45',
  'room': null,
};
const _scored = {
  'version': 42,
  'status': 'SCORED',
  'points': 78.09,
  'maximumPoints': 80.5,
};

class _RawResultAdapter extends DirectoryAdapter {
  _RawResultAdapter(super.reply);
  int status = 200;
  bool contentRange = false;
  String raw =
      '{"version":42,"status":"SCORED","points":78.092e0,"maximumPoints":80.5}';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (options.path != _result) return super.fetch(options, data, cancel);
    requests.add(options);
    return ResponseBody.fromString(
      raw,
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        if (contentRange) 'Content-Range': ['bytes 0-9/100'],
      },
    );
  }
}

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

  Future<void> tapInList(
    WidgetTester tester,
    String text, [
    double step = 120,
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

  Future<void> openExams(WidgetTester tester, DirectoryAdapter adapter) async {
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
    await tapInList(tester, 'Examinations');
  }

  (int, Object?) standard(RequestOptions r) => switch (r.path) {
    _memberships => (200, [activeMember]),
    _proof => (200, {'displayName': 'Verified student'}),
    _exams => (200, [_exam]),
    _result => (200, _scored),
    _ => (404, null),
  };

  test(
    'scope and endpoint are exact; result 404 is separate from lost proof',
    () async {
      var withheld = false;
      var lostLink = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _proof when lostLink => (404, null),
          _result when withheld => (404, null),
          _ => standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final selection = (await directory.myExams(
        school,
      )).exams.single.resultSelection!;
      final scored = (await directory.myExamResult(school, selection))!;
      expect(scored.status, ExamResultStatus.scored);
      expect(scored.version, 42);
      expect(scored.points, '78.09');
      expect(scored.maximumPoints, '80.50');
      withheld = true;
      expect(await directory.myExamResult(school, selection), isNull);
      lostLink = true;
      await expectLater(
        directory.myExamResult(school, selection),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests.map((r) => r.path), [
        _proof,
        _exams,
        _proof,
        _result,
        _proof,
        _result,
        _proof,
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
    'numeric points keep exact hundredths and excessive precision fails closed',
    () async {
      final adapter = _RawResultAdapter(standard);
      dio.httpClientAdapter = adapter;
      await signIn();
      final selected = (await directory.myExams(
        school,
      )).exams.single.resultSelection!;
      for (final (rawPoints, normal) in [
        ('7809e-2', '78.09'),
        ('0', '0.00'),
        ('78.0900', '78.09'),
        ('80.499999e0', null),
        ('78.09000000000000000001', null),
        ('-0.01', null),
        ('80.51', null),
        ('"78.09"', null),
      ]) {
        adapter.raw =
            '{"maximumPoints":80.5,"status":"SCORED","notes":{"points":0},'
            '"points":$rawPoints,"version":42}';
        if (normal == null) {
          await expectLater(
            directory.myExamResult(school, selected),
            failure(DirectoryFailureKind.invalidResponse),
          );
        } else {
          expect(
            (await directory.myExamResult(school, selected))!.points,
            normal,
          );
        }
      }
      adapter.raw =
          '{"version":42,"status":"SCORED","points":1,"points":2,"maximumPoints":80.5}';
      await expectLater(
        directory.myExamResult(school, selected),
        failure(DirectoryFailureKind.invalidResponse),
      );
    },
  );

  test(
    'own released points percentages match the Web decimal boundaries',
    () async {
      final adapter = _RawResultAdapter(standard);
      dio.httpClientAdapter = adapter;
      await signIn();
      final selection = (await directory.myExams(
        school,
      )).exams.single.resultSelection!;
      for (final (rawPoints, rawMaximum, expected) in [
        ('8.1', '10', '81.00%'),
        ('0', '0.01', '0.00%'),
        ('0.01', '0.01', '100.00%'),
        ('0.01', '0.32', '3.13%'),
        ('1', '3', '33.33%'),
        ('2', '3', '66.67%'),
        ('0.01', '999999.99', '<0.01%'),
        ('999999.98', '999999.99', '>99.99%'),
        ('999999.99', '999999.99', '100.00%'),
      ]) {
        adapter.raw =
            '{"version":42,"status":"SCORED","points":$rawPoints,'
            '"maximumPoints":$rawMaximum,"gradeLabel":"A1"}';
        final result = (await directory.myExamResult(school, selection))!;
        expect(result.percentageOfExamPoints, expected);
        expect(result.gradeLabel, 'A1');
        expect(adapter.requests.last.method, 'GET');
        expect(adapter.requests.last.path, _result);
      }
    },
  );

  test('exact own result stops after the 4 KiB stream budget', () async {
    final adapter = _RawResultAdapter(standard);
    dio.httpClientAdapter = adapter;
    await signIn();
    final selection = (await directory.myExams(
      school,
    )).exams.single.resultSelection!;
    const valid =
        '{"version":42,"status":"SCORED","points":7809e-2,"maximumPoints":80.5}';
    adapter.raw = valid.padRight(4096);
    expect((await directory.myExamResult(school, selection))!.points, '78.09');
    expect(adapter.requests.last.responseType, ResponseType.stream);
    expect(adapter.requests.last.receiveDataWhenStatusError, isFalse);

    adapter.raw = valid.padRight(4097);
    final cancel = CancelToken();
    await expectLater(
      directory.myExamResult(school, selection, cancel: cancel),
      failure(DirectoryFailureKind.invalidResponse),
    );
    expect(cancel.isCancelled, isTrue);
    expect(adapter.requests.last.path, _result);
  });

  test(
    'absent and exempt are not scores, and invalid status combinations are rejected',
    () async {
      Map<String, Object?> row = {};
      final adapter = DirectoryAdapter(
        (r) => r.path == _result ? (200, row) : standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final selected = (await directory.myExams(
        school,
      )).exams.single.resultSelection!;
      row = {..._scored, 'status': 'ABSENT', 'points': null};
      final absent = (await directory.myExamResult(school, selected))!;
      expect(absent.status, ExamResultStatus.absent);
      expect(absent.points, isNull);
      expect(absent.percentageOfExamPoints, isNull);
      row = {..._scored, 'status': 'EXEMPT'}..remove('points');
      final exempt = (await directory.myExamResult(school, selected))!;
      expect(exempt.status, ExamResultStatus.exempt);
      expect(exempt.percentageOfExamPoints, isNull);
      for (final bad in [
        {..._scored, 'status': 'ABSENT'},
        {..._scored, 'status': 'WITHHELD'},
        {..._scored, 'points': null},
        {..._scored, 'maximumPoints': 0},
        {..._scored, 'maximumPoints': 1000000},
        {..._scored, 'version': 0},
      ]) {
        row = bad;
        await expectLater(
          directory.myExamResult(school, selected),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
    },
  );

  test(
    'selected exam cannot cross school, directory, or privacy epoch',
    () async {
      final adapter = DirectoryAdapter(standard);
      dio.httpClientAdapter = adapter;
      await signIn();
      final selected = (await directory.myExams(
        school,
      )).exams.single.resultSelection!;
      final denied = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.myExamResult(
          SchoolMembership.fromJson(otherMember),
          selected,
        ),
        denied,
      );
      await expectLater(
        SchoolDirectory(dio, session).myExamResult(school, selected),
        denied,
      );
      session.suspendProtectedReads();
      await expectLater(directory.myExamResult(school, selected), denied);
      expect(adapter.requests.map((r) => r.path), [_proof, _exams]);
    },
  );

  testWidgets('guardian sees schedule without a result action or request', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        _proof => (404, null),
        childrenPath => (200, [child(1)]),
        _ => standard(r),
      },
    );
    await openExams(tester, adapter);
    expect(find.text('Algebra assessment'), findsOneWidget);
    expect(find.text('View result'), findsNothing);
    expect(adapter.requests.where((r) => r.path == _result), isEmpty);
  });

  testWidgets(
    'large text: an unavailable exact result drops score and cached schedule title',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 680);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      var absent = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == _result && absent ? (404, null) : standard(r),
      );
      await openExams(tester, adapter);
      expect(adapter.requests.where((r) => r.path == _result), isEmpty);
      await tapInList(tester, 'View result');
      final points = find.text('Points: 78.09 out of 80.50').hitTestable();
      await tester.scrollUntilVisible(points, 110);
      const percentage = 'Percentage of exam points: 97.01%';
      await tester.scrollUntilVisible(find.text(percentage).hitTestable(), 110);
      expect(find.text(percentage), findsOneWidget);
      expect(find.text('Status: Scored'), findsOneWidget);
      expect(find.text('Released version: 42'), findsOneWidget);
      expect(find.text('Algebra assessment'), findsOneWidget);
      expect(find.textContaining('Your released result'), findsOneWidget);
      expect(find.text(_examId), findsNothing);
      absent = true;
      await tapInList(tester, 'Refresh result', -110);
      expect(
        find.text('No released result is available for this examination.'),
        findsOneWidget,
      );
      expect(find.text('Points: 78.09 out of 80.50'), findsNothing);
      expect(find.text(percentage), findsNothing);
      expect(find.text('Algebra assessment'), findsNothing);
      expect(find.textContaining('Your released result'), findsNothing);
      expect(find.text('Examination result'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _result), hasLength(2));
      expect(tester.takeException(), isNull);
    },
  );

  for (final ranged in [false, true]) {
    testWidgets(
      'partial own result never replaces a score; explicit retry is exact '
      '(${ranged ? 'ranged 200' : '206'})',
      (tester) async {
        final adapter = _RawResultAdapter(standard)
          ..raw =
              '{"version":42,"status":"SCORED","points":78.09,"maximumPoints":80.5}';
        Iterable<(String, String)> readsSince(int checkpoint) => adapter.requests
            .skip(checkpoint)
            .map((request) => (request.method, request.path));

        await openExams(tester, adapter);
        await tapInList(tester, 'View result');
        expect(find.text('Points: 78.09 out of 80.50'), findsOneWidget);
        expect(find.text('Released version: 42'), findsOneWidget);
        adapter.status = ranged ? 200 : 206;
        adapter.contentRange = ranged;
        adapter.raw =
            '{"version":43,"status":"SCORED","points":75.5,"maximumPoints":80.5}';
        final beforeRefresh = adapter.requests.length;
        await tapInList(tester, 'Refresh result');
        expect(readsSince(beforeRefresh), [('GET', _proof), ('GET', _result)]);
        expect(find.text('Exam result could not be verified'), findsOneWidget);
        expect(find.text('Algebra assessment'), findsNothing);
        expect(find.text('Points: 78.09 out of 80.50'), findsNothing);
        expect(find.text('Points: 75.50 out of 80.50'), findsNothing);
        expect(find.textContaining('Released version:'), findsNothing);
        expect(
          find.text('No released result is available for this examination.'),
          findsNothing,
        );

        final beforeRetry = adapter.requests.length;
        adapter
          ..status = 200
          ..contentRange = false;
        await tester.pumpAndSettle();
        expect(readsSince(beforeRetry), isEmpty);
        await tester.tap(find.text('Try again'));
        await tester.pumpAndSettle();
        expect(readsSince(beforeRetry), [('GET', _proof), ('GET', _result)]);
        expect(find.text('Algebra assessment'), findsOneWidget);
        expect(find.text('Points: 75.50 out of 80.50'), findsOneWidget);
        expect(find.text('Released version: 43'), findsOneWidget);
        expect(find.text('Points: 78.09 out of 80.50'), findsNothing);
        expect(find.text('Exam result could not be verified'), findsNothing);
        for (final read in adapter.requests.skip(beforeRefresh)) {
          expect(read.headers['Authorization'], 'Bearer access-initial');
          expect(read.headers['Cache-Control'], 'no-store');
          expect(read.queryParameters, isEmpty);
          expect(read.followRedirects, isFalse);
          expect(read.data, isNull);
        }
      },
    );
  }

  testWidgets(
    'revoked student proof is denial and does not fetch another result',
    (tester) async {
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == _proof && revoked ? (404, null) : standard(r),
      );
      await openExams(tester, adapter);
      await tapInList(tester, 'View result');
      expect(find.text('Points: 78.09 out of 80.50'), findsOneWidget);
      revoked = true;
      await tapInList(tester, 'Refresh result');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(
        find.text('No released result is available for this examination.'),
        findsNothing,
      );
      expect(find.text('Points: 78.09 out of 80.50'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _result), hasLength(1));
    },
  );

  testWidgets(
    'leaving result cancels the request and never renders a late score',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _result ? pending.future : standard(r),
      );
      await openExams(tester, adapter);
      final select = find.text('View result').hitTestable();
      await tester.scrollUntilVisible(select, 120);
      await tester.tap(select);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final request = adapter.requests.last;
      expect(request.path, _result);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(request.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _scored));
      await tester.pumpAndSettle();
      expect(find.text('Points: 78.09 out of 80.50'), findsNothing);
      expect(find.text('Algebra assessment'), findsOneWidget);
    },
  );

  testWidgets(
    'Back to the selected student exam page never switches to a guardian schedule',
    (tester) async {
      final first = List.generate(50, (i) {
        final n = i + 1;
        return {
          ..._exam,
          'id': 'a1234567-4321-4abc-8def-${n.toString().padLeft(12, '0')}',
          'title': 'Earlier assessment $n',
        };
      });
      final cursor = first.last['id'];
      var studentLinked = true;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _proof && !studentLinked) return (404, null);
        if (r.path == childrenPath) return (200, [child(1)]);
        if (r.path == _exams) {
          return (200, r.queryParameters['after'] == cursor ? [_exam] : first);
        }
        return standard(r);
      });
      await openExams(tester, adapter);
      await tapInList(tester, 'Next page', 550);
      await tapInList(tester, 'View result');
      expect(find.textContaining('78.09'), findsOneWidget);

      var before = adapter.requests.length;
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(adapter.requests.skip(before).map((r) => r.path), [_proof, _exams]);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': cursor,
      });
      expect(find.text('Return to first page'), findsOneWidget);
      expect(find.text('Algebra assessment'), findsOneWidget);
      expect(find.textContaining('78.09'), findsNothing);

      await tapInList(tester, 'View result');
      studentLinked = false;
      before = adapter.requests.length;
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(adapter.requests.skip(before).map((r) => r.path), [_proof]);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.textContaining('78.09'), findsNothing);
      expect(find.text('View linked result'), findsNothing);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      before = adapter.requests.length;
      await tapInList(tester, 'Examinations');
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _proof,
        childrenPath,
        _exams,
      ]);
      expect(adapter.requests.last.queryParameters, {'limit': 50});
      expect(find.text('View linked result'), findsWidgets);
      expect(find.text('View result'), findsNothing);
      expect(
        adapter.requests.every((r) => r.method == 'GET' && r.data == null),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('locking and resuming discards a previously visible result', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(standard);
    await openExams(tester, adapter);
    await tapInList(tester, 'View result');
    expect(find.text('Points: 78.09 out of 80.50'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Points: 78.09 out of 80.50'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Points: 78.09 out of 80.50'), findsNothing);
    expect(adapter.requests.where((r) => r.path == _result), hasLength(1));
  });
}
