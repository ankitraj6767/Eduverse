import 'package:dio/dio.dart';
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
  Map<String,Object?>? raw;
  setUp(()async{
    denied=false;lateLoss=false;duplicateMember=false;fault=null;raw=null;rotateOnReply=false;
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
    adapter=DirectoryAdapter((r){
      expect(r.method,'GET');
      if(r.path==membershipPath){
        return (200,[denied?{...activeMember,'permissions':['inventory.stock.manage']}:member,
          if(duplicateMember) member]);
      }
      if(r.path=='$root/capabilities')return (200,{'canRead':!denied,'canManage':false});
      if(r.path=='$root/items')return (200,[item]);
      if(r.path==summaryPath){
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
}
