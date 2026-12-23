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
    show AppLifecycleState, Scrollable, Size, TextField;

import 'my_children_test.dart' show activeMember, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _grant = 'staff_time.self';
const _root = '/api/v1/schools/$schoolId/my-staff-time';
const _cap = '$_root/capabilities';
const _recorded = '$_root/recorded-days';
const _today = '2028-02-29';
const _prior = '2028-02-28';
const _day = '$_root/days/$_today';
const _old = '$_root/days/$_prior';
const _in = '$_day/check-in';
const _out = '$_day/check-out';
const _id = '10274131-70d2-43c0-9c66-384276b91c25';
const _start = '2028-02-28T23:45:18.123Z';
const _end = '2028-02-29T11:15:54.456Z';
final _member = {
  ...activeMember,
  'permissions': [_grant],
};

Map<String, Object?> _capability({
  String today = _today,
  String zone = 'Asia/Kolkata',
}) => {'enabled': true, 'schoolToday': today, 'timezone': zone};

Map<String, Object?> _entry({
  String day = _today,
  String zone = 'Asia/Kolkata',
  String start = _start,
  String? end,
}) => {
  'id': _id,
  'day': day,
  'timezone': zone,
  'state': end == null ? 'OPEN' : 'CLOSED',
  'checkedInAt': start,
  'checkedOutAt': end,
};

Map<String, Object?> _receipt(RequestOptions request, StaffTimeAction action) =>
    {
      'id': _id,
      'operationId': (request.data as Map)['operationId'],
      'day': _today,
      'action': action == StaffTimeAction.checkIn ? 'CHECK_IN' : 'CHECK_OUT',
      'occurredAt': action == StaffTimeAction.checkIn ? _start : _end,
    };

(int, Object?) _standard(RequestOptions request) => switch (request.path) {
  membershipPath => (200, [_member]),
  _cap => (200, _capability()),
  _day => (404, null),
  _old => (200, _entry(day: _prior)),
  _ => (404, null),
};

class _RecordedDaysAdapter extends DirectoryAdapter {
  _RecordedDaysAdapter(
    this.recorded, [
    FutureOr<(int, Object?)> Function(RequestOptions) reply = _standard,
  ]) : super(reply);
  final FutureOr<ResponseBody> Function(RequestOptions) recorded;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (options.path != _recorded) return super.fetch(options, data, cancel);
    requests.add(options);
    return recorded(options);
  }
}

