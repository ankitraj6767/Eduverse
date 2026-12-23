import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show
        AppLifecycleState,
        FilledButton,
        LinearProgressIndicator,
        Focus,
        Scrollable,
        Semantics,
        Size,
        TextField;

import 'assigned_classes_test.dart'
    show firstAssignment, membershipPath, myClassesPath, staffMember;
import 'assigned_timetable_test.dart'
    show earlyTerm, firstTable, laterTerm, mathematics, nextTable, termsPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _grant = 'lesson_plans.assigned';
final _member = {
  ...staffMember,
  'permissions': [_grant],
};
const _day = '2028-02-28';
final _planPath = '$firstTable/${mathematics['id']}/lesson-plans/$_day';
final _context = '$_planPath/context';
const _snapshot = '10274131-70d2-43c0-9c66-384276b91c25';
const _objective = 'Compare equivalent geometric models.';
const _activities = ['Draw two equivalent models.', 'Explain one difference.'];
Map<String, Object?> _review({bool closed = false}) => {
  'lessonOn': _day,
  'startsAt': mathematics['startsAt'],
  'endsAt': mathematics['endsAt'],
  'timezone': 'Asia/Kolkata',
  'schoolToday': '2028-03-01',
  'classLabel': firstAssignment['label'],
  'subjectLabel': mathematics['subjectLabel'],
  'closed': closed,
  'canDraft': false,
};
Map<String, Object?> _plan({String? wrap = 'Summarise the comparison.'}) => {
  'snapshotId': _snapshot,
  'revision': 3,
  'lessonOn': _day,
  'plannedTimezone': 'Asia/Kathmandu',
  'objective': _objective,
  'activities': _activities,
  'wrapUp': wrap,
};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [_member]),
  myClassesPath => (200, [firstAssignment]),
  termsPath => (200, [earlyTerm, laterTerm]),
  firstTable || nextTable => (200, [mathematics]),
  _ when r.path == _context => (200, _review()),
  _ when r.path == _planPath => (200, _plan()),
  _ => (404, null),
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_member);
  final forbidden = failure(DirectoryFailureKind.forbidden);
  final invalid = failure(DirectoryFailureKind.invalidResponse);
  final invalidDate = failure(DirectoryFailureKind.invalidDate);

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

  Future<(AssignedClass, List<AssignedTimetableTerm>, TimetablePeriod)> basis(
    SchoolMembership site,
  ) async {
    final assigned = (await directory.myClasses(site)).single;
    final terms = await directory.assignedTimetableTerms(site, assigned);
    final slot = (await directory.assignedWeeklyTimetable(
      site,
      assigned,
      terms.first,
    )).single;
    return (assigned, terms, slot);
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

  Future<void> open(
    WidgetTester tester,
    DirectoryAdapter adapter, {
    bool choose = true,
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
    for (final label in [
      'My classes',
      'My assigned Grade One',
      'Weekly timetable',
      'Early term',
    ]) {
      await tap(tester, label);
    }
    if (choose) await tap(tester, 'Check own lesson plan');
  }

  Future<void> dateEntry(
    WidgetTester tester,
    String date, {
    bool settle = true,
    double step = 120,
  }) async {
    final input = find.byType(TextField);
    await tester.scrollUntilVisible(
      input.hitTestable(),
      step,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(input, date);
    await tap(tester, 'View the exact dated plan', settle: settle);
  }

  Future<void> chooseWeeklyDay(WidgetTester tester, String value) async {
    await tap(tester, 'Choose date for weekly plan');
    final field = find.byType(TextField);
    await tester.scrollUntilVisible(
      field.hitTestable(),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(field, value);
    await tap(tester, 'Show weekly plan for date');
  }

  testWidgets('original draft entry fails closed without native marker, then checks exact authority',
      (tester) async {
    var marker = false;
    dio.interceptors.add(InterceptorsWrapper(onResponse: (r, h) {
      r.headers.set('Cache-Control', 'no-store');
      if (marker && r.requestOptions.path == _context) {
        r.headers.set('X-Eduverse-Lesson-Write-Scope', 'original-v1');
      }
      h.next(r);
    }));
    final adapter = DirectoryAdapter((r) {
      expect(r.method, 'GET');
      if (r.path == _context) {
        return (200, {..._review(), 'schoolToday': '2028-02-21', 'canDraft': true});
      }
      if (r.path == _planPath) {
        return (200, {..._plan(), 'plannedTimezone': 'Asia/Kolkata'});
      }
      return _standard(r);
    });
    await open(tester, adapter);
    await dateEntry(tester, _day);
    await tap(tester, 'Review original assigned draft authority');
    expect(find.byType(TextField), findsNothing);
    final before = adapter.requests.length;
    // Stream rejection cancels the unconsumed Dio response. Start this
    // asynchronous transport in the real event loop rather than spinning
    // simulated frames while an indeterminate progress indicator is active.
    Future<void> checkAuthority(Finder outcome) async {
      final action = find.text('Check exact current draft authority');
      await tester.scrollUntilVisible(action, 120,
        scrollable: find.byType(Scrollable).first);
      await tester.pump();
      expect(action.hitTestable(), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(action.hitTestable());
      });
      for (var attempt = 0; attempt < 100; attempt++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        });
        await tester.pump();
        if (outcome.evaluate().isNotEmpty) break;
      }
      expect(outcome, findsWidgets);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    }
    final denied = find.textContaining('Exact current draft authority could not be verified');
    await checkAuthority(denied);
    expect(find.byType(TextField), findsNothing);
    final oldTrace = adapter.requests.skip(before).toList();
    expect(oldTrace.where((r) => r.path == _context), hasLength(1));
    expect(oldTrace.where((r) => r.path == _planPath), isEmpty);
    expect(oldTrace.singleWhere((r) => r.path == _context).queryParameters,
      {'originalAssignmentOnly': 'true'});
    marker = true;
    final markedBefore = adapter.requests.length;
    final editor = find.byType(TextField);
    await checkAuthority(find.text('Current draft revision: 3'));
    expect(denied, findsNothing);
    final markedTrace = adapter.requests.skip(markedBefore).where(
      (r) => r.path == _context || r.path == _planPath);
    expect(markedTrace.map((r) => r.path), [_context, _planPath, _context]);
    expect(markedTrace.map((r) => r.queryParameters),
      everyElement({'originalAssignmentOnly': 'true'}));
    await tester.scrollUntilVisible(editor.first, 120,
      scrollable: find.byType(Scrollable).first);
    await tester.pump();
    expect(editor, findsWidgets);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

  const datedAction = 'Check own lesson plan for this date';

  testWidgets(
    'dated weekly period prefills the own plan and returns to the exact weekly filter',
    (tester) async {
      final adapter = DirectoryAdapter(_standard);
      await open(tester, adapter, choose: false);
      await chooseWeeklyDay(tester, _day);
      expect(find.text('Early term weekly plan'), findsOneWidget);
      expect(
        find.textContaining('Only the weekly pattern is shown.'),
        findsOneWidget,
      );
      expect(find.text('Mathematics'), findsOneWidget);
      expect(find.text(datedAction), findsOneWidget);
      final beforePreview = adapter.requests.length;

      await tap(tester, datedAction);
      final field = find.byType(TextField);
      expect(tester.widget<TextField>(field).controller!.text, _day);
      expect(adapter.requests, hasLength(beforePreview));
      expect(
        find.textContaining('Cover does not grant access.'),
        findsOneWidget,
      );
      await tap(tester, 'View the exact dated plan');

      final exact = adapter.requests.skip(beforePreview).toList();
      expect(exact.map((r) => r.path), [_context, _planPath, _context]);
      expect(
        exact.map((r) => r.queryParameters),
        everyElement({'originalAssignmentOnly': 'true'}),
      );
      expect(exact.every((r) => r.method == 'GET'), isTrue);
      expect(find.text('Private lesson plan'), findsOneWidget);

      // Existing Back from the report output returns to its no-read review
      // first. The next Back retains the original date filter, not the week.
      final beforeBack = adapter.requests.length;
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('View the exact dated plan'), findsOneWidget);
      expect(adapter.requests, hasLength(beforeBack));
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Early term weekly plan'), findsOneWidget);
      expect(find.text('Early term weekly timetable'), findsNothing);
      expect(find.text(datedAction), findsOneWidget);
      expect(adapter.requests.skip(beforeBack).map((r) => r.path), [
        myClassesPath,
        firstTable,
        myClassesPath,
      ]);
    },
  );

  testWidgets(
    'dated weekly filter cannot turn original-context denial into a plan',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _context ? (403, null) : _standard(r),
      );
      await open(tester, adapter, choose: false);
      await chooseWeeklyDay(tester, _day);
      final before = adapter.requests.length;
      await tap(tester, datedAction);
      expect(adapter.requests, hasLength(before));
      await tap(tester, 'View the exact dated plan');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text(_objective), findsNothing);
      final trace = adapter.requests.skip(before).toList();
      expect(trace.map((r) => r.path), [_context]);
      expect(trace.single.queryParameters, {'originalAssignmentOnly': 'true'});
      expect(trace.single.method, 'GET');
    },
  );

  testWidgets('an ambiguous weekly date gives no dated lesson action or read', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(_standard);
    await open(tester, adapter, choose: false);
    final before = adapter.requests.length;
    await chooseWeeklyDay(tester, '2028-02-30');
    expect(
      find.text('Enter a real date within this timetable term.'),
      findsOneWidget,
    );
    expect(find.text(datedAction), findsNothing);
    expect(adapter.requests, hasLength(before));
  });

  testWidgets(
    'the dated weekly view does not grant an ordinary reader plan access',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == membershipPath ? (200, [staffMember]) : _standard(r),
      );
      await open(tester, adapter, choose: false);
      await chooseWeeklyDay(tester, _day);
      expect(find.text('Early term weekly plan'), findsOneWidget);
      expect(find.text(datedAction), findsNothing);
      expect(
        adapter.requests.any((r) => r.path.contains('/lesson-plans/')),
        isFalse,
      );
    },
  );

  test(
    'old closed context is readable under exact original opt-in on all three requests',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _context ? (200, _review(closed: true)) : _standard(r),
      );
      await signIn(adapter);
      final (assigned, terms, slot) = await basis(school);
      final date = AssignedLessonDate.review(terms.first, slot, _day)!;
      final view = await directory.assignedLessonPlan(school, assigned, date);
      expect(view.closed, isTrue);
      expect(view.schoolTimezone, 'Asia/Kolkata');
      expect(view.plan!.plannedTimezone, 'Asia/Kathmandu');
      expect(view.plan!.objective, _objective);
      expect(view.plan!.activities, _activities);
      expect(adapter.requests.map((r) => r.path), [
        myClassesPath,
        termsPath,
        firstTable,
        _context,
        _planPath,
        _context,
      ]);
      for (final r in adapter.requests.skip(3)) {
        expect(r.method, 'GET');
        expect(r.queryParameters, {'originalAssignmentOnly': 'true'});
        expect(r.data, isNull);
        expect(r.followRedirects, isFalse);
        expect(r.headers['Cache-Control'], 'no-store');
      }
    },
  );

  test(
    'context drift drops plan until a stable retry, including a closed day',
    () async {
      var before = _review();
      var after = _review(closed: true);
      var checks = 0;
      final adapter = DirectoryAdapter((r) {
        if (r.path != _context) return _standard(r);
        return (200, checks++ % 2 == 0 ? before : after);
      });
      await signIn(adapter);
      final (assigned, terms, slot) = await basis(school);
      final date = AssignedLessonDate.review(terms.first, slot, _day)!;

      await expectLater(
        directory.assignedLessonPlan(school, assigned, date),
        failure(DirectoryFailureKind.unavailable),
      );
      after = {..._review(), 'timezone': 'Asia/Kathmandu'};
      await expectLater(
        directory.assignedLessonPlan(school, assigned, date),
        failure(DirectoryFailureKind.unavailable),
      );
      before = _review(closed: true);
      after = _review(closed: true);
      final stable = await directory.assignedLessonPlan(school, assigned, date);
      expect(stable.closed, isTrue);
      expect(stable.plan?.plannedTimezone, 'Asia/Kathmandu');
      expect(
        adapter.requests.skip(3).map((r) => (r.method, r.path)),
        List.generate(
          3,
          (_) => [('GET', _context), ('GET', _planPath), ('GET', _context)],
        ).expand((round) => round),
      );
    },
  );

  test(
    'wrong day or term, different authority or epoch and absent assigned grant never call lesson path',
    () async {
      final adapter = DirectoryAdapter(_standard);
      await signIn(adapter);
      final (assigned, terms, period) = await basis(school);
      final current = AssignedLessonDate.review(terms.first, period, _day)!;
      expect(AssignedLessonDate.review(terms.last, period, _day), isNull);
      expect(
        AssignedLessonDate.review(terms.first, period, '2028-03-06'),
        isNull,
      );
      expect(
        AssignedLessonDate.review(terms.first, period, '2028-02-29'),
        isNull,
      );
      expect(AssignedLessonDate.review(terms.first, period, 'Monday'), isNull);
      expect(
        AssignedLessonDate.review(terms.first, period, '${_day}T00:00:00Z'),
        isNull,
      );
      expect(
        AssignedLessonDate.review(terms.first, period, '2028-02-30'),
        isNull,
      );
      final missing = SchoolMembership.fromJson({
        ...staffMember,
        'permissions': ['academics.read', 'lesson_plans.read'],
      });
      await expectLater(
        directory.assignedLessonPlan(missing, assigned, current),
        forbidden,
      );
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).assignedLessonPlan(school, assigned, current),
        forbidden,
      );
      session.suspendProtectedReads();
      await expectLater(
        directory.assignedLessonPlan(school, assigned, current),
        forbidden,
      );
      expect(
        adapter.requests.where((r) => r.path.contains('lesson-plans')),
        isEmpty,
      );
    },
  );

  test(
    'dual broad role does not fall back after original context denies',
    () async {
      final school = SchoolMembership.fromJson({
        ...staffMember,
        'permissions': [_grant, 'academics.read', 'lesson_plans.read'],
      });
      final adapter = DirectoryAdapter(
        (r) =>
            r.path == _context &&
                r.queryParameters['originalAssignmentOnly'] == 'true'
            ? (404, null)
            : _standard(r),
      );
      await signIn(adapter);
      final (assigned, terms, period) = await basis(school);
      final date = AssignedLessonDate.review(terms.first, period, _day)!;
      await expectLater(
        directory.assignedLessonPlan(school, assigned, date),
        forbidden,
      );
      expect(adapter.requests.skip(3).map((r) => r.path), [_context]);
      expect(adapter.requests.last.queryParameters, {
        'originalAssignmentOnly': 'true',
      });
    },
  );

  test(
    'contexts with mismatched weekday/time/labels or bad occurrence stop before plan',
    () async {
      await signIn(DirectoryAdapter(_standard));
      final (assigned, terms, period) = await basis(school);
      final date = AssignedLessonDate.review(terms.first, period, _day)!;
      for (final row in [
        {..._review(), 'lessonOn': '2028-02-29'},
        {..._review(), 'startsAt': '09:01'},
        {..._review(), 'subjectLabel': 'Another period'},
      ]) {
        final adapter = DirectoryAdapter(
          (r) => r.path == _context ? (200, row) : _standard(r),
        );
        dio.httpClientAdapter = adapter;
        await expectLater(
          directory.assignedLessonPlan(school, assigned, date),
          forbidden,
        );
        expect(adapter.requests.map((r) => r.path), [_context]);
      }
      final malformed = DirectoryAdapter(
        (r) => r.path == _context ? (400, null) : _standard(r),
      );
      dio.httpClientAdapter = malformed;
      await expectLater(
        directory.assignedLessonPlan(school, assigned, date),
        invalidDate,
      );
      expect(malformed.requests.map((r) => r.path), [_context]);
    },
  );

  test(
    'plain exact snapshot decoder rejects identity, markup, links and wrong privacy/date shape',
    () async {
      await signIn(DirectoryAdapter(_standard));
      final (assigned, terms, period) = await basis(school);
      final date = AssignedLessonDate.review(terms.first, period, _day)!;
      for (final row in [
        {..._plan(), 'teacherSubject': 'should never be present'},
        {..._plan(), 'lessonOn': '2028-02-29'},
        {..._plan(), 'revision': -1},
        {..._plan(), 'objective': '<b>heading</b>'},
        {
          ..._plan(),
          'activities': ['Open sample.example'],
        },
        {
          ..._plan(),
          'activities': ['Call tel:123'],
        },
        {..._plan(), 'wrapUp': '\u202e changed'},
        {..._plan(), 'wrapUp': 'x' * 241},
        {..._plan(), 'plannedTimezone': 'Malformed zone'},
        {..._plan(), 'activities': []},
        {..._plan()}..remove('wrapUp'),
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _planPath ? (200, row) : _standard(r),
        );
        await expectLater(
          directory.assignedLessonPlan(school, assigned, date),
          invalid,
        );
      }
    },
  );

  testWidgets(
    'existing timetable needs grant and explicit correct school day; historical detail has no actions',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(_standard);
      await open(tester, adapter);
      expect(
        adapter.requests.where((r) => r.path.contains('lesson-plans')),
        isEmpty,
      );
      await dateEntry(tester, '2028-02-29');
      expect(
        find.textContaining('date on Monday in this term'),
        findsOneWidget,
      );
      expect(
        adapter.requests.where((r) => r.path.contains('lesson-plans')),
        isEmpty,
      );
      await dateEntry(tester, _day, step: -120);
      expect(find.textContaining('Planning record only'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('2. ${_activities.last}').hitTestable(),
        90,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('2. ${_activities.last}'), findsOneWidget);
      expect(find.text(_snapshot), findsNothing);
      expect(find.text('Mark taught'), findsNothing);
      expect(find.text('Save draft'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'choosing a school date focuses the review button without reading until Enter',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final adapter = DirectoryAdapter(_standard);
      await open(tester, adapter);
      final before = adapter.requests.length;
      await tap(tester, 'Browse matching school dates');
      await tap(tester, 'Close date choices');
      const announced = 'Selected school date: Monday, February 28, 2028.';
      expect(find.text(announced), findsNothing);
      expect(adapter.requests, hasLength(before));

      await tap(tester, 'Browse matching school dates');
      await tap(tester, 'Use Monday, February 28, 2028');
      final review = find.widgetWithText(
        FilledButton,
        'View the exact dated plan',
      );
      expect(review.hitTestable(), findsOneWidget);
      final reviewFocus = Focus.of(
        tester.element(find.text('View the exact dated plan')),
      ).hasPrimaryFocus;
      final status = find.text(announced);
      final announcedInLiveRegion = find
          .ancestor(
            of: status,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Semantics && widget.properties.liveRegion == true,
            ),
          )
          .evaluate()
          .isNotEmpty;
      expect(adapter.requests, hasLength(before));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Private lesson plan'), findsOneWidget);
      expect(reviewFocus, isTrue);
      expect(announcedInLiveRegion, isTrue);
      expect(find.text(announced), findsNothing);
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _context,
        _planPath,
        _context,
      ]);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'date choices fill the exact school day but never request a plan on their own',
    (tester) async {
      final adapter = DirectoryAdapter(_standard);
      await open(tester, adapter);
      final before = adapter.requests.length;
      await tap(tester, 'Browse matching school dates');
      expect(find.text('Matching dates 1 to 1 of 1.'), findsOneWidget);
      expect(find.text('Later matching dates'), findsNothing);
      expect(adapter.requests, hasLength(before));
      await tap(tester, 'Use Monday, February 28, 2028');

      final input = find.byType(TextField);
      await tester.scrollUntilVisible(
        input.hitTestable(),
        -125,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.widget<TextField>(input).controller!.text, _day);
      expect(adapter.requests, hasLength(before));
      await tap(tester, 'View the exact dated plan');
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _context,
        _planPath,
        _context,
      ]);
      expect(find.text('Private lesson plan'), findsOneWidget);
    },
  );

  testWidgets(
    'reader without original-assigned grant sees normal timetable only',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == membershipPath ? (200, [staffMember]) : _standard(r),
      );
      await open(tester, adapter, choose: false);
      expect(find.text('Mathematics'), findsOneWidget);
      expect(find.text('Check own lesson plan'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path.contains('lesson-plans')),
        isEmpty,
      );
    },
  );

  testWidgets(
    'revoked original scope on refresh clears older plan without broad lookup',
    (tester) async {
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == _context && revoked ? (404, null) : _standard(r),
      );
      await open(tester, adapter);
      await dateEntry(tester, _day);
      expect(find.text(_objective), findsOneWidget);
      revoked = true;
      await tap(tester, 'Refresh exact plan');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text(_objective), findsNothing);
      expect(adapter.requests.where((r) => r.path == _planPath), hasLength(1));
      expect(adapter.requests.last.queryParameters, {
        'originalAssignmentOnly': 'true',
      });
    },
  );

  testWidgets(
    'lock cancels in-flight exact plan and never restores sensitive text',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _planPath ? pending.future : _standard(r),
      );
      await open(tester, adapter);
      await dateEntry(tester, _day, settle: false);
      for (var i = 0; i < 25 && adapter.requests.last.path != _planPath; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final old = adapter.requests.last;
      expect(old.path, _planPath);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _plan()));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(_objective), findsNothing);
      expect(find.text('View the exact dated plan'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _planPath), hasLength(1));
    },
  );
  test(
    'missing plan is empty only until final original assignment reproof still succeeds',
    () async {
      var denyAfterRead = false;
      var fetched = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _planPath) {
          fetched = true;
          return (404, null);
        }
        if (r.path == _context && fetched && denyAfterRead) return (404, null);
        return _standard(r);
      });
      await signIn(adapter);
      final (assigned, terms, period) = await basis(school);
      final date = AssignedLessonDate.review(terms.first, period, _day)!;
      final empty = await directory.assignedLessonPlan(school, assigned, date);
      expect(empty.plan, isNull);
      denyAfterRead = true;
      fetched = false;
      await expectLater(
        directory.assignedLessonPlan(school, assigned, date),
        forbidden,
      );
      expect(adapter.requests.last.queryParameters, {
        'originalAssignmentOnly': 'true',
      });
    },
  );
}
