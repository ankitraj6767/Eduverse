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
  Completer<void>? heldResponse;
  Completer<void>? entered;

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
    final pending = heldResponse;
    if (pending != null) {
      entered?.complete();
      await pending.future;
    }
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

  test('all closed time presets request exact UTC ranges with no cursor', () async {
    final end = DateTime.utc(2028, 2, 29, 12);
    for (final window in StaffAuditWindow.values) {
      fixture.requests.clear();
      expect(
        (await directory.recentSchoolAudit(
          school,
          now: end,
          cancel: CancelToken(),
          window: window,
        )).single.action,
        _label,
      );
      expect(fixture.requests.map((r) => (r.method, r.path)), [
        ('GET', membershipPath),
        ('GET', _timeline),
        ('GET', membershipPath),
      ]);
      expect(fixture.requests[1].queryParameters, {
        'from': end.subtract(Duration(days: window.days)).toIso8601String(),
        'to': end.toIso8601String(),
        'limit': 24,
      });
    }
  });

  test('closed category adds only its native prefix and rejects other actions', () async {
    for (final category in StaffAuditCategory.values.where((c) => c.prefix != null)) {
      fixture.requests.clear();
      final action = category == StaffAuditCategory.modules
          ? _label
          : '${category.prefix}updated';
      fixture.rewrite = (wire) => wire.replaceFirst(_label, action);
      final rows = await directory.recentSchoolAudit(
        school,
        now: DateTime.utc(2028, 2, 29, 12),
        cancel: CancelToken(),
        category: category,
      );
      expect(rows.single.action, action);
      expect(fixture.requests[1].queryParameters, {
        'from': '2028-02-22T12:00:00.000Z',
        'to': '2028-02-29T12:00:00.000Z',
        'limit': 24,
        'prefix': category.prefix,
      });
    }
    fixture.rewrite = null;
    await expectLater(
      directory.recentSchoolAudit(
        school,
        now: DateTime.utc(2028, 2, 29, 12),
        cancel: CancelToken(),
        category: StaffAuditCategory.fees,
      ),
      failure(DirectoryFailureKind.invalidResponse),
    );
    fixture.rewrite = (wire) => wire.replaceFirst(_label, 'fees.updated');
    fixture.revokeOnRead = true;
    await expectLater(
      directory.recentSchoolAudit(
        school,
        now: DateTime.utc(2028, 2, 29, 12),
        cancel: CancelToken(),
        category: StaffAuditCategory.fees,
      ),
      failure(DirectoryFailureKind.forbidden),
    );
  });

  test('cancelled filtered read discards a held response without retry', () async {
    fixture.rewrite = (wire) => wire.replaceFirst(_label, 'fees.updated');
    fixture.heldResponse = Completer<void>();
    fixture.entered = Completer<void>();
    final cancel = CancelToken();
    final pending = directory.recentSchoolAudit(
      school,
      now: DateTime.utc(2028, 2, 29, 12),
      cancel: cancel,
      category: StaffAuditCategory.fees,
      window: StaffAuditWindow.month,
    );
    final denied = expectLater(pending, throwsA(isA<DirectoryFailure>()));
    await fixture.entered!.future;
    cancel.cancel();
    fixture.heldResponse!.complete();
    await denied;
    expect(fixture.requests.where((r) => r.path == _timeline), hasLength(1));
    expect(fixture.requests.every((r) => r.method == 'GET'), isTrue);
  });

  testWidgets('filter choice clears old rows and waits for explicit load', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWithValue(WorkspaceRuntime(session, directory)),
        ],
        child: const EduverseApp(initialLocation: '/workspace'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oak Grove'));
    await tester.pumpAndSettle();
    final tile = find.text('School audit timeline').hitTestable();
    await tester.scrollUntilVisible(tile, 160, scrollable: find.byType(Scrollable).first);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load recent actions'));
    await tester.pumpAndSettle();
    expect(find.text(_label), findsOneWidget);
    await tester.tap(find.text('Choose audit filters'));
    await tester.pumpAndSettle();
    // The filter section is a single scrollable header: ensureVisible alone
    // can leave the target below the viewport or behind the sticky AppBar.
    final auditScroll = find.ancestor(
      of: find.text('Hide audit filters'),
      matching: find.byType(Scrollable),
    );
    Future<void> tapFilterControl(String label, double dragY) async {
      final target = find.text(label).hitTestable();
      for (var step = 0; step < 8 && target.evaluate().isEmpty; step++) {
        expect(auditScroll, findsOneWidget);
        await tester.drag(auditScroll, Offset(0, dragY));
        await tester.pumpAndSettle();
      }
      expect(target, findsOneWidget, reason: 'Visible audit control: $label');
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tapFilterControl('Last 31 days', -140);
    expect(find.text('Selected: Last 31 days · All action categories'), findsOneWidget);
    expect(find.text(_label), findsNothing);
    expect(fixture.requests.where((r) => r.path == _timeline), hasLength(1));
    await tapFilterControl('Fees', -140);
    expect(find.text('Selected: Last 31 days · Fees'), findsOneWidget);
    expect(find.text(_label), findsNothing);
    expect(fixture.requests.where((r) => r.path == _timeline), hasLength(1));
    fixture.rewrite = (wire) => wire.replaceFirst(_label, 'fees.updated');
    await tapFilterControl('Load selected actions', 140);
    expect(find.text('fees.updated'), findsOneWidget);
    final reads = fixture.requests.where((r) => r.path == _timeline).toList();
    expect(reads, hasLength(2));
    expect(reads.last.queryParameters['prefix'], 'fees.');
    expect(DateTime.parse(reads.last.queryParameters['to'] as String)
        .difference(DateTime.parse(reads.last.queryParameters['from'] as String)),
        const Duration(days: 31));
    expect(find.textContaining(_marker), findsNothing);
    expect(fixture.requests.every((r) => r.method == 'GET'), isTrue);
  });

}
