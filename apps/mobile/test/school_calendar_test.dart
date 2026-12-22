import 'dart:async';
import 'dart:convert';
import 'dart:typed_data' show Uint8List;
import 'dart:ui' show Size;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:eduverse_mobile/features/workspace/presentation/workspace_screen.dart' show calendarDraftReplacementFeatureProvider;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable, TextField;

import 'my_children_test.dart' show activeMember, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _membership = '/api/v1/me/schools';
const _calendar = '/api/v1/schools/$schoolId/my-calendar';
const _staffCalendar = '/api/v1/schools/$schoolId/calendar-events';
const _staffRead = 'calendar.read';
const _linkedChildren = '/api/v1/schools/$schoolId/my-children';
const _firstChild = '665a8ad5-5474-4ce3-95a8-000000010001';
const _nextChild = '665a8ad5-5474-4ce3-95a8-000000010002';
const _ownStudent = '/api/v1/schools/$schoolId/my-student';
const _eventAccess =
    '/api/v1/schools/$schoolId/calendar-event-registration/capabilities';
const _start = '2028-02-28';
const _end = '2028-03-02';

Map<String, Object?> _event(int i) => {
  'id': '665a8ad5-5474-4ce3-95a8-${i.toString().padLeft(12, '0')}',
  'title': 'Synthetic calendar entry $i',
  'kind': i == 1 ? 'CLOSURE' : 'EVENT',
  'startsOn': '2028-02-29',
  'endsOn': '2028-03-01',
  'classLabel': i == 1 ? null : 'Synthetic class',
  'section': i == 1 ? null : 'B',
};

final _closureRead = '$_calendar/closures/${_event(1)['id']}';
final _linkedClosureRead =
    '$_calendar/children/$_firstChild/closures/${_event(1)['id']}';

Map<String, Object?> _child(String id, String displayName) => {
  'studentId': id,
  'displayName': displayName,
};


String _closureBody({
  Object? id,
  String startsOn = '2028-02-29',
  String endsOn = '2028-03-01',
  String scope = 'SCHOOL_WIDE',
}) =>
    '{"scope":"$scope","endsOn":"$endsOn","id":"${id ?? _event(1)['id']}",'
    '"startsOn":"$startsOn"}';

ResponseBody _closureResponse({
  String? body,
  int status = 200,
  String contentType = 'application/json',
  String? cacheControl = 'private, no-store',
  String? contentRange,
}) => ResponseBody.fromString(
  body ?? _closureBody(),
  status,
  headers: {
    Headers.contentTypeHeader: [contentType],
    if (cacheControl != null) 'cache-control': [cacheControl],
    if (contentRange != null) 'content-range': [contentRange],
  },
);

class _ClosureAdapter extends DirectoryAdapter {
  _ClosureAdapter(super.reply, this.exact, {this.pointPath});
  final FutureOr<ResponseBody> Function() exact;
  final String? pointPath;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (options.path != (pointPath ?? _closureRead)) {
      return super.fetch(options, data, cancel);
    }
    requests.add(options);
    return exact();
  }
}

class _PrivateCalendarAdapter extends DirectoryAdapter {
  _PrivateCalendarAdapter(super.reply);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final (status, wire) = await reply(options);
    return ResponseBody.fromString(
      jsonEncode(wire),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        'cache-control': ['no-store'],
      },
    );
  }
}

Map<String, Object?> _staffEvent(int number) => {
  ..._event(number),
  'title': 'Private synthetic staff event $number',
  'state': number == 1 ? 'DRAFT' : 'CANCELLED',
  'yearId': '5c74cf3f-73f8-4aae-aac6-4a55fadc1869',
  'classId': '0fd41361-0745-49d3-9777-d8a02f7e902a',
  'classLabel': 'Not shown class label',
  'section': 'Not shown section',
  'yearLabel': 'Not shown year label',
  'revision': 2,
};

final _replacementRow = {..._staffEvent(1), 'kind': 'EVENT', 'revision': 0};
final _replacementOriginal = _replacementRow['id'];
final _replacementRoot = '$_staffCalendar/$_replacementOriginal';
const _replacementOperation = 'aaaaaaaa-aaaa-8aaa-8aaa-aaaaaaaaaaaa';
const _replacementDestination = 'bbbbbbbb-bbbb-8bbb-8bbb-bbbbbbbbbbbb';
final _replacementFingerprint = List.filled(64, 'a').join();
const _targetStart = '2028-03-10';
const _targetEnd = '2028-03-11';
final _calendarManager = {...activeMember, 'permissions': ['calendar.manage']};

