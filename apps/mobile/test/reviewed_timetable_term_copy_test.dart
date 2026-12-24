import 'dart:async';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,FilledButton;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstYear,firstClass,yearsPath,firstClassesPath;
import 'assigned_timetable_test.dart' show mathematics,firstTermId,nextTermId,termsPath,schoolClasses,firstTable;
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,failure;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _source={'id':firstTermId,'label':'Source term','startsOn':'2028-02-29','endsOn':'2028-03-31'};
const _target={'id':nextTermId,'label':'Target term','startsOn':'2028-04-01','endsOn':'2028-05-31'};
const _path='$schoolClasses/terms/$nextTermId/timetable-copy';
final _manager={...allowedSchool,'permissions':['academics.read','academics.manage']};
final _period={...mathematics,'weekday':2};
String _clockAt(int minutes)=>'${(minutes~/60).toString().padLeft(2,'0')}:${(minutes%60).toString().padLeft(2,'0')}';

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter api;
  final school=SchoolMembership.fromJson(_manager);
  late bool grant,lateLoss,lateIdentityDrift,reviewSeen;
  late String membershipName,expectedBearer;
  late List<Map<String,Object?>> terms;
  late Map<String,Object?> body;
  late int postStatus,posts,disableReadback;
  late bool loseAfterPost,alterAfterPost,postDidNotCommit;
  Map<String,Object?>? receiptOverride;
  Completer<void>? postStarted,postRelease;
  const goldenId='3d9e6cdc-14c0-81d6-a845-071037fa2f9e';
  Map<String,Object?> basis()=>{'source':_source,'target':_target,'sourcePeriods':[_period],
    'fingerprint':'a'*64,'alreadyRecorded':false,'targetContainsOtherPeriods':false};
  setUp(()async{
    grant=true;lateLoss=false;lateIdentityDrift=false;reviewSeen=false;membershipName='Oak Grove';expectedBearer='Bearer access-initial';terms=[_source,_target];body=basis();
    postStatus=201;posts=0;disableReadback=0;loseAfterPost=false;alterAfterPost=false;postDidNotCommit=false;receiptOverride=null;postStarted=null;postRelease=null;
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));directory=SchoolDirectory(dio,session);
    api=DirectoryAdapter((r)async{
      expect(r.headers['Authorization'],expectedBearer);
      expect(r.followRedirects,isFalse);
      if(r.path==_path&&r.method=='POST'){
        expect(r.queryParameters,isEmpty);
        expect(r.data,{'sourceTermId':firstTermId,'periodIds':[_period['id']],'expectedFingerprint':'a'*64});
        posts++;
        postStarted?.complete();
        if(postRelease!=null)await postRelease!.future;
        if(!postDidNotCommit)body={...basis(),'alreadyRecorded':true,'targetContainsOtherPeriods':postStatus==200};
        if(alterAfterPost)body={...body,'fingerprint':'b'*64};
        if(loseAfterPost)grant=false;
        return (postStatus,receiptOverride??{'sourceTermId':firstTermId,'targetTermId':nextTermId,
          'recordedPeriods':[{..._period,'id':goldenId}],'targetContainsOtherPeriods':postStatus==200});
      }
      expect(r.method,'GET');expect(r.data,isNull);
      if(r.path==_path){
        expect(r.queryParameters,{'sourceTerm':firstTermId});
        if(posts>0&&disableReadback>0){disableReadback--;return (503,null);}
        reviewSeen=true;
        if(lateLoss)grant=false;
        return (200,body);
      }
      expect(r.queryParameters,isEmpty);
      if(r.path==termsPath&&reviewSeen&&lateIdentityDrift)membershipName='Changed school identity';
      return switch(r.path){
        '/api/v1/me/schools'=>(200,[grant?{..._manager,'displayName':membershipName}:{...allowedSchool,'permissions':['academics.read']}]),
        yearsPath=>(200,[firstYear]),
        firstClassesPath=>(200,[firstClass]),
        termsPath=>(200,terms),
        firstTable=>(200,[_period]),
        _=>(404,null),
      };
    });
    dio.httpClientAdapter=api;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control','no-store');handler.next(response);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<List<ManagedTimetableTerm>> select()async{
    final year=(await directory.managedTimetableYears(school,cancel:CancelToken())).single;
    final course=(await directory.managedTimetableClasses(school,year,cancel:CancelToken())).single;
    return directory.managedTimetableTerms(school,year,course,cancel:CancelToken());
  }
  Future<ReviewedTimetableTermCopy> review(List<ManagedTimetableTerm> terms)=>
    directory.reviewTimetableTermCopy(school,terms.first,terms.last,cancel:CancelToken());

  test('exact current same class source/target review, opaque native fingerprint, no mutation or teacher access',()async{
    final selected=await select();expect(api.requests.where((r)=>r.path==_path),isEmpty);
    final r=await review(selected);
    expect(r.sourceLabel,'Source term');expect(r.targetLabel,'Target term');
    expect(r.fingerprint,'a'*64);expect(r.alreadyRecorded,isFalse);expect(r.targetContainsOtherPeriods,isFalse);
    expect(r.sourcePeriods.single,(subjectCode:'MATH1',subjectLabel:'Mathematics',weekday:2,
      startsAt:'09:00',endsAt:'09:45',room:'R-12'));
    expect(api.requests.where((r)=>r.path==_path),hasLength(1));
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
    expect(api.requests.where((r)=>r.path.contains('/staff')||r.path.contains('/my-classes')),isEmpty);
  });
  test('strict 50 period bound and exact recorded target-other evidence preserved',()async{
    final selected=await select();
    body={...basis(),'sourcePeriods':List.generate(50,(i)=>{..._period,
      'id':'29c75a92-959c-4f9b-ac30-${i.toString().padLeft(12,'0')}',
      'startsAt':_clockAt(i*15),'endsAt':_clockAt((i+1)*15)}),
      'alreadyRecorded':true,'targetContainsOtherPeriods':true};
    final r=await review(selected);expect(r.sourcePeriods,hasLength(50));
    expect(r.alreadyRecorded,isTrue);expect(r.targetContainsOtherPeriods,isTrue);
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
  });
  test('refuse wrong scope/same term/different class selection instance and stale target metadata before point',()async{
    final selected=await select(),different=await select();
    await expectLater(directory.reviewTimetableTermCopy(school,selected.first,selected.first,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    await expectLater(directory.reviewTimetableTermCopy(school,selected.first,different.last,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    final readOnly=SchoolMembership.fromJson({...allowedSchool,'permissions':['academics.read']});
    await expectLater(directory.reviewTimetableTermCopy(readOnly,selected.first,selected.last,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    terms=[_source,{..._target,'label':'Changed target'}];
    await expectLater(review(selected),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.where((r)=>r.path==_path),isEmpty);
  });
  test('closed review rejects invalid scope, fingerprint, empty/cap, duplicate/order, unknown teacher and contradictory target flags',()async{
    final selected=await select();
    final earlier={..._period,'id':'335d2c0e-65e7-4388-bfcd-1764479bcba5','startsAt':'08:00','endsAt':'08:45'};
    final wrongs=[
      {...basis(),'source':_target},
      {...basis(),'target':{..._target,'endsOn':'2028-06-01'}},
      {...basis(),'fingerprint':'A'*64},
      {...basis(),'sourcePeriods':[]},
      {...basis(),'sourcePeriods':List.generate(51,(i)=>{..._period,'id':'29c75a92-959c-4f9b-ac30-${i.toString().padLeft(12,'0')}'})},
      {...basis(),'sourcePeriods':[_period,_period]},
      {...basis(),'sourcePeriods':[_period,earlier]},
      {...basis(),'sourcePeriods':[{..._period,'teacherSubject':'not-allowed'}]},
      {...basis(),'sourcePeriods':[{..._period,'weekday':8}]},
      {...basis(),'targetContainsOtherPeriods':true},
    ];
    for(final invalid in wrongs){
      body=invalid;
      await expectLater(review(selected),failure(DirectoryFailureKind.invalidResponse));
    }
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
  });
  test('current manage loss after native GET suppresses review',()async{
    final selected=await select();lateLoss=true;
    await expectLater(review(selected),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.where((r)=>r.path==_path),hasLength(1));
  });
  test('late school identity shape drift during final term proof suppresses exact review',()async{
    final selected=await select();lateIdentityDrift=true;
    await expectLater(review(selected),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.where((r)=>r.path==_path),hasLength(1));
    expect(membershipName,'Changed school identity');
    expect(api.requests.last.path,'/api/v1/me/schools');
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
  });
  test('raw privacy relock clears native fingerprint, terms, period data and flags',()async{
    final selected=await select(),r=await review(selected);session.suspendProtectedReads();
    expect(r.sourceLabel,isNull);expect(r.targetLabel,isNull);expect(r.fingerprint,isNull);
    expect(r.alreadyRecorded,isNull);expect(r.targetContainsOtherPeriods,isNull);expect(r.sourcePeriods,isEmpty);
  });
  test('same-generation bearer rotation clears review basis',()async{
    final selected=await select(),r=await review(selected);
    final lease=await session.access(),generation=session.generation;
    final rotated=await session.access(rejected:lease);
    expect(rotated.token,'access-rotated');expect(session.generation,generation);
    expect(r.fingerprint,isNull);expect(r.sourcePeriods,isEmpty);
    expect(directory.isCurrentTimetableTermCopy(school,selected.first,selected.last,r),isFalse);
  });


  Future<TimetableCopyOutcome> confirm(List<ManagedTimetableTerm> selected,ReviewedTimetableTermCopy r,{bool confirmed=true})=>
    directory.confirmTimetableTermCopy(school,selected.first,selected.last,r,confirmed:confirmed,cancel:CancelToken());
  Future<TimetableCopyOutcome> check(List<ManagedTimetableTerm> selected,ReviewedTimetableTermCopy r)=>
    directory.checkTimetableTermCopy(school,selected.first,selected.last,r,cancel:CancelToken());

  test('exact target UUIDv8 native golden receipt, one POST201 and independent GET',()async{
    final selected=await select(),r=await review(selected);
    expect(r.mayConfirm,isTrue);expect(posts,0);
    expect(await confirm(selected,r),TimetableCopyOutcome.recorded);
    expect(r.observedOtherPeriods,isFalse);expect(posts,1);
    expect(api.requests.where((r)=>r.path==_path&&r.method=='GET'),hasLength(3));
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),[_path]);
    expect(await confirm(selected,r),TimetableCopyOutcome.notSent);expect(posts,1);
  });
  test('unchecked explicit confirmation issues zero requests and leaves the exact review usable',()async{
    final selected=await select(),r=await review(selected);
    final before=api.requests.length;
    expect(await confirm(selected,r,confirmed:false),TimetableCopyOutcome.notSent);
    expect(api.requests.length,before);expect(posts,0);expect(r.mayConfirm,isTrue);
    expect(await confirm(selected,r),TimetableCopyOutcome.recorded);expect(posts,1);
  });
  test('two held same-target reviews share one local claim, no second POST or resend',()async{
    final selected=await select(),first=await review(selected),second=await review(selected);
    expect(first.mayConfirm,isTrue);expect(second.mayConfirm,isTrue);
    final started=Completer<void>(),release=Completer<void>();
    postStarted=started;postRelease=release;
    final pending=confirm(selected,first);
    await started.future;
    try{
      final before=api.requests.length;
      expect(await confirm(selected,second),TimetableCopyOutcome.notSent);
      expect(await confirm(selected,first),TimetableCopyOutcome.notSent);
      expect(await check(selected,first),TimetableCopyOutcome.uncertain);
      expect(api.requests.length,before);expect(posts,1);
    }finally{release.complete();}
    expect(await pending,TimetableCopyOutcome.recorded);
    final count=api.requests.length;
    expect(await confirm(selected,second),TimetableCopyOutcome.notSent);
    expect(api.requests.length,count);expect(posts,1);
  });
  test('same exact preflight recorded evidence never POSTs and is noncausal',()async{
    final selected=await select(),r=await review(selected);
    body={...basis(),'alreadyRecorded':true,'targetContainsOtherPeriods':true};
    expect(await confirm(selected,r),TimetableCopyOutcome.observed);
    expect(r.observedOtherPeriods,isTrue);expect(posts,0);
    expect(await confirm(selected,r),TimetableCopyOutcome.notSent);
    final historic=await review(selected);
    expect(historic.mayConfirm,isFalse);expect(await confirm(selected,historic),TimetableCopyOutcome.notSent);expect(posts,0);
  });
  test('native 200 replay with exact deterministic subset plus fresh readback is noncausal',()async{
    final selected=await select(),r=await review(selected);postStatus=200;
    expect(await confirm(selected,r),TimetableCopyOutcome.observed);
    expect(r.observedOtherPeriods,isTrue);expect(posts,1);
    expect(await confirm(selected,r),TimetableCopyOutcome.notSent);
  });
  test('lost POST response and unavailable independent GET retain fence; exact later GET only observation',()async{
    final selected=await select(),r=await review(selected);postStatus=503;disableReadback=1;
    expect(await confirm(selected,r),TimetableCopyOutcome.uncertain);
    expect(r.mayCheck,isTrue);expect(posts,1);
    expect(await confirm(selected,r),TimetableCopyOutcome.notSent);
    final other=await review(selected);expect(other.mayConfirm,isFalse);
    expect(await check(selected,r),TimetableCopyOutcome.observed);expect(posts,1);
  });
  test('wrong deterministic ID receipt cannot later become observed',()async{
    final selected=await select(),r=await review(selected);
    receiptOverride={'sourceTermId':firstTermId,'targetTermId':nextTermId,
      'recordedPeriods':[_period],'targetContainsOtherPeriods':false};
    expect(await confirm(selected,r),TimetableCopyOutcome.uncertain);expect(r.mayCheck,isFalse);
    final count=api.requests.length;
    expect(await check(selected,r),TimetableCopyOutcome.uncertain);
    expect(await confirm(selected,r),TimetableCopyOutcome.notSent);expect(api.requests.length,count);expect(posts,1);
  });
  test('malformed accepted receipt cannot later become observed',()async{
    final selected=await select(),r=await review(selected);receiptOverride={'unexpected':true};
    expect(await confirm(selected,r),TimetableCopyOutcome.uncertain);
    expect(r.mayCheck,isFalse);expect(await check(selected,r),TimetableCopyOutcome.uncertain);expect(posts,1);
  });
  test('unexpected HTTP202 status is not an exact native receipt and no observation clears it',()async{
    final selected=await select(),r=await review(selected);postStatus=202;
    expect(await confirm(selected,r),TimetableCopyOutcome.uncertain);
    expect(r.mayCheck,isFalse);expect(await check(selected,r),TimetableCopyOutcome.uncertain);expect(posts,1);
  });
  test('valid 200 other-target evidence cannot regress after readback outage',()async{
    final selected=await select(),r=await review(selected);postStatus=200;disableReadback=1;
    expect(await confirm(selected,r),TimetableCopyOutcome.uncertain);expect(r.mayCheck,isTrue);
    body={...basis(),'alreadyRecorded':true,'targetContainsOtherPeriods':false};
    expect(await check(selected,r),TimetableCopyOutcome.uncertain);expect(r.mayCheck,isFalse);
    expect(posts,1);
  });
  test('201 receipt with other target periods is contradictory',()async{
    final selected=await select(),r=await review(selected);
    receiptOverride={'sourceTermId':firstTermId,'targetTermId':nextTermId,
      'recordedPeriods':[{..._period,'id':goldenId}],'targetContainsOtherPeriods':true};
    expect(await confirm(selected,r),TimetableCopyOutcome.uncertain);
    expect(r.mayCheck,isFalse);expect(await check(selected,r),TimetableCopyOutcome.uncertain);expect(posts,1);
  });
  test('preflight changed fingerprint or late grant loss never sends',()async{
    final selected=await select(),r=await review(selected);
    body={...basis(),'fingerprint':'b'*64};
    expect(await confirm(selected,r),TimetableCopyOutcome.notSent);
    body=basis();grant=false;
    expect(await confirm(selected,r),TimetableCopyOutcome.notSent);expect(posts,0);
  });
  test('later changed source fingerprint cannot regress to old positive copy evidence',()async{
    final selected=await select(),r=await review(selected);alterAfterPost=true;
    expect(await confirm(selected,r),TimetableCopyOutcome.uncertain);
    expect(r.mayCheck,isFalse);
    body={...basis(),'alreadyRecorded':true};
    expect(await check(selected,r),TimetableCopyOutcome.uncertain);expect(posts,1);
  });
  test('late actor grant revoke suppresses accepted receipt and GET recovery',()async{
    final selected=await select(),r=await review(selected);loseAfterPost=true;
    expect(await confirm(selected,r),TimetableCopyOutcome.uncertain);
    expect(await check(selected,r),TimetableCopyOutcome.uncertain);expect(posts,1);
  });
  test('same-generation bearer refresh precludes confirmation and erases review',()async{
    final selected=await select(),r=await review(selected),lease=await session.access();
    expectedBearer='Bearer access-rotated';
    await session.access(rejected:lease);
    expect(r.fingerprint,isNull);expect(r.mayConfirm,isFalse);
    expect(await confirm(selected,r),TimetableCopyOutcome.notSent);expect(posts,0);
  });

  test('copy target discovery excludes source and requires current exact original source metadata',()async{
    final selected=await select();
    final choices=await directory.timetableCopyTargets(school,selected.first,cancel:CancelToken());
    expect(choices.map((term)=>term.label),['Target term']);
    expect(api.requests.where((r)=>r.path==_path),isEmpty);
    terms=[{..._source,'label':'Changed source'},_target];
    await expectLater(directory.timetableCopyTargets(school,selected.first,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.where((r)=>r.path==_path),isEmpty);
  });
  Future<void> expose(WidgetTester tester,Finder target,{double step=140})async{
    if(target.hitTestable().evaluate().isEmpty){
      if(target.evaluate().length==1){await tester.ensureVisible(target);await tester.pump();}
      else{await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first,maxScrolls:30);await tester.pump();}
    }
    expect(target.hitTestable(),findsOneWidget);
  }
  Future<void> tap(WidgetTester tester,String label,String expected,{double step=140})async{
    final target=find.text(label);
    await expose(tester,target,step:step);
    await tester.runAsync(()async{await tester.tap(target.hitTestable());});
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(find.text(expected).evaluate().isNotEmpty){break;}
    }
    expect(find.text(expected),findsOneWidget);
  }
  Future<void> openSource(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tap(tester,'Oak Grove','Read school timetable');
    await tap(tester,'Read school timetable','Choose timetable academic year');
    await tap(tester,'Choose timetable academic year','Year One');
    await tap(tester,'Year One','Grade One');
    await tap(tester,'Grade One','Source term');
    await tap(tester,'Source term','MATH1 · Mathematics');
    expect(api.requests.where((r)=>r.path==_path),isEmpty);
  }
  Future<void> selectTarget(WidgetTester tester)async{
    await openSource(tester);
    await tap(tester,'Review copy to another term','Load same-class target terms');
    expect(api.requests.where((r)=>r.path==_path),isEmpty);
    await tap(tester,'Load same-class target terms','Target term');
    expect(find.text('Source term'),findsNothing);
    await tap(tester,'Target term','Check exact source and target copy evidence');
    expect(api.requests.where((r)=>r.path==_path),isEmpty);
  }
  testWidgets('exact selected source and distinct target review is GET-only, recorded other periods not full schedule',(tester)async{
    body={...basis(),'alreadyRecorded':true,'targetContainsOtherPeriods':true};
    await selectTarget(tester);
    await tap(tester,'Check exact source and target copy evidence','Reviewed source periods: 1');
    expect(find.text('The exact reviewed copy is recorded; other target periods are also recorded. This is not a complete target timetable.'),findsOneWidget);
    expect(find.text('a'*64),findsNothing);
    expect(find.text('Request reviewed timetable copy'),findsNothing);
    expect(api.requests.where((r)=>r.path==_path),hasLength(1));
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
    await tap(tester,'Back to recorded timetable','Recorded weekly timetable',step:-140);
    expect(find.text('Reviewed source periods: 1'),findsNothing);
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);expect(tester.takeException(),isNull);
  });
  testWidgets('late dual grant loss suppresses native review without any copy request',(tester)async{
    await selectTarget(tester);lateLoss=true;
    await tap(tester,'Check exact source and target copy evidence','The exact selected terms, stored source periods, target evidence or current authority could not be verified. No copy request was sent.');
    expect(find.text('Reviewed source periods: 1'),findsNothing);
    expect(api.requests.where((r)=>r.path==_path),hasLength(1));
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);expect(tester.takeException(),isNull);
  });
  testWidgets('raw suspend/resume drops selected copy pane and returns fresh scoped catalogue',(tester)async{
    await selectTarget(tester);
    await tap(tester,'Check exact source and target copy evidence','Reviewed source periods: 1');
    final epoch=session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch,revalidate:false);
    for(var i=0;i<100&&find.text('Choose timetable year').evaluate().isEmpty;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
    }
    expect(find.text('Choose timetable year'),findsOneWidget);
    expect(find.text('Reviewed source periods: 1'),findsNothing);
    expect(find.text('Load same-class target terms'),findsNothing);
    expect(api.requests.where((r)=>r.path==_path),hasLength(1));
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);expect(tester.takeException(),isNull);
  });
  testWidgets('same-generation token refresh drops parent copy route and reopens fresh catalogue',(tester)async{
    await selectTarget(tester);
    await tap(tester,'Check exact source and target copy evidence','Reviewed source periods: 1');
    final lease=await session.access(),generation=session.generation;expectedBearer='Bearer access-rotated';
    final rotated=await session.access(rejected:lease);
    expect(rotated.token,'access-rotated');expect(session.generation,generation);
    for(var i=0;i<100&&find.text('Choose timetable year').evaluate().isEmpty;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
    }
    expect(find.text('Choose timetable year'),findsOneWidget);
    expect(find.text('Reviewed source periods: 1'),findsNothing);
    expect(api.requests.where((r)=>r.path==_path),hasLength(1));
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);expect(tester.takeException(),isNull);
  });

  Future<void> openApplyReview(WidgetTester tester)async{
    await selectTarget(tester);
    await tap(tester,'Check exact source and target copy evidence','Reviewed source periods: 1');
    final send=find.widgetWithText(FilledButton,'Request reviewed timetable copy');
    if(send.hitTestable().evaluate().isEmpty){
      if(send.evaluate().length==1){await tester.ensureVisible(send);await tester.pump();}
      else{await tester.scrollUntilVisible(send,140,scrollable:find.byType(Scrollable).first);await tester.pump();}
    }
    expect(send.hitTestable(),findsOneWidget);
    expect(tester.widget<FilledButton>(send).onPressed,isNull);
    expect(posts,0);
  }
  Future<void> checkBox(WidgetTester tester)async{
    const label='I confirm requesting one exact copy of all these reviewed source periods to the selected target term.';
    final before=api.requests.length;
    await tap(tester,label,'Request reviewed timetable copy',step:-140);
    final send=find.widgetWithText(FilledButton,'Request reviewed timetable copy');
    expect(tester.widget<FilledButton>(send).onPressed,isNotNull);
    expect(api.requests.length,before);
  }
  testWidgets('explicit checked copy UI sends one exact POST201 then fresh readback and no automatic second send',(tester)async{
    await openApplyReview(tester);
    await checkBox(tester);
    expect(posts,0);
    const saved='Exact timetable copy recorded and independently verified. This does not establish actual class delivery.';
    await tap(tester,'Request reviewed timetable copy',saved);
    expect(posts,1);expect(api.requests.where((r)=>r.path==_path&&r.method=='GET'),hasLength(3));
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),[_path]);
    expect(find.text('Request reviewed timetable copy'),findsNothing);
    await expose(tester,find.text('No other target periods were observed in this exact check.'));
    expect(find.text('No other target periods were observed in this exact check.').hitTestable(),findsOneWidget);
    await tap(tester,'Back to recorded timetable','Recorded weekly timetable',step:-140);
    expect(find.text(saved),findsNothing);expect(posts,1);expect(tester.takeException(),isNull);
  });
  testWidgets('valid 200 replay and fresh GET report noncausal matching exact copy with other target evidence',(tester)async{
    postStatus=200;await openApplyReview(tester);await checkBox(tester);
    const observed='Matching exact timetable copy observed in a read-only check. This does not establish which request recorded it or actual class delivery.';
    await tap(tester,'Request reviewed timetable copy',observed);
    await expose(tester,find.text('Other target periods are also recorded. This is not a complete target timetable.'));
    expect(find.text('Other target periods are also recorded. This is not a complete target timetable.').hitTestable(),findsOneWidget);
    expect(find.text('Exact timetable copy recorded and independently verified. This does not establish actual class delivery.'),findsNothing);
    expect(posts,1);expect(tester.takeException(),isNull);
  });
  testWidgets('lost response exposes GET-only check and unresolved target fence survives switch and reopen',(tester)async{
    postStatus=503;postDidNotCommit=true;disableReadback=1;
    await openApplyReview(tester);await checkBox(tester);
    const uncertain='The exact timetable copy outcome could not be verified. Do not submit again.';
    await tap(tester,'Request reviewed timetable copy',uncertain);
    expect(posts,1);expect(find.text('Request reviewed timetable copy'),findsNothing);
    final before=api.requests.where((r)=>r.path==_path&&r.method=='GET').length;
    await tap(tester,'Check exact recorded timetable copy only',uncertain);
    expect(api.requests.where((r)=>r.path==_path&&r.method=='GET').length,before+1);
    expect(posts,1);
    await tap(tester,'Choose different target term','Target term');
    await tap(tester,'Target term','Check exact source and target copy evidence');
    const unavailable='A new copy request is not available for this reviewed target. No request will be sent from this review.';
    final afterSwitch=api.requests.where((r)=>r.path==_path&&r.method=='GET').length;
    await tap(tester,'Check exact source and target copy evidence','Reviewed source periods: 1');
    expect(api.requests.where((r)=>r.path==_path&&r.method=='GET').length,afterSwitch+1);
    expect(posts,1);
    await expose(tester,find.text(unavailable));
    expect(find.text(unavailable).hitTestable(),findsOneWidget);
    expect(find.text('Request reviewed timetable copy'),findsNothing);
    await tap(tester,'Back to recorded timetable','Recorded weekly timetable',step:-140);
    await tap(tester,'Review copy to another term','Load same-class target terms');
    await tap(tester,'Load same-class target terms','Target term');
    await tap(tester,'Target term','Check exact source and target copy evidence');
    final afterReopen=api.requests.where((r)=>r.path==_path&&r.method=='GET').length;
    await tap(tester,'Check exact source and target copy evidence','Reviewed source periods: 1');
    expect(api.requests.where((r)=>r.path==_path&&r.method=='GET').length,afterReopen+1);
    expect(posts,1);
    await expose(tester,find.text(unavailable));
    expect(find.text(unavailable).hitTestable(),findsOneWidget);
    expect(find.text('Request reviewed timetable copy'),findsNothing);
    expect(posts,1);expect(tester.takeException(),isNull);
  });
  testWidgets('late dual grant loss after deliberate confirmation sends no copy request',(tester)async{
    await openApplyReview(tester);await checkBox(tester);grant=false;
    await tap(tester,'Request reviewed timetable copy','No copy request was sent by this confirmation. Return for a fresh review.');
    expect(posts,0);expect(tester.takeException(),isNull);
  });
  testWidgets('raw lease invalidation after checked confirmation erases send control and leaves zero POST',(tester)async{
    await openApplyReview(tester);await checkBox(tester);
    final epoch=session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch,revalidate:false);
    for(var i=0;i<100&&find.text('Choose timetable year').evaluate().isEmpty;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
    }
    expect(find.text('Choose timetable year'),findsOneWidget);
    expect(find.text('Request reviewed timetable copy'),findsNothing);
    expect(find.text('Reviewed source periods: 1'),findsNothing);
    expect(posts,0);expect(tester.takeException(),isNull);
  });
}
