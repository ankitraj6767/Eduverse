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

const _root = '/api/v1/schools/$schoolId/my-certificates';
const _cap = '$_root/capabilities';
const _student = '/api/v1/schools/$schoolId/my-student';
String _id(int n) => '25faf405-46c1-4d93-835f-${n.toString().padLeft(12, '0')}';
String _linked(int number) => '$_root/children/${child(number)['studentId']}';
String _detail(int n, {int? child}) =>
    '${child == null ? _root : _linked(child)}/${_id(n)}';

Map<String, Object?> _certificate(int n) => {
  'id': _id(n),
  'reference': 'BONA-2028/$n',
  'kind': 'BONAFIDE',
  'schoolLabel': 'Captured school name',
  'studentLabel': 'Verified captured learner',
  'academicYearLabel': '2027–28',
  'classLabel': 'Class Four',
  'section': 'B',
  'capturedOn': '2028-02-29',
  'issuedOn': '2028-03-01',
};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [activeMember]),
  _cap => (200, {'enabled': true, 'pdfAvailable': true}),
  _student => (200, {'displayName': 'Synthetic student'}),
  childrenPath => (200, [child(1), child(2)]),
  _root => (200, [_certificate(1)]),
  _ when r.path == _linked(1) => (200, [_certificate(1)]),
  _ when r.path == _detail(1) || r.path == _detail(1, child: 1) => (
    200,
    _certificate(1),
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
    await tapList(tester, 'School certificates');
  }

  test(
    'exact own published pages and detail reprove module and student; only GET with no-store',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _root
            ? (
                200,
                r.queryParameters['after'] == null
                    ? List.generate(50, (i) => _certificate(i + 1))
                    : [_certificate(51)],
              )
            : _standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.certificateAccess(school);
      final first = await directory.memberCertificates(school, access);
      final next = await directory.memberCertificates(
        school,
        access,
        after: first.next,
      );
      expect(next.certificates.single.reference, 'BONA-2028/51');
      expect(next.next, isNull);
      final exact = await directory.memberCertificateDetail(
        school,
        access,
        first.certificates.first,
      );
      expect(exact.reference, 'BONA-2028/1');
      expect(exact.capturedOn, DateTime.utc(2028, 2, 29));
      expect(exact.issuedOn, DateTime.utc(2028, 3, 1));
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
    'exact second-page linked child is reverified; revoke skips certificate detail',
    () async {
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          childrenPath when r.queryParameters['after'] == null => (
            200,
            fullPage(),
          ),
          childrenPath => (200, revoked ? [child(52)] : [child(51)]),
          _ when r.path == _linked(51) => (200, [_certificate(1)]),
          _ => _standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.certificateAccess(school);
      final first = await directory.certificateChildren(school, access);
      final second = await directory.certificateChildren(
        school,
        access,
        after: first.next,
      );
      final exact = second.children.single;
      final page = await directory.memberCertificates(
        school,
        access,
        child: exact,
      );
      expect(page.verifiedChildName, 'Linked child 51');
      revoked = true;
      await expectLater(
        directory.memberCertificateDetail(
          school,
          access,
          page.certificates.single,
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
            List.generate(50, (i) => _certificate(i + 1)),
          ),
          _ => _standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.certificateAccess(school);
      final children = (await directory.certificateChildren(
        school,
        access,
      )).children;
      final page = await directory.memberCertificates(
        school,
        access,
        child: children.first,
      );
      final selection = page.certificates.first;
      final count = adapter.requests.length;
      final deny = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.memberCertificates(school, access, after: page.next),
        deny,
      );
      await expectLater(
        directory.memberCertificates(
          school,
          access,
          child: children.last,
          after: page.next,
        ),
        deny,
      );
      await expectLater(
        directory.memberCertificateDetail(
          school,
          access,
          selection,
          child: children.last,
        ),
        deny,
      );
      await expectLater(
        directory.memberCertificateDetail(
          SchoolMembership.fromJson(otherMember),
          access,
          selection,
          child: children.first,
        ),
        deny,
      );
      await expectLater(
        SchoolDirectory(dio, session).memberCertificateDetail(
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
        directory.memberCertificateDetail(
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
        directory.memberCertificateDetail(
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
    'wrong kind, withdrawn rows, invalid local dates and mismatched captured detail fail closed',
    () async {
      dio.httpClientAdapter = DirectoryAdapter(_standard);
      await signIn();
      final access = await directory.certificateAccess(school);
      final selected = (await directory.memberCertificates(
        school,
        access,
      )).certificates.single;
      for (final invalid in [
        [_certificate(1), _certificate(1)],
        [_certificate(2), _certificate(1)],
        [
          _certificate(1),
          {..._certificate(2), 'reference': _certificate(1)['reference']},
        ],
        [
          {..._certificate(1), 'kind': 'OTHER'},
        ],
        [
          {..._certificate(1), 'state': 'WITHDRAWN'},
        ],
        [
          {..._certificate(1), 'issuedOn': '2028-03-01T00:00:00Z'},
        ],
        [
          {..._certificate(1), 'capturedOn': '2027-02-29'},
        ],
        [
          {..._certificate(1), 'reference': 'bad ref'},
        ],
        [
          {..._certificate(1), 'classLabel': 'a\u0000b'},
        ],
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _root ? (200, invalid) : _standard(r),
        );
        await expectLater(
          directory.memberCertificates(school, access),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      dio.httpClientAdapter = DirectoryAdapter(
        (r) => r.path == _detail(1)
            ? (200, {..._certificate(1), 'studentLabel': 'Different learner'})
            : _standard(r),
      );
      await expectLater(
        directory.memberCertificateDetail(school, access, selected),
        failure(DirectoryFailureKind.forbidden),
      );
    },
  );

  testWidgets(
    'default-off restricts entry without exposing chooser or records',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _cap
            ? (200, {'enabled': false, 'pdfAvailable': false})
            : _standard(r),
      );
      await open(tester, adapter);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('My certificates'), findsNothing);
      expect(find.text('Linked child’s certificates'), findsNothing);
      expect(adapter.requests.map((r) => r.path), [membershipPath, _cap]);
    },
  );

  testWidgets(
    'guardian deliberately selects child and certificate; only captured metadata is rendered',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _detail(1, child: 1)
            ? (
                200,
                {
                  ..._certificate(1),
                  'studentId': 'Hidden learner ID',
                  'issuerSubject': 'Hidden actor ID',
                  'signature': 'Hidden signature',
                },
              )
            : _standard(r),
      );
      await open(tester, adapter);
      await tapList(tester, 'Linked child’s certificates');
      expect(find.text('Choose a linked child'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _linked(1)), isEmpty);
      await tapList(tester, 'Linked child 1');
      expect(find.text('Verified captured learner'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path == _detail(1, child: 1)),
        isEmpty,
      );
      await tapList(tester, 'Bonafide · BONA-2028/1');
      expect(find.text('Bonafide certificate details'), findsOneWidget);
      expect(find.text('Captured school name'), findsOneWidget);
      expect(find.text('Student: Verified captured learner'), findsOneWidget);
      expect(find.text('Class: Class Four · Section B'), findsOneWidget);
      expect(
        find.textContaining('February 29, 2028 (school date)'),
        findsOneWidget,
      );
      expect(find.text('Hidden learner ID'), findsNothing);
      expect(find.text('Hidden actor ID'), findsNothing);
      expect(find.text('Hidden signature'), findsNothing);
      expect(find.text(_id(1)), findsNothing);
      expect(find.text('Download PDF'), findsNothing);
      expect(adapter.requests.where((r) => r.path.contains('/pdf')), isEmpty);
    },
  );

  for (final ranged in [false, true]) {
    testWidgets(
      'incomplete own certificate page and detail require exact fresh retry '
      '(${ranged ? 'ranged 200' : '206'})',
      (tester) async {
        var incompleteList = true;
        var incompleteDetail = true;
        var lostOwnLink = false;
        final exact = _detail(51);
        final adapter = DirectoryAdapter((request) {
          if (request.path == _student && lostOwnLink) return (404, null);
          if (request.path == _root) {
            final after = request.queryParameters['after'];
            if (after == null) {
              return (200, List.generate(50, (i) => _certificate(i + 1)));
            }
            expect(after, _id(50));
            return incompleteList
                ? (ranged ? 200 : 206, <Object>[])
                : (200, [_certificate(51)]);
          }
          if (request.path == exact) {
            return (
              incompleteDetail && !ranged ? 206 : 200,
              _certificate(51),
            );
          }
          return _standard(request);
        });
        if (ranged) {
          dio.interceptors.add(
            InterceptorsWrapper(
              onResponse: (response, handler) {
                final request = response.requestOptions;
                if ((request.path == _root &&
                        request.queryParameters['after'] != null &&
                        incompleteList) ||
                    (request.path == exact && incompleteDetail)) {
                  response.headers.set('Content-Range', 'items 0-0/2');
                }
                handler.next(response);
              },
            ),
          );
        }
        Iterable<String> pathsSince(int start) =>
            adapter.requests.skip(start).map((r) => r.path);
        void expectLaterQuery() {
          expect(adapter.requests.last.queryParameters, {
            'limit': 50,
            'after': _id(50),
          });
        }

        await open(tester, adapter);
        await tapList(tester, 'My certificates');
        expect(find.text('Bonafide · BONA-2028/1'), findsOneWidget);
        final next = find.text('Next page');
        final scrollable = find.byType(Scrollable);
        expect(scrollable, findsOneWidget);
        await tester.scrollUntilVisible(next, 400, scrollable: scrollable);
        await tester.pumpAndSettle();
        expect(next.hitTestable(), findsOneWidget);
        final beforeLater = adapter.requests.length;
        await tester.tap(next.hitTestable());
        await tester.pumpAndSettle();
        expect(pathsSince(beforeLater), [_cap, _student, _root]);
        expectLaterQuery();
        expect(
          find.text('School certificates could not be loaded'),
          findsOneWidget,
        );
        expect(
          find.text('No more released certificates were found.'),
          findsNothing,
        );
        expect(find.text('Bonafide · BONA-2028/1'), findsNothing);

        incompleteList = false;
        final beforeListRetry = adapter.requests.length;
        await tester.tap(find.text('Try again'));
        await tester.pumpAndSettle();
        expect(pathsSince(beforeListRetry), [_cap, _student, _root]);
        expectLaterQuery();
        expect(find.text('Page 2'), findsOneWidget);
        expect(find.text('Bonafide · BONA-2028/51'), findsOneWidget);

        final beforeDetail = adapter.requests.length;
        await tapList(tester, 'Bonafide · BONA-2028/51');
        expect(pathsSince(beforeDetail), [_cap, _student, exact]);
        expect(
          find.text('Certificate details could not be loaded'),
          findsOneWidget,
        );
        expect(find.text('Bonafide certificate details'), findsNothing);
        expect(find.textContaining('Verified captured learner'), findsNothing);
        expect(find.text('Captured school name'), findsNothing);
        expect(find.text('Reference: BONA-2028/51'), findsNothing);

        incompleteDetail = false;
        final beforeDetailRetry = adapter.requests.length;
        await tester.tap(find.text('Try again'));
        await tester.pumpAndSettle();
        expect(pathsSince(beforeDetailRetry), [_cap, _student, exact]);
        expect(adapter.requests.last.queryParameters, isEmpty);
        expect(find.text('Student: Verified captured learner'), findsOneWidget);
        expect(find.text('Reference: BONA-2028/51'), findsOneWidget);

        lostOwnLink = true;
        final beforeDenied = adapter.requests.length;
        await tapList(tester, 'Refresh certificate details');
        expect(pathsSince(beforeDenied), [_cap, _student]);
        expect(find.text('Access no longer available'), findsOneWidget);
        expect(find.textContaining('Verified captured learner'), findsNothing);
        expect(find.text('Reference: BONA-2028/51'), findsNothing);
        expect(
          adapter.requests.every((r) {
            return r.method == 'GET' &&
                r.data == null &&
                r.headers['Authorization'] == 'Bearer access-initial' &&
                !r.path.startsWith('$_root/children/') &&
                !r.path.endsWith('/pdf');
          }),
          isTrue,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'ambiguous guardian certificate page shows no choices and can retry the same scope',
    (tester) async {
      var ambiguous = true;
      final adapter = DirectoryAdapter(
        (r) => r.path == _linked(1)
            ? (
                200,
                [
                  _certificate(1),
                  if (ambiguous)
                    {
                      ..._certificate(2),
                      'reference': _certificate(1)['reference'],
                    }
                  else
                    _certificate(2),
                ],
              )
            : _standard(r),
      );
      await open(tester, adapter);
      await tapList(tester, 'Linked child’s certificates');
      await tapList(tester, 'Linked child 1');
      expect(
        find.text('School certificates could not be loaded'),
        findsOneWidget,
      );
      expect(find.text('Bonafide · BONA-2028/1'), findsNothing);
      expect(find.text('Bonafide · BONA-2028/2'), findsNothing);
      expect(find.text('Verified captured learner'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _linked(1)), hasLength(1));

      ambiguous = false;
      await tapList(tester, 'Try again');
      expect(find.text('Bonafide · BONA-2028/1'), findsOneWidget);
      expect(find.text('Bonafide · BONA-2028/2'), findsOneWidget);
      expect(find.text('Verified captured learner'), findsNothing);
      expect(
        adapter.requests
            .where((r) => r.path == _linked(1))
            .map((r) => r.queryParameters),
        [
          {'limit': 50},
          {'limit': 50},
        ],
      );
      expect(
        adapter.requests.where(
          (r) =>
              r.path == _root ||
              r.path.startsWith('${_linked(1)}/') ||
              r.path.contains('/pdf'),
        ),
        isEmpty,
      );
    },
  );

  testWidgets(
    'withdrawal on refresh clears previous captured learner and dates',
    (tester) async {
      var withdrawn = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == _detail(1) && withdrawn ? (404, null) : _standard(r),
      );
      await open(tester, adapter);
      await tapList(tester, 'My certificates');
      await tapList(tester, 'Bonafide · BONA-2028/1');
      expect(find.text('Student: Verified captured learner'), findsOneWidget);
      withdrawn = true;
      await tapList(tester, 'Refresh certificate details');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Student: Verified captured learner'), findsNothing);
      expect(find.text('Bonafide certificate details'), findsNothing);
    },
  );

  testWidgets(
    'app lock cancels exact linked detail and clears pending selection',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _detail(1, child: 1) ? pending.future : _standard(r),
      );
      await open(tester, adapter);
      await tapList(tester, 'Linked child’s certificates');
      await tapList(tester, 'Linked child 1');
      await tapList(tester, 'Bonafide · BONA-2028/1', settle: false);
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final old = adapter.requests.last;
      expect(old.path, _detail(1, child: 1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _certificate(1)));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Student: Verified captured learner'), findsNothing);
      expect(find.text('Linked child 1'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path == _detail(1, child: 1)),
        hasLength(1),
      );
    },
  );
}
