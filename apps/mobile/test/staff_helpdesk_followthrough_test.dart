import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scrollable;

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/helpdesk';
const _queue = '$_root/queue';
const _cap = '$_root/capabilities';
const _category = 'Synthetic facilities help';
const _title = 'Private synthetic request title';
const _body = 'Private synthetic request notes';
const _resolution = 'Private synthetic closure note';

String _id(int n) => '175b3c4a-0d20-409b-a21b-${n.toString().padLeft(12, '0')}';
final _point = '$_queue/${_id(1)}';
final _member = {...activeMember, 'permissions': ['helpdesk.queue.read']};

Map<String, Object?> _row(int n, String state, int revision) => {
  'id': _id(n),
  'categoryId': '9e0af2ae-7e01-4456-afc8-2418c961e6ad',
  'categoryLabel': _category,
  'title': _title,
  'body': _body,
  'resolution': state == 'RESOLVED' ? _resolution : null,
  'createdAt': '2028-02-29T10:00:00Z',
  'closedAt': state == 'RESOLVED' || state == 'CANCELLED'
      ? '2028-03-01T11:00:00Z'
      : null,
  'state': state,
  'revision': revision,
  'assignedToMe': false,
};

Map<String, bool> _flags(bool allowed) => {
  'canRead': allowed,
  'canManage': false,
  'canConfigure': false,
};

