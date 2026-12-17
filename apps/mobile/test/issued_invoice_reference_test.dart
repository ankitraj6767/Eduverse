import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Offset, Scrollable, Size, TextField;

import 'workspace_directory_test.dart'
    show allowedSchool, restrictedSchool, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _membership = '/api/v1/me/schools';
const _lookup =
    '/api/v1/schools/$schoolId/fee-invoices/issued/reference-lookup';
final _schoolB = restrictedSchool['id']! as String;
final _lookupB =
    '/api/v1/schools/$_schoolB/fee-invoices/issued/reference-lookup';
const _entry = 'Check an issued invoice reference';
const _submit = 'Check exact reference';
const _candidate = 'FEE-A059B02C76DF9371D1A50F8317C7ECAF';
const _missing = 'FEE-FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF';
const _invoice = '6c7de460-14c2-4954-a12e-000000000072';
const _plan = '6c7de460-14c2-4954-a12e-000000000073';
const _issued = '2026-12-11T10:15:00.123456+05:30';
const _confirmed =
    'School recorded a matching issued invoice at 2026-12-11 04:45:00.123456 UTC.';
const _unverified = 'No issued invoice could be verified.';
const _invalid = 'Enter FEE- followed by the full 32 hexadecimal characters.';
const _locator = {'id': _invoice, 'planId': _plan, 'issuedAt': _issued};
const _integrity =
    '/api/v1/schools/$schoolId/fee-invoices/$_invoice/recorded-payments/integrity';
const _receiptPath =
    '/api/v1/schools/$schoolId/fee-invoices/$_invoice/recorded-payments';
const _receiptId = '6c7de460-14c2-4954-a12e-000000000082';
const _receiptReference = 'RCPT-6C7DE46014C24954A12E000000000082';
const _receiptAfter = '6c7de460-14c2-4954-a12e-000000000081';
const _receiptEntry = 'Check recorded receipt status';
const _receiptSubmit = 'Verify exact recorded receipt';
const _receiptActive = 'No reversal is recorded for this receipt.';
const _receiptReversed = 'This receipt is reversed in the school ledger.';
const _receiptUnverified =
    'The current status of that receipt could not be verified.';
const _receiptRow = {
  'id': _receiptId,
  'receiptReference': _receiptReference,
  'method': 'CASH',
  'receivedOn': '2026-12-13',
  'amountMinor': 500,
  'createdAt': '2026-12-13T01:10:00Z',
  'reversed': false,
  'reversedAt': null,
};

Map<String, Object?> _receiptLedger(
  List<Object?> rows, {
  String currency = 'INR',
}) => {
  'balance': {
    'currency': currency,
    'currencyMinorDigits': 2,
    'invoiceMinor': 100000,
    'recordedMinor': 40000,
    'remainingMinor': 60000,
  },
  'payments': rows,
};

const _reviewEvidence = 'Review internal recorded amounts';
const _refreshEvidence = 'Refresh internal recorded amounts';
const _evidenceUnavailable = 'Internal recorded amounts could not be verified.';
const _healthyEvidence = {
  'currency': 'INR',
  'currencyMinorDigits': 2,
  'schoolToday': '2026-12-12',
  'invoiceMinor': '100000',
  'scheduledThroughTodayMinor': '37890',
  'grossRecordedMinor': '40500',
  'reversedMinor': '500',
  'activeRecordedMinor': '40000',
  'remainingMinor': '60000',
  'status': 'PARTIALLY_RECORDED',
  'discrepancies': <String>[],
};

ResponseBody _response(
  Object? data, {
  int status = 200,
  bool private = true,
  bool ranged = false,
  String type = 'application/json',
  String? raw,
}) => ResponseBody.fromString(
  raw ?? jsonEncode(data),
  status,
  headers: {
    'content-type': [type],
    if (private) 'cache-control': ['no-store'],
    if (ranged) 'content-range': ['bytes 0-9/10'],
  },
);

const _activeExceeds = 'Active internal receipts exceed the invoice total.';
const _invalidSchedule = 'The issued due-date schedule is invalid.';
final _reviewEvidenceFixture = {
  ..._healthyEvidence,
  'scheduledThroughTodayMinor': null,
  'activeRecordedMinor': '120000',
  'grossRecordedMinor': '120500',
  'remainingMinor': null,
  'status': 'NEEDS_REVIEW',
  'discrepancies': ['INVALID_LINE_SCHEDULE', 'ACTIVE_EXCEEDS_INVOICE'],
};

