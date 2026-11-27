import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scrollable;

import 'my_children_test.dart'
    show activeMember, anotherSchoolId, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _grant = 'helpdesk.categories.manage';
const _aRoot = '/api/v1/schools/$schoolId/helpdesk';
const _bRoot = '/api/v1/schools/$anotherSchoolId/helpdesk';
const _aCap = '$_aRoot/capabilities';
const _bCap = '$_bRoot/capabilities';
const _aList = '$_aRoot/categories';
const _bList = '$_bRoot/categories';
const _enabled = {'canRead': false, 'canManage': false, 'canConfigure': true};
final _a = {
  ...activeMember,
  'permissions': [_grant],
};
final _b = {
  ...otherMember,
  'permissions': [_grant],
};

Map<String, Object?> _row(int i, {String? label, bool enabled = true}) => {
  'id': 'abcd1234-0000-4000-8000-${i.toString().padLeft(12, '0')}',
  'code': 'CATEGORY_$i',
  'label': label ?? 'School category $i',
  'enabled': enabled,
  'revision': 2,
};

class _Raw extends DirectoryAdapter {
  _Raw(this.raw, super.reply);
  final String? Function(RequestOptions) raw;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    final text = raw(request);
    if (text == null) return super.fetch(request, data, cancel);
    requests.add(request);
    return ResponseBody.fromString(
      text,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  late Dio dio;
  late WorkspaceSession session;
  late SchoolDirectory directory;
  final a = SchoolMembership.fromJson(_a);
  final b = SchoolMembership.fromJson(_b);

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> signIn(DirectoryAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
  }

  Future<void> mount(WidgetTester tester, DirectoryAdapter adapter) async {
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
  }

  Future<void> open(
    WidgetTester tester,
    String school, {
    bool settle = true,
  }) async {
    await tester.tap(find.text(school));
    await tester.pumpAndSettle();
    final entry = find.text('Helpdesk categories').hitTestable();
    await tester.scrollUntilVisible(
      entry,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(entry);
    await tester.pump();
    if (settle) await tester.pumpAndSettle();
  }

  test(
    'only current configuration grant and capability allow an exact ordered page',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [_a, _b]),
          _aCap => (200, _enabled),
          _aList =>
            r.queryParameters['after'] == null
                ? (
                    200,
                    List.generate(
                      20,
                      (index) => _row(index + 1, enabled: index != 0),
                    ),
                  )
                : (200, [_row(21)]),
          _ => (404, null),
        },
      );
      await signIn(adapter);
      final first = await directory.staffHelpdeskCategories(
        a,
        cancel: CancelToken(),
      );
      expect(first.rows.first.enabled, isFalse);
      expect(first.rows.last.code, 'CATEGORY_20');
      expect(first.next, isNotNull);

