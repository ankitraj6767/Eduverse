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
    show AppLifecycleState, Scrollable, Size, TextField;

import 'my_children_test.dart' show activeMember, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/facilities';
const _cap = '$_root/capabilities';
const _cats = '$_root/categories';
const _category = 'Synthetic shared rooms';
const _room = 'Synthetic study hall';
const _readCat = 'facilities.catalog.read';
const _readSchedule = 'facilities.reservations.read';
const _date = '2028-11-05';
const _zone = 'Asia/Kolkata';
const _bookingZone = 'America/New_York';
final _member = {
  ...activeMember,
  'permissions': [_readCat, _readSchedule],
};
String _catId(int n) =>
    '10a00300-e7d1-4457-a500-${n.toString().padLeft(12, '0')}';
String _facilityId(int n) =>
    '20a00300-e7d1-4457-a500-${n.toString().padLeft(12, '0')}';
String _slotId(int n) =>
    '30a00300-e7d1-4457-a500-${n.toString().padLeft(12, '0')}';
final _items = '$_cats/${_catId(1)}/items';
final _exact = '$_items/${_facilityId(1)}';
final _second = '$_items/${_facilityId(2)}';
final _calendar = '$_exact/reservations';

Map<String, Object?> _capability({
  bool schedule = true,
  String day = _date,
  String zone = _zone,
}) => {
  'canReadCatalogue': true,
  'canManageCatalogue': false,
  'canReadReservations': schedule,
  'canBook': true,
  'canManageReservations': true,
  'schoolToday': day,
  'timezone': zone,
};
Map<String, Object?> _categoryRow(int n) => {
  'id': _catId(n),
  'code': 'ROOMS_$n',
  'label': n == 1 ? _category : 'Synthetic category $n',
  'enabled': n != 1,
  'revision': 3,
};
Map<String, Object?> _facility(int n) => {
  'id': _facilityId(n),
  'categoryId': _catId(1),
  'code': 'HALL.$n',
  'label': n == 1 ? _room : 'Synthetic facility $n',
  'capacity': 1200,
  'state': 'AVAILABLE',
  'revision': 0,
};
Map<String, Object?> _dst(int n, {bool cancelled = false}) => {
  'id': _slotId(n),
  'startsAt': '${_date}T01:45:00-04:00',
  'endsAt': '${_date}T01:15:00-05:00',
  'timezone': _bookingZone,
  'state': cancelled ? 'CANCELLED' : 'BOOKED',
  'revision': cancelled ? 1 : 0,
};
Map<String, Object?> _standardSlot(int n) => {
  ..._dst(n, cancelled: true),
  'startsAt': '${_date}T23:00:00+05:30',
  'endsAt': '2028-11-06T00:00:00+05:30',
  'timezone': _zone,
};

(int, Object?) _standard(RequestOptions req) => switch (req.path) {
  membershipPath => (200, [_member]),
  _cap => (200, _capability()),
  _cats => (200, [_categoryRow(1), _categoryRow(2)]),
  _ when req.path == _items => (200, [_facility(1), _facility(2)]),
  _ when req.path == _exact => (200, _facility(1)),
  _ when req.path == _second => (200, _facility(2)),
  _ when req.path == _calendar => (200, [_dst(1), _standardSlot(2)]),
  _ => (404, null),
};

const _book = 'facilities.reservations.book';
final _ownCancellation = '$_calendar/${_slotId(2)}/own-cancellation';
final _ownUpcoming = '$_calendar/mine/upcoming';
const _upcomingEntry = 'View my upcoming reservations';

class _OwnUpcomingAdapter extends DirectoryAdapter {
  _OwnUpcomingAdapter({this.revoke = false, this.foreign = false})
      : super(_standard);
  final bool revoke;
  final bool foreign;
  bool served = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final path = options.path;
    final (status, body) = switch (path) {
      membershipPath => (
        200,
        [
          {
            ..._member,
            'permissions': [_readCat, if (!(served && revoke)) _book],
          },
        ],
      ),
      _cap => (200, _capability(schedule: false)),
      _ when path == _ownUpcoming => (
        200,
        {
          'schoolId': schoolId,
          'categoryId': _catId(1),
          'facilityId': _facilityId(foreign ? 2 : 1),
          'from': _date,
          'to': '2028-11-11',
          'windowTimezone': _zone,
          'reservations': [_dst(1)],
        },
      ),
      _ => _standard(options),
    };
    if (path == _ownUpcoming) served = true;
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        'cache-control': ['no-store'],
      },
    );
  }
}

final _moveRoot = '$_calendar/${_slotId(1)}';
const _moveStart = '2028-11-06T10:00:00+05:30';
const _moveEnd = '2028-11-06T10:30:00+05:30';
const _moveDestination = 'db166bc6-94e6-871f-a735-eda5b56e9c63';
final _moveFp = List.filled(64, 'a').join();
class _FacilityMoveAdapter extends DirectoryAdapter {
  _FacilityMoveAdapter() : super(_standard);
  bool grant = true, lose = false, badReceipt = false, revokeAfterSend = false, wrongReview = false, committed = false;
  bool destinationCancelled = false;
  String zone = _zone;
  final writes = <RequestOptions>[];
  Map<String, Object?> get source => {'startsAt': _dst(1)['startsAt'], 'endsAt': _dst(1)['endsAt'], 'timezone': _bookingZone};
  Map<String, Object?> get target => {'startsAt': _moveStart, 'endsAt': _moveEnd, 'timezone': _zone};
  Map<String, Object?> receipt() => {
    'originalReservationId': _slotId(1), 'destinationReservationId': badReceipt ? _slotId(2) : _moveDestination,
    'source': source, 'target': target, 'destinationCancelled': destinationCancelled,
  };
  @override
  Future<ResponseBody> fetch(RequestOptions request, Stream<Uint8List>? data, Future<void>? cancel) async {
    requests.add(request);
    ResponseBody response(Object? body, [int status = 200]) => ResponseBody.fromString(jsonEncode(body), status,
        headers: {'content-type': ['application/json'], 'cache-control': ['no-store']});
    if (request.path == membershipPath) return response([{..._member, 'permissions': [_readCat, if (grant) _book]}]);
    if (request.path == _cap) return response(_capability(schedule: false, zone: zone));
    if (request.path == _ownUpcoming) {
      return response({
        'schoolId': schoolId, 'categoryId': _catId(1), 'facilityId': _facilityId(1), 'from': _date, 'to': '2028-11-11',
        'windowTimezone': zone, 'reservations': committed ? [] : [_dst(1)],
      });
    }
    if (request.path == '$_moveRoot/reschedule-review') {
      if (committed) return response(null, 409);
      expect(request.queryParameters, {'startsAt': _moveStart, 'endsAt': _moveEnd});
      return response({'originalReservationId': _slotId(1), 'reviewedOriginalRevision': 0,
        'source': wrongReview ? {...source, 'timezone': 'UTC'} : source, 'target': target, 'fingerprint': _moveFp});
    }
    if (request.path == '$_moveRoot/reschedule' && request.method == 'POST') {
      writes.add(request);
      committed = true;
      if (revokeAfterSend) grant = false;
      return lose ? response(null, 503) : response(receipt(), 201);
    }
    if (request.path == '$_moveRoot/reschedule-receipt') {
      expect(request.queryParameters, {'startsAt': _moveStart, 'endsAt': _moveEnd, 'timezone': _zone, 'expectedFingerprint': _moveFp});
      return committed ? response(receipt()) : response(null, 404);
    }
    final (status, body) = _standard(request);
    return response(body, status);
  }
}

