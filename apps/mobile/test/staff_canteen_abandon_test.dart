import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Offset, Scrollable;

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/canteen';
const _member = '/api/v1/schools/$schoolId/my-canteen/capabilities';
const _categories = '$_root/categories';
const _category = '745ca638-bdb3-4b7a-ba86-000000000001';
const _menu = '745ca638-bdb3-4b7a-ba86-000000000021';
const _menus = '$_categories/$_category/menus';
const _detail = '$_menus/$_menu';
const _actions = '$_detail/actions';
const _state = '$_detail/state';
const _archive = '$_detail/archived-disposition';
const _day = '2027-11-07';

Map<String, Object?> _row({String state = 'DRAFT', int revision = 2}) => {
  'id': _menu,
  'categoryLabel': 'Fixture lunch',
  'servingOn': _day,
  'startsAt': '12:15',
  'endsAt': '13:00',
  'timezone': 'Asia/Kolkata',
  'foods': ['Fictional tomato soup'],
  'state': state,
  'revision': revision,
};

class _AbandonFixture implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  final bool dual;
  bool manage = true;
  bool allowed = true;
  bool loseReceipt = false;
  bool apply = true;
  bool revokeAfterWrite = false;
  String servedDate = _day;
  String? archivedDate;
  String archivedDisposition = 'ABANDONED_DRAFT';
  Map<String, Object?> current = _row();

  _AbandonFixture({required this.dual});

  Iterable<RequestOptions> get writes =>
      requests.where((row) => row.method != 'GET');

  Map<String, Object?> get membership => {
    ...activeMember,
    'permissions': [
      'canteen.read',
      if (manage) 'canteen.menus.manage',
      if (dual) 'canteen.menus.publish',
    ],
  };

  ResponseBody response(Object? body, {int status = 200}) =>
      ResponseBody.fromString(
        jsonEncode(body),
        status,
        headers: {
          'content-type': ['application/json'],
          'cache-control': ['no-store'],
        },
      );

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? body,
    Future<void>? cancelFuture,
  ) async {
    requests.add(request);
    if (request.method != 'GET') {
      expect(request.path, _state);
      expect(request.method, 'PUT');
      final payload = request.data;
      expect(payload is String ? jsonDecode(payload) : payload, {
        'state': 'WITHDRAWN',
        'expectedRevision': 2,
      });
      expect(current['state'], 'DRAFT');
      if (apply) current = _row(state: 'WITHDRAWN', revision: 3);
      if (revokeAfterWrite) manage = false;
      if (loseReceipt) {
        throw DioException(
          requestOptions: request,
          type: DioExceptionType.connectionError,
        );
      }
      return response({'id': _menu, 'state': 'WITHDRAWN', 'revision': 3});
    }
    return switch (request.path) {
      membershipPath => response([membership]),
      '$_root/capabilities' => response({
        'canRead': true,
        'canConfigureCategories': false,
        'canDraft': manage,
        'canPublish': dual,
        'schoolToday': _day,
        'timezone': 'Asia/Kolkata',
        'guidance': 'Food names only.',
      }),
      _member => response({
        'enabled': true,
        'schoolToday': _day,
        'disclaimer': 'Food names only.',
      }),
      _categories => response([
        {
          'id': _category,
          'code': 'LUNCH',
          'label': 'Fixture lunch category',
          'enabled': true,
          'revision': 0,
        },
      ]),
      _menus => response([current]),
      _detail => response({...current, 'servingOn': servedDate}),
      _actions => response({
        'canEdit': true,
        'canPublish': dual,
        'canAbandon': allowed,
        'canWithdraw': false,
      }),
      _archive => _recorded(request),
      _ => fail('Only existing exact staff Canteen requests were expected.'),
    };
  }

  ResponseBody _recorded(RequestOptions request) {
    expect(request.queryParameters, {'day': _day});
    return response({
      'schoolId': schoolId,
      'categoryId': _category,
      'menuId': _menu,
      'servingOn': archivedDate ?? _day,
      'revision': 3,
      'disposition': archivedDisposition,
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _AbandonFixture fixture;
  late SchoolMembership school;
  late StaffCanteenCategory category;
  late StaffCanteenMenu draft;

  Future<void> prepare({bool dual = false}) async {
    fixture = _AbandonFixture(dual: dual);
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    await session.restore();
    await session.signIn();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = fixture;
    directory = SchoolDirectory(dio, session);
    school = SchoolMembership.fromJson(fixture.membership);
    category = (await directory.staffCanteenCategories(
      school,
      cancel: CancelToken(),
    )).rows.single;
    draft = (await directory.staffCanteenMenus(
      school,
      category,
      cancel: CancelToken(),
    )).rows.single;
    fixture.requests.clear();
    addTearDown(() {
      dio.close(force: true);
      session.dispose();
    });
  }

  Future<StaffCanteenAbandonReview> review([StaffCanteenMenu? selected]) =>
      directory.reviewStaffCanteenAbandon(
        school,
        category,
        selected ?? draft,
        cancel: CancelToken(),
      );

  Future<void> abandon(StaffCanteenAbandonReview checked) => directory
      .abandonReviewedStaffCanteenDraft(school, checked, cancel: CancelToken());

  Future<StaffCanteenAbandonStatus> check(StaffCanteenAbandonReview checked) =>
      directory.checkReviewedStaffCanteenAbandon(
        school,
        checked,
        cancel: CancelToken(),
      );

  Matcher issue(StaffCanteenAbandonIssue type) => throwsA(
    isA<StaffCanteenAbandonFailure>().having(
      (value) => value.issue,
      'issue',
      type,
    ),
  );

  test(
    'one exact reviewed terminal action requires current archived disposition',
    () async {
      await prepare();
      final checked = await review();
      expect(checked.foods, ['Fictional tomato soup']);
      expect(fixture.writes, isEmpty);
      await abandon(checked);
      expect(fixture.writes, hasLength(1));
      expect(
        fixture.requests.where((row) => row.path == _archive),
        hasLength(1),
      );
    },
  );

  test(
    'lost receipt uses exact read-only recovery; even another action cannot replay',
    () async {
      await prepare(dual: true);
      final checked = await review();
      final publish = await directory.reviewStaffCanteenPublication(
        school,
        category,
        draft,
        cancel: CancelToken(),
      );
      fixture.loseReceipt = true;
      await expectLater(
        abandon(checked),
        issue(StaffCanteenAbandonIssue.unconfirmed),
      );
      expect(fixture.requests.where((row) => row.path == _archive), isEmpty);
      expect(await check(checked), StaffCanteenAbandonStatus.abandonedDraft);
      await expectLater(
        abandon(checked),
        issue(StaffCanteenAbandonIssue.attempted),
      );
      await expectLater(
        directory.publishReviewedStaffCanteenDraft(
          school,
          publish,
          cancel: CancelToken(),
        ),
        throwsA(isA<StaffCanteenPublicationFailure>()),
      );
      expect(fixture.writes, hasLength(1));
    },
  );

  test(
    'a false receipt or a changed date/disposition never proves abandonment',
    () async {
      await prepare();
      final checked = await review();
      fixture.apply = false;
      await expectLater(
        abandon(checked),
        issue(StaffCanteenAbandonIssue.unconfirmed),
      );
      expect(await check(checked), StaffCanteenAbandonStatus.draftRecorded);
      expect(fixture.requests.where((row) => row.path == _archive), isEmpty);
      fixture.current = _row(state: 'WITHDRAWN', revision: 3);
      fixture.servedDate = '2027-11-08';
      await expectLater(
        check(checked),
        issue(StaffCanteenAbandonIssue.unconfirmed),
      );
      fixture.servedDate = _day;
      fixture.archivedDate = '2027-11-08';
      await expectLater(check(checked), throwsA(isA<DirectoryFailure>()));
      fixture.archivedDate = null;
      fixture.archivedDisposition = 'PUBLISHED_THEN_WITHDRAWN';
      await expectLater(
        check(checked),
        issue(StaffCanteenAbandonIssue.unconfirmed),
      );
      expect(fixture.writes, hasLength(1));
    },
  );

  test(
    'published, already withdrawn, wrong date or current role cannot dispatch',
    () async {
      await prepare(dual: true);
      final ready = await review();
      fixture.manage = false;
      await expectLater(abandon(ready), throwsA(isA<DirectoryFailure>()));
      fixture.manage = true;
      fixture.allowed = false;
      await expectLater(review(), throwsA(isA<DirectoryFailure>()));
      fixture.allowed = true;
      fixture.servedDate = '2027-11-08';
      await expectLater(review(), issue(StaffCanteenAbandonIssue.stale));
      fixture.servedDate = _day;
      for (final state in ['PUBLISHED', 'WITHDRAWN']) {
        fixture.current = _row(state: state, revision: 3);
        final selected = (await directory.staffCanteenMenus(
          school,
          category,
          cancel: CancelToken(),
        )).rows.single;
        fixture.requests.clear();
        await expectLater(
          review(selected),
          issue(StaffCanteenAbandonIssue.stale),
        );
        expect(fixture.requests, isEmpty);
      }
      expect(fixture.writes, isEmpty);
    },
  );

  test(
    'post-dispatch role revocation does not read disposition or claim success',
    () async {
      await prepare();
      final checked = await review();
      fixture.revokeAfterWrite = true;
      await expectLater(
        abandon(checked),
        issue(StaffCanteenAbandonIssue.unconfirmed),
      );
      expect(fixture.requests.where((row) => row.path == _archive), isEmpty);
      await expectLater(check(checked), throwsA(isA<DirectoryFailure>()));
      expect(fixture.writes, hasLength(1));
    },
  );

  testWidgets(
    'ordinary Canteen draft abandonment requires an explicit review and confirmation',
    (tester) async {
      await tester.runAsync(() => prepare());
      fixture.loseReceipt = true;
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

      Future<void> tap(String text) async {
        final target = find.text(text).hitTestable();
        for (var i = 0; i < 16 && target.evaluate().isEmpty; i++) {
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -110),
          );
          await tester.pumpAndSettle();
        }
        expect(target, findsOneWidget);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap('Oak Grove');
      await tap('Canteen menus');
      await tap('Review staff meal schedules');
      await tap('Fixture lunch category');
      await tap('Fixture lunch');
      expect(fixture.requests.where((row) => row.path == _actions), isEmpty);
      expect(fixture.writes, isEmpty);
      expect(find.text('Confirm abandon unpublished draft'), findsNothing);
      await tap('Review abandonment of this draft');
      expect(fixture.writes, isEmpty);
      expect(find.text('Fictional tomato soup'), findsOneWidget);
      await tap('Confirm abandon unpublished draft');
      expect(fixture.writes, hasLength(1));
      expect(
        find.text('Draft abandoned. The saved history is retained.'),
        findsNothing,
      );
      expect(fixture.requests.where((row) => row.path == _archive), isEmpty);
      await tap('Check recorded draft status');
      expect(
        find.text(
          'Recorded status: draft abandoned. The saved history is retained.',
        ),
        findsOneWidget,
      );
      expect(find.text('Confirm abandon unpublished draft'), findsNothing);
      expect(fixture.writes, hasLength(1));
    },
  );
}
