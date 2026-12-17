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
    show AppLifecycleState, Scrollable, Size;

import 'my_children_test.dart'
    show activeMember, child, childrenPath, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _scope = '/api/v1/schools/$schoolId';
const _student = '$_scope/my-student';
const _list = '$_scope/my-report-cards';
const _available = '$_scope/my-report-card-availability';
const _year = '7d564d01-6627-4f04-a30c-06e72161dcf2';
const _check = 'Check report availability';
const _some = 'Report availability was found for this selection.';
const _none = 'No availability was found for this selection.';
const _noDelivery =
    'This check does not send a notification or mark a report as read.';
String _term(int n) =>
    'fca98bf2-815e-4a6a-a5b7-${n.toString().padLeft(12, '0')}';
String _linked(String root, int n) => '$root/children/${child(n)['studentId']}';
Map<String, Object?> _signal(int n) => {
  'yearId': _year,
  'termId': _term(n),
  'version': 9,
};
Map<String, Object?> _summary() => {
  ..._signal(1),
  'cursor': 'a30bdee4-4b8c-4eae-980b-38f110e59855',
  'termLabel': 'Fictional term',
  'templateLabel': 'Progress card',
};

(int, Object?) _reply(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [activeMember]),
  _student => (200, {'displayName': 'Synthetic learner'}),
  childrenPath => (200, [child(1), child(2)]),
  _list => (200, [_summary()]),
  _ when r.path == _linked(_list, 1) || r.path == _linked(_list, 2) => (
    200,
    [_summary()],
  ),
  _available => (200, [_signal(1)]),
  _ when r.path == _linked(_available, 1) => (200, [_signal(1)]),
  _ when r.path == _linked(_available, 2) => (200, []),
  _ => (404, null),
};

void _expectLinkedHistoryReads(
  Iterable<RequestOptions> requests,
  String history, {
  Object? after,
}) {
  final reads = requests.toList();
  expect(reads.map((r) => r.path), [childrenPath, history, childrenPath]);
  expect(reads[0].queryParameters, {'limit': 50});
  expect(reads[1].queryParameters, {
    'limit': 50,
    if (after != null) 'after': after,
  });
  expect(reads[2].queryParameters, {'limit': 50});
}

bool _isAvailabilitySignal(String path) =>
    path == _available || path.startsWith('$_available/children/');

class _PrivateHistoryAdapter extends DirectoryAdapter {
  _PrivateHistoryAdapter(super.reply);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    final response = await super.fetch(options, data, cancel);
    if (options.path == childrenPath ||
        options.path.startsWith('$_list/children/') ||
        _isAvailabilitySignal(options.path)) {
      response.headers['cache-control'] = ['no-store'];
    }
    return response;
  }
}

class _RawAvailabilityAdapter extends _PrivateHistoryAdapter {
  _RawAvailabilityAdapter() : super(_reply);

  List<Uint8List> chunks = [];
  Stream<Uint8List>? controlledStream;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (options.path != _available) return super.fetch(options, data, cancel);
    requests.add(options);
    return ResponseBody(
      controlledStream ?? Stream.fromIterable(chunks),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        'cache-control': ['no-store'],
      },
    );
  }

  void setBody(String raw) {
    final bytes = utf8.encode(raw);
    final split = bytes.length ~/ 2;
    chunks = [
      Uint8List.fromList(bytes.sublist(0, split)),
      Uint8List.fromList(bytes.sublist(split)),
    ];
  }
}

const _openMatched = 'Open this released report';
const _privateRemark = 'Synthetic independently released remark';

String _cursor(int n) =>
    'a30bdee4-4b8c-4eae-980b-${n.toString().padLeft(12, '0')}';

Map<String, Object?> _handoffRow(int n) => {
  ..._signal(n),
  'cursor': _cursor(n),
  'termLabel': 'Historical term $n',
  'templateLabel': 'Progress card',
};

String _exactFor(int n) =>
    '${_linked('$_scope/academic-years/$_year/terms/${_term(n)}/my-report-card', 1)}/exact';

