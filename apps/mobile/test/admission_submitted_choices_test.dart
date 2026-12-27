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
import 'package:material_ui/material_ui.dart' show AppLifecycleState, Scrollable;

import 'admissions_cases_test.dart'
    show admissionsMember, caseAt, casesPath, event, firstCasePath,
        historyPath, membershipPath, pipeline, pipelinePath;
import 'my_children_test.dart' show otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const _answers = '$firstCasePath/form-answers';
const _action = 'Check submitted form choices';
const _unavailable = 'Submitted form choices are unavailable for this exact case. No answer status was inferred.';
const _empty = 'A recorded submission contains no selected choices.';
const _label = 'Fictional program choice';
const _first = 'Fictional day choice';
const _second = 'Fictional boarding choice';

class _ChoicesAdapter extends DirectoryAdapter {
  _ChoicesAdapter() : super((_) => (404, null));
  bool granted = true, revokeAfterAnswer = false, driftAfterAnswer = false;
  bool staleCase = false, ranged = false;
  String? cacheControl = 'no-store';
  String mime = 'application/json';
  int status = 200;
  Object? answer = [
    {'label': _label, 'selected': _first},
    {'label': _label, 'selected': _second},
  ];
  String? rawAnswer;
  Completer<void>? entered, held;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    final path = request.path;
    if (path == _answers) {
      entered?.complete();
      await held?.future;
      if (revokeAfterAnswer) granted = false;
      if (driftAfterAnswer) staleCase = true;
      return ResponseBody.fromString(
        rawAnswer ?? jsonEncode(answer),
        status,
        headers: {
          Headers.contentTypeHeader: [mime],
          if (cacheControl != null) 'cache-control': [cacheControl!],
          if (ranged) 'content-range': ['items 0-0/2'],
        },
      );
    }
    final (code, payload) = switch (path) {
      membershipPath => (
        200,
        [{...admissionsMember, 'permissions': [if (granted) 'admissions.read']}],
      ),
      casesPath => (200, [caseAt(1), caseAt(2)]),
      firstCasePath => (200, caseAt(1, revision: staleCase ? 1 : 0)),
      pipelinePath => (200, pipeline),
      historyPath => (200, [event(0)]),
      _ => (404, null),
    };
    return ResponseBody.fromString(jsonEncode(payload), code, headers: {
      Headers.contentTypeHeader: ['application/json'],
      'cache-control': ['no-store'],
    });
  }
}

