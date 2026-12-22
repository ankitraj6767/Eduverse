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
import 'package:material_ui/material_ui.dart' show Scrollable;

import 'my_children_test.dart'
    show activeMember, anotherSchoolId, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _label = 'School examination schedule';
const _aList = '/api/v1/schools/$schoolId/exam-sessions';
const _bList = '/api/v1/schools/$anotherSchoolId/exam-sessions';
final _a = {
  ...activeMember,
  'permissions': ['exams.read'],
};
final _b = {
  ...otherMember,
  'permissions': ['exams.manage'],
};
final _unrelated = {
  ...activeMember,
  'permissions': ['transport.routes.assigned', 'exams.marks.enter'],
};

Map<String, Object?> _exam(
  int i, {
  String? title,
  String state = 'DRAFT',
  String? room,
}) => {
  'id': 'abcd2345-0000-4000-8000-${i.toString().padLeft(12, '0')}',
  'yearId': 'abcd2345-0000-4000-8000-000000000100',
  'termId': 'abcd2345-0000-4000-8000-000000000101',
  'classId': 'abcd2345-0000-4000-8000-000000000102',
  'subjectId': 'abcd2345-0000-4000-8000-000000000103',
  'classLabel': 'Grade Five',
  'section': 'B',
  'subjectLabel': 'Mathematics',
  'title': title ?? 'Exam session $i',
  'examOn': '2028-02-29',
  'startsAt': '00:05',
  'endsAt': '01:10',
  'room': room,
  'state': state,
  'revision': 2,
};

