import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/fee_currency.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Card, Scrollable, TextField;

import 'my_children_test.dart'
    show activeMember, child, childrenPath, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _invoices = '/api/v1/schools/$schoolId/my-fee-invoices';
const _firstId = 'a32255c2-b489-4a79-96ee-000000000001';
const _secondId = 'a32255c2-b489-4a79-96ee-000000000002';
const _detail = '$_invoices/$_firstId';
const _otherDetail = '$_invoices/$_secondId';
const _ledger = '$_detail/recorded-payments';

Map<String, Object?> _invoice(String id, int index) => {
  'id': id,
  'reference': 'FEE-${index.toString().padLeft(32, '0')}',
  'studentName': 'Synthetic linked student $index',
  'currency': 'KWD',
  'currencyMinorDigits': 3,
  'issuedAt': '2028-01-12T00:12:11+05:30',
  'totalMinor': 10001,
};

Map<String, Object?> _detailFor(String id, int index) => {
  'invoice': _invoice(id, index),
  'lines': [
    {'label': 'First term', 'amountMinor': 10001, 'dueOn': '2028-02-29'},
  ],
};

Map<String, Object?> _receipt(int index, {bool reversed = false}) => {
  'id': 'c32255c2-b489-4a79-96ee-${index.toString().padLeft(12, '0')}',
  'receiptReference':
      'RCPT-C32255C2B4894A7996EE${index.toString().padLeft(12, '0')}',
  'method': reversed ? 'CASH' : 'BANK_TRANSFER',
  'receivedOn': '2028-02-29',
  'amountMinor': reversed ? 1 : 9999,
  'createdAt': '2028-02-29T23:59:00+05:30',
  'reversed': reversed,
  'reversedAt': reversed ? '2028-03-01T00:01:00+05:30' : null,
};

const _balance = {
  'currency': 'KWD',
  'currencyMinorDigits': 3,
  'invoiceMinor': 10001,
  'recordedMinor': 9999,
  'remainingMinor': 2,
};

Map<String, Object?> _page(
  List<Object?> payments, [
  Map<String, Object?> balance = _balance,
]) => {'balance': balance, 'payments': payments};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [activeMember]),
  childrenPath => (200, [child(1)]),
  _invoices => (200, [_invoice(_firstId, 1), _invoice(_secondId, 2)]),
  _detail => (200, _detailFor(_firstId, 1)),
  _otherDetail => (200, _detailFor(_secondId, 2)),
  _ledger => (200, _page([_receipt(1, reversed: true), _receipt(2)])),
  _ => (404, null),
};

class _PointReceiptAdapter extends DirectoryAdapter {
  _PointReceiptAdapter(super.reply);

  bool noStore = true;
  bool ranged = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    final reply = await super.fetch(options, data, cancel);
    if (options.path.startsWith('$_invoices/') &&
        options.path.endsWith('/recorded-payments') &&
        options.queryParameters['limit'] == 1) {
      if (noStore) reply.headers['cache-control'] = ['no-store'];
      if (ranged) reply.headers['content-range'] = ['bytes 0-63/90'];
    }
    return reply;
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

  Future<(FamilyAccess, List<FamilyInvoice>)> authorized() async {
    await signIn();
    final family = (await directory.myChildren(school)).familyAccess!;
    return (family, (await directory.myFeeInvoices(school, family)).invoices);
  }

