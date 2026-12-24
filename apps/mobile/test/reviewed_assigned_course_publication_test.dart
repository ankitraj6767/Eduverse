import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,FilledButton;
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstId;
import 'assigned_classes_test.dart' show firstAssignment,membershipPath,myClassesPath;
import 'class_roster_test.dart' show firstClassId;
import 'workspace_directory_test.dart' show allowedSchool,schoolId,failure;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _base='/api/v1/schools/$schoolId/academic-years/$firstId/classes/$firstClassId';
const _courses='$_base/learning-courses',_options='$_base/learning-options';
const _course='887d917d-3da8-42dd-879c-000000000005',_subject='887d917d-3da8-42dd-879c-000000000007';
const _detail='$_courses/$_course',_edit='$_detail/draft',_publication='$_detail/publication';
final _member={...allowedSchool,'permissions':['learning.courses.read','learning.courses.manage']};

class _PublicationFixture implements HttpClientAdapter {
  bool manage=true,assigned=true,module=true,drop=false,loseAfterPut=false,alterLesson=false,empty=false;
  String state='DRAFT',title='Fictional private course',summary='Synthetic description';
  int revision=9;
  String? badWire;
  Map<String,Object?>? receiptOverride;
  Completer<void>? putStarted,putRelease;
  final requests=<RequestOptions>[];
  int get puts=>requests.where((r)=>r.method=='PUT').length;
  Map<String,Object?> get course=>{'id':_course,'subjectId':_subject,'subjectLabel':'Science',
    'title':title,'summary':summary,'state':state,'revision':revision};
  Map<String,Object?> get detail=>{'course':course,'lessons':[
    if(!empty){'id':'887d917d-3da8-42dd-879c-000000000008','position':1,'title':'Fictional lesson',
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
      if(request.path==_publication){
        expect(request.data,{'state':'PUBLISHED','expectedRevision':9});
        state='PUBLISHED';
      }else{
        expect(request.path,_edit);
        expect(request.data,{'title':'Reviewed synthetic title','summary':'Reviewed synthetic summary','expectedRevision':9});
        title='Reviewed synthetic title';summary='Reviewed synthetic summary';
      }
      revision++;
      if(loseAfterPut) manage=false;
      putStarted?.complete();
      if(putRelease!=null) await putRelease!.future;
      return drop?response(null,status:503):response(receiptOverride??course);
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
  late _PublicationFixture api;
  late SchoolMembership school;
  late AssignedClass assigned;
  setUp(()async{
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>now);
    api=_PublicationFixture();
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
  Future<ReviewedAssignedCoursePublication> review()async=>
    directory.reviewAssignedCoursePublication(school,assigned,await known(),cancel:CancelToken());
  Future<AssignedCoursePublicationOutcome> confirm(ReviewedAssignedCoursePublication r)=>
    directory.confirmAssignedCoursePublication(school,assigned,r,cancel:CancelToken());
  Future<AssignedCoursePublicationOutcome> check(ReviewedAssignedCoursePublication r)=>
    directory.checkAssignedCoursePublication(school,assigned,r,cancel:CancelToken());

  test('known draft with persisted ordered lesson, explicit review and one publication CAS with fresh readback',()async{
    final choice=await known();
    expect(api.requests.where((r)=>r.path==_detail),isEmpty);
    final r=await directory.reviewAssignedCoursePublication(school,assigned,choice,cancel:CancelToken());
    expect(r.title,'Fictional private course');expect(r.revision,9);
    expect(r.lessonTitles,['Fictional lesson']);expect(api.puts,0);
    final prior=api.requests.where((r)=>r.path==_detail).length;
    expect(await confirm(r),AssignedCoursePublicationOutcome.recorded);
    expect(api.requests.where((r)=>r.path==_detail).length,prior+2);
    expect(api.state,'PUBLISHED');expect(api.revision,10);expect(api.puts,1);
    expect(await confirm(r),AssignedCoursePublicationOutcome.notSent);
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),[_publication]);
  });

  test('empty draft and loss of assigned manage/module deny exact review, no write',()async{
    final choice=await known();
    api.empty=true;
    await expectLater(directory.reviewAssignedCoursePublication(school,assigned,choice,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    api.empty=false;api.assigned=false;
    await expectLater(directory.reviewAssignedCoursePublication(school,assigned,choice,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    api.assigned=true;api.module=false;
    await expectLater(directory.reviewAssignedCoursePublication(school,assigned,choice,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    api.module=true;api.manage=false;
    await expectLater(directory.reviewAssignedCoursePublication(school,assigned,choice,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(api.puts,0);
  });

  test('stale revision or changed persisted lesson denies publication before dispatch',()async{
    final r=await review();
    api.revision=10;
    expect(await confirm(r),AssignedCoursePublicationOutcome.notSent);
    api.revision=9;api.alterLesson=true;
    expect(await confirm(r),AssignedCoursePublicationOutcome.notSent);
    expect(api.puts,0);
  });

  test('lost publication acknowledgement shares unresolved course fence with held metadata edit, observation only',()async{
    final choice=await known();
    final edit=await directory.reviewAssignedCourseDraft(school,assigned,choice,cancel:CancelToken());
    final held=directory.prepareAssignedCourseDraft(edit,'Reviewed synthetic title','Reviewed synthetic summary')!;
    final r=await directory.reviewAssignedCoursePublication(school,assigned,choice,cancel:CancelToken());
    api.drop=true;
    expect(await confirm(r),AssignedCoursePublicationOutcome.uncertain);
    expect(api.state,'PUBLISHED');expect(api.puts,1);
    final before=api.requests.length;
    expect(await directory.confirmAssignedCourseDraft(school,assigned,held,cancel:CancelToken()),AssignedCourseDraftOutcome.notSent);
    expect(await confirm(r),AssignedCoursePublicationOutcome.notSent);
    expect(api.puts,1);expect(api.requests.length,before);
    expect(await check(r),AssignedCoursePublicationOutcome.observed);
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),[_publication]);
    await expectLater(directory.reviewAssignedCoursePublication(school,assigned,choice,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
  });

  test('later revision or contradictory same-next immutable lesson cannot regress to observed publication',()async{
    final r=await review();api.drop=true;
    expect(await confirm(r),AssignedCoursePublicationOutcome.uncertain);
    api.alterLesson=true;
    expect(await check(r),AssignedCoursePublicationOutcome.uncertain);
    api.alterLesson=false;
    expect(await check(r),AssignedCoursePublicationOutcome.uncertain);
    expect(r.mayCheck,isFalse);expect(api.puts,1);
  });

  test('later archive cannot regress to observed publication, no retry',()async{
    final r=await review();api.drop=true;
    expect(await confirm(r),AssignedCoursePublicationOutcome.uncertain);
    api.state='ARCHIVED';api.revision=11;
    expect(await check(r),AssignedCoursePublicationOutcome.uncertain);
    api.state='PUBLISHED';api.revision=10;
    expect(await check(r),AssignedCoursePublicationOutcome.uncertain);
    expect(r.mayCheck,isFalse);expect(api.puts,1);
  });
  test('invalid exact private envelope never permits publication',()async{
    final choice=await known();
    for(final fault in ['age','coding','length']){
      api.badWire=fault;
      await expectLater(directory.reviewAssignedCoursePublication(school,assigned,choice,cancel:CancelToken()),
        failure(DirectoryFailureKind.invalidResponse));
    }
    expect(api.puts,0);
  });
  test('valid private same-next contradictory receipt latches even when exact stored point would match',()async{
    final r=await review();
    api.receiptOverride={...api.course,'state':'PUBLISHED','revision':10,'title':'Different valid title'};
    expect(await confirm(r),AssignedCoursePublicationOutcome.uncertain);
    expect(api.state,'PUBLISHED');expect(api.revision,10);
    expect(api.title,'Fictional private course');
    expect(r.mayCheck,isFalse);
    final before=api.requests.length;
    expect(await check(r),AssignedCoursePublicationOutcome.uncertain);
    expect(await confirm(r),AssignedCoursePublicationOutcome.notSent);
    expect(api.requests.length,before);expect(api.puts,1);
  });
  test('direct concurrent observation during in-flight confirmation performs no read or competing send',()async{
    final r=await review();
    final started=Completer<void>(),release=Completer<void>();
    api.putStarted=started;api.putRelease=release;
    final pending=confirm(r);
    await started.future;
    final before=api.requests.length;
    try{
      expect(api.state,'PUBLISHED');expect(api.puts,1);
      expect(r.mayCheck,isFalse);
      expect(await check(r),AssignedCoursePublicationOutcome.uncertain);
      expect(await confirm(r),AssignedCoursePublicationOutcome.notSent);
      expect(api.requests.length,before);
    }finally{release.complete();}
    expect(await pending,AssignedCoursePublicationOutcome.recorded);
    expect(api.puts,1);
  });
  test('late grant loss suppresses publication receipt and exact check',()async{
    final r=await review();api.loseAfterPut=true;
    expect(await confirm(r),AssignedCoursePublicationOutcome.uncertain);
    expect(await check(r),AssignedCoursePublicationOutcome.uncertain);
    expect(api.puts,1);
  });

  test('raw relock and same generation bearer rotation immediately discard retained review',()async{
    final r=await review();
    expect(r.title,'Fictional private course');
    final lease=await session.access(),generation=session.generation;
    final rotated=await session.access(rejected:lease);
    expect(rotated.token,'access-rotated');expect(session.generation,generation);
    expect(r.title,isNull);expect(r.lessonTitles,isEmpty);
    expect(await confirm(r),AssignedCoursePublicationOutcome.notSent);
    expect(api.puts,0);
  });
  test('raw protected relock discards review without requiring a request or listener',()async{
    final r=await review();
    session.suspendProtectedReads();
    expect(r.title,isNull);expect(r.lessonTitles,isEmpty);
    expect(await confirm(r),AssignedCoursePublicationOutcome.notSent);expect(api.puts,0);
  });

  Future<Finder> visible(WidgetTester tester,Finder target,{double step=140})async{
    if(target.hitTestable().evaluate().isEmpty){
      await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first);
      await tester.pump();
    }
    expect(target.hitTestable(),findsOneWidget);
    return target.hitTestable();
  }
  Future<void> tap(WidgetTester tester,String label,String shown,{double step=140})async{
    final target=await visible(tester,find.text(label),step:step);
    await tester.runAsync(()async{await tester.tap(target);});
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(find.text(shown).evaluate().isNotEmpty){
        break;
      }
    }
    expect(find.text(shown),findsOneWidget);
  }
  int details()=>api.requests.where((r)=>r.path==_detail).length;
  int pages()=>api.requests.where((r)=>r.path==_courses).length;
  Future<void> openPublication(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tap(tester,'Oak Grove','My classes');
    await tap(tester,'My classes','My assigned Grade One');
    await tap(tester,'My assigned Grade One','Review class courses');
    expect(pages(),0);
    await tap(tester,'Review class courses','Fictional private course');
    expect(details(),0);
    await tap(tester,'Fictional private course','Fictional lesson');
    expect(details(),1);expect(api.puts,0);
    await tap(tester,'Review private course publication','Check selected course for publication');
    expect(details(),1);expect(api.requests.where((r)=>r.path==_options),isEmpty);
    await tap(tester,'Check selected course for publication','Persisted ordered lessons: 1');
    expect(details(),2);expect(api.puts,0);
  }

  testWidgets('assigned private course publication is deliberate, one CAS then current readback and fresh parent', (tester)async{
    await openPublication(tester);
    final send=find.widgetWithText(FilledButton,'Publish reviewed course');
    await visible(tester,send);
    expect(tester.widget<FilledButton>(send).onPressed,isNull);
    await tap(tester,'I confirm publishing this exact course and its existing lessons.','Publish reviewed course',step:-140);
    expect(tester.widget<FilledButton>(send).onPressed,isNotNull);
    expect(api.puts,0);
    const accepted='Exact published course confirmed by fresh read-back. This does not establish delivery or learner progress.';
    await tap(tester,'Publish reviewed course',accepted);
    expect(api.state,'PUBLISHED');expect(api.revision,10);expect(api.puts,1);
    expect(details(),4);
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),[_publication]);
    final oldPages=pages(),oldDetails=details();
    await tap(tester,'Return to class courses','Load fresh course page',step:-140);
    expect(find.text('Fictional private course'),findsNothing);
    expect(find.text('Fictional lesson'),findsNothing);
    expect(find.text(accepted),findsNothing);
    expect(pages(),oldPages);expect(details(),oldDetails);
    await tap(tester,'Load fresh course page','Fictional private course');
    expect(pages(),oldPages+1);expect(details(),oldDetails);
    await tap(tester,'Fictional private course','Fictional lesson');
    expect(find.text('Review private course publication'),findsNothing);expect(api.puts,1);
  });

  testWidgets('back from reviewed publication clears private selection; raw relock clears a fresh review without a send',(tester)async{
    await openPublication(tester);
    await visible(tester,find.text('I confirm publishing this exact course and its existing lessons.'));
    await tester.tap(find.text('I confirm publishing this exact course and its existing lessons.').hitTestable());
    await tester.pump();
    await tap(tester,'Return to class courses','Load fresh course page',step:-140);
    expect(find.text('Fictional private course'),findsNothing);
    expect(find.text('Persisted ordered lessons: 1'),findsNothing);
    expect(api.puts,0);
    await tap(tester,'Load fresh course page','Fictional private course');
    await tap(tester,'Fictional private course','Fictional lesson');
    await tap(tester,'Review private course publication','Check selected course for publication');
    await tap(tester,'Check selected course for publication','Persisted ordered lessons: 1');
    final send=find.widgetWithText(FilledButton,'Publish reviewed course');
    await visible(tester,send);
    expect(tester.widget<FilledButton>(send).onPressed,isNull);
    final before=api.requests.length;
    session.suspendProtectedReads();
    await tester.pumpAndSettle();
    expect(find.text('Fictional private course'),findsNothing);
    expect(find.text('Persisted ordered lessons: 1'),findsNothing);
    expect(send,findsNothing);
    expect(api.requests.length,before);expect(api.puts,0);
    expect(tester.takeException(),isNull);
  });
}
