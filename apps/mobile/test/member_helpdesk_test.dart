import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable, TextField;

import 'my_children_test.dart' show activeMember, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/my-helpdesk';
const _cap = '$_root/capabilities';
const _categories = '$_root/categories';
const _tickets = '$_root/tickets';
const _title = 'Synthetic request';
const _body = 'First line.\nRead <b>plain text</b> https://example.invalid/';
String _categoryId(int n) =>
    '83eaf087-3912-4442-aa55-${n.toString().padLeft(12, '0')}';
String _ticketId(int n) =>
    'ed8b0b3d-7071-4879-be08-${n.toString().padLeft(12, '0')}';
final _detail = '$_tickets/${_ticketId(1)}';
final _cancel = '$_detail/cancellation';

Map<String, Object?> _category(int n) => {
  'id': _categoryId(n),
  'label': 'School support $n',
  'code': 'SUPPORT_$n',
};

Map<String, Object?> ticket(int n, {String state = 'OPEN', int revision = 0}) =>
    {
      'id': _ticketId(n),
      'categoryId': _categoryId(1),
      'categoryLabel': 'School support 1',
      'title': _title,
      'body': _body,
      'state': state,
      'revision': revision,
      'resolution': state == 'RESOLVED'
          ? 'Private synthetic school response'
          : null,
      'createdAt': '2028-03-01T12:00:00Z',
      'closedAt': state == 'RESOLVED' || state == 'CANCELLED'
          ? '2028-03-02T12:00:00Z'
          : null,
    };

(int, Object?) standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [activeMember]),
  _cap => (200, {'enabled': true}),
  _categories => (200, [_category(1)]),
  _tickets when r.method == 'POST' => (201, ticket(1)),
  _tickets => (200, [ticket(1)]),
  _ when r.path == _detail => (200, ticket(1)),
  _ when r.path == _cancel => (200, ticket(1, state: 'CANCELLED', revision: 1)),
  _ => (404, null),
};