class _ReferenceFake implements HttpClientAdapter {
  _ReferenceFake({this.first = const ['fees.read']});
  List<String> first;
  bool includeOther = false;
  bool denyAfter = false;
  bool partialAfter = false;
  bool noStoreBefore = false;
  var calls = <RequestOptions>[];
  int lookups = 0;
  FutureOr<ResponseBody> Function(RequestOptions)? reply;
  FutureOr<ResponseBody> Function(RequestOptions)? evidenceReply;
  int evidenceReads = 0;
  bool denyEvidenceAfter = false;
  bool denyReceiptAfter = false;
  int receiptReads = 0;
  FutureOr<ResponseBody> Function(RequestOptions)? receiptReply;

  @override
  Future<ResponseBody> fetch(
    RequestOptions r,
    Stream<Uint8List>? bytes,
    Future<void>? cancel,
  ) async {
    calls.add(r);
    if (r.path == _membership && r.method == 'GET') {
      return _response(
        [
          {
            ...allowedSchool,
            'permissions':
                (denyAfter && lookups > 0) ||
                    (denyEvidenceAfter && evidenceReads > 0) ||
                    (denyReceiptAfter && receiptReads > 0)
                ? ['fees.manage']
                : first,
          },
          if (includeOther)
            {
              ...restrictedSchool,
              'permissions': ['fees.read'],
            },
        ],
        status: partialAfter && lookups > 0 ? 206 : 200,
        private: !noStoreBefore,
      );
    }
    if ((r.path == _lookup || r.path == _lookupB) && r.method == 'POST') {
      lookups++;
      final fn = reply;
      return fn == null ? _response(_locator) : await fn(r);
    }
    if (r.path == _integrity && r.method == 'GET') {
      evidenceReads++;
      final fn = evidenceReply;
      return fn == null ? _response(_healthyEvidence) : await fn(r);
    }
    if (r.path == _receiptPath && r.method == 'GET') {
      receiptReads++;
      final fn = receiptReply;
      return fn == null
          ? _response(_receiptLedger([_receiptRow]))
          : await fn(r);
    }
    return _response(null, status: 404);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  Future<void> tap(WidgetTester t, String label, {bool settle = true}) async {
    final target = find.text(label).hitTestable();
    if (target.evaluate().isEmpty) {
      try {
        await t.scrollUntilVisible(
          target,
          110,
          maxScrolls: 35,
          scrollable: find.byType(Scrollable).first,
        );
      } on StateError {
        fail('Could not find "$label" in the ordinary finance workspace.');
      }
    }
    expect(target, findsOneWidget);
    await t.tap(target);
    if (settle) await t.pumpAndSettle();
  }

  Future<void> openSchool(
    WidgetTester t,
    _ReferenceFake api, {
    bool narrow = false,
    String school = 'Oak Grove',
  }) async {
    if (narrow) {
      t.view.physicalSize = const Size(320, 680);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 1.55;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    }
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = api;
    final session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    addTearDown(() {
      session.dispose();
      dio.close(force: true);
    });
    await session.restore();
    await session.signIn();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWithValue(
            WorkspaceRuntime(session, SchoolDirectory(dio, session)),
          ),
        ],
        child: const EduverseApp(initialLocation: '/workspace'),
      ),
    );
    await t.pumpAndSettle();
    await tap(t, school);
  }

  Future<void> submit(
    WidgetTester t,
    String input, {
    bool settle = true,
  }) async {
    final field = find.byType(TextField).hitTestable();
    if (field.evaluate().isEmpty) {
      await t.scrollUntilVisible(
        field,
        110,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await t.enterText(field, input);
    await t.pumpAndSettle();
    await tap(t, _submit, settle: settle);
  }

  testWidgets(
    'fees.read can check one issued reference and see only a UTC timestamp at phone width',
    (t) async {
      final api = _ReferenceFake();
      await openSchool(t, api, narrow: true);
      await tap(t, _entry);
      expect(api.lookups, 0);
      final input = find.byType(TextField);
      if (input.evaluate().isEmpty) {
        await t.scrollUntilVisible(
          input,
          100,
          scrollable: find.byType(Scrollable).first,
        );
      }
      final field = t.widget<TextField>(input);
      expect(field.obscureText, isTrue);
      expect(field.autocorrect, isFalse);
      expect(field.enableSuggestions, isFalse);
      expect(field.enableIMEPersonalizedLearning, isFalse);
      expect(field.enableInteractiveSelection, isFalse);
      expect(field.autofillHints, isNull);
      api.calls.clear();
      await submit(t, '  ${_candidate.toLowerCase()} ');
      final found = find.text(_confirmed);
      if (found.evaluate().isEmpty) {
        await t.scrollUntilVisible(
          found,
          100,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(found, findsOneWidget);
      expect(field.controller!.text, isEmpty);
      expect(find.textContaining(_candidate), findsNothing);
      expect(find.textContaining(_invoice), findsNothing);
      expect(find.textContaining(_plan), findsNothing);
      expect(find.text('Open invoice'), findsNothing);
      expect(find.text('Pay invoice'), findsNothing);
      expect(t.takeException(), isNull);
      expect(api.calls.map((r) => (r.method, r.path)), [
        ('GET', _membership),
        ('POST', _lookup),
        ('GET', _membership),
      ]);
      final posted = api.calls[1];
      expect(posted.data, {'reference': _candidate});
      expect(posted.uri.query, isEmpty);
      expect(posted.uri.toString(), isNot(contains(_candidate)));
      expect(posted.contentType, Headers.jsonContentType);
      expect(posted.responseType, ResponseType.stream);
      expect(posted.followRedirects, isFalse);
      expect(posted.headers['Cache-Control'], 'no-store');
    },
  );

  testWidgets(
    'verified reference only opens exact private recorded evidence after a tap',
    (t) async {
      final api = _ReferenceFake();
      await openSchool(t, api);
      await tap(t, _entry);
      await submit(t, _candidate);
      expect(find.text(_confirmed), findsOneWidget);
      expect(api.evidenceReads, 0);
      expect(find.textContaining('INR'), findsNothing);
      api.calls.clear();

      await tap(t, _reviewEvidence);
      expect(api.calls.map((r) => (r.method, r.path)), [
        ('GET', _membership),
        ('GET', _integrity),
        ('GET', _membership),
      ]);
      expect(api.lookups, 1);
      final read = api.calls[1];
      expect(read.uri.query, isEmpty);
      expect(read.data, isNull);
      expect(read.followRedirects, isFalse);
      expect(read.headers['Cache-Control'], 'no-store');
      expect(
        find.text('Active internally recorded: INR 400.00'),
        findsOneWidget,
      );
      expect(find.text('Internally reversed: INR 5.00'), findsOneWidget);
      expect(
        find.text(
          'Invoice remainder after active internal records: INR 600.00',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Scheduled through school date: INR 378.90'),
        findsOneWidget,
      );
      expect(find.textContaining('It is not an overdue amount'), findsOneWidget);
      expect(
        find.textContaining('does not confirm payment, bank settlement'),
        findsOneWidget,
      );
      expect(find.textContaining(_candidate), findsNothing);
      expect(find.textContaining(_invoice), findsNothing);
      expect(find.textContaining(_plan), findsNothing);

      api.evidenceReply = (_) => _response(_healthyEvidence, ranged: true);
      await tap(t, _refreshEvidence);
      expect(find.text(_evidenceUnavailable), findsOneWidget);
      expect(find.textContaining('INR'), findsNothing);
      api.evidenceReply = (_) => _response(_reviewEvidenceFixture);
      await tap(t, _refreshEvidence);
      expect(find.text('Needs review'), findsOneWidget);
      expect(find.textContaining('No totals are shown'), findsOneWidget);
      expect(find.text(_invalidSchedule), findsOneWidget);
      expect(find.text(_activeExceeds), findsOneWidget);
      expect(find.textContaining('ACTIVE_EXCEEDS_INVOICE'), findsNothing);
      expect(find.textContaining(_candidate), findsNothing);
      expect(find.textContaining(_invoice), findsNothing);
      expect(find.textContaining('INR'), findsNothing);
      expect(api.evidenceReads, 3);
      expect(api.lookups, 1);
      expect(find.textContaining('It is not an overdue amount'), findsNothing);

      // Even a present, otherwise coherent schedule is not shown when a
      // different part of the ledger still needs review.
      api.evidenceReply = (_) => _response({
        ..._reviewEvidenceFixture,
        'scheduledThroughTodayMinor': '37890',
        'discrepancies': ['ACTIVE_EXCEEDS_INVOICE'],
      });
      api.calls.clear();
      await tap(t, _refreshEvidence);
      expect(find.text('Needs review'), findsOneWidget);
      expect(find.textContaining('Scheduled through school date'), findsNothing);
      expect(find.textContaining('INR 378.90'), findsNothing);
      expect(api.calls.map((r) => (r.method, r.path)), [
        ('GET', _membership),
        ('GET', _integrity),
        ('GET', _membership),
      ]);
    },
  );

  for (final loseBefore in [true, false]) {
    testWidgets(
      'current fees.read still required around exact recorded evidence: $loseBefore',
      (t) async {
        final api = _ReferenceFake()
          ..evidenceReply = (_) => _response(_healthyEvidence);
        await openSchool(t, api);
        await tap(t, _entry);
        await submit(t, _candidate);
        expect(find.text(_confirmed), findsOneWidget);
        if (loseBefore) {
          api.first = ['fees.manage'];
        } else {
          api.denyEvidenceAfter = true;
        }
        api.calls.clear();
        await tap(t, _reviewEvidence);
        expect(find.text(_evidenceUnavailable), findsOneWidget);
        expect(find.text(_confirmed), findsNothing);
        expect(find.textContaining('INR'), findsNothing);
        expect(find.text(_activeExceeds), findsNothing);
        expect(find.text(_invalidSchedule), findsNothing);
        expect(find.text(_reviewEvidence), findsNothing);
        expect(find.text(_refreshEvidence), findsNothing);
        expect(api.calls.map((r) => (r.method, r.path)), [
          ('GET', _membership),
          if (!loseBefore) ...[('GET', _integrity), ('GET', _membership)],
        ]);
        expect(api.lookups, 1);
      },
    );
  }

  testWidgets(
    'malformed or contradictory exact recorded evidence is never shown; explicit refresh can recover',
    (t) async {
      final api = _ReferenceFake();
      await openSchool(t, api);
      await tap(t, _entry);
      await submit(t, _candidate);
      final original = jsonEncode(_healthyEvidence);
      final invalid = <ResponseBody Function()>[
        () => _response(_healthyEvidence, status: 206),
        () => _response(_healthyEvidence, private: false),
        () => _response(_healthyEvidence, type: 'application/json, text/plain'),
        () => _response({..._healthyEvidence, 'remainingMinor': '59999'}),
        () => _response({..._healthyEvidence, 'grossRecordedMinor': '40501'}),
        () => _response({..._healthyEvidence, 'status': 'FULLY_RECORDED'}),
        () => _response({..._healthyEvidence, 'remainingMinor': '060000'}),
        () => _response({..._healthyEvidence, 'schoolToday': '2026-02-30'}),
        () => _response({..._healthyEvidence, 'currencyMinorDigits': 4}),
        () => _response({
          ..._reviewEvidenceFixture,
          'discrepancies': ['INVALID_LINE_SCHEDULE'],
        }),
        () => _response({
          ..._reviewEvidenceFixture,
          'discrepancies': ['INVALID_LINE_SCHEDULE', 'PRIVATE-CANARY'],
        }),
        () => _response({..._healthyEvidence, 'studentName': 'PRIVATE-CANARY'}),
        () => _response(
          null,
          raw: original.replaceFirst(
            '"currency":',
            r'"curr\u0065ncy":"USD","currency":',
          ),
        ),
        () => _response(null, raw: original.padRight(3073)),
      ];
      for (var i = 0; i < invalid.length; i++) {
        api.evidenceReply = (_) => invalid[i]();
        api.calls.clear();
        await tap(t, i == 0 ? _reviewEvidence : _refreshEvidence);
        expect(
          find.text(_evidenceUnavailable),
          findsOneWidget,
          reason: 'control $i',
        );
        expect(find.textContaining('INR'), findsNothing);
        expect(find.textContaining('PRIVATE-CANARY'), findsNothing);
        expect(find.text(_invalidSchedule), findsNothing);
        expect(find.text(_activeExceeds), findsNothing);
        expect(api.calls.map((r) => (r.method, r.path)), [
          ('GET', _membership),
          ('GET', _integrity),
        ]);
      }
      api.evidenceReply = null;
      api.calls.clear();
      await tap(t, _refreshEvidence);
      expect(
        find.text('Active internally recorded: INR 400.00'),
        findsOneWidget,
      );
      expect(api.calls.map((r) => (r.method, r.path)), [
        ('GET', _membership),
        ('GET', _integrity),
        ('GET', _membership),
      ]);
      expect(api.lookups, 1);
    },
  );

  for (final relock in [true, false]) {
    testWidgets(
      'late internal evidence is ignored after leaving scope (relock: $relock)',
      (t) async {
        final api = _ReferenceFake()..includeOther = true;
        final pending = Completer<ResponseBody>();
        api.evidenceReply = (_) => pending.future;
        await openSchool(t, api, narrow: relock);
        await tap(t, _entry);
        await submit(t, _candidate);
        expect(api.evidenceReads, 0);
        await tap(t, _reviewEvidence, settle: false);
        for (var i = 0; i < 30 && api.evidenceReads == 0; i++) {
          await t.pump(const Duration(milliseconds: 30));
        }
        expect(api.evidenceReads, 1);
        final request = api.calls.last;
        expect(request.path, _integrity);
        if (relock) {
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          await t.pump();
        } else {
          await t.tap(find.byTooltip('Back'));
          await t.pumpAndSettle();
          await t.tap(find.byTooltip('Back'));
          await t.pumpAndSettle();
          await tap(t, 'Stone Slide');
          await tap(t, _entry);
        }
        expect(request.cancelToken?.isCancelled, isTrue);
        final readsBeforeLateResponse = api.calls.length;
        pending.complete(_response(_healthyEvidence));
        await t.pumpAndSettle();
        expect(api.calls.length, readsBeforeLateResponse);
        if (relock) {
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          await t.pumpAndSettle();
        }
        expect(find.text(_confirmed), findsNothing);
        expect(find.textContaining('INR'), findsNothing);
        expect(find.text(_reviewEvidence), findsNothing);
        expect(find.text(_refreshEvidence), findsNothing);
        expect(api.evidenceReads, 1);
        expect(api.lookups, 1);
        expect(
          api.calls
              .skip(readsBeforeLateResponse)
              .map((r) => (r.method, r.path)),
          [if (relock) ('GET', _membership)],
        );
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'healthy internal amounts and disclaimer remain reachable at narrow large-text size',
    (t) async {
      final api = _ReferenceFake();
      await openSchool(t, api, narrow: true);
      await tap(t, _entry);
      await submit(t, _candidate);
      await tap(t, _reviewEvidence);
      final scrollable = find.byType(Scrollable).first;
      for (final text in [
        'Internal records only. This does not confirm payment, bank settlement or accounting entries.',
        'Invoice remainder after active internal records: INR 600.00',
      ]) {
        final visible = find.text(text).hitTestable();
        for (var i = 0; i < 12 && visible.evaluate().isEmpty; i++) {
          await t.drag(scrollable, const Offset(0, -110));
          await t.pumpAndSettle();
        }
        expect(visible, findsOneWidget);
      }
      expect(t.takeException(), isNull);
      expect(api.evidenceReads, 1);
      expect(api.lookups, 1);
    },
  );

  testWidgets(
    'fees.manage and fees.issue do not show the lookup or fetch fees',
    (t) async {
      final api = _ReferenceFake(first: ['fees.manage', 'fees.issue']);
      await openSchool(t, api);
      await t.drag(find.byType(Scrollable).first, const Offset(0, -1000));
      await t.pumpAndSettle();
      expect(find.text(_entry), findsNothing);
      expect(api.calls.map((r) => r.path), [_membership]);
    },
  );

  testWidgets(
    'invalid attempted references never enter traffic or show a different match',
    (t) async {
      final api = _ReferenceFake();
      await openSchool(t, api);
      await tap(t, _entry);
      api.calls.clear();
      var control = 0;
      for (final input in [
        '',
        'FEE-23',
        '$_candidate?',
        'FEE-Ｏ059B02C76DF9371D1A50F8317C7ECAF',
        '     $_candidate ',
        '\t$_candidate',
        'https://localhost/$_candidate',
      ]) {
        await submit(t, input);
        expect(
          find.text(_invalid),
          findsOneWidget,
          reason: 'control ${control++}',
        );
        expect(find.text(_confirmed), findsNothing);
      }
      // EditableText normally removes line feeds at its IME boundary.
      // Prove the form itself still refuses a noncanonical controller value.
      t.widget<TextField>(find.byType(TextField)).controller!.text =
          '$_candidate\n';
      await tap(t, _submit);
      expect(find.text(_invalid), findsOneWidget);
      expect(api.calls, isEmpty);
    },
  );

  testWidgets(
    '404 and incomplete or contradictory locators stay neutral without opening details',
    (t) async {
      final api = _ReferenceFake();
      await openSchool(t, api);
      await tap(t, _entry);
      final original = jsonEncode(_locator);
      final invalid = <ResponseBody>[
        _response(null, status: 404, raw: ''),
        _response(_locator, status: 206),
        _response(_locator, ranged: true),
        _response(_locator, private: false),
        _response(_locator, type: 'text/plain'),
        _response(_locator, status: 302),
        _response({..._locator, 'state': 'ISSUED'}),
        _response({..._locator, 'issuedAt': '2026-02-30T04:45:00Z'}),
        _response({
          ..._locator,
          'issuedAt': '2026-12-11T10:15:00.123456001+05:30',
        }),
        _response({..._locator, 'id': 'invalid'}),
        _response(
          null,
          raw: original.replaceFirst(
            '"planId":',
            r'"pl\u0061nId":"old","planId":',
          ),
        ),
        _response(null, raw: original.padRight(1025)),
      ];
      for (var i = 0; i < invalid.length; i++) {
        api.reply = (_) => invalid[i];
        await submit(t, _missing);
        expect(find.text(_unverified), findsOneWidget, reason: 'control $i');
        expect(find.text(_confirmed), findsNothing);
        expect(find.textContaining(_missing), findsNothing);
        expect(
          t.widget<TextField>(find.byType(TextField)).controller!.text,
          isEmpty,
        );
      }
      expect(api.lookups, invalid.length);
      expect(
        api.calls.every((r) => r.path == _membership || r.path == _lookup),
        isTrue,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'current grant before and after read is necessary and previous result clears',
    (t) async {
      final api = _ReferenceFake();
      await openSchool(t, api);
      await tap(t, _entry);
      api.noStoreBefore = true;
      await submit(t, _candidate);
      expect(api.lookups, 0);
      expect(find.text(_unverified), findsOneWidget);
      api.noStoreBefore = false;
      api.partialAfter = true;
      await submit(t, _candidate);
      expect(api.lookups, 1);
      expect(find.text(_unverified), findsOneWidget);
      api.partialAfter = false;
      await submit(t, _candidate);
      expect(find.text(_confirmed), findsOneWidget);
      api.lookups = 0;
      api.denyAfter = true;
      await submit(t, _candidate);
      expect(api.lookups, 1);
      expect(find.text(_confirmed), findsNothing);
      expect(find.text(_unverified), findsOneWidget);
      expect(api.calls.last.path, _membership);
    },
  );

  testWidgets('relock cancels a pending lookup without late result or retry', (
    t,
  ) async {
    final pending = Completer<ResponseBody>();
    final api = _ReferenceFake()..reply = (_) => pending.future;
    await openSchool(t, api);
    await tap(t, _entry);
    await submit(t, _candidate, settle: false);
    for (var i = 0; i < 30 && api.lookups == 0; i++) {
      await t.pump(const Duration(milliseconds: 35));
    }
    expect(api.lookups, 1);
    final request = api.calls.last;
    expect(request.path, _lookup);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    expect(request.cancelToken?.isCancelled, isTrue);
    pending.complete(_response(_locator));
    await t.pumpAndSettle();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text(_confirmed), findsNothing);
    expect(find.textContaining(_candidate), findsNothing);
    expect(api.lookups, 1);
  });

  testWidgets(
    'after Back only explicit input in the new school can look up a match',
    (t) async {
      final pending = Completer<ResponseBody>();
      final api = _ReferenceFake()..includeOther = true;
      api.reply = (r) =>
          r.path == _lookup ? pending.future : _response(_locator);
      await openSchool(t, api);
      await tap(t, _entry);
      await submit(t, _candidate, settle: false);
      for (var i = 0; i < 30 && api.lookups == 0; i++) {
        await t.pump(const Duration(milliseconds: 30));
      }
      expect(api.lookups, 1);
      final request = api.calls.last;
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(request.cancelToken?.isCancelled, isTrue);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      await tap(t, 'Stone Slide');
      await tap(t, _entry);
      pending.complete(_response(_locator));
      await t.pumpAndSettle();
      expect(find.text(_confirmed), findsNothing);
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      expect(api.lookups, 1);
      await submit(t, _candidate);
      expect(find.text(_confirmed), findsOneWidget);
      expect(api.calls.where((r) => r.method == 'POST').map((r) => r.path), [
        _lookup,
        _lookupB,
      ]);
    },
  );

  Future<void> submitReceipt(
    WidgetTester t, {
    String reference = _receiptReference,
    bool settle = true,
  }) async {
    final field = find.byWidgetPredicate(
      (w) =>
          w is TextField &&
          w.decoration?.labelText == 'Known receipt reference',
    );
    if (field.hitTestable().evaluate().isEmpty) {
      await t.scrollUntilVisible(
        field.hitTestable(),
        90,
        scrollable: find.byType(Scrollable).first,
      );
    }
    expect(t.widget<TextField>(field).obscureText, isTrue);
    await t.enterText(field, reference);
    await t.pumpAndSettle();
    await tap(t, _receiptSubmit, settle: settle);
  }

  testWidgets(
    'staff can verify one known recorded receipt without opening an invoice ledger',
    (t) async {
      final api = _ReferenceFake();
      await openSchool(t, api, narrow: true);
      await tap(t, _entry);
      expect(find.text(_receiptEntry), findsNothing);
      await submit(t, _candidate);
      expect(find.text(_confirmed), findsOneWidget);
      api.calls.clear();
      await tap(t, _receiptEntry);
      expect(api.calls, isEmpty);
      for (final invalid in [
        'RCPT-abc',
        'RCPT-00000000000000000000000000000000',
        '$_receiptReference ',
        _receiptReference.toLowerCase(),
      ]) {
        await submitReceipt(t, reference: invalid);
        expect(api.calls, isEmpty);
      }
      await submitReceipt(t);
      expect(find.text(_receiptActive), findsOneWidget);
      expect(api.calls.map((r) => (r.method, r.path)), [
        ('GET', _membership),
        ('GET', _integrity),
        ('GET', _receiptPath),
        ('GET', _membership),
      ]);
      final point = api.calls[2];
      expect(point.queryParameters, {'limit': 1, 'after': _receiptAfter});
      expect(point.followRedirects, isFalse);
      expect(point.data, isNull);
      expect(point.headers['Cache-Control'], 'no-store');
      for (final hidden in [
        _receiptReference,
        _receiptId,
        _receiptAfter,
        '2026-12-13',
        'INR',
        'Cash',
      ]) {
        expect(find.textContaining(hidden), findsNothing);
      }
      api.receiptReply = (_) => _response(
        _receiptLedger([
          {
            ..._receiptRow,
            'reversed': true,
            'reversedAt': '2026-12-13T04:10:00Z',
          },
        ]),
      );
      await submitReceipt(t);
      expect(find.text(_receiptActive), findsNothing);
      expect(find.text(_receiptReversed), findsOneWidget);
      expect(find.textContaining('refund'), findsOneWidget);
      expect(api.receiptReads, 2);
      expect(api.lookups, 1);

      // A syntactically valid point at ordinal 1 has an explicit nil cursor;
      // an empty point never falls back to another receipt page.
      api.calls.clear();
      api.receiptReply = (_) => _response(_receiptLedger([]));
      await submitReceipt(
        t,
        reference: 'RCPT-00000000000000000000000000000001',
      );
      expect(find.text(_receiptUnverified), findsOneWidget);
      expect(
        api.calls.where((r) => r.path == _receiptPath).single.queryParameters,
        {'limit': 1, 'after': '00000000-0000-0000-0000-000000000000'},
      );
      expect(api.receiptReads, 3);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'receipt point never discloses an adjacent row or conflicting private response',
    (t) async {
      final api = _ReferenceFake();
      await openSchool(t, api);
      await tap(t, _entry);
      await submit(t, _candidate);
      await tap(t, _receiptEntry);
      await submitReceipt(t);
      expect(find.text(_receiptActive), findsOneWidget);
      final neighbor = {
        ..._receiptRow,
        'id': '6c7de460-14c2-4954-a12e-000000000083',
        'receiptReference': 'RCPT-6C7DE46014C24954A12E000000000083',
        'reversed': true,
        'reversedAt': '2026-12-13T04:10:00Z',
      };
      for (final reply in <ResponseBody Function()>[
        () => _response(_receiptLedger([neighbor])),
        () => _response(_receiptLedger([])),
        () => _response(_receiptLedger([_receiptRow, neighbor])),
        () => _response(_receiptLedger([_receiptRow], currency: 'USD')),
        () => _response(_receiptLedger([_receiptRow]), status: 206),
        () => _response(_receiptLedger([_receiptRow]), ranged: true),
        () => _response(_receiptLedger([_receiptRow]), private: false),
      ]) {
        api.receiptReply = (_) => reply();
        await submitReceipt(t);
        expect(find.text(_receiptActive), findsNothing);
        expect(find.text(_receiptReversed), findsNothing);
        expect(find.text(_receiptUnverified), findsOneWidget);
        expect(
          find.textContaining(neighbor['receiptReference']! as String),
          findsNothing,
        );
      }
      api.evidenceReply = (_) => _response(_healthyEvidence, ranged: true);
      final receiptsRead = api.receiptReads;
      await submitReceipt(t);
      expect(api.receiptReads, receiptsRead);
      expect(find.text(_receiptUnverified), findsOneWidget);
      api.evidenceReply = null;
      api.receiptReply = null;
      await submitReceipt(t);
      expect(find.text(_receiptActive), findsOneWidget);
      expect(api.receiptReads, receiptsRead + 1);
      expect(api.lookups, 1);
    },
  );

  for (final ranged in [true, false]) {
    testWidgets(
      'invalid receipt point recovers before stream cleanup: ranged=$ranged',
      (t) async {
        final api = _ReferenceFake();
        await openSchool(t, api);
        await tap(t, _entry);
        await submit(t, _candidate);
        await tap(t, _receiptEntry);
        await submitReceipt(t);
        expect(find.text(_receiptActive), findsOneWidget);
        final cleanup = Completer<void>();
        final body = StreamController<Uint8List>(
          onCancel: () => cleanup.future,
        );
        api.receiptReply = (_) => ResponseBody(
          body.stream,
          200,
          headers: {
            'content-type': ['application/json'],
            'cache-control': ['no-store'],
            if (ranged) 'content-range': ['bytes 0-9/10'],
          },
        );
        try {
          api.calls.clear();
          await submitReceipt(t, settle: false);
          if (!ranged) body.add(Uint8List(4097));
          for (
            var i = 0;
            i < 30 && find.text(_receiptUnverified).evaluate().isEmpty;
            i++
          ) {
            await t.pump(const Duration(milliseconds: 20));
          }
          expect(cleanup.isCompleted, isFalse);
          expect(find.text(_receiptActive), findsNothing);
          expect(find.text(_receiptUnverified), findsOneWidget);
          final point = api.calls.last;
          expect(point.path, _receiptPath);
          expect(point.cancelToken?.isCancelled, isTrue);
        } finally {
          cleanup.complete();
          unawaited(body.close());
        }
        api.receiptReply = null;
        await submitReceipt(t);
        expect(find.text(_receiptActive), findsOneWidget);
        expect(api.receiptReads, 3);
      },
    );
  }

  for (final phase in ['before', 'after', 'relock']) {
    testWidgets('known receipt observation is retired on $phase', (t) async {
      final api = _ReferenceFake()..includeOther = true;
      await openSchool(t, api);
      await tap(t, _entry);
      await submit(t, _candidate);
      await tap(t, _receiptEntry);
      api.calls.clear();
      if (phase == 'before') api.first = ['fees.manage'];
      if (phase == 'after') api.denyReceiptAfter = true;
      if (phase == 'relock') {
        final pending = Completer<ResponseBody>();
        api.receiptReply = (_) => pending.future;
        await submitReceipt(t, settle: false);
        for (var i = 0; i < 30 && api.receiptReads == 0; i++) {
          await t.pump(const Duration(milliseconds: 30));
        }
        expect(api.receiptReads, 1);
        final point = api.calls.last;
        expect(point.path, _receiptPath);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await t.pump();
        expect(point.cancelToken?.isCancelled, isTrue);
        pending.complete(_response(_receiptLedger([_receiptRow])));
        await t.pumpAndSettle();
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpAndSettle();
        expect(api.receiptReads, 1);
      } else {
        await submitReceipt(t);
        expect(api.receiptReads, phase == 'before' ? 0 : 1);
        expect(find.text(_unverified), findsOneWidget);
        expect(api.calls.last.path, _membership);
      }
      expect(find.text(_receiptActive), findsNothing);
      expect(find.text(_receiptReversed), findsNothing);
      expect(find.textContaining(_receiptReference), findsNothing);
      expect(api.calls.every((r) => r.method == 'GET'), isTrue);
    });
  }
}
