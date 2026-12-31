import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show AppLifecycleState, Size;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/library_navigation_capability.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scrollable, SizedBox, TextField;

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

const _inventoryRoot = '/api/v1/schools/$schoolId/library/inventory-summary';
const _inventoryCheck = 'Check school library inventory counts';
const _inventoryHeading = 'Whole-school library inventory counts';
const _inventoryUnavailable = 'Library inventory counts could not be verified.';
const _summaryWire =
    '{"draftTitles":0,"publishedTitles":24,"archivedTitles":1,'
    '"activeCopies":9223372036854775807,"retiredCopies":8}';

ResponseBody _inventoryBody({
  String raw = _summaryWire,
  int code = 200,
  bool ranged = false,
  String? cache = 'no-store',
  String media = 'application/json',
}) => ResponseBody.fromString(
  raw,
  code,
  headers: {
    'content-type': [media],
    if (cache != null) 'cache-control': [cache],
    if (ranged) 'content-range': ['bytes 0-11/12'],
  },
);

class _StaffInventoryWire extends DirectoryAdapter {
  _StaffInventoryWire({this.grant = 'library.read'})
    : super((_) => (404, null));

  final String grant;
  bool granted = true;
  FutureOr<ResponseBody> Function()? onInventory;
  int summaryReads = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    if (request.path == _inventoryRoot && request.method == 'GET') {
      summaryReads++;
      return onInventory == null ? _inventoryBody() : await onInventory!();
    }
    final body = switch (request.path) {
      membershipPath => [
        granted
            ? {
                ..._staff,
                'permissions': [grant],
              }
            : activeMember,
        _other,
      ],
      _member => {'enabled': true},
      _books when request.queryParameters['search'] == 'Synthetic staff title 2' => [_book(2)],
      _books when request.queryParameters['state'] == 'ARCHIVED' => [_book(2)],
      _books when request.queryParameters['after'] == _id(16) => [_book(17)],
      _books => List.generate(16, (index) => _book(index + 1)),
      _ => null,
    };
    return _inventoryBody(
      raw: jsonEncode(body),
      code: body == null ? 404 : 200,
    );
  }
}

const _accessionAction = 'Check a known accession in this book';
const _accessionSubmit = 'Verify exact accession record';
const _accessionUnknown = 'No exact accession record could be verified.';
const _accessionActive = 'Active inventory record.';
const _accessionRetired = 'Retired permanently in the inventory.';
const _accCode = 'STACK.17-42';

ResponseBody _accessionBody({
  int book = 2,
  String accession = _accCode,
  String status = 'ACTIVE',
  int statusCode = 200,
  bool ranged = false,
  String? cache = 'no-store',
  String? raw,
}) => _inventoryBody(
  raw:
      raw ??
      jsonEncode({
        'bookId': _id(book),
        'accessionCode': accession,
        'status': status,
        'revision': 3,
      }),
  code: statusCode,
  ranged: ranged,
  cache: cache,
);

class _StaffAccessionWire extends _StaffInventoryWire {
  _StaffAccessionWire({super.grant});

  FutureOr<ResponseBody> Function()? accessionReply;
  Future<ResponseBody>? nextMembership;
  int lookupReads = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (request.method == 'GET' &&
        (request.path == _detail(1) || request.path == _detail(2))) {
      requests.add(request);
      return _inventoryBody(
        raw: jsonEncode(_book(request.path == _detail(1) ? 1 : 2)),
      );
    }
    if (request.method == 'GET' &&
        request.path == membershipPath &&
        nextMembership != null) {
      requests.add(request);
      final pending = nextMembership!;
      nextMembership = null;
      return await pending;
    }
    if (request.method == 'POST' && request.path == '${_copies(2)}/lookup') {
      requests.add(request);
      lookupReads++;
      return await (accessionReply?.call() ?? _accessionBody());
    }
    return super.fetch(request, data, cancel);
  }
}


const _retireEntry = 'Review retirement for COPY-47';
const _retireKnown = 'Check retirement for COPY-47';
const _retireConfirm = 'Confirm permanent retirement';
const _retireObserved = 'This exact copy is currently recorded as retired.';
const _retireConfirmed =
    'The server confirmed permanent retirement of this copy.';
const _retireUnknown = 'The exact retirement could not be verified.';

class _StaffRetirementWire extends _StaffAccessionWire {
  _StaffRetirementWire({super.grant = 'library.manage'});

  bool recorded = false;
  bool revokeOnLookup = false;
  FutureOr<ResponseBody> Function()? retireReply;
  int retirementWrites = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (request.method == 'GET' && request.path == _copies(2)) {
      requests.add(request);
      return _inventoryBody(raw: jsonEncode([_copy(31), _copy(47)]));
    }
    if (request.method == 'POST' && request.path == '${_copies(2)}/lookup') {
      requests.add(request);
      expect(request.data, {'accessionCode': 'COPY-47'});
      if (revokeOnLookup) granted = false;
      return _inventoryBody(
        raw: jsonEncode({
          'bookId': _id(2),
          'accessionCode': 'COPY-47',
          'status': recorded ? 'RETIRED' : 'ACTIVE',
          'revision': recorded ? 2 : 1,
        }),
      );
    }
    if (request.method == 'PUT' &&
        request.path == '${_copies(2)}/${_id(47)}/retire') {
      requests.add(request);
      retirementWrites++;
      return await (retireReply?.call() ?? retirementReceipt());
    }
    return super.fetch(request, data, cancel);
  }

  ResponseBody retirementReceipt({int copy = 47, bool ranged = false}) =>
      _inventoryBody(
        raw: jsonEncode({
          'id': _id(copy),
          'accessionCode': 'COPY-47',
          'status': 'RETIRED',
          'revision': 2,
        }),
        ranged: ranged,
      );
}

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

const _loanRoot = '/api/v1/schools/$schoolId/library/loans';
String _pointerFor(int book, int copy) => '${_copies(book)}/${_id(copy)}/current-loan';
String _exactLoan(int loan) => '$_loanRoot/${_id(loan)}';
final _dualStaff = {...activeMember, 'permissions': ['library.read', 'library.loans.read']};

Map<String, Object?> _copyLoan(int loan, int book, int copy) => {
  'id': _id(loan),
  'bookId': _id(book),
  'copyId': _id(copy),
  'studentId': _id(7),
  'title': 'Synthetic staff title $book',
  'accessionCode': 'COPY-$copy',
  'studentName': 'Synthetic exact borrower',
  'issuedOn': '2026-11-01',
  'dueOn': '2026-12-01',
  'returnedOn': null,
};

class _PrivateCopyLoan extends DirectoryAdapter {
  _PrivateCopyLoan(super.reply);
  int pointerStatus = 200;
  String? pointerBody;
  bool ranged = false;
  bool private = true;
  Map<String, Object?>? detail;
  void Function()? onPointer;
  void Function()? onDetail;
  void Function(RequestOptions)? beforePrivateDispatch;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (request.path != _pointerFor(1, 47) && request.path != _exactLoan(70)) {
      final before = beforePrivateDispatch;
      if (before != null) {
        before(request);
        if (request.path.startsWith(_loanRoot) ||
            request.path.endsWith('/loan-capabilities') ||
            request.path == membershipPath) {
          requests.add(request);
          final (status, body) = await reply(request);
          return ResponseBody.fromString(
            body == null ? '' : jsonEncode(body),
            status,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
              'cache-control': ['no-store'],
            },
          );
        }
      }
      return super.fetch(request, data, cancel);
    }
    requests.add(request);
    expect(request.method, 'GET');
    final pointer = request.path == _pointerFor(1, 47);
    if (pointer) {
      onPointer?.call();
    } else {
      onDetail?.call();
    }
    return ResponseBody.fromString(
      pointer ? pointerBody ?? jsonEncode({'loanId': _id(70)}) :
        jsonEncode(detail ?? _copyLoan(70, 1, 47)),
      pointer ? pointerStatus : 200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        if (private) 'cache-control': ['no-store'],
        if (pointer && ranged) 'content-range': ['bytes 0-19/200'],
      },
    );
  }
}