class _Raw extends DirectoryAdapter {
  _Raw(this.raw, super.reply);
  final String? Function(RequestOptions) raw;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    final text = raw(request);
    if (text == null) return super.fetch(request, data, cancel);
    requests.add(request);
    return ResponseBody.fromString(
      text,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

class _ExamMutationWire extends DirectoryAdapter {
  _ExamMutationWire() : super((_) => (404, null));
  Map<String, Object?> row = _exam(1);
  bool manage = true, routeAvailable = true, lose = false, changedReceipt = false;
  final writes = <RequestOptions>[];
  String get exact => '$_aList/${row['id']}';
  @override
  Future<ResponseBody> fetch(RequestOptions request, Stream<Uint8List>? data, Future<void>? cancel) async {
    requests.add(request);
    ResponseBody response(Object? body, [int status = 200]) => ResponseBody.fromString(jsonEncode(body), status,
        headers: {'content-type': ['application/json'], 'cache-control': ['no-store']});
    if (request.path == membershipPath) return response([{...activeMember, 'permissions': [manage ? 'exams.manage' : 'exams.read']}]);
    if (request.path == _aList) return response([row]);
    if (request.path == exact) return routeAvailable ? response(row) : response(null, 404);
    if (request.path == '$exact/state' && request.method == 'PUT') {
      writes.add(request);
      final body = request.data as Map<String, Object?>;
      expect(body['expectedRevision'], row['revision']);
      row = {...row, 'state': body['state'], 'revision': (row['revision']! as int) + 1};
      if (lose) return response(null, 503);
      if (changedReceipt) return response({...row, 'title': 'Contradictory session'});
      return response(row);
    }
    return response(null, 404);
  }
}

void main() {
  late Dio dio;
  late WorkspaceSession session;
  late SchoolDirectory directory;
  final a = SchoolMembership.fromJson(_a);
  final b = SchoolMembership.fromJson(_b);

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> signIn(DirectoryAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
  }

  Future<void> mount(WidgetTester tester, DirectoryAdapter adapter) async {
    await signIn(adapter);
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
  }

  Future<void> open(
    WidgetTester tester,
    String school, {
    bool settle = true,
  }) async {
    await tester.tap(find.text(school));
    await tester.pumpAndSettle();
    final entry = find.text(_label).hitTestable();
    await tester.scrollUntilVisible(
      entry,
      190,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(entry);
    await tester.pump();
    if (settle) await tester.pumpAndSettle();
  }

  test(
    'fresh school grant and exact opaque cursor gate UUID-ordered schedule pages',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [_a, _b]),
          _aList =>
            r.queryParameters['after'] == null
                ? (200, List.generate(15, (i) => _exam(i + 1)))
                : (200, [_exam(16, state: 'CANCELLED')..remove('room')]),
          _bList => (200, [_exam(50, state: 'PUBLISHED')]),
          _ => (404, null),
        },
      );
      await signIn(adapter);
      final first = await directory.staffExamSchedule(a, cancel: CancelToken());
      expect(first.rows, hasLength(15));
      expect(first.rows.first.examOn, DateTime.utc(2028, 2, 29));
      expect(first.rows.first.startsAt, '00:05');
      expect(first.rows.first.state, StaffExamScheduleState.draft);
      expect(first.next, isNotNull);
      for (final wrong in [b, SchoolMembership.fromJson(_a)]) {
        await expectLater(
          directory.staffExamSchedule(
            wrong,
            after: first.next,
            cancel: CancelToken(),
          ),
          failure(DirectoryFailureKind.forbidden),
        );
      }
      final second = await directory.staffExamSchedule(
        a,
        after: first.next,
        cancel: CancelToken(),
      );
      expect(second.rows.single.state, StaffExamScheduleState.cancelled);
      expect(second.rows.single.room, isNull);
      expect(second.next, isNull);
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        _aList,
        membershipPath,
        _aList,
      ]);
      expect(adapter.requests.last.queryParameters, {
        'limit': 15,
        'after': _exam(15)['id'],
      });
      expect(
        (await directory.staffExamSchedule(
          b,
          cancel: CancelToken(),
        )).rows.single.state,
        StaffExamScheduleState.published,
      );
      for (final r in adapter.requests) {
        expect(r.method, 'GET');
        expect(r.followRedirects, isFalse);
        expect(r.headers['Cache-Control'], 'no-store');
        expect(r.headers['Authorization'], 'Bearer access-initial');
        expect(r.data, isNull);
      }
    },
  );

  test('15 maximum UTF-16 rows fit even with fully escaped UTF-8 JSON', () async {
    String escaped(String value) =>
        '"${value.codeUnits.map((c) => '\\u${c.toRadixString(16).padLeft(4, '0')}').join()}"';
    final max = <String>[];
    for (var i = 1; i <= 15; i++) {
      final record = {
        ..._exam(i),
        'classLabel': '書' * 100,
        'section': '書' * 80,
        'subjectLabel': '書' * 100,
        'title': '書' * 140,
        'room': '書' * 100,
        'revision': 9007199254740991,
      };
      max.add(
        "{${record.entries.map((e) {
          final value = e.value;
          return "${escaped(e.key)}:${value is String ? escaped(value) : value}";
        }).join(',')}}",
      );
    }
    final wire = "[${max.join(',')}]";
    expect(wire.length, greaterThan(64 * 1024));
    expect(wire.length, lessThan(96 * 1024));
    final adapter = _Raw(
      (r) => r.path == _aList ? wire : null,
      (r) => r.path == membershipPath ? (200, [_a]) : (404, null),
    );
    await signIn(adapter);
    final page = await directory.staffExamSchedule(a, cancel: CancelToken());
    expect(page.rows, hasLength(15));
    expect(page.rows.last.title, '書' * 140);
    expect(page.next, isNotNull);
  });

  test(
    'other staff and stale effective grants cannot probe; server disabled is not empty',
    () async {
      var stale = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [stale ? _unrelated : _a]),
          _aList => (403, null),
          _ => (404, null),
        },
      );
      await signIn(adapter);
      final restricted = SchoolMembership.fromJson(_unrelated);
      final denied = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.staffExamSchedule(restricted, cancel: CancelToken()),
        denied,
      );
      expect(adapter.requests, isEmpty);
      await expectLater(
        directory.staffExamSchedule(a, cancel: CancelToken()),
        denied,
      );
      stale = true;
      await expectLater(
        directory.staffExamSchedule(a, cancel: CancelToken()),
        denied,
      );
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        _aList,
        membershipPath,
      ]);
    },
  );

  test(
    'malformed scheduling shapes, duplicate key and oversize fail closed',
    () async {
      Object body = [];
      String? raw;
      final adapter = _Raw(
        (r) => r.path == _aList ? raw : null,
        (r) => switch (r.path) {
          membershipPath => (200, [_a]),
          _aList => (200, body),
          _ => (404, null),
        },
      );
      await signIn(adapter);
      Future<StaffExamSchedulePage> read(CancelToken cancel) =>
          directory.staffExamSchedule(a, cancel: cancel);
      expect((await read(CancelToken())).rows, isEmpty);
      final invalid = failure(DirectoryFailureKind.invalidResponse);
      for (final match in [
        [_exam(2), _exam(1)],
        [
          {..._exam(1), 'studentId': 'no student attribute'},
        ],
        [
          {..._exam(1), 'startsAt': '25:00'},
        ],
        [
          {..._exam(1), 'endsAt': '00:05'},
        ],
        [
          {..._exam(1), 'examOn': '2028-02-30'},
        ],
        [
          {..._exam(1), 'state': 'ACTIVE'},
        ],
        [
          {..._exam(1), 'yearId': 'not-an-id'},
        ],
        [
          {..._exam(1), 'revision': 9007199254740992},
        ],
        List.generate(16, (i) => _exam(i + 1)),
      ]) {
        body = match;
        await expectLater(read(CancelToken()), invalid);
      }
      final exact = jsonEncode(_exam(1));
      final duplicate = exact.replaceFirst(
        '"title":',
        r'"ti\u0074le":"Early","title":',
      );
      raw = '[$duplicate]';
      await expectLater(read(CancelToken()), invalid);
      raw = '[]'.padRight(96 * 1024 + 1);
      final caller = CancelToken();
      await expectLater(read(caller), invalid);
      expect(caller.isCancelled, isFalse);
      expect(adapter.requests.last.cancelToken?.isCancelled, isTrue);
    },
  );


  test('manager reviews exact schedule publication and cancellation, held old review cannot send', () async {
    final wire = _ExamMutationWire();
    await signIn(wire);
    final manager = SchoolMembership.fromJson({...activeMember, 'permissions': ['exams.manage']});
    Future<StaffExamScheduleEntry> selected() async => (await directory.staffExamSchedule(manager, cancel: CancelToken())).rows.single;
    final basis = await selected();
    final review = await directory.prepareExamState(manager, basis, cancel: CancelToken());
    final held = await directory.prepareExamState(manager, basis, cancel: CancelToken());
    expect(review.target, StaffExamScheduleState.published);
    expect(await directory.confirmExamState(manager, review, cancel: CancelToken()), ExamStateOutcome.recorded);
    expect(await directory.confirmExamState(manager, held, cancel: CancelToken()), ExamStateOutcome.notSent);
    final next = await directory.prepareExamState(manager, await selected(), cancel: CancelToken());
    expect(next.target, StaffExamScheduleState.cancelled);
    expect(await directory.confirmExamState(manager, next, cancel: CancelToken()), ExamStateOutcome.recorded);
    expect(wire.writes.map((r) => r.data), [{'state': 'PUBLISHED', 'expectedRevision': 2}, {'state': 'CANCELLED', 'expectedRevision': 3}]);
    expect(directory.canReviewExamState(manager, await selected()), isFalse);
  });

  test('missing route, revoked manager or changed exact interval suppresses any send', () async {
    final wire = _ExamMutationWire();
    await signIn(wire);
    final manager = SchoolMembership.fromJson({...activeMember, 'permissions': ['exams.manage']});
    final basis = (await directory.staffExamSchedule(manager, cancel: CancelToken())).rows.single;
    wire.routeAvailable = false;
    await expectLater(directory.prepareExamState(manager, basis, cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    wire.routeAvailable = true;
    final review = await directory.prepareExamState(manager, basis, cancel: CancelToken());
    wire.row = {...wire.row, 'endsAt': '02:00'};
    expect(await directory.confirmExamState(manager, review, cancel: CancelToken()), ExamStateOutcome.notSent);
    wire.row = _exam(1);
    wire.manage = false;
    expect(await directory.confirmExamState(manager, review, cancel: CancelToken()), ExamStateOutcome.notSent);
    expect(wire.writes, isEmpty);
  });

  test('unknown receipt recovery uses only exact next revision and rejects later evidence permanently', () async {
    final wire = _ExamMutationWire()..changedReceipt = true;
    await signIn(wire);
    final manager = SchoolMembership.fromJson({...activeMember, 'permissions': ['exams.manage']});
    Future<StaffExamScheduleEntry> selected() async => (await directory.staffExamSchedule(manager, cancel: CancelToken())).rows.single;
    final review = await directory.prepareExamState(manager, await selected(), cancel: CancelToken());
    expect(await directory.confirmExamState(manager, review, cancel: CancelToken()), ExamStateOutcome.uncertain);
    expect(directory.canReviewExamState(manager, await selected()), isFalse);
    expect(await directory.checkExamState(manager, review, cancel: CancelToken()), ExamStateOutcome.observed);
    final cancelReview = await directory.prepareExamState(manager, await selected(), cancel: CancelToken());
    wire.lose = true;
    expect(await directory.confirmExamState(manager, cancelReview, cancel: CancelToken()), ExamStateOutcome.uncertain);
    wire.row = {...wire.row, 'revision': 5};
    expect(await directory.checkExamState(manager, cancelReview, cancel: CancelToken()), ExamStateOutcome.uncertain);
    wire.row = {...wire.row, 'revision': 4};
    expect(await directory.checkExamState(manager, cancelReview, cancel: CancelToken()), ExamStateOutcome.uncertain);
    final epoch = session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch, revalidate: false);
    expect(await directory.checkExamState(manager, cancelReview, cancel: CancelToken()), ExamStateOutcome.uncertain);
    expect(wire.writes, hasLength(2));
  });

  testWidgets(
    'staff-only schedule shows school wall time and clears on fresh role denial',
    (tester) async {
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [revoked ? _unrelated : _a]),
          _aList => (
            200,
            [_exam(1, title: 'Private draft exam', room: 'Room 7')],
          ),
          _ => (404, null),
        },
      );
      await mount(tester, adapter);
      expect(adapter.requests.map((r) => r.path), [membershipPath]);
      await open(tester, 'Oak Grove');
      expect(find.text('Private draft exam'), findsOneWidget);
      expect(find.text('Status: Draft'), findsOneWidget);
      expect(find.textContaining('February 29, 2028'), findsOneWidget);
      expect(find.text('00:05 to 01:10'), findsOneWidget);
      expect(find.text('Room: Room 7'), findsOneWidget);
      expect(find.text('View result'), findsNothing);
      expect(find.text('Edit exam'), findsNothing);
      revoked = true;
      await tester.tap(find.text('Refresh exam schedule').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Private draft exam'), findsNothing);
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        membershipPath,
        _aList,
        membershipPath,
      ]);

      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Oak Grove'));
      await tester.pumpAndSettle();
      // Traverse dashboard tiles rather than relying on initial visibility.
      final scroll = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('School calendar').hitTestable(),
        220,
        scrollable: scroll,
      );
      expect(find.text('School calendar').hitTestable(), findsOneWidget);
      expect(find.text(_label), findsNothing);
      expect(adapter.requests.where((r) => r.path == _aList), hasLength(1));
    },
  );

  testWidgets(
    'school switch cancels pending schedule and discards late former-school sessions',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [_a, _b]),
          _aList => pending.future,
          _bList => (
            200,
            [_exam(30, title: 'Second school exam', state: 'PUBLISHED')],
          ),
          _ => (404, null),
        },
      );
      await mount(tester, adapter);
      await open(tester, 'Oak Grove', settle: false);
      for (var i = 0; i < 25 && adapter.requests.last.path != _aList; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final first = adapter.requests.last;
      expect(first.path, _aList);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
      }
      expect(first.cancelToken?.isCancelled, isTrue);
      expect(adapter.requests.where((r) => r.path == _bList), isEmpty);
      await open(tester, 'Cedar Creek');
      expect(find.text('Second school exam'), findsOneWidget);
      pending.complete((200, [_exam(1, title: 'Former school exam')]));
      await tester.pumpAndSettle();
      expect(find.text('Former school exam'), findsNothing);
      expect(find.text('Second school exam'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _aList), hasLength(1));
      expect(adapter.requests.where((r) => r.path == _bList), hasLength(1));
      expect(
        adapter.requests.every(
          (r) =>
              r.method == 'GET' &&
              (r.path == membershipPath ||
                  r.path == _aList ||
                  r.path == _bList),
        ),
        isTrue,
      );
    },
  );
}
