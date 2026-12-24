import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,FilledButton;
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

class _ArchiveFixture implements HttpClientAdapter {
  bool manage=true,assigned=true,module=true,drop=false,loseAfterPut=false,alterLesson=false,empty=false,commit=true,priorAfterReceipt=false;
  String state='PUBLISHED',title='Fictional private course',summary='Synthetic description';
  int revision=9;
  String? badWire;
  bool unsafeReceipt=false;
  Map<String,Object?>? receiptOverride,pointOverride;
  String bearer='Bearer access-initial';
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
    expect(request.headers['Authorization'],bearer);
    expect(request.followRedirects,isFalse);
    if(request.method=='PUT'){
      if(request.path==_publication){
        final desired=state=='DRAFT'?'PUBLISHED':'ARCHIVED';
        expect(request.data,{'state':desired,'expectedRevision':revision});
        final prior=detail;
        if(commit){state=desired;revision++;}
        if(priorAfterReceipt){pointOverride=prior;}
      }else{
        expect(request.path,_edit);
        expect(request.data,{'title':'Reviewed synthetic title','summary':'Reviewed synthetic summary','expectedRevision':9});
        title='Reviewed synthetic title';summary='Reviewed synthetic summary';revision++;
      }
      if(loseAfterPut) manage=false;
      putStarted?.complete();
      if(putRelease!=null) await putRelease!.future;
      if(drop){return response(null,status:503);}
      if(unsafeReceipt){return ResponseBody.fromString(jsonEncode(course),200,headers:{'content-type':['application/json'],'cache-control':['public']});}
      return response(receiptOverride??course);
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
      case _detail:return response(pointOverride??detail,checkWire:true);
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
  late _ArchiveFixture api;
  late SchoolMembership school;
  late AssignedClass assigned;
  setUp(()async{
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>now);
    api=_ArchiveFixture();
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
  Future<ReviewedAssignedCourseArchive> review()async=>
    directory.reviewAssignedCourseArchive(school,assigned,await known(),cancel:CancelToken());
  Future<AssignedCourseArchiveOutcome> confirm(ReviewedAssignedCourseArchive r)=>
    directory.confirmAssignedCourseArchive(school,assigned,r,confirmed:true,cancel:CancelToken());
  Future<AssignedCourseArchiveOutcome> check(ReviewedAssignedCourseArchive r)=>
    directory.checkAssignedCourseArchive(school,assigned,r,cancel:CancelToken());

  int details()=>api.requests.where((r)=>r.path==_detail).length;

  test('selected published exact course and ordered lessons, explicit checkbox, one existing ARCHIVED CAS and exact point',()async{
    final choice=await known();
    expect(details(),0);
    final r=await directory.reviewAssignedCourseArchive(school,assigned,choice,cancel:CancelToken());
    final competing=await directory.reviewAssignedCourseArchive(school,assigned,choice,cancel:CancelToken());
    expect(r.title,'Fictional private course');expect(r.revision,9);
    expect(r.lessonTitles,['Fictional lesson']);expect(api.puts,0);expect(details(),2);
    final before=api.requests.length;
    expect(await directory.confirmAssignedCourseArchive(school,assigned,r,confirmed:false,cancel:CancelToken()),AssignedCourseArchiveOutcome.notSent);
    expect(api.requests.length,before);
    expect(await confirm(r),AssignedCourseArchiveOutcome.recorded);
    expect(details(),4);expect(api.state,'ARCHIVED');expect(api.revision,10);expect(api.puts,1);
    final after=api.requests.length;
    expect(await confirm(r),AssignedCourseArchiveOutcome.notSent);
    expect(await confirm(competing),AssignedCourseArchiveOutcome.notSent);
    expect(await check(r),AssignedCourseArchiveOutcome.uncertain);
    expect(api.requests.length,after);
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),[_publication]);
  });

