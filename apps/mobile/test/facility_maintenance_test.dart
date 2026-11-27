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

const _root = '/api/v1/schools/$schoolId/facilities';
const _catalogueCap = '$_root/capabilities';
const _cap = '$_root/maintenance/capabilities';
const _cats = '$_root/categories';
const _category = 'Synthetic classrooms';
const _roomLabel = 'Synthetic east lab';
const _summary = 'Ceiling fixture flickers';
const _reportGrant = 'facilities.maintenance.report';
const _catalogueGrant = 'facilities.catalog.read';
const _permissions = [_catalogueGrant, _reportGrant];
final _member = {...activeMember, 'permissions': _permissions};
String _catId(int n) =>
    '10a00300-e7d1-4457-a500-${n.toString().padLeft(12, '0')}';
String _roomId(int n) =>
    '20a00300-e7d1-4457-a500-${n.toString().padLeft(12, '0')}';
String _requestId(int n) =>
    '80a00300-e7d1-4457-a500-${n.toString().padLeft(12, '0')}';
final _items = '$_cats/${_catId(1)}/items';
final _room = '$_items/${_roomId(1)}';
final _roomTwo = '$_items/${_roomId(2)}';
final _own = '$_room/maintenance/my-requests';
final _detail = '$_own/${_requestId(1)}';
final _cancel = '$_detail/cancellation';

Map<String, Object?> _catalogue({bool read = true}) => {
  'canReadCatalogue': read,
  'canManageCatalogue': false,
  'canReadReservations': false,
  'canBook': false,
  'canManageReservations': false,
  'schoolToday': '2028-03-02',
  'timezone': 'Asia/Kolkata',
};
Map<String, bool> _grants({bool report = true}) => {
  'canReport': report,
  'canRead': true,
  'canManage': true,
};
Map<String, Object?> _place(
  int n, {
  String state = 'AVAILABLE',
  int revision = 0,
  String? label,
}) => {
  'id': _roomId(n),
  'categoryId': _catId(1),
  'code': 'LAB.$n',
  'label': label ?? (n == 1 ? _roomLabel : 'Synthetic other lab'),
  'capacity': 50,
  'state': state,
  'revision': revision,
};
Map<String, Object?> _request(
  int n, {
  String state = 'OPEN',
  int revision = 0,
}) => {
  'id': _requestId(n),
  'kind': 'LIGHTING',
  'summary': _summary,
  'state': state,
  'revision': revision,
  'reportedAt': '2028-03-01T05:10:00+05:30',
  'changedAt': revision == 0 ? '2028-02-29T23:40:00Z' : '2028-03-02T00:00:00Z',
};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [_member]),
  _catalogueCap => (200, _catalogue()),
  _cap => (200, _grants()),
  _cats => (
    200,
    [
      {
        'id': _catId(1),
        'code': 'ROOMS',
        'label': _category,
        'enabled': true,
        'revision': 0,
      },
    ],
  ),
  _ when r.path == _items => (200, [_place(1), _place(2)]),
  _ when r.path == _room => (200, _place(1)),
  _ when r.path == _roomTwo => (200, _place(2)),
  _ when r.path == _own && r.method == 'POST' => (
    201,
    {'id': _requestId(2), 'state': 'OPEN', 'revision': 0},
  ),
  _ when r.path == _own => (200, [_request(1)]),
  _ when r.path == _detail => (200, _request(1)),
  _ when r.path == _cancel && r.method == 'PUT' => (
    200,
    {'id': _requestId(1), 'state': 'CANCELLED', 'revision': 1},
  ),
  _ => (404, null),
};

