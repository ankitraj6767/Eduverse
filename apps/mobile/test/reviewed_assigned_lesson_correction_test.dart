import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,TextField,FilledButton;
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
String _lessonId(int position)=>'887d917d-3da8-42dd-879c-${position.toString().padLeft(12,'0')}';

class _LessonCorrectionFixture implements HttpClientAdapter {
  bool manage=true,assigned=true,module=true,drop=false,unsafe=false,lateGrantLoss=false,alterOther=false;
  bool wrongCourse=false,wrongSubject=false;
  int lessonCount=2,target=2,revision=9,status=200;
  String state='DRAFT',courseTitle='Synthetic draft course',summary='Synthetic description';
  Map<String,Object?>? corrected,receiptOverride;
  Future<void> Function()? afterPut;
  String expectedBearer='Bearer access-initial';
  final requests=<RequestOptions>[];
  int get writes=>requests.where((r)=>r.method!='GET').length;
  Map<String,Object?> get course=>{'id':wrongCourse?_lessonId(501):_course,
    'subjectId':wrongSubject?_lessonId(502):_subject,'subjectLabel':'Science',
    'title':courseTitle,'summary':summary,'state':state,'revision':revision};
  List<Map<String,Object?>> get lessons=>[
    for(var i=1;i<=lessonCount;i++)
      if(i==target&&corrected!=null)corrected!
      else {'id':_lessonId(i),'position':i,'title':'Synthetic lesson $i',
        'body':alterOther&&i!=target?'Different existing body':'Original body $i'},
  ];
  ResponseBody response(Object? body,{int code=200,bool unprivate=false})=>
    ResponseBody.fromString(jsonEncode(body),code,headers:{
      'content-type':['application/json'],'cache-control':[unprivate?'public':'no-store'],
    });
  @override
  Future<ResponseBody> fetch(RequestOptions request,Stream<Uint8List>? data,Future<void>? cancelFuture)async{
    requests.add(request);
    expect(request.headers['Cache-Control'],'no-store');
    expect(request.headers['Authorization'],expectedBearer);
    expect(request.followRedirects,isFalse);
    if(request.method=='PUT'){
      expect(request.path,'$_detail/lessons/${_lessonId(target)}');expect(request.queryParameters,isEmpty);
      expect(request.data,{'title':'Corrected lesson','body':'Corrected body\nLine two','expectedRevision':9});
      corrected={'id':_lessonId(target),'position':target,'title':'Corrected lesson','body':'Corrected body\nLine two'};
      revision++;
      if(lateGrantLoss){manage=false;}
      await afterPut?.call();
      return drop?response(null,code:503):response(receiptOverride??corrected,code:status,unprivate:unsafe);
    }
    expect(request.method,'GET');expect(request.data,isNull);
    switch(request.path){
      case membershipPath:return response([manage?_member:{...allowedSchool,'permissions':['learning.courses.read']}]);
      case myClassesPath:return response([if(assigned)firstAssignment]);
      case '/api/v1/schools/$schoolId/learning-capabilities':return response({'canRead':true,'canManage':manage});
      case _options:return module?response({'canManage':manage,'classLabel':firstAssignment['label'],
        'section':firstAssignment['section'],'yearLabel':firstAssignment['yearLabel'],
        'subjects':[{'id':_subject,'code':'SCI','label':'Science'}]}):response(null,code:403);
      case _courses:return response([course]);
      case _detail:return response({'course':course,'lessons':lessons});
      default:return response(null,code:404);
    }
  }
  @override
  void close({bool force=false}){}
}

