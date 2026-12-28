import 'dart:async';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable, TextField, FilledButton, SizedBox;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'my_children_test.dart' show activeMember,membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter,failure,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _root='/api/v1/schools/$schoolId/transport',_path='$_root/routes',_cap='$_root/route-capabilities';
const _grant='transport.routes.manage',_id='ad510321-0000-4000-8000-000000000001',_point='$_path/$_id';
const _code='NORTH_1',_label='Synthetic empty route';
const _route={'id':_id,'code':_code,'label':_label,'state':'DRAFT','revision':0};
final _member={...activeMember,'permissions':[_grant]};
final _school=SchoolMembership.fromJson(_member);

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late DirectoryAdapter api;
  late Dio dio;
  late DateTime clock;
  bool granted=true,enabled=true,duplicate=false,lost=false,lateLoss=false,unavailable=false;
  String? alternateGrant;
  Object? receipt,point;
  setUp(()async{
    granted=enabled=true;duplicate=lost=lateLoss=unavailable=false;receipt=_route;alternateGrant=null;
    point={'route':_route,'stops':[]};clock=now;
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('route-rotated',expires:600),MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){r.headers.set('Cache-Control','no-store');h.next(r);}));
    api=DirectoryAdapter((r)async{
      expect(r.headers['Cache-Control'],'no-store');expect(r.queryParameters,isEmpty);expect(r.followRedirects,isFalse);
      if(r.method=='POST'){
        expect(r.path,_path);expect(r.data,{'code':_code,'label':_label});
        if(lateLoss)granted=false;
        return lost?(503,null):(201,receipt);
      }
      expect(r.method,'GET');
      if(r.path==membershipPath){
        final m={..._member,'permissions':[if(granted)_grant,if(alternateGrant!=null)alternateGrant!]};
        return (200,[m,if(duplicate)m]);
      }
      if(r.path==_cap)return (200,{'canRead':enabled,'canManage':enabled,'timezone':'UTC'});
      if(r.path==_point)return unavailable?(503,null):(200,point);
      throw StateError('Unexpected route list or non-draft operation');
    });
    dio.httpClientAdapter=api;directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<ReviewedTransportRouteDraftCreation> review([SchoolMembership? member])=>directory.reviewTransportRouteDraftCreation(member??_school,_code,_label,cancel:CancelToken());
  Future<TransportRouteDraftCreationOutcome> confirm(ReviewedTransportRouteDraftCreation r,{bool checked=true,CancelToken? caller})=>
    directory.confirmTransportRouteDraftCreation(_school,r,confirmed:checked,cancel:caller??CancelToken());
  Future<TransportRouteDraftCreationOutcome> observe(ReviewedTransportRouteDraftCreation r)=>
    directory.observeTransportRouteDraftCreation(_school,r,cancel:CancelToken());
  List<RequestOptions> posts()=>api.requests.where((r)=>r.method!='GET').toList();
  int points()=>api.requests.where((r)=>r.path==_point).length;

  test('canonical uppercase code and bounded label only without hidden transformation',(){
    expect(reviewTransportRouteDraftCreationText(_code,_label),(code:_code,label:_label));
    for(final code in ['north_1',' NORTH_1','A/B','',List.filled(31,'A').join()]){
      expect(reviewTransportRouteDraftCreationText(code,_label),isNull);
    }
    for(final label in ['',' $_label','$_label ','A\nB',String.fromCharCode(0xd800),List.filled(121,'a').join()]){
      expect(reviewTransportRouteDraftCreationText(_code,label),isNull);
    }
  });
  test('one confirmed route POST with strict exact empty draft point and sticky code fence',()async{
    final r=await review(),b=await review();
    expect(await confirm(r,checked:false),TransportRouteDraftCreationOutcome.notSent);
    expect(posts(),isEmpty);expect(points(),0);
    expect(await confirm(r),TransportRouteDraftCreationOutcome.recorded);
    expect(posts(),hasLength(1));expect(points(),1);expect(r.text,isNull);
    final before=api.requests.length;
    expect(await confirm(b),TransportRouteDraftCreationOutcome.notSent);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.length,before);
  });
  for(final grant in ['transport.routes.read','transport.routes.assigned','transport.trips.manage']){
    test('reject $grant without manager authority',()async{
      final before=api.requests.length;
      await expectLater(review(SchoolMembership.fromJson({..._member,'permissions':[grant]})),failure(DirectoryFailureKind.forbidden));
      expect(api.requests.length,before);
    });
  }
  for(final loss in ['grant','module','duplicate']){
    test('fresh $loss denial before route dispatch',()async{
      final r=await review();
      if(loss=='grant'){granted=false;}else if(loss=='module'){enabled=false;}else{duplicate=true;}
      expect(await confirm(r),TransportRouteDraftCreationOutcome.notSent);
      expect(r.text,isNull);expect(posts(),isEmpty);expect(points(),0);
    });
  }
  for(final fault in ['lost','wrong-id','wrong-state','wrong-code','wrong-revision','extra','late grant','non-empty point','point mismatch']){
    test('route $fault remains uncertain without guess or replay',()async{
      final r=await review();
      if(fault=='lost'){lost=true;}
      else if(fault=='wrong-id'){receipt={..._route,'id':'ad510321-0000-1000-8000-000000000001'};}
      else if(fault=='wrong-state'){receipt={..._route,'state':'PUBLISHED'};}
      else if(fault=='wrong-code'){receipt={..._route,'code':'OTHER'};}
      else if(fault=='wrong-revision'){receipt={..._route,'revision':1};}
      else if(fault=='extra'){receipt={..._route,'extra':true};}
      else if(fault=='late grant'){lateLoss=true;}
      else if(fault=='non-empty point'){point={'route':_route,'stops':[{}]};}
      else{point={'route':{..._route,'label':'Other'},'stops':[]};}
      expect(await confirm(r),TransportRouteDraftCreationOutcome.uncertain);
      expect(r.text,isNull);expect(directory.canObserveTransportRouteDraftCreation(_school,r),isFalse);
      expect(points(),fault=='non-empty point'||fault=='point mismatch'?1:0);
      final before=api.requests.length;
      expect(await observe(r),TransportRouteDraftCreationOutcome.uncertain);
      expect(await confirm(r),TransportRouteDraftCreationOutcome.notSent);
      expect(api.requests.length,before);expect(posts(),hasLength(1));
    });
  }
  for(final denied in [false,true]){
    test('known receipt only exact readback after temporary response loss, denial=$denied',()async{
      final r=await review();unavailable=true;
      expect(await confirm(r),TransportRouteDraftCreationOutcome.uncertain);
      expect(directory.canObserveTransportRouteDraftCreation(_school,r),isTrue);
      unavailable=false;granted=!denied;
      final before=api.requests.length;
      expect(await observe(r),denied?TransportRouteDraftCreationOutcome.uncertain:TransportRouteDraftCreationOutcome.observed);
      expect(api.requests.skip(before).every((q)=>q.method=='GET'),isTrue);
      expect(r.text,isNull);
      granted=true;final after=api.requests.length;
      expect(await observe(r),TransportRouteDraftCreationOutcome.uncertain);
      expect(api.requests.length,after);expect(posts(),hasLength(1));
    });
  }
  for(final loss in ['expiry','rotation']){
    test('held route response scrubs on $loss and detaches without caller cancellation',()async{
      final r=await review(),lease=await session.access(),caller=CancelToken();
      final started=Completer<void>(),detached=Completer<void>(),prefix=Completer<void>();
      var deliveries=0;
      final chunks=StreamController<Uint8List>.broadcast(onListen:(){started.complete();},onCancel:(){detached.complete();});
      dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
        if(response.requestOptions.method=='POST'){
          response.data=ResponseBody(chunks.stream.map((chunk){deliveries++;if(!prefix.isCompleted)prefix.complete();return chunk;}),
            201,headers:{'cache-control':['no-store'],'content-type':['application/json']});
        }
        handler.next(response);
      }));
      final pending=confirm(r,caller:caller);
      try{
        await started.future.timeout(const Duration(seconds:2));
        chunks.add(Uint8List.fromList('{"id":"'.codeUnits));
        await prefix.future.timeout(const Duration(seconds:2));
        if(loss=='expiry'){clock=now.add(const Duration(minutes:10));expect(r.text,isNull);}
        else{await session.access(rejected:lease);}
        expect(await pending.timeout(const Duration(seconds:2)),TransportRouteDraftCreationOutcome.uncertain);
        await detached.future.timeout(const Duration(seconds:2));expect(caller.isCancelled,isFalse);
        clock=now;chunks.add(Uint8List.fromList('late'.codeUnits));
        await Future<void>.delayed(Duration.zero);expect(deliveries,1);expect(r.text,isNull);
        expect(await confirm(r),TransportRouteDraftCreationOutcome.notSent);expect(posts(),hasLength(1));expect(points(),0);
      }finally{await chunks.close().timeout(const Duration(seconds:2));}
    });
  }
  test('cancel at last membership proof or completion leaves no reusable reviewed route',()async{
    final cancel=CancelToken();
    var memberships=0;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      if(response.requestOptions.path==membershipPath&&++memberships==2){
        handler.next(response);
        scheduleMicrotask(cancel.cancel);
      }else{handler.next(response);}
    }));
    await expectLater(directory.reviewTransportRouteDraftCreation(_school,_code,_label,cancel:cancel),throwsA(isA<DirectoryFailure>()));
    expect(cancel.isCancelled,isTrue);expect(posts(),isEmpty);expect(points(),0);
    final lifetime=CancelToken();
    final r=await directory.reviewTransportRouteDraftCreation(_school,_code,_label,cancel:lifetime);
    lifetime.cancel();
    expect(r.text,isNull);
    final before=api.requests.length;
    expect(await confirm(r),TransportRouteDraftCreationOutcome.notSent);
    expect(await observe(r),TransportRouteDraftCreationOutcome.uncertain);
    expect(api.requests.length,before);
  });
  testWidgets('non-manager school tools never offer private route creation',(tester)async{
    granted=false;alternateGrant='transport.routes.read';
    await tester.pumpWidget(ProviderScope(overrides:[workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
      child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();await tester.tap(find.text(_school.displayName));await tester.pumpAndSettle();
    expect(find.text('Create private transport route draft'),findsNothing);
    expect(api.requests.where((q)=>q.path.startsWith(_root)),isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for(final save in [false,true]){
  testWidgets('manager route draft preview ${save?'confirms one write':'never writes'}',(tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
      child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();await tester.tap(find.text(_school.displayName));await tester.pumpAndSettle();
    Future<Finder> visible(String label)async{
      final target=find.text(label);if(target.hitTestable().evaluate().isEmpty){
        await tester.scrollUntilVisible(target,140,scrollable:find.byType(Scrollable).first);await tester.pump();
      }return target.hitTestable();
    }
    Future<void> shown(String label)async{
      for(var attempt=0;attempt<100;attempt++){
        await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
        await tester.pump(const Duration(milliseconds:20));
        if(find.text(label).evaluate().isNotEmpty)break;
      }expect(find.text(label),findsOneWidget);
    }
    final open=await visible('Create private transport route draft');
    await tester.runAsync(()async{await tester.tap(open);});
    await shown('Transport route draft code');
    await tester.enterText(find.widgetWithText(TextField,'Transport route draft code'),_code);
    await tester.enterText(find.widgetWithText(TextField,'Transport route draft label'),_label);
    final prep=await visible('Review exact empty transport route draft');
    await tester.runAsync(()async{await tester.tap(prep);});
    await shown('Route code: $_code');expect(posts(),isEmpty);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Create reviewed empty transport route draft')).onPressed,isNull);
    if(save){
      await tester.tap(await visible('I confirm creating this exact empty transport route draft once.'));
      await tester.pumpAndSettle();
      final send=await visible('Create reviewed empty transport route draft');
      await tester.runAsync(()async{await tester.tap(send);});
      await shown('Transport route draft creation recorded by exact private receipt and empty draft readback. Nothing was published or physically assigned.');
      expect(posts(),hasLength(1));expect(points(),1);
      expect(find.text('Create reviewed empty transport route draft'),findsNothing);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
  }
}