class _OwnCancellationAdapter extends DirectoryAdapter {
  _OwnCancellationAdapter(this.fault) : super(_standard);
  final String? fault;
  bool attempted = false;
  bool exactCheckStarted = false;
  Completer<void>? hold;
  StreamController<Uint8List>? stalledBody;
  final stalledCleanup = Completer<void>();

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    final path = request.path;
    int status;
    Object? value;
    if (path == membershipPath) {
      status = 200;
      value = [
        {
          ..._member,
          'permissions': [
            _readCat,
            _readSchedule,
            if (fault != 'no grant' && !(attempted && fault == 'late revoke'))
              _book,
          ],
        },
      ];
    } else if (path == _cap && fault == 'capability denied') {
      status = 200;
      value = {..._capability(), 'canBook': false};
    } else if (path == _ownCancellation) {
      attempted = true;
      await hold?.future;
      if (fault == 'stalled body') {
        final stream = StreamController<Uint8List>(
          onCancel: () => stalledCleanup.future,
        );
        stalledBody = stream;
        stream.add(Uint8List.fromList(utf8.encode('{"id":')));
        return ResponseBody(
          stream.stream,
          200,
          headers: {
            'cache-control': ['no-store'],
            'content-type': ['application/json'],
          },
        );
      }
      status = switch (fault) {
        'other owner' => 404,
        'partial status' => 206,
        'no content' => 204,
        _ => 200,
      };
      value = {
        'id': _slotId(fault == 'wrong reference' ? 1 : 2),
        'state': 'CANCELLED',
        'revision': 1,
      };
    } else {
      (status, value) = _standard(request);
    }
    final point = path == _ownCancellation;
    final encoded = jsonEncode(value);
    final body =
        path == _cap && fault == 'duplicate capability' && exactCheckStarted
        ? encoded.replaceFirst(
            '"canBook":true',
            '"canBook":false,"canBook":true',
          )
        : encoded;
    return ResponseBody.fromString(
      status == 404 || status == 204
          ? ''
          : point && fault == 'oversize'
          ? body.padRight(513)
          : body,
      status,
      headers: {
        'content-type': [
          point && fault == 'combined media'
              ? 'application/json, text/html'
              : point
              ? 'Application/JSON; Charset=UTF-8'
              : 'application/json',
        ],
        'cache-control': [
          if (point && fault == 'cacheable') 'public, no-store' else 'no-store',
        ],
        if (point && fault == 'ranged') 'content-range': ['bytes 0-40/100'],
      },
    );
  }
}

final _roomStatePath = '$_exact/state';
const _manageCat = 'facilities.catalog.manage';

class _RoomUnavailableAdapter extends DirectoryAdapter {
  _RoomUnavailableAdapter() : super(_standard);
  bool manage = true, lostAfterWrite = false;
  String mode = 'ok';
  String state = 'AVAILABLE';
  int revision = 0, puts = 0;
  bool wrongReadback = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? requestBody,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    final path = request.path;
    int status = 200;
    Object? value;
    if (path == membershipPath) {
      value = [
        {
          ..._member,
          'permissions': [_readCat, if (manage) _manageCat],
        },
      ];
    } else if (path == _cap) {
      value = {
        ..._capability(schedule: false),
        'canManageCatalogue': manage,
        'canBook': false,
        'canManageReservations': false,
      };
    } else if (path == _exact) {
      value = {
        ..._facility(wrongReadback && puts > 0 ? 2 : 1),
        'state': state,
        'revision': revision,
      };
    } else if (path == _roomStatePath) {
      puts++;
      if (mode == 'no-proof') {
        status = 503;
      } else if (mode == 'blocked' ||
          (request.data as Map)['expectedRevision'] != revision) {
        status = 409;
      } else {
        state = 'UNAVAILABLE';
        revision++;
        if (lostAfterWrite) manage = false;
        if (mode == 'lost') {
          status = 503;
        } else {
          value = {'id': _facilityId(1), 'revision': revision};
        }
      }
    } else {
      (status, value) = _standard(request);
    }
    return ResponseBody.fromString(
      jsonEncode(value),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        'cache-control': ['no-store'],
        if (path == _roomStatePath && mode == 'ranged')
          'content-range': ['items 0-0/2'],
      },
    );
  }
}

const _capacityEntry = 'Change configured capacity';
const _capacityReview = 'Review configured capacity';
const _capacityConfirm = 'Confirm configured capacity change';
const _capacityRecorded =
    'The exact catalogue record confirmed the configured capacity change.';
const _capacityUncertain =
    'The configured capacity change could not be confirmed.';
const _capacityObserved =
    'The exact room currently records the reviewed capacity. This check does not establish who changed it.';
final _capacityDetails = '$_exact/details';

class _RoomCapacityAdapter extends DirectoryAdapter {
  _RoomCapacityAdapter({this.mode = 'good', this.manage = true})
    : super((_) => (404, null));

  final String mode;
  bool manage;
  int revision = 0;
  int capacity = 1200;
  int puts = 0;
  Completer<void>? holdReceipt;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    final path = request.path;
    var status = 200;
    Object? result;
    if (path == membershipPath) {
      result = [
        {
          ..._member,
          'permissions': [_readCat, if (manage) _manageCat],
        },
      ];
    } else if (path == _cap) {
      result = {
        ..._capability(schedule: false),
        'canManageCatalogue': manage,
        'canBook': false,
        'canManageReservations': false,
      };
    } else if (path == _exact) {
      result = {
        ..._facility(mode == 'wrong room' && puts > 0 ? 2 : 1),
        'revision': revision,
        'capacity': mode == 'wrong capacity' && puts > 0 ? 33 : capacity,
        if (mode == 'changed label' && puts > 0)
          'label': 'Other synthetic label',
        if (mode == 'changed state' && puts > 0) 'state': 'UNAVAILABLE',
      };
    } else if (path == _capacityDetails && request.method == 'PUT') {
      puts++;
      expect(request.data, {
        'label': _room,
        'capacity': 90,
        'expectedRevision': 0,
      });
      if (mode == 'native conflict') {
        status = 409;
      } else if (mode == 'denied') {
        status = 403;
      } else if (mode == 'no proof') {
        status = 503;
      } else {
        capacity = 90;
        revision++;
        if (mode == 'late loss') manage = false;
        if (holdReceipt case final pending?) await pending.future;
        status = mode == 'lost' ? 503 : 200;
        result = {
          'id': _facilityId(mode == 'wrong receipt' ? 2 : 1),
          'revision': revision,
        };
      }
    } else {
      (status, result) = _standard(request);
    }
    return ResponseBody.fromString(
      jsonEncode(result),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=UTF-8'],
        'cache-control': ['no-store'],
        if (path == _capacityDetails && mode == 'ranged')
          'content-range': ['bytes 0-10/120'],
      },
    );
  }
}


