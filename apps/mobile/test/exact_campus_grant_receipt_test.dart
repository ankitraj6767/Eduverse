import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable, TextField;

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _campus = '2bf54720-5294-4f96-a046-60d82ae768cb';
const _grant = 'de36c68f-0f21-401c-8f2c-4098df18e89d';
const _point = '/api/v1/schools/$schoolId/campuses/$_campus/access-grants/$_grant';
const _manage = 'campus_access.grants.manage';
const _assigned = 'campus_access.assigned.read';
const _broad = 'campuses.directory.read';
const _tool = 'Check known campus grant receipt';
const _action = 'Check grant receipt';
const _unknown = 'The exact campus grant receipt could not be verified.';
const _revoked = 'Revocation recorded.';
const _notRecorded = 'No revocation recorded.';

Map<String, Object?> _member(List<String> grants) => {
  ...activeMember,
  'permissions': grants,
};

class _ReceiptWireAdapter extends DirectoryAdapter {
  _ReceiptWireAdapter(this.wire)
    : super((r) => r.path == membershipPath
          ? (200, [_member([_manage])])
          : (404, null));
  final String wire;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (options.path != _point) return super.fetch(options, data, cancel);
    requests.add(options);
    return ResponseBody.fromString(
      wire,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        'cache-control': ['no-store'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  var range = false;
  var cacheable = false;

  setUp(() {
    range = false;
    cacheable = false;
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.interceptors.add(
      InterceptorsWrapper(onResponse: (response, handler) {
        if (response.requestOptions.path == membershipPath ||
            response.requestOptions.path == _point) {
          response.headers.set(
            'Cache-Control',
            cacheable && response.requestOptions.path == _point
                ? 'public'
                : 'no-store',
          );
        }
        if (range && response.requestOptions.path == _point) {
          response.headers.set('Content-Range', 'items 0-0/1');
        }
        handler.next(response);
      }),
    );
    directory = SchoolDirectory(dio, session);
  });

  tearDown(() {
    dio.close(force: true);
    session.dispose();
  });

  Future<void> signIn(DirectoryAdapter fixture) async {
    dio.httpClientAdapter = fixture;
    await session.restore();
    await session.signIn();
  }

  Future<void> open(WidgetTester tester, DirectoryAdapter fixture) async {
    await signIn(fixture);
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

  Future<void> tap(WidgetTester tester, String text, {bool settle = true}) async {
    final target = find.text(text).hitTestable();
    await tester.scrollUntilVisible(
      target,
      140,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> enter(
    WidgetTester tester,
    String campus,
    String grant,
  ) async {
    final first = find.byType(TextField).at(0);
    final second = find.byType(TextField).at(1);
    await tester.ensureVisible(first);
    await tester.enterText(first, campus);
    await tester.ensureVisible(second);
    await tester.enterText(second, grant);
    await tester.pumpAndSettle();
  }

  test('both references must be canonical nonzero UUIDs', () {
    expect(CampusGrantReceiptReference.tryParse(_campus, _grant), isNotNull);
    for (final wrong in [
      '',
      _campus.toUpperCase(),
      ' $_campus',
      '$_campus/',
      '00000000-0000-0000-0000-000000000000',
    ]) {
      expect(CampusGrantReceiptReference.tryParse(wrong, _grant), isNull);
      expect(CampusGrantReceiptReference.tryParse(_campus, wrong), isNull);
    }
  });

  test('assigned and broad readers cannot initiate a manager lookup', () async {
    final adapter = DirectoryAdapter((_) => (404, null));
    await signIn(adapter);
    final school = SchoolMembership.fromJson(_member([_assigned, _broad]));
    await expectLater(
      directory.exactCampusGrantReceipt(
        school,
        CampusGrantReceiptReference.tryParse(_campus, _grant)!,
        cancel: CancelToken(),
      ),
      failure(DirectoryFailureKind.forbidden),
    );
    expect(adapter.requests, isEmpty);
  });

  test('wrong or duplicate identity and unexpected receipt fields fail closed', () async {
    final original = _ReceiptWireAdapter('{"id":"$_campus","revoked":false}');
    await signIn(original);
    final school = SchoolMembership.fromJson(_member([_manage]));
    final reference = CampusGrantReceiptReference.tryParse(_campus, _grant)!;
    await expectLater(
      directory.exactCampusGrantReceipt(school, reference, cancel: CancelToken()),
      failure(DirectoryFailureKind.forbidden),
    );
    expect(original.requests.map((r) => r.path), [membershipPath, _point]);
    for (final wire in [
      '{"id":"$_campus","id":"$_grant","revoked":false}',
      '{"id":"$_grant","revoked":0}',
      '{"id":"$_grant","revoked":false,"subject":"hidden"}',
    ]) {
      final invalid = _ReceiptWireAdapter(wire);
      dio.httpClientAdapter = invalid;
      await expectLater(
        directory.exactCampusGrantReceipt(
          school, reference, cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(invalid.requests.map((r) => r.path), [membershipPath, _point]);
    }
  });

  testWidgets('manage-only staff explicitly read one receipt without discovery', (
    tester,
  ) async {
    var revoked = false;
    final adapter = DirectoryAdapter((r) => r.path == membershipPath
        ? (200, [_member([_manage])])
        : r.path == _point
        ? (200, {'id': _grant, 'revoked': revoked})
        : (404, null));
    await open(tester, adapter);
    await tap(tester, _tool);
    await enter(tester, _campus, '$_grant/');
    await tap(tester, _action);
    expect(
      find.text('Enter both exact references provided by your school.'),
      findsOneWidget,
    );
    expect(adapter.requests.where((r) => r.path == _point), isEmpty);
    await enter(tester, _campus, _grant);
    final before = adapter.requests.length;
    await tap(tester, _action);
    expect(find.text(_notRecorded), findsOneWidget);
    expect(find.text(_revoked), findsNothing);
    expect(find.text(_campus, skipOffstage: false), findsNothing);
    expect(find.text(_grant, skipOffstage: false), findsNothing);
    expect(adapter.requests.skip(before).map((r) => r.path), [
      membershipPath, _point, membershipPath,
    ]);
    revoked = true;
    await enter(tester, _campus, _grant);
    expect(find.text(_notRecorded), findsNothing);
    await tap(tester, _action);
    expect(find.text(_revoked), findsOneWidget);
    expect(find.text(_notRecorded), findsNothing);
    expect(
      adapter.requests.skip(before).every((r) =>
          r.method == 'GET' &&
          !r.followRedirects &&
          r.queryParameters.isEmpty),
      isTrue,
    );
    expect(adapter.requests.where((r) => r.path == _point), hasLength(2));
    expect(
      adapter.requests.where((r) =>
          (r.path.contains('/campuses') ||
              r.path.contains('/my-campus-access')) &&
          r.path != _point),
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('late manager loss and partial response never display a receipt', (
    tester,
  ) async {
    var managed = true;
    var drop = false;
    var missing = false;
    final adapter = DirectoryAdapter((r) {
      if (r.path == membershipPath) {
        return (200, [_member([if (managed) _manage, _assigned, _broad])]);
      }
      if (r.path == _point) {
        if (missing) return (404, null);
        if (drop) managed = false;
        return (200, {'id': _grant, 'revoked': true});
      }
      return (404, null);
    });
    await open(tester, adapter);
    await tap(tester, _tool);
    range = true;
    await enter(tester, _campus, _grant);
    await tap(tester, _action);
    expect(find.text(_unknown), findsOneWidget);
    expect(find.text(_revoked), findsNothing);
    range = false;
    cacheable = true;
    await enter(tester, _campus, _grant);
    await tap(tester, _action);
    expect(find.text(_unknown), findsOneWidget);
    cacheable = false;
    missing = true;
    await enter(tester, _campus, _grant);
    await tap(tester, _action);
    expect(find.text(_unknown), findsOneWidget);
    missing = false;
    drop = true;
    await enter(tester, _campus, _grant);
    await tap(tester, _action);
    expect(find.text(_unknown), findsOneWidget);
    expect(find.text(_revoked), findsNothing);
    expect(find.text(_notRecorded), findsNothing);
    expect(adapter.requests.last.path, membershipPath);
    expect(
      adapter.requests.where((r) =>
          (r.path.contains('/campuses') ||
              r.path.contains('/my-campus-access')) &&
          r.path != _point),
      isEmpty,
    );
  });

  testWidgets('lock cancels the pending exact receipt and never restores details', (
    tester,
  ) async {
    final waiting = Completer<(int, Object?)>();
    final adapter = DirectoryAdapter((r) {
      if (r.path == membershipPath) return (200, [_member([_manage])]);
      if (r.path == _point) return waiting.future;
      return (404, null);
    });
    await open(tester, adapter);
    await tap(tester, _tool);
    await enter(tester, _campus, _grant);
    await tap(tester, _action, settle: false);
    for (var i = 0; i < 40 && !adapter.requests.any((r) => r.path == _point); i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final request = adapter.requests.singleWhere((r) => r.path == _point);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(request.cancelToken?.isCancelled, isTrue);
    waiting.complete((200, {'id': _grant, 'revoked': true}));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(_revoked), findsNothing);
    expect(find.text(_notRecorded), findsNothing);
    expect(adapter.requests.where((r) => r.path == _point), hasLength(1));
    expect(tester.takeException(), isNull);
  });
}
