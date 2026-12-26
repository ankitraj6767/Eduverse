import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState, Scrollable, SizedBox, TextField;

import 'workspace_directory_test.dart' show allowedSchool, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root='/api/v1/schools/$schoolId/inventory/assets';
const _cap='$_root/capabilities',_cats='$_root/categories';
const _cat='a1150000-0000-4000-8000-000000000001',_id='a1150000-0000-4000-8000-000000000002';
const _items='$_cats/$_cat/items',_point='$_items/$_id',_write='$_point/label';
const _membership='/api/v1/me/schools',_read='inventory.assets.read',_manage='inventory.assets.manage';
const _label='Synthetic original asset',_target='Synthetic corrected asset',_category='Synthetic category';
const _entry='Review asset label correction';
final _member={...allowedSchool,'permissions':[_read,_manage]};
const _categoryRow={'id':_cat,'code':'SYNTH','label':_category,'enabled':false,'revision':2};
Map<String,Object?> _asset({String label=_label,int revision=1,String state='OUT_OF_SERVICE'})=>{
  'id':_id,'categoryId':_cat,'tag':'SYNTH.1','label':label,'categoryLabel':'Synthetic original category',
  'state':state,'registeredOn':'2028-02-28','revision':revision,
};

ResponseBody _wire(Object? value,{int status=200,String? raw,bool private=true})=>
    ResponseBody.fromString(raw??jsonEncode(value),status,headers:{
      'content-type':['application/json'],if(private)'cache-control':['no-store'],
    });

class _Fixture implements HttpClientAdapter {
  Map<String,Object?> point=_asset();
  List<String> permissions=[_read,_manage];
  bool capManage=true,loseAfterWrite=false;
  String? memberRaw;
  FutureOr<ResponseBody> Function(RequestOptions)? onWrite;
  Completer<ResponseBody>? heldMembership;
  final calls=<RequestOptions>[];
  int writes=0;
  @override
  Future<ResponseBody> fetch(RequestOptions request,Stream<Uint8List>? stream,Future<void>? cancel)async{
    calls.add(request);
    if(request.path==_write&&request.method=='PUT'){
      writes++;
      if(onWrite!=null){return await onWrite!(request);}
      point={...point,'label':_target,'revision':2};
      if(loseAfterWrite){permissions=[_read];}
      return _wire({'id':_id,'revision':2});
    }
    if(request.method!='GET'){return _wire(null,status:405);}
    if(request.path==_membership&&heldMembership!=null){return heldMembership!.future;}
    return switch(request.path){
      _membership=>_wire([{...allowedSchool,'permissions':permissions}],raw:memberRaw),
      _cap=>_wire({'canRead':permissions.contains(_read),'canManage':capManage&&permissions.contains(_manage)}),
      _cats=>_wire([_categoryRow]),
      _items=>_wire([point]),
      _point=>_wire(point),
      _=>_wire(null,status:404),
    };
  }
  @override
  void close({bool force=false}){}
}

