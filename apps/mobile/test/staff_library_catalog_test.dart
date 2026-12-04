import 'dart:convert';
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
import 'package:material_ui/material_ui.dart' show Scrollable;

import 'my_children_test.dart' show activeMember, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _books = '/api/v1/schools/$schoolId/library/books';
const _member = '/api/v1/schools/$schoolId/my-library/capability';
const _review = 'Review staff book register';
const _reviewCopies = 'Review this book’s physical copies';
final _staff = {...activeMember, 'permissions': ['library.read']};
final _manage = {...activeMember, 'permissions': ['library.manage']};
final _circulation = {...activeMember, 'permissions': ['library.loans.read']};
final _other = {...otherMember, 'permissions': ['library.read']};

String _id(int n) => '78154ecd-9735-49e3-a92f-${n.toString().padLeft(12, '0')}';
String _detail(int n) => '$_books/${_id(n)}';
String _copies(int n) => '${_detail(n)}/copies';

Map<String, Object?> _book(int n, {int revision = 3}) => {
  'id': _id(n),
  'title': 'Synthetic staff title $n',
  'author': 'Example Author',
  'isbn': '9780132350884',
  'state': n == 2 ? 'ARCHIVED' : 'DRAFT',
  'revision': revision,
  'activeCopies': 2,
  'availableCopies': 1,
};

Map<String, Object?> _copy(int n) => {
  'id': _id(n),
  'accessionCode': 'COPY-$n',
  'status': n == 31 ? 'RETIRED' : 'ACTIVE',
  'revision': 1,
};

