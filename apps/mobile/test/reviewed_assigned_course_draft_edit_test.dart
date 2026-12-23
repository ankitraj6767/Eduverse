import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show AppLifecycleState;
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,TextField,FilledButton;
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstId;
import 'assigned_classes_test.dart' show firstAssignment,membershipPath,myClassesPath;
import 'class_roster_test.dart' show firstClassId;
import 'workspace_directory_test.dart' show allowedSchool,schoolId,failure;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now;

const _base='/api/v1/schools/$schoolId/academic-years/$firstId/classes/$firstClassId';
const _courses='$_base/learning-courses',_options='$_base/learning-options';
const _course='887d917d-3da8-42dd-879c-000000000005',_subject='887d917d-3da8-42dd-879c-000000000007';
const _detail='$_courses/$_course',_edit='$_detail/draft';
final _member={...allowedSchool,'permissions':['learning.courses.read','learning.courses.manage']};

class _EditFixture implements HttpClientAdapter {
  bool manage=true,assigned=true,module=true,drop=false,loseAfterPut=false,alterLesson=false;
  String state='DRAFT',title='Fictional private course',summary='Synthetic description';
  int revision=9;
  String? badWire;
  final requests=<RequestOptions>[];
  int get puts=>requests.where((r)=>r.method=='PUT').length;
  Map<String,Object?> get course=>{'id':_course,'subjectId':_subject,'subjectLabel':'Science',
    'title':title,'summary':summary,'state':state,'revision':revision};
  Map<String,Object?> get detail=>{'course':course,'lessons':[
    {'id':'887d917d-3da8-42dd-879c-000000000008','position':1,'title':'Fictional lesson',
      'body':alterLesson?'changed lesson':'Original lesson text'},
  ]};
  ResponseBody response(Object? body,{int status=200,bool checkWire=false})=>
    ResponseBody.fromString(jsonEncode(body),status,headers:{
      'content-type':['application/json'],
      'cache-control':['no-store'],
      if(checkWire&&badWire=='age')'age':['2'],
      if(checkWire&&badWire=='coding')'content-encoding':['br'],
      if(checkWire&&badWire=='length')'content-length':['5'],
    });
  @override
  Future<ResponseBody> fetch(RequestOptions request,Stream<Uint8List>? data,Future<void>? cancelFuture)async{
    requests.add(request);
    expect(request.headers['Cache-Control'],'no-store');
    expect(request.headers['Authorization'],'Bearer access-initial');
    expect(request.followRedirects,isFalse);
    if(request.method=='PUT'){
      expect(request.path,_edit);
      expect(request.data,{'title':'Reviewed synthetic title','summary':'Reviewed synthetic summary','expectedRevision':9});
      title='Reviewed synthetic title';summary='Reviewed synthetic summary';revision++;
      if(loseAfterPut) manage=false;
      return drop?response(null,status:503):response(course);
    }
    expect(request.method,'GET');expect(request.data,isNull);
    switch(request.path){
      case membershipPath:return response([manage?_member:{...allowedSchool,'permissions':['learning.courses.read']}]);
      case myClassesPath:return response([if(assigned)firstAssignment]);
      case '/api/v1/schools/$schoolId/learning-capabilities':return response({'canRead':true,'canManage':manage});
      case _options:return module?response({'canManage':manage,'classLabel':firstAssignment['label'],
        'section':firstAssignment['section'],'yearLabel':firstAssignment['yearLabel'],
        'subjects':[{'id':_subject,'code':'SCI','label':'Science'}]}):response(null,status:403);
      case _courses:return response([course]);
      case _detail:return response(detail,checkWire:true);
      default:return response(null,status:404);
    }
  }
  @override
  void close({bool force=false}){}
}

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late _EditFixture api;
  late SchoolMembership school;
  late AssignedClass assigned;
  setUp(()async{
    session=WorkspaceSession(FakeAuth(),MemoryVault(),now:()=>now);
    api=_EditFixture();
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'))..httpClientAdapter=api;
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
    school=(await directory.memberships()).single;
    assigned=(await directory.myClasses(school)).single;
    api.requests.clear();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<StaffAssignedCourse> known()async=>
    (await directory.assignedStaffCourses(school,assigned,cancel:CancelToken())).items.single;
  Future<ReviewedAssignedCourseDraft> review()async =>
    directory.reviewAssignedCourseDraft(school,assigned,await known(),cancel:CancelToken());
  AssignedCourseDraftIntent intent(ReviewedAssignedCourseDraft basis)=>
    directory.prepareAssignedCourseDraft(basis,'Reviewed synthetic title','Reviewed synthetic summary')!;
  Future<AssignedCourseDraftOutcome> confirm(AssignedCourseDraftIntent i)=>
    directory.confirmAssignedCourseDraft(school,assigned,i,cancel:CancelToken());
  Future<AssignedCourseDraftOutcome> check(AssignedCourseDraftIntent i)=>
    directory.checkAssignedCourseDraft(school,assigned,i,cancel:CancelToken());

  test('explicit known draft and normalized text, one exact metadata PUT and full lesson read-back',()async{
    final choice=await known();
    expect(api.requests.where((r)=>r.path==_detail),isEmpty);
    final reviewed=await directory.reviewAssignedCourseDraft(school,assigned,choice,cancel:CancelToken());
    expect(reviewed.title,'Fictional private course');expect(reviewed.revision,9);
    expect(directory.prepareAssignedCourseDraft(reviewed,reviewed.title!,reviewed.summary!),isNull);
    expect(reviewAssignedCourseDraftText('bad\u0000','summary'),isNull);
    final i=intent(reviewed),held=intent(reviewed);
    expect(api.puts,0);
    expect(await confirm(i),AssignedCourseDraftOutcome.recorded);
    expect(api.puts,1);
    expect(await confirm(held),AssignedCourseDraftOutcome.notSent);
    expect(await confirm(i),AssignedCourseDraftOutcome.notSent);
    expect(api.requests.where((r)=>r.path==_detail).length,greaterThanOrEqualTo(3));
    expect(api.requests.where((r)=>r.method!='GET').every((r)=>r.path==_edit),isTrue);
    expect((await review()).revision,10);
    expect(api.puts,1);
  });
  test('published reader, missing assigned scope, module denial never sends edit',()async{
    api.state='PUBLISHED';
    final published=await known();
    await expectLater(directory.reviewAssignedCourseDraft(school,assigned,published,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    api.state='DRAFT';
    final choice=await known();
    api.assigned=false;
    await expectLater(directory.reviewAssignedCourseDraft(school,assigned,choice,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    api.assigned=true;api.module=false;
    await expectLater(directory.reviewAssignedCourseDraft(school,assigned,choice,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(api.puts,0);
  });
  test('stale revision or changed original lesson stops before request',()async{
    final i=intent(await review());
    api.revision++;
    expect(await confirm(i),AssignedCourseDraftOutcome.notSent);
    api.revision=9;api.alterLesson=true;
    expect(await confirm(i),AssignedCourseDraftOutcome.notSent);
    expect(api.puts,0);
  });
  test('lost response GET-only matching read, leave/reopen cannot resend',()async{
    final i=intent(await review());api.drop=true;
    expect(await confirm(i),AssignedCourseDraftOutcome.uncertain);
    expect(await check(i),AssignedCourseDraftOutcome.observed);
    expect(await confirm(i),AssignedCourseDraftOutcome.notSent);
    final choice=await known();
    await expectLater(directory.reviewAssignedCourseDraft(school,assigned,choice,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(api.puts,1);
  });
  test('later revision cannot regress into verified edit, changed lesson cannot match',()async{
    final i=intent(await review());api.drop=true;
    expect(await confirm(i),AssignedCourseDraftOutcome.uncertain);
    api.alterLesson=true;
    expect(await check(i),AssignedCourseDraftOutcome.uncertain);
    api.alterLesson=false;api.revision=11;
    expect(await check(i),AssignedCourseDraftOutcome.uncertain);
    api.revision=10;
    expect(await check(i),AssignedCourseDraftOutcome.uncertain);
    expect(api.puts,1);
  });
  test('late grant loss or relock leaves outcome unknown and no second write',()async{
    final i=intent(await review());api.loseAfterPut=true;
    expect(await confirm(i),AssignedCourseDraftOutcome.uncertain);
    expect(await check(i),AssignedCourseDraftOutcome.uncertain);
    session.suspendProtectedReads();
    expect(await check(i),AssignedCourseDraftOutcome.uncertain);
    expect(api.puts,1);
  });
  test('bad private exact response envelope rejects initial review, no write',()async{
    final choice=await known();
    for(final fault in ['age','coding','length']){
      api.badWire=fault;
      await expectLater(directory.reviewAssignedCourseDraft(school,assigned,choice,cancel:CancelToken()),
        failure(DirectoryFailureKind.invalidResponse));
    }
    expect(api.puts,0);
  });

  testWidgets('existing assigned course text edit explicit route, confirmation and fresh parent return', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    Future<Finder> visible(Finder target,{double step=140}) async {
      if(target.hitTestable().evaluate().isEmpty) {
        await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first);
        await tester.pump();
      }
      expect(target.hitTestable(),findsOneWidget);
      return target.hitTestable();
    }
    Future<void> tap(String label,String expected,{double step=140}) async {
      final target=await visible(find.text(label),step:step);
      await tester.runAsync(()async{await tester.tap(target);});
      for(var i=0;i<100;i++) {
        await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
        await tester.pump(const Duration(milliseconds:10));
        if(find.text(expected).evaluate().isNotEmpty) {
          break;
        }
      }
      expect(find.text(expected),findsOneWidget);
    }
    int details()=>api.requests.where((r)=>r.path==_detail).length;
    int pages()=>api.requests.where((r)=>r.path==_courses).length;
    await tap('Oak Grove','My classes');
    await tap('My classes','My assigned Grade One');
    await tap('My assigned Grade One','Review class courses');
    expect(pages(),0);
    await tap('Review class courses','Fictional private course');
    expect(details(),0);
    await tap('Fictional private course','Fictional lesson');
    expect(details(),1);
    await tap('Review private course title and summary edit','Check selected existing draft');
    expect(details(),1);
    expect(api.requests.where((r)=>r.path==_options),isEmpty);
    await tap('Check selected existing draft','Review proposed draft text');
    expect(details(),2);
    expect(api.puts,0);
    Future<void> enter(String label,String value) async {
      final field=find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText==label);
      await tester.enterText(await visible(field),value);
      await tester.pump();
    }
    await enter('Draft title','Reviewed synthetic title');
    await enter('Draft summary','Reviewed synthetic summary');
    await tap('Review proposed draft text','Proposed title');
    final send=find.widgetWithText(FilledButton,'Save reviewed draft text');
    await visible(send);
    expect(tester.widget<FilledButton>(send).onPressed,isNull);
    await tap('I confirm changing only this exact private draft text.','Save reviewed draft text',step:-140);
    expect(tester.widget<FilledButton>(send).onPressed,isNotNull);
    expect(api.puts,0);
    const verified='Exact private draft edit confirmed by fresh read-back. No publication was requested.';
    await tap('Save reviewed draft text',verified);
    expect(api.puts,1);
    expect(details(),greaterThanOrEqualTo(4));
    expect(api.requests.where((r)=>r.method!='GET').every((r)=>r.path==_edit),isTrue);
    final lastDetails=details(),lastPages=pages();
    await tap('Return to class courses','Load fresh course page',step:-140);
    expect(find.text('Fictional lesson'),findsNothing);
    expect(find.text('Fictional private course'),findsNothing);
    expect(find.text(verified),findsNothing);
    expect(details(),lastDetails);expect(pages(),lastPages);
    await tap('Load fresh course page','Reviewed synthetic title');
    expect(pages(),lastPages+1);expect(details(),lastDetails);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);
    expect(find.text('Reviewed synthetic title'),findsNothing);
    expect(api.puts,1);
  });
}
