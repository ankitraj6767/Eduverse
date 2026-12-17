import 'dart:async';
import 'dart:ui' show Size;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable, TextField;

import 'my_children_test.dart'
    show
        activeMember,
        child,
        childrenPath,
        fullPage,
        membershipPath,
        otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _mine = '/api/v1/schools/$schoolId/my-attendance';
const _student = '/api/v1/schools/$schoolId/my-student';
final _linked = '$_mine/children/${child(1)['studentId']}';
const _from = '2028-02-28';
const _to = '2028-03-02';
const _day = '2028-02-29';

Map<String, Object?> mark(int rank, {String day = _day}) => {
  'cursor': '$day~440c0c3d-cec1-4a81-bcd6-${rank.toString().padLeft(12, '0')}',
  'date': day,
  'status': rank == 1 ? 'LATE' : 'EXCUSED',
  'classLabel': 'Synthetic class',
  'section': 'A',
  'yearLabel': 'Synthetic year',
};

(int, Object?) standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [activeMember]),
  _student => (200, {'displayName': 'Synthetic student'}),
  childrenPath => (200, [child(1), child(2)]),
  _mine => (200, [mark(1)]),
  _ when r.path == _linked => (200, [mark(2)]),
  _ => (404, null),
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(activeMember);
  final range = SchoolCalendarRange.tryParse(_from, _to)!;

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.interceptors.add(
      InterceptorsWrapper(onResponse: (response, handler) {
        final request = response.requestOptions;
        if ((request.path == _mine ||
                request.path.startsWith('$_mine/children/')) &&
            request.queryParameters['limit'] == 1) {
          response.headers.set('Cache-Control', 'no-store');
        }
        handler.next(response);
      }),
    );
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
    String text, {
    bool settle = true,
  }) async {
    final target = find.text(text).hitTestable();
    await tester.scrollUntilVisible(
      target,
      125,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> mount(
    WidgetTester tester,
    DirectoryAdapter adapter,
    String tool,
  ) async {
    dio.httpClientAdapter = adapter;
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
    await tapInList(tester, tool);
  }

  Future<void> enterDates(WidgetTester tester, String end) async {
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), _from);
    await tester.enterText(fields.at(1), end);
    await tester.pump();
  }

  test(
    'own proof, descending composite cursor, exact query and GET only',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _mine
            ? (
                200,
                r.queryParameters['after'] == null
                    ? List.generate(50, (i) => mark(51 - i))
                    : [mark(1), mark(10, day: _from)],
              )
            : standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();

      final first = await directory.familyAttendance(school, range);
      expect(first.verifiedChildName, isNull);
      expect(first.records, hasLength(50));
      expect(first.records.first.status, AttendanceStatus.excused);
      expect(first.pageStatusCounts, {
        AttendanceStatus.present: 0,
        AttendanceStatus.absent: 0,
        AttendanceStatus.late: 0,
        AttendanceStatus.excused: 50,
      });
      final next = await directory.familyAttendance(
        school,
        range,
        after: first.next!,
      );
      expect(next.records.map((row) => row.date.day), [29, 28]);
      expect(next.records.first.status, AttendanceStatus.late);
      expect(next.pageStatusCounts, {
        AttendanceStatus.present: 0,
        AttendanceStatus.absent: 0,
        AttendanceStatus.late: 1,
        AttendanceStatus.excused: 1,
      });
      expect(next.next, isNull);
      expect(adapter.requests.map((r) => r.path), [
        _student,
        _mine,
        _student,
        _mine,
      ]);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(adapter.requests.last.queryParameters, {
        'from': _from,
        'to': _to,
        'limit': 50,
        'after': mark(2)['cursor'],
      });
    },
  );

  test(
    'an own point confirms only the chosen civil date and academic year',
    () async {
      var pointRows = <Map<String, Object?>>[
        {...mark(2), 'status': 'PRESENT', 'classLabel': 'Reconfirmed class'},
      ];
      final adapter = DirectoryAdapter(
        (r) => r.path == _mine
            ? (
                200,
                r.queryParameters['limit'] == 1
                    ? pointRows
                    : [mark(2), mark(1)],
              )
            : standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final own = await directory.familyAttendance(school, range);
      final selection = own.records.first.ownPoint!;
      final fresh = await directory.ownAttendancePoint(school, selection);
      expect(fresh?.status, AttendanceStatus.present);
      expect(fresh?.classLabel, 'Reconfirmed class');
      expect(fresh?.ownPoint, isNull);
      expect(adapter.requests.map((r) => (r.method, r.path)), [
        ('GET', _student),
        ('GET', _mine),
        ('GET', _student),
        ('GET', _mine),
      ]);
      final request = adapter.requests.last;
      expect(request.headers['Authorization'], 'Bearer access-initial');
      expect(request.headers['Cache-Control'], 'no-store');
      expect(request.followRedirects, isFalse);
      expect(request.queryParameters, {
        'from': _day,
        'to': _day,
        'limit': 1,
        'after': mark(3)['cursor'],
      });

      pointRows = [mark(1)]; // Same date, different academic year.
      expect(await directory.ownAttendancePoint(school, selection), isNull);
      pointRows = [];
      expect(await directory.ownAttendancePoint(school, selection), isNull);
      pointRows = [mark(2), mark(1)];
      await expectLater(
        directory.ownAttendancePoint(school, selection),
        failure(DirectoryFailureKind.invalidResponse),
      );
      pointRows = [mark(2, day: _from)];
      await expectLater(
        directory.ownAttendancePoint(school, selection),
        failure(DirectoryFailureKind.invalidResponse),
      );
      final before = adapter.requests.length;
      await expectLater(
        directory.ownAttendancePoint(
          SchoolMembership.fromJson(otherMember),
          selection,
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      session.suspendProtectedReads();
      await expectLater(
        directory.ownAttendancePoint(school, selection),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, hasLength(before));
    },
  );

  test(
    'a max year uses the unbounded first day row but requires the exact key',
    () async {
      final max = {
        ...mark(1),
        'cursor': '$_day~ffffffff-ffff-ffff-ffff-ffffffffffff',
      };
      final adapter = DirectoryAdapter(
        (r) => r.path == _mine ? (200, [max]) : standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final page = await directory.familyAttendance(school, range);
      expect(
        await directory.ownAttendancePoint(
          school,
          page.records.single.ownPoint!,
        ),
        isNotNull,
      );
      expect(adapter.requests.last.queryParameters, {
        'from': _day,
        'to': _day,
        'limit': 1,
      });
    },
  );

  test('own and linked point responses require exact no-store before reading a mark', () async {
    final adapter = DirectoryAdapter(standard);
    dio.httpClientAdapter = adapter;
    await signIn();
    final own = await directory.familyAttendance(school, range);
    final child = (await directory.attendanceChildren(school)).children.first;
    final linked = await directory.familyAttendance(school, range, child: child);
    final ownPoint = own.records.single.ownPoint!;
    final linkedPoint = linked.records.single.linkedPoint!;
    var readChunks = 0;
    String? cacheControl;
    dio.interceptors.add(
      InterceptorsWrapper(onResponse: (response, handler) {
        final request = response.requestOptions;
        if ((request.path == _mine || request.path == _linked) &&
            request.queryParameters['limit'] == 1) {
          if (cacheControl case final policy?) {
            response.headers.set('Cache-Control', policy);
          } else {
            response.headers.removeAll('cache-control');
          }
          final body = response.data as ResponseBody;
          response.data = ResponseBody(
            body.stream.map((chunk) {
              readChunks++;
              return chunk;
            }),
            body.statusCode,
            headers: body.headers,
          );
        }
        handler.next(response);
      }),
    );

    for (final policy in [
      null,
      'public, no-store',
      'private, no-store',
      'max-age=1',
    ]) {
      cacheControl = policy;
      final beforeOwn = adapter.requests.length;
      await expectLater(
        directory.ownAttendancePoint(school, ownPoint),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(adapter.requests.skip(beforeOwn).map((r) => r.path), [
        _student,
        _mine,
      ]);
      expect(adapter.requests.last.cancelToken?.isCancelled, isTrue);
      final beforeLinked = adapter.requests.length;
      await expectLater(
        directory.linkedAttendancePoint(school, child, linkedPoint),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(adapter.requests.skip(beforeLinked).map((r) => r.path), [
        childrenPath,
        _linked,
      ]);
      expect(adapter.requests.last.cancelToken?.isCancelled, isTrue);
      expect(readChunks, 0);
    }

    cacheControl = 'no-store';
    expect(
      (await directory.ownAttendancePoint(school, ownPoint))?.status,
      AttendanceStatus.late,
    );
    final beforeLinked = adapter.requests.length;
    final confirmed = await directory.linkedAttendancePoint(
      school,
      child,
      linkedPoint,
    );
    expect(confirmed.mark?.status, AttendanceStatus.excused);
    expect(confirmed.verifiedChildName, 'Linked child 1');
    expect(adapter.requests.skip(beforeLinked).map((r) => r.path), [
      childrenPath,
      _linked,
      childrenPath,
    ]);
    expect(readChunks, greaterThan(0));
    expect(
      adapter.requests.every((r) => r.method == 'GET' && r.data == null),
      isTrue,
    );
  });

  test('point denies missing own linkage and partial envelopes', () async {
    var proofStatus = 200;
    var pointStatus = 200;
    String? partialHeader;
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        _student => (
          proofStatus,
          proofStatus == 200 ? {'displayName': 'Synthetic student'} : null,
        ),
        _mine when r.queryParameters['limit'] == 1 => (pointStatus, [mark(1)]),
        _ => standard(r),
      },
    );
    dio.httpClientAdapter = adapter;
    await signIn();
    final page = await directory.familyAttendance(school, range);
    final point = page.records.single.ownPoint!;
    dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
          final name = partialHeader;
          if (name != null && response.requestOptions.path == _mine) {
            response.headers.set(
              name,
              name == Headers.contentTypeHeader ? 'text/plain' : 'items 0-0/2',
            );
          }
          handler.next(response);
        },
      ),
    );

    for (final (status, header) in <(int, String?)>[
      (202, null),
      (206, null),
      (200, 'Content-Range'),
      (200, Headers.contentTypeHeader),
    ]) {
      pointStatus = status;
      partialHeader = header;
      adapter.requests.clear();
      await expectLater(
        directory.ownAttendancePoint(school, point),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(adapter.requests.map((r) => r.path), [_student, _mine]);
    }
    pointStatus = 401;
    partialHeader = null;
    adapter.requests.clear();
    await expectLater(
      directory.ownAttendancePoint(school, point),
      failure(DirectoryFailureKind.signInRequired),
    );
    expect(adapter.requests.map((r) => r.path), [_student, _mine]);

    proofStatus = 403;
    adapter.requests.clear();
    await expectLater(
      directory.ownAttendancePoint(school, point),
      failure(DirectoryFailureKind.forbidden),
    );
    expect(adapter.requests.map((r) => r.path), [_student]);
  });

  test(
    'child from exact second linked page is freshly reverified before every read',
    () async {
      var revoked = false;
      final secondChild = child(51);
      final selectedPath = '$_mine/children/${secondChild['studentId']}';
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          childrenPath when r.queryParameters['after'] == null => (
            200,
            fullPage(),
          ),
          childrenPath => (200, revoked ? [child(52)] : [secondChild]),
          _ when r.path == selectedPath => (
            200,
            List.generate(50, (i) => mark(50 - i)),
          ),
          _ => standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final chooserOne = await directory.attendanceChildren(school);
      final second = await directory.attendanceChildren(
        school,
        after: chooserOne.next!,
      );
      final selection = second.children.single;
      final page = await directory.familyAttendance(
        school,
        range,
        child: selection,
      );
      expect(page.verifiedChildName, 'Linked child 51');
      revoked = true;
      await expectLater(
        directory.familyAttendance(
          school,
          range,
          child: selection,
          after: page.next!,
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests.map((r) => r.path), [
        childrenPath,
        childrenPath,
        childrenPath,
        selectedPath,
        childrenPath,
        childrenPath,
      ]);
      expect(
        adapter.requests
            .skip(2)
            .where((r) => r.path == childrenPath)
            .map((r) => r.queryParameters['after']),
        List.filled(3, child(50)['studentId']),
      );
    },
  );

  test(
    'foreign child, school, range, directory or privacy epoch cannot reuse a cursor',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _linked
            ? (200, List.generate(50, (i) => mark(50 - i)))
            : standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final children = (await directory.attendanceChildren(school)).children;
      final first = await directory.familyAttendance(
        school,
        range,
        child: children.first,
      );
      final deny = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.familyAttendance(school, range, after: first.next),
        deny,
      );
      await expectLater(
        directory.familyAttendance(
          school,
          range,
          child: children.last,
          after: first.next,
        ),
        deny,
      );
      await expectLater(
        directory.familyAttendance(
          school,
          SchoolCalendarRange.tryParse(_day, _to)!,
          child: children.first,
          after: first.next,
        ),
        deny,
      );
      await expectLater(
        directory.familyAttendance(
          SchoolMembership.fromJson(otherMember),
          range,
          child: children.first,
        ),
        deny,
      );
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).familyAttendance(school, range, child: children.first),
        deny,
      );
      session.suspendProtectedReads();
      await expectLater(
        directory.familyAttendance(school, range, child: children.first),
        deny,
      );
      expect(adapter.requests.map((r) => r.path), [
        childrenPath,
        childrenPath,
        _linked,
        childrenPath,
      ]);
    },
  );

  test(
    'ineligible own account sends no attendance request or guardian fallback',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _student ? (404, null) : standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      await expectLater(
        directory.familyAttendance(school, range),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests.map((r) => r.path), [_student]);
    },
  );

  test(
    'noncanonical, duplicate, out of range, unsorted and unknown marks fail closed',
    () async {
      await signIn();
      for (final rows in [
        [mark(1), mark(1)],
        [mark(1), mark(2)],
        [mark(1, day: '2028-03-03')],
        [
          {...mark(1), 'status': 'UNMARKED'},
        ],
        [
          {...mark(1), 'date': _to},
        ],
        [
          {...mark(1), 'cursor': (mark(1)['cursor']! as String).toUpperCase()},
        ],
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _mine ? (200, rows) : standard(r),
        );
        await expectLater(
          directory.familyAttendance(school, range),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
    },
  );

  test(
    'one exact year can repeat across dates but cannot have contradictory labels',
    () async {
      var rows = <Map<String, Object?>>[mark(2), mark(1), mark(1, day: _from)];
      final adapter = DirectoryAdapter(
        (r) => r.path == _linked ? (200, rows) : standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final linked = (await directory.attendanceChildren(
        school,
      )).children.first;
      final page = await directory.familyAttendance(
        school,
        range,
        child: linked,
      );
      expect(page.records.map((r) => r.date.day), [29, 29, 28]);
      expect(
        page.records.every((r) => r.yearLabel == 'Synthetic year'),
        isTrue,
      );

      rows = [
        mark(2),
        mark(1),
        {
          ...mark(1, day: _from),
          'yearLabel': 'A different academic year label',
        },
      ];
      await expectLater(
        directory.familyAttendance(school, range, child: linked),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(adapter.requests.map((r) => (r.method, r.path)), [
        ('GET', childrenPath),
        ('GET', childrenPath),
        ('GET', _linked),
        ('GET', childrenPath),
        ('GET', childrenPath),
        ('GET', _linked),
      ]);
    },
  );

  test(
    'own and linked ranges reject partial rows or empty transport responses',
    () async {
      var status = 200;
      var includeRangeHeader = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == _mine || r.path == _linked
            ? (status, includeRangeHeader ? [mark(1)] : <Object?>[])
            : standard(r),
      );
      dio.httpClientAdapter = adapter;
      dio.interceptors.add(
        InterceptorsWrapper(
          onResponse: (response, handler) {
            final path = response.requestOptions.path;
            if (includeRangeHeader && (path == _mine || path == _linked)) {
              response.headers.set('Content-Range', 'items 0-0/2');
            }
            handler.next(response);
          },
        ),
      );
      await signIn();
      final linked = (await directory.attendanceChildren(
        school,
      )).children.first;

      for (final (code, hasRange) in [(206, false), (200, true)]) {
        status = code;
        includeRangeHeader = hasRange;
        adapter.requests.clear();
        for (final selected in [null, linked]) {
          await expectLater(
            directory.familyAttendance(school, range, child: selected),
            failure(DirectoryFailureKind.invalidResponse),
          );
        }
        expect(adapter.requests.map((r) => r.path), [
          _student,
          _mine,
          childrenPath,
          _linked,
        ]);
      }

      includeRangeHeader = false;
      final first = await directory.familyAttendance(school, range);
      final second = await directory.familyAttendance(
        school,
        range,
        child: linked,
      );
      expect(first.records, isEmpty);
      expect(first.verifiedChildName, isNull);
      expect(second.records, isEmpty);
      expect(second.verifiedChildName, 'Linked child 1');
    },
  );

  testWidgets(
    'mixed guardian range hides an older selection when the exact link ends',
    (tester) async {
      Completer<(int, Object?)>? waiting;
      var unlink = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          childrenPath when unlink => (200, [child(2)]),
          _ when r.path == _linked && waiting != null => waiting.future,
          _ => standard(r),
        },
      );
      await mount(tester, adapter, 'Linked attendance');
      await tapInList(tester, 'Linked child 1');
      await enterDates(tester, _to);
      await tapInList(tester, 'Show attendance records');
      expect(find.text('Oak Grove · Linked child 1'), findsOneWidget);
      expect(find.textContaining('Excused: 1'), findsOneWidget);

      final start = adapter.requests.length;
      final pending = Completer<(int, Object?)>();
      waiting = pending;
      await tapInList(tester, 'Refresh attendance', settle: false);
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(adapter.requests.skip(start).map((r) => r.path), [
        childrenPath,
        _linked,
      ]);
      expect(find.text('Oak Grove · Linked child 1'), findsNothing);
      expect(find.textContaining('Excused: 1'), findsNothing);
      unlink = true;
      pending.complete((200, <Object?>[]));
      await tester.pumpAndSettle();

      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Oak Grove · Linked child 1'), findsNothing);
      expect(find.text('Linked child 2'), findsNothing);
      expect(find.textContaining('No attendance records'), findsNothing);
      expect(find.textContaining('Marks on this page only:'), findsNothing);
      final reads = adapter.requests.skip(start).toList();
      expect(reads.map((r) => r.path), [childrenPath, _linked, childrenPath]);
      expect(reads.first.queryParameters, reads.last.queryParameters);
      expect(reads[1].queryParameters, {'from': _from, 'to': _to, 'limit': 50});
      expect(reads.every((r) => r.method == 'GET'), isTrue);
      expect(
        reads.every(
          (r) => r.headers['Authorization'] == 'Bearer access-initial',
        ),
        isTrue,
      );
    },
  );

  testWidgets(
    'guardian explicitly selects a child and dates; only recorded facts are shown',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _linked
            ? (
                200,
                [
                  {
                    ...mark(2),
                    'studentName': 'Never render',
                    'note': 'Private note',
                  },
                ],
              )
            : standard(r),
      );
      await mount(tester, adapter, 'Linked attendance');
      expect(find.text('Choose a linked child'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path.startsWith(_mine)), isEmpty);
      await tester.tap(find.text('Linked child 1'));
      await tester.pumpAndSettle();
      expect(find.text('Linked child 1'), findsNothing);
      expect(find.byType(TextField), findsNWidgets(2));
      expect(find.text('One day'), findsNothing);
      expect(adapter.requests.where((r) => r.path.startsWith(_mine)), isEmpty);
      await enterDates(tester, '2029-03-03');
      await tapInList(tester, 'Show attendance records');
      expect(
        find.textContaining('no more than 366 days apart'),
        findsOneWidget,
      );
      expect(adapter.requests.where((r) => r.path.startsWith(_mine)), isEmpty);
      await enterDates(tester, _to);
      await tapInList(tester, 'Show attendance records');
      expect(
        find.text(
          'Marks on this page only: Present: 0 · Absent: 0 · Late: 0 · Excused: 1',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Unrecorded dates are not counted as absences.'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('Status: Excused').hitTestable(),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('February 29, 2028'), findsWidgets);
      expect(find.text('Status: Excused'), findsOneWidget);
      expect(find.text('Check this recorded mark'), findsNothing);
      expect(find.text('Synthetic class · Section A'), findsOneWidget);
      expect(find.text('Academic year: Synthetic year'), findsOneWidget);
      expect(find.text('Oak Grove · Linked child 1'), findsOneWidget);
      expect(find.text('Never render'), findsNothing);
      expect(find.text('Private note'), findsNothing);
      expect(find.text(mark(2)['cursor']! as String), findsNothing);
      expect(
        adapter.requests
            .where((r) => r.path.startsWith(_mine))
            .map((r) => r.path),
        [_linked],
      );
      await tester.scrollUntilVisible(
        find.text('Change date range').hitTestable(),
        -120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Change date range').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Status: Excused'), findsNothing);
      expect(find.text('Oak Grove · Linked child 1'), findsNothing);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a linked child'), findsOneWidget);
    },
  );

  testWidgets(
    'a rejected linked attendance selection can be corrected without auto-reading',
    (tester) async {
      var denyOldSelection = false;
      final adapter = DirectoryAdapter((r) {
        final rejected =
            denyOldSelection &&
            r.path == _linked &&
            r.queryParameters['to'] == _to;
        return rejected ? (400, null) : standard(r);
      });
      await mount(tester, adapter, 'Linked attendance');
      await tapInList(tester, 'Linked child 1');
      await enterDates(tester, _to);
      await tapInList(tester, 'Show attendance records');
      expect(find.textContaining('Excused: 1'), findsOneWidget);

      denyOldSelection = true;
      await tapInList(tester, 'Refresh attendance');
      expect(find.text('Attendance dates need review'), findsOneWidget);
      expect(find.textContaining('Excused: 1'), findsNothing);
      expect(find.textContaining('No attendance records'), findsNothing);

      final before = adapter.requests.length;
      await tapInList(tester, 'Change date range');
      final fields = find.byType(TextField);
      expect(tester.widget<TextField>(fields.at(0)).controller!.text, _from);
      expect(tester.widget<TextField>(fields.at(1)).controller!.text, _to);
      await enterDates(tester, _day);
      expect(adapter.requests, hasLength(before));

      await tapInList(tester, 'Show attendance records');
      expect(find.text('Oak Grove · Linked child 1'), findsOneWidget);
      expect(find.textContaining('Excused: 1'), findsOneWidget);
      expect(adapter.requests.skip(before).map((r) => (r.method, r.path)), [
        ('GET', childrenPath),
        ('GET', _linked),
        ('GET', childrenPath),
      ]);
      expect(adapter.requests[before + 1].queryParameters, {
        'from': _from,
        'to': _day,
        'limit': 50,
      });
    },
  );

  testWidgets(
    'own one-day mode reads one civil day and preserves distinct year marks',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 850));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(
        (r) => r.path == _mine && r.queryParameters['from'] == _day
            ? (
                200,
                [
                  {...mark(2), 'yearLabel': 'Second synthetic year'},
                  {...mark(1), 'yearLabel': 'First synthetic year'},
                ],
              )
            : standard(r),
      );
      await mount(tester, adapter, 'My attendance');
      expect(find.byType(TextField), findsNWidgets(2));
      await tapInList(tester, 'One day');
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Attendance date'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _mine), isEmpty);

      await tester.enterText(find.byType(TextField), '2027-02-29');
      await tapInList(tester, 'Show attendance records');
      expect(
        find.text('Enter a real date in YYYY-MM-DD format.'),
        findsOneWidget,
      );
      expect(adapter.requests.where((r) => r.path == _mine), isEmpty);

      await tester.enterText(find.byType(TextField), _day);
      final fromOneDay = adapter.requests.length;
      await tapInList(tester, 'Show attendance records');
      expect(find.text('Academic year: First synthetic year'), findsOneWidget);
      expect(find.text('Academic year: Second synthetic year'), findsOneWidget);
      expect(
        find.text('Unrecorded dates are not counted as absences.'),
        findsOneWidget,
      );
      expect(adapter.requests.skip(fromOneDay).map((r) => r.path), [
        _student,
        _mine,
      ]);
      expect(adapter.requests.last.queryParameters, {
        'from': _day,
        'to': _day,
        'limit': 50,
      });

      await tapInList(tester, 'Change attendance date');
      expect(find.byType(TextField), findsOneWidget);
      await tapInList(tester, 'Date range');
      expect(find.byType(TextField), findsNWidgets(2));
      expect(adapter.requests.where((r) => r.path == _mine), hasLength(1));
      await enterDates(tester, _to);
      await tapInList(tester, 'Show attendance records');
      expect(find.text('Change date range'), findsOneWidget);
      expect(adapter.requests.last.queryParameters, {
        'from': _from,
        'to': _to,
        'limit': 50,
      });
      expect(adapter.requests.where((r) => r.path == _mine), hasLength(2));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'own mark check hides the list until an exact current row is verified',
    (tester) async {
      var matching = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == _mine && r.queryParameters['limit'] == 1
            ? (
                200,
                matching
                    ? [
                        {...mark(1), 'status': 'PRESENT'},
                      ]
                    : [mark(2)],
              )
            : standard(r),
      );
      await mount(tester, adapter, 'My attendance');
      await enterDates(tester, _to);
      await tapInList(tester, 'Show attendance records');
      expect(find.textContaining('Late: 1'), findsOneWidget);
      expect(
        adapter.requests.where((r) => r.queryParameters['limit'] == 1),
        isEmpty,
      );

      await tapInList(tester, 'Check this recorded mark');
      expect(
        find.textContaining('does not mean you were absent'),
        findsOneWidget,
      );
      expect(find.text('Status: Late'), findsNothing);
      expect(find.text('Status: Excused'), findsNothing);
      expect(find.text('Your current recorded mark'), findsNothing);

      matching = true;
      await tapInList(tester, 'Check this mark again');
      expect(find.text('Your current recorded mark'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Status: Present').hitTestable(),
        80,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Status: Present'), findsOneWidget);
      expect(
        adapter.requests.where((r) => r.queryParameters['limit'] == 1),
        hasLength(2),
      );

      await tapInList(tester, 'Back to attendance records');
      expect(find.textContaining('Late: 1'), findsOneWidget);
      expect(find.text('Your current recorded mark'), findsNothing);
      expect(
        adapter.requests
            .where((r) => r.path == _mine)
            .map((r) => r.queryParameters['limit']),
        [50, 1, 1, 50],
      );
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'guardian checks one recorded child and academic year without another range',
    (tester) async {
      var matching = false;
      var renamed = false;
      var revokeAfterMark = false;
      var revoked = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _linked && r.queryParameters['limit'] == 1) {
          if (!matching) return (200, [mark(1)]);
          renamed = true;
          revoked = revokeAfterMark;
          return (
            200,
            [
              {...mark(2), 'status': 'PRESENT'},
            ],
          );
        }
        if (r.path == childrenPath && revoked) return (200, [child(2)]);
        if (r.path == childrenPath && renamed) {
          return (
            200,
            [
              {...child(1), 'displayName': 'Renamed synthetic child'},
              child(2),
            ],
          );
        }
        return standard(r);
      });
      await mount(tester, adapter, 'Linked attendance');
      await tapInList(tester, 'Linked child 1');
      await enterDates(tester, _to);
      await tapInList(tester, 'Show attendance records');
      expect(
        adapter.requests.where((r) => r.queryParameters['limit'] == 1),
        isEmpty,
      );

      final start = adapter.requests.length;
      await tapInList(tester, 'Check this child’s recorded mark');
      expect(
        find.textContaining('does not mean the child was absent'),
        findsOneWidget,
      );
      expect(find.textContaining('Linked child:'), findsNothing);
      expect(find.text('Status: Excused'), findsNothing);
      expect(find.text('Status: Late'), findsNothing);
      expect(adapter.requests.skip(start).map((r) => r.path), [
        childrenPath,
        _linked,
        childrenPath,
      ]);
      final exact = adapter.requests[start + 1];
      expect(exact.headers['Authorization'], 'Bearer access-initial');
      expect(exact.queryParameters, {
        'from': _day,
        'to': _day,
        'limit': 1,
        'after': mark(3)['cursor'],
      });

      matching = true;
      await tapInList(tester, 'Check this mark again');
      expect(find.text('Linked child’s current recorded mark'), findsOneWidget);
      expect(
        find.text('Linked child: Renamed synthetic child'),
        findsOneWidget,
      );
      expect(find.text('Linked child: Linked child 1'), findsNothing);
      expect(find.text('Linked child: Linked child 2'), findsNothing);
      expect(find.text('Status: Present'), findsOneWidget);
      expect(find.text('Status: Excused'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _mine), isEmpty);

      await tapInList(tester, 'Back to attendance records');
      expect(find.textContaining('Excused: 1'), findsOneWidget);
      expect(
        adapter.requests
            .where((r) => r.path == _linked)
            .map((r) => r.queryParameters['limit']),
        [50, 1, 1, 50],
      );
      await tapInList(tester, 'Check this child’s recorded mark');
      expect(
        find.text('Linked child: Renamed synthetic child'),
        findsOneWidget,
      );
      final beforeRevocation = adapter.requests.length;
      revokeAfterMark = true;
      await tapInList(tester, 'Check this mark again');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.textContaining('Linked child:'), findsNothing);
      expect(find.text('Status: Present'), findsNothing);
      expect(adapter.requests.skip(beforeRevocation).map((r) => r.path), [
        childrenPath,
        _linked,
        childrenPath,
      ]);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  test(
    'same-day sibling marks retain their own verified child label',
    () async {
      final secondPath = '$_mine/children/${child(2)['studentId']}';
      final adapter = DirectoryAdapter(
        (r) => r.path == secondPath ? (200, [mark(2)]) : standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final children = (await directory.attendanceChildren(school)).children;
      for (final (selected, path, expectedName) in [
        (children.first, _linked, 'Linked child 1'),
        (children.last, secondPath, 'Linked child 2'),
      ]) {
        final page = await directory.familyAttendance(
          school,
          range,
          child: selected,
        );
        final point = page.records.single.linkedPoint!;
        final start = adapter.requests.length;
        final result = await directory.linkedAttendancePoint(
          school,
          selected,
          point,
        );
        expect(result.verifiedChildName, expectedName);
        expect(result.mark?.classLabel, 'Synthetic class');
        expect(result.mark?.yearLabel, 'Synthetic year');
        expect(adapter.requests.skip(start).map((r) => r.path), [
          childrenPath,
          path,
          childrenPath,
        ]);
      }
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  test('partial final link proof cannot confirm a mark or name', () async {
    var afterMark = false;
    final adapter = DirectoryAdapter((r) {
      if (r.path == _linked && r.queryParameters['limit'] == 1) {
        afterMark = true;
      }
      if (r.path == childrenPath && afterMark) return (206, [child(1)]);
      return standard(r);
    });
    dio.httpClientAdapter = adapter;
    await signIn();
    final selected = (await directory.attendanceChildren(
      school,
    )).children.first;
    final page = await directory.familyAttendance(
      school,
      range,
      child: selected,
    );
    await expectLater(
      directory.linkedAttendancePoint(
        school,
        selected,
        page.records.single.linkedPoint!,
      ),
      failure(DirectoryFailureKind.invalidResponse),
    );
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

  test(
    'linked point cannot cross child and a lost exact link hides a late mark',
    () async {
      var removeLink = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _linked && r.queryParameters['limit'] == 1) {
          removeLink = true;
          return (200, [mark(2)]);
        }
        if (r.path == childrenPath && removeLink) return (200, [child(2)]);
        return standard(r);
      });
      dio.httpClientAdapter = adapter;
      await signIn();
      final children = (await directory.attendanceChildren(school)).children;
      final source = await directory.familyAttendance(
        school,
        range,
        child: children.first,
      );
      expect(source.records.single.ownPoint, isNull);
      final point = source.records.single.linkedPoint!;
      final boundary = adapter.requests.length;
      await expectLater(
        directory.linkedAttendancePoint(school, children.last, point),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, hasLength(boundary));
      await expectLater(
        directory.linkedAttendancePoint(school, children.first, point),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests.skip(boundary).map((r) => r.path), [
        childrenPath,
        _linked,
        childrenPath,
      ]);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'refresh discards private results on denial, not as no attendance',
    (tester) async {
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == _mine && revoked ? (403, null) : standard(r),
      );
      await mount(tester, adapter, 'My attendance');
      await enterDates(tester, _to);
      await tapInList(tester, 'Show attendance records');
      expect(
        find.text(
          'Marks on this page only: Present: 0 · Absent: 0 · Late: 1 · Excused: 0',
        ),
        findsOneWidget,
      );
      revoked = true;
      await tapInList(tester, 'Refresh attendance');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Status: Late'), findsNothing);
      expect(find.textContaining('Marks on this page only:'), findsNothing);
      expect(find.textContaining('No attendance records'), findsNothing);
      expect(find.text('Change date range'), findsNothing);
    },
  );

  testWidgets(
    'background cancels pending attendance, clears dates and prevents stale display',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _mine ? pending.future : standard(r),
      );
      await mount(tester, adapter, 'My attendance');
      await enterDates(tester, _to);
      await tapInList(tester, 'Show attendance records', settle: false);
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final old = adapter.requests.last;
      expect(old.path, _mine);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, [mark(1)]));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Status: Late'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(adapter.requests.where((r) => r.path == _mine), hasLength(1));
    },
  );
}
