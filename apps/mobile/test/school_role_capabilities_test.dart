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
    show AppLifecycleState, Scrollable;

import 'my_children_test.dart'
    show activeMember, anotherSchoolId, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _a = '/api/v1/schools/$schoolId/role-capabilities';
const _b = '/api/v1/schools/$anotherSchoolId/role-capabilities';
const _entry = 'Delegable school permissions';
const _check = 'Check delegable permissions';
const _refresh = 'Refresh delegable permissions';
const _error =
    'Could not verify delegable school permissions. No permissions are shown.';
const _spring = 'no-cache, no-store, max-age=0, must-revalidate';
const _manage = 'schools.roles.manage';
const _read = 'students.read';
const _future = 'future_room.read';
const _hostel = 'hostel.inventory.read';
final _grantedA = {
  ...activeMember,
  'permissions': [_manage, _read, _future],
};
final _grantedB = {
  ...otherMember,
  'permissions': [_manage, _hostel],
};

Map<String, String> _option(String key, String groupName, String label) => {
  'key': key,
  'groupName': groupName,
  'label': label,
};

class _RoleCapabilityWire extends DirectoryAdapter {
  _RoleCapabilityWire() : super((_) => (404, null));

  bool managerA = true, managerB = true, revokeAfter = false;
  bool loseHeldAfter = false, heldA = true, ranged = false;
  int status = 200;
  String? cache = _spring;
  String media = 'application/json';
  String? raw;
  Completer<void>? holdA;
  Object? schoolA = [
    _option(_read, 'Students', 'Read students'),
    _option(_future, 'Future tool', 'Read future room'),
  ];
  Object? schoolB = [_option(_hostel, 'Hostel', 'Read hostel inventory')];

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    expect(request.method, 'GET');
    expect(data, isNull);
    expect(request.queryParameters, isEmpty);
    expect(request.followRedirects, isFalse);
    expect(request.headers['Cache-Control'], 'no-store');
    if (request.path == membershipPath) {
      return ResponseBody.fromString(
        jsonEncode([
          {
            ...activeMember,
            'permissions': [
              if (managerA) _manage,
              if (heldA) _read,
              _future,
            ],
          },
          {
            ...otherMember,
            'permissions': [if (managerB) _manage, _hostel],
          },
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
    if (revokeAfter) managerA = false;
    if (loseHeldAfter) heldA = false;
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
  late _RoleCapabilityWire wire;
  final a = SchoolMembership.fromJson(_grantedA);
  final b = SchoolMembership.fromJson(_grantedB);
  final denied = SchoolMembership.fromJson(activeMember);

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    wire = _RoleCapabilityWire();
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

  test('exact selected school returns only held unique choices in order', () async {
    await login();
    expect(
      await directory.readSchoolRoleCapabilities(a, cancel: CancelToken()),
      [
        (key: _read, groupName: 'Students', label: 'Read students'),
        (key: _future, groupName: 'Future tool', label: 'Read future room'),
      ],
    );
    expect(paths(0), [membershipPath, _a, membershipPath]);
    final start = wire.requests.length;
    expect(
      await directory.readSchoolRoleCapabilities(b, cancel: CancelToken()),
      [(key: _hostel, groupName: 'Hostel', label: 'Read hostel inventory')],
    );
    expect(paths(start), [membershipPath, _b, membershipPath]);
    final deniedStart = wire.requests.length;
    await expectLater(
      directory.readSchoolRoleCapabilities(denied, cancel: CancelToken()),
      throwsA(isA<DirectoryFailure>()),
    );
    expect(paths(deniedStart), isEmpty);
  });

  test('stale manager or held permission loss never returns a catalogue', () async {
    await login();
    wire.managerA = false;
    await expectLater(
      directory.readSchoolRoleCapabilities(a, cancel: CancelToken()),
      throwsA(isA<DirectoryFailure>()),
    );
    expect(paths(0), [membershipPath]);
    wire.managerA = true;
    wire.heldA = false;
    var start = wire.requests.length;
    await expectLater(
      directory.readSchoolRoleCapabilities(a, cancel: CancelToken()),
      throwsA(isA<DirectoryFailure>()),
    );
    expect(paths(start), [membershipPath, _a]);
    wire.heldA = true;
    wire.loseHeldAfter = true;
    start = wire.requests.length;
    await expectLater(
      directory.readSchoolRoleCapabilities(a, cancel: CancelToken()),
      throwsA(isA<DirectoryFailure>()),
    );
    expect(paths(start), [membershipPath, _a, membershipPath]);
    wire.loseHeldAfter = false;
    wire.heldA = true;
    wire.revokeAfter = true;
    start = wire.requests.length;
    await expectLater(
      directory.readSchoolRoleCapabilities(a, cancel: CancelToken()),
      throwsA(isA<DirectoryFailure>()),
    );
    expect(paths(start), [membershipPath, _a, membershipPath]);
  });

  test('strict bounded catalogue rejects nondelegable, foreign and malformed rows', () async {
    await login();
    const sample = '{"key":"students.read","groupName":"Students","label":"Read students"}';
    final invalid = [
      '{}',
      '[$sample,$sample]',
      '[{"key":"students.read","groupName":"Students","label":"Read","subject":"hidden"}]',
      r'[{"key":"students.read","groupName":"Students","la\u0062el":"A","label":"B"}]',
      '[{"key":"schools.roles.manage","groupName":"School","label":"Manage"}]',
      '[{"key":"hostel.inventory.read","groupName":"Hostel","label":"Unheld"}]',
      '[{"key":"students.read","groupName":"Students","label":"<b>Markup</b>"}]',
      '[{"key":"students.read","groupName":" Students","label":"Read"}]',
      '[$sample] trailing',
      jsonEncode([
        for (var index = 0; index < 201; index++)
          _option('future_$index.read', 'Future', 'Read'),
      ]),
      ' '.padRight(512 * 1024 + 1),
    ];
    for (final payload in invalid) {
      wire.raw = payload;
      final start = wire.requests.length;
      await expectLater(
        directory.readSchoolRoleCapabilities(a, cancel: CancelToken()),
        throwsA(isA<DirectoryFailure>()),
      );
      expect(paths(start), [membershipPath, _a]);
    }
  });

  test('cacheable, partial, denied and wrong-media responses fail closed', () async {
    await login();
    final faults = <(String?, int, bool, String)>[
      (null, 200, false, 'application/json'),
      ('no-cache', 200, false, 'application/json'),
      ('no-store, public', 200, false, 'application/json'),
      (_spring, 206, false, 'application/json'),
      (_spring, 200, true, 'application/json'),
      (_spring, 200, false, 'text/plain'),
      (_spring, 401, false, 'application/json'),
      (_spring, 403, false, 'application/json'),
    ];
    for (final (cache, status, ranged, media) in faults) {
      wire
        ..cache = cache
        ..status = status
        ..ranged = ranged
        ..media = media;
      final start = wire.requests.length;
      await expectLater(
        directory.readSchoolRoleCapabilities(a, cancel: CancelToken()),
        throwsA(isA<DirectoryFailure>()),
      );
      expect(paths(start), [membershipPath, _a]);
    }
  });

  testWidgets('manager explicitly opens, refreshes and sees no role edits', (
    tester,
  ) async {
    await mount(tester);
    await tester.tap(find.text(activeMember['displayName']! as String));
    await tester.pumpAndSettle();
    await press(tester, _entry);
    expect(wire.requests.where((r) => r.path == _a), isEmpty);
    final start = wire.requests.length;
    await press(tester, _check);
    expect(paths(start), [membershipPath, _a, membershipPath]);
    expect(find.text('Read students'), findsOneWidget);
    expect(find.text('Future tool'), findsOneWidget);
    expect(find.text('Permission key: $_read'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
    expect(find.text('Create role'), findsNothing);
    expect(find.text('Read hostel inventory'), findsNothing);

    wire.raw = ' '.padRight(512 * 1024 + 1);
    await press(tester, _refresh);
    expect(find.text(_error), findsOneWidget);
    expect(find.text('Read students'), findsNothing);
    expect(find.text('Future tool'), findsNothing);
    wire.raw = null;
    wire.schoolA = [];
    await press(tester, _refresh);
    expect(
      find.text(
        'No delegable choices were returned. This does not mean the account has no other permissions.',
      ),
      findsOneWidget,
    );
    expect(find.text('Read students'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('changing school cancels pending catalogue and hides ungranted tool', (
    tester,
  ) async {
    final lateA = wire.holdA = Completer<void>();
    await mount(tester);
    await tester.tap(find.text(activeMember['displayName']! as String));
    await tester.pumpAndSettle();
    await press(tester, _entry);
    await press(tester, _check, settle: false);
    for (var i = 0; i < 20 && !wire.requests.any((r) => r.path == _a); i++) {
      await tester.pump(const Duration(milliseconds: 40));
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
    await press(tester, _check);
    expect(find.text('Read hostel inventory'), findsOneWidget);
    lateA.complete();
    await tester.pumpAndSettle();
    expect(find.text('Read hostel inventory'), findsOneWidget);
    expect(find.text('Read students'), findsNothing);
    wire.managerB = false;
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(otherMember['displayName']! as String));
    await tester.pumpAndSettle();
    expect(find.text(_entry), findsNothing);
    expect(wire.requests.where((r) => r.path == _b), hasLength(1));
  });

  testWidgets('backgrounding clears already verified permissions without reread', (
    tester,
  ) async {
    await mount(tester);
    await tester.tap(find.text(activeMember['displayName']! as String));
    await tester.pumpAndSettle();
    await press(tester, _entry);
    await press(tester, _check);
    expect(find.text('Read students'), findsOneWidget);
    final count = wire.requests.where((r) => r.path == _a).length;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Read students'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Read students'), findsNothing);
    expect(wire.requests.where((r) => r.path == _a).length, count);
  });
}
