import 'dart:async';
import 'dart:ui' show AppLifecycleState;
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable;
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstYear, firstClass, yearsPath, firstClassesPath;
import 'assigned_timetable_test.dart' show mathematics, firstTermId, termsPath, firstTable;
import 'workspace_directory_test.dart' show DirectoryAdapter, allowedSchool, failure;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

final _manager = {...allowedSchool, 'permissions': ['academics.read', 'academics.manage']};
const _term = {
  'id': firstTermId, 'label': 'Selected term',
  'startsOn': '2028-02-29', 'endsOn': '2028-03-07',
};
final _period = {...mathematics, 'weekday': 2};

void main() {
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter adapter;
  var managers = <Map<String, Object>>[];
  Object? terms, periods;
  Completer<(int,Object?)>? held;
  Completer<void>? started;
  final school = SchoolMembership.fromJson(_manager);
  setUp(() async {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    directory = SchoolDirectory(dio, session);
    managers = [_manager];
    terms = [_term];
    periods = [_period];
    held = null;
    started = null;
    adapter = DirectoryAdapter((r) {
      if (r.path == firstTable && held != null) {
        started?.complete();
        return held!.future;
      }
      return switch (r.path) {
        '/api/v1/me/schools' => (200, managers),
        yearsPath => (200, [firstYear]),
        firstClassesPath => (200, [firstClass]),
        termsPath => (200, terms),
        firstTable => (200, periods),
        _ => (404, null),
      };
    });
    dio.httpClientAdapter = adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse: (response, handler) {
      response.headers.set('Cache-Control', 'no-store');
      handler.next(response);
    }));
    await session.restore();
    await session.signIn();
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });
  Future<ManagedTimetableTerm> selected() async {
    final year = (await directory.managedTimetableYears(school, cancel: CancelToken())).single;
    final course = (await directory.managedTimetableClasses(school, year, cancel: CancelToken())).single;
    return (await directory.managedTimetableTerms(school, year, course, cancel: CancelToken())).single;
  }

  test('exact deliberate scoped catalogue and recorded periods, no writes or identity discovery', () async {
    final term = await selected();
    expect(term.startsOn, DateTime.utc(2028, 2, 29));
    expect(term.endsOn, DateTime.utc(2028, 3, 7));
    expect(adapter.requests.where((r) => r.path == firstTable), isEmpty);
    final rows = await directory.managedTimetablePeriods(school, term, cancel: CancelToken());
    expect(rows.single, (subjectCode: 'MATH1', subjectLabel: 'Mathematics', weekday: 2,
      startsAt: '09:00', endsAt: '09:45', room: 'R-12'));
    expect(adapter.requests.where((r) => r.path != '/api/v1/me/schools').map((r) => r.path),
      [yearsPath, firstClassesPath, termsPath, firstTable]);
    expect(adapter.requests.where((r) => r.path == '/api/v1/me/schools'), hasLength(8));
    for (final r in adapter.requests) {
      expect(r.method, 'GET');
      expect(r.queryParameters, isEmpty);
      expect(r.data, isNull);
      expect(r.headers['Authorization'], 'Bearer access-initial');
      expect(r.followRedirects, isFalse);
    }
    periods = [];
    expect(await directory.managedTimetablePeriods(school, term, cancel: CancelToken()), isEmpty);
  });

  test('requires current both grants, exact unique school, and relock invalidates held selection', () async {
    final term = await selected();
    final before = adapter.requests.length;
    final readOnly = SchoolMembership.fromJson({..._manager, 'permissions': ['academics.read']});
    await expectLater(directory.managedTimetablePeriods(readOnly, term, cancel: CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(adapter.requests.length, before);
    managers = [_manager, _manager];
    await expectLater(directory.managedTimetablePeriods(school, term, cancel: CancelToken()),
      failure(DirectoryFailureKind.invalidResponse));
    expect(adapter.requests.where((r) => r.path == firstTable), isEmpty);
    managers = [_manager];
    session.suspendProtectedReads();
    await expectLater(directory.managedTimetablePeriods(school, term, cancel: CancelToken()),
      throwsA(isA<DirectoryFailure>()));
    expect(adapter.requests.where((r) => r.path == firstTable), isEmpty);
  });

  test('grant loss after exact list dispatch discards response, no fallback', () async {
    final term = await selected();
    held = Completer<(int,Object?)>();
    started = Completer<void>();
    final outcome = expectLater(
      directory.managedTimetablePeriods(school, term, cancel: CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    await started!.future;
    managers = [{..._manager, 'permissions': ['academics.read']}];
    held!.complete((200, [_period]));
    await outcome;
    expect(adapter.requests.where((r) => r.path == firstTable), hasLength(1));
  });

  test('rejects cap, duplicate id, unknown teacher field, invalid weekday, reversed times and wrong order', () async {
    final term = await selected();
    final second = {..._period, 'id':'335d2c0e-65e7-4388-bfcd-1764479bcba5',
      'startsAt':'08:00','endsAt':'08:45'};
    for (final invalid in [
      List.generate(500, (i) => {..._period,
        'id': '29c75a92-959c-4f9b-ac30-${i.toString().padLeft(12, '0')}'}),
      [_period, _period],
      [{..._period, 'teacherSubject':'not-allowed'}],
      [{..._period, 'weekday':8}],
      [{..._period, 'endsAt':'08:00'}],
      [_period, second],
      [{..._period, 'room':null,'subjectLabel':'bad\u0000'}],
    ]) {
      periods = invalid;
      await expectLater(directory.managedTimetablePeriods(school, term, cancel: CancelToken()),
        failure(DirectoryFailureKind.invalidResponse));
    }
  });

  test('one-day term permits only its actual ISO weekday and term cannot leave year', () async {
    terms = [{..._term,'startsOn':'2028-02-28'}];
    await expectLater(selected(), failure(DirectoryFailureKind.invalidResponse));
    terms = [{..._term,'endsOn':'2028-02-29'}];
    final term = await selected();
    periods = [{..._period,'weekday':1}];
    await expectLater(directory.managedTimetablePeriods(school, term, cancel: CancelToken()),
      failure(DirectoryFailureKind.invalidResponse));
    periods = [{..._period,'room':null}];
    expect((await directory.managedTimetablePeriods(school, term, cancel: CancelToken())).single.room, isNull);
  });

  testWidgets('manager school route chooses each exact scope and reads explicitly; relock hides rows', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ], child: const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    Future<void> tap(String label, String expected, {String? expectedPath}) async {
      final prior = expectedPath == null ? 0 : adapter.requests.where((r) => r.path == expectedPath).length;
      final target = find.text(label);
      if (target.hitTestable().evaluate().isEmpty) {
        await tester.scrollUntilVisible(target, 140, scrollable: find.byType(Scrollable).first);
        await tester.pump();
      }
      expect(target.hitTestable(), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(target.hitTestable());
      });
      for (var i=0; i<100; i++) {
        await tester.runAsync(() async { await Future<void>.delayed(const Duration(milliseconds:10)); });
        await tester.pump(const Duration(milliseconds:10));
        if (find.text(expected).evaluate().isNotEmpty) {
          break;
        }
      }
      expect(find.text(expected), findsOneWidget,
        reason: 'Exact request paths: ${adapter.requests.map((r) => r.path).join(', ')}');
      if (expectedPath != null) {
        expect(adapter.requests.where((r) => r.path == expectedPath), hasLength(prior + 1));
      }
    }

    await tap('Oak Grove', 'Read school timetable');
    await tap('Read school timetable', 'Choose timetable academic year');
    expect(adapter.requests.where((r) => r.path == yearsPath), isEmpty);
    await tap('Choose timetable academic year','Year One',expectedPath:yearsPath);
    expect(adapter.requests.where((r) => r.path == firstClassesPath), isEmpty);
    await tap('Year One','Grade One',expectedPath:firstClassesPath);
    expect(adapter.requests.where((r) => r.path == termsPath), isEmpty);
    await tap('Grade One','Selected term',expectedPath:termsPath);
    expect(adapter.requests.where((r) => r.path == firstTable), isEmpty);
    await tap('Selected term','MATH1 · Mathematics',expectedPath:firstTable);
    expect(find.text('Tuesday · 09:00 to 09:45\nRoom: R-12'), findsOneWidget);
    expect(adapter.requests.where((r) => r.path == firstTable), hasLength(1));
    expect(adapter.requests.where((r) => r.path.contains('/my-classes') || r.path.contains('/staff')), isEmpty);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'), findsOneWidget);
    expect(find.text('MATH1 · Mathematics'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Oak Grove'), findsOneWidget);
    expect(adapter.requests.where((r) => r.path == firstTable), hasLength(1));
  });

}
