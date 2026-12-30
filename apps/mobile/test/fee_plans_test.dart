import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/fee_currency.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scrollable, TextField;

import 'workspace_directory_test.dart'
    show DirectoryAdapter, allowedSchool, restrictedSchool, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _memberships = '/api/v1/me/schools';
const _path = '/api/v1/schools/$schoolId/fee-plans';
const _planId = 'a011fe88-75a3-4fd1-8ab1-000000000001';
const _planPath = '$_path/$_planId';
const _yearId = 'c33f0baa-5d2d-4430-861a-e864231b1a95';
const _classId = 'b12efd11-35a6-41ff-9cd0-123456789123';
const _line = {
  'label': 'Term one dues',
  'amountMinor': 101,
  'dueOn': '2028-02-29',
};
final _feeRead = {
  ...allowedSchool,
  'permissions': ['fees.read'],
};
final _feeManage = {
  ...allowedSchool,
  'permissions': ['fees.manage'],
};

Map<String, Object?> _plan(int index) => {
  'id': 'a011fe88-75a3-4fd1-8ab1-${index.toString().padLeft(12, '0')}',
  'yearId': _yearId,
  'classId': index > 1 ? _classId : null,
  'label': 'School tuition plan $index',
  'currency': 'INR',
  'currencyMinorDigits': 2,
  'published': index > 1,
  'revision': index > 1 ? 1 : 0,
};

