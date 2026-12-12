import 'dart:async';
import 'dart:convert';
import 'dart:typed_data' show Uint8List;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Card, Scrollable, Size;

import 'class_roster_test.dart' show studentAt;
import 'my_children_test.dart'
    show activeMember, anotherSchoolId, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _grant = 'transport.assignments.manage';
const _grants = ['students.read', _grant];
const _students = '/api/v1/schools/$schoolId/students';
const _otherStudents = '/api/v1/schools/$anotherSchoolId/students';
const _button = 'View transport assignment';
const _loading = 'Checking this learner’s transport assignment';
const _neutral = 'This learner’s transport assignment could not be verified.';
const _denied = 'Transport assignment access is no longer available.';
const _id = '10274131-70d2-43c0-9c66-384276b91c25';
const _routeId = '10274131-70d2-43c0-9c66-384276b91c26';
const _stopId = '10274131-70d2-43c0-9c66-384276b91c27';

String _cap(String school) =>
    '/api/v1/schools/$school/transport/assignment-capabilities';
String _point(String school, int index) =>
    '/api/v1/schools/$school/transport/students/${studentAt(index)['id']}/assignment';

Map<String, Object?> _receipt(String label) => {
  'id': _id,
  'routeId': _routeId,
  'stopId': _stopId,
  'routeLabel': label,
  'stopLabel': 'Synthetic corner',
  'pickup': '07:40',
  'dropOff': null,
  'timezone': 'Asia/Kathmandu',
  'assignedOn': '2028-02-29',
  'active': true,
};

Map<String, Object?> _member([List<String> grants = _grants]) => {
  ...activeMember,
  'permissions': grants,
};

ResponseBody _json(
  int code,
  Object? data, {
  Map<String, List<String>> extra = const {},
}) => ResponseBody.fromString(
  jsonEncode(data),
  code,
  headers: {
    'content-type': ['application/json'],
    'cache-control': ['no-store'],
    ...extra,
  },
);

final class _Adapter extends DirectoryAdapter {
  _Adapter(super.reply, this.transport);

  final FutureOr<ResponseBody> Function(RequestOptions) transport;
  Iterable<RequestOptions> get reads =>
      requests.where((r) => r.path.contains('/transport/'));

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (!options.path.contains('/transport/')) {
      return super.fetch(options, data, cancel);
    }
    requests.add(options);
    expect(options.method, 'GET');
    expect(options.uri.origin, 'https://api.example.test');
    expect(options.queryParameters, isEmpty);
    expect(options.headers['Authorization'], 'Bearer access-initial');
    expect(options.headers['Cache-Control'], 'no-store');
    expect(options.followRedirects, isFalse);
    expect(data, isNull);
    return transport(options);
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

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      125,
      maxScrolls: 160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<Finder> rowAction(WidgetTester tester, int index, String label) async {
    final learner = find.text(studentAt(index)['displayName']!);
    await tester.scrollUntilVisible(
      learner,
      125,
      maxScrolls: 160,
      scrollable: find.byType(Scrollable).first,
    );
    final row = find.ancestor(of: learner, matching: find.byType(Card)).first;
    final action = find.descendant(of: row, matching: find.text(label));
    expect(action, findsOneWidget);
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    expect(action.hitTestable(), findsOneWidget);
    return action.hitTestable();
  }

  Future<void> show(WidgetTester tester, int index) async {
    await tester.tap(await rowAction(tester, index, _button));
    await tester.pumpAndSettle();
  }