void main() {
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  final school = SchoolMembership.fromJson(_member);

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.interceptors.add(
      InterceptorsWrapper(onResponse: (response, handler) {
        if (response.requestOptions.path.startsWith(_root)) {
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

  Future<void> open(WidgetTester tester, DirectoryAdapter adapter) async {
    await signIn(adapter);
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
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      130,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  test('queue cursor is valid only for the originally selected state', () async {
    final adapter = DirectoryAdapter((r) => switch (r.path) {
      membershipPath => (200, [_member]),
      _cap => (200, _flags(true)),
      _queue => (200, List.generate(12, (i) => _row(i + 1, 'RESOLVED', 2))),
      _ => (404, null),
    });
    await signIn(adapter);
    final page = await directory.staffHelpdeskFollowthrough(
      school,
      StaffHelpdeskFollowthroughState.resolved,
      cancel: CancelToken(),
    );
    expect(page.rows, hasLength(12));
    expect(page.next, isNotNull);
    final count = adapter.requests.length;
    await expectLater(
      directory.staffHelpdeskFollowthrough(
        school,
        StaffHelpdeskFollowthroughState.cancelled,
        after: page.next,
        cancel: CancelToken(),
      ),
      failure(DirectoryFailureKind.forbidden),
    );
    expect(adapter.requests, hasLength(count));
  });

  for (final revoked in [false, true]) {
    testWidgets(
      'read-only helpdesk status ${revoked ? 'withholds late revoked response' : 'rechecks selected metadata'}',
      (tester) async {
        var allowed = true;
        final adapter = DirectoryAdapter((r) {
          if (r.path == membershipPath) return (200, [_member]);
          if (r.path == _cap) return (200, _flags(allowed));
          if (r.path == _queue) return (200, [_row(1, 'IN_PROGRESS', 1)]);
          if (r.path == _point) {
            allowed = !revoked;
            return (200, _row(1, 'RESOLVED', 2));
          }
          return (404, null);
        });
        await open(tester, adapter);
        await tap(tester, 'Helpdesk follow-through');
        await tap(tester, 'In progress');
        expect(adapter.requests.where((r) => r.path == _queue), isEmpty);
        await tap(tester, 'Open status queue');
        final list = adapter.requests.singleWhere((r) => r.path == _queue);
        expect(list.queryParameters, {'state': 'IN_PROGRESS', 'limit': 12});
        expect(find.text('$_category · In progress'), findsOneWidget);
        final cut = adapter.requests.length;
        await tap(tester, '$_category · In progress');
        expect(adapter.requests.skip(cut).map((r) => r.path), [
          membershipPath,
          _cap,
          _point,
          membershipPath,
          _cap,
        ]);
        expect(
          find.text('$_category · Resolved'),
          revoked ? findsNothing : findsOneWidget,
        );
        expect(
          find.text('Access no longer available'),
          revoked ? findsOneWidget : findsNothing,
        );
        expect(find.text('$_category · In progress'), findsNothing);
        for (final forbidden in [_title, _body, _resolution, _id(1), 'Claim']) {
          expect(find.text(forbidden, skipOffstage: false), findsNothing);
        }
        expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      },
    );
  }

  testWidgets(
    'cancelled exact detail returns to its original status and later page',
    (tester) async {
      const firstCategory = 'Synthetic first-page help';
      const laterCategory = 'Synthetic later-page help';
      const laterCategoryId = 'd0e79da6-8ba2-4f6e-aa13-9c82568cc652';
      final laterId = _id(13);
      final after = _id(12);
      final point = '$_queue/$laterId';
      final first = List.generate(
        12,
        (i) => {
          ..._row(i + 1, 'CANCELLED', 2),
          'categoryLabel': firstCategory,
        },
      );
      final later = {
        ..._row(13, 'CANCELLED', 2),
        'categoryId': laterCategoryId,
        'categoryLabel': laterCategory,
      };
      final adapter = DirectoryAdapter((request) {
        if (request.path == membershipPath) return (200, [_member]);
        if (request.path == _cap) return (200, _flags(true));
        if (request.path == _queue) {
          if (request.queryParameters['state'] != 'CANCELLED') {
            return (400, null);
          }
          final cursor = request.queryParameters['after'];
          if (cursor == null) return (200, first);
          if (cursor == after) return (200, [later]);
          return (400, null);
        }
        if (request.path == point) return (200, later);
        return (404, null);
      });
      await open(tester, adapter);
      await tap(tester, 'Helpdesk follow-through');
      await tap(tester, 'Cancelled');
      expect(adapter.requests.where((r) => r.path == _queue), isEmpty);
      await tap(tester, 'Open status queue');
      expect(find.text('$firstCategory · Cancelled'), findsAtLeastNWidgets(1));
      await tap(tester, 'Next page');
      expect(find.text('$laterCategory · Cancelled'), findsOneWidget);
      expect(find.text('Return to first page'), findsOneWidget);
      expect(find.text('$firstCategory · Cancelled'), findsNothing);

      final openAt = adapter.requests.length;
      await tap(tester, '$laterCategory · Cancelled');
      expect(find.text('Recorded helpdesk status'), findsOneWidget);
      expect(find.text('$laterCategory · Cancelled'), findsOneWidget);
      expect(adapter.requests.skip(openAt).map((r) => r.path), [
        membershipPath,
        _cap,
        point,
        membershipPath,
        _cap,
      ]);
      for (final hidden in [_title, _body, _resolution, laterId, 'Claim']) {
        expect(find.text(hidden, skipOffstage: false), findsNothing);
      }

      final backAt = adapter.requests.length;
      await tap(tester, 'Back to status queue');
      expect(find.text('Cancelled helpdesk requests'), findsOneWidget);
      expect(find.text('Return to first page'), findsOneWidget);
      expect(find.text('$laterCategory · Cancelled'), findsOneWidget);
      expect(find.text('$firstCategory · Cancelled'), findsNothing);
      expect(adapter.requests.skip(backAt).map((r) => r.path), [
        membershipPath,
        _cap,
        _queue,
        membershipPath,
        _cap,
      ]);
      expect(
        adapter.requests.where((r) => r.path == _queue).map(
          (r) => r.queryParameters,
        ),
        [
          {'state': 'CANCELLED', 'limit': 12},
          {'state': 'CANCELLED', 'limit': 12, 'after': after},
          {'state': 'CANCELLED', 'limit': 12, 'after': after},
        ],
      );
      expect(adapter.requests.where((r) => r.path == point), hasLength(1));
      expect(
        adapter.requests.every((r) => r.method == 'GET' && r.data == null),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  test('an exact terminal row cannot be replaced by an open response', () async {
    final adapter = DirectoryAdapter((r) => switch (r.path) {
      membershipPath => (200, [_member]),
      _cap => (200, _flags(true)),
      _queue => (200, [_row(1, 'RESOLVED', 2)]),
      _ when r.path == _point => (200, _row(1, 'OPEN', 3)),
      _ => (404, null),
    });
    await signIn(adapter);
    final page = await directory.staffHelpdeskFollowthrough(
      school,
      StaffHelpdeskFollowthroughState.resolved,
      cancel: CancelToken(),
    );
    await expectLater(
      directory.exactStaffHelpdeskFollowthrough(
        school,
        page.rows.single,
        cancel: CancelToken(),
      ),
      failure(DirectoryFailureKind.invalidResponse),
    );
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });
}
