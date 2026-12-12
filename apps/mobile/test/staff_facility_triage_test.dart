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
    show AppLifecycleState, Scrollable;

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/facilities';
const _catalogue = '$_root/capabilities';
const _capabilities = '$_root/maintenance/capabilities';
const _categoryId = '10a00300-e7d1-4457-a500-000000000001';
const _roomId = '20a00300-e7d1-4457-a500-000000000001';
const _otherRoomId = '20a00300-e7d1-4457-a500-000000000002';
const _requestId = '80a00300-e7d1-4457-a500-000000000001';
const _otherRequest = '80a00300-e7d1-4457-a500-000000000002';
const _categories = '$_root/categories';
const _items = '$_categories/$_categoryId/items';
const _roomPath = '$_items/$_roomId';
const _queue = '$_roomPath/maintenance/requests';
const _request = '$_queue/$_requestId';
const _state = '$_request/state';
const _closedId = '80a00300-e7d1-4457-a500-000000000020';
const _closed = '$_queue/$_closedId';
const _roomLabel = 'Synthetic workshop';
const _privateText = 'Private synthetic issue details never rendered';
const _cataloguePermission = 'facilities.catalog.read';
const _reader = 'facilities.maintenance.read';
const _manager = 'facilities.maintenance.manage';

Map<String, Object?> _member({required bool read, required bool manage}) => {
  ...activeMember,
  'permissions': [
    _cataloguePermission,
    if (read) _reader,
    if (manage) _manager,
  ],
};

