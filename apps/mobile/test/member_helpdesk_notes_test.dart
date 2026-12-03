import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Size;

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
const _tickets = '$_root/tickets';
const _title = 'Synthetic ticket';
const _entry = 'Keep this within school.\n<b>Plain text</b>';
const _category = '7f31709e-188e-4f84-8c10-ab74ec00cac8';
String _ticketId(int n) =>
    'd679027e-0527-46bc-a27f-${n.toString().padLeft(12, '0')}';
String _detail(int n) => '$_tickets/${_ticketId(n)}';
final _messages = '${_detail(1)}/messages';

Map<String, Object?> ticket(int n, {bool closed = false}) => {
  'id': _ticketId(n),
  'categoryId': _category,
  'categoryLabel': 'Synthetic category',
  'title': _title,
  'body': 'Synthetic parent request',
  'state': closed ? 'RESOLVED' : 'OPEN',
  'revision': closed ? 2 : 0,
  'resolution': closed ? 'Synthetic resolution' : null,
  'createdAt': '2028-02-29T12:00:00Z',
  'closedAt': closed ? '2028-03-02T12:00:00Z' : null,
};

Map<String, Object?> message(int n, {bool mine = false}) => {
  'id': 'aa75613b-6d52-43bc-9801-${n.toString().padLeft(12, '0')}',
  'sequence': n,
  'authorKind': mine ? 'MEMBER' : 'SUPPORT',
  'body': mine ? _entry : 'Synthetic support note $n',
  'createdAt': '2028-03-01T12:00:00Z',
};

(int, Object?) standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [activeMember]),
  _cap => (200, {'enabled': true}),
  _tickets => (200, [ticket(1), ticket(2)]),
  _ when r.path == _detail(1) => (200, ticket(1)),
  _ when r.path == _detail(2) => (200, ticket(2)),
  _ when r.path == _messages && r.method == 'POST' => (
    201,
    message(2, mine: true),
  ),
  _ when r.path == _messages => (200, [message(1)]),
  _ => (404, null),
};

