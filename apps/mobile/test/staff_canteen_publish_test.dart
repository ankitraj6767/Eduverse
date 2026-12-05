import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scrollable;

import 'my_children_test.dart' show activeMember, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/canteen';
const _categories = '$_root/categories';
const _memberCaps = '/api/v1/schools/$schoolId/my-canteen/capabilities';
const _category = '745ca638-bdb3-4b7a-ba86-000000000001';
const _menu = '745ca638-bdb3-4b7a-ba86-000000000021';
const _peer = '745ca638-bdb3-4b7a-ba86-000000000022';
const _menus = '$_categories/$_category/menus';
const _detail = '$_menus/$_menu';
const _actions = '$_detail/actions';
const _state = '$_detail/state';
const _date = '2027-11-07';
final _readOnly = {...activeMember, 'permissions': ['canteen.read']};
final _readerPublisher = {...activeMember, 'permissions': ['canteen.read', 'canteen.menus.publish']};
final _otherPublisher = {...otherMember, 'permissions': ['canteen.read', 'canteen.menus.publish']};

Map<String, Object?> _menuBody({
  String id = _menu, int revision = 2, String state = 'DRAFT',
  String label = 'Original lunch', String food = 'Synthetic lentil soup',
}) => {
  'id': id, 'categoryLabel': label, 'servingOn': _date,
  'startsAt': '12:15', 'endsAt': '13:00', 'timezone': 'Asia/Kolkata',
  'foods': [food], 'state': state, 'revision': revision,
};

class _Fixture {
  bool allowed = true;
  bool moduleAvailable = true;
  bool grant = true;
  bool networkLoss = false;
  bool revokeAfterSend = false;
  bool respondedWithoutWriting = false;
  int? partialActions;
  int? changeDraftAfterActions;
  Map<String, Object?> current = _menuBody();
  Map<String, Object?>? receiptOverride;

  (int, Object?) respond(RequestOptions request) {
    switch (request.path) {
      case membershipPath:
        return (200, [grant ? _readerPublisher : _readOnly, _otherPublisher]);
      case '$_root/capabilities':
        if (!moduleAvailable) return (403, null);
        return (200, {
          'canRead': true, 'canConfigureCategories': false,
          'canDraft': false, 'canPublish': grant, 'schoolToday': _date,
          'timezone': 'Asia/Kolkata', 'guidance': 'Enter food names only.',
        });
      case _memberCaps:
        return (200, {'enabled': true, 'schoolToday': _date, 'disclaimer': 'Planned foods only.'});
      case _categories:
        return (200, [{
          'id': _category, 'code': 'LUNCH', 'label': 'Lunch schedules',
          'enabled': true, 'revision': 0,
        }]);
      case _menus:
        return (200, [_menuBody(), _menuBody(id: _peer, label: 'Synthetic peer menu')]);
      case _detail:
        return (200, current);
      case _actions:
        if (changeDraftAfterActions case final int revision) {
          current = _menuBody(revision: revision);
        }
        return (partialActions ?? 200, {
          'canEdit': false, 'canPublish': allowed,
          'canAbandon': false, 'canWithdraw': false,
        });
      case _state:
        if (!respondedWithoutWriting) {
          current = _menuBody(
            revision: 3, state: 'PUBLISHED', label: 'Renamed lunch category',
          );
        }
        if (revokeAfterSend) grant = false;
        if (networkLoss) {
          throw DioException(requestOptions: request, type: DioExceptionType.connectionError);
        }
        return (200, receiptOverride ?? {'id': _menu, 'state': 'PUBLISHED', 'revision': 3});
    }
    return (404, null);
  }
}

