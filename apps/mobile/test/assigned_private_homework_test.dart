import 'dart:ui' show AppLifecycleState;
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstId;
import 'assigned_classes_test.dart' show firstAssignment,membershipPath,myClassesPath;
import 'class_roster_test.dart' show firstClassId;
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,failure,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now;

final _manager={...allowedSchool,'permissions':['academics.assignments.manage']};
const _class='/api/v1/schools/$schoolId/academic-years/$firstId/classes/$firstClassId';
const _list='$_class/homework',_options='$_class/homework-options';
String _id(int n)=>'df120000-0000-4000-8000-${n.toString().padLeft(12,'0')}';
const _instructions='Explain the fictional result.\nWrite a short observation.';
Map<String,Object?> _task(int n,{bool published=false})=>{'id':_id(n),
  'termId':_id(100),'subjectId':_id(101),'subjectLabel':'Mathematics',
  'title':'Synthetic task $n','instructions':_instructions,'dueOn':'2028-02-29',
  'published':published,'revision':published?1:0};
Map<String,Object?> _scopeOptions({bool manage=true})=>{'canManage':manage,
  'terms':[{'id':_id(100),'label':'Term one','startsOn':'2028-02-28','endsOn':'2028-02-29'}],
  'subjects':[{'id':_id(101),'code':'MATH','label':'Mathematics'}]};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter adapter;
  late bool granted,assigned,manage,loseAfterOptions,loseAfterList,loseAfterPoint;
  late Object? rows,point,options;
  String? fault;
  final school=SchoolMembership.fromJson(_manager);

  setUp(() async {
    session=WorkspaceSession(FakeAuth(),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    directory=SchoolDirectory(dio,session);
    granted=true;assigned=true;manage=true;loseAfterOptions=false;
    loseAfterList=false;loseAfterPoint=false;
    rows=[_task(1),_task(2,published:true)];point=_task(1);options=null;fault=null;
    adapter=DirectoryAdapter((r){
      expect(r.method,'GET');
      if(r.path==membershipPath) {
        return (200,[granted?_manager:{..._manager,'permissions':['academics.assignments.read','academics.manage']}]);
      }
      if(r.path==myClassesPath) return (200,[if(assigned)firstAssignment]);
      if(r.path==_options) {
        if(loseAfterOptions) assigned=false;
        expect(r.queryParameters,isEmpty);
        return (200,options??_scopeOptions(manage:manage));
      }
      if(r.path==_list) {
        expect(r.queryParameters['limit'],13);
        if(loseAfterList) assigned=false;
        return (200,rows);
      }
      if(r.path=='$_list/${_id(1)}') {
        if(loseAfterPoint) granted=false;
        expect(r.queryParameters,isEmpty);
        return (200,point);
      }
      return (404,null);
    });
    dio.httpClientAdapter=adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control','no-store');
      if(response.requestOptions.path=='$_list/${_id(1)}') {
        if(fault=='age') response.headers.set('Age','9');
        if(fault=='encoding') response.headers.set('Content-Encoding','br');
        if(fault=='length') response.headers.set('Content-Length','1');
      }
      handler.next(response);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<AssignedClass> selected() async=>(await directory.myClasses(school)).single;
  Future<PrivateHomeworkTaskPage> page(AssignedClass course,{PrivateHomeworkTaskCursor? after})=>
    directory.assignedPrivateHomeworkDrafts(school,course,after:after,cancel:CancelToken());
  Future<PrivateHomeworkTaskReview> detail(AssignedClass course,PrivateHomeworkTaskChoice choice)=>
    directory.readAssignedPrivateHomeworkDraft(school,course,choice,cancel:CancelToken());

  test('assigned-only manager explicit page, exact known private draft detail and no student/submission traffic',() async {
    final course=await selected();
    expect(adapter.requests.where((r)=>r.path==_list),isEmpty);
    final first=await page(course);
    expect(first.drafts.single.title,'Synthetic task 1');
    expect(first.drafts.single.subject,'Mathematics');
    expect(first.drafts.single.dueOn,DateTime.utc(2028,2,29));
    expect(first.drafts.single.toString(),isNot(contains(_instructions)));
    expect(adapter.requests.where((r)=>r.path=='$_list/${_id(1)}'),isEmpty);
    final observed=await detail(course,first.drafts.single);
    expect(observed.instructions,_instructions);expect(observed.termLabel,'Term one');
    expect(observed.revision,0);
    expect(adapter.requests.where((r)=>r.path=='$_list/${_id(1)}'),hasLength(1));
    expect(adapter.requests.where((r)=>r.path==_options),hasLength(4));
    expect(adapter.requests.where((r)=>r.path.contains('/students')||r.path.contains('/submissions')),isEmpty);
    expect(adapter.requests.every((r)=>r.headers['Authorization']=='Bearer access-initial'&&!r.followRedirects),isTrue);
  });

  test('explicit next cursor uses complete all-row page, not published filtered count',() async {
    final course=await selected();
    rows=[for(var i=1;i<=13;i++)_task(i,published:i.isEven)];
    final first=await page(course);
    expect(first.drafts,hasLength(6));expect(first.next,isNotNull);
    expect(adapter.requests.where((r)=>r.path==_list),hasLength(1));
    rows=[_task(13)];
    final next=await page(course,after:first.next);
    expect(next.drafts.single.title,'Synthetic task 13');expect(next.next,isNull);
    expect(adapter.requests.where((r)=>r.path==_list).last.queryParameters,
      {'limit':13,'after':_id(12)});
  });

  test('read or broad manager does not substitute for assigned homework manage, and options loss stops list',() async {
    final course=await selected();
    final denied=SchoolMembership.fromJson({..._manager,'permissions':['academics.assignments.read','academics.manage']});
    await expectLater(directory.assignedPrivateHomeworkDrafts(denied,course,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    granted=false;
    await expectLater(page(course),failure(DirectoryFailureKind.forbidden));
    granted=true;manage=false;
    await expectLater(page(course),failure(DirectoryFailureKind.forbidden));
    manage=true;loseAfterOptions=true;
    await expectLater(page(course),failure(DirectoryFailureKind.forbidden));
    expect(adapter.requests.where((r)=>r.path==_list),isEmpty);
  });

  test('late exact class loss discards page; point requires selected immutable digest and scope',() async {
    final course=await selected();
    loseAfterList=true;
    await expectLater(page(course),failure(DirectoryFailureKind.forbidden));
    assigned=true;loseAfterList=false;
    final choice=(await page(course)).drafts.single;
    for(final invalid in [
      {..._task(1),'id':_id(9)},
      {..._task(1),'instructions':'Changed text'},
      {..._task(1),'revision':2},
      _task(1,published:true),
      {..._task(1),'dueOn':'2028-02-28'},
    ]) {
      point=invalid;
      await expectLater(detail(course,choice),failure(DirectoryFailureKind.forbidden));
    }
    point=_task(1);
    for(final bad in ['age','encoding','length']) {
      fault=bad;
      await expectLater(detail(course,choice),failure(DirectoryFailureKind.invalidResponse));
    }
    fault=null;loseAfterPoint=true;
    await expectLater(detail(course,choice),failure(DirectoryFailureKind.forbidden));
  });

  test('unknown term, malformed/capped list, stale option basis and relock fail closed',() async {
    final course=await selected();
    for(final invalid in [
      [_task(1),_task(1)],
      [{..._task(1),'termId':_id(500)}],
      [{..._task(1),'dueOn':'2028-03-01'}],
      [for(var i=1;i<=14;i++)_task(i)],
    ]) {
      rows=invalid;
      await expectLater(page(course),failure(DirectoryFailureKind.invalidResponse));
    }
    rows=[_task(1)];
    final choice=(await page(course)).drafts.single;
    options={..._scopeOptions(),'subjects':[{'id':_id(101),'code':'MATH','label':'Changed'}]};
    await expectLater(detail(course,choice),failure(DirectoryFailureKind.forbidden));
    options=null;
    session.suspendProtectedReads();
    await expectLater(detail(course,choice),throwsA(isA<DirectoryFailure>()));
  });

  testWidgets('assigned class manager deliberately opens private title then exact instructions, relock clears', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    Future<void> tap(String label,String expected) async {
      final target=find.text(label);
      if(target.hitTestable().evaluate().isEmpty) {
        await tester.scrollUntilVisible(target,140,scrollable:find.byType(Scrollable).first);
        await tester.pump();
      }
      expect(target.hitTestable(),findsOneWidget);
      await tester.runAsync(()async{await tester.tap(target.hitTestable());});
      for(var i=0;i<100;i++) {
        await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
        await tester.pump(const Duration(milliseconds:10));
        if(find.text(expected).evaluate().isNotEmpty) {
          break;
        }
      }
      expect(find.text(expected),findsOneWidget);
    }
    await tap('Oak Grove','My classes');
    await tap('My classes','My assigned Grade One');
    await tap('My assigned Grade One','Review private homework drafts');
    expect(adapter.requests.where((r)=>r.path==_list||r.path==_options),isEmpty);
    await tap('Review private homework drafts','Load first homework page');
    expect(adapter.requests.where((r)=>r.path==_list||r.path==_options),isEmpty);
    await tap('Load first homework page','Synthetic task 1');
    expect(find.text('Synthetic task 2'),findsNothing);
    expect(find.text(_instructions),findsNothing);
    expect(adapter.requests.where((r)=>r.path=='$_list/${_id(1)}'),isEmpty);
    await tap('Synthetic task 1',_instructions);
    expect(find.textContaining('Term one · Mathematics · Due 2028-02-29'),findsOneWidget);
    expect(adapter.requests.where((r)=>r.path=='$_list/${_id(1)}'),hasLength(1));
    expect(adapter.requests.where((r)=>r.method!='GET'||r.path.contains('/students')||r.path.contains('/submissions')),isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);
    expect(find.text(_instructions),findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Oak Grove'),findsOneWidget);
    expect(adapter.requests.where((r)=>r.path=='$_list/${_id(1)}'),hasLength(1));
  });


  testWidgets('explicit creation entry clears selected private detail and requires new list read on return', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    Future<void> tap(String label,String expected) async {
      final target=find.text(label);
      if(target.hitTestable().evaluate().isEmpty) {
        await tester.scrollUntilVisible(target,140,scrollable:find.byType(Scrollable).first);
        await tester.pump();
      }
      expect(target.hitTestable(),findsOneWidget);
      await tester.runAsync(()async{await tester.tap(target.hitTestable());});
      for(var i=0;i<100;i++) {
        await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
        await tester.pump(const Duration(milliseconds:10));
        if(find.text(expected).evaluate().isNotEmpty) {
          break;
        }
      }
      expect(find.text(expected),findsOneWidget);
    }
    await tap('Oak Grove','My classes');
    await tap('My classes','My assigned Grade One');
    await tap('My assigned Grade One','Review private homework drafts');
    await tap('Review private homework drafts','Load first homework page');
    await tap('Load first homework page','Synthetic task 1');
    await tap('Synthetic task 1',_instructions);
    final before=adapter.requests.length;
    await tap('Review creation of a private homework draft','Load current homework creation choices');
    expect(adapter.requests.length,before);
    expect(find.text(_instructions),findsNothing);
    expect(find.text('Confirm reviewed draft creation'),findsNothing);
    await tap('Load current homework creation choices','Term one');
    expect(find.text('Selected term: Term one'),findsNothing);
    expect(find.text('Request exact draft creation review'),findsNothing);
    await tap('Return to private homework','Load first homework page');
    expect(find.text(_instructions),findsNothing);
    expect(find.text('Synthetic task 1'),findsNothing);
    expect(adapter.requests.where((r)=>r.path==_list),hasLength(1));
    expect(adapter.requests.where((r)=>r.path=='$_list/${_id(1)}'),hasLength(1));
    expect(adapter.requests.every((r)=>r.method=='GET'),isTrue);
  });
}