Matcher _issue(MaintenanceWriteIssue issue) => throwsA(
  isA<MaintenanceWriteFailure>().having((value) => value.issue, 'issue', issue),
);

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_member);
  final denied = failure(DirectoryFailureKind.forbidden);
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

  Future<List<PrivateFacility>> authorized(
    DirectoryAdapter adapter, {
    SchoolMembership? forSchool,
  }) async {
    await signIn(adapter);
    final actor = forSchool ?? school;
    final category = (await directory.facilityCategories(actor)).rows.single;
    return (await directory.categoryFacilities(actor, category)).rows;
  }

  Future<void> tap(
    WidgetTester tester,
    String text, {
    bool settle = true,
  }) async {
    final target = find.text(text).hitTestable();
    await tester.scrollUntilVisible(
      target,
      135,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester,
    DirectoryAdapter adapter, {
    bool enter = true,
  }) async {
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
    await tap(tester, 'School facilities');
    await tap(tester, _category);
    await tap(tester, _roomLabel);
    if (enter) await tap(tester, 'My maintenance requests');
  }

  Future<void> compose(WidgetTester tester, String text) async {
    await tap(tester, 'Report a physical issue');
    await tap(tester, 'Lighting');
    final field = find.byType(TextField);
    await tester.scrollUntilVisible(
      field.hitTestable(),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(field, text);
    await tester.pump();
    await tap(tester, 'Review maintenance report');
  }

  test(
    'catalogue scope alone and maintenance queue/manage flags never permit own requests',
    () async {
      var report = false;
      var catalogue = true;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _catalogueCap => (200, _catalogue(read: catalogue)),
          _cap => (200, _grants(report: report)),
          _ => _standard(r),
        },
      );
      final places = await authorized(adapter);
      final room = places.first;
      final before = adapter.requests.length;
      for (final permissions in [
        [_reportGrant],
        [_catalogueGrant],
        [
          _catalogueGrant,
          'facilities.maintenance.read',
          'facilities.maintenance.manage',
        ],
      ]) {
        final other = SchoolMembership.fromJson({
          ..._member,
          'permissions': permissions,
        });
        await expectLater(
          directory.ownFacilityMaintenance(other, room),
          denied,
        );
      }
      expect(adapter.requests.length, before);
      await expectLater(directory.ownFacilityMaintenance(school, room), denied);
      expect(adapter.requests.where((r) => r.path == _own), isEmpty);
      report = true;
      catalogue = false;
      await expectLater(directory.ownFacilityMaintenance(school, room), denied);
      expect(adapter.requests.where((r) => r.path == _own), isEmpty);
    },
  );

  test(
    'pagination and detail fresh proof tie school, room and foreground',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _own
            ? (
                200,
                r.queryParameters.containsKey('after')
                    ? [_request(51)]
                    : List.generate(50, (i) => _request(i + 1)),
              )
            : _standard(r),
      );
      final rooms = await authorized(adapter);
      final room = rooms.first;
      final first = await directory.ownFacilityMaintenance(school, room);
      final before = adapter.requests.length;
      await expectLater(
        directory.ownFacilityMaintenance(school, rooms.last, after: first.next),
        denied,
      );
      await expectLater(
        directory.ownFacilityMaintenance(
          SchoolMembership.fromJson({
            ...otherMember,
            'permissions': _permissions,
          }),
          room,
          after: first.next,
        ),
        denied,
      );
      expect(adapter.requests.length, before);
      final second = await directory.ownFacilityMaintenance(
        school,
        room,
        after: first.next,
      );
      expect(second.rows.single.summary, _summary);
      expect(second.next, isNull);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': _requestId(50),
      });
      final row = await directory.ownFacilityMaintenanceRequest(
        school,
        room,
        first.rows.first,
      );
      expect(row.reportedAt, DateTime.utc(2028, 2, 29, 23, 40));
      expect(adapter.requests.last.path, _detail);
      expect(
        adapter.requests.every(
          (r) =>
              r.method == 'GET' &&
              !r.followRedirects &&
              r.headers['Cache-Control'] == 'no-store',
        ),
        isTrue,
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      await expectLater(
        directory.ownFacilityMaintenanceRequest(school, room, first.rows.first),
        denied,
      );
    },
  );

  test('strict own record state, chronology and response shape', () async {
    Map<String, Object?> row = _request(1);
    final adapter = DirectoryAdapter(
      (r) => r.path == _own ? (200, [row]) : _standard(r),
    );
    final room = (await authorized(adapter)).first;
    for (final patch in <Map<String, Object?>>[
      {'actorId': _requestId(2)},
      {'summary': 'First\nSecond'},
      {'summary': 'Invisible\u202E text'},
      {'kind': 'UNSUPPORTED'},
      {'state': 'RESOLVED', 'revision': 0},
      {'state': 'DECLINED', 'revision': 3},
      {'changedAt': '2028-02-29'},
      {'reportedAt': '2028-02-30T05:00:00Z'},
    ]) {
      row = {..._request(1), ...patch};
      await expectLater(
        directory.ownFacilityMaintenance(school, room),
        invalid,
      );
    }
    row = _request(1, state: 'TRIAGED', revision: 1);
    expect(
      (await directory.ownFacilityMaintenance(
        school,
        room,
      )).rows.single.canCancel,
      isFalse,
    );
  });

  test(
    'review seals only plain physical facts and retests fresh room label and state',
    () async {
      Map<String, Object?> exact = _place(1);
      final adapter = DirectoryAdapter(
        (r) => r.path == _room ? (200, exact) : _standard(r),
      );
      final room = (await authorized(adapter)).first;
      for (final suspect in [
        'Write to test@example.invalid',
        'Open https://example.invalid',
        'Call +91 12345 67890',
        'Two\nlines',
        '\u2028Hidden line',
        ' ',
        'a' * 121,
      ]) {
        expect(
          ReviewedMaintenanceReport.review(
            room,
            FacilityMaintenanceKind.lighting,
            suspect,
          ),
          isNull,
        );
      }
      final review = ReviewedMaintenanceReport.review(
        room,
        FacilityMaintenanceKind.lighting,
        '  $_summary  ',
      )!;
      Future<void> send() => directory.submitReviewedFacilityMaintenance(
        school,
        review,
        cancel: CancelToken(),
      );
      exact = _place(1, state: 'RETIRED', revision: 2);
      await expectLater(send(), _issue(MaintenanceWriteIssue.stale));
      exact = _place(1, label: 'Renamed lab', revision: 1);
      await expectLater(send(), _issue(MaintenanceWriteIssue.stale));
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      exact = _place(1, state: 'UNAVAILABLE', revision: 1);
      await send();
      final write = adapter.requests.last;
      expect(write.path, _own);
      expect(write.method, 'POST');
      final payload = write.data as Map;
      expect(payload.keys.toSet(), {'kind', 'summary', 'operationId'});
      expect(payload['kind'], 'LIGHTING');
      expect(payload['summary'], _summary);
      expect(
        payload['operationId'],
        matches(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      );
    },
  );

  test(
    'wrong request identity and stale OPEN state prevent cancellation',
    () async {
      Map<String, Object?> exact = _request(1);
      final adapter = DirectoryAdapter(
        (r) => r.path == _detail ? (200, exact) : _standard(r),
      );
      final rooms = await authorized(adapter);
      final room = rooms.first;
      final reviewed = (await directory.ownFacilityMaintenance(
        school,
        room,
      )).rows.single;
      Future<void> send() => directory.cancelReviewedFacilityMaintenance(
        school,
        room,
        reviewed,
        cancel: CancelToken(),
      );
      exact = _request(2);
      await expectLater(send(), _issue(MaintenanceWriteIssue.denied));
      exact = _request(1, state: 'TRIAGED', revision: 1);
      await expectLater(send(), _issue(MaintenanceWriteIssue.stale));
      await expectLater(
        directory.cancelReviewedFacilityMaintenance(
          school,
          rooms.last,
          reviewed,
          cancel: CancelToken(),
        ),
        _issue(MaintenanceWriteIssue.denied),
      );
      expect(adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
      exact = _request(1);
      await send();
      expect(adapter.requests.last.path, _cancel);
      expect(adapter.requests.last.data, {'expectedRevision': 0});
    },
  );

  testWidgets(
    'narrow large text: only review then submit; unsupported contact rejects',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(_standard);
      await open(tester, adapter);
      await compose(tester, 'Call +91 12345 67890');
      expect(
        find.textContaining('without links or contact details'),
        findsOneWidget,
      );
      final field = find.byType(TextField);
      await tester.scrollUntilVisible(
        field.hitTestable(),
        -110,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(field, _summary);
      await tester.pump();
      await tap(tester, 'Review maintenance report');
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
      expect(find.text(_summary), findsOneWidget);
      await tap(tester, 'Submit maintenance report');
      expect(find.text('Maintenance report confirmed'), findsOneWidget);
      expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('unknown cancellation checks own history and never resends', (
    tester,
  ) async {
    var attempted = false;
    final adapter = DirectoryAdapter((r) {
      if (r.path == _cancel) {
        attempted = true;
        return (503, null);
      }
      if (attempted && r.path == _own) {
        return (200, [_request(1, state: 'CANCELLED', revision: 1)]);
      }
      return _standard(r);
    });
    await open(tester, adapter);
    await tap(tester, _summary);
    await tap(tester, 'Review maintenance cancellation');
    expect(attempted, isFalse);
    await tap(tester, 'Confirm maintenance cancellation');
    expect(attempted, isTrue);
    await tester.tap(find.text('Check my maintenance requests'));
    await tester.pumpAndSettle();
    expect(find.text('Lighting · Cancelled'), findsOneWidget);
    expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
    expect(find.textContaining('Retry'), findsNothing);
  });

  testWidgets('catalogue-only users cannot locate own maintenance or queue', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) => r.path == membershipPath
          ? (
              200,
              [
                {
                  ..._member,
                  'permissions': [
                    _catalogueGrant,
                    'facilities.maintenance.read',
                  ],
                },
              ],
            )
          : _standard(r),
    );
    await open(tester, adapter, enter: false);
    expect(find.text('My maintenance requests'), findsNothing);
    expect(
      adapter.requests.where((r) => r.path.contains('/maintenance')),
      isEmpty,
    );
  });

  testWidgets(
    'app lock discards a pending report and ignores its late receipt',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final started = Completer<void>();
      final adapter = DirectoryAdapter((r) {
        if (r.method == 'POST') {
          started.complete();
          return pending.future;
        }
        return _standard(r);
      });
      await open(tester, adapter);
      await compose(tester, _summary);
      await tap(tester, 'Submit maintenance report', settle: false);
      await tester.pump();
      for (var i = 0; i < 30 && !started.isCompleted; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(started.isCompleted, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      pending.complete((
        201,
        {'id': _requestId(2), 'state': 'OPEN', 'revision': 0},
      ));
      await tester.pump();
      expect(find.text('Maintenance report confirmed'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Oak Grove'), findsOneWidget);
      expect(find.text(_summary), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    },
  );
}