class _RoomCreationAdapter extends DirectoryAdapter {
  _RoomCreationAdapter() : super(_standard);
  bool enabled = true, grant = true, badReceipt = false, badPoint = false, lost = false;
  final writes = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions request, Stream<Uint8List>? data,
      Future<void>? cancel) async {
    requests.add(request);
    ResponseBody body(Object? value, [int status = 200]) => ResponseBody.fromString(
      jsonEncode(value), status,
      headers: {'content-type': ['application/json'], 'cache-control': ['no-store']},
    );
    if (request.path == membershipPath) {
      return body([{..._member, 'permissions': [_readCat, if (grant) 'facilities.catalog.manage']}]);
    }
    if (request.path == _cap) {
      return body({..._capability(), 'canManageCatalogue': grant});
    }
    if (request.path == _cats) {
      return body([{..._categoryRow(1), 'enabled': enabled}]);
    }
    if (request.path == _items && request.method == 'POST') {
      writes.add(request);
      expect(request.data, {'code': 'HALL.1', 'label': _room, 'capacity': 1200});
      expect(request.followRedirects, isFalse);
      expect(request.headers['Cache-Control'], 'no-store');
      if (lost) {
        throw DioException(requestOptions: request, type: DioExceptionType.connectionError);
      }
      return body({'id': _facilityId(1), 'revision': badReceipt ? 1 : 0}, 201);
    }
    if (request.path == _items) return body([]);
    if (request.path == _exact) {
      return body({..._facility(1), if (badPoint) 'capacity': 100});
    }
    return body(null, 404);
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_member);
  final denied = failure(DirectoryFailureKind.forbidden);
  final bad = failure(DirectoryFailureKind.invalidResponse);
  final obsolete = failure(DirectoryFailureKind.invalidDate);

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


  final roomManager = SchoolMembership.fromJson({
    ..._member, 'permissions': [_readCat, 'facilities.catalog.manage'],
  });

  test('reviewed facility room single create and exact known receipt readback', () async {
    final adapter = _RoomCreationAdapter();
    await signIn(adapter);
    final category = (await directory.facilityCategories(roomManager)).rows.single;
    final life = CancelToken();
    final review = await directory.reviewFacilityRoomCreation(roomManager, category,
      'HALL.1', _room, 1200, cancel: life);
    expect(adapter.writes, isEmpty);
    expect(await directory.confirmFacilityRoomCreation(roomManager, review, cancel: life),
      FacilityRoomCreationOutcome.recorded);
    expect(adapter.requests.where((r) => r.path == _exact && r.method == 'GET'), hasLength(1));
    expect(await directory.confirmFacilityRoomCreation(roomManager, review, cancel: life),
      FacilityRoomCreationOutcome.notSent);
    expect(adapter.writes, hasLength(1));
  });

  test('facility room invalid input and stale category are not sent', () async {
    final adapter = _RoomCreationAdapter();
    await signIn(adapter);
    final category = (await directory.facilityCategories(roomManager)).rows.single;
    final life = CancelToken();
    await expectLater(directory.reviewFacilityRoomCreation(roomManager, category,
      'hall.1', _room, 1200, cancel: life), bad);
    final review = await directory.reviewFacilityRoomCreation(roomManager, category,
      'HALL.1', _room, 1200, cancel: life);
    adapter.enabled = false;
    expect(await directory.confirmFacilityRoomCreation(roomManager, review, cancel: life),
      FacilityRoomCreationOutcome.notSent);
    expect(adapter.writes, isEmpty);
  });

  for (final condition in ['receipt', 'point', 'lost']) {
    test('facility room uncertain $condition never resends', () async {
      final adapter = _RoomCreationAdapter()
        ..badReceipt = condition == 'receipt'
        ..badPoint = condition == 'point'
        ..lost = condition == 'lost';
      await signIn(adapter);
      final life = CancelToken();
      final category = (await directory.facilityCategories(roomManager)).rows.single;
      final review = await directory.reviewFacilityRoomCreation(roomManager, category,
        'HALL.1', _room, 1200, cancel: life);
      expect(await directory.confirmFacilityRoomCreation(roomManager, review, cancel: life),
        FacilityRoomCreationOutcome.uncertain);
      expect(await directory.confirmFacilityRoomCreation(roomManager, review, cancel: life),
        FacilityRoomCreationOutcome.notSent);
      final next = await directory.reviewFacilityRoomCreation(roomManager, category,
        'HALL.1', _room, 1200, cancel: life);
      expect(await directory.confirmFacilityRoomCreation(roomManager, next, cancel: life),
        FacilityRoomCreationOutcome.notSent);
      expect(adapter.writes, hasLength(1));
    });
  }


  test('room creation fresh grant loss refuses without POST', () async {
    final adapter = _RoomCreationAdapter();
    await signIn(adapter);
    final category = (await directory.facilityCategories(roomManager)).rows.single;
    final life = CancelToken();
    final review = await directory.reviewFacilityRoomCreation(roomManager, category,
      'HALL.1', _room, 1200, cancel: life);
    adapter.grant = false;
    expect(await directory.confirmFacilityRoomCreation(roomManager, review, cancel: life),
      FacilityRoomCreationOutcome.notSent);
    expect(adapter.writes, isEmpty);
  });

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

  testWidgets('room creation requires explicit review then confirmation', (tester) async {
    final adapter = _RoomCreationAdapter();
    await signIn(adapter);
    await tester.pumpWidget(ProviderScope(
      overrides: [workspaceProvider.overrideWithValue(WorkspaceRuntime(session, directory))],
      child: const EduverseApp(initialLocation: '/workspace'),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oak Grove'));
    await tester.pumpAndSettle();
    await tap(tester, 'School facilities');
    await tap(tester, _category);
    await tap(tester, 'Review creation of one facility room');
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'HALL.1');
    await tester.enterText(fields.at(1), _room);
    await tester.enterText(fields.at(2), '1200');
    await tap(tester, 'Review room details');
    expect(adapter.writes, isEmpty);
    await tap(tester, 'Confirm creation of this exact room');
    expect(adapter.writes, hasLength(1));
    expect(find.text('Exact room catalogue record verified.'), findsOneWidget);
  });

  Future<FacilityCataloguePage<PrivateFacility>> items(
    SchoolMembership selectedSchool,
  ) async {
    final categories = await directory.facilityCategories(selectedSchool);
    return directory.categoryFacilities(selectedSchool, categories.rows.first);
  }

  Future<FacilityScheduleSelection> reviewed(DirectoryAdapter adapter) async {
    await signIn(adapter);
    final selected = (await items(school)).rows.first;
    final detail = await directory.facilityDetail(school, selected);
    return FacilityScheduleSelection.review(detail.schedule!, _date, _date)!;
  }

  Future<void> showRoom(WidgetTester tester, DirectoryAdapter adapter) async {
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
    await tap(tester, _room);
  }

  Future<void> fillDates(WidgetTester tester, String start, String end) async {
    final fields = find.byType(TextField);
    await tester.scrollUntilVisible(
      fields.at(0).hitTestable(),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(fields.at(0), start);
    await tester.scrollUntilVisible(
      fields.at(1).hitTestable(),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(fields.at(1), end);
    await tester.pump();
  }


  test('own same-room reviewed reschedule preserves source DST offsets and exact deterministic replacement', () async {
    final adapter = _FacilityMoveAdapter();
    await signIn(adapter);
    final booker = SchoolMembership.fromJson({..._member, 'permissions': [_readCat, _book]});
    final room = (await items(booker)).rows.first;
    final page = await directory.ownUpcomingFacilityReservations(booker, room, cancel: CancelToken());
    final row = page.reservations.single;
    final first = await directory.prepareOwnFacilityMove(booker, page, row, _moveStart, _moveEnd, cancel: CancelToken());
    final held = await directory.prepareOwnFacilityMove(booker, page, row, _moveStart, _moveEnd, cancel: CancelToken());
    expect(first.sourceStart, '2028-11-05T01:45:00-04:00');
    expect(first.sourceEnd, '2028-11-05T01:15:00-05:00');
    expect(first.targetZone, _zone);
    expect(adapter.writes, isEmpty);
    expect(await directory.confirmOwnFacilityMove(booker, first, cancel: CancelToken()), FacilityMoveOutcome.recorded);
    expect(await directory.confirmOwnFacilityMove(booker, held, cancel: CancelToken()), FacilityMoveOutcome.notSent);
    expect(adapter.writes.single.data, {'startsAt': _moveStart, 'endsAt': _moveEnd, 'timezone': _zone, 'expectedFingerprint': _moveFp});
    expect(adapter.requests.where((r) => r.path.endsWith('/reschedule-receipt')).single.method, 'GET');
  });

  test('changed source zone or current booking grant cannot send an exact move', () async {
    final adapter = _FacilityMoveAdapter()..wrongReview = true;
    await signIn(adapter);
    final booker = SchoolMembership.fromJson({..._member, 'permissions': [_readCat, _book]});
    final room = (await items(booker)).rows.first;
    final page = await directory.ownUpcomingFacilityReservations(booker, room, cancel: CancelToken());
    final row = page.reservations.single;
    await expectLater(directory.prepareOwnFacilityMove(booker, page, row, _moveStart, _moveEnd, cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    adapter.wrongReview = false;
    final review = await directory.prepareOwnFacilityMove(booker, page, row, _moveStart, _moveEnd, cancel: CancelToken());
    adapter.grant = false;
    expect(await directory.confirmOwnFacilityMove(booker, review, cancel: CancelToken()), FacilityMoveOutcome.notSent);
    expect(adapter.writes, isEmpty);
  });

  test('unknown room replacement only accepts exact historical derived receipt, no resend or active booking claim', () async {
    final adapter = _FacilityMoveAdapter()..lose = true;
    await signIn(adapter);
    final booker = SchoolMembership.fromJson({..._member, 'permissions': [_readCat, _book]});
    final room = (await items(booker)).rows.first;
    final page = await directory.ownUpcomingFacilityReservations(booker, room, cancel: CancelToken());
    final row = page.reservations.single;
    final review = await directory.prepareOwnFacilityMove(booker, page, row, _moveStart, _moveEnd, cancel: CancelToken());
    expect(await directory.confirmOwnFacilityMove(booker, review, cancel: CancelToken()), FacilityMoveOutcome.uncertain);
    adapter.badReceipt = true;
    expect(await directory.checkOwnFacilityMove(booker, review, cancel: CancelToken()), FacilityMoveOutcome.uncertain);
    adapter.badReceipt = false;
    adapter.destinationCancelled = true;
    expect(await directory.checkOwnFacilityMove(booker, review, cancel: CancelToken()), FacilityMoveOutcome.observed);
    expect(await directory.confirmOwnFacilityMove(booker, review, cancel: CancelToken()), FacilityMoveOutcome.notSent);
    expect(adapter.writes, hasLength(1));
  });

  test('late loss of booking authority after accepted move leaves outcome uncertain and blocks repeat send', () async {
    final adapter = _FacilityMoveAdapter()..revokeAfterSend = true;
    await signIn(adapter);
    final booker = SchoolMembership.fromJson({..._member, 'permissions': [_readCat, _book]});
    final room = (await items(booker)).rows.first;
    final page = await directory.ownUpcomingFacilityReservations(booker, room, cancel: CancelToken());
    final review = await directory.prepareOwnFacilityMove(booker, page, page.reservations.single, _moveStart, _moveEnd, cancel: CancelToken());
    expect(await directory.confirmOwnFacilityMove(booker, review, cancel: CancelToken()), FacilityMoveOutcome.uncertain);
    expect(await directory.checkOwnFacilityMove(booker, review, cancel: CancelToken()), FacilityMoveOutcome.uncertain);
    expect(await directory.confirmOwnFacilityMove(booker, review, cancel: CancelToken()), FacilityMoveOutcome.notSent);
    expect(adapter.writes, hasLength(1));
    expect(adapter.requests.where((r) => r.path.endsWith('/reschedule-receipt')), isEmpty);
  });

  testWidgets('booker explicitly reviews original and target local offsets before one reschedule', (tester) async {
    final adapter = _FacilityMoveAdapter();
    await showRoom(tester, adapter);
    await tap(tester, _upcomingEntry);
    await tap(tester, 'Review same-room reschedule');
    await fillDates(tester, _moveStart, _moveEnd);
    await tap(tester, 'Review exact destination interval');
    expect(find.textContaining('2028-11-05T01:45:00-04:00'), findsOneWidget);
    expect(find.textContaining(_moveStart), findsOneWidget);
    expect(adapter.writes, isEmpty);
    await tap(tester, 'Confirm exact same-room reschedule');
    expect(find.textContaining('historical reservation replacement receipt'), findsOneWidget);
    expect(adapter.writes, hasLength(1));
  });

  testWidgets('booker opens only an exact private upcoming window', (
    tester,
  ) async {
    final adapter = _OwnUpcomingAdapter();
    await showRoom(tester, adapter);
    expect(find.text('Choose reservation dates'), findsNothing);
    expect(adapter.served, isFalse);
    await tap(tester, _upcomingEntry);
    expect(find.text('My upcoming reservations'), findsOneWidget);
    expect(find.text('Booking time zone: $_bookingZone'), findsOneWidget);
    expect(find.text(_slotId(1)), findsNothing);
    expect(adapter.requests.where((r) => r.path == _calendar), isEmpty);
    expect(
      adapter.requests.singleWhere((r) => r.path == _ownUpcoming).queryParameters,
      {'from': _date, 'to': '2028-11-11'},
    );
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

  testWidgets('a catalogue reader without book grant does not query own bookings', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(_standard);
    await showRoom(tester, adapter);
    expect(find.text(_upcomingEntry), findsNothing);
    expect(adapter.requests.where((r) => r.path == _ownUpcoming), isEmpty);
  });

  for (final revoke in [true, false]) {
    testWidgets('unproven own bookings stay private, revoked=$revoke', (
      tester,
    ) async {
      final adapter = _OwnUpcomingAdapter(revoke: revoke, foreign: !revoke);
      await showRoom(tester, adapter);
      await tap(tester, _upcomingEntry);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Booking time zone: $_bookingZone'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _ownUpcoming), hasLength(1));
      expect(adapter.requests.where((r) => r.path == _calendar), isEmpty);
    });
  }

  for (final fault in [
    null,
    'no grant',
    'capability denied',
    'other owner',
    'wrong reference',
    'late revoke',
    'ranged',
    'partial status',
    'no content',
    'oversize',
    'cacheable',
    'combined media',
    'duplicate capability',
  ]) {
    testWidgets(
      'check only the selected recorded own cancellation: ${fault ?? 'healthy'}',
      (tester) async {
        final adapter = _OwnCancellationAdapter(fault);
        await showRoom(tester, adapter);
        await tap(tester, 'Choose reservation dates');
        await fillDates(tester, _date, _date);
        await tap(tester, 'Show recorded reservations');
        expect(
          adapter.requests.where((r) => r.path.endsWith('/own-cancellation')),
          isEmpty,
        );
        await tester.scrollUntilVisible(
          find.text('Cancelled').hitTestable(),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        final check = find.text('Check if this was my reservation');
        if (fault == 'no grant') {
          expect(check, findsNothing);
          return;
        }
        const positive = 'A cancellation is recorded for your reservation.';
        const neutral =
            'A cancellation for your reservation could not be verified.';
        expect(check, findsOneWidget);
        adapter.exactCheckStarted = true;
        await tap(tester, 'Check if this was my reservation');
        expect(
          find.text(positive),
          fault == null ? findsOneWidget : findsNothing,
        );
        expect(
          find.text(neutral),
          fault == null ? findsNothing : findsOneWidget,
        );
        final points = adapter.requests.where(
          (r) => r.path.endsWith('/own-cancellation'),
        );
        if (fault == 'capability denied' || fault == 'duplicate capability') {
          expect(points, isEmpty);
        } else {
          final exact = points.single;
          expect(exact.path, _ownCancellation);
          expect(exact.queryParameters, isEmpty);
          expect(exact.headers['Cache-Control'], 'no-store');
        }
        expect(
          adapter.requests.where((r) => r.path == _calendar),
          hasLength(1),
        );
        expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
        expect(find.text(_slotId(2), skipOffstage: false), findsNothing);
        expect(find.textContaining('cancelled by'), findsNothing);
      },
    );
  }

  testWidgets(
    'a stalled private body clears busy without replay or waiting for cleanup',
    (tester) async {
      final adapter = _OwnCancellationAdapter('stalled body');
      addTearDown(() {
        adapter.stalledCleanup.complete();
        if (adapter.stalledBody case final stream?) unawaited(stream.close());
      });
      await showRoom(tester, adapter);
      await tap(tester, 'Choose reservation dates');
      await fillDates(tester, _date, _date);
      await tap(tester, 'Show recorded reservations');
      final check = find.text('Check if this was my reservation').hitTestable();
      await tester.scrollUntilVisible(
        check,
        135,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(check);
      await tester.tap(check);
      for (var i = 0; i < 30 && adapter.stalledBody == null; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(adapter.stalledBody, isNotNull);
      expect(find.text('Checking this reservation…'), findsOneWidget);
      await tester.pump(const Duration(seconds: 16));
      await tester.pump();
      expect(find.text('Checking this reservation…'), findsNothing);
      expect(
        find.text('A cancellation for your reservation could not be verified.'),
        findsOneWidget,
      );
      expect(
        find.text('A cancellation is recorded for your reservation.'),
        findsNothing,
      );
      expect(
        adapter.requests.where((r) => r.path == _ownCancellation),
        hasLength(1),
      );
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'relock during exact cancellation check discards the result and selection',
    (tester) async {
      final pending = Completer<void>();
      final adapter = _OwnCancellationAdapter(null)..hold = pending;
      await showRoom(tester, adapter);
      await tap(tester, 'Choose reservation dates');
      await fillDates(tester, _date, _date);
      await tap(tester, 'Show recorded reservations');
      await tap(tester, 'Check if this was my reservation', settle: false);
      for (var i = 0; i < 30 && !adapter.attempted; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(adapter.attempted, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      pending.complete();
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(
        find.text('A cancellation is recorded for your reservation.'),
        findsNothing,
      );
      expect(find.text('Check if this was my reservation'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path == _ownCancellation),
        hasLength(1),
      );
    },
  );

  Future<void> prepareCapacity(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField), '90');
    await tap(tester, _capacityReview);
  }

  testWidgets('manager reviews and changes only the exact room capacity once', (
    tester,
  ) async {
    final adapter = _RoomCapacityAdapter();
    await showRoom(tester, adapter);
    expect(find.text(_capacityEntry), findsOneWidget);
    expect(adapter.puts, 0);
    await tap(tester, _capacityEntry);
    expect(find.textContaining('does not measure occupancy'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '1200');
    await tap(tester, _capacityReview);
    expect(
      find.text('That is the selected capacity. No change was sent.'),
      findsOneWidget,
    );
    expect(adapter.puts, 0);
    await prepareCapacity(tester);
    expect(find.text('Reviewed configured capacity: 90'), findsOneWidget);
    expect(adapter.puts, 0);
    await tap(tester, 'Back to facility details');
    expect(adapter.puts, 0);

    await tap(tester, _capacityEntry);
    await prepareCapacity(tester);
    adapter.requests.clear();
    await tap(tester, _capacityConfirm);
    expect(find.text(_capacityRecorded), findsOneWidget);
    expect(find.text(_capacityConfirm), findsNothing);
    expect(find.text(_capacityObserved), findsNothing);
    final write = adapter.requests.where((r) => r.method == 'PUT').single;
    expect(write.path, _capacityDetails);
    expect(write.followRedirects, isFalse);
    expect(
      adapter.requests.where((r) => r.path.contains('/reservations')),
      isEmpty,
    );
    expect(adapter.requests.where((r) => r.path == _exact), hasLength(2));
    await tap(tester, 'Back to facility details');
    expect(find.textContaining('Capacity: 90'), findsOneWidget);
    expect(find.textContaining('Catalogue state: Available'), findsOneWidget);
    expect(adapter.puts, 1);
  });

  for (final mode in [
    'lost',
    'ranged',
    'wrong room',
    'wrong capacity',
    'wrong receipt',
    'changed label',
    'changed state',
  ]) {
    testWidgets(
      'uncertain room capacity only permits read-only checking: $mode',
      (tester) async {
        final adapter = _RoomCapacityAdapter(mode: mode);
        await showRoom(tester, adapter);
        await tap(tester, _capacityEntry);
        await prepareCapacity(tester);
        await tap(tester, _capacityConfirm);
        expect(find.text(_capacityUncertain), findsOneWidget);
        expect(find.text(_capacityRecorded), findsNothing);
        expect(find.text(_capacityConfirm), findsNothing);
        expect(adapter.puts, 1);
        adapter.requests.clear();
        await tap(tester, 'Check current room capacity');
        expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
        expect(adapter.requests.where((r) => r.path == _exact), hasLength(1));
        final canObserve = ![
          'wrong room',
          'wrong capacity',
          'changed label',
          'changed state',
        ].contains(mode);
        expect(
          find.text(_capacityObserved),
          canObserve ? findsOneWidget : findsNothing,
        );
        expect(find.text(_capacityRecorded), findsNothing);
        expect(adapter.puts, 1);
      },
    );
  }

  for (final mode in [
    'read-only',
    'revoked before',
    'late loss',
    'denied',
    'stale',
    'native conflict',
    'no proof',
  ]) {
    testWidgets('exact room capacity refuses changed scope or repeat: $mode', (
      tester,
    ) async {
      final adapter = _RoomCapacityAdapter(
        mode: mode,
        manage: mode != 'read-only',
      );
      await showRoom(tester, adapter);
      if (mode == 'read-only') {
        expect(find.text(_capacityEntry), findsNothing);
        expect(adapter.puts, 0);
        return;
      }
      await tap(tester, _capacityEntry);
      await prepareCapacity(tester);
      if (mode == 'revoked before') adapter.manage = false;
      if (mode == 'stale') adapter.revision++;
      await tap(tester, _capacityConfirm);
      expect(find.text(_capacityRecorded), findsNothing);
      expect(find.text(_capacityObserved), findsNothing);
      expect(find.text(_capacityConfirm), findsNothing);
      expect(adapter.puts, mode == 'revoked before' || mode == 'stale' ? 0 : 1);
      if (mode != 'no proof') {
        expect(find.text('Check current room capacity'), findsNothing);
        return;
      }
      await tap(tester, 'Back to facility details');
      await tap(tester, _capacityEntry);
      await prepareCapacity(tester);
      await tap(tester, _capacityConfirm);
      expect(adapter.puts, 1);
      expect(find.text(_capacityRecorded), findsNothing);
    });
  }

  testWidgets(
    'relock cancels late acknowledgement for the exact room capacity',
    (tester) async {
      final pending = Completer<void>();
      final adapter = _RoomCapacityAdapter()..holdReceipt = pending;
      addTearDown(() {
        if (!pending.isCompleted) pending.complete();
      });
      await showRoom(tester, adapter);
      await tap(tester, _capacityEntry);
      await prepareCapacity(tester);
      await tap(tester, _capacityConfirm, settle: false);
      for (var i = 0; i < 30 && adapter.puts == 0; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(adapter.puts, 1);
      final request = adapter.requests.last;
      expect(request.path, _capacityDetails);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(request.cancelToken?.isCancelled, isTrue);
      pending.complete();
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(_capacityRecorded), findsNothing);
      expect(find.text(_capacityObserved), findsNothing);
      expect(adapter.puts, 1);
    },
  );

  testWidgets(
    'authorized exact room can be made unavailable without touching reservations',
    (tester) async {
      final adapter = _RoomUnavailableAdapter();
      await showRoom(tester, adapter);
      expect(find.textContaining('Catalogue state: Available'), findsOneWidget);
      expect(find.text('Review making room unavailable'), findsOneWidget);
      expect(adapter.puts, 0);
      await tap(tester, 'Review making room unavailable');
      expect(
        find.textContaining('does not cancel existing reservations'),
        findsOneWidget,
      );
      expect(adapter.puts, 0);
      await tap(tester, 'Confirm room unavailable');
      expect(find.text('Room marked unavailable'), findsOneWidget);
      expect(find.textContaining('cannot be newly booked'), findsOneWidget);
      final sent = adapter.requests.where((r) => r.method == 'PUT').single;
      expect(sent.path, _roomStatePath);
      expect(sent.data, {'state': 'UNAVAILABLE', 'expectedRevision': 0});
      expect(
        adapter.requests.any((r) => r.path.contains('/reservations')),
        isFalse,
      );
      await tap(tester, 'Back to facility details');
      expect(
        find.textContaining('Catalogue state: Unavailable'),
        findsOneWidget,
      );
      expect(find.text('Review making room unavailable'), findsNothing);
    },
  );

  for (final mode in ['lost', 'ranged']) {
    testWidgets(
      '$mode availability outcome only observes the exact record and never repeats',
      (tester) async {
        final adapter = _RoomUnavailableAdapter()..mode = mode;
        await showRoom(tester, adapter);
        await tap(tester, 'Review making room unavailable');
        await tap(tester, 'Confirm room unavailable');
        expect(
          find.text('Could not confirm room availability change'),
          findsOneWidget,
        );
        expect(find.text('Confirm room unavailable'), findsNothing);
        expect(adapter.puts, 1);
        await tap(tester, 'Check this exact room');
        expect(find.text('Room was found unavailable'), findsOneWidget);
        expect(
          find.textContaining('does not establish which request'),
          findsOneWidget,
        );
        expect(adapter.puts, 1);
      },
    );
  }

  testWidgets(
    'reopening an unresolved same-revision room cannot send a second change',
    (tester) async {
      final adapter = _RoomUnavailableAdapter()..mode = 'no-proof';
      await showRoom(tester, adapter);
      Future<void> confirm() async {
        await tap(tester, 'Review making room unavailable');
        await tap(tester, 'Confirm room unavailable');
      }

      await confirm();
      await tap(tester, 'Check this exact room');
      expect(
        find.text('Could not confirm room availability change'),
        findsOneWidget,
      );
      expect(adapter.puts, 1);
      await tap(tester, 'Back to facility details');
      await confirm();
      expect(find.text('No availability change was sent'), findsOneWidget);
      expect(adapter.puts, 1);
      expect(
        adapter.requests.any((r) => r.path.contains('/reservations')),
        isFalse,
      );
    },
  );

  testWidgets(
    'known native booking or state conflict never cancels or claims unavailable',
    (tester) async {
      final adapter = _RoomUnavailableAdapter()..mode = 'blocked';
      await showRoom(tester, adapter);
      await tap(tester, 'Review making room unavailable');
      await tap(tester, 'Confirm room unavailable');
      expect(
        find.text('The room could not be marked unavailable'),
        findsOneWidget,
      );
      expect(find.text('Room marked unavailable'), findsNothing);
      expect(find.text('Check this exact room'), findsNothing);
      expect(adapter.puts, 1);
      expect(
        adapter.requests.any((r) => r.path.contains('/reservations')),
        isFalse,
      );
    },
  );

  testWidgets('a room revision change before confirming never sends a write', (
    tester,
  ) async {
    final adapter = _RoomUnavailableAdapter();
    await showRoom(tester, adapter);
    await tap(tester, 'Review making room unavailable');
    adapter.revision = 2;
    await tap(tester, 'Confirm room unavailable');
    expect(find.text('No availability change was sent'), findsOneWidget);
    expect(adapter.puts, 0);
  });

  for (final reason in ['role', 'wrong-room']) {
    testWidgets('accepted response lacks confirmation on changed $reason', (
      tester,
    ) async {
      final adapter = _RoomUnavailableAdapter()
        ..lostAfterWrite = reason == 'role'
        ..wrongReadback = reason == 'wrong-room';
      await showRoom(tester, adapter);
      await tap(tester, 'Review making room unavailable');
      await tap(tester, 'Confirm room unavailable');
      expect(find.text('Room marked unavailable'), findsNothing);
      expect(find.text('Room was found unavailable'), findsNothing);
      expect(adapter.puts, 1);
    });
  }

  testWidgets('catalogue read alone does not offer the unavailable action', (
    tester,
  ) async {
    final adapter = _RoomUnavailableAdapter()..manage = false;
    await showRoom(tester, adapter);
    expect(find.textContaining('Catalogue state: Available'), findsOneWidget);
    expect(find.text('Review making room unavailable'), findsNothing);
    expect(adapter.puts, 0);
  });

  test(
    'catalogue and schedule reads remain separate from write roles',
    () async {
      final adapter = DirectoryAdapter(_standard);
      await signIn(adapter);
      for (final permission in [
        _readSchedule,
        'facilities.catalog.manage',
        'facilities.reservations.book',
        'facilities.reservations.manage',
      ]) {
        final noDiscovery = SchoolMembership.fromJson({
          ..._member,
          'permissions': [permission],
        });
        await expectLater(directory.facilityCategories(noDiscovery), denied);
      }
      expect(adapter.requests, isEmpty);
      final catOnly = SchoolMembership.fromJson({
        ..._member,
        'permissions': [_readCat],
      });
      final catalogue = await items(catOnly);
      final detail = await directory.facilityDetail(
        catOnly,
        catalogue.rows.first,
      );
      expect(detail.record.label, _room);
      expect(detail.schedule, isNull);
      expect(
        adapter.requests.where((r) => r.path.endsWith('/reservations')),
        isEmpty,
      );
    },
  );

  test(
    'bounded catalogue pagination and fresh exact proof reject substitute records',
    () async {
      Map<String, Object?> exact = _facility(1);
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _cats => (200, List.generate(50, (i) => _categoryRow(i + 1))),
          _ when r.path == _items => (
            200,
            r.queryParameters.containsKey('after')
                ? [_facility(51)]
                : List.generate(50, (i) => _facility(i + 1)),
          ),
          _ when r.path == _exact => (200, exact),
          _ => _standard(r),
        },
      );
      await signIn(adapter);
      final cats = await directory.facilityCategories(school);
      final cat = cats.rows.first;
      final first = await directory.categoryFacilities(school, cat);
      final before = adapter.requests.length;
      await expectLater(
        directory.categoryFacilities(school, cat, after: cats.next),
        denied,
      );
      await expectLater(
        directory.categoryFacilities(school, cats.rows.last, after: first.next),
        denied,
      );
      expect(adapter.requests.length, before);
      final next = await directory.categoryFacilities(
        school,
        cat,
        after: first.next,
      );
      expect(next.rows.single.code, 'HALL.51');
      expect(next.next, isNull);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': _facilityId(50),
      });
      final selected = first.rows.first;
      exact = _facility(2);
      await expectLater(directory.facilityDetail(school, selected), denied);
      exact = {..._facility(1), 'categoryId': _catId(2)};
      await expectLater(directory.facilityDetail(school, selected), bad);
      exact = {..._facility(1), 'label': 'Changed with no revision'};
      await expectLater(directory.facilityDetail(school, selected), bad);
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
    'date review honors inclusive 31-day window and school-relative outer caps',
    () async {
      await signIn(DirectoryAdapter(_standard));
      final room = (await items(school)).rows.first;
      final proof = (await directory.facilityDetail(school, room)).schedule!;
      expect(proof.schoolToday, DateTime.utc(2028, 11, 5));
      expect(proof.earliest, DateTime.utc(2028, 10, 6));
      expect(proof.latest, DateTime.utc(2029, 2, 3));
      expect(
        FacilityScheduleSelection.review(proof, '2028-10-06', _date),
        isNotNull,
      );
      expect(
        FacilityScheduleSelection.review(proof, '2029-02-03', '2029-02-03'),
        isNotNull,
      );
      for (final (start, end) in [
        ('2028-10-05', _date),
        ('2028-10-06', '2028-11-06'),
        (_date, '2028-11-04'),
        ('2029-02-03', '2029-02-04'),
        ('2028-11-31', '2028-11-31'),
        ('${_date}T00:00Z', _date),
      ]) {
        expect(FacilityScheduleSelection.review(proof, start, end), isNull);
      }
    },
  );

  test(
    'schedule cursor ties exact facility, date range, account and keyset ordering',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _calendar
            ? (
                200,
                r.queryParameters.containsKey('after')
                    ? [_standardSlot(51)]
                    : List.generate(50, (i) => _dst(i + 1, cancelled: true)),
              )
            : _standard(r),
      );
      await signIn(adapter);
      final candidates = await items(school);
      final proof = (await directory.facilityDetail(
        school,
        candidates.rows.first,
      )).schedule!;
      final second = (await directory.facilityDetail(
        school,
        candidates.rows.last,
      )).schedule!;
      final selected = FacilityScheduleSelection.review(proof, _date, _date)!;
      final first = await directory.facilitySchedule(school, selected);
      final before = adapter.requests.length;
      for (final other in [
        FacilityScheduleSelection.review(proof, '2028-11-04', _date)!,
        FacilityScheduleSelection.review(second, _date, _date)!,
      ]) {
        await expectLater(
          directory.facilitySchedule(school, other, after: first.next),
          denied,
        );
      }
      final foreign = SchoolMembership.fromJson({
        ...otherMember,
        'permissions': [_readCat, _readSchedule],
      });
      await expectLater(
        directory.facilitySchedule(foreign, selected, after: first.next),
        denied,
      );
      expect(adapter.requests.length, before);
      final next = await directory.facilitySchedule(
        school,
        selected,
        after: first.next,
      );
      expect(
        next.reservations.single.state,
        FacilityReservationState.cancelled,
      );
      expect(next.next, isNull);
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _cap,
        _exact,
        _calendar,
        _cap,
      ]);
      expect(adapter.requests[before + 2].queryParameters, {
        'from': _date,
        'to': _date,
        'limit': 50,
        'after': _slotId(50),
      });
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      await expectLater(
        directory.facilitySchedule(school, selected, after: first.next),
        denied,
      );
    },
  );

  test(
    'repeated local clock preserves both offsets while instant duration stays correct',
    () async {
      final chosen = await reviewed(DirectoryAdapter(_standard));
      final data = await directory.facilitySchedule(school, chosen);
      final repeated = data.reservations.first;
      expect(chosen.timezone, _zone);
      expect(repeated.bookingTimezone, _bookingZone);
      expect(repeated.starts.offset, 'UTC-04:00');
      expect(repeated.ends.offset, 'UTC-05:00');
      expect(repeated.starts.hour, 1);
      expect(repeated.starts.minute, 45);
      expect(repeated.ends.minute, 15);
      expect(
        repeated.ends.instant.difference(repeated.starts.instant),
        const Duration(minutes: 30),
      );
      expect(data.reservations.last.ends.schoolDay, DateTime.utc(2028, 11, 6));
      expect(data.reservations.last.ends.offset, 'UTC+05:30');
    },
  );

  test(
    'malformed intervals, mismatched state, or owner data reject entire page',
    () async {
      var row = _dst(1);
      final adapter = DirectoryAdapter(
        (r) => r.path == _calendar ? (200, [row]) : _standard(r),
      );
      final choice = await reviewed(adapter);
      for (final extra in <Map<String, Object?>>[
        {'ownerName': 'Synthetic hidden owner'},
        {'revision': 1},
        {'state': 'DRAFT'},
        {'timezone': 'not a zone'},
        {'endsAt': '${_date}T01:15:00-04:00'},
        {'startsAt': '${_date}T01:45:09-04:00'},
        {'startsAt': '${_date}T01:45:00+18:10'},
        {'endsAt': '2028-11-06T00:15:00-05:00'},
        {
          'startsAt': '2028-11-15T01:45:00-04:00',
          'endsAt': '2028-11-15T02:45:00-04:00',
        },
      ]) {
        row = {..._dst(1), ...extra};
        await expectLater(directory.facilitySchedule(school, choice), bad);
      }
    },
  );

  test(
    'changed school clock or revoked schedule right invalidates the window',
    () async {
      var between = false;
      var before = false;
      var revoke = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _cap && revoke) {
          return (200, _capability(schedule: false));
        }
        if (r.path == _cap && before) {
          return (200, _capability(day: '2028-11-06'));
        }
        if (r.path == _calendar && between) before = true;
        return _standard(r);
      });
      final choice = await reviewed(adapter);
      between = true;
      await expectLater(directory.facilitySchedule(school, choice), obsolete);
      expect(adapter.requests.where((r) => r.path == _calendar), hasLength(1));
      await expectLater(directory.facilitySchedule(school, choice), obsolete);
      expect(adapter.requests.where((r) => r.path == _calendar), hasLength(1));
      before = false;
      revoke = true;
      await expectLater(directory.facilitySchedule(school, choice), denied);
      expect(adapter.requests.where((r) => r.path == _calendar), hasLength(1));
    },
  );

  testWidgets(
    'large text exact schedule uses explicit dates, offsets and no identities',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(_standard);
      await showRoom(tester, adapter);
      expect(find.textContaining('Capacity: 1,200'), findsOneWidget);
      await tap(tester, 'Choose reservation dates');
      expect(adapter.requests.where((r) => r.path == _calendar), isEmpty);
      await fillDates(tester, '2028-10-04', _date);
      await tap(tester, 'Show recorded reservations');
      expect(
        find.textContaining('Enter valid YYYY-MM-DD dates'),
        findsOneWidget,
      );
      expect(adapter.requests.where((r) => r.path == _calendar), isEmpty);
      await tester.scrollUntilVisible(
        find.byType(TextField).first.hitTestable(),
        -120,
        scrollable: find.byType(Scrollable).first,
      );
      await fillDates(tester, _date, _date);
      await tap(tester, 'Show recorded reservations');
      expect(
        find.textContaining('Date filter time zone: $_zone'),
        findsOneWidget,
      );
      final starts = find.textContaining('1:45 AM (UTC-04:00)');
      await tester.scrollUntilVisible(
        starts.hitTestable(),
        110,
        scrollable: find.byType(Scrollable).first,
      );
      expect(starts, findsOneWidget);
      expect(find.textContaining('1:15 AM (UTC-05:00)'), findsOneWidget);
      expect(find.text('Booking time zone: $_bookingZone'), findsOneWidget);
      expect(find.text(_slotId(1)), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('catalogue-only user sees details but not scheduling controls', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) => r.path == membershipPath
          ? (
              200,
              [
                {
                  ..._member,
                  'permissions': [_readCat],
                },
              ],
            )
          : _standard(r),
    );
    await showRoom(tester, adapter);
    expect(
      find.textContaining('State: Available', findRichText: true),
      findsNothing,
    );
    expect(find.textContaining('Catalogue state: Available'), findsOneWidget);
    expect(find.text('Choose reservation dates'), findsNothing);
    expect(
      adapter.requests.where((r) => r.path.endsWith('/reservations')),
      isEmpty,
    );
  });

  testWidgets(
    'lock cancels current schedule; date drafts and late bookings do not survive',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final started = Completer<void>();
      final adapter = DirectoryAdapter((r) {
        if (r.path == _calendar) {
          started.complete();
          return pending.future;
        }
        return _standard(r);
      });
      await showRoom(tester, adapter);
      await tap(tester, 'Choose reservation dates');
      await fillDates(tester, _date, _date);
      await tap(tester, 'Show recorded reservations', settle: false);
      await tester.pump();
      for (var i = 0; i < 30 && !started.isCompleted; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(started.isCompleted, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      pending.complete((200, [_dst(1)]));
      await tester.pump();
      expect(find.text('Booked'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Oak Grove'), findsOneWidget);
      expect(find.text(_room), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Booked'), findsNothing);
    },
  );
}
