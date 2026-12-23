import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState, Scrollable, TextField;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assigned_classes_test.dart' show firstAssignment, membershipPath, myClassesPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, allowedSchool, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const _grant = 'class_activities.read';
const _from = '2026-11-20', _to = '2026-11-22';
final _member = {...allowedSchool, 'permissions': [_grant]};
final _school = SchoolMembership.fromJson(_member);
final _assignment = {...firstAssignment, 'startsOn': '2026-01-01',
  'endsOn': '2026-12-31', 'attendanceAvailable': false, 'canMarkAttendance': false};
final _path = '/api/v1/schools/$schoolId/academic-years/${_assignment['yearId']}'
    '/classes/${_assignment['classId']}/activity-history';
final _first = {'day': _from, 'categories': ['ART','STORY_TIME']};
final _last = {'day': _to, 'categories': ['MUSIC']};
Map<String,Object?> _body() => {
  'schoolId': schoolId, 'yearId': _assignment['yearId'], 'classId': _assignment['classId'],
  'from': _from, 'to': _to, 'timezone': 'Asia/Kolkata', 'days': [_first,_last],
};

void main() {
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter adapter;
  late DateTime clock;
  var revoked = false, duplicate = false, unassigned = false,
      staleAssignment = false, lateLoss = false, rotate = false;
  String? wireFault;
  int status = 200;
  Object? raw;
  Completer<void>? hold;
  Completer<void>? started;

  setUp(() async {
    revoked = false; duplicate = false; unassigned = false;
    staleAssignment = false; lateLoss = false; rotate = false;
    wireFault = null; status = 200; raw = null; hold = null; started = null;
    clock = now;
    final auth = FakeAuth()..onRefresh = (_) => issued('access-rotated', expires: 600);
    session = WorkspaceSession(auth, MemoryVault(), now: () => clock);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse: (response, handler) {
      response.headers.set('Cache-Control', 'no-store');
      if (response.requestOptions.path == _path) {
        if (wireFault == 'cache') response.headers.set('Cache-Control', 'public');
        if (wireFault == 'duplicate') response.headers.set('Cache-Control', ['no-store','no-store']);
        if (wireFault == 'age') response.headers.set('Age','5');
        if (wireFault == 'encoding') response.headers.set('Content-Encoding','br');
        if (wireFault == 'length') response.headers.set('Content-Length','1');
        if (wireFault == 'oversize') {
          response.headers.set('Content-Encoding','gzip');
          response.headers.set('Content-Length','16385');
        }
        if (wireFault == 'range') response.headers.set('Content-Range','bytes 0-9/10');
        if (wireFault == 'media') response.headers.set('Content-Type','text/html');
      }
      handler.next(response);
    }));
    adapter = DirectoryAdapter((r) async {
      expect(r.method, 'GET');
      if (r.path == membershipPath) {
        return (200, [revoked?{..._member, 'permissions': ['class_activities.record','academics.manage']}:_member,
          if (duplicate) _member]);
      }
      if (r.path == myClassesPath) {
        return (200, unassigned?[]:[staleAssignment?{..._assignment,'section':'Changed'}:_assignment]);
      }
      if (r.path == _path) {
        expect(r.queryParameters, {'from':_from,'to':_to});
        expect(r.followRedirects,isFalse);
        started?.complete();
        await hold?.future;
        if (lateLoss) revoked = true;
        if (rotate) clock = now.add(const Duration(seconds: 280));
        return (status, raw ?? _body());
      }
      return (404,null);
    });
    dio.httpClientAdapter = adapter;
    directory = SchoolDirectory(dio, session);
    await session.restore();
    await session.signIn();
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<AssignedClass> select() async => (await directory.myClasses(_school)).single;
  Future<HistoricalClassActivity> read(AssignedClass selected, {String from = _from,
      String to = _to, CancelToken? cancel}) =>
      directory.readAssignedClassActivityHistory(_school, selected, from, to,
        cancel: cancel ?? CancelToken());
  int gets() => adapter.requests.where((r) => r.path == _path).length;

  test('exact assigned group only, sorted stored dates, empty distinct, no attendance or daily fallback', () async {
    final selected = await select();
    expect(selected.attendanceAvailable,isFalse);
    adapter.requests.clear();
    final result = await read(selected);
    expect(result.timezone,'Asia/Kolkata');
    expect(result.days.map((d)=>d.day),[DateTime.utc(2026,11,20),DateTime.utc(2026,11,22)]);
    expect(result.days.first.labels,['Art','Story time']);
    expect(result.days.last.labels,['Music']);
    expect(adapter.requests.map((r)=>r.path),[
      membershipPath,myClassesPath,_path,membershipPath,myClassesPath]);
    expect(adapter.requests.every((r)=>r.method=='GET'),isTrue);
    expect(adapter.requests.where((r)=>r.path.contains('activity-log') ||
      r.path.contains('/students') || r.path.contains('/attendance')),isEmpty);
    raw = {..._body(),'days':[]};
    expect((await read(selected)).days,isEmpty);
    expect(gets(),2);
  });

  test('strict dates within assigned academic year, authority loss and no fallback', () async {
    final selected = await select();
    for (final range in [
      ('2026-1-20',_to),('2026-02-30',_to),('2026-10-21',_to),
      ('2025-12-31',_to),(_to,_from),
    ]) {
      await expectLater(read(selected,from:range.$1,to:range.$2),
        failure(DirectoryFailureKind.invalidDate));
    }
    expect(gets(),0);
    expect(classActivityHistoryRange(selected,'2026-10-23',_to),isNotNull);
    revoked=true;
    await expectLater(read(selected),failure(DirectoryFailureKind.forbidden));
    revoked=false; duplicate=true;
    await expectLater(read(selected),throwsA(isA<DirectoryFailure>()));
    duplicate=false; unassigned=true;
    await expectLater(read(selected),failure(DirectoryFailureKind.forbidden));
    unassigned=false; staleAssignment=true;
    await expectLater(read(selected),failure(DirectoryFailureKind.forbidden));
    expect(gets(),0);
    staleAssignment=false; lateLoss=true;
    await expectLater(read(selected),failure(DirectoryFailureKind.forbidden));
    expect(gets(),1);
    expect(adapter.requests.where((r)=>r.path.contains('activity-log')),isEmpty);
  });

  test('wrong identity, private data fields, empty day category, duplicate and ordering malformed', () async {
    final selected=await select();
    for(final invalid in [
      {..._body(),'schoolId':_assignment['classId']},
      {..._body(),'yearId':schoolId},
      {..._body(),'classId':schoolId},
      {..._body(),'to':'2026-11-23'},
      {..._body(),'timezone':'invalid zone'},
      {..._body(),'days':[_last,_first]},
      {..._body(),'days':[_first,_first]},
      {..._body(),'days':[{'day':'2026-11-19','categories':['ART']}]},
      {..._body(),'days':[{'day':_from,'categories':[]}]},
      {..._body(),'days':[{'day':_from,'categories':['ART','ART']}]},
      {..._body(),'days':[{'day':_from,'categories':['STORY_TIME','ART']}]},
      {..._body(),'days':[{'day':_from,'categories':['UNKNOWN']}]},
      {..._body(),'days':[{..._first,'studentId':schoolId}]},
      {..._body(),'actor':'synthetic-private'},
    ]) {
      raw=invalid;
      await expectLater(read(selected),failure(DirectoryFailureKind.invalidResponse));
    }
  });

  test('strict private wire and date or authorization errors never appear as empty', () async {
    final selected=await select();
    for(final malformed in ['cache','duplicate','age','encoding','length','oversize','range','media']){
      wireFault=malformed;
      await expectLater(read(selected),failure(DirectoryFailureKind.invalidResponse));
    }
    wireFault=null;
    for(final code in [206,302,400,401,403,404,422,503]){
      status=code;
      await expectLater(read(selected),throwsA(isA<DirectoryFailure>()));
    }
    expect(adapter.requests.where((r)=>r.path.contains('activity-log')),isEmpty);
  });

  test('same-generation bearer rotation and raw relock reject late history', () async {
    final selected=await select();
    final generation=session.generation;
    rotate=true;
    await expectLater(read(selected),failure(DirectoryFailureKind.signInRequired));
    expect(session.generation,generation);
    expect((await session.access()).token,'access-rotated');
    rotate=false;
    hold=Completer<void>();
    started=Completer<void>();
    final outcome=expectLater(read(selected),throwsA(isA<DirectoryFailure>()));
    await started!.future;
    session.suspendProtectedReads();
    hold!.complete();
    await outcome;
    expect(gets(),2);
  });
  testWidgets('assigned history opens separately, explicit date range only, and foreground clears private group history', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(ProviderScope(
      overrides:[workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
      child:const EduverseApp(initialLocation:'/workspace'),
    ));
    await tester.pumpAndSettle();
    Future<void> expose(Finder target) async {
      await tester.scrollUntilVisible(target,140,
        scrollable:find.byType(Scrollable).first,maxScrolls:40);
      await tester.pump();
    }
    Future<void> tap(String label) async {
      final target=find.text(label);
      await expose(target);
      expect(target.hitTestable(),findsOneWidget);
      await tester.tap(target.hitTestable());
      await tester.pumpAndSettle();
    }
    Future<void> enter(String label,String value) async {
      final target=find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText==label);
      await tester.scrollUntilVisible(target,100,
        scrollable:find.byType(Scrollable).first,maxScrolls:20);
      await tester.pump();
      await tester.enterText(target,value);
      await tester.pump();
    }
    await tap('Oak Grove');
    await tap('My classes');
    await tap(firstAssignment['label'] as String);
    await tap('Group activities');
    await tap('View historical group activities');
    expect(gets(),0);
    expect(find.text('Historical group activities'),findsOneWidget);
    await enter('From school date',_from);
    await enter('To school date',_to);
    await tap('Check historical group activities');
    expect(gets(),1);
    for(final label in ['Group activity history ready. Only recorded dates are shown.','Art\nStory time','Music']){
      final target=find.text(label);
      await expose(target);
      expect(target,findsOneWidget);
    }
    expect(adapter.requests.every((r)=>r.method=='GET' &&
      !r.path.contains('activity-log')&&!r.path.contains('/students')&&!r.path.contains('/attendance')),isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);
    expect(find.text('Art\nStory time'),findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Oak Grove'),findsOneWidget);
    expect(find.text('Historical group activities'),findsNothing);
    expect(gets(),1);
  });

}