void main(){
  late WorkspaceSession session;
  late FakeAuth auth;
  late SchoolDirectory directory;
  late Dio dio;
  late _LessonCorrectionFixture api;
  late SchoolMembership school;
  late AssignedClass assigned;
  setUp(()async{
    auth=FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600);
    session=WorkspaceSession(auth,MemoryVault(),now:()=>now);
    api=_LessonCorrectionFixture();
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
  Future<AssignedLessonCorrectionOptions> options()async=>
    directory.loadAssignedLessonCorrectionOptions(school,assigned,await known(),cancel:CancelToken());
  Future<ReviewedAssignedLessonCorrection> review(AssignedLessonCorrectionOptions o)=>
    directory.reviewAssignedLessonCorrection(school,assigned,o,o.lessons[api.target-1],
      '  Corrected lesson  ','  Corrected body\nLine two  ',cancel:CancelToken());
  Future<AssignedLessonCorrectionOutcome> confirm(ReviewedAssignedLessonCorrection r,{bool checked=true})=>
    directory.confirmAssignedLessonCorrection(school,assigned,r,confirmed:checked,cancel:CancelToken());
  Future<AssignedLessonCorrectionOutcome> check(ReviewedAssignedLessonCorrection r)=>
    directory.checkAssignedLessonCorrection(school,assigned,r,cancel:CancelToken());
  int details()=>api.requests.where((r)=>r.path==_detail).length;

  test('native Java strip, raw UTF16 limits and canonical multiline title/body',(){
    expect(reviewAssignedLessonCorrectionText(' \u2000Title\t',' Body\nSecond\t '),
      (title:'Title',body:'Body\nSecond'));
    expect(reviewAssignedLessonCorrectionText('\u00a0Title\u00a0','Body\u202f'),
      (title:'\u00a0Title\u00a0',body:'Body\u202f'));
    expect(reviewAssignedLessonCorrectionText('\uFEFFTitle\uFEFF','Body\u00a0'),
      (title:'\uFEFFTitle\uFEFF',body:'Body\u00a0'));
    for(final empty in ['\u00a0','\uFEFF','\u00a0\uFEFF']){
      expect(reviewAssignedLessonCorrectionText(empty,'Body'),isNull);
      expect(reviewAssignedLessonCorrectionText('Title',empty),isNull);
    }
    expect(reviewAssignedLessonCorrectionText('a'*140,'b'*18000),isNotNull);
    expect(reviewAssignedLessonCorrectionText('a'*140+' ','body'),isNull);
    expect(reviewAssignedLessonCorrectionText('title','b'*18001),isNull);
    expect(reviewAssignedLessonCorrectionText('title\ninside','body'),isNull);
    expect(reviewAssignedLessonCorrectionText('title','body\u0085inside'),isNull);
    expect(reviewAssignedLessonCorrectionText('title','body\u0000inside'),isNull);
  });
  test('exact known ordered prior choice and explicit fresh review, no mutation',()async{
    final o=await options();
    expect(o.revision,9);expect(o.courseTitle,'Synthetic draft course');
    expect(o.lessons.map((l)=>l.position),[1,2]);
    expect(o.lessons.map((l)=>l.title),['Synthetic lesson 1','Synthetic lesson 2']);
    final r=await review(o);
    expect(r.position,2);expect(r.priorTitle,'Synthetic lesson 2');expect(r.priorBody,'Original body 2');
    expect(r.text,(title:'Corrected lesson',body:'Corrected body\nLine two'));
    expect(details(),2);expect(api.writes,0);
  });
  test('foreign opaque choice, unchanged text, stale snapshot or lost scope denied',()async{
    final o=await options(),other=await options();
    final before=api.requests.length;
    await expectLater(directory.reviewAssignedLessonCorrection(school,assigned,o,other.lessons.last,
      'Corrected lesson','Corrected body',cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    await expectLater(directory.reviewAssignedLessonCorrection(school,assigned,o,o.lessons.last,
      'Synthetic lesson 2','Original body 2',cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.length,before);
    api.alterOther=true;await expectLater(review(o),failure(DirectoryFailureKind.forbidden));
    api.alterOther=false;api.manage=false;await expectLater(review(o),failure(DirectoryFailureKind.forbidden));
    api.manage=true;api.module=false;await expectLater(review(o),failure(DirectoryFailureKind.forbidden));
    api.module=true;api.assigned=false;await expectLater(review(o),failure(DirectoryFailureKind.forbidden));
    expect(api.writes,0);
  });
  test('full 200 lessons exact selected position correction, not append; one PUT200 and immutable readback',()async{
    api.lessonCount=200;api.target=200;
    final o=await options(),r=await review(o),competing=await review(o);
    final before=api.requests.length;
    expect(await confirm(r,checked:false),AssignedLessonCorrectionOutcome.notSent);
    expect(api.requests.length,before);
    final reads=details();
    expect(await confirm(r),AssignedLessonCorrectionOutcome.recorded);
    expect(details(),reads+2);
    expect(await confirm(r),AssignedLessonCorrectionOutcome.notSent);
    expect(await confirm(competing),AssignedLessonCorrectionOutcome.notSent);
    expect(api.revision,10);expect(api.lessons.length,200);
    expect(api.lessons.last['id'],_lessonId(200));expect(api.lessons.last['body'],'Corrected body\nLine two');
    expect(api.lessons.first['body'],'Original body 1');
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),['$_detail/lessons/${_lessonId(200)}']);
  });
  test('fresh exact basis changed or current authority lost before PUT sends nothing',()async{
    final r=await review(await options());
    api.alterOther=true;expect(await confirm(r),AssignedLessonCorrectionOutcome.notSent);
    api.alterOther=false;api.revision=10;expect(await confirm(r),AssignedLessonCorrectionOutcome.notSent);
    api.revision=9;api.manage=false;expect(await confirm(r),AssignedLessonCorrectionOutcome.notSent);
    api.manage=true;api.assigned=false;expect(await confirm(r),AssignedLessonCorrectionOutcome.notSent);
    expect(api.writes,0);
  });
  test('lost response read-only exact matching observation, shared metadata/publication fence held',()async{
    final choice=await known();
    final edit=await directory.reviewAssignedCourseDraft(school,assigned,choice,cancel:CancelToken());
    final held=directory.prepareAssignedCourseDraft(edit,'New course','New summary')!;
    final publication=await directory.reviewAssignedCoursePublication(school,assigned,choice,cancel:CancelToken());
    final append=await directory.reviewAssignedCourseAppend(school,assigned,choice,'New tail','New tail body',cancel:CancelToken());
    final o=await directory.loadAssignedLessonCorrectionOptions(school,assigned,choice,cancel:CancelToken());
    final r=await review(o);
    api.drop=true;
    expect(await confirm(r),AssignedLessonCorrectionOutcome.uncertain);
    expect(await directory.confirmAssignedCourseDraft(school,assigned,held,cancel:CancelToken()),AssignedCourseDraftOutcome.notSent);
    expect(await directory.confirmAssignedCoursePublication(school,assigned,publication,cancel:CancelToken()),AssignedCoursePublicationOutcome.notSent);
    expect(await directory.confirmAssignedCourseAppend(school,assigned,append,cancel:CancelToken()),AssignedCourseAppendOutcome.notSent);
    expect(await confirm(r),AssignedLessonCorrectionOutcome.notSent);
    expect(await check(r),AssignedLessonCorrectionOutcome.observed);
    expect(await confirm(r),AssignedLessonCorrectionOutcome.notSent);
    expect(api.writes,1);
  });
  test('valid wrong exact receipt ID or title is contradiction, no later recovery or resend',()async{
    final r=await review(await options());
    api.receiptOverride={'id':_lessonId(1),'position':2,'title':'Corrected lesson','body':'Corrected body\nLine two'};
    expect(await confirm(r),AssignedLessonCorrectionOutcome.uncertain);
    expect(r.mayCheck,isFalse);
    final before=api.requests.length;
    expect(await check(r),AssignedLessonCorrectionOutcome.uncertain);
    expect(await confirm(r),AssignedLessonCorrectionOutcome.notSent);
    expect(api.requests.length,before);expect(api.writes,1);
  });
  test('malformed receipt does not confirm, exact fresh read-only observation only',()async{
    final r=await review(await options());api.receiptOverride={'id':'invalid'};
    expect(await confirm(r),AssignedLessonCorrectionOutcome.uncertain);
    expect(await check(r),AssignedLessonCorrectionOutcome.observed);
    expect(await confirm(r),AssignedLessonCorrectionOutcome.notSent);expect(api.writes,1);
  });
  test('wrong HTTP201 cannot confirm; known lesson GET-only observation',()async{
    final r=await review(await options());api.status=201;
    expect(await confirm(r),AssignedLessonCorrectionOutcome.uncertain);
    expect(await check(r),AssignedLessonCorrectionOutcome.observed);expect(api.writes,1);
  });
  test('unprivate matching PUT200 cannot confirm; one exact read-only observation',()async{
    final r=await review(await options());api.unsafe=true;
    expect(await confirm(r),AssignedLessonCorrectionOutcome.uncertain);
    expect(await check(r),AssignedLessonCorrectionOutcome.observed);expect(api.writes,1);
  });
  test('valid exact-next changed other lesson cannot regress to matching observation',()async{
    final r=await review(await options());api.afterPut=()async{api.alterOther=true;};
    expect(await confirm(r),AssignedLessonCorrectionOutcome.uncertain);expect(r.mayCheck,isFalse);
    api.alterOther=false;
    final before=api.requests.length;
    expect(await check(r),AssignedLessonCorrectionOutcome.uncertain);
    expect(await confirm(r),AssignedLessonCorrectionOutcome.notSent);
    expect(api.requests.length,before);expect(api.writes,1);
  });
  for(final identity in ['course','subject']){
    test('wrong $identity identity at prior revision permanently latches uncertainty',()async{
      final r=await review(await options());api.drop=true;
      expect(await confirm(r),AssignedLessonCorrectionOutcome.uncertain);
      api.revision=9;
      api.wrongCourse=identity=='course';api.wrongSubject=identity=='subject';
      expect(await check(r),AssignedLessonCorrectionOutcome.uncertain);
      expect(r.mayCheck,isFalse);
      api.revision=10;api.wrongCourse=false;api.wrongSubject=false;
      final before=api.requests.length;
      expect(await check(r),AssignedLessonCorrectionOutcome.uncertain);
      expect(await confirm(r),AssignedLessonCorrectionOutcome.notSent);
      expect(api.requests.length,before);expect(api.writes,1);
    });
  }
  test('later recorded revision then regression remains uncertain',()async{
    final r=await review(await options());api.drop=true;
    expect(await confirm(r),AssignedLessonCorrectionOutcome.uncertain);
    api.revision=11;expect(await check(r),AssignedLessonCorrectionOutcome.uncertain);
    api.revision=10;expect(r.mayCheck,isFalse);
    final before=api.requests.length;
    expect(await check(r),AssignedLessonCorrectionOutcome.uncertain);
    expect(api.requests.length,before);expect(api.writes,1);
  });
  test('late current grant loss suppresses receipt, no resend',()async{
    final r=await review(await options());api.lateGrantLoss=true;
    expect(await confirm(r),AssignedLessonCorrectionOutcome.uncertain);
    expect(await check(r),AssignedLessonCorrectionOutcome.uncertain);
    expect(await confirm(r),AssignedLessonCorrectionOutcome.notSent);expect(api.writes,1);
  });
  test('raw relock synchronously clears retained opaque selected lesson and proposal before any write',()async{
    final o=await options(),held=o.lessons.last,r=await review(o);
    session.suspendProtectedReads();
    expect(o.lessons,isEmpty);expect(held.body,isNull);expect(held.title,isNull);
    expect(r.text,isNull);expect(r.priorBody,isNull);expect(o.courseTitle,isNull);
    expect(await confirm(r),AssignedLessonCorrectionOutcome.notSent);expect(api.writes,0);
  });
  test('concurrent pending PUT has no competing dispatch or check; same-generation bearer change clears private text',()async{
    final o=await options(),held=o.lessons.last,r=await review(o),lease=await session.access();
    final started=Completer<void>(),release=Completer<void>();
    api.afterPut=()async{started.complete();await release.future;};
    final pending=confirm(r);await started.future;
    try{
      final before=api.requests.length;
      expect(await confirm(r),AssignedLessonCorrectionOutcome.notSent);
      expect(await check(r),AssignedLessonCorrectionOutcome.uncertain);
      expect(api.requests.length,before);expect(api.writes,1);
      final generation=session.generation;
      await session.access(rejected:lease);
      expect(session.generation,generation);expect(held.body,isNull);expect(r.text,isNull);
    }finally{release.complete();}
    expect(await pending,AssignedLessonCorrectionOutcome.uncertain);
    expect(await check(r),AssignedLessonCorrectionOutcome.uncertain);expect(api.writes,1);
  });
  Future<Finder> visible(WidgetTester tester,Finder target,{double step=140})async{
    if(target.hitTestable().evaluate().isEmpty){
      if(target.evaluate().length==1){await tester.ensureVisible(target);await tester.pump();}
      else{await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first);await tester.pump();}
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
  Future<void> openCourse(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tap(tester,'Oak Grove','My classes');
    await tap(tester,'My classes','My assigned Grade One');
    await tap(tester,'My assigned Grade One','Review class courses');
    await tap(tester,'Review class courses','Synthetic draft course');
    await tap(tester,'Synthetic draft course','Synthetic lesson 1');
    expect(details(),1);expect(api.writes,0);
  }
  Future<void> openCorrection(WidgetTester tester)async{
    await openCourse(tester);
    await tap(tester,'Review correction of one existing lesson','Load exact existing draft lessons');
    expect(details(),1);expect(api.writes,0);
    await tap(tester,'Load exact existing draft lessons','Select one exact existing lesson');
    expect(details(),2);
    await tap(tester,'2. Synthetic lesson 2','Selected lesson position: 2');
    final title=find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText=='Corrected lesson title');
    final body=find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText=='Corrected lesson body');
    await visible(tester,title);
    expect(tester.widget<TextField>(title).controller?.text,'Synthetic lesson 2');
    await tester.enterText(title,'  Corrected lesson  ');
    await visible(tester,body);
    expect(tester.widget<TextField>(body).controller?.text,'Original body 2');
    await tester.enterText(body,'  Corrected body\nLine two  ');
    await tester.pump();
    final before=api.requests.length,lease=await session.access();
    final prepare=await visible(tester,find.text('Review exact lesson correction'));
    await tester.runAsync(()async{await tester.tap(prepare);});
    final heading=find.text('Review existing lesson correction');
    final send=find.widgetWithText(FilledButton,'Request reviewed lesson correction');
    // The rebuilt review list can mount its heading before the lazy bottom CTA.
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty){break;}
    }
    expect(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty,isTrue);
    final trace=api.requests.skip(before).toList();
    expect(trace.map((r)=>r.path),[
      membershipPath,myClassesPath,_options,_detail,membershipPath,myClassesPath,_options,
    ]);
    for(final r in trace){
      expect(r.method,'GET');expect(r.data,isNull);expect(r.queryParameters,isEmpty);
      expect(r.headers['Authorization'],'Bearer ${lease.token}');
      expect(r.headers['Cache-Control'],'no-store');expect(r.followRedirects,isFalse);
    }
    expect(details(),3);expect(api.writes,0);
    await visible(tester,heading,step:-140);
    await visible(tester,find.text('Synthetic lesson 2'));
    await visible(tester,find.text('Original body 2'));
    await visible(tester,find.text('Corrected lesson'));
    await visible(tester,find.text('Corrected body\nLine two'));
    await visible(tester,find.text('I confirm correcting only this exact existing private lesson.'));
    await visible(tester,send);
    expect(tester.widget<FilledButton>(send).onPressed,isNull);
    expect(details(),3);expect(api.writes,0);
  }
  testWidgets('real assigned lesson correction explicit review checkbox, one PUT and complete current readback',(tester)async{
    await openCorrection(tester);
    final send=find.widgetWithText(FilledButton,'Request reviewed lesson correction');
    await visible(tester,send);
    expect(tester.widget<FilledButton>(send).onPressed,isNull);
    await tap(tester,'I confirm correcting only this exact existing private lesson.','Request reviewed lesson correction',step:-140);
    expect(tester.widget<FilledButton>(send).onPressed,isNotNull);
    expect(api.writes,0);
    final reads=details();
    const saved='Exact existing lesson correction confirmed by fresh whole-course read-back. No publication was requested.';
    await tap(tester,'Request reviewed lesson correction',saved);
    expect(api.writes,1);expect(details(),reads+2);expect(api.revision,10);
    expect(api.state,'DRAFT');expect(api.lessons.length,2);
    expect(api.lessons.first['body'],'Original body 1');
    expect(api.lessons.last['title'],'Corrected lesson');
    expect(api.lessons.last['id'],_lessonId(2));
    await tap(tester,'Return to class courses','Load fresh course page',step:-140);
    expect(find.text(saved),findsNothing);expect(find.text('Corrected lesson'),findsNothing);
    await tap(tester,'Load fresh course page','Synthetic draft course');
    await tap(tester,'Synthetic draft course','Corrected lesson');
    expect(find.text('Synthetic lesson 1'),findsOneWidget);
    expect(api.writes,1);expect(tester.takeException(),isNull);
  });
  testWidgets('native read-only published detail never offers correction entry',(tester)async{
    api.manage=false;api.state='PUBLISHED';
    await openCourse(tester);
    await visible(tester,find.text('Science · Published'),step:-140);
    await visible(tester,find.text('Back to courses'));
    expect(find.text('Review correction of one existing lesson'),findsNothing);
    expect(api.writes,0);
  });
  testWidgets('current selected assignment loss after review sends no correction',(tester)async{
    await openCorrection(tester);
    await tap(tester,'I confirm correcting only this exact existing private lesson.','Request reviewed lesson correction',step:-140);
    api.assigned=false;
    await tap(tester,'Request reviewed lesson correction',
      'No correction request was sent by this confirmation. Return for a fresh course review.');
    expect(api.writes,0);expect(tester.takeException(),isNull);
  });
  Future<void> expectPrivateCleared(WidgetTester tester,int before)async{
    await tester.pumpAndSettle();
    expect(find.text('Synthetic draft course'),findsNothing);
    expect(find.text('Synthetic lesson 2'),findsNothing);
    expect(find.text('Original body 2'),findsNothing);
    expect(find.text('Corrected body\nLine two'),findsNothing);
    expect(find.text('Request reviewed lesson correction'),findsNothing);
    expect(find.text('Load exact existing draft lessons'),findsNothing);
    expect(api.requests.length,before);expect(api.writes,0);
  }
  Future<void> clearedAndReopen(WidgetTester tester,int before)async{
    await expectPrivateCleared(tester,before);
    expect(find.text('Load fresh course page'),findsOneWidget);
    await tap(tester,'Load fresh course page','Synthetic draft course');
    await tap(tester,'Synthetic draft course','Synthetic lesson 1');
    final selectedReads=details();
    await tap(tester,'Review correction of one existing lesson','Load exact existing draft lessons');
    expect(details(),selectedReads);
    expect(find.text('Request reviewed lesson correction'),findsNothing);
    expect(find.text('Corrected body\nLine two'),findsNothing);
    expect(api.writes,0);expect(tester.takeException(),isNull);
  }
  testWidgets('raw relock and immediate resume clear parent course/child proposal; fresh explicit reopen only',(tester)async{
    await openCorrection(tester);
    await tap(tester,'I confirm correcting only this exact existing private lesson.','Request reviewed lesson correction',step:-140);
    final before=api.requests.length,epoch=session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch,revalidate:false);
    await expectPrivateCleared(tester,before);
    expect(find.text('Load fresh course page'),findsNothing);
    expect(find.text('Oak Grove'),findsNothing);
    expect(find.text('My assigned Grade One'),findsNothing);
    expect(find.text('Fresh school and class selection required'),findsOneWidget);
    final lease=await session.access();
    await tap(tester,'Load fresh schools and classes','Oak Grove');
    expect(api.requests.skip(before).map((r)=>r.path),[membershipPath]);
    await tap(tester,'Oak Grove','My classes');
    expect(api.requests.length,before+1);
    await tap(tester,'My classes','My assigned Grade One');
    expect(api.requests.skip(before).map((r)=>r.path),[membershipPath,myClassesPath]);
    for(final r in api.requests.skip(before)){
      expect(r.method,'GET');expect(r.data,isNull);expect(r.queryParameters,isEmpty);
      expect(r.headers['Authorization'],'Bearer ${lease.token}');
      expect(r.headers['Cache-Control'],'no-store');expect(r.followRedirects,isFalse);
    }
    await tap(tester,'My assigned Grade One','Review class courses');
    final priorDetails=details(),priorLists=api.requests.where((r)=>r.path==_courses).length;
    await tap(tester,'Review class courses','Synthetic draft course');
    expect(api.requests.where((r)=>r.path==_courses).length,priorLists+1);
    await tap(tester,'Synthetic draft course','Synthetic lesson 1');
    expect(details(),priorDetails+1);
    await tap(tester,'Review correction of one existing lesson','Load exact existing draft lessons');
    expect(details(),priorDetails+1);
    expect(find.text('Request reviewed lesson correction'),findsNothing);
    expect(find.text('Corrected body\nLine two'),findsNothing);
    expect(api.writes,0);expect(tester.takeException(),isNull);
  });
  testWidgets('raw relock with removed assignment requires fresh selection and never opens private course',(tester)async{
    await openCorrection(tester);
    final before=api.requests.length,epoch=session.suspendProtectedReads();
    api.assigned=false;
    await session.resumeProtectedReads(epoch,revalidate:false);
    await expectPrivateCleared(tester,before);
    expect(find.text('Fresh school and class selection required'),findsOneWidget);
    await tap(tester,'Load fresh schools and classes','Oak Grove');
    await tap(tester,'Oak Grove','My classes');
    await tap(tester,'My classes','No classes are assigned to your account at this school.');
    expect(api.requests.skip(before).map((r)=>r.path),[membershipPath,myClassesPath]);
    expect(find.text('My assigned Grade One'),findsNothing);
    expect(find.text('Review class courses'),findsNothing);
    expect(find.text('Load exact existing draft lessons'),findsNothing);
    expect(api.writes,0);expect(tester.takeException(),isNull);
  });
  testWidgets('raw relock while child initial access awaits held refresh clears owned parent before completion',(tester)async{
    await openCourse(tester);
    Completer<void>? release;
    Future<Object>? settled;
    Object? completion;
    late final int before;
    const bound=Duration(seconds:5);
    try{
      final began=await tester.runAsync(()async{
        try{
          final lease=await session.access().timeout(bound);
          final started=Completer<void>(),unblock=Completer<void>();
          release=unblock;
          auth.onRefresh=(_)async{
            started.complete();await unblock.future;
            return issued('access-rotated',expires:600);
          };
          // Attach the completion handler in the same real zone as refresh.
          // Never await a fake-zone expectation inside runAsync.
          settled=session.access(rejected:lease).then<Object>((v)=>v,onError:(Object error)=>error);
          await started.future.timeout(bound);
          return true;
        }catch(error){return error;}
      });
      expect(began,isTrue);
      before=api.requests.length;
      final entry=await visible(tester,find.text('Review correction of one existing lesson'));
      await tester.tap(entry);await tester.pump();
      expect(find.text('Correct one existing private draft lesson'),findsOneWidget);
      expect(find.text('Load exact existing draft lessons'),findsNothing);
      expect(auth.refreshes,hasLength(1));
      expect(api.requests.length,before);
      final epoch=session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch,revalidate:false);
      await expectPrivateCleared(tester,before);
      expect(find.text('Fresh school and class selection required'),findsOneWidget);
      expect(find.text('Correct one existing private draft lesson'),findsNothing);
    }finally{
      // Cleanup starts even if refresh setup or an earlier UI assertion fails.
      // Return the outcome rather than asserting in finally and masking it.
      completion=await tester.runAsync<Object?>(()async{
        final unblock=release,pending=settled;
        if(unblock!=null&&!unblock.isCompleted){unblock.complete();}
        if(pending==null){return null;}
        try{return await pending.timeout(bound);}catch(error){return error;}
      });
    }
    expect(completion,isA<NoWorkspaceSession>());
    api.expectedBearer='Bearer access-rotated';
    await tester.pumpAndSettle();
    expect(find.text('Fresh school and class selection required'),findsOneWidget);
    expect(find.text('Correct one existing private draft lesson'),findsNothing);
    expect(find.text('Load exact existing draft lessons'),findsNothing);
    expect(api.requests.length,before);expect(api.writes,0);
    expect(tester.takeException(),isNull);
  });
  testWidgets('same-generation bearer rotation clears parent course and private child; fresh explicit reopen only',(tester)async{
    await openCorrection(tester);
    await tap(tester,'I confirm correcting only this exact existing private lesson.','Request reviewed lesson correction',step:-140);
    final before=api.requests.length,lease=await session.access(),generation=session.generation;
    final rotated=await session.access(rejected:lease);
    expect(rotated.token,'access-rotated');expect(session.generation,generation);
    api.expectedBearer='Bearer access-rotated';
    await clearedAndReopen(tester,before);
  });

}