void main() {
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late _ChoicesAdapter fixture;
  final school = SchoolMembership.fromJson(admissionsMember);

  setUp(() {
    fixture = _ChoicesAdapter();
    session = WorkspaceSession(
      FakeAuth()..onRefresh = (_) => issued('rotated', expires: 600),
      MemoryVault(), now: () => now,
    );
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = fixture;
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

  Future<AdmissionCase> selected() async =>
      (await directory.admissionCases(school)).cases.first;

  Future<void> tap(WidgetTester tester, String text, {bool settle = true}) async {
    final target = find.text(text).hitTestable();
    await tester.scrollUntilVisible(
      target, 140, scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) async {
    await signIn();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [workspaceProvider.overrideWithValue(WorkspaceRuntime(session, directory))],
        child: const EduverseApp(initialLocation: '/workspace'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oak Grove'));
    await tester.pumpAndSettle();
    await tap(tester, 'Admissions cases');
    await tap(tester, 'Synthetic applicant 1');
  }

  test('exact selected case returns ordered repeated labels and verified empty', () async {
    await signIn();
    final item = await selected(), lease = await session.access();
    final start = fixture.requests.length;
    final rows = await directory.readAdmissionSubmittedChoices(
      school, item, lease, cancel: CancelToken(),
    );
    expect(rows, [
      (label: _label, selected: _first),
      (label: _label, selected: _second),
    ]);
    expect(fixture.requests.skip(start).map((r) => r.path), [
      membershipPath, firstCasePath, _answers, firstCasePath, membershipPath,
    ]);
    final exact = fixture.requests.singleWhere((r) => r.path == _answers);
    expect(exact.queryParameters, isEmpty);
    expect(exact.data, isNull);
    expect(exact.followRedirects, isFalse);
    expect(exact.responseType, ResponseType.stream);
    expect(exact.headers['Authorization'], 'Bearer access-initial');
    expect(exact.headers['Cache-Control'], 'no-store');
    fixture.answer = [];
    expect(await directory.readAdmissionSubmittedChoices(
      school, item, lease, cancel: CancelToken(),
    ), isEmpty);
    expect(fixture.requests.every((r) => r.method == 'GET'), isTrue);
  });

  test('foreign selection, stale case and late grant or revision loss withhold answers', () async {
    await signIn();
    final item = await selected(), lease = await session.access();
    Future<List<AdmissionSubmittedChoice>> read() =>
        directory.readAdmissionSubmittedChoices(school, item, lease, cancel: CancelToken());
    final before = fixture.requests.length;
    await expectLater(directory.readAdmissionSubmittedChoices(
      SchoolMembership.fromJson({...otherMember, 'permissions': ['admissions.read']}),
      item, lease, cancel: CancelToken(),
    ), throwsA(isA<DirectoryFailure>()));
    expect(fixture.requests, hasLength(before));
    fixture.staleCase = true;
    await expectLater(read(), throwsA(isA<DirectoryFailure>()));
    expect(fixture.requests.where((r) => r.path == _answers), isEmpty);
    fixture.staleCase = false;
    fixture.revokeAfterAnswer = true;
    await expectLater(read(), throwsA(isA<DirectoryFailure>()));
    fixture.granted = true;
    fixture.revokeAfterAnswer = false;
    fixture.driftAfterAnswer = true;
    await expectLater(read(), throwsA(isA<DirectoryFailure>()));
    expect(fixture.requests.where((r) => r.path == _answers), hasLength(2));
    expect(fixture.requests.every((r) => r.method == 'GET'), isTrue);
  });

  test('missing partial cached malformed and overbound answers are unavailable', () async {
    await signIn();
    final item = await selected(), lease = await session.access();
    Future<void> rejects() => expectLater(directory.readAdmissionSubmittedChoices(
      school, item, lease, cancel: CancelToken(),
    ), throwsA(isA<DirectoryFailure>()));
    for (final code in [403, 404, 206]) {
      fixture.status = code;
      await rejects();
    }
    fixture.status = 200;
    fixture.ranged = true;
    await rejects();
    fixture.ranged = false;
    for (final header in [null, 'public', 'no-store, max-age=0']) {
      fixture.cacheControl = header;
      await rejects();
    }
    fixture.cacheControl = 'no-store';
    fixture.mime = 'text/plain';
    await rejects();
    fixture.mime = 'application/json';
    for (final value in [
      '[{"label":"one","label":"two","selected":"x"}]',
      '[{"label":"one","selected":"x","unexpected":"marker"}]',
      '[{"label":"one"}]',
      '[{"label":"one","selected":3}]',
      jsonEncode(List.filled(9, {'label': 'Valid label', 'selected': 'Choice'})),
      ' ' * (16 * 1024 + 1),
    ]) {
      fixture.rawAnswer = value;
      await rejects();
    }
    expect(fixture.requests.where((r) => r.path == _answers), hasLength(14));
    expect(fixture.requests.every((r) => r.method == 'GET'), isTrue);
  });

  test('direct held answer read cancels its own transport on bearer rotation', () async {
    await signIn();
    final item = await selected(), lease = await session.access();
    fixture.entered = Completer<void>();
    fixture.held = Completer<void>();
    final caller = CancelToken();
    final read = directory.readAdmissionSubmittedChoices(
      school, item, lease, cancel: caller,
    );
    final refused = expectLater(read, throwsA(isA<DirectoryFailure>()));
    await fixture.entered!.future;
    final request = fixture.requests.singleWhere((r) => r.path == _answers);
    final count = fixture.requests.length;
    try {
      await session.access(rejected: lease);
      await refused.timeout(const Duration(seconds: 2));
      expect(request.cancelToken?.isCancelled, isTrue);
      expect(caller.isCancelled, isFalse);
    } finally {
      fixture.held!.complete();
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(fixture.requests, hasLength(count));
    expect(caller.isCancelled, isFalse);
  });

  testWidgets('submitted choices are explicit, ordered, hideable and never inferred on denial', (tester) async {
    await open(tester);
    expect(fixture.requests.where((r) => r.path == _answers), isEmpty);
    await tap(tester, _action);
    expect(find.text('1. $_label'), findsOneWidget);
    expect(find.text('2. $_label'), findsOneWidget);
    expect(find.text(_first), findsOneWidget);
    expect(find.text(_second), findsOneWidget);
    await tap(tester, 'Hide submitted form choices');
    expect(find.text(_first), findsNothing);
    fixture.answer = [];
    await tap(tester, _action);
    expect(find.text(_empty), findsOneWidget);
    fixture.status = 404;
    await tap(tester, 'Recheck submitted form choices');
    expect(find.text(_unavailable), findsOneWidget);
    expect(find.text(_empty), findsNothing);
    expect(find.text(_first), findsNothing);
    expect(fixture.requests.where((r) => r.path == _answers), hasLength(3));
    expect(fixture.requests.every((r) => r.method == 'GET'), isTrue);
  });

  testWidgets('app lock cancels held answer and discards late choices', (tester) async {
    await open(tester);
    fixture.entered = Completer<void>();
    fixture.held = Completer<void>();
    await tap(tester, _action, settle: false);
    for (var i = 0; i < 40 && !fixture.entered!.isCompleted; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(fixture.entered!.isCompleted, isTrue);
    final request = fixture.requests.singleWhere((r) => r.path == _answers);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(request.cancelToken?.isCancelled, isTrue);
    fixture.held!.complete();
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(_first), findsNothing);
    expect(find.text(_second), findsNothing);
    expect(fixture.requests.where((r) => r.path == _answers), hasLength(1));
    expect(tester.takeException(), isNull);
  });
}
