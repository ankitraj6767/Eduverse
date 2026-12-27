import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState, FilledButton, OutlinedButton, Scrollable, TextButton, TextField, TextFormField;

import 'class_roster_test.dart' show member;
import 'my_children_test.dart' show membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId, failure;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const _root = '/api/v1/schools/$schoolId/staff-surveys';
const _caps = '$_root/capabilities';
const _grant = 'surveys.manage';
const _closedTitle = 'Synthetic closed staff survey';
const _question = 'Synthetic question about schedules';
const _notice = 'Confidential, not anonymous. Your staff account is used to prevent duplicate responses. Only sufficiently large combined results are available to authorized staff.';
const _guidance = 'Ask about school work only. Do not include student or staff names, contact details, health information, or other sensitive personal information.';
const _unavailable = 'This private survey observation could not be verified. No status was inferred.';
const _enter = 'View closed survey definitions';

final _manageMember = {...member, 'permissions': [_grant]};
final _school = SchoolMembership.fromJson(_manageMember);
String _surveyId(int n) => 'ca02400c-7a20-41a0-8dc1-${n.toString().padLeft(12, '0')}';
String _point(int n) => '$_root/${_surveyId(n)}';
Map<String, Object?> _summary(int n, String state, [String? title]) => {
  'id': _surveyId(n), 'title': title ?? 'Synthetic $state survey $n',
  'state': state, 'revision': n,
};
const _questions = [
  {'prompt': _question, 'choices': ['Portal', 'Notice board']},
  {'prompt': 'Synthetic refresh question', 'choices': ['Morning', 'Afternoon']},
];

class _ClosedWire extends DirectoryAdapter {
  _ClosedWire() : super((_) => (404, null));
  bool manage = true, capable = true, lateManageLoss = false, lateCapabilityLoss = false,
      multi = false, range = false, wrongId = false;
  int status = 200, revision = 3;
  String state = 'CLOSED', title = _closedTitle, mime = 'application/json';
  String? cache = 'no-store', pointRaw, pageRaw;
  Object? questions = _questions;
  StreamController<Uint8List>? body;
  Completer<void>? entered;

  ResponseBody _response(Object? value, {bool point = false, bool page = false}) =>
      ResponseBody.fromString(
        (point ? pointRaw : page ? pageRaw : null) ?? jsonEncode(value),
        point || page ? status : 200,
        headers: {
          Headers.contentTypeHeader: [point || page ? mime : 'application/json'],
          if (!(point || page) || cache != null)
            'cache-control': [point || page ? cache! : 'no-store'],
          if ((point || page) && range) 'content-range': ['bytes 0-10/20'],
        },
      );

