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
    show activeMember, anotherSchoolId, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _a = '/api/v1/schools/$schoolId/modules';
const _operation = '00000000-0000-4000-8000-000000000123';
const _review = '$_a/attendance/reviewed-change';
const _receipt = '$_review/receipt/$_operation/0/true/false';
const _b = '/api/v1/schools/$anotherSchoolId/modules';
const _entry = 'Check school module settings';
const _refresh = 'Refresh school module settings';
const _error =
    'Could not verify school module settings. No settings are shown.';
const _spring = 'no-cache, no-store, max-age=0, must-revalidate';
const _manageGrant = ['schools.modules.manage'];
final _grantedA = {...activeMember, 'permissions': _manageGrant};
final _grantedB = {...otherMember, 'permissions': _manageGrant};

Map<String, Object> _setting(String key, bool enabled, int revision) => {
  'key': key,
  'enabled': enabled,
  'revision': revision,
};

class _ModuleWire extends DirectoryAdapter {
  _ModuleWire() : super((_) => (404, null));

  bool allowA = true, allowB = true, revokeAfter = false, ranged = false;
  int status = 200;
  String? cache = _spring;
  String media = 'application/json';
  String? raw;
  Completer<void>? holdA;
  bool committed = false, loseReply = false, wrongReceipt = false, staleReview = false;
  bool revokeAfterPost = false;
  final posts = <RequestOptions>[];
  Object? schoolA = [
    _setting('attendance', true, 0),
    _setting('future_room_tool', false, 7),
  ];
  Object? schoolB = [_setting('hostel', true, 2)];

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    expect(request.queryParameters, isEmpty);
    if (request.path == _review || request.path == _receipt) {
      expect(request.headers['Cache-Control'], 'no-store');
      expect(request.followRedirects, isFalse);
      final receipt = {
        'module': 'attendance', 'operationId': _operation, 'beforeEnabled': true,
        'beforeRevision': 0, 'recordedEnabled': false, 'recordedRevision': wrongReceipt ? 2 : 1,
      };
      ResponseBody respond(Object? value, int status) => ResponseBody.fromString(
        jsonEncode(value), status,
        headers: {'content-type': ['application/json'], 'cache-control': [_spring]},
      );
      if (request.method == 'POST') {
        expect(request.path, _review);
        expect(request.data, {'operationId': _operation, 'beforeEnabled': true,
          'beforeRevision': 0, 'enabled': false});
        posts.add(request);
        committed = true;
        if (revokeAfterPost) allowA = false;
        if (loseReply) throw DioException(requestOptions: request);
        return respond(receipt, 201);
      }
      expect(request.method, 'GET');
      if (request.path == _receipt) return respond(committed ? receipt : null, committed ? 200 : 404);
      return respond({
        'module': 'attendance', 'operationId': _operation, 'beforeEnabled': true,
        'beforeRevision': staleReview ? 1 : 0, 'targetEnabled': false,
      }, 200);
    }
    expect(request.method, 'GET');
    expect(data, isNull);
    expect(request.followRedirects, isFalse);
    expect(request.headers['Cache-Control'], 'no-store');
    if (request.path == membershipPath) {
      return ResponseBody.fromString(
        jsonEncode([
          allowA ? _grantedA : activeMember,
          allowB ? _grantedB : otherMember,
        ]),
        200,
        headers: {
          'content-type': ['application/json'],
          'cache-control': [_spring],
        },
      );
    }
    expect([_a, _b], contains(request.path));
    if (request.path == _a) await holdA?.future;
    if (revokeAfter) allowA = false;
    return ResponseBody.fromString(
      raw ?? jsonEncode(request.path == _a ? schoolA : schoolB),
      status,
      headers: {
        'content-type': [media],
        if (cache case final value?) 'cache-control': [value],
        if (ranged) 'content-range': ['items 0-1/2'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _ModuleWire wire;
  final a = SchoolMembership.fromJson(_grantedA);
  final b = SchoolMembership.fromJson(_grantedB);
  final denied = SchoolMembership.fromJson(activeMember);

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    wire = _ModuleWire();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = wire;
    directory = SchoolDirectory(dio, session);
  });

  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> login() async {
    await session.restore();
    await session.signIn();
  }

  Iterable<String> paths(int start) =>
      wire.requests.skip(start).map((request) => request.path);

  Future<void> mount(WidgetTester tester) async {
    await login();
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

  Future<void> press(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  const selected = (key: 'attendance', enabled: true, revision: 0);
  Future<ReviewedSchoolModuleChange> reviewed() => directory.reviewModuleChange(a, selected, cancel: CancelToken());

  test('exact reviewed module sends once and verifies independently, stale second review cannot dispatch', () async {
    await login();
    final first = await reviewed(), held = await reviewed();
    expect(wire.posts, isEmpty);
    expect(await directory.confirmModuleChange(a, first, cancel: CancelToken()), ReviewedModuleChangeOutcome.recorded);
    expect(wire.posts, hasLength(1));
    expect(wire.requests.where((r) => r.path == _receipt && r.method == 'GET'), hasLength(1));
    expect(await directory.confirmModuleChange(a, held, cancel: CancelToken()), ReviewedModuleChangeOutcome.notSent);
    expect(await directory.confirmModuleChange(a, first, cancel: CancelToken()), ReviewedModuleChangeOutcome.notSent);
    expect(wire.posts, hasLength(1));
  });

  test('lost receipt fences same module and only GET-only evidence can release it', () async {
    await login();
    wire.loseReply = true;
    final first = await reviewed();
    expect(await directory.confirmModuleChange(a, first, cancel: CancelToken()), ReviewedModuleChangeOutcome.uncertain);
    expect(wire.posts, hasLength(1));
    expect(directory.canReviewModuleChange(a, selected), isFalse);
    expect(directory.canReviewModuleChange(a, (key: 'attendance', enabled: false, revision: 1)), isFalse);
    await expectLater(reviewed(), throwsA(isA<DirectoryFailure>()));
    wire.wrongReceipt = true;
    expect(await directory.checkModuleChange(a, first, cancel: CancelToken()), ReviewedModuleChangeOutcome.uncertain);
    expect(directory.canReviewModuleChange(a, selected), isFalse);
    wire.wrongReceipt = false;
    expect(await directory.checkModuleChange(a, first, cancel: CancelToken()), ReviewedModuleChangeOutcome.observed);
    expect(directory.canReviewModuleChange(a, selected), isTrue);
    expect(wire.posts, hasLength(1));
    expect(wire.requests.where((r) => r.path == _receipt && r.method == 'GET'), hasLength(2));
  });

  test('stale revision or foreign school/revoked membership cannot submit, late revocation suppresses receipt', () async {
    await login();
    final review = await reviewed();
    expect(await directory.confirmModuleChange(b, review, cancel: CancelToken()), ReviewedModuleChangeOutcome.notSent);
    wire.staleReview = true;
    expect(await directory.confirmModuleChange(a, review, cancel: CancelToken()), ReviewedModuleChangeOutcome.notSent);
    wire.staleReview = false;
    wire.allowA = false;
    expect(await directory.confirmModuleChange(a, review, cancel: CancelToken()), ReviewedModuleChangeOutcome.notSent);
    expect(wire.posts, isEmpty);
    wire.allowA = true;
    wire.revokeAfterPost = true;
    expect(await directory.confirmModuleChange(a, review, cancel: CancelToken()), ReviewedModuleChangeOutcome.uncertain);
    expect(wire.posts, hasLength(1));
    expect(wire.requests.where((r) => r.path == _receipt), isEmpty);
    expect(await directory.checkModuleChange(a, review, cancel: CancelToken()), ReviewedModuleChangeOutcome.uncertain);
  });

  test('foreground relock forgets the operation but preserves the same-account unresolved module fence', () async {
    await login();
    wire.loseReply = true;
    final review = await reviewed();
    expect(await directory.confirmModuleChange(a, review, cancel: CancelToken()), ReviewedModuleChangeOutcome.uncertain);
    final epoch = session.suspendProtectedReads();
    review.forget();
    await session.resumeProtectedReads(epoch, revalidate: false);
    expect(directory.canReviewModuleChange(a, selected), isFalse);
    expect(await directory.checkModuleChange(a, review, cancel: CancelToken()), ReviewedModuleChangeOutcome.uncertain);
    expect(wire.posts, hasLength(1));
  });

  testWidgets('module change requires visible explicit confirmation; lost response offers only historical GET check', (tester) async {
    await mount(tester);
    await tester.tap(find.text(activeMember['displayName']! as String));
    await tester.pumpAndSettle();
    await press(tester, _entry);
    await press(tester, 'Review Attendance change');
    expect(find.text('Current reviewed state: Enabled'), findsOneWidget);
    expect(find.text('Requested state: Disabled'), findsOneWidget);
    expect(wire.posts, isEmpty);
    wire.loseReply = true;
    await press(tester, 'Confirm exact module change');
    expect(wire.posts, hasLength(1));
    expect(find.text('Confirm exact module change'), findsNothing);
    await press(tester, 'Check recorded setting evidence only');
    expect(find.textContaining('Matching historical setting receipt observed.'), findsOneWidget);
    expect(wire.posts, hasLength(1));
    expect(find.textContaining('not proof of a currently enabled module'), findsOneWidget);
  });

  test(
    'exact authorized school returns default and changed settings in order',
    () async {
      await login();
      final first = await directory.readSchoolModuleOverview(
        a,
        cancel: CancelToken(),
      );
      expect(first, [
        (key: 'attendance', enabled: true, revision: 0),
        (key: 'future_room_tool', enabled: false, revision: 7),
      ]);
      expect(paths(0), [membershipPath, _a, membershipPath]);
      final start = wire.requests.length;
      expect(
        await directory.readSchoolModuleOverview(b, cancel: CancelToken()),
        [(key: 'hostel', enabled: true, revision: 2)],
      );
      expect(paths(start), [membershipPath, _b, membershipPath]);
      final deniedStart = wire.requests.length;
      await expectLater(
        directory.readSchoolModuleOverview(denied, cancel: CancelToken()),
        throwsA(isA<DirectoryFailure>()),
      );
      expect(paths(deniedStart), isEmpty);
    },
  );

  test(
    'stale initial grant or grant loss after a response never returns rows',
    () async {
      await login();
      wire.allowA = false;
      await expectLater(
        directory.readSchoolModuleOverview(a, cancel: CancelToken()),
        throwsA(isA<DirectoryFailure>()),
      );
      expect(paths(0), [membershipPath]);
      wire.allowA = true;
      wire.revokeAfter = true;
      final start = wire.requests.length;
      await expectLater(
        directory.readSchoolModuleOverview(a, cancel: CancelToken()),
        throwsA(isA<DirectoryFailure>()),
      );
      expect(paths(start), [membershipPath, _a, membershipPath]);
    },
  );

  test(
    'strict row parser rejects unknown fields, partial and ambiguous JSON',
    () async {
      await login();
      const sample = '{"key":"attendance","enabled":true,"revision":0}';
      final invalid = [
        '{}',
        '[$sample,$sample]',
        '[{"key":"attendance","enabled":true,"revision":0,"user":"fixture"}]',
        r'[{"key":"attendance","\u006bey":"exams","enabled":true,"revision":0}]',
        '[{"key":"attend ance","enabled":true,"revision":0}]',
        '[{"key":"attendance","enabled":"true","revision":0}]',
        '[{"key":"attendance","enabled":true,"revision":0.0}]',
        '[{"key":"attendance","enabled":true,"revision":-1}]',
        '[{"key":"attendance","enabled":true,"revision":9007199254740992}]',
        '[$sample] trailing',
        jsonEncode([
          for (var index = 0; index < 101; index++)
            _setting('module_$index', true, 0),
        ]),
        ' '.padRight(16 * 1024 + 1),
      ];
      for (final payload in invalid) {
        wire.raw = payload;
        final start = wire.requests.length;
        await expectLater(
          directory.readSchoolModuleOverview(a, cancel: CancelToken()),
          throwsA(isA<DirectoryFailure>()),
          reason: payload.length < 100 ? payload : 'bounded input',
        );
        expect(paths(start), [membershipPath, _a]);
      }
      wire.raw =
          '[{"revision":9007199254740991,"enabled":false,"key":"new_feature"}]';
      expect(
        await directory.readSchoolModuleOverview(a, cancel: CancelToken()),
        [(key: 'new_feature', enabled: false, revision: 9007199254740991)],
      );
    },
  );

  test(
    'cacheable, partial, unauthorized or wrong-media responses fail closed',
    () async {
      await login();
      final faults = <(String?, int, bool, String)>[
        (null, 200, false, 'application/json'),
        ('no-cache', 200, false, 'application/json'),
        ('no-store, public', 200, false, 'application/json'),
        ('no-store, max-age=60', 200, false, 'application/json'),
        (_spring, 206, false, 'application/json'),
        (_spring, 200, true, 'application/json'),
        (_spring, 200, false, 'text/plain'),
        (_spring, 401, false, 'application/json'),
        (_spring, 403, false, 'application/json'),
        (_spring, 503, false, 'application/json'),
      ];
      for (final (cache, status, ranged, media) in faults) {
        wire
          ..cache = cache
          ..status = status
          ..ranged = ranged
          ..media = media;
        final start = wire.requests.length;
        await expectLater(
          directory.readSchoolModuleOverview(a, cancel: CancelToken()),
          throwsA(isA<DirectoryFailure>()),
        );
        expect(paths(start), [membershipPath, _a]);
      }
    },
  );

  testWidgets(
    'existing administrator sees current defaults and a refreshed school override',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await mount(tester);
      await tester.tap(find.text(activeMember['displayName']! as String));
      await tester.pumpAndSettle();
      expect(wire.requests.where((r) => r.path == _a), isEmpty);
      final start = wire.requests.length;
      await press(tester, _entry);
      expect(paths(start), [membershipPath, _a, membershipPath]);
      expect(find.text('Attendance'), findsOneWidget);
      expect(find.text('Enabled · Catalog default'), findsOneWidget);
      expect(find.text('Future Room Tool'), findsOneWidget);
      expect(find.text('Disabled · School setting'), findsOneWidget);
      expect(find.text('Setting revision 7'), findsOneWidget);
      expect(find.text('Hostel'), findsNothing);
      expect(find.text('Save'), findsNothing);
      expect(tester.takeException(), isNull);

      wire.schoolA = [_setting('future_room_tool', true, 8)];
      await press(tester, _refresh);
      expect(find.text('Enabled · School setting'), findsOneWidget);
      expect(find.text('Setting revision 8'), findsOneWidget);
      expect(find.text('Setting revision 7'), findsNothing);
      expect(find.text('Attendance'), findsNothing);
      expect(find.text('Disabled · School setting'), findsNothing);

      wire.schoolA = [];
      await press(tester, _refresh);
      expect(
        find.text(
          'No module settings were returned. This does not mean modules are disabled.',
        ),
        findsOneWidget,
      );
      expect(find.text('Future Room Tool'), findsNothing);
    },
  );

  testWidgets(
    'malformed refresh erases rows and does not replace them with inferred values',
    (tester) async {
      await mount(tester);
      await tester.tap(find.text(activeMember['displayName']! as String));
      await tester.pumpAndSettle();
      await press(tester, _entry);
      expect(find.text('Future Room Tool'), findsOneWidget);
      wire.raw = ' '.padRight(16 * 1024 + 1);
      await press(tester, _refresh);
      expect(find.text(_error), findsOneWidget);
      expect(find.text('Future Room Tool'), findsNothing);
      expect(find.text('Disabled · School setting'), findsNothing);
      wire.raw = null;
      wire.revokeAfter = true;
      await press(tester, _refresh);
      expect(find.text(_error), findsOneWidget);
      expect(find.text('Future Room Tool'), findsNothing);
      wire.revokeAfter = false;
      final start = wire.requests.length;
      await press(tester, _refresh);
      expect(paths(start), [membershipPath]);
      expect(find.text(_error), findsOneWidget);
    },
  );

  testWidgets(
    'switch cancels pending school A and an ungranted school cannot use the entry',
    (tester) async {
      final lateA = wire.holdA = Completer<void>();
      await mount(tester);
      await tester.tap(find.text(activeMember['displayName']! as String));
      await tester.pumpAndSettle();
      await press(tester, _entry, settle: false);
      for (var i = 0; i < 12 && !wire.requests.any((r) => r.path == _a); i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final request = wire.requests.singleWhere((r) => r.path == _a);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(request.cancelToken?.isCancelled, isTrue);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      await tester.tap(find.text(otherMember['displayName']! as String));
      await tester.pumpAndSettle();
      await press(tester, _entry);
      expect(find.text('Hostel'), findsOneWidget);
      lateA.complete();
      await tester.pumpAndSettle();
      expect(find.text('Hostel'), findsOneWidget);
      expect(find.text('Future Room Tool'), findsNothing);

      wire.allowB = false;
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(otherMember['displayName']! as String));
      await tester.pumpAndSettle();
      expect(find.text(_entry), findsNothing);
      expect(wire.requests.where((r) => r.path == _b), hasLength(1));
    },
  );

  testWidgets(
    'backgrounding invalidates a previously shown setting and does not resume it',
    (tester) async {
      await mount(tester);
      await tester.tap(find.text(activeMember['displayName']! as String));
      await tester.pumpAndSettle();
      await press(tester, _entry);
      expect(find.text('Future Room Tool'), findsOneWidget);
      final count = wire.requests.where((r) => r.path == _a).length;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(find.text('Future Room Tool'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Future Room Tool'), findsNothing);
      expect(wire.requests.where((r) => r.path == _a).length, count);
    },
  );
}