const _holdAction = 'View this book’s reservation queue';
const _holdGrant = 'library_reservations.staff.read';
const _holdManage = 'library_reservations.staff.manage';
const _holdCapability =
    '/api/v1/schools/$schoolId/library/reservation-capabilities';
String _holdQueue(int book) => '${_detail(book)}/reservations';
final _holdActor = {
  ..._staff,
  'permissions': ['library.read', _holdGrant],
};
final _holdManageOnly = {
  ..._staff,
  'permissions': ['library.read', _holdManage],
};

Map<String, Object?> _publishedBook(int n) => {
  ..._book(n),
  'state': 'PUBLISHED',
};
Map<String, Object?> _holdRow(int n) => {
  'id': _id(1000 + n),
  'studentId': _id(2000 + n),
  'cursor': n * 2,
  'position': n,
  'state': n <= 3 ? 'READY' : 'WAITING',
  'expiresOn': '2028-02-29',
  'revision': 0,
};

class _HoldQueueWire extends DirectoryAdapter {
  _HoldQueueWire() : super((_) => (404, null));
  bool manageOnly = false, queueGranted = true, archived = false;
  bool revokeAfterRows = false, archiveAfterRows = false;
  bool revokeOnPostReadBook = false;
  String mode = 'normal';
  Completer<void>? pendingQueue;
  List<RequestOptions> get reads =>
      requests.where((r) => r.path == _holdQueue(1)).toList();

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    final path = request.path;
    var status = 200;
    final Object? body;
    if (path == membershipPath) {
      body = [manageOnly ? _holdManageOnly : _holdActor];
    } else if (path == _member) {
      body = {'enabled': true};
    } else if (path == _books) {
      body = [_publishedBook(1), _publishedBook(2)];
    } else if (path == _detail(1)) {
      if (revokeOnPostReadBook && reads.isNotEmpty) queueGranted = false;
      body = {..._publishedBook(1), if (archived) 'state': 'ARCHIVED'};
    } else if (path == _detail(2)) {
      body = _publishedBook(2);
    } else if (path == _holdCapability) {
      body = {'canRead': queueGranted && !manageOnly, 'canManage': manageOnly};
    } else if (path == _holdQueue(1)) {
      await pendingQueue?.future;
      final after = request.queryParameters['after'];
      body = switch (mode) {
        'empty' => [],
        'borrower-lookahead' => [
          ...List.generate(20, (i) => _holdRow(i + 1)),
          {..._holdRow(21), 'studentId': _holdRow(20)['studentId']},
        ],
        'wrong-position' => [_holdRow(2)],
        'wrong-state' => [
          {..._holdRow(1), 'state': 'WAITING'},
          _holdRow(2),
        ],
        _ =>
          after == 40
              ? [_holdRow(21)]
              : List.generate(21, (i) => _holdRow(i + 1)),
      };
      status = mode == 'partial' ? 206 : 200;
      if (revokeAfterRows) queueGranted = false;
      if (archiveAfterRows) archived = true;
    } else {
      status = 404;
      body = null;
    }
    return ResponseBody.fromString(
      body == null ? '' : jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        if (!(path == _holdQueue(1) && mode == 'cacheable'))
          'cache-control': ['no-store'],
        if (path == _holdQueue(1) && mode == 'ranged')
          'content-range': ['bytes 0-15/256'],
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

  Future<void> queueTap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      145,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> openInventoryRegister(
    WidgetTester tester,
    _StaffInventoryWire api, {
    bool openRegister = true,
  }) async {
    await signIn(api);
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
    await queueTap(tester, 'Oak Grove');
    await queueTap(tester, 'Library catalog');
    expect(find.text(_inventoryCheck), findsNothing);
    expect(api.summaryReads, 0);
    if (openRegister) {
      await queueTap(tester, _review);
      expect(api.summaryReads, 0);
    }
  }

  testWidgets(
    'authorized library staff can explicitly check whole-school counts without changing their catalogue page',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 680);
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final api = _StaffInventoryWire();
      await openInventoryRegister(tester, api);
      expect(find.text(_inventoryCheck), findsOneWidget);
      await queueTap(tester, 'Next page');
      expect(find.text('Synthetic staff title 17'), findsOneWidget);
      api.requests.clear();
      await queueTap(tester, _inventoryCheck);
      expect(find.text(_inventoryHeading), findsOneWidget);
      expect(find.text('Draft titles: 0'), findsOneWidget);
      expect(find.text('Published titles: 24'), findsOneWidget);
      expect(find.text('Archived titles: 1'), findsOneWidget);
      expect(
        find.text('Active copy records: 9223372036854775807'),
        findsOneWidget,
      );
      expect(find.text('Retired copies: 8'), findsOneWidget);
      expect(
        find.textContaining('not necessarily available to borrow'),
        findsOneWidget,
      );
      expect(api.requests.map((r) => (r.method, r.path)), [
        ('GET', membershipPath),
        ('GET', _inventoryRoot),
        ('GET', membershipPath),
      ]);
      final request = api.requests[1];
      expect(request.headers['Cache-Control'], 'no-store');
      expect(request.followRedirects, isFalse);
      expect(request.queryParameters, isEmpty);
      expect(request.data, isNull);
      final before = api.requests.length;
      await queueTap(tester, 'Hide inventory counts');
      expect(find.text(_inventoryHeading), findsNothing);
      expect(find.text('Synthetic staff title 17'), findsOneWidget);
      expect(find.text('Synthetic staff title 1'), findsNothing);
      expect(api.requests.length, before);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('staff title state filter restarts the native register at its first page', (tester) async {
    final api = _StaffInventoryWire();
    await openInventoryRegister(tester, api);
    await queueTap(tester, 'Next page');
    expect(find.text('Synthetic staff title 17'), findsOneWidget);
    api.requests.clear();
    await tester.tap(find.text('Title state: All'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Only archived titles'));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic staff title 2'), findsOneWidget);
    expect(find.text('Synthetic staff title 17'), findsNothing);
    expect(api.requests.where((r) => r.path == _books).single.queryParameters,
        {'limit': 16, 'state': 'ARCHIVED'});
    api.requests.clear();
    await tester.tap(find.text('Title state: Archived'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All title states'));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic staff title 1'), findsOneWidget);
    expect(api.requests.where((r) => r.path == _books).single.queryParameters,
        {'limit': 16});
    expect(api.requests.every((r) => r.method == 'GET'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unchanged blank title search and title state preserve the current staff register page', (tester) async {
    final api = _StaffInventoryWire();
    await openInventoryRegister(tester, api);
    await queueTap(tester, 'Next page');
    expect(find.text('Synthetic staff title 17'), findsOneWidget);
    api.requests.clear();
    await tester.tap(find.text('Find staff titles'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Search staff register'));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic staff title 17'), findsOneWidget);
    expect(find.text('Synthetic staff title 1'), findsNothing);
    expect(api.requests.where((r) => r.path == _books), isEmpty);
    await tester.tap(find.text('Find staff titles'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear title search'));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic staff title 17'), findsOneWidget);
    expect(api.requests.where((r) => r.path == _books), isEmpty);
    await tester.tap(find.text('Title state: All'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All title states'));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic staff title 17'), findsOneWidget);
    expect(api.requests.where((r) => r.path == _books), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('staff title search restarts the register and composes with the selected state', (tester) async {
    final api = _StaffInventoryWire();
    await openInventoryRegister(tester, api);
    await queueTap(tester, 'Next page');
    expect(find.text('Synthetic staff title 17'), findsOneWidget);
    api.requests.clear();
    await tester.tap(find.text('Find staff titles'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byWidgetPredicate((widget) => widget is TextField && widget.decoration?.labelText == 'Staff title, author or ISBN'), 'Synthetic staff title 2');
    await tester.tap(find.text('Search staff register'));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic staff title 2'), findsOneWidget);
    expect(find.text('Synthetic staff title 17'), findsNothing);
    expect(api.requests.where((r) => r.path == _books).single.queryParameters,
        {'limit': 16, 'search': 'Synthetic staff title 2'});
    api.requests.clear();
    await tester.tap(find.text('Title state: All'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Only archived titles'));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic staff title 2'), findsOneWidget);
    expect(api.requests.where((r) => r.path == _books).single.queryParameters,
        {'limit': 16, 'state': 'ARCHIVED', 'search': 'Synthetic staff title 2'});
    api.requests.clear();
    await tester.tap(find.text('Change title search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear title search'));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic staff title 2'), findsOneWidget);
    expect(api.requests.where((r) => r.path == _books).single.queryParameters,
        {'limit': 16, 'state': 'ARCHIVED'});
    expect(api.requests.every((r) => r.method == 'GET'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a circulation-only actor cannot open the staff inventory', (
    tester,
  ) async {
    final api = _StaffInventoryWire(grant: 'library.loans.read');
    await openInventoryRegister(tester, api, openRegister: false);
    expect(find.text(_review), findsNothing);
    expect(find.text(_inventoryCheck), findsNothing);
    expect(api.summaryReads, 0);
  });

  testWidgets(
    'existing library.manage can check the same read-only complete counts',
    (tester) async {
      final api = _StaffInventoryWire(grant: 'library.manage');
      await openInventoryRegister(tester, api);
      await queueTap(tester, _inventoryCheck);
      expect(find.text(_inventoryHeading), findsOneWidget);
      expect(api.summaryReads, 1);
      expect(api.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'unverified envelopes remove previous counts and permit only manual fresh retry',
    (tester) async {
      final api = _StaffInventoryWire();
      await openInventoryRegister(tester, api);
      await queueTap(tester, _inventoryCheck);
      expect(find.text('Draft titles: 0'), findsOneWidget);
      final controls = <ResponseBody Function()>[
        () => _inventoryBody(code: 206),
        () => _inventoryBody(ranged: true),
        () => _inventoryBody(cache: null),
        () => _inventoryBody(cache: 'public, no-store'),
        () => _inventoryBody(media: 'application/json, text/plain'),
        () => _inventoryBody(
          raw: _summaryWire.replaceFirst('"draftTitles":0', '"draftTitles":-1'),
        ),
        () => _inventoryBody(
          raw: _summaryWire.replaceFirst(
            '9223372036854775807',
            '9223372036854775808',
          ),
        ),
        () => _inventoryBody(
          raw: _summaryWire.replaceFirst(
            '"retiredCopies":8',
            '"borrower":"SYNTHETIC-CANARY"',
          ),
        ),
        () => _inventoryBody(
          raw: _summaryWire.replaceFirst(
            '"retiredCopies":8',
            r'"retiredCopi\u0065s":9,"retiredCopies":8',
          ),
        ),
        () => _inventoryBody(raw: '${' ' * 1025}$_summaryWire'),
      ];
      for (var i = 0; i < controls.length; i++) {
        api.onInventory = controls[i];
        api.requests.clear();
        await queueTap(
          tester,
          i == 0 ? 'Refresh inventory counts' : 'Check inventory counts again',
        );
        expect(
          find.text(_inventoryUnavailable),
          findsOneWidget,
          reason: 'case $i',
        );
        expect(find.text('Draft titles: 0'), findsNothing);
        expect(find.text(_inventoryHeading), findsNothing);
        expect(find.textContaining('SYNTHETIC-CANARY'), findsNothing);
        expect(api.requests.map((r) => (r.method, r.path)), [
          ('GET', membershipPath),
          ('GET', _inventoryRoot),
        ]);
      }
      api.onInventory = null;
      await queueTap(tester, 'Check inventory counts again');
      expect(find.text('Draft titles: 0'), findsOneWidget);
    },
  );

  for (final phase in ['before', 'after', 'module']) {
    testWidgets(
      'inventory counts never appear after losing current exact scope: $phase',
      (tester) async {
        final api = _StaffInventoryWire();
        await openInventoryRegister(tester, api);
        api.requests.clear();
        if (phase == 'before') api.granted = false;
        api.onInventory = () {
          if (phase == 'after') api.granted = false;
          return _inventoryBody(code: phase == 'module' ? 403 : 200);
        };
        await queueTap(tester, _inventoryCheck);
        expect(find.text(_inventoryUnavailable), findsOneWidget);
        expect(find.text(_inventoryHeading), findsNothing);
        expect(find.text('Draft titles: 0'), findsNothing);
        // The other school still has library.read. It is never borrowed for this school.
        expect(api.requests.map((r) => (r.method, r.path)), [
          ('GET', membershipPath),
          if (phase != 'before') ('GET', _inventoryRoot),
          if (phase == 'after') ('GET', membershipPath),
        ]);
      },
    );
  }

  for (final ranged in [true, false]) {
    testWidgets(
      'invalid inventory clears while response stream cleanup is still pending: $ranged',
      (tester) async {
        final api = _StaffInventoryWire();
        await openInventoryRegister(tester, api);
        await queueTap(tester, _inventoryCheck);
        expect(find.text('Draft titles: 0'), findsOneWidget);

        final release = Completer<void>();
        final body = StreamController<Uint8List>(
          onCancel: () => release.future,
        );
        api.onInventory = () => ResponseBody(
          body.stream,
          200,
          headers: {
            'content-type': ['application/json'],
            'cache-control': ['no-store'],
            if (ranged) 'content-range': ['bytes 0-11/12'],
          },
        );
        try {
          await queueTap(tester, 'Refresh inventory counts', settle: false);
          // A ranged envelope must fail without consuming any body. A valid
          // envelope with an over-limit chunk must fail without waiting for
          // the test stream's deliberately delayed onCancel to complete.
          if (!ranged) body.add(Uint8List(1025));
          for (
            var i = 0;
            i < 30 && find.text(_inventoryUnavailable).evaluate().isEmpty;
            i++
          ) {
            await tester.pump(const Duration(milliseconds: 20));
          }
          expect(release.isCompleted, isFalse);
          expect(find.text(_inventoryUnavailable), findsOneWidget);
          expect(find.text('Draft titles: 0'), findsNothing);
          final attempt = api.requests.last;
          expect(attempt.path, _inventoryRoot);
          expect(attempt.cancelToken?.isCancelled, isTrue);
        } finally {
          release.complete();
          unawaited(body.close());
        }
        await tester.pumpAndSettle();
        api.onInventory = null;
        await queueTap(tester, 'Check inventory counts again');
        expect(find.text('Draft titles: 0'), findsOneWidget);
      },
    );
  }

  for (final relock in [true, false]) {
    testWidgets(
      'pending library inventory is discarded on ${relock ? 'relock' : 'hide'}',
      (tester) async {
        final api = _StaffInventoryWire();
        await openInventoryRegister(tester, api);
        final response = Completer<ResponseBody>();
        api.onInventory = () => response.future;
        await queueTap(tester, _inventoryCheck, settle: false);
        for (var i = 0; i < 30 && api.summaryReads == 0; i++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(api.summaryReads, 1);
        final request = api.requests.last;
        expect(request.path, _inventoryRoot);
        if (relock) {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          await tester.pump();
        } else {
          await queueTap(tester, 'Hide inventory counts');
        }
        expect(request.cancelToken?.isCancelled, isTrue);
        final before = api.requests.length;
        response.complete(_inventoryBody());
        await tester.pumpAndSettle();
        expect(api.requests.length, before);
        if (relock) {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pumpAndSettle();
        } else {
          expect(find.text(_inventoryCheck), findsOneWidget);
        }
        expect(find.text(_inventoryHeading), findsNothing);
        expect(api.summaryReads, 1);
      },
    );
  }

  Future<void> submitAccession(
    WidgetTester tester, {
    String input = _accCode,
    bool settle = true,
  }) async {
    final field = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.labelText == 'Known copy accession',
    );
    if (field.hitTestable().evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        field.hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
    }
    expect(tester.widget<TextField>(field).obscureText, isTrue);
    await tester.enterText(field, input);
    await tester.pumpAndSettle();
    await queueTap(tester, _accessionSubmit, settle: settle);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
  }

  testWidgets(
    'catalogue clerk explicitly checks a known accession on the exact archived book',
    (tester) async {
      final api = _StaffAccessionWire();
      await openInventoryRegister(tester, api);
      await queueTap(tester, 'Synthetic staff title 2');
      expect(find.text(_reviewCopies), findsOneWidget);
      expect(api.lookupReads, 0);
      api.requests.clear();
      expect(find.text(_accessionAction), findsOneWidget);
      await queueTap(tester, _accessionAction);
      expect(api.requests, isEmpty);
      for (final invalid in ['ß-1', '-COPY', 'A' * 41, 'B' * 129]) {
        await submitAccession(tester, input: invalid);
        expect(api.requests, isEmpty);
      }
      await submitAccession(tester, input: ' stack.17-42 ');
      expect(find.text(_accessionActive), findsOneWidget);
      expect(find.textContaining(_accCode), findsNothing);
      expect(api.requests.map((r) => (r.method, r.path)), [
        ('GET', membershipPath),
        ('POST', '${_copies(2)}/lookup'),
        ('GET', membershipPath),
      ]);
      final point = api.requests[1];
      expect(point.queryParameters, isEmpty);
      expect(point.data, {'accessionCode': _accCode});
      expect(point.followRedirects, isFalse);
      expect(point.headers['Cache-Control'], 'no-store');

      api.accessionReply = () => _accessionBody(status: 'RETIRED');
      await submitAccession(tester);
      expect(find.text(_accessionActive), findsNothing);
      expect(find.text(_accessionRetired), findsOneWidget);
      expect(api.lookupReads, 2);
      await queueTap(tester, 'Close accession check');
      expect(find.text(_accessionRetired), findsNothing);
      expect(find.text(_reviewCopies), findsOneWidget);
      expect(api.lookupReads, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'invalid and unrelated accession point data clears the snapshot without scanning',
    (tester) async {
      final api = _StaffAccessionWire(grant: 'library.manage');
      await openInventoryRegister(tester, api);
      await queueTap(tester, 'Synthetic staff title 2');
      await queueTap(tester, _accessionAction);
      await submitAccession(tester);
      expect(find.text(_accessionActive), findsOneWidget);
      for (final control in <ResponseBody Function()>[
        () => _accessionBody(book: 9),
        () => _accessionBody(accession: 'UNRELATED-ACCESSION'),
        () => _accessionBody(statusCode: 404),
        () => _accessionBody(statusCode: 206),
        () => _accessionBody(ranged: true),
        () => _accessionBody(cache: 'public, no-store'),
        () => _accessionBody(cache: null),
        () => _accessionBody(raw: '${' ' * 1025}{}'),
        () => _accessionBody(
          raw:
              '{"bookId":"${_id(2)}","accessionCode":"$_accCode",'
              '"status":"ACTIVE","status":"RETIRED","revision":3}',
        ),
        () => _accessionBody(
          raw:
              '{"bookId":"${_id(2)}","accessionCode":"$_accCode",'
              '"status":"ACTIVE","revision":3,"lendable":true}',
        ),
        () => _accessionBody(
          raw:
              '{"bookId":"${_id(2)}","accessionCode":"$_accCode",'
              '"status":"ACTIVE","revision":-1}',
        ),
        () => ResponseBody.fromBytes(
          [0x7b, 0xff, 0x7d],
          200,
          headers: {
            'content-type': ['application/json; charset=UTF-8'],
            'cache-control': ['no-store'],
          },
        ),
      ]) {
        api.accessionReply = control;
        api.requests.clear();
        await submitAccession(tester);
        expect(find.text(_accessionUnknown), findsOneWidget);
        expect(find.text(_accessionActive), findsNothing);
        expect(find.text(_accessionRetired), findsNothing);
        expect(find.textContaining('UNRELATED-ACCESSION'), findsNothing);
        expect(api.requests.map((r) => (r.method, r.path)), [
          ('GET', membershipPath),
          ('POST', '${_copies(2)}/lookup'),
        ]);
      }
      api.accessionReply = null;
      await submitAccession(tester);
      expect(find.text(_accessionActive), findsOneWidget);
    },
  );

  for (final mode in ['before', 'after', 'relock']) {
    testWidgets('exact accession loses current scope safely: $mode', (
      tester,
    ) async {
      final api = _StaffAccessionWire();
      await openInventoryRegister(tester, api);
      await queueTap(tester, 'Synthetic staff title 2');
      await queueTap(tester, _accessionAction);
      api.requests.clear();
      if (mode == 'before') api.granted = false;
      if (mode == 'after') {
        api.accessionReply = () {
          api.granted = false;
          return _accessionBody();
        };
      }
      if (mode == 'relock') {
        final pending = Completer<ResponseBody>();
        api.accessionReply = () => pending.future;
        await submitAccession(tester, settle: false);
        for (var i = 0; i < 30 && api.lookupReads == 0; i++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(api.lookupReads, 1);
        final point = api.requests.last;
        expect(point.path, '${_copies(2)}/lookup');
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        expect(point.cancelToken?.isCancelled, isTrue);
        pending.complete(_accessionBody());
        await tester.pumpAndSettle();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(api.lookupReads, 1);
      } else {
        await submitAccession(tester);
        expect(api.lookupReads, mode == 'after' ? 1 : 0);
        expect(find.text(_accessionUnknown), findsOneWidget);
      }
      expect(find.text(_accessionActive), findsNothing);
      expect(find.text(_accessionRetired), findsNothing);
      expect(find.textContaining(_accCode), findsNothing);
    });
  }

  testWidgets(
    'accession deadline is absolute without waiting for stream cancellation',
    (tester) async {
      final api = _StaffAccessionWire();
      final cleanup = Completer<void>();
      final body = StreamController<Uint8List>(onCancel: () => cleanup.future);
      addTearDown(() {
        cleanup.complete();
        unawaited(body.close());
      });
      api.accessionReply = () => ResponseBody(
        body.stream,
        200,
        headers: {
          'content-type': ['application/json'],
          'cache-control': ['no-store'],
        },
      );
      await openInventoryRegister(tester, api);
      await queueTap(tester, 'Synthetic staff title 2');
      await queueTap(tester, _accessionAction);
      api.requests.clear();
      await submitAccession(tester, settle: false);
      for (var i = 0; i < 30 && api.lookupReads == 0; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(api.lookupReads, 1);
      final point = api.requests.last;
      expect(point.path, '${_copies(2)}/lookup');
      body.add(Uint8List.fromList([0x7b]));
      await tester.pump(const Duration(seconds: 8));
      body.add(Uint8List.fromList([0x20]));
      await tester.pump();
      expect(find.text('Checking the exact accession record…'), findsOneWidget);
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();
      expect(point.cancelToken?.isCancelled, isTrue);
      expect(cleanup.isCompleted, isFalse);
      expect(find.text(_accessionUnknown), findsOneWidget);
      expect(find.text(_accessionActive), findsNothing);
      expect(api.requests.map((r) => r.path), [
        membershipPath,
        '${_copies(2)}/lookup',
      ]);
      api.accessionReply = () => _accessionBody(status: 'RETIRED');
      await submitAccession(tester);
      expect(find.text(_accessionRetired), findsOneWidget);
      expect(api.lookupReads, 2);
    },
  );

  testWidgets(
    'expired final accession grant cannot replace the next exact check',
    (tester) async {
      final api = _StaffAccessionWire();
      final lateGrant = Completer<ResponseBody>();
      api.accessionReply = () {
        api.nextMembership = lateGrant.future;
        return _accessionBody();
      };
      await openInventoryRegister(tester, api);
      await queueTap(tester, 'Synthetic staff title 2');
      await queueTap(tester, _accessionAction);
      api.requests.clear();
      await submitAccession(tester, settle: false);
      for (var i = 0; i < 30 && api.requests.length < 3; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(api.requests.map((r) => (r.method, r.path)), [
        ('GET', membershipPath),
        ('POST', '${_copies(2)}/lookup'),
        ('GET', membershipPath),
      ]);
      final expired = api.requests.last;
      expect(expired.cancelToken?.isCancelled, isFalse);
      expect(find.text(_accessionActive), findsNothing);

      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(expired.cancelToken?.isCancelled, isTrue);
      expect(find.text(_accessionUnknown), findsOneWidget);
      expect(find.text(_accessionActive), findsNothing);
      expect(api.lookupReads, 1);

      api.accessionReply = () => _accessionBody(status: 'RETIRED');
      await submitAccession(tester);
      expect(find.text(_accessionRetired), findsOneWidget);
      expect(api.requests.map((r) => (r.method, r.path)), [
        ('GET', membershipPath),
        ('POST', '${_copies(2)}/lookup'),
        ('GET', membershipPath),
        ('GET', membershipPath),
        ('POST', '${_copies(2)}/lookup'),
        ('GET', membershipPath),
      ]);

      lateGrant.complete(
        _inventoryBody(
          raw: jsonEncode([
            {
              ..._staff,
              'permissions': ['library.read'],
            },
            _other,
          ]),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(_accessionActive), findsNothing);
      expect(find.text(_accessionRetired), findsOneWidget);
      expect(api.lookupReads, 2);
      expect(api.requests.length, 6);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'leaving a book drops its pending accession and selects no other',
    (tester) async {
      final api = _StaffAccessionWire();
      final pending = Completer<ResponseBody>();
      api.accessionReply = () => pending.future;
      await openInventoryRegister(tester, api);
      await queueTap(tester, 'Synthetic staff title 2');
      await queueTap(tester, _accessionAction);
      await submitAccession(tester, settle: false);
      for (var i = 0; i < 30 && api.lookupReads == 0; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(api.lookupReads, 1);
      final point = api.requests.last;
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(point.cancelToken?.isCancelled, isTrue);
      await queueTap(tester, 'Synthetic staff title 1');
      expect(find.text(_reviewCopies), findsOneWidget);
      pending.complete(_accessionBody());
      await tester.pumpAndSettle();
      expect(find.text(_accessionActive), findsNothing);
      expect(find.text(_accessionRetired), findsNothing);
      expect(find.textContaining(_accCode), findsNothing);
      expect(
        api.requests.where((r) => r.path.endsWith('/lookup')).single.path,
        '${_copies(2)}/lookup',
      );
    },
  );


  Future<void> openCopyForRetirement(
    WidgetTester tester,
    _StaffRetirementWire api,
  ) async {
    final previousWrites = api.retirementWrites;
    await openInventoryRegister(tester, api);
    await queueTap(tester, 'Synthetic staff title 2');
    await queueTap(tester, _reviewCopies);
    expect(find.text('COPY-47'), findsOneWidget);
    expect(find.text('Review retirement for COPY-31'), findsNothing);
    expect(api.retirementWrites, previousWrites);
    api.requests.clear();
  }

  testWidgets('manager reviews and retires the exact current copy once', (
    tester,
  ) async {
    final api = _StaffRetirementWire();
    await openCopyForRetirement(tester, api);
    expect(find.text(_retireEntry), findsOneWidget);
    await queueTap(tester, _retireEntry);
    expect(find.textContaining('Retirement is permanent'), findsOneWidget);
    expect(api.requests, isEmpty);
    await queueTap(tester, 'Cancel retirement review');
    expect(api.retirementWrites, 0);
    await queueTap(tester, _retireEntry);
    api.requests.clear();
    await queueTap(tester, _retireConfirm);
    expect(find.text(_retireConfirmed), findsOneWidget);
    expect(find.text(_retireObserved), findsNothing);
    expect(find.text(_retireConfirm), findsNothing);
    expect(api.requests.map((r) => (r.method, r.path)), [
      ('GET', membershipPath),
      ('POST', '${_copies(2)}/lookup'),
      ('GET', membershipPath),
      ('PUT', '${_copies(2)}/${_id(47)}/retire'),
      ('GET', membershipPath),
    ]);
    final write = api.requests[3];
    expect(write.data, {'expectedRevision': 1});
    expect(write.queryParameters, isEmpty);
    expect(write.followRedirects, isFalse);
    expect(write.headers['Cache-Control'], 'no-store');
    expect(api.retirementWrites, 1);
  });

  for (final shape in ['missing', 'wrong', 'range']) {
    testWidgets('unverified $shape retirement can only be observed later', (
      tester,
    ) async {
      final api = _StaffRetirementWire()
        ..retireReply = () => _inventoryBody(raw: '{}', code: 503);
      if (shape == 'wrong') {
        api.retireReply = () => api.retirementReceipt(copy: 48);
      }
      if (shape == 'range') {
        api.retireReply = () => api.retirementReceipt(ranged: true);
      }
      await openCopyForRetirement(tester, api);
      await queueTap(tester, _retireEntry);
      await queueTap(tester, _retireConfirm);
      expect(find.text(_retireUnknown), findsOneWidget);
      expect(find.text(_retireConfirmed), findsNothing);
      expect(find.text(_retireObserved), findsNothing);
      expect(find.text(_retireConfirm), findsNothing);
      expect(api.retirementWrites, 1);
      await queueTap(tester, 'Back to physical copies');
      await queueTap(tester, _retireKnown);
      api.requests.clear();
      api.recorded = true;
      await queueTap(tester, 'Check recorded retirement');
      expect(api.requests.map((r) => (r.method, r.path)), [
        ('GET', membershipPath),
        ('POST', '${_copies(2)}/lookup'),
        ('GET', membershipPath),
      ]);
      expect(find.text(_retireObserved), findsOneWidget);
      expect(find.text(_retireConfirmed), findsNothing);
      expect(api.retirementWrites, 1);
    });
  }

  for (final mode in ['read only', 'revoked', 'stale', 'denied', 'open loan']) {
    testWidgets('physical copy retirement fails closed: $mode', (tester) async {
      final api = _StaffRetirementWire(
        grant: mode == 'read only' ? 'library.read' : 'library.manage',
      );
      await openCopyForRetirement(tester, api);
      if (mode == 'read only') {
        expect(find.text(_retireEntry), findsNothing);
        expect(api.requests, isEmpty);
      } else {
        await queueTap(tester, _retireEntry);
        api.revokeOnLookup = mode == 'revoked';
        api.recorded = mode == 'stale';
        if (mode == 'denied') {
          api.retireReply = () => _inventoryBody(raw: '{}', code: 403);
        }
        if (mode == 'open loan') {
          api.retireReply = () => _inventoryBody(raw: '{}', code: 409);
        }
        await queueTap(tester, _retireConfirm);
        expect(find.text(_retireUnknown), findsOneWidget);
        expect(find.text(_retireConfirmed), findsNothing);
        expect(find.text(_retireConfirm), findsNothing);
        if (mode == 'open loan') {
          await queueTap(tester, 'Check recorded retirement');
          expect(find.text(_retireObserved), findsNothing);
          expect(find.text(_retireUnknown), findsOneWidget);
        } else {
          expect(find.text('Check recorded retirement'), findsNothing);
        }
      }
      expect(
        api.retirementWrites,
        mode == 'denied' || mode == 'open loan' ? 1 : 0,
      );
    });
  }

  testWidgets(
    'a new authenticated generation cannot observe a prior retirement attempt',
    (tester) async {
      final api = _StaffRetirementWire()
        ..retireReply = () => _inventoryBody(raw: '{}', code: 503);
      await openCopyForRetirement(tester, api);
      await queueTap(tester, _retireEntry);
      await queueTap(tester, _retireConfirm);
      expect(find.text(_retireUnknown), findsOneWidget);
      expect(api.retirementWrites, 1);
      final generation = session.generation;

      await tester.pumpWidget(const SizedBox.shrink());
      await session.signOut();
      await openCopyForRetirement(tester, api);
      expect(session.generation, greaterThan(generation));
      expect(find.text(_retireEntry), findsOneWidget);
      expect(find.text(_retireKnown), findsNothing);
      expect(find.text(_retireUnknown), findsNothing);
      expect(api.requests, isEmpty);
      expect(api.retirementWrites, 1);
    },
  );

  testWidgets('relocking hides late copy retirement acknowledgment', (
    tester,
  ) async {
    final api = _StaffRetirementWire();
    final receipt = Completer<ResponseBody>();
    api.retireReply = () => receipt.future;
    await openCopyForRetirement(tester, api);
    await queueTap(tester, _retireEntry);
    await queueTap(tester, _retireConfirm, settle: false);
    for (var i = 0; i < 30 && api.retirementWrites == 0; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(api.retirementWrites, 1);
    final write = api.requests.last;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(write.cancelToken?.isCancelled, isTrue);
    receipt.complete(api.retirementReceipt());
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(_retireConfirmed), findsNothing);
    expect(find.text(_retireObserved), findsNothing);
    expect(api.retirementWrites, 1);
  });

  Future<void> openKnownQueueBook(
    WidgetTester tester,
    _HoldQueueWire fixture,
  ) async {
    await signIn(fixture);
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
    await queueTap(tester, 'Oak Grove');
    await queueTap(tester, 'Library catalog');
    await queueTap(tester, _review);
    await queueTap(tester, 'Synthetic staff title 1');
  }

  testWidgets(
    'authorized published-book hold queue is explicit private and read-only',
    (tester) async {
      final fixture = _HoldQueueWire();
      await openKnownQueueBook(tester, fixture);
      expect(find.text(_reviewCopies), findsOneWidget);
      expect(find.text(_holdAction), findsOneWidget);
      expect(fixture.reads, isEmpty);
      await queueTap(tester, _holdAction);
      expect(find.text('Current reservation queue'), findsOneWidget);
      expect(find.text('Position 1 · Ready'), findsOneWidget);
      expect(find.text('Position 21 · Waiting'), findsNothing);
      expect(find.text(_id(1001)), findsNothing);
      expect(find.text(_id(2001)), findsNothing);
      expect(find.textContaining('Borrower'), findsNothing);
      expect(fixture.reads.single.queryParameters, {'limit': 21});
      fixture.mode = 'ranged';
      await queueTap(tester, 'Next page');
      expect(
        find.text('This reservation queue could not be verified'),
        findsOneWidget,
      );
      expect(find.text('Position 1 · Ready'), findsNothing);
      expect(
        find.text('No eligible live reservations on this page.'),
        findsNothing,
      );
      fixture.mode = 'normal';
      await queueTap(tester, 'Try again');
      expect(find.text('Position 21 · Waiting'), findsOneWidget);
      expect(fixture.reads.skip(1).map((r) => r.queryParameters), [
        {'limit': 21, 'after': 40},
        {'limit': 21, 'after': 40},
      ]);
      await queueTap(tester, 'Back to exact book');
      expect(find.text(_reviewCopies), findsOneWidget);
      expect(fixture.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets('a manage-only reservation role never opens the queue', (
    tester,
  ) async {
    final fixture = _HoldQueueWire()..manageOnly = true;
    await openKnownQueueBook(tester, fixture);
    expect(find.text(_reviewCopies), findsOneWidget);
    expect(find.text(_holdAction), findsNothing);
    expect(
      fixture.requests.where(
        (r) => r.path == _holdCapability || r.path == _holdQueue(1),
      ),
      isEmpty,
    );
  });

  for (final deniedBy in [
    'revoke',
    'archive',
    'revoke during catalogue proof',
  ]) {
    testWidgets(
      'late $deniedBy conceals all queue positions and does not show empty',
      (tester) async {
        final fixture = _HoldQueueWire()
          ..revokeAfterRows = deniedBy == 'revoke'
          ..archiveAfterRows = deniedBy == 'archive'
          ..revokeOnPostReadBook = deniedBy == 'revoke during catalogue proof';
        await openKnownQueueBook(tester, fixture);
        await queueTap(tester, _holdAction);
        expect(find.text('Access no longer available'), findsOneWidget);
        expect(find.text('Current reservation queue'), findsNothing);
        expect(find.text('Position 1 · Ready'), findsNothing);
        expect(
          find.text('No eligible live reservations on this page.'),
          findsNothing,
        );
        expect(fixture.reads, hasLength(1));
      },
    );
  }

  test('cursor is opaque and bound to one title; malformed lookahead does not pass', () async {
    final fixture = _HoldQueueWire();
    final actor = SchoolMembership.fromJson(_holdActor);
    await signIn(fixture);
    final books = (await directory.staffLibraryBooks(
      actor,
      cancel: CancelToken(),
    )).rows;
    final first = await directory.staffReservationQueue(
      actor,
      books.first,
      cancel: CancelToken(),
    );
    expect(first.statuses, hasLength(20));
    expect(first.statuses.first.position, 1);
    expect(first.statuses.first.ready, isTrue);
    expect(first.statuses[3].ready, isFalse);
    expect(first.next, isNotNull);
    final count = fixture.requests.length;
    await expectLater(
      directory.staffReservationQueue(
        actor,
        books.last,
        after: first.next,
        cancel: CancelToken(),
      ),
      forbidden,
    );
    expect(fixture.requests, hasLength(count));
    for (final mode in [
      'borrower-lookahead',
      'wrong-position',
      'wrong-state',
      'partial',
      'ranged',
      'cacheable',
    ]) {
      fixture.mode = mode;
      await expectLater(
        directory.staffReservationQueue(
          actor,
          books.first,
          cancel: CancelToken(),
        ),
        invalid,
      );
      expect(fixture.reads.last.cancelToken?.isCancelled, isTrue);
    }
    fixture.mode = 'empty';
    final empty = await directory.staffReservationQueue(
      actor,
      books.first,
      cancel: CancelToken(),
    );
    expect(empty.statuses, isEmpty);
    expect(empty.next, isNull);
  });

  testWidgets(
    'relock cancels the exact hold queue read and drops its late rows',
    (tester) async {
      final pending = Completer<void>();
      final fixture = _HoldQueueWire()..pendingQueue = pending;
      await openKnownQueueBook(tester, fixture);
      await queueTap(tester, _holdAction, settle: false);
      for (var i = 0; i < 45 && fixture.reads.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final read = fixture.reads.single;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(read.cancelToken?.isCancelled, isTrue);
      pending.complete();
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Current reservation queue'), findsNothing);
      expect(find.text('Position 1 · Ready'), findsNothing);
      expect(fixture.reads, hasLength(1));
    },
  );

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

  test('copy discovery and separately opened current loan are exact private read-only operations', () async {
    var grants = _dualStaff;
    final actor = SchoolMembership.fromJson(_dualStaff);
    final adapter = _PrivateCopyLoan((request) => switch (request.path) {
      membershipPath => (200, [grants, _other]),
      _books => (200, [_book(1), _book(2)]),
      _ when request.path == _detail(1) => (200, _book(1)),
      _ when request.path == _copies(1) => (200, [_copy(46), _copy(47)]),
      _ => (404, null),
    });
    await signIn(adapter);
    final catalogue = await directory.staffLibraryBooks(actor, cancel: CancelToken());
    final book = catalogue.rows.first;
    final copies = await directory.staffLibraryCopyPage(actor, book, cancel: CancelToken());
    final copy = copies.rows.last;
    adapter.requests.clear();
    await expectLater(
      directory.checkStaffCatalogCopyLoan(actor, catalogue.rows.last, copy, cancel: CancelToken()),
      forbidden,
    );
    expect(adapter.requests, isEmpty);

    final pointer = await directory.checkStaffCatalogCopyLoan(actor, book, copy, cancel: CancelToken());
    expect(adapter.requests.map((r) => r.path), [membershipPath, _pointerFor(1, 47), membershipPath]);
    adapter.requests.clear();
    final verified = await directory.openStaffCatalogCopyLoan(actor, pointer, cancel: CancelToken());
    expect(verified.accessionCode, 'COPY-47');
    expect(verified.borrower, 'Synthetic exact borrower');
    expect(verified.canReviewReturn, isFalse);
    expect(adapter.requests.map((r) => r.path), [membershipPath, _exactLoan(70), membershipPath]);

    for (final caseValue in <Map<String, Object?>>[
      _copyLoan(71, 1, 47),
      _copyLoan(70, 2, 47),
      _copyLoan(70, 1, 46),
      {..._copyLoan(70, 1, 47), 'returnedOn': '2026-11-07'},
    ]) {
      adapter.detail = caseValue;
      await expectLater(directory.openStaffCatalogCopyLoan(actor, pointer, cancel: CancelToken()), invalid);
    }
    adapter.detail = null;

    for (final problem in ['partial', 'range', 'duplicate', 'cache', 'absent']) {
      adapter.pointerStatus = problem == 'partial' ? 206 : problem == 'absent' ? 404 : 200;
      adapter.ranged = problem == 'range';
      adapter.private = problem != 'cache';
      adapter.pointerBody = problem == 'duplicate'
          ? '{"loanId":"${_id(70)}","loanId":"${_id(71)}"}'
          : null;
      adapter.requests.clear();
      await expectLater(
        directory.checkStaffCatalogCopyLoan(actor, book, copy, cancel: CancelToken()),
        problem == 'absent' ? forbidden : throwsA(isA<DirectoryFailure>()),
      );
      expect(adapter.requests.where((r) => r.path.startsWith(_loanRoot)), isEmpty);
    }
    adapter.pointerStatus = 200;
    adapter.ranged = false;
    adapter.private = true;
    adapter.pointerBody = null;
    adapter.onPointer = () => grants = _staff;
    await expectLater(
      directory.checkStaffCatalogCopyLoan(actor, book, copy, cancel: CancelToken()), forbidden,
    );
    adapter.onPointer = null;
    grants = _dualStaff;
    adapter.onDetail = () => grants = _circulation;
    await expectLater(directory.openStaffCatalogCopyLoan(actor, pointer, cancel: CancelToken()), forbidden);
    adapter.onDetail = null;
    grants = _dualStaff;

    adapter.requests.clear();
    session.suspendProtectedReads();
    await expectLater(
      directory.openStaffCatalogCopyLoan(actor, pointer, cancel: CancelToken()), throwsA(isA<DirectoryFailure>()),
    );
    expect(adapter.requests, isEmpty);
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

  testWidgets('a staff copy checks then opens private loan details with no return action', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final adapter = _PrivateCopyLoan((request) => switch (request.path) {
      membershipPath => (200, [_dualStaff]),
      _member => (200, {'enabled': true}),
      _books => (200, [_book(1)]),
      _ when request.path == _detail(1) => (200, _book(1)),
      _ when request.path == _copies(1) && request.queryParameters['after'] == _id(46) =>
        (200, [_copy(47)]),
      _ when request.path == _copies(1) =>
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
      if (item.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          item, 130, maxScrolls: 100, scrollable: find.byType(Scrollable).first,
        );
      }
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    await tap('Oak Grove');
    await tap('Library catalog');
    await tap(_review);
    await tap('Synthetic staff title 1');
    await tap(_reviewCopies);
    await tap('Next page');
    expect(find.text('COPY-47').hitTestable(), findsOneWidget);
    expect(adapter.requests.where((r) => r.path.endsWith('/current-loan')), isEmpty);
    expect(adapter.requests.where((r) => r.path.startsWith(_loanRoot)), isEmpty);

    adapter.pointerStatus = 404;
    await tap('Check recorded loan for COPY-47');
    expect(find.text('Recorded loan could not be checked'), findsOneWidget);
    expect(find.text('Open this exact loan record'), findsNothing);
    expect(find.text('Borrower: Synthetic exact borrower'), findsNothing);
    expect(adapter.requests.where((r) => r.path.startsWith(_loanRoot)), isEmpty);
    adapter.pointerStatus = 200;
    await tap('Check again');
    expect(find.text('Recorded loan for this copy'), findsOneWidget);
    expect(find.text('Borrower: Synthetic exact borrower'), findsNothing);
    expect(adapter.requests.where((r) => r.path.startsWith(_loanRoot)), isEmpty);

    await tap('Open this exact loan record');
    expect(find.text('Borrower: Synthetic exact borrower'), findsOneWidget);
    expect(find.text('Accession code: COPY-47'), findsOneWidget);
    expect(find.text('Read-only loan check. No loan was changed.'), findsOneWidget);
    expect(find.text('Review physical return'), findsNothing);
    expect(adapter.requests.where((r) => r.path.startsWith(_loanRoot)).map((r) => r.path), [_exactLoan(70)]);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);

    await tap('Back to physical copies');
    expect(find.text('COPY-47').hitTestable(), findsOneWidget);
    expect(find.text('Borrower: Synthetic exact borrower'), findsNothing);
    expect(adapter.requests.where((r) => r.path.endsWith('/current-loan')), hasLength(2));
    expect(adapter.requests.where((r) => r.path == _copies(1)).last.queryParameters,
      {'limit': 16, 'after': _id(46)});
    await tap('Check recorded loan for COPY-47');
    await tap('Open this exact loan record');
    expect(find.text('Borrower: Synthetic exact borrower'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Borrower: Synthetic exact borrower'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Borrower: Synthetic exact borrower'), findsNothing);
    expect(find.text('Review physical return'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final scenario in [
    'returned',
    'denied',
    'ambiguous',
    'denied-after-send',
  ]) {
    testWidgets(
      'catalogue hands the exact copy loan to circulation: $scenario',
      (tester) async {
        const openInCirculation = 'Open in staff circulation';
        final exact = _exactLoan(70);
        final returnPath = '$exact/return';
        final dualManager = {
          ...activeMember,
          'permissions': ['library.read', 'library.loans.manage'],
        };
        var loseCirculation = false;
        var sent = false;
        var returned = false;
        late final _PrivateCopyLoan adapter;
        adapter = _PrivateCopyLoan(
          (request) => switch (request.path) {
            membershipPath => (200, [loseCirculation ? _staff : dualManager]),
            _member => (200, {'enabled': true}),
            _books => (200, [_book(1)]),
            _loanRoot => (200, [_copyLoan(70, 1, 47)]),
            '/api/v1/schools/$schoolId/library/loan-capabilities' => (
              200,
              {'canIssue': true, 'canRead': true, 'schoolToday': '2026-11-09'},
            ),
            _ when request.path == _detail(1) => (200, _book(1)),
            _ when request.path == _copies(1) => (200, [_copy(47)]),
            _ when request.path == returnPath => (
              scenario == 'ambiguous' ? 503 : 200,
              scenario == 'ambiguous'
                  ? null
                  : {..._copyLoan(70, 1, 47), 'returnedOn': '2026-11-09'},
            ),
            _ => (404, null),
          },
        );
        adapter.onDetail = () {
          if (sent && scenario == 'returned') {
            adapter.detail = {
              ..._copyLoan(70, 1, 47),
              'returnedOn': '2026-11-09',
            };
            returned = true;
          }
        };
        adapter.beforePrivateDispatch = (request) {
          if (request.path == returnPath) {
            expect(request.method, 'PUT');
            expect(request.data, isNull);
            sent = true;
            if (scenario == 'denied-after-send') loseCirculation = true;
          }
        };
        final runtime = WorkspaceRuntime(
          session,
          directory,
          libraryNavigation: LibraryNavigationCapabilityGateway(dio, session),
        );
        await signIn(adapter);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [workspaceProvider.overrideWithValue(runtime)],
            child: const EduverseApp(initialLocation: '/workspace'),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> tap(String text) async {
          final item = find.text(text).hitTestable();
          if (item.evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              item,
              130,
              maxScrolls: 100,
              scrollable: find.byType(Scrollable).first,
            );
          }
          await tester.tap(item);
          await tester.pumpAndSettle();
        }

        for (final label in [
          'Oak Grove',
          'Library catalog',
          _review,
          'Synthetic staff title 1',
          _reviewCopies,
          'Check recorded loan for COPY-47',
          'Open this exact loan record',
        ]) {
          await tap(label);
        }
        expect(find.text('Review physical return'), findsNothing);
        expect(find.text('Accession code: COPY-47'), findsOneWidget);
        expect(adapter.requests.where((r) => r.path == exact), hasLength(1));
        expect(find.text(openInCirculation), findsOneWidget);
        if (scenario == 'denied') loseCirculation = true;

        await tap(openInCirculation);
        expect(adapter.requests.where((r) => r.path == _loanRoot), isEmpty);
        expect(
          adapter.requests.where((r) => r.path.endsWith('/borrowers')),
          isEmpty,
        );
        expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
        if (scenario == 'denied') {
          expect(find.text('Review physical return'), findsNothing);
          expect(find.text('Borrower: Synthetic exact borrower'), findsNothing);
          expect(adapter.requests.where((r) => r.path == exact), hasLength(1));
          return;
        }

        expect(find.text('Staff library circulation'), findsOneWidget);
        expect(find.text('Accession code: COPY-47'), findsOneWidget);
        expect(adapter.requests.where((r) => r.path == exact), hasLength(2));
        await tap('Review physical return');
        expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
        await tap('I have received this physical copy.');
        await tap('Record physical return');
        expect(
          adapter.requests.where((r) => r.method == 'PUT').map((r) => r.path),
          [returnPath],
        );
        if (scenario == 'returned') {
          expect(returned, isTrue);
          expect(find.text('The return is recorded.'), findsOneWidget);
          adapter.pointerStatus = 404;
          await tap('Back to library loan');
          expect(find.text('Review physical return'), findsNothing);
          await tap('Back to this physical copy');
          expect(
            find.text('Recorded loan could not be checked'),
            findsOneWidget,
          );
          expect(find.text('Open this exact loan record'), findsNothing);
          expect(adapter.requests.where((r) => r.path == _loanRoot), isEmpty);
          expect(
            adapter.requests.where((r) => r.method == 'PUT'),
            hasLength(1),
          );
          return;
        }

        if (scenario == 'denied-after-send') {
          expect(
            find.textContaining('earlier request may already be recorded'),
            findsOneWidget,
          );
          expect(find.text('The return is recorded.'), findsNothing);
          expect(find.text('Check exact loan status'), findsNothing);
          expect(find.text('Synthetic exact borrower'), findsNothing);
          loseCirculation = false;
        }
        await tap('Back to library loan');
        await tap('Leave without confirming');
        if (scenario == 'ambiguous') {
          expect(
            find.textContaining('This visit will not send it again.'),
            findsOneWidget,
          );
        } else {
          expect(
            find.text('This exact library loan could not be verified'),
            findsOneWidget,
          );
        }
        for (var i = 0; i < 6; i++) {
          await tester.tap(find.byTooltip('Back'));
          await tester.pumpAndSettle();
        }
        await tap('Staff library circulation');
        await tap('Synthetic staff title 1');
        expect(find.text('Accession code: COPY-47'), findsOneWidget);
        expect(find.text('Review physical return'), findsNothing);
        expect(
          find.textContaining('This visit will not send it again.'),
          findsOneWidget,
        );
        expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
      },
    );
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
        expect(find.text('Check recorded loan for COPY-47'), findsNothing);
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
  test('bounded private inventory stream cannot disclose a former-bearer response', () async {
    final listening = Completer<void>();
    final cancelled = Completer<void>();
    final body = StreamController<Uint8List>(
      onListen: () => listening.complete(),
      onCancel: () { if(!cancelled.isCompleted) cancelled.complete(); },
    );
    final api = _StaffInventoryWire();
    api.onInventory = () => ResponseBody(
      body.stream,200,
      headers: {'content-type':['application/json'],'cache-control':['no-store']},
    );
    await signIn(api);
    final old = await session.access();
    final pending = expectLater(
      directory.staffLibraryInventorySummary(read,cancel:CancelToken()),
      failure(DirectoryFailureKind.signInRequired),
    );
    try {
      await listening.future;
      final first = _summaryWire.substring(0,20);
      body.add(Uint8List.fromList(utf8.encode(first)));
      await Future<void>.delayed(Duration.zero);
      expect((await session.access(rejected:old)).token,'access-refresh');
      body.add(Uint8List.fromList(utf8.encode(_summaryWire.substring(20))));
      // The chunk handler aborts the protected stream before accepting bytes.
      await pending;
      await cancelled.future;
      expect(api.requests.map((r)=>r.path),[membershipPath,_inventoryRoot]);
      expect(api.requests.last.cancelToken?.isCancelled,isTrue);
      expect(api.summaryReads,1);
    } finally {
      await body.close();
    }
    api.onInventory=null;
    final fresh = await directory.staffLibraryInventorySummary(read,cancel:CancelToken());
    expect(fresh.draftTitles,BigInt.zero);
    expect(api.summaryReads,2);
    expect(api.requests.last.headers['Authorization'],'Bearer access-refresh');
  });

}
