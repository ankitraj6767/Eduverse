import 'dart:async';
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
    show AppLifecycleState, Scrollable, TextField;

import 'my_children_test.dart' show activeMember, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _catalog = '/api/v1/schools/$schoolId/my-library';
const _capability = '$_catalog/capability';
const _isbn = '9780451524935';
const _enabled = {'enabled': true};

Map<String, Object?> _book(int index) => {
  'cursor': 'a14dc7a0-8904-4e49-b30a-${index.toString().padLeft(12, '0')}',
  'title': 'Synthetic library book $index',
  'author': index == 1 ? 'Synthetic author' : null,
  'isbn': index == 1 ? _isbn : null,
  'activeCopies': index == 1 ? 2 : 0,
};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [activeMember]),
  _capability => (200, _enabled),
  _catalog => (200, [_book(1)]),
  _ => (404, null),
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(activeMember);
  final search = LibraryCatalogSearch.tryParse('  Book%_ + पाठ  ')!;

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
      115,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> openCatalog(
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
    'search preserves literal symbols and rejects formatting or overlong input',
    () {
      expect(LibraryCatalogSearch.tryParse('  ')!.isEmpty, isTrue);
      expect(LibraryCatalogSearch.tryParse('a' * 80), isNotNull);
      expect(LibraryCatalogSearch.tryParse('a' * 81), isNull);
      expect(LibraryCatalogSearch.tryParse('😀' * 41), isNull);
      expect(LibraryCatalogSearch.tryParse('ab\u202ecd'), isNull);
      expect(LibraryCatalogSearch.tryParse('ab\ncd'), isNull);
      expect(search.isEmpty, isFalse);
    },
  );

  test(
    'explicit literal search uses exact opaque GET cursor and capability for every page',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _catalog
            ? (
                200,
                r.queryParameters['after'] == null
                    ? List.generate(50, (i) => _book(i + 1))
                    : [_book(51)],
              )
            : _standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.libraryCatalogAccess(school);
      expect(adapter.requests.map((r) => r.path), [_capability]);
      final first = await directory.memberLibraryCatalog(
        school,
        access,
        search,
      );
      expect(first.books.first.isbn, _isbn);
      expect(first.books.first.activeCopies, 2);
      final second = await directory.memberLibraryCatalog(
        school,
        access,
        search,
        after: first.next,
      );
      expect(second.books.single.author, isNull);
      expect(second.books.single.isbn, isNull);
      expect(second.books.single.activeCopies, 0);
      expect(second.next, isNull);
      expect(adapter.requests.map((r) => r.path), [
        _capability,
        _capability,
        _catalog,
        _capability,
        _catalog,
      ]);
      expect(
        adapter.requests.every((r) => r.method == 'GET' && !r.followRedirects),
        isTrue,
      );
      expect(adapter.requests.last.headers['Cache-Control'], 'no-store');
      expect(adapter.requests[2].queryParameters, {
        'limit': 50,
        'search': 'Book%_ + पाठ',
      });
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'search': 'Book%_ + पाठ',
        'after': _book(50)['cursor'],
      });
    },
  );

  test(
    'disabled membership, scope and query changes cannot reuse a page or probe schools',
    () async {
      var disabled = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _capability when disabled => (403, null),
          _catalog => (200, List.generate(50, (i) => _book(i + 1))),
          _ => _standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final access = await directory.libraryCatalogAccess(school);
      final first = await directory.memberLibraryCatalog(
        school,
        access,
        search,
      );
      final deny = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.memberLibraryCatalog(
          school,
          access,
          LibraryCatalogSearch.tryParse('')!,
          after: first.next,
        ),
        deny,
      );
      await expectLater(
        directory.memberLibraryCatalog(
          SchoolMembership.fromJson(otherMember),
          access,
          search,
          after: first.next,
        ),
        deny,
      );
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).memberLibraryCatalog(school, access, search, after: first.next),
        deny,
      );
      disabled = true;
      await expectLater(
        directory.memberLibraryCatalog(
          school,
          access,
          search,
          after: first.next,
        ),
        deny,
      );
      session.suspendProtectedReads();
      await expectLater(
        directory.memberLibraryCatalog(school, access, search),
        deny,
      );
      expect(adapter.requests.map((r) => r.path), [
        _capability,
        _capability,
        _catalog,
        _capability,
      ]);
    },
  );

  test(
    'catalog rejects malformed, hidden draft, negative and out-of-order records',
    () async {
      dio.httpClientAdapter = DirectoryAdapter(_standard);
      await signIn();
      final access = await directory.libraryCatalogAccess(school);
      for (final result in [
        [_book(1), _book(1)],
        [_book(2), _book(1)],
        [
          {..._book(1), 'cursor': 'other'},
        ],
        [
          {..._book(1), 'title': 'One\u202eTwo'},
        ],
        [
          {..._book(1), 'isbn': 'bad ISBN'},
        ],
        [
          {..._book(1), 'activeCopies': -1},
        ],
        [
          {..._book(1), 'activeCopies': 1.5},
        ],
        [
          {..._book(1), 'state': 'DRAFT'},
        ],
        List.generate(51, (i) => _book(i + 1)),
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _catalog ? (200, result) : _standard(r),
        );
        await expectLater(
          directory.memberLibraryCatalog(school, access, search),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      for (final payload in [
        {'enabled': false},
        {'enabled': 'yes'},
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _capability ? (200, payload) : _standard(r),
        );
        await expectLater(
          directory.libraryCatalogAccess(school),
          failure(
            payload['enabled'] == false
                ? DirectoryFailureKind.forbidden
                : DirectoryFailureKind.invalidResponse,
          ),
        );
      }
    },
  );

  testWidgets(
    'narrow screen awaits explicit search, renders allowed metadata, and ignores staff fields',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 680);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final adapter = DirectoryAdapter(
        (r) => r.path == _catalog
            ? (
                200,
                [
                  {
                    ..._book(1),
                    'accessionCode': 'PRIVATE-ASSET',
                    'loans': 'PRIVATE-LOANS',
                  },
                ],
              )
            : _standard(r),
      );
      await openCatalog(tester, adapter);
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        _capability, // Dashboard navigation only.
        _capability, // Feature reproof after explicit entry.
      ]);
      await tester.enterText(find.byType(TextField), 'Book\u202e');
      await tapList(tester, 'Search or browse catalog');
      expect(find.textContaining('without hidden formatting'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _catalog), isEmpty);
      await tester.enterText(find.byType(TextField), 'Book%_');
      await tester.pumpAndSettle();
      expect(adapter.requests.where((r) => r.path == _catalog), isEmpty);
      await tapList(tester, 'Search or browse catalog');
      await tester.scrollUntilVisible(
        find.text('Active copies: 2').hitTestable(),
        100,
      );
      expect(find.text('Synthetic library book 1'), findsOneWidget);
      expect(find.text('Author: Synthetic author'), findsOneWidget);
      expect(find.text('ISBN: $_isbn'), findsOneWidget);
      expect(find.text('PRIVATE-ASSET'), findsNothing);
      expect(find.text('PRIVATE-LOANS'), findsNothing);
      expect(find.text(_book(1)['cursor']! as String), findsNothing);
      expect(find.text('Borrow'), findsNothing);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'search': 'Book%_',
      });
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'empty browse omits keyword and disabled refresh hides previously displayed books',
    (tester) async {
      var mode = 0;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _catalog when mode == 1 => (200, []),
          _capability when mode == 2 => (403, null),
          _ => _standard(r),
        },
      );
      await openCatalog(tester, adapter);
      await tapList(tester, 'Search or browse catalog');
      expect(find.text('Synthetic library book 1'), findsOneWidget);
      expect(adapter.requests.last.queryParameters, {'limit': 50});
      mode = 1;
      await tapList(tester, 'Refresh catalog');
      expect(find.text('No published books are listed.'), findsOneWidget);
      expect(find.text('Synthetic library book 1'), findsNothing);
      mode = 2;
      await tapList(tester, 'Refresh catalog');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('No published books are listed.'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _catalog), hasLength(2));
    },
  );

  testWidgets(
    'leaving results cancels late book rows and a fresh query starts without cursor',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path != _catalog
            ? _standard(r)
            : r.queryParameters['search'] == 'Old'
            ? pending.future
            : (200, []),
      );
      await openCatalog(tester, adapter);
      await tester.enterText(find.byType(TextField), 'Old');
      await tapList(tester, 'Search or browse catalog', settle: false);
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final old = adapter.requests.last;
      expect(old.path, _catalog);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      await tester.enterText(find.byType(TextField), 'New');
      await tapList(tester, 'Search or browse catalog');
      pending.complete((200, [_book(1)]));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic library book 1'), findsNothing);
      expect(
        find.text('No published books match this search.'),
        findsOneWidget,
      );
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'search': 'New',
      });
    },
  );

  testWidgets(
    'app lock cancels outstanding catalog and discards the search draft',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _catalog ? pending.future : _standard(r),
      );
      await openCatalog(tester, adapter);
      await tester.enterText(find.byType(TextField), 'Private search');
      await tapList(tester, 'Search or browse catalog', settle: false);
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final old = adapter.requests.last;
      expect(old.path, _catalog);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, [_book(1)]));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Synthetic library book 1'), findsNothing);
      expect(find.text('Private search'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(adapter.requests.where((r) => r.path == _catalog), hasLength(1));
    },
  );
}
