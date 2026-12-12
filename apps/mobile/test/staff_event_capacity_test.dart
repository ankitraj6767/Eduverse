import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scrollable, TextField;

import 'class_roster_test.dart' show member;
import 'my_children_test.dart' show membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _read = 'event_registration.capacity.read';
const _manage = 'event_registration.capacity.manage';
const _event = 'ca02400c-7a20-41a0-8dc1-88ac07076902';
const _other = 'ca02400c-7a20-41a0-8dc1-88ac07076903';
const _root = '/api/v1/schools/$schoolId';
const _caps = '$_root/calendar-event-registration/capabilities';
const _exact = '$_root/calendar-events/$_event/registration-capacity';
const _title = 'Synthetic published event';
const _today = '2028-02-29';
const _starts = '2028-03-15';
const _opens = '2028-02-27';
const _closes = '2028-03-10';
const _newCloses = '2028-03-12';
final _school = SchoolMembership.fromJson({
  ...member,
  'permissions': [_read, _manage],
});

class _CapacityWire extends DirectoryAdapter {
  _CapacityWire() : super((_) => (404, null));

  bool canRead = true, canManage = true, saved = false;
  bool cached = false, ranged = false, mismatchContext = false;
  bool loseWriteReply = false, noCommit = false, badReceipt = false;
  bool retainCurrentRevision = false,
      revokeAfter = false,
      differentAfter = false;
  String today = _today, capsToday = _today, opens = _opens, closes = _closes;
  int revision = 6, occupied = 2, seats = 3;
  bool enabled = true;

  Iterable<RequestOptions> get writes =>
      requests.where((r) => r.method != 'GET');

