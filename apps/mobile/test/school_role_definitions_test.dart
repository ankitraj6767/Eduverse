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

const _a = '/api/v1/schools/$schoolId/roles';
const _b = '/api/v1/schools/$anotherSchoolId/roles';
const _entry = 'School role definitions';
const _check = 'Check school role definitions';
const _refresh = 'Refresh school role definitions';
const _error =
    'Could not verify school role definitions. No roles are shown.';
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

const _idA = '9da7cfea-653e-4451-8c66-2957e69e9738';
const _idB = 'cec86e7a-e872-4d2f-9c34-a77b47c428a2';
const _idC = '3501b5af-2a40-4f02-af7e-7242503a5a56';
Map<String, Object?> _option(String id, String label, List<String> permissions) => {
  'id': id, 'label': label, 'permissions': permissions, 'revision': 4,
};

class _RoleDefinitionWire extends DirectoryAdapter {
  _RoleDefinitionWire() : super((_) => (404, null));

  bool managerA = true, managerB = true, revokeAfter = false;
  bool ranged = false;
  int status = 200;
  String? cache = _spring;
  String media = 'application/json';
  String? raw;
  Completer<void>? holdA;
  Object? schoolA = [
    _option(_idA, 'Synthetic administrator', [_manage, _read, _hostel]),
    _option(_idB, 'Synthetic empty role', []),
  ];
  Object? schoolB = [_option(_idC, 'Synthetic hostel role', [_hostel])];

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
              _read,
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
  late _RoleDefinitionWire wire;
  final a = SchoolMembership.fromJson(_grantedA);
  final b = SchoolMembership.fromJson(_grantedB);
  final denied = SchoolMembership.fromJson(activeMember);

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    wire = _RoleDefinitionWire();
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

  test('exact definitions include configured permissions not held by manager', () async {
    await login();
    final rows = await directory.readSchoolRoleDefinitions(a, cancel: CancelToken());
    expect(rows.map((row) => row.label), ['Synthetic administrator', 'Synthetic empty role']);
    expect(rows.first.permissions, [_manage, _read, _hostel]);
    expect(rows.first.revision, 4);
    expect(rows.last.permissions, isEmpty);
    expect(paths(0), [membershipPath, _a, membershipPath]);
    final start = wire.requests.length;
    final peer = await directory.readSchoolRoleDefinitions(b, cancel: CancelToken());
    expect(peer.single.label, 'Synthetic hostel role');
    expect(peer.single.permissions, [_hostel]);
    expect(paths(start), [membershipPath, _b, membershipPath]);
    final deniedStart = wire.requests.length;
    await expectLater(
      directory.readSchoolRoleDefinitions(denied, cancel: CancelToken()),
      throwsA(isA<DirectoryFailure>()),
    );
    expect(paths(deniedStart), isEmpty);
  });

  test('stale manager and late revocation deny the exact directory', () async {
    await login();
    wire.managerA = false;
    await expectLater(
      directory.readSchoolRoleDefinitions(a, cancel: CancelToken()),
      throwsA(isA<DirectoryFailure>()),
    );
    expect(paths(0), [membershipPath]);
    wire.managerA = true;
    wire.revokeAfter = true;
    final start = wire.requests.length;
    await expectLater(
      directory.readSchoolRoleDefinitions(a, cancel: CancelToken()),
      throwsA(isA<DirectoryFailure>()),
    );
    expect(paths(start), [membershipPath, _a, membershipPath]);
  });

  test('strict role directory rejects duplicate IDs, permissions, extra identities and bounds', () async {
    await login();
    final sample = jsonEncode(_option(_idA, 'Synthetic role', [_manage]));
    final invalid = [
      '{}',
      '[$sample,$sample]',
      jsonEncode([_option(_idA, 'Same label', []), _option(_idB, 'Same label', [])]),
      jsonEncode([{..._option(_idA, 'Synthetic role', []), 'subject': 'hidden'}]),
      jsonEncode([_option(_idA, 'Synthetic role', [_read, _read])]),
      jsonEncode([_option(_idA.toUpperCase(), 'Synthetic role', [])]),
      jsonEncode([_option(_idA, 'Synthetic role', ['malformed key'])]),
      '[${sample.replaceFirst('"label":', '"la\\u0062el":"Duplicate","label":')}]',
      jsonEncode([{..._option(_idA, 'Synthetic role', []), 'revision': 9007199254740992}]),
      jsonEncode([_option(_idA, 'Synthetic role', [for (var i=0; i<201; i++) 'fake_$i.read'])]),
      jsonEncode([for (var i=0; i<201; i++) _option(
        '9da7cfea-653e-4451-8c66-${i.toString().padLeft(12,'0')}', 'Synthetic $i', [],
      )]),
      '[$sample] trailing',
      ' '.padRight(4 * 1024 * 1024 + 1),
    ];
    for (final payload in invalid) {
      wire.raw = payload;
      final start = wire.requests.length;
      await expectLater(
        directory.readSchoolRoleDefinitions(a, cancel: CancelToken()),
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
        directory.readSchoolRoleDefinitions(a, cancel: CancelToken()),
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
    await press(tester, 'Synthetic administrator');
    await tester.scrollUntilVisible(find.text('Permission key: $_hostel'), 120, scrollable: find.byType(Scrollable).first);
    expect(find.text('Permission key: $_hostel'), findsOneWidget);
    expect(find.text(_idA, skipOffstage: false), findsNothing);
    expect(find.text('Save'), findsNothing);
    expect(find.text('Create role'), findsNothing);
    expect(find.text('Synthetic hostel role'), findsNothing);

    wire.raw = ' '.padRight(4 * 1024 * 1024 + 1);
    await tester.scrollUntilVisible(find.text(_refresh).hitTestable(), -140,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text(_refresh));
    await tester.pumpAndSettle();
    expect(find.text(_error), findsOneWidget);
    expect(find.text('Synthetic administrator'), findsNothing);
    expect(find.text('Synthetic empty role'), findsNothing);
    wire.raw = null;
    wire.schoolA = [];
    await press(tester, _refresh);
    expect(
      find.text(
        'No role definitions were returned. This does not establish account access.',
      ),
      findsOneWidget,
    );
    expect(find.text('Synthetic administrator'), findsNothing);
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
    expect(find.text('Synthetic hostel role'), findsOneWidget);
    lateA.complete();
    await tester.pumpAndSettle();
    expect(find.text('Synthetic hostel role'), findsOneWidget);
    expect(find.text('Synthetic administrator'), findsNothing);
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
    expect(find.text('Synthetic administrator'), findsOneWidget);
    final count = wire.requests.where((r) => r.path == _a).length;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Synthetic administrator'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Synthetic administrator'), findsNothing);
    expect(wire.requests.where((r) => r.path == _a).length, count);
  });
}