final class _TriageFixture implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  bool canRead = true;
  bool canManage = true;
  bool publicCache = false;
  bool partialQueue = false;
  bool invalidReceipt = false;
  bool loseReply = false;
  bool removeReadAfterSend = false;
  bool wrongExactId = false;
  bool duplicateSummary = false;
  bool triaged = false;
  bool paged = false;
  bool partialStatus = false;
  bool rangedStatus = false;
  bool combinedStatusMedia = false;
  bool denyAfterStatus = false;
  int exactStatus = 200;
  Completer<void>? resumeStatus;

  Iterable<RequestOptions> get closedReads =>
      requests.where((entry) => entry.path == _closed);
  Completer<void>? queued;
  Completer<void>? resume;
  int get puts => requests.where((entry) => entry.method == 'PUT').length;

  Map<String, Object?> room(String id) => {
    'id': id,
    'categoryId': _categoryId,
    'code': id == _roomId ? 'LAB.1' : 'LAB.2',
    'label': id == _roomId ? _roomLabel : 'Other workshop',
    'capacity': 50,
    'state': 'AVAILABLE',
    'revision': 0,
  };

  Map<String, Object?> item(String id) => {
    'id': id,
    'kind': 'LIGHTING',
    'summary': _privateText,
    'state': triaged ? 'TRIAGED' : 'OPEN',
    'revision': triaged ? 1 : 0,
    'reportedAt': '2028-03-01T05:10:00+05:30',
    'changedAt': triaged ? '2028-03-02T00:00:00Z' : '2028-02-29T23:40:00Z',
  };

  Map<String, Object?> _closedItem() => {
    ...item(_closedId),
    'state': 'RESOLVED',
    'revision': 3,
    'changedAt': '2028-03-03T00:00:00Z',
  };

  ResponseBody _reply(
    Object? body, {
    int status = 200,
    bool partial = false,
    bool cache = false,
    bool raw = false,
    String contentType = 'application/json',
  }) => ResponseBody.fromString(
    raw ? body! as String : jsonEncode(body),
    status,
    headers: {
      'content-type': [contentType],
      'cache-control': [cache ? 'public' : 'no-store'],
      if (partial) 'content-range': ['bytes 0-1/99'],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    switch (request.path) {
      case membershipPath:
        return _reply([_member(read: canRead, manage: canManage)]);
      case _catalogue:
        return _reply({
          'canReadCatalogue': true,
          'canManageCatalogue': false,
          'canReadReservations': false,
          'canBook': false,
          'canManageReservations': false,
          'schoolToday': '2028-03-02',
          'timezone': 'Asia/Kolkata',
        });
      case _capabilities:
        return _reply({
          'canReport': false,
          'canRead': canRead,
          'canManage': canManage,
        });
      case _categories:
        return _reply([
          {
            'id': _categoryId,
            'code': 'FACILITIES',
            'label': 'Workshops',
            'enabled': true,
            'revision': 0,
          },
        ]);
      case _items:
        return _reply([room(_roomId), room(_otherRoomId)]);
      case _roomPath:
        return _reply(room(_roomId));
      case '$_items/$_otherRoomId':
        return _reply(room(_otherRoomId));
      case _queue:
        final wake = queued;
        if (wake != null && !wake.isCompleted) wake.complete();
        await resume?.future;
        if (paged) {
          return _reply(
            request.queryParameters['after'] == null
                ? List.generate(
                    12,
                    (index) => item(
                      '80a00300-e7d1-4457-a500-${(index + 1).toString().padLeft(12, '0')}',
                    ),
                  )
                : [_closedItem()],
          );
        }
        return _reply(
          [item(_requestId)],
          partial: partialQueue,
          cache: publicCache,
        );
      case _closed:
        await resumeStatus?.future;
        if (denyAfterStatus) canRead = false;
        return _reply(
          _closedItem(),
          status: partialStatus ? 206 : exactStatus,
          partial: partialStatus || rangedStatus,
          contentType: combinedStatusMedia
              ? 'application/json; charset=utf-8, text/plain'
              : 'application/json; charset=utf-8',
        );
      case _request:
        if (duplicateSummary) {
          return _reply(
            jsonEncode(item(_requestId)).replaceFirst(
              '"summary":"$_privateText"',
              '"summary":"another","summary":"$_privateText"',
            ),
            raw: true,
          );
        }
        return _reply(item(wrongExactId ? _otherRequest : _requestId));
      case _state:
        if (request.method != 'PUT') return _reply(null, status: 404);
        if (!canManage || triaged) return _reply(null, status: 409);
        triaged = true;
        if (removeReadAfterSend) canRead = false;
        if (loseReply) {
          throw DioException.connectionError(
            requestOptions: request,
            reason: 'Synthetic interrupted reply',
          );
        }
        return _reply({
          'id': _requestId,
          'state': 'TRIAGED',
          'revision': 1,
        }, partial: invalidReceipt);
      default:
        return _reply(null, status: 404);
    }
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late _TriageFixture fixture;

  Future<void> signIn() async {
    await session.restore();
    await session.signIn();
  }

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    fixture = _TriageFixture();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = fixture;
    directory = SchoolDirectory(dio, session);
  });

  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<(SchoolMembership, List<PrivateFacility>)> open() async {
    await signIn();
    final school = (await directory.memberships()).single;
    final category = (await directory.facilityCategories(school)).rows.single;
    final facilities = await directory.categoryFacilities(school, category);
    return (school, facilities.rows);
  }

  Future<StaffFacilityTriageReview> review(
    SchoolMembership school,
    PrivateFacility room,
  ) async {
    final list = await directory.staffFacilityTriageQueue(
      school,
      room,
      cancel: CancelToken(),
    );
    return directory.reviewStaffFacilityTriage(
      school,
      room,
      list.items.single,
      cancel: CancelToken(),
    );
  }

  test('reader queue opens but manage-only cannot reach it', () async {
    fixture.canManage = false;
    final (school, rooms) = await open();
    final page = await directory.staffFacilityTriageQueue(
      school,
      rooms.first,
      cancel: CancelToken(),
    );
    expect(page.items.single.kind, FacilityMaintenanceKind.lighting);
    expect(page.canReview, isFalse);
    expect(
      directory.canOfferStaffFacilityTriage(
        school,
        rooms.first,
        page.items.single,
      ),
      isFalse,
    );

    fixture
      ..canManage = true
      ..canRead = false;
    final onlyManager = (await directory.memberships()).single;
    final prior = fixture.requests.length;
    await expectLater(
      directory.staffFacilityTriageQueue(
        onlyManager,
        rooms.first,
        cancel: CancelToken(),
      ),
      failure(DirectoryFailureKind.forbidden),
    );
    expect(fixture.requests.length, prior);
    expect(fixture.puts, 0);
  });

  test('wrong room, invalid cache, partial queue and duplicate exact keys fail closed', () async {
    final (school, rooms) = await open();
    final page = await directory.staffFacilityTriageQueue(
      school,
      rooms.first,
      cancel: CancelToken(),
    );
    expect(
      directory.canOfferStaffFacilityTriage(
        school,
        rooms.last,
        page.items.single,
      ),
      isFalse,
    );
    for (final partial in [false, true]) {
      fixture
        ..partialQueue = partial
        ..publicCache = !partial;
      await expectLater(
        directory.staffFacilityTriageQueue(
          school,
          rooms.first,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.invalidResponse),
      );
    }
    fixture.partialQueue = false;
    fixture.duplicateSummary = true;
    await expectLater(
      directory.reviewStaffFacilityTriage(
        school,
        rooms.first,
        page.items.single,
        cancel: CancelToken(),
      ),
      failure(DirectoryFailureKind.invalidResponse),
    );
    fixture
      ..duplicateSummary = false
      ..wrongExactId = true;
    await expectLater(
      directory.reviewStaffFacilityTriage(
        school,
        rooms.first,
        page.items.single,
        cancel: CancelToken(),
      ),
      failure(DirectoryFailureKind.invalidResponse),
    );
    expect(fixture.puts, 0);
  });

  test(
    'permission removed during a queue read does not reveal the late row',
    () async {
      final (school, rooms) = await open();
      fixture
        ..queued = Completer<void>()
        ..resume = Completer<void>();
      final future = directory.staffFacilityTriageQueue(
        school,
        rooms.first,
        cancel: CancelToken(),
      );
      final check = expectLater(
        future,
        failure(DirectoryFailureKind.forbidden),
      );
      await fixture.queued!.future;
      fixture.canRead = false;
      fixture.resume!.complete();
      await check;
    },
  );

  test(
    'exact confirmation sends a single triage CAS and new exact read',
    () async {
      final (school, rooms) = await open();
      final candidate = await review(school, rooms.first);
      expect(fixture.puts, 0);
      await directory.triageReviewedStaffFacilityMaintenance(
        school,
        rooms.first,
        candidate,
        cancel: CancelToken(),
      );
      final sent = fixture.requests.singleWhere(
        (entry) => entry.method == 'PUT',
      );
      expect(sent.path, _state);
      expect(sent.data, {'state': 'TRIAGED', 'expectedRevision': 0});
      expect(sent.headers['Cache-Control'], 'no-store');
      expect(sent.followRedirects, isFalse);
      expect(
        fixture.requests
            .skip(fixture.requests.indexOf(sent) + 1)
            .any((entry) => entry.path == _request && entry.method == 'GET'),
        isTrue,
      );
      expect(
        fixture.requests.any((entry) => entry.path.contains('my-requests')),
        isFalse,
      );
    },
  );

  test(
    'partial write receipt stays unconfirmed and same review cannot resend',
    () async {
      final (school, rooms) = await open();
      final candidate = await review(school, rooms.first);
      fixture.invalidReceipt = true;
      await expectLater(
        directory.triageReviewedStaffFacilityMaintenance(
          school,
          rooms.first,
          candidate,
          cancel: CancelToken(),
        ),
        throwsA(
          isA<StaffFacilityTriageFailure>().having(
            (error) => error.issue,
            'issue',
            StaffFacilityTriageIssue.unconfirmed,
          ),
        ),
      );
      fixture.triaged =
          false; // A read cannot establish an earlier write outcome.
      expect(
        await directory.checkStaffFacilityTriage(
          school,
          rooms.first,
          candidate,
          cancel: CancelToken(),
        ),
        FacilityMaintenanceState.open,
      );
      await expectLater(
        directory.triageReviewedStaffFacilityMaintenance(
          school,
          rooms.first,
          candidate,
          cancel: CancelToken(),
        ),
        throwsA(isA<StaffFacilityTriageFailure>()),
      );
      expect(fixture.puts, 1);
    },
  );

  test(
    'read revoked just after an accepted reply suppresses acknowledgement',
    () async {
      final (school, rooms) = await open();
      final candidate = await review(school, rooms.first);
      fixture.removeReadAfterSend = true;
      await expectLater(
        directory.triageReviewedStaffFacilityMaintenance(
          school,
          rooms.first,
          candidate,
          cancel: CancelToken(),
        ),
        throwsA(
          isA<StaffFacilityTriageFailure>().having(
            (error) => error.issue,
            'issue',
            StaffFacilityTriageIssue.unconfirmed,
          ),
        ),
      );
      await expectLater(
        directory.checkStaffFacilityTriage(
          school,
          rooms.first,
          candidate,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(fixture.puts, 1);
    },
  );

  test(
    'an exact review cannot be used at a different school or after grant loss',
    () async {
      final (school, rooms) = await open();
      final candidate = await review(school, rooms.first);
      final foreignSchool = SchoolMembership.fromJson({
        ..._member(read: true, manage: true),
        'id': '1cb2f973-f312-4234-b392-cd2a7ff69c6a',
      });
      final before = fixture.requests.length;
      await expectLater(
        directory.checkStaffFacilityTriage(
          foreignSchool,
          rooms.first,
          candidate,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(fixture.requests.length, before);
      fixture.canManage = false;
      await expectLater(
        directory.triageReviewedStaffFacilityMaintenance(
          school,
          rooms.first,
          candidate,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(fixture.puts, 0);
    },
  );

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final control = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      control,
      130,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(control);
    if (settle) await tester.pumpAndSettle();
  }

  testWidgets(
    'ordinary staff triage hides issue text and a lost reply uses only GET',
    (tester) async {
      fixture.loseReply = true;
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
      await tap(tester, 'School facilities');
      await tap(tester, 'Workshops');
      await tap(tester, _roomLabel);
      expect(find.text('My maintenance requests'), findsNothing);
      await tap(tester, 'Staff maintenance queue');
      expect(find.text(_privateText), findsNothing);
      await tap(tester, 'Review this maintenance request');
      expect(find.text(_privateText), findsNothing);
      await tap(tester, 'Mark as triaged');
      expect(fixture.puts, 0);
      await tap(tester, 'Confirm triage');
      expect(fixture.puts, 1);
      expect(find.textContaining('without resending'), findsOneWidget);
      final submitted = fixture.requests.length;
      await tap(tester, 'Check this exact request');
      expect(find.text('Current recorded state: Triaged.'), findsOneWidget);
      expect(
        fixture.requests
            .skip(submitted)
            .every((entry) => entry.method == 'GET'),
        isTrue,
      );
      expect(fixture.puts, 1);
      expect(find.text('Confirm triage'), findsNothing);
    },
  );

  Future<void> openClosedQueue(WidgetTester tester) async {
    fixture
      ..canManage = false
      ..paged = true;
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
    await tap(tester, 'School facilities');
    await tap(tester, 'Workshops');
    await tap(tester, _roomLabel);
    await tap(tester, 'Staff maintenance queue');
    await tap(tester, 'Next maintenance requests');
    expect(find.text('Resolved'), findsOneWidget);
    expect(find.text('Review this maintenance request'), findsNothing);
    expect(fixture.closedReads, isEmpty);
  }

  testWidgets(
    'reader checks exact closed maintenance status and returns to same page',
    (tester) async {
      await openClosedQueue(tester);
      final second = fixture.requests.lastWhere(
        (entry) => entry.path == _queue,
      );
      expect(
        second.queryParameters['after'],
        '80a00300-e7d1-4457-a500-000000000012',
      );
      await tap(tester, 'Check recorded status');
      expect(find.text('Recorded maintenance status'), findsOneWidget);
      expect(find.text('Resolved'), findsOneWidget);
      expect(
        find.text('A recorded status does not verify work performed.'),
        findsOneWidget,
      );
      expect(find.text(_privateText), findsNothing);
      expect(find.text(_closedId), findsNothing);
      expect(find.text('Mark as triaged'), findsNothing);
      expect(fixture.closedReads.single.queryParameters, isEmpty);
      await tap(tester, 'Back to maintenance queue');
      expect(find.text('Recorded maintenance status'), findsNothing);
      expect(find.text('Resolved'), findsOneWidget);
      expect(
        fixture.requests
            .lastWhere((entry) => entry.path == _queue)
            .queryParameters,
        second.queryParameters,
      );
      expect(fixture.closedReads, hasLength(1));
      expect(fixture.requests.every((entry) => entry.method == 'GET'), isTrue);
    },
  );

  for (final form in ['206', 'ranged 200', 'combined media']) {
    testWidgets(
      '$form exact status hides stale content and retries only on tap',
      (tester) async {
        await openClosedQueue(tester);
        fixture
          ..partialStatus = form == '206'
          ..rangedStatus = form == 'ranged 200'
          ..combinedStatusMedia = form == 'combined media';
        await tap(tester, 'Check recorded status');
        expect(
          find.text('This request’s recorded status could not be verified.'),
          findsOneWidget,
        );
        expect(find.text('Resolved'), findsNothing);
        expect(find.text('Recorded maintenance status'), findsNothing);
        expect(fixture.closedReads, hasLength(1));
        if (form != '206') {
          expect(fixture.closedReads.single.cancelToken?.isCancelled, isTrue);
        }
        fixture
          ..partialStatus = false
          ..rangedStatus = false
          ..combinedStatusMedia = false;
        await tap(tester, 'Recheck this request’s status');
        expect(find.text('Recorded maintenance status'), findsOneWidget);
        expect(fixture.closedReads, hasLength(2));
        expect(fixture.puts, 0);
      },
    );
  }

  for (final status in [401, 403, 404, 200]) {
    testWidgets(
      'denied exact status $status never reveals data or offers a retry',
      (tester) async {
        await openClosedQueue(tester);
        fixture
          ..exactStatus = status
          ..denyAfterStatus = status == 200;
        await tap(tester, 'Check recorded status');
        expect(
          find.text('This request’s recorded status could not be verified.'),
          findsOneWidget,
        );
        expect(find.text('Resolved'), findsNothing);
        expect(find.text('Recheck this request’s status'), findsNothing);
        expect(fixture.closedReads, hasLength(1));
        expect(fixture.puts, 0);
      },
    );
  }

  testWidgets('app relock drops pending exact status and does not reopen it', (
    tester,
  ) async {
    await openClosedQueue(tester);
    final delayed = Completer<void>();
    fixture.resumeStatus = delayed;
    await tap(tester, 'Check recorded status', settle: false);
    for (var i = 0; i < 45 && fixture.closedReads.isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final read = fixture.closedReads.single;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(read.cancelToken?.isCancelled, isTrue);
    delayed.complete();
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Recorded maintenance status'), findsNothing);
    expect(find.text('Resolved'), findsNothing);
    expect(fixture.closedReads, hasLength(1));
    expect(fixture.puts, 0);
  });
}
