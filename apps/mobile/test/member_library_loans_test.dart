import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show Size;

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
const _capability = '$_library/capability';
const _studentProof = '/api/v1/schools/$schoolId/my-student';
const _loans = '$_library/loans';
String _ownPoint(int number) => '$_loans/${_loan(number)['cursor']}';
String _linked(int number) => '$_loans/children/${child(number)['studentId']}';
String _linkedPoint(int childNumber, int loanNumber) =>
    '${_linked(childNumber)}/${_loan(loanNumber)['cursor']}';

Map<String, Object?> _loan(int index) => {
  'cursor': 'af4dc7a0-8904-4e49-b30a-${index.toString().padLeft(12, '0')}',
  'title': 'Synthetic loan $index',
  'author': index == 1 ? 'Synthetic author' : null,
  'issuedOn': '2028-02-28',
  'dueOn': '2028-03-04',
  'returnedOn': index == 1 ? '2028-02-29' : null,
};

Map<String, Object?> _book() => {
  'cursor': _loan(1)['cursor'],
  'title': 'Synthetic catalog book',
  'activeCopies': 2,
  'availableCopies': 1,
};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [activeMember]),
  _capability => (200, {'enabled': true}),
  _studentProof => (200, {'displayName': 'Verified synthetic student'}),
  childrenPath => (200, [child(1), child(2)]),
  _loans => (200, [_loan(1), _loan(2)]),
  _library => (200, [_book()]),
  _ when r.path == _linked(1) => (
    200,
    [
      {
        ..._loan(1),
        'notes': 'Secret staff note',
        'accessionCode': 'Private inventory',
      },
    ],
  ),
  _ => (404, null),
};

class _LoanPointAdapter extends DirectoryAdapter {
  _LoanPointAdapter(super.reply);

