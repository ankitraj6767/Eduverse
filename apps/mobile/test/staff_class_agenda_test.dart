import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show
        AppLifecycleState,
        DatePickerDialog,
        MaterialLocalizations,
        Scrollable,
        Size,
        TextField;

import 'academic_browse_test.dart'
    show firstClass, firstClassesPath, firstYear, secondYear, yearsPath;
import 'workspace_directory_test.dart'
    show DirectoryAdapter, allowedSchool, failure;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _grants = ['academics.read', 'calendar.read', 'exams.read'];
const _memberPath = '/api/v1/me/schools';
const _day = '2028-03-01';
final _agenda = '$firstClassesPath/${firstClass['id']}/agenda';
String _id(int n) => '10f1dc71-9b52-439f-96cf-${n.toString().padLeft(12, '0')}';
const _title = 'Spring learning event';

Map<String, Object?> _member([List<String> grants = _grants]) => {
  ...allowedSchool,
  'permissions': grants,
};

Map<String, Object?> _event(
  int n, {
  String start = '2028-02-29',
  String end = _day,
  String kind = 'CLOSURE',
}) => {
  'id': _id(n),
  'title': _title,
  'kind': kind,
  'startsOn': start,
  'endsOn': end,
};

Map<String, Object?> _exam(
  int n, {
  String date = _day,
  String start = '10:00',
  String end = '11:00',
}) => {
  'id': _id(n),
  'title': _title,
  'examOn': date,
  'startsAt': start,
  'endsAt': end,
};

Map<String, Object?> _source(List<Object?> rows, {bool truncated = false}) => {
  'items': rows,
  'truncated': truncated,
};

