import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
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
const _invoices = '/api/v1/schools/$schoolId/my-fee-invoices';
const _firstId = 'a32255c2-b489-4a79-96ee-000000000001';
const _firstPath = '$_invoices/$_firstId';
const _firstRef = 'FEE-00000000000000000000000000000001';
const _line = {
  'label': 'First term',
  'amountMinor': 10001,
  'dueOn': '2028-02-29',
};
final _first = _invoice(1);
final _detail = {
  'invoice': _first,
  'lines': [_line],
};

Map<String, Object?> _invoice(int index) => {
  'id': 'a32255c2-b489-4a79-96ee-${index.toString().padLeft(12, '0')}',
  'reference': 'FEE-${index.toString().padLeft(32, '0')}',
  'studentName': 'Linked child for invoice $index',
  'currency': 'KWD',
  'currencyMinorDigits': 3,
  'issuedAt': '2028-01-12T00:12:11+05:30',
  'totalMinor': 10001,
};

class _InvoiceProofAdapter extends DirectoryAdapter {
  _InvoiceProofAdapter(super.reply);

  bool rangedDetail = false;
  String detailMediaType = 'application/json';
  bool rangedList = false;
  String listMediaType = 'application/json';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final (status, body) = await reply(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [
          switch (options.path) {
            _firstPath => detailMediaType,
            _invoices => listMediaType,
            _ => 'application/json',
          },
        ],
        if (options.path == _firstPath && rangedDetail ||
            options.path == _invoices && rangedList)
          'content-range': ['bytes 0-40/100'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(activeMember);
  final another = SchoolMembership.fromJson(otherMember);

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
    final button = find.text('My children').hitTestable();
    await tester.scrollUntilVisible(button, 130);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<void> openInvoices(
    WidgetTester tester,
    DirectoryAdapter adapter,
  ) async {
    await openChildren(tester, adapter);
    final button = find.text('View family invoices').hitTestable();
    await tester.scrollUntilVisible(button, 130);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  test(
    'issued invoice references cannot identify two different linked rows',
    () async {
      var duplicate = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          childrenPath => (200, [child(1), child(2)]),
          _invoices => (
            200,
            [
              _first,
              if (duplicate)
                {..._invoice(2), 'reference': _firstRef}
              else
                _invoice(2),
            ],
          ),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final family = (await directory.myChildren(school)).familyAccess!;
      expect(
        (await directory.myFeeInvoices(
          school,
          family,
        )).invoices.map((row) => row.studentName),
        ['Linked child for invoice 1', 'Linked child for invoice 2'],
      );
      duplicate = true;
      await expectLater(
        directory.myFeeInvoices(school, family),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(adapter.requests.map((r) => (r.method, r.path)), [
        ('GET', childrenPath),
        ('GET', _invoices),
        ('GET', _invoices),
      ]);
    },
  );

  test(
    'incomplete issued invoice cannot authorize the selected detail or receipt reads',
    () async {
      var status = 200;
      final adapter = _InvoiceProofAdapter(
        (request) => switch (request.path) {
          childrenPath => (200, [child(1)]),
          _invoices => (200, [_first]),
          _firstPath => (status, _detail),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final family = (await directory.myChildren(school)).familyAccess!;
      final issued = (await directory.myFeeInvoices(
        school,
        family,
      )).invoices.single.link;
      final invalid = failure(DirectoryFailureKind.invalidResponse);
      for (final (code, ranged, mediaType) in [
        (206, false, 'application/json'),
        (200, true, 'application/json'),
        (200, false, 'application/problem+json'),
      ]) {
        status = code;
        adapter.rangedDetail = ranged;
        adapter.detailMediaType = mediaType;
        final before = adapter.requests.length;
        await expectLater(
          directory.readMyFeeInvoice(school, family, issued),
          invalid,
        );
        await expectLater(
          directory.myRecordedFeeReceipts(school, family, issued),
          invalid,
        );
        await expectLater(
          directory.checkMyRecordedReceiptReference(
            school,
            family,
            issued,
            'RCPT-00000000000000000000000000000001',
          ),
          invalid,
        );
        expect(
          adapter.requests.skip(before).map((row) => (row.method, row.path)),
          List.filled(3, ('GET', _firstPath)),
        );
      }

      status = 200;
      adapter.detailMediaType = 'application/json; charset=utf-8';
      final result = await directory.readMyFeeInvoice(school, family, issued);
      expect(result.invoice.reference, _firstRef);
      expect(result.formattedAmount(result.lines.single), 'KWD 10.001');
      expect(adapter.requests.last.path, _firstPath);
      expect(adapter.requests.last.headers['Cache-Control'], 'no-store');
      expect(adapter.requests.last.followRedirects, isFalse);
    },
  );

  test(
    'only fetches guardian-scoped invoice GETs with opaque UUID cursor',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          childrenPath => (200, [child(1)]),
          _invoices =>
            r.queryParameters['after'] == null
                ? (200, List.generate(50, (i) => _invoice(i + 1)))
                : (200, [_invoice(51)]),
          _firstPath => (200, _detail),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final family = (await directory.myChildren(school)).familyAccess!;
      final first = await directory.myFeeInvoices(school, family);
      final second = await directory.myFeeInvoices(
        school,
        family,
        after: first.next,
      );
      expect(second.invoices.single.studentName, 'Linked child for invoice 51');
      expect(second.next, isNull);
      final detail = await directory.readMyFeeInvoice(
        school,
        family,
        first.invoices.first.link,
      );
      expect(detail.invoice.reference, _firstRef);
      expect(detail.invoice.issuedAt, DateTime.utc(2028, 1, 11, 18, 42, 11));
      expect(detail.invoice.formattedTotal, 'KWD 10.001');
      expect(detail.formattedAmount(detail.lines.single), 'KWD 10.001');
      expect(detail.lines.single.dueOn, DateTime.utc(2028, 2, 29));
      expect(adapter.requests.map((r) => r.path), [
        childrenPath,
        _invoices,
        _invoices,
        _firstPath,
      ]);
      expect(adapter.requests[2].queryParameters, {
        'limit': 50,
        'after': _invoice(50)['id'],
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
    'capabilities, links and cursors bind to school, directory and lifecycle',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          childrenPath || otherChildrenPath => (200, [child(1)]),
          _invoices => (200, List.generate(50, (i) => _invoice(i + 1))),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final family = (await directory.myChildren(school)).familyAccess!;
      final otherFamily = (await directory.myChildren(another)).familyAccess!;
      final page = await directory.myFeeInvoices(school, family);
      final link = page.invoices.first.link;
      final forbidden = failure(DirectoryFailureKind.forbidden);
      await expectLater(directory.myFeeInvoices(another, family), forbidden);
      await expectLater(
        directory.myFeeInvoices(another, otherFamily, after: page.next),
        forbidden,
      );
      await expectLater(
        directory.readMyFeeInvoice(another, otherFamily, link),
        forbidden,
      );
      await expectLater(
        SchoolDirectory(dio, session).readMyFeeInvoice(school, family, link),
        forbidden,
      );
      session.suspendProtectedReads();
      await expectLater(directory.myFeeInvoices(school, family), forbidden);
      await expectLater(
        directory.readMyFeeInvoice(school, family, link),
        forbidden,
      );
      expect(adapter.requests, hasLength(3));
    },
  );

  test(
    'invalid summary/detail scope, draft data or mismatched lines fail closed',
    () async {
      await signIn();
      dio.httpClientAdapter = DirectoryAdapter((_) => (200, [child(1)]));
      final family = (await directory.myChildren(school)).familyAccess!;
      final invalid = failure(DirectoryFailureKind.invalidResponse);
      for (final rows in [
        [_first, _first],
        [
          {..._first, 'state': 'DRAFT'},
        ],
        [
          {..._first, 'issuedAt': '2028-02-30T00:12:11Z'},
        ],
        [
          {..._first, 'issuedAt': '2028-01-12T00:12:11'},
        ],
        [
          {..._first, 'currencyMinorDigits': 4},
        ],
      ]) {
        dio.httpClientAdapter = DirectoryAdapter((_) => (200, rows));
        await expectLater(directory.myFeeInvoices(school, family), invalid);
      }
      dio.httpClientAdapter = DirectoryAdapter((_) => (200, [_first]));
      final page = await directory.myFeeInvoices(school, family);
      final link = page.invoices.single.link;
      for (final body in [
        {..._detail, 'invoice': _invoice(2)},
        {
          ..._detail,
          'invoice': {..._first, 'issuedAt': '2028-01-12T16:06:07Z'},
        },
        {
          ..._detail,
          'invoice': {..._first, 'currencyMinorDigits': 2},
        },
        {
          ..._detail,
          'lines': [
            {..._line, 'amountMinor': 10000},
          ],
        },
        {
          ..._detail,
          'lines': [
            {..._line, 'dueOn': '2027-02-29'},
          ],
        },
        {..._detail, 'lines': []},
      ]) {
        dio.httpClientAdapter = DirectoryAdapter((_) => (200, body));
        await expectLater(
          directory.readMyFeeInvoice(school, family, link),
          invalid,
        );
      }
    },
  );

  test('guardian invoice list requires a complete JSON response', () async {
    var status = 206;
    Object rows = [_first];
    final adapter = _InvoiceProofAdapter(
      (r) => r.path == childrenPath ? (200, [child(1)]) : (status, rows),
    );
    dio.httpClientAdapter = adapter;
    await signIn();
    final family = (await directory.myChildren(school)).familyAccess!;
    for (final (code, ranged, media) in [
      (206, false, 'application/json'),
      (202, false, 'application/json'),
      (200, true, 'application/json'),
      (200, false, 'application/jsonp'),
    ]) {
      status = code;
      adapter.rangedList = ranged;
      adapter.listMediaType = media;
      await expectLater(
        directory.myFeeInvoices(school, family),
        failure(DirectoryFailureKind.invalidResponse),
      );
    }

    status = 200;
    adapter.rangedList = false;
    adapter.listMediaType = 'application/json; charset=UTF-8';
    expect(
      (await directory.myFeeInvoices(school, family)).invoices.single.reference,
      _firstRef,
    );
    rows = <Object>[];
    final completeEmpty = await directory.myFeeInvoices(school, family);
    expect(completeEmpty.invoices, isEmpty);
    expect(completeEmpty.next, isNull);
    expect(
      adapter.requests
          .where((r) => r.path == _invoices)
          .every(
            (r) =>
                r.method == 'GET' && r.headers['Cache-Control'] == 'no-store',
          ),
      isTrue,
    );
    expect(adapter.requests.where((r) => r.path == _firstPath), isEmpty);
  });

  testWidgets(
    'partial empty invoice page stays unknown and retries its exact cursor',
    (tester) async {
      final after = _invoice(50)['id'];
      var incomplete = true;
      final adapter = _InvoiceProofAdapter(
        (r) => switch (r.path) {
          _memberships => (200, [activeMember]),
          childrenPath => (200, [child(1)]),
          _invoices when r.queryParameters['after'] == null => (
            200,
            List.generate(50, (i) => _invoice(i + 1)),
          ),
          _invoices when r.queryParameters['after'] == after => (
            incomplete ? 206 : 200,
            incomplete ? [] : [_invoice(51)],
          ),
          _ => (404, null),
        },
      );
      await openInvoices(tester, adapter);
      final next = find.text('Next page').hitTestable();
      await tester.scrollUntilVisible(next, 450, maxScrolls: 100);
      await tester.tap(next);
      await tester.pumpAndSettle();

      expect(find.text('No more issued invoices were found.'), findsNothing);
      expect(
        find.text('No issued invoices are shared with this account.'),
        findsNothing,
      );
      expect(find.text('Family invoices could not be loaded'), findsOneWidget);
      expect(find.text('Linked child for invoice 51'), findsNothing);
      expect(find.text('Issued invoice'), findsNothing);
      expect(find.text('View recorded receipts'), findsNothing);

      final before = adapter.requests.length;
      incomplete = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(adapter.requests, hasLength(before + 1));
      expect(adapter.requests.last.path, _invoices);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': after,
      });
      expect(find.text('Linked child for invoice 51'), findsOneWidget);
      expect(find.text('Linked child for invoice 1'), findsNothing);
      expect(find.text('View recorded receipts'), findsNothing);
    },
  );

  testWidgets('staff or families with no active link have no invoice entry', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        _memberships => (
          200,
          [
            {
              ...activeMember,
              'permissions': ['fees.manage'],
            },
          ],
        ),
        childrenPath => (200, []),
        _ => (404, null),
      },
    );
    await openChildren(tester, adapter);
    expect(find.text('View family invoices'), findsNothing);
    expect(adapter.requests.map((r) => r.path), [_memberships, childrenPath]);
  });

  testWidgets(
    'read-only due dates and amounts fit large text; link revocation removes data',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 650);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _memberships => (200, [activeMember]),
          childrenPath => (200, [child(1)]),
          _invoices => (200, [_first]),
          _firstPath when !revoked => (200, _detail),
          _firstPath => (404, null),
          _ => (403, null),
        },
      );
      await openInvoices(tester, adapter);
      await tester.tap(find.text('Linked child for invoice 1'));
      await tester.pumpAndSettle();
      expect(find.text('Issued invoice'), findsOneWidget);
      final amount = find.text('Invoice total: KWD 10.001').hitTestable();
      await tester.scrollUntilVisible(amount, 130);
      final due = find.textContaining('February 29, 2028').hitTestable();
      await tester.scrollUntilVisible(due, 130);
      expect(find.text('First term'), findsOneWidget);
      expect(find.text('Pay'), findsNothing);
      expect(find.text(child(1)['studentId']!), findsNothing);
      expect(find.text(_firstId), findsNothing);
      final refresh = find.text('Refresh invoice').hitTestable();
      await tester.scrollUntilVisible(refresh, -130);
      revoked = true;
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.textContaining(_firstRef), findsNothing);
      expect(find.text('First term'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('leaving an invoice cancels its request and reloads empty list', (
    tester,
  ) async {
    final pending = Completer<(int, Object?)>();
    var listEmpty = false;
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        _memberships => (200, [activeMember]),
        childrenPath => (200, [child(1)]),
        _invoices => (200, listEmpty ? [] : [_first]),
        _firstPath => pending.future,
        _ => (403, null),
      },
    );
    await openInvoices(tester, adapter);
    await tester.tap(find.text('Linked child for invoice 1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    final old = adapter.requests.last;
    expect(old.path, _firstPath);
    listEmpty = true;
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(old.cancelToken?.isCancelled, isTrue);
    pending.complete((200, _detail));
    await tester.pumpAndSettle();
    expect(
      find.text('No issued invoices are shared with this account.'),
      findsOneWidget,
    );
    expect(find.text('First term'), findsNothing);
  });

  testWidgets(
    'unavailable invoice retry keeps the exact detail and Back re-reads the issued list page',
    (tester) async {
      final secondPageInvoice = _invoice(51);
      final selectedPath = '$_invoices/${secondPageInvoice['id']}';
      final cursor = _invoice(50)['id'];
      var unavailable = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _memberships => (200, [activeMember]),
          childrenPath => (200, [child(1)]),
          _invoices when r.queryParameters['after'] == null => (
            200,
            List.generate(50, (i) => _invoice(i + 1)),
          ),
          _invoices when r.queryParameters['after'] == cursor => (
            200,
            [secondPageInvoice],
          ),
          final path when path == selectedPath && !unavailable => (
            200,
            {
              'invoice': secondPageInvoice,
              'lines': [_line],
            },
          ),
          final path when path == selectedPath => (503, null),
          _ => (403, null),
        },
      );
      await openInvoices(tester, adapter);
      final next = find.text('Next page').hitTestable();
      await tester.scrollUntilVisible(next, 450, maxScrolls: 100);
      await tester.tap(next);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Linked child for invoice 51').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Issued invoice'), findsOneWidget);
      expect(find.text('View recorded receipts'), findsOneWidget);

      unavailable = true;
      await tester.tap(find.text('Refresh invoice').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Family invoice could not be loaded'), findsOneWidget);
      expect(find.text('View recorded receipts'), findsNothing);
      expect(find.text('First term'), findsNothing);
      expect(
        find.textContaining(secondPageInvoice['reference'] as String),
        findsNothing,
      );

      var before = adapter.requests.length;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(adapter.requests, hasLength(before + 1));
      expect(adapter.requests.last.path, selectedPath);
      expect(adapter.requests.last.method, 'GET');
      expect(adapter.requests.last.headers['Cache-Control'], 'no-store');
      expect(find.text('View recorded receipts'), findsNothing);

      before = adapter.requests.length;
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(adapter.requests, hasLength(before + 1));
      expect(adapter.requests.last.path, _invoices);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': cursor,
      });
      expect(find.text('Linked child for invoice 51'), findsOneWidget);
      expect(find.text('Linked child for invoice 1'), findsNothing);

      // Leaving invoices retires the cursor; reopening begins at page one.
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      final reopen = find.text('View family invoices').hitTestable();
      await tester.scrollUntilVisible(reopen, 130);
      await tester.tap(reopen);
      await tester.pumpAndSettle();
      expect(adapter.requests.last.path, _invoices);
      expect(adapter.requests.last.queryParameters, {'limit': 50});
      expect(find.text('Linked child for invoice 1'), findsOneWidget);
      expect(
        adapter.requests.every((request) => request.method == 'GET'),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
