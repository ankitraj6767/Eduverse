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
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

final _manager={...allowedSchool,'permissions':['calendar.manage','academics.read']};
const _events='/api/v1/schools/$schoolId/calendar-events';
const _id='6df86578-1765-4d01-89fd-000000000006',_point='$_events/$_id';

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter api;
  final school=SchoolMembership.fromJson(_manager);
  late List<Map<String,Object>> members;
  Object? years,classes;
  Map<String,Object?>? saved,receiptOverride,pointOverride;
  int postStatus=201,pointStatus=200;
  bool unsafePost=false,badClassCache=false;
  Completer<(int,Object?)>? heldPost,heldClass;
  Completer<void>? postStarted,classStarted;
  setUp(()async{
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    directory=SchoolDirectory(dio,session);
    members=[_manager];years=[firstYear];classes=[firstClass];
    saved=null;receiptOverride=null;pointOverride=null;postStatus=201;pointStatus=200;
    unsafePost=false;badClassCache=false;heldPost=null;heldClass=null;postStarted=null;classStarted=null;
    api=DirectoryAdapter((r){
      if(r.path==_events&&r.method=='POST'){
        final body=r.data as Map<String,Object?>;
        saved={...body,'id':_id,'yearLabel':'Year One',
          'classLabel':body['classId']==null?null:'Grade One','section':body['classId']==null?null:'A','state':'DRAFT','revision':0};
        if(heldPost!=null){postStarted?.complete();return heldPost!.future;}
        return (postStatus,receiptOverride??saved);
      }
      if(r.path==_point&&r.method=='GET'){return (pointStatus,pointOverride??saved);}
      if(r.path==firstClassesPath&&heldClass!=null){classStarted?.complete();return heldClass!.future;}
      return switch(r.path){
        '/api/v1/me/schools'=>(200,members),
        yearsPath=>(200,years),firstClassesPath=>(200,classes),
        _=>(404,null),
      };
    });
    dio.httpClientAdapter=api;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      final invalid=(unsafePost&&r.requestOptions.path==_events)||
        (badClassCache&&r.requestOptions.path==firstClassesPath);
      r.headers.set('Cache-Control',invalid?'public':'no-store');h.next(r);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<AcademicYear> year()async=>(await directory.loadClassCalendarEventYears(school,cancel:CancelToken())).single;
  Future<ClassCalendarEventDraftOptions> options()async=>
    directory.loadClassCalendarEventOptions(school,await year(),cancel:CancelToken());
  Future<ReviewedClassCalendarEventDraft> review(ClassCalendarEventDraftOptions o,
      {String title='  Synthetic private event  ',String starts='2028-02-29',String ends='2028-03-01'})=>
    directory.reviewClassCalendarEventDraft(school,o,o.classes.single,title,starts,ends,cancel:CancelToken());
  Future<ClassCalendarEventDraftOutcome> confirm(ReviewedClassCalendarEventDraft d,{bool checked=true})=>
    directory.confirmClassCalendarEventDraft(school,d,confirmed:checked,cancel:CancelToken());
  Future<ClassCalendarEventDraftOutcome> check(ReviewedClassCalendarEventDraft d)=>
    directory.checkClassCalendarEventDraft(school,d,cancel:CancelToken());
  Future<ClassCalendarEventDraftOptions> schoolWideOptions()async=>
    directory.loadSchoolWideCalendarEventOptions(school,await year(),cancel:CancelToken());
  Future<ReviewedClassCalendarEventDraft> schoolWideReview(ClassCalendarEventDraftOptions o,
      {String title='Synthetic private event',String starts='2028-02-29',String ends='2028-03-01'})=>
    directory.reviewSchoolWideCalendarEventDraft(school,o,title,starts,ends,cancel:CancelToken());
  Future<ClassCalendarEventDraftOutcome> schoolWideConfirm(ReviewedClassCalendarEventDraft d,{bool checked=true})=>
    directory.confirmSchoolWideCalendarEventDraft(school,d,confirmed:checked,cancel:CancelToken());
  Future<ClassCalendarEventDraftOutcome> schoolWideCheck(ReviewedClassCalendarEventDraft d)=>
    directory.checkSchoolWideCalendarEventDraft(school,d,cancel:CancelToken());
  int posts()=>api.requests.where((r)=>r.method=='POST').length;
  int points()=>api.requests.where((r)=>r.path==_point).length;

  test('native raw Java strip, Unicode15 controls and strict existing point title parity',(){
    expect(reviewClassCalendarEventDraftText(' \u2000Event\t ','2028-02-29','2028-02-29'),
      (title:'Event',startsOn:'2028-02-29',endsOn:'2028-02-29'));
    expect(reviewClassCalendarEventDraftText('A\u00a0B','2028-02-29','2028-03-01')?.title,'A\u00a0B');
    for(final bad in ['\u00a0','\u00a0Event','Event\u00a0','\uFEFFEvent','A\u0000B','A\u0085B','A\u202eB','A\u{1343f}B']){
      expect(reviewClassCalendarEventDraftText(bad,'2028-02-29','2028-03-01'),isNull);
    }
    expect(reviewClassCalendarEventDraftText('x'*120,'2028-02-29','2028-03-01')?.title,'x'*120);
    expect(reviewClassCalendarEventDraftText('x'*120+' ','2028-02-29','2028-03-01'),isNull);
    expect(reviewClassCalendarEventDraftText('Event','2028-01-01','2029-01-01'),isNotNull);
    expect(reviewClassCalendarEventDraftText('Event','2028-01-01','2029-01-02'),isNull);
    for(final invalid in ['1899-12-31','2027-02-29','2028-2-29','2028-02-29T00:00:00Z','10000-01-01']){
      expect(reviewClassCalendarEventDraftText('Event',invalid,invalid),isNull);
    }
    expect(reviewClassCalendarEventDraftText('Event','2028-03-01','2028-02-29'),isNull);
  });
  test('explicit typed year/class discovery and fresh exact review only, no event traffic',()async{
    final o=await options();
    expect(o.yearLabel,'Year One');expect(o.classes.single.label,'Grade One');expect(o.classes.single.section,'A');
    final d=await review(o);
    expect(d.text,(title:'Synthetic private event',startsOn:'2028-02-29',endsOn:'2028-03-01'));
    expect(d.yearLabel,'Year One');expect(d.classLabel,'Grade One');expect(d.section,'A');
    expect(api.requests.where((r)=>r.path!='/api/v1/me/schools').map((r)=>r.path),
      [yearsPath,yearsPath,firstClassesPath,yearsPath,firstClassesPath]);
    expect(posts(),0);expect(points(),0);
    expect(api.requests.where((r)=>r.path==_events),isEmpty);
  });
  test('literal current pair, foreign typed class and outside-year dates fail closed',()async{
    final o=await options(),other=await options();
    final before=api.requests.length;
    final noManage=SchoolMembership.fromJson({..._manager,'permissions':['calendar.read','academics.read']});
    await expectLater(directory.loadClassCalendarEventYears(noManage,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    await expectLater(directory.reviewClassCalendarEventDraft(school,o,other.classes.single,'Title',
      '2028-02-29','2028-03-01',cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    await expectLater(review(o,starts:'2028-02-28'),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.length,before);
    members=[{..._manager,'permissions':['calendar.manage','academics.manage']}];
    await expectLater(review(o),failure(DirectoryFailureKind.forbidden));
    expect(posts(),0);expect(points(),0);
  });
  test('duplicate class, changed year/class or non-private catalogue, late role loss deny review',()async{
    final o=await options();
    classes=[firstClass,firstClass];
    await expectLater(review(o),failure(DirectoryFailureKind.invalidResponse));classes=[firstClass];
    classes=[{...firstClass,'section':'B'}];
    await expectLater(review(o),failure(DirectoryFailureKind.forbidden));classes=[firstClass];
    years=[secondYear];
    await expectLater(review(o),failure(DirectoryFailureKind.forbidden));years=[firstYear];
    badClassCache=true;
    await expectLater(review(o),failure(DirectoryFailureKind.invalidResponse));badClassCache=false;
    heldClass=Completer<(int,Object?)>();classStarted=Completer<void>();
    final denied=expectLater(review(o),failure(DirectoryFailureKind.forbidden));await classStarted!.future;
    members=[{..._manager,'permissions':['academics.read']}];
    heldClass!.complete((200,[firstClass]));await denied;
    expect(posts(),0);expect(points(),0);
  });
  test('unchecked sends zero; explicit exact class EVENT POST201 once and independent known point DRAFT0',()async{
    final o=await options(),d=await review(o),competing=await review(o);
    final before=api.requests.length;
    expect(await confirm(d,checked:false),ClassCalendarEventDraftOutcome.notSent);
    expect(api.requests.length,before);
    expect(await confirm(d),ClassCalendarEventDraftOutcome.recorded);
    expect(await confirm(d),ClassCalendarEventDraftOutcome.notSent);
    expect(await confirm(competing),ClassCalendarEventDraftOutcome.notSent);
    expect(posts(),1);expect(points(),1);
    final post=api.requests.singleWhere((r)=>r.method=='POST');
    expect(post.path,_events);expect(post.data,{'yearId':firstId,'classId':firstClass['id'],
      'title':'Synthetic private event','kind':'EVENT','startsOn':'2028-02-29','endsOn':'2028-03-01'});
    expect(saved?['state'],'DRAFT');expect(saved?['revision'],0);
    expect(api.requests.where((r)=>r.path.startsWith(_events)).map((r)=>r.path),[_events,_point]);
    for(final r in api.requests){
      expect(r.headers['Authorization'],'Bearer access-initial');
      expect(r.followRedirects,isFalse);expect(r.queryParameters,isEmpty);
    }
  });
  test('late exact class change or current dual grant loss before confirm sends zero',()async{
    final d=await review(await options());
    classes=[{...firstClass,'label':'Changed class'}];
    expect(await confirm(d),ClassCalendarEventDraftOutcome.notSent);classes=[firstClass];
    members=[{..._manager,'permissions':['calendar.manage']}];
    expect(await confirm(d),ClassCalendarEventDraftOutcome.notSent);
    expect(posts(),0);expect(points(),0);
  });
  test('lost POST response: no trusted ID, no scan/retry including fresh same proposal',()async{
    final d=await review(await options());postStatus=503;
    expect(await confirm(d),ClassCalendarEventDraftOutcome.uncertain);
    expect(saved?['id'],_id);expect(d.mayCheck,isFalse);
    final before=api.requests.length;
    expect(await check(d),ClassCalendarEventDraftOutcome.uncertain);
    expect(await confirm(d),ClassCalendarEventDraftOutcome.notSent);
    expect(api.requests.length,before);
    final reopened=await review(await options());
    expect(await confirm(reopened),ClassCalendarEventDraftOutcome.notSent);
    expect(posts(),1);expect(points(),0);
    expect(api.requests.where((r)=>r.path==_events&&r.method=='GET'),isEmpty);
  });
  test('wrong HTTP200 receipt cannot authorize point observation',()async{
    final d=await review(await options());postStatus=200;
    expect(await confirm(d),ClassCalendarEventDraftOutcome.uncertain);
    expect(d.mayCheck,isFalse);expect(await check(d),ClassCalendarEventDraftOutcome.uncertain);
    expect(await confirm(d),ClassCalendarEventDraftOutcome.notSent);expect(posts(),1);expect(points(),0);
  });
  test('exact body unprivate HTTP201 cannot authorize known point read',()async{
    final d=await review(await options());unsafePost=true;
    expect(await confirm(d),ClassCalendarEventDraftOutcome.uncertain);
    expect(d.mayCheck,isFalse);expect(await check(d),ClassCalendarEventDraftOutcome.uncertain);
    expect(await confirm(d),ClassCalendarEventDraftOutcome.notSent);expect(posts(),1);expect(points(),0);
  });
  for(final drift in ['closure','schoolwide','title']){
    test('valid private HTTP201 wrong $drift receipt does not establish random ID',()async{
      final d=await review(await options());
      receiptOverride={'id':_id,'yearId':firstId,'classId':firstClass['id'],
        'title':'Synthetic private event','kind':'EVENT','startsOn':'2028-02-29','endsOn':'2028-03-01',
        'state':'DRAFT','revision':0,'yearLabel':'Year One','classLabel':'Grade One','section':'A'};
      if(drift=='closure'){receiptOverride!['kind']='CLOSURE';}
      if(drift=='schoolwide'){receiptOverride!['classId']=null;receiptOverride!['classLabel']=null;receiptOverride!['section']=null;}
      if(drift=='title'){receiptOverride!['title']='Different event';}
      expect(await confirm(d),ClassCalendarEventDraftOutcome.uncertain);
      expect(d.mayCheck,isFalse);expect(await check(d),ClassCalendarEventDraftOutcome.uncertain);
      expect(await confirm(d),ClassCalendarEventDraftOutcome.notSent);expect(posts(),1);expect(points(),0);
    });
  }
  test('known private 201 ID permits explicit read-only matching observation after point transport failure',()async{
    final d=await review(await options());pointStatus=503;
    expect(await confirm(d),ClassCalendarEventDraftOutcome.uncertain);expect(d.mayCheck,isTrue);
    pointStatus=200;expect(await check(d),ClassCalendarEventDraftOutcome.observed);
    expect(d.mayCheck,isFalse);expect(await confirm(d),ClassCalendarEventDraftOutcome.notSent);
    expect(posts(),1);expect(points(),2);
  });
  test('valid later point or contradictory exact tuple remains uncertain after matching regression',()async{
    final d=await review(await options());pointStatus=503;
    expect(await confirm(d),ClassCalendarEventDraftOutcome.uncertain);
    pointStatus=200;pointOverride={...saved!,'state':'PUBLISHED','revision':1};
    expect(await check(d),ClassCalendarEventDraftOutcome.uncertain);expect(d.mayCheck,isFalse);
    pointOverride=null;
    final before=api.requests.length;
    expect(await check(d),ClassCalendarEventDraftOutcome.uncertain);
    expect(await confirm(d),ClassCalendarEventDraftOutcome.notSent);expect(api.requests.length,before);
    expect(posts(),1);expect(points(),2);
  });
  test('raw relock clears options and review, no write',()async{
    final o=await options(),d=await review(o);
    session.suspendProtectedReads();
    expect(o.classes,isEmpty);expect(o.yearLabel,isNull);expect(d.text,isNull);
    expect(d.classLabel,isNull);expect(await confirm(d),ClassCalendarEventDraftOutcome.notSent);expect(posts(),0);
  });
  test('same-generation bearer rotation during unresolved POST clears proposal and prevents point/retry',()async{
    final d=await review(await options()),lease=await session.access(),generation=session.generation;
    heldPost=Completer<(int,Object?)>();postStarted=Completer<void>();
    final pending=confirm(d);await postStarted!.future;
    try{
      final before=api.requests.length;
      expect(await confirm(d),ClassCalendarEventDraftOutcome.notSent);
      expect(await check(d),ClassCalendarEventDraftOutcome.uncertain);
      expect(api.requests.length,before);expect(posts(),1);expect(points(),0);
      await session.access(rejected:lease);expect(session.generation,generation);
      expect(d.text,isNull);expect(d.mayCheck,isFalse);
    }finally{heldPost!.complete((201,saved));}
    expect(await pending,ClassCalendarEventDraftOutcome.uncertain);
    expect(await check(d),ClassCalendarEventDraftOutcome.uncertain);
    expect(posts(),1);expect(points(),0);
  });
  test('late current manage loss after POST denies receipt and no point read',()async{
    final d=await review(await options());
    heldPost=Completer<(int,Object?)>();postStarted=Completer<void>();
    final pending=confirm(d);await postStarted!.future;
    members=[{..._manager,'permissions':['calendar.read','academics.read']}];
    heldPost!.complete((201,saved));
    expect(await pending,ClassCalendarEventDraftOutcome.uncertain);
    expect(d.mayCheck,isFalse);expect(await check(d),ClassCalendarEventDraftOutcome.uncertain);
    expect(await confirm(d),ClassCalendarEventDraftOutcome.notSent);expect(posts(),1);expect(points(),0);
  });
  test('school-wide explicit year review without class discovery; separate wrappers and one exact null-scope EVENT',()async{
    final o=await schoolWideOptions(),d=await schoolWideReview(o);
    expect(o.classes,isEmpty);expect(d.yearLabel,'Year One');expect(d.classLabel,isNull);expect(d.section,isNull);
    expect(api.requests.where((r)=>r.path==firstClassesPath),isEmpty);
    final before=api.requests.length;
    expect(await schoolWideConfirm(d,checked:false),ClassCalendarEventDraftOutcome.notSent);
    expect(await confirm(d),ClassCalendarEventDraftOutcome.notSent);
    expect(api.requests.length,before);
    expect(await schoolWideConfirm(d),ClassCalendarEventDraftOutcome.recorded);
    expect(await schoolWideConfirm(d),ClassCalendarEventDraftOutcome.notSent);
    expect(posts(),1);expect(points(),1);
    expect(api.requests.singleWhere((r)=>r.method=='POST').data,{'yearId':firstId,'classId':null,
      'title':'Synthetic private event','kind':'EVENT','startsOn':'2028-02-29','endsOn':'2028-03-01'});
    expect(saved?['classLabel'],isNull);expect(saved?['section'],isNull);
    expect(api.requests.where((r)=>r.path==firstClassesPath),isEmpty);
    expect(api.requests.where((r)=>r.path.startsWith(_events)).map((r)=>r.path),[_events,_point]);
    final classDraft=await review(await options());
    expect(await schoolWideConfirm(classDraft),ClassCalendarEventDraftOutcome.notSent);
    expect(directory.canConfirmClassCalendarEventDraft(school,classDraft),isTrue);
  });
  test('school-wide never follows implicitly from class options and requires exact eligible year and both grants',()async{
    final classOptions=await options(),wide=await schoolWideOptions();
    await expectLater(schoolWideReview(classOptions),failure(DirectoryFailureKind.forbidden));
    await expectLater(directory.reviewClassCalendarEventDraft(school,wide,classOptions.classes.single,
      'Title','2028-02-29','2028-03-01',cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    await expectLater(schoolWideReview(wide,starts:'2028-02-28'),failure(DirectoryFailureKind.forbidden));
    final d=await schoolWideReview(wide);
    years=[secondYear];
    expect(await schoolWideConfirm(d),ClassCalendarEventDraftOutcome.notSent);
    years=[firstYear];members=[{..._manager,'permissions':['calendar.read','academics.read']}];
    expect(await schoolWideConfirm(d),ClassCalendarEventDraftOutcome.notSent);
    expect(posts(),0);expect(points(),0);
  });
  for(final drift in ['classLabel','section','classId','closure']){
    test('school-wide malformed scope or closure $drift never establishes a trusted ID',()async{
      final d=await schoolWideReview(await schoolWideOptions());
      receiptOverride={'id':_id,'yearId':firstId,'classId':null,
        'title':'Synthetic private event','kind':'EVENT','startsOn':'2028-02-29','endsOn':'2028-03-01',
        'state':'DRAFT','revision':0,'yearLabel':'Year One','classLabel':null,'section':null};
      if(drift=='closure'){receiptOverride!['kind']='CLOSURE';}
      else{receiptOverride![drift]=drift=='classId'?firstClass['id']:'Unexpected class scope';}
      expect(await schoolWideConfirm(d),ClassCalendarEventDraftOutcome.uncertain);
      expect(d.mayCheck,isFalse);expect(await schoolWideCheck(d),ClassCalendarEventDraftOutcome.uncertain);
      expect(await schoolWideConfirm(d),ClassCalendarEventDraftOutcome.notSent);
      expect(posts(),1);expect(points(),0);
    });
  }
  test('school-wide lost receipt never scans, retries or starts same proposal again',()async{
    final d=await schoolWideReview(await schoolWideOptions());postStatus=503;
    expect(await schoolWideConfirm(d),ClassCalendarEventDraftOutcome.uncertain);
    expect(d.mayCheck,isFalse);expect(await schoolWideCheck(d),ClassCalendarEventDraftOutcome.uncertain);
    final reopened=await schoolWideReview(await schoolWideOptions());
    expect(await schoolWideConfirm(reopened),ClassCalendarEventDraftOutcome.notSent);
    expect(posts(),1);expect(points(),0);
    expect(api.requests.where((r)=>r.path==_events&&r.method=='GET'),isEmpty);
  });
  test('school-wide exact private 201 with failed point permits one explicit known-id read-only observation',()async{
    final d=await schoolWideReview(await schoolWideOptions());pointStatus=503;
    expect(await schoolWideConfirm(d),ClassCalendarEventDraftOutcome.uncertain);
    expect(d.mayCheck,isTrue);expect(await check(d),ClassCalendarEventDraftOutcome.uncertain);
    pointStatus=200;expect(await schoolWideCheck(d),ClassCalendarEventDraftOutcome.observed);
    expect(await schoolWideConfirm(d),ClassCalendarEventDraftOutcome.notSent);
    expect(posts(),1);expect(points(),2);
    expect(api.requests.where((r)=>r.path==firstClassesPath),isEmpty);
  });
  test('school-wide held POST late current grant loss hides receipt and prevents point or resend',()async{
    final d=await schoolWideReview(await schoolWideOptions());
    heldPost=Completer<(int,Object?)>();postStarted=Completer<void>();
    final pending=schoolWideConfirm(d);await postStarted!.future;
    members=[{..._manager,'permissions':['calendar.read','academics.read']}];
    heldPost!.complete((201,saved));
    expect(await pending,ClassCalendarEventDraftOutcome.uncertain);
    expect(d.mayCheck,isFalse);expect(await schoolWideCheck(d),ClassCalendarEventDraftOutcome.uncertain);
    expect(await schoolWideConfirm(d),ClassCalendarEventDraftOutcome.notSent);expect(posts(),1);expect(points(),0);
  });
  test('school-wide held POST raw bearer rotation scrubs proposal and prevents point or resend',()async{
    final d=await schoolWideReview(await schoolWideOptions()),lease=await session.access();
    heldPost=Completer<(int,Object?)>();postStarted=Completer<void>();
    final pending=schoolWideConfirm(d);await postStarted!.future;
    try{
      await session.access(rejected:lease);
      expect(d.text,isNull);expect(d.mayCheck,isFalse);
    }finally{heldPost!.complete((201,saved));}
    expect(await pending,ClassCalendarEventDraftOutcome.uncertain);
    expect(await schoolWideCheck(d),ClassCalendarEventDraftOutcome.uncertain);
    expect(posts(),1);expect(points(),0);
  });
  test('school-wide raw relock clears reviewed year and private title without a request',()async{
    final o=await schoolWideOptions(),d=await schoolWideReview(o);
    session.suspendProtectedReads();
    expect(o.yearLabel,isNull);expect(d.text,isNull);expect(d.yearLabel,isNull);
    expect(await schoolWideConfirm(d),ClassCalendarEventDraftOutcome.notSent);expect(posts(),0);expect(points(),0);
  });
  test('school-wide exact point contradiction cannot become matching evidence on later regression',()async{
    final d=await schoolWideReview(await schoolWideOptions());pointStatus=503;
    expect(await schoolWideConfirm(d),ClassCalendarEventDraftOutcome.uncertain);
    pointStatus=200;pointOverride={...saved!,'classId':firstClass['id'],'classLabel':'Grade One','section':'A'};
    expect(await schoolWideCheck(d),ClassCalendarEventDraftOutcome.uncertain);
    expect(d.mayCheck,isFalse);
    pointOverride=null;
    final before=api.requests.length;
    expect(await schoolWideCheck(d),ClassCalendarEventDraftOutcome.uncertain);
    expect(api.requests.length,before);expect(posts(),1);expect(points(),2);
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
  Future<void> openRegister(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tap(tester,'Oak Grove','School tools · Read only');
    await tap(tester,'School calendar','Staff calendar register');
    await tap(tester,'Staff calendar register','Show staff calendar month');
    expect(api.requests.where((r)=>r.path==_events),isEmpty);
  }
  Future<void> enter(WidgetTester tester,String label,String text)async{
    final field=find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText==label);
    await visible(tester,field);
    await tester.enterText(field,text);await tester.pump();
  }
  Future<void> openDraft(WidgetTester tester)async{
    await openRegister(tester);
    expect(api.requests.where((r)=>r.path==yearsPath),isEmpty);
    await tap(tester,'Review creation of a class event draft','Load event academic years');
    expect(api.requests.where((r)=>r.path==yearsPath),isEmpty);
    await tap(tester,'Load event academic years','Select the event academic year');
    await tap(tester,'Year One','Selected academic year: Year One');
    expect(api.requests.where((r)=>r.path==firstClassesPath),isEmpty);
    await tap(tester,'Load selected year event classes','Select the event class and section');
    await tap(tester,'Grade One · Section A','Selected class: Grade One · Section A');
    await enter(tester,'Class event title','Synthetic private event');
    await enter(tester,'Event start date (YYYY-MM-DD)','2028-02-29');
    await enter(tester,'Event end date (YYYY-MM-DD)','2028-03-01');
    expect(posts(),0);expect(points(),0);
    final before=api.requests.length,lease=await session.access();
    final prepare=await visible(tester,find.text('Review exact private class event draft'));
    await tester.runAsync(()async{await tester.tap(prepare);});
    final heading=find.text('Review exact proposed class event draft');
    final send=find.widgetWithText(FilledButton,'Request reviewed class event draft');
    // The new review can rebuild at a different scroll position. Wait for
    // either exact review witness, not for the lazy bottom button alone.
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty){break;}
    }
    expect(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty,isTrue);
    final trace=api.requests.skip(before).toList();
    expect(trace.map((r)=>r.path),[
      '/api/v1/me/schools',yearsPath,firstClassesPath,'/api/v1/me/schools',
    ]);
    for(final r in trace){
      expect(r.method,'GET');expect(r.data,isNull);expect(r.queryParameters,isEmpty);
      expect(r.headers['Authorization'],'Bearer ${lease.token}');
      expect(r.headers['Cache-Control'],'no-store');expect(r.followRedirects,isFalse);
    }
    expect(posts(),0);expect(points(),0);
    await visible(tester,heading,step:-140);
    await visible(tester,find.text('Synthetic private event'));
    await visible(tester,find.text('2028-02-29 to 2028-03-01 (school dates)'));
    await visible(tester,find.text('I confirm requesting this exact private class EVENT draft once.'));
    await visible(tester,send);
    expect(tester.widget<FilledButton>(send).onPressed,isNull);
    expect(posts(),0);expect(points(),0);
  }
  testWidgets('staff calendar class EVENT explicit review checkbox and one private POST/known GET only',(tester)async{
    await openDraft(tester);
    final button=find.widgetWithText(FilledButton,'Request reviewed class event draft');
    await visible(tester,button);
    expect(tester.widget<FilledButton>(button).onPressed,isNull);
    await tap(tester,'I confirm requesting this exact private class EVENT draft once.','Request reviewed class event draft',step:-140);
    expect(tester.widget<FilledButton>(button).onPressed,isNotNull);
    expect(posts(),0);
    await tap(tester,'Request reviewed class event draft',
      'Exact private class event draft confirmed by its receipt and fresh read-back. No publication was requested.');
    expect(posts(),1);expect(points(),1);expect(saved?['state'],'DRAFT');expect(saved?['revision'],0);
    expect(saved?['classId'],firstClass['id']);expect(saved?['kind'],'EVENT');
    expect(api.requests.where((r)=>r.path.startsWith(_events)).map((r)=>r.path),[_events,_point]);
    final before=api.requests.length;
    await tap(tester,'Return to staff calendar register','Show staff calendar month',step:-140);
    expect(find.text('Create one private class event draft'),findsNothing);
    expect(api.requests.length,before);expect(posts(),1);expect(tester.takeException(),isNull);
  });
  testWidgets('calendar reader without manage cannot open new class draft entry',(tester)async{
    members=[{..._manager,'permissions':['calendar.read','academics.read']}];
    await openRegister(tester);
    expect(find.text('Review creation of a class event draft'),findsNothing);
    expect(find.text('Review creation of a school-wide event draft'),findsNothing);
    expect(api.requests.where((r)=>r.path==yearsPath),isEmpty);
    expect(posts(),0);expect(points(),0);
  });
  testWidgets('late current manage loss after review prevents creation',(tester)async{
    await openDraft(tester);
    await tap(tester,'I confirm requesting this exact private class EVENT draft once.','Request reviewed class event draft',step:-140);
    members=[{..._manager,'permissions':['calendar.read','academics.read']}];
    await tap(tester,'Request reviewed class event draft',
      'No creation request was sent by this confirmation. Return for a fresh review.');
    expect(posts(),0);expect(points(),0);expect(tester.takeException(),isNull);
  });
  Future<void> clearedAndReopen(WidgetTester tester,int before)async{
    await tester.pumpAndSettle();
    expect(find.text('Show staff calendar month'),findsOneWidget);
    expect(find.text('Review exact proposed class event draft'),findsNothing);
    expect(find.text('Synthetic private event'),findsNothing);
    expect(find.text('Request reviewed class event draft'),findsNothing);
    expect(find.text('Load event academic years'),findsNothing);
    expect(api.requests.length,before);expect(posts(),0);expect(points(),0);
    await tap(tester,'Review creation of a class event draft','Load event academic years');
    expect(api.requests.length,before);
    expect(find.text('Synthetic private event'),findsNothing);
    expect(posts(),0);expect(tester.takeException(),isNull);
  }
  testWidgets('raw suspend/resume clears class-event parent+child and requires explicit fresh reopen',(tester)async{
    await openDraft(tester);
    await tap(tester,'I confirm requesting this exact private class EVENT draft once.','Request reviewed class event draft',step:-140);
    final before=api.requests.length,epoch=session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch,revalidate:false);
    await clearedAndReopen(tester,before);
  });
  testWidgets('same-generation token rotation clears calendar parent and private review; fresh explicit reads only',(tester)async{
    await openDraft(tester);
    await tap(tester,'I confirm requesting this exact private class EVENT draft once.','Request reviewed class event draft',step:-140);
    final before=api.requests.length,lease=await session.access(),generation=session.generation;
    final rotated=await session.access(rejected:lease);
    expect(rotated.token,'access-rotated');expect(session.generation,generation);
    await clearedAndReopen(tester,before);
    await tap(tester,'Load event academic years','Select the event academic year');
    expect(api.requests.skip(before).where((r)=>r.path==yearsPath),hasLength(1));
    expect(api.requests.skip(before).every((r)=>r.method=='GET'&&r.headers['Authorization']=='Bearer access-rotated'),isTrue);
    expect(posts(),0);expect(points(),0);expect(tester.takeException(),isNull);
  });

  testWidgets('staff calendar school-wide explicit separate draft review never enumerates classes',(tester)async{
    await openRegister(tester);
    await tap(tester,'Review creation of a school-wide event draft','Load event academic years');
    await tap(tester,'Load event academic years','Select the event academic year');
    await tap(tester,'Year One','Selected academic year: Year One');
    await tap(tester,'Check selected school-wide event year','Selected scope: Entire school (no class)');
    expect(find.text('Select the event class and section'),findsNothing);
    await enter(tester,'School-wide event title','Synthetic private event');
    await enter(tester,'Event start date (YYYY-MM-DD)','2028-02-29');
    await enter(tester,'Event end date (YYYY-MM-DD)','2028-03-01');
    expect(posts(),0);expect(points(),0);
    final target=await visible(tester,find.text('Review exact private school-wide event draft'));
    await tester.runAsync(()async{await tester.tap(target);});
    final heading=find.text('Review exact proposed school-wide event draft');
    final send=find.widgetWithText(FilledButton,'Request reviewed school-wide event draft');
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty){break;}
    }
    expect(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty,isTrue);
    await visible(tester,send);
    expect(tester.widget<FilledButton>(send).onPressed,isNull);
    await tap(tester,'I confirm requesting this exact private school-wide EVENT draft once.','Request reviewed school-wide event draft',step:-140);
    expect(tester.widget<FilledButton>(send).onPressed,isNotNull);
    await tap(tester,'Request reviewed school-wide event draft',
      'Exact private school-wide event draft confirmed by its receipt and fresh read-back. No publication was requested.');
    expect(posts(),1);expect(points(),1);expect(saved?['classId'],isNull);expect(saved?['kind'],'EVENT');
    expect(api.requests.where((r)=>r.path==firstClassesPath),isEmpty);
    expect(api.requests.where((r)=>r.path.startsWith(_events)).map((r)=>r.path),[_events,_point]);
    expect(tester.takeException(),isNull);
  });

}
