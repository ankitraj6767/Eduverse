import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState, Size, Scrollable, TextField, Semantics, LinearProgressIndicator, ListTile;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const root='/api/v1/schools/$schoolId/inventory/stock';
const itemId='5f54066f-c5b9-4dbd-a299-000000000001';
const summaryPath='$root/items/$itemId/movement-summary';
const from='2026-11-20', to='2026-11-22';
final member={...activeMember,'permissions':['inventory.stock.read']};
final school=SchoolMembership.fromJson(member);
final item={'id':itemId,'code':'CONES','label':'Synthetic retired item',
  'unitLabel':'cones','quantity':0,'active':false,'revision':4};
final day={'day':from,'receiptCount':2,'receivedQuantity':9,'usedCount':1,'usedQuantity':4};
Map<String,Object?> payload()=>{'schoolId':schoolId,'itemId':itemId,'unitLabel':'cones',
  'from':from,'to':to,'days':[day]};

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter adapter;
  var denied=false, lateLoss=false, duplicateMember=false;
  String? fault;
  late DateTime clock;
  var rotateOnReply = false;
  Completer<void>? holdSummary;
  Map<String,Object?>? raw;
  setUp(()async{
    denied=false;lateLoss=false;duplicateMember=false;fault=null;raw=null;rotateOnReply=false;holdSummary=null;
    clock = now;
    final auth = FakeAuth()..onRefresh = (_) => issued('access-rotated', expires: 600);
    session=WorkspaceSession(auth,MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control','no-store');
      if(response.requestOptions.path==summaryPath){
        if(fault=='duplicate') response.headers.set('Cache-Control',['no-store','no-store']);
        if(fault=='age') response.headers.set('Age','10');
        if(fault=='encoding') response.headers.set('Content-Encoding','br');
        if(fault=='length') response.headers.set('Content-Length','1');
      }
      handler.next(response);
    }));
    adapter=DirectoryAdapter((r) async{
      expect(r.method,'GET');
      if(r.path==membershipPath){
        return (200,[denied?{...activeMember,'permissions':['inventory.stock.manage']}:member,
          if(duplicateMember) member]);
      }
      if(r.path=='$root/capabilities')return (200,{'canRead':!denied,'canManage':false});
      if(r.path=='$root/items')return (200,[item]);
      if(r.path=='$root/items/$itemId')return (200,item);
      if(r.path==summaryPath){
        await holdSummary?.future;
        expect(r.queryParameters,{'from':from,'to':to});
        if(lateLoss)denied=true;
        if(rotateOnReply) clock = now.add(const Duration(seconds: 280));
        return (200,raw??payload());
      }
      return (404,null);
    });
    dio.httpClientAdapter=adapter;
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});

  Future<(SchoolStockAccess, SchoolStockItem)> select() async {
    final access=await directory.schoolStockAccess(school);
    final selected=(await directory.schoolStockItems(school,access)).items.single;
    return (access,selected);
  }
  Future<List<RecordedStockDaySummary>> read((SchoolStockAccess, SchoolStockItem) selected) =>
      directory.recordedStockSummary(school,selected.$1,selected.$2,from,to,cancel:CancelToken());
  int gets()=>adapter.requests.where((r)=>r.path==summaryPath).length;

  test('known retired item exact past-date summary does not fetch current balance or ledger',()async{
    final selected=await select();
    expect(selected.$2.active,isFalse);
    final rows=await read(selected);
    expect(rows.single.receiptCount,2);
    expect(rows.single.receivedQuantity,9);
    expect(rows.single.usedQuantity,4);
    expect(rows.single.day,DateTime.utc(2026,11,20));
    expect(gets(),1);
    expect(adapter.requests.where((r)=>r.path=='$root/items/$itemId' ||
        r.path.endsWith('/movements')),isEmpty);
    raw={...payload(),'days':[]};
    expect(await read(selected),isEmpty);
    expect(gets(),2);
  });
  test('one-sided receipt and use entries keep exact zero for the other direction', () async {
    final selected = await select();
    raw = {...payload(), 'days': [
      {...day, 'usedCount': 0, 'usedQuantity': 0},
      {...day, 'day': to, 'receiptCount': 0, 'receivedQuantity': 0},
    ]};
    final rows = await read(selected);
    expect(rows.first.receiptCount, 2);
    expect(rows.first.receivedQuantity, 9);
    expect(rows.first.usedCount, 0);
    expect(rows.first.usedQuantity, 0);
    expect(rows.last.receiptCount, 0);
    expect(rows.last.receivedQuantity, 0);
    expect(rows.last.usedCount, 1);
    expect(rows.last.usedQuantity, 4);
    expect(gets(), 1);
  });

  test('same-generation bearer rotation during response denies previous stored counts', () async {
    final selected = await select();
    final generation = session.generation;
    rotateOnReply = true;
    await expectLater(read(selected), failure(DirectoryFailureKind.signInRequired));
    expect(session.generation, generation);
    expect((await session.access()).token, 'access-rotated');
    expect(gets(), 1);
  });

  test('strict canonical date, scope, unit and integer movement counts',()async{
    expect(recordedStockSummaryRange('2026-1-20',to),isNull);
    expect(recordedStockSummaryRange(from,'2026-12-21'),isNull);
    final selected=await select();
    for(final bad in [
      {...payload(),'itemId':schoolId},
      {...payload(),'unitLabel':'boxes'},
      {...payload(),'to':'2026-11-23'},
      {...payload(),'days':[day,day]},
      {...payload(),'days':[{...day,'day':'2026-11-21','actorSubject':'private'}]},
      {...payload(),'days':[{...day,'receiptCount':0}]},
      {...payload(),'days':[{...day,'receivedQuantity':1}]},
      {...payload(),'days':[{...day,'receivedQuantity':9007199254740992}]},
      {...payload(),'days':[{...day,'usedQuantity':0}]},
    ]){
      raw=bad;
      await expectLater(read(selected),failure(DirectoryFailureKind.invalidResponse));
    }
    raw=payload();
    for(final wire in ['duplicate','age','encoding','length']){
      fault=wire;
      await expectLater(read(selected),failure(DirectoryFailureKind.invalidResponse));
    }
  });
  test('current READ authority unique and no late role loss result',()async{
    final selected=await select();
    denied=true;
    await expectLater(read(selected),failure(DirectoryFailureKind.forbidden));
    expect(gets(),0);
    denied=false;duplicateMember=true;
    await expectLater(read(selected),throwsA(isA<DirectoryFailure>()));
    expect(gets(),0);
    duplicateMember=false;lateLoss=true;
    await expectLater(read(selected),failure(DirectoryFailureKind.forbidden));
    expect(gets(),1);
  });
  testWidgets('explicit summary accessible pending, ready and empty at small width; relock clears', (tester) async {
    
    final handle = tester.ensureSemantics();
    try {
    tester.platformDispatcher.textScaleFactorTestValue = 1.45;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.binding.setSurfaceSize(const Size(320, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(ProviderScope(
      overrides: [workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
      child: const EduverseApp(initialLocation: '/workspace'),
    ));
    await tester.pumpAndSettle();

    Future<void> expose(Finder target, [double delta = 110]) async {
      await tester.scrollUntilVisible(target, delta,
        scrollable: find.byType(Scrollable).first, maxScrolls: 60);
      // ensureVisible may change the scroll offset after the last drag frame.
      await tester.pump();
    }
    Future<void> press(String label, {bool settle=true, double delta=110}) async {
      final target = find.text(label);
      await expose(target, delta);
      expect(target.hitTestable(), findsOneWidget);
      await tester.tap(target.hitTestable());
      if (settle) await tester.pumpAndSettle();
    }
    Future<void> pressTile(String label, {double delta=110}) async {
      final title = find.text(label);
      await expose(title, delta);
      final tile = find.ancestor(of: title, matching: find.byType(ListTile));
      expect(tile, findsOneWidget);
      final row = tester.widget<ListTile>(tile);
      expect(row.enabled, isTrue);
      expect(row.onTap, isNotNull);
      await Scrollable.ensureVisible(tester.element(tile), alignment: 0.5);
      await tester.pump();
      expect(tile.hitTestable(), findsOneWidget);
      await tester.tap(tile.hitTestable());
      await tester.pumpAndSettle();
    }
    Finder date(String label) => find.byWidgetPredicate((widget) =>
      widget is TextField && widget.decoration?.labelText == label);
    Future<void> enter(String label, String value, [double delta=110]) async {
      final target = date(label);
      await expose(target, delta);
      await tester.enterText(target, value);
      await tester.pump();
    }
    void live(String label) {
      expect(find.bySemanticsLabel(label), findsWidgets);
      expect(find.ancestor(of: find.text(label), matching:
          find.byWidgetPredicate((w) => w is Semantics && w.properties.liveRegion == true)),
          findsWidgets);
    }

    expect(school.canReadStock, isTrue);
    await press('Oak Grove');
    expect(find.text('School tools · Read only'), findsOneWidget);
    await pressTile('Stock register', delta: 200);
    expect(adapter.requests.where((r) => r.path == '$root/capabilities'), isNotEmpty);
    await press('Browse stock items');
    await pressTile('Synthetic retired item');
    await press('Recorded stock movement summary');
    await enter('From school date', from);
    await enter('To school date', to);
    final hold = holdSummary = Completer<void>();
    await press('Check recorded stock summary', settle:false);
    for (var i=0; i<20 && gets()==0; i++) {
      await tester.pump(const Duration(milliseconds:40));
    }
    expect(gets(), 1);
    final loading = find.byWidgetPredicate((w) => w is LinearProgressIndicator &&
        w.semanticsLabel == 'Checking recorded stock movement summary');
    await expose(loading);
    expect(find.bySemanticsLabel('Checking recorded stock movement summary'), findsWidgets);
    expect(find.text('Recorded stock movement summary ready. Only stored dates are shown.'), findsNothing);
    hold.complete();
    holdSummary = null;
    await tester.pumpAndSettle();
    await expose(find.text('Recorded stock movement summary ready. Only stored dates are shown.'));
    live('Recorded stock movement summary ready. Only stored dates are shown.');
    await enter('From school date', '2026-11-21', -110);
    expect(find.text('Recorded stock movement summary ready. Only stored dates are shown.'), findsNothing);
    await enter('From school date', from, -110);
    raw = {...payload(), 'days': []};
    await press('Check recorded stock summary');
    await expose(find.text('No recorded movements were returned for these dates.'));
    live('No recorded movements were returned for these dates.');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'), findsOneWidget);
    expect(find.text('No recorded movements were returned for these dates.'), findsNothing);
    expect(find.text('Recorded stock movement summary ready. Only stored dates are shown.'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Oak Grove'), findsOneWidget);
    expect(find.text('No recorded movements were returned for these dates.'), findsNothing);
    expect(tester.takeException(), isNull);
    } finally {
      handle.dispose();
    }
  });

}
