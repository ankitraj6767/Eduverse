import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/library_navigation_capability.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable, Size;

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

const _library = '/api/v1/schools/$schoolId/my-library';
const _libraryCap = '$_library/capability';
const _root = '$_library/reservations';
const _cap = '$_root/capabilities';
const _student = '/api/v1/schools/$schoolId/my-student';
const _label = 'Synthetic reserved book';
String _linked(int n) => '$_root/children/${child(n)['studentId']}';
String _reservationId(int n) =>
    'fa7bc8d9-e012-4556-9945-${n.toString().padLeft(12, '0')}';
String _bookId(int n) =>
    'db8bc8d9-e012-4556-b345-${n.toString().padLeft(12, '0')}';

Map<String, Object?> _row(
  int n, {
  String state = 'READY',
  int? position = 1,
  int revision = 0,
}) => {
  'id': _reservationId(n),
  'bookId': _bookId(n),
  'title': n == 1 ? _label : 'Synthetic reserved book $n',
  'state': state,
  'position': position,
  'expiresOn': '2028-02-29',
  'revision': revision,
};

Map<String, bool> _eligibility({bool own = true, bool linked = true}) => {
  'enabled': own,
  'canReadLinkedChildren': linked,
};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [activeMember]),
  _libraryCap => (200, {'enabled': true}),
  _cap => (200, _eligibility()),
  _student => (200, {'displayName': 'Verified learner identity'}),
  childrenPath => (200, [child(1), child(2)]),
  _root => (200, [_row(1), _row(2, state: 'WAITING', position: null)]),
  _ when r.path == _linked(1) => (200, [_row(1)]),
  _ => (404, null),
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(activeMember);
  final denied = failure(DirectoryFailureKind.forbidden);
  final malformed = failure(DirectoryFailureKind.invalidResponse);

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.interceptors.add(
      InterceptorsWrapper(onResponse: (response, handler) {
        final request = response.requestOptions;
        if (request.method == 'GET' &&
            (request.path == _root ||
                request.path.startsWith('$_root/children/'))) {
          response.headers.set('Cache-Control', 'no-store');
        }
        handler.next(response);
      }),
    );
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<LibraryCatalogAccess> signIn(DirectoryAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
    return directory.libraryCatalogAccess(school);
  }

  Future<void> tap(
    WidgetTester tester,
    String text, {
    bool settle = true,
  }) async {
    final target = find.text(text).hitTestable();
    await tester.scrollUntilVisible(
      target,
      135,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, DirectoryAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWithValue(
            WorkspaceRuntime(
              session,
              directory,
              libraryNavigation: LibraryNavigationCapabilityGateway(
                dio,
                session,
              ),
            ),
          ),
        ],
        child: const EduverseApp(initialLocation: '/workspace'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oak Grove'));
    await tester.pumpAndSettle();
    await tap(tester, 'Library catalog');
    await tap(tester, 'Library reservations');
  }

  test('private own and linked history reject invalid envelopes before consuming rows', () async {
    final adapter = DirectoryAdapter(_standard);
    final access = await signIn(adapter);
    final children = await directory.libraryReservationChildren(school, access);
    final selected = children.children.first;
    var observedChunks = 0;
    String? cache;
    var ranged = false;
    var media = 'application/json';
    dio.interceptors.add(
      InterceptorsWrapper(onResponse: (response, handler) {
        final request = response.requestOptions;
        if (request.path == _root || request.path == _linked(1)) {
          if (cache case final policy?) {
            response.headers.set('Cache-Control', policy);
          } else {
            response.headers.removeAll('cache-control');
          }
          if (ranged) response.headers.set('Content-Range', 'items 0-0/2');
          response.headers.set(Headers.contentTypeHeader, media);
          final body = response.data as ResponseBody;
          response.data = ResponseBody(
            body.stream.map((chunk) {
              observedChunks++;
              return chunk;
            }),
            body.statusCode,
            headers: body.headers,
          );
        }
        handler.next(response);
      }),
    );
    for (final (policy, range, type) in [
      (null, false, 'application/json'),
      ('public, no-store', false, 'application/json'),
      ('no-store', true, 'application/json'),
      ('no-store', false, 'text/plain'),
    ]) {
      cache = policy;
      ranged = range;
      media = type;
      final beforeOwn = adapter.requests.length;
      await expectLater(
        directory.memberLibraryReservations(school, access),
        malformed,
      );
      expect(adapter.requests.skip(beforeOwn).map((r) => r.path), [
        _libraryCap,
        _cap,
        _student,
        _root,
      ]);
      expect(adapter.requests.last.cancelToken?.isCancelled, isTrue);
      final beforeLinked = adapter.requests.length;
      await expectLater(
        directory.memberLibraryReservations(school, access, child: selected),
        malformed,
      );
      expect(adapter.requests.skip(beforeLinked).map((r) => r.path), [
        _libraryCap,
        _cap,
        childrenPath,
        _linked(1),
      ]);
      expect(adapter.requests.last.cancelToken?.isCancelled, isTrue);
      expect(observedChunks, 0);
    }

    cache = 'no-store';
    media = 'application/json';
    final verifiedAt = adapter.requests.length;
    final own = await directory.memberLibraryReservations(school, access);
    final linked = await directory.memberLibraryReservations(
      school,
      access,
      child: selected,
    );
    expect(own.rows.map((row) => row.title), [_label, 'Synthetic reserved book 2']);
    expect(linked.rows.single.title, _label);
    expect(adapter.requests.skip(verifiedAt).map((r) => r.path), [
      _libraryCap,
      _cap,
      _student,
      _root,
      _libraryCap,
      _cap,
      childrenPath,
      _linked(1),
    ]);
    expect(observedChunks, greaterThan(0));
    expect(
      adapter.requests.every((r) => r.method == 'GET' && r.data == null),
      isTrue,
    );
  });

  test(
    'learner page rechecks both modules and current own learner; cap cannot authorize guardian',
    () async {
      var own = true;
      final adapter = DirectoryAdapter(
        (r) => r.path == _cap
            ? (200, _eligibility(own: own, linked: false))
            : _standard(r),
      );
      final access = await signIn(adapter);
      final first = await directory.memberLibraryReservations(school, access);
      expect(first.rows.first.state, LibraryReservationState.ready);
      expect(first.rows.first.position, 1);
      expect(first.rows.last.state, LibraryReservationState.waiting);
      expect(first.rows.last.position, isNull);
      expect(adapter.requests.map((r) => r.path), [
        _libraryCap,
        _libraryCap,
        _cap,
        _student,
        _root,
      ]);
      await expectLater(
        directory.libraryReservationChildren(school, access),
        denied,
      );
      expect(adapter.requests.where((r) => r.path == childrenPath), isEmpty);
      own = false;
      await expectLater(
        directory.memberLibraryReservations(school, access),
        denied,
      );
      expect(adapter.requests.where((r) => r.path == _root), hasLength(1));
    },
  );

  test(
    'guardian cannot become learner; exact child proof comes from original page',
    () async {
      var revoked = false;
      var allowed = true;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _cap => (200, _eligibility(own: false, linked: allowed)),
          childrenPath => (
            200,
            r.queryParameters['after'] == null
                ? fullPage()
                : revoked
                ? <Object>[]
                : [child(51)],
          ),
          _ when r.path == _linked(51) => (200, [_row(1)]),
          _ => _standard(r),
        },
      );
      final access = await signIn(adapter);
      final children = await directory.libraryReservationChildren(
        school,
        access,
      );
      final secondPage = await directory.libraryReservationChildren(
        school,
        access,
        after: children.next,
      );
      final selected = secondPage.children.single;
      final before = adapter.requests.length;
      final verified = await directory.memberLibraryReservations(
        school,
        access,
        child: selected,
      );
      expect(verified.rows.single.title, _label);
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _libraryCap,
        _cap,
        childrenPath,
        _linked(51),
      ]);
      expect(
        adapter.requests[before + 2].queryParameters['after'],
        child(50)['studentId'],
      );
      expect(adapter.requests[before + 3].queryParameters, {'limit': 50});
      await expectLater(
        directory.memberLibraryReservations(school, access),
        denied,
      );
      expect(
        adapter.requests.where((r) => r.path == _student || r.path == _root),
        isEmpty,
      );
      revoked = true;
      await expectLater(
        directory.memberLibraryReservations(school, access, child: selected),
        denied,
      );
      expect(
        adapter.requests.where((r) => r.path == _linked(51)),
        hasLength(1),
      );
      allowed = false;
      final cutoff = adapter.requests.length;
      await expectLater(
        directory.memberLibraryReservations(school, access, child: selected),
        denied,
      );
      expect(adapter.requests.skip(cutoff).map((r) => r.path), [
        _libraryCap,
        _cap,
      ]);
    },
  );

  test(
    'reservation cursor exact to own or child, school, authority and foreground',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _root
            ? (
                200,
                r.queryParameters.containsKey('after')
                    ? [_row(51)]
                    : List.generate(50, (i) => _row(i + 1)),
              )
            : _standard(r),
      );
      final access = await signIn(adapter);
      final first = await directory.memberLibraryReservations(school, access);
      final children = await directory.libraryReservationChildren(
        school,
        access,
      );
      final before = adapter.requests.length;
      await expectLater(
        directory.memberLibraryReservations(
          school,
          access,
          child: children.children.first,
          after: first.next,
        ),
        denied,
      );
      await expectLater(
        directory.memberLibraryReservations(
          SchoolMembership.fromJson(otherMember),
          access,
          after: first.next,
        ),
        denied,
      );
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).memberLibraryReservations(school, access, after: first.next),
        denied,
      );
      expect(adapter.requests.length, before);
      final next = await directory.memberLibraryReservations(
        school,
        access,
        after: first.next,
      );
      expect(next.rows.single.title, 'Synthetic reserved book 51');
      expect(next.next, isNull);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': _reservationId(50),
      });
      expect(
        adapter.requests.every(
          (r) =>
              r.method == 'GET' &&
              !r.followRedirects &&
              r.headers['Cache-Control'] == 'no-store',
        ),
        isTrue,
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      await expectLater(
        directory.memberLibraryReservations(school, access, after: first.next),
        denied,
      );
    },
  );

  test(
    'typed result rejects malformed dates, queue state mismatches, and hidden identities',
    () async {
      var row = _row(1);
      var rejectCapability = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _cap when rejectCapability => (200, {'enabled': true}),
          _root => (200, [row]),
          _ => _standard(r),
        },
      );
      final access = await signIn(adapter);
      for (final changes in <Map<String, Object?>>[
        {'bookId': 'not-an-id'},
        {'state': 'READY', 'position': null},
        {'state': 'CANCELLED', 'position': 1, 'revision': 1},
        {'state': 'FULFILLED', 'position': null, 'revision': 0},
        {'state': 'WAITING', 'position': 0},
        {'state': 'WAITING', 'position': 1.5},
        {'state': 'WAITING', 'position': 9007199254740992},
        {'expiresOn': '2028-02-30'},
        {'title': 'Untrusted\nbook'},
        {'actorId': 'Synthetic secret'},
      ]) {
        row = {..._row(1), ...changes};
        await expectLater(
          directory.memberLibraryReservations(school, access),
          malformed,
        );
      }
      for (final rowState in ['CANCELLED', 'EXPIRED', 'FULFILLED']) {
        row = _row(1, state: rowState, position: null, revision: 1);
        final result = await directory.memberLibraryReservations(
          school,
          access,
        );
        expect(result.rows.single.position, isNull);
      }
      rejectCapability = true;
      final before = adapter.requests.length;
      await expectLater(
        directory.memberLibraryReservations(school, access),
        malformed,
      );
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _libraryCap,
        _cap,
      ]);
    },
  );

  testWidgets(
    'off or unavailable roles do not open history or the child chooser',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _cap
            ? (200, _eligibility(own: false, linked: false))
            : _standard(r),
      );
      await open(tester, adapter);
      expect(
        find.text('Library reservations are not available for this account.'),
        findsOneWidget,
      );
      expect(find.text('My reservations'), findsNothing);
      expect(find.text('Linked child reservations'), findsNothing);
      expect(
        adapter.requests.where(
          (r) => r.path == childrenPath || r.path == _root,
        ),
        isEmpty,
      );
    },
  );

  testWidgets(
    'explicit selected guardian lane is read-only and hides child name in history',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _cap ? (200, _eligibility(own: false)) : _standard(r),
      );
      await open(tester, adapter);
      expect(find.text('My reservations'), findsNothing);
      expect(find.text('Linked child 1'), findsNothing);
      await tap(tester, 'Linked child reservations');
      expect(
        adapter.requests.where((r) => r.path.startsWith('$_root/children/')),
        isEmpty,
      );
      await tap(tester, 'Linked child 1');
      expect(find.text('Linked reservation history'), findsOneWidget);
      expect(find.text('Linked child 1'), findsNothing);
      expect(find.text(_label), findsOneWidget);
      expect(find.text('Cancel reservation'), findsNothing);
      expect(find.text('Reserve'), findsNothing);
      expect(find.text(_bookId(1)), findsNothing);
      expect(
        adapter.requests.where((r) => r.path == _root || r.method != 'GET'),
        isEmpty,
      );
    },
  );

  testWidgets(
    'narrow large-text learner status explains cutoff and changeable position',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(_standard);
      await open(tester, adapter);
      await tap(tester, 'My reservations');
      final target = find.textContaining(
        'Expiry begins on Tuesday, February 29, 2028',
      );
      await tester.scrollUntilVisible(
        target.first.hitTestable(),
        110,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Status: Ready'), findsOneWidget);
      expect(find.text('Current queue position: 1'), findsOneWidget);
      expect(
        find.textContaining('does not promise a specific copy'),
        findsOneWidget,
      );
      expect(find.text('Verified learner identity'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'app lock cancels private rows and a late reservation never reappears',
    (tester) async {
      final waiting = Completer<(int, Object?)>();
      final started = Completer<void>();
      final adapter = DirectoryAdapter((r) {
        if (r.path == _linked(1)) {
          started.complete();
          return waiting.future;
        }
        return _standard(r);
      });
      await open(tester, adapter);
      await tap(tester, 'Linked child reservations');
      await tap(tester, 'Linked child 1', settle: false);
      await tester.pump();
      for (var i = 0; i < 30 && !started.isCompleted; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(started.isCompleted, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      waiting.complete((200, [_row(1)]));
      await tester.pump();
      expect(find.text(_label), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Oak Grove'), findsOneWidget);
      expect(find.text(_label), findsNothing);
      expect(find.text('Linked child 1'), findsNothing);
    },
  );
}