class _PartialCopies extends DirectoryAdapter {
  _PartialCopies(this.status, super.reply);
  final int status;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (request.path != _copies(1)) return super.fetch(request, data, cancel);
    requests.add(request);
    return ResponseBody.fromString(
      jsonEncode([_copy(31)]),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        'content-range': ['bytes 0-30/512'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final read = SchoolMembership.fromJson(_staff);
  final writeGrant = SchoolMembership.fromJson(_manage);
  final forbidden = failure(DirectoryFailureKind.forbidden);
  final invalid = failure(DirectoryFailureKind.invalidResponse);

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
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

  test('staff-only inventory, deliberate exact title and book-bound cursor', () async {
    var grants = _staff;
    final adapter = DirectoryAdapter((request) => switch (request.path) {
      membershipPath => (200, [grants, _other]),
      _books => (200, [_book(1), _book(2)]),
      _ when request.path == _detail(1) => (200, _book(1)),
      _ when request.path == _copies(1) && request.queryParameters['after'] == _id(46) =>
        (200, [_copy(47)]),
      _ when request.path == _copies(1) =>
        (200, List.generate(16, (index) => _copy(index + 31))),
      _ => (404, null),
    });
    await signIn(adapter);
    for (final actor in [activeMember, _circulation]) {
      await expectLater(
        directory.staffLibraryBooks(SchoolMembership.fromJson(actor), cancel: CancelToken()),
        forbidden,
      );
    }
    expect(adapter.requests, isEmpty);

    final catalog = await directory.staffLibraryBooks(read, cancel: CancelToken());
    final first = catalog.rows.first;
    expect(catalog.rows.map((book) => book.state), [
      StaffCatalogBookState.draft,
      StaffCatalogBookState.archived,
    ]);
    expect(adapter.requests.map((r) => r.path), [membershipPath, _books, membershipPath]);
    final selected = await directory.staffLibraryBook(read, first, cancel: CancelToken());
    expect(selected.title, 'Synthetic staff title 1');
    expect(adapter.requests.where((r) => r.path.endsWith('/copies')), isEmpty);

    final before = adapter.requests.length;
    final copies = await directory.staffLibraryCopyPage(read, selected, cancel: CancelToken());
    expect(copies.rows.first.accession, 'COPY-31');
    expect(copies.rows.first.retired, isTrue);
    expect(adapter.requests.skip(before).map((r) => r.path), [
      membershipPath, _detail(1), _copies(1), _detail(1), membershipPath,
    ]);
    final count = adapter.requests.length;
    await expectLater(
      directory.staffLibraryCopyPage(read, catalog.rows.last, after: copies.next, cancel: CancelToken()),
      forbidden,
    );
    await expectLater(
      directory.staffLibraryBook(SchoolMembership.fromJson(_other), selected, cancel: CancelToken()),
      forbidden,
    );
    expect(adapter.requests, hasLength(count));
    final next = await directory.staffLibraryCopyPage(read, selected, after: copies.next, cancel: CancelToken());
    expect(next.rows.single.accession, 'COPY-47');
    expect(next.next, isNull);
    expect(adapter.requests[count + 2].queryParameters, {'limit': 16, 'after': _id(46)});

    grants = _manage;
    expect((await directory.staffLibraryBooks(writeGrant, cancel: CancelToken())).rows, hasLength(2));
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

  for (final failureMode in ['revoked', 'module-off', 'changed-book', 'wrong-book']) {
    test('$failureMode prevents exposing copied rows', () async {
      var copiesObserved = false;
      final adapter = DirectoryAdapter((request) {
        final path = request.path;
        if (path == membershipPath) {
          return (200, [copiesObserved && failureMode == 'revoked' ? activeMember : _staff]);
        }
        if (path == _books) return (200, [_book(1)]);
        if (path == _copies(1)) {
          copiesObserved = true;
          return (200, [_copy(31)]);
        }
        if (path == _detail(1)) {
          if (failureMode == 'wrong-book') return (200, _book(2));
          if (copiesObserved && failureMode == 'module-off') return (403, null);
          return (200, _book(1, revision: copiesObserved && failureMode == 'changed-book' ? 4 : 3));
        }
        return (404, null);
      });
      await signIn(adapter);
      final book = (await directory.staffLibraryBooks(read, cancel: CancelToken())).rows.single;
      await expectLater(
        directory.staffLibraryCopyPage(read, book, cancel: CancelToken()),
        forbidden,
      );
      expect(copiesObserved, failureMode != 'wrong-book');
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    });
  }

  for (final status in [200, 206]) {
    test('ranged $status never proves a private physical copy page', () async {
      final adapter = _PartialCopies(status, (request) => switch (request.path) {
        membershipPath => (200, [_staff]),
        _books => (200, [_book(1)]),
        _ when request.path == _detail(1) => (200, _book(1)),
        _ => (404, null),
      });
      await signIn(adapter);
      final book = (await directory.staffLibraryBooks(read, cancel: CancelToken())).rows.single;
      await expectLater(
        directory.staffLibraryCopyPage(read, book, cancel: CancelToken()),
        invalid,
      );
      expect(adapter.requests.last.path, _copies(1));
    });
  }

  for (final allowed in [false, true]) {
    testWidgets('small-screen Library keeps member entry and scrollable staff pages: $allowed', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var staffRevoked = false;
      final adapter = DirectoryAdapter((request) => switch (request.path) {
        membershipPath => (200, [allowed && !staffRevoked ? _staff : activeMember]),
        _member => (200, {'enabled': true}),
        _books when request.queryParameters['after'] == _id(16) =>
          (200, [_book(17)]),
        _books => (200, List.generate(16, (index) => _book(index + 1))),
        _ when request.path == _detail(17) => (200, _book(17)),
        _ when request.path == _copies(17) &&
               request.queryParameters['after'] == _id(46) =>
          (200, [_copy(47)]),
        _ when request.path == _copies(17) =>
          (200, List.generate(16, (index) => _copy(index + 31))),
        _ => (404, null),
      });
      await signIn(adapter);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          workspaceProvider.overrideWithValue(
            WorkspaceRuntime(
              session,
              directory,
              libraryNavigation: LibraryNavigationCapabilityGateway(dio, session),
            ),
          ),
        ],
        child: const EduverseApp(initialLocation: '/workspace'),
      ));
      await tester.pumpAndSettle();

      Future<void> tap(String label) async {
        final item = find.text(label).hitTestable();
        await tester.scrollUntilVisible(
          item, 130, maxScrolls: 100, scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      await tap('Oak Grove');
      await tap('Library catalog');
      expect(tester.takeException(), isNull);
      expect(find.text('Search or browse catalog'), findsOneWidget);
      final memberChecks = adapter.requests.where((r) => r.path == _member);
      expect(
        memberChecks.map((r) => r.responseType),
        containsAll([ResponseType.stream, ResponseType.json]),
      );
      expect(
        memberChecks.every((r) => r.headers['Cache-Control'] == 'no-store'),
        isTrue,
      );
      expect(adapter.requests.where((r) => r.path.startsWith(_books)), isEmpty);
      expect(find.text(_review), allowed ? findsOneWidget : findsNothing);
      if (allowed) {
        await tap(_review);
        expect(tester.takeException(), isNull);
        expect(find.text('Synthetic staff title 1').hitTestable(), findsOneWidget);
        expect(find.text('Next page').hitTestable(), findsNothing);
        await tap('Next page');
        expect(
          adapter.requests.where((r) => r.path == _books).last.queryParameters,
          {'limit': 16, 'after': _id(16)},
        );
        await tap('Synthetic staff title 17');
        expect(find.text('Synthetic staff title 17'), findsOneWidget);
        expect(find.text('COPY-31'), findsNothing);
        expect(adapter.requests.where((r) => r.path.endsWith('/copies')), isEmpty);
        await tap(_reviewCopies);
        expect(tester.takeException(), isNull);
        expect(find.text('COPY-31').hitTestable(), findsOneWidget);
        expect(find.text('Retired'), findsOneWidget);
        expect(find.text('Next page').hitTestable(), findsNothing);
        await tap('Next page');
        expect(find.text('COPY-47').hitTestable(), findsOneWidget);
        expect(find.text('COPY-31'), findsNothing);
        expect(
          adapter.requests.where((r) => r.path == _copies(17)).last.queryParameters,
          {'limit': 16, 'after': _id(46)},
        );
        expect(
          adapter.requests.where((r) => r.path.endsWith('/copies')).map((r) => r.path),
          [_copies(17), _copies(17)],
        );
        expect(find.text('Available copies'), findsNothing);
        expect(find.text('Check out'), findsNothing);
        await tap('Back to exact book');
        expect(find.text('COPY-47'), findsNothing);
        expect(find.text('Synthetic staff title 17'), findsOneWidget);

        final beforeBack = adapter.requests.length;
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        final restored = adapter.requests.skip(beforeBack).toList();
        expect(restored.first.path, membershipPath);
        expect(restored.singleWhere((r) => r.path == _books).queryParameters, {
          'limit': 16,
          'after': _id(16),
        });
        expect(find.text('Synthetic staff title 17'), findsOneWidget);
        expect(find.text('Synthetic staff title 1'), findsNothing);
        expect(find.text('Search or browse catalog'), findsNothing);

        await tap('Synthetic staff title 17');
        staffRevoked = true;
        final beforeRevokedBack = adapter.requests.length;
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(adapter.requests.skip(beforeRevokedBack).map((r) => r.path), [
          membershipPath,
        ]);
        expect(find.text('Access no longer available'), findsOneWidget);
        expect(find.text('Synthetic staff title 17'), findsNothing);
        expect(find.text('Search or browse catalog'), findsNothing);
        expect(tester.takeException(), isNull);
      }
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    });
  }
}
