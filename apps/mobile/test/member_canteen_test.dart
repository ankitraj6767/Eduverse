import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable, Size, TextField;

import 'my_children_test.dart' show activeMember, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _base = '/api/v1/schools/$schoolId/my-canteen';
const _cap = '$_base/capabilities';
const _list = '$_base/menus';
const _today = '2028-02-29';
const _notice =
    'This menu lists planned foods only. It does not provide allergy, dietary or health information.';
String _id(int n) => '25faf405-46c1-4d93-835f-${n.toString().padLeft(12, '0')}';
String _detail(int n) => '$_list/${_id(n)}';
Map<String, Object?> _capability({String? day = _today, bool enabled = true}) =>
    {'enabled': enabled, 'schoolToday': day, 'disclaimer': _notice};
Map<String, Object?> _menu(int n) => {
  'id': _id(n),
  'categoryLabel': 'Community lunch',
  'servingOn': _today,
  'startsAt': '12:05',
  'endsAt': '13:10',
  'timezone': 'Asia/Kolkata',
  'foods': ['Masala rice', 'Lentil stew'],
  'disclaimer': _notice,
};
(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [activeMember]),
  _cap => (200, _capability()),
  _list => (200, [_menu(1)]),
  _ when r.path == _detail(1) => (200, _menu(1)),
  _ => (404, null),
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(activeMember);
  final forbidden = failure(DirectoryFailureKind.forbidden);
  final invalid = failure(DirectoryFailureKind.invalidResponse);
  final staleDate = failure(DirectoryFailureKind.invalidDate);

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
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

  Future<CanteenDates> todayDates() async => CanteenDates.review(
    await directory.canteenWindow(school),
    _today,
    _today,
  )!;

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
    double step = 130,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      step,
      maxScrolls: 100,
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
            WorkspaceRuntime(session, directory),
          ),
        ],
        child: const EduverseApp(initialLocation: '/workspace'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oak Grove'));
    await tester.pumpAndSettle();
    await tap(tester, 'Canteen menus');
  }

  test(
    'member school day supplies inclusive UTC date-only carriers and bounds',
    () async {
      final adapter = DirectoryAdapter(_standard);
      await signIn(adapter);
      final window = await directory.canteenWindow(school);
      expect(window.schoolToday, DateTime.utc(2028, 2, 29));
      expect(window.earliest, DateTime.utc(2028, 1, 30));
      expect(window.latest, DateTime.utc(2028, 5, 29));
      expect(CanteenDates.review(window, '2028-01-30', _today), isNotNull);
      expect(CanteenDates.review(window, '2028-01-29', _today), isNull);
      expect(CanteenDates.review(window, '2028-01-30', '2028-03-01'), isNull);
      expect(
        CanteenDates.review(window, '2028-05-29', '2028-05-29'),
        isNotNull,
      );
      expect(CanteenDates.review(window, '2028-05-30', '2028-05-30'), isNull);
      expect(CanteenDates.review(window, '2027-02-29', _today), isNull);
      expect(CanteenDates.review(window, '2028-03-01', _today), isNull);
      expect(adapter.requests.map((r) => r.path), [_cap]);
    },
  );

  test(
    'exact date-bounded read and opaque cursor/detail with fresh capability on both sides',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _list
            ? (
                200,
                r.queryParameters['after'] == null
                    ? List.generate(50, (i) => _menu(i + 1))
                    : [_menu(51)],
              )
            : _standard(r),
      );
      await signIn(adapter);
      final dates = await todayDates();
      final page = await directory.publishedCanteenMenus(school, dates);
      final next = await directory.publishedCanteenMenus(
        school,
        dates,
        after: page.next,
      );
      expect(next.menus.single.category, 'Community lunch');
      expect(next.next, isNull);
      final exact = await directory.publishedCanteenMenu(
        school,
        dates,
        page.menus.first,
      );
      expect(exact.foods, ['Masala rice', 'Lentil stew']);
      expect(exact.servingOn, DateTime.utc(2028, 2, 29));
      expect(exact.opens, '12:05');
      expect(exact.closes, '13:10');
      expect(exact.servingTimezone, 'Asia/Kolkata');
      expect(adapter.requests.map((r) => r.path), [
        _cap,
        _cap,
        _list,
        _cap,
        _cap,
        _list,
        _cap,
        _cap,
        _detail(1),
        _cap,
      ]);
      expect(adapter.requests[5].queryParameters, {
        'from': _today,
        'to': _today,
        'limit': 50,
        'after': _id(50),
      });
      expect(
        adapter.requests.every(
          (r) =>
              r.method == 'GET' &&
              !r.followRedirects &&
              r.headers['Cache-Control'] == 'no-store',
        ),
        isTrue,
      );
    },
  );

  test(
    'wrong tenant, range, directory and lifecycle epoch reject before network',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _list
            ? (200, List.generate(50, (i) => _menu(i + 1)))
            : _standard(r),
      );
      await signIn(adapter);
      final window = await directory.canteenWindow(school);
      final dates = CanteenDates.review(window, _today, _today)!;
      final otherDates = CanteenDates.review(window, _today, '2028-03-01')!;
      final page = await directory.publishedCanteenMenus(school, dates);
      final before = adapter.requests.length;
      await expectLater(
        directory.publishedCanteenMenus(school, otherDates, after: page.next),
        forbidden,
      );
      await expectLater(
        directory.publishedCanteenMenu(school, otherDates, page.menus.first),
        forbidden,
      );
      await expectLater(
        directory.publishedCanteenMenu(
          SchoolMembership.fromJson(otherMember),
          dates,
          page.menus.first,
        ),
        forbidden,
      );
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).publishedCanteenMenu(school, dates, page.menus.first),
        forbidden,
      );
      session.suspendProtectedReads();
      await expectLater(
        directory.publishedCanteenMenus(school, dates),
        forbidden,
      );
      expect(adapter.requests, hasLength(before));
    },
  );

  test(
    'malformed, expanded and health or price claims reject entire page; changed detail fails closed',
    () async {
      await signIn(DirectoryAdapter(_standard));
      final dates = await todayDates();
      final good = await directory.publishedCanteenMenus(school, dates);
      for (final rows in [
        [_menu(1), _menu(1)],
        [_menu(2), _menu(1)],
        [
          {..._menu(1), 'state': 'DRAFT'},
        ],
        [
          {..._menu(1), 'price': 10},
        ],
        [
          {
            ..._menu(1),
            'foods': ['Dairy-free guarantee'],
          },
        ],
        [
          {
            ..._menu(1),
            'foods': ['Rice', 'rice'],
          },
        ],
        [
          {
            ..._menu(1),
            'foods': ['Rice', 'Stew \u202e'],
          },
        ],
        [
          {..._menu(1), 'servingOn': '2028-03-01'},
        ],
        [
          {..._menu(1), 'startsAt': '12:05+05:30'},
        ],
        [
          {..._menu(1), 'endsAt': '12:00'},
        ],
        [
          {..._menu(1), 'timezone': 'A/Not a zone'},
        ],
        [
          {..._menu(1), 'disclaimer': 'Suitable for everybody'},
        ],
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _list ? (200, rows) : _standard(r),
        );
        await expectLater(
          directory.publishedCanteenMenus(school, dates),
          invalid,
        );
      }
      dio.httpClientAdapter = DirectoryAdapter(
        (r) => r.path == _detail(1)
            ? (
                200,
                {
                  ..._menu(1),
                  'foods': ['Lentil stew', 'Masala rice'],
                },
              )
            : _standard(r),
      );
      await expectLater(
        directory.publishedCanteenMenu(school, dates, good.menus.single),
        forbidden,
      );
    },
  );

  test(
    'school midnight or module revocation after read suppresses results',
    () async {
      var caps = 0;
      var revoke = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path != _cap) return _standard(r);
        caps++;
        return (
          200,
          caps < 3
              ? _capability()
              : revoke
              ? _capability(day: null, enabled: false)
              : _capability(day: '2028-03-01'),
        );
      });
      await signIn(adapter);
      final dates = await todayDates();
      await expectLater(
        directory.publishedCanteenMenus(school, dates),
        staleDate,
      );
      expect(adapter.requests.map((r) => r.path), [_cap, _cap, _list, _cap]);
      revoke = true;
      caps = 1;
      await expectLater(
        directory.publishedCanteenMenus(school, dates),
        forbidden,
      );
      expect(adapter.requests.skip(4).map((r) => r.path), [_cap, _list, _cap]);
    },
  );

  testWidgets('off capability never exposes a date or issues menu reads', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) => r.path == _cap
          ? (200, _capability(day: null, enabled: false))
          : _standard(r),
    );
    await open(tester, adapter);
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Show published menus'), findsNothing);
    expect(adapter.requests.map((r) => r.path), [membershipPath, _cap]);
  });

  testWidgets(
    'narrow large-text flow reviews school dates and reads scoped names/time only',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.55;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(_standard);
      await open(tester, adapter);
      expect(find.textContaining('February 29, 2028'), findsOneWidget);
      expect(adapter.requests.map((r) => r.path), [membershipPath, _cap]);
      await tap(tester, 'Show published menus');
      expect(adapter.requests.where((r) => r.path == _detail(1)), isEmpty);
      await tap(tester, 'Community lunch');
      expect(
        find.textContaining('12:05 to 13:10 · Asia/Kolkata'),
        findsOneWidget,
      );
      expect(find.text(_notice), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Masala rice').hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Masala rice'), findsOneWidget);
      expect(find.text(_id(1)), findsNothing);
      expect(find.text('Order'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'withdrawal removes existing food names and no class or student proof is attempted',
    (tester) async {
      var withdrawn = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == _detail(1) && withdrawn ? (404, null) : _standard(r),
      );
      await open(tester, adapter);
      await tap(tester, 'Show published menus');
      await tap(tester, 'Community lunch');
      expect(find.text('Masala rice'), findsOneWidget);
      withdrawn = true;
      await tap(tester, 'Refresh menu details');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Masala rice'), findsNothing);
      expect(
        adapter.requests.skip(1).every((r) => r.path.startsWith(_base)),
        isTrue,
      );
    },
  );

  testWidgets(
    'inactive workspace cancels menu request and hides late foods upon resume',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _detail(1) ? pending.future : _standard(r),
      );
      await open(tester, adapter);
      await tap(tester, 'Show published menus');
      await tap(tester, 'Community lunch', settle: false);
      for (var i = 0; i < 20 && adapter.requests.last.path != _detail(1); i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final old = adapter.requests.last;
      expect(old.path, _detail(1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _menu(1)));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Masala rice'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _detail(1)), hasLength(1));
    },
  );
  test('adjacent range retains its inclusive length and school bounds', () async {
    await signIn(DirectoryAdapter(_standard));
    final window = await directory.canteenWindow(school);
    final aroundLeap = CanteenDates.review(window, '2028-02-28', _today)!;
    final prior = aroundLeap.adjacent(next: false)!;
    final next = aroundLeap.adjacent(next: true)!;
    expect(prior.from, DateTime.utc(2028, 2, 26));
    expect(prior.to, DateTime.utc(2028, 2, 27));
    expect(next.from, DateTime.utc(2028, 3, 1));
    expect(next.to, DateTime.utc(2028, 3, 2));
    final earliest = CanteenDates.review(window, '2028-01-30', '2028-01-31')!;
    final latest = CanteenDates.review(window, '2028-05-28', '2028-05-29')!;
    expect(earliest.adjacent(next: false), isNull);
    expect(latest.adjacent(next: true), isNull);
  });

  testWidgets('adjacent reviews use first pages and do not prefetch', (
    tester,
  ) async {
    const adjacent = '2028-03-01';
    final adapter = DirectoryAdapter((r) {
      if (r.path == _list && r.queryParameters['from'] == adjacent) {
        return (200, [
          {
            ..._menu(2),
            'categoryLabel': 'Next school day lunch',
            'servingOn': adjacent,
          },
        ]);
      }
      return _standard(r);
    });
    await open(tester, adapter);
    await tap(tester, 'Show published menus');
    expect(find.text('Community lunch'), findsOneWidget);
    expect(adapter.requests.where((r) => r.path == _list), hasLength(1));
    await tap(tester, 'Next menu dates');
    expect(find.text('Next school day lunch'), findsOneWidget);
    expect(find.text('Community lunch'), findsNothing);
    await tap(tester, 'Previous menu dates');
    expect(find.text('Community lunch'), findsOneWidget);
    expect(find.text('Next school day lunch'), findsNothing);
    expect(
      adapter.requests.where((r) => r.path == _list).map((r) => r.queryParameters),
      [
        {'from': _today, 'to': _today, 'limit': 50},
        {'from': adjacent, 'to': adjacent, 'limit': 50},
        {'from': _today, 'to': _today, 'limit': 50},
      ],
    );
    expect(adapter.requests.where((r) => r.path.startsWith('$_list/')), isEmpty);
  });

  for (final change in ['unchanged', 'module disabled', 'school day elapsed']) {
    testWidgets('back to exact menu page is reauthorized: $change', (
      tester,
    ) async {
      var returning = false;
      final selected = {..._menu(51), 'categoryLabel': 'Exact later page lunch'};
      final adapter = DirectoryAdapter((r) {
        if (r.path == _cap && returning) {
          if (change == 'module disabled') {
            return (200, _capability(day: null, enabled: false));
          }
          if (change == 'school day elapsed') {
            return (200, _capability(day: '2028-03-01'));
          }
        }
        if (r.path == _list) {
          return (
            200,
            r.queryParameters['after'] == _id(50)
                ? [selected]
                : [for (var i = 1; i <= 50; i++) _menu(i)],
          );
        }
        if (r.path == _detail(51)) return (200, selected);
        return _standard(r);
      });
      await open(tester, adapter);
      await tap(tester, 'Show published menus');
      await tap(tester, 'Next page', step: 550);
      expect(find.text('Community lunch'), findsNothing);
      await tap(tester, 'Exact later page lunch');
      expect(find.text('Masala rice'), findsOneWidget);
      returning = true;
      final before = adapter.requests.length;
      await tap(tester, 'Back to the menu list');
      expect(find.text('Masala rice'), findsNothing);
      expect(find.text('Community lunch'), findsNothing);
      if (change == 'unchanged') {
        expect(find.text('Exact later page lunch'), findsOneWidget);
        final after = adapter.requests.skip(before);
        expect(after.map((r) => r.path), [_cap, _list, _cap]);
        expect(
          after.singleWhere((r) => r.path == _list).queryParameters,
          {'from': _today, 'to': _today, 'limit': 50, 'after': _id(50)},
        );
      } else {
        expect(find.text('Exact later page lunch'), findsNothing);
        expect(
          find.text(
            change == 'module disabled'
                ? 'Access no longer available'
                : 'Menu dates need to be refreshed',
          ),
          findsOneWidget,
        );
        expect(adapter.requests.skip(before).map((r) => r.path), [_cap]);
      }
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'invalid typed school dates are not sent until explicitly corrected',
    (tester) async {
      final adapter = DirectoryAdapter(_standard);
      await open(tester, adapter);
      final last = find.byType(TextField).last;
      await tester.ensureVisible(last);
      await tester.enterText(last, '2028-04-31');
      await tap(tester, 'Show published menus');
      expect(
        find.textContaining('Enter dates in YYYY-MM-DD order'),
        findsOneWidget,
      );
      expect(adapter.requests.map((r) => r.path), [membershipPath, _cap]);
      await tester.ensureVisible(last);
      await tester.enterText(last, '2028-03-01');
      await tap(tester, 'Show published menus');
      expect(
        adapter.requests.singleWhere((r) => r.path == _list).queryParameters,
        {'from': _today, 'to': '2028-03-01', 'limit': 50},
      );
    },
  );
}
