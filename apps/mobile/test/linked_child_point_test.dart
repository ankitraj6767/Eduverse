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
import 'package:material_ui/material_ui.dart' show AppLifecycleState, FilledButton, ListTile, OutlinedButton, Scrollable, TextButton;

import 'my_children_test.dart'
    show activeMember, otherMember, membershipPath, childrenPath, child, fullPage;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

String point(int n) => '$childrenPath/${child(n)['studentId']}';
const _freshName = 'Fresh synthetic linked child';
const _denied = 'This exact link could not be verified. No link status was inferred.';
const _confirmed = 'Current link confirmed by the school. This is a read-only check, not a change to your access.';

class _PointAdapter extends DirectoryAdapter {
  _PointAdapter() : super((_) => (404, null));
  bool multiPage = false, ranged = false;
  int status = 200, listNumber = 1;
  String? cache = 'no-store', wire;
  String mime = 'application/json';
  StreamController<Uint8List>? held;
  Completer<void>? entered;
  Map<String, Object?>? answer;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request, Stream<Uint8List>? data, Future<void>? cancel,
  ) async {
    requests.add(request);
    if (request.path.startsWith('$childrenPath/')) {
      final id = request.path.split('/').last;
      final headers = {
        Headers.contentTypeHeader: [mime],
        if (cache != null) 'cache-control': [cache!],
        if (ranged) 'content-range': ['items 0-0/2'],
      };
      entered?.complete();
      if (held != null) {
        return ResponseBody(held!.stream, status, headers: headers);
      }
      return ResponseBody.fromString(
        wire ?? jsonEncode(answer ?? {'studentId': id, 'displayName': _freshName}),
        status, headers: headers,
      );
    }
    final (code, payload) = switch (request.path) {
      membershipPath => (200, [activeMember]),
      childrenPath => (200, multiPage
          ? (request.queryParameters['after'] == null ? fullPage() : [child(51)])
          : [child(listNumber)]),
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
  late Dio dio;
  late SchoolDirectory directory;
  late _PointAdapter fixture;
  late DateTime clock;
  final school = SchoolMembership.fromJson(activeMember);
  final other = SchoolMembership.fromJson(otherMember);

  setUp(() {
    clock = now;
    fixture = _PointAdapter();
    session = WorkspaceSession(
      FakeAuth()..onRefresh = (_) => issued('rotated-child', expires: 600),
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
  Future<void> signIn() async {
    await session.restore();
    await session.signIn();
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
    final button = find.text('My children');
    await tester.scrollUntilVisible(button, 140);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }
  Future<void> waitForPoint(WidgetTester tester) async {
    // A protected point keeps its lease-expiry watcher active. Wait for the
    // observable terminal UI instead of requiring all frames to stop.
    bool terminal() => find.text(_confirmed).evaluate().isNotEmpty ||
        find.text(_denied).evaluate().isNotEmpty;
    for (var i = 0; i < 100 && !terminal(); i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      });
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(terminal(), isTrue, reason: 'Exact point did not finish within the bounded wait');
  }
  Future<void> tap(WidgetTester tester, String label, {bool settle = true}) async {
    final target = find.text(label);
    await tester.scrollUntilVisible(target, 140,
      scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
    await tester.pump();
    final visible = target.hitTestable();
    expect(visible, findsOneWidget);
    if (settle && label == 'Check this link') {
      await tester.runAsync(() async { await tester.tap(visible); });
    } else {
      await tester.tap(visible);
    }
    if (settle) {
      if (label == 'Check this link') {
        await waitForPoint(tester);
      } else {
        await tester.pumpAndSettle();
      }
    }
  }

  test('selected exact second-page child uses one private point and no list scan', () async {
    await signIn();
    fixture.multiPage = true;
    final first = await directory.myChildren(school);
    final second = await directory.myChildren(school, after: first.next);
    final lease = await session.access();
    final index = fixture.requests.length;
    expect(await directory.confirmLinkedChild(
      school, second, second.children.single, lease, cancel: CancelToken(),
    ), _freshName);
    final sent = fixture.requests.skip(index).single;
    expect(sent.path, point(51));
    expect(sent.queryParameters, isEmpty);
    expect(sent.data, isNull);
    expect(sent.method, 'GET');
    expect(sent.responseType, ResponseType.stream);
    expect(sent.followRedirects, isFalse);
    expect(sent.headers['Authorization'], 'Bearer access-initial');
    expect(sent.headers['Cache-Control'], 'no-store');
    expect(school.permissions, isEmpty);
  });

  test('foreign page, wrong row, other directory and retired lease refuse without dispatch', () async {
    await signIn();
    fixture.multiPage = true;
    final first = await directory.myChildren(school);
    final second = await directory.myChildren(school, after: first.next);
    final lease = await session.access();
    final start = fixture.requests.length;
    await expectLater(directory.confirmLinkedChild(other, first, first.children.first, lease, cancel: CancelToken()), failure(DirectoryFailureKind.forbidden));
    await expectLater(directory.confirmLinkedChild(school, first, second.children.single, lease, cancel: CancelToken()), failure(DirectoryFailureKind.forbidden));
    await expectLater(SchoolDirectory(dio, session).confirmLinkedChild(school, first, first.children.first, lease, cancel: CancelToken()), failure(DirectoryFailureKind.forbidden));
    await session.access(rejected: lease);
    await expectLater(directory.confirmLinkedChild(school, first, first.children.first, lease, cancel: CancelToken()), failure(DirectoryFailureKind.signInRequired));
    final nextLease = await session.access();
    session.suspendProtectedReads();
    await expectLater(directory.confirmLinkedChild(school, first, first.children.first, nextLease, cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    expect(fixture.requests, hasLength(start));
  });

  test('neutral missing, partial, cached, duplicate, mismatched and oversized point results never escape', () async {
    await signIn();
    final page = await directory.myChildren(school), lease = await session.access();
    Future<void> refuse() => expectLater(directory.confirmLinkedChild(
      school, page, page.children.single, lease, cancel: CancelToken(),
    ), throwsA(isA<DirectoryFailure>()));
    final index = fixture.requests.length;
    for (final status in [401, 403, 404, 206]) {
      fixture.status = status;
      await refuse();
    }
    fixture.status = 200;
    fixture.ranged = true;
    await refuse();
    fixture.ranged = false;
    for (final value in [null, 'public', 'no-store, max-age=0']) {
      fixture.cache = value;
      await refuse();
    }
    fixture.cache = 'no-store';
    fixture.mime = 'text/plain';
    await refuse();
    fixture.mime = 'application/json';
    for (final value in [
      jsonEncode(child(2)),
      jsonEncode({...child(1), 'extra': 'not allowed'}),
      jsonEncode({'studentId': child(1)['studentId']}),
      '{"studentId":"${child(1)['studentId']}","displayName":"one","displayName":"two"}',
      jsonEncode({...child(1), 'displayName': 'bad\nname'}),
      ' ' * 2049,
    ]) {
      fixture.wire = value;
      await refuse();
    }
    expect(fixture.requests.skip(index).map((r) => r.path), List.filled(15, point(1)));
    expect(fixture.requests.every((r) => r.method == 'GET'), isTrue);
  });

  test('held partial point cancels owned request on exact bearer rotation, not caller', () async {
    await signIn();
    final page = await directory.myChildren(school), lease = await session.access();
    final subscribed = Completer<void>(), detached = Completer<void>();
    final controller = StreamController<Uint8List>(
      onListen: subscribed.complete, onCancel: detached.complete,
    );
    fixture.held = controller;
    fixture.entered = Completer<void>();
    final caller = CancelToken();
    final pending = directory.confirmLinkedChild(
      school, page, page.children.single, lease, cancel: caller,
    );
    final refused = expectLater(pending, throwsA(isA<DirectoryFailure>()));
    await fixture.entered!.future;
    await subscribed.future.timeout(const Duration(seconds: 2));
    controller.add(Uint8List.fromList(utf8.encode('{"studentId":')));
    final request = fixture.requests.last;
    try {
      await session.access(rejected: lease);
      await refused.timeout(const Duration(seconds: 2));
      await detached.future.timeout(const Duration(seconds: 2));
      expect(request.cancelToken?.isCancelled, isTrue);
      expect(caller.isCancelled, isFalse);
    } finally {
      unawaited(controller.close());
    }
    expect(fixture.requests.map((r) => r.path), [childrenPath, point(1)]);
  });

  test('held point loses an expired bearer without refreshing or cancelling caller', () async {
    await signIn();
    final page = await directory.myChildren(school), lease = await session.access();
    final subscribed = Completer<void>(), detached = Completer<void>();
    final controller = StreamController<Uint8List>(
      onListen: subscribed.complete, onCancel: detached.complete,
    );
    fixture.held = controller;
    fixture.entered = Completer<void>();
    final caller = CancelToken();
    final pending = directory.confirmLinkedChild(
      school, page, page.children.single, lease, cancel: caller,
    );
    final refused = expectLater(pending, throwsA(isA<DirectoryFailure>()));
    await fixture.entered!.future;
    await subscribed.future.timeout(const Duration(seconds: 2));
    try {
      clock = now.add(const Duration(minutes: 6));
      await refused.timeout(const Duration(seconds: 2));
      await detached.future.timeout(const Duration(seconds: 2));
      expect(fixture.requests.last.cancelToken?.isCancelled, isTrue);
      expect(caller.isCancelled, isFalse);
    } finally {
      unawaited(controller.close());
    }
    expect(fixture.requests.map((r) => r.path), [childrenPath, point(1)]);
  });

  testWidgets('explicit check removes older names and uses fresh confirmation; denial is neutral', (tester) async {
    await open(tester);
    expect(find.text('Linked child 1'), findsOneWidget);
    expect(find.text('View family invoices'), findsOneWidget);
    expect(find.text('View released report cards'), findsOneWidget);
    expect(fixture.requests.where((r) => r.path == point(1)), isEmpty);
    await tap(tester, 'Check this link');
    expect(find.text(_freshName), findsOneWidget);
    expect(find.text(_confirmed), findsOneWidget);
    expect(find.text('Linked child 1'), findsNothing);
    expect(find.text(child(1)['studentId']!), findsNothing);
    expect(fixture.requests.map((r) => r.path), [membershipPath, childrenPath, point(1)]);
    await tap(tester, 'Back to linked children');
    expect(find.text(_freshName), findsNothing);
    expect(find.text('Linked child 1'), findsOneWidget);
    fixture.status = 404;
    await tap(tester, 'Check this link');
    expect(find.text(_denied), findsOneWidget);
    expect(find.text(_freshName), findsNothing);
    expect(find.text('Linked child 1'), findsNothing);
    expect(fixture.requests.map((r) => r.path), [membershipPath, childrenPath, point(1), childrenPath, point(1)]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('retired page control cannot point-read the old child after refresh', (tester) async {
    await open(tester);
    await tester.scrollUntilVisible(find.text('Check this link'), 140,
      scrollable: find.byType(Scrollable).first);
    final old = tester.widget<TextButton>(find.ancestor(
      of: find.text('Check this link'), matching: find.byType(TextButton),
    )).onPressed!;
    fixture.listNumber = 2;
    // Refresh is above the row; return to it without opening the old point.
    await tester.scrollUntilVisible(find.text('Refresh children'), -140,
      scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Refresh children'));
    await tester.pumpAndSettle();
    old();
    await tester.pumpAndSettle();
    expect(find.text('Linked child 2'), findsOneWidget);
    expect(fixture.requests.where((r) => r.path.startsWith('$childrenPath/')), isEmpty);
    await tap(tester, 'Check this link');
    expect(find.text(_freshName), findsOneWidget);
    expect(fixture.requests.last.path, point(2));
    expect(tester.takeException(), isNull);
    await tap(tester, 'Back to linked children');
  });

  testWidgets('app lock cancels a partial point and no late suffix or list fallback appears', (tester) async {
    await open(tester);
    final subscribed = Completer<void>(), detached = Completer<void>();
    final controller = StreamController<Uint8List>(
      onListen: subscribed.complete, onCancel: detached.complete,
    );
    fixture.held = controller;
    fixture.entered = Completer<void>();
    await tap(tester, 'Check this link', settle: false);
    for (var i = 0; i < 40 && !fixture.entered!.isCompleted; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(fixture.entered!.isCompleted, isTrue);
    for (var i = 0; i < 40 && !subscribed.isCompleted; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(subscribed.isCompleted, isTrue);
    controller.add(Uint8List.fromList(utf8.encode('{"studentId":')));
    await tester.pump();
    final request = fixture.requests.last;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(request.cancelToken?.isCancelled, isTrue);
    expect(detached.isCompleted, isTrue);
    controller.add(Uint8List.fromList(utf8.encode(
      '"${child(1)['studentId']}","displayName":"$_freshName"}',
    )));
    unawaited(controller.close());
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(_freshName), findsNothing);
    expect(find.text(_confirmed), findsNothing);
    expect(find.text('Linked child 1'), findsNothing);
    expect(fixture.requests.where((r) => r.path == point(1)), hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('idle observed name is scrubbed on expiry without an implicit point retry', (tester) async {
    await open(tester);
    await tap(tester, 'Check this link');
    expect(find.text(_freshName), findsOneWidget);
    clock = now.add(const Duration(minutes: 6));
    for (var i = 0; i < 40 && find.text(_denied).evaluate().isEmpty; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      });
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(find.text(_freshName), findsNothing);
    expect(find.text(_confirmed), findsNothing);
    expect(find.text(_denied), findsOneWidget);
    expect(fixture.requests.map((r) => r.path), [membershipPath, childrenPath, point(1)]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('back cancels held point, explicitly restores a fresh list and discards late suffix', (tester) async {
    await open(tester);
    final subscribed = Completer<void>(), detached = Completer<void>();
    final controller = StreamController<Uint8List>(
      onListen: subscribed.complete, onCancel: detached.complete,
    );
    fixture.held = controller;
    fixture.entered = Completer<void>();
    await tap(tester, 'Check this link', settle: false);
    for (var i = 0; i < 40 && !subscribed.isCompleted; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(subscribed.isCompleted, isTrue);
    controller.add(Uint8List.fromList(utf8.encode('{"studentId":')));
    await tester.pump();
    final original = fixture.requests.last;
    fixture.held = null;
    fixture.listNumber = 2;
    await tap(tester, 'Back to linked children');
    expect(original.cancelToken?.isCancelled, isTrue);
    expect(detached.isCompleted, isTrue);
    controller.add(Uint8List.fromList(utf8.encode(
      '"${child(1)['studentId']}","displayName":"$_freshName"}',
    )));
    unawaited(controller.close());
    await tester.pumpAndSettle();
    expect(find.text('Linked child 2'), findsOneWidget);
    expect(find.text('Linked child 1'), findsNothing);
    expect(find.text(_freshName), findsNothing);
    expect(fixture.requests.map((r) => r.path), [membershipPath, childrenPath, point(1), childrenPath]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('retired refresh and next controls cannot revive a list during or after a point', (tester) async {
    fixture.multiPage = true;
    await open(tester);
    final refresh = tester.widget<OutlinedButton>(find.ancestor(
      of: find.text('Refresh children'), matching: find.byType(OutlinedButton),
    )).onPressed!;
    final nextLabel = find.text('Next page');
    await tester.scrollUntilVisible(nextLabel, 300,
      scrollable: find.byType(Scrollable).first, maxScrolls: 80);
    final next = tester.widget<FilledButton>(find.ancestor(
      of: nextLabel, matching: find.byType(FilledButton),
    )).onPressed!;
    final firstName = find.text('Linked child 1');
    await tester.scrollUntilVisible(firstName, -300,
      scrollable: find.byType(Scrollable).first, maxScrolls: 80);
    final firstRow = find.ancestor(of: firstName, matching: find.byType(ListTile));
    final check = find.descendant(of: firstRow, matching: find.text('Check this link'));
    await Scrollable.ensureVisible(tester.element(check), alignment: 0.5);
    await tester.pump();
    final visibleCheck = check.hitTestable();
    expect(visibleCheck, findsOneWidget);
    final subscribed = Completer<void>();
    final controller = StreamController<Uint8List>(onListen: subscribed.complete);
    fixture.held = controller;
    await tester.tap(visibleCheck);
    for (var i = 0; i < 40 && !subscribed.isCompleted; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(subscribed.isCompleted, isTrue);
    expect(fixture.requests.map((r) => r.path), [membershipPath, childrenPath, point(1)]);
    refresh();
    next();
    await tester.pump(const Duration(milliseconds: 50));
    expect(fixture.requests.map((r) => r.path), [membershipPath, childrenPath, point(1)]);
    expect(find.text('Linked child 1'), findsNothing);

    fixture.held = null;
    controller.add(Uint8List.fromList(utf8.encode(jsonEncode({
      ...child(1), 'displayName': _freshName,
    }))));
    unawaited(controller.close());
    await waitForPoint(tester);
    expect(find.text(_freshName), findsOneWidget);
    refresh();
    next();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text(_freshName), findsOneWidget);
    expect(fixture.requests.map((r) => r.path), [membershipPath, childrenPath, point(1)]);

    // Only this explicit Back may start the fresh list load. Retired controls
    // still cannot dispatch after the replacement page returns.
    await tap(tester, 'Back to linked children');
    refresh();
    next();
    await tester.pumpAndSettle();
    expect(find.text(_freshName), findsNothing);
    expect(fixture.requests.map((r) => r.path), [membershipPath, childrenPath, point(1), childrenPath]);
    expect(tester.takeException(), isNull);
  });
}
