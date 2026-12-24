import 'dart:async';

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
    show
        activeMember,
        child,
        childrenPath,
        fullPage,
        membershipPath,
        otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/my-recognition';
const _cap = '$_root/capabilities';
const _student = '/api/v1/schools/$schoolId/my-student';
String _id(int n) => '25faf405-46c1-4d93-835f-${n.toString().padLeft(12, '0')}';
String _linked(int number) => '$_root/children/${child(number)['studentId']}';
String _detail(int n, {int? child}) =>
    '${child == null ? _root : _linked(child)}/${_id(n)}';

Map<String, Object?> _honour(int n) => {
  'id': _id(n),
  'kind': 'ACADEMIC',
  'title': 'Creative science project $n',
  'recordedOn': '2028-02-29',
  'releasedOn': '2028-03-01',
};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [activeMember]),
  _cap => (200, {'canReadSelf': true, 'canReadLinkedChildren': true}),
  _student => (200, {'displayName': 'Synthetic student'}),
  childrenPath => (200, [child(1), child(2)]),
  _root => (200, [_honour(1)]),
  _ when r.path == _linked(1) => (200, [_honour(1)]),
  _ when r.path == _detail(1) || r.path == _detail(1, child: 1) => (
    200,
    _honour(1),
  ),
  _ => (404, null),
};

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

  Future<void> tapList(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      150,
      maxScrolls: 100,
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
    await tapList(tester, 'Student recognition');
  }

  test(
    'exact own published pages and detail reprove module and student; only GET with no-store',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _root
            ? (
                200,
                r.queryParameters['after'] == null
                    ? List.generate(50, (i) => _honour(i + 1))
                    : [_honour(51)],
              )
            : _standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.recognitionAccess(school);
      final first = await directory.memberRecognition(school, access);
      final next = await directory.memberRecognition(
        school,
        access,
        after: first.next,
      );
      expect(next.honours.single.title, 'Creative science project 51');
      expect(next.next, isNull);
      final exact = await directory.memberRecognitionDetail(
        school,
        access,
        first.honours.first,
      );
      expect(exact.title, 'Creative science project 1');
      expect(exact.recordedOn, DateTime.utc(2028, 2, 29));
      expect(exact.releasedOn, DateTime.utc(2028, 3, 1));
      expect(adapter.requests.map((r) => r.path), [
        _cap,
        _cap,
        _student,
        _root,
        _cap,
        _student,
        _root,
        _cap,
        _student,
        _detail(1),
      ]);
      expect(adapter.requests[6].queryParameters, {
        'limit': 50,
        'after': _id(50),
      });
      expect(
        adapter.requests.every((r) => r.method == 'GET' && !r.followRedirects),
        isTrue,
      );
      expect(adapter.requests.last.headers['Cache-Control'], 'no-store');
      expect(adapter.requests.where((r) => r.path.contains('/pdf')), isEmpty);
    },
  );

  test(
    'exact second-page child is reverified; revocation skips detail',
    () async {
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          childrenPath when r.queryParameters['after'] == null => (
            200,
            fullPage(),
          ),
          childrenPath => (200, revoked ? [child(52)] : [child(51)]),
          _ when r.path == _linked(51) => (200, [_honour(1)]),
          _ => _standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.recognitionAccess(school);
      final first = await directory.recognitionChildren(school, access);
      final second = await directory.recognitionChildren(
        school,
        access,
        after: first.next,
      );
      final exact = second.children.single;
      final page = await directory.memberRecognition(
        school,
        access,
        child: exact,
      );
      expect(page.honours.single.title, 'Creative science project 1');
      revoked = true;
      await expectLater(
        directory.memberRecognitionDetail(
          school,
          access,
          page.honours.single,
          child: exact,
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(
        adapter.requests.last.queryParameters['after'],
        child(50)['studentId'],
      );
      expect(
        adapter.requests.where(
          (r) =>
              r.path == _detail(1, child: 51) ||
              r.path == _root ||
              r.path == _student,
        ),
        isEmpty,
      );
    },
  );

  test(
    'different child, school, directory, capability or epoch fails before metadata',
    () async {
      var active = true;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _cap when !active => (403, null),
          _ when r.path == _linked(1) => (
            200,
            List.generate(50, (i) => _honour(i + 1)),
          ),
          _ => _standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.recognitionAccess(school);
      final children = (await directory.recognitionChildren(
        school,
        access,
      )).children;
      final page = await directory.memberRecognition(
        school,
        access,
        child: children.first,
      );
      final selection = page.honours.first;
      final count = adapter.requests.length;
      final deny = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.memberRecognition(school, access, after: page.next),
        deny,
      );
      await expectLater(
        directory.memberRecognition(
          school,
          access,
          child: children.last,
          after: page.next,
        ),
        deny,
      );
      await expectLater(
        directory.memberRecognitionDetail(
          school,
          access,
          selection,
          child: children.last,
        ),
        deny,
      );
      await expectLater(
        directory.memberRecognitionDetail(
          SchoolMembership.fromJson(otherMember),
          access,
          selection,
          child: children.first,
        ),
        deny,
      );
      await expectLater(
        SchoolDirectory(dio, session).memberRecognitionDetail(
          school,
          access,
          selection,
          child: children.first,
        ),
        deny,
      );
      expect(adapter.requests.length, count);
      active = false;
      await expectLater(
        directory.memberRecognitionDetail(
          school,
          access,
          selection,
          child: children.first,
        ),
        deny,
      );
      expect(adapter.requests.last.path, _cap);
      session.suspendProtectedReads();
      await expectLater(
        directory.memberRecognitionDetail(
          school,
          access,
          selection,
          child: children.first,
        ),
        deny,
      );
      expect(adapter.requests.length, count + 1);
    },
  );

  test(
    'invalid kind, staff rows, bad local dates and mismatched details fail closed',
    () async {
      dio.httpClientAdapter = DirectoryAdapter(_standard);
      await signIn();
      final access = await directory.recognitionAccess(school);
      final selected = (await directory.memberRecognition(
        school,
        access,
      )).honours.single;
      for (final invalid in [
        [_honour(1), _honour(1)],
        [_honour(2), _honour(1)],
        [
          {..._honour(1), 'kind': 'OTHER'},
        ],
        [
          {..._honour(1), 'state': 'WITHDRAWN'},
        ],
        [
          {..._honour(1), 'releasedOn': '2028-03-01T00:00:00Z'},
        ],
        [
          {..._honour(1), 'recordedOn': '2027-02-29'},
        ],
        [
          {..._honour(1), 'title': '   '},
        ],
        [
          {..._honour(1), 'title': 'a\u202eb'},
        ],
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _root ? (200, invalid) : _standard(r),
        );
        await expectLater(
          directory.memberRecognition(school, access),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      dio.httpClientAdapter = DirectoryAdapter(
        (r) => r.path == _detail(1)
            ? (200, {..._honour(1), 'title': 'Different positive honour'})
            : _standard(r),
      );
      await expectLater(
        directory.memberRecognitionDetail(school, access, selected),
        failure(DirectoryFailureKind.forbidden),
      );
    },
  );

  testWidgets(
    'default-off restricts entry without exposing chooser or records',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _cap
            ? (200, {'canReadSelf': false, 'canReadLinkedChildren': false})
            : _standard(r),
      );
      await open(tester, adapter);
      expect(
        find.text('Recognition is not available to this account.'),
        findsOneWidget,
      );
      expect(find.text('My recognition'), findsNothing);
      expect(find.text('Linked child’s recognition'), findsNothing);
      expect(adapter.requests.map((r) => r.path), [membershipPath, _cap]);
    },
  );

  testWidgets(
    'guardian explicitly selects child and honour; no names or raw ids on records',
    (tester) async {
      final adapter = DirectoryAdapter(_standard);
      await open(tester, adapter);
      await tapList(tester, 'Linked child’s recognition');
      expect(find.text('Choose a linked child'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _linked(1)), isEmpty);
      await tapList(tester, 'Linked child 1');
      expect(find.text('Linked child 1'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path == _detail(1, child: 1)),
        isEmpty,
      );
      await tapList(tester, 'Creative science project 1');
      expect(find.text('Recognition details'), findsOneWidget);
      expect(find.text('Category: Academic'), findsOneWidget);
      expect(
        find.textContaining('February 29, 2028 (school date)'),
        findsOneWidget,
      );
      expect(find.text(_id(1)), findsNothing);
      expect(find.text('Linked child 1'), findsNothing);
      expect(find.text('Synthetic student'), findsNothing);
      expect(find.text('Share'), findsNothing);
      expect(adapter.requests.where((r) => r.path.contains('/pdf')), isEmpty);
    },
  );

  testWidgets('withdrawal clears the previous honour and school dates', (
    tester,
  ) async {
    var withdrawn = false;
    final adapter = DirectoryAdapter(
      (r) => r.path == _detail(1) && withdrawn ? (404, null) : _standard(r),
    );
    await open(tester, adapter);
    await tapList(tester, 'My recognition');
    await tapList(tester, 'Creative science project 1');
    expect(find.text('Creative science project 1'), findsOneWidget);
    withdrawn = true;
    await tapList(tester, 'Refresh recognition details');
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.text('Creative science project 1'), findsNothing);
    expect(find.text('Recognition details'), findsNothing);
  });

  testWidgets(
    'app lock cancels exact linked detail and clears pending selection',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _detail(1, child: 1) ? pending.future : _standard(r),
      );
      await open(tester, adapter);
      await tapList(tester, 'Linked child’s recognition');
      await tapList(tester, 'Linked child 1');
      await tapList(tester, 'Creative science project 1', settle: false);
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final old = adapter.requests.last;
      expect(old.path, _detail(1, child: 1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _honour(1)));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Creative science project 1'), findsNothing);
      expect(find.text('Linked child 1'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path == _detail(1, child: 1)),
        hasLength(1),
      );
    },
  );
  testWidgets(
    'back from pending linked detail cancels and cannot disclose it for another child',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final second = {
        ..._honour(2),
        'title': 'Synthetic second child honour',
      };
      final adapter = DirectoryAdapter((r) {
        if (r.path == _detail(1, child: 1)) return pending.future;
        if (r.path == _linked(2)) return (200, [second]);
        if (r.path == _detail(2, child: 2)) return (200, second);
        return _standard(r);
      });
      await open(tester, adapter);
      await tapList(tester, 'Linked child’s recognition');
      await tapList(tester, 'Linked child 1');
      await tapList(tester, 'Creative science project 1', settle: false);
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final old = adapter.requests.last;
      expect(old.path, _detail(1, child: 1));
      expect(old.cancelToken?.isCancelled, isFalse);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a linked child'), findsOneWidget);
      expect(find.text('Creative science project 1'), findsNothing);
      await tapList(tester, 'Linked child 2');
      expect(find.text('Synthetic second child honour'), findsOneWidget);
      expect(find.text('Creative science project 1'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _detail(2, child: 2)), isEmpty);
      await tapList(tester, 'Synthetic second child honour');
      expect(find.text('Recognition details'), findsOneWidget);
      expect(find.text('Synthetic second child honour'), findsOneWidget);

      pending.complete((200, _honour(1)));
      await tester.pumpAndSettle();
      expect(find.text('Recognition details'), findsOneWidget);
      expect(find.text('Synthetic second child honour'), findsOneWidget);
      expect(find.text('Creative science project 1'), findsNothing);
      expect(find.text('Linked child 1'), findsNothing);
      expect(find.text('Linked child 2'), findsNothing);
      expect(find.text(_id(1)), findsNothing);
      expect(find.text(_id(2)), findsNothing);
      expect(adapter.requests.where((r) => r.path == _detail(1, child: 1)), hasLength(1));
      expect(adapter.requests.where((r) => r.path == _detail(2, child: 2)), hasLength(1));
      expect(adapter.requests.where((r) => r.path == _root || r.path == _student), isEmpty);
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
  test(
    'malformed role capabilities and opposite lanes never issue content reads',
    () async {
      final selfOnly = DirectoryAdapter(
        (r) => r.path == _cap
            ? (200, {'canReadSelf': true, 'canReadLinkedChildren': false})
            : _standard(r),
      );
      dio.httpClientAdapter = selfOnly;
      await signIn();
      final access = await directory.recognitionAccess(school);
      await expectLater(
        directory.recognitionChildren(school, access),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(selfOnly.requests.map((r) => r.path), [_cap]);
      final malformed = DirectoryAdapter(
        (r) => r.path == _cap
            ? (
                200,
                {
                  'canReadSelf': true,
                  'canReadLinkedChildren': true,
                  'studentId': _id(1),
                },
              )
            : _standard(r),
      );
      dio.httpClientAdapter = malformed;
      await expectLater(
        directory.recognitionAccess(school),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(malformed.requests.map((r) => r.path), [_cap]);
    },
  );

  testWidgets(
    'guardian-only and revoked role never fall back to own recognition',
    (tester) async {
      var enabled = true;
      final adapter = DirectoryAdapter(
        (r) => r.path == _cap
            ? (200, {'canReadSelf': false, 'canReadLinkedChildren': enabled})
            : _standard(r),
      );
      await open(tester, adapter);
      expect(find.text('My recognition'), findsNothing);
      await tapList(tester, 'Linked child’s recognition');
      enabled = false;
      final before = adapter.requests.length;
      await tapList(tester, 'Linked child 1');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Linked child 1'), findsNothing);
      expect(adapter.requests.skip(before).map((r) => r.path), [_cap]);
      expect(
        adapter.requests.where((r) => r.path == _student || r.path == _root),
        isEmpty,
      );
    },
  );
}
