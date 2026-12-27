import 'dart:async';
import 'dart:convert';
import 'dart:typed_data' show Uint8List;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable;

import 'class_roster_test.dart' show studentAt;
import 'my_children_test.dart' show activeMember, membershipPath, otherMember;
import 'workspace_directory_test.dart' show schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const _views = 'View recorded recognition';
const _root = '/api/v1/schools/$schoolId';
const _students = '$_root/students';
const _cap = '$_root/recognition/capabilities';
const _recognition = 'recognition.records.read';
const _grants = ['students.read', _recognition];
final _list = '$_students/${studentAt(1)['id']}/recognition';
const _title = 'Synthetic school service';
const _day = '2028-02-29';
String _id(int i) => '10274131-70d2-43c0-9c66-${i.toString().padLeft(12, '0')}';
final _exact = '$_list/${_id(1)}';
final _draftContext='$_list/draft-context';
const _draftGrant='recognition.draft';
const _checkPlacement='Check current recognition draft placement';
Map<String,Object?> _currentPlacement(int n)=>{'academicYearId':_id(n),'academicYearLabel':'Fictional year $n',
  'classLabel':'Fictional current class $n','section':'A'};

Map<String, Object?> _record(
  int n, {
  String state = 'APPROVED',
  int revision = 1,
  String? released,
  String title = _title,
}) => {
  'id': _id(n),
  'kind': 'SERVICE',
  'title': title,
  'academicYearLabel': 'Synthetic year',
  'classLabel': 'Recorded class',
  'section': 'A',
  'recordedOn': _day,
  'releasedOn': released,
  'state': state,
  'revision': revision,
};

