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
import 'package:material_ui/material_ui.dart' show AppLifecycleState, Scrollable, SizedBox;

import 'assigned_classes_test.dart' show firstAssignment, myClassesPath, membershipPath;
import 'workspace_directory_test.dart' show allowedSchool, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _assigned = 'conferences.slots.assigned';
const _manager = 'conferences.slots.manage';
const _capability = '/api/v1/schools/$schoolId/conference-capabilities';
final _route = '/api/v1/schools/$schoolId/academic-years/${firstAssignment['yearId']}'
    '/classes/${firstAssignment['classId']}/my-conference-slots';
const _title = 'My recorded conference slots';
const _entry = 'My conference schedule';
const _utc = '2028-02-29 04:30 UTC to 2028-02-29 04:50 UTC';
const _canary = 'PRIVATE SYNTHETIC CONFERENCE AUTHOR';

String _id(int n) => 'a1000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';
Map<String, Object?> _slot(int n, {bool reserved = true, String state = 'OPEN'}) => {
  'id': _id(n), 'label': _canary, 'facilitatorLabel': _canary,
  'startsAt': '2028-02-29T10:00:00+05:30', 'endsAt': '2028-02-29T10:20:00+05:30',
  'timezone': 'Asia/Kolkata', 'revision': n, 'state': state, 'reserved': reserved,
};
ResponseBody _wire(Object? value, {String? raw, int status = 200, bool private = true,
    bool partial = false}) => ResponseBody.fromString(raw ?? jsonEncode(value), status,
      headers: {'content-type': ['application/json'], if (private) 'cache-control': ['no-store'],
        if (partial) 'content-range': ['bytes 0-2/20']});

class _OwnWire implements HttpClientAdapter {
  List<String> permissions = [_assigned];
  bool lostGrant = false, lostAssignment = false, lostModule = false;
  int reads = 0;
  final calls = <RequestOptions>[];
  FutureOr<ResponseBody> Function(RequestOptions)? onSlots;
  FutureOr<ResponseBody> Function(RequestOptions)? onFinalClass;
  FutureOr<ResponseBody> Function(RequestOptions)? onFinalCapability;
  @override
  Future<ResponseBody> fetch(RequestOptions request, Stream<Uint8List>? body, Future<void>? cancel) async {
    calls.add(request);
    if (request.method != 'GET') {
      return _wire(null, status: 405);
    }
    if (request.path == _route) {
      reads++;
      return await (onSlots?.call(request) ?? _wire([_slot(1)]));
    }
    if (reads > 0 && request.path == myClassesPath && onFinalClass != null) {
      return await onFinalClass!(request);
    }
    if (reads > 0 && request.path == _capability && onFinalCapability != null) {
      return await onFinalCapability!(request);
    }
    return switch (request.path) {
      membershipPath => _wire([{...allowedSchool,
        'permissions': lostGrant && reads > 0 ? [_manager] : permissions}]),
      myClassesPath => _wire(lostAssignment && reads > 0 ? [] : [firstAssignment]),
      _capability => lostModule && reads > 0 ? _wire(null, status: 403) :
        _wire({'timezone': 'Asia/Kolkata', 'canPlanForOthers': permissions.contains(_manager)}),
      _ => _wire(null, status: 404),
    };
  }
  @override
  void close({bool force = false}) {}
}

