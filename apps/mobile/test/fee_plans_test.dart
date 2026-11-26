import 'dart:async';
import 'dart:ui' show Size;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/fee_currency.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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
