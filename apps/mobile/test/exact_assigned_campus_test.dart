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

const _id = '2bf54720-5294-4f96-a046-60d82ae768cb';
const _point = '/api/v1/schools/$schoolId/my-campus-access/$_id';
const _assigned = 'campus_access.assigned.read';
const _broad = 'campuses.directory.read';
const _result = 'Synthetic north campus · NORTH';
const _unavailable = 'Assigned campus access could not be verified.';
const _record = {'id': _id, 'code': 'NORTH', 'label': 'Synthetic north campus'};

Map<String, Object?> _membership(List<String> permissions) => {
  ...activeMember,
  'permissions': permissions,
};

class _AssignedCampusWireAdapter extends DirectoryAdapter {
  _AssignedCampusWireAdapter(this.wire)
    : super((r) => r.path == membershipPath
          ? (200, [_membership([_assigned])])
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

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.interceptors.add(
      InterceptorsWrapper(onResponse: (response, handler) {
        if (response.requestOptions.path == membershipPath ||
            response.requestOptions.path == _point) {
          response.headers.set('Cache-Control', 'no-store');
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

  Future<void> signIn(DirectoryAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    final target = find.text(text).hitTestable();
    await tester.scrollUntilVisible(
      target,
      145,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, DirectoryAdapter adapter) async {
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

  Future<void> enterReference(WidgetTester tester, String value) async {
    final field = find.byType(TextField).hitTestable();
    await tester.scrollUntilVisible(
      field,
      145,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(field, value);
    await tester.pumpAndSettle();
  }

  test('only the full canonical nonzero campus reference is accepted', () {
    expect(AssignedCampusReference.tryParse(_id), isNotNull);
    for (final wrong in [
      '',
      _id.toUpperCase(),
      ' $_id',
      '$_id/',
      '00000000-0000-0000-0000-000000000000',
    ]) {
      expect(AssignedCampusReference.tryParse(wrong), isNull);
    }
  });

  test('the native same-school exact result cannot substitute another campus', () async {
    final adapter = DirectoryAdapter((r) => r.path == membershipPath
        ? (200, [_membership([_assigned])])
        : r.path == _point
        ? (200, {..._record, 'id': 'de36c68f-0f21-401c-8f2c-4098df18e89d'})
        : (404, null));
    await signIn(adapter);
    final school = SchoolMembership.fromJson(_membership([_assigned]));
    await expectLater(
      directory.exactAssignedCampus(
        school,
        AssignedCampusReference.tryParse(_id)!,
        cancel: CancelToken(),
      ),
      failure(DirectoryFailureKind.forbidden),
    );
    expect(adapter.requests.map((r) => r.path), [membershipPath, _point]);
  });

  test('a duplicate identity cannot act as a valid exact campus response', () async {
    final adapter = _AssignedCampusWireAdapter(
      '{"id":"00000000-0000-0000-0000-000000000000",'
      '"id":"$_id","code":"NORTH","label":"Synthetic north campus"}',
    );
    await signIn(adapter);
    final school = SchoolMembership.fromJson(_membership([_assigned]));
    await expectLater(
      directory.exactAssignedCampus(
        school,
        AssignedCampusReference.tryParse(_id)!,
        cancel: CancelToken(),
      ),
      failure(DirectoryFailureKind.invalidResponse),
    );
    expect(adapter.requests.map((r) => r.path), [membershipPath, _point]);
  });

  test('a broad-only campus reader cannot start any assigned read', () async {
    final adapter = DirectoryAdapter((_) => (404, null));
    await signIn(adapter);
    final school = SchoolMembership.fromJson(_membership([_broad]));
    await expectLater(
      directory.exactAssignedCampus(
        school,
        AssignedCampusReference.tryParse(_id)!,
        cancel: CancelToken(),
      ),
      failure(DirectoryFailureKind.forbidden),
    );
    expect(adapter.requests, isEmpty);
  });

  testWidgets('assigned-only user checks one explicit known campus', (tester) async {
    final adapter = DirectoryAdapter((r) => r.path == membershipPath
        ? (200, [_membership([_assigned])])
        : r.path == _point
        ? (200, _record)
        : (404, null));
    await open(tester, adapter);
    await tap(tester, 'My assigned campus');
    await enterReference(tester, '$_id/');
    await tap(tester, 'Check this campus');
    expect(
      find.text('Enter the exact campus reference from your school.'),
      findsOneWidget,
    );
    expect(adapter.requests.where((r) => r.path == _point), isEmpty);
    await enterReference(tester, _id);
    expect(adapter.requests.where((r) => r.path == _point), isEmpty);

    final cut = adapter.requests.length;
    await tap(tester, 'Check this campus');
    expect(find.text(_result), findsOneWidget);
    expect(find.text(_id, skipOffstage: false), findsNothing);
    expect(find.text('Campus catalogue'), findsNothing);
    final reads = adapter.requests.skip(cut);
    expect(reads.map((r) => r.path), [membershipPath, _point, membershipPath]);
    expect(reads.every((r) => r.method == 'GET' && !r.followRedirects), isTrue);
    expect(reads.singleWhere((r) => r.path == _point).queryParameters, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('late assigned grant loss never falls back to broad campus access', (tester) async {
    var assigned = true;
    final adapter = DirectoryAdapter((r) {
      if (r.path == membershipPath) {
        return (200, [_membership([_broad, if (assigned) _assigned])]);
      }
      if (r.path == _point) {
        assigned = false;
        return (200, _record);
      }
      return (404, null);
    });
    await open(tester, adapter);
    await tap(tester, 'My assigned campus');
    await enterReference(tester, _id);
    final cut = adapter.requests.length;
    await tap(tester, 'Check this campus');
    expect(find.text(_unavailable), findsOneWidget);
    expect(find.text(_result), findsNothing);
    expect(adapter.requests.skip(cut).map((r) => r.path), [
      membershipPath,
      _point,
      membershipPath,
    ]);
    expect(adapter.requests.every((r) => !r.path.contains('/campuses')), isTrue);
  });

  testWidgets('workspace lock discards pending proof and never restores the result', (tester) async {
    final waiting = Completer<(int, Object?)>();
    final adapter = DirectoryAdapter((r) {
      if (r.path == membershipPath) return (200, [_membership([_assigned])]);
      if (r.path == _point) return waiting.future;
      return (404, null);
    });
    await open(tester, adapter);
    await tap(tester, 'My assigned campus');
    await enterReference(tester, _id);
    await tester.tap(find.text('Check this campus').hitTestable());
    for (var i = 0; i < 40 && !adapter.requests.any((r) => r.path == _point); i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final point = adapter.requests.singleWhere((r) => r.path == _point);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(point.cancelToken?.isCancelled, isTrue);
    waiting.complete((200, _record));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(_result), findsNothing);
    expect(adapter.requests.where((r) => r.path == _point), hasLength(1));
    expect(tester.takeException(), isNull);
  });
}
