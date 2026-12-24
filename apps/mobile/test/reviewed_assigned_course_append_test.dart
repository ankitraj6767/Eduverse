import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,FilledButton,TextField;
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
const _detail='$_courses/$_course';
final _member={...allowedSchool,'permissions':['learning.courses.read','learning.courses.manage']};

class _AppendReviewFixture implements HttpClientAdapter {
  bool manage=true,assigned=true,module=true;
  int lessonCount=1;
  bool drop=false,lateGrantLoss=false,alterPrior=false;
  int postStatus=201;
  Future<void> Function()? afterPost;
  Map<String,Object?>? tail,receiptOverride;
  String state='DRAFT',title='Fictional private course',summary='Synthetic description';
  int revision=9;
  final requests=<RequestOptions>[];
  int get writes=>requests.where((r)=>r.method!='GET').length;
  Map<String,Object?> get course=>{'id':_course,'subjectId':_subject,'subjectLabel':'Science',
    'title':title,'summary':summary,'state':state,'revision':revision};
  Map<String,Object?> get detail=>{'course':course,'lessons':[
    for(var i=1;i<=lessonCount;i++){'id':'887d917d-3da8-42dd-879c-${i.toString().padLeft(12,'0')}','position':i,
      'title':'Fictional lesson $i','body':alterPrior?'Changed prior body':'Original lesson text $i'},
    ?tail,
  ]};
  ResponseBody response(Object? body,{int status=200})=>
    ResponseBody.fromString(jsonEncode(body),status,headers:{
      'content-type':['application/json'],
      'cache-control':['no-store'],
    });
  @override
  Future<ResponseBody> fetch(RequestOptions request,Stream<Uint8List>? data,Future<void>? cancelFuture)async{
    requests.add(request);
    expect(request.headers['Cache-Control'],'no-store');
    expect(request.headers['Authorization'],'Bearer access-initial');
    expect(request.followRedirects,isFalse);
    if(request.method=='POST'){
      expect(request.path,'$_detail/lessons');expect(request.queryParameters,isEmpty);
      expect(request.data,{'title':'New lesson','body':'Body\nSecond line','expectedRevision':9});
      tail={'id':'887d917d-3da8-42dd-879c-000000000999','position':lessonCount+1,
        'title':'New lesson','body':'Body\nSecond line'};
      revision++;
      if(lateGrantLoss)manage=false;
      await afterPost?.call();
      return drop?response(null,status:503):response(receiptOverride??tail,status:postStatus);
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
      case _detail:return response(detail);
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
  late _AppendReviewFixture api;
  late SchoolMembership school;
  late AssignedClass assigned;
  setUp(()async{
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>now);
    api=_AppendReviewFixture();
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
  Future<ReviewedAssignedCourseAppend> review()async=>
    directory.reviewAssignedCourseAppend(school,assigned,await known(),'  New lesson  ','  Body\nSecond line  ',cancel:CancelToken());


  Future<AssignedCourseAppendOutcome> confirm(ReviewedAssignedCourseAppend r)=>
    directory.confirmAssignedCourseAppend(school,assigned,r,cancel:CancelToken());
  Future<AssignedCourseAppendOutcome> check(ReviewedAssignedCourseAppend r)=>
    directory.checkAssignedCourseAppend(school,assigned,r,cancel:CancelToken());

  test('native text normalization validates raw limits and Java strip, preserves NBSP and multiline',(){
    expect(reviewAssignedCourseAppendText(' \u2000Title\t',' \u2000Body\nSecond\t '),
      (title:'Title',body:'Body\nSecond'));
    expect(reviewAssignedCourseAppendText('\u00a0Title\u00a0','Body\u202f'),
      (title:'\u00a0Title\u00a0',body:'Body\u202f'));
    expect(reviewAssignedCourseAppendText('a'*140,'b'*18000),isNotNull);
    expect(reviewAssignedCourseAppendText('a'*140+' ','valid'),isNull);
    expect(reviewAssignedCourseAppendText('valid','b'*18001),isNull);
    expect(reviewAssignedCourseAppendText('title\ninside','body'),isNull);
    expect(reviewAssignedCourseAppendText('title','body\u0085inside'),isNull);
    expect(reviewAssignedCourseAppendText('  ','body'),isNull);
  });
  test('review known ordered draft with exact normalized new text, no write',()async{
    final r=await review();
    expect(r.courseTitle,'Fictional private course');expect(r.revision,9);
    expect(r.nextPosition,2);expect(r.lessonTitles,['Fictional lesson 1']);
    expect(r.reviewedText,(title:'New lesson',body:'Body\nSecond line'));
    expect(api.writes,0);
  });
  test('empty draft allowed and 200 existing lessons denied without write',()async{
    api.lessonCount=0;final r=await review();expect(r.nextPosition,1);r.forget();
    api.lessonCount=200;
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(api.writes,0);
  });
  test('loss of exact assignment or manage/module, changed course, published draft deny review',()async{
    final choice=await known();
    Future<ReviewedAssignedCourseAppend> selected()=>directory.reviewAssignedCourseAppend(school,assigned,choice,'Title','Body',cancel:CancelToken());
    api.assigned=false;await expectLater(selected(),failure(DirectoryFailureKind.forbidden));
    api.assigned=true;api.manage=false;await expectLater(selected(),failure(DirectoryFailureKind.forbidden));
    api.manage=true;api.module=false;await expectLater(selected(),failure(DirectoryFailureKind.forbidden));
    api.module=true;api.revision=10;await expectLater(selected(),failure(DirectoryFailureKind.forbidden));
    api.revision=9;api.state='PUBLISHED';await expectLater(selected(),failure(DirectoryFailureKind.forbidden));
    expect(api.writes,0);
  });
  test('raw relock clears private reviewed course and proposed lesson text',()async{
    final r=await review();session.suspendProtectedReads();
    expect(r.courseTitle,isNull);expect(r.reviewedText,isNull);expect(r.lessonTitles,isEmpty);
    expect(r.revision,isNull);expect(r.nextPosition,isNull);expect(api.writes,0);
  });

  test('199 existing ordered lessons permit exact one HTTP201 append with independent full readback',()async{
    api.lessonCount=199;
    final r=await review();expect(r.nextPosition,200);expect(r.lessonTitles.length,199);
    final before=api.requests.where((x)=>x.path==_detail).length;
    expect(await confirm(r),AssignedCourseAppendOutcome.recorded);
    expect(api.requests.where((x)=>x.path==_detail).length,before+2);
    expect(api.revision,10);expect(api.tail?['position'],200);
    expect(await confirm(r),AssignedCourseAppendOutcome.notSent);
    expect(api.requests.where((x)=>x.method!='GET').map((x)=>x.path),['$_detail/lessons']);
  });
  test('late full cap, prior change, assigned grant loss before send are rejected',()async{
    api.lessonCount=199;final r=await review();
    api.lessonCount=200;expect(await confirm(r),AssignedCourseAppendOutcome.notSent);
    api.lessonCount=199;api.alterPrior=true;expect(await confirm(r),AssignedCourseAppendOutcome.notSent);
    api.alterPrior=false;api.manage=false;expect(await confirm(r),AssignedCourseAppendOutcome.notSent);
    api.manage=true;api.assigned=false;expect(await confirm(r),AssignedCourseAppendOutcome.notSent);
    expect(api.writes,0);
  });
  test('lost response observation is noncausal; same course draft publication and edit fence held',()async{
    final choice=await known();
    final edit=await directory.reviewAssignedCourseDraft(school,assigned,choice,cancel:CancelToken());
    final held=directory.prepareAssignedCourseDraft(edit,'Reviewed title','Reviewed summary')!;
    final pub=await directory.reviewAssignedCoursePublication(school,assigned,choice,cancel:CancelToken());
    final r=await directory.reviewAssignedCourseAppend(school,assigned,choice,'New lesson','Body\nSecond line',cancel:CancelToken());
    api.drop=true;
    expect(await confirm(r),AssignedCourseAppendOutcome.uncertain);
    expect(await directory.confirmAssignedCourseDraft(school,assigned,held,cancel:CancelToken()),AssignedCourseDraftOutcome.notSent);
    expect(await directory.confirmAssignedCoursePublication(school,assigned,pub,cancel:CancelToken()),AssignedCoursePublicationOutcome.notSent);
    expect(await confirm(r),AssignedCourseAppendOutcome.notSent);
    expect(await check(r),AssignedCourseAppendOutcome.observed);expect(api.writes,1);
    expect(await confirm(r),AssignedCourseAppendOutcome.notSent);expect(api.writes,1);
  });
  test('valid contradictory exact-position receipt blocks GET recovery and resend',()async{
    final r=await review();
    api.receiptOverride={'id':'887d917d-3da8-42dd-879c-000000000998','position':2,
      'title':'Different title','body':'Body\nSecond line'};
    expect(await confirm(r),AssignedCourseAppendOutcome.uncertain);
    expect(r.mayCheck,isFalse);
    final count=api.requests.length;
    expect(await check(r),AssignedCourseAppendOutcome.uncertain);
    expect(await confirm(r),AssignedCourseAppendOutcome.notSent);
    expect(api.requests.length,count);expect(api.writes,1);
  });
  test('receipt ID differs from fresh appended tail; contradiction remains latched',()async{
    final r=await review();
    api.receiptOverride={'id':'887d917d-3da8-42dd-879c-000000000998','position':2,
      'title':'New lesson','body':'Body\nSecond line'};
    expect(await confirm(r),AssignedCourseAppendOutcome.uncertain);
    expect(r.mayCheck,isFalse);expect(await check(r),AssignedCourseAppendOutcome.uncertain);
    expect(api.writes,1);
  });
  test('malformed HTTP201 receipt permits only independent GET observation',()async{
    final r=await review();api.receiptOverride={'id':'invalid'};
    expect(await confirm(r),AssignedCourseAppendOutcome.uncertain);
    expect(await check(r),AssignedCourseAppendOutcome.observed);
    expect(await confirm(r),AssignedCourseAppendOutcome.notSent);expect(api.writes,1);
  });
  test('HTTP200 cannot stand as native append receipt even if matching body',()async{
    final r=await review();api.postStatus=200;
    expect(await confirm(r),AssignedCourseAppendOutcome.uncertain);
    expect(await check(r),AssignedCourseAppendOutcome.observed);expect(api.writes,1);
  });
  test('late post grant loss suppresses receipt and observation',()async{
    final r=await review();api.lateGrantLoss=true;
    expect(await confirm(r),AssignedCourseAppendOutcome.uncertain);
    expect(await check(r),AssignedCourseAppendOutcome.uncertain);expect(api.writes,1);
  });
  test('same generation bearer refresh clears pending proposed text and prevents POST',()async{
    final r=await review(),lease=await session.access(),generation=session.generation;
    final rotated=await session.access(rejected:lease);
    expect(rotated.token,'access-rotated');expect(session.generation,generation);
    expect(r.reviewedText,isNull);expect(r.lessonTitles,isEmpty);
    expect(await confirm(r),AssignedCourseAppendOutcome.notSent);expect(api.writes,0);
  });
  test('same generation bearer loss during POST suppresses response and all retry',()async{
    final r=await review(),lease=await session.access(),generation=session.generation;
    api.afterPost=()async{
      final refreshed=await session.access(rejected:lease);
      expect(refreshed.token,'access-rotated');expect(session.generation,generation);
    };
    expect(await confirm(r),AssignedCourseAppendOutcome.uncertain);
    expect(r.reviewedText,isNull);expect(await check(r),AssignedCourseAppendOutcome.uncertain);
    expect(await confirm(r),AssignedCourseAppendOutcome.notSent);expect(api.writes,1);
  });
  test('fresh readback applies exact immutable prefix, rejects changed prior body',()async{
    final r=await review();
    api.afterPost=()async{api.alterPrior=true;};
    expect(await confirm(r),AssignedCourseAppendOutcome.uncertain);
    expect(r.mayCheck,isFalse);expect(await check(r),AssignedCourseAppendOutcome.uncertain);
    expect(api.writes,1);
  });

  test('lost append followed by later revision never becomes observed after regressing',()async{
    final r=await review();api.drop=true;
    expect(await confirm(r),AssignedCourseAppendOutcome.uncertain);
    api.revision=11;expect(await check(r),AssignedCourseAppendOutcome.uncertain);
    expect(r.mayCheck,isFalse);api.revision=10;
    final count=api.requests.length;
    expect(await check(r),AssignedCourseAppendOutcome.uncertain);
    expect(api.requests.length,count);expect(api.writes,1);
  });
  test('concurrent confirmation and GET recovery cannot send or read while POST unresolved',()async{
    final r=await review(),started=Completer<void>(),release=Completer<void>();
    api.afterPost=()async{started.complete();await release.future;};
    final pending=confirm(r);await started.future;
    try{
      final before=api.requests.length;
      expect(r.mayCheck,isFalse);
      expect(await confirm(r),AssignedCourseAppendOutcome.notSent);
      expect(await check(r),AssignedCourseAppendOutcome.uncertain);
      expect(api.requests.length,before);expect(api.writes,1);
    }finally{release.complete();}
    expect(await pending,AssignedCourseAppendOutcome.recorded);expect(api.writes,1);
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
      if(find.text(shown).evaluate().isNotEmpty){break;}
    }
    expect(find.text(shown),findsOneWidget);
  }
  int details()=>api.requests.where((r)=>r.path==_detail).length;
  Future<void> openCourse(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tap(tester,'Oak Grove','My classes');
    await tap(tester,'My classes','My assigned Grade One');
    await tap(tester,'My assigned Grade One','Review class courses');
    await tap(tester,'Review class courses','Fictional private course');
    await tap(tester,'Fictional private course','Fictional lesson 1');
    expect(details(),1);expect(api.writes,0);
  }
  Future<void> openAppend(WidgetTester tester)async{
    await openCourse(tester);
    await tap(tester,'Review one new private lesson','Check exact draft and review new lesson');
    expect(details(),1);expect(api.writes,0);
    final fields=find.byType(TextField);
    expect(fields,findsNWidgets(2));
    await tester.enterText(fields.first,'  New lesson  ');
    await tester.enterText(fields.last,'  Body\nSecond line  ');
    await tester.pump();
  }
  Future<void> reviewAppend(WidgetTester tester)async{
    await openAppend(tester);
    await tap(tester,'Check exact draft and review new lesson','New lesson position: 2');
    expect(details(),2);expect(api.writes,0);
    await visible(tester,find.text('Body\nSecond line'));
  }
  testWidgets('selected private draft exact new lesson needs independent checkbox and one POST201',(tester)async{
    await reviewAppend(tester);
    final send=find.widgetWithText(FilledButton,'Append reviewed private lesson');
    await visible(tester,send);
    expect(tester.widget<FilledButton>(send).onPressed,isNull);
    await tap(tester,'I confirm appending this one exact lesson to the private draft.','Append reviewed private lesson',step:-140);
    expect(tester.widget<FilledButton>(send).onPressed,isNotNull);
    expect(api.writes,0);
    const saved='Exact new private lesson confirmed by fresh read-back. No course publication was requested.';
    await tap(tester,'Append reviewed private lesson',saved);
    expect(api.writes,1);expect(details(),4);expect(api.state,'DRAFT');expect(api.revision,10);
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),['$_detail/lessons']);
    expect(api.tail?['position'],2);expect(api.tail?['body'],'Body\nSecond line');
    await tap(tester,'Return to class courses','Load fresh course page',step:-140);
    expect(find.text(saved),findsNothing);expect(find.text('Body\nSecond line'),findsNothing);
    await tap(tester,'Load fresh course page','Fictional private course');
    await tap(tester,'Fictional private course','New lesson');
    expect(find.text('Fictional lesson 1'),findsOneWidget);
    expect(api.writes,1);expect(tester.takeException(),isNull);
  });
  test('reader-only native response leaking a private DRAFT fails closed',()async{
    api.manage=false;
    await expectLater(known(),failure(DirectoryFailureKind.invalidResponse));
    expect(details(),0);expect(api.writes,0);
  });
  testWidgets('read-only published course has no append route, no write',(tester)async{
    api.manage=false;api.state='PUBLISHED';
    await openCourse(tester);
    await visible(tester,find.text('Science · Published'),step:-140);
    await visible(tester,find.text('Back to courses'));
    expect(find.text('Review one new private lesson'),findsNothing);expect(api.writes,0);
  });
  testWidgets('lost module before review and stale draft before confirm send nothing',(tester)async{
    await openAppend(tester);api.module=false;
    const refused='The proposed text, exact saved draft or current authority could not be verified. No append request was sent.';
    await tap(tester,'Check exact draft and review new lesson',refused);
    expect(find.text('Append reviewed private lesson'),findsNothing);expect(api.writes,0);
    api.module=true;
    await tap(tester,'Return to class courses','Load fresh course page',step:-140);
    await tap(tester,'Load fresh course page','Fictional private course');
    await tap(tester,'Fictional private course','Fictional lesson 1');
    await tap(tester,'Review one new private lesson','Check exact draft and review new lesson');
    final fields=find.byType(TextField);
    await tester.enterText(fields.first,'New lesson');
    await tester.enterText(fields.last,'Body\nSecond line');
    await tester.pump();
    await tap(tester,'Check exact draft and review new lesson','New lesson position: 2');
    await tap(tester,'I confirm appending this one exact lesson to the private draft.','Append reviewed private lesson');
    api.revision=10;
    await tap(tester,'Append reviewed private lesson','No append request was sent by this confirmation. Return for a fresh course review.');
    expect(api.writes,0);expect(tester.takeException(),isNull);
  });
  testWidgets('raw relock clears reviewed proposed lesson and checkbox without sending',(tester)async{
    await reviewAppend(tester);
    await tap(tester,'I confirm appending this one exact lesson to the private draft.','Append reviewed private lesson');
    final before=api.requests.length;
    session.suspendProtectedReads();await tester.pumpAndSettle();
    expect(find.text('New lesson'),findsNothing);expect(find.text('Body\nSecond line'),findsNothing);
    expect(find.text('Append reviewed private lesson'),findsNothing);
    expect(api.requests.length,before);expect(api.writes,0);expect(tester.takeException(),isNull);
  });
}
