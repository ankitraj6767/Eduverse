import 'dart:async';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,TextField,SizedBox;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const root='/api/v1/schools/$schoolId/canteen', membership='/api/v1/me/schools';
const cid='745ca638-bdb3-4b7a-ba86-000000000001', mid='745ca638-bdb3-4b7a-ba86-000000000021';
const categories='$root/categories', base='$categories/$cid', path='$base/menus/$mid';
const day='2027-11-08',today='2027-11-07',zone='Asia/Kolkata';
void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter adapter;
  late SchoolMembership school;
  late bool grant,allowed,action,pointDown,drop,wrong,edited;
  late int revision,writes;
  late String currentZone;
  Completer<(int,Object?)>? held;
  setUp(()async{
    grant=true;allowed=true;action=true;pointDown=false;drop=false;wrong=false;edited=false;
    revision=0;writes=0;currentZone=zone;held=null;
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('rotated'),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    Map<String,Object?> point()=>{'id':mid,'categoryLabel':'Meal category','servingOn':day,
      'startsAt':edited?'12:15':'12:00','endsAt':'13:00','timezone':zone,
      'foods':edited?['Toast','Rice']:['Bread'],'state':'DRAFT','revision':revision};
    adapter=DirectoryAdapter((r)async{
      if(r.path==membership)return (200,[{...allowedSchool,'permissions':['canteen.read',if(grant)'canteen.menus.manage']}]);
      if(r.path=='/api/v1/schools/$schoolId/my-canteen/capabilities')return (200,{'enabled':true,'schoolToday':today,'disclaimer':'Planned foods only.'});
      if(r.path=='$root/capabilities'){
        return allowed?(200,{'canRead':true,'canConfigureCategories':false,
          'canDraft':grant,'canPublish':false,'schoolToday':today,'timezone':currentZone,'guidance':'Enter food names only.'}):(403,null);
      }
      if(r.path==categories)return (200,[{'id':cid,'code':'LUNCH','label':'Meal category','enabled':true,'revision':0}]);
      if(r.path=='$base/context')return (200,{'id':cid,'label':'Meal category','enabled':true});
      if(r.path=='$base/menus')return (200,[point()]);
      if(r.path=='$path/actions')return (200,{'canEdit':action,'canPublish':false,'canAbandon':true,'canWithdraw':false});
      if(r.path==path&&r.method=='GET')return pointDown&&edited?(503,null):(200,point());
      if(r.path==path&&r.method=='PUT'){
        expect(r.data,{'startsAt':'12:15','endsAt':'13:00','foods':['Toast','Rice'],'expectedRevision':0});
        expect(r.queryParameters,isEmpty);
        writes++;edited=true;revision++;
        if(held!=null){return held!.future;}
        return drop?(503,null):(200,{'id':mid,'state':'DRAFT','revision':wrong?99:revision});
      }
      throw StateError('Unexpected route ${r.path}');
    });
    dio.httpClientAdapter=adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){r.headers.set('Cache-Control','no-store');h.next(r);}));
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
    school=(await directory.memberships()).single;
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<ReviewedCanteenDraftEdit> open()async{
    final category=(await directory.staffCanteenCategories(school,cancel:CancelToken())).rows.single;
    final menu=(await directory.staffCanteenMenus(school,category,cancel:CancelToken())).rows.single;
    return directory.openCanteenDraftEdit(school,category,menu,await session.access(),cancel:CancelToken());
  }
  Future<void> review(ReviewedCanteenDraftEdit owner)=>directory.reviewCanteenDraftEdit(
    school,owner,'12:15','13:00',['Toast','Rice'],cancel:CancelToken());
  Future<CanteenDraftCreationOutcome> confirm(ReviewedCanteenDraftEdit owner,{bool yes=true})=>
    directory.confirmCanteenDraftEdit(school,owner,confirmed:yes,cancel:CancelToken());
  Future<CanteenDraftCreationOutcome> check(ReviewedCanteenDraftEdit owner)=>
    directory.checkCanteenDraftEdit(school,owner,cancel:CancelToken());
  test('review exact existing draft and confirm one revision-bound edit then readback',()async{
    final owner=await open();expect(owner.originalFoods,['Bread']);await review(owner);
    expect(owner.proposal?.foods,['Toast','Rice']);
    expect(await confirm(owner,yes:false),CanteenDraftCreationOutcome.notSent);
    expect(writes,0);expect(await confirm(owner),CanteenDraftCreationOutcome.recorded);
    expect(await confirm(owner),CanteenDraftCreationOutcome.notSent);expect(writes,1);
  });
  test('no-op and invalid names are not offered',()async{
    final owner=await open();
    for(final proposal in [['12:00','Bread'],['12:15','Allergy safe for children']]){
      await expectLater(directory.reviewCanteenDraftEdit(school,owner,proposal[0],'13:00',[proposal[1]],cancel:CancelToken()),throwsA(isA<DirectoryFailure>()));
    }
    expect(writes,0);
  });
  for(final loss in ['grant','module','action','revision','zone']){
    test('current $loss change before dispatch prevents edit',()async{
      final owner=await open();await review(owner);
      switch(loss){
        case 'grant':grant=false;break;
        case 'module':allowed=false;break;
        case 'action':action=false;break;
        case 'revision':revision++;break;
        default:currentZone='UTC';break;
      }
      expect(await confirm(owner),CanteenDraftCreationOutcome.notSent);expect(writes,0);
    });
  }
  test('lost response can only observe exact known revision without resending',()async{
    final owner=await open();await review(owner);drop=true;
    expect(await confirm(owner),CanteenDraftCreationOutcome.uncertain);
    expect(owner.mayCheck,isTrue);expect(await check(owner),CanteenDraftCreationOutcome.observed);
    expect(await confirm(owner),CanteenDraftCreationOutcome.notSent);expect(writes,1);
  });
  test('wrong receipt blocks recovery; never resend',()async{
    final owner=await open();await review(owner);wrong=true;
    expect(await confirm(owner),CanteenDraftCreationOutcome.uncertain);expect(owner.mayCheck,isFalse);
    expect(await check(owner),CanteenDraftCreationOutcome.uncertain);expect(writes,1);
  });
  test('known receipt and transient point failure leave neutral read-only check',()async{
    final owner=await open();await review(owner);pointDown=true;
    expect(await confirm(owner),CanteenDraftCreationOutcome.uncertain);
    pointDown=false;expect(await check(owner),CanteenDraftCreationOutcome.observed);expect(writes,1);
  });
  test('held request bearer rotation retires review without resending',()async{
    final owner=await open();await review(owner);held=Completer<(int,Object?)>();
    final result=confirm(owner);
    for(var i=0;i<100&&writes==0;i++){await Future<void>.delayed(const Duration(milliseconds:10));}
    expect(writes,1);await session.access(rejected:await session.access());
    expect(await result.timeout(const Duration(seconds:2)),CanteenDraftCreationOutcome.uncertain);
    expect(owner.proposal,isNull);expect(owner.originalFoods,isEmpty);
    held!.complete((200,{'id':mid,'state':'DRAFT','revision':1}));
    expect(await check(owner),CanteenDraftCreationOutcome.uncertain);expect(writes,1);
  });
  testWidgets('current saved menu can review an edit without writing on preview', (tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
      child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    Future<void> tap(String label)async{
      final target=find.text(label).hitTestable();
      await tester.scrollUntilVisible(target,130,maxScrolls:100,scrollable:find.byType(Scrollable).first);
      await tester.tap(target);await tester.pumpAndSettle();
    }
    await tap('Oak Grove');await tap('Canteen menus');await tap('Review staff meal schedules');
    await tap('Meal category');await tap('Draft · $day · 12:00–13:00 · $zone');
    await tap('Edit private meal draft');
    final input=find.widgetWithText(TextField,'Draft starts (HH:mm)').hitTestable();
    await tester.scrollUntilVisible(input,130,maxScrolls:100,scrollable:find.byType(Scrollable).first);
    await tester.enterText(input,'12:15');await tester.pumpAndSettle();
    await tap('Review exact meal edit');
    expect(find.text('Confirm this exact private meal edit once'),findsOneWidget);
    expect(writes,0);
    await tester.pumpWidget(const SizedBox());await tester.pumpAndSettle();
  });
}