class _CalendarReplacementAdapter extends DirectoryAdapter {
  _CalendarReplacementAdapter() : super((_) => (404, null));
  bool grant = true, nativeEnabled = true, lose = false, recorded = false, wrongReview = false, wrongReceipt = false, lateRevoke = false;
  final writes = <RequestOptions>[];
  Map<String, Object?> row = {..._replacementRow};
  Map<String, Object?> proof() => {
    'schoolId': schoolId, 'originalId': _replacementOriginal,
    'scope': {'yearId': _replacementRow['yearId'], 'classId': _replacementRow['classId'],
      'title': _replacementRow['title'], 'kind': 'EVENT'},
    'source': {'startsOn': _replacementRow['startsOn'], 'endsOn': _replacementRow['endsOn']},
    'target': {'startsOn': _targetStart, 'endsOn': _targetEnd}, 'reviewedTimezone': 'Asia/Kolkata',
    'reviewedSchoolDay': '2028-02-01', 'fingerprint': _replacementFingerprint, 'operationId': _replacementOperation,
  };
  Map<String, Object?> receipt() => {...proof(), 'replacementId': wrongReceipt ? _replacementOperation : _replacementDestination};
  @override
  Future<ResponseBody> fetch(RequestOptions request, Stream<Uint8List>? data, Future<void>? cancel) async {
    requests.add(request);
    ResponseBody response(Object? body, [int status = 200]) => ResponseBody.fromString(jsonEncode(body), status,
        headers: {'content-type': ['application/json'], 'cache-control': ['no-store']});
    if (request.path == _membership) return response([grant ? _calendarManager : {...activeMember, 'permissions': [_staffRead]}]);
    if (request.path == _staffCalendar) return response([row]);
    if (request.path == '$_replacementRoot/replacement-review' && request.method == 'POST') {
      if (!nativeEnabled) return response(null, 404);
      if (recorded) return response(null, 409);
      expect(request.data, {'targetStartsOn': _targetStart, 'targetEndsOn': _targetEnd});
      return response(wrongReview ? {...proof(), 'reviewedSchoolDay': '2028-03-01'} : proof());
    }
    if (request.path == '$_replacementRoot/reviewed-replacement' && request.method == 'POST') {
      writes.add(request);
      recorded = true;
      if (lateRevoke) grant = false;
      return lose ? response(null, 503) : response(receipt(), 201);
    }
    if (request.path == '$_replacementRoot/replacement-receipt/$_replacementOperation' && request.method == 'GET') {
      expect(request.queryParameters, {'targetStartsOn': _targetStart, 'targetEndsOn': _targetEnd,
        'reviewedTimezone': 'Asia/Kolkata', 'reviewedSchoolDay': '2028-02-01', 'expectedFingerprint': _replacementFingerprint});
      return recorded ? response(receipt()) : response(null, 404);
    }
    return response(null, 404);
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(activeMember);
  final range = SchoolCalendarRange.tryParse(_start, _end)!;

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> signIn() async {
    await session.restore();
    await session.signIn();
  }

  Future<void> tapInList(
    WidgetTester tester,
    String text, [
    double step = 110,
  ]) async {
    final button = find.text(text).hitTestable();
    await tester.scrollUntilVisible(
      button,
      step,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<void> mountCalendar(
    WidgetTester tester,
    DirectoryAdapter adapter, {
    bool enableReplacement = false,
  }) async {
    dio.httpClientAdapter = adapter;
    await signIn();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWithValue(
            WorkspaceRuntime(session, directory),
          ),
          if (enableReplacement) calendarDraftReplacementFeatureProvider.overrideWithValue(true),
        ],
        child: const EduverseApp(initialLocation: '/workspace'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oak Grove'));
    await tester.pumpAndSettle();
    await tapInList(tester, 'School calendar');
  }

  Future<void> fillDates(WidgetTester tester, String from, String to) async {
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), from);
    await tester.enterText(fields.at(1), to);
    await tester.pump();
  }

  (int, Object?) standard(RequestOptions r) => switch (r.path) {
    _membership => (200, [activeMember]),
    _calendar => (200, [_event(1)]),
    _ => (404, null),
  };

  test('calendar views preserve exact leap and year boundary dates', () {
    final day = SchoolCalendarRange.tryFromAnchor(
      '2028-02-29', SchoolCalendarWindow.day,
    )!;
    expect(day.from, DateTime.utc(2028, 2, 29));
    expect(day.to, day.from);
    final week = SchoolCalendarRange.tryFromAnchor(
      '2028-12-29', SchoolCalendarWindow.sevenDays,
    )!;
    expect(week.to, DateTime.utc(2029, 1, 4));
    final month = SchoolCalendarRange.tryFromAnchor(
      '2028-02-15', SchoolCalendarWindow.month,
    )!;
    expect(month.from, DateTime.utc(2028, 2, 1));
    expect(month.to, DateTime.utc(2028, 2, 29));
    expect(
      SchoolCalendarRange.tryFromAnchor(
        '2027-02-29', SchoolCalendarWindow.day,
      ),
      isNull,
    );
  });

  test('manager explicit calendar replacement lane retains exact private event scope; one confirmation then historical GET', () async {
    final adapter = _CalendarReplacementAdapter();
    dio.httpClientAdapter = adapter;
    await signIn();
    final manager = SchoolMembership.fromJson(_calendarManager);
    final month = SchoolCalendarRange.tryFromAnchor('2028-02-01', SchoolCalendarWindow.month)!;
    final readonly = await directory.staffCalendarMonth(manager, month, cancel: CancelToken());
    expect(directory.canReviewCalendarDraftReplacement(manager, readonly.events.single), isFalse);
    final page = await directory.staffCalendarMonth(manager, month, includeDraftReplacement: true, cancel: CancelToken());
    final row = page.events.single;
    final review = await directory.prepareCalendarDraftReplacement(manager, row, _targetStart, _targetEnd, cancel: CancelToken());
    final held = await directory.prepareCalendarDraftReplacement(manager, row, _targetStart, _targetEnd, cancel: CancelToken());
    expect(review.classLabel, 'Not shown class label');
    expect(review.targetStart, _targetStart);
    expect(adapter.writes, isEmpty);
    expect(await directory.confirmCalendarDraftReplacement(manager, review, cancel: CancelToken()), CalendarDraftReplacementOutcome.recorded);
    expect(await directory.confirmCalendarDraftReplacement(manager, held, cancel: CancelToken()), CalendarDraftReplacementOutcome.notSent);
    expect(adapter.writes.single.data, {'targetStartsOn': _targetStart, 'targetEndsOn': _targetEnd,
      'reviewedTimezone': 'Asia/Kolkata', 'reviewedSchoolDay': '2028-02-01', 'expectedFingerprint': _replacementFingerprint,
      'operationId': _replacementOperation});
    expect(adapter.requests.where((r) => r.path.contains('/replacement-receipt/')).single.method, 'GET');
  });

  test('only class-bound never-published EVENT draft eligible; native off or stale day prevents confirmation', () async {
    final adapter = _CalendarReplacementAdapter();
    dio.httpClientAdapter = adapter;
    await signIn();
    final manager = SchoolMembership.fromJson(_calendarManager);
    final month = SchoolCalendarRange.tryFromAnchor('2028-02-01', SchoolCalendarWindow.month)!;
    Future<StaffCalendarRegisterItem> selected() async => (await directory.staffCalendarMonth(manager, month, includeDraftReplacement: true, cancel: CancelToken())).events.single;
    for (final wrong in [
      {..._replacementRow, 'kind': 'CLOSURE'},
      {..._replacementRow, 'revision': 1},
      {..._replacementRow, 'state': 'PUBLISHED'},
      {..._replacementRow, 'classId': null, 'classLabel': null, 'section': null},
    ]) {
      adapter.row = wrong;
      expect(directory.canReviewCalendarDraftReplacement(manager, await selected()), isFalse);
    }
    adapter.row = {..._replacementRow};
    final row = await selected();
    adapter.nativeEnabled = false;
    await expectLater(directory.prepareCalendarDraftReplacement(manager, row, _targetStart, _targetEnd, cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    adapter.nativeEnabled = true;
    adapter.wrongReview = true;
    await expectLater(directory.prepareCalendarDraftReplacement(manager, row, _targetStart, _targetEnd, cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    expect(adapter.writes, isEmpty);
  });

  test('lost mutation and wrong receipt stay uncertain; exact historical GET only and relock/revoke do not resend', () async {
    final adapter = _CalendarReplacementAdapter()..lose = true;
    dio.httpClientAdapter = adapter;
    await signIn();
    final manager = SchoolMembership.fromJson(_calendarManager);
    final month = SchoolCalendarRange.tryFromAnchor('2028-02-01', SchoolCalendarWindow.month)!;
    final page = await directory.staffCalendarMonth(manager, month, includeDraftReplacement: true, cancel: CancelToken());
    final review = await directory.prepareCalendarDraftReplacement(manager, page.events.single, _targetStart, _targetEnd, cancel: CancelToken());
    expect(await directory.confirmCalendarDraftReplacement(manager, review, cancel: CancelToken()), CalendarDraftReplacementOutcome.uncertain);
    adapter.wrongReceipt = true;
    expect(await directory.checkCalendarDraftReplacement(manager, review, cancel: CancelToken()), CalendarDraftReplacementOutcome.uncertain);
    expect(directory.canReviewCalendarDraftReplacement(manager, page.events.single), isFalse);
    adapter.wrongReceipt = false;
    adapter.grant = false;
    expect(await directory.checkCalendarDraftReplacement(manager, review, cancel: CancelToken()), CalendarDraftReplacementOutcome.uncertain);
    adapter.grant = true;
    expect(await directory.checkCalendarDraftReplacement(manager, review, cancel: CancelToken()), CalendarDraftReplacementOutcome.observed);
    expect(await directory.confirmCalendarDraftReplacement(manager, review, cancel: CancelToken()), CalendarDraftReplacementOutcome.notSent);
    final epoch = session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch, revalidate: false);
    expect(await directory.checkCalendarDraftReplacement(manager, review, cancel: CancelToken()), CalendarDraftReplacementOutcome.uncertain);
    expect(adapter.writes, hasLength(1));
  });

  testWidgets('calendar draft replacement build flag is off by default for managers', (tester) async {
    final adapter = _CalendarReplacementAdapter();
    await mountCalendar(tester, adapter);
    await tapInList(tester, 'Staff calendar register');
    expect(find.text('Review future class event draft replacements'), findsNothing);
    expect(adapter.writes, isEmpty);
  });

  testWidgets('opted-in manager reviews explicit dates before one native draft replacement', (tester) async {
    final adapter = _CalendarReplacementAdapter();
    await mountCalendar(tester, adapter, enableReplacement: true);
    await tapInList(tester, 'Staff calendar register');
    await tapInList(tester, 'Review future class event draft replacements');
    await tester.enterText(find.byType(TextField).first, '2028-02');
    await tapInList(tester, 'Show staff calendar month');
    expect(find.text('Not shown class label'), findsNothing);
    await tapInList(tester, 'Review exact class event draft replacement');
    await fillDates(tester, _targetStart, _targetEnd);
    await tapInList(tester, 'Review exact replacement dates');
    expect(find.textContaining('Not shown class label'), findsOneWidget);
    expect(find.textContaining(_targetStart), findsOneWidget);
    expect(adapter.writes, isEmpty);
    await tapInList(tester, 'Confirm exact class event draft replacement');
    expect(find.textContaining('historical draft replacement receipt and read-back'), findsOneWidget);
    expect(adapter.writes, hasLength(1));
  });

  testWidgets('staff month is explicit and renders only the private register projection', (
    tester,
  ) async {
    final member = {...activeMember, 'permissions': [_staffRead]};
    final adapter = _PrivateCalendarAdapter(
      (r) => switch (r.path) {
        _membership => (200, [member]),
        _staffCalendar => (200, [_staffEvent(1)]),
        _ => standard(r),
      },
    );
    await mountCalendar(tester, adapter);
    final before = adapter.requests.length;
    await tapInList(tester, 'Staff calendar register');
    expect(adapter.requests, hasLength(before));
    final input = find.byType(TextField);
    await tester.enterText(input, '2028-13');
    await tapInList(tester, 'Show staff calendar month');
    expect(find.text('Enter a valid school month.'), findsOneWidget);
    expect(adapter.requests, hasLength(before));
    await tester.enterText(input, '2028-02');
    await tapInList(tester, 'Show staff calendar month');
    expect(find.text('Private synthetic staff event 1'), findsOneWidget);
    expect(find.textContaining('Closure · Draft'), findsOneWidget);
    expect(find.text('Not shown class label'), findsNothing);
    expect(find.text('Not shown section'), findsNothing);
    expect(find.text('Not shown year label'), findsNothing);
    expect(find.text(_event(1)['id']! as String), findsNothing);
    final calls = adapter.requests.skip(before).toList();
    expect(calls.map((r) => (r.method, r.path)), [
      ('GET', _membership),
      ('GET', _staffCalendar),
      ('GET', _membership),
    ]);
    expect(calls[1].queryParameters, {
      'from': '2028-02-01', 'to': '2028-02-29', 'limit': 25,
    });
    expect(calls.every((r) => r.data == null), isTrue);
  });

  test('staff calendar keyset uses the last visible row and rejects late grant loss', () async {
    var grant = true;
    var revoke = false;
    final member = {...activeMember, 'permissions': [_staffRead]};
    final staff = SchoolMembership.fromJson(member);
    final adapter = _PrivateCalendarAdapter((r) {
      if (r.path == _membership) {
        return (
          200,
          [grant ? member : {...member, 'permissions': <String>[]}],
        );
      }
      if (r.path != _staffCalendar) return (404, null);
      if (revoke) grant = false;
      return r.queryParameters.containsKey('after')
          ? (200, [_staffEvent(25)])
          : (200, [for (var n = 1; n <= 25; n++) _staffEvent(n)]);
    });
    dio.httpClientAdapter = adapter;
    await signIn();
    final month = SchoolCalendarRange.tryFromAnchor(
      '2028-02-01',
      SchoolCalendarWindow.month,
    )!;
    final march = SchoolCalendarRange.tryFromAnchor(
      '2028-03-01',
      SchoolCalendarWindow.month,
    )!;
    final first = await directory.staffCalendarMonth(
      staff,
      month,
      cancel: CancelToken(),
    );
    expect(first.events, hasLength(24));
    final before = adapter.requests.length;
    await expectLater(
      directory.staffCalendarMonth(
        staff,
        march,
        after: first.next!,
        cancel: CancelToken(),
      ),
      failure(DirectoryFailureKind.forbidden),
    );
    expect(adapter.requests, hasLength(before));
    revoke = true;
    await expectLater(
      directory.staffCalendarMonth(
        staff,
        month,
        after: first.next!,
        cancel: CancelToken(),
      ),
      failure(DirectoryFailureKind.forbidden),
    );
    final second = adapter.requests.skip(before).toList();
    expect(second.map((r) => r.path), [
      _membership, _staffCalendar, _membership,
    ]);
    expect(second[1].queryParameters['after'], _event(24)['id']);
  });

  testWidgets('opening a calendar window reads only its explicit date range', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) => r.path == _calendar ? (200, []) : standard(r),
    );
    await mountCalendar(tester, adapter);
    expect(find.text('Staff calendar register'), findsNothing);
    await fillDates(tester, '2028-02-29', '');
    expect(adapter.requests.where((r) => r.path == _calendar), isEmpty);
    await tapInList(tester, 'Show this day');
    expect(adapter.requests.last.queryParameters, {
      'from': '2028-02-29', 'to': '2028-02-29', 'limit': SchoolDirectory.pageSize,
    });
    await tapInList(tester, 'Change date range');
    expect(adapter.requests.where((r) => r.path == _calendar), hasLength(1));
    await tapInList(tester, 'Show 7 days from start');
    expect(adapter.requests.last.queryParameters, {
      'from': '2028-02-29', 'to': '2028-03-06', 'limit': SchoolDirectory.pageSize,
    });
    await tapInList(tester, 'Change date range');
    await tapInList(tester, 'Show this month');
    expect(adapter.requests.last.queryParameters, {
      'from': '2028-02-01', 'to': '2028-02-29', 'limit': SchoolDirectory.pageSize,
    });
    expect(adapter.requests.where((r) => r.path == _calendar), hasLength(3));
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

  test('checks only the selected child and rejects wrong closure scope', () async {
    var acceptScope = false;
    var childStillLinked = true;
    var revokeDuringExactRead = false;
    final adapter = _ClosureAdapter(
      (r) => switch (r.path) {
        _linkedChildren => (
          200,
          [
            if (childStillLinked) _child(_firstChild, 'Synthetic first child'),
            _child(_nextChild, 'Synthetic sibling'),
          ],
        ),
        _calendar => (
          200,
          [
            {
              ..._event(1),
              'classLabel': 'Synthetic class',
              'section': 'B',
            },
          ],
        ),
        _ => standard(r),
      },
      () {
        if (revokeDuringExactRead) childStillLinked = false;
        return _closureResponse(
          body: _closureBody(
            scope: acceptScope ? 'RECORDED_CLASS' : 'SCHOOL_WIDE',
          ),
        );
      },
      pointPath: _linkedClosureRead,
    );
    dio.httpClientAdapter = adapter;
    await signIn();
    final page = await directory.myCalendar(school, range);
    final event = page.events.single;
    final childPage = await directory.linkedClosureChildren(
      school,
      range,
      page,
      event,
      cancel: CancelToken(),
    );
    final first = childPage.children.first;

    Future<bool> check() => directory.checkLinkedCalendarClosure(
      school,
      range,
      page,
      event,
      childPage,
      first,
      cancel: CancelToken(),
    );

    await expectLater(check(), failure(DirectoryFailureKind.invalidResponse));
    acceptScope = true;
    expect(await check(), isTrue);
    final beforeRevocation = adapter.requests
        .where((r) => r.path == _linkedClosureRead)
        .length;
    revokeDuringExactRead = true;
    expect(await check(), isFalse);
    expect(await check(), isFalse);
    expect(
      adapter.requests.where((r) => r.path == _linkedClosureRead),
      hasLength(beforeRevocation + 1),
    );
    expect(
      adapter.requests.any((r) => r.path.contains('/children/$_nextChild/')),
      isFalse,
    );
    expect(adapter.requests.any((r) => r.path == _closureRead), isFalse);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

  testWidgets(
    'linked closure chooses again from the same freshly verified later child page',
    (tester) async {
      String precedingId(int i) =>
          '665a8ad5-5474-4ce3-95a8-${i.toString().padLeft(12, '0')}';
      final preceding = List.generate(
        SchoolDirectory.pageSize,
        (i) => _child(precedingId(i + 1), 'Synthetic preceding child ${i + 1}'),
      );
      final after = precedingId(preceding.length);
      const selectedName = 'Synthetic later-page child';
      var checks = 0;
      var stillLinked = true;
      final adapter = _ClosureAdapter(
        (r) {
          if (r.path != _linkedChildren) return standard(r);
          final cursor = r.queryParameters['after'];
          if (cursor == null) return (200, preceding);
          expect(cursor, after);
          return (200, stillLinked ? [_child(_firstChild, selectedName)] : []);
        },
        () => _closureResponse(status: ++checks == 1 ? 503 : 200),
        pointPath: _linkedClosureRead,
      );
      await mountCalendar(tester, adapter);
      await fillDates(tester, _start, _end);
      await tapInList(tester, 'Show published calendar');
      expect(adapter.requests.where((r) => r.path == _linkedChildren), isEmpty);
      await tapInList(tester, 'Check for a linked child');
      await tapInList(tester, 'Next page', 280);
      await tapInList(tester, selectedName);
      expect(
        find.textContaining('This does not mean school is open'),
        findsOneWidget,
      );
      expect(find.text(selectedName), findsNothing);
      final begin = adapter.requests.length;
      await tapInList(tester, 'Choose a linked child again');
      expect(find.text(selectedName), findsOneWidget);
      expect(find.text('Page 2'), findsOneWidget);
      expect(
        adapter.requests
            .skip(begin)
            .map((r) => (r.path, r.queryParameters['after'])),
        [(_linkedChildren, after)],
      );
      expect(checks, 1);

      final deliberate = adapter.requests.length;
      await tapInList(tester, selectedName);
      expect(
        find.textContaining('still recorded for the selected child'),
        findsOneWidget,
      );
      expect(
        adapter.requests
            .skip(deliberate)
            .map((r) => (r.path, r.queryParameters['after'])),
        [
          (_linkedChildren, after),
          (_membership, null),
          (_calendar, null),
          (_linkedClosureRead, null),
          (_linkedChildren, after),
        ],
      );
      expect(
        adapter.requests
            .skip(deliberate)
            .singleWhere((r) => r.path == _calendar)
            .queryParameters,
        {'from': _start, 'to': _end, 'limit': SchoolDirectory.pageSize},
      );
      expect(checks, 2);
      stillLinked = false;
      final fresh = adapter.requests.length;
      await tapInList(tester, 'Choose a linked child again');
      expect(find.text('No linked children on this page.'), findsOneWidget);
      expect(find.text(selectedName), findsNothing);
      expect(
        find.textContaining('still recorded for the selected child'),
        findsNothing,
      );
      expect(
        adapter.requests
            .skip(fresh)
            .map((r) => (r.path, r.queryParameters['after'])),
        [(_linkedChildren, after)],
      );
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('guardian closure 404 stays neutral until a fresh exact check', (
    tester,
  ) async {
    var checks = 0;
    final adapter = _ClosureAdapter(
      (r) => r.path == _linkedChildren
          ? (200, [_child(_firstChild, 'Synthetic first child')])
          : standard(r),
      () => ++checks == 1 ? _closureResponse(status: 404) : _closureResponse(),
      pointPath: _linkedClosureRead,
    );
    await mountCalendar(tester, adapter);
    await fillDates(tester, _start, _end);
    await tapInList(tester, 'Show published calendar');
    expect(adapter.requests.where((r) => r.path == _linkedChildren), isEmpty);
    await tapInList(tester, 'Check for a linked child');
    await tapInList(tester, 'Synthetic first child');
    expect(
      find.textContaining('This does not mean school is open'),
      findsOneWidget,
    );
    expect(find.text('Synthetic first child'), findsNothing);

    await tapInList(tester, 'Choose a linked child again');
    await tapInList(tester, 'Synthetic first child');
    expect(
      find.textContaining('still recorded for the selected child'),
      findsOneWidget,
    );
    expect(
      adapter.requests.where((r) => r.path == _linkedClosureRead),
      hasLength(2),
    );
    expect(adapter.requests.where((r) => r.path == _closureRead), isEmpty);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    expect(tester.takeException(), isNull);
  });

  test('accepts exact school dates and API range boundary only', () {
    expect(
      SchoolCalendarRange.tryParse(
        '2028-01-01',
        '2029-01-01',
      )!.to.difference(DateTime.utc(2028)).inDays,
      366,
    );
    expect(SchoolCalendarRange.tryParse('2028-01-01', '2029-01-02'), isNull);
    expect(SchoolCalendarRange.tryParse('2028-02-29', '2028-02-29'), isNotNull);
    expect(SchoolCalendarRange.tryParse('2027-02-29', '2027-03-01'), isNull);
    expect(SchoolCalendarRange.tryParse('2028-03-02', '2028-03-01'), isNull);
    expect(SchoolCalendarRange.tryParse('1899-12-31', '1900-01-01'), isNull);
    expect(
      SchoolCalendarRange.tryParse('2028-01-01T00:00:00Z', '2028-01-02'),
      isNull,
    );
  });

  test(
    'exact protected queries recheck membership and use keyset independent of display sorting',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _calendar
            ? r.queryParameters['after'] == null
                  ? (
                      200,
                      [
                        ...List.generate(49, (i) => _event(i + 1)),
                        {..._event(50), 'startsOn': _start},
                      ],
                    )
                  : (200, [_event(51)])
            : standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final first = await directory.myCalendar(school, range);
      expect(first.events.first.title, 'Synthetic calendar entry 50');
      expect(first.events[1].kind, PublishedCalendarKind.closure);
      final more = await directory.myCalendar(school, range, after: first.next);
      expect(more.events.single.classLabel, 'Synthetic class');
      expect(more.next, isNull);
      expect(adapter.requests.map((r) => r.path), [
        _membership,
        _calendar,
        _membership,
        _calendar,
      ]);
      expect(adapter.requests[1].queryParameters, {
        'from': _start,
        'to': _end,
        'limit': 50,
      });
      expect(adapter.requests.last.queryParameters, {
        'from': _start,
        'to': _end,
        'limit': 50,
        'after': _event(50)['id'],
      });
      for (final request in adapter.requests) {
        expect(request.method, 'GET');
        expect(request.headers['Authorization'], 'Bearer access-initial');
        expect(request.headers['Cache-Control'], 'no-store');
        expect(request.followRedirects, isFalse);
        expect(request.data, isNull);
      }
    },
  );

  test(
    'vanished membership, cursor replay across window, school or epoch make no event request',
    () async {
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _membership when revoked => (200, []),
          _calendar => (200, List.generate(50, (i) => _event(i + 1))),
          _ => standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final first = await directory.myCalendar(school, range);
      final deny = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.myCalendar(
          school,
          SchoolCalendarRange.tryParse('2028-03-01', _end)!,
          after: first.next,
        ),
        deny,
      );
      await expectLater(
        directory.myCalendar(
          SchoolMembership.fromJson(otherMember),
          range,
          after: first.next,
        ),
        deny,
      );
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).myCalendar(school, range, after: first.next),
        deny,
      );
      revoked = true;
      await expectLater(
        directory.myCalendar(school, range, after: first.next),
        deny,
      );
      session.suspendProtectedReads();
      await expectLater(
        directory.myCalendar(school, range, after: first.next),
        deny,
      );
      expect(adapter.requests.map((r) => r.path), [
        _membership,
        _calendar,
        _membership,
      ]);
    },
  );

  test(
    'own school-wide action is opt-in and reproof binds exact page',
    () async {
      final adapter = _ClosureAdapter(
        (request) => switch (request.path) {
          _ownStudent => (200, {'displayName': 'Synthetic own learner'}),
          _calendar => (
            200,
            [
              _event(1),
              {..._event(2), 'kind': 'CLOSURE'},
              _event(3),
            ],
          ),
          _ => standard(request),
        },
        _closureResponse,
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final plain = await directory.myCalendar(school, range);
      expect(plain.canCheckOwnSchoolWideClosure(plain.events.first), isFalse);

      final page = await directory.myCalendar(
        school,
        range,
        includeOwnSchoolWideClosureCheck: true,
      );
      expect(page.events.map(page.canCheckOwnSchoolWideClosure), [
        true,
        false,
        false,
      ]);
      expect(page.canCheckOwnSchoolWideClosure(plain.events.first), isFalse);
      expect(adapter.requests.map((r) => r.path), [
        _membership,
        _calendar,
        _membership,
        _calendar,
        _ownStudent,
      ]);

      final taken = adapter.requests.length;
      await directory.checkOwnSchoolWideClosure(
        school,
        range,
        page,
        page.events.first,
      );
      final reads = adapter.requests.skip(taken).toList();
      expect(reads.map((r) => r.path), [
        _ownStudent,
        _membership,
        _calendar,
        _closureRead,
        _ownStudent,
      ]);
      expect(reads[2].queryParameters, {
        'from': _start,
        'to': _end,
        'limit': 50,
      });
      expect(reads[3].queryParameters, isEmpty);
      expect(
        reads.every(
          (r) =>
              r.method == 'GET' &&
              r.data == null &&
              r.followRedirects == false &&
              r.headers['Cache-Control'] == 'no-store' &&
              r.headers['Authorization'] == 'Bearer access-initial',
        ),
        isTrue,
      );
      session.suspendProtectedReads();
      expect(page.canCheckOwnSchoolWideClosure(page.events.first), isFalse);
    },
  );

  test(
    'unlinked or incomplete learner proof never enables a union row',
    () async {
      await signIn();
      for (final studentReply in [
        (404, null),
        (206, {'displayName': 'Synthetic learner'}),
        (200, {'displayName': ''}),
      ]) {
        final adapter = DirectoryAdapter(
          (r) => r.path == _ownStudent ? studentReply : standard(r),
        );
        dio.httpClientAdapter = adapter;
        final data = await directory.myCalendar(
          school,
          range,
          includeOwnSchoolWideClosureCheck: true,
        );
        expect(data.events, hasLength(1));
        expect(data.canCheckOwnSchoolWideClosure(data.events.single), isFalse);
        await expectLater(
          directory.checkOwnSchoolWideClosure(
            school,
            range,
            data,
            data.events.single,
          ),
          failure(DirectoryFailureKind.forbidden),
        );
        expect(adapter.requests.map((r) => r.path), [
          _membership,
          _calendar,
          _ownStudent,
        ]);
      }
    },
  );

  test('only complete exact no-store closure responses prove the row', () async {
    await signIn();
    for (final response in [
      _closureResponse(status: 206),
      _closureResponse(contentRange: 'items 0-0/2'),
      _closureResponse(cacheControl: 'public, no-store'),
      _closureResponse(cacheControl: null),
      _closureResponse(contentType: 'text/plain'),
      _closureResponse(body: _closureBody(scope: 'CLASS')),
      _closureResponse(body: _closureBody(id: _event(2)['id'])),
      _closureResponse(body: _closureBody(startsOn: _start)),
      _closureResponse(body: _closureBody(endsOn: _end)),
      _closureResponse(
        body:
            '{"scope":"CLASS","scope":"SCHOOL_WIDE","id":"${_event(1)['id']}",'
            '"startsOn":"2028-02-29","endsOn":"2028-03-01"}',
      ),
      _closureResponse(
        body:
            '{"scope":"SCHOOL_WIDE",'
            '"learner":"Never expected","id":"${_event(1)['id']}",'
            '"startsOn":"2028-02-29","endsOn":"2028-03-01"}',
      ),
    ]) {
      final adapter = _ClosureAdapter(
        (r) => r.path == _ownStudent
            ? (200, {'displayName': 'Synthetic learner'})
            : standard(r),
        () => response,
      );
      dio.httpClientAdapter = adapter;
      final data = await directory.myCalendar(
        school,
        range,
        includeOwnSchoolWideClosureCheck: true,
      );
      await expectLater(
        directory.checkOwnSchoolWideClosure(
          school,
          range,
          data,
          data.events.single,
        ),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(adapter.requests.last.path, _closureRead);
      expect(
        adapter.requests.where((r) => r.path == _ownStudent),
        hasLength(2),
      );
    }
  });

  test(
    'page cancellation, date replay, scope revocation and post-read loss fail closed',
    () async {
      var currentRecord = _event(1);
      var hasOwnStudent = true;
      final adapter = _ClosureAdapter(
        (r) => switch (r.path) {
          _ownStudent when hasOwnStudent => (
            200,
            {'displayName': 'Synthetic learner'},
          ),
          _calendar => (200, [currentRecord]),
          _ => standard(r),
        },
        () {
          hasOwnStudent = false;
          return _closureResponse();
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final pageCancel = CancelToken();
      final data = await directory.myCalendar(
        school,
        range,
        cancel: pageCancel,
        includeOwnSchoolWideClosureCheck: true,
      );
      final row = data.events.single;
      final differentRange = SchoolCalendarRange.tryParse(
        _start,
        '2028-03-03',
      )!;
      final beforeReplay = adapter.requests.length;
      await expectLater(
        directory.checkOwnSchoolWideClosure(school, differentRange, data, row),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, hasLength(beforeReplay));
      currentRecord = {
        ..._event(1),
        'classLabel': 'Other class',
        'section': 'A',
      };
      await expectLater(
        directory.checkOwnSchoolWideClosure(school, range, data, row),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests.where((r) => r.path == _closureRead), isEmpty);
      currentRecord = _event(1);
      await expectLater(
        directory.checkOwnSchoolWideClosure(school, range, data, row),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(
        adapter.requests.where((r) => r.path == _closureRead),
        hasLength(1),
      );
      expect(adapter.requests.last.path, _ownStudent);
      pageCancel.cancel();
      expect(data.canCheckOwnSchoolWideClosure(row), isFalse);
      final beforeCancel = adapter.requests.length;
      await expectLater(
        directory.checkOwnSchoolWideClosure(school, range, data, row),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, hasLength(beforeCancel));
    },
  );

  testWidgets(
    'only explicit own-closure checks show dated readback; refresh drops it',
    (tester) async {
      var exactChecks = 0;
      final adapter = _ClosureAdapter(
        (r) => r.path == _ownStudent
            ? (200, {'displayName': 'Never display own proof name'})
            : standard(r),
        () => _closureResponse(status: ++exactChecks == 1 ? 404 : 200),
      );
      await mountCalendar(tester, adapter);
      await fillDates(tester, _start, _end);
      await tapInList(tester, 'Show published calendar');
      expect(exactChecks, 0);
      await tapInList(tester, 'Check this closure');
      const unavailable =
          'Could not verify this closure. This does not mean school is open.';
      const confirmed =
          'The school-wide closure is still recorded for the dates shown.';
      expect(find.text(unavailable), findsOneWidget);
      expect(find.text(confirmed), findsNothing);
      await tapInList(tester, 'Check this closure again');
      expect(exactChecks, 2);
      expect(find.text(unavailable), findsNothing);
      expect(find.text(confirmed), findsOneWidget);
      expect(find.text('Never display own proof name'), findsNothing);
      expect(find.text(_event(1)['id']! as String), findsNothing);
      expect(find.text('School closed today'), findsNothing);
      await tapInList(tester, 'Refresh calendar', -120);
      expect(find.text(confirmed), findsNothing);
      expect(exactChecks, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'leaving the foreground discards pending own closure confirmation',
    (tester) async {
      final pending = Completer<ResponseBody>();
      final adapter = _ClosureAdapter(
        (r) => r.path == _ownStudent
            ? (200, {'displayName': 'Synthetic learner'})
            : standard(r),
        () => pending.future,
      );
      await mountCalendar(tester, adapter);
      await fillDates(tester, _start, _end);
      await tapInList(tester, 'Show published calendar');
      final action = find.text('Check this closure').hitTestable();
      await tester.scrollUntilVisible(action, 100);
      await tester.tap(action);
      await tester.pump();
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      final exact = adapter.requests.last;
      expect(exact.path, _closureRead);
      expect(exact.cancelToken!.isCancelled, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(exact.cancelToken!.isCancelled, isTrue);
      pending.complete(_closureResponse());
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Check this closure'), findsNothing);
      expect(
        find.text(
          'The school-wide closure is still recorded for the dates shown.',
        ),
        findsNothing,
      );
    },
  );

  test('malformed and non-published rows are not calendar events', () async {
    await signIn();
    for (final rows in [
      [_event(1), _event(1)],
      [_event(2), _event(1)],
      [
        {..._event(1), 'startsOn': '2028-03-02', 'endsOn': '2028-03-01'},
      ],
      [
        {..._event(1), 'startsOn': '2028-03-04', 'endsOn': '2028-03-05'},
      ],
      [
        {..._event(1), 'classLabel': 'Synthetic class'},
      ],
      [
        {..._event(1), 'state': 'DRAFT'},
      ],
      [
        {..._event(1), 'kind': 'CANCELLED'},
      ],
    ]) {
      dio.httpClientAdapter = DirectoryAdapter(
        (r) => r.path == _calendar ? (200, rows) : standard(r),
      );
      await expectLater(
        directory.myCalendar(school, range),
        failure(DirectoryFailureKind.invalidResponse),
      );
    }
  });

  testWidgets(
    'manual range only; official closure labels and local dates fit enlarged text',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 680);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final adapter = DirectoryAdapter(
        (r) => r.path == _calendar
            ? (
                200,
                [
                  {..._event(1), 'studentName': 'Never visible'},
                  _event(2),
                ],
              )
            : standard(r),
      );
      await mountCalendar(tester, adapter);
      expect(adapter.requests.where((r) => r.path == _calendar), isEmpty);
      await fillDates(tester, _start, '2029-03-06');
      await tapInList(tester, 'Show published calendar');
      expect(
        find.textContaining('no more than 366 days apart'),
        findsOneWidget,
      );
      expect(adapter.requests.where((r) => r.path == _calendar), isEmpty);
      await fillDates(tester, _start, _end);
      await tapInList(tester, 'Show published calendar');
      final closed = find.text('Closure').hitTestable();
      await tester.scrollUntilVisible(closed, 130);
      expect(find.textContaining('February 29, 2028'), findsWidgets);
      expect(find.text('School-wide'), findsOneWidget);
      final section = find.text('Synthetic class · Section B').hitTestable();
      await tester.scrollUntilVisible(section, 120);
      expect(find.text('Event'), findsOneWidget);
      expect(find.text('Never visible'), findsNothing);
      expect(find.text(_event(1)['id']! as String), findsNothing);
      expect(find.text('Download'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'partial later calendar page stays unavailable and retry keeps its cursor',
    (tester) async {
      var nextRead = 0;
      final adapter = DirectoryAdapter((request) {
        if (request.path != _calendar) return standard(request);
        if (request.queryParameters['after'] == null) {
          return (200, List.generate(50, (i) => _event(i + 1)));
        }
        return switch (++nextRead) {
          1 => (206, []),
          2 => (200, [_event(51)]),
          _ => (200, [_event(52)]),
        };
      });
      dio.interceptors.add(
        InterceptorsWrapper(
          onResponse: (response, handler) {
            final request = response.requestOptions;
            if (request.path == _calendar &&
                request.queryParameters['after'] != null &&
                nextRead == 2) {
              response.headers.set('Content-Range', 'items 0-0/2');
            }
            handler.next(response);
          },
        ),
      );
      await mountCalendar(tester, adapter);
      await fillDates(tester, _start, _end);
      await tapInList(tester, 'Show published calendar');
      expect(nextRead, 0);
      await tapInList(tester, 'Next page', 400);
      expect(find.text('School calendar could not be loaded'), findsOneWidget);
      expect(
        find.text('No more published calendar dates were found.'),
        findsNothing,
      );
      expect(find.text('View event registration'), findsNothing);
      expect(nextRead, 1);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('School calendar could not be loaded'), findsOneWidget);
      expect(find.text('Synthetic calendar entry 51'), findsNothing);
      expect(find.text('View event registration'), findsNothing);
      expect(nextRead, 2);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic calendar entry 52'), findsOneWidget);
      expect(find.text('Synthetic calendar entry 51'), findsNothing);
      expect(find.text('View event registration'), findsOneWidget);
      expect(find.text('Next page'), findsNothing);
      expect(nextRead, 3);
      final calendarReads = adapter.requests.where((r) => r.path == _calendar);
      expect(calendarReads, hasLength(4));
      for (final request in calendarReads.skip(1)) {
        expect(request.queryParameters, {
          'from': _start,
          'to': _end,
          'limit': 50,
          'after': _event(50)['id'],
        });
      }
      expect(calendarReads.every((r) => r.method == 'GET'), isTrue);
      expect(
        adapter.requests.where((r) => r.path.startsWith('$_calendar/events/')),
        isEmpty,
      );
    },
  );

  for (final revoked in [false, true]) {
    testWidgets(
      'Back from a later calendar event rechecks that exact page '
      '(school access revoked: $revoked)',
      (tester) async {
        const freshTitle = 'Fresh later calendar event';
        final cursor = _event(50)['id'];
        var returning = false;
        final adapter = DirectoryAdapter((request) {
          if (returning && revoked && request.path == _membership) {
            return (200, [otherMember]);
          }
          if (request.path == _eventAccess) {
            return (
              200,
              {
                'canReadCapacity': false,
                'canManageCapacity': false,
                'canRegisterSelf': true,
                'canReadLinkedChildren': false,
                'schoolToday': _start,
              },
            );
          }
          if (request.path != _calendar) return standard(request);
          final after = request.queryParameters['after'];
          if (after == null) {
            return (200, List.generate(50, (i) => _event(i + 1)));
          }
          expect(after, cursor);
          return (
            200,
            [
              if (returning) {..._event(51), 'title': freshTitle} else _event(51),
            ],
          );
        });

        await mountCalendar(tester, adapter);
        await fillDates(tester, _start, _end);
        await tapInList(tester, 'Show published calendar');
        expect(find.text('Synthetic calendar entry 1'), findsOneWidget);
        final next = find.text('Next page');
        final scrollable = find.byType(Scrollable);
        expect(scrollable, findsOneWidget);
        await tester.scrollUntilVisible(next, 400, scrollable: scrollable);
        await tester.pumpAndSettle();
        expect(next.hitTestable(), findsOneWidget);
        await tester.tap(next.hitTestable());
        await tester.pumpAndSettle();
        expect(find.text('Synthetic calendar entry 51'), findsOneWidget);
        expect(adapter.requests.last.queryParameters, {
          'from': _start,
          'to': _end,
          'limit': 50,
          'after': cursor,
        });

        final beforeOpen = adapter.requests.length;
        await tapInList(tester, 'View event registration');
        expect(find.text('My event registration'), findsOneWidget);
        expect(adapter.requests.skip(beforeOpen).map((r) => r.path), [
          _eventAccess,
        ]);

        returning = true;
        final beforeBack = adapter.requests.length;
        if (revoked) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(find.byTooltip('Back'));
        }
        await tester.pumpAndSettle();
        final reads = adapter.requests.skip(beforeBack).toList();
        expect(find.text('My event registration'), findsNothing);
        expect(find.text('Synthetic calendar entry 51'), findsNothing);
        expect(find.text('Synthetic calendar entry 1'), findsNothing);
        if (revoked) {
          expect(reads.map((r) => r.path), [_membership]);
          expect(find.text('Access no longer available'), findsOneWidget);
          expect(find.text(freshTitle), findsNothing);
          expect(find.text('Page 2'), findsNothing);
        } else {
          expect(reads.map((r) => r.path), [_membership, _calendar]);
          expect(reads.last.queryParameters, {
            'from': _start,
            'to': _end,
            'limit': 50,
            'after': cursor,
          });
          expect(find.text(freshTitle), findsOneWidget);
          expect(find.text('Page 2'), findsOneWidget);
        }
        expect(
          adapter.requests.every(
            (r) =>
                r.method == 'GET' &&
                r.data == null &&
                r.headers['Authorization'] == 'Bearer access-initial',
          ),
          isTrue,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'refresh hides old published data and distinguishes empty from revoked',
    (tester) async {
      var state = 0;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _calendar when state == 1 => (200, []),
          _calendar when state == 2 => (403, null),
          _ => standard(r),
        },
      );
      await mountCalendar(tester, adapter);
      await fillDates(tester, _start, _end);
      await tapInList(tester, 'Show published calendar');
      expect(find.text('Synthetic calendar entry 1'), findsOneWidget);
      state = 1;
      await tapInList(tester, 'Refresh calendar');
      expect(
        find.text('No published calendar dates are shared in this range.'),
        findsOneWidget,
      );
      expect(find.text('Synthetic calendar entry 1'), findsNothing);
      state = 2;
      await tapInList(tester, 'Refresh calendar');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(
        find.text('No published calendar dates are shared in this range.'),
        findsNothing,
      );
    },
  );

  testWidgets(
    'back cancels the date request and a different range never shows stale results',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter((r) {
        if (r.path != _calendar) return standard(r);
        return r.queryParameters['from'] == _start ? pending.future : (200, []);
      });
      await mountCalendar(tester, adapter);
      await fillDates(tester, _start, _end);
      final button = find.text('Show published calendar').hitTestable();
      await tester.scrollUntilVisible(
        button,
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(button);
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final old = adapter.requests.last;
      expect(old.path, _calendar);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      await fillDates(tester, '2028-03-02', '2028-03-03');
      await tapInList(tester, 'Show published calendar');
      pending.complete((200, [_event(1)]));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic calendar entry 1'), findsNothing);
      expect(
        find.text('No published calendar dates are shared in this range.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'native workspace privacy lifecycle cancels and discards calendar results',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _calendar ? pending.future : standard(r),
      );
      await mountCalendar(tester, adapter);
      await fillDates(tester, _start, _end);
      await tester.tap(find.text('Show published calendar'));
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final old = adapter.requests.last;
      expect(old.path, _calendar);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, [_event(1)]));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Synthetic calendar entry 1'), findsNothing);
      expect(find.text(_start), findsNothing);
    },
  );
}