Matcher issue(HelpdeskWriteIssue value) => throwsA(
  isA<HelpdeskWriteFailure>().having((error) => error.issue, 'issue', value),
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

  Future<(MemberHelpdeskAccess, List<MemberHelpdeskTicket>)> authorized(
    DirectoryAdapter adapter,
  ) async {
    dio.httpClientAdapter = adapter;
    await signIn();
    final access = await directory.memberHelpdeskAccess(school);
    return (
      access,
      (await directory.memberHelpdeskTickets(school, access)).rows,
    );
  }

  Future<void> tap(
    WidgetTester tester,
    String text, {
    bool settle = true,
  }) async {
    final target = find.text(text).hitTestable();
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
    await tap(tester, 'School helpdesk');
    await tap(tester, 'My helpdesk requests');
    final row = find.text(_title).first.hitTestable();
    await tester.scrollUntilVisible(row, 140);
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tap(tester, 'View private notes');
  }

  Future<void> compose(WidgetTester tester) async {
    await tap(tester, 'Add a private note');
    await tester.enterText(find.byType(TextField), _entry);
    await tester.pump();
    await tap(tester, 'Review note');
  }

  testWidgets(
    'refreshes the exact later notes page and hides old notes until authorized',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final pending = Completer<(int, Object?)>();
      var laterReads = 0;
      var blocked = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _cap && blocked) return (200, {'enabled': false});
        if (r.path != _messages) return standard(r);
        if (r.queryParameters['after'] == null) {
          return (200, List.generate(50, (i) => message(i + 1)));
        }
        return ++laterReads == 2 ? pending.future : (200, [message(51)]);
      });

      await open(tester, adapter);
      expect(find.text('Refresh this notes page'), findsNothing);
      await tap(tester, 'Next page');
      final old = find.text('Synthetic support note 51');
      expect(old, findsOneWidget);

      final before = adapter.requests.length;
      await tap(tester, 'Refresh this notes page', settle: false);
      await tester.pump();
      expect(old, findsNothing);
      pending.complete((200, [message(51), message(52)]));
      await tester.pumpAndSettle();
      final added = find.text('Synthetic support note 52');
      expect(added, findsOneWidget);
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _cap,
        _detail(1),
        _messages,
      ]);
      expect(adapter.requests.last.queryParameters, {'limit': 50, 'after': 50});

      await tap(tester, 'Return to first page');
      expect(adapter.requests.last.queryParameters, {'limit': 50});
      expect(find.text('Refresh this notes page'), findsNothing);
      await tap(tester, 'Next page');

      blocked = true;
      final denied = adapter.requests.length;
      await tap(tester, 'Refresh this notes page');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(old, findsNothing);
      expect(added, findsNothing);
      expect(adapter.requests.skip(denied).map((r) => r.path), [_cap]);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  test(
    'fresh own parent proof per page, ordered sequence after, and no staff endpoints',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _messages
            ? (
                200,
                r.queryParameters['after'] == null
                    ? List.generate(50, (i) => message(i + 1))
                    : [message(51)],
              )
            : standard(r),
      );
      final (access, tickets) = await authorized(adapter);
      final first = await directory.memberHelpdeskNotes(
        school,
        access,
        tickets.first,
      );
      final next = await directory.memberHelpdeskNotes(
        school,
        access,
        tickets.first,
        after: first.next,
      );
      expect(first.canWrite, isTrue);
      expect(first.notes.first.author, HelpdeskNoteAuthor.support);
      expect(next.notes.single.sequence, 51);
      expect(next.next, isNull);
      expect(adapter.requests.map((r) => r.path), [
        _cap,
        _cap,
        _tickets,
        _cap,
        _detail(1),
        _messages,
        _cap,
        _detail(1),
        _messages,
      ]);
      expect(adapter.requests.last.queryParameters, {'limit': 50, 'after': 50});
      expect(
        adapter.requests.every((r) => r.method == 'GET' && !r.followRedirects),
        isTrue,
      );
      expect(adapter.requests.last.headers['Cache-Control'], 'no-store');
    },
  );

  test(
    'wrong own ticket, school, directory and epoch cannot replay ordinal cursor or note',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _messages
            ? (200, List.generate(50, (i) => message(i + 1)))
            : standard(r),
      );
      final (access, tickets) = await authorized(adapter);
      final first = await directory.memberHelpdeskNotes(
        school,
        access,
        tickets.first,
      );
      final note = ReviewedHelpdeskNote.review(first, _entry)!;
      final count = adapter.requests.length;
      final denied = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.memberHelpdeskNotes(
          school,
          access,
          tickets.last,
          after: first.next,
        ),
        denied,
      );
      await expectLater(
        directory.memberHelpdeskNotes(
          SchoolMembership.fromJson(otherMember),
          access,
          tickets.first,
        ),
        denied,
      );
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).memberHelpdeskNotes(school, access, tickets.first),
        denied,
      );
      session.suspendProtectedReads();
      await expectLater(
        directory.submitReviewedHelpdeskNote(
          school,
          access,
          note,
          cancel: CancelToken(),
        ),
        issue(HelpdeskWriteIssue.denied),
      );
      expect(adapter.requests.length, count);
    },
  );

  test('malformed ordinals, timestamps and actor enums are rejected', () async {
    final (access, tickets) = await authorized(DirectoryAdapter(standard));
    for (final payload in [
      [message(2)],
      [message(1), message(1)],
      [
        message(1),
        {...message(1), 'sequence': 2},
      ],
      [
        {...message(1), 'sequence': 1001},
      ],
      [
        {...message(1), 'authorKind': 'STAFF_OTHER'},
      ],
      [
        {...message(1), 'body': 'Bad\u0000body'},
      ],
      [
        {...message(1), 'createdAt': '2028-03-01'},
      ],
    ]) {
      dio.httpClientAdapter = DirectoryAdapter(
        (r) => r.path == _messages ? (200, payload) : standard(r),
      );
      await expectLater(
        directory.memberHelpdeskNotes(school, access, tickets.first),
        failure(DirectoryFailureKind.invalidResponse),
      );
    }
  });

  test(
    'closed history remains readable; closure and revocation after review stop writes',
    () async {
      var state = 0;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _ when r.path == _detail(1) && state == 1 => (
            200,
            ticket(1, closed: true),
          ),
          _ when r.path == _detail(1) && state == 2 => (404, null),
          _ => standard(r),
        },
      );
      final (access, tickets) = await authorized(adapter);
      final open = await directory.memberHelpdeskNotes(
        school,
        access,
        tickets.first,
      );
      final draft = ReviewedHelpdeskNote.review(open, _entry)!;
      state = 1;
      final history = await directory.memberHelpdeskNotes(
        school,
        access,
        tickets.first,
      );
      expect(history.canWrite, isFalse);
      expect(history.notes.single.body, 'Synthetic support note 1');
      expect(ReviewedHelpdeskNote.review(history, _entry), isNull);
      await expectLater(
        directory.submitReviewedHelpdeskNote(
          school,
          access,
          draft,
          cancel: CancelToken(),
        ),
        issue(HelpdeskWriteIssue.stale),
      );
      state = 2;
      await expectLater(
        directory.submitReviewedHelpdeskNote(
          school,
          access,
          draft,
          cancel: CancelToken(),
        ),
        issue(HelpdeskWriteIssue.denied),
      );
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
    },
  );

  test(
    'same immutable note and operation after uncertainty; closure rejects without replay',
    () async {
      var count = 0;
      final adapter = DirectoryAdapter(
        (r) => r.method == 'POST'
            ? (++count == 1 ? (503, null) : (200, message(2, mine: true)))
            : standard(r),
      );
      final (access, tickets) = await authorized(adapter);
      final page = await directory.memberHelpdeskNotes(
        school,
        access,
        tickets.first,
      );
      expect(ReviewedHelpdeskNote.review(page, ' '), isNull);
      expect(ReviewedHelpdeskNote.review(page, 'x' * 2401), isNull);
      final checked = ReviewedHelpdeskNote.review(
        page,
        ' ${_entry.replaceAll('\n', '\r\n')} ',
      )!;
      Future<void> send() => directory.submitReviewedHelpdeskNote(
        school,
        access,
        checked,
        cancel: CancelToken(),
      );
      await expectLater(send(), issue(HelpdeskWriteIssue.unconfirmed));
      await directory.memberHelpdeskNotes(school, access, tickets.first);
      expect(count, 1);
      await send();
      final writes = adapter.requests.where((r) => r.method == 'POST').toList();
      expect(jsonEncode(writes.first.data), jsonEncode(writes.last.data));
      expect(writes.last.data['body'], _entry);
      expect(
        writes.last.data['operationId'],
        matches(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      );
    },
  );

  testWidgets(
    'plain private notes with explicit review and confirm, no hidden IDs or attachments',
    (tester) async {
      var added = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _messages && r.method == 'POST') added = true;
        if (r.path == _messages && r.method == 'GET') {
          return (
            200,
            [
              {
                ...message(1),
                'authorSubject': 'Hidden actor',
                'attachment': 'Hidden file',
              },
              if (added) message(2, mine: true),
            ],
          );
        }
        return standard(r);
      });
      await open(tester, adapter);
      expect(find.text('Synthetic support note 1'), findsOneWidget);
      expect(find.textContaining('School support'), findsOneWidget);
      expect(find.text('Hidden actor'), findsNothing);
      expect(find.text('Hidden file'), findsNothing);
      await compose(tester);
      expect(find.text(_entry), findsOneWidget);
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Write a private note'), findsOneWidget);
      await tap(tester, 'Review note');
      await tap(tester, 'Confirm private note');
      expect(find.text('Your note was saved to this ticket.'), findsOneWidget);
      expect(find.text(_entry), findsOneWidget);
      expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    },
  );

  testWidgets('closed tickets display history but cannot compose', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) =>
          r.path == _detail(1) ? (200, ticket(1, closed: true)) : standard(r),
    );
    await open(tester, adapter);
    expect(
      find.text('This request is closed. Its notes are read-only.'),
      findsOneWidget,
    );
    expect(find.text('Synthetic support note 1'), findsOneWidget);
    expect(find.text('Add a private note'), findsNothing);
    expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
  });

  testWidgets(
    'uncertain send requires checking exact history before retrying unchanged',
    (tester) async {
      var sends = 0;
      final adapter = DirectoryAdapter(
        (r) => r.method == 'POST'
            ? (++sends == 1 ? (503, null) : (200, message(2, mine: true)))
            : standard(r),
      );
      await open(tester, adapter);
      await compose(tester);
      await tap(tester, 'Confirm private note');
      expect(find.text('The note could not be confirmed'), findsOneWidget);
      expect(find.text('Retry same note'), findsNothing);
      await tester.tap(find.text('Check ticket notes'));
      await tester.pumpAndSettle();
      expect(sends, 1);
      await tap(tester, 'Review unchanged note');
      expect(find.text('Edit note'), findsNothing);
      await tap(tester, 'Retry same note');
      expect(find.text('Your note was saved to this ticket.'), findsOneWidget);
      final writes = adapter.requests.where((r) => r.method == 'POST').toList();
      expect(writes, hasLength(2));
      expect(jsonEncode(writes.first.data), jsonEncode(writes.last.data));
    },
  );

  testWidgets(
    'workspace lock cancels an in-flight note; no late success or draft appears',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.method == 'POST' ? pending.future : standard(r),
      );
      await open(tester, adapter);
      await compose(tester);
      await tap(tester, 'Confirm private note', settle: false);
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final old = adapter.requests.last;
      expect(old.path, _messages);
      expect(old.method, 'POST');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((201, message(2, mine: true)));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Your note was saved to this ticket.'), findsNothing);
      expect(find.text(_entry), findsNothing);
      expect(find.text('Retry same note'), findsNothing);
      expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    },
  );
}
