import 'dart:async';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,TextField,FilledButton;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstYear,firstClass,firstId,secondYear,yearsPath,firstClassesPath;
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,failure,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now;

final _manager={...allowedSchool,'permissions':['exams.manage','academics.read']};
const _terms='$yearsPath/$firstId/terms',_subjects='$yearsPath/$firstId/subjects';
const _examPath='/api/v1/schools/$schoolId/exam-sessions';
const _id='6df86578-1765-4d01-89fd-000000000006';
const _point='$_examPath/$_id';
const _term={'id':'6df86578-1765-4d01-89fd-000000000003','label':'Synthetic term',
  'startsOn':'2028-02-29','endsOn':'2028-03-31'};
const _subject={'id':'6df86578-1765-4d01-89fd-000000000005','code':'MATH','label':'Mathematics'};

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter api;
  final school=SchoolMembership.fromJson(_manager);
  late List<Map<String,Object>> members;
  Object? years,classes,terms,subjects;
  Completer<(int,Object?)>? held;
  Completer<void>? started;
  bool badCache=false,unsafePost=false;
  int postStatus=201,pointStatus=200;
  Map<String,Object?>? saved,receiptOverride,pointOverride;
  Completer<(int,Object?)>? heldPost;
  Completer<void>? postStarted;
  setUp(()async{
    session=WorkspaceSession(FakeAuth(),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    directory=SchoolDirectory(dio,session);
    members=[_manager];years=[firstYear];classes=[firstClass];terms=[_term];subjects=[_subject];
    held=null;started=null;badCache=false;unsafePost=false;postStatus=201;pointStatus=200;
    saved=null;receiptOverride=null;pointOverride=null;heldPost=null;postStarted=null;
    api=DirectoryAdapter((r){
      if(r.path==_examPath&&r.method=='POST'){
        saved={...(r.data as Map<String,Object?>),'id':_id,'classLabel':'Grade One','section':'A',
          'subjectLabel':'Mathematics','state':'DRAFT','revision':0};
        if(heldPost!=null){
          postStarted?.complete();return heldPost!.future;
        }
        return (postStatus,receiptOverride??saved);
      }
      if(r.path==_examPath&&r.method=='GET'){
        return (200,[if(saved!=null)saved!]);
      }
      if(r.path==_point&&r.method=='GET'){
        return (pointStatus,pointOverride??saved);
      }
      if(r.path==_subjects&&held!=null){
        started?.complete();return held!.future;
      }
      return switch(r.path){
        '/api/v1/me/schools'=>(200,members),
        yearsPath=>(200,years),firstClassesPath=>(200,classes),
        _terms=>(200,terms),_subjects=>(200,subjects),
        _=>(404,null),
      };
    });
    dio.httpClientAdapter=api;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control',(badCache&&r.requestOptions.path==_subjects)||
        (unsafePost&&r.requestOptions.path==_examPath)?'public':'no-store');
      h.next(r);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<AcademicYear> year()async=>(await directory.academicYears(school)).first;
  Future<ManualExamDraftOptions> options()async=>
    directory.loadManualExamDraftOptions(school,await year(),cancel:CancelToken());
  Future<ReviewedManualExamDraft> review(ManualExamDraftOptions o,{String date='2028-02-29',
      String title='  Synthetic exam  ',String room='  Hall A  '})=>
    directory.reviewManualExamDraft(school,o,o.classes.single,o.terms.single,o.subjects.single,
      title,date,'09:30','10:15',room,cancel:CancelToken());
  test('exact school civil date, raw Java strip and minute clock proposal only',(){
    expect(reviewManualExamDraftText('  Exam  ','2028-02-29','09:30','10:15','  '),
      (title:'Exam',examOn:'2028-02-29',startsAt:'09:30',endsAt:'10:15',room:null));
    expect(reviewManualExamDraftText('\u00a0Exam\u00a0','2028-02-29','00:00','23:59','\u00a0')?.room,'\u00a0');
    // Java Locale.ROOT folds dotted capital I to two UTF-16 units, but
    // the reviewed visible label must remain unchanged.
    final dotted='\u0130'*50;
    expect(reviewManualExamDraftText('Exam','2028-02-29','09:30','10:15',dotted)?.room,dotted);
    expect(reviewManualExamDraftText('Exam','2028-02-29','09:30','10:15','\u0130'*51),isNull);
    expect(reviewManualExamDraftText('Exam','2028-02-29','09:30','10:15','A'*100)?.room,'A'*100);
    expect(reviewManualExamDraftText('Exam','2028-02-29','09:30','10:15','A'*101),isNull);
    expect(reviewManualExamDraftText('Exam','2028-02-29','09:30','10:15','')?.room,isNull);
    for(final d in ['2027-02-29','2028-2-29','2028-02-29T00:00:00Z']){
      expect(reviewManualExamDraftText('Exam',d,'09:30','10:15',''),isNull);
    }
    for(final clock in ['9:30','09:30:00','09:30+05:30','24:00','10:15']){
      expect(reviewManualExamDraftText('Exam','2028-02-29',clock,'10:15',''),isNull);
    }
    expect(reviewManualExamDraftText(' '*141,'2028-02-29','09:30','10:15',''),isNull);
    expect(reviewManualExamDraftText('Exam','2028-02-29','09:30','10:15',' '*101),isNull);
    expect(reviewManualExamDraftText('Exam','2028-02-29','09:30','10:15','A\u0000B'),isNull);
  });
  test('explicit exact typed options and review repeat same scope, zero exam or write routes',()async{
    final o=await options();
    expect(o.classes.single.label,'Grade One');
    expect(o.terms.single.label,'Synthetic term');
    expect(o.subjects.single.label,'Mathematics');
    final r=await review(o);
    expect(r.text,(title:'Synthetic exam',examOn:'2028-02-29',startsAt:'09:30',endsAt:'10:15',room:'Hall A'));
    expect(r.yearLabel,'Year One');expect(r.classLabel,'Grade One');expect(r.section,'A');
    expect(r.termLabel,'Synthetic term');expect(r.subjectLabel,'Mathematics');
    expect(api.requests.where((r)=>r.path!='/api/v1/me/schools').map((r)=>r.path),
      [yearsPath,yearsPath,firstClassesPath,_terms,_subjects,yearsPath,firstClassesPath,_terms,_subjects]);
    for(final call in api.requests){
      expect(call.method,'GET');expect(call.data,isNull);expect(call.queryParameters,isEmpty);
      expect(call.headers['Authorization'],'Bearer access-initial');expect(call.followRedirects,isFalse);
    }
    r.forget();expect(r.text,isNull);expect(r.subjectLabel,isNull);
  });
  test('literal grant pair and provenance, no request for invalid date or foreign option',()async{
    final o=await options(),other=await options();
    final count=api.requests.length;
    final readOnly=SchoolMembership.fromJson({..._manager,'permissions':['exams.read','academics.read']});
    await expectLater(directory.loadManualExamDraftOptions(readOnly,await year(),cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.length,count+1); // explicit existing year picker only
    final before=api.requests.length;
    await expectLater(review(o,date:'2028-04-01'),failure(DirectoryFailureKind.forbidden));
    await expectLater(directory.reviewManualExamDraft(school,o,o.classes.single,other.terms.single,
      o.subjects.single,'Exam','2028-02-29','09:30','10:15','',cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(api.requests.length,before);
    members=[{..._manager,'permissions':['exams.manage','academics.manage']}];
    await expectLater(review(o),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.where((r)=>r.method!='GET'),isEmpty);
  });
  test('changed exact class, term, subject, year bounds or unsafe private response deny',()async{
    final o=await options();
    classes=[{...firstClass,'section':'B'}];
    await expectLater(review(o),failure(DirectoryFailureKind.forbidden));classes=[firstClass];
    terms=[{..._term,'endsOn':'2028-03-30'}];
    await expectLater(review(o),failure(DirectoryFailureKind.forbidden));terms=[_term];
    subjects=[{..._subject,'label':'Changed'}];
    await expectLater(review(o),failure(DirectoryFailureKind.forbidden));subjects=[_subject];
    years=[secondYear];
    await expectLater(review(o),failure(DirectoryFailureKind.forbidden));years=[firstYear];
    badCache=true;
    await expectLater(review(o),failure(DirectoryFailureKind.invalidResponse));
    expect(api.requests.where((r)=>r.method!='GET'),isEmpty);
  });
  test('duplicates, malformed same-year catalogue and late grant loss fail closed',()async{
    final o=await options();
    subjects=[_subject,_subject];
    await expectLater(review(o),failure(DirectoryFailureKind.invalidResponse));subjects=[_subject];
    terms=[{..._term,'startsOn':'2028-02-28'}];
    await expectLater(review(o),failure(DirectoryFailureKind.invalidResponse));terms=[_term];
    held=Completer<(int,Object?)>();started=Completer<void>();
    final denied=expectLater(review(o),failure(DirectoryFailureKind.forbidden));
    await started!.future;
    members=[{..._manager,'permissions':['academics.read']}];
    held!.complete((200,[_subject]));await denied;
    expect(api.requests.where((r)=>r.method!='GET'),isEmpty);
  });
  test('raw relock and same-generation bearer replacement synchronously clear review/options',()async{
    final o=await options(),r=await review(o),lease=await session.access(),generation=session.generation;
    await session.access(rejected:lease);
    expect(session.generation,generation);
    expect(r.text,isNull);expect(r.classLabel,isNull);expect(o.classes,isEmpty);expect(o.terms,isEmpty);expect(o.subjects,isEmpty);
    final next=await options(),fresh=await review(next);
    session.suspendProtectedReads();
    expect(fresh.text,isNull);expect(fresh.termLabel,isNull);expect(next.subjects,isEmpty);
    expect(api.requests.where((r)=>r.method!='GET'),isEmpty);
  });
  int posts()=>api.requests.where((r)=>r.method=='POST').length;
  int points()=>api.requests.where((r)=>r.path==_point&&r.method=='GET').length;
  Future<ManualExamDraftOutcome> confirm(ReviewedManualExamDraft draft,{bool checked=true})=>
    directory.confirmManualExamDraft(school,draft,confirmed:checked,cancel:CancelToken());
  Future<ManualExamDraftOutcome> check(ReviewedManualExamDraft draft)=>
    directory.checkManualExamDraft(school,draft,cancel:CancelToken());

  test('explicit confirmation once, exact private 201 then independent known ID GET DRAFT0',()async{
    final o=await options(),r=await review(o),heldReview=await review(o);
    final before=api.requests.length;
    expect(await confirm(r,checked:false),ManualExamDraftOutcome.notSent);
    expect(api.requests.length,before);
    expect(await confirm(r),ManualExamDraftOutcome.recorded);
    expect(await confirm(heldReview),ManualExamDraftOutcome.notSent);
    expect(await confirm(r),ManualExamDraftOutcome.notSent);
    expect(posts(),1);expect(points(),1);
    final post=api.requests.singleWhere((r)=>r.method=='POST');
    expect(post.path,_examPath);expect(post.data,{
      'yearId':firstId,'termId':_term['id'],'classId':firstClass['id'],'subjectId':_subject['id'],
      'title':'Synthetic exam','examOn':'2028-02-29','startsAt':'09:30','endsAt':'10:15','room':'Hall A',
    });
    expect(saved?['state'],'DRAFT');expect(saved?['revision'],0);
    expect(api.requests.where((r)=>r.path.startsWith(_examPath)).map((r)=>r.path),[_examPath,_point]);
    for(final request in api.requests){
      expect(request.headers['Authorization'],'Bearer access-initial');
      expect(request.followRedirects,isFalse);expect(request.queryParameters,isEmpty);
    }
  });
  test('changed exact term or lost current grant before confirmation sends zero',()async{
    final r=await review(await options());
    terms=[{..._term,'endsOn':'2028-03-30'}];
    expect(await confirm(r),ManualExamDraftOutcome.notSent);
    terms=[_term];members=[{..._manager,'permissions':['exams.manage']}];
    expect(await confirm(r),ManualExamDraftOutcome.notSent);
    expect(posts(),0);expect(points(),0);
  });
  test('lost native response has no trusted random ID, no list scan or repeat including reopened same slot',()async{
    final o=await options(),r=await review(o);
    postStatus=503;
    expect(await confirm(r),ManualExamDraftOutcome.uncertain);
    expect(saved?['id'],_id);expect(r.mayCheck,isFalse);
    final before=api.requests.length;
    expect(await check(r),ManualExamDraftOutcome.uncertain);
    expect(await confirm(r),ManualExamDraftOutcome.notSent);expect(api.requests.length,before);
    final another=await review(await options(),title:'Different exam title',room:'Different room');
    expect(await confirm(another),ManualExamDraftOutcome.notSent);
    expect(posts(),1);expect(points(),0);
    expect(api.requests.where((r)=>r.path==_examPath&&r.method=='GET'),isEmpty);
  });
  test('untrusted 201 exact body but unsafe private wire never permits known ID recovery',()async{
    final r=await review(await options());unsafePost=true;
    expect(await confirm(r),ManualExamDraftOutcome.uncertain);
    expect(r.mayCheck,isFalse);expect(await check(r),ManualExamDraftOutcome.uncertain);
    expect(await confirm(r),ManualExamDraftOutcome.notSent);expect(posts(),1);expect(points(),0);
  });
  test('trusted private 201 exact shape but wrong immutable content never permits a point lookup',()async{
    final r=await review(await options());
    receiptOverride={
      'yearId':firstId,'termId':_term['id'],'classId':firstClass['id'],'subjectId':_subject['id'],
      'title':'Wrong title','examOn':'2028-02-29','startsAt':'09:30','endsAt':'10:15','room':'Hall A',
      'id':_id,'classLabel':'Grade One','section':'A','subjectLabel':'Mathematics','state':'DRAFT','revision':0,
    };
    expect(await confirm(r),ManualExamDraftOutcome.uncertain);
    expect(r.mayCheck,isFalse);expect(await check(r),ManualExamDraftOutcome.uncertain);
    expect(await confirm(r),ManualExamDraftOutcome.notSent);expect(posts(),1);expect(points(),0);
  });
  test('exact receipt known ID transient GET failure allows exclusive read-only observation',()async{
    final r=await review(await options());pointStatus=503;
    expect(await confirm(r),ManualExamDraftOutcome.uncertain);expect(r.mayCheck,isTrue);
    pointStatus=200;
    expect(await check(r),ManualExamDraftOutcome.observed);
    expect(r.mayCheck,isFalse);expect(await confirm(r),ManualExamDraftOutcome.notSent);
    expect(posts(),1);expect(points(),2);
  });
  test('later current revision cannot regress to matching DRAFT0 observation',()async{
    final r=await review(await options());pointStatus=503;
    expect(await confirm(r),ManualExamDraftOutcome.uncertain);expect(r.mayCheck,isTrue);
    pointStatus=200;pointOverride={...saved!,'state':'PUBLISHED','revision':1};
    expect(await check(r),ManualExamDraftOutcome.uncertain);expect(r.mayCheck,isFalse);
    pointOverride=null;
    final before=api.requests.length;
    expect(await check(r),ManualExamDraftOutcome.uncertain);
    expect(await confirm(r),ManualExamDraftOutcome.notSent);expect(api.requests.length,before);
    expect(posts(),1);expect(points(),2);
  });
  test('concurrent confirm/check cannot send/read pending native create; bearer rotation clears receipt',()async{
    final r=await review(await options()),lease=await session.access();
    heldPost=Completer<(int,Object?)>();postStarted=Completer<void>();
    final pending=confirm(r);await postStarted!.future;
    try{
      final before=api.requests.length;
      expect(await confirm(r),ManualExamDraftOutcome.notSent);
      expect(await check(r),ManualExamDraftOutcome.uncertain);
      expect(api.requests.length,before);expect(posts(),1);expect(points(),0);
      await session.access(rejected:lease);
      expect(r.text,isNull);expect(r.mayCheck,isFalse);
    }finally{heldPost!.complete((201,saved));}
    expect(await pending,ManualExamDraftOutcome.uncertain);
    expect(await check(r),ManualExamDraftOutcome.uncertain);
    expect(posts(),1);expect(points(),0);
  });

  test('current grant loss before trusted receipt prevents point read and retry',()async{
    final r=await review(await options());
    heldPost=Completer<(int,Object?)>();postStarted=Completer<void>();
    final pending=confirm(r);await postStarted!.future;
    members=[{..._manager,'permissions':['academics.read']}];
    heldPost!.complete((201,saved));
    expect(await pending,ManualExamDraftOutcome.uncertain);
    expect(r.mayCheck,isFalse);expect(await check(r),ManualExamDraftOutcome.uncertain);
    expect(await confirm(r),ManualExamDraftOutcome.notSent);expect(posts(),1);expect(points(),0);
  });

  test('explicit exam year picker exact private current dual grant and no exam read/write',()async{
    final rows=await directory.loadManualExamDraftYears(school,cancel:CancelToken());
    expect(rows.single.label,'Year One');
    expect(api.requests.map((r)=>r.path),['/api/v1/me/schools',yearsPath,'/api/v1/me/schools']);
    final before=api.requests.length;
    final noManage=SchoolMembership.fromJson({..._manager,'permissions':['academics.read']});
    await expectLater(directory.loadManualExamDraftYears(noManage,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.length,before);
    members=[{..._manager,'permissions':['exams.manage']}];
    await expectLater(directory.loadManualExamDraftYears(school,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.where((r)=>r.path==yearsPath),hasLength(1));
    expect(posts(),0);expect(points(),0);
  });
  Future<Finder> visible(WidgetTester tester,Finder target,{double step=150})async{
    if(target.hitTestable().evaluate().isEmpty){
      await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first);
      await tester.pump();
    }
    expect(target.hitTestable(),findsOneWidget);
    return target.hitTestable();
  }
  Future<void> tap(WidgetTester tester,String label,String shown,{double step=150})async{
    final target=await visible(tester,find.text(label),step:step);
    await tester.runAsync(()async{await tester.tap(target);});
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(find.text(shown).evaluate().isNotEmpty){break;}
    }
    expect(find.text(shown),findsOneWidget);
  }
  Future<void> openSchedule(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tap(tester,'Oak Grove','School tools · Read only');
    final entry=await visible(tester,find.text('School examination schedule'));
    await tester.runAsync(()async{await tester.tap(entry);});
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(find.text('Refresh exam schedule').evaluate().isNotEmpty){break;}
    }
    expect(find.text('Refresh exam schedule'),findsOneWidget);
  }
  Future<void> enter(WidgetTester tester,String label,String value)async{
    final field=find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText==label);
    await visible(tester,field);
    await tester.enterText(field,value);await tester.pump();
  }
  Future<void> openDraft(WidgetTester tester)async{
    await openSchedule(tester);
    expect(api.requests.where((r)=>r.path==yearsPath),isEmpty);
    await tap(tester,'Review creation of a private exam draft','Load exam academic years');
    expect(api.requests.where((r)=>r.path==yearsPath),isEmpty);
    await tap(tester,'Load exam academic years','Select the exam academic year');
    await tap(tester,'Year One','Selected academic year: Year One');
    expect(api.requests.where((r)=>r.path==firstClassesPath),isEmpty);
    await tap(tester,'Load selected year exam options','Select the exam class and section');
    await tap(tester,'Grade One · Section A','Select the exam term');
    await tap(tester,'Synthetic term','Select the exam subject');
    await tap(tester,'MATH · Mathematics','Selected subject: Mathematics');
    await enter(tester,'Exam title','Synthetic exam');
    await enter(tester,'Exam date (YYYY-MM-DD)','2028-02-29');
    await enter(tester,'Exam start (HH:mm)','09:30');
    await enter(tester,'Exam end (HH:mm)','10:15');
    await enter(tester,'Optional room label','Hall A');
    expect(posts(),0);expect(points(),0);
    // The submitted form and review have different scroll extents. A lazy
    // ListView need not mount the review's bottom CTA before it is scrolled
    // into view. Wait for the exact review content, not that offscreen button.
    final beforeReview=api.requests.length;
    final prepare=await visible(tester,find.text('Review exact private exam draft'));
    await tester.runAsync(()async{await tester.tap(prepare);});
    final heading=find.text('Review exact proposed exam draft');
    final action=find.text('Request reviewed exam draft');
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(heading.evaluate().isNotEmpty||action.evaluate().isNotEmpty){break;}
    }
    expect(api.requests.skip(beforeReview).map((r)=>r.path),
      ['/api/v1/me/schools',yearsPath,firstClassesPath,_terms,_subjects,'/api/v1/me/schools']);
    expect(api.requests.skip(beforeReview).every((r)=>r.method=='GET'&&r.data==null&&r.queryParameters.isEmpty&&
      r.headers['Authorization']=='Bearer access-initial'&&!r.followRedirects),isTrue);
    expect(find.textContaining('The current exact selections or proposed details could not be verified.'),findsNothing);
    await visible(tester,heading,step:-150);
    await visible(tester,find.text('Synthetic exam'));
    await visible(tester,find.text('2028-02-29 · 09:30 to 10:15'));
    await visible(tester,find.text('I confirm requesting this exact private exam draft once.'));
    await visible(tester,action);
    expect(posts(),0);expect(points(),0);
  }
  testWidgets('real staff schedule explicit known exam review checkbox, one POST and fresh private GET',(tester)async{
    await openDraft(tester);
    final button=find.widgetWithText(FilledButton,'Request reviewed exam draft');
    await visible(tester,button);
    expect(tester.widget<FilledButton>(button).onPressed,isNull);
    await tap(tester,'I confirm requesting this exact private exam draft once.','Request reviewed exam draft',step:-150);
    expect(tester.widget<FilledButton>(button).onPressed,isNotNull);
    expect(posts(),0);expect(points(),0);
    await tap(tester,'Request reviewed exam draft',
      'Exact private exam draft confirmed by its receipt and fresh read-back. No publication was requested.');
    expect(posts(),1);expect(points(),1);
    expect(saved?['state'],'DRAFT');expect(saved?['revision'],0);
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),[_examPath]);
    await tap(tester,'Return to refreshed exam schedule','Refresh exam schedule',step:-150);
    expect(find.text('Create one private exam draft'),findsNothing);
    expect(posts(),1);expect(tester.takeException(),isNull);
  });
  testWidgets('read-only exam schedule never offers new draft entry',(tester)async{
    members=[{..._manager,'permissions':['exams.read','academics.read']}];
    await openSchedule(tester);
    expect(find.text('Review creation of a private exam draft'),findsNothing);
    expect(api.requests.where((r)=>r.path==yearsPath),isEmpty);
    expect(posts(),0);expect(points(),0);
  });
  testWidgets('selected exam review late grant loss sends no creation',(tester)async{
    await openDraft(tester);
    await tap(tester,'I confirm requesting this exact private exam draft once.','Request reviewed exam draft');
    members=[{..._manager,'permissions':['exams.read','academics.read']}];
    await tap(tester,'Request reviewed exam draft','No creation request was sent by this confirmation. Return for a fresh review.');
    expect(posts(),0);expect(points(),0);expect(tester.takeException(),isNull);
  });
  testWidgets('raw protected-read relock clears exact review and confirmed checkbox',(tester)async{
    await openDraft(tester);
    await tap(tester,'I confirm requesting this exact private exam draft once.','Request reviewed exam draft');
    final before=api.requests.length;
    session.suspendProtectedReads();await tester.pumpAndSettle();
    expect(find.text('Review exact proposed exam draft'),findsNothing);
    expect(find.text('Synthetic exam'),findsNothing);expect(find.text('Request reviewed exam draft'),findsNothing);
    expect(api.requests.length,before);expect(posts(),0);expect(points(),0);expect(tester.takeException(),isNull);
  });

}