Map<String, Object?> _reportBody(int n) => {
  'version': 9,
  'studentName': 'Synthetic learner',
  'classLabel': 'Primary',
  'section': 'C',
  'termLabel': 'Historical term $n',
  'templateLabel': 'Progress card',
  'sections': [
    {'kind': 'TEACHER_REMARKS', 'heading': 'Reflections'},
  ],
  'exams': [],
  'attendance': [],
  'teacherRemarks': _privateRemark,
  'principalRemarks': null,
};

class _HandoffAdapter extends _PrivateHistoryAdapter {
  _HandoffAdapter(super.reply);

  String? signalCache = 'no-store';
  String signalMedia = 'application/json';
  bool signalRanged = false;
  bool detailPrivate = true;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    final response = await super.fetch(options, data, cancel);
    if (_isAvailabilitySignal(options.path)) {
      response.headers[Headers.contentTypeHeader] = [signalMedia];
      if (signalCache case final policy?) {
        response.headers['cache-control'] = [policy];
      } else {
        response.headers.remove('cache-control');
      }
      if (signalRanged) response.headers['content-range'] = ['bytes 0-90/180'];
    }
    if (detailPrivate && options.path.endsWith('/exact')) {
      response.headers['cache-control'] = ['no-store'];
    }
    return response;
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

