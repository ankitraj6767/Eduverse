import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/library_navigation_capability.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable;

import 'my_children_test.dart'
    show activeMember, child, childrenPath, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _library = '/api/v1/schools/$schoolId/my-library';
const _libCap = '$_library/capability';
const _rows = '$_library/reservations';
const _cap = '$_rows/capabilities';
const _student = '/api/v1/schools/$schoolId/my-student';
const _title = 'Synthetic field guide';
const _author = 'Synthetic archivist';
const _isbn = '9781234567890';
String _bookId(int n) =>
    'c1375382-281a-4ef0-9d9a-${n.toString().padLeft(12, '0')}';
String _holdId(int n) =>
    'a92759eb-3179-4338-abe4-${n.toString().padLeft(12, '0')}';
String _reserve(int n) => '$_library/books/${_bookId(n)}/reservations';
String _cancel(int n) => '${_reserve(n)}/${_holdId(n)}/cancellation';
final _linked = '$_rows/children/${child(1)['studentId']}';

Map<String, bool> _flags({bool own = true, bool linked = true}) => {
  'enabled': own,
  'canReadLinkedChildren': linked,
};
Map<String, Object?> _book(int n, {int copies = 1, String title = _title}) => {
  'cursor': _bookId(n),
  'title': title,
  'author': _author,
  'isbn': _isbn,
  'activeCopies': copies,
  'availableCopies': 0,
};
Map<String, Object?> _hold(
  int n, {
  String state = 'WAITING',
  int revision = 0,
  int? position = 3,
}) => {
  'id': _holdId(n),
  'bookId': _bookId(n),
  'title': _title,
  'state': state,
  'revision': revision,
  'position': position,
  'expiresOn': '2028-03-02',
};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [activeMember]),
  _libCap => (200, {'enabled': true}),
  _cap => (200, _flags()),
  _student => (200, {'displayName': 'Verified synthetic learner'}),
  childrenPath => (200, [child(1)]),
  _library => (200, [_book(1)]),
  _rows => (200, [_hold(1)]),
  _ when r.path == _linked => (200, [_hold(1)]),
  _ when r.path == _reserve(1) && r.method == 'POST' => (
    201,
    {'id': _holdId(1), 'revision': 0},
  ),
  _ when r.path == _cancel(1) && r.method == 'PUT' => (
    200,
    {'id': _holdId(1), 'revision': 1},
  ),
  _ => (404, null),
};