  bool noStore = true;
  bool contentRange = false;
  List<String>? cacheControl;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    final response = await super.fetch(options, data, cancel);
    if (options.path == _ownPoint(2) ||
        options.path == _linkedPoint(1, 2)) {
      if (noStore) response.headers['cache-control'] = ['no-store'];
      if (cacheControl case final values?) {
        response.headers['cache-control'] = values;
      }
      if (contentRange) response.headers['content-range'] = ['items 0-0/2'];
    }
    return response;
  }
}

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
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> openLibrary(
    WidgetTester tester,
    DirectoryAdapter adapter,
  ) async {
    dio.httpClientAdapter = adapter;
    await signIn();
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
    await tapList(tester, 'Library catalog');
  }

  test(
    'own loans require repeated catalog and own student proof; exact cursor only',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _loans
            ? (
                200,
                r.queryParameters['after'] == null
                    ? List.generate(50, (i) => _loan(i + 1))
                    : [_loan(51)],
              )
            : _standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.libraryCatalogAccess(school);
      final first = await directory.memberLibraryLoans(school, access);
      expect(first.loans.first.returnedOn, DateTime.utc(2028, 2, 29));
      expect(first.verifiedChildName, isNull);
      final last = await directory.memberLibraryLoans(
        school,
        access,
        after: first.next!,
      );
      expect(last.loans.single.title, 'Synthetic loan 51');
      expect(last.loans.single.returnedOn, isNull);
      expect(last.next, isNull);
      expect(adapter.requests.map((r) => r.path), [
        _capability,
        _capability,
        _studentProof,
        _loans,
        _capability,
        _studentProof,
        _loans,
      ]);
      expect(
        adapter.requests.every((r) => r.method == 'GET' && !r.followRedirects),
        isTrue,
      );
      expect(adapter.requests.last.headers['Cache-Control'], 'no-store');
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': _loan(50)['cursor'],
      });
    },
  );

  test(
    'exact guardian proof comes from original child page, once per read; revoke skips ledger',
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
            List.generate(50, (i) => _loan(i + 1)),
          ),
          _ => _standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final pass = await directory.libraryCatalogAccess(school);
      final page = await directory.libraryLoanChildren(school, pass);
      final other = await directory.libraryLoanChildren(
        school,
        pass,
        after: page.next,
      );
      final chosen = other.children.single;
      final linked = await directory.memberLibraryLoans(
        school,
        pass,
        child: chosen,
      );
      expect(linked.verifiedChildName, 'Linked child 51');
      revoked = true;
      await expectLater(
        directory.memberLibraryLoans(
          school,
          pass,
          child: chosen,
          after: linked.next,
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests.where((r) => r.path == path), hasLength(1));
      expect(
        adapter.requests.last.queryParameters['after'],
        child(50)['studentId'],
      );
      expect(
        adapter.requests.where(
          (r) => r.path == _loans || r.path == _studentProof,
        ),
        isEmpty,
      );
    },
  );

  test(
    'differing child, directory, school and app epoch reject handles without API calls',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _linked(1)
            ? (200, List.generate(50, (i) => _loan(i + 1)))
            : _standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final pass = await directory.libraryCatalogAccess(school);
      final children = (await directory.libraryLoanChildren(
        school,
        pass,
      )).children;
      final page = await directory.memberLibraryLoans(
        school,
        pass,
        child: children.first,
      );
      final count = adapter.requests.length;
      final deny = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.memberLibraryLoans(school, pass, after: page.next),
        deny,
      );
      await expectLater(
        directory.memberLibraryLoans(
          school,
          pass,
          child: children.last,
          after: page.next,
        ),
        deny,
      );
      await expectLater(
        directory.memberLibraryLoans(
          SchoolMembership.fromJson(otherMember),
          pass,
          child: children.first,
        ),
        deny,
      );
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).memberLibraryLoans(school, pass, child: children.first),
        deny,
      );
      session.suspendProtectedReads();
      await expectLater(
        directory.memberLibraryLoans(school, pass, child: children.first),
        deny,
      );
      expect(adapter.requests.length, count);
    },
  );

  test(
    'module or own-link denial is not an empty history and never tries other loan routes',
    () async {
      var lostModule = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _studentProof => (404, null),
          _capability when lostModule => (403, null),
          _ => _standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final pass = await directory.libraryCatalogAccess(school);
      final deny = failure(DirectoryFailureKind.forbidden);
      await expectLater(directory.memberLibraryLoans(school, pass), deny);
      lostModule = true;
      await expectLater(directory.libraryLoanChildren(school, pass), deny);
      expect(adapter.requests.map((r) => r.path), [
        _capability,
        _capability,
        _studentProof,
        _capability,
      ]);
    },
  );

  test(
    'uncanonical UUIDs, duplicates, invalid date and materialized ordering fail closed',
    () async {
      dio.httpClientAdapter = DirectoryAdapter(_standard);
      await signIn();
      final pass = await directory.libraryCatalogAccess(school);
      for (final rows in [
        [_loan(2), _loan(1)],
        [_loan(1), _loan(1)],
        [
          {..._loan(1), 'cursor': 'opaque-but-not-uuid'},
        ],
        [
          {..._loan(1), 'dueOn': '2028-02-27'},
        ],
        [
          {..._loan(1), 'returnedOn': '2028-02-02'},
        ],
        [
          {..._loan(1), 'issuedOn': '2027-02-29'},
        ],
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _loans ? (200, rows) : _standard(r),
        );
        await expectLater(
          directory.memberLibraryLoans(school, pass),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
    },
  );

  test(
    'availability is optional, exact, and cannot exceed active inventory',
    () async {
      dio.httpClientAdapter = DirectoryAdapter(_standard);
      await signIn();
      final pass = await directory.libraryCatalogAccess(school);
      final search = LibraryCatalogSearch.tryParse('')!;
      final row = (await directory.memberLibraryCatalog(
        school,
        pass,
        search,
      )).books.single;
      expect(row.availableCopies, 1);
      final noCopyField = _book()..remove('availableCopies');
      dio.httpClientAdapter = DirectoryAdapter(
        (r) => r.path == _library ? (200, [noCopyField]) : _standard(r),
      );
      expect(
        (await directory.memberLibraryCatalog(
          school,
          pass,
          search,
        )).books.single.availableCopies,
        isNull,
      );
      for (final amount in [null, -1, 3, 1.5]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _library
              ? (
                  200,
                  [
                    {..._book(), 'availableCopies': amount},
                  ],
                )
              : _standard(r),
        );
        await expectLater(
          directory.memberLibraryCatalog(school, pass, search),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
    },
  );

  testWidgets(
    'guardian must choose exact child; history shows only school-local metadata',
    (tester) async {
      final adapter = DirectoryAdapter(_standard);
      await openLibrary(tester, adapter);
      await tapList(tester, 'Linked library loans');
      expect(find.text('Choose a linked child'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path.startsWith(_loans)), isEmpty);
      await tapList(tester, 'Linked child 1');
      expect(find.text('Library loan history'), findsOneWidget);
      expect(find.text('Oak Grove · Linked child 1'), findsOneWidget);
      expect(find.text('Synthetic loan 1'), findsOneWidget);
      expect(find.textContaining('February 28, 2028'), findsOneWidget);
      expect(find.textContaining('March 4, 2028'), findsOneWidget);
      expect(find.textContaining('February 29, 2028'), findsOneWidget);
      expect(find.text('Secret staff note'), findsNothing);
      expect(find.text('Private inventory'), findsNothing);
      expect(find.text(_loan(1)['cursor']! as String), findsNothing);
      expect(
        adapter.requests
            .where((r) => r.path.startsWith(_loans))
            .map((r) => r.path),
        [_linked(1)],
      );
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a linked child'), findsOneWidget);
      expect(find.text('Synthetic loan 1'), findsNothing);
    },
  );

  test(
    'exact loan read accepts only full private current rows for its own borrower',
    () async {
      Object? wire = {..._loan(2), 'returnedOn': '2028-03-01'};
      var code = 200;
      final adapter = _LoanPointAdapter(
        (r) => r.path == _ownPoint(2) ? (code, wire) : _standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.libraryCatalogAccess(school);
      final own = await directory.memberLibraryLoans(school, access);
      final child = (await directory.libraryLoanChildren(school, access))
          .children
          .first;
      final before = adapter.requests.length;
      await expectLater(
        directory.recheckMemberLibraryLoan(
          school,
          access,
          own.loans.last,
          child: child,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests.length, before);

      Future<MemberLibraryLoan?> read(MemberLibraryLoan selected) =>
          directory.recheckMemberLibraryLoan(
            school,
            access,
            selected,
            cancel: CancelToken(),
          );
      final verified = await read(own.loans.last);
      expect(verified?.returnedOn, DateTime.utc(2028, 3, 1));
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _capability,
        _studentProof,
        _ownPoint(2),
        _capability,
        _studentProof,
      ]);
      final exact = adapter.requests[before + 2];
      expect(exact.queryParameters, isEmpty);
      expect(exact.followRedirects, isFalse);

      final invalid = failure(DirectoryFailureKind.invalidResponse);
      adapter.noStore = false;
      await expectLater(read(own.loans.last), invalid);
      adapter.noStore = true;
      code = 206;
      await expectLater(read(own.loans.last), invalid);
      code = 200;
      adapter.contentRange = true;
      await expectLater(read(own.loans.last), invalid);
      adapter.contentRange = false;
      wire = _loan(2)..remove('returnedOn');
      await expectLater(read(own.loans.last), invalid);
      wire = _loan(2);
      await expectLater(read(verified!), invalid);
      wire = _loan(3);
      await expectLater(read(own.loans.last), invalid);
      wire = [_loan(2)];
      await expectLater(read(own.loans.last), invalid);
      wire = {..._loan(2), 'accessionCode': 'unexpected'};
      await expectLater(read(own.loans.last), invalid);
      code = 404;
      wire = null;
      await expectLater(
        read(own.loans.last),
        failure(DirectoryFailureKind.unavailable),
      );
      expect(adapter.requests.where((r) => r.path == _loans), hasLength(1));
    },
  );

  testWidgets(
    'own exact loan miss is neutral until deliberate retry; revoked proof hides data',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 850));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final pending = Completer<(int, Object?)>();
      var exactReads = 0;
      var revoked = false;
      final adapter = _LoanPointAdapter((r) {
        if (r.path == _studentProof && revoked) return (404, null);
        if (r.path == _loans) return (200, [_loan(2)]);
        if (r.path == _ownPoint(2)) {
          if (++exactReads == 1) return pending.future;
          if (exactReads == 3) revoked = true;
          return (200, {..._loan(2), 'returnedOn': '2028-03-01'});
        }
        return _standard(r);
      });
      await openLibrary(tester, adapter);
      await tapList(tester, 'My library loans');
      expect(find.text('Status: On loan'), findsOneWidget);
      await tapList(tester, 'Check this loan', settle: false);
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(exactReads, 1);
      expect(find.text('Synthetic loan 2'), findsNothing);
      pending.complete((404, null));
      await tester.pumpAndSettle();
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('No library loans are listed.'), findsNothing);
      expect(find.text('This exact loan could not be verified.'), findsNothing);
      expect(find.text('Synthetic loan 2'), findsNothing);
      expect(exactReads, 1);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Return recorded:'), findsOneWidget);
      expect(find.text('Recorded status: On loan'), findsNothing);
      await tapList(tester, 'Recheck this loan');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.textContaining('Return recorded:'), findsNothing);
      expect(find.text('Synthetic loan 2'), findsNothing);
      expect(find.text('Back to loan history'), findsOneWidget);
      expect(
        adapter.requests.where((r) => r.path.startsWith(_loans)).map(
          (r) => r.path,
        ),
        [_loans, _ownPoint(2), _ownPoint(2), _ownPoint(2)],
      );
      expect(
        adapter.requests.where((r) => r.path == _ownPoint(2)).every(
          (r) => r.queryParameters.isEmpty && !r.followRedirects,
        ),
        isTrue,
      );
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'linked loan hides stale status in flight and after denial or a stale return',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 850));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final pending = Completer<(int, Object?)>();
      var pointReads = 0;
      var revoked = false;
      final adapter = _LoanPointAdapter((r) {
        if (r.path == childrenPath && revoked) return (200, [child(2)]);
        if (r.path == _linkedPoint(1, 2)) {
          if (++pointReads == 1) return pending.future;
          if (pointReads == 3) {
            revoked = true;
            return (200, {..._loan(2), 'returnedOn': '2028-03-01'});
          }
          return (200, _loan(2));
        }
        if (r.path == _linked(1)) return (200, [_loan(2)]);
        return _standard(r);
      });
      await openLibrary(tester, adapter);
      await tapList(tester, 'Linked library loans');
      await tapList(tester, 'Linked child 1');
      expect(find.text('Status: On loan'), findsOneWidget);
      await tapList(tester, 'Check this loan', settle: false);
      await tester.pump();
      expect(find.text('Status: On loan'), findsNothing);
      expect(find.text('Synthetic loan 2'), findsNothing);
      pending.complete((200, {..._loan(2), 'returnedOn': '2028-03-01'}));
      await tester.pumpAndSettle();
      expect(find.textContaining('Return recorded:'), findsOneWidget);
      expect(find.text('Recorded status: On loan'), findsNothing);

      await tapList(tester, 'Recheck this loan');
      expect(find.textContaining('Return recorded:'), findsNothing);
      expect(find.text('Recorded status: On loan'), findsNothing);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Synthetic loan 2'), findsNothing);
      expect(find.text('Recorded status: On loan'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(
        adapter.requests.where((r) => r.path.startsWith(_loans)).map(
          (r) => r.path,
        ),
        [_linked(1), ...List.filled(3, _linkedPoint(1, 2))],
      );
      expect(
        adapter.requests.where((r) => r.path == _linkedPoint(1, 2)).every(
          (r) => r.queryParameters.isEmpty && !r.followRedirects,
        ),
        isTrue,
      );
      expect(find.text('Back to loan history'), findsOneWidget);
    },
  );

  test(
    'linked exact loan point accepts only the selected private six-field record',
    () async {
      Object? wire = {..._loan(2), 'returnedOn': '2028-03-01'};
      var code = 200;
      final adapter = _LoanPointAdapter((r) {
        if (r.path == _linkedPoint(1, 2)) return (code, wire);
        if (r.path == _linked(1)) return (200, [_loan(2)]);
        return _standard(r);
      });
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.libraryCatalogAccess(school);
      final chosen = (await directory.libraryLoanChildren(school, access))
          .children
          .first;
      final ledger = await directory.memberLibraryLoans(
        school, access, child: chosen,
      );
      final selected = ledger.loans.single;

      Future<MemberLibraryLoan?> read(MemberLibraryLoan row) =>
          directory.recheckMemberLibraryLoan(
            school,
            access,
            row,
            child: chosen,
            cancel: CancelToken(),
          );
      final before = adapter.requests.length;
      final verified = await read(selected);
      expect(verified?.returnedOn, DateTime.utc(2028, 3, 1));
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _capability,
        childrenPath,
        _linkedPoint(1, 2),
        _capability,
        childrenPath,
      ]);
      final point = adapter.requests[before + 2];
      expect(point.queryParameters, isEmpty);
      expect(point.followRedirects, isFalse);
      final invalid = failure(DirectoryFailureKind.invalidResponse);
      adapter.noStore = false;
      await expectLater(read(selected), invalid);
      adapter.noStore = true;
      adapter.cacheControl = ['no-store, max-age=0'];
      await expectLater(read(selected), invalid);
      adapter.cacheControl = null;
      code = 206;
      await expectLater(read(selected), invalid);
      code = 200;
      adapter.contentRange = true;
      await expectLater(read(selected), invalid);
      adapter.contentRange = false;
      for (final invalidWire in [
        [_loan(2)],
        <Object?>[],
        _loan(3),
        _loan(2)..remove('returnedOn'),
        _loan(2)..remove('author'),
        {..._loan(2), 'accessionCode': 'Unexpected field'},
        {..._loan(2), 'issuedOn': '2028-02-27'},
        {..._loan(2), 'dueOn': '2028-03-05'},
      ]) {
        wire = invalidWire;
        await expectLater(read(selected), invalid);
      }
      wire = _loan(2);
      await expectLater(read(verified!), invalid);
      expect(adapter.requests.where((r) => r.path == _linked(1)), hasLength(1));
      expect(
        adapter.requests.where((r) => r.path == _linkedPoint(1, 2)).every(
          (r) => r.queryParameters.isEmpty && !r.followRedirects,
        ),
        isTrue,
      );
    },
  );

  testWidgets(
    'linked exact loan 404 is neutral and only deliberate retry uses its point',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 850));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var pointReads = 0;
      final adapter = _LoanPointAdapter((r) {
        if (r.path == _linkedPoint(1, 2)) {
          if (++pointReads == 1) return (404, null);
          return (200, {..._loan(2), 'returnedOn': '2028-03-01'});
        }
        if (r.path == _linked(1)) return (200, [_loan(2)]);
        return _standard(r);
      });
      await openLibrary(tester, adapter);
      await tapList(tester, 'Linked library loans');
      await tapList(tester, 'Linked child 1');
      expect(find.text('Status: On loan'), findsOneWidget);
      await tapList(tester, 'Check this loan');
      expect(pointReads, 1);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Synthetic loan 2'), findsNothing);
      expect(find.text('No library loans are listed.'), findsNothing);
      expect(find.text('This exact loan could not be verified.'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _linked(1)), hasLength(1));

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(pointReads, 2);
      expect(find.textContaining('Return recorded:'), findsOneWidget);
      expect(find.text('Recorded status: On loan'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path.startsWith(_loans)).map(
          (r) => r.path,
        ),
        [_linked(1), _linkedPoint(1, 2), _linkedPoint(1, 2)],
      );
      expect(
        adapter.requests.where((r) => r.path == _linkedPoint(1, 2)).every(
          (r) => r.queryParameters.isEmpty && !r.followRedirects,
        ),
        isTrue,
      );
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'own-loan 404 on refresh hides stale rows without revealing an empty history',
    (tester) async {
      var removed = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == _loans && removed ? (404, null) : _standard(r),
      );
      await openLibrary(tester, adapter);
      await tapList(tester, 'My library loans');
      expect(find.text('Synthetic loan 1'), findsOneWidget);
      removed = true;
      await tapList(tester, 'Refresh library loans');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Synthetic loan 1'), findsNothing);
      expect(find.text('No library loans are listed.'), findsNothing);
    },
  );

  testWidgets(
    'locking the app cancels an outstanding exact child history and clears selection',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _linked(1) ? pending.future : _standard(r),
      );
      await openLibrary(tester, adapter);
      await tapList(tester, 'Linked library loans');
      await tapList(tester, 'Linked child 1', settle: false);
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final old = adapter.requests.last;
      expect(old.path, _linked(1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, [_loan(1)]));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Synthetic loan 1'), findsNothing);
      expect(find.text('Linked child 1'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path.startsWith(_loans)),
        hasLength(1),
      );
    },
  );
}
