import 'dart:async';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show FilledButton,Scrollable,TextField,SizedBox;
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const root='/api/v1/schools/$schoolId/canteen',membership='/api/v1/me/schools';
const categoryId='745ca638-bdb3-4b7a-ba86-000000000001',menuId='745ca638-bdb3-4b7a-ba86-000000000021';
const categories='$root/categories',base='$categories/$categoryId',menuPath='$base/menus/$menuId';
const day='2027-11-08',today='2027-11-07',zone='Asia/Kolkata';
const foods=['Toast','Rice'];
void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter adapter;
  late SchoolMembership school;
  late DateTime clock;
  late bool readGrant,draftGrant,enabled,categoryEnabled,dropReceipt,pointUnavailable,wrongPoint,lateLoss;
  String? pointMetadataMismatch;
  late String currentZone,currentToday,currentLabel;
  Completer<(int,Object?)>? held;
  var writes=0;
  setUp(()async{
    clock=now;readGrant=true;draftGrant=true;enabled=true;categoryEnabled=true;
    currentZone=zone;currentToday=today;currentLabel='Meal category';
    dropReceipt=false;pointUnavailable=false;wrongPoint=false;lateLoss=false;pointMetadataMismatch=null;held=null;writes=0;
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('rotated'),MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    adapter=DirectoryAdapter((r)async{
      if(r.path==membership)return (200,[{...allowedSchool,'permissions':[if(readGrant)'canteen.read',if(draftGrant)'canteen.menus.manage']}]);
      if(r.path=='/api/v1/schools/$schoolId/my-canteen/capabilities')return (200,{'enabled':true,'schoolToday':today,'disclaimer':'Planned foods only.'});
      if(r.path=='$root/capabilities'){
        return enabled?(200,{'canRead':readGrant,'canConfigureCategories':false,'canDraft':draftGrant,
        'canPublish':false,'schoolToday':currentToday,'timezone':currentZone,'guidance':'Enter food names only.'}):(403,null);
      }
      if(r.path==categories)return (200,[{'id':categoryId,'code':'LUNCH','label':'Meal category','enabled':true,'revision':0}]);
      if(r.path=='$base/context')return (200,{'id':categoryId,'label':currentLabel,'enabled':categoryEnabled});
      if(r.path=='$base/menus'&&r.method=='GET')return (200,[]);
      if(r.path=='$base/menus'&&r.method=='POST'){
        expect(r.queryParameters,isEmpty);
        expect(r.data,{'servingOn':day,'startsAt':'12:15','endsAt':'13:00','foods':foods});
        writes++;
        if(held!=null)return held!.future;
        if(lateLoss)draftGrant=false;
        return dropReceipt?(503,null):(201,{'id':menuId,'state':'DRAFT','revision':0});
      }
      if(r.path==menuPath){
        return pointUnavailable?(503,null):(200,{
        'id':menuId,'categoryLabel':pointMetadataMismatch=='category'?'Changed category':'Meal category','servingOn':day,'startsAt':'12:15','endsAt':'13:00',
        'timezone':pointMetadataMismatch=='zone'?'UTC':zone,'foods':wrongPoint?['Rice','Toast']:foods,'state':'DRAFT','revision':0,
      });
      }
      throw StateError('Unexpected canteen draft route ${r.path}');
    });
    dio.httpClientAdapter=adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){r.headers.set('Cache-Control','no-store');h.next(r);}));
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
    school=(await directory.memberships()).single;
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<ReviewedCanteenDraftCreation> open()async{
    final category=(await directory.staffCanteenCategories(school,cancel:CancelToken())).rows.single;
    return directory.openCanteenDraftCreation(school,category,await session.access(),cancel:CancelToken());
  }
  Future<void> review(ReviewedCanteenDraftCreation value)=>directory.reviewCanteenDraftCreation(school,value,day,'12:15','13:00',foods,cancel:CancelToken());
  Future<CanteenDraftCreationOutcome> confirm(ReviewedCanteenDraftCreation value,{bool confirmed=true})=>
    directory.confirmCanteenDraftCreation(school,value,confirmed:confirmed,cancel:CancelToken());
  Future<CanteenDraftCreationOutcome> check(ReviewedCanteenDraftCreation value)=>
    directory.checkCanteenDraftCreation(school,value,cancel:CancelToken());

  test('exact enabled category current dual grants, school-local draft and ordered known point',()async{
    final value=await open();expect(value.schoolToday,today);expect(value.timezone,zone);
    await review(value);expect(value.proposal?.foods,foods);
    expect(await confirm(value,confirmed:false),CanteenDraftCreationOutcome.notSent);
    expect(await confirm(value),CanteenDraftCreationOutcome.recorded);
    expect(await confirm(value),CanteenDraftCreationOutcome.notSent);
    expect(writes,1);expect(adapter.requests.where((r)=>r.path==menuPath),hasLength(1));
    expect(adapter.requests.where((r)=>r.method=='PUT'),isEmpty);
  });
  test('grammar rejects reversed wall time, duplicate food and non-menu claims',(){
    expect(reviewCanteenDraftProposal(day,'13:00','12:00',foods),isNull);
    expect(reviewCanteenDraftProposal(day,'12:00','13:00',['Toast','toast']),isNull);
    expect(reviewCanteenDraftProposal(day,'12:00','13:00',['Allergy safe for children']),isNull);
    expect(reviewCanteenDraftProposal(day,'12:00','13:00',[' Toast '])?.foods,['Toast']);
    expect(canteenDraftDateInWindow('2028-02-05',today),isTrue);
    expect(canteenDraftDateInWindow('2028-02-06',today),isFalse);
    expect(canteenDraftDateInWindow('2027-11-06',today),isFalse);
  });
  for(final loss in ['read','draft','module','disabled category','label','timezone','school date']){
    test('fresh exact category capability and date snapshot reject $loss before dispatch',()async{
      final value=await open();await review(value);
      switch(loss){
        case 'read':readGrant=false;break;
        case 'draft':draftGrant=false;break;
        case 'module':enabled=false;break;
        case 'disabled category':categoryEnabled=false;break;
        case 'label':currentLabel='Changed category';break;
        case 'timezone':currentZone='UTC';break;
        default:currentToday=day;break;
      }
      expect(await confirm(value),CanteenDraftCreationOutcome.notSent);expect(writes,0);
    });
  }
  test('lost receipt locks same category/date against another proposal and never scans',()async{
    final value=await open();await review(value);dropReceipt=true;
    expect(await confirm(value),CanteenDraftCreationOutcome.uncertain);
    final before=adapter.requests.length;
    expect(await check(value),CanteenDraftCreationOutcome.uncertain);
    expect(await confirm(value),CanteenDraftCreationOutcome.notSent);
    expect(adapter.requests.length,before);
    final fresh=await open();
    await expectLater(review(fresh),throwsA(isA<DirectoryFailure>()));
    expect(writes,1);expect(adapter.requests.where((r)=>r.path==menuPath),isEmpty);
  });
  test('known receipt only exact scoped GET recovery; changed ordered food list latches',()async{
    final value=await open();await review(value);pointUnavailable=true;
    expect(await confirm(value),CanteenDraftCreationOutcome.uncertain);expect(value.mayCheck,isTrue);
    pointUnavailable=false;wrongPoint=true;
    expect(await check(value),CanteenDraftCreationOutcome.uncertain);
    wrongPoint=false;final before=adapter.requests.length;
    expect(await check(value),CanteenDraftCreationOutcome.uncertain);
    expect(adapter.requests.length,before);expect(writes,1);
  });
  for(final changed in ['category','zone']){
    test('native may commit with changed $changed metadata but mismatch remains uncertain and never resends',()async{
      final value=await open();await review(value);
      // A metadata change between preflight and native POST can commit
      // under the existing contract; only the exact known readback decides.
      pointMetadataMismatch=changed;
      expect(await confirm(value),CanteenDraftCreationOutcome.uncertain);
      expect(writes,1);
      pointMetadataMismatch=null;
      final before=adapter.requests.length;
      expect(await check(value),CanteenDraftCreationOutcome.uncertain);
      expect(await confirm(value),CanteenDraftCreationOutcome.notSent);
      expect(adapter.requests.length,before);expect(writes,1);
    });
  }
  test('known receipt after transient point failure can observe without another write',()async{
    final value=await open();await review(value);pointUnavailable=true;
    expect(await confirm(value),CanteenDraftCreationOutcome.uncertain);pointUnavailable=false;
    expect(await check(value),CanteenDraftCreationOutcome.observed);
    expect(writes,1);
  });
  test('late draft grant loss after POST cannot show exact saved outcome',()async{
    final value=await open();await review(value);lateLoss=true;
    expect(await confirm(value),CanteenDraftCreationOutcome.uncertain);
    expect(await check(value),CanteenDraftCreationOutcome.uncertain);
    expect(adapter.requests.where((r)=>r.path==menuPath),isEmpty);expect(writes,1);
  });
  for(final rotate in [true,false]){
    test('held POST scope loss clears proposal and receipt locator $rotate',()async{
      final value=await open();await review(value);held=Completer<(int,Object?)>();
      final result=confirm(value);
      for(var i=0;i<100&&writes==0;i++){await Future<void>.delayed(const Duration(milliseconds:10));}
      expect(writes,1);
      if(rotate){await session.access(rejected:await session.access());}else{session.suspendProtectedReads();}
      expect(await result.timeout(const Duration(seconds:2)),CanteenDraftCreationOutcome.uncertain);
      expect(value.proposal,isNull);expect(value.categoryLabel,isNull);
      held!.complete((201,{'id':menuId,'state':'DRAFT','revision':0}));
      expect(await confirm(value),CanteenDraftCreationOutcome.notSent);
      expect(await check(value),CanteenDraftCreationOutcome.uncertain);expect(writes,1);
    });
  }

  Future<void> tap(WidgetTester tester,String label)async{
    final target=find.text(label).hitTestable();
    await tester.scrollUntilVisible(target,130,maxScrolls:100,scrollable:find.byType(Scrollable).first);
    await tester.tap(target);await tester.pumpAndSettle();
  }
  Future<void> openCategory(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
      child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tap(tester,'Oak Grove');await tap(tester,'Canteen menus');await tap(tester,'Review staff meal schedules');
    await tap(tester,'Meal category');
  }
  Future<void> prepare(WidgetTester tester)async{
    await openCategory(tester);await tap(tester,'Create private meal draft');
    Future<void> enter(String label,String text)async{
      final target=find.widgetWithText(TextField,label).hitTestable();
      await tester.scrollUntilVisible(target,130,maxScrolls:100,scrollable:find.byType(Scrollable).first);
      await tester.enterText(target,text);await tester.pumpAndSettle();
    }
    await enter('Draft serving date (YYYY-MM-DD)',day);await enter('Draft starts (HH:mm)','12:15');
    await enter('Draft ends (HH:mm)','13:00');await enter('Food name 1','Toast');
    await tap(tester,'Add food name');await enter('Food name 2','Rice');await tap(tester,'Review exact meal draft');
  }
  testWidgets('selected canteen category explicit exact draft review and confirmation only',(tester)async{
    await prepare(tester);
    expect(find.text('Reviewed date: $day · 12:15–13:00 · $zone'),findsOneWidget);
    expect(find.text('Toast'),findsOneWidget);expect(find.text('Rice'),findsOneWidget);
    expect(writes,0);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Save private meal draft once')).onPressed,isNull);
    await tap(tester,'Confirm this exact private meal draft once');await tap(tester,'Save private meal draft once');
    expect(find.textContaining('Nothing was published'),findsOneWidget);expect(writes,1);
    expect(adapter.requests.where((r)=>r.method=='PUT'),isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('category becomes disabled before precheck, no form',(tester)async{
    await openCategory(tester);categoryEnabled=false;await tap(tester,'Create private meal draft');
    expect(find.textContaining('No draft is offered'),findsOneWidget);
    expect(find.widgetWithText(TextField,'Draft serving date (YYYY-MM-DD)'),findsNothing);expect(writes,0);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('unknown meal creation has no resend, no scan or check without receipt',(tester)async{
    await prepare(tester);dropReceipt=true;
    await tap(tester,'Confirm this exact private meal draft once');await tap(tester,'Save private meal draft once');
    expect(find.textContaining('Do not resend or scan'),findsOneWidget);
    expect(find.text('Save private meal draft once'),findsNothing);
    expect(find.text('Check exact meal draft without saving'),findsNothing);expect(writes,1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for(final loss in ['raw','rotation','expiry','return']){
    testWidgets('meal draft review ownership retires on $loss',(tester)async{
      await prepare(tester);
      if(loss=='raw'){session.suspendProtectedReads();}
      else if(loss=='rotation'){await session.access(rejected:await session.access());}
      else if(loss=='expiry'){clock=now.add(const Duration(days:1));await tester.pump(const Duration(milliseconds:300));}
      else{await tap(tester,'Return to saved menus');}
      await tester.pumpAndSettle();
      expect(find.text('Reviewed date: $day · 12:15–13:00 · $zone'),findsNothing);
      expect(find.text('Save private meal draft once'),findsNothing);expect(writes,0);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