Matcher _issue(LibraryReservationWriteIssue wanted) => throwsA(
  isA<LibraryReservationWriteFailure>().having(
    (value) => value.issue,
    'issue',
    wanted,
  ),
);

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(activeMember);
  final term = LibraryCatalogSearch.tryParse('Synthetic')!;

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.interceptors.add(
      InterceptorsWrapper(onResponse: (response, handler) {
        final request = response.requestOptions;
        if (request.method == 'GET' &&
            (request.path == _rows ||
                request.path.startsWith('$_rows/children/'))) {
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

  Future<void> signIn(DirectoryAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
  }

  Future<LibraryCatalogAccess> authorized(DirectoryAdapter adapter) async {
    await signIn(adapter);
    return directory.libraryCatalogAccess(school);
  }

  Future<ReviewedLibraryReserve> review(LibraryCatalogAccess access) async {
    final page = await directory.libraryReservableBooks(school, access, term);
    return ReviewedLibraryReserve.review(page.rows.single)!;
  }

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      115,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, DirectoryAdapter adapter) async {
    await signIn(adapter);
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

  Future<void> chooseBook(WidgetTester tester) async {
    await tap(tester, 'My reservations');
    await tap(tester, 'Find a book to reserve');
    await tap(tester, 'Search reservation catalogue');
    await tap(tester, _title);
  }

  test(
    'exact catalogue edition is freshly reread with the original search and cursor',
    () async {
      var tamper = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _library => (
            200,
            r.queryParameters.containsKey('after')
                ? [
                    _book(
                      51,
                      title: tamper ? 'Updated synthetic title' : _title,
                    ),
                  ]
                : List.generate(50, (i) => _book(i + 1)),
          ),
          _ when r.path == _reserve(51) => (
            201,
            {'id': _holdId(51), 'revision': 0},
          ),
          _ => _standard(r),
        },
      );
      final access = await authorized(adapter);
      final first = await directory.libraryReservableBooks(
        school,
        access,
        term,
      );
      final next = await directory.libraryReservableBooks(
        school,
        access,
        term,
        after: first.next,
      );
      final checked = ReviewedLibraryReserve.review(next.rows.single)!;
      Future<void> send() => directory.reserveMemberLibraryBook(
        school,
        access,
        checked,
        cancel: CancelToken(),
      );
      tamper = true;
      await expectLater(send(), _issue(LibraryReservationWriteIssue.stale));
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      tamper = false;
      await send();
      final write = adapter.requests.last;
      expect(write.path, _reserve(51));
      expect(write.method, 'POST');
      expect(write.followRedirects, isFalse);
      expect(write.headers['Cache-Control'], 'no-store');
      expect(adapter.requests[adapter.requests.length - 2].queryParameters, {
        'limit': 50,
        'search': 'Synthetic',
        'after': _bookId(50),
      });
      expect((write.data as Map).keys, ['operationId']);
    },
  );

  test(
    'reserve retries reuse the immutable operation and expired proof cannot write',
    () async {
      var posts = 0;
      final adapter = DirectoryAdapter(
        (r) => r.method == 'POST'
            ? (++posts == 1
                  ? (503, null)
                  : (200, {'id': _holdId(1), 'revision': 0}))
            : _standard(r),
      );
      final access = await authorized(adapter);
      final reviewed = await review(access);
      Future<void> send() => directory.reserveMemberLibraryBook(
        school,
        access,
        reviewed,
        cancel: CancelToken(),
      );
      await expectLater(
        send(),
        _issue(LibraryReservationWriteIssue.unconfirmed),
      );
      await directory.memberLibraryReservations(school, access);
      await send();
      final requests = adapter.requests
          .where((r) => r.method == 'POST')
          .toList();
      expect(jsonEncode(requests.first.data), jsonEncode(requests.last.data));
      expect(
        (requests.last.data as Map)['operationId'],
        matches(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      );
      final before = adapter.requests.length;
      await expectLater(
        directory.reserveMemberLibraryBook(
          SchoolMembership.fromJson(otherMember),
          access,
          reviewed,
          cancel: CancelToken(),
        ),
        _issue(LibraryReservationWriteIssue.denied),
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      await expectLater(send(), _issue(LibraryReservationWriteIssue.denied));
      expect(adapter.requests.length, before);
    },
  );

  test(
    'new own eligibility and available active catalogue inventory are required',
    () async {
      var allowed = true;
      var copies = 1;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _cap => (200, _flags(own: allowed)),
          _library => (200, [_book(1, copies: copies)]),
          _ => _standard(r),
        },
      );
      final access = await authorized(adapter);
      final reviewed = await review(access);
      Future<void> send() => directory.reserveMemberLibraryBook(
        school,
        access,
        reviewed,
        cancel: CancelToken(),
      );
      allowed = false;
      await expectLater(send(), _issue(LibraryReservationWriteIssue.denied));
      await expectLater(
        directory.libraryReservableBooks(school, access, term),
        failure(DirectoryFailureKind.forbidden),
      );
      allowed = true;
      copies = 0;
      await expectLater(send(), _issue(LibraryReservationWriteIssue.stale));
      final page = await directory.libraryReservableBooks(school, access, term);
      expect(ReviewedLibraryReserve.review(page.rows.single), isNull);
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    },
  );

  test(
    'cancel scoped own record and exact revision; reject changed state and guardian row',
    () async {
      var state = 'WAITING';
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _rows => (200, [_hold(1, state: state)]),
          _ => _standard(r),
        },
      );
      final access = await authorized(adapter);
      final child = (await directory.libraryReservationChildren(
        school,
        access,
      )).children.single;
      final forChild = await directory.memberLibraryReservations(
        school,
        access,
        child: child,
      );
      expect(ReviewedLibraryCancellation.review(forChild.rows.single), isNull);
      final own = await directory.memberLibraryReservations(school, access);
      final reviewed = ReviewedLibraryCancellation.review(own.rows.single)!;
      Future<void> send() => directory.cancelMemberLibraryReservation(
        school,
        access,
        reviewed,
        cancel: CancelToken(),
      );
      state = 'READY';
      await expectLater(send(), _issue(LibraryReservationWriteIssue.stale));
      expect(adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
      state = 'WAITING';
      await send();
      expect(adapter.requests.last.path, _cancel(1));
      expect(adapter.requests.last.method, 'PUT');
      expect(adapter.requests.last.data, {'expectedRevision': 0});
    },
  );

  test('bad cancel receipt is unknown and does not silently retry', () async {
    final adapter = DirectoryAdapter(
      (r) => r.method == 'PUT'
          ? (200, {'id': _holdId(2), 'revision': 1})
          : _standard(r),
    );
    final access = await authorized(adapter);
    final own = await directory.memberLibraryReservations(school, access);
    await expectLater(
      directory.cancelMemberLibraryReservation(
        school,
        access,
        ReviewedLibraryCancellation.review(own.rows.single)!,
        cancel: CancelToken(),
      ),
      _issue(LibraryReservationWriteIssue.unconfirmed),
    );
    expect(adapter.requests.where((r) => r.method != 'GET'), hasLength(1));
  });

  testWidgets(
    'reserve requires review and fresh own history before identical explicit retry',
    (tester) async {
      var writes = 0;
      final adapter = DirectoryAdapter(
        (r) => r.method == 'POST'
            ? (++writes == 1
                  ? (503, null)
                  : (200, {'id': _holdId(1), 'revision': 0}))
            : r.path == _rows
            // A same-title hold for another edition is not the reviewed one.
            ? (200, [_hold(2)])
            : _standard(r),
      );
      await open(tester, adapter);
      await chooseBook(tester);
      expect(writes, 0);
      expect(find.text('Review reservation'), findsOneWidget);
      expect(find.text('ISBN: $_isbn'), findsOneWidget);
      await tap(tester, 'Confirm reservation request');
      expect(writes, 1);
      expect(find.text('Retry original reservation'), findsNothing);
      await tester.tap(find.text('Check my reservations'));
      await tester.pumpAndSettle();
      expect(adapter.requests.last.path, _rows);
      expect(writes, 1);
      await tap(tester, 'Review original request');
      expect(writes, 1);
      await tap(tester, 'Retry original reservation');
      expect(writes, 2);
      expect(find.text('Reservation request confirmed'), findsOneWidget);
      final sent = adapter.requests.where((r) => r.method == 'POST').toList();
      expect(jsonEncode(sent.first.data), jsonEncode(sent.last.data));
      expect(sent.every((r) => r.path == _reserve(1)), isTrue);
    },
  );

  testWidgets(
    'ranked own hold for the exact edition resolves retry guidance without replaying',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.method == 'POST' ? (503, null) : _standard(r),
      );
      await open(tester, adapter);
      await chooseBook(tester);
      await tap(tester, 'Confirm reservation request');
      expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
      expect(
        find.text('The reservation change could not be confirmed'),
        findsOneWidget,
      );
      await tap(tester, 'Check my reservations');
      expect(
        find.text(
          'The school lists a current hold for this edition. This does not confirm which request created it.',
        ),
        findsOneWidget,
      );
      expect(find.text('Review original request'), findsNothing);
      expect(find.text('Retry original reservation'), findsNothing);
      expect(find.text('Reservation request confirmed'), findsNothing);
      expect(adapter.requests.last.path, _rows);
      expect(adapter.requests.last.method, 'GET');
      await tap(tester, 'View my reservations');
      expect(find.text('Status: Waiting'), findsOneWidget);
      expect(adapter.requests.where((r) => r.method != 'GET'), hasLength(1));
    },
  );

  testWidgets(
    'guardian lane has no reserve or cancel actions even if learner scope also exists',
    (tester) async {
      final adapter = DirectoryAdapter(_standard);
      await open(tester, adapter);
      await tap(tester, 'Linked child reservations');
      await tap(tester, 'Linked child 1');
      expect(find.text(_title), findsOneWidget);
      expect(find.text('Find a book to reserve'), findsNothing);
      expect(find.text('Review reservation cancellation'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'unknown cancellation checks own history and never offers blind retry',
    (tester) async {
      var didCancel = false;
      final adapter = DirectoryAdapter((r) {
        if (r.method == 'PUT') {
          didCancel = true;
          return (503, null);
        }
        if (didCancel && r.path == _rows) {
          return (
            200,
            [_hold(1, state: 'CANCELLED', revision: 1, position: null)],
          );
        }
        return _standard(r);
      });
      await open(tester, adapter);
      await tap(tester, 'My reservations');
      await tap(tester, 'Review reservation cancellation');
      expect(didCancel, isFalse);
      await tap(tester, 'Confirm reservation cancellation');
      expect(didCancel, isTrue);
      await tester.tap(find.text('Check my reservations'));
      await tester.pumpAndSettle();
      expect(find.text('Status: Cancelled'), findsOneWidget);
      expect(find.text('Review reservation cancellation'), findsNothing);
      expect(find.text('Retry original reservation'), findsNothing);
      expect(adapter.requests.where((r) => r.method != 'GET'), hasLength(1));
    },
  );

  testWidgets(
    'unconfirmed cancellation can reread only the selected retained hold',
    (tester) async {
      var matching = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _cancel(2) && r.method == 'PUT') return (503, null);
        if (r.path == _rows && r.queryParameters['limit'] == 1) {
          return (
            200,
            [
              _hold(
                matching ? 2 : 3,
                state: 'CANCELLED',
                revision: 1,
                position: null,
              ),
            ],
          );
        }
        if (r.path == _rows) return (200, [_hold(2)]);
        return _standard(r);
      });
      await open(tester, adapter);
      await tap(tester, 'My reservations');
      await tap(tester, 'Review reservation cancellation');
      expect(find.text('Check this reservation'), findsNothing);
      await tap(tester, 'Confirm reservation cancellation');
      expect(
        find.text('The reservation change could not be confirmed'),
        findsOneWidget,
      );
      expect(
        adapter.requests.where((r) => r.queryParameters['limit'] == 1),
        isEmpty,
      );

      final read = adapter.requests.length;
      await tap(tester, 'Check this reservation');
      expect(
        find.textContaining('does not confirm cancellation'),
        findsOneWidget,
      );
      expect(find.text('School record: Cancelled'), findsNothing);
      expect(adapter.requests.skip(read).map((r) => r.path), [
        _libCap,
        _cap,
        _student,
        _rows,
        _libCap,
        _cap,
        _student,
      ]);
      final point = adapter.requests[read + 3];
      expect(point.method, 'GET');
      expect(point.headers['Authorization'], 'Bearer access-initial');
      expect(point.queryParameters, {'limit': 1, 'after': _holdId(1)});

      matching = true;
      await tap(tester, 'Recheck this reservation');
      expect(find.text('School record: Cancelled'), findsOneWidget);
      expect(
        find.textContaining('not proof of which request changed it'),
        findsOneWidget,
      );
      expect(find.text('Reservation cancellation confirmed'), findsNothing);
      expect(find.text('Confirm reservation cancellation'), findsNothing);
      expect(find.text('Retry original reservation'), findsNothing);
      expect(
        adapter.requests
            .where((r) => r.method != 'GET')
            .map((r) => (r.method, r.path)),
        [('PUT', _cancel(2))],
      );
    },
  );

  test(
    'own cancellation record refuses a partial response and late learner denial',
    () async {
      var partial = true;
      var noLongerOwn = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _cap && noLongerOwn) return (200, _flags(own: false));
        if (r.path == _rows && r.queryParameters['limit'] == 1) {
          if (!partial) noLongerOwn = true;
          return (
            partial ? 206 : 200,
            [_hold(1, state: 'CANCELLED', revision: 1, position: null)],
          );
        }
        return _standard(r);
      });
      final access = await authorized(adapter);
      final own = await directory.memberLibraryReservations(school, access);
      final selected = ReviewedLibraryCancellation.review(own.rows.single)!;
      Future<MemberLibraryReservation?> read() =>
          directory.ownCancellationRecord(
            school,
            access,
            selected,
            cancel: CancelToken(),
          );
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
      partial = false;
      await expectLater(read(), failure(DirectoryFailureKind.forbidden));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(
        adapter.requests.where((r) => r.queryParameters['limit'] == 1),
        hasLength(2),
      );
    },
  );

  test('an own hold check never accepts a linked or expired selection', () async {
    final adapter = DirectoryAdapter((r) {
      if (r.path == _rows) {
        return (200, [_hold(1, state: 'EXPIRED', position: null)]);
      }
      return _standard(r);
    });
    final access = await authorized(adapter);
    final own = await directory.memberLibraryReservations(school, access);
    final children = await directory.libraryReservationChildren(school, access);
    final linked = await directory.memberLibraryReservations(
      school,
      access,
      child: children.children.single,
    );
    for (final row in [own.rows.single, linked.rows.single]) {
      expect(row.canCheckCurrentHold, isFalse);
      final begin = adapter.requests.length;
      await expectLater(
        directory.currentOwnLibraryReservation(
          school,
          access,
          row,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests.length, begin);
    }
  });

  testWidgets(
    'checks one current own hold and restores the original history page',
    (tester) async {
      var exact = _hold(52);
      final adapter = DirectoryAdapter((r) {
        if (r.path == _rows && r.queryParameters['limit'] == 1) {
          return (200, [exact]);
        }
        if (r.path == _rows && r.queryParameters['after'] == _holdId(50)) {
          return (200, [_hold(51)]);
        }
        if (r.path == _rows && r.queryParameters['after'] == null) {
          return (200, List.generate(50, (index) => _hold(index + 1)));
        }
        return _standard(r);
      });
      await open(tester, adapter);
      await tap(tester, 'My reservations');
      final next = find.text('Next page').hitTestable();
      await tester.scrollUntilVisible(
        next,
        420,
        maxScrolls: 160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(next);
      await tester.pumpAndSettle();
      final begin = adapter.requests.length;
      await tap(tester, 'Check current hold');
      final point = adapter.requests.skip(begin).singleWhere(
        (r) => r.path == _rows,
      );
      expect(point.method, 'GET');
      expect(point.queryParameters, {'limit': 1, 'after': _holdId(50)});
      expect(find.text('Selected reservation'), findsOneWidget);
      expect(find.textContaining('This exact reservation'), findsOneWidget);
      expect(find.text(_title), findsNothing);
      expect(find.text('Review reservation cancellation'), findsNothing);

      exact = _hold(51, state: 'READY', position: 1);
      await tap(tester, 'Check the same reservation again');
      expect(find.text('Status: Ready'), findsOneWidget);
      expect(find.text('Review reservation cancellation'), findsNothing);
      final beforeReturn = adapter.requests.length;
      await tap(tester, 'Return to my reservations');
      final resumed = adapter.requests.skip(beforeReturn).singleWhere(
        (r) => r.path == _rows,
      );
      expect(resumed.queryParameters, {'limit': 50, 'after': _holdId(50)});
      expect(find.text('Check current hold'), findsOneWidget);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'a later-page cancellation reads only its exact retained terminal record',
    () async {
      var observed = _hold(51, state: 'CANCELLED', revision: 1, position: null);
      final adapter = DirectoryAdapter((r) {
        if (r.path == _cancel(51) && r.method == 'PUT') return (503, null);
        if (r.path == _rows && r.queryParameters['limit'] == 1) {
          return (200, [observed]);
        }
        if (r.path == _rows && r.queryParameters['after'] == _holdId(50)) {
          return (200, [_hold(51)]);
        }
        if (r.path == _rows && r.queryParameters['after'] == null) {
          return (200, List.generate(50, (index) => _hold(index + 1)));
        }
        return _standard(r);
      });
      final access = await authorized(adapter);
      final first = await directory.memberLibraryReservations(school, access);
      expect(first.rows, hasLength(50));
      final later = await directory.memberLibraryReservations(
        school,
        access,
        after: first.next!,
      );
      expect(later.next, isNull);
      final selected = ReviewedLibraryCancellation.review(later.rows.single)!;
      await expectLater(
        directory.cancelMemberLibraryReservation(
          school,
          access,
          selected,
          cancel: CancelToken(),
        ),
        _issue(LibraryReservationWriteIssue.unconfirmed),
      );

      Future<MemberLibraryReservation?> inspect() =>
          directory.ownCancellationRecord(
            school,
            access,
            selected,
            cancel: CancelToken(),
          );
      for (final (wire, revision, state) in [
        ('CANCELLED', 1, LibraryReservationState.cancelled),
        ('FULFILLED', 1, LibraryReservationState.fulfilled),
        ('EXPIRED', 0, LibraryReservationState.expired),
        ('EXPIRED', 1, LibraryReservationState.expired),
      ]) {
        observed = _hold(51, state: wire, revision: revision, position: null);
        final start = adapter.requests.length;
        expect((await inspect())?.state, state);
        final calls = adapter.requests.skip(start).toList();
        expect(calls.every((r) => r.method == 'GET'), isTrue);
        final point = calls.singleWhere((r) => r.path == _rows);
        expect(point.queryParameters, {'limit': 1, 'after': _holdId(50)});
      }

      // The database primary key scopes a reservation ID to a book as well.
      observed = {
        ..._hold(51, state: 'CANCELLED', revision: 1, position: null),
        'bookId': _bookId(52),
      };
      await expectLater(
        inspect(),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(
        adapter.requests
            .where((r) => r.method != 'GET')
            .map((r) => (r.method, r.path)),
        [('PUT', _cancel(51))],
      );
    },
  );

  testWidgets(
    'lock cancels in-flight reserve and discards operation and late receipt',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final started = Completer<void>();
      final adapter = DirectoryAdapter((r) {
        if (r.method == 'POST') {
          started.complete();
          return pending.future;
        }
        return _standard(r);
      });
      await open(tester, adapter);
      await chooseBook(tester);
      await tap(tester, 'Confirm reservation request', settle: false);
      await tester.pump();
      for (var i = 0; i < 30 && !started.isCompleted; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(started.isCompleted, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      pending.complete((201, {'id': _holdId(1), 'revision': 0}));
      await tester.pump();
      expect(find.text('Reservation request confirmed'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Oak Grove'), findsOneWidget);
      expect(find.text('Retry original reservation'), findsNothing);
      expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    },
  );
}