class _Fixture implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  List<String> grants = _grants;
  List<Map<String, Object?>> rows = [_record(1)];
  List<Map<String, Object?>> laterRows = [];
  Map<String, Object?> exact = _record(1);
  bool denyRead = false;
  bool range = false;
  bool routeMismatch = false;
  int listStatus = 200;
  Future<void> Function()? pending,contextPending;
  bool denyDraft=false,contextNoStore=true,peerDraftGrant=false;
  int contextStatus=200;
  String schoolToday=_day;
  Object? contextPayload={'placements':[_currentPlacement(80)]};
  String? contextRaw;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    final path = request.path;
    final isRecord = path.startsWith('$_list/');
    if(path==_draftContext){
      await contextPending?.call();
    }else if (isRecord){
      await pending?.call();
    }
    final (code, payload) = switch (path) {
      membershipPath => (
        200,
        [
          {...activeMember, 'permissions': grants},
          if(peerDraftGrant){...otherMember,'permissions':[..._grants,_draftGrant]},
        ],
      ),
      _students => (200, [studentAt(1)]),
      _cap => (
        200,
        {
          'canRead': !denyRead,
          'canDraft': !denyDraft&&grants.contains(_draftGrant),
          'canReview': false,
          'canPublish': false,
          'schoolToday': schoolToday,
          'titleGuidance': 'Use one positive title.',
        },
      ),
      _ when path == _list => (
        listStatus,
        request.queryParameters.containsKey('after') ? laterRows : rows,
      ),
      _ when path==_draftContext => (contextStatus,contextPayload),
      _ when isRecord => (
        200,
        routeMismatch ? {...exact, 'id': _id(2)} : exact,
      ),
      _ => (404, null),
    };
    return ResponseBody.fromString(
      path==_draftContext&&contextRaw!=null?contextRaw!:jsonEncode(payload),
      code,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        if(path!=_draftContext||contextNoStore)'cache-control': ['no-store'],
        if (isRecord && range) 'Content-Range': ['bytes 0-9/500'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson({
    ...activeMember,
    'permissions': _grants,
  });
  setUp(() {
    session = WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('rotated',expires:600), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> start(_Fixture fixture) async {
    dio.httpClientAdapter = fixture;
    await session.restore();
    await session.signIn();
  }

  Future<void> tap(
    WidgetTester tester,
    String text, {
    bool settle = true,
  }) async {
    final target = find.text(text).hitTestable();
    await tester.scrollUntilVisible(
      target,
      130,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, _Fixture fixture) async {
    await start(fixture);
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
    await tap(tester, 'Student directory');
    expect(find.text(studentAt(1)['displayName']!), findsOneWidget);
  }

  testWidgets(
    'reader opens exact record and sees new private state without publishing',
    (tester) async {
      final fixture = _Fixture()
        ..exact = _record(1, state: 'RELEASED', revision: 2, released: _day);
      await open(tester, fixture);
      expect(find.text(_views), findsOneWidget);
      expect(
        fixture.requests.where((r) => r.path.contains('/recognition')),
        isEmpty,
      );
      await tap(tester, _views);
      expect(find.text('Service · Approved'), findsOneWidget);
      expect(fixture.requests.where((r) => r.path == _exact), isEmpty);
      await tap(tester, _title);
      expect(find.text('Service · Released'), findsOneWidget);
      expect(find.text('First released on: $_day'), findsOneWidget);
      expect(
        find.text(
          'Recorded placement: Synthetic year · Recorded class · Section A',
        ),
        findsOneWidget,
      );
      expect(find.textContaining(_id(1)), findsNothing);
      expect(find.textContaining('No changes can be made'), findsOneWidget);
      expect(fixture.requests.where((r) => r.path == _exact), hasLength(1));
      expect(fixture.requests.every((r) => r.method == 'GET'), isTrue);
      expect(fixture.requests.any((r) => r.path.endsWith('/actions')), isFalse);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Recorded student recognition'), findsOneWidget);
      expect(fixture.requests.where((r) => r.path == _list), hasLength(2));
    },
  );

  testWidgets('return from an exact record reloads the same private page', (
    tester,
  ) async {
    const laterTitle = 'Synthetic later decision';
    final fixture = _Fixture()
      ..rows = List.generate(
        16,
        (index) => _record(index + 1, title: 'Prior recognition ${index + 1}'),
      )
      ..laterRows = [_record(17, title: laterTitle)]
      ..exact = _record(17, title: laterTitle);
    await open(tester, fixture);
    await tap(tester, _views);
    await tap(tester, 'Next page');
    await tap(tester, laterTitle);
    expect(
      find.text('Private staff record. No changes can be made here.'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text(laterTitle), findsOneWidget);
    expect(find.text('Return to first page'), findsOneWidget);
    expect(
      fixture.requests
          .where((r) => r.path == _list)
          .map((r) => r.queryParameters['after'])
          .toList(),
      [null, _id(16), _id(16)],
    );
  });

  testWidgets(
    'directory without reader grant offers no entry or recognition read',
    (tester) async {
      final fixture = _Fixture()
        ..grants = ['students.read', 'recognition.publish'];
      await open(tester, fixture);
      expect(find.text(_views), findsNothing);
      expect(
        fixture.requests.where((r) => r.path.contains('/recognition')),
        isEmpty,
      );
    },
  );

  test('staff states are exact, read only, and scope/range denies', () async {
    final fixture = _Fixture()
      ..rows = [
        _record(1, state: 'DRAFT', revision: 0),
        _record(2, state: 'APPROVED', revision: 1),
        _record(3, state: 'DECLINED', revision: 1),
        _record(4, state: 'RELEASED', revision: 2, released: _day),
        _record(5, state: 'WITHDRAWN', revision: 3, released: _day),
      ]
      ..exact = _record(1, state: 'DRAFT', revision: 0);
    await start(fixture);
    final students = await directory.currentStudentDirectory(
      school,
      cancel: CancelToken(),
    );
    final learner = students.students.single.recognitionStudent!;
    Future<StaffRecognitionPage> list() =>
        directory.staffRecognitionPage(school, learner, cancel: CancelToken());
    final page = await list();
    expect(page.records.map((r) => r.state.label), [
      'Draft',
      'Approved',
      'Declined',
      'Released',
      'Withdrawn',
    ]);
    expect(page.records.last.firstReleasedOn, isNotNull);
    Future<StaffRecognitionRecord> exact() => directory.staffRecognitionRecord(
      school,
      page.records.first,
      cancel: CancelToken(),
    );
    expect((await exact()).kind.label, 'Service');

    fixture.range = true;
    await expectLater(exact(), throwsA(isA<DirectoryFailure>()));
    fixture.range = false;
    fixture.routeMismatch = true;
    await expectLater(exact(), throwsA(isA<DirectoryFailure>()));
    fixture.routeMismatch = false;
    fixture.listStatus = 206;
    await expectLater(list(), throwsA(isA<DirectoryFailure>()));
    fixture.listStatus = 200;
    final before = fixture.requests.length;
    await expectLater(
      directory.staffRecognitionPage(
        SchoolMembership.fromJson({...otherMember, 'permissions': _grants}),
        learner,
        cancel: CancelToken(),
      ),
      throwsA(isA<DirectoryFailure>()),
    );
    expect(fixture.requests, hasLength(before));
    final listCount = fixture.requests.where((r) => r.path == _list).length;
    fixture.denyRead = true;
    await expectLater(list(), throwsA(isA<DirectoryFailure>()));
    expect(
      fixture.requests.where((r) => r.path == _list),
      hasLength(listCount),
    );
    expect(fixture.requests.every((r) => r.method == 'GET'), isTrue);
  });

  testWidgets('revocation during exact read cannot render old response', (
    tester,
  ) async {
    final entered = Completer<void>();
    final finish = Completer<void>();
    final fixture = _Fixture()
      ..pending = () async {
        entered.complete();
        await finish.future;
      };
    await open(tester, fixture);
    await tap(tester, _views);
    await tap(tester, _title, settle: false);
    for (var i = 0; i < 40 && !entered.isCompleted; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(entered.isCompleted, isTrue);
    fixture.grants = ['students.read'];
    finish.complete();
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(find.text('Service · Approved'), findsNothing);
    expect(fixture.requests.where((r) => r.path == _exact), hasLength(1));
  });

  testWidgets('relock cancels selected exact read before it can render', (
    tester,
  ) async {
    final entered = Completer<void>();
    final finish = Completer<void>();
    final fixture = _Fixture()
      ..pending = () async {
        entered.complete();
        await finish.future;
      };
    await open(tester, fixture);
    await tap(tester, _views);
    await tap(tester, _title, settle: false);
    for (var i = 0; i < 40 && !entered.isCompleted; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(entered.isCompleted, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(
      fixture.requests
          .singleWhere((r) => r.path == _exact)
          .cancelToken
          ?.isCancelled,
      isTrue,
    );
    finish.complete();
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(find.text('Service · Approved'), findsNothing);
    expect(fixture.requests.where((r) => r.path == _exact), hasLength(1));
  });

  final drafter=SchoolMembership.fromJson({...activeMember,'permissions':[..._grants,_draftGrant]});
  Future<StaffRecognitionStudent> contextStudent(SchoolMembership member)async=>
    (await directory.currentStudentDirectory(member,cancel:CancelToken())).students.single.recognitionStudent!;

  test('draft placement context checks only the known student and returns bounded minimized rows',()async{
    final fixture=_Fixture()..grants=[..._grants,_draftGrant];
    await start(fixture);
    final selected=await contextStudent(drafter),lease=await session.access();
    Future<RecognitionDraftPlacementReview> read()=>directory.readRecognitionDraftPlacement(drafter,selected,lease,cancel:CancelToken());
    final first=await read();
    expect(first.schoolToday.toIso8601String().split('T').first,_day);
    expect(first.placements,[(year:'Fictional year 80',classLabel:'Fictional current class 80',section:'A')]);
    fixture.contextPayload={'placements':[]};
    expect((await read()).placements,isEmpty);
    fixture.contextPayload={'placements':[for(var i=1;i<=20;i++)_currentPlacement(i)]};
    expect((await read()).placements,hasLength(20));
    expect(fixture.requests.where((r)=>r.path==_draftContext),hasLength(3));
    expect(fixture.requests.where((r)=>r.path==_list),isEmpty);
    for(final r in fixture.requests.where((r)=>r.path==_draftContext)){
      expect(r.queryParameters,isEmpty);expect(r.method,'GET');
      expect(r.headers['Authorization'],'Bearer access-initial');expect(r.headers['Cache-Control'],'no-store');
      expect(r.followRedirects,isFalse);expect(r.data,isNull);
    }
    expect(fixture.requests.every((r)=>r.method=='GET'),isTrue);
  });

  test('draft context refuses ungranted original scope, peer grant and lost capability before dispatch',()async{
    final fixture=_Fixture()..grants=[..._grants,_draftGrant];
    await start(fixture);
    fixture.grants=_grants;
    final staleSelection=await contextStudent(school);
    fixture.grants=[..._grants,_draftGrant];
    final selected=await contextStudent(drafter),lease=await session.access();
    final before=fixture.requests.length;
    await expectLater(directory.readRecognitionDraftPlacement(drafter,staleSelection,lease,cancel:CancelToken()),throwsA(isA<DirectoryFailure>()));
    await expectLater(directory.readRecognitionDraftPlacement(school,selected,lease,cancel:CancelToken()),throwsA(isA<DirectoryFailure>()));
    await expectLater(directory.readRecognitionDraftPlacement(
      SchoolMembership.fromJson({...otherMember,'permissions':[..._grants,_draftGrant]}),
      selected,lease,cancel:CancelToken()),throwsA(isA<DirectoryFailure>()));
    expect(fixture.requests,hasLength(before));
    fixture.grants=_grants;fixture.peerDraftGrant=true;
    await expectLater(directory.readRecognitionDraftPlacement(drafter,selected,lease,cancel:CancelToken()),throwsA(isA<DirectoryFailure>()));
    fixture.grants=[..._grants,_draftGrant];fixture.peerDraftGrant=false;fixture.denyDraft=true;
    await expectLater(directory.readRecognitionDraftPlacement(drafter,selected,lease,cancel:CancelToken()),throwsA(isA<DirectoryFailure>()));
    expect(fixture.requests.where((r)=>r.path==_draftContext),isEmpty);
  });

  test('draft context rejects nonprivate partial malformed oversized and duplicate rows',()async{
    final fixture=_Fixture()..grants=[..._grants,_draftGrant];
    await start(fixture);
    final selected=await contextStudent(drafter),lease=await session.access();
    Future<RecognitionDraftPlacementReview> read()=>directory.readRecognitionDraftPlacement(drafter,selected,lease,cancel:CancelToken());
    fixture.contextNoStore=false;
    await expectLater(read(),throwsA(isA<DirectoryFailure>()));
    fixture.contextNoStore=true;fixture.contextStatus=206;
    await expectLater(read(),throwsA(isA<DirectoryFailure>()));
    fixture.contextStatus=200;fixture.range=true;
    await expectLater(read(),throwsA(isA<DirectoryFailure>()));
    fixture.range=false;
    for(final payload in <Object>[
      {'placements':[_currentPlacement(1),_currentPlacement(1)]},
      {'placements':[for(var i=1;i<=21;i++)_currentPlacement(i)]},
      {'placements':[{'academicYearId':_id(1),'academicYearLabel':'Year','classLabel':'Class'}]},
      {'placements':[_currentPlacement(1)],'unexpected':'private marker'},
      {'placements':[...[_currentPlacement(1)],{..._currentPlacement(2),'academicYearLabel':'Bad\u0000label'}]},
    ]){
      fixture.contextPayload=payload;
      await expectLater(read(),throwsA(isA<DirectoryFailure>()));
    }
    fixture.contextRaw='{"placements":[],"placements":[]}';
    await expectLater(read(),throwsA(isA<DirectoryFailure>()));
    fixture.contextRaw=' '* (32*1024+1);
    await expectLater(read(),throwsA(isA<DirectoryFailure>()));
    expect(fixture.requests.every((r)=>r.method=='GET'),isTrue);
  });

  for(final loss in ['grant','day']){
    test('held draft placement context loses $loss before return',()async{
      final fixture=_Fixture()..grants=[..._grants,_draftGrant];
      await start(fixture);
      final selected=await contextStudent(drafter),lease=await session.access();
      final entered=Completer<void>(),finish=Completer<void>();
      fixture.contextPending=()async{entered.complete();await finish.future;};
      final pending=directory.readRecognitionDraftPlacement(drafter,selected,lease,cancel:CancelToken());
      final rejected=expectLater(pending,throwsA(isA<DirectoryFailure>()));
      await entered.future;
      if(loss=='grant'){fixture.grants=_grants;}
      else{fixture.schoolToday='2028-03-01';}
      finish.complete();
      await rejected;
      expect(fixture.requests.where((r)=>r.path==_draftContext),hasLength(1));
    });
  }

  test('direct held draft context cancels its owned transport on bearer rotation before headers',()async{
    final fixture=_Fixture()..grants=[..._grants,_draftGrant];
    await start(fixture);
    final selected=await contextStudent(drafter),lease=await session.access();
    final entered=Completer<void>(),finish=Completer<void>(),caller=CancelToken();
    fixture.contextPending=()async{entered.complete();await finish.future;};
    final pending=directory.readRecognitionDraftPlacement(drafter,selected,lease,cancel:caller);
    final rejected=expectLater(pending,throwsA(isA<DirectoryFailure>()));
    await entered.future;
    final request=fixture.requests.singleWhere((r)=>r.path==_draftContext),count=fixture.requests.length;
    try{
      expect(identical(request.cancelToken,caller),isFalse);
      await session.access(rejected:lease);
      await rejected.timeout(const Duration(seconds:2));
      expect(request.cancelToken?.isCancelled,isTrue);
      expect(caller.isCancelled,isFalse);
      expect(fixture.requests.length,count);
    }finally{finish.complete();}
    await Future<void>.delayed(const Duration(milliseconds:50));
    expect(fixture.requests.length,count);
    expect(caller.isCancelled,isFalse);
  });

  testWidgets('staff draft placement check is explicit, minimized and read-only',(tester)async{
    final fixture=_Fixture()..grants=[..._grants,_draftGrant];
    await open(tester,fixture);
    await tap(tester,_views);
    expect(fixture.requests.where((r)=>r.path==_draftContext),isEmpty);
    await tap(tester,_checkPlacement);
    expect(find.text('School date checked: $_day'),findsOneWidget);
    expect(find.text('Fictional year 80'),findsOneWidget);
    expect(find.text('Fictional current class 80 · Section A'),findsOneWidget);
    expect(find.textContaining(_id(80)),findsNothing);
    expect(find.textContaining('Use one positive title.'),findsNothing);
    expect(find.textContaining('permission to write'),findsOneWidget);
    fixture.contextPayload={'placements':[for(var i=1;i<=20;i++)_currentPlacement(i)]};
    await tap(tester,'Recheck exact draft placement');
    await tester.scrollUntilVisible(find.text('Only 20 returned placements were checked. More may exist.'),130,
      maxScrolls:100,scrollable:find.byType(Scrollable).first);
    expect(find.text('Only 20 returned placements were checked. More may exist.'),findsOneWidget);
    expect(fixture.requests.where((r)=>r.path==_draftContext),hasLength(2));
    expect(fixture.requests.every((r)=>r.method=='GET'),isTrue);
    await tester.tap(find.byTooltip('Back'));await tester.pumpAndSettle();
    expect(find.text('Fictional year 80'),findsNothing);
  });

  testWidgets('read-only recognition staff cannot open draft context',(tester)async{
    final fixture=_Fixture();
    await open(tester,fixture);await tap(tester,_views);
    expect(find.text(_checkPlacement),findsNothing);
    fixture.grants=[..._grants,_draftGrant];
    await tap(tester,'Refresh recorded recognition');
    expect(find.text(_checkPlacement),findsNothing);
    expect(fixture.requests.where((r)=>r.path==_draftContext),isEmpty);
  });

  for(final loss in ['grant','rotation','raw lock']){
    testWidgets('held draft context cannot render after $loss',(tester)async{
      final fixture=_Fixture()..grants=[..._grants,_draftGrant];
      await open(tester,fixture);await tap(tester,_views);
      final entered=Completer<void>(),finish=Completer<void>();
      fixture.contextPending=()async{entered.complete();await finish.future;};
      await tap(tester,_checkPlacement,settle:false);
      for(var i=0;i<40&&!entered.isCompleted;i++){await tester.pump(const Duration(milliseconds:25));}
      expect(entered.isCompleted,isTrue);
      if(loss=='grant'){fixture.grants=_grants;}
      else if(loss=='rotation'){final lease=await session.access();await session.access(rejected:lease);}
      else{session.suspendProtectedReads();}
      finish.complete();await tester.pumpAndSettle();
      expect(find.text('Fictional year 80'),findsNothing);
      expect(find.text('Fictional current class 80 · Section A'),findsNothing);
      expect(find.text('School date checked: $_day'),findsNothing);
      expect(fixture.requests.where((r)=>r.path==_draftContext),hasLength(1));
      expect(fixture.requests.every((r)=>r.method=='GET'),isTrue);
    });
  }
}
