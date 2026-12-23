import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState, Size, Scrollable, TextField, Semantics, LinearProgressIndicator;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'academic_browse_test.dart' show firstId, firstYear, firstClass, firstClassesPath, yearsPath;
import 'assigned_classes_test.dart' show firstAssignment, myClassesPath, staffMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, allowedSchool, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

final broad = {...allowedSchool, 'permissions': ['academics.read', 'attendance.read']};
final broadSchool = SchoolMembership.fromJson(broad);
final assignedSchool = SchoolMembership.fromJson(staffMember);
const membersPath = '/api/v1/me/schools';
final classId = firstClass['id']!;
final assignedId = firstAssignment['classId'] as String;
const from = '2028-02-29', to = '2028-03-01';
String path(String id) => '$firstClassesPath/$id/attendance-summary';
Map<String,Object?> summary(String id, String end) => {
  'schoolId': schoolId, 'yearId': firstId, 'classId': id,
  'from': from, 'to': end,
  'days': [
    {'day': from, 'recordedCount': 4, 'presentCount': 1, 'absentCount': 1,
      'lateCount': 1, 'excusedCount': 1},
  ],
};

void main() {
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter adapter;
  var denied = false, revoked = false, assigned = false, duplicateMember = false, nilClass = false;
  Map<String, Object?>? malformed;
  Completer<void>? holdSummary;
  setUp(() async {
    denied = false; revoked = false; assigned = false; duplicateMember = false; nilClass = false; malformed = null; holdSummary = null;
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse: (response, handler) {
      response.headers.set('Cache-Control', 'no-store');
      handler.next(response);
    }));
    adapter = DirectoryAdapter((r) async {
      expect(r.method, 'GET');
      if (r.path == membersPath) {
        return (200, [assigned ? staffMember : (denied ? staffMember : broad),
          if (duplicateMember) broad]);
      }
      if (r.path == yearsPath) return (200, [firstYear]);
      if (r.path == firstClassesPath) {
        return (200, [nilClass ? {...firstClass, 'id': '00000000-0000-0000-0000-000000000000'} : firstClass]);
      }
      if (r.path == myClassesPath) return (200, denied ? [] : [firstAssignment]);
      if (r.path == path(assigned ? assignedId : classId)) {
        await holdSummary?.future;
        expect(r.queryParameters, {'from': from, 'to': assigned ? from : to});
        if (revoked) denied = true;
        return (200, malformed ?? summary(assigned ? assignedId : classId, assigned ? from : to));
      }
      return (404, null);
    });
    dio.httpClientAdapter = adapter;
    directory = SchoolDirectory(dio, session);
    await session.restore();
    await session.signIn();
  });
  tearDown(() {session.dispose();dio.close(force: true);});

  Future<List<RecordedClassAttendanceDay>> read() async {
    final year = (await directory.academicYears(broadSchool)).single;
    final course = (await directory.academicClasses(broadSchool, year)).single;
    return directory.recordedClassAttendance(broadSchool, year, course, from, to,
      cancel: CancelToken());
  }

  test('catalogue reader sees exact stored days without a roster grant or GET', () async {
    final rows = await read();
    expect(rows.single.recorded, 4);
    expect(rows.single.absent, 1);
    expect(rows.single.day, DateTime.utc(2028,2,29));
    expect(adapter.requests.where((r) => r.path == path(classId)), hasLength(1));
    expect(adapter.requests.where((r) => r.path.endsWith('/students') ||
      r.path.endsWith('/attendance')), isEmpty);
    expect(adapter.requests.last.path, membersPath);
  });

  test('assigned reader rechecks exact active assignment and refuses fallback after loss', () async {
    assigned = true;
    final selected = (await directory.myClasses(assignedSchool)).single;
    final rows = await directory.recordedAssignedClassAttendance(assignedSchool,
      selected, from, from, cancel: CancelToken());
    expect(rows.single.recorded, 4);
    revoked = true;
    await expectLater(directory.recordedAssignedClassAttendance(assignedSchool,
      selected, from, from, cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    expect(adapter.requests.last.path, myClassesPath);
  });

  test('strict exact range, count, returned scope, additional field, and duplicate dates', () async {
    expect(recordedClassAttendanceRange('2028-2-29', to,
      DateTime.utc(2028,2,29), DateTime.utc(2029,2,28)), isNull);
    expect(recordedClassAttendanceRange(from, '2028-04-01',
      DateTime.utc(2028,2,29), DateTime.utc(2029,2,28)), isNull);
    final sample = summary(classId,to);
    final row = (sample['days'] as List).single as Map<String,Object?>;
    for (final bad in [
      {...sample, 'classId': firstId},
      {...sample, 'days': [{...row, 'recordedCount': 5}]},
      {...sample, 'days': [{...row, 'recordedCount': 9007199254740991,
        'presentCount': 9007199254740991, 'absentCount': 9007199254740991,
        'lateCount': 2, 'excusedCount': 0}]},
      {...sample, 'days': [{...row, 'studentId': firstId}]},
      {...sample, 'days': [row,row]},
      {...sample, 'days': [{...row, 'day':'2028-03-02'}]},
    ]) {
      malformed = bad;
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
    }
  });

  test('nil class path is rejected before any summary dispatch', () async {
    nilClass = true;
    await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
    expect(adapter.requests.where((r) => r.path.endsWith('/attendance-summary')), isEmpty);
  });

  test('duplicate membership or role loss denies the summary', () async {
    duplicateMember=true;
    await expectLater(read(), throwsA(isA<DirectoryFailure>()));
    expect(adapter.requests.where((r) => r.path==path(classId)), isEmpty);
    duplicateMember=false;
    revoked=true;
    await expectLater(read(), throwsA(isA<DirectoryFailure>()));
    expect(adapter.requests.where((r) => r.path==path(classId)), hasLength(1));
  });
  testWidgets('explicit summary accessible pending, ready and empty at small width; relock clears', (tester) async {
    assigned = true;
    final handle = tester.ensureSemantics();
    try {
    tester.platformDispatcher.textScaleFactorTestValue = 1.45;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.binding.setSurfaceSize(const Size(320, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(ProviderScope(
      overrides: [workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
      child: const EduverseApp(initialLocation: '/workspace'),
    ));
    await tester.pumpAndSettle();

    Future<void> expose(Finder target, [double delta = 110]) async {
      await tester.scrollUntilVisible(target, delta,
        scrollable: find.byType(Scrollable).first, maxScrolls: 40);
    }
    Future<void> press(String label, {bool settle=true}) async {
      final target = find.text(label).hitTestable();
      await expose(target);
      await tester.tap(target);
      if (settle) await tester.pumpAndSettle();
    }
    Finder date(String label) => find.byWidgetPredicate((widget) =>
      widget is TextField && widget.decoration?.labelText == label);
    Future<void> enter(String label, String value, [double delta=110]) async {
      final target = date(label);
      await expose(target, delta);
      await tester.enterText(target, value);
      await tester.pump();
    }
    void live(String label) {
      expect(find.bySemanticsLabel(label), findsWidgets);
      expect(find.ancestor(of: find.text(label), matching:
          find.byWidgetPredicate((w) => w is Semantics && w.properties.liveRegion == true)),
          findsWidgets);
    }

    await press('Oak Grove');
    await press('My classes');
    await press('My assigned Grade One');
    await press('Recorded attendance summary');
    await enter('From school date', from);
    await enter('To school date', from);
    final hold = holdSummary = Completer<void>();
    await press('Check recorded attendance summary', settle:false);
    for (var i=0; i<20 && adapter.requests.where((r) => r.path == path(assignedId)).isEmpty; i++) {
      await tester.pump(const Duration(milliseconds:40));
    }
    expect(adapter.requests.where((r) => r.path == path(assignedId)).length, 1);
    final loading = find.byWidgetPredicate((w) => w is LinearProgressIndicator &&
        w.semanticsLabel == 'Checking recorded class attendance summary');
    await expose(loading);
    expect(find.bySemanticsLabel('Checking recorded class attendance summary'), findsWidgets);
    expect(find.text('Recorded attendance summary ready. Only stored dates are shown.'), findsNothing);
    hold.complete();
    holdSummary = null;
    await tester.pumpAndSettle();
    await expose(find.text('Recorded attendance summary ready. Only stored dates are shown.'));
    live('Recorded attendance summary ready. Only stored dates are shown.');
    await enter('From school date', '2028-02-28', -110);
    expect(find.text('Recorded attendance summary ready. Only stored dates are shown.'), findsNothing);
    await enter('From school date', from, -110);
    malformed = {...summary(assignedId, from), 'days': []};
    await press('Check recorded attendance summary');
    await expose(find.text('No stored marks were returned for these dates.'));
    live('No stored marks were returned for these dates.');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'), findsOneWidget);
    expect(find.text('No stored marks were returned for these dates.'), findsNothing);
    expect(find.text('Recorded attendance summary ready. Only stored dates are shown.'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Oak Grove'), findsOneWidget);
    expect(find.text('No stored marks were returned for these dates.'), findsNothing);
    expect(tester.takeException(), isNull);
    } finally {
      handle.dispose();
    }
  });

}
