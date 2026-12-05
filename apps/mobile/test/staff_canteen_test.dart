import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show FilledButton, ListView, Scrollable, Size, TextField;

import 'my_children_test.dart' show activeMember, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/canteen';
const _member = '/api/v1/schools/$schoolId/my-canteen/capabilities';
const _caps = '$_root/capabilities';
const _categories = '$_root/categories';
const _staffEntry = 'Review staff meal schedules';
final _staff = {...activeMember, 'permissions': ['canteen.read']};
final _wrongSchool = {...otherMember, 'permissions': ['canteen.read']};
const _zone = 'Asia/Kolkata';
const _date = '2027-11-07';
const _food = 'Synthetic lentil soup';

String _id(int number) =>
    '745ca638-bdb3-4b7a-ba86-${number.toString().padLeft(12, '0')}';
String _menus(int category) => '$_categories/${_id(category)}/menus';
String _detail(int category, int menu) => '${_menus(category)}/${_id(menu)}';

Map<String, Object?> _cap({bool read = true}) => {
  'canRead': read,
  'canConfigureCategories': false,
  'canDraft': false,
  'canPublish': false,
  'schoolToday': _date,
  'timezone': _zone,
  'guidance': 'Enter food names only.',
};

Map<String, Object?> _category(int number) => {
  'id': _id(number),
  'code': 'MEAL_$number',
  'label': 'Meal category $number',
  'enabled': number == 1,
  'revision': 0,
};

Map<String, Object?> _menu(int number, {String state = 'DRAFT'}) => {
  'id': _id(number),
  'categoryLabel': 'Original lunch',
  'servingOn': _date,
  'startsAt': '12:15',
  'endsAt': '13:00',
  'timezone': _zone,
  'foods': [_food],
  'state': state,
  'revision': 2,
};

class _RangeAdapter extends DirectoryAdapter {
  _RangeAdapter(this.partialPath, this.partialStatus, super.reply);

  final String partialPath;
  final int partialStatus;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (options.path != partialPath) return super.fetch(options, data, cancel);
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode(_menu(21)),
      partialStatus,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        'content-range': ['bytes 0-99/1000'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_staff);
  final forbidden = failure(DirectoryFailureKind.forbidden);
  final invalid = failure(DirectoryFailureKind.invalidResponse);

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

  test('each explicit page and exact detail holds two fresh grant proofs', () async {
    final adapter = DirectoryAdapter((request) {
      return switch (request.path) {
        membershipPath => (200, [_staff, _wrongSchool]),
        _caps => (200, _cap()),
        _categories when request.queryParameters['after'] == _id(12) =>
          (200, [_category(13)]),
        _categories => (200, List.generate(12, (i) => _category(i + 1))),
        _ when request.path == _menus(1) =>
          (200, [_menu(21), _menu(22, state: 'PUBLISHED')]),
        _ when request.path == _detail(1, 21) => (200, _menu(21)),
        _ => (404, null),
      };
    });
    await signIn(adapter);

    for (final actor in [
      activeMember,
      {...activeMember, 'permissions': ['canteen.menus.manage', 'canteen.menus.publish']},
    ]) {
      await expectLater(
        directory.staffCanteenCategories(SchoolMembership.fromJson(actor), cancel: CancelToken()),
        forbidden,
      );
    }
    expect(adapter.requests, isEmpty);
    final first = await directory.staffCanteenCategories(school, cancel: CancelToken());
    final next = await directory.staffCanteenCategories(
      school, after: first.next, cancel: CancelToken(),
    );
    expect(next.rows.single.label, 'Meal category 13');
    expect(next.next, isNull);
    expect(adapter.requests[7].queryParameters, {'limit': 12, 'after': _id(12)});

    final menuPage = await directory.staffCanteenMenus(
      school, first.rows.first, cancel: CancelToken(),
    );
    expect(menuPage.rows.map((row) => row.state), [
      StaffCanteenMenuState.draft, StaffCanteenMenuState.published,
    ]);
    final before = adapter.requests.length;
    await expectLater(
      directory.staffCanteenMenu(school, first.rows[1], menuPage.rows.first, cancel: CancelToken()),
      forbidden,
    );
    await expectLater(
      directory.staffCanteenMenus(SchoolMembership.fromJson(_wrongSchool), first.rows.first, cancel: CancelToken()),
      forbidden,
    );
    expect(adapter.requests, hasLength(before));
    final exact = await directory.staffCanteenMenu(
      school, first.rows.first, menuPage.rows.first, cancel: CancelToken(),
    );
    expect(exact.foods, [_food]);
    expect([exact.menu.startsAt, exact.menu.endsAt, exact.menu.timezone], ['12:15', '13:00', _zone]);
    expect(adapter.requests.skip(before).map((r) => r.path), [
      membershipPath, _caps, _detail(1, 21), membershipPath, _caps,
    ]);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    expect(adapter.requests.every((r) => r.headers['Cache-Control'] == 'no-store'), isTrue);
  });