class _PublicationAdapter extends DirectoryAdapter {
  _PublicationAdapter() : super((_) => (404, null));
  Map<String, Object?> plan = _plan(1);
  List<Map<String, Object?>> lines = [_line];
  bool manage = true, lose = false, mutateReceipt = false;
  final writes = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions request, Stream<Uint8List>? data, Future<void>? cancel) async {
    requests.add(request);
    ResponseBody response(Object? body, [int status = 200]) => ResponseBody.fromString(jsonEncode(body), status,
        headers: {'content-type': ['application/json'], 'cache-control': ['no-store']});
    Map<String, Object?> detail() => {
      'plan': plan, 'lines': lines, 'totalMinor': lines.fold<int>(0, (sum, line) => sum + (line['amountMinor']! as int)),
    };
    if (request.path == _memberships) return response([manage ? _feeManage : _feeRead]);
    if (request.path == _path) return response([plan]);
    if (request.path == _planPath) return response(detail());
    if (request.path == '$_planPath/publication' && request.method == 'PUT') {
      writes.add(request);
      final body = request.data as Map<String, Object?>;
      expect(body['expectedRevision'], plan['revision']);
      plan = {...plan, 'published': body['published'], 'revision': (plan['revision']! as int) + 1};
      if (lose) return response(null, 503);
      if (mutateReceipt) return response({...detail(), 'totalMinor': 102});
      return response(detail());
    }
    return response(null, 404);
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_feeRead);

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

  Future<void> schoolTools(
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
  }

  Future<void> openPlans(WidgetTester tester, DirectoryAdapter adapter) async {
    await schoolTools(tester, adapter);
    final entry = find.text('Fee plans').hitTestable();
    await tester.scrollUntilVisible(entry, 150);
    await tester.tap(entry);
    await tester.pumpAndSettle();
  }

  test('exact publication and closure keep plan content unchanged, stale held review cannot send', () async {
    final adapter = _PublicationAdapter();
    dio.httpClientAdapter = adapter;
    await signIn();
    final manager = SchoolMembership.fromJson(_feeManage);
    Future<FeePlanDetails> selected() async => directory.readFeePlan(manager, (await directory.feePlans(manager)).plans.single.link);
    final basis = await selected();
    final review = await directory.prepareFeePublication(manager, basis, cancel: CancelToken());
    final held = await directory.prepareFeePublication(manager, basis, cancel: CancelToken());
    expect(review.targetPublished, isTrue);
    expect(await directory.confirmFeePublication(manager, review, cancel: CancelToken()), FeePublicationOutcome.recorded);
    expect(await directory.confirmFeePublication(manager, held, cancel: CancelToken()), FeePublicationOutcome.notSent);
    final closure = await directory.prepareFeePublication(manager, await selected(), cancel: CancelToken());
    expect(closure.targetPublished, isFalse);
    expect(await directory.confirmFeePublication(manager, closure, cancel: CancelToken()), FeePublicationOutcome.recorded);
    expect(adapter.writes.map((r) => r.data), [
      {'published': true, 'expectedRevision': 0}, {'published': false, 'expectedRevision': 1},
    ]);
    expect((await selected()).formattedTotal, 'INR 1.01');
  });

  test('read-only grant, stale money or revoked manage prevent dispatch', () async {
    final adapter = _PublicationAdapter();
    dio.httpClientAdapter = adapter;
    await signIn();
    final manager = SchoolMembership.fromJson(_feeManage);
    final basis = await directory.readFeePlan(manager, (await directory.feePlans(manager)).plans.single.link);
    expect(directory.canReviewFeePublication(school, basis), isFalse);
    final review = await directory.prepareFeePublication(manager, basis, cancel: CancelToken());
    adapter.lines = [{..._line, 'amountMinor': 102}];
    expect(await directory.confirmFeePublication(manager, review, cancel: CancelToken()), FeePublicationOutcome.notSent);
    adapter.lines = [_line];
    adapter.manage = false;
    expect(await directory.confirmFeePublication(manager, review, cancel: CancelToken()), FeePublicationOutcome.notSent);
    expect(adapter.writes, isEmpty);
  });

  test('lost or contradictory receipt is uncertain; exact GET only can observe next revision without later evidence', () async {
    final adapter = _PublicationAdapter();
    dio.httpClientAdapter = adapter;
    await signIn();
    final manager = SchoolMembership.fromJson(_feeManage);
    Future<FeePlanDetails> selected() async => directory.readFeePlan(manager, (await directory.feePlans(manager)).plans.single.link);
    final review = await directory.prepareFeePublication(manager, await selected(), cancel: CancelToken());
    adapter.mutateReceipt = true;
    expect(await directory.confirmFeePublication(manager, review, cancel: CancelToken()), FeePublicationOutcome.uncertain);
    expect(directory.canReviewFeePublication(manager, await selected()), isFalse);
    expect(await directory.checkFeePublication(manager, review, cancel: CancelToken()), FeePublicationOutcome.observed);
    final next = await directory.prepareFeePublication(manager, await selected(), cancel: CancelToken());
    adapter.lose = true;
    expect(await directory.confirmFeePublication(manager, next, cancel: CancelToken()), FeePublicationOutcome.uncertain);
    final epoch = session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch, revalidate: false);
    expect(await directory.checkFeePublication(manager, next, cancel: CancelToken()), FeePublicationOutcome.uncertain);
    expect(directory.canReviewFeePublication(manager, await selected()), isFalse);
    expect(adapter.writes, hasLength(2));
  });

  test('later observed revision never clears uncertainty on regressed exact next revision', () async {
    final adapter = _PublicationAdapter();
    dio.httpClientAdapter = adapter;
    await signIn();
    final manager = SchoolMembership.fromJson(_feeManage);
    Future<FeePlanDetails> selected() async => directory.readFeePlan(manager, (await directory.feePlans(manager)).plans.single.link);
    final review = await directory.prepareFeePublication(manager, await selected(), cancel: CancelToken());
    adapter.lose = true;
    expect(await directory.confirmFeePublication(manager, review, cancel: CancelToken()), FeePublicationOutcome.uncertain);
    adapter.plan = {...adapter.plan, 'revision': 2};
    expect(await directory.checkFeePublication(manager, review, cancel: CancelToken()), FeePublicationOutcome.uncertain);
    adapter.plan = {...adapter.plan, 'revision': 1};
    expect(await directory.checkFeePublication(manager, review, cancel: CancelToken()), FeePublicationOutcome.uncertain);
    expect(directory.canReviewFeePublication(manager, await selected()), isFalse);
    expect(await directory.confirmFeePublication(manager, review, cancel: CancelToken()), FeePublicationOutcome.notSent);
    expect(adapter.writes, hasLength(1));
  });

  testWidgets('manager reviews exact unchanged fee plan before publishing', (tester) async {
    final adapter = _PublicationAdapter();
    await openPlans(tester, adapter);
    await tester.tap(find.text('School tuition plan 1'));
    await tester.pumpAndSettle();
    final review = find.text('Review exact fee plan publication change').hitTestable();
    await tester.scrollUntilVisible(review, 100, maxScrolls: 30);
    await tester.tap(review);
    await tester.pumpAndSettle();
    expect(find.text('Requested status: Published'), findsOneWidget);
    expect(find.text('Unchanged planned total: INR 1.01'), findsOneWidget);
    expect(adapter.writes, isEmpty);
    final confirm = find.text('Confirm exact fee plan publication change').hitTestable();
    await tester.scrollUntilVisible(confirm, 100, maxScrolls: 30);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.textContaining('matching read-back were verified'), findsOneWidget);
    expect(adapter.writes, hasLength(1));
  });

  testWidgets('fee read opens explicit exact receipt cohort and returns to existing plans', (tester) async {
    const summaryPath = '/api/v1/schools/$schoolId/fee-recorded-receipt-summary';
    final adapter = DirectoryAdapter((r) => switch (r.path) {
      _memberships => (200, [_feeRead]),
      _path => (200, [_plan(1)]),
      summaryPath => (200, {
        'schoolId':schoolId,'currency':'INR','currencyMinorDigits':2,
        'from':'2028-01-01','to':'2028-01-31','schoolToday':'2028-02-01','timezone':'Asia/Kolkata',
        'days':[{'receivedOn':'2028-01-03','grossCount':2,'grossMinor':'201',
          'currentlyReversedCount':1,'currentlyReversedMinor':'101','currentlyActiveCount':1,'currentlyActiveMinor':'100'},
          {'receivedOn':'2028-01-05','grossCount':2,'grossMinor':'90071992547409931',
          'currentlyReversedCount':1,'currentlyReversedMinor':'90071992547409930','currentlyActiveCount':1,'currentlyActiveMinor':'1'}],
      }),
      _ => (404,null),
    });
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control','no-store');h.next(r);
    }));
    await openPlans(tester,adapter);
    Future<void> press(String label,{double step=120}) async {
      final target=find.text(label);
      await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first);
      await tester.pump();
      expect(target.hitTestable(),findsOneWidget);
      await tester.tap(target.hitTestable());await tester.pumpAndSettle();
    }
    await press('Recorded offline receipt summary');
    expect(adapter.requests.where((r)=>r.path==summaryPath),isEmpty);
    expect(find.textContaining('Current correction status at this check'),findsOneWidget);
    final values=['2028-01-01','2028-01-31','INR'];
    for(var i=0;i<values.length;i++){
      final input=find.byType(TextField).at(i);
      await tester.scrollUntilVisible(input,120,scrollable:find.byType(Scrollable).first);
      await tester.pump();await tester.enterText(input,values[i]);
    }
    await press('Check recorded receipt summary');
    final exact=adapter.requests.where((r)=>r.path==summaryPath).single;
    expect(exact.method,'GET');
    expect(exact.queryParameters,{'from':'2028-01-01','to':'2028-01-31','currency':'INR'});
    final active=find.text('Currently active: 1 · INR 1.00');
    await tester.scrollUntilVisible(active,120,scrollable:find.byType(Scrollable).first);
    await tester.pump();
    expect(active,findsOneWidget);
    final cohortTotal=find.text('Total of returned cohort');
    await tester.scrollUntilVisible(cohortTotal,120,scrollable:find.byType(Scrollable).first);
    await tester.pump();
    expect(cohortTotal,findsOneWidget);
    for(final label in [
      'Gross recorded total: 4 · INR 900,719,925,474,101.32',
      'Currently reversed total: 2 · INR 900,719,925,474,100.31',
      'Currently active total: 2 · INR 1.01',
    ]){
      final total=find.text(label);
      await tester.scrollUntilVisible(total,120,scrollable:find.byType(Scrollable).first);
      await tester.pump();
      expect(total,findsOneWidget);
    }
    await press('Return to fees',step:-140);
    expect(find.text('Fee plans'),findsOneWidget);
    expect(adapter.requests.where((r)=>r.path==summaryPath),hasLength(1));
    expect(adapter.requests.every((r)=>r.method=='GET'),isTrue);
  });

  test('formats exact integer minor units with server-declared scales', () {
    expect(FeeCurrency.tryParse('INR', 2)!.formatMinor(1), 'INR 0.01');
    expect(
      FeeCurrency.tryParse('INR', 2)!.formatMinor(199999999999),
      'INR 1,999,999,999.99',
    );
    expect(FeeCurrency.tryParse('JPY', 0)!.formatMinor(10001), 'JPY 10,001');
    expect(FeeCurrency.tryParse('KWD', 3)!.formatMinor(10001), 'KWD 10.001');
    expect(FeeCurrency.tryParse('XAA', 1)!.formatMinor(10001), 'XAA 1,000.1');
    expect(FeeCurrency.tryParse('USD', 4), isNull);
    expect(FeeCurrency.tryParse('USD', 2.0), isNull);
    expect(FeeCurrency.tryParse('inr', 2), isNull);
  });

  test('uses exact school/plan UUIDs, GET pagination and no-store', () async {
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        _path =>
          r.queryParameters['after'] == null
              ? (200, List.generate(50, (idx) => _plan(idx + 1)))
              : (200, [_plan(51)]),
        _planPath => (
          200,
          {
            'plan': _plan(1),
            'lines': [_line],
            'totalMinor': 101,
          },
        ),
        _ => (404, null),
      },
    );
    dio.httpClientAdapter = adapter;
    await signIn();
    final first = await directory.feePlans(school);
    final second = await directory.feePlans(school, after: first.next);
    final details = await directory.readFeePlan(school, first.plans.first.link);
    expect(second.plans.single.label, 'School tuition plan 51');
    expect(second.next, isNull);
    expect(details.formattedTotal, 'INR 1.01');
    expect(details.lines.single.dueOn, DateTime.utc(2028, 2, 29));
    expect(details.formattedAmount(details.lines.single), 'INR 1.01');
    expect(adapter.requests.map((r) => r.path), [_path, _path, _planPath]);
    expect(adapter.requests[1].queryParameters, {
      'limit': 50,
      'after': _plan(50)['id'],
    });
    for (final request in adapter.requests) {
      expect(request.method, 'GET');
      expect(request.headers['Authorization'], 'Bearer access-initial');
      expect(request.headers['Cache-Control'], 'no-store');
      expect(request.followRedirects, isFalse);
      expect(request.data, isNull);
    }
  });

  test(
    'binds links/cursors to directory, permissions, school and lifecycle',
    () async {
      final adapter = DirectoryAdapter(
        (_) => (200, List.generate(50, (idx) => _plan(idx + 1))),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final forbidden = failure(DirectoryFailureKind.forbidden);
      final restricted = SchoolMembership.fromJson(allowedSchool);
      await expectLater(directory.feePlans(restricted), forbidden);
      expect(adapter.requests, isEmpty);
      final read = await directory.feePlans(
        SchoolMembership.fromJson(_feeManage),
      );
      final first = read.plans.first.link;
      final otherSchool = SchoolMembership.fromJson({
        ...restrictedSchool,
        'permissions': ['fees.read'],
      });
      final otherDirectory = SchoolDirectory(dio, session);
      await expectLater(otherDirectory.readFeePlan(school, first), forbidden);
      await expectLater(directory.readFeePlan(otherSchool, first), forbidden);
      await expectLater(
        directory.feePlans(otherSchool, after: read.next),
        forbidden,
      );
      session.suspendProtectedReads();
      await expectLater(directory.readFeePlan(school, first), forbidden);
      await expectLater(
        directory.feePlans(school, after: read.next),
        forbidden,
      );
      expect(adapter.requests, hasLength(1));
    },
  );

  test(
    'rejects invalid IDs/scope/scale, mismatched totals and due dates',
    () async {
      final invalid = failure(DirectoryFailureKind.invalidResponse);
      await signIn();
      for (final rows in [
        [_plan(1), _plan(1)],
        [_plan(2), _plan(1)],
        [
          {..._plan(1), 'currencyMinorDigits': -1},
        ],
      ]) {
        dio.httpClientAdapter = DirectoryAdapter((_) => (200, rows));
        await expectLater(directory.feePlans(school), invalid);
      }
      dio.httpClientAdapter = DirectoryAdapter((_) => (200, [_plan(1)]));
      final link = (await directory.feePlans(school)).plans.single.link;
      final valid = {
        'plan': _plan(1),
        'lines': [_line],
        'totalMinor': 101,
      };
      for (final body in [
        {...valid, 'plan': _plan(2)},
        {
          ...valid,
          'plan': {..._plan(1), 'classId': _classId},
        },
        {
          ...valid,
          'plan': {..._plan(1), 'currencyMinorDigits': 3},
        },
        {...valid, 'totalMinor': 100},
        {
          ...valid,
          'lines': [
            {..._line, 'dueOn': '2027-02-29'},
          ],
        },
        {
          ...valid,
          'lines': [
            {..._line, 'amountMinor': 101.0},
          ],
        },
      ]) {
        dio.httpClientAdapter = DirectoryAdapter((_) => (200, body));
        await expectLater(directory.readFeePlan(school, link), invalid);
      }
    },
  );

  testWidgets('users without finance access have no entry or API call', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) => r.path == _memberships ? (200, [allowedSchool]) : (404, null),
    );
    await schoolTools(tester, adapter);
    expect(find.text('Fee plans'), findsNothing);
    expect(adapter.requests.map((r) => r.path), [_memberships]);
  });

  testWidgets(
    'shows plan status, planned total and dues at large text; refresh revokes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 650);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      var canRead = true;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _memberships => (200, [_feeManage]),
          _path => (200, [_plan(1), _plan(2)]),
          _planPath when canRead => (
            200,
            {
              'plan': _plan(1),
              'lines': [_line],
              'totalMinor': 101,
            },
          ),
          _planPath => (403, null),
          _ => (404, null),
        },
      );
      await openPlans(tester, adapter);
      expect(find.textContaining('Draft / unpublished'), findsOneWidget);
      final second = find.text('School tuition plan 2').hitTestable();
      await tester.scrollUntilVisible(second, 100);
      expect(find.textContaining('Published'), findsOneWidget);
      await tester.tap(find.text('School tuition plan 1'));
      await tester.pumpAndSettle();
      final due = find.textContaining('February 29, 2028').hitTestable();
      await tester.scrollUntilVisible(due, 150);
      expect(find.text('Planned total: INR 1.01'), findsOneWidget);
      expect(find.text('Term one dues'), findsOneWidget);
      expect(find.textContaining('student balance or a bill'), findsOneWidget);
      expect(find.text('Pay'), findsNothing);
      final refresh = find.text('Refresh fee plan').hitTestable();
      await tester.scrollUntilVisible(refresh, -130);
      canRead = false;
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Term one dues'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('leaving detail cancels its request and hides a late result', (
    tester,
  ) async {
    final reply = Completer<(int, Object?)>();
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        _memberships => (200, [_feeRead]),
        _path => (200, [_plan(1)]),
        _planPath => reply.future,
        _ => (404, null),
      },
    );
    await openPlans(tester, adapter);
    await tester.tap(find.text('School tuition plan 1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    final token = adapter.requests.last.cancelToken;
    expect(adapter.requests.last.path, _planPath);
    expect(token?.isCancelled, isFalse);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(token?.isCancelled, isTrue);
    reply.complete((
      200,
      {
        'plan': _plan(1),
        'lines': [_line],
        'totalMinor': 101,
      },
    ));
    await tester.pumpAndSettle();
    expect(find.text('Fee plans'), findsOneWidget);
    expect(find.text('Term one dues'), findsNothing);
  });

  testWidgets('distinguishes empty plans from denied access', (tester) async {
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        _memberships => (200, [_feeRead]),
        _path => (200, []),
        _ => (404, null),
      },
    );
    await openPlans(tester, adapter);
    expect(find.text('No fee plans are listed.'), findsOneWidget);
    expect(find.text('Access no longer available'), findsNothing);
    expect(find.text('Refresh fee plans'), findsOneWidget);
  });
}