class _CanteenPublishAdapter extends DirectoryAdapter {
  _CanteenPublishAdapter(this.fixture) : super(fixture.respond);
  final _Fixture fixture;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options, Stream<Uint8List>? data, Future<void>? cancel,
  ) async {
    requests.add(options);
    final (code, body) = fixture.respond(options);
    return ResponseBody.fromString(
      jsonEncode(body), code,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
        'cache-control': ['no-store'],
        if (options.path == _actions && fixture.partialActions != null)
          'content-range': ['bytes 0-19/200'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _Fixture fixture;
  late _CanteenPublishAdapter adapter;
  late StaffCanteenCategory category;
  late StaffCanteenMenu menu;
  final school = SchoolMembership.fromJson(_readerPublisher);
  final readOnly = SchoolMembership.fromJson(_readOnly);
  final foreign = SchoolMembership.fromJson(_otherPublisher);
  final forbidden = failure(DirectoryFailureKind.forbidden);
  final invalid = failure(DirectoryFailureKind.invalidResponse);

  Matcher publicationIssue(StaffCanteenPublicationIssue issue) => throwsA(
    isA<StaffCanteenPublicationFailure>().having((e) => e.issue, 'issue', issue),
  );

  List<RequestOptions> changes() =>
      adapter.requests.where((r) => r.method != 'GET').toList();

  Future<StaffCanteenPublishReview> review() => directory.reviewStaffCanteenPublication(
    school, category, menu, cancel: CancelToken(),
  );

  setUp(() async {
    fixture = _Fixture();
    adapter = _CanteenPublishAdapter(fixture);
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))..httpClientAdapter = adapter;
    directory = SchoolDirectory(dio, session);
    await session.restore();
    await session.signIn();
    category = (await directory.staffCanteenCategories(school, cancel: CancelToken()))
        .rows.single;
    menu = (await directory.staffCanteenMenus(school, category, cancel: CancelToken()))
        .rows.first;
    adapter.requests.clear();
  });

  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  test('exact review is read-only and the confirmed publication uses one CAS', () async {
    final ready = await review();
    expect(ready.foods, ['Synthetic lentil soup']);
    expect(adapter.requests.map((r) => r.path),
      [membershipPath, '$_root/capabilities', _detail, _actions,
        _detail, membershipPath, '$_root/capabilities']);
    expect(changes(), isEmpty);
    await directory.publishReviewedStaffCanteenDraft(school, ready, cancel: CancelToken());
    expect(changes().single.path, _state);
    expect(changes().single.method, 'PUT');
    final data = changes().single.data;
    expect(data is String ? jsonDecode(data) : data,
      {'state': 'PUBLISHED', 'expectedRevision': 2});
    expect(adapter.requests.any((r) => r.path.endsWith(_peer)), isFalse);
    await expectLater(
      directory.publishReviewedStaffCanteenDraft(school, ready, cancel: CancelToken()),
      publicationIssue(StaffCanteenPublicationIssue.attempted),
    );
    expect(changes(), hasLength(1));
  });

  test('read-only and other-school membership cannot reuse the exact selection', () async {
    for (final actor in [readOnly, foreign]) {
      await expectLater(
        directory.reviewStaffCanteenPublication(
          actor, category, menu, cancel: CancelToken(),
        ), forbidden,
      );
    }
    expect(adapter.requests, isEmpty);
  });

  test('native author and editor decisions and anomalous action responses fail closed', () async {
    fixture.allowed = false;
    await expectLater(review(), publicationIssue(StaffCanteenPublicationIssue.unavailable));
    fixture.allowed = true;
    fixture.partialActions = 206;
    await expectLater(review(), invalid);
    // A ranged 200 is also incomplete, never a usable action response.
    fixture.partialActions = 200;
    await expectLater(review(), invalid);
    expect(changes(), isEmpty);
  });

  test('revision race around native action proof makes the selection stale', () async {
    fixture.changeDraftAfterActions = 4;
    await expectLater(review(), publicationIssue(StaffCanteenPublicationIssue.stale));
    expect(changes(), isEmpty);
  });

  test('module or publish role removal after review prevents a PUT', () async {
    final ready = await review();
    fixture.moduleAvailable = false;
    await expectLater(directory.publishReviewedStaffCanteenDraft(
      school, ready, cancel: CancelToken()), forbidden);
    fixture.moduleAvailable = true;
    fixture.grant = false;
    await expectLater(directory.publishReviewedStaffCanteenDraft(
      school, ready, cancel: CancelToken()), forbidden);
    expect(changes(), isEmpty);
  });

  test('lost response permits exact neutral recovery, not another PUT', () async {
    final ready = await review();
    fixture.networkLoss = true;
    await expectLater(directory.publishReviewedStaffCanteenDraft(
      school, ready, cancel: CancelToken()),
      publicationIssue(StaffCanteenPublicationIssue.unconfirmed));
    expect(await directory.checkReviewedStaffCanteenPublication(
      school, ready, cancel: CancelToken()),
      StaffCanteenPublicationStatus.publicationRecorded);
    await expectLater(directory.publishReviewedStaffCanteenDraft(
      school, ready, cancel: CancelToken()),
      publicationIssue(StaffCanteenPublicationIssue.attempted));
    expect(changes(), hasLength(1));
    fixture.current = _menuBody(revision: 4, state: 'WITHDRAWN');
    await expectLater(directory.checkReviewedStaffCanteenPublication(
      school, ready, cancel: CancelToken()),
      publicationIssue(StaffCanteenPublicationIssue.unavailable));
    expect(changes(), hasLength(1));
  });

  test('missing write, foreign receipt or role loss never generates success', () async {
    final ready = await review();
    fixture.respondedWithoutWriting = true;
    fixture.receiptOverride = {'id': _peer, 'state': 'PUBLISHED', 'revision': 3};
    await expectLater(directory.publishReviewedStaffCanteenDraft(
      school, ready, cancel: CancelToken()),
      publicationIssue(StaffCanteenPublicationIssue.unconfirmed));
    expect(await directory.checkReviewedStaffCanteenPublication(
      school, ready, cancel: CancelToken()), StaffCanteenPublicationStatus.draftRecorded);
    fixture.grant = false;
    await expectLater(directory.checkReviewedStaffCanteenPublication(
      school, ready, cancel: CancelToken()), forbidden);
    expect(changes(), hasLength(1));
  });

  test('role loss immediately after an accepted response suppresses acknowledgement', () async {
    final ready = await review();
    fixture.revokeAfterSend = true;
    await expectLater(directory.publishReviewedStaffCanteenDraft(
      school, ready, cancel: CancelToken()),
      publicationIssue(StaffCanteenPublicationIssue.unconfirmed));
    expect(changes(), hasLength(1));
    expect(adapter.requests.last.path, membershipPath);
  });

  for (final (readOnly, loseReply) in [(true, false), (false, false), (false, true)]) {
    testWidgets('ordinary Canteen exact menu, read-only=$readOnly lost reply=$loseReply', (tester) async {
      // The application's ordinary staff route re-reads the exact menu;
      // fixture requests from the data-test setup must not enter assertions.
      fixture.grant = !readOnly;
      fixture.networkLoss = loseReply;
      await tester.pumpWidget(ProviderScope(
        overrides: [workspaceProvider.overrideWithValue(WorkspaceRuntime(session, directory))],
        child: const EduverseApp(initialLocation: '/workspace'),
      ));
      await tester.pumpAndSettle();

      Future<void> tapText(String label) async {
        final target = find.text(label).hitTestable();
        if (target.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            target, 120, maxScrolls: 50, scrollable: find.byType(Scrollable).first,
          );
        }
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      int actionChecks() => adapter.requests.where((r) => r.path == _actions).length;
      await tapText('Oak Grove');
      await tapText('Canteen menus');
      expect(actionChecks(), 0);
      expect(changes(), isEmpty);
      await tapText('Review staff meal schedules');
      await tapText('Lunch schedules');
      await tapText('Original lunch');
      expect(actionChecks(), 0);
      expect(changes(), isEmpty);
      expect(find.text('Confirm publication'), findsNothing);
      if (readOnly) {
        expect(find.text('Review draft for publication'), findsNothing);
        expect(find.text('Draft snapshot from when this page was opened'), findsNothing);
        expect(find.textContaining('Draft · $_date'), findsOneWidget);
        expect(find.text('Synthetic lentil soup'), findsOneWidget);
        expect(tester.takeException(), isNull);
        return;
      }
      expect(find.textContaining('Draft · $_date'), findsNothing);

      // The historical detail is still available to a publisher who only
      // wants to read. It is not a report of the current publication state.
      await tapText('Draft snapshot from when this page was opened');
      expect(find.text('Synthetic lentil soup'), findsOneWidget);
      expect(actionChecks(), 0);
      await tapText('Draft snapshot from when this page was opened');

      await tapText('Review draft for publication');
      expect(actionChecks(), 1);
      expect(find.text('Synthetic lentil soup'), findsOneWidget);
      expect(find.textContaining('Publication uses the current category name.'), findsOneWidget);
      expect(find.text('Confirm publication'), findsNothing);
      expect(changes(), isEmpty);
      await tapText('Continue to confirmation');
      expect(actionChecks(), 1);
      expect(changes(), isEmpty);

      await tapText('Confirm publication');
      expect(actionChecks(), 2);
      expect(changes().single.path, _state);
      expect(changes().single.method, 'PUT');
      final data = changes().single.data;
      expect(data is String ? jsonDecode(data) : data,
        {'state': 'PUBLISHED', 'expectedRevision': 2});
      expect(find.text('Confirm publication'), findsNothing);
      if (loseReply) {
        expect(find.text('Published this meal schedule in Eduverse.'), findsNothing);
        await tapText('Check exact current status');
        expect(find.text('Publication is recorded for the exact reviewed menu.'), findsOneWidget);
        expect(find.text('Published this meal schedule in Eduverse.'), findsNothing);
        await tapText('Check exact current status');
      } else {
        expect(find.text('Published this meal schedule in Eduverse.'), findsOneWidget);
      }

      expect(changes(), hasLength(1));
      expect(find.textContaining('Draft · $_date'), findsNothing);
      expect(adapter.requests.where((r) => r.path.startsWith('$_menus/$_peer')), isEmpty);
      expect(tester.takeException(), isNull);
    });
  }
}