  test('disabled catalogue and non-increasing page never expose private menus', () async {
    var read = false;
    final adapter = DirectoryAdapter((request) => switch (request.path) {
      membershipPath => (200, [_staff]),
      _caps => (200, _cap(read: read)),
      _categories => (200, [_category(1), _category(1)]),
      _ => (404, null),
    });
    await signIn(adapter);
    await expectLater(
      directory.staffCanteenCategories(school, cancel: CancelToken()),
      forbidden,
    );
    expect(adapter.requests.map((r) => r.path), [membershipPath, _caps]);
    read = true;
    await expectLater(
      directory.staffCanteenCategories(school, cancel: CancelToken()),
      invalid,
    );
    expect(adapter.requests.last.path, _categories);
  });

  test('revoked read during exact response and mismatched identity never show details', () async {
    var invalidId = true;
    var revoked = false;
    final adapter = DirectoryAdapter((request) {
      return switch (request.path) {
        membershipPath => (200, [revoked ? activeMember : _staff]),
        _caps => (200, _cap()),
        _categories => (200, [_category(1)]),
        _ when request.path == _menus(1) => (200, [_menu(21)]),
        _ when request.path == _detail(1, 21) => (() {
          if (invalidId) return (200, _menu(22));
          revoked = true;
          return (200, _menu(21));
        })(),
        _ => (404, null),
      };
    });
    await signIn(adapter);
    final categories = await directory.staffCanteenCategories(school, cancel: CancelToken());
    final category = categories.rows.single;
    final menus = await directory.staffCanteenMenus(school, category, cancel: CancelToken());
    for (final badId in [true, false]) {
      invalidId = badId;
      await expectLater(
        directory.staffCanteenMenu(school, category, menus.rows.single, cancel: CancelToken()),
        forbidden,
      );
    }
    expect(adapter.requests.last.path, membershipPath);
  });

  for (final status in [200, 206]) {
    test('ranged $status exact staff menu cannot be displayed', () async {
      final adapter = _RangeAdapter(_detail(1, 21), status, (request) => switch (request.path) {
        membershipPath => (200, [_staff]),
        _caps => (200, _cap()),
        _categories => (200, [_category(1)]),
        _ when request.path == _menus(1) => (200, [_menu(21)]),
        _ => (404, null),
      });
      await signIn(adapter);
      final cats = await directory.staffCanteenCategories(school, cancel: CancelToken());
      final category = cats.rows.single;
      final menus = await directory.staffCanteenMenus(school, category, cancel: CancelToken());
      await expectLater(
        directory.staffCanteenMenu(school, category, menus.rows.single, cancel: CancelToken()),
        invalid,
      );
      expect(adapter.requests.last.path, _detail(1, 21));
    });
  }

