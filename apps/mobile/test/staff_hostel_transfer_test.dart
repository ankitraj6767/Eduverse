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

import 'academic_browse_test.dart' show firstId;
import 'class_roster_test.dart' show firstClassId, member, studentAt;
import 'my_children_test.dart' show membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _grant = 'hostel.allocations.manage';
const _root = '/api/v1/schools/$schoolId/hostel';
const _students = '/api/v1/schools/$schoolId/students';
final _student = studentAt(1);
final _placement = '$_students/${_student['id']}/placements';
final _allocation = '$_root/students/${_student['id']}/allocation';
const _caps = '$_root/allocation-capabilities';
const _vacancies = '$_root/available-beds';
const _sourceId = '8ec4bdbc-9810-4fa8-a392-dfdb6c70f9a8';
const _replacement = '8ec4bdbc-9810-4fa8-a392-dfdb6c70f9b0';
final _transfer = '$_allocation/$_sourceId/transfer';
const _building = 'bc0fe020-0614-4bd5-ae15-000000000001';
const _room = 'bc0fe020-0614-4bd5-ae15-000000000002';
const _otherRoom = 'bc0fe020-0614-4bd5-ae15-000000000003';

String _bedId(int n) =>
    '7dc0fe36-f212-43c8-9e74-${n.toRadixString(16).padLeft(12, '0')}';

Map<String, Object?> _bed(int n, {bool oldRoom = false}) => {
  'buildingId': _building,
  'roomId': oldRoom ? _room : _otherRoom,
  'bedId': _bedId(n),
  'buildingLabel': 'Synthetic residence',
  'roomLabel': oldRoom ? 'Room North' : 'Room South',
  'bedCode': 'B$n',
};

Map<String, Object?> _active(int n, {bool source = false}) => {
  ..._bed(n, oldRoom: source),
  'id': source ? _sourceId : _replacement,
  'allocatedOn': source ? '2028-02-29' : '2028-03-01',
  'releasedOn': null,
  'active': true,
};

final _staffMember = {
  ...member,
  'permissions': ['students.read', 'academics.read', _grant],
};
final _staffSchool = SchoolMembership.fromJson(_staffMember);

class _HostelWire extends DirectoryAdapter {
  _HostelWire() : super((_) => (404, null));

  bool authorized = true, eligible = true, moved = false;
  bool sourceDrift = false, roomTaken = false, lostReceipt = false;
  bool rangeReceipt = false, visibleDestinationDrift = false;
  bool revokeAfterReadback = false, interruptBeforeObservable = false;
  bool noPrivateBeds = false;
  String recordedDay = '2028-03-01';
  String receiptDay = '2028-03-01';
  List<Map<String, Object?>>? inventory;
  Iterable<RequestOptions> get writes =>
      requests.where((r) => r.method != 'GET');

  ResponseBody answer(
    Object? body, {
    int code = 200,
    bool ranged = false,
    bool cacheable = false,
  }) => ResponseBody.fromString(
    jsonEncode(body),
    code,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
      if (!cacheable) 'cache-control': ['no-store'],
      if (ranged) 'content-range': ['bytes 0-20/99'],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions r,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(r);
    if (r.path == membershipPath) {
      return answer([
        {
          ..._staffMember,
          'permissions': [
            'students.read',
            'academics.read',
            if (authorized) _grant,
          ],
        },
      ]);
    }
    if (r.path == _students) return answer([_student]);
    if (r.path == _placement) {
      return answer([
        {
          'yearId': firstId,
          'yearLabel': 'Synthetic year',
          'startsOn': '2028-01-01',
          'endsOn': '2028-12-31',
          'classId': firstClassId,
          'classLabel': 'Synthetic class',
          'section': 'East',
        },
      ]);
    }
    if (r.path == _caps) return answer({'canManage': authorized});
    if (r.path == '$_allocation-options') return answer({'eligible': eligible});
    if (r.path == _allocation && r.method == 'GET') {
      if (moved) {
        if (revokeAfterReadback) authorized = false;
        return answer({
          ..._active(visibleDestinationDrift ? 4 : 3),
          'allocatedOn': recordedDay,
        });
      }
      return answer({
        ..._active(1, source: true),
        if (sourceDrift) 'id': _replacement,
      });
    }
    if (r.path == _vacancies && r.method == 'GET') {
      final limit = r.queryParameters['limit']! as int;
      final after = r.queryParameters['after'] as String?;
      final rows =
          inventory ?? [_bed(2, oldRoom: true), if (!roomTaken) _bed(3)];
      return answer(
        rows
            .where(
              (b) =>
                  after == null || (b['bedId']! as String).compareTo(after) > 0,
            )
            .take(limit)
            .toList(),
        cacheable: noPrivateBeds,
      );
    }
    if (r.path == _transfer && r.method == 'POST') {
      if (interruptBeforeObservable) {
        throw DioException.connectionError(
          requestOptions: r,
          reason: 'Synthetic interruption',
        );
      }
      moved = true;
      if (lostReceipt) {
        throw DioException.connectionError(
          requestOptions: r,
          reason: 'Synthetic lost receipt',
        );
      }
      return answer(
        {..._active(3), 'allocatedOn': receiptDay},
        code: 201,
        ranged: rangeReceipt,
      );
    }
    return answer({}, code: 404);
  }
}

