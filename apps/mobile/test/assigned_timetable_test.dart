import 'dart:async';
import 'dart:ui' show AppLifecycleState, Size;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ListView, Scrollable, TextField;

import 'assigned_classes_test.dart'
    show firstAssignment, myClassesPath, secondAssignment, staffMember;
import 'class_roster_test.dart' show firstClassId;
import 'academic_browse_test.dart' show firstId;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const schoolClasses =
    '/api/v1/schools/$schoolId/academic-years/$firstId/classes/$firstClassId';
const termsPath = '$schoolClasses/timetable-terms';
const firstTermId = '738620a4-e0d8-4ce0-bc86-d50771235873';
const nextTermId = 'a9e6e0e3-87a9-4e72-b0f4-a1e5a13e2444';
const firstTable = '$schoolClasses/terms/$firstTermId/timetable';
const nextTable = '$schoolClasses/terms/$nextTermId/timetable';
const _ownRegular = '$schoolClasses/terms/$firstTermId/my-regular-timetable';
const _ownRegularRow = {
  'id': '29c75a92-959c-4f9b-ac30-4a4c17aacd59',
  'subjectCode': 'MATH1',
  'subjectLabel': 'Synthetic own scheduled period',
  'weekday': 1,
  'startsAt': '09:00',
  'endsAt': '09:45',
};
const _ownRegularEnvelope = {
  'schoolId': schoolId,
  'yearId': firstId,
  'classId': firstClassId,
  'termId': firstTermId,
  'termStartsOn': '2028-02-28',
  'termEndsOn': '2028-02-28',
  'periods': [_ownRegularRow],
};
const earlyTerm = {
  'id': firstTermId,
  'label': 'Early term',
  'startsOn': '2028-02-28',
  'endsOn': '2028-02-28',
};
const laterTerm = {
  'id': nextTermId,
  'label': 'Later term',
  'startsOn': '2028-02-29',
  'endsOn': '2028-02-29',
};
const mathematics = {
  'id': '29c75a92-959c-4f9b-ac30-4a4c17aacd59',
  'subjectId': '54caec5b-72c1-4249-b03a-890a4c9ba566',
  'subjectCode': 'MATH1',
  'subjectLabel': 'Mathematics',
  'weekday': 1,
  'startsAt': '09:00',
  'endsAt': '09:45',
  'room': 'R-12',
};
final literature = {
  ...mathematics,
  'id': '335d2c0e-65e7-4388-bfcd-1764479bcba5',
  'subjectId': '25fca501-e230-415b-9ada-9ac4be00e522',
  'subjectCode': 'LIT',
  'subjectLabel': 'Literature',
  'weekday': 7,
  'room': null,
};

const _coverDay = '2028-02-28';
const _coverDraft = 'f9f30e5d-3136-4b9b-ae5b-7c98b680813e';
const _coverCandidate = '26ba7afe-4cdc-488e-a0f2-f07270ec8dc9';
const _coverTeacher = 'Fictional reviewed cover teacher';
final _coverPath = '$firstTable/${mathematics['id']}/substitutions/$_coverDay';
final _coverMember = {
  ...staffMember,
  'permissions': [
    'timetable_substitutions.read',
    'timetable_substitutions.publish',
  ],
};

class _CoverManagerFixture {
  bool publish = true,
      assigned = true,
      canAssign = true,
      recorded = false,
      partial = false;
  bool badReceipt = false, malformedPage = false;
  bool cancelled = false, canCancel = true, conflictCancellation = false;
  bool refuseCancellationReceipt = false, revokeAfterCancellation = false;
  bool dropCancellation = false;
  Completer<(int, Object?)>? delayedRow;
  Completer<void>? holdCancellation;
  late final adapter = DirectoryAdapter(reply);
  Map<String, Object> get row => {
    'id': _coverDraft,
    'candidateId': _coverCandidate,
    'candidateLabel': _coverTeacher,
    'coverOn': _coverDay,
    'timezone': 'Asia/Kathmandu',
    'state': cancelled
        ? 'CANCELLED'
        : recorded
        ? 'ASSIGNED'
        : 'DRAFT',
    'revision': cancelled
        ? 2
        : recorded
        ? 1
        : 0,
  };
  FutureOr<(int, Object?)> reply(RequestOptions r) => switch ((
    r.method,
    r.path,
  )) {
    ('GET', '/api/v1/me/schools') => (
      200,
      [
        publish && !(cancelled && revokeAfterCancellation)
            ? _coverMember
            : {
                ...staffMember,
                'permissions': ['timetable_substitutions.read'],
              },
      ],
    ),
    ('GET', myClassesPath) => (200, [if (assigned) firstAssignment]),
    ('GET', termsPath) => (200, [earlyTerm]),
    ('GET', firstTable) => (200, [mathematics]),
    ('GET', final key) when key == '$_coverPath/context' => (
      200,
      {
        'coverOn': _coverDay,
        'startsAt': '09:00',
        'endsAt': '09:45',
        'timezone': 'Asia/Kathmandu',
        'classLabel': 'My assigned Grade One',
        'subjectLabel': 'Mathematics',
        'canDraftHere': false,
      },
    ),
    ('GET', final key) when key == _coverPath => (
      partial ? 206 : 200,
      [
        row,
        if (malformedPage)
          {...row, 'id': 'ffff0e5d-3136-4b9b-ae5b-7c98b680813e'},
      ],
    ),
    ('GET', final key)
        when key == '$_coverPath/$_coverDraft' && delayedRow != null =>
      delayedRow!.future,
    ('GET', final key) when key == '$_coverPath/$_coverDraft' => (200, row),
    ('GET', final key) when key == '$_coverPath/$_coverDraft/actions' => (
      200,
      {
        'canAssign': canAssign && !recorded,
        'canCancel': recorded && !cancelled && canCancel,
      },
    ),
    ('PUT', final key) when key == '$_coverPath/$_coverDraft/state' => save(r),
    _ => (404, null),
  };

  FutureOr<(int, Object?)> save(RequestOptions r) {
    if ((r.data as Map<String, Object?>)['state'] == 'CANCELLED') {
      expect(r.data, {'state': 'CANCELLED', 'expectedRevision': 1});
      expect(recorded && !cancelled, isTrue);
      if (conflictCancellation) return (409, null);
      if (dropCancellation) return (503, null);
      cancelled = true;
      final reply = (
        200,
        {
          'id': refuseCancellationReceipt ? _coverCandidate : _coverDraft,
          'state': 'CANCELLED',
          'revision': 2,
        },
      );
      final hold = holdCancellation;
      if (hold != null) return hold.future.then((_) => reply);
      return reply;
    }
    expect(r.data, {'state': 'ASSIGNED', 'expectedRevision': 0});
    expect(recorded, isFalse);
    recorded = true;
    return (
      200,
      {
        'id': badReceipt ? _coverCandidate : _coverDraft,
        'state': 'ASSIGNED',
        'revision': 1,
      },
    );
  }
}

void _coverPrivateFixture(Dio dio) {
  dio.interceptors.add(
    InterceptorsWrapper(
      onResponse: (response, handler) {
        response.headers.set('Cache-Control', 'no-store');
        handler.next(response);
      },
    ),
  );
}