Matcher issue(HelpdeskWriteIssue value) => throwsA(
  isA<HelpdeskWriteFailure>().having(
    (failure) => failure.issue,
    'issue',
    value,
  ),
);

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(activeMember);

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> signIn() async {
    await session.restore();
    await session.signIn();
  }

  Future<MemberHelpdeskAccess> authorized(DirectoryAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await signIn();
    return directory.memberHelpdeskAccess(school);
  }

  Future<void> tapList(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      140,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, DirectoryAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await signIn();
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
    await tapList(tester, 'School helpdesk');
  }

  Future<void> compose(WidgetTester tester) async {
    await tapList(tester, 'Open a helpdesk request');
    await tapList(tester, 'School support 1');
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), _title);
    await tester.enterText(fields.at(1), _body);
    await tester.pump();
    await tapList(tester, 'Review helpdesk request');
  }

  test(
    'own lists and exact detail use active module scope and opaque cursor',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _tickets
            ? (
                200,
                r.queryParameters['after'] == null
                    ? List.generate(50, (i) => ticket(i + 1))
                    : [ticket(51)],
              )
            : standard(r),
      );
      final access = await authorized(adapter);
      final first = await directory.memberHelpdeskTickets(school, access);
      final next = await directory.memberHelpdeskTickets(
        school,
        access,
        after: first.next,
      );
      expect(next.rows.single.title, _title);
      expect(next.next, isNull);
      expect(
        (await directory.memberHelpdeskTicket(
          school,
          access,
          first.rows.first,
        )).body,
        _body,
      );
      expect(adapter.requests.map((r) => r.path), [
        _cap,
        _cap,
        _tickets,
        _cap,
        _tickets,
        _cap,
        _detail,
      ]);
      expect(
        adapter.requests.every((r) => r.method == 'GET' && !r.followRedirects),
        isTrue,
      );
      expect(adapter.requests[4].queryParameters, {
        'limit': 50,
        'after': _ticketId(50),
      });
      expect(adapter.requests.last.headers['Cache-Control'], 'no-store');
    },
  );

  test(
    'writes normalize once and repeat the same UUID and exact payload after ambiguity',
    () async {
      var posts = 0;
      final adapter = DirectoryAdapter(
        (r) => r.method == 'POST'
            ? (++posts == 1
                  ? (503, null)
                  : (200, ticket(1, state: 'IN_PROGRESS', revision: 1)))
            : standard(r),
      );
      final access = await authorized(adapter);
      final category = (await directory.memberHelpdeskCategories(
        school,
        access,
      )).rows.single;
      expect(
        ReviewedHelpdeskRequest.review(category, 'No\nline', _body),
        isNull,
      );
      expect(
        ReviewedHelpdeskRequest.review(category, _title, 'a' * 5001),
        isNull,
      );
      final reviewed = ReviewedHelpdeskRequest.review(
        category,
        '  $_title  ',
        _body.replaceAll('\n', '\r\n'),
      )!;
      Future<MemberHelpdeskTicket> send() => directory.submitReviewedHelpdesk(
        school,
        access,
        reviewed,
        cancel: CancelToken(),
      );
      await expectLater(send(), issue(HelpdeskWriteIssue.unconfirmed));
      await directory.memberHelpdeskTickets(school, access);
      expect(posts, 1);
      expect((await send()).state, MemberHelpdeskState.inProgress);
      final writes = adapter.requests.where((r) => r.method == 'POST').toList();
      expect(jsonEncode(writes.first.data), jsonEncode(writes.last.data));
      final payload = writes.last.data as Map;
      expect(payload['title'], _title);
      expect(payload['body'], _body);
      expect(
        payload['operationId'],
        matches(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      );
    },
  );

  test(
    'changed category, revoked module and foreign session or lane never send mutations',
    () async {
      var mode = 0;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _cap when mode == 2 => (403, null),
          _categories when mode == 1 => (
            200,
            [
              {..._category(1), 'label': 'New category label'},
            ],
          ),
          _categories => (200, List.generate(50, (i) => _category(i + 1))),
          _ => standard(r),
        },
      );
      final access = await authorized(adapter);
      final categories = await directory.memberHelpdeskCategories(
        school,
        access,
      );
      final reviewed = ReviewedHelpdeskRequest.review(
        categories.rows.first,
        _title,
        _body,
      )!;
      Future<MemberHelpdeskTicket> send() => directory.submitReviewedHelpdesk(
        school,
        access,
        reviewed,
        cancel: CancelToken(),
      );
      final count = adapter.requests.length;
      final denied = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.memberHelpdeskTickets(school, access, after: categories.next),
        denied,
      );
      await expectLater(
        directory.memberHelpdeskTickets(
          SchoolMembership.fromJson(otherMember),
          access,
        ),
        denied,
      );
      await expectLater(
        SchoolDirectory(dio, session).memberHelpdeskTickets(school, access),
        denied,
      );
      expect(adapter.requests.length, count);
      mode = 1;
      await expectLater(send(), issue(HelpdeskWriteIssue.stale));
      mode = 2;
      await expectLater(send(), issue(HelpdeskWriteIssue.denied));
      session.suspendProtectedReads();
      await expectLater(send(), issue(HelpdeskWriteIssue.denied));
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    },
  );

  test(
    'cancellation requires exact fresh revision and never retries 409/uncertain writes',
    () async {
      var revision = 0;
      var code = 409;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _ when r.path == _detail => (200, ticket(1, revision: revision)),
          _ when r.path == _cancel => (
            code,
            ticket(1, state: 'CANCELLED', revision: revision + 1),
          ),
          _ => standard(r),
        },
      );
      final access = await authorized(adapter);
      final selection = (await directory.memberHelpdeskTickets(
        school,
        access,
      )).rows.single;
      final reviewed = await directory.memberHelpdeskTicket(
        school,
        access,
        selection,
      );
      Future<MemberHelpdeskTicket> cancel() => directory.cancelReviewedHelpdesk(
        school,
        access,
        reviewed,
        cancel: CancelToken(),
      );
      revision = 1;
      await expectLater(cancel(), issue(HelpdeskWriteIssue.stale));
      expect(adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
      revision = 0;
      await expectLater(cancel(), issue(HelpdeskWriteIssue.stale));
      code = 503;
      await expectLater(cancel(), issue(HelpdeskWriteIssue.unconfirmed));
      code = 200;
      expect((await cancel()).state, MemberHelpdeskState.cancelled);
      final writes = adapter.requests.where((r) => r.method == 'PUT').toList();
      expect(writes, hasLength(3));
      expect(
        writes.every(
          (r) => r.path == _cancel && r.data['expectedRevision'] == 0,
        ),
        isTrue,
      );
    },
  );

  test(
    'mis-scoped ticket, malformed clock or terminal status is never displayed',
    () async {
      final access = await authorized(DirectoryAdapter(standard));
      final reviewed = (await directory.memberHelpdeskTickets(
        school,
        access,
      )).rows.single;
      for (final rows in [
        [ticket(2), ticket(1)],
        [ticket(1), ticket(1)],
        [
          {...ticket(1), 'state': 'PRIVATE'},
        ],
        [
          {...ticket(1), 'closedAt': '2028-03-02T12:00:00Z'},
        ],
        [
          {...ticket(1, state: 'RESOLVED'), 'resolution': null},
        ],
        [
          {...ticket(1), 'body': 'a\u0000b'},
        ],
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _tickets ? (200, rows) : standard(r),
        );
        await expectLater(
          directory.memberHelpdeskTickets(school, access),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      dio.httpClientAdapter = DirectoryAdapter(
        (r) => r.path == _detail ? (200, ticket(2)) : standard(r),
      );
      await expectLater(
        directory.memberHelpdeskTicket(school, access, reviewed),
        failure(DirectoryFailureKind.forbidden),
      );
    },
  );

  testWidgets(
    'module off hides both actions; no private list or category traffic',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _cap ? (200, {'enabled': false}) : standard(r),
      );
      await open(tester, adapter);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('My helpdesk requests'), findsNothing);
      expect(find.text('Open a helpdesk request'), findsNothing);
      expect(adapter.requests.map((r) => r.path), [membershipPath, _cap]);
    },
  );

  testWidgets(
    'explicit review each write; captured title/body rendered plain and without protected IDs',
    (tester) async {
      var cancelled = false;
      final adapter = DirectoryAdapter((r) {
        if (r.method == 'PUT') cancelled = true;
        if (r.path == _detail) {
          return (
            200,
            {
              ...(cancelled
                  ? ticket(1, state: 'CANCELLED', revision: 1)
                  : ticket(1)),
              'actor': 'Hidden actor ID',
            },
          );
        }
        return standard(r);
      });
      await open(tester, adapter);
      await compose(tester);
      expect(find.text(_body), findsOneWidget);
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Write a helpdesk request'), findsOneWidget);
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      await tapList(tester, 'Review helpdesk request');
      await tapList(tester, 'Confirm helpdesk request');
      expect(find.text('The school confirmed your request.'), findsOneWidget);
      expect(find.text(_ticketId(1)), findsNothing);
      expect(find.text('Hidden actor ID'), findsNothing);
      expect(find.text('Attach file'), findsNothing);
      await tapList(tester, 'Review request cancellation');
      expect(adapter.requests.where((r) => r.method != 'GET'), hasLength(1));
      await tapList(tester, 'Confirm request cancellation');
      expect(
        find.text('The school confirmed the cancellation.'),
        findsOneWidget,
      );
      expect(find.text('Review request cancellation'), findsNothing);
      expect(
        adapter.requests.where((r) => r.method != 'GET').map((r) => r.path),
        [_tickets, _cancel],
      );
    },
  );

  testWidgets(
    'after an uncertain submit inspect own tickets, then explicitly retry unchanged',
    (tester) async {
      var posts = 0;
      final adapter = DirectoryAdapter(
        (r) => r.method == 'POST'
            ? (++posts == 1 ? (503, null) : (200, ticket(1)))
            : standard(r),
      );
      await open(tester, adapter);
      await compose(tester);
      await tapList(tester, 'Confirm helpdesk request');
      expect(
        find.text('The helpdesk change could not be confirmed'),
        findsOneWidget,
      );
      expect(find.text('Retry same request'), findsNothing);
      await tester.tap(find.text('Check my helpdesk requests'));
      await tester.pumpAndSettle();
      expect(posts, 1);
      await tapList(tester, 'Review unchanged request');
      expect(find.text('Edit request'), findsNothing);
      await tapList(tester, 'Retry same request');
      expect(find.text('The school confirmed your request.'), findsOneWidget);
      final writes = adapter.requests.where((r) => r.method == 'POST').toList();
      expect(writes, hasLength(2));
      expect(jsonEncode(writes.first.data), jsonEncode(writes.last.data));
    },
  );

  testWidgets(
    'app lock cancels pending submit; late response never restores draft or success',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.method == 'POST' ? pending.future : standard(r),
      );
      await open(tester, adapter);
      await compose(tester);
      await tapList(tester, 'Confirm helpdesk request', settle: false);
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final old = adapter.requests.last;
      expect(old.path, _tickets);
      expect(old.method, 'POST');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((201, ticket(1)));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('The school confirmed your request.'), findsNothing);
      expect(find.text(_body), findsNothing);
      expect(find.text('Retry same request'), findsNothing);
      expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    },
  );
}