void main(){
  late _Fixture api;
  late Dio dio;
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late DateTime clock;
  final school=SchoolMembership.fromJson(_member);
  setUp(()async{
    clock=now;api=_Fixture();
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'))..httpClientAdapter=api;
    session=WorkspaceSession(FakeAuth(),MemoryVault(),now:()=>clock);
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});

  Future<SchoolAssetRecord> selected()async{
    final category=(await directory.schoolAssetCategories(school)).rows.single;
    final row=(await directory.schoolAssets(school,category)).rows.single;
    return directory.schoolAssetRecord(school,row);
  }
  Future<ReviewedAssetLabelCorrection> review(SchoolAssetRecord row,CancelToken life)=>
    session.access().then((lease)=>directory.reviewAssetLabelCorrection(school,row,lease,'  $_target  ',cancel:life));

  test('normalizes visible changed text without surrogate or hidden-label ambiguity',(){
    expect(reviewAssetLabel('  Équipement 🧪  '),'Équipement 🧪');
    for(final raw in ['', '  ', 'x\nnext', 'x\u0000', 'x\u202e', '\u00a0x', String.fromCharCode(0xd800), 'x'*121]){
      expect(reviewAssetLabel(raw),isNull);
    }
  });

  test('one exact label CAS and immutable successor yields private receipt only',()async{
    final row=await selected(),life=CancelToken();
    final basis=await review(row,life);
    expect(basis.currentLabel,_label);expect(basis.targetLabel,_target);expect(api.writes,0);
    expect(await directory.confirmAssetLabelCorrection(school,basis,confirmed:false,cancel:CancelToken()),
      ReviewedAssetLabelOutcome.notSent);expect(api.writes,0);
    expect(await directory.confirmAssetLabelCorrection(school,basis,confirmed:true,cancel:CancelToken()),
      ReviewedAssetLabelOutcome.recorded);
    expect(basis.canObserve,isFalse);
    final afterSuccess=api.calls.length;
    expect(await directory.checkAssetLabelCorrection(school,basis,cancel:CancelToken()),
      ReviewedAssetLabelOutcome.uncertain);
    expect(api.calls.length,afterSuccess);
    final command=api.calls.singleWhere((request)=>request.method=='PUT');
    expect(command.path,_write);expect(command.data,{'label':_target,'expectedRevision':1});
    expect(command.followRedirects,isFalse);
    expect(await directory.confirmAssetLabelCorrection(school,basis,confirmed:true,cancel:CancelToken()),
      ReviewedAssetLabelOutcome.uncertain);
    await expectLater(review(row,CancelToken()),throwsA(isA<DirectoryFailure>()));
    expect(api.writes,1);expect(api.point['tag'],'SYNTH.1');expect(api.point['state'],'OUT_OF_SERVICE');
    basis.forget();
    expect(basis.currentLabel,isNull);expect(basis.targetLabel,isNull);
  });

  for(final failure in ['lost','duplicate','capability','stale','retired']){
    test('review rejects $failure before any label write',()async{
      if(failure=='retired'){api.point=_asset(revision:2,state:'RETIRED');}
      final row=await selected();
      switch(failure){
        case 'lost':api.permissions=[_read];
        case 'duplicate':api.memberRaw=jsonEncode([_member]).replaceFirst('"permissions":','"permissions":["$_read"],"permissions":');
        case 'capability':api.capManage=false;
        case 'stale':api.point={...api.point,'revision':2};
        case 'retired':break;
      }
      await expectLater(review(row,CancelToken()),throwsA(anything));
      expect(api.writes,0);
    });
  }

  test('changed exact detail after review prevents dispatch',()async{
    final basis=await review(await selected(),CancelToken());
    api.point={...api.point,'label':'Another recorded label','revision':2};
    expect(await directory.confirmAssetLabelCorrection(school,basis,confirmed:true,cancel:CancelToken()),
      ReviewedAssetLabelOutcome.notSent);
    expect(api.writes,0);basis.forget();
  });

  test('unknown response can observe known point but cannot send again',()async{
    final basis=await review(await selected(),CancelToken());
    api.onWrite=(_){api.point={...api.point,'label':_target,'revision':2};return _wire(null,status:503);};
    expect(await directory.confirmAssetLabelCorrection(school,basis,confirmed:true,cancel:CancelToken()),
      ReviewedAssetLabelOutcome.uncertain);
    expect(basis.canObserve,isTrue);
    expect(await directory.checkAssetLabelCorrection(school,basis,cancel:CancelToken()),
      ReviewedAssetLabelOutcome.observed);
    expect(basis.canObserve,isFalse);
    expect(api.writes,1);basis.forget();
  });

  for(final mismatch in ['wrong ID','wrong revision']){
    test('complete authenticated receipt $mismatch blocks even later exact known successor',()async{
      final basis=await review(await selected(),CancelToken());
      api.onWrite=(_){
        api.point=_asset(label:_target,revision:2);
        return _wire({'id':mismatch=='wrong ID'?'a1150000-0000-4000-8000-000000000003':_id,
          'revision':mismatch=='wrong revision'?3:2});
      };
      expect(await directory.confirmAssetLabelCorrection(school,basis,confirmed:true,cancel:CancelToken()),
        ReviewedAssetLabelOutcome.uncertain);
      expect(basis.canObserve,isFalse);
      final calls=api.calls.length;
      expect(await directory.checkAssetLabelCorrection(school,basis,cancel:CancelToken()),
        ReviewedAssetLabelOutcome.uncertain);
      expect(api.calls.length,calls);expect(api.writes,1);basis.forget();
    });
  }

  for(final mismatch in ['old','wrongLabel','wrongState','wrongTag','wrongId']){
    test('authenticated receipt contradiction $mismatch is sticky and never repeats',()async{
      final basis=await review(await selected(),CancelToken());
      api.onWrite=(_){
        api.point=switch(mismatch){
          'old'=>_asset(),
          'wrongLabel'=>_asset(label:'Another recorded label',revision:2),
          'wrongState'=>_asset(label:_target,revision:2,state:'AVAILABLE'),
          'wrongTag'=>{..._asset(label:_target,revision:2),'tag':'DIFFERENT'},
          _=>{..._asset(label:_target,revision:2),'id':'a1150000-0000-4000-8000-000000000003'},
        };
        return _wire({'id':_id,'revision':2});
      };
      expect(await directory.confirmAssetLabelCorrection(school,basis,confirmed:true,cancel:CancelToken()),
        ReviewedAssetLabelOutcome.uncertain);
      expect(basis.canObserve,isFalse);
      final calls=api.calls.length;
      expect(await directory.checkAssetLabelCorrection(school,basis,cancel:CancelToken()),
        ReviewedAssetLabelOutcome.uncertain);
      expect(api.calls.length,calls);expect(api.writes,1);basis.forget();
    });
  }

  test('unknown unchanged point permits a later exact observation only',()async{
    final basis=await review(await selected(),CancelToken());
    api.onWrite=(_)=>_wire(null,status:503);
    expect(await directory.confirmAssetLabelCorrection(school,basis,confirmed:true,cancel:CancelToken()),
      ReviewedAssetLabelOutcome.uncertain);
    expect(await directory.checkAssetLabelCorrection(school,basis,cancel:CancelToken()),
      ReviewedAssetLabelOutcome.uncertain);
    expect(basis.canObserve,isTrue);
    api.point=_asset(label:_target,revision:2);
    expect(await directory.checkAssetLabelCorrection(school,basis,cancel:CancelToken()),
      ReviewedAssetLabelOutcome.observed);
    expect(basis.canObserve,isFalse);
    expect(api.writes,1);basis.forget();
  });

  test('late literal management loss hides private review despite a matched receipt',()async{
    final basis=await review(await selected(),CancelToken());
    api.loseAfterWrite=true;
    expect(await directory.confirmAssetLabelCorrection(school,basis,confirmed:true,cancel:CancelToken()),
      ReviewedAssetLabelOutcome.uncertain);
    expect(basis.currentLabel,isNull);expect(basis.targetLabel,isNull);
    expect(basis.canObserve,isFalse);expect(api.writes,1);
  });

  test('held partial private receipt raw suspension detaches transport and retires owner',()async{
    final life=CancelToken(),caller=CancelToken();
    final basis=await review(await selected(),life);
    final listening=Completer<void>(),detached=Completer<void>();
    final stream=StreamController<Uint8List>(onListen:()=>listening.complete(),
      onCancel:()=>detached.complete());
    api.onWrite=(_)=>ResponseBody(stream.stream,200,headers:{
      'content-type':['application/json'],'cache-control':['no-store'],
    });
    final pending=directory.confirmAssetLabelCorrection(school,basis,confirmed:true,cancel:caller);
    await listening.future.timeout(const Duration(seconds:2));
    stream.add(Uint8List.fromList(utf8.encode('{')));
    await Future<void>.delayed(Duration.zero);
    final epoch=session.suspendProtectedReads();
    expect(basis.currentLabel,isNull);expect(basis.targetLabel,isNull);
    expect(api.calls.singleWhere((r)=>r.method=='PUT').cancelToken?.isCancelled,isTrue);
    expect(caller.isCancelled,isFalse);expect(life.isCancelled,isFalse);
    await detached.future.timeout(const Duration(seconds:2));
    expect(await pending.timeout(const Duration(seconds:2)),ReviewedAssetLabelOutcome.uncertain);
    stream.add(Uint8List.fromList(utf8.encode('"id":"$_id","revision":2}')));
    await stream.close().timeout(const Duration(seconds:2));
    await session.resumeProtectedReads(epoch,revalidate:true);
    expect(basis.canObserve,isFalse);expect(api.writes,1);
  });

  test('original review lifetime cancellation clears active receipt owner but not confirm caller',()async{
    final life=CancelToken(),caller=CancelToken();
    final basis=await review(await selected(),life);
    final listening=Completer<void>(),detached=Completer<void>();
    final stream=StreamController<Uint8List>(onListen:()=>listening.complete(),
      onCancel:()=>detached.complete());
    api.onWrite=(_)=>ResponseBody(stream.stream,200,headers:{
      'content-type':['application/json'],'cache-control':['no-store'],
    });
    final pending=directory.confirmAssetLabelCorrection(school,basis,confirmed:true,cancel:caller);
    await listening.future.timeout(const Duration(seconds:2));
    life.cancel();
    await detached.future.timeout(const Duration(seconds:2));
    expect(await pending.timeout(const Duration(seconds:2)),ReviewedAssetLabelOutcome.uncertain);
    expect(basis.currentLabel,isNull);expect(basis.targetLabel,isNull);expect(basis.canObserve,isFalse);
    expect(caller.isCancelled,isFalse);
    expect(api.calls.singleWhere((r)=>r.method=='PUT').cancelToken?.isCancelled,isTrue);
    await stream.close().timeout(const Duration(seconds:2));
    expect(api.writes,1);
  });

  Future<void> tap(WidgetTester tester,String label,{bool settle=true})async{
    final target=find.text(label).hitTestable();
    if(target.evaluate().isEmpty){
      await tester.scrollUntilVisible(target,130,scrollable:find.byType(Scrollable).first);
    }
    expect(target,findsOneWidget);
    await tester.tap(target);
    if(settle){await tester.pumpAndSettle();}
  }
  Future<void> open(WidgetTester tester)async{
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    for(final text in ['Oak Grove','Fixed assets',_category,_label]){await tap(tester,text);}
  }

  testWidgets('explicit manager label review and confirmation records only that label',(tester)async{
    await open(tester);await tap(tester,_entry);
    expect(api.writes,0);
    await tester.enterText(find.byType(TextField),_target);
    await tap(tester,'Review exact label change');
    expect(find.text('Reviewed label: $_target'),findsOneWidget);expect(api.writes,0);
    await tap(tester,'I understand only the recorded label will change');
    await tap(tester,'Confirm label correction');
    expect(find.text('Exact label correction recorded.'),findsOneWidget);expect(api.writes,1);
    await tester.tap(find.byTooltip('Back'));await tester.pumpAndSettle();
    expect(find.text('Fresh asset selection required'),findsOneWidget);
    expect(find.textContaining(_target),findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('read-only asset detail does not expose a label correction entry',(tester)async{
    api.permissions=[_read];
    await open(tester);
    expect(find.text(_entry),findsNothing);expect(api.writes,0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('held then denied precheck never renders private label or form',(tester)async{
    await open(tester);
    final held=Completer<ResponseBody>();
    final before=api.calls.where((r)=>r.path==_membership).length;
    api.heldMembership=held;
    await tap(tester,_entry,settle:false);
    for(var i=0;i<30&&api.calls.where((r)=>r.path==_membership).length==before;i++){
      await tester.pump(const Duration(milliseconds:20));
    }
    expect(api.calls.where((r)=>r.path==_membership).length,before+1);
    expect(find.text('Checking current asset authority'),findsOneWidget);
    expect(find.textContaining(_label),findsNothing);
    expect(find.byType(TextField),findsNothing);
    held.complete(_wire([{...allowedSchool,'permissions':[_read]}]));
    api.heldMembership=null;
    await tester.pumpAndSettle();
    expect(find.text('Fresh asset selection required'),findsOneWidget);
    expect(find.textContaining(_label),findsNothing);
    expect(find.byType(TextField),findsNothing);
    expect(api.writes,0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for(final loss in ['rotation','expiry','raw lock']){
    testWidgets('verified private label form retires on $loss before proposal review',(tester)async{
      await open(tester);await tap(tester,_entry);
      expect(find.text('Current recorded label: $_label'),findsOneWidget);
      expect(find.byType(TextField),findsOneWidget);
      if(loss=='rotation'){
        final old=await session.access();
        await session.access(rejected:old);
        await tester.pumpAndSettle();
        expect(find.text('Fresh asset selection required'),findsOneWidget);
      }else if(loss=='expiry'){
        clock=now.add(const Duration(minutes:6));
        await tester.pump(const Duration(seconds:1));await tester.pump();
        expect(find.text('Fresh asset selection required'),findsOneWidget);
      }else{
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await tester.pumpAndSettle();
        expect(find.text('Workspace hidden'),findsOneWidget);
        expect(find.byType(TextField),findsNothing);
        expect(find.textContaining(_label),findsNothing);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpAndSettle();
        expect(find.text('Oak Grove'),findsOneWidget);
      }
      expect(find.byType(TextField),findsNothing);
      expect(find.textContaining(_label),findsNothing);
      expect(api.writes,0);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('expiry observed by rebuild retires the form before timer and clock rollback cannot reopen it',(tester)async{
    await open(tester);await tap(tester,_entry);
    await tester.enterText(find.byType(TextField),_target);
    expect(find.text('Current recorded label: $_label'),findsOneWidget);
    expect(find.text(_target),findsOneWidget);
    final calls=api.calls.length;
    final pane=find.byWidgetPredicate((widget)=>widget.runtimeType.toString()=='_ReviewedAssetLabelCorrectionView');
    expect(pane,findsOneWidget);
    clock=now.add(const Duration(minutes:6));
    // Rebuild at the same fake clock instant. The one-second periodic timer
    // has not run; build itself must recognize and permanently retire expiry.
    tester.element(pane).markNeedsBuild();
    await tester.pump();
    expect(find.byType(TextField),findsNothing);
    expect(find.textContaining(_label),findsNothing);
    expect(find.textContaining(_target),findsNothing);
    clock=now;
    await tester.pump();
    expect(find.text('Fresh asset selection required'),findsOneWidget);
    expect(find.byType(TextField),findsNothing);
    expect(find.textContaining(_label),findsNothing);
    expect(find.textContaining(_target),findsNothing);
    expect(api.calls.length,calls);expect(api.writes,0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('idle expiry retires reviewed label and requires a fresh asset',(tester)async{
    await open(tester);await tap(tester,_entry);
    await tester.enterText(find.byType(TextField),_target);await tap(tester,'Review exact label change');
    expect(find.text('Reviewed label: $_target'),findsOneWidget);
    clock=now.add(const Duration(minutes:6));
    await tester.pump(const Duration(seconds:1));await tester.pump();
    expect(find.text('Fresh asset selection required'),findsOneWidget);
    expect(find.textContaining(_target),findsNothing);
    expect(find.textContaining(_label),findsNothing);expect(api.writes,0);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