void main() {
  late Dio dio;
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late _HostelWire wire;
  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    directory = SchoolDirectory(dio, session);
    wire = _HostelWire();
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

  Future<StudentPlacementLink> student() async =>
      (await directory.students(_staffSchool)).students.single.placement!;

  Future<StaffHostelTransferReview> review() async {
    final page = await directory.openStaffHostelTransfer(
      _staffSchool,
      await student(),
      cancel: CancelToken(),
    );
    expect(page.source.code, 'B1');
    expect(page.options.single.code, 'B3'); // same-room B2 never offered
    expect(
      wire.requests.where((r) => r.path == _vacancies).single.queryParameters,
      {'limit': 13},
    );
    return directory.reviewStaffHostelTransfer(
      _staffSchool,
      page,
      page.options.single,
      cancel: CancelToken(),
    );
  }

  test(
    'positive explicit review sends one conditional transfer and verifies current same destination',
    () async {
      await signIn();
      final reviewed = await review();
      expect(wire.writes, isEmpty);
      expect(
        wire.requests.where((r) => r.path == _vacancies).last.queryParameters,
        {'limit': 1, 'after': _bedId(2)},
      );
      final result = await directory.saveStaffHostelTransfer(
        _staffSchool,
        reviewed,
        cancel: CancelToken(),
      );
      expect(result, StaffHostelTransferOutcome.recorded);
      expect(wire.writes.single.path, _transfer);
      expect(wire.writes.single.method, 'POST');
      expect(wire.writes.single.data, {
        'buildingId': _building,
        'roomId': _otherRoom,
        'bedId': _bedId(3),
      });
      expect(wire.writes.single.followRedirects, isFalse);
      expect(wire.requests.last.path, _caps);
      expect(
        await directory.saveStaffHostelTransfer(
          _staffSchool,
          reviewed,
          cancel: CancelToken(),
        ),
        StaffHostelTransferOutcome.uncertain,
      );
      expect(wire.writes, hasLength(1));
    },
  );

  test(
    'opaque page continues from last consumed option; no duplicate or same-room options',
    () async {
      await signIn();
      wire.inventory = [
        for (var n = 2; n <= 16; n++) _bed(n, oldRoom: n <= 13),
      ];
      final learner = await student();
      final first = await directory.openStaffHostelTransfer(
        _staffSchool,
        learner,
        cancel: CancelToken(),
      );
      expect(first.options, isEmpty);
      expect(first.hasNext, isTrue);
      final second = await directory.openStaffHostelTransfer(
        _staffSchool,
        learner,
        nextFrom: first,
        cancel: CancelToken(),
      );
      expect(second.options.map((bed) => bed.code), ['B14', 'B15', 'B16']);
      expect(second.hasNext, isFalse);
      expect(
        wire.requests.where((r) => r.path == _vacancies).last.queryParameters,
        {'limit': 13, 'after': _bedId(13)},
      );
      expect(wire.writes, isEmpty);
    },
  );

  for (final fault in [
    'changed source',
    'taken bed',
    'eligibility',
    'grant',
    'cache',
    'relock',
  ]) {
    test('$fault produces no transfer', () async {
      await signIn();
      final reviewed = await review();
      wire.sourceDrift = fault == 'changed source';
      wire.roomTaken = fault == 'taken bed';
      wire.eligible = fault != 'eligibility';
      wire.authorized = fault != 'grant';
      wire.noPrivateBeds = fault == 'cache';
      if (fault == 'relock') session.suspendProtectedReads();
      expect(
        await directory.saveStaffHostelTransfer(
          _staffSchool,
          reviewed,
          cancel: CancelToken(),
        ),
        StaffHostelTransferOutcome.notSent,
      );
      expect(wire.writes, isEmpty);
    });
  }

  for (final fault in ['lost', 'ranged', 'wrong destination', 'revoked']) {
    test(
      '$fault remains unconfirmed, current-state-only manual check, no replay',
      () async {
        await signIn();
        final reviewed = await review();
        wire.lostReceipt = fault == 'lost';
        wire.rangeReceipt = fault == 'ranged';
        wire.visibleDestinationDrift = fault == 'wrong destination';
        wire.revokeAfterReadback = fault == 'revoked';
        expect(
          await directory.saveStaffHostelTransfer(
            _staffSchool,
            reviewed,
            cancel: CancelToken(),
          ),
          StaffHostelTransferOutcome.uncertain,
        );
        final first = wire.requests.length;
        expect(
          await directory.checkStaffHostelTransfer(
            _staffSchool,
            reviewed,
            cancel: CancelToken(),
          ),
          fault == 'lost' || fault == 'ranged'
              ? StaffHostelTransferOutcome.observed
              : StaffHostelTransferOutcome.uncertain,
        );
        expect(
          wire.requests.skip(first).every((r) => r.method == 'GET'),
          isTrue,
        );
        expect(wire.writes, hasLength(1));
      },
    );
  }

  test(
    'new review cannot resend after an unobservable transfer request',
    () async {
      await signIn();
      wire.interruptBeforeObservable = true;
      final first = await review();
      expect(
        await directory.saveStaffHostelTransfer(
          _staffSchool,
          first,
          cancel: CancelToken(),
        ),
        StaffHostelTransferOutcome.uncertain,
      );
      final page = await directory.openStaffHostelTransfer(
        _staffSchool,
        await student(),
        cancel: CancelToken(),
      );
      final second = await directory.reviewStaffHostelTransfer(
        _staffSchool,
        page,
        page.options.single,
        cancel: CancelToken(),
      );
      expect(
        await directory.saveStaffHostelTransfer(
          _staffSchool,
          second,
          cancel: CancelToken(),
        ),
        StaffHostelTransferOutcome.notSent,
      );
      expect(wire.writes, hasLength(1));
    },
  );

  test(
    'missing live role cannot probe hostel, source, or vacant beds',
    () async {
      await signIn();
      final selected = await student();
      wire.authorized = false;
      await expectLater(
        directory.openStaffHostelTransfer(
          _staffSchool,
          selected,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(wire.requests.where((r) => r.path.startsWith(_root)), isEmpty);
    },
  );

  test(
    'same current native destination is not confirmation if two recorded dates disagree',
    () async {
      await signIn();
      final reviewed = await review();
      wire.recordedDay = '2028-03-02';
      expect(
        await directory.saveStaffHostelTransfer(
          _staffSchool,
          reviewed,
          cancel: CancelToken(),
        ),
        StaffHostelTransferOutcome.uncertain,
      );
      expect(
        await directory.checkStaffHostelTransfer(
          _staffSchool,
          reviewed,
          cancel: CancelToken(),
        ),
        StaffHostelTransferOutcome.uncertain,
      );
      expect(wire.writes, hasLength(1));
    },
  );

  test(
    'source typed for another school cannot send any Hostel request',
    () async {
      await signIn();
      final selected = await student();
      final differentSchool = SchoolMembership.fromJson({
        ..._staffMember,
        'id': 'acdb9039-7880-4fbd-9644-99b670e1285f',
      });
      final before = wire.requests.length;
      await expectLater(
        directory.openStaffHostelTransfer(
          differentSchool,
          selected,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(wire.requests, hasLength(before));
      expect(wire.writes, isEmpty);
    },
  );

  testWidgets(
    'ordinary known student offers explicit exact room transfer and read-only recovery',
    (tester) async {
      await signIn();
      wire.lostReceipt = true;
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
        await tester.scrollUntilVisible(
          target,
          145,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('Oak Grove'));
      await tester.pumpAndSettle();
      await tap('Student directory');
      await tap(_student['displayName']!);
      expect(find.text('Review hostel room transfer'), findsOneWidget);
      expect(wire.requests.where((r) => r.path.startsWith(_root)), isEmpty);
      await tap('Review hostel room transfer');
      expect(find.textContaining('Room North'), findsOneWidget);
      expect(find.text('Confirm exact room transfer'), findsNothing);
      await tap('Review Synthetic residence · Room South · Bed B3');
      expect(wire.writes, isEmpty);
      await tap('Confirm exact room transfer');
      expect(wire.writes, hasLength(1));
      expect(find.text('Confirm exact room transfer'), findsNothing);
      await tap('Check current allocation');
      expect(
        find.textContaining('does not tell which request changed it'),
        findsOneWidget,
      );
      expect(find.textContaining(_sourceId), findsNothing);
      expect(wire.writes, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );
}