  Future<void> signIn(_Adapter adapter) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
  }

  Future<void> open(
    WidgetTester tester,
    _Adapter adapter, {
    bool directoryVisible = true,
  }) async {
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
    if (directoryVisible) await tap(tester, 'Student directory');
  }

  (int, Object?) standard(RequestOptions req) => switch (req.path) {
    membershipPath => (200, [_member()]),
    _students => (200, [studentAt(1), studentAt(2)]),
    _ => (404, null),
  };

  testWidgets(
    'verified directory page-two row opens one exact read-only assignment',
    (tester) async {
      final adapter = _Adapter(
        (r) => r.path == _students
            ? (r.queryParameters.containsKey('after')
                  ? (200, [studentAt(51)])
                  : (200, [for (var i = 1; i <= 50; i++) studentAt(i)]))
            : standard(r),
        (r) => switch (r.path) {
          _ when r.path == _cap(schoolId) => _json(200, {'canManage': true}),
          _ when r.path == _point(schoolId, 51) => _json(
            200,
            _receipt('Chosen route'),
          ),
          _ => throw StateError('Unexpected transport scope: ${r.path}'),
        },
      );
      await open(tester, adapter);
      expect(adapter.reads, isEmpty);
      await tap(tester, 'Load more students');
      expect(adapter.reads, isEmpty);
      await show(tester, 51);
      expect(find.text('Transport assignment on record'), findsOneWidget);
      expect(find.text('Route: Chosen route'), findsOneWidget);
      expect(find.text('Stop: Synthetic corner'), findsOneWidget);
      expect(find.text('Pickup: 07:40'), findsOneWidget);
      expect(find.text('School time: Asia/Kathmandu'), findsOneWidget);
      expect(find.textContaining('February 29, 2028'), findsOneWidget);
      expect(find.textContaining(_id), findsNothing);
      expect(find.textContaining(_routeId), findsNothing);
      expect(find.textContaining(_stopId), findsNothing);
      expect(find.textContaining(studentAt(51)['id']!), findsNothing);
      expect(
        find.text('This does not confirm live transport service.'),
        findsOneWidget,
      );
      await tester.tap(
        await rowAction(tester, 51, 'Close transport assignment'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Route: Chosen route'), findsNothing);
      expect(find.text(studentAt(51)['displayName']!), findsOneWidget);
      expect(adapter.reads.map((r) => r.path), [
        _cap(schoolId),
        _point(schoolId, 51),
        _cap(schoolId),
      ]);
      expect(adapter.requests.where((r) => r.path == _students), hasLength(2));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  for (final grants in [
    <String>['students.read'],
    <String>[_grant],
  ]) {
    testWidgets('one grant never exposes assignment access $grants', (
      tester,
    ) async {
      final adapter = _Adapter(
        (r) =>
            r.path == membershipPath ? (200, [_member(grants)]) : standard(r),
        (_) => throw StateError('No assignment call permitted'),
      );
      await open(
        tester,
        adapter,
        directoryVisible: grants.contains('students.read'),
      );
      if (!grants.contains('students.read')) {
        await tap(tester, 'Student directory');
        expect(adapter.requests.where((r) => r.path == _students), isEmpty);
      }
      expect(find.text(_button), findsNothing);
      expect(adapter.reads, isEmpty);
    });
  }

  testWidgets(
    'fresh final directory grant is required before minting a row choice',
    (tester) async {
      var reads = 0;
      final adapter = _Adapter(
        (r) => r.path == membershipPath
            ? (
                200,
                [
                  _member(++reads >= 3 ? ['students.read'] : _grants),
                ],
              )
            : standard(r),
        (_) => throw StateError('No assignment call permitted'),
      );
      await open(tester, adapter);
      expect(find.text(studentAt(1)['displayName']!), findsOneWidget);
      expect(find.text(_button), findsNothing);
      expect(adapter.reads, isEmpty);
    },
  );

  testWidgets(
    'false current capability denies before reading any learner record',
    (tester) async {
      final adapter = _Adapter(
        standard,
        (r) => r.path == _cap(schoolId)
            ? _json(200, {'canManage': false})
            : throw StateError('Exact read must not start without proof'),
      );
      await open(tester, adapter);
      await show(tester, 1);
      expect(find.text(_denied), findsOneWidget);
      expect(find.text('Try assignment again'), findsNothing);
      expect(adapter.reads.map((r) => r.path), [_cap(schoolId)]);
    },
  );

  for (final (status, ranged) in [(206, false), (200, true), (404, false)]) {
    testWidgets(
      'incomplete/unknown assignment $status ranged=$ranged retries same learner',
      (tester) async {
        var healthy = false;
        final adapter = _Adapter(
          standard,
          (r) => switch (r.path) {
            _ when r.path == _cap(schoolId) => _json(200, {'canManage': true}),
            _ when r.path == _point(schoolId, 2) =>
              healthy
                  ? _json(200, _receipt('Fresh verified route'))
                  : _json(
                      status,
                      _receipt('Not verified route'),
                      extra: {
                        if (ranged) 'Content-Range': ['bytes 0-37/198'],
                      },
                    ),
            _ => throw StateError('Unexpected learner'),
          },
        );
        await open(tester, adapter);
        await show(tester, 2);
        expect(find.text(_neutral), findsOneWidget);
        expect(find.textContaining('Not verified route'), findsNothing);
        healthy = true;
        await tap(tester, 'Try assignment again');
        expect(find.text('Route: Fresh verified route'), findsOneWidget);
        expect(adapter.reads.map((r) => r.path), [
          _cap(schoolId),
          _point(schoolId, 2),
          _cap(schoolId),
          _point(schoolId, 2),
          _cap(schoolId),
        ]);
      },
    );
  }

  testWidgets(
    'final capability denial clears already-shown labels even at large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 850);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.55;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      var caps = 0;
      final adapter = _Adapter(
        standard,
        (r) => switch (r.path) {
          _ when r.path == _cap(schoolId) =>
            ++caps == 4 ? _json(403, null) : _json(200, {'canManage': true}),
          _ when r.path == _point(schoolId, 1) => _json(
            200,
            _receipt('Previously verified route'),
          ),
          _ => throw StateError('Unexpected learner'),
        },
      );
      await open(tester, adapter);
      await show(tester, 1);
      await tap(tester, 'Refresh assignment');
      expect(find.text(_denied), findsOneWidget);
      expect(find.textContaining('Previously verified route'), findsNothing);
      expect(find.text('Try assignment again'), findsNothing);
      expect(caps, 4);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'relock cancels pending final proof and hides labels before and after resume',
    (tester) async {
      final pending = Completer<ResponseBody>();
      var caps = 0;
      final adapter = _Adapter(
        standard,
        (r) => switch (r.path) {
          _ when r.path == _cap(schoolId) =>
            ++caps == 2 ? pending.future : _json(200, {'canManage': true}),
          _ when r.path == _point(schoolId, 1) => _json(
            200,
            _receipt('Sensitive pending route'),
          ),
          _ => throw StateError('Unexpected learner'),
        },
      );
      await open(tester, adapter);
      await tester.tap(await rowAction(tester, 1, _button));
      for (var i = 0; i < 25 && caps < 2; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(adapter.reads.map((r) => r.path), [
        _cap(schoolId),
        _point(schoolId, 1),
        _cap(schoolId),
      ]);
      expect(find.text(_loading), findsOneWidget);
      expect(find.textContaining('Sensitive pending route'), findsNothing);
      final request = adapter.reads.last;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(request.cancelToken?.isCancelled, isTrue);
      pending.complete(_json(200, {'canManage': true}));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.textContaining('Sensitive pending route'), findsNothing);
      expect(caps, 2);
    },
  );

  testWidgets('same learner UUID in another school is independently proved', (
    tester,
  ) async {
    final adapter = _Adapter(
      (r) => switch (r.path) {
        membershipPath => (
          200,
          [
            _member(),
            {...otherMember, 'permissions': _grants},
          ],
        ),
        _students || _otherStudents => (200, [studentAt(1)]),
        _ => (404, null),
      },
      (r) => switch (r.path) {
        _ when r.path == _cap(schoolId) || r.path == _cap(anotherSchoolId) =>
          _json(200, {'canManage': true}),
        _ when r.path == _point(schoolId, 1) => _json(
          200,
          _receipt('East route'),
        ),
        _ when r.path == _point(anotherSchoolId, 1) => _json(
          200,
          _receipt('West route'),
        ),
        _ => throw StateError('Unexpected learner'),
      },
    );
    await open(tester, adapter);
    await show(tester, 1);
    expect(find.text('Route: East route'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Route: East route'), findsNothing);
    await tap(tester, 'Cedar Creek');
    await tap(tester, 'Student directory');
    await show(tester, 1);
    expect(find.text('Route: East route'), findsNothing);
    expect(find.text('Route: West route'), findsOneWidget);
    expect(adapter.reads.map((r) => r.path), [
      _cap(schoolId),
      _point(schoolId, 1),
      _cap(schoolId),
      _cap(anotherSchoolId),
      _point(anotherSchoolId, 1),
      _cap(anotherSchoolId),
    ]);
  });
}