  test('only exact selected published course and current assigned manage, no broad/read-only substitution',()async{
    final choice=await known();
    final reader=SchoolMembership.fromJson({...allowedSchool,'permissions':['learning.courses.read','academics.manage']});
    final before=api.requests.length;
    await expectLater(directory.reviewAssignedCourseArchive(reader,assigned,choice,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.length,before);
    for(final state in ['DRAFT','ARCHIVED']){
      api.state=state;
      final selected=await known();
      expect(directory.canReviewAssignedCourseArchive(school,assigned,selected),isFalse);
      await expectLater(directory.reviewAssignedCourseArchive(school,assigned,selected,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    }
    api.state='PUBLISHED';api.assigned=false;
    await expectLater(directory.reviewAssignedCourseArchive(school,assigned,choice,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    api.assigned=true;api.module=false;
    await expectLater(directory.reviewAssignedCourseArchive(school,assigned,choice,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    api.module=true;api.manage=false;
    await expectLater(directory.reviewAssignedCourseArchive(school,assigned,choice,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    expect(api.puts,0);
  });

  test('current complete selected immutable revision/lesson drift and late assignment or manage loss stop before CAS',()async{
    final r=await review();
    api.revision=10;expect(await confirm(r),AssignedCourseArchiveOutcome.notSent);
    api.revision=9;api.alterLesson=true;expect(await confirm(r),AssignedCourseArchiveOutcome.notSent);
    api.alterLesson=false;api.assigned=false;expect(await confirm(r),AssignedCourseArchiveOutcome.notSent);
    api.assigned=true;api.manage=false;expect(await confirm(r),AssignedCourseArchiveOutcome.notSent);
    expect(api.puts,0);
  });

  test('lost existing publication blocks archive even after exact published page; shared course fence',()async{
    api.state='DRAFT';
    final choice=await known();
    final publication=await directory.reviewAssignedCoursePublication(school,assigned,choice,cancel:CancelToken());
    api.drop=true;
    expect(await directory.confirmAssignedCoursePublication(school,assigned,publication,cancel:CancelToken()),AssignedCoursePublicationOutcome.uncertain);
    expect(api.state,'PUBLISHED');expect(api.revision,10);expect(api.puts,1);
    final current=await known(),before=api.requests.length;
    expect(directory.canReviewAssignedCourseArchive(school,assigned,current),isFalse);
    await expectLater(directory.reviewAssignedCourseArchive(school,assigned,current,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.length,before);
    expect(await directory.checkAssignedCoursePublication(school,assigned,publication,cancel:CancelToken()),AssignedCoursePublicationOutcome.observed);
    expect(api.puts,1);
  });

  test('known completed publication permits only fresh archive review at advanced revision',()async{
    api.state='DRAFT';
    final publish=await directory.reviewAssignedCoursePublication(school,assigned,await known(),cancel:CancelToken());
    expect(await directory.confirmAssignedCoursePublication(school,assigned,publish,cancel:CancelToken()),AssignedCoursePublicationOutcome.recorded);
    expect(api.state,'PUBLISHED');expect(api.revision,10);
    final archive=await review();expect(archive.revision,10);
    expect(await confirm(archive),AssignedCourseArchiveOutcome.recorded);
    expect(api.state,'ARCHIVED');expect(api.revision,11);expect(api.puts,2);
  });

  test('lost archive response: explicit read-only matching observation, no subsequent send',()async{
    final r=await review();api.drop=true;
    expect(await confirm(r),AssignedCourseArchiveOutcome.uncertain);
    expect(r.mayCheck,isTrue);expect(api.puts,1);
    final before=api.requests.length;
    expect(await check(r),AssignedCourseArchiveOutcome.observed);
    expect(api.requests.skip(before).every((r)=>r.method=='GET'),isTrue);
    expect(await confirm(r),AssignedCourseArchiveOutcome.notSent);
    expect(api.puts,1);expect(r.mayCheck,isFalse);
  });

  test('lost no-commit permits original observation only; pending fence remains across fresh selection',()async{
    final r=await review();api.drop=true;api.commit=false;
    expect(await confirm(r),AssignedCourseArchiveOutcome.uncertain);
    expect(await check(r),AssignedCourseArchiveOutcome.uncertain);expect(r.mayCheck,isTrue);
    final renewed=await known(),before=api.requests.length;
    await expectLater(directory.reviewAssignedCourseArchive(school,assigned,renewed,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    expect(await confirm(r),AssignedCourseArchiveOutcome.notSent);
    expect(api.requests.length,before);expect(api.state,'PUBLISHED');expect(api.revision,9);expect(api.puts,1);
  });

  for(final fault in ['age','coding','length']){
    test('unsafe $fault private point rejects review and no write',()async{
      final choice=await known();api.badWire=fault;
      await expectLater(directory.reviewAssignedCourseArchive(school,assigned,choice,cancel:CancelToken()),failure(DirectoryFailureKind.invalidResponse));
      expect(api.puts,0);
    });
  }

  test('unprivate matching receipt remains unknown until explicit exact GET-only observation',()async{
    final r=await review();api.unsafeReceipt=true;
    expect(await confirm(r),AssignedCourseArchiveOutcome.uncertain);expect(r.mayCheck,isTrue);
    expect(api.state,'ARCHIVED');expect(api.revision,10);expect(api.puts,1);
    expect(await check(r),AssignedCourseArchiveOutcome.observed);expect(api.puts,1);
  });

  test('valid private wrong receipt cannot regress to exact stored match',()async{
    final r=await review();
    api.receiptOverride={...api.course,'state':'ARCHIVED','revision':10,'title':'Different valid title'};
    expect(await confirm(r),AssignedCourseArchiveOutcome.uncertain);
    expect(r.mayCheck,isFalse);expect(api.revision,10);expect(api.state,'ARCHIVED');
    final before=api.requests.length;
    expect(await check(r),AssignedCourseArchiveOutcome.uncertain);
    expect(await confirm(r),AssignedCourseArchiveOutcome.notSent);
    expect(api.requests.length,before);expect(api.puts,1);
  });

  test('exact valid receipt then prior published snapshot permanently contradicts',()async{
    final r=await review();api.priorAfterReceipt=true;
    expect(await confirm(r),AssignedCourseArchiveOutcome.uncertain);
    expect(r.mayCheck,isFalse);expect(api.revision,10);expect(api.state,'ARCHIVED');expect(details(),3);
    api.pointOverride=null;final before=api.requests.length;
    expect(await check(r),AssignedCourseArchiveOutcome.uncertain);
    expect(await confirm(r),AssignedCourseArchiveOutcome.notSent);
    expect(api.requests.length,before);expect(api.puts,1);
  });

  for(final difference in ['id','subject','lesson','later']){
    test('lost response then structurally valid contradictory $difference cannot regress to matching point',()async{
      final r=await review();api.drop=true;
      expect(await confirm(r),AssignedCourseArchiveOutcome.uncertain);
      if(difference=='id'){
        api.pointOverride={...api.detail,'course':{...api.course,'id':_subject,'revision':9,'state':'PUBLISHED'}};
      }else if(difference=='subject'){
        api.pointOverride={...api.detail,'course':{...api.course,'subjectId':_course,'revision':9,'state':'PUBLISHED'}};
      }else if(difference=='lesson'){
        api.alterLesson=true;
      }else{api.revision=11;}
      expect(await check(r),AssignedCourseArchiveOutcome.uncertain);expect(r.mayCheck,isFalse);
      api.pointOverride=null;api.alterLesson=false;api.revision=10;
      final before=api.requests.length;
      expect(await check(r),AssignedCourseArchiveOutcome.uncertain);
      expect(await confirm(r),AssignedCourseArchiveOutcome.notSent);
      expect(api.requests.length,before);expect(api.puts,1);
    });
  }
  test('concurrent observation and repeated confirmation perform no traffic while PUT held',()async{
    final r=await review(),started=Completer<void>(),release=Completer<void>();
    api.putStarted=started;api.putRelease=release;
    final pending=confirm(r);await started.future;
    try{
      final before=api.requests.length;
      expect(await check(r),AssignedCourseArchiveOutcome.uncertain);
      expect(await confirm(r),AssignedCourseArchiveOutcome.notSent);
      expect(api.requests.length,before);expect(api.puts,1);
    }finally{release.complete();}
    expect(await pending,AssignedCourseArchiveOutcome.recorded);expect(api.puts,1);
  });
  test('late current grant loss suppresses receipt and exact observation without resend',()async{
    final r=await review();api.loseAfterPut=true;
    expect(await confirm(r),AssignedCourseArchiveOutcome.uncertain);
    expect(await check(r),AssignedCourseArchiveOutcome.uncertain);
    expect(await confirm(r),AssignedCourseArchiveOutcome.notSent);expect(api.puts,1);
  });
  for(final rotate in [false,true]){
    test('raw invalidation (rotate=$rotate) immediately clears retained review and blocks any write',()async{
      final r=await review(),lease=await session.access();
      if(rotate){
        final generation=session.generation;
        final rotated=await session.access(rejected:lease);
        expect(rotated.token,'access-rotated');expect(session.generation,generation);
        api.bearer='Bearer access-rotated';
      }else{
        final epoch=session.suspendProtectedReads();
        await session.resumeProtectedReads(epoch,revalidate:false);
      }
      expect(r.title,isNull);expect(r.summary,isNull);expect(r.lessonTitles,isEmpty);
      final before=api.requests.length;
      expect(await confirm(r),AssignedCourseArchiveOutcome.notSent);
      expect(await check(r),AssignedCourseArchiveOutcome.uncertain);
      expect(api.requests.length,before);expect(api.puts,0);
    });
  }

  Future<Finder> visible(WidgetTester tester,Finder target,{double step=140})async{
    if(target.hitTestable().evaluate().isEmpty){
      if(target.evaluate().length==1){await tester.ensureVisible(target);await tester.pump();}
      else{await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first);await tester.pump();}
    }
    expect(target.hitTestable(),findsOneWidget);return target.hitTestable();
  }
  Future<void> tap(WidgetTester tester,String label,String shown,{double step=140})async{
    final target=await visible(tester,find.text(label),step:step);
    await tester.runAsync(()async{await tester.tap(target);});
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(find.text(shown).evaluate().isNotEmpty){break;}
    }
    expect(find.text(shown),findsOneWidget);
  }
  Future<void> openCourse(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tap(tester,'Oak Grove','My classes');
    await tap(tester,'My classes','My assigned Grade One');
    await tap(tester,'My assigned Grade One','Review class courses');
    await tap(tester,'Review class courses','Fictional private course');
    await tap(tester,'Fictional private course','Fictional lesson');
    expect(details(),1);expect(api.puts,0);
  }
  Future<void> openArchive(WidgetTester tester)async{
    await openCourse(tester);
    final before=api.requests.length;
    await tap(tester,'Review archiving this published course','Check selected published course for archive');
    expect(api.requests.length,before);expect(api.puts,0);
    final load=await visible(tester,find.text('Check selected published course for archive'));
    await tester.runAsync(()async{await tester.tap(load);});
    final heading=find.text('Published course revision 9');
    final send=find.widgetWithText(FilledButton,'Archive reviewed course');
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty){break;}
    }
    expect(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty,isTrue);
    final trace=api.requests.skip(before).toList();
    expect(trace.map((r)=>r.path),[membershipPath,myClassesPath,_options,_detail,membershipPath,myClassesPath,_options]);
    for(final r in trace){
      expect(r.method,'GET');expect(r.data,isNull);expect(r.queryParameters,isEmpty);
      expect(r.headers['Authorization'],api.bearer);expect(r.headers['Cache-Control'],'no-store');expect(r.followRedirects,isFalse);
    }
    await visible(tester,heading,step:-140);
    await visible(tester,find.text('Fictional private course'));
    await visible(tester,find.text('Persisted ordered lessons: 1'));
    await visible(tester,find.text('1. Fictional lesson'));
    await visible(tester,find.text('I confirm archiving only this exact published course.'));
    await visible(tester,send);
    expect(tester.widget<FilledButton>(send).onPressed,isNull);
    expect(details(),2);expect(api.puts,0);
  }
  testWidgets('real assigned course archive explicit review checkbox, one CAS and exact current readback; return fresh page',(tester)async{
    await openArchive(tester);
    final send=find.widgetWithText(FilledButton,'Archive reviewed course');
    await tap(tester,'I confirm archiving only this exact published course.','Archive reviewed course',step:-140);
    expect(tester.widget<FilledButton>(send).onPressed,isNotNull);expect(api.puts,0);
    const accepted='Exact archived course and unchanged lessons confirmed by fresh read-back. No learner progress change is established.';
    await tap(tester,'Archive reviewed course',accepted);
    expect(api.state,'ARCHIVED');expect(api.revision,10);expect(api.puts,1);expect(details(),4);
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),[_publication]);
    final after=api.requests.length;
    await tap(tester,'Return to class courses','Load fresh course page',step:-140);
    expect(api.requests.length,after);expect(find.text(accepted),findsNothing);
    expect(find.text('Fictional private course'),findsNothing);expect(find.text('1. Fictional lesson'),findsNothing);
    await tap(tester,'Load fresh course page','Fictional private course');
    await tap(tester,'Fictional private course','Fictional lesson');
    await visible(tester,find.text('Science · Archived'),step:-140);
    await visible(tester,find.text('Back to courses'));
    expect(find.text('Review archiving this published course'),findsNothing);
    expect(api.puts,1);expect(tester.takeException(),isNull);
  });
  testWidgets('read-only published course stays readable but no archive action',(tester)async{
    api.manage=false;await openCourse(tester);
    await visible(tester,find.text('Science · Published'),step:-140);
    await visible(tester,find.text('Back to courses'));
    expect(find.text('Review archiving this published course'),findsNothing);
    expect(api.puts,0);expect(tester.takeException(),isNull);
  });
  testWidgets('late current assignment revoke prevents archive submission',(tester)async{
    await openArchive(tester);
    await tap(tester,'I confirm archiving only this exact published course.','Archive reviewed course',step:-140);
    api.assigned=false;
    await tap(tester,'Archive reviewed course','No archive request was sent by this confirmation. Return for a fresh course review.');
    expect(api.puts,0);expect(api.state,'PUBLISHED');expect(tester.takeException(),isNull);
  });
  for(final rotate in [false,true]){
    testWidgets('raw scope invalidation (rotate=$rotate) clears parent and archive child; explicit fresh class required',(tester)async{
      await openArchive(tester);
      await tap(tester,'I confirm archiving only this exact published course.','Archive reviewed course',step:-140);
      final before=api.requests.length;
      if(rotate){
        final lease=await session.access(),generation=session.generation;
        final rotated=await session.access(rejected:lease);
        expect(rotated.token,'access-rotated');expect(session.generation,generation);
        api.bearer='Bearer access-rotated';
      }else{
        final epoch=session.suspendProtectedReads();
        await session.resumeProtectedReads(epoch,revalidate:false);
      }
      await tester.pumpAndSettle();
      expect(find.text('Fresh school and class selection required'),findsOneWidget);
      expect(find.text('Fictional private course'),findsNothing);
      expect(find.text('Fictional lesson'),findsNothing);
      expect(find.text('1. Fictional lesson'),findsNothing);
      expect(find.text('Archive reviewed course'),findsNothing);
      expect(find.text('My assigned Grade One'),findsNothing);
      expect(api.requests.length,before);expect(api.puts,0);
      await tap(tester,'Load fresh schools and classes','Oak Grove');
      await tap(tester,'Oak Grove','My classes');
      await tap(tester,'My classes','My assigned Grade One');
      expect(api.requests.skip(before).map((r)=>r.path),[membershipPath,myClassesPath]);
      for(final r in api.requests.skip(before)){
        expect(r.method,'GET');expect(r.headers['Authorization'],api.bearer);
      }
      await tap(tester,'My assigned Grade One','Review class courses');
      await tap(tester,'Review class courses','Fictional private course');
      await tap(tester,'Fictional private course','Fictional lesson');
      final exact=api.requests.length;
      await tap(tester,'Review archiving this published course','Check selected published course for archive');
      expect(api.requests.length,exact);expect(api.puts,0);
      expect(find.text('Archive reviewed course'),findsNothing);
      expect(find.text('Published course revision 9'),findsNothing);
      expect(tester.takeException(),isNull);
    });
  }
}
