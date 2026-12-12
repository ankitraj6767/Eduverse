import 'dart:async';
import 'dart:ui' show Size;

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

const _root = '/api/v1/schools/$schoolId/my-announcements';
const _cap = '$_root/capabilities';
const _student = '/api/v1/schools/$schoolId/my-student';
const _body = 'Read this notice.\n<b>Plain text</b> https://example.invalid/';
String _linked(int n) => '$_root/children/${child(n)['studentId']}';

Map<String, Object?> _notice(int n, {bool classOnly = false}) => {
  'cursor': '4880eab4-4885-4970-b889-${n.toString().padLeft(12, '0')}',
  'title': 'Synthetic notice $n',
  'body': _body,
  'audience': classOnly ? 'CLASS' : 'SCHOOL',
  'publishedAt': '2028-02-29T12:34:56+05:30',
};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [activeMember]),
  _cap => (200, {'enabled': true}),
  _student => (200, {'displayName': 'Verified student'}),
  _root => (200, [_notice(1)]),
  childrenPath => (200, [child(1), child(2)]),
  _ when r.path == _linked(1) => (200, [_notice(4, classOnly: true)]),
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
    await tapList(tester, 'School notices');
  }

  test(
    'school-wide pages use active member capability, not a student or guardian requirement',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _root
            ? (
                200,
                r.queryParameters['after'] == null
                    ? List.generate(50, (i) => _notice(i + 1))
                    : [_notice(51)],
              )
            : _standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.announcementsAccess(school);
      final first = await directory.memberAnnouncements(school, access);
      final last = await directory.memberAnnouncements(
        school,
        access,
        after: first.next,
      );
      expect(
        last.notices.single.publishedAt.toUtc(),
        DateTime.utc(2028, 2, 29, 7, 4, 56),
      );
      expect(last.notices.single.audience, NoticeAudience.school);
      expect(last.next, isNull);
      expect(adapter.requests.map((r) => r.path), [
        _cap,
        _cap,
        _root,
        _cap,
        _root,
      ]);
      expect(
        adapter.requests.every((r) => r.method == 'GET' && !r.followRedirects),
        isTrue,
      );
      expect(adapter.requests.last.headers['Cache-Control'], 'no-store');
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': _notice(50)['cursor'],
      });
    },
  );

  test(
    'own class notices require the current account link before delivery',
    () async {
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _root => (200, [_notice(1), _notice(2, classOnly: true)]),
          _student when revoked => (404, null),
          _ => _standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.announcementsAccess(school);
      final result = await directory.memberAnnouncements(school, access);
      expect(result.notices.map((row) => row.audience), [
        NoticeAudience.school,
        NoticeAudience.schoolClass,
      ]);
      revoked = true;
      await expectLater(
        directory.memberAnnouncements(school, access),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests.map((r) => r.path), [
        _cap,
        _cap,
        _root,
        _student,
        _cap,
        _root,
        _student,
      ]);
    },
  );

  test(
    'guardian child from exact second page is reverified per page; lost link skips notice request',
    () async {
      var revoked = false;
      final path = _linked(51);
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          childrenPath when r.queryParameters['after'] == null => (
            200,
            fullPage(),
          ),
          childrenPath => (200, revoked ? [child(52)] : [child(51)]),
          _ when r.path == path => (
            200,
            List.generate(50, (i) => _notice(i + 1, classOnly: true)),
          ),
          _ => _standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.announcementsAccess(school);
      final first = await directory.announcementChildren(school, access);
      final next = await directory.announcementChildren(
        school,
        access,
        after: first.next,
      );
      final chosen = next.children.single;
      final result = await directory.memberAnnouncements(
        school,
        access,
        child: chosen,
      );
      expect(result.verifiedChildName, 'Linked child 51');
      revoked = true;
      await expectLater(
        directory.memberAnnouncements(
          school,
          access,
          child: chosen,
          after: result.next,
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests.where((r) => r.path == path), hasLength(1));
      expect(
        adapter.requests.last.queryParameters['after'],
        child(50)['studentId'],
      );
      expect(
        adapter.requests.where((r) => r.path == _student || r.path == _root),
        isEmpty,
      );
    },
  );

  test(
    'changed child, school, directory, privacy epoch or module fail closed',
    () async {
      var disabled = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _cap when disabled => (200, {'enabled': false}),
          _ when r.path == _linked(1) => (
            200,
            List.generate(50, (i) => _notice(i + 1)),
          ),
          _ => _standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.announcementsAccess(school);
      final children = (await directory.announcementChildren(
        school,
        access,
      )).children;
      final page = await directory.memberAnnouncements(
        school,
        access,
        child: children.first,
      );
      final count = adapter.requests.length;
      final deny = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.memberAnnouncements(school, access, after: page.next),
        deny,
      );
      await expectLater(
        directory.memberAnnouncements(
          school,
          access,
          child: children.last,
          after: page.next,
        ),
        deny,
      );
      await expectLater(
        directory.memberAnnouncements(
          SchoolMembership.fromJson(otherMember),
          access,
          child: children.first,
        ),
        deny,
      );
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).memberAnnouncements(school, access, child: children.first),
        deny,
      );
      expect(adapter.requests.length, count);
      disabled = true;
      await expectLater(
        directory.memberAnnouncements(school, access, child: children.first),
        deny,
      );
      expect(adapter.requests.last.path, _cap);
      session.suspendProtectedReads();
      await expectLater(
        directory.memberAnnouncements(school, access, child: children.first),
        deny,
      );
      expect(adapter.requests.length, count + 1);
    },
  );

  test(
    'malformed chronology, nonpublished rows and invalid audience/IDs fail closed',
    () async {
      dio.httpClientAdapter = DirectoryAdapter(_standard);
      await signIn();
      final access = await directory.announcementsAccess(school);
      for (final result in [
        [_notice(1), _notice(1)],
        [_notice(2), _notice(1)],
        [
          {..._notice(1), 'publishedAt': '2027-02-29T12:34:56Z'},
        ],
        [
          {..._notice(1), 'publishedAt': '2028-02-29'},
        ],
        [
          {..._notice(1), 'cursor': 'not-a-uuid'},
        ],
        [
          {..._notice(1), 'body': 'Broken\u0000'},
        ],
        [
          {..._notice(1), 'audience': 'STAFF'},
        ],
        [
          {..._notice(1), 'state': 'WITHDRAWN'},
        ],
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _root ? (200, result) : _standard(r),
        );
        await expectLater(
          directory.memberAnnouncements(school, access),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
    },
  );

  testWidgets('default-off module shows no chooser or private data', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) => r.path == _cap ? (200, {'enabled': false}) : _standard(r),
    );
    await open(tester, adapter);
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.text('Notices for my account'), findsNothing);
    expect(find.text('Notices for a linked child'), findsNothing);
    expect(adapter.requests.map((r) => r.path), [membershipPath, _cap]);
  });

  testWidgets(
    'guardian explicitly chooses a child; notice body is plain text under narrow enlarged layout',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 680);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final adapter = DirectoryAdapter(
        (r) => r.path == _linked(1)
            ? (
                200,
                [
                  {
                    ..._notice(4, classOnly: true),
                    'studentId': child(1)['studentId'],
                    'staffNote': 'Secret staff notice',
                  },
                ],
              )
            : _standard(r),
      );
      await open(tester, adapter);
      await tapList(tester, 'Notices for a linked child');
      expect(find.text('Choose a linked child'), findsOneWidget);
      expect(
        adapter.requests.where((r) => r.path.startsWith('$_root/children')),
        isEmpty,
      );
      await tapList(tester, 'Linked child 1');
      expect(find.textContaining('Current class'), findsOneWidget);
      expect(find.text(_body), findsNothing);
      await tapList(tester, 'Synthetic notice 4');
      await tester.scrollUntilVisible(find.text(_body).hitTestable(), 100);
      expect(find.text(_body), findsOneWidget);
      expect(find.text(child(1)['studentId']!), findsNothing);
      expect(find.text('Secret staff notice'), findsNothing);
      expect(find.text('Publish'), findsNothing);
      expect(
        adapter.requests
            .where((r) => r.path.startsWith('$_root/children'))
            .map((r) => r.path),
        [_linked(1)],
      );
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'withdrawal replaces previously visible contents; capability loss hides empty result too',
    (tester) async {
      var mode = 0;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _root when mode == 1 => (200, []),
          _cap when mode == 2 => (403, null),
          _ => _standard(r),
        },
      );
      await open(tester, adapter);
      await tapList(tester, 'Notices for my account');
      await tapList(tester, 'Synthetic notice 1');
      expect(find.text(_body), findsOneWidget);
      expect(find.text('Check notice for my account'), findsNothing);
      mode = 1;
      await tapList(tester, 'Refresh notices');
      expect(
        find.text('No published notices are available for this account.'),
        findsOneWidget,
      );
      expect(find.text(_body), findsNothing);
      mode = 2;
      await tapList(tester, 'Refresh notices');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(
        find.text('No published notices are available for this account.'),
        findsNothing,
      );
    },
  );

  testWidgets(
    'app lock cancels outstanding exact child notices without later display or retry',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _linked(1) ? pending.future : _standard(r),
      );
      await open(tester, adapter);
      await tapList(tester, 'Notices for a linked child');
      await tapList(tester, 'Linked child 1', settle: false);
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final late = adapter.requests.last;
      expect(late.path, _linked(1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(late.cancelToken?.isCancelled, isTrue);
      pending.complete((200, [_notice(4, classOnly: true)]));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Synthetic notice 4'), findsNothing);
      expect(find.text('Linked child 1'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _linked(1)), hasLength(1));
    },
  );

  test('a current linked class notice rechecks one exact row, never a sibling', () async {
    final original = _notice(4, classOnly: true);
    var result = <Map<String, Object?>>[original];
    var linked = true;
    var status = 200;
    final adapter = DirectoryAdapter((r) {
      if (r.path == childrenPath && !linked) return (200, [child(2)]);
      if (r.path == _linked(1) && r.queryParameters['limit'] == 1) {
        return (status, result);
      }
      return _standard(r);
    });
    dio.httpClientAdapter = adapter;
    await signIn();
    final access = await directory.announcementsAccess(school);
    final children = await directory.announcementChildren(school, access);
    final selected = children.children.first;
    final page = await directory.memberAnnouncements(
      school,
      access,
      child: selected,
    );
    final notice = page.notices.single;

    Future<MemberAnnouncement?> recheck() =>
        directory.recheckLinkedClassNotice(school, access, selected, notice);
    final offset = adapter.requests.length;
    expect((await recheck())?.title, 'Synthetic notice 4');
    final reads = adapter.requests.skip(offset).toList();
    expect(reads.map((r) => r.path), [
      _cap,
      childrenPath,
      _linked(1),
      _cap,
      childrenPath,
    ]);
    expect(reads[2].queryParameters, {
      'limit': 1,
      'after': _notice(3)['cursor'],
    });
    expect(reads.every((r) => r.method == 'GET' && !r.followRedirects), isTrue);

    final beforeSibling = adapter.requests.length;
    await expectLater(
      directory.recheckLinkedClassNotice(
        school,
        access,
        children.children.last,
        notice,
      ),
      failure(DirectoryFailureKind.forbidden),
    );
    expect(adapter.requests.length, beforeSibling);
    status = 206;
    await expectLater(recheck(), failure(DirectoryFailureKind.invalidResponse));
    status = 200;
    result = [_notice(5, classOnly: true)];
    expect(await recheck(), isNull);
    result = [{...original, 'audience': 'SCHOOL'}];
    await expectLater(recheck(), failure(DirectoryFailureKind.invalidResponse));
    linked = false;
    final beforeRevoked = adapter.requests.length;
    await expectLater(recheck(), failure(DirectoryFailureKind.forbidden));
    expect(adapter.requests.skip(beforeRevoked).map((r) => r.path), [
      _cap,
      childrenPath,
    ]);
  });

  test('an own class notice rechecks only its exact current own row', () async {
    final original = _notice(4, classOnly: true);
    var result = <Map<String, Object?>>[original];
    var status = 200;
    var revokeAfterRead = false;
    var pointRead = false;
    final adapter = DirectoryAdapter((r) {
      if (r.path == _root && r.queryParameters['limit'] == 1) {
        pointRead = true;
        return (status, result);
      }
      if (r.path == _root) return (200, [original, _notice(5)]);
      if (r.path == _student && revokeAfterRead && pointRead) {
        return (404, null);
      }
      return _standard(r);
    });
    dio.httpClientAdapter = adapter;
    await signIn();
    final access = await directory.announcementsAccess(school);
    final page = await directory.memberAnnouncements(school, access);
    final selected = page.notices.first;

    Future<MemberAnnouncement?> recheck() =>
        directory.recheckOwnClassNotice(school, access, selected);
    final offset = adapter.requests.length;
    expect((await recheck())?.title, 'Synthetic notice 4');
    final reads = adapter.requests.skip(offset).toList();
    expect(reads.map((r) => r.path), [_cap, _student, _root, _cap, _student]);
    expect(reads[2].queryParameters, {
      'limit': 1,
      'after': _notice(3)['cursor'],
    });
    expect(
      reads.every(
        (r) =>
            r.method == 'GET' &&
            !r.followRedirects &&
            r.headers['Cache-Control'] == 'no-store',
      ),
      isTrue,
    );

    final beforeSchoolWide = adapter.requests.length;
    await expectLater(
      directory.recheckOwnClassNotice(school, access, page.notices.last),
      failure(DirectoryFailureKind.forbidden),
    );
    expect(adapter.requests.length, beforeSchoolWide);
    status = 206;
    await expectLater(recheck(), failure(DirectoryFailureKind.invalidResponse));
    status = 200;
    result = [_notice(5)];
    expect(await recheck(), isNull);
    result = [{...original, 'audience': 'SCHOOL'}];
    await expectLater(recheck(), failure(DirectoryFailureKind.invalidResponse));

    result = [original];
    pointRead = false;
    revokeAfterRead = true;
    final offsetRevoked = adapter.requests.length;
    await expectLater(recheck(), failure(DirectoryFailureKind.forbidden));
    expect(adapter.requests.skip(offsetRevoked).map((r) => r.path), [
      _cap,
      _student,
      _root,
      _cap,
      _student,
    ]);
  });

  testWidgets(
    'own notice check hides the selected body while pending and if unverified',
    (tester) async {
      final waiting = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter((r) {
        if (r.path == _root && r.queryParameters['limit'] == 1) {
          return waiting.future;
        }
        if (r.path == _root) return (200, [_notice(4, classOnly: true)]);
        return _standard(r);
      });
      await open(tester, adapter);
      await tapList(tester, 'Notices for my account');
      await tapList(tester, 'Synthetic notice 4');
      expect(find.text(_body), findsOneWidget);
      await tapList(tester, 'Check notice for my account', settle: false);
      await tester.pump();
      expect(find.text(_body), findsNothing);
      waiting.complete((200, [_notice(5)]));
      await tester.pumpAndSettle();
      expect(
        find.text('This notice could not be verified as visible to your account.'),
        findsOneWidget,
      );
      expect(find.text(_body), findsNothing);
      expect(find.text('Synthetic notice 5'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'exact class recheck hides the selected body and does not infer withdrawal',
    (tester) async {
      final waiting = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter((r) {
        if (r.path == _linked(1) && r.queryParameters['limit'] == 1) {
          return waiting.future;
        }
        return _standard(r);
      });
      await open(tester, adapter);
      await tapList(tester, 'Notices for a linked child');
      await tapList(tester, 'Linked child 1');
      await tapList(tester, 'Synthetic notice 4');
      await tapList(tester, 'Check this class notice', settle: false);
      await tester.pump();
      expect(find.text(_body), findsNothing);
      waiting.complete((200, <Object?>[]));
      await tester.pumpAndSettle();
      expect(find.textContaining('could not be verified'), findsOneWidget);
      expect(find.text(_body), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  const unavailableSelected = 'Originally listed older class notice';
  const unavailableBody = 'Synthetic old notice body, not a recovery response';
  const restoredTitle = 'Fresh notice on previously selected child page';
  final firstNotices = List.generate(50, (i) => _notice(i + 1));
  final after = firstNotices.last['cursor'];
  final older = {
    ..._notice(51, classOnly: true),
    'title': unavailableSelected,
    'body': unavailableBody,
  };
  final restoredNotice = {..._notice(52), 'title': restoredTitle};

  Future<void> openLinkedSecondPage(
    WidgetTester tester,
    DirectoryAdapter adapter,
  ) async {
    await open(tester, adapter);
    await tapList(tester, 'Notices for a linked child');
    await tapList(tester, 'Linked child 1');
    final next = find.text('Next page').hitTestable();
    await tester.scrollUntilVisible(
      next,
      450,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(next);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'linked class notice unavailable returns to the same fresh history page',
    (tester) async {
      var checkedExact = false;
      var destinationUnavailable = true;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _linked(1)) {
          if (r.queryParameters['limit'] == 1) {
            checkedExact = true;
            return (200, <Object?>[]);
          }
          if (r.queryParameters['after'] == after) {
            if (!checkedExact) return (200, [older]);
            if (destinationUnavailable) return (503, null);
            return (200, [restoredNotice]);
          }
          return (200, firstNotices);
        }
        return _standard(r);
      });
      await openLinkedSecondPage(tester, adapter);
      await tapList(tester, unavailableSelected);
      expect(find.text(unavailableBody), findsOneWidget);
      await tapList(tester, 'Check this class notice');
      expect(
        find.text(
          'This exact class notice could not be verified as currently visible.',
        ),
        findsOneWidget,
      );
      expect(find.text(unavailableBody), findsNothing);

      final beforeBack = adapter.requests.length;
      await tapList(tester, 'Back to notices');
      expect(find.text('School notices could not be loaded'), findsOneWidget);
      expect(find.text(unavailableSelected), findsNothing);
      expect(find.text(unavailableBody), findsNothing);
      expect(find.text(restoredTitle), findsNothing);
      final firstReturn = adapter.requests.skip(beforeBack).toList();
      expect(firstReturn.map((r) => r.path), [_cap, childrenPath, _linked(1)]);
      expect(firstReturn.last.queryParameters, {'limit': 50, 'after': after});

      final beforeRetry = adapter.requests.length;
      destinationUnavailable = false;
      await tester.pumpAndSettle();
      expect(adapter.requests, hasLength(beforeRetry));
      await tapList(tester, 'Try again');
      expect(find.text(restoredTitle), findsOneWidget);
      expect(find.text('Synthetic notice 1'), findsNothing);
      expect(find.text(unavailableSelected), findsNothing);
      expect(find.text(unavailableBody), findsNothing);
      final retry = adapter.requests.skip(beforeRetry).toList();
      expect(retry.map((r) => r.path), [_cap, childrenPath, _linked(1)]);
      expect(retry.last.queryParameters, {'limit': 50, 'after': after});
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(
        adapter.requests.any((r) => r.path == _root || r.path == _linked(2)),
        isFalse,
      );
    },
  );

  testWidgets(
    'header Back from a verified old class notice refreshes only its linked source page',
    (tester) async {
      final adapter = DirectoryAdapter((r) {
        if (r.path != _linked(1)) return _standard(r);
        if (r.queryParameters['limit'] == 1) return (200, [older]);
        return r.queryParameters['after'] == after
            ? (200, [older])
            : (200, firstNotices);
      });
      await openLinkedSecondPage(tester, adapter);
      await tapList(tester, unavailableSelected);
      final beforeProof = adapter.requests.length;
      await tapList(tester, 'Check this class notice');
      final proof = adapter.requests.skip(beforeProof).toList();
      expect(proof.map((r) => r.path), [
        _cap,
        childrenPath,
        _linked(1),
        _cap,
        childrenPath,
      ]);
      expect(proof[2].queryParameters['limit'], 1);
      expect(find.text(unavailableBody), findsOneWidget);
      final beforeBack = adapter.requests.length;
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text(unavailableSelected), findsOneWidget);
      expect(find.text(unavailableBody), findsNothing);
      expect(find.text('Choose a linked child'), findsNothing);
      final read = adapter.requests.skip(beforeBack).toList();
      expect(read.map((r) => r.path), [_cap, childrenPath, _linked(1)]);
      expect(read.last.queryParameters, {'limit': 50, 'after': after});
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets('a denied linked notice discards its old page position', (
    tester,
  ) async {
    var enabled = true;
    final adapter = DirectoryAdapter((r) {
      if (r.path == _cap) return (200, {'enabled': enabled});
      if (r.path != _linked(1)) return _standard(r);
      return r.queryParameters['after'] == after
          ? (200, [older])
          : (200, firstNotices);
    });
    await openLinkedSecondPage(tester, adapter);
    await tapList(tester, unavailableSelected);
    enabled = false;
    final beforeDeny = adapter.requests.length;
    await tapList(tester, 'Check this class notice');
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.text(unavailableBody), findsNothing);
    expect(adapter.requests.skip(beforeDeny).map((r) => r.path), [_cap]);
    final beforeBack = adapter.requests.length;
    enabled = true;
    await tester.pumpAndSettle();
    expect(adapter.requests, hasLength(beforeBack));
    // A definitive denial uses the existing header Back only: the browse
    // error view deliberately does not render its ordinary content actions.
    expect(find.text('Back to notices'), findsNothing);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    final read = adapter.requests.skip(beforeBack).toList();
    expect(read.map((r) => r.path), [_cap, childrenPath, _linked(1)]);
    expect(read.last.queryParameters, {'limit': 50});
    expect(find.text(unavailableSelected), findsNothing);
    expect(find.text(unavailableBody), findsNothing);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

  testWidgets(
    'partial linked history cannot issue an origin or notice action',
    (tester) async {
      final adapter = DirectoryAdapter((r) {
        if (r.path != _linked(1)) return _standard(r);
        return r.queryParameters['after'] == after
            ? (206, [older])
            : (200, firstNotices);
      });
      await openLinkedSecondPage(tester, adapter);
      expect(find.text('School notices could not be loaded'), findsOneWidget);
      expect(find.text(unavailableSelected), findsNothing);
      expect(find.text(unavailableBody), findsNothing);
      expect(find.text('Check this class notice'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(
        adapter.requests.any((r) => r.queryParameters['limit'] == 1),
        isFalse,
      );
    },
  );
}
