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

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _timeline = '/api/v1/schools/$schoolId/audit-events';
const _marker = 'synthetic_cursor_not_displayed';
const _label = 'school.module.academic_tools.enabled';
const _permission = 'audit.events.read';

Map<String, Object?> _membership(bool allowed) => {
  ...activeMember,
  'permissions': [if (allowed) _permission],
};

class _AuditFixture extends DirectoryAdapter {
  _AuditFixture() : super((_) => (404, null));

  bool allowed = true;
  bool revokeOnRead = false;
  int timelineStatus = 200;
  String cacheControl = 'no-store';
  bool partial = false;
  String Function(String)? rewrite;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (options.path != membershipPath && options.path != _timeline) {
      return super.fetch(options, data, cancel);
    }
    requests.add(options);
    if (options.path == membershipPath) {
      return ResponseBody.fromString(
        jsonEncode([_membership(allowed)]),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
          'cache-control': ['no-store'],
        },
      );
    }
    final until = DateTime.parse(options.queryParameters['to'] as String);
    final stamp = until.subtract(const Duration(hours: 1)).toIso8601String();
    final wire =
        '[{"cursor":"$_marker","action":"$_label","occurredAt":"$stamp"}]';
    if (revokeOnRead) allowed = false;
    return ResponseBody.fromString(
      rewrite?.call(wire) ?? wire,
      timelineStatus,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        'cache-control': [cacheControl],
        if (partial) 'content-range': ['items 0-0/15'],
      },
    );
  }
}

void main() {
  late Dio dio;
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late _AuditFixture fixture;
  final school = SchoolMembership.fromJson(_membership(true));

  setUp(() async {
    fixture = _AuditFixture();
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = fixture;
    directory = SchoolDirectory(dio, session);
    await session.restore();
    await session.signIn();
  });

  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<List<StaffAuditEvent>> load() => directory.recentSchoolAudit(
    school,
    now: DateTime.utc(2028, 2, 29, 12),
    cancel: CancelToken(),
  );

  test(
    'recent audit uses one bounded exact GET between permission checks',
    () async {
      final rows = await load();
      expect(rows.single.action, _label);
      expect(rows.single.occurredAt, DateTime.utc(2028, 2, 29, 11));
      expect(fixture.requests.map((r) => (r.method, r.path)), [
        ('GET', membershipPath),
        ('GET', _timeline),
        ('GET', membershipPath),
      ]);
      expect(fixture.requests[1].queryParameters, {
        'from': '2028-02-22T12:00:00.000Z',
        'to': '2028-02-29T12:00:00.000Z',
        'limit': 24,
      });
    },
  );

  test(
    'never reads audit before a fresh grant; late denial hides every row',
    () async {
      fixture.allowed = false;
      await expectLater(load(), failure(DirectoryFailureKind.forbidden));
      expect(fixture.requests.map((r) => r.path), [membershipPath]);

      fixture.allowed = true;
      fixture.revokeOnRead = true;
      await expectLater(load(), failure(DirectoryFailureKind.forbidden));
      expect(fixture.requests.map((r) => r.path), [
        membershipPath,
        membershipPath,
        _timeline,
        membershipPath,
      ]);
    },
  );

  test('accepts native non-module snake-case audit action codes', () async {
    for (final action in [
      'inventory.stock.alert_threshold_changed',
      'inventory.assets.state_changed',
      'transport.trip.rider_marked',
      'facility.state_changed',
    ]) {
      fixture.rewrite = (wire) => wire.replaceFirst(_label, action);
      expect((await load()).single.action, action);
    }
  });

  test('includes the exact start and excludes the exact end instant', () async {
    fixture.rewrite = (wire) =>
        wire.replaceFirst('2028-02-29T11', '2028-02-22T12');
    expect((await load()).single.occurredAt, DateTime.utc(2028, 2, 22, 12));
    fixture.rewrite = (wire) =>
        wire.replaceFirst('2028-02-29T11', '2028-02-29T12');
    await expectLater(load(), failure(DirectoryFailureKind.invalidResponse));
  });

  test('ambiguous, extra, old, ranged and cacheable replies fail closed',
      () async {
    final invalid = failure(DirectoryFailureKind.invalidResponse);
    fixture.rewrite = (wire) => wire.replaceFirst(
      '"action":',
      '"action":"school.note.changed","action":',
    );
    await expectLater(load(), invalid);
    fixture.rewrite = (wire) => wire.replaceFirst('{', '{"label":"extra",');
    await expectLater(load(), invalid);
    fixture.rewrite = (wire) => wire.replaceFirst('2028-02-29', '2028-02-21');
    await expectLater(load(), invalid);
    fixture.rewrite = null;
    fixture.partial = true;
    await expectLater(load(), invalid);
    fixture.partial = false;
    fixture.cacheControl = 'public';
    await expectLater(load(), invalid);
  });

  testWidgets(
    'opens recent audit explicitly without exposing cursor',
    (tester) async {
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
      expect(fixture.requests.where((r) => r.path == _timeline), isEmpty);
      final tile = find.text('School audit timeline').hitTestable();
      await tester.scrollUntilVisible(
        tile,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(fixture.requests.where((r) => r.path == _timeline), isEmpty);
      await tester.tap(find.text('Load recent actions'));
      await tester.pumpAndSettle();
      expect(find.text(_label), findsOneWidget);
      expect(find.textContaining(_marker), findsNothing);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(find.text('Workspace hidden'), findsOneWidget);
      expect(find.text(_label), findsNothing);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(_label), findsNothing);
      expect(fixture.requests.where((r) => r.path == _timeline), hasLength(1));
    },
  );
}