ResponseBody _recordedBody(
  String json, {
  int status = 200,
  String media = 'application/json; charset=UTF-8',
  String cache = 'no-store',
  bool ranged = false,
}) => ResponseBody.fromString(
  json,
  status,
  headers: {
    Headers.contentTypeHeader: [media],
    'cache-control': [cache],
    if (ranged) 'content-range': ['bytes 0-10/11'],
  },
);

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_member);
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

  Future<OwnStaffTimeView> current() async => directory.ownStaffTime(
    school,
    StaffTimeDate.today(await directory.staffTimeWindow(school)),
  );

  Future<StaffTimeUnconfirmed> unknown(ReviewedStaffTime review) async {
    try {
      await directory.sendStaffTime(school, review, cancel: CancelToken());
    } on StaffTimeUnconfirmed catch (error) {
      return error;
    }
    throw StateError('Expected an uncertain send');
  }

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      145,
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
    await tap(tester, 'My staff time');
  }

  test(
    'only exact self grant and current server day; last 30 days are read-only',
    () async {
      final adapter = DirectoryAdapter(_standard);
      await signIn(adapter);
      final ordinary = SchoolMembership.fromJson(activeMember);
      await expectLater(directory.staffTimeWindow(ordinary), forbidden);
      expect(adapter.requests, isEmpty);
      final window = await directory.staffTimeWindow(school);
      expect(window.schoolToday, DateTime.utc(2028, 2, 29));
      expect(window.earliest, DateTime.utc(2028, 1, 30));
      expect(StaffTimeDate.review(window, '2028-01-30'), isNotNull);
      expect(StaffTimeDate.review(window, '2028-01-29'), isNull);
      expect(StaffTimeDate.review(window, '2028-03-01'), isNull);
      expect(StaffTimeDate.review(window, '2027-02-29'), isNull);
      final past = await directory.ownStaffTime(
        school,
        StaffTimeDate.review(window, _prior)!,
      );
      expect(past.entry!.checkedOutAt, isNull);
      expect(past.canCheckIn, isFalse);
      expect(past.canCheckOut, isFalse);
      expect(ReviewedStaffTime.review(past, StaffTimeAction.checkOut), isNull);
      expect(adapter.requests.map((r) => r.path), [_cap, _cap, _old, _cap]);
    },
  );

  test(
    'malformed exact/private entry fields fail closed; changed zone disables same-day checkout',
    () async {
      await signIn(DirectoryAdapter(_standard));
      final date = StaffTimeDate.today(await directory.staffTimeWindow(school));
      final deniedBodies = [
        {..._entry(), 'person': 'Synthetic private staff'},
        {..._entry(), 'day': _prior},
        {..._entry(), 'state': 'CLOSED'},
        {..._entry(), 'timezone': 'Not a zone'},
        _entry(start: '2028-02-28T23:45:18'),
        _entry(start: '2028-02-25T09:00:00Z'),
        _entry(end: '2028-02-28T23:40:18.123Z'),
        {..._entry()}..remove('checkedOutAt'),
      ];
      for (final body in deniedBodies) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _day ? (200, body) : _standard(r),
        );
        await expectLater(directory.ownStaffTime(school, date), invalid);
      }
      dio.httpClientAdapter = DirectoryAdapter(
        (r) => r.path == _day
            ? (200, _entry(zone: 'Asia/Kathmandu'))
            : _standard(r),
      );
      final changed = await directory.ownStaffTime(school, date);
      expect(changed.entry!.timezone, 'Asia/Kathmandu');
      expect(changed.canCheckOut, isFalse);
    },
  );

  test(
    'one check-in and one checkout, server instants, strict body and a fresh exact read after receipt',
    () async {
      var state = 0;
      final adapter = DirectoryAdapter(
        (request) => switch (request.path) {
          _in => (
            201,
            () {
              state = 1;
              return _receipt(request, StaffTimeAction.checkIn);
            }(),
          ),
          _out => (
            201,
            () {
              state = 2;
              return _receipt(request, StaffTimeAction.checkOut);
            }(),
          ),
          _day when state > 0 => (200, _entry(end: state == 2 ? _end : null)),
          _ => _standard(request),
        },
      );
      await signIn(adapter);
      final blank = await current();
      final enter = ReviewedStaffTime.review(blank, StaffTimeAction.checkIn)!;
      final first = directory.sendStaffTime(
        school,
        enter,
        cancel: CancelToken(),
      );
      await expectLater(
        directory.sendStaffTime(school, enter, cancel: CancelToken()),
        throwsA(StaffTimeIssue.denied),
      );
      final opened = await first;
      expect(opened.entry!.checkedInAt, DateTime.parse(_start));
      expect(opened.canCheckOut, isTrue);
      final leave = ReviewedStaffTime.review(opened, StaffTimeAction.checkOut)!;
      final closed = await directory.sendStaffTime(
        school,
        leave,
        cancel: CancelToken(),
      );
      expect(closed.entry!.checkedOutAt, DateTime.parse(_end));
      expect(closed.canCheckOut, isFalse);
      final writes = adapter.requests.where((r) => r.method != 'GET').toList();
      expect(writes.map((r) => r.path), [_in, _out]);
      expect((writes.first.data as Map).keys, ['operationId']);
      expect((writes.last.data as Map).keys, ['operationId']);
      expect(writes.first.data, isNot(writes.last.data));
      expect(
        writes.every(
          (r) => !r.followRedirects && r.headers['Cache-Control'] == 'no-store',
        ),
        isTrue,
      );
      expect(
        adapter.requests
            .map((r) => r.path)
            .toList()
            .sublist(adapter.requests.length - 3),
        [_cap, _day, _cap],
      );
    },
  );

  test(
    'observed committed-or-other record after unknown is read only, not exact attribution or resend',
    () async {
      var open = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _in) {
          open = true;
          return (503, null);
        }
        if (r.path == _day && open) return (200, _entry());
        return _standard(r);
      });
      await signIn(adapter);
      final pending = await unknown(
        ReviewedStaffTime.review(await current(), StaffTimeAction.checkIn)!,
      );
      final seen = await directory.recheckStaffTime(
        school,
        pending,
        cancel: CancelToken(),
      );
      expect(seen.current.entry!.checkedInAt, DateTime.parse(_start));
      expect(seen.retry, isNull);
      await expectLater(
        directory.recheckStaffTime(school, pending, cancel: CancelToken()),
        forbidden,
      );
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
    },
  );

  test(
    'timezone change, rollover, stale known entry, different school/epoch and revoked grant stop writes',
    () async {
      var stage = '';
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _cap when stage == 'roll' => (200, _capability(today: '2028-03-01')),
          _cap when stage == 'zone' => (
            200,
            _capability(zone: 'Asia/Kathmandu'),
          ),
          _cap when stage == 'denied' => (403, null),
          _day when stage == 'changed' => (200, _entry()),
          _ => _standard(r),
        },
      );
      await signIn(adapter);
      for (final (name, issue) in [
        ('roll', StaffTimeIssue.stale),
        ('zone', StaffTimeIssue.stale),
        ('changed', StaffTimeIssue.stale),
        ('denied', StaffTimeIssue.denied),
      ]) {
        stage = '';
        final seal = ReviewedStaffTime.review(
          await current(),
          StaffTimeAction.checkIn,
        )!;
        stage = name;
        await expectLater(
          directory.sendStaffTime(school, seal, cancel: CancelToken()),
          throwsA(issue),
        );
      }
      stage = '';
      final seal = ReviewedStaffTime.review(
        await current(),
        StaffTimeAction.checkIn,
      )!;
      await expectLater(
        directory.sendStaffTime(
          SchoolMembership.fromJson({
            ...otherMember,
            'permissions': [_grant],
          }),
          seal,
          cancel: CancelToken(),
        ),
        throwsA(StaffTimeIssue.denied),
      );
      final date = StaffTimeDate.today(await directory.staffTimeWindow(school));
      session.suspendProtectedReads();
      await expectLater(directory.ownStaffTime(school, date), forbidden);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'explicit recorded dates open only the exact existing entry, read-only even today',
    (tester) async {
      var priorUnavailable = false;
      final adapter = _RecordedDaysAdapter(
        (_) => _recordedBody(
          '{"schoolToday":"$_today","days":["$_today","$_prior"]}',
        ),
        (r) => switch (r.path) {
          _day => (200, _entry()),
          _old when priorUnavailable => (404, null),
          _ => _standard(r),
        },
      );
      await open(tester, adapter);
      expect(adapter.requests.where((r) => r.path == _recorded), isEmpty);
      expect(adapter.requests.where((r) => r.path == _old), isEmpty);
      final before = adapter.requests.length;
      await tap(tester, 'Find recorded school dates');
      expect(find.text('Recorded school dates'), findsOneWidget);
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _recorded,
        _cap,
      ]);
      final authorized = adapter.requests[before];
      expect(authorized.method, 'GET');
      expect(authorized.followRedirects, isFalse);
      expect(authorized.headers['Cache-Control'], 'no-store');
      expect(authorized.queryParameters, isEmpty);

      final todayLabel = find.textContaining('February 29').hitTestable();
      await tester.ensureVisible(todayLabel);
      await tester.tap(todayLabel);
      await tester.pumpAndSettle();
      expect(find.text('This recorded entry is read-only.'), findsOneWidget);
      expect(find.text('Review check out'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _old), isEmpty);

      await tap(tester, 'Back to recorded dates');
      expect(adapter.requests.where((r) => r.path == _recorded), hasLength(2));
      final priorLabel = find.textContaining('February 28').hitTestable();
      await tester.ensureVisible(priorLabel);
      final beforePrior = adapter.requests.length;
      await tester.tap(priorLabel);
      await tester.pumpAndSettle();
      expect(adapter.requests.skip(beforePrior).map((r) => r.path), [
        _cap,
        _old,
        _cap,
      ]);
      expect(find.text('This recorded entry is read-only.'), findsOneWidget);
      expect(find.text(_id), findsNothing);
      priorUnavailable = true;
      await tap(tester, 'Refresh staff time');
      expect(find.text('Recorded entry unavailable'), findsOneWidget);
      expect(
        find.text('No time entry is recorded for this school day.'),
        findsNothing,
      );
      expect(find.textContaining('Check-in:'), findsNothing);

      await tap(tester, 'Back to recorded dates');
      await tap(tester, 'Back to staff time');
      await tester.scrollUntilVisible(
        find.text('Review check out').hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Review check out'), findsOneWidget);
      expect(find.text('This recorded entry is read-only.'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'recorded dates require canonical bounded private JSON, verified school day and newest-first exact dates',
    () async {
      late ResponseBody wire;
      final adapter = _RecordedDaysAdapter((_) => wire);
      await signIn(adapter);
      final window = await directory.staffTimeWindow(school);
      Future<List<StaffTimeDate>> read() => directory.recordedStaffTimeDays(
        school,
        window,
        cancel: CancelToken(),
      );

      wire = _recordedBody('{"schoolToday":"$_today","days":[]}');
      expect(await read(), isEmpty);
      for (final candidate in [
        _recordedBody(
          '{"schoolToday":"$_today","days":["$_prior"]}',
          cache: 'public',
        ),
        _recordedBody(
          '{"schoolToday":"$_today","days":["$_prior"]}',
          ranged: true,
        ),
        _recordedBody(
          '{"schoolToday":"$_today","days":["$_prior"]}',
          status: 206,
        ),
        _recordedBody(
          '{"schoolToday":"$_today","days":["$_prior"]}',
          media: 'application/json, text/plain',
        ),
        _recordedBody('{"schoolToday":"$_today","days":[],"days":["$_prior"]}'),
        _recordedBody(
          '{"schoolToday":"$_today","days":[],"actor":"synthetic"}',
        ),
        _recordedBody('{"schoolToday":"$_prior","days":["$_prior"]}'),
        _recordedBody('{"schoolToday":"$_today","days":["$_prior","$_today"]}'),
        _recordedBody('{"schoolToday":"$_today","days":["$_prior","$_prior"]}'),
        _recordedBody('{"schoolToday":"$_today","days":["2028-01-29"]}'),
        _recordedBody('{"schoolToday":"$_today","days":["2028-03-01"]}'),
        _recordedBody('{"schoolToday":"$_today","days":[]} ${' ' * 1050}'),
      ]) {
        wire = candidate;
        final count = adapter.requests.length;
        await expectLater(read(), invalid);
        expect(adapter.requests.skip(count).map((r) => r.path), [_recorded]);
      }
      wire = _recordedBody('{}', status: 403);
      await expectLater(read(), forbidden);
      wire = _recordedBody('{}', status: 409);
      await expectLater(read(), failure(DirectoryFailureKind.unavailable));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  test(
    'a valid recorded dates body is withheld after capabilities denial, timezone change or school switch',
    () async {
      (int, Object?) capability = (200, _capability());
      final adapter = _RecordedDaysAdapter(
        (_) => _recordedBody('{"schoolToday":"$_today","days":["$_prior"]}'),
        (r) => r.path == _cap ? capability : _standard(r),
      );
      await signIn(adapter);
      final window = await directory.staffTimeWindow(school);
      Future<List<StaffTimeDate>> read(SchoolMembership selected) => directory
          .recordedStaffTimeDays(selected, window, cancel: CancelToken());

      capability = (403, null);
      await expectLater(read(school), forbidden);
      capability = (200, _capability(zone: 'Asia/Kathmandu'));
      await expectLater(
        read(school),
        failure(DirectoryFailureKind.invalidDate),
      );
      final count = adapter.requests.length;
      await expectLater(
        read(
          SchoolMembership.fromJson({
            ...otherMember,
            'permissions': [_grant],
          }),
        ),
        failure(DirectoryFailureKind.signInRequired),
      );
      expect(adapter.requests, hasLength(count));
    },
  );

  testWidgets(
    'relock cancels a late recorded dates read without restoring its titles or exact entry',
    (tester) async {
      final pending = Completer<ResponseBody>();
      final adapter = _RecordedDaysAdapter((_) => pending.future);
      await open(tester, adapter);
      await tap(tester, 'Find recorded school dates', settle: false);
      for (var i = 0; i < 30 && adapter.requests.last.path != _recorded; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final request = adapter.requests.last;
      expect(request.path, _recorded);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(request.cancelToken?.isCancelled, isTrue);
      pending.complete(
        _recordedBody('{"schoolToday":"$_today","days":["$_prior"]}'),
      );
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Recorded school dates'), findsNothing);
      expect(find.textContaining('February 28'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _old), isEmpty);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'explicit current-day review, read-only history, UTC and original zone at large text',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(_standard);
      await open(tester, adapter);
      await tap(tester, 'Review check in');
      expect(adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
      await tap(tester, 'Back to current entry');
      await tap(tester, 'Read another school date');
      final field = find.byType(TextField);
      await tester.ensureVisible(field);
      await tester.enterText(field, _prior);
      await tap(tester, 'Read this date');
      await tester.scrollUntilVisible(
        find.text('Earlier school dates are read-only.').hitTestable(),
        90,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('23:45:18 UTC'), findsOneWidget);
      expect(
        find.text('Recorded school time zone: Asia/Kolkata'),
        findsOneWidget,
      );
      expect(find.text('Review check in'), findsNothing);
      expect(find.text('Review check out'), findsNothing);
      expect(find.text(_id), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unknown unchanged entry offers one explicit same-op confirmation, never third or automatic',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _in ? (503, null) : _standard(r),
      );
      await open(tester, adapter);
      await tap(tester, 'Review check in');
      await tap(tester, 'Confirm check in');
      expect(find.text('Staff time action is unconfirmed'), findsOneWidget);
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
      await tap(tester, 'Check current entry');
      expect(find.text('Confirm same check in once'), findsOneWidget);
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
      await tap(tester, 'Confirm same check in once');
      expect(find.text('Staff time action is unconfirmed'), findsOneWidget);
      expect(find.text('Check current entry'), findsNothing);
      await tap(tester, 'Reopen current school day');
      final writes = adapter.requests.where((r) => r.method == 'PUT').toList();
      expect(writes.map((r) => r.path), [_in, _in]);
      expect(writes.first.data, writes.last.data);
      expect(find.text('Confirm same check in once'), findsNothing);
    },
  );

  testWidgets(
    'lock cancels pending request and never restores time or retry after resume',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _in ? pending.future : _standard(r),
      );
      await open(tester, adapter);
      await tap(tester, 'Review check in');
      await tap(tester, 'Confirm check in', settle: false);
      for (var i = 0; i < 30 && adapter.requests.last.path != _in; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final old = adapter.requests.last;
      expect(old.path, _in);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((201, _receipt(old, StaffTimeAction.checkIn)));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Check current entry'), findsNothing);
      expect(find.textContaining('23:45:18 UTC'), findsNothing);
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
    },
  );
  test(
    'same operation can receive 200 historical receipt when original reaches during retry race',
    () async {
      var puts = 0;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _in) {
          puts++;
          return puts == 1
              ? (503, null)
              : (200, _receipt(r, StaffTimeAction.checkIn));
        }
        if (r.path == _day && puts == 2) return (200, _entry());
        return _standard(r);
      });
      await signIn(adapter);
      final pending = await unknown(
        ReviewedStaffTime.review(await current(), StaffTimeAction.checkIn)!,
      );
      final proof = (await directory.recheckStaffTime(
        school,
        pending,
        cancel: CancelToken(),
      )).retry!;
      final result = await directory.retryStaffTime(
        school,
        proof,
        cancel: CancelToken(),
      );
      expect(result.entry!.checkedInAt, DateTime.parse(_start));
      await expectLater(
        directory.retryStaffTime(school, proof, cancel: CancelToken()),
        throwsA(StaffTimeIssue.denied),
      );
      final writes = adapter.requests.where((r) => r.method == 'PUT').toList();
      expect(writes, hasLength(2));
      expect(writes.first.data, writes.last.data);
    },
  );

  test(
    'minted retry is not sent after original day rolls over; stable scope cannot revive it',
    () async {
      var rollover = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _in => (503, null),
          _cap when rollover => (200, _capability(today: '2028-03-01')),
          _ => _standard(r),
        },
      );
      await signIn(adapter);
      final pending = await unknown(
        ReviewedStaffTime.review(await current(), StaffTimeAction.checkIn)!,
      );
      final proof = (await directory.recheckStaffTime(
        school,
        pending,
        cancel: CancelToken(),
      )).retry!;
      rollover = true;
      await expectLater(
        directory.retryStaffTime(school, proof, cancel: CancelToken()),
        throwsA(StaffTimeIssue.stale),
      );
      rollover = false;
      await expectLater(
        directory.retryStaffTime(school, proof, cancel: CancelToken()),
        throwsA(StaffTimeIssue.denied),
      );
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
    },
  );
  test('a held old-bearer 404 cannot become a current empty own staff-time record', () async {
    final started = Completer<void>();
    final reply = Completer<(int, Object?)>();
    final adapter = DirectoryAdapter((r) {
      if (r.path == _day && r.headers['Authorization'] == 'Bearer access-initial') {
        started.complete();
        return reply.future;
      }
      return _standard(r);
    });
    await signIn(adapter);
    final date = StaffTimeDate.today(await directory.staffTimeWindow(school));
    final old = await session.access();
    final pending = expectLater(directory.ownStaffTime(school,date),
        failure(DirectoryFailureKind.signInRequired));
    await started.future;
    expect((await session.access(rejected: old)).token,'access-refresh');
    final before = adapter.requests.length;
    reply.complete((404,null));
    await pending;
    // No current empty result, no post-proof read, and no automatic retry.
    expect(adapter.requests,hasLength(before));
    expect(adapter.requests.where((r)=>r.path==_day),hasLength(1));
    final fresh = await directory.ownStaffTime(school,date);
    expect(fresh.entry,isNull);
    expect(fresh.canCheckIn,isTrue);
    expect(adapter.requests.where((r)=>r.path==_day).last.headers['Authorization'],'Bearer access-refresh');
    expect(adapter.requests.every((r)=>r.method=='GET'),isTrue);
  });

}