void main() {
  late _OwnWire api;
  late Dio dio;
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late DateTime clock;

  setUp(() async {
    clock = now;
    api = _OwnWire();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))..httpClientAdapter = api;
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => clock);
    directory = SchoolDirectory(dio, session);
    await session.restore();
    await session.signIn();
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<OwnConferenceScheduleAccess> access() async {
    final school = SchoolMembership.fromJson({...allowedSchool, 'permissions': api.permissions});
    final assigned = (await directory.myClasses(school)).single;
    return directory.openOwnConferenceSchedule(school, assigned, await session.access());
  }

  test('own-only endpoint with a dual grant, exact proofs and opaque paging, no write', () async {
    api.permissions = [_assigned, _manager];
    api.onSlots = (r) => r.queryParameters['after'] == _id(20)
        ? _wire([_slot(21, reserved: false, state: 'CANCELLED')])
        : _wire(List.generate(21, (i) => _slot(i + 1)));
    final scope = await access();
    api.calls.clear();
    final page = await directory.readOwnConferenceSchedule(scope, cancel: CancelToken());
    expect(page.slots, hasLength(20));
    expect(page.slots.first.state, ManagedConferenceSlotState.recordedReserved);
    expect(api.calls.map((r) => r.path), [
      membershipPath, myClassesPath, _capability, membershipPath, _route,
      membershipPath, myClassesPath, _capability, membershipPath,
    ]);
    expect(api.calls[4].queryParameters, {'limit': 21});
    final next = await directory.readOwnConferenceSchedule(scope,
      after: page.next, cancel: CancelToken());
    expect(next.slots.single.state, ManagedConferenceSlotState.cancelled);
    expect(api.calls.where((r) => r.path == _route).last.queryParameters,
      {'limit': 21, 'after': _id(20)});
    final unrelated = await access();
    await expectLater(directory.readOwnConferenceSchedule(unrelated,
      after: page.next, cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    scope.dispose();
    unrelated.dispose();
    expect(api.calls.every((r) => r.method == 'GET' && r.data == null &&
      r.followRedirects == false), isTrue);
  });

  for (final loss in ['grant', 'assignment', 'module']) {
    test('late $loss loss refuses the recorded page even with a manager grant', () async {
      api.permissions = [_assigned, _manager];
      final scope = await access();
      api.lostGrant = loss == 'grant';
      api.lostAssignment = loss == 'assignment';
      api.lostModule = loss == 'module';
      await expectLater(directory.readOwnConferenceSchedule(scope,
        cancel: CancelToken()), throwsA(anything));
      expect(api.reads, 1);
      scope.dispose();
    });
  }

  for (final held in ['class', 'capability']) {
    test('literal grant loss during held final $held proof cannot use manager fallback', () async {
      api.permissions = [_assigned, _manager];
      final scope = await access();
      final entered = Completer<void>(), heldReply = Completer<ResponseBody>();
      Future<ResponseBody> waitForRelease(RequestOptions _) {
        entered.complete();
        return heldReply.future;
      }
      if (held == 'class') {
        api.onFinalClass = waitForRelease;
      } else {
        api.onFinalCapability = waitForRelease;
      }
      final pending = directory.readOwnConferenceSchedule(scope, cancel: CancelToken());
      final refused = expectLater(pending, throwsA(isA<DirectoryFailure>()));
      await entered.future;
      api.lostGrant = true;
      heldReply.complete(held == 'class' ? _wire([firstAssignment]) :
        _wire({'timezone': 'Asia/Kolkata', 'canPlanForOthers': true}));
      await refused;
      expect(api.reads, 1);
      expect(api.calls.last.path, membershipPath);
      scope.dispose();
    });
  }

  for (final malformed in ['extra', 'duplicate', 'unordered', 'partial', 'status', 'cache', 'oversize']) {
    test('rejects $malformed response without a second slot request', () async {
      api.onSlots = (_) => switch (malformed) {
        'extra' => _wire([{..._slot(1), 'bookingId': _id(2)}]),
        'duplicate' => _wire(null, raw: jsonEncode([_slot(1)]).replaceFirst(
          '"reserved":true', '"reserved":false,"reserved":true')),
        'unordered' => _wire([_slot(2), _slot(1)]),
        'partial' => _wire([_slot(1)], partial: true),
        'status' => _wire([_slot(1)], status: 206),
        'cache' => _wire([_slot(1)], private: false),
        'oversize' => _wire(List.generate(22, (i) => _slot(i + 1))),
        _ => throw StateError('unknown test'),
      };
      final scope = await access();
      await expectLater(directory.readOwnConferenceSchedule(scope, cancel: CancelToken()),
        throwsA(anything));
      expect(api.reads, 1);
      scope.dispose();
    });
  }

  Future<void> tap(WidgetTester tester, String label, {bool settle = true}) async {
    final hit = find.text(label).hitTestable();
    if (hit.evaluate().isEmpty) {
      await tester.scrollUntilVisible(hit, 100, scrollable: find.byType(Scrollable).first);
    }
    expect(hit, findsOneWidget);
    await tester.tap(hit);
    if (settle) {
      await tester.pumpAndSettle();
    }
  }

  Future<void> toClass(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(ProviderScope(overrides: [
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session, directory)),
    ], child: const EduverseApp(initialLocation: '/workspace')));
    await tester.pumpAndSettle();
    for (final label in ['Oak Grove', 'My classes', 'My assigned Grade One']) {
      await tap(tester, label);
    }
  }

  testWidgets('assigned educator explicitly loads only an own historical projection', (tester) async {
    await toClass(tester);
    await tap(tester, _entry);
    expect(find.text(_title), findsOneWidget);
    expect(api.reads, 0);
    await tap(tester, 'Load my recorded slots');
    expect(find.text(_utc), findsOneWidget);
    expect(find.textContaining('Recorded reserved'), findsOneWidget);
    expect(find.textContaining(_canary), findsNothing);
    expect(find.textContaining(_id(1)), findsNothing);
    expect(api.reads, 1);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(api.calls.every((r) => r.method == 'GET'), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('manager-only role never receives own assigned entry', (tester) async {
    api.permissions = [_manager];
    await toClass(tester);
    expect(find.text(_entry), findsNothing);
    expect(api.reads, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('silent post-header partial body detaches on raw suspension and old cursor stays retired', () async {
    api.onSlots = (_) => _wire(List.generate(21, (i) => _slot(i + 1)));
    final scope = await access();
    final first = await directory.readOwnConferenceSchedule(scope, cancel: CancelToken());
    final cursor = first.next;
    expect(cursor, isNotNull);
    final listening = Completer<void>(), detached = Completer<void>();
    final stream = StreamController<Uint8List>(
      onListen: () => listening.complete(),
      onCancel: () => detached.complete(),
    );
    api.onSlots = (_) => ResponseBody(stream.stream, 200,
      headers: {'content-type': ['application/json'], 'cache-control': ['no-store']});
    final caller = CancelToken();
    final pending = directory.readOwnConferenceSchedule(scope, after: cursor, cancel: caller);
    final refused = expectLater(pending, throwsA(anything));
    await listening.future.timeout(const Duration(seconds: 2));
    expect(stream.hasListener, isTrue);
    stream.add(Uint8List.fromList(utf8.encode('[')));
    // Deliver the partial private body in a real async event turn.
    await Future<void>.delayed(Duration.zero);
    final request = api.calls.where((r) => r.path == _route).last;
    final epoch = session.suspendProtectedReads();
    expect(scope.isCurrent, isFalse);
    expect(request.cancelToken?.isCancelled, isTrue);
    expect(caller.isCancelled, isFalse);
    await detached.future.timeout(const Duration(seconds: 2));
    expect(stream.hasListener, isFalse);
    await refused.timeout(const Duration(seconds: 2));
    // A hostile late completion cannot revive the cancelled result or cursor.
    stream.add(Uint8List.fromList(utf8.encode('${jsonEncode(_slot(21))}]')));
    await stream.close().timeout(const Duration(seconds: 2));
    await session.resumeProtectedReads(epoch, revalidate: true);
    expect(session.protectedReadsSuspended, isFalse);
    expect(scope.isCurrent, isFalse);
    final calls = api.calls.length;
    await expectLater(directory.readOwnConferenceSchedule(scope, after: cursor,
      cancel: caller), throwsA(isA<DirectoryFailure>()));
    expect(api.calls.length, calls);
    final fresh = await access();
    final afterDiscovery = api.calls.length;
    await expectLater(directory.readOwnConferenceSchedule(fresh, after: cursor,
      cancel: caller), throwsA(isA<DirectoryFailure>()));
    expect(api.calls.length, afterDiscovery);
    expect(api.reads, 2);
    expect(caller.isCancelled, isFalse);
    fresh.dispose();
    scope.dispose();
  });

  testWidgets('raw lock cancels held own response and requires fresh class selection', (tester) async {
    final held = Completer<ResponseBody>();
    api.onSlots = (_) => held.future;
    await toClass(tester);
    await tap(tester, _entry);
    await tap(tester, 'Load my recorded slots', settle: false);
    for (var i = 0; i < 30 && api.reads == 0; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(api.reads, 1);
    expect(find.text(_title), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'), findsOneWidget);
    expect(api.calls.where((r) => r.path == _route).single.cancelToken?.isCancelled, isTrue);
    expect(find.text(_title), findsNothing);
    expect(find.text(_utc), findsNothing);
    held.complete(_wire([_slot(1)]));
    await tester.pumpAndSettle();
    expect(find.text(_utc), findsNothing);
    expect(find.textContaining(_canary), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    // Wait only for the real fresh-picker condition, not unrelated animations.
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      if (!session.protectedReadsSuspended && find.text('Oak Grove').evaluate().isNotEmpty) {
        break;
      }
    }
    expect(session.protectedReadsSuspended, isFalse);
    expect(find.text('Oak Grove'), findsOneWidget);
    expect(find.text(_title), findsNothing);
    expect(find.text(_utc), findsNothing);
    expect(find.textContaining(_canary), findsNothing);
    expect(api.reads, 1);
    for (final step in [
      ('Oak Grove', 'My classes'),
      ('My classes', 'My assigned Grade One'),
      ('My assigned Grade One', 'Class roster'),
    ]) {
      await tap(tester, step.$1, settle: false);
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        if (find.text(step.$2).evaluate().isNotEmpty) {
          break;
        }
      }
      expect(find.text(step.$2), findsOneWidget);
      expect(api.reads, 1);
    }
    final freshEntry = find.text(_entry).hitTestable();
    if (freshEntry.evaluate().isEmpty) {
      await tester.scrollUntilVisible(freshEntry, 100, scrollable: find.byType(Scrollable).first);
    }
    expect(freshEntry, findsOneWidget);
    expect(find.text(_title), findsNothing);
    expect(find.text(_utc), findsNothing);
    expect(api.reads, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('idle bearer expiry removes recorded rows without another own read', (tester) async {
    await toClass(tester);
    await tap(tester, _entry);
    await tap(tester, 'Load my recorded slots');
    expect(find.text(_utc), findsOneWidget);
    clock = now.add(const Duration(minutes: 6));
    await tester.pump(const Duration(seconds: 1));
    for (var i = 0; i < 60; i++) {
      if (find.text('Fresh school and class selection required').evaluate().isNotEmpty) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.text('Fresh school and class selection required'), findsOneWidget);
    expect(find.text(_title), findsNothing);
    expect(find.text(_utc), findsNothing);
    expect(find.textContaining(_canary), findsNothing);
    expect(api.reads, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