  @override
  Future<ResponseBody> fetch(
    RequestOptions request, Stream<Uint8List>? data, Future<void>? cancel,
  ) async {
    requests.add(request);
    if (request.method != 'GET') return ResponseBody.fromString('{}', 405);
    if (request.path == membershipPath) {
      return _response([{..._manageMember, 'permissions': [if (manage) _grant]}]);
    }
    if (request.path == _caps) {
      return _response({
        'canManage': capable, 'canRespond': false, 'canReadResults': false,
        'privacyNotice': _notice, 'authorGuidance': _guidance,
      });
    }
    if (request.path == _root) {
      final value = multi
          ? (request.queryParameters['after'] == null
              ? [
                  for (var n = 1; n <= 13; n++)
                    _summary(n, n == 3 || n == 13 ? 'CLOSED' : 'OPEN',
                      n == 3 ? _closedTitle : null),
                ]
              : [_summary(13, 'CLOSED')])
          : [_summary(1, 'DRAFT'), _summary(2, 'OPEN'), _summary(3, 'CLOSED', _closedTitle)];
      return _response(value, page: true);
    }
    if (request.path == _point(1)) {
      return _response({
        ..._summary(1, 'DRAFT'),
        'questions': [
          {'prompt': 'Synthetic draft prompt', 'choices': ['First', 'Second', 'Third']},
          {'prompt': 'Synthetic second draft prompt', 'choices': ['Morning', 'Evening']},
        ],
      });
    }
    if (request.path == _point(3) || request.path == _point(13)) {
      entered?.complete();
      if (lateManageLoss) manage = false;
      if (lateCapabilityLoss) capable = false;
      if (body != null) {
        return ResponseBody(body!.stream, 200, headers: {
          Headers.contentTypeHeader: ['application/json'],
          'cache-control': ['no-store'],
        });
      }
      final n = request.path == _point(3) ? 3 : 13;
      return _response({
        'id': _surveyId(wrongId ? 2 : n),
        'title': n == 3 ? title : 'Synthetic CLOSED survey 13',
        'state': state, 'revision': n == 3 ? revision : 13,
        'questions': questions,
      }, point: true);
    }
    return ResponseBody.fromString('{}', 404);
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _ClosedWire fixture;
  late DateTime clock;
  setUp(() {
    clock = now;
    fixture = _ClosedWire();
    session = WorkspaceSession(
      FakeAuth()..onRefresh = (_) => issued('closed-rotated', expires: 600),
      MemoryVault(), now: () => clock,
    );
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = fixture;
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });
  Future<AccessLease> signIn() async {
    await session.restore();
    await session.signIn();
    return session.access();
  }
  Future<ClosedStaffSurveyPage> page(AccessLease lease) =>
      directory.readClosedStaffSurveyPage(_school, lease, cancel: CancelToken());

  Future<void> tap(WidgetTester tester, String label, {bool settle = true}) async {
    final target = find.text(label).hitTestable();
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(target, 140, scrollable: find.byType(Scrollable).first);
    }
    expect(target, findsOneWidget);
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }
  // The bounded streaming adapter completes work on the real event queue.
  // Keep real input dispatch and alternate real drains with widget frames;
  // never infer a completed private read merely because animations settle.
  Future<void> waitArchive(
    WidgetTester tester, bool Function() ready, String description,
  ) async {
    for (var i = 0; i < 100 && !ready(); i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      });
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(ready(), isTrue, reason: description);
  }

  Future<void> tapArchive(
    WidgetTester tester, String label, {String? expected}
  ) async {
    final target = find.text(label).hitTestable();
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(target, 140, scrollable: find.byType(Scrollable).first);
      await tester.pump();
    }
    expect(target, findsOneWidget);
    await tester.runAsync(() async { await tester.tap(target); });
    if (expected != null) {
      await waitArchive(tester, () => find.text(expected).evaluate().isNotEmpty,
        'Expected archive state: $expected');
      expect(find.text(expected), findsOneWidget);
    }
  }

  Future<void> open(WidgetTester tester, {bool archive = true}) async {
    await signIn();
    await tester.pumpWidget(ProviderScope(
      overrides: [workspaceProvider.overrideWithValue(WorkspaceRuntime(session, directory))],
      child: const EduverseApp(initialLocation: '/workspace'),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oak Grove'));
    await tester.pumpAndSettle();
    await tap(tester, 'Edit staff survey drafts');
    if (archive) await tap(tester, _enter);
    expect(fixture.requests.where((r) => r.path.startsWith(_root)), isEmpty);
  }

  test('page validates hidden lookahead and filters closed rows; exact selected definition has no result access', () async {
    final lease = await signIn();
    fixture.multi = true;
    final first = await page(lease);
    expect(first.surveys.single.title, _closedTitle);
    expect(first.hasNext, isTrue);
    expect(fixture.requests.map((r) => r.path), [membershipPath, _caps, _root, membershipPath, _caps]);
    final before = fixture.requests.length;
    final definition = await directory.readExactClosedStaffSurvey(
      _school, first, first.surveys.single, lease, cancel: CancelToken(),
    );
    expect(definition.title, _closedTitle);
    expect(definition.revision, 3);
    expect(definition.questions.map((q) => q.prompt), [_question, 'Synthetic refresh question']);
    expect(definition.questions.first.choices, ['Portal', 'Notice board']);
    expect(fixture.requests.skip(before).map((r) => r.path), [membershipPath, _caps, _point(3), membershipPath, _caps]);
    final second = await directory.readClosedStaffSurveyPage(_school, lease, after: first, cancel: CancelToken());
    expect(second.surveys.single.revision, 13);
    final list = fixture.requests.where((r) => r.path == _root).toList();
    expect(list.first.queryParameters, {'limit': 13});
    expect(list.last.queryParameters, {'limit': 13, 'after': _surveyId(12)});
    for (final r in fixture.requests) {
      expect(r.method, 'GET');
      expect(r.data, isNull);
      expect(r.followRedirects, isFalse);
      expect(r.responseType, ResponseType.stream);
      expect(r.headers['Authorization'], 'Bearer access-initial');
      expect(r.headers['Cache-Control'], 'no-store');
      expect(r.path.endsWith('/results') || r.path.contains('my-staff-surveys'), isFalse);
    }
    expect(fixture.requests.singleWhere((r) => r.path == _point(3)).queryParameters, isEmpty);
  });

  test('an empty closed page with lookahead never silently scans the next page', () async {
    final lease = await signIn();
    fixture.pageRaw = jsonEncode([
      for (var n = 1; n <= 12; n++) _summary(n, 'OPEN'),
      _summary(13, 'CLOSED'),
    ]);
    final first = await page(lease);
    expect(first.surveys, isEmpty);
    expect(first.hasNext, isTrue);
    expect(fixture.requests.where((r) => r.path == _root), hasLength(1));
    fixture.pageRaw = null;
    fixture.multi = true;
    final second = await directory.readClosedStaffSurveyPage(
      _school, lease, after: first, cancel: CancelToken(),
    );
    expect(second.surveys.single.revision, 13);
    expect(fixture.requests.where((r) => r.path == _root), hasLength(2));
  });

  test('foreign school, wrong chosen page row and old bearer do not dispatch', () async {
    final lease = await signIn();
    fixture.multi = true;
    final first = await page(lease);
    final second = await directory.readClosedStaffSurveyPage(_school, lease, after: first, cancel: CancelToken());
    final before = fixture.requests.length;
    Future<void> refuse(SchoolDirectory source, SchoolMembership school, ClosedStaffSurveyPage issued, ClosedStaffSurveyChoice row, AccessLease access) =>
        expectLater(source.readExactClosedStaffSurvey(school, issued, row, access, cancel: CancelToken()),
          throwsA(isA<DirectoryFailure>()));
    await refuse(directory, SchoolMembership.fromJson({...otherMember, 'permissions': [_grant]}), first, first.surveys.single, lease);
    await refuse(directory, _school, first, second.surveys.single, lease);
    await refuse(SchoolDirectory(dio, session), _school, first, first.surveys.single, lease);
    await session.access(rejected: lease);
    await refuse(directory, _school, first, first.surveys.single, lease);
    expect(fixture.requests, hasLength(before));
  });

  test('current independent module/manage denial before and after the exact response is fail closed', () async {
    final lease = await signIn();
    final respondent = SchoolMembership.fromJson({
      ...member, 'permissions': ['surveys.respond', 'surveys.results.read'],
    });
    await expectLater(directory.readClosedStaffSurveyPage(
      respondent, lease, cancel: CancelToken(),
    ), failure(DirectoryFailureKind.forbidden));
    expect(fixture.requests, isEmpty);
    fixture.manage = false;
    await expectLater(page(lease), failure(DirectoryFailureKind.forbidden));
    expect(fixture.requests.map((r) => r.path), [membershipPath]);
    fixture.manage = true;
    fixture.capable = false;
    await expectLater(page(lease), failure(DirectoryFailureKind.forbidden));
    expect(fixture.requests.where((r) => r.path == _root), isEmpty);
    fixture.capable = true;
    final selected = await page(lease);
    Future<void> refuse() => expectLater(directory.readExactClosedStaffSurvey(
      _school, selected, selected.surveys.single, lease, cancel: CancelToken(),
    ), throwsA(isA<DirectoryFailure>()));
    fixture.lateManageLoss = true;
    await refuse();
    fixture.lateManageLoss = false;
    fixture.manage = true;
    fixture.lateCapabilityLoss = true;
    await refuse();
    expect(fixture.requests.where((r) => r.path == _point(3)), hasLength(2));
    expect(fixture.requests.every((r) => r.method == 'GET'), isTrue);
  });

  test('invalid page and exact private records do not produce closed content or a result status', () async {
    final lease = await signIn();
    fixture.pageRaw = jsonEncode([_summary(3, 'CLOSED'), _summary(2, 'OPEN')]);
    await expectLater(page(lease), throwsA(isA<DirectoryFailure>()));
    fixture.pageRaw = jsonEncode(List.generate(14, (n) => _summary(n + 1, 'CLOSED')));
    await expectLater(page(lease), throwsA(isA<DirectoryFailure>()));
    fixture.pageRaw = null;
    final selected = await page(lease);
    Future<void> refuse() => expectLater(directory.readExactClosedStaffSurvey(
      _school, selected, selected.surveys.single, lease, cancel: CancelToken(),
    ), throwsA(isA<DirectoryFailure>()));
    for (final code in [401, 403, 404, 206]) {
      fixture.status = code;
      await refuse();
    }
    fixture.status = 200;
    fixture.range = true;
    await refuse();
    fixture.range = false;
    for (final header in [null, 'public', 'no-store, max-age=0']) {
      fixture.cache = header;
      await refuse();
    }
    fixture.cache = 'no-store';
    fixture.mime = 'text/plain';
    await refuse();
    fixture.mime = 'application/json';
    fixture.wrongId = true;
    await refuse();
    fixture.wrongId = false;
    fixture.state = 'OPEN';
    await refuse();
    fixture.state = 'CLOSED';
    fixture.revision++;
    await refuse();
    fixture.revision = 3;
    fixture.title = 'Different synthetic title';
    await refuse();
    fixture.title = _closedTitle;
    for (final value in [
      '{"id":"${_surveyId(3)}","title":"$_closedTitle","state":"CLOSED","revision":3,"revision":3,"questions":[]}',
      jsonEncode({..._summary(3, 'CLOSED', _closedTitle), 'questions': [], 'counts': []}),
      jsonEncode({..._summary(3, 'CLOSED', _closedTitle), 'questions': [{'prompt': _question, 'choices': ['same', 'same']}]}),
      ' ' * (32 * 1024 + 1),
    ]) {
      fixture.pointRaw = value;
      await refuse();
    }
    expect(fixture.requests.where((r) => r.path == _point(3)), hasLength(17));
    expect(fixture.requests.every((r) => r.method == 'GET'), isTrue);
  });

  for (final expire in [false, true]) {
    test('held exact definition clears its owned partial buffer on ${expire ? 'expiry' : 'bearer rotation'}', () async {
      final lease = await signIn();
      final selected = await page(lease);
      final subscribed = Completer<void>(), detached = Completer<void>();
      final controller = StreamController<Uint8List>(
        onListen: subscribed.complete, onCancel: detached.complete,
      );
      fixture.body = controller;
      fixture.entered = Completer<void>();
      final caller = CancelToken();
      final read = directory.readExactClosedStaffSurvey(
        _school, selected, selected.surveys.single, lease, cancel: caller,
      );
      final refused = expectLater(read, throwsA(isA<DirectoryFailure>()));
      await fixture.entered!.future;
      await subscribed.future.timeout(const Duration(seconds: 2));
      controller.add(Uint8List.fromList(utf8.encode('{"id":')));
      final exact = fixture.requests.last;
      final before = fixture.requests.length;
      try {
        if (expire) {
          clock = now.add(const Duration(minutes: 6));
        } else {
          await session.access(rejected: lease);
        }
        await refused.timeout(const Duration(seconds: 2));
        await detached.future.timeout(const Duration(seconds: 2));
        expect(exact.cancelToken?.isCancelled, isTrue);
        expect(caller.isCancelled, isFalse);
        expect(fixture.requests, hasLength(before));
      } finally {
        unawaited(controller.close());
      }
    });
  }

  testWidgets('manager explicitly browses closed definitions only and never renders results or controls', (tester) async {
    await open(tester);
    fixture.multi = true;
    final initialLoad = tester.widget<OutlinedButton>(find.ancestor(
      of: find.text('Load closed definitions'), matching: find.byType(OutlinedButton),
    )).onPressed!;
    await tapArchive(tester, 'Load closed definitions', expected: 'View closed definition: $_closedTitle · Revision 3');
    expect(find.textContaining('Synthetic OPEN survey'), findsNothing);
    expect(find.textContaining('Synthetic CLOSED survey 13'), findsNothing);
    final oldNext = tester.widget<OutlinedButton>(find.ancestor(
      of: find.text('Next closed definitions page'), matching: find.byType(OutlinedButton),
    )).onPressed!;
    await tapArchive(tester, 'View closed definition: $_closedTitle · Revision 3', expected: 'Closed · Revision 3');
    expect(find.text(_closedTitle), findsOneWidget);
    expect(find.text('Closed · Revision 3'), findsOneWidget);
    expect(find.text('1. $_question'), findsOneWidget);
    expect(find.text('1. Portal'), findsOneWidget);
    expect(find.text('2. Notice board'), findsOneWidget);
    expect(find.textContaining(_surveyId(3)), findsNothing);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('Review draft edits'), findsNothing);
    expect(find.text('Review permanent survey closure'), findsNothing);
    final before = fixture.requests.length;
    oldNext();
    await tester.pumpAndSettle();
    expect(fixture.requests, hasLength(before));
    expect(find.text('1. $_question'), findsOneWidget);
    await tap(tester, 'Back to closed definitions');
    initialLoad();
    await tester.pumpAndSettle();
    expect(find.text('1. $_question'), findsNothing);
    expect(fixture.requests, hasLength(before));
    await tap(tester, 'Return to survey drafts');
    expect(find.text('Load private drafts'), findsOneWidget);
    expect(fixture.requests.every((r) => r.method == 'GET'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('held private definition is detached on app lock; late suffix is never displayed', (tester) async {
    await open(tester);
    await tapArchive(tester, 'Load closed definitions', expected: 'View closed definition: $_closedTitle · Revision 3');
    final subscribed = Completer<void>(), detached = Completer<void>();
    final controller = StreamController<Uint8List>(
      onListen: subscribed.complete, onCancel: detached.complete,
    );
    fixture.body = controller;
    await tapArchive(tester, 'View closed definition: $_closedTitle · Revision 3');
    await waitArchive(tester, () => subscribed.isCompleted, 'Held exact body subscribed');
    expect(subscribed.isCompleted, isTrue);
    controller.add(Uint8List.fromList(utf8.encode('{"id":')));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    });
    await tester.pump();
    final request = fixture.requests.last;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await waitArchive(tester, () => detached.isCompleted, 'Held exact body detached on lock');
    await tester.pumpAndSettle();
    expect(request.cancelToken?.isCancelled, isTrue);
    expect(detached.isCompleted, isTrue);
    controller.add(Uint8List.fromList(utf8.encode('"late synthetic suffix"}')));
    unawaited(controller.close());
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('1. $_question'), findsNothing);
    expect(find.text(_closedTitle), findsNothing);
    expect(fixture.requests.where((r) => r.path == _point(3)), hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('idle observed definition is cleared on bearer expiry; neutral denial never infers empty', (tester) async {
    await open(tester);
    final initialLoad = tester.widget<OutlinedButton>(find.ancestor(
      of: find.text('Load closed definitions'), matching: find.byType(OutlinedButton),
    )).onPressed!;
    await tapArchive(tester, 'Load closed definitions', expected: 'View closed definition: $_closedTitle · Revision 3');
    fixture.status = 404;
    await tapArchive(tester, 'View closed definition: $_closedTitle · Revision 3', expected: _unavailable);
    expect(find.text(_unavailable), findsOneWidget);
    expect(find.text('No closed definitions on this page.'), findsNothing);
    expect(find.text('1. $_question'), findsNothing);
    final deniedCount = fixture.requests.length;
    initialLoad();
    await tester.pumpAndSettle();
    expect(fixture.requests, hasLength(deniedCount));
    fixture.status = 200;
    await tapArchive(tester, 'Load closed definitions', expected: 'View closed definition: $_closedTitle · Revision 3');
    await tapArchive(tester, 'View closed definition: $_closedTitle · Revision 3', expected: 'Closed · Revision 3');
    expect(find.text('1. $_question'), findsOneWidget);
    final before = fixture.requests.length;
    clock = now.add(const Duration(minutes: 6));
    await waitArchive(tester, () => find.text('1. $_question').evaluate().isEmpty,
      'Previously observed definition cleared after bearer expiry');
    expect(find.text('1. $_question'), findsNothing);
    expect(find.text(_closedTitle), findsNothing);
    expect(fixture.requests, hasLength(before));
    expect(tester.takeException(), isNull);
  });

  testWidgets('retired draft edit controls cannot mutate the archive or a new exact draft', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await open(tester, archive: false);
    final initialDraftLoad = tester.widget<OutlinedButton>(find.ancestor(
      of: find.text('Load private drafts'), matching: find.byType(OutlinedButton),
    )).onPressed!;
    await tap(tester, 'Load private drafts');
    await tap(tester, 'Edit draft: Synthetic DRAFT survey 1 · Revision 1');

    // Capture real existing controls while the original draft is editable.
    void Function() textAction(String label) => tester.widget<TextButton>(
      find.ancestor(of: find.text(label).first, matching: find.byType(TextButton)),
    ).onPressed!;
    void Function() outlined(String label) => tester.widget<OutlinedButton>(
      find.ancestor(of: find.text(label), matching: find.byType(OutlinedButton)),
    ).onPressed!;
    void Function() filled(String label) => tester.widget<FilledButton>(
      find.ancestor(of: find.text(label), matching: find.byType(FilledButton)),
    ).onPressed!;
    final retired = [
      initialDraftLoad,
      textAction('Remove question 1'),
      textAction('Move question 1 down'),
      textAction('Add choice to question 1'),
      textAction('Remove choice 1'),
      textAction('Move choice 1 down'),
      outlined('Add question'),
      filled('Review draft edits'),
    ];
    await tap(tester, 'Discard edits and return to draft list');
    await tap(tester, _enter);
    final start = fixture.requests.length;
    for (final action in retired) {
      action();
    }
    await tester.pumpAndSettle();
    expect(fixture.requests, hasLength(start));
    expect(find.text('Load closed definitions'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    expect(tester.takeException(), isNull);

    await tap(tester, 'Return to survey drafts');
    initialDraftLoad();
    await tester.pumpAndSettle();
    expect(fixture.requests, hasLength(start));
    await tap(tester, 'Load private drafts');
    await tap(tester, 'Edit draft: Synthetic DRAFT survey 1 · Revision 1');
    List<String> fields() => tester.widgetList<TextField>(find.byType(TextField))
        .map((field) => field.controller?.text ?? '').toList();
    final fresh = fields();
    expect(fresh, ['Synthetic DRAFT survey 1', 'Synthetic draft prompt',
      'First', 'Second', 'Third', 'Synthetic second draft prompt', 'Morning', 'Evening']);
    final before = fixture.requests.length;
    for (final action in retired) {
      action();
    }
    await tester.pumpAndSettle();
    expect(fields(), fresh);
    expect(fixture.requests, hasLength(before));
    expect(fixture.requests.every((request) => request.method == 'GET'), isTrue);
    expect(tester.takeException(), isNull);
  });
}