Map<String, Object?> _result() => {
  'from': _day,
  'to': _day,
  'timezone': 'Asia/Kolkata',
  'calendar': _source([_event(1)]),
  'exams': _source([_exam(1)]),
};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  _memberPath => (200, [_member()]),
  yearsPath => (200, [firstYear, secondYear]),
  firstClassesPath => (200, [firstClass]),
  _ when r.path == _agenda => (200, _result()),
  _ => (404, null),
};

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

  Future<(AcademicYear, AcademicClass)> selected(
    SchoolMembership member,
  ) async {
    final year = (await directory.academicYears(member)).first;
    final course = (await directory.academicClasses(member, year)).single;
    return (year, course);
  }

  Future<StaffClassAgendaAccess> exact(SchoolMembership member) async {
    final (year, course) = await selected(member);
    return directory.staffClassAgendaAccess(member, year, course);
  }

  StaffClassAgendaRange oneDay(StaffClassAgendaAccess access) =>
      StaffClassAgendaRange.review(access, _day, _day)!;

  Future<void> tap(
    WidgetTester tester,
    String text, {
    bool settle = true,
  }) async {
    final visible = find.text(text).hitTestable();
    await tester.scrollUntilVisible(
      visible,
      130,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(visible);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> form(WidgetTester tester, DirectoryAdapter adapter) async {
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
    for (final label in [
      'Oak Grove',
      'Academic years and classes',
      'Year One',
      'Grade One',
      'Class agenda',
    ]) {
      await tap(tester, label);
    }
  }

  Future<void> range(
    WidgetTester tester, {
    String from = _day,
    String to = _day,
    bool settle = true,
  }) async {
    for (final (label, value) in [
      ('From school date', from),
      ('To school date', to),
    ]) {
      final input = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == label,
      );
      await tester.scrollUntilVisible(
        input.hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(input, value);
      await tester.pump();
    }
    await tap(tester, 'View exact class agenda', settle: settle);
  }

  Future<void> startDateLayout(
    WidgetTester tester,
    String from, {
    required String action,
  }) async {
    final input = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == 'From school date',
    );
    await tester.scrollUntilVisible(
      input.hitTestable(),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(input, from);
    await tester.pump();
    await tap(tester, action);
  }

  Future<void> week(WidgetTester tester, String from) => startDateLayout(
    tester,
    from,
    action: 'View up to 7 days from start date',
  );

  test('same title and UUID on independent sources are not merged', () async {
    final adapter = DirectoryAdapter(_standard);
    await signIn(adapter);
    final access = await exact(school);
    final agenda = await directory.staffClassAgenda(school, oneDay(access));
    expect(agenda.timezone, 'Asia/Kolkata');
    expect(agenda.calendar!.items.single.title, _title);
    expect(agenda.calendar!.items.single.closure, isTrue);
    expect(agenda.calendar!.items.single.start, DateTime.utc(2028, 2, 29));
    expect(agenda.exams!.items.single.title, _title);
    expect(agenda.exams!.items.single.startsAt, '10:00');
    expect(adapter.requests.map((r) => r.path), [
      yearsPath,
      firstClassesPath,
      _memberPath,
      _agenda,
      _memberPath,
    ]);
    final read = adapter.requests[3];
    expect(read.queryParameters, {'from': _day, 'to': _day});
    expect(read.method, 'GET');
    expect(read.data, isNull);
    expect(read.followRedirects, isFalse);
    expect(read.headers['Cache-Control'], 'no-store');
  });

  test('1–31 valid school dates only, with leap and year validation', () async {
    await signIn(DirectoryAdapter(_standard));
    final access = await exact(school);
    expect(
      StaffClassAgendaRange.review(access, '2028-02-29', '2028-03-30'),
      isNotNull,
    );
    for (final (from, to) in [
      ('2028-02-29', '2028-03-31'),
      ('2028-02-30', '2028-03-01'),
      ('2028-02-28', '2028-02-29'),
      ('2029-02-28', '2029-03-01'),
      ('2028-03-03', '2028-03-02'),
      ('2028-3-1', _day),
      ('2028-03-01T00:00Z', _day),
    ]) {
      expect(StaffClassAgendaRange.review(access, from, to), isNull);
    }
  });

  test(
    'only original academic selection in active local account and epoch can mint or use access',
    () async {
      final adapter = DirectoryAdapter(_standard);
      await signIn(adapter);
      final (year, course) = await selected(school);
      final replacement = (await directory.academicYears(school)).first;
      final otherYear = (await directory.academicYears(school)).last;
      final otherDirectory = SchoolDirectory(dio, session);
      for (final candidate in [replacement, otherYear]) {
        expect(
          () => directory.staffClassAgendaAccess(school, candidate, course),
          forbidden,
        );
      }
      expect(
        () => otherDirectory.staffClassAgendaAccess(school, year, course),
        forbidden,
      );
      for (final missing in [
        ['academics.read'],
        ['calendar.manage'],
        ['academics.read', 'lesson_plans.assigned'],
      ]) {
        expect(
          () => directory.staffClassAgendaAccess(
            SchoolMembership.fromJson(_member(missing)),
            year,
            course,
          ),
          forbidden,
        );
      }
      final access = directory.staffClassAgendaAccess(school, year, course);
      final stale = oneDay(access);
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      expect(
        () => directory.staffClassAgendaAccess(school, year, course),
        forbidden,
      );
      await expectLater(directory.staffClassAgenda(school, stale), forbidden);
      expect(adapter.requests.where((r) => r.path == _agenda), isEmpty);
    },
  );

  test(
    'fresh source revocation masks only that panel; empty is distinguishable from unavailable',
    () async {
      var proofs = 0;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _memberPath) {
          final grants = ++proofs == 1
              ? _grants
              : ['academics.read', 'exams.manage'];
          return (200, [_member(grants)]);
        }
        return r.path == _agenda
            ? (200, {..._result(), 'exams': _source([])})
            : _standard(r);
      });
      await signIn(adapter);
      final agenda = await directory.staffClassAgenda(
        school,
        oneDay(await exact(school)),
      );
      expect(agenda.calendar, isNull);
      expect(agenda.exams!.items, isEmpty);
      expect(agenda.exams!.truncated, isFalse);
      expect(proofs, 2);
    },
  );

  test(
    'revoked academic read discards entire response and removed source grants avoid lookup',
    () async {
      var loseEverything = false;
      var bodyRead = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _memberPath && bodyRead) {
          return (
            200,
            [
              _member(['calendar.read']),
            ],
          );
        }
        if (r.path == _memberPath && loseEverything) {
          return (
            200,
            [
              _member(['academics.read']),
            ],
          );
        }
        if (r.path == _agenda) bodyRead = true;
        return _standard(r);
      });
      await signIn(adapter);
      final requested = oneDay(await exact(school));
      await expectLater(
        directory.staffClassAgenda(school, requested),
        forbidden,
      );
      loseEverything = true;
      bodyRead = false;
      await expectLater(
        directory.staffClassAgenda(school, requested),
        forbidden,
      );
      expect(adapter.requests.where((r) => r.path == _agenda), hasLength(1));
    },
  );

  test(
    'authorize manage independently and client never accepts an ungranted source',
    () async {
      final manager = SchoolMembership.fromJson(
        _member(['academics.read', 'calendar.manage']),
      );
      final adapter = DirectoryAdapter((r) {
        if (r.path == _memberPath) {
          return (
            200,
            [
              _member(['academics.read', 'calendar.manage']),
            ],
          );
        }
        return _standard(r);
      });
      await signIn(adapter);
      final agenda = await directory.staffClassAgenda(
        manager,
        oneDay(await exact(manager)),
      );
      expect(agenda.calendar!.items, hasLength(1));
      expect(agenda.exams, isNull);
    },
  );

  test(
    'checks per-source order, duplicate identity, exact projection, dates and truncation',
    () async {
      Map<String, Object?> payload = _result();
      final adapter = DirectoryAdapter(
        (r) => r.path == _agenda ? (200, payload) : _standard(r),
      );
      await signIn(adapter);
      final requested = oneDay(await exact(school));
      for (final wrong in [
        {..._result(), 'classId': 'unnecessary'},
        {..._result(), 'timezone': 'Asia/Kolkata\nother'},
        {..._result(), 'from': '2028-02-29'},
        {..._result()}..remove('exams'),
        {
          ..._result(),
          'calendar': _source([_event(1), _event(1)]),
        },
        {
          ..._result(),
          'calendar': _source([_event(2), _event(1)]),
        },
        {
          ..._result(),
          'calendar': _source([_event(1, end: '2028-02-29')]),
        },
        {
          ..._result(),
          'calendar': _source([_event(1, kind: 'DRAFT')]),
        },
        {
          ..._result(),
          'calendar': _source([_event(1)], truncated: true),
        },
        {
          ..._result(),
          'exams': _source([_exam(1, date: '2028-03-02')]),
        },
        {
          ..._result(),
          'exams': _source([_exam(1, start: '24:00')]),
        },
        {
          ..._result(),
          'exams': _source([_exam(1, end: '10:00')]),
        },
        {
          ..._result(),
          'exams': _source([
            {..._exam(1), 'room': 'Removed'},
          ]),
        },
        {..._result(), 'exams': _source(List.generate(51, _exam))},
      ]) {
        payload = wrong;
        await expectLater(
          directory.staffClassAgenda(school, requested),
          invalid,
        );
      }
      payload = {
        ..._result(),
        'exams': _source(List.generate(50, _exam), truncated: true),
      };
      final agenda = await directory.staffClassAgenda(school, requested);
      expect(agenda.exams!.items, hasLength(50));
      expect(agenda.exams!.truncated, isTrue);
    },
  );

  testWidgets(
    'least-privilege agenda picker without roster works at narrow large text; source null differs from empty',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(
        (r) => r.path == _agenda
            ? (200, {..._result(), 'calendar': null, 'exams': _source([])})
            : _standard(r),
      );
      await form(tester, adapter);
      expect(adapter.requests.where((r) => r.path == _agenda), isEmpty);
      await range(tester);
      expect(find.text('Published class agenda'), findsOneWidget);
      expect(find.text('School time zone: Asia/Kolkata'), findsOneWidget);
      for (final label in [
        'Calendar unavailable for this class.',
        'No published exams in this date range.',
      ]) {
        await tester.scrollUntilVisible(
          find.text(label).hitTestable(),
          100,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(find.text('Class roster'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path.endsWith('/students')),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'opens a school week by day from one chosen start, with one bounded civil read',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(690, 1080));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(
        (r) => r.path == _agenda
            ? (
                200,
                {
                  ..._result(),
                  'from': '2028-02-29',
                  'to': '2028-03-06',
                  'calendar': _source([
                    {
                      ..._event(1, start: '2028-02-29', end: '2028-02-29'),
                      'title': 'Synthetic one-day event',
                    },
                    {
                      ..._event(2, start: '2028-03-04', end: '2028-03-08'),
                      'title': 'Synthetic multi-day closure',
                    },
                  ]),
                  'exams': _source([
                    {..._exam(1), 'title': 'Synthetic Wednesday exam'},
                  ]),
                },
              )
            : _standard(r),
      );
      await form(tester, adapter);
      expect(adapter.requests.where((r) => r.path == _agenda), isEmpty);
      await week(tester, '2029-03-01');
      expect(
        find.text(
          'Enter a valid YYYY-MM-DD start date within this academic year.',
        ),
        findsOneWidget,
      );
      expect(adapter.requests.where((r) => r.path == _agenda), isEmpty);

      await week(tester, '2028-02-29');
      final header = find.text('Published class agenda by day');
      expect(header, findsOneWidget);
      final local = MaterialLocalizations.of(tester.element(header));
      final clippedStart = local.formatFullDate(DateTime.utc(2028, 3, 4));
      final clippedEnd = local.formatFullDate(DateTime.utc(2028, 3, 6));
      expect(find.text('School time zone: Asia/Kolkata'), findsOneWidget);
      expect(find.text('Synthetic multi-day closure'), findsOneWidget);
      expect(
        find.text('Closure · $clippedStart to $clippedEnd in this view'),
        findsOneWidget,
      );
      expect(
        find.text(local.formatFullDate(DateTime.utc(2028, 2, 29))),
        findsOneWidget,
      );
      expect(find.text('Synthetic one-day event'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Exam · 10:00 to 11:00 (school wall time)').hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Synthetic Wednesday exam'), findsOneWidget);
      await tester.scrollUntilVisible(
        find
            .text('No published entries from these sources.')
            .first
            .hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.scrollUntilVisible(
        find.text(clippedEnd).hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.text('A multi-day calendar entry shown above spans this date.'),
        findsWidgets,
      );
      expect(
        find.text(local.formatFullDate(DateTime.utc(2028, 3, 7))),
        findsNothing,
      );

      await tester.drag(find.byType(Scrollable).first, const Offset(0, 2000));
      await tester.pumpAndSettle();
      await tap(tester, 'Change school date range');
      expect(find.text('2028-02-29'), findsOneWidget);
      expect(find.text('View exact class agenda'), findsOneWidget);
      expect(
        adapter.requests.where((r) => r.path == _agenda).single.queryParameters,
        {'from': '2028-02-29', 'to': '2028-03-06'},
      );
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(
        adapter.requests.where((r) => r.path.endsWith('/students')),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'date pickers confirm civil dates without fetching until review',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(690, 1080));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(
        (r) => r.path == _agenda
            ? (
                200,
                {
                  ..._result(),
                  'from': '2029-02-26',
                  'to': '2029-02-28',
                  'calendar': _source([]),
                  'exams': _source([]),
                },
              )
            : _standard(r),
      );
      await form(tester, adapter);
      final fromField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'From school date',
      );
      await tester.scrollUntilVisible(
        fromField.hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(fromField, '2029-02-27');
      await tester.pump();
      final startPicker = find.byTooltip('Pick start school date');
      await tester.tap(startPicker);
      await tester.pumpAndSettle();
      final dialog = tester.widget<DatePickerDialog>(
        find.byType(DatePickerDialog),
      );
      expect(dialog.initialDate, DateTime(2029, 2, 27));
      expect(dialog.lastDate, DateTime(2029, 2, 28));
      await tester.tap(find.text('26'));
      await tester.tap(
        find.textContaining(RegExp(r'^cancel$', caseSensitive: false)),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(fromField).controller!.text,
        '2029-02-27',
      );

      await tester.tap(startPicker);
      await tester.pumpAndSettle();
      await tester.tap(find.text('26'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(fromField).controller!.text,
        '2029-02-26',
      );

      final endPicker = find.byTooltip('Pick end school date');
      await tester.scrollUntilVisible(
        endPicker.hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      final toField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'To school date',
      );
      await tester.enterText(toField, '2029-02-27');
      await tester.pump();
      await tester.tap(endPicker);
      await tester.pumpAndSettle();
      await tester.tap(find.text('28'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(adapter.requests.where((r) => r.path == _agenda), isEmpty);

      await tap(tester, 'View exact class agenda');
      expect(find.text('Published class agenda'), findsOneWidget);
      final read = adapter.requests.where((r) => r.path == _agenda).single;
      expect(read.method, 'GET');
      expect(read.queryParameters, {'from': '2029-02-26', 'to': '2029-02-28'});
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('sign-out removes an open agenda date picker without fetching', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(690, 1080));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final adapter = DirectoryAdapter(_standard);
    await form(tester, adapter);
    final picker = find.byTooltip('Pick start school date');
    await tester.scrollUntilVisible(
      picker.hitTestable(),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(picker);
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);

    await session.signOut();
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsNothing);
    expect(adapter.requests.where((r) => r.path == _agenda), isEmpty);
    expect(tester.takeException(), isNull);
  });

  for (final (action, from, to) in [
    ('View start date only', '2029-02-28', '2029-02-28'),
    ('View up to 7 days from start date', '2029-02-26', '2029-02-28'),
  ]) {
    testWidgets('$action stays in the selected class and academic year', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(690, 1080));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(
        (r) => r.path == _agenda
            ? (
                200,
                {
                  ..._result(),
                  'from': from,
                  'to': to,
                  'calendar': _source([]),
                  'exams': _source([]),
                },
              )
            : _standard(r),
      );
      await form(tester, adapter);
      expect(adapter.requests.where((r) => r.path == _agenda), isEmpty);
      await startDateLayout(tester, from, action: action);
      final header = find.text('Published class agenda by day');
      final local = MaterialLocalizations.of(tester.element(header));
      expect(
        find.text(local.formatFullDate(DateTime.utc(2029, 2, 28))),
        findsOneWidget,
      );
      expect(
        find.text(local.formatFullDate(DateTime.utc(2029, 3, 1))),
        findsNothing,
      );
      expect(
        find.text('No published entries from these sources.'),
        findsWidgets,
      );
      final read = adapter.requests.where((r) => r.path == _agenda).single;
      expect(read.queryParameters, {'from': from, 'to': to});
      expect(read.method, 'GET');
      expect(read.data, isNull);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  for (final truncated in [false, true]) {
    testWidgets(
      'school week never claims a free day with ${truncated ? 'limited' : 'unavailable'} coverage',
      (tester) async {
        final adapter = DirectoryAdapter(
          (r) => r.path == _agenda
              ? (
                  200,
                  {
                    ..._result(),
                    'from': '2028-02-29',
                    'to': '2028-03-06',
                    'calendar': truncated ? _source([]) : null,
                    'exams': truncated
                        ? _source(
                            List.generate(
                              50,
                              (i) => _exam(i, date: '2028-03-06'),
                            ),
                            truncated: true,
                          )
                        : _source([]),
                  },
                )
              : _standard(r),
        );
        await form(tester, adapter);
        await week(tester, '2028-02-29');
        await tester.scrollUntilVisible(
          find
              .text('No entries shown; source coverage is incomplete.')
              .first
              .hitTestable(),
          100,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.text('No published entries from these sources.'),
          findsNothing,
        );
        expect(adapter.requests.where((r) => r.path == _agenda), hasLength(1));
      },
    );
  }

  testWidgets(
    'app lock cancels exact request and suppresses late private payload',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _agenda ? pending.future : _standard(r),
      );
      await form(tester, adapter);
      await range(tester, settle: false);
      for (var i = 0; i < 25 && adapter.requests.last.path != _agenda; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final old = adapter.requests.last;
      expect(old.path, _agenda);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _result()));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(_title), findsNothing);
      expect(find.text('Published class agenda'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _agenda), hasLength(1));
    },
  );
}