  ResponseBody _answer(
    Object? value, {
    int status = 200,
    bool noStore = true,
    bool contentRange = false,
  }) => ResponseBody.fromString(
    jsonEncode(value),
    status,
    headers: {
      'content-type': ['application/json'],
      if (noStore) 'cache-control': ['no-store'],
      if (contentRange) 'content-range': ['bytes 0-40/90'],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    if (request.method == 'GET' && request.path == membershipPath) {
      return _answer([
        {
          ...member,
          'permissions': [
            if (canRead) _read,
            if (canManage && !(saved && revokeAfter)) _manage,
          ],
        },
      ]);
    }
    if (request.method == 'GET' && request.path == _caps) {
      return _answer({
        'canReadCapacity': canRead,
        'canManageCapacity': canManage && !(saved && revokeAfter),
        'canRegisterSelf': false,
        'canReadLinkedChildren': false,
        'schoolToday': capsToday,
      });
    }
    if (request.method == 'GET' && request.path == '$_exact/context') {
      return _answer({
        'eventId': mismatchContext ? _other : _event,
        'title': _title,
        'startsOn': _starts,
      });
    }
    if (request.method == 'GET' && request.path == _exact) {
      return _answer(
        {
          'enabled': enabled,
          'capacity': revision == 0 ? null : seats,
          'reserved': occupied,
          'opensOn': revision == 0 ? null : opens,
          'closesOn': revision == 0 ? null : closes,
          'revision': revision,
          'schoolToday': today,
        },
        noStore: !cached,
        contentRange: ranged,
      );
    }
    if (request.method == 'PUT' && request.path == _exact) {
      final body = request.data as Map<String, Object?>;
      if (body['expectedRevision'] != revision) return _answer({}, status: 409);
      if (!noCommit) {
        saved = true;
        seats = (body['capacity']! as int) + (differentAfter ? 1 : 0);
        opens = body['opensOn']! as String;
        closes = body['closesOn']! as String;
        enabled = body['enabled']! as bool;
        if (!retainCurrentRevision) revision++;
      }
      if (loseWriteReply) {
        throw DioException.connectionError(
          requestOptions: request,
          reason: 'Synthetic lost write reply',
        );
      }
      return _answer({
        'eventId': badReceipt ? _other : _event,
        'revision': revision,
      });
    }
    return _answer({}, status: 404);
  }
}

void main() {
  late Dio dio;
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late _CapacityWire wire;

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    directory = SchoolDirectory(dio, session);
    wire = _CapacityWire();
    dio.httpClientAdapter = wire;
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> signIn() async {
    await session.restore();
    await session.signIn();
  }

  Future<StaffEventCapacity> load() =>
      directory.checkStaffEventCapacity(_school, _event, cancel: CancelToken());

  Future<ReviewedStaffEventCapacity> review() async =>
      directory.reviewStaffEventCapacity(
        _school,
        await load(),
        seats: '5',
        opensOn: _opens,
        closesOn: _newCloses,
        enabled: true,
      );

  Future<StaffEventCapacityResult> save(ReviewedStaffEventCapacity review) =>
      directory.saveReviewedStaffEventCapacity(
        _school,
        review,
        cancel: CancelToken(),
      );

  Future<StaffEventCapacityResult> observe(ReviewedStaffEventCapacity review) =>
      directory.observeReviewedStaffEventCapacity(
        _school,
        review,
        cancel: CancelToken(),
      );

  test('dual authorized staff review exact input; one PUT then exact private readback', () async {
    await signIn();
    final pending = await review();
    expect(pending.before.schoolDay, DateTime.utc(2028, 2, 29));
    expect(pending.before.title, _title);
    expect(wire.writes, isEmpty);
    expect(await save(pending), StaffEventCapacityResult.recorded);
    final request = wire.writes.single;
    expect(request.path, _exact);
    expect(request.data, {
      'capacity': 5,
      'opensOn': _opens,
      'closesOn': _newCloses,
      'enabled': true,
      'expectedRevision': 6,
    });
    expect(wire.requests.last.path, _caps);
    await save(pending);
    expect(wire.writes, hasLength(1));
  });

  for (final fault in [
    'read only',
    'manage only',
    'other event',
    'cached',
    'range',
    'date drift',
  ]) {
    test('$fault denies disclosure and no PUT', () async {
      await signIn();
      wire.canManage = fault != 'read only';
      wire.canRead = fault != 'manage only';
      wire.mismatchContext = fault == 'other event';
      wire.cached = fault == 'cached';
      wire.ranged = fault == 'range';
      if (fault == 'date drift') wire.capsToday = '2028-03-01';
      await expectLater(load(), throwsA(anything));
      if (fault == 'other event') {
        expect(wire.requests.where((r) => r.path == _exact), isEmpty);
      }
      expect(wire.writes, isEmpty);
    });
  }

  for (final fault in [
    'occupied changed',
    'revision changed',
    'started',
    'revoked',
  ]) {
    test('$fault while reviewed does not submit', () async {
      await signIn();
      final pending = await review();
      if (fault == 'occupied changed') wire.occupied = 3;
      if (fault == 'revision changed') wire.revision++;
      if (fault == 'started') wire.capsToday = wire.today = _starts;
      if (fault == 'revoked') wire.canManage = false;
      expect(await save(pending), StaffEventCapacityResult.notSent);
      expect(wire.writes, isEmpty);
    });
  }

  for (final fault in [
    'lost reply',
    'wrong event receipt',
    'wrong settings',
    'same revision',
    'late revoked',
  ]) {
    test('$fault remains unconfirmed; exact GET-only recovery', () async {
      await signIn();
      final pending = await review();
      wire.loseWriteReply = fault == 'lost reply';
      wire.badReceipt = fault == 'wrong event receipt';
      wire.differentAfter = fault == 'wrong settings';
      wire.retainCurrentRevision = fault == 'same revision';
      wire.revokeAfter = fault == 'late revoked';
      expect(await save(pending), StaffEventCapacityResult.unconfirmed);
      final afterWrite = wire.requests.length;
      expect(
        await observe(pending),
        fault == 'lost reply' || fault == 'wrong event receipt'
            ? StaffEventCapacityResult.observed
            : StaffEventCapacityResult.unconfirmed,
      );
      expect(
        wire.requests.skip(afterWrite).every((r) => r.method == 'GET'),
        isTrue,
      );
      expect(wire.writes, hasLength(1));
    });
  }

  test('initial revision zero can configure an existing event', () async {
    await signIn();
    wire.revision = 0;
    wire.occupied = 0;
    wire.enabled = false;
    final pending = await review();
    expect(pending.before.seats, isNull);
    expect(await save(pending), StaffEventCapacityResult.recorded);
    final body = wire.writes.single.data as Map<String, Object?>;
    expect(body['expectedRevision'], 0);
  });

  test('invalid capacity or civil window cannot be reviewed', () async {
    await signIn();
    final exact = await load();
    for (final values in [
      ('1', _opens, _closes),
      ('1001', _opens, _closes),
      ('5', '2028-02-30', _closes),
      ('5', _opens, _starts),
      ('5', '2027-12-10', _closes),
      ('5', '2028-02-20', '2028-02-28'),
    ]) {
      expect(
        () => directory.reviewStaffEventCapacity(
          _school,
          exact,
          seats: values.$1,
          opensOn: values.$2,
          closesOn: values.$3,
          enabled: true,
        ),
        throwsA(anything),
      );
    }
    expect(wire.writes, isEmpty);
  });

  test('uncertain revision is never resubmitted even after independently reopening', () async {
    await signIn();
    wire.noCommit = wire.loseWriteReply = true;
    expect(await save(await review()), StaffEventCapacityResult.unconfirmed);
    expect(await save(await review()), StaffEventCapacityResult.notSent);
    expect(wire.writes, hasLength(1));
  });

  testWidgets(
    'ordinary staff tool exposes one known-event review before writes',
    (tester) async {
      await signIn();
      wire.loseWriteReply = true;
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

      Future<void> reveal(Finder finder) => tester.scrollUntilVisible(
        finder,
        130,
        scrollable: find.byType(Scrollable).first,
      );
      Future<void> tap(String label) async {
        final control = find.text(label).hitTestable();
        await reveal(control);
        await tester.tap(control);
        await tester.pumpAndSettle();
      }

      await tap('Configure event seats');
      expect(wire.requests.where((r) => r.path == _caps), isEmpty);
      await tester.enterText(find.byType(TextField).first, _event);
      await tap('Open this event');
      expect(find.text(_title), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '5');
      await tap('Review registration settings');
      expect(find.textContaining('Reviewed: 5 seats'), findsOneWidget);
      expect(wire.writes, isEmpty);
      await tap('Save these registration settings');
      expect(
        find.textContaining('The change was not confirmed.'),
        findsOneWidget,
      );
      expect(find.text(_title), findsNothing);
      expect(wire.writes, hasLength(1));
      await tap('Check current settings without resubmitting');
      expect(
        find.textContaining('The reviewed settings are now recorded.'),
        findsOneWidget,
      );
      expect(wire.writes, hasLength(1));
    },
  );
}