  Future<void> tapList(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(target, 120);
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> openInvoice(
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
    await tapList(tester, 'My children');
    await tapList(tester, 'View family invoices');
    await tapList(tester, 'Synthetic linked student 1');
  }

  test(
    'exact issued guardian invoice is reverified before each read and paging uses only the last UUID',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _ledger
            ? (
                200,
                _page(
                  r.queryParameters['after'] == null
                      ? List.generate(
                          50,
                          (i) => _receipt(i + 1, reversed: true),
                        )
                      : [_receipt(51)],
                ),
              )
            : _standard(r),
      );
      dio.httpClientAdapter = adapter;
      final (family, invoices) = await authorized();
      final first = await directory.myRecordedFeeReceipts(
        school,
        family,
        invoices.first.link,
      );
      expect(first.receipts.length, 50);
      expect(first.receipts.first.reversed, isTrue);
      expect(
        first.receipts.first.reference,
        'RCPT-C32255C2B4894A7996EE000000000001',
      );
      expect(
        first.receipts.first.reversedAt,
        DateTime.utc(2028, 2, 29, 18, 31),
      );
      expect(first.formattedInvoiceTotal, 'KWD 10.001');
      expect(first.formattedRecordedTotal, 'KWD 9.999');
      expect(first.formattedRemaining, 'KWD 0.002');
      expect(first.formattedReceipt(first.receipts.first), 'KWD 0.001');
      final last = await directory.myRecordedFeeReceipts(
        school,
        family,
        invoices.first.link,
        after: first.next!,
      );
      expect(last.next, isNull);
      expect(last.receipts.single.receivedOn, DateTime.utc(2028, 2, 29));
      expect(last.receipts.single.method, RecordedFeeMethod.transfer);
      expect(last.receipts.single.reversedAt, isNull);
      expect(adapter.requests.map((r) => r.path), [
        childrenPath,
        _invoices,
        _detail,
        _ledger,
        _detail,
        _ledger,
      ]);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': _receipt(50)['id'],
      });
      expect(adapter.requests.last.headers['Cache-Control'], 'no-store');
    },
  );

  test(
    'foreign invoice, school, authority or privacy epoch cannot reuse a receipt cursor',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _ledger
            ? (
                200,
                _page(
                  List.generate(50, (i) => _receipt(i + 1, reversed: true)),
                ),
              )
            : _standard(r),
      );
      dio.httpClientAdapter = adapter;
      final (family, invoices) = await authorized();
      final page = await directory.myRecordedFeeReceipts(
        school,
        family,
        invoices.first.link,
      );
      final deny = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.myRecordedFeeReceipts(
          school,
          family,
          invoices.last.link,
          after: page.next,
        ),
        deny,
      );
      await expectLater(
        directory.myRecordedFeeReceipts(
          SchoolMembership.fromJson(otherMember),
          family,
          invoices.first.link,
        ),
        deny,
      );
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).myRecordedFeeReceipts(school, family, invoices.first.link),
        deny,
      );
      session.suspendProtectedReads();
      await expectLater(
        directory.myRecordedFeeReceipts(
          school,
          family,
          invoices.first.link,
          after: page.next,
        ),
        deny,
      );
      expect(adapter.requests.map((r) => r.path), [
        childrenPath,
        _invoices,
        _detail,
        _ledger,
      ]);
    },
  );

  test(
    'invoice proof 404 or mismatched child invoice response makes no ledger request',
    () async {
      var altered = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == _detail
            ? (altered ? (200, _detailFor(_secondId, 2)) : (404, null))
            : _standard(r),
      );
      dio.httpClientAdapter = adapter;
      final (family, invoices) = await authorized();
      await expectLater(
        directory.myRecordedFeeReceipts(school, family, invoices.first.link),
        failure(DirectoryFailureKind.forbidden),
      );
      altered = true;
      await expectLater(
        directory.myRecordedFeeReceipts(school, family, invoices.first.link),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(adapter.requests.map((r) => r.path), [
        childrenPath,
        _invoices,
        _detail,
        _detail,
      ]);
    },
  );

  test(
    'malformed balances, amounts, dates, flags and cursor order fail closed',
    () async {
      dio.httpClientAdapter = DirectoryAdapter(_standard);
      final (family, invoices) = await authorized();
      for (final result in [
        _page([], {..._balance, 'recordedMinor': 1}),
        _page([], {..._balance, 'invoiceMinor': 10001.0}),
        _page([], {..._balance, 'currencyMinorDigits': 2}),
        _page([], {..._balance, 'currency': 'EUR'}),
        _page([
          {..._receipt(1), 'amountMinor': 9007199254740992},
        ]),
        _page([
          {..._receipt(1), 'amountMinor': 0},
        ]),
        _page([
          {..._receipt(1), 'receivedOn': '2027-02-29'},
        ]),
        _page([
          {..._receipt(1), 'method': 'ONLINE'},
        ]),
        _page([
          {..._receipt(1), 'reversed': true},
        ]),
        _page([
          {..._receipt(1, reversed: true), 'reversedAt': '2028-03-01T00:01:00'},
        ]),
        _page([_receipt(1)..remove('reversedAt')]),
        _page([
          {..._receipt(1), 'reversedAt': '2028-03-01T00:01:00Z'},
        ]),
        _page([
          {..._receipt(1), 'receiptReference': _receipt(2)['receiptReference']},
        ]),
        _page([
          {
            ..._receipt(1),
            'receiptReference': 'RCPT-C32255C2B4894A7996EE000000000001\n',
          },
        ]),
        _page([_receipt(1), _receipt(1)]),
        _page([_receipt(2), _receipt(1)]),
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _ledger ? (200, result) : _standard(r),
        );
        await expectLater(
          directory.myRecordedFeeReceipts(school, family, invoices.first.link),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
    },
  );

  test(
    'active receipts must reconcile without counting reversed entries',
    () async {
      var result = _page([_receipt(1)]);
      final adapter = DirectoryAdapter(
        (r) => r.path == _ledger ? (200, result) : _standard(r),
      );
      dio.httpClientAdapter = adapter;
      final (family, invoices) = await authorized();
      final invoice = invoices.first.link;
      for (final contradictory in [
        _page([], _balance),
        _page([_receipt(1, reversed: true)], _balance),
        _page([
          {..._receipt(1), 'amountMinor': 9998},
        ]),
        _page(
          [
            _receipt(1),
            ...List.generate(
              49,
              (index) => _receipt(index + 2, reversed: true),
            ),
          ],
          {..._balance, 'recordedMinor': 9998, 'remainingMinor': 3},
        ),
      ]) {
        result = contradictory;
        await expectLater(
          directory.myRecordedFeeReceipts(school, family, invoice),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      result = _page([_receipt(1, reversed: true), _receipt(2)]);
      final consistent = await directory.myRecordedFeeReceipts(
        school,
        family,
        invoice,
      );
      expect(consistent.formattedRecordedTotal, 'KWD 9.999');
      expect(consistent.receipts, hasLength(2));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  test(
    'BigInt currency formatting is exact even beyond native int/JSON bounds',
    () {
      final kwd = FeeCurrency.tryParse('KWD', 3)!;
      expect(
        kwd.formatBigMinor(BigInt.parse('90123456789012344567')),
        'KWD 90,123,456,789,012,344.567',
      );
      expect(kwd.formatBigMinor(BigInt.from(-1)), 'KWD −0.001');
      expect(
        FeeCurrency.tryParse('JPY', 0)!.formatBigMinor(BigInt.from(101)),
        'JPY 101',
      );
    },
  );

  testWidgets(
    'explicit invoice link; exact amounts, local dates and reversal without staff data',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _ledger
            ? (
                200,
                _page([
                  {
                    ..._receipt(1, reversed: true),
                    'reason': 'Never render reason',
                  },
                  _receipt(2),
                ]),
              )
            : _standard(r),
      );
      await openInvoice(tester, adapter);
      expect(adapter.requests.where((r) => r.path == _ledger), isEmpty);
      await tapList(tester, 'View recorded receipts');
      expect(find.text('Recorded fee receipts'), findsOneWidget);
      expect(find.text('Remaining on this invoice: KWD 0.002'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Status: Reversed').hitTestable(),
        120,
      );
      expect(find.text('Amount: KWD 0.001'), findsOneWidget);
      final receiptCard = find.ancestor(
        of: find.text('Status: Reversed'),
        matching: find.byType(Card),
      );
      final reversal = find.descendant(
        of: receiptCard,
        matching: find.textContaining('Reversal recorded:'),
      );
      expect(reversal, findsOneWidget);
      await Scrollable.ensureVisible(tester.element(reversal), alignment: 0.5);
      await tester.pumpAndSettle();
      expect(reversal.hitTestable(), findsOneWidget);
      expect(find.textContaining('Reversal recorded:'), findsOneWidget);
      expect(find.textContaining('February 29, 2028'), findsWidgets);
      expect(find.textContaining('UTC'), findsOneWidget);
      expect(find.textContaining('March 1, 2028'), findsNothing);
      expect(find.text('Never render reason'), findsNothing);
      expect(find.text(_receipt(1)['id']! as String), findsNothing);
      expect(
        find.text('RCPT-C32255C2B4894A7996EE000000000001'),
        findsOneWidget,
      );
      expect(find.text('Pay now'), findsNothing);
      expect(find.text('Refund'), findsNothing);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Issued invoice'), findsOneWidget);
      expect(find.text('Recorded fee receipts'), findsNothing);
    },
  );

  testWidgets(
    'invoice remainder may include a future installment and is not due today',
    (tester) async {
      final adapter = DirectoryAdapter((r) {
        if (r.path == _detail) {
          return (
            200,
            {
              'invoice': _invoice(_firstId, 1),
              'lines': [
                {
                  'label': 'First term',
                  'amountMinor': 9999,
                  'dueOn': '2028-02-29',
                },
                {
                  'label': 'Future term',
                  'amountMinor': 2,
                  'dueOn': '2028-10-01',
                },
              ],
            },
          );
        }
        return _standard(r);
      });
      await openInvoice(tester, adapter);
      final before = adapter.requests.length;
      await tapList(tester, 'View recorded receipts');
      expect(find.text('Remaining on this invoice: KWD 0.002'), findsOneWidget);
      expect(
        find.textContaining('This can include future installments.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('It is not the amount due today.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Check the due dates on the issued invoice.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Reversed entries are excluded.'),
        findsOneWidget,
      );
      expect(adapter.requests.skip(before).map((r) => (r.method, r.path)), [
        ('GET', _detail),
        ('GET', _ledger),
      ]);
      final beforeReturn = adapter.requests.length;
      await tapList(tester, 'Return to issued invoice');
      expect(find.text('Issued invoice'), findsOneWidget);
      expect(find.text('Recorded fee receipts'), findsNothing);
      await tester.scrollUntilVisible(find.text('Future term'), 120);
      expect(find.textContaining('October 1, 2028'), findsOneWidget);
      expect(
        adapter.requests.skip(beforeReturn).map((r) => (r.method, r.path)),
        [('GET', _detail)],
      );
    },
  );

  testWidgets(
    'denial clears previously visible amounts instead of showing an empty ledger',
    (tester) async {
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == _detail && revoked ? (404, null) : _standard(r),
      );
      await openInvoice(tester, adapter);
      await tapList(tester, 'View recorded receipts');
      expect(find.text('Remaining on this invoice: KWD 0.002'), findsOneWidget);
      revoked = true;
      await tapList(tester, 'Refresh receipts');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Remaining on this invoice: KWD 0.002'), findsNothing);
      expect(find.textContaining('No offline payments'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _ledger), hasLength(1));
    },
  );

  testWidgets(
    'selecting a different child invoice cannot inherit a pending receipt page',
    (tester) async {
      const secondLedger = '$_otherDetail/recorded-payments';
      final lateFirst = Completer<(int, Object?)>();
      var firstReads = 0;
      var secondReads = 0;
      final adapter = DirectoryAdapter((r) {
        if (r.path == childrenPath) return (200, [child(1), child(2)]);
        if (r.path == _ledger) {
          if (++firstReads == 2) return lateFirst.future;
          return _standard(r);
        }
        if (r.path == secondLedger) {
          if (++secondReads == 1) return (503, null);
          return (
            200,
            _page(
              [
                {..._receipt(3), 'amountMinor': 1},
              ],
              {..._balance, 'recordedMinor': 1, 'remainingMinor': 10000},
            ),
          );
        }
        return _standard(r);
      });

      await openInvoice(tester, adapter);
      await tapList(tester, 'View recorded receipts');
      expect(find.text('Recorded payments: KWD 9.999'), findsOneWidget);
      expect(find.text('Remaining on this invoice: KWD 0.002'), findsOneWidget);
      await tapList(tester, 'Refresh receipts', settle: false);
      await tester.pump(const Duration(milliseconds: 30));
      final oldRead = adapter.requests.last;
      expect(oldRead.path, _ledger);
      expect(firstReads, 2);
      expect(find.text('Recorded payments: KWD 9.999'), findsNothing);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(oldRead.cancelToken?.isCancelled, isTrue);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tapList(tester, 'Synthetic linked student 2');
      expect(
        find.textContaining('Synthetic linked student 2 ·'),
        findsOneWidget,
      );
      expect(adapter.requests.where((r) => r.path == secondLedger), isEmpty);

      final before = adapter.requests.length;
      await tapList(tester, 'View recorded receipts');
      expect(
        find.text('Recorded receipts could not be loaded'),
        findsOneWidget,
      );
      lateFirst.complete((200, _page([_receipt(1)])));
      await tester.pumpAndSettle();
      expect(
        find.text('Recorded receipts could not be loaded'),
        findsOneWidget,
      );
      expect(find.textContaining('Recorded payments:'), findsNothing);
      expect(find.textContaining('Remaining on this invoice:'), findsNothing);
      expect(find.textContaining('Status:'), findsNothing);
      expect(find.textContaining('No offline payments'), findsNothing);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Recorded payments: KWD 0.001'), findsOneWidget);
      expect(
        find.text('Remaining on this invoice: KWD 10.000'),
        findsOneWidget,
      );
      expect(find.text('Recorded payments: KWD 9.999'), findsNothing);
      await tester.scrollUntilVisible(find.text('Status: Recorded'), 120);
      expect(
        find.text(_receipt(3)['receiptReference']! as String),
        findsOneWidget,
      );
      expect(
        find.text(_receipt(1)['receiptReference']! as String),
        findsNothing,
      );
      expect(adapter.requests.skip(before).map((r) => (r.method, r.path)), [
        ('GET', _otherDetail),
        ('GET', secondLedger),
        ('GET', _otherDetail),
        ('GET', secondLedger),
      ]);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(find.text('Pay now'), findsNothing);
    },
  );

  testWidgets(
    'app lock cancels an outstanding ledger and ignores a late response',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _ledger ? pending.future : _standard(r),
      );
      await openInvoice(tester, adapter);
      await tapList(tester, 'View recorded receipts', settle: false);
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final old = adapter.requests.last;
      expect(old.path, _ledger);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _page([_receipt(1)])));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Recorded fee receipts'), findsNothing);
      expect(find.text('Remaining on this invoice: KWD 0.002'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _ledger), hasLength(1));
    },
  );

  test(
    'point recheck binds one receipt to one authorized issued invoice and refuses stale wire',
    () async {
      final active = _receipt(2);
      final reverted = {
        ...active,
        'reversed': true,
        'reversedAt': '2028-03-01T00:01:00+05:30',
      };
      final restoredBalance = {
        ..._balance,
        'recordedMinor': 0,
        'remainingMinor': 10001,
      };
      var wire = _page([reverted], restoredBalance);
      var revokeAfterPoint = false;
      var mayRead = true;
      final adapter = _PointReceiptAdapter((r) {
        if (r.path == _detail && !mayRead) return (404, null);
        if (r.path == _ledger && r.queryParameters['limit'] == 1) {
          if (revokeAfterPoint) mayRead = false;
          return (200, wire);
        }
        return _standard(r);
      });
      dio.httpClientAdapter = adapter;
      final (family, invoices) = await authorized();
      final link = invoices.first.link;
      final initial = await directory.myRecordedFeeReceipts(
        school,
        family,
        link,
      );
      final selected = initial.receipts.last;
      final offset = adapter.requests.length;
      final verified = await directory.recheckMyRecordedReceipt(
        school,
        family,
        link,
        selected,
      );
      expect(verified?.receipt.reversed, isTrue);
      expect(verified?.formattedAmount, 'KWD 9.999');
      final calls = adapter.requests.skip(offset).toList();
      expect(calls.map((r) => (r.method, r.path)), [
        ('GET', _detail),
        ('GET', _ledger),
        ('GET', _detail),
      ]);
      expect(calls[1].queryParameters, {'limit': 1, 'after': _receipt(1)['id']});
      expect(calls[1].headers['Cache-Control'], 'no-store');
      expect(calls[1].followRedirects, isFalse);

      final beforeForeign = adapter.requests.length;
      final forbidden = failure(DirectoryFailureKind.forbidden);
      final invalid = failure(DirectoryFailureKind.invalidResponse);
      await expectLater(
        directory.recheckMyRecordedReceipt(
          school,
          family,
          invoices.last.link,
          selected,
        ),
        forbidden,
      );
      expect(adapter.requests.length, beforeForeign);
      Future<ExactFamilyFeeReceipt?> recheck() =>
          directory.recheckMyRecordedReceipt(school, family, link, selected);
      adapter.noStore = false;
      await expectLater(recheck(), invalid);
      adapter.noStore = true;
      wire = _page([active]);
      await expectLater(
        directory.recheckMyRecordedReceipt(
          school,
          family,
          link,
          verified!.receipt,
        ),
        invalid,
      );
      wire = _page([_receipt(3)]);
      expect(await recheck(), isNull);
      wire = _page([reverted], restoredBalance);
      revokeAfterPoint = true;
      await expectLater(recheck(), forbidden);
    },
  );

  testWidgets(
    'focused receipt recheck removes stale status and shows no invoice or refund conclusion',
    (tester) async {
      final waiting = Completer<(int, Object?)>();
      var pointReads = 0;
      final adapter = _PointReceiptAdapter((r) {
        if (r.path == _ledger && r.queryParameters['limit'] == 1) {
          return ++pointReads == 1 ? waiting.future : (200, _page([]));
        }
        return _standard(r);
      });
      await openInvoice(tester, adapter);
      await tapList(tester, 'View recorded receipts');
      final selected = find.text(_receipt(2)['receiptReference'] as String);
      final card = find.ancestor(of: selected, matching: find.byType(Card));
      final button = find.descendant(
        of: card,
        matching: find.text('Check this receipt'),
      ).hitTestable();
      await tester.scrollUntilVisible(button, 120);
      await tester.tap(button);
      await tester.pump();
      expect(find.text('Status: Recorded'), findsNothing);
      expect(find.textContaining('Recorded payments:'), findsNothing);

      waiting.complete((
        200,
        _page(
          [
            {
              ..._receipt(2),
              'reversed': true,
              'reversedAt': '2028-03-01T00:01:00+05:30',
            },
          ],
          {..._balance, 'recordedMinor': 0, 'remainingMinor': 10001},
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Status: Reversed'), findsOneWidget);
      expect(find.textContaining('not confirm another attempt'), findsOneWidget);
      expect(find.textContaining('Remaining on this invoice:'), findsNothing);
      await tapList(tester, 'Recheck this receipt');
      expect(
        find.text('This exact receipt could not be verified on this invoice.'),
        findsOneWidget,
      );
      expect(find.text('Status: Reversed'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(pointReads, 2);
    },
  );

  test(
    'full reference point proves the same issued invoice before and after the only ledger read',
    () async {
      final requested = _receipt(31, reversed: true);
      final reference = requested['receiptReference'] as String;
      var wire = _page([requested]);
      var status = 200;
      var authorizedInvoice = true;
      var revokeDuringPoint = false;
      final adapter = _PointReceiptAdapter((r) {
        if (r.path == _detail && !authorizedInvoice) return (404, null);
        if (r.path == _ledger && r.queryParameters['limit'] == 1) {
          if (revokeDuringPoint) authorizedInvoice = false;
          return (status, wire);
        }
        if (r.path == '$_otherDetail/recorded-payments') return (200, _page([]));
        return _standard(r);
      });
      dio.httpClientAdapter = adapter;
      final (family, invoices) = await authorized();
      final invoice = invoices.first.link;
      final invalid = failure(DirectoryFailureKind.invalidResponse);
      final forbidden = failure(DirectoryFailureKind.forbidden);
      Future<ExactFamilyFeeReceipt?> check() =>
          directory.checkMyRecordedReceiptReference(
            school,
            family,
            invoice,
            reference,
          );

      final before = adapter.requests.length;
      for (final bad in [
        '',
        'RCPT-00000000000000000000000000000000',
        reference.toLowerCase(),
        '$reference!',
        '$reference\n',
      ]) {
        expect(isFamilyReceiptReference(bad), isFalse);
        await expectLater(
          directory.checkMyRecordedReceiptReference(school, family, invoice, bad),
          invalid,
        );
      }
      await expectLater(
        directory.checkMyRecordedReceiptReference(
          SchoolMembership.fromJson(otherMember),
          family,
          invoice,
          reference,
        ),
        forbidden,
      );
      expect(adapter.requests.length, before);

      final result = await check();
      expect(result?.receipt.reference, reference);
      expect(result?.receipt.reversed, isTrue);
      expect(result?.formattedAmount, 'KWD 0.001');
      final exact = adapter.requests.skip(before).toList();
      expect(exact.map((r) => (r.method, r.path)), [
        ('GET', _detail),
        ('GET', _ledger),
        ('GET', _detail),
      ]);
      expect(exact[1].queryParameters, {
        'limit': 1,
        'after': 'c32255c2-b489-4a79-96ee-000000000030',
      });
      expect(exact[1].headers['Cache-Control'], 'no-store');
      expect(exact[1].followRedirects, isFalse);

      final siblingStart = adapter.requests.length;
      expect(
        await directory.checkMyRecordedReceiptReference(
          school,
          family,
          invoices.last.link,
          reference,
        ),
        isNull,
      );
      expect(adapter.requests.skip(siblingStart).map((r) => r.path), [
        _otherDetail,
        '$_otherDetail/recorded-payments',
        _otherDetail,
      ]);

      wire = _page([_receipt(32)]);
      expect(await check(), isNull);
      wire = _page([]);
      expect(await check(), isNull);
      wire = _page([requested]);
      status = 206;
      await expectLater(check(), invalid);
      status = 200;
      adapter.ranged = true;
      await expectLater(check(), invalid);
      adapter.ranged = false;
      authorizedInvoice = false;
      final beforeDenied = adapter.requests.length;
      await expectLater(check(), forbidden);
      expect(adapter.requests.skip(beforeDenied).map((r) => r.path), [_detail]);
      authorizedInvoice = true;
      revokeDuringPoint = true;
      await expectLater(check(), forbidden);
      expect(
        adapter.requests.where((r) => r.path == _ledger).every(
          (r) => r.method == 'GET' && r.queryParameters['limit'] == 1,
        ),
        isTrue,
      );
    },
  );

  test('a privacy epoch change drops a pending exact reference result', () async {
    final started = Completer<void>();
    final pending = Completer<(int, Object?)>();
    final receipt = _receipt(31, reversed: true);
    final adapter = _PointReceiptAdapter((r) {
      if (r.path == _ledger && r.queryParameters['limit'] == 1) {
        started.complete();
        return pending.future;
      }
      return _standard(r);
    });
    dio.httpClientAdapter = adapter;
    final (family, invoices) = await authorized();
    final before = adapter.requests.length;
    final result = directory.checkMyRecordedReceiptReference(
      school,
      family,
      invoices.first.link,
      receipt['receiptReference'] as String,
    );
    final observed = expectLater(
      result,
      failure(DirectoryFailureKind.signInRequired),
    );
    await started.future;
    session.suspendProtectedReads();
    pending.complete((200, _page([receipt])));
    await observed;
    expect(adapter.requests.skip(before).map((r) => r.path), [_detail, _ledger]);
  });

  testWidgets(
    'find by full receipt reference from the issued invoice without loading history',
    (tester) async {
      final receipt = _receipt(31, reversed: true);
      final reference = receipt['receiptReference'] as String;
      final pending = Completer<(int, Object?)>();
      final adapter = _PointReceiptAdapter((r) {
        if (r.path == _ledger && r.queryParameters['limit'] == 1) {
          return pending.future;
        }
        return _standard(r);
      });
      await openInvoice(tester, adapter);
      final before = adapter.requests.length;
      await tapList(tester, 'Find a receipt by reference');
      expect(find.text('Find a recorded receipt'), findsOneWidget);
      expect(find.text('Invoice total: KWD 10.001'), findsNothing);
      final input = find.byType(TextField);
      final check = find.text('Check recorded receipt');
      await tester.enterText(input, 'RCPT-00000000000000000000000000000000');
      await tester.tap(check);
      await tester.pumpAndSettle();
      expect(find.text('Enter a complete, valid receipt reference.'), findsOneWidget);
      expect(adapter.requests.length, before);
      await tester.enterText(input, reference);
      await tester.tap(check);
      await tester.pump();
      expect(find.text(reference), findsNothing);
      expect(find.text('Status: Reversed'), findsNothing);
      pending.complete((200, _page([receipt])));
      await tester.pumpAndSettle();
      expect(find.text(reference), findsOneWidget);
      expect(find.text('Status: Reversed'), findsOneWidget);
      expect(find.text('Amount: KWD 0.001'), findsOneWidget);
      expect(find.textContaining('Remaining on this invoice:'), findsNothing);
      expect(find.text('Check recorded receipt'), findsNothing);
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _detail,
        _ledger,
        _detail,
      ]);
      await tapList(tester, 'Back to issued invoice');
      expect(find.text('Issued invoice'), findsOneWidget);
      expect(find.text('Status: Reversed'), findsNothing);
      expect(adapter.requests.last.path, _detail);
      expect(adapter.requests.where((r) => r.path == _ledger).length, 1);
    },
  );

  for (final systemBack in [false, true]) {
    testWidgets(
      'receipt lookup Back reloads the same issued invoice (system: $systemBack)',
      (tester) async {
        final receipt = _receipt(31, reversed: true);
        final pending = Completer<(int, Object?)>();
        final started = Completer<RequestOptions>();
        final adapter = _PointReceiptAdapter((r) {
          if (r.path == _ledger && r.queryParameters['limit'] == 1) {
            started.complete(r);
            return pending.future;
          }
          return _standard(r);
        });
        await openInvoice(tester, adapter);
        await tapList(tester, 'Find a receipt by reference');
        final beforeLookup = adapter.requests.length;
        await tester.enterText(
          find.byType(TextField),
          receipt['receiptReference'] as String,
        );
        final check = find.text('Check recorded receipt').hitTestable();
        expect(check, findsOneWidget);
        await tester.tap(check);
        // The exact invoice GET must finish before the paused receipt GET begins.
        // Advance virtual time for its transport, without completing the receipt.
        for (var frame = 0; frame < 20 && !started.isCompleted; frame++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(started.isCompleted, isTrue, reason: 'Exact receipt GET started');
        final point = await started.future;
        expect(adapter.requests.skip(beforeLookup).map((r) => r.path), [
          _detail,
          _ledger,
        ]);
        expect(point.path, _ledger);
        expect(point.queryParameters['limit'], 1);
        expect(point.cancelToken?.isCancelled, isFalse);
        final before = adapter.requests.length;
        if (systemBack) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(find.byTooltip('Back'));
        }
        await tester.pumpAndSettle();

        expect(point.cancelToken?.isCancelled, isTrue);
        expect(find.text('Issued invoice'), findsOneWidget);
        expect(
          find.text('Synthetic linked student 1 · Oak Grove'),
          findsOneWidget,
        );
        expect(find.text('Family invoices'), findsNothing);
        expect(find.text('Status: Reversed'), findsNothing);
        expect(adapter.requests.skip(before).map((r) => r.path), [_detail]);
        pending.complete((200, _page([receipt])));
        await tester.pumpAndSettle();
        expect(find.text('Status: Reversed'), findsNothing);
        expect(adapter.requests.skip(before).map((r) => r.path), [_detail]);
        expect(adapter.requests.where((r) => r.path == _ledger).length, 1);
        expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      },
    );
  }
}
