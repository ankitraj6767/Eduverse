import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable, Size;

import 'my_children_test.dart' show membershipPath;
import 'support/staff_followup_create_trace.dart' show followupTraceJson;
import 'workspace_directory_test.dart'
    show DirectoryAdapter, allowedSchool, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/staff-followups';
const _cap = '$_root/capabilities';
const _mine = '$_root/mine';
final _exact = '$_mine/${_id(1)}';
const _grant = 'staff_followups.own';
const _today = '2028-03-01';
const _latest = '2028-05-30';
const _due = '2028-02-29';
const _zone = 'America/Los_Angeles';
const _kind = 'CHECK_SHARED_EQUIPMENT';
const _label = 'Check shared equipment';
String _id(int n) => '3baed394-76d5-41ed-8568-${n.toString().padLeft(12, '0')}';

Map<String, Object?> _member([List<String> grants = const [_grant]]) => {
  ...allowedSchool,
  'permissions': grants,
};
Map<String, Object?> _capability() => {
  'schoolToday': _today,
  'timezone': 'Asia/Kathmandu',
  'latestDueOn': _latest,
};
Map<String, Object?> _record(
  int id, {
  String state = 'OPEN',
  String due = _due,
  String kind = _kind,
  String zone = _zone,
}) => {
  'id': _id(id),
  'kind': kind,
  'priority': 'HIGH',
  'dueOn': due,
  'timezone': zone,
  'state': state,
  'revision': state == 'OPEN' ? 1 : 2,
};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [_member()]),
  _cap => (200, _capability()),
  _mine when r.queryParameters['state'] == 'COMPLETED' => (
    200,
    [_record(1, state: 'COMPLETED')],
  ),
  _mine when r.queryParameters['state'] == 'DISMISSED' => (200, []),
  _mine => (200, [_record(1)]),
  _ when r.path == _exact => (200, _record(1)),
  _ => (404, null),
};

