import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState,Scrollable,TextField,LinearProgressIndicator;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'my_children_test.dart' show activeMember,membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter,failure,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _root='/api/v1/schools/$schoolId/inventory/stock',_cap='$_root/capabilities',_items='$_root/items';
const _item='5f54066f-c5b9-4dbd-a299-000000000001',_entry='25280f71-068b-43e6-86fc-000000000001';
const _point='$_items/$_item',_move='$_point/movements',_observe='$_move/recorded-observation';
final _member={...activeMember,'permissions':['inventory.stock.read','inventory.stock.manage']};
final _school=SchoolMembership.fromJson(_member);
Map<String,Object?> _row({int balance=10,int revision=4,bool active=true})=>{
  'id':_item,'code':'CONE','label':'Synthetic cones','unitLabel':'cones',
  'quantity':balance,'active':active,'revision':revision,
};
final _v4=RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter api;
  late DateTime clock;
  late Map<String,Object?> item;
  Map<String,Object?>? original,receipt;
  Object? wrongReceipt,wrongObservation;
  bool read=true,manage=true,capable=true,duplicate=false,lost=false,replay=false,
    loseAfterSend=false,rotateAfterSend=false,loseAfterPoint=false,missingObservation=false;
  String? fault;
  Completer<void>? held,started;
  int posts=0,observations=0;
  setUp(()async{
    clock=now;item=_row();original=null;receipt=null;wrongReceipt=null;wrongObservation=null;
    read=true;manage=true;capable=true;duplicate=false;lost=false;replay=false;
    loseAfterSend=false;rotateAfterSend=false;loseAfterPoint=false;missingObservation=false;
    fault=null;held=null;started=null;posts=0;observations=0;
    final auth=FakeAuth()..onRefresh=(_)=>issued('stock-rotated',expires:600);
    session=WorkspaceSession(auth,MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control','no-store');
      if(r.requestOptions.path==_point||r.requestOptions.path==_observe){
        if(fault=='age')r.headers.set('Age','8');
        if(fault=='cache')r.headers.set('Cache-Control',['no-store','no-store']);
        if(fault=='length')r.headers.set('Content-Length','1');
        if(fault=='encoding')r.headers.set('Content-Encoding','br');
      }
      h.next(r);
    }));
    api=DirectoryAdapter((r)async{
      if(r.path==membershipPath){
        final row={..._member,'permissions':[if(read)'inventory.stock.read',if(manage)'inventory.stock.manage']};
        return (200,[row,if(duplicate)row]);
      }
      if(r.path==_cap)return (200,{'canRead':read,'canManage':manage&&capable});
      if(r.path==_items)return (200,[item]);
      expect(r.followRedirects,isFalse);expect(r.queryParameters,isEmpty);
      if(r.path==_point){
        expect(r.method,'GET');
        if(loseAfterPoint)manage=false;
        return (200,item);
      }
      if(r.path!=_move&&r.path!=_observe)return (404,null);
      expect(r.method,'POST');
      expect(r.headers['Cache-Control'],'no-store');
      expect(r.headers['Authorization'],startsWith('Bearer '));
      final body=r.data as Map<String,Object?>;
      expect(body.keys.toSet(),{'direction','amount','expectedRevision','operationId'});
      expect(_v4.stringMatch(body['operationId'] as String),body['operationId']);
      if(r.path==_observe){
        observations++;
        if(missingObservation||original==null||!manage)return (404,null);
        expect(body,original);
        return (200,wrongObservation??receipt);
      }
      posts++;
      expect(body['expectedRevision'],item['revision']);
      expect(item['active'],isTrue);
      original=Map.of(body);
      receipt={'id':_entry,'itemRevision':(item['revision'] as int)+1};
      final delta=body['amount'] as int;
      item={...item,'revision':receipt!['itemRevision'],
        'quantity':(item['quantity'] as int)+(body['direction']=='RECEIPT'?delta:-delta)};
      started?.complete();await held?.future;
      if(loseAfterSend)manage=false;
      if(rotateAfterSend)clock=now.add(const Duration(seconds:280));
      return lost?(503,null):(replay?200:201,wrongReceipt??receipt);
    });
    dio.httpClientAdapter=api;directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<SchoolStockItem> selected()async{
    final access=await directory.schoolStockAccess(_school);
    return (await directory.schoolStockItems(_school,access)).items.single;
  }
  Future<StockMovementReview> review([SchoolStockItem? item])async=>
    directory.reviewStockMovement(_school,item??await selected(),cancel:CancelToken());
  StockMovementIntent prepare(StockMovementReview r,[SchoolStockDirection direction=SchoolStockDirection.receipt,int amount=5])=>
    directory.prepareStockMovement(_school,r,direction,amount)!;
  Future<StockMovementOutcome> confirm(StockMovementIntent i)=>
    directory.confirmStockMovement(_school,i,cancel:CancelToken());
  Future<StockMovementOutcome> observe(StockMovementIntent i)=>
    directory.observeStockMovement(_school,i,cancel:CancelToken());

  test('explicit active selected item, one receipt CAS and immutable actor-bound observation',()async{
    final chosen=await selected();
    expect(api.requests.where((r)=>r.path==_point),isEmpty);
    final r=await review(chosen);
    expect(r.item.label,'Synthetic cones');expect(r.revision,4);expect(r.item.quantity,10);
    for(final invalid in ['', '0','01','-1','+1','1.0',' 1','1000001']){
      expect(reviewedStockMovementAmount(invalid),isNull);
    }
    expect(reviewedStockMovementAmount('1000000'),1000000);
    expect(directory.prepareStockMovement(_school,r,SchoolStockDirection.used,11),isNull);
    final intent=prepare(r),competitor=prepare(r,SchoolStockDirection.used,2);
    expect(posts,0);expect(observations,0);
    expect(await confirm(intent),StockMovementOutcome.recorded);
    expect(posts,1);expect(observations,1);
    expect(original!['direction'],'RECEIPT');expect(original!['amount'],5);
    expect(item,_row(balance:15,revision:5));
    expect(await confirm(intent),StockMovementOutcome.notSent);
    expect(await confirm(competitor),StockMovementOutcome.notSent);
    expect(posts,1);
    expect(api.requests.where((q)=>q.path==_observe).single.data,original);
    expect(api.requests.where((q)=>q.path==_move).single.data,original);
    expect(await confirm(prepare(await review(),SchoolStockDirection.used,3)),StockMovementOutcome.recorded);
    expect(posts,2);expect(item,_row(balance:12,revision:6));
  });

  test('no manage/read substitution, module capability, late grant loss, duplicate scope',()async{
    final chosen=await selected();
    final readOnly=SchoolMembership.fromJson({..._member,'permissions':['inventory.stock.read']});
    final manageOnly=SchoolMembership.fromJson({..._member,'permissions':['inventory.stock.manage']});
    for(final school in [readOnly,manageOnly]){
      await expectLater(directory.reviewStockMovement(school,chosen,cancel:CancelToken()),
        failure(DirectoryFailureKind.forbidden));
    }
    duplicate=true;
    await expectLater(review(chosen),throwsA(isA<DirectoryFailure>()));
    duplicate=false;capable=false;
    await expectLater(review(chosen),failure(DirectoryFailureKind.forbidden));
    capable=true;loseAfterPoint=true;
    await expectLater(review(chosen),failure(DirectoryFailureKind.forbidden));
    loseAfterPoint=false;manage=true;
    final i=prepare(await review(chosen));read=false;
    expect(await confirm(i),StockMovementOutcome.notSent);expect(posts,0);
    read=true;
    final next=prepare(await review(chosen));loseAfterSend=true;
    expect(await confirm(next),StockMovementOutcome.uncertain);
    expect(await observe(next),StockMovementOutcome.uncertain);
    expect(posts,1);expect(observations,0);
  });

  test('selected metadata and recorded quantity bounds remain exact',()async{
    final chosen=await selected();
    for(final changed in [
      _row(balance:11),_row(revision:5),_row(balance:0,active:false,revision:5),
      {..._row(),'code':'DIFFERENT'}, {..._row(),'label':'Changed label'},
      {..._row(),'unitLabel':'different'}, {..._row(),'id':'00000000-0000-0000-0000-000000000000'},
      {..._row(),'extra':true},
    ]){
      item=changed;
      await expectLater(review(chosen),throwsA(isA<DirectoryFailure>()));
    }
    item=_row();
    for(final malformed in ['age','cache','length','encoding']){
      fault=malformed;
      await expectLater(review(chosen),failure(DirectoryFailureKind.invalidResponse));
    }
    fault=null;
    final i=prepare(await review(chosen));item=_row(revision:5);
    expect(await confirm(i),StockMovementOutcome.notSent);
    item=_row(balance:1000000000);
    expect(directory.prepareStockMovement(_school,await review(),SchoolStockDirection.receipt,1),isNull);
    item=_row(balance:0,active:false,revision:5);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(posts,0);
  });

  test('lost response uses original historical intent only, even after retirement; no resend',()async{
    final r=await review(),intent=prepare(r),competitor=prepare(r,SchoolStockDirection.used,1);
    lost=true;
    expect(await confirm(intent),StockMovementOutcome.uncertain);expect(posts,1);
    expect(await confirm(competitor),StockMovementOutcome.notSent);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    item=_row(balance:0,active:false,revision:7);
    final pointsBefore=api.requests.where((q)=>q.path==_point).length;
    missingObservation=true;
    expect(await observe(intent),StockMovementOutcome.uncertain);
    missingObservation=false;
    expect(await observe(intent),StockMovementOutcome.observed);
    expect(api.requests.where((q)=>q.path==_point),hasLength(pointsBefore));
    expect(posts,1);expect(observations,2);
    expect(api.requests.where((q)=>q.path==_observe).every((q)=>q.data.toString()==original.toString()),isTrue);
    expect(await confirm(intent),StockMovementOutcome.notSent);
  });

  test('native 200 replay is independently observed, not a fresh creation claim',()async{
    replay=true;
    expect(await confirm(prepare(await review())),StockMovementOutcome.observed);
    expect(posts,1);expect(observations,1);
  });

  test('contradictory exact immutable observation latches; no check or resend',()async{
    final intent=prepare(await review());
    wrongObservation={'id':'25280f71-068b-43e6-86fc-000000000002','itemRevision':5};
    expect(await confirm(intent),StockMovementOutcome.uncertain);
    expect(intent.mayCheck,isFalse);
    wrongObservation=null;
    expect(await observe(intent),StockMovementOutcome.uncertain);
    expect(observations,1);expect(posts,1);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
  });

  test('malformed receipt remains uncertain; exact historical observation may establish record',()async{
    wrongReceipt={'id':_entry,'itemRevision':5,'extra':true};
    final intent=prepare(await review());
    expect(await confirm(intent),StockMovementOutcome.uncertain);
    fault='age';expect(await observe(intent),StockMovementOutcome.uncertain);
    fault=null;expect(await observe(intent),StockMovementOutcome.observed);
    expect(posts,1);
  });

  test('raw relock during write, same retained scope cannot recover or resend',()async{
    final intent=prepare(await review());held=Completer<void>();started=Completer<void>();
    final pending=confirm(intent);await started!.future;
    final epoch=session.suspendProtectedReads();held!.complete();
    expect(await pending,StockMovementOutcome.uncertain);
    expect(await observe(intent),StockMovementOutcome.uncertain);
    await session.resumeProtectedReads(epoch,revalidate:false);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(await confirm(intent),StockMovementOutcome.notSent);expect(posts,1);
  });

  test('same generation bearer rotation does not authorize old confirmed operation proof',()async{
    final intent=prepare(await review()),generation=session.generation;
    rotateAfterSend=true;
    expect(await confirm(intent),StockMovementOutcome.uncertain);
    expect(session.generation,generation);
    expect((await session.access()).token,'stock-rotated');
    expect(await observe(intent),StockMovementOutcome.uncertain);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(posts,1);expect(observations,0);
  });
  testWidgets('active selected item opens explicit movement review, one send, independent observation and fresh selection after return',
    (tester)async{
      await tester.pumpWidget(ProviderScope(overrides:[
        workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
      ],child:const EduverseApp(initialLocation:'/workspace')));
      await tester.pumpAndSettle();
      Future<void> expose(Finder target,{double step=140})async{
        if(target.hitTestable().evaluate().isEmpty){
          await tester.scrollUntilVisible(target.hitTestable(),step,
            scrollable:find.byType(Scrollable).first,maxScrolls:35);
          await tester.pump();
        }
        expect(target.hitTestable(),findsOneWidget);
      }
      Future<void> tap(String label,Finder expected,{double step=140,bool scrollExpected=false})async{
        final target=find.text(label);
        await expose(target,step:step);
        await tester.runAsync(()async{await tester.tap(target.hitTestable());});
        for(var i=0;i<100;i++){
          await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
          await tester.pump(const Duration(milliseconds:10));
          if(expected.evaluate().isNotEmpty){break;}
        }
        if(scrollExpected)await expose(expected,step:step);
        expect(scrollExpected?expected.hitTestable():expected,findsOneWidget);
      }
      await tap('Oak Grove',find.text('School tools · Read only'));
      await tap('Stock register',find.text('Browse stock items'),scrollExpected:true);
      await tap('Browse stock items',find.text('Synthetic cones'),scrollExpected:true);
      await tap('Synthetic cones',find.text('View movement history'),scrollExpected:true);
      await expose(find.text('Recorded stock movement summary'));
      final pointsBefore=api.requests.where((q)=>q.path==_point).length;
      await tap('Review receipt or usage movement',find.text('Review recorded stock movement'));
      expect(api.requests.where((q)=>q.path==_point),hasLength(pointsBefore));
      expect(posts,0);expect(observations,0);expect(find.byType(TextField),findsNothing);
      await tap('Check exact current stock item',find.text('No direction selected'),scrollExpected:true);
      expect(posts,0);expect(api.requests.where((q)=>q.path==_point),hasLength(pointsBefore+1));
      await tap('Receipt',find.text('Selected: Received'));
      final input=find.byType(TextField);await expose(input);
      await tester.enterText(input,'5');await tester.pump();
      await tap('Review exact stock movement',find.text('Reviewed direction: Received'),scrollExpected:true);
      expect(posts,0);expect(observations,0);
      await tap('Confirm this exact movement once',find.text('Record reviewed movement once'),scrollExpected:true);
      expect(posts,0);
      await tap('Record reviewed movement once',find.text('The exact new movement receipt and independent historical observation matched. This does not verify a current or physical quantity.'));
      expect(find.byType(LinearProgressIndicator),findsNothing);
      expect(posts,1);expect(observations,1);expect(item,_row(balance:15,revision:5));
      await tap('Return to stock register',find.text('Stock items'),step:-140);
      expect(find.text('Review recorded stock movement'),findsNothing);
      await tap('Synthetic cones',find.text('View movement history'),scrollExpected:true);
      await tap('Review receipt or usage movement',find.text('Review recorded stock movement'));
      await tap('Check exact current stock item',find.text('No direction selected'),scrollExpected:true);
      expect(find.text(_item),findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(find.text('Workspace hidden'),findsOneWidget);
      expect(find.byType(TextField),findsNothing);
      expect(find.text('No direction selected'),findsNothing);
      expect(posts,1);expect(observations,1);
    });

}