  testWidgets('small Canteen viewport keeps member form and staff paging usable', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 480);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    var staffRevoked = false;
    final adapter = DirectoryAdapter((request) => switch (request.path) {
      membershipPath => (200, [staffRevoked ? activeMember : _staff]),
      _member => (
        200,
        {'enabled': true, 'schoolToday': _date, 'disclaimer': 'Planned foods only.'},
      ),
      _caps => (200, _cap()),
      _categories when request.queryParameters['after'] == _id(12) =>
        (200, [_category(13)]),
      _categories => (200, List.generate(12, (i) => _category(i + 1))),
      _ when request.path == _menus(13) &&
             request.queryParameters['after'] == _id(32) =>
        (200, [_menu(33)]),
      _ when request.path == _menus(13) =>
        (200, List.generate(12, (i) => _menu(i + 21))),
      _ when request.path == _detail(13, 33) => (200, _menu(33)),
      _ => (404, null),
    });
    await signIn(adapter);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWithValue(WorkspaceRuntime(session, directory)),
        ],
        child: const EduverseApp(initialLocation: '/workspace'),
      ),
    );
    await tester.pumpAndSettle();

    Finder pageScroll() => find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first;

    Future<void> tapInList(String label) async {
      final item = find.text(label).hitTestable();
      final scroll = pageScroll();
      expect(scroll, findsOneWidget);
      await tester.scrollUntilVisible(
        item,
        120,
        maxScrolls: 100,
        scrollable: scroll,
      );
      await tester.tap(item);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    await tapInList('Oak Grove');
    await tapInList('Canteen menus');
    final memberScroll = pageScroll();
    expect(memberScroll, findsOneWidget);
    await tester.scrollUntilVisible(
      find.widgetWithText(FilledButton, 'Show published menus').hitTestable(),
      120,
      scrollable: memberScroll,
    );
    expect(tester.takeException(), isNull);
    expect(adapter.requests.where((r) => r.path.startsWith(_root)), isEmpty);
    await tester.tap(find.text(_staffEntry).hitTestable());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Next page').hitTestable(), findsNothing);
    await tapInList('Next page');
    expect(
      adapter.requests
          .where((request) => request.path == _categories)
          .map((request) => request.queryParameters)
          .toList(),
      [{'limit': 12}, {'limit': 12, 'after': _id(12)}],
    );
    await tapInList('Meal category 13');
    await tapInList('Next page');
    await tapInList('Original lunch');
    expect(find.text(_food), findsOneWidget);
    expect(adapter.requests.where((r) => r.path == _detail(13, 33)), hasLength(1));

    final beforeMenuBack = adapter.requests.length;
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    final menuBack = adapter.requests.skip(beforeMenuBack).toList();
    expect(menuBack.first.path, membershipPath);
    expect(menuBack.singleWhere((r) => r.path == _menus(13)).queryParameters, {
      'limit': 12,
      'after': _id(32),
    });
    expect(find.text(_food), findsNothing);
    expect(find.text('Original lunch'), findsOneWidget);

    final beforeCategoryBack = adapter.requests.length;
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final categoryBack = adapter.requests.skip(beforeCategoryBack).toList();
    expect(categoryBack.first.path, membershipPath);
    expect(categoryBack.singleWhere((r) => r.path == _categories).queryParameters, {
      'limit': 12,
      'after': _id(12),
    });
    expect(find.text('Meal category 13'), findsOneWidget);
    expect(find.text('Meal category 1'), findsNothing);

    await tapInList('Meal category 13');
    staffRevoked = true;
    final beforeRevokedBack = adapter.requests.length;
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(adapter.requests.skip(beforeRevokedBack).map((r) => r.path), [
      membershipPath,
    ]);
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.text('Meal category 13'), findsNothing);
    expect(find.text('Original lunch'), findsNothing);
    expect(find.text(_staffEntry), findsNothing);
    expect(tester.takeException(), isNull);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

  test('staff date lookup corroborates exact stored menu or a scoped empty result', () async {
    const day = _date;
    var currentMenu = <String, Object?>{'id': _id(21), 'state': 'DRAFT', 'revision': 2};
    var detailRevision = 2;
    var present = true;
    var allowed = true;
    final point = '$_categories/${_id(1)}/current-on-date';
    final adapter = DirectoryAdapter((r) => switch (r.path) {
      membershipPath => (200, [allowed ? _staff : activeMember]),
      _caps => (200, _cap()),
      _categories => (200, [_category(1)]),
      _ when r.path == point => (200, {
        'schoolId': schoolId, 'categoryId': _id(1), 'servingOn': day,
        'current': present ? currentMenu : null,
      }),
      _ when r.path == _detail(1, 21) => (200, {..._menu(21), 'revision': detailRevision}),
      _ => (404, null),
    });
    await signIn(adapter);
    final category = (await directory.staffCanteenCategories(school, cancel: CancelToken())).rows.single;
    Future<StaffCanteenServingDate> lookup([String date = day]) => directory
        .staffCanteenMenuOnDate(school, category, date, cancel: CancelToken());
    adapter.requests.clear();
    await expectLater(lookup('2027-02-29'), invalid);
    expect(adapter.requests, isEmpty);
    final found = await lookup();
    expect(found.menu?.state, StaffCanteenMenuState.draft);
    expect(found.foods, [_food]);
    expect(adapter.requests.map((r) => r.path),
        [membershipPath, _caps, point, _detail(1, 21), membershipPath, _caps]);
    expect(adapter.requests[2].queryParameters, {'day': day});

    detailRevision = 3;
    await expectLater(lookup(), invalid);
    detailRevision = 2;
    currentMenu = {...currentMenu, 'state': 'WITHDRAWN'};
    adapter.requests.clear();
    await expectLater(lookup(), invalid);
    expect(adapter.requests.map((r) => r.path), [membershipPath, _caps, point]);

    present = false;
    adapter.requests.clear();
    final empty = await lookup();
    expect(empty.menu, isNull);
    expect(empty.foods, isEmpty);
    expect(adapter.requests.map((r) => r.path),
        [membershipPath, _caps, point, membershipPath, _caps]);

    allowed = false;
    adapter.requests.clear();
    await expectLater(lookup(), forbidden);
    expect(adapter.requests.map((r) => r.path), [membershipPath]);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

  testWidgets('staff can find a menu by serving date without pagination or a write', (tester) async {
    final point = '$_categories/${_id(1)}/current-on-date';
    final adapter = DirectoryAdapter((r) => switch (r.path) {
      membershipPath => (200, [_staff]),
      _member => (200, {'enabled': true, 'schoolToday': _date, 'disclaimer': 'Planned foods only.'}),
      _caps => (200, _cap()),
      _categories => (200, [_category(1)]),
      _ when r.path == _menus(1) => (200, []),
      _ when r.path == point => (200, {
        'schoolId': schoolId, 'categoryId': _id(1), 'servingOn': _date,
        'current': {'id': _id(21), 'state': 'PUBLISHED', 'revision': 2},
      }),
      _ when r.path == _detail(1, 21) => (200, _menu(21, state: 'PUBLISHED')),
      _ => (404, null),
    });
    await signIn(adapter);
    await tester.pumpWidget(ProviderScope(
      overrides: [workspaceProvider.overrideWithValue(WorkspaceRuntime(session, directory))],
      child: const EduverseApp(initialLocation: '/workspace'),
    ));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final target = find.text(label).hitTestable();
      await tester.scrollUntilVisible(
        target, 130, maxScrolls: 50, scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    await tap('Oak Grove');
    await tap('Canteen menus');
    await tap(_staffEntry);
    await tap('Meal category 1');
    await tap('Find menu by serving date');
    expect(adapter.requests.where((r) => r.path == point), isEmpty);
    await tester.enterText(find.byType(TextField), _date);
    await tester.pumpAndSettle();
    await tap('Check serving date');
    expect(find.text('Saved serving-date menu'), findsOneWidget);
    expect(find.textContaining('Published · $_date'), findsOneWidget);
    expect(find.text(_food), findsOneWidget);
    expect(find.text('Publish'), findsNothing);
    expect(adapter.requests.where((r) => r.path == point), hasLength(1));
    expect(adapter.requests.where((r) => r.path == _detail(1, 21)), hasLength(1));
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

  for (final allowed in [false, true]) {
    testWidgets('staff meal review is an explicit addition, grant=$allowed', (tester) async {
      final adapter = DirectoryAdapter((request) => switch (request.path) {
        membershipPath => (200, [allowed ? _staff : activeMember]),
        _member => (200, {'enabled': true, 'schoolToday': _date, 'disclaimer': 'Planned foods only.'}),
        _caps => (200, _cap()),
        _categories => (200, [_category(1)]),
        _ when request.path == _menus(1) => (200, [_menu(21)]),
        _ when request.path == _detail(1, 21) => (200, _menu(21)),
        _ => (404, null),
      });
      await signIn(adapter);
      await tester.pumpWidget(ProviderScope(
        overrides: [workspaceProvider.overrideWithValue(WorkspaceRuntime(session, directory))],
        child: const EduverseApp(initialLocation: '/workspace'),
      ));
      await tester.pumpAndSettle();

      Future<void> tap(String label) async {
        final target = find.text(label).hitTestable();
        await tester.scrollUntilVisible(
          target, 130, maxScrolls: 100, scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap('Oak Grove');
      await tap('Canteen menus');
      expect(adapter.requests.where((r) => r.path.startsWith(_root)), isEmpty);
      expect(find.text(_staffEntry), allowed ? findsOneWidget : findsNothing);
      if (allowed) {
        await tap(_staffEntry);
        await tap('Meal category 1');
        expect(find.text(_food), findsNothing);
        await tap('Original lunch');
        expect(find.text(_food), findsOneWidget);
        expect(find.textContaining('Draft · $_date'), findsOneWidget);
        expect(find.text('Publish'), findsNothing);
        await tap('Back to saved menus');
        expect(find.text(_food), findsNothing);
      }
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    });
  }
}