      for (final wrong in [b, SchoolMembership.fromJson(_a)]) {
        await expectLater(
          directory.staffHelpdeskCategories(
            wrong,
            after: first.next,
            cancel: CancelToken(),
          ),
          failure(DirectoryFailureKind.forbidden),
        );
      }
      final second = await directory.staffHelpdeskCategories(
        a,
        after: first.next,
        cancel: CancelToken(),
      );
      expect(second.rows.single.label, 'School category 21');
      expect(second.next, isNull);
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        _aCap,
        _aList,
        membershipPath,
        _aCap,
        _aList,
      ]);
      expect(adapter.requests.last.queryParameters, {
        'limit': 20,
        'after': _row(20)['id'],
      });
      for (final request in adapter.requests) {
        expect(request.method, 'GET');
        expect(request.data, isNull);
        expect(request.followRedirects, isFalse);
        expect(request.headers['Cache-Control'], 'no-store');
      }
    },
  );

  test(
    'queue roles, stale membership and missing or ambiguous capability never read categories',
    () async {
      var granted = true;
      var capCase = 'non-config';
      final adapter = _Raw(
        (r) => r.path == _aCap && capCase == 'duplicate'
            ? r'{"canRead":true,"canManage":true,"canConfigure":false,"can\u0043onfigure":true}'
            : null,
        (r) => switch (r.path) {
          membershipPath => (200, [granted ? _a : activeMember]),
          _aCap =>
            capCase == 'module-off'
                ? (403, null)
                : (
                    200,
                    {'canRead': true, 'canManage': true, 'canConfigure': false},
                  ),
          _ => (404, null),
        },
      );
      await signIn(adapter);
      final queueOnly = SchoolMembership.fromJson({
        ...activeMember,
        'permissions': ['helpdesk.queue.read', 'helpdesk.queue.manage'],
      });
      final denied = failure(DirectoryFailureKind.forbidden);
      Future<StaffHelpdeskCategoryPage> read(SchoolMembership scope) =>
          directory.staffHelpdeskCategories(scope, cancel: CancelToken());
      await expectLater(read(queueOnly), denied);
      expect(adapter.requests, isEmpty);
      granted = false;
      await expectLater(read(a), denied);
      expect(adapter.requests.map((r) => r.path), [membershipPath]);
      granted = true;
      await expectLater(read(a), denied);
      capCase = 'module-off';
      await expectLater(read(a), denied);
      capCase = 'duplicate';
      await expectLater(read(a), failure(DirectoryFailureKind.invalidResponse));
      expect(adapter.requests.where((r) => r.path == _aList), isEmpty);
    },
  );

  test(
    'malformed, foreign-shaped, duplicate and over-cap category pages fail closed',
    () async {
      Object body = [];
      String? raw;
      final adapter = _Raw(
        (r) => r.path == _aList ? raw : null,
        (r) => switch (r.path) {
          membershipPath => (200, [_a]),
          _aCap => (200, _enabled),
          _aList => (200, body),
          _ => (404, null),
        },
      );
      await signIn(adapter);
      Future<StaffHelpdeskCategoryPage> read(CancelToken cancel) =>
          directory.staffHelpdeskCategories(a, cancel: cancel);
      expect((await read(CancelToken())).rows, isEmpty);
      for (final malformed in [
        [_row(2), _row(1)],
        [
          _row(1),
          {..._row(2), 'code': 'CATEGORY_1'},
        ],
        [
          {..._row(1), 'code': 'not-canonical'},
        ],
        [
          {..._row(1), 'body': 'not a category field'},
        ],
        [
          {..._row(1), 'revision': 9007199254740992},
        ],
        List.generate(21, (index) => _row(index + 1)),
      ]) {
        body = malformed;
        await expectLater(
          read(CancelToken()),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      raw =
          r'[{"id":"abcd1234-0000-4000-8000-000000000001","code":"CATEGORY_1","label":"Early","l\u0061bel":"Late","enabled":true,"revision":0}]';
      await expectLater(
        read(CancelToken()),
        failure(DirectoryFailureKind.invalidResponse),
      );
      raw = '[]'.padRight(32769);
      final caller = CancelToken();
      await expectLater(
        read(caller),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(caller.isCancelled, isFalse);
      expect(adapter.requests.last.cancelToken?.isCancelled, isTrue);
    },
  );

  testWidgets(
    'refresh hides a previously visible configuration when effective role is revoked',
    (tester) async {
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [revoked ? activeMember : _a]),
          _aCap => (200, _enabled),
          _aList => (
            200,
            [_row(1, label: 'Private category label', enabled: false)],
          ),
          _ => (404, null),
        },
      );
      await mount(tester, adapter);
      expect(adapter.requests.map((r) => r.path), [membershipPath]);
      await open(tester, 'Oak Grove');
      expect(find.text('Private category label'), findsOneWidget);
      expect(find.textContaining('Status: Disabled'), findsOneWidget);
      expect(find.text('Edit category'), findsNothing);
      expect(find.text('Create category'), findsNothing);
      revoked = true;
      await tester.tap(find.text('Refresh categories').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Private category label'), findsNothing);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        membershipPath,
        _aCap,
        _aList,
        membershipPath,
      ]);
    },
  );

  testWidgets(
    'school handoff cancels pending configuration and suppresses a late former-school page',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [_a, _b]),
          _aCap || _bCap => (200, _enabled),
          _aList => pending.future,
          _bList => (200, [_row(3, label: 'Second school category')]),
          _ => (404, null),
        },
      );
      await mount(tester, adapter);
      await open(tester, 'Oak Grove', settle: false);
      for (var i = 0; i < 25 && adapter.requests.last.path != _aList; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final first = adapter.requests.last;
      expect(first.path, _aList);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(first.cancelToken?.isCancelled, isTrue);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(adapter.requests.where((r) => r.path == _bList), isEmpty);

      await open(tester, 'Cedar Creek');
      expect(find.text('Second school category'), findsOneWidget);
      pending.complete((200, [_row(1, label: 'Late former-school category')]));
      await tester.pumpAndSettle();
      expect(find.text('Late former-school category'), findsNothing);
      expect(find.text('Second school category'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _aList), hasLength(1));
      expect(adapter.requests.where((r) => r.path == _bList), hasLength(1));
      expect(
        adapter.requests.every(
          (r) =>
              r.method == 'GET' &&
              !r.path.contains('/queue') &&
              !r.path.contains('/tickets'),
        ),
        isTrue,
      );
    },
  );
}