  Future<void> signIn(DirectoryAdapter wire) async {
    dio.httpClientAdapter = wire;
    await session.restore();
    await session.signIn();
  }

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final button = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      button,
      130,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(button);
    if (settle) await tester.pumpAndSettle();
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
    await tester.tap(find.text('Oak Grove'));
    await tester.pumpAndSettle();
  }

  test('only verified exact own list mints access; check hits only one private GET', () async {
    final wire = _PrivateHistoryAdapter(_reply);
    await signIn(wire);
    final page = await directory.releasedReportCards(school);
    expect(wire.requests.map((r) => r.path), [_student, _list]);
    final result = await directory.checkReportAvailability(
      school,
      page.availabilityAccess,
      cancel: CancelToken(),
    );
    expect(result, ReportAvailability.recent);
    expect(wire.requests.map((r) => r.path), [_student, _list, _available]);
    final read = wire.requests.last;
    expect(read.method, 'GET');
    expect(read.data, isNull);
    expect(read.queryParameters, isEmpty);
    expect(read.headers['Cache-Control'], 'no-store');
    expect(read.headers['Authorization'], 'Bearer access-initial');
    expect(read.followRedirects, isFalse);
  });

  test('proof refuses cross-child, own/guardian swaps, different directory and locked epoch', () async {
    final wire = _PrivateHistoryAdapter(_reply);
    await signIn(wire);
    final kids = (await directory.reportCardChildren(school)).children;
    final own = (await directory.releasedReportCards(school))
        .availabilityAccess;
    final proof = (await directory.releasedReportCards(
      school,
      child: kids.first,
    )).availabilityAccess;
    final blocked = failure(DirectoryFailureKind.forbidden);
    final before = wire.requests.length;
    await expectLater(
      directory.checkReportAvailability(school, proof, cancel: CancelToken()),
      blocked,
    );
    await expectLater(
      directory.checkReportAvailability(
        school,
        own,
        child: kids.first,
        cancel: CancelToken(),
      ),
      blocked,
    );
    await expectLater(
      directory.checkReportAvailability(
        school,
        proof,
        child: kids.last,
        cancel: CancelToken(),
      ),
      blocked,
    );
    await expectLater(
      directory.checkReportAvailability(
        SchoolMembership.fromJson(otherMember),
        proof,
        child: kids.first,
        cancel: CancelToken(),
      ),
      blocked,
    );
    await expectLater(
      SchoolDirectory(dio, session).checkReportAvailability(
        school,
        proof,
        child: kids.first,
        cancel: CancelToken(),
      ),
      blocked,
    );
    expect(wire.requests, hasLength(before));
    expect(
      await directory.checkReportAvailability(
        school,
        proof,
        child: kids.first,
        cancel: CancelToken(),
      ),
      ReportAvailability.recent,
    );
    expect(wire.requests.last.path, _linked(_available, 1));
    final epoch = session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch, revalidate: true);
    await expectLater(
      directory.checkReportAvailability(
        school,
        proof,
        child: kids.first,
        cancel: CancelToken(),
      ),
      blocked,
    );
    expect(wire.requests, hasLength(before + 1));
  });

  test('invalid private envelopes reject both routes without listening to the signal body', () async {
    final wire = _HandoffAdapter(_reply);
    await signIn(wire);
    final child = (await directory.reportCardChildren(school)).children.first;
    final own = (await directory.releasedReportCards(school)).availabilityAccess;
    final linked = (await directory.releasedReportCards(school, child: child))
        .availabilityAccess;
    var signalBodyReads = 0;
    dio.interceptors.add(
      InterceptorsWrapper(onResponse: (response, handler) {
        if (_isAvailabilitySignal(response.requestOptions.path)) {
          final body = response.data as ResponseBody;
          response.data = ResponseBody(
            body.stream.map((chunk) {
              signalBodyReads++;
              return chunk;
            }),
            body.statusCode,
            headers: body.headers,
          );
        }
        handler.next(response);
      }),
    );
    for (final (cache, media, ranged) in [
      ('no-store', 'application/json', true),
      ('public, no-store', 'application/json', false),
      (null, 'application/json', false),
      ('no-store', 'text/plain', false),
    ]) {
      wire.signalCache = cache;
      wire.signalMedia = media;
      wire.signalRanged = ranged;
      final cut = wire.requests.length;
      await expectLater(
        directory.checkReportAvailability(
          school, own, cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.invalidResponse),
      );
      await expectLater(
        directory.checkLinkedReportAvailabilityHandoff(
          school, linked, child: child, cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.invalidResponse),
      );
      final reads = wire.requests.skip(cut);
      expect(reads.map((r) => r.path), [_available, _linked(_available, 1)]);
      expect(reads.every((r) => r.method == 'GET' &&
          r.cancelToken?.isCancelled == true), isTrue);
      expect(signalBodyReads, 0);
    }

    // A valid response goes through the same observed stream.
    wire.signalCache = 'no-store';
    wire.signalMedia = 'application/json';
    expect(await directory.checkReportAvailability(
      school, own, cancel: CancelToken(),
    ), ReportAvailability.recent);
    expect(signalBodyReads, greaterThan(0));
  });

  test('bounded projection validation discards IDs, rejects malformed and revoked distinctly, no fallback', () async {
    Object payload = [];
    var status = 200;
    final wire = _PrivateHistoryAdapter(
      (r) => r.path == _available ? (status, payload) : _reply(r),
    );
    await signIn(wire);
    final proof = (await directory.releasedReportCards(school))
        .availabilityAccess;
    Future<ReportAvailability> check() =>
        directory.checkReportAvailability(school, proof, cancel: CancelToken());
    expect(await check(), ReportAvailability.none);
    payload = List.generate(20, _signal);
    expect(await check(), ReportAvailability.recent);
    for (final wrong in [
      List.generate(21, _signal),
      [
        _signal(1),
        {..._signal(1), 'version': 10},
      ],
      [
        {..._signal(1), 'name': 'Unexpected'},
      ],
      [
        {..._signal(1), 'yearId': 'bad'},
      ],
      [
        {..._signal(1), 'termId': 'bad'},
      ],
      [
        {..._signal(1), 'version': 0},
      ],
      [
        {..._signal(1), 'version': 1.0},
      ],
      [
        {..._signal(1), 'version': 9007199254740992},
      ],
    ]) {
      payload = wrong;
      await expectLater(check(), failure(DirectoryFailureKind.invalidResponse));
    }
    status = 404;
    await expectLater(check(), failure(DirectoryFailureKind.forbidden));
    status = 401;
    final before = wire.requests.length;
    await expectLater(check(), failure(DirectoryFailureKind.signInRequired));
    expect(wire.requests, hasLength(before + 1));
    expect(wire.requests.skip(2).every((r) => r.path == _available), isTrue);
  });

  test('raw stream is bounded, detects escaped-equivalent keys and rejects trailing or nested tokens', () async {
    final wire = _RawAvailabilityAdapter();
    await signIn(wire);
    final proof = (await directory.releasedReportCards(school))
        .availabilityAccess;
    Future<ReportAvailability> load() =>
        directory.checkReportAvailability(school, proof, cancel: CancelToken());
    final term = _term(13);
    final valid = '[{"yearId":"$_year","termId":"$term","version":3}]';
    final validEscaped =
        '[{"termId":"$term", "${r'versi\u006fn'}":3,"yearId":"$_year"}]';
    wire.setBody(validEscaped);
    expect(await load(), ReportAvailability.recent);
    wire.setBody('[]${' ' * (16384 - 2)}');
    expect(await load(), ReportAvailability.none);
    wire.setBody('[]${' ' * (16384 - 1)}');
    await expectLater(load(), failure(DirectoryFailureKind.invalidResponse));
    expect(wire.requests.last.cancelToken?.isCancelled, isTrue);
    for (final invalid in [
      '[{"yearId":"$_year","yearId":"$_year","termId":"$term","version":3}]',
      '[{"yearId":"$_year","${r'year\u0049d'}":"$_year","termId":"$term","version":3}]',
      '[{"yearId":"$_year","termId":"$term","version":3,"${r'\u0076ersion'}":9}]',
      '[{"yearId":"$_year","termId":"$term","version":3,"other":null}]',
      '[{"yearId":"$_year","termId":"$term","version":{"nested":3}}]',
      '[{"yearId":"$_year","termId":"$term","version":3e0}]',
      '[{"yearId":"$_year","termId":"$term","version":03}]',
      '$valid []',
      '$valid\u0000',
      '[[]]',
    ]) {
      wire.setBody(invalid);
      await expectLater(load(), failure(DirectoryFailureKind.invalidResponse));
    }
    wire.chunks = [
      Uint8List.fromList([0x5b, 0xff, 0x5d]),
    ];
    await expectLater(load(), failure(DirectoryFailureKind.invalidResponse));
    expect(
      wire.requests
          .skip(2)
          .every(
            (r) =>
                r.path == _available && r.responseType == ResponseType.stream,
          ),
      isTrue,
    );
  });

  test(
    'a stale stream aborts its own token before returning sign-in-required',
    () async {
      final wire = _RawAvailabilityAdapter();
      await signIn(wire);
      final proof = (await directory.releasedReportCards(school))
          .availabilityAccess;
      final subscribed = Completer<void>();
      final stream = StreamController<Uint8List>(onListen: subscribed.complete);
      wire.controlledStream = stream.stream;
      final token = CancelToken();
      final task = directory.checkReportAvailability(
        school,
        proof,
        cancel: token,
      );
      final result = expectLater(
        task,
        failure(DirectoryFailureKind.signInRequired),
      );
      await subscribed.future;
      session.suspendProtectedReads();
      expect(token.isCancelled, isFalse);
      stream.add(Uint8List.fromList([0x5b]));
      await result;
      expect(token.isCancelled, isTrue);
      expect(wire.requests.last.cancelToken, same(token));
      await stream.close();
    },
  );

  testWidgets(
    'not on dashboard or before audience proof; explicit private result at large text',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final wire = _PrivateHistoryAdapter(_reply);
      await mount(tester, wire);
      expect(find.text(_check), findsNothing);
      await tap(tester, 'My report cards');
      expect(wire.requests.where((r) => r.path == _available), isEmpty);
      final before = wire.requests.length;
      await tap(tester, _check);
      expect(find.textContaining(_some), findsOneWidget);
      expect(find.text(_noDelivery), findsOneWidget);
      for (final hidden in [
        _year,
        _term(1),
        'Synthetic learner',
        'Fictional term',
        'Reports available: 1',
      ]) {
        expect(find.text(hidden), findsNothing);
      }
      expect(wire.requests.skip(before).map((r) => r.path), [_available]);
      await tap(tester, 'Return to report cards');
      expect(find.textContaining(_some), findsNothing);
      expect(find.text(_noDelivery), findsNothing);
      expect(find.text('Fictional term'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'selected child only; switching child removes old boolean and neutral absence is not no reports',
    (tester) async {
      final wire = _PrivateHistoryAdapter(_reply);
      await mount(tester, wire);
      await tap(tester, 'Linked report cards');
      expect(find.text(_check), findsNothing);
      await tap(tester, 'Linked child 1');
      await tap(tester, _check);
      expect(find.textContaining(_some), findsOneWidget);
      expect(find.textContaining('Linked child 1'), findsNothing);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
      }
      await tap(tester, 'Linked child 2');
      expect(find.textContaining(_some), findsNothing);
      await tap(tester, _check);
      expect(find.textContaining(_none), findsOneWidget);
      expect(find.text(_noDelivery), findsOneWidget);
      expect(
        find.textContaining('does not mean there are no released report cards'),
        findsOneWidget,
      );
      expect(
        wire.requests
            .where((r) => r.path.startsWith(_available))
            .map((r) => r.path),
        [_linked(_available, 1), _linked(_available, 2)],
      );
    },
  );

  testWidgets(
    'guardian availability retry returns to the exact empty history page',
    (tester) async {
      final reportPath = _linked(_list, 1);
      final checkPath = _linked(_available, 1);
      final rows = List.generate(50, (i) {
        final n = i + 1;
        return {
          ..._summary(),
          ..._signal(n),
          'cursor': 'a30bdee4-4b8c-4eae-980b-${n.toString().padLeft(12, '0')}',
          'termLabel': 'Historical term $n',
        };
      });
      final cursor = rows.last['cursor'];
      var available = false;
      final wire = _PrivateHistoryAdapter((r) {
        if (r.path == reportPath) {
          return (200, r.queryParameters['after'] == cursor ? [] : rows);
        }
        if (r.path == checkPath) {
          return available ? (200, [_signal(1)]) : (503, null);
        }
        return _reply(r);
      });
      await mount(tester, wire);
      await tap(tester, 'Linked report cards');
      await tap(tester, 'Linked child 1');
      final beforeNext = wire.requests.length;
      await tap(tester, 'Next page');
      expect(
        find.text('No more released report cards were found.'),
        findsOneWidget,
      );
      _expectLinkedHistoryReads(
        wire.requests.skip(beforeNext),
        reportPath,
        after: cursor,
      );

      var before = wire.requests.length;
      await tap(tester, _check);
      expect(wire.requests.skip(before).map((r) => r.path), [checkPath]);
      expect(
        find.text('Report availability could not be checked'),
        findsOneWidget,
      );
      expect(find.textContaining(_some), findsNothing);
      expect(find.textContaining(_none), findsNothing);

      available = true;
      before = wire.requests.length;
      await tap(tester, 'Try again');
      expect(wire.requests.skip(before).map((r) => r.path), [checkPath]);
      expect(find.textContaining(_some), findsOneWidget);

      before = wire.requests.length;
      await tap(tester, 'Return to report cards');
      _expectLinkedHistoryReads(
        wire.requests.skip(before),
        reportPath,
        after: cursor,
      );
      expect(find.text('Return to first page'), findsOneWidget);
      expect(
        find.text('No more released report cards were found.'),
        findsOneWidget,
      );
      expect(find.text('Historical term 1'), findsNothing);
      expect(find.textContaining(_some), findsNothing);

      before = wire.requests.length;
      await tap(tester, 'Return to first page');
      _expectLinkedHistoryReads(wire.requests.skip(before), reportPath);
      expect(find.text('Historical term 1'), findsOneWidget);
      expect(
        wire.requests.every((r) => r.method == 'GET' && r.data == null),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'revocation while checking availability never reopens the child history or selects a sibling',
    (tester) async {
      final history = _linked(_list, 1);
      final checkPath = _linked(_available, 1);
      final siblingHistory = _linked(_list, 2);
      final opened = Completer<void>();
      final held = Completer<(int, Object?)>();
      var revoked = false;
      final wire = _PrivateHistoryAdapter((r) {
        if (r.path == childrenPath && revoked) return (200, [child(2)]);
        if (r.path == history) {
          return (
            200,
            [
              {..._summary(), 'termLabel': 'Private original term'},
            ],
          );
        }
        if (r.path == checkPath) {
          if (!opened.isCompleted) opened.complete();
          return held.future;
        }
        return _reply(r);
      });
      await mount(tester, wire);
      await tap(tester, 'Linked report cards');
      await tap(tester, 'Linked child 1');
      expect(find.text('Private original term'), findsOneWidget);
      expect(find.text(_check), findsOneWidget);

      final before = wire.requests.length;
      await tap(tester, _check, settle: false);
      for (var i = 0; i < 25 && !opened.isCompleted; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(opened.isCompleted, isTrue);
      expect(wire.requests.skip(before).map((r) => r.path), [checkPath]);
      expect(find.text('Private original term'), findsNothing);

      revoked = true;
      held.complete((404, null));
      await tester.pumpAndSettle();
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(find.textContaining(_some), findsNothing);
      expect(find.textContaining(_none), findsNothing);
      expect(find.text('Private original term'), findsNothing);
      expect(wire.requests.skip(before).map((r) => r.path), [checkPath]);

      Future<void> back() async {
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
      }

      await back();
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(wire.requests.skip(before).map((r) => r.path), [
        checkPath,
        childrenPath,
      ]);
      await back();
      expect(find.text('Choose a linked child'), findsOneWidget);
      expect(find.text('Linked child 1'), findsNothing);
      expect(find.text('Linked child 2'), findsOneWidget);
      expect(wire.requests.where((r) => r.path == siblingHistory), isEmpty);

      final beforeSibling = wire.requests.length;
      await tap(tester, 'Linked child 2');
      _expectLinkedHistoryReads(
        wire.requests.skip(beforeSibling),
        siblingHistory,
      );
      expect(find.text('Fictional term'), findsOneWidget);
      expect(find.text('Private original term'), findsNothing);
      expect(wire.requests.where((r) => r.path == checkPath), hasLength(1));
      expect(wire.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'guardian checks one signal then opens the independently reread exact page-two report',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final last = SchoolDirectory.pageSize + 1;
      final pageAfter = _cursor(last - 1);
      final history = _linked(_list, 1);
      final signal = _linked(_available, 1);
      final exact = _exactFor(last);
      final wire = _HandoffAdapter((r) {
        if (r.path == history) {
          return (
            200,
            r.queryParameters['after'] == pageAfter
                ? [_handoffRow(last)]
                : List.generate(last - 1, (i) => _handoffRow(i + 1)),
          );
        }
        if (r.path == signal) return (200, [_signal(1), _signal(last)]);
        if (r.path == exact) return (200, _reportBody(last));
        return _reply(r);
      });
      await mount(tester, wire);
      await tap(tester, 'Linked report cards');
      await tap(tester, 'Linked child 1');
      await tap(tester, 'Next page');
      expect(find.text('Historical term $last'), findsOneWidget);
      expect(find.text('Historical term 1'), findsNothing);
      final beforeCheck = wire.requests.length;
      await tap(tester, _check);
      expect(wire.requests.skip(beforeCheck).map((r) => r.path), [signal]);
      // Named stock witness: the existing boolean is visible but cannot open
      // its uniquely matched report on the currently selected source page.
      expect(find.textContaining(_some), findsOneWidget);
      // The narrow viewport lazily builds only the first notice rows. Scroll
      // normally before checking the action, without assuming it exists.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -280));
      await tester.pumpAndSettle();
      expect(find.text(_openMatched), findsOneWidget);
      for (final hidden in [
        _term(last),
        pageAfter,
        _privateRemark,
        'Historical term $last',
        'Synthetic learner',
      ]) {
        expect(find.text(hidden), findsNothing);
      }

      final beforeOpen = wire.requests.length;
      await tap(tester, _openMatched);
      expect(find.text(_privateRemark), findsOneWidget);
      final reads = wire.requests.skip(beforeOpen).toList();
      expect(reads.map((r) => r.path), [
        childrenPath,
        history,
        exact,
        childrenPath,
      ]);
      expect(reads[1].queryParameters, {
        'limit': SchoolDirectory.pageSize,
        'after': pageAfter,
      });
      expect(reads[2].queryParameters, isEmpty);
      expect(reads[2].headers['X-Eduverse-Report-Cursor'], _cursor(last));
      expect(reads[2].headers['X-Eduverse-Report-Version'], '9');
      expect(reads[2].followRedirects, isFalse);
      expect(reads.last.queryParameters, reads.first.queryParameters);

      final beforeBack = wire.requests.length;
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Historical term $last'), findsOneWidget);
      expect(find.text('Historical term 1'), findsNothing);
      expect(find.text(_openMatched), findsNothing);
      _expectLinkedHistoryReads(
        wire.requests.skip(beforeBack),
        history,
        after: pageAfter,
      );
      expect(wire.requests.where((r) => r.path == exact), hasLength(1));
      expect(
        wire.requests.every((r) => r.method == 'GET' && r.data == null),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'no opening action for no version match, multiple matches or incomplete signal',
    (tester) async {
      final history = _linked(_list, 1);
      final signal = _linked(_available, 1);
      Object body = [
        {..._signal(1), 'version': 8},
      ];
      var status = 200;
      final wire = _HandoffAdapter((r) {
        if (r.path == history) return (200, [_handoffRow(1), _handoffRow(2)]);
        if (r.path == signal) return (status, body);
        return _reply(r);
      });
      await mount(tester, wire);
      await tap(tester, 'Linked report cards');
      await tap(tester, 'Linked child 1');

      Future<void> hasNoOpening({bool verifiedEnvelope = true}) async {
        final before = wire.requests.length;
        await tap(tester, _check);
        expect(wire.requests.skip(before).map((r) => r.path), [signal]);
        expect(find.text(_openMatched), findsNothing);
        expect(find.text(_privateRemark), findsNothing);
        if (status == 200 && verifiedEnvelope) {
          expect(find.textContaining(_some), findsOneWidget);
          await tap(tester, 'Return to report cards');
        } else {
          expect(find.textContaining(_some), findsNothing);
          await tester.tap(find.byTooltip('Back'));
          await tester.pumpAndSettle();
        }
      }

      await hasNoOpening();
      body = [_signal(1), _signal(2)];
      await hasNoOpening();
      body = [_signal(1)];
      wire.signalRanged = true;
      await hasNoOpening(verifiedEnvelope: false);
      wire.signalRanged = false;
      wire.signalCache = null;
      await hasNoOpening(verifiedEnvelope: false);
      wire.signalCache = 'public, no-store';
      await hasNoOpening(verifiedEnvelope: false);
      wire.signalCache = 'no-store';
      wire.signalMedia = 'text/plain';
      await hasNoOpening(verifiedEnvelope: false);
      wire.signalMedia = 'application/json';
      status = 206;
      await hasNoOpening();
      status = 404;
      await hasNoOpening();
      expect(wire.requests.any((r) => r.path.contains('/terms/')), isFalse);
      expect(wire.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'replacement after signal requires the old exact report and never opens the replacement',
    (tester) async {
      final history = _linked(_list, 1);
      final signal = _linked(_available, 1);
      bool changed = false;
      final wire = _HandoffAdapter((r) {
        if (r.path == history) {
          return (
            200,
            [
              changed ? {..._handoffRow(1), 'version': 10} : _handoffRow(1),
            ],
          );
        }
        if (r.path == signal) return (200, [_signal(1)]);
        if (r.path == _exactFor(1)) return (200, _reportBody(1));
        return _reply(r);
      });
      await mount(tester, wire);
      await tap(tester, 'Linked report cards');
      await tap(tester, 'Linked child 1');
      await tap(tester, _check);
      expect(find.text(_openMatched), findsOneWidget);
      changed = true;
      final before = wire.requests.length;
      await tap(tester, _openMatched);
      expect(wire.requests.skip(before).map((r) => r.path), [
        childrenPath,
        history,
      ]);
      expect(find.text('Released report card not available'), findsOneWidget);
      expect(find.text(_privateRemark), findsNothing);
      expect(wire.requests.any((r) => r.path.contains('/terms/')), isFalse);
      await tap(tester, 'Back to report cards');
      expect(find.text('Progress card · Released version 10'), findsOneWidget);
      expect(find.text(_openMatched), findsNothing);
    },
  );

  testWidgets(
    'guardian link revoked after the signal blocks open without consulting any report or sibling',
    (tester) async {
      final history = _linked(_list, 1);
      final signal = _linked(_available, 1);
      var linkRevoked = false;
      final wire = _HandoffAdapter((r) {
        if (r.path == childrenPath && linkRevoked) return (200, [child(2)]);
        if (r.path == history) return (200, [_handoffRow(1)]);
        if (r.path == signal) return (200, [_signal(1)]);
        if (r.path == _exactFor(1)) return (200, _reportBody(1));
        return _reply(r);
      });
      await mount(tester, wire);
      await tap(tester, 'Linked report cards');
      await tap(tester, 'Linked child 1');
      await tap(tester, _check);
      expect(find.text(_openMatched), findsOneWidget);
      linkRevoked = true;
      final before = wire.requests.length;
      await tap(tester, _openMatched);
      expect(wire.requests.skip(before).map((r) => r.path), [childrenPath]);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text(_openMatched), findsNothing);
      expect(find.text(_privateRemark), findsNothing);
      expect(wire.requests.any((r) => r.path == _linked(_list, 2)), isFalse);
    },
  );

  testWidgets(
    'handoff does not display an exact report if its private envelope is missing',
    (tester) async {
      final history = _linked(_list, 1);
      final signal = _linked(_available, 1);
      final exact = _exactFor(1);
      final wire = _HandoffAdapter((r) {
        if (r.path == history) return (200, [_handoffRow(1)]);
        if (r.path == signal) return (200, [_signal(1)]);
        if (r.path == exact) return (200, _reportBody(1));
        return _reply(r);
      })..detailPrivate = false;
      await mount(tester, wire);
      await tap(tester, 'Linked report cards');
      await tap(tester, 'Linked child 1');
      await tap(tester, _check);
      expect(find.text(_openMatched), findsOneWidget);
      await tap(tester, _openMatched);
      expect(find.text('Report card could not be verified'), findsOneWidget);
      expect(find.text(_privateRemark), findsNothing);
      expect(
        wire.requests
            .where((r) => r.path.contains('/terms/'))
            .map((r) => r.path),
        [exact],
      );
    },
  );

  testWidgets(
    'no exact learner proof means no availability action, no alternate query',
    (tester) async {
      final wire = _PrivateHistoryAdapter(
        (r) => r.path == _student ? (404, null) : _reply(r),
      );
      await mount(tester, wire);
      await tap(tester, 'My report cards');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text(_check), findsNothing);
      expect(
        wire.requests.where((r) => r.path.startsWith(_available)),
        isEmpty,
      );
      expect(wire.requests.where((r) => r.path.startsWith(_list)), isEmpty);
    },
  );

  testWidgets(
    'late result is cancelled on lock and no badge/result reappears on resume',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final wire = _PrivateHistoryAdapter(
        (r) => r.path == _available ? pending.future : _reply(r),
      );
      await mount(tester, wire);
      await tap(tester, 'My report cards');
      await tap(tester, _check, settle: false);
      for (var i = 0; i < 25 && wire.requests.last.path != _available; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final request = wire.requests.last;
      expect(request.path, _available);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(request.cancelToken?.isCancelled, isTrue);
      pending.complete((200, [_signal(1)]));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.textContaining(_some), findsNothing);
      expect(find.text(_check), findsNothing);
      expect(wire.requests.where((r) => r.path == _available), hasLength(1));
    },
  );
}
