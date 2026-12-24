import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState,Scrollable;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _grants=['academics.read','academics.manage','students.read'];
final _member={...allowedSchool,'permissions':_grants};
final _school=SchoolMembership.fromJson(_member);
const _student='b1790000-8f27-4018-8000-000000000001',_year='b1790000-8f27-4018-8000-000000000002';
const _class='b1790000-8f27-4018-8000-000000000003',_alternate='b1790000-8f27-4018-8000-000000000004';
const _students='/api/v1/schools/$schoolId/students',_identity='$_students/$_student';
const _history='$_identity/placements';
const _years='/api/v1/schools/$schoolId/academic-years',_classes='$_years/$_year/classes';
const _base='$_years/$_year/students/$_student/placement',_review='$_base/review',_observation='$_base/recorded-observation';
const _learner={'id':_student,'studentNumber':'SYN-ONE','displayName':'Synthetic learner'};
const _yearRow={'id':_year,'label':'Synthetic year','startsOn':'2032-01-01','endsOn':'2032-12-31'};
const _classRow={'id':_class,'yearId':_year,'label':'Synthetic class','section':'A'};
const _altRow={'id':_alternate,'yearId':_year,'label':'Synthetic class','section':'B'};
const _record={'studentId':_student,'yearId':_year,'classId':_class};

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter api;
  late DateTime clock;
  late List<String> grants;
  late bool duplicate,rotate,lost,noCommit,lateLoss,wrongReceipt;
  late int reviewStatus,identityRevision,observationStatus;
  late String name;
  late Object yearsWire,classesWire;
  String? recorded,fault;
  Map<String,Object>? reviewOverride,observationOverride;
  setUp(()async{
    clock=now;grants=_grants;duplicate=false;rotate=false;lost=false;noCommit=false;lateLoss=false;wrongReceipt=false;
    reviewStatus=200;identityRevision=0;observationStatus=200;name='Synthetic learner';
    yearsWire=[_yearRow];classesWire=[_classRow,_altRow];recorded=null;fault=null;reviewOverride=null;observationOverride=null;
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));directory=SchoolDirectory(dio,session);
    api=DirectoryAdapter((r){
      if(r.path=='/api/v1/me/schools'){
        return (200,[{..._member,'permissions':grants},if(duplicate){...allowedSchool,'id':'b1790000-8f27-4018-8000-000000000010'},
          if(duplicate){...allowedSchool,'id':'b1790000-8f27-4018-8000-000000000010'}]);
      }
      if(r.path==_students&&r.method=='GET')return (200,[_learner]);
      expect(r.queryParameters,isEmpty);expect(r.followRedirects,isFalse);
      if(r.path==_identity&&r.method=='GET')return (200,{..._learner,'displayName':name,'revision':identityRevision});
      if(r.path==_history&&r.method=='GET'){
        return (200,[if(recorded!=null){
          'yearId':_year,'yearLabel':'Synthetic year','startsOn':'2032-01-01','endsOn':'2032-12-31',
          'classId':recorded,'classLabel':'Synthetic class','section':recorded==_class?'A':'B',
        }]);
      }
      if(r.path==_years&&r.method=='GET')return (200,yearsWire);
      if(r.path==_classes&&r.method=='GET')return (200,classesWire);
      expect(r.headers['Authorization'],'Bearer access-initial');
      final target=(r.data as Map<String,Object?>)['classId'];
      expect(target,anyOf(_class,_alternate));expect(r.data,{'classId':target});
      if(r.path==_review&&r.method=='POST'){
        if(rotate)clock=now.add(const Duration(seconds:280));
        if(reviewStatus!=200)return (reviewStatus,null);
        if(recorded!=null&&recorded!=target)return (409,null);
        return (200,reviewOverride??{
          'schoolId':schoolId,'studentId':_student,'yearId':_year,'yearLabel':'Synthetic year',
          'startsOn':'2032-01-01','endsOn':'2032-12-31','classId':target!,
          'classLabel':'Synthetic class','section':target==_class?'A':'B',
          'observation':recorded==null?'ABSENT_AT_REVIEW':'SAME_CLASS_RECORDED',
        });
      }
      if(r.path==_base&&r.method=='PUT'){
        if(!noCommit)recorded=target as String;
        if(lateLoss)grants=['academics.manage','students.read'];
        return lost?(503,null):(200,{..._record,'classId':wrongReceipt?_alternate:target});
      }
      if(r.path==_observation&&r.method=='POST'){
        if(recorded==null||observationStatus!=200)return (404,null);
        if(recorded!=target)return (409,null);
        return (200,observationOverride??{..._record,'classId':target as String});
      }
      throw StateError('Unexpected discovery or mutation');
    });
    dio.httpClientAdapter=api;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control',response.requestOptions.path==_base?
        'no-cache, no-store, max-age=0, must-revalidate':'no-store');
      if(response.requestOptions.path==_review||response.requestOptions.path==_base||response.requestOptions.path==_observation){
        if(fault=='age')response.headers.set('Age','2');
        if(fault=='coding')response.headers.set('Content-Encoding','br');
        if(fault=='length')response.headers.set('Content-Length','1');
        if(fault=='duplicate')response.headers.set('Cache-Control',['no-store','no-store']);
        if(fault=='unsafe-put'&&response.requestOptions.path==_base)response.headers.set('Cache-Control','public');
      }
      handler.next(response);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){dio.close(force:true);session.dispose();});
  Future<StudentPlacementLink> learner()async=>(await directory.students(_school)).students.single.placement!;
  Future<ManualPlacementYears> years(StudentPlacementLink s)=>directory.manualPlacementYears(_school,s,cancel:CancelToken());
  Future<ManualPlacementClasses> classes(StudentPlacementLink s,ManualPlacementYears y)=>directory.manualPlacementClasses(
    _school,s,y,y.years.single,cancel:CancelToken());
  Future<ReviewedManualPlacement> review(StudentPlacementLink s,ManualPlacementClasses c,{bool alternative=false})=>
    directory.reviewManualPlacement(_school,s,c,alternative?c.classes.last:c.classes.first,cancel:CancelToken());
  Future<ManualPlacementOutcome> confirm(StudentPlacementLink s,ReviewedManualPlacement r)=>
    directory.confirmManualPlacement(_school,s,r,cancel:CancelToken());
  Future<ManualPlacementOutcome> check(StudentPlacementLink s,ReviewedManualPlacement r)=>
    directory.checkManualPlacement(_school,s,r,cancel:CancelToken());
  int calls(String path)=>api.requests.where((r)=>r.path==path).length;
  int writes()=>api.requests.where((r)=>r.method=='PUT').length;

  test('known learner exact identity, explicit years and classes, one original PUT200 plus recorded observation',()async{
    final s=await learner();expect(calls(_years),0);expect(calls(_classes),0);
    final y=await years(s);expect(y.years.single.label,'Synthetic year');expect(calls(_classes),0);
    final c=await classes(s,y);expect(c.classes.length,2);expect(calls(_review),0);expect(writes(),0);
    final a=await review(s,c),b=await review(s,c);
    expect(a.yearLabel,'Synthetic year');expect(a.section,'A');expect(a.alreadyRecorded,isFalse);
    expect(writes(),0);expect(calls(_observation),0);
    expect(await confirm(s,a),ManualPlacementOutcome.recorded);
    expect(writes(),1);expect(calls(_observation),1);expect(calls(_review),4);
    expect(await confirm(s,b),ManualPlacementOutcome.notSent);
    expect(await confirm(s,a),ManualPlacementOutcome.notSent);
    expect(writes(),1);
    expect(api.requests.where((r)=>r.path.contains('/promotion')||r.path.endsWith('/placements')),isEmpty);
  });
  test('matching same-class record is read-only even with no prior local operation',()async{
    final s=await learner(),c=await classes(s,await years(s));
    recorded=_class;
    final r=await review(s,c);expect(r.alreadyRecorded,isTrue);
    expect(await confirm(s,r),ManualPlacementOutcome.notSent);
    await expectLater(review(s,c,alternative:true),throwsA(isA<DirectoryFailure>()));
    expect(writes(),0);
  });
  test('generic unavailable or conflicting review and exact identity drift never authorize mutation',()async{
    final s=await learner(),c=await classes(s,await years(s));
    for(final status in [403,404,409]){
      reviewStatus=status;await expectLater(review(s,c),throwsA(isA<DirectoryFailure>()));
    }
    reviewStatus=200;
    for(final bad in ['age','coding','length','duplicate']){
      fault=bad;await expectLater(review(s,c),throwsA(isA<DirectoryFailure>()));
    }
    fault=null;
    reviewOverride={
      'schoolId':schoolId,'studentId':_student,'yearId':_year,'yearLabel':'Synthetic year',
      'startsOn':'2032-01-01','endsOn':'2032-12-31','classId':_alternate,
      'classLabel':'Synthetic class','section':'A','observation':'ABSENT_AT_REVIEW',
    };
    await expectLater(review(s,c),throwsA(isA<DirectoryFailure>()));
    reviewOverride=null;
    final r=await review(s,c);name='Synthetic renamed learner';
    expect(await confirm(s,r),ManualPlacementOutcome.notSent);expect(writes(),0);
    name='Synthetic learner';identityRevision++;
    await expectLater(review(s,c),throwsA(isA<DirectoryFailure>()));
  });
  test('complete unique membership and all three grants, known catalogues do not switch school or selected year',()async{
    final s=await learner();
    for(final grant in _grants){
      grants=_grants.where((g)=>g!=grant).toList();
      await expectLater(years(s),throwsA(isA<DirectoryFailure>()));
    }
    grants=_grants;duplicate=true;await expectLater(years(s),throwsA(isA<DirectoryFailure>()));
    duplicate=false;expect(calls(_years),0);
    yearsWire=[_yearRow,_yearRow];await expectLater(years(s),throwsA(isA<DirectoryFailure>()));
    yearsWire=[_yearRow];final y=await years(s);
    classesWire=[{..._classRow,'yearId':_alternate}];
    await expectLater(classes(s,y),throwsA(isA<DirectoryFailure>()));
    classesWire=[_classRow,_classRow];await expectLater(classes(s,y),throwsA(isA<DirectoryFailure>()));
    expect(writes(),0);
  });
  test('ambiguous no-commit write fences every class in exact year and only read-only observation can recover',()async{
    final s=await learner(),c=await classes(s,await years(s));
    final a=await review(s,c),b=await review(s,c,alternative:true);
    lost=true;noCommit=true;
    expect(await confirm(s,a),ManualPlacementOutcome.uncertain);expect(writes(),1);
    expect(await check(s,a),ManualPlacementOutcome.uncertain);
    expect(await confirm(s,b),ManualPlacementOutcome.notSent);
    await expectLater(review(s,c,alternative:true),throwsA(isA<DirectoryFailure>()));
    recorded=_class;
    observationOverride={..._record,'classId':_alternate};
    expect(await check(s,a),ManualPlacementOutcome.uncertain);
    observationOverride=null;
    expect(await check(s,a),ManualPlacementOutcome.observed);
    expect(await confirm(s,a),ManualPlacementOutcome.notSent);expect(writes(),1);
  });
  for(final wrongPrivateTuple in [true,false]){
    test(wrongPrivateTuple
        ?'wrong tuple with valid private PUT envelope never confirms'
        :'matching tuple with unprivate PUT envelope never confirms',()async{
      final s=await learner(),c=await classes(s,await years(s));
      final r=await review(s,c);
      wrongReceipt=wrongPrivateTuple;
      fault=wrongPrivateTuple?null:'unsafe-put';
      expect(await confirm(s,r),ManualPlacementOutcome.uncertain);
      expect(recorded,_class);expect(calls(_observation),0);expect(writes(),1);
      fault=null;
      expect(await check(s,r),ManualPlacementOutcome.observed);
      expect(recorded,_class);expect(calls(_observation),1);expect(writes(),1);
      expect(await confirm(s,r),ManualPlacementOutcome.notSent);
      expect(recorded,_class);expect(writes(),1);
    });
  }
  test('native two write grants might remain after read loss; withhold any receipt or recovery and block resend',()async{
    final s=await learner(),c=await classes(s,await years(s));final r=await review(s,c);
    lateLoss=true;expect(await confirm(s,r),ManualPlacementOutcome.uncertain);
    expect(recorded,_class);expect(writes(),1);expect(calls(_observation),0);
    expect(await check(s,r),ManualPlacementOutcome.uncertain);
    final epoch=session.suspendProtectedReads();await session.resumeProtectedReads(epoch,revalidate:false);
    expect(await confirm(s,r),ManualPlacementOutcome.notSent);expect(writes(),1);
  });
  test('same-generation bearer rotation while refreshing exact review blocks send',()async{
    final s=await learner(),c=await classes(s,await years(s));final r=await review(s,c);
    rotate=true;expect(await confirm(s,r),ManualPlacementOutcome.notSent);expect(writes(),0);
  });

  testWidgets('known learner history opens explicit year and class choices, one verified manual placement then fresh history',(tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    Future<void> expose(Finder raw,{double step=140})async{
      if(raw.hitTestable().evaluate().isEmpty){
        if(raw.evaluate().length==1){
          await tester.ensureVisible(raw);await tester.pump();
        }else{
          await tester.scrollUntilVisible(raw.hitTestable(),step,scrollable:find.byType(Scrollable).first,maxScrolls:25);
          await tester.pump();
        }
      }
      expect(raw.hitTestable(),findsOneWidget);
    }
    Future<void> tap(String label,String expected,{double step=140,bool scrollExpected=false})async{
      final target=find.text(label);await expose(target,step:step);
      await tester.runAsync(()async{await tester.tap(target.hitTestable());});
      for(var i=0;i<100;i++){
        await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
        await tester.pump(const Duration(milliseconds:10));
        if(find.text(expected).evaluate().isNotEmpty){break;}
      }
      if(scrollExpected){await expose(find.text(expected));}
      expect(scrollExpected?find.text(expected).hitTestable():find.text(expected),findsOneWidget);
    }

    const entry='Review one manual placement';
    await tap('Oak Grove','School tools · Read only');
    await tap('Student directory','Student directory · Read only');
    await tap('Synthetic learner','Placement history');
    expect(calls(_history),1);expect(calls(_years),0);expect(writes(),0);
    await tap(entry,'Load configured academic years',scrollExpected:true);
    expect(calls(_years),0);expect(calls(_classes),0);expect(calls(_review),0);
    await tap('Load configured academic years','Synthetic year',scrollExpected:true);
    expect(calls(_years),1);expect(calls(_classes),0);expect(writes(),0);
    await tap('Synthetic year','Load configured classes for this year',scrollExpected:true);
    expect(calls(_classes),0);expect(calls(_review),0);expect(writes(),0);
    await tap('Load configured classes for this year','Synthetic class · Section A',scrollExpected:true);
    expect(calls(_classes),1);expect(calls(_review),0);
    await tap('Synthetic class · Section A','Check exact selected placement',scrollExpected:true);
    expect(calls(_review),0);expect(writes(),0);
    await tap('Check exact selected placement','I confirm recording this exact selected placement once.',scrollExpected:true);
    expect(calls(_review),1);expect(writes(),0);expect(calls(_observation),0);
    await tap('I confirm recording this exact selected placement once.','Confirm exact manual placement',scrollExpected:true);
    await tap('Confirm exact manual placement','The exact placement is recorded and verified. This does not establish which operation created it or current enrollment.');
    expect(writes(),1);expect(calls(_observation),1);expect(calls(_review),3);
    expect(api.requests.where((r)=>r.method=='PUT').single.path,_base);
    expect(find.text(_student),findsNothing);expect(find.text(_class),findsNothing);
    await tap('Return to placement history','Placement history',step:-140);
    await expose(find.text('Synthetic class · Section A'));
    expect(calls(_history),2);expect(calls(_years),1);expect(calls(_classes),1);expect(writes(),1);
    await tap(entry,'Load configured academic years',step:-140,scrollExpected:true);
    expect(calls(_years),1);expect(find.text('Selected academic year: Synthetic year'),findsNothing);
    expect(api.requests.where((r)=>r.path.contains('/promotion')||r.path.contains('/withdrawal')||r.path.contains('/fee-invoices')),isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);expect(find.text('Synthetic learner'),findsNothing);
    expect(writes(),1);
  });
}