void main() {
  late Dio dio;
  late WorkspaceSession session;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(staffMember);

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

  Future<void> openTimetable(
    WidgetTester tester,
    DirectoryAdapter adapter,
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
    for (final label in [
      'Oak Grove',
      'My classes',
      'My assigned Grade One',
      'Weekly timetable',
    ]) {
      final button = find.text(label).hitTestable();
      await tester.scrollUntilVisible(button, 140);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
  }

  Future<void> pumpUntilWeeklyRead(
    WidgetTester tester,
    DirectoryAdapter adapter,
    int offset,
  ) async {
    for (var i = 0; i < 10; i++) {
      if (adapter.requests.skip(offset).any((r) => r.path == firstTable)) {
        return;
      }
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(
      adapter.requests.skip(offset).any((r) => r.path == firstTable),
      isTrue,
    );
  }

  test(
    'active assigned staff uses exact GET routes and school-local fields with no broad permissions',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          myClassesPath => (200, [firstAssignment]),
          termsPath => (200, [earlyTerm, laterTerm]),
          firstTable => (200, [mathematics, literature]),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      expect(school.permissions, isEmpty);
      final course = (await directory.myClasses(school)).single;
      final terms = await directory.assignedTimetableTerms(school, course);
      expect(terms.first.label, 'Early term');
      expect(terms.last.startsOn, DateTime.utc(2028, 2, 29));
      final periods = await directory.assignedWeeklyTimetable(
        school,
        course,
        terms.first,
      );
      expect(periods.map((p) => p.weekday), [1, 7]);
      expect(periods.first.startsAt, '09:00');
      expect(periods.first.endsAt, '09:45');
      expect(periods.first.room, 'R-12');
      expect(periods.last.room, isNull);
      expect(adapter.requests.map((r) => r.path), [
        myClassesPath,
        termsPath,
        firstTable,
      ]);
      for (final request in adapter.requests) {
        expect(request.method, 'GET');
        expect(request.data, isNull);
        expect(request.queryParameters, isEmpty);
        expect(request.headers['Authorization'], 'Bearer access-initial');
        expect(request.headers['Cache-Control'], 'no-store');
        expect(request.followRedirects, isFalse);
      }
    },
  );

  testWidgets(
    'my regular periods open only the selected term and never request the class timetable',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          '/api/v1/me/schools' => (200, [staffMember]),
          myClassesPath => (200, [firstAssignment]),
          termsPath => (200, [earlyTerm, laterTerm]),
          _ownRegular => (200, _ownRegularEnvelope),
          _ => (404, null),
        },
      );
      _coverPrivateFixture(dio);
      await openTimetable(tester, adapter);
      final before = adapter.requests.length;
      expect(adapter.requests.where((r) => r.path == _ownRegular), isEmpty);
      final own = find.text('My regular periods: Early term').hitTestable();
      await tester.scrollUntilVisible(own, 140);
      await tester.tap(own);
      await tester.pumpAndSettle();

      expect(find.text('Early term: my regular periods'), findsOneWidget);
      expect(find.text('Synthetic own scheduled period'), findsOneWidget);
      expect(find.text('Monday · MATH1 · 09:00 to 09:45'), findsOneWidget);
      expect(find.text('Choose date for weekly plan'), findsNothing);
      expect(adapter.requests.skip(before).map((r) => r.path), [
        myClassesPath,
        _ownRegular,
        myClassesPath,
      ]);
      for (final request in adapter.requests.skip(before)) {
        expect(request.method, 'GET');
        expect(request.data, isNull);
        expect(request.queryParameters, isEmpty);
      }
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Timetable terms'), findsOneWidget);
      expect(
        adapter.requests.where((r) => r.path == _ownRegular),
        hasLength(1),
      );
      expect(adapter.requests.where((r) => r.path == firstTable), isEmpty);
    },
  );

  testWidgets('own recorded date tool uses explicit date and no class-wide fallback',
      (tester) async {
    const dayPath = '$_ownRegular/day';
    final adapter = DirectoryAdapter((r) => switch (r.path) {
      '/api/v1/me/schools' => (200, [staffMember]),
      myClassesPath => (200, [firstAssignment]),
      termsPath => (200, [earlyTerm, laterTerm]),
      _ownRegular => (200, _ownRegularEnvelope),
      dayPath => (200, {
        'schoolId': schoolId,
        'yearId': firstId,
        'classId': firstClassId,
        'termId': firstTermId,
        'termStartsOn': '2028-02-28',
        'termEndsOn': '2028-02-28',
        'on': '2028-02-28',
        'regularPeriods': [_ownRegularRow],
      }),
      _ => (404, null),
    });
    _coverPrivateFixture(dio);
    await openTimetable(tester, adapter);
    // Scope scrolling to the visible route's ListView, not the editable
    // date field's nested scrollable.
    Finder pageScroll() => find.descendant(
      of: find.byType(ListView).first,
      matching: find.byType(Scrollable),
    ).first;
    Future<void> press(String label) async {
      final target = find.text(label);
      await tester.scrollUntilVisible(target, 140, scrollable: pageScroll());
      await tester.pump();
      expect(target.hitTestable(), findsOneWidget);
      await tester.tap(target.hitTestable());
      await tester.pumpAndSettle();
    }
    await press('My regular periods: Early term');
    await press('Check my recorded regular periods on a date');
    expect(adapter.requests.where((r) => r.path == dayPath), isEmpty);
    final input = find.byType(TextField);
    await tester.scrollUntilVisible(input, 130, scrollable: pageScroll());
    await tester.pump();
    await tester.enterText(input, '2028-02-28');
    await press('Check my recorded regular periods');
    final check = adapter.requests.where((r) => r.path == dayPath).single;
    expect(check.method, 'GET');
    expect(check.queryParameters, {'on': '2028-02-28'});
    expect(adapter.requests.where((r) => r.path == firstTable), isEmpty);
    final row = find.text('Synthetic own scheduled period');
    await tester.scrollUntilVisible(row, 140, scrollable: pageScroll());
    await tester.pump();
    expect(row, findsOneWidget);
    await tester.scrollUntilVisible(find.text('Return to my regular periods'), -140,
      scrollable: pageScroll());
    await tester.pump();
    await tester.tap(find.text('Return to my regular periods').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Early term: my regular periods'), findsOneWidget);
    expect(adapter.requests.where((r) => r.path == dayPath), hasLength(1));
  });

  testWidgets('own dated recurrence overlap hint distinguishes adjacent periods',
      (tester) async {
    const dayPath = '$_ownRegular/day';
    const hint = 'Some recorded periods overlap in school wall time for this '
        'selected class, term and date. This is only a recurrence '
        'overlap hint; it does not confirm or resolve schedule changes.';
    var adjacent = false;
    final adapter = DirectoryAdapter((r) => switch (r.path) {
      '/api/v1/me/schools' => (200, [staffMember]),
      myClassesPath => (200, [firstAssignment]),
      termsPath => (200, [earlyTerm, laterTerm]),
      _ownRegular => (200, _ownRegularEnvelope),
      dayPath => (200, {
        'schoolId': schoolId,
        'yearId': firstId,
        'classId': firstClassId,
        'termId': firstTermId,
        'termStartsOn': '2028-02-28',
        'termEndsOn': '2028-02-28',
        'on': '2028-02-28',
        'regularPeriods': [
          _ownRegularRow,
          {
            ..._ownRegularRow,
            'id': '335d2c0e-65e7-4388-bfcd-1764479bcba5',
            'subjectCode': 'LIT',
            'subjectLabel': 'Synthetic second recorded period',
            'startsAt': adjacent ? '09:45' : '09:30',
            'endsAt': '10:15',
          },
        ],
      }),
      _ => (404, null),
    });
    _coverPrivateFixture(dio);
    await openTimetable(tester, adapter);
    Finder pageScroll() => find.descendant(
      of: find.byType(ListView).first,
      matching: find.byType(Scrollable),
    ).first;
    Future<void> press(String label, {double step = 140}) async {
      final target = find.text(label);
      if (target.hitTestable().evaluate().isEmpty) {
        await tester.scrollUntilVisible(target, step, scrollable: pageScroll());
        await tester.pump();
      }
      expect(target.hitTestable(), findsOneWidget);
      await tester.tap(target.hitTestable());
      await tester.pumpAndSettle();
    }
    await press('My regular periods: Early term');
    await press('Check my recorded regular periods on a date');
    expect(adapter.requests.where((r) => r.path == dayPath), isEmpty);
    final input = find.byType(TextField);
    await tester.scrollUntilVisible(input, 130, scrollable: pageScroll());
    await tester.pump();
    await tester.enterText(input, '2028-02-28');
    await press('Check my recorded regular periods');
    await tester.scrollUntilVisible(find.text(hint), 140, scrollable: pageScroll());
    await tester.pump();
    expect(find.text(hint), findsOneWidget);
    final second = find.text('Synthetic second recorded period');
    await tester.scrollUntilVisible(second, 140, scrollable: pageScroll());
    await tester.pump();
    expect(second, findsOneWidget);
    adjacent = true;
    await press('Check my recorded regular periods', step: -140);
    await tester.scrollUntilVisible(
      find.text('Recorded regular periods ready for this exact selection.'),
      140, scrollable: pageScroll(),
    );
    await tester.pump();
    expect(find.text(hint), findsNothing);
    await tester.scrollUntilVisible(second, 140, scrollable: pageScroll());
    await tester.pump();
    expect(second, findsOneWidget);
    expect(find.textContaining('09:45 to 10:15'), findsOneWidget);
    expect(find.text(hint), findsNothing);
    final reads = adapter.requests.where((r) => r.path == dayPath);
    expect(reads, hasLength(2));
    expect(reads.every((r) => r.method == 'GET' &&
        r.queryParameters['on'] == '2028-02-28'), isTrue);
    expect(adapter.requests.where((r) => r.path == firstTable), isEmpty);
  });

  testWidgets('explicit teacher Today selection clears manual result and unavailable is not empty',
      (tester) async {
    const dayPath = '$_ownRegular/day', todayPath = '$dayPath/today';
    var unavailable = false;
    final adapter = DirectoryAdapter((r) => switch (r.path) {
      '/api/v1/me/schools' => (200, [staffMember]),
      myClassesPath => (200, [firstAssignment]),
      termsPath => (200, [earlyTerm, laterTerm]),
      _ownRegular => (200, _ownRegularEnvelope),
      dayPath || todayPath => r.path==todayPath&&unavailable ? (404,null) : (200, {
        'schoolId': schoolId,'yearId': firstId,'classId': firstClassId,'termId': firstTermId,
        'termStartsOn':'2028-02-28','termEndsOn':'2028-02-28','on':'2028-02-28',
        'regularPeriods': r.path==dayPath ? [_ownRegularRow] : [],
      }),
      _ => (404,null),
    });
    _coverPrivateFixture(dio);
    await openTimetable(tester,adapter);
    Finder pageScroll()=>find.descendant(of:find.byType(ListView).first,
      matching:find.byType(Scrollable)).first;
    Future<void> press(String label,{double step=140})async{
      final target=find.text(label);
      if(target.hitTestable().evaluate().isEmpty) {
        await tester.scrollUntilVisible(target,step,scrollable:pageScroll());
        await tester.pump();
      }
      expect(target.hitTestable(),findsOneWidget);
      await tester.tap(target.hitTestable());
      await tester.pumpAndSettle();
    }
    await press('My regular periods: Early term');
    await press('Check my recorded regular periods on a date');
    expect(adapter.requests.where((r)=>r.path==dayPath||r.path==todayPath),isEmpty);
    final input=find.byType(TextField);
    await tester.scrollUntilVisible(input,130,scrollable:pageScroll());
    await tester.pump();
    await tester.enterText(input,'2028-02-28');
    await press('Check my recorded regular periods');
    final row=find.text('Synthetic own scheduled period');
    await tester.scrollUntilVisible(row,140,scrollable:pageScroll());
    await tester.pump();
    expect(row,findsOneWidget);
    await press('Check my recorded regular periods today',step:-140);
    expect(tester.widget<TextField>(input).controller?.text,isEmpty);
    expect(find.text('School today at check: 2028-02-28'),findsOneWidget);
    expect(find.text('No recorded regular periods were returned for this exact class, term and date.'),findsOneWidget);
    expect(row,findsNothing);
    final oldLease=(await tester.runAsync(()=>session.access()))!;
    await tester.runAsync(()=>session.access(rejected:oldLease));
    await tester.pumpAndSettle();
    expect(find.text('School today at check: 2028-02-28'),findsNothing);
    expect(find.text('No recorded regular periods were returned for this exact class, term and date.'),findsNothing);
    expect(adapter.requests.where((r)=>r.path==todayPath),hasLength(1));
    unavailable=true;
    await press('Check my recorded regular periods today',step:-140);
    expect(find.textContaining('Today’s recorded regular periods are unavailable'),findsOneWidget);
    expect(find.text('School today at check: 2028-02-28'),findsNothing);
    expect(find.text('No recorded regular periods were returned for this exact class, term and date.'),findsNothing);
    expect(adapter.requests.where((r)=>r.path==dayPath),hasLength(1));
    expect(adapter.requests.where((r)=>r.path==todayPath),hasLength(2));
    expect(adapter.requests.where((r)=>r.path==todayPath).every((r)=>r.method=='GET'&&r.queryParameters.isEmpty),isTrue);
    expect(adapter.requests.where((r)=>r.path==firstTable),isEmpty);
    await tester.scrollUntilVisible(input,-100,scrollable:pageScroll());
    await tester.pump();
    await tester.enterText(input,'2028-02-28');
    await tester.pump();
    expect(find.textContaining('Today’s recorded regular periods are unavailable'),findsNothing);
    await press('Check my recorded regular periods');
    await tester.scrollUntilVisible(row,140,scrollable:pageScroll());
    await tester.pump();
    expect(row,findsOneWidget);
    expect(adapter.requests.where((r)=>r.path==dayPath),hasLength(2));
    expect(adapter.requests.where((r)=>r.path==todayPath),hasLength(2));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);
    expect(row,findsNothing);
    expect(find.textContaining('Today’s recorded regular periods are unavailable'),findsNothing);
    expect(adapter.requests.where((r)=>r.path==todayPath),hasLength(2));
  });

  for (final mode in ['late assignment loss', 'wrong term', 'cacheable']) {
    test('own regular periods withhold $mode and do not fall back', () async {
      var ownRead = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          myClassesPath => (
            200,
            [if (!ownRead || mode != 'late assignment loss') firstAssignment],
          ),
          termsPath => (200, [earlyTerm]),
          _ownRegular => (() {
            ownRead = true;
            return (
              200,
              {
                ..._ownRegularEnvelope,
                if (mode == 'wrong term') 'termId': nextTermId,
              },
            );
          })(),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      if (mode == 'cacheable') {
        dio.interceptors.add(
          InterceptorsWrapper(
            onResponse: (response, handler) {
              if (response.requestOptions.path == _ownRegular) {
                response.headers.set('Cache-Control', 'public, max-age=60');
              }
              handler.next(response);
            },
          ),
        );
      } else {
        _coverPrivateFixture(dio);
      }
      await signIn();
      final course = (await directory.myClasses(school)).single;
      final term = (await directory.assignedTimetableTerms(school, course))
          .single;
      final before = adapter.requests.length;
      await expectLater(
        directory.currentOwnRegularTimetable(
          school,
          course,
          term,
          cancel: CancelToken(),
        ),
        failure(
          mode == 'late assignment loss'
              ? DirectoryFailureKind.forbidden
              : DirectoryFailureKind.invalidResponse,
        ),
      );
      expect(adapter.requests.skip(before).map((r) => r.path), [
        myClassesPath,
        _ownRegular,
        if (mode == 'late assignment loss') myClassesPath,
      ]);
      expect(adapter.requests.where((r) => r.path == firstTable), isEmpty);
    });
  }

  test(
    'opaque terms and classes cannot cross another scope, directory or privacy epoch',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          myClassesPath => (200, [firstAssignment, secondAssignment]),
          termsPath => (200, [earlyTerm]),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final courses = await directory.myClasses(school);
      final first = courses.first;
      final term = (await directory.assignedTimetableTerms(
        school,
        first,
      )).single;
      await expectLater(
        directory.assignedWeeklyTimetable(school, courses.last, term),
        failure(DirectoryFailureKind.forbidden),
      );
      final otherSchool = SchoolMembership.fromJson({
        ...staffMember,
        'id': '9afccf99-2b0a-4ad5-b447-e71086542023',
      });
      await expectLater(
        directory.assignedTimetableTerms(otherSchool, first),
        failure(DirectoryFailureKind.forbidden),
      );
      await expectLater(
        SchoolDirectory(dio, session).assignedTimetableTerms(school, first),
        failure(DirectoryFailureKind.forbidden),
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      await expectLater(
        directory.assignedTimetableTerms(school, first),
        failure(DirectoryFailureKind.forbidden),
      );
      await expectLater(
        directory.assignedWeeklyTimetable(school, first, term),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, hasLength(2));
    },
  );

  test(
    'fails closed for impossible term ranges, unknown codes, invalid hours and overlaps',
    () async {
      var termRows = <Object>[earlyTerm];
      var periodRows = <Object>[mathematics];
      dio.httpClientAdapter = DirectoryAdapter(
        (r) => switch (r.path) {
          myClassesPath => (200, [firstAssignment]),
          termsPath => (200, termRows),
          firstTable => (200, periodRows),
          _ => (404, null),
        },
      );
      await signIn();
      final course = (await directory.myClasses(school)).single;
      for (final invalidTerms in [
        [
          {...earlyTerm, 'startsOn': '2028-02-27'},
        ],
        [
          {...earlyTerm, 'startsOn': '2028-02-29'},
        ],
        [earlyTerm, earlyTerm],
      ]) {
        termRows = invalidTerms;
        await expectLater(
          directory.assignedTimetableTerms(school, course),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      termRows = [earlyTerm];
      final term = (await directory.assignedTimetableTerms(
        school,
        course,
      )).single;
      for (final invalidPeriods in [
        [
          {...mathematics, 'weekday': 8},
        ],
        [
          {...mathematics, 'subjectId': 'fake-identity'},
        ],
        [
          {...mathematics, 'subjectCode': 'malformed code'},
        ],
        [
          {...mathematics, 'startsAt': '9:00'},
        ],
        [
          {...mathematics, 'endsAt': '08:59'},
        ],
        [
          {...mathematics}..remove('room'),
        ],
        [mathematics, mathematics],
        [
          mathematics,
          {...literature, 'weekday': 1, 'startsAt': '09:30'},
        ],
      ]) {
        periodRows = invalidPeriods;
        await expectLater(
          directory.assignedWeeklyTimetable(school, course, term),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
    },
  );

  test(
    'weekly timetable binds exact subject codes without merging valid periods',
    () async {
      final repeated = {
        ...literature,
        'subjectId': mathematics['subjectId'],
        'subjectCode': mathematics['subjectCode'],
        'subjectLabel': mathematics['subjectLabel'],
      };
      var nextPeriod = repeated;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          myClassesPath => (200, [firstAssignment]),
          termsPath => (200, [earlyTerm]),
          firstTable => (200, [mathematics, nextPeriod]),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final course = (await directory.myClasses(school)).single;
      final term = (await directory.assignedTimetableTerms(
        school,
        course,
      )).single;
      Future<List<TimetablePeriod>> read() =>
          directory.assignedWeeklyTimetable(school, course, term);
      final periods = await read();
      expect(periods.map((period) => period.subjectCode), ['MATH1', 'MATH1']);
      expect(periods.map((period) => period.weekday), [1, 7]);

      nextPeriod = {...repeated, 'subjectLabel': 'Another title'};
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
      nextPeriod = {...repeated, 'subjectCode': 'OTHER'};
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
      nextPeriod = {...literature, 'subjectCode': mathematics['subjectCode']};
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
      nextPeriod = {...literature, 'subjectLabel': mathematics['subjectLabel']};
      expect((await read()).map((period) => period.subjectCode), [
        'MATH1',
        'LIT',
      ]);
      expect(
        adapter.requests
            .skip(2)
            .every((r) => r.path == firstTable && r.method == 'GET'),
        isTrue,
      );
    },
  );

  testWidgets(
    'render recurring weekday and times without teacher identities or writes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          '/api/v1/me/schools' => (200, [staffMember]),
          myClassesPath => (200, [firstAssignment]),
          termsPath => (200, [earlyTerm]),
          firstTable => (
            200,
            [
              {...mathematics, 'teacherSubject': 'sensitive-server-regression'},
              literature,
            ],
          ),
          _ => (404, null),
        },
      );
      await openTimetable(tester, adapter);
      await tester.tap(find.text('Early term'));
      await tester.pumpAndSettle();
      expect(find.text('Early term weekly timetable'), findsOneWidget);
      expect(
        find.textContaining('Times are local to the school.'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(find.text('Monday').hitTestable(), 120);
      expect(find.text('Monday'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Room: R-12').hitTestable(),
        120,
      );
      expect(find.text('Mathematics'), findsOneWidget);
      expect(find.text('MATH1 · 09:00 to 09:45'), findsOneWidget);
      expect(find.text('Room: R-12'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Literature').hitTestable(),
        140,
      );
      expect(find.text('Sunday'), findsOneWidget);
      expect(find.text('Room: null'), findsNothing);
      expect(find.text('sensitive-server-regression'), findsNothing);
      expect(tester.takeException(), isNull);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'explicit school date filters only a fresh complete weekly plan',
    (tester) async {
      Completer<(int, Object?)>? pending;
      final adapter = DirectoryAdapter((r) {
        final wire = pending;
        return switch (r.path) {
          '/api/v1/me/schools' => (200, [staffMember]),
          myClassesPath => (200, [firstAssignment]),
          termsPath => (200, [earlyTerm, laterTerm]),
          firstTable when wire != null => wire.future,
          firstTable => (200, [mathematics, literature]),
          nextTable => (
            200,
            [
              {
                ...literature,
                'subjectLabel': 'Later term subject',
                'weekday': 2,
              },
            ],
          ),
          _ => (404, null),
        };
      });
      await openTimetable(tester, adapter);
      await tester.tap(find.text('Early term'));
      await tester.pumpAndSettle();
      expect(find.text('Early term weekly timetable'), findsOneWidget);
      final before = adapter.requests.length;
      await tester.tap(find.text('Choose date for weekly plan'));
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      final showDay = find.text('Show weekly plan for date');
      await tester.enterText(field, '2028-02-29');
      await tester.ensureVisible(showDay);
      await tester.tap(showDay);
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a real date within this timetable term.'),
        findsOneWidget,
      );
      expect(adapter.requests, hasLength(before));

      await tester.enterText(field, '2028-02-28');
      await tester.pump();
      expect(
        find.text('Enter a real date within this timetable term.'),
        findsNothing,
      );
      expect(adapter.requests, hasLength(before));
      await tester.ensureVisible(showDay);
      await tester.tap(showDay);
      await tester.pumpAndSettle();
      expect(find.text('Early term weekly plan'), findsOneWidget);
      expect(
        find.textContaining('Only the weekly pattern is shown.'),
        findsOneWidget,
      );
      expect(find.text('Mathematics'), findsOneWidget);
      expect(find.text('Literature'), findsNothing);
      expect(find.text('Check own lesson plan'), findsNothing);
      final reads = adapter.requests.skip(before).toList();
      expect(reads.map((r) => r.path), [
        myClassesPath,
        firstTable,
        myClassesPath,
      ]);
      final read = reads[1];
      expect((read.method, read.path), ('GET', firstTable));
      expect(read.queryParameters, isEmpty);

      final beforeWeek = adapter.requests.length;
      await tester.tap(find.text('Show full week'));
      await tester.pumpAndSettle();
      expect(find.text('Early term weekly timetable'), findsOneWidget);
      expect(adapter.requests.skip(beforeWeek).map((r) => r.path), [
        myClassesPath,
        firstTable,
        myClassesPath,
      ]);

      await tester.tap(find.text('Choose date for weekly plan'));
      await tester.pumpAndSettle();
      await tester.enterText(field, '2028-02-28');
      await tester.ensureVisible(showDay);
      final lateReply = Completer<(int, Object?)>();
      pending = lateReply;
      final beforeLate = adapter.requests.length;
      await tester.tap(showDay);
      await tester.pump();
      await pumpUntilWeeklyRead(tester, adapter, beforeLate);
      final started = adapter.requests.skip(beforeLate).toList();
      expect(started.map((r) => r.path), [myClassesPath, firstTable]);
      final former = started.last;
      expect(former.path, firstTable);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(former.cancelToken?.isCancelled, isTrue);
      await tester.tap(find.text('Later term'));
      await tester.pumpAndSettle();
      final beforeCanceledReply = adapter.requests.length;
      lateReply.complete((200, [mathematics]));
      await tester.pumpAndSettle();
      expect(adapter.requests, hasLength(beforeCanceledReply));
      expect(find.text('Later term weekly timetable'), findsOneWidget);
      expect(find.text('Later term subject'), findsOneWidget);
      expect(find.text('Mathematics'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'My Classes day hides broad-authorized results on either observed revocation',
    (tester) async {
      var assigned = true;
      Completer<(int, Object?)>? pending;
      final dualMember = {
        ...staffMember,
        'permissions': ['academics.read'],
      };
      final adapter = DirectoryAdapter((r) {
        final waiting = pending;
        return switch (r.path) {
          '/api/v1/me/schools' => (200, [dualMember]),
          myClassesPath => (200, [if (assigned) firstAssignment]),
          termsPath => (200, [earlyTerm, laterTerm]),
          // The shared endpoint would still return this row on the broad grant.
          firstTable when waiting != null => waiting.future,
          firstTable => (200, [mathematics]),
          _ => (404, null),
        };
      });

      Future<void> selectDate() async {
        await tester.tap(find.text('Choose date for weekly plan'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '2028-02-28');
        final show = find.text('Show weekly plan for date');
        await tester.ensureVisible(show);
        await tester.tap(show);
        await tester.pump();
      }

      await openTimetable(tester, adapter);
      await tester.tap(find.text('Early term'));
      await tester.pumpAndSettle();
      expect(find.text('Mathematics'), findsOneWidget);
      final beforeDenied = adapter.requests.length;
      assigned = false;
      await selectDate();
      await tester.pumpAndSettle();
      expect(adapter.requests.skip(beforeDenied).map((r) => r.path), [
        myClassesPath,
      ]);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Mathematics'), findsNothing);

      assigned = true;
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Early term'));
      await tester.pumpAndSettle();
      final response = Completer<(int, Object?)>();
      pending = response;
      final beforeRead = adapter.requests.length;
      await selectDate();
      await pumpUntilWeeklyRead(tester, adapter, beforeRead);
      expect(find.text('Mathematics'), findsNothing);
      expect(adapter.requests.skip(beforeRead).map((r) => r.path), [
        myClassesPath,
        firstTable,
      ]);

      assigned = false;
      response.complete((200, [mathematics]));
      await tester.pumpAndSettle();
      expect(adapter.requests.skip(beforeRead).map((r) => r.path), [
        myClassesPath,
        firstTable,
        myClassesPath,
      ]);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Mathematics'), findsNothing);
      expect(find.text('Early term weekly plan'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  test(
    'My Classes timetable proves its exact assignment on complete pages',
    () async {
      final offered = {
        ...firstAssignment,
        'attendanceAvailable': false,
        'canMarkAttendance': false,
      };
      var assignments = [offered];
      var status = 200;
      var rangeHeader = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          myClassesPath => (status, assignments),
          termsPath => (200, [earlyTerm]),
          firstTable => (200, [mathematics]),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      dio.interceptors.add(
        InterceptorsWrapper(
          onResponse: (response, handler) {
            if (rangeHeader && response.requestOptions.path == myClassesPath) {
              response.headers.set('Content-Range', 'items 0-0/2');
            }
            handler.next(response);
          },
        ),
      );
      await signIn();
      final course = (await directory.myClasses(school)).single;
      final term = (await directory.currentAssignedTimetableTerms(
        school,
        course,
        cancel: CancelToken(),
      )).single;
      expect(adapter.requests.map((r) => r.path), [
        myClassesPath,
        myClassesPath,
        termsPath,
        myClassesPath,
      ]);
      Future<List<TimetablePeriod>> read() =>
          directory.currentAssignedWeeklyTimetable(
            school,
            course,
            term,
            weeklyPlanDay: DateTime.utc(2028, 2, 28),
            cancel: CancelToken(),
          );

      final before = adapter.requests.length;
      expect((await read()).single.subjectCode, 'MATH1');
      expect(adapter.requests.skip(before).map((r) => r.path), [
        myClassesPath,
        firstTable,
        myClassesPath,
      ]);
      final invalid = failure(DirectoryFailureKind.invalidResponse);
      final refused = adapter.requests.length;
      status = 206;
      await expectLater(read(), invalid);
      status = 200;
      rangeHeader = true;
      await expectLater(read(), invalid);
      rangeHeader = false;
      assignments = [secondAssignment];
      await expectLater(read(), failure(DirectoryFailureKind.forbidden));
      expect(adapter.requests.skip(refused).map((r) => r.path), [
        myClassesPath,
        myClassesPath,
        myClassesPath,
      ]);

      final stopped = CancelToken()..cancel();
      final beforeStopped = adapter.requests.length;
      await expectLater(
        directory.currentAssignedTimetableTerms(
          school,
          course,
          cancel: stopped,
        ),
        failure(DirectoryFailureKind.unavailable),
      );
      expect(adapter.requests, hasLength(beforeStopped));
    },
  );

  test(
    'partial timetable packets cannot support a weekly day projection',
    () async {
      var status = 200;
      var rangeHeader = false;
      var rows = [mathematics, literature];
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          myClassesPath => (200, [firstAssignment]),
          termsPath => (200, [earlyTerm]),
          firstTable => (status, rows),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      dio.interceptors.add(
        InterceptorsWrapper(
          onResponse: (response, handler) {
            if (rangeHeader && response.requestOptions.path == firstTable) {
              response.headers.set('Content-Range', 'items 0-0/2');
            }
            handler.next(response);
          },
        ),
      );
      await signIn();
      final course = (await directory.myClasses(school)).single;
      final term = (await directory.assignedTimetableTerms(
        school,
        course,
      )).single;
      Future<List<TimetablePeriod>> read(DateTime date) =>
          directory.currentAssignedWeeklyTimetable(
            school,
            course,
            term,
            weeklyPlanDay: date,
            cancel: CancelToken(),
          );
      final day = DateTime.utc(2028, 2, 28);

      await expectLater(
        read(DateTime.utc(2028, 2, 29)),
        failure(DirectoryFailureKind.invalidDate),
      );
      expect(adapter.requests.map((r) => r.path), [myClassesPath, termsPath]);
      status = 206;
      await expectLater(
        read(day),
        failure(DirectoryFailureKind.invalidResponse),
      );
      status = 200;
      rangeHeader = true;
      await expectLater(
        read(day),
        failure(DirectoryFailureKind.invalidResponse),
      );
      rangeHeader = false;
      expect((await read(day)).map((row) => row.subjectCode), ['MATH1']);

      String clock(int minute) =>
          '${(minute ~/ 60).toString().padLeft(2, '0')}:'
          '${(minute % 60).toString().padLeft(2, '0')}';
      rows = List.generate(
        500,
        (index) => {
          ...mathematics,
          'id': '29c75a92-959c-4f9b-ac30-${index.toString().padLeft(12, '0')}',
          'startsAt': clock(480 + index),
          'endsAt': clock(481 + index),
        },
      );
      expect(
        await directory.assignedWeeklyTimetable(school, course, term),
        hasLength(500),
      );
      await expectLater(
        read(day),
        failure(DirectoryFailureKind.invalidResponse),
      );
    },
  );

  testWidgets(
    'changing term cancels late requests; current revocation displays no private rows',
    (tester) async {
      final old = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          '/api/v1/me/schools' => (200, [staffMember]),
          myClassesPath => (200, [firstAssignment]),
          termsPath => (200, [earlyTerm, laterTerm]),
          firstTable => old.future,
          nextTable => (403, null),
          _ => (404, null),
        },
      );
      await openTimetable(tester, adapter);
      await tester.tap(find.text('Early term'));
      await tester.pump();
      await pumpUntilWeeklyRead(tester, adapter, 0);
      final former = adapter.requests.last;
      expect(former.path, firstTable);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(former.cancelToken?.isCancelled, isTrue);
      await tester.tap(find.text('Later term'));
      await tester.pumpAndSettle();
      expect(find.text('Access no longer available'), findsOneWidget);
      old.complete((200, [mathematics]));
      await tester.pumpAndSettle();
      expect(find.text('Mathematics'), findsNothing);
      expect(
        find.text('No periods are scheduled for this term.'),
        findsNothing,
      );
    },
  );

  testWidgets('empty terms and empty timetable have distinct states', (
    tester,
  ) async {
    var scheduledTerm = false;
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        '/api/v1/me/schools' => (200, [staffMember]),
        myClassesPath => (200, [firstAssignment]),
        termsPath => (200, scheduledTerm ? [earlyTerm] : []),
        firstTable => (200, []),
        _ => (404, null),
      },
    );
    await openTimetable(tester, adapter);
    expect(
      find.text('No timetable terms are available for this class.'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    scheduledTerm = true;
    await tester.tap(find.text('Weekly timetable'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Early term'));
    await tester.pumpAndSettle();
    expect(
      find.text('No periods are scheduled for this term.'),
      findsOneWidget,
    );
  });
  for (final mode in [
    'recorded',
    'bounded page',
    'bad lookahead',
    'empty',
    'wrong date',
    'missing zone',
    'partial',
    'preflight assignment lost',
    'preflight READ lost',
    'late assignment lost',
    'late READ lost',
    'denied',
    'relock',
  ]) {
    testWidgets('read-only staff rechecks exact recorded cover: $mode', (
      tester,
    ) async {
      var assigned = true;
      var granted = true;
      var exactReads = 0;
      final delayed = mode == 'relock' ? Completer<(int, Object?)>() : null;
      final recordedRows = [
        {
          'id': '10000000-0000-4000-8000-000000000001',
          'candidateId': _coverCandidate,
          'candidateLabel': 'Synthetic private candidate A',
          'coverOn': mode == 'wrong date' ? '2028-02-29' : _coverDay,
          if (mode != 'missing zone') 'timezone': 'Asia/Kathmandu',
          'state': 'ASSIGNED',
          'revision': 1,
        },
        {
          'id': '10000000-0000-4000-8000-000000000002',
          'candidateId': _coverCandidate,
          'candidateLabel': 'Synthetic private candidate B',
          'coverOn': _coverDay,
          'timezone': 'Asia/Kolkata',
          'state': 'CANCELLED',
          'revision': 2,
        },
        {
          'id': '10000000-0000-4000-8000-000000000003',
          'candidateId': _coverCandidate,
          'candidateLabel': 'Synthetic private draft candidate',
          'coverOn': _coverDay,
          'timezone': 'Asia/Tokyo',
          'state': 'CANCELLED',
          'revision': 1,
        },
        if (mode == 'bounded page' || mode == 'bad lookahead')
          for (var number = 4; number <= 16; number++)
            {
              'id':
                  '10000000-0000-4000-8000-${number.toString().padLeft(12, '0')}',
              'candidateId': _coverCandidate,
              'candidateLabel': 'Synthetic private draft candidate',
              'coverOn': mode == 'bad lookahead' && number == 16
                  ? '2028-02-29'
                  : _coverDay,
              'timezone': number == 16 ? 'Asia/Tokyo' : 'Asia/Kathmandu',
              'state': 'CANCELLED',
              'revision': number == 16 ? 2 : 1,
            },
      ];
      final adapter = DirectoryAdapter((request) {
        if (request.method != 'GET') return (405, null);
        if (request.path == _coverPath) {
          exactReads++;
          expect(request.queryParameters, {'limit': 16});
          if (mode == 'late assignment lost') assigned = false;
          if (mode == 'late READ lost') granted = false;
          if (mode == 'denied') return (403, null);
          if (delayed != null) return delayed.future;
          return (
            mode == 'partial' ? 206 : 200,
            mode == 'empty' ? [] : recordedRows,
          );
        }
        return switch (request.path) {
          '/api/v1/me/schools' => (
            200,
            [
              {
                ...staffMember,
                'permissions': [if (granted) 'timetable_substitutions.read'],
              },
            ],
          ),
          myClassesPath => (200, [if (assigned) firstAssignment]),
          termsPath => (200, [earlyTerm]),
          firstTable => (200, [mathematics]),
          _ => (404, null),
        };
      });
      _coverPrivateFixture(dio);
      await openTimetable(tester, adapter);
      await tester.tap(find.text('Early term'));
      await tester.pumpAndSettle();
      final action = find.text('Review recorded cover for this dated period');
      expect(action, findsNothing);
      expect(exactReads, 0);

      await tester.tap(find.text('Choose date for weekly plan'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), _coverDay);
      final show = find.text('Show weekly plan for date');
      await tester.ensureVisible(show);
      await tester.tap(show);
      await tester.pumpAndSettle();
      expect(find.text('Mathematics'), findsOneWidget);
      expect(action, findsOneWidget);
      expect(find.text('Check drafts for this dated period'), findsNothing);
      expect(exactReads, 0);
      adapter.requests.clear();
      if (mode == 'preflight assignment lost') assigned = false;
      if (mode == 'preflight READ lost') granted = false;
      if (action.hitTestable().evaluate().isEmpty) {
        await tester.scrollUntilVisible(action.hitTestable(), 100);
      }
      await tester.tap(action.hitTestable());
      if (delayed != null) {
        for (var i = 0; i < 30 && exactReads == 0; i++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(exactReads, 1);
        final request = adapter.requests.last;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        expect(request.cancelToken?.isCancelled, isTrue);
        delayed.complete((200, recordedRows));
        await tester.pumpAndSettle();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Recorded as '), findsNothing);
        expect(find.textContaining('Synthetic private'), findsNothing);
        expect(exactReads, 1);
        return;
      }
      await tester.pumpAndSettle();

      const none = 'No confirmed or formerly confirmed cover on this page.';
      const unknown =
          'Recorded cover for this exact period could not be verified.';
      final assignedState = find.textContaining('Recorded as assigned');
      final cancelledState = find.textContaining('Recorded as cancelled');
      if (mode == 'recorded' || mode == 'bounded page') {
        expect(assignedState, findsOneWidget);
        expect(cancelledState, findsOneWidget);
        expect(
          find.textContaining('School zone: Asia/Kathmandu'),
          findsOneWidget,
        );
        expect(
          find.textContaining('School zone: Asia/Kolkata'),
          findsOneWidget,
        );
        expect(find.textContaining('School zone: Asia/Tokyo'), findsNothing);
        expect(find.text(none), findsNothing);
        expect(find.text(unknown), findsNothing);
        expect(
          find.text(
            'This view shows only the first page for this exact period.',
          ),
          mode == 'bounded page' ? findsOneWidget : findsNothing,
        );
        expect(adapter.requests.map((request) => request.path), [
          myClassesPath,
          '/api/v1/me/schools',
          _coverPath,
          myClassesPath,
          '/api/v1/me/schools',
        ]);
      } else {
        expect(assignedState, findsNothing);
        expect(cancelledState, findsNothing);
        expect(
          find.text(none),
          mode == 'empty' ? findsOneWidget : findsNothing,
        );
        expect(
          find.text(unknown),
          mode == 'empty' ? findsNothing : findsOneWidget,
        );
      }
      expect(exactReads, mode.startsWith('preflight') ? 0 : 1);
      expect(find.textContaining('Synthetic private'), findsNothing);
      expect(
        find.textContaining('Confirm this cover assignment'),
        findsNothing,
      );
      expect(
        adapter.requests.every((request) => request.method == 'GET'),
        isTrue,
      );
      expect(
        adapter.requests.every(
          (request) => [
            myClassesPath,
            '/api/v1/me/schools',
            _coverPath,
          ].contains(request.path),
        ),
        isTrue,
      );
    });
  }

  testWidgets(
    'dated assigned timetable reviews then sends one exact independently authorized cover decision',
    (tester) async {
      final fixture = _CoverManagerFixture();
      _coverPrivateFixture(dio);
      await openTimetable(tester, fixture.adapter);
      await tester.tap(find.text('Early term'));
      await tester.pumpAndSettle();
      expect(find.text('Check drafts for this dated period'), findsNothing);
      expect(
        fixture.adapter.requests.where((r) => r.path.startsWith(_coverPath)),
        isEmpty,
      );

      await tester.tap(find.text('Choose date for weekly plan'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), _coverDay);
      final show = find.text('Show weekly plan for date');
      await tester.ensureVisible(show);
      await tester.tap(show);
      await tester.pumpAndSettle();
      expect(find.text('Mathematics'), findsOneWidget);
      final browse = find.text('Check drafts for this dated period');
      expect(
        browse,
        findsOneWidget,
        reason:
            'The exact dated period should offer already authorized draft review.',
      );
      expect(
        fixture.adapter.requests.where((r) => r.path.startsWith(_coverPath)),
        isEmpty,
      );
      await tester.scrollUntilVisible(browse.hitTestable(), 110);
      await tester.tap(browse.hitTestable());
      await tester.pumpAndSettle();
      final proposed = find.text('Review cover for $_coverTeacher');
      await tester.ensureVisible(proposed);
      await tester.tap(proposed);
      await tester.pumpAndSettle();
      expect(find.text(_coverTeacher), findsOneWidget);
      expect(
        find.textContaining('09:00 to 09:45 · School zone: Asia/Kathmandu'),
        findsOneWidget,
      );
      expect(fixture.adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      final confirm = find.text('Confirm this cover assignment');
      final visibleConfirm = confirm.hitTestable();
      if (visibleConfirm.evaluate().isEmpty) {
        await tester.scrollUntilVisible(visibleConfirm, 90);
      }
      await tester.tap(visibleConfirm);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('assigned to this exact occurrence'),
        findsOneWidget,
      );
      expect(
        fixture.adapter.requests
            .where((r) => r.method != 'GET')
            .map((r) => r.path),
        ['$_coverPath/$_coverDraft/state'],
      );
      expect(fixture.adapter.requests.last.path, '/api/v1/me/schools');
      expect(
        fixture.adapter.requests.where((r) => r.path.contains('/candidates')),
        isEmpty,
      );
    },
  );

  for (final mode in [
    'confirmed',
    'wrong receipt',
    'late grant loss',
    'stale',
    'elapsed',
    'relock',
  ]) {
    testWidgets('exact manager cover cancellation: $mode', (tester) async {
      final fixture = _CoverManagerFixture()
        ..recorded = true
        ..canCancel = mode != 'elapsed'
        ..refuseCancellationReceipt = mode == 'wrong receipt'
        ..revokeAfterCancellation = mode == 'late grant loss'
        ..conflictCancellation = mode == 'stale'
        ..holdCancellation = mode == 'relock' ? Completer<void>() : null;
      addTearDown(() {
        final pending = fixture.holdCancellation;
        if (pending != null && !pending.isCompleted) pending.complete();
      });
      _coverPrivateFixture(dio);
      await openTimetable(tester, fixture.adapter);
      await tester.tap(find.text('Early term'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose date for weekly plan'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), _coverDay);
      final show = find.text('Show weekly plan for date');
      await tester.ensureVisible(show);
      await tester.tap(show);
      await tester.pumpAndSettle();

      Future<void> tapCover(String label) async {
        final control = find.text(label).hitTestable();
        if (control.evaluate().isEmpty) {
          await tester.scrollUntilVisible(control, 95);
        }
        await tester.tap(control);
        await tester.pumpAndSettle();
      }

      Iterable<RequestOptions> writes() =>
          fixture.adapter.requests.where((r) => r.method != 'GET');
      expect(
        fixture.adapter.requests.where((r) => r.path.startsWith(_coverPath)),
        isEmpty,
      );
      const confirmedCover = 'Check confirmed cover for this dated period';
      expect(find.text(confirmedCover), findsOneWidget);
      if (mode == 'confirmed') {
        await tapCover('Check drafts for this dated period');
        expect(
          find.text('Review cancellation for $_coverTeacher'),
          findsNothing,
        );
        await tapCover('Close cover drafts');
      }
      await tapCover(confirmedCover);
      final review = find.text('Review cancellation for $_coverTeacher');
      expect(review, findsOneWidget);
      await tapCover('Review cancellation for $_coverTeacher');
      expect(writes(), isEmpty);
      const commit = 'Confirm this cover cancellation';
      if (mode == 'elapsed') {
        expect(find.text(commit), findsNothing);
        expect(find.textContaining('Nothing was sent.'), findsOneWidget);
        return;
      }
      if (mode == 'confirmed') {
        await tapCover('Leave cover review');
        expect(writes(), isEmpty);
        await tapCover('Check confirmed cover for this dated period');
        await tapCover('Review cancellation for $_coverTeacher');
      }
      expect(
        find.textContaining('does not appoint a replacement'),
        findsOneWidget,
      );
      expect(
        find.textContaining('09:00 to 09:45 · School zone: Asia/Kathmandu'),
        findsOneWidget,
      );
      if (mode == 'relock') {
        final control = find.text(commit).hitTestable();
        if (control.evaluate().isEmpty) {
          await tester.scrollUntilVisible(control, 95);
        }
        await tester.tap(control);
        for (var i = 0; i < 30 && writes().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 25));
        }
        final sent = writes().single;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        expect(sent.cancelToken?.isCancelled, isTrue);
        fixture.holdCancellation!.complete();
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Confirmed cover was cancelled'),
          findsNothing,
        );
        expect(find.text('Check recorded cover cancellation'), findsNothing);
        expect(writes(), hasLength(1));
        return;
      }
      await tapCover(commit);
      expect(writes().single.path, '$_coverPath/$_coverDraft/state');
      expect(writes().single.data, {
        'state': 'CANCELLED',
        'expectedRevision': 1,
      });
      final recorded = find.textContaining(
        'Confirmed cover was cancelled for this exact occurrence',
      );
      expect(recorded, mode == 'confirmed' ? findsOneWidget : findsNothing);
      if (mode == 'wrong receipt') {
        final offset = fixture.adapter.requests.length;
        await tapCover('Check recorded cover cancellation');
        expect(
          find.textContaining('cannot tell which request cancelled it'),
          findsOneWidget,
        );
        expect(
          fixture.adapter.requests
              .skip(offset)
              .where((r) => r.path.startsWith(_coverPath))
              .map((r) => r.path),
          ['$_coverPath/context', '$_coverPath/$_coverDraft'],
        );
      }
      if (mode == 'late grant loss') {
        expect(
          find.textContaining('no longer available to review'),
          findsOneWidget,
        );
        expect(find.text('Check recorded cover cancellation'), findsNothing);
      }
      if (mode == 'stale') {
        expect(
          find.textContaining('No cancellation was confirmed'),
          findsOneWidget,
        );
      }
      expect(writes(), hasLength(1));
      expect(find.text(commit), findsNothing);
      expect(find.text(_coverDraft), findsNothing);
      expect(
        fixture.adapter.requests.where((r) => r.path.contains('/candidates')),
        isEmpty,
      );
    });
  }

  testWidgets(
    'relock clears a pending exact cover draft review and forbids a late decision',
    (tester) async {
      final fixture = _CoverManagerFixture();
      _coverPrivateFixture(dio);
      await openTimetable(tester, fixture.adapter);
      await tester.tap(find.text('Early term'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose date for weekly plan'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), _coverDay);
      final show = find.text('Show weekly plan for date');
      await tester.ensureVisible(show);
      await tester.tap(show);
      await tester.pumpAndSettle();
      final browse = find.text('Check drafts for this dated period');
      await tester.scrollUntilVisible(browse.hitTestable(), 110);
      await tester.tap(browse.hitTestable());
      await tester.pumpAndSettle();
      final receipt = Completer<(int, Object?)>();
      fixture.delayedRow = receipt;
      final proposed = find.text('Review cover for $_coverTeacher');
      await tester.ensureVisible(proposed);
      await tester.tap(proposed);
      await tester.pump();
      for (
        var i = 0;
        i < 10 &&
            fixture.adapter.requests.last.path != '$_coverPath/$_coverDraft';
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      final attempted = fixture.adapter.requests.last;
      expect(attempted.path, '$_coverPath/$_coverDraft');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(attempted.cancelToken?.isCancelled, isTrue);
      receipt.complete((200, fixture.row));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(_coverTeacher), findsNothing);
      expect(find.text('Confirm this cover assignment'), findsNothing);
      expect(fixture.adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
    },
  );

  test(
    'unconfirmed cover send can only read the same exact recorded assignment, never repeat it',
    () async {
      final fixture = _CoverManagerFixture()..badReceipt = true;
      dio.httpClientAdapter = fixture.adapter;
      _coverPrivateFixture(dio);
      await signIn();
      final member = SchoolMembership.fromJson(_coverMember);
      final course = (await directory.myClasses(member)).single;
      final term = (await directory.assignedTimetableTerms(
        member,
        course,
      )).single;
      final slot = (await directory.assignedWeeklyTimetable(
        member,
        course,
        term,
      )).single;
      final page = await directory.staffCoverDrafts(
        member,
        course,
        slot,
        DateTime.utc(2028, 2, 28),
        cancel: CancelToken(),
      );
      final review = await directory.reviewStaffCoverDraft(
        member,
        course,
        slot,
        page,
        page.drafts.single,
        cancel: CancelToken(),
      );
      Future<StaffCoverWriteOutcome> send() =>
          directory.assignReviewedStaffCover(
            member,
            course,
            slot,
            review,
            cancel: CancelToken(),
          );
      expect(await send(), StaffCoverWriteOutcome.uncertain);
      expect(await send(), StaffCoverWriteOutcome.uncertain);
      final mark = fixture.adapter.requests.length;
      expect(
        await directory.checkStaffCoverAssignment(
          member,
          course,
          slot,
          review,
          cancel: CancelToken(),
        ),
        StaffCoverWriteOutcome.observed,
      );
      expect(
        fixture.adapter.requests
            .skip(mark)
            .where((r) => r.path.startsWith(_coverPath))
            .map((r) => r.path),
        ['$_coverPath/context', '$_coverPath/$_coverDraft'],
      );
      expect(
        fixture.adapter.requests.where((r) => r.method == 'PUT'),
        hasLength(1),
      );
      fixture.publish = false;
      expect(
        await directory.checkStaffCoverAssignment(
          member,
          course,
          slot,
          review,
          cancel: CancelToken(),
        ),
        StaffCoverWriteOutcome.denied,
      );
      expect(
        fixture.adapter.requests.where((r) => r.method == 'PUT'),
        hasLength(1),
      );
    },
  );

  test('uncertain cover cancellation cannot write again on reopen', () async {
    final fixture = _CoverManagerFixture()
      ..recorded = true
      ..dropCancellation = true;
    dio.httpClientAdapter = fixture.adapter;
    _coverPrivateFixture(dio);
    await signIn();
    final member = SchoolMembership.fromJson(_coverMember);
    final course = (await directory.myClasses(member)).single;
    final term = (await directory.assignedTimetableTerms(
      member,
      course,
    )).single;
    final slot = (await directory.assignedWeeklyTimetable(
      member,
      course,
      term,
    )).single;
    Future<ReviewedStaffCoverAssignment> review() async {
      final page = await directory.staffCoverDrafts(
        member,
        course,
        slot,
        DateTime.utc(2028, 2, 28),
        cancel: CancelToken(),
      );
      return directory.reviewStaffCoverCancellation(
        member,
        course,
        slot,
        page,
        page.assigned.single,
        cancel: CancelToken(),
      );
    }

    Future<StaffCoverWriteOutcome> send(
      ReviewedStaffCoverAssignment reviewed,
    ) => directory.cancelReviewedStaffCover(
      member,
      course,
      slot,
      reviewed,
      cancel: CancelToken(),
    );
    final original = await review();
    expect(await send(original), StaffCoverWriteOutcome.uncertain);
    expect(
      await directory.checkStaffCoverCancellation(
        member,
        course,
        slot,
        original,
        cancel: CancelToken(),
      ),
      StaffCoverWriteOutcome.uncertain,
    );
    expect(await send(await review()), StaffCoverWriteOutcome.notSent);
    expect(
      fixture.adapter.requests.where((r) => r.method == 'PUT'),
      hasLength(1),
    );
    expect(fixture.cancelled, isFalse);
  });

  test(
    'partial/contradictory cover list, denied independent author and stale draft cannot assign',
    () async {
      final fixture = _CoverManagerFixture();
      dio.httpClientAdapter = fixture.adapter;
      _coverPrivateFixture(dio);
      await signIn();
      final member = SchoolMembership.fromJson(_coverMember);
      final course = (await directory.myClasses(member)).single;
      final term = (await directory.assignedTimetableTerms(
        member,
        course,
      )).single;
      final slot = (await directory.assignedWeeklyTimetable(
        member,
        course,
        term,
      )).single;
      Future<StaffCoverAssignmentPage> browse() => directory.staffCoverDrafts(
        member,
        course,
        slot,
        DateTime.utc(2028, 2, 28),
        cancel: CancelToken(),
      );
      fixture.partial = true;
      await expectLater(
        browse(),
        failure(DirectoryFailureKind.invalidResponse),
      );
      fixture.partial = false;
      fixture.malformedPage = true;
      await expectLater(
        browse(),
        failure(DirectoryFailureKind.invalidResponse),
      );
      fixture.malformedPage = false;
      final page = await browse();
      fixture.canAssign =
          false; // Native independent-author refusal, not inferred from a client name.
      Future<ReviewedStaffCoverAssignment> prepare() =>
          directory.reviewStaffCoverDraft(
            member,
            course,
            slot,
            page,
            page.drafts.single,
            cancel: CancelToken(),
          );
      await expectLater(prepare(), failure(DirectoryFailureKind.forbidden));
      fixture.canAssign = true;
      final review = await prepare();
      fixture.recorded =
          true; // Another legitimate reviewer changed the exact stored revision.
      expect(
        await directory.assignReviewedStaffCover(
          member,
          course,
          slot,
          review,
          cancel: CancelToken(),
        ),
        StaffCoverWriteOutcome.notSent,
      );
      expect(fixture.adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
    },
  );

  testWidgets('refresh revalidates permission and removes old periods on 403', (
    tester,
  ) async {
    var revoked = false;
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        '/api/v1/me/schools' => (200, [staffMember]),
        myClassesPath => (200, [firstAssignment]),
        termsPath => (200, [earlyTerm]),
        firstTable => revoked ? (403, null) : (200, [mathematics]),
        _ => (404, null),
      },
    );
    await openTimetable(tester, adapter);
    await tester.tap(find.text('Early term'));
    await tester.pumpAndSettle();
    expect(find.text('Mathematics'), findsOneWidget);
    revoked = true;
    await tester.tap(find.text('Refresh timetable'));
    await tester.pumpAndSettle();
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.text('Mathematics'), findsNothing);
  });
}