// Match the actual private, no-store staff controller responses.
class _FollowupReadAdapter extends DirectoryAdapter {
  _FollowupReadAdapter(super.reply, {this.listResponse});
  final ResponseBody? Function(RequestOptions)? listResponse;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    final custom = options.path == _mine ? listResponse?.call(options) : null;
    if (custom != null) {
      requests.add(options);
      return custom;
    }
    final reply = await super.fetch(options, data, cancel);
    if ({_cap, _mine, _exact}.contains(options.path)) {
      reply.headers['cache-control'] = ['no-store'];
    }
    return reply;
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_member());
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

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      130,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester,
    DirectoryAdapter adapter, {
    bool view = true,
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
    await tap(tester, 'Oak Grove');
    if (view) await tap(tester, 'My operational follow-ups');
  }

  for (final (name, status, headers) in [
    ('partial status', 206, <String, List<String>>{}),
    (
      'partial content range',
      200,
      {
        'content-range': ['items 0-0/7'],
      },
    ),
    (
      'nonprivate response',
      200,
      {
        'cache-control': ['public'],
      },
    ),
    (
      'wrong media',
      200,
      {
        'content-type': ['text/plain'],
      },
    ),
  ]) {
    test('follow-up history refuses $name without reporting empty', () async {
      final adapter = _FollowupReadAdapter(
        _standard,
        listResponse: (_) => followupTraceJson(status, [], overrides: headers),
      );
      await signIn(adapter);
      await expectLater(
        directory.ownStaffFollowups(
          school,
          state: StaffFollowupState.dismissed,
        ),
        invalid,
      );
      expect(adapter.requests.map((r) => r.path), [_cap, _mine]);
      expect(adapter.requests.last.queryParameters, {
        'limit': 30,
        'state': 'DISMISSED',
      });
    });
  }

  testWidgets(
    'incomplete dismissed history retries exact page without writes',
    (tester) async {
      var complete = false;
      final adapter = _FollowupReadAdapter(
        _standard,
        listResponse: (request) {
          if (request.queryParameters['state'] != 'DISMISSED') return null;
          if (!request.queryParameters.containsKey('afterId')) {
            return followupTraceJson(200, [
              for (var i = 1; i <= 30; i++) _record(i, state: 'DISMISSED'),
            ]);
          }
          return complete
              ? followupTraceJson(200, [_record(31, state: 'DISMISSED')])
              : followupTraceJson(206, []);
        },
      );
      await open(tester, adapter);
      await tester.tap(find.text('Dismissed'));
      await tester.pumpAndSettle();
      await tap(tester, 'Next page');
      expect(find.text('My follow-ups could not be verified'), findsOneWidget);
      expect(find.text('No more matching follow-ups.'), findsNothing);
      expect(find.text('New follow-up'), findsNothing);
      expect(find.text(_label), findsNothing);
      complete = true;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text(_label), findsOneWidget);
      final reads = adapter.requests.where(
        (r) => r.path == _mine && r.queryParameters.containsKey('afterId'),
      );
      expect(reads, hasLength(2));
      for (final read in reads) {
        expect(read.queryParameters, {
          'state': 'DISMISSED',
          'limit': 30,
          'afterDueOn': _due,
          'afterId': _id(30),
        });
      }
      expect(adapter.requests.map((r) => r.method).toSet(), {'GET'});
    },
  );

  test(
    'own list and exact detail reprove capability; recorded date and historical zone unchanged',
    () async {
      final adapter = _FollowupReadAdapter(
        (r) => r.path == _exact
            ? (200, _record(1, state: 'COMPLETED'))
            : _standard(r),
      );
      await signIn(adapter);
      final page = await directory.ownStaffFollowups(school);
      final selected = page.records.single;
      final detail = await directory.readOwnStaffFollowup(school, selected);
      expect(selected.state, StaffFollowupState.open);
      expect(detail.state, StaffFollowupState.completed);
      expect(detail.dueOn, DateTime.utc(2028, 2, 29));
      expect(detail.recordedZone, _zone);
      expect(detail.priority, StaffFollowupPriority.high);
      expect(detail.kind, StaffFollowupKind.equipment);
      expect(adapter.requests.map((r) => r.path), [
        _cap,
        _mine,
        _cap,
        _cap,
        _exact,
        _cap,
      ]);
      expect(adapter.requests[1].queryParameters, {'limit': 30});
      for (final request in adapter.requests) {
        expect(request.method, 'GET');
        expect(request.data, isNull);
        expect(request.followRedirects, isFalse);
        expect(request.headers['Cache-Control'], 'no-store');
      }
    },
  );

  test(
    'opaque ordered pair cursor travels only with same filter, school and current epoch',
    () async {
      final adapter = _FollowupReadAdapter(
        (r) => switch (r.path) {
          _mine when r.queryParameters.containsKey('afterId') => (
            200,
            [_record(31)],
          ),
          _mine => (200, List.generate(30, (i) => _record(i + 1))),
          _ => _standard(r),
        },
      );
      await signIn(adapter);
      final page = await directory.ownStaffFollowups(
        school,
        state: StaffFollowupState.open,
      );
      final cursor = page.next!;
      final otherSchool = SchoolMembership.fromJson({
        ..._member(),
        'id': '9cd1bff9-603d-41af-82d8-38143cfa4980',
      });
      await expectLater(
        directory.ownStaffFollowups(school, after: cursor),
        forbidden,
      );
      await expectLater(
        directory.ownStaffFollowups(
          otherSchool,
          state: StaffFollowupState.open,
          after: cursor,
        ),
        forbidden,
      );
      final nextPage = await directory.ownStaffFollowups(
        school,
        state: StaffFollowupState.open,
        after: cursor,
      );
      expect(nextPage.records, hasLength(1));
      expect(nextPage.next, isNull);
      expect(
        adapter.requests.where((r) => r.path == _mine).last.queryParameters,
        {'state': 'OPEN', 'limit': 30, 'afterDueOn': _due, 'afterId': _id(30)},
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      await expectLater(
        directory.ownStaffFollowups(
          school,
          state: StaffFollowupState.open,
          after: cursor,
        ),
        forbidden,
      );
      await expectLater(
        directory.readOwnStaffFollowup(school, page.records.first),
        forbidden,
      );
      expect(adapter.requests.where((r) => r.path == _mine), hasLength(2));
    },
  );

  test(
    'deny before payload with no grant/off module; discard old content when post grant is lost',
    () async {
      var capabilityBlocked = true;
      var revokeAfterExact = false;
      var sawExact = false;
      final adapter = _FollowupReadAdapter((r) {
        if (r.path == _cap &&
            (capabilityBlocked || (revokeAfterExact && sawExact))) {
          return (403, null);
        }
        if (r.path == _exact) sawExact = true;
        return _standard(r);
      });
      await signIn(adapter);
      final unrelated = SchoolMembership.fromJson(_member(['staff_time.self']));
      await expectLater(directory.ownStaffFollowups(unrelated), forbidden);
      expect(adapter.requests, isEmpty);
      await expectLater(directory.ownStaffFollowups(school), forbidden);
      expect(adapter.requests.map((r) => r.path), [_cap]);
      capabilityBlocked = false;
      final selected = (await directory.ownStaffFollowups(
        school,
      )).records.single;
      revokeAfterExact = true;
      await expectLater(
        directory.readOwnStaffFollowup(school, selected),
        forbidden,
      );
      expect(sawExact, isTrue);
      expect(adapter.requests.last.path, _cap);
    },
  );

  test(
    'closed codes, ordered revision/date, no unknown sensitive fields and exact detail continuity',
    () async {
      Object rows = [_record(1)];
      Object exact = _record(1);
      Object cap = _capability();
      final adapter = _FollowupReadAdapter(
        (r) => switch (r.path) {
          _cap => (200, cap),
          _mine => (200, rows),
          _ when r.path == _exact => (200, exact),
          _ => _standard(r),
        },
      );
      await signIn(adapter);
      for (final wrong in [
        [_record(1), _record(1, due: '2028-03-01')],
        [_record(2), _record(1)],
        [_record(1, due: '2028-03-01'), _record(2)],
        [_record(1, kind: 'ASSIGN_TO_STUDENT')],
        [_record(1, due: '2028-02-30')],
        [
          {..._record(1), 'priority': 'CRITICAL'},
        ],
        [
          {..._record(1), 'staffSubject': 'Hidden'},
        ],
        [
          {..._record(1, state: 'DISMISSED'), 'revision': 1},
        ],
        List.generate(31, (i) => _record(i + 1)),
      ]) {
        rows = wrong;
        await expectLater(directory.ownStaffFollowups(school), invalid);
      }
      rows = [_record(1, state: 'COMPLETED')];
      await expectLater(
        directory.ownStaffFollowups(school, state: StaffFollowupState.open),
        invalid,
      );
      final selected = (await directory.ownStaffFollowups(
        school,
      )).records.single;
      for (final wrong in [
        _record(1),
        _record(1, state: 'DISMISSED'),
        _record(2, state: 'COMPLETED'),
        _record(1, state: 'COMPLETED', zone: 'Asia/Kolkata'),
        _record(1, state: 'COMPLETED', due: '2028-03-01'),
      ]) {
        exact = wrong;
        await expectLater(
          directory.readOwnStaffFollowup(school, selected),
          invalid,
        );
      }
      cap = {..._capability(), 'latestDueOn': '2028-05-29'};
      final requestStart = adapter.requests.length;
      await expectLater(directory.ownStaffFollowups(school), invalid);
      expect(adapter.requests.skip(requestStart).map((r) => r.path), [_cap]);
    },
  );

  testWidgets(
    'read-only narrow large-text view filters authoritative records, then opens exact history',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = _FollowupReadAdapter(
        (r) => r.path == _exact
            ? (200, _record(1, state: 'COMPLETED'))
            : _standard(r),
      );
      await open(tester, adapter);
      expect(find.text(_label), findsOneWidget);
      expect(find.text('Recorded state: Open'), findsOneWidget);
      await tester.tap(find.text('Dismissed'));
      await tester.pumpAndSettle();
      expect(find.text('No follow-ups match this view.'), findsOneWidget);
      expect(find.text(_label), findsNothing);
      await tester.tap(find.text('Completed'));
      await tester.pumpAndSettle();
      await tap(tester, _label);
      expect(find.text('My follow-up details'), findsOneWidget);
      expect(find.text('Recorded state: Completed'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Recorded time zone: $_zone').hitTestable(),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('New follow-up'), findsNothing);
      expect(find.text('Mark complete'), findsNothing);
      expect(find.text(_id(1)), findsNothing);
      expect(adapter.requests.where((r) => r.path == _exact), hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('late exact result cannot appear after app lock', (tester) async {
    final pending = Completer<(int, Object?)>();
    final adapter = _FollowupReadAdapter(
      (r) => r.path == _exact ? pending.future : _standard(r),
    );
    await open(tester, adapter);
    await tap(tester, _label, settle: false);
    for (var i = 0; i < 25 && adapter.requests.last.path != _exact; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final request = adapter.requests.last;
    expect(request.path, _exact);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(request.cancelToken?.isCancelled, isTrue);
    pending.complete((200, _record(1)));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(_label), findsNothing);
    expect(find.text('My follow-up details'), findsNothing);
    expect(adapter.requests.where((r) => r.path == _exact), hasLength(1));
  });
}
