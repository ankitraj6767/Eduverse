import 'dart:async';
import 'dart:ui' show Size;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'my_children_test.dart'
    show activeMember, otherMember, child, childrenPath, otherChildrenPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _memberships = '/api/v1/me/schools';
const _homework = '/api/v1/schools/$schoolId/my-homework';
const _instructions =
    'Explain the result in your notebook.\n<i>Hint</i>: read the chart.\n'
    'https://example.test/plain-text';

Map<String, Object?> _assignment(int index) => {
  'id': 'edffcf2a-8d09-4e93-ba61-${index.toString().padLeft(12, '0')}',
  'classLabel': 'Primary science class',
  'section': 'C',
  'subjectLabel': 'Natural sciences',
  'title': 'Plant growth exercise $index',
  'instructions': _instructions,
  'dueOn': '2028-02-29',
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(activeMember);
  final other = SchoolMembership.fromJson(otherMember);

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
          if (response.requestOptions.path == _homework &&
              response.requestOptions.queryParameters['limit'] == 1 &&
              response.headers.value('cache-control') == null) {
            response.headers.set('Cache-Control', 'no-store');
          }
          handler.next(response);
        },
      ),
    );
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

  Future<void> openChildren(
    WidgetTester tester,
    DirectoryAdapter adapter,
  ) async {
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
    final entry = find.text('My children').hitTestable();
    await tester.scrollUntilVisible(entry, 130);
    await tester.tap(entry);
    await tester.pumpAndSettle();
  }

  Future<void> openHomework(WidgetTester tester) async {
    final entry = find.text('View family homework').hitTestable();
    await tester.scrollUntilVisible(entry, 130);
    await tester.tap(entry);
    await tester.pumpAndSettle();
  }

  test(
    'fetches exact protected family GET with UUID pagination only',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          childrenPath => (200, [child(1)]),
          _homework =>
            r.queryParameters['after'] == null
                ? (200, List.generate(50, (i) => _assignment(i + 1)))
                : (200, [_assignment(51)]),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = (await directory.myChildren(school)).familyAccess!;
      final first = await directory.myHomework(school, access);
      final more = await directory.myHomework(
        school,
        access,
        after: first.next,
      );
      expect(first.assignments, hasLength(50));
      expect(first.assignments.first.dueOn, DateTime.utc(2028, 2, 29));
      expect(more.assignments.single.title, 'Plant growth exercise 51');
      expect(more.assignments.single.instructions, _instructions);
      expect(more.next, isNull);
      expect(adapter.requests.map((r) => r.path), [
        childrenPath,
        _homework,
        _homework,
      ]);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': _assignment(50)['id'],
      });
      for (final request in adapter.requests) {
        expect(request.method, 'GET');
        expect(request.headers['Authorization'], 'Bearer access-initial');
        expect(request.headers['Cache-Control'], 'no-store');
        expect(request.followRedirects, isFalse);
        expect(request.data, isNull);
        expect(request.path, isNot(contains(child(1)['studentId']!)));
      }
    },
  );

  test(
    'requires current linked family context and scoped cursor before lookup',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          childrenPath || otherChildrenPath => (200, [child(1)]),
          _homework => (200, List.generate(50, (i) => _assignment(i + 1))),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final family = (await directory.myChildren(school)).familyAccess!;
      final otherFamily = (await directory.myChildren(other)).familyAccess!;
      final first = await directory.myHomework(school, family);
      final forbidden = failure(DirectoryFailureKind.forbidden);
      await expectLater(directory.myHomework(other, family), forbidden);
      await expectLater(
        directory.myHomework(other, otherFamily, after: first.next),
        forbidden,
      );
      await expectLater(
        SchoolDirectory(dio, session).myHomework(school, family),
        forbidden,
      );
      session.suspendProtectedReads();
      await expectLater(directory.myHomework(school, family), forbidden);
      expect(adapter.requests, hasLength(3));
    },
  );

  test('fails closed for unpublished, malformed or backwards rows', () async {
    final first = _assignment(1);
    dio.httpClientAdapter = DirectoryAdapter((_) => (200, [child(1)]));
    await signIn();
    final family = (await directory.myChildren(school)).familyAccess!;
    final invalid = failure(DirectoryFailureKind.invalidResponse);
    for (final rows in [
      [first, first],
      [_assignment(2), first],
      [
        {...first, 'published': false},
      ],
      [
        {...first, 'dueOn': '2027-02-29'},
      ],
      [
        {...first, 'instructions': 'x' * 4001},
      ],
      [
        {...first, 'subjectLabel': null},
      ],
    ]) {
      dio.httpClientAdapter = DirectoryAdapter((_) => (200, rows));
      await expectLater(directory.myHomework(school, family), invalid);
    }
  });

  test(
    'rejects incomplete assignment and empty relationship responses',
    () async {
      var homeworkStatus = 200;
      var childrenStatus = 200;
      String? rangedPath;
      var rows = <Object?>[_assignment(1)];
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          childrenPath => (childrenStatus, [child(1)]),
          _homework => (homeworkStatus, rows),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      dio.interceptors.add(
        InterceptorsWrapper(
          onResponse: (response, handler) {
            if (response.requestOptions.path == rangedPath) {
              response.headers.set('Content-Range', 'bytes 0-3/200');
            }
            handler.next(response);
          },
        ),
      );
      await signIn();
      final access = (await directory.myChildren(school)).familyAccess!;
      final incomplete = failure(DirectoryFailureKind.invalidResponse);
      for (final responseRows in [
        <Object?>[_assignment(1)],
        <Object?>[],
      ]) {
        rows = responseRows;
        for (final (code, withRange) in [(206, false), (200, true)]) {
          homeworkStatus = code;
          rangedPath = withRange ? _homework : null;
          adapter.requests.clear();
          await expectLater(directory.myHomework(school, access), incomplete);
          expect(adapter.requests.map((r) => r.path), [_homework]);
        }
      }

      homeworkStatus = 200;
      for (final (code, withRange) in [(206, false), (200, true)]) {
        childrenStatus = code;
        rangedPath = withRange ? childrenPath : null;
        adapter.requests.clear();
        await expectLater(directory.myHomework(school, access), incomplete);
        expect(adapter.requests.map((r) => r.path), [_homework, childrenPath]);
      }
      childrenStatus = 200;
      rangedPath = null;
      expect((await directory.myHomework(school, access)).assignments, isEmpty);
      rows = [_assignment(1)];
      expect(
        (await directory.myHomework(school, access)).assignments.single.title,
        'Plant growth exercise 1',
      );
    },
  );

  testWidgets('does not render assignments before a whole response', (
    tester,
  ) async {
    var status = 206;
    final assignment = _assignment(1);
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        _memberships => (200, [activeMember]),
        childrenPath => (200, [child(1)]),
        _homework => (status, [assignment]),
        _ => (404, null),
      },
    );
    await openChildren(tester, adapter);
    await openHomework(tester);
    expect(find.text('Family homework could not be loaded'), findsOneWidget);
    expect(find.text('Plant growth exercise 1'), findsNothing);
    expect(
      find.text('No published homework is shared with this account.'),
      findsNothing,
    );

    status = 200;
    final before = adapter.requests.length;
    await tester.tap(find.text('Try again').hitTestable());
    await tester.pumpAndSettle();
    expect(adapter.requests.skip(before).map((r) => r.path), [_homework]);
    expect(find.text('Plant growth exercise 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unlinked account has no entry and sends no homework requests', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        _memberships => (200, [activeMember]),
        childrenPath => (200, []),
        _ => (404, null),
      },
    );
    await openChildren(tester, adapter);
    expect(find.text('View family homework'), findsNothing);
    expect(adapter.requests.map((r) => r.path), [_memberships, childrenPath]);
  });

  testWidgets(
    'opening a removed assignment never displays old or next-row instructions',
    (tester) async {
      const otherInstructions = 'Synthetic instructions on another row';
      const nextInstructions = 'Newly verified exact instructions';
      final pending = Completer<(int, Object?)>();
      var laterOpen = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _homework && r.queryParameters['limit'] == 1) {
          if (!laterOpen) return pending.future;
          return (200, [{..._assignment(1), 'instructions': nextInstructions}]);
        }
        return switch (r.path) {
          _memberships => (200, [activeMember]),
          childrenPath => (200, [child(1), child(2)]),
          _homework => (200, [_assignment(1)]),
          _ => (403, null),
        };
      });
      await openChildren(tester, adapter);
      await openHomework(tester);
      final title = find.text('Plant growth exercise 1').hitTestable();
      expect(find.text(_instructions), findsNothing);
      final before = adapter.requests.length;
      await tester.tap(title);
      for (var i = 0; i < 15 && adapter.requests.length == before; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(adapter.requests, hasLength(before + 1));
      expect(find.text(_instructions), findsNothing);
      pending.complete((
        200,
        [{..._assignment(2), 'instructions': otherInstructions}],
      ));
      await tester.pumpAndSettle();
      expect(
        find.text('Instructions could not be verified for this assignment.'),
        findsOneWidget,
      );
      expect(find.text(_instructions), findsNothing);
      expect(find.text(otherInstructions), findsNothing);

      await tester.tap(title);
      await tester.pumpAndSettle();
      expect(adapter.requests, hasLength(before + 1));
      laterOpen = true;
      await tester.tap(title);
      await tester.pumpAndSettle();
      expect(find.text(nextInstructions), findsOneWidget);
      expect(find.text(_instructions), findsNothing);
      expect(find.text(otherInstructions), findsNothing);
      expect(adapter.requests, hasLength(before + 2));
      for (final request in adapter.requests.skip(before)) {
        expect(request.method, 'GET');
        expect(request.path, _homework);
        expect(request.data, isNull);
        expect(request.queryParameters, {
          'limit': 1,
          'after': _assignment(0)['id'],
        });
      }
    },
  );

  testWidgets(
    'expanded plain text, due dates and access revocation at large text',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 650);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      var revoked = false;
      final first = {
        ..._assignment(1),
        'teacherSubject': 'never-shown',
        'studentId': child(1)['studentId'],
      };
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _memberships => (200, [activeMember]),
          childrenPath => (200, [child(1)]),
          _homework when !revoked => (200, [first]),
          _ => (403, null),
        },
      );
      await openChildren(tester, adapter);
      await openHomework(tester);
      final record = find.text('Plant growth exercise 1').hitTestable();
      await tester.scrollUntilVisible(record, 130);
      expect(find.textContaining('February 29, 2028'), findsOneWidget);
      expect(find.textContaining('Natural sciences'), findsOneWidget);
      expect(find.text(_instructions), findsNothing);
      await tester.tap(record);
      await tester.pumpAndSettle();
      final text = find.text(_instructions).hitTestable();
      await tester.scrollUntilVisible(text, 110);
      expect(find.text('Instructions'), findsOneWidget);
      expect(find.textContaining('never-shown'), findsNothing);
      expect(find.text(child(1)['studentId']!), findsNothing);
      expect(find.text(first['id']! as String), findsNothing);
      expect(find.text('Submit'), findsNothing);
      await tester.tap(text);
      await tester.pumpAndSettle();
      expect(adapter.requests.map((r) => r.path), [
        _memberships,
        childrenPath,
        _homework,
        _homework,
      ]);
      expect(adapter.requests.last.queryParameters, {
        'limit': 1,
        'after': _assignment(0)['id'],
      });
      revoked = true;
      final refresh = find.text('Refresh homework').hitTestable();
      await tester.scrollUntilVisible(refresh, -130);
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text(_instructions), findsNothing);
      expect(find.text('Plant growth exercise 1'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'empty family homework distinguishes no assignments from unavailable or revoked links',
    (tester) async {
      const empty = 'No published homework is shared with this account.';
      var linked = true;
      var proofStatus = 200;
      final wire = DirectoryAdapter(
        (r) => switch (r.path) {
          _memberships => (200, [activeMember]),
          childrenPath when proofStatus != 200 => (proofStatus, null),
          childrenPath => (200, linked ? [child(1)] : []),
          _homework => (200, []),
          _ => (403, null),
        },
      );
      await openChildren(tester, wire);
      var before = wire.requests.length;
      await openHomework(tester);
      expect(wire.requests.skip(before).map((r) => r.path), [
        _homework,
        childrenPath,
      ]);
      expect(find.text(empty), findsOneWidget);

      proofStatus = 503;
      before = wire.requests.length;
      await tester.tap(find.text('Refresh homework').hitTestable());
      await tester.pumpAndSettle();
      expect(wire.requests.skip(before).map((r) => r.path), [
        _homework,
        childrenPath,
      ]);
      expect(find.text('Family homework could not be loaded'), findsOneWidget);
      expect(find.text(empty), findsNothing);

      linked = false;
      proofStatus = 200;
      before = wire.requests.length;
      await tester.tap(find.text('Try again').hitTestable());
      await tester.pumpAndSettle();
      expect(wire.requests.skip(before).map((r) => r.path), [
        _homework,
        childrenPath,
      ]);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text(empty), findsNothing);
      expect(find.text('Linked child 1'), findsNothing);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(
        find.text('No children are linked to your account at this school.'),
        findsOneWidget,
      );
      expect(find.text('View family homework'), findsNothing);
      expect(
        wire.requests.every(
          (r) =>
              r.method == 'GET' &&
              r.data == null &&
              r.headers['Cache-Control'] == 'no-store',
        ),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('leaving cancels old list and next open can show empty', (
    tester,
  ) async {
    final pending = Completer<(int, Object?)>();
    var pendingOnce = true;
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        _memberships => (200, [activeMember]),
        childrenPath => (200, [child(1)]),
        _homework => pendingOnce ? pending.future : (200, []),
        _ => (404, null),
      },
    );
    await openChildren(tester, adapter);
    final entry = find.text('View family homework').hitTestable();
    await tester.scrollUntilVisible(entry, 130);
    await tester.tap(entry);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    final old = adapter.requests.last;
    expect(old.path, _homework);
    pendingOnce = false;
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(old.cancelToken?.isCancelled, isTrue);
    await openHomework(tester);
    pending.complete((200, [_assignment(1)]));
    await tester.pumpAndSettle();
    expect(
      find.text('No published homework is shared with this account.'),
      findsOneWidget,
    );
    expect(find.text('Plant growth exercise 1'), findsNothing);
  });
}
