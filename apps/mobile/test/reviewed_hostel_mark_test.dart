import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable;

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/hostel';
const _inventory = '$_root/inventory-capabilities';
const _buildings = '$_root/buildings';
const _main = 'Synthetic West building';
const _roomName = 'Synthetic loft';
const _zone = 'Asia/Kolkata';
const _memberPermissions = ['hostel.inventory.read', 'hostel.attendance.read','hostel.attendance.manage'];
final _member = {...activeMember, 'permissions': _memberPermissions};
String _buildingId(int n) =>
    '001b72aa-7f51-4af3-9de7-${n.toString().padLeft(12, '0')}';
String _roomId(int n) =>
    '0149c6fb-df57-44e6-a15e-${n.toString().padLeft(12, '0')}';
String _allocationId(int n) =>
    '0269c6fb-df57-44e6-a15e-${n.toString().padLeft(12, '0')}';
String _markId(int n) =>
    '0359c6fb-df57-44e6-a15e-${n.toString().padLeft(12, '0')}';
final _rooms = '$_buildings/${_buildingId(1)}/rooms';
final _exact = '$_rooms/${_roomId(1)}';
final _history = '$_exact/attendance';
final _cap = '$_history/capabilities';
final _roster = '$_history/roster';
final _today = DateTime.utc(2028, 3, 30);

Map<String, Object?> _building(int n) => {
  'id': _buildingId(n),
  'code': 'BLDG-$n',
  'label': n == 1 ? _main : 'Synthetic extra building $n',
  'active': true,
  'revision': 0,
};
Map<String, Object?> _room(int n) => {
  'id': _roomId(n),
  'buildingId': _buildingId(1),
  'code': 'ROOM-$n',
  'label': n == 1 ? _roomName : 'Synthetic extra room $n',
  'floorLabel': 'Level 1',
  'capacity': 30,
  'active': true,
  'revision': 0,
};
Map<String, Object?> _window({
  bool read = true,
  bool rollover = false,
  String timezone = _zone,
}) => {
  'canRead': read,
  'canManage': true,
  'schoolToday': rollover ? '2028-03-31' : '2028-03-30',
  'earliestDay': rollover ? '2028-03-01' : '2028-02-29',
  'timezone': timezone,
};
Map<String, Object?> _bed(int n, String status) => {
  'allocationId': _allocationId(n),
  'bedCode': 'BED-$n',
  'status': status,
};

Map<String, Object?> _mark(int n, String day, {String status = 'PRESENT'}) => {
  ..._bed(n, status),
  'id': _markId(n),
  'attendanceDay': day,
  'recordedAt': '2028-02-28T20:10:00Z',
};

(int, Object?) _standard(RequestOptions req) => switch (req.path) {
  membershipPath => (200, [_member]),
  _inventory => (200, {'canRead': true, 'canManage': false}),
  _buildings => (200, [_building(1), _building(2)]),
  _ when req.path == _rooms => (200, [_room(1), _room(2)]),
  _ when req.path == _exact => (200, _room(1)),
  _ when req.path == _cap => (200, _window()),
  _ when req.path == _roster => (
    200,
    [_bed(1, 'MARKED_ELSEWHERE'), _bed(2, 'UNMARKED')],
  ),
  _ when req.path == _history => (
    200,
    [_mark(1, req.queryParameters['day']!.toString())],
  ),
  _ => (404, null),
};


final _write='$_history/allocations/${_allocationId(2)}';
final _verify='$_write/recorded-operation';
const _status='PRESENT';

class _Fixture {
  bool manage=true,capManage=true,midnight=false,transferred=false,already=false;
  bool loseAuthority=false,lost=false,wrongReceipt=false,wrongHistory=false,recorded=false;
  bool matchOperation=true;
  int writeStatus=201;
  Completer<(int,Object?)>? hold;
  Map<String,Object?>? original;
  Map<String,Object?> get receipt=>{'id':wrongReceipt?_markId(99):_markId(2),
    'attendanceDay':'2028-03-30'};
  late final adapter=DirectoryAdapter((r){
    if(r.path==membershipPath) {
      return(200,[{..._member,'permissions':[
        for(final grant in _memberPermissions)if(manage || grant!='hostel.attendance.manage')grant,
      ]}]);
    }
    if(r.path==_cap)return(200,{..._window(rollover:midnight),'canManage':capManage});
    if(r.path==_roster){
      if(r.queryParameters['limit']==1){
        return(200,transferred?[]:[_bed(2,already?'MARKED_ELSEWHERE':recorded?_status:'UNMARKED')]);
      }
      return(200,[_bed(1,'MARKED_ELSEWHERE'),_bed(2,recorded?_status:'UNMARKED')]);
    }
    if(r.path==_write && r.method=='PUT'){
      final data=r.data;
      final body=data is String?jsonDecode(data) as Map<String,Object?>:data as Map<String,Object?>;
      expect(body.keys.toSet(),{'expectedDay','operationId','status'});
      expect(body['expectedDay'],'2028-03-30');
      expect(body['status'],_status);
      expect(body['operationId'],matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
      original=body;recorded=true;
      if(loseAuthority)manage=false;
      if(hold!=null)return hold!.future;
      return lost?(503,null):(writeStatus,receipt);
    }
    if(r.path==_verify && r.method=='POST'){
      final data=r.data;
      expect(data is String?jsonDecode(data):data,original);
      return matchOperation?(200,{'id':_markId(2),'attendanceDay':'2028-03-30'}):(404,null);
    }
    if(r.path==_history && r.queryParameters['limit']==1){
      expect(r.queryParameters['day'],'2028-03-30');
      return(200,[{..._mark(2,'2028-03-30'),
        'recordedAt':'2028-03-30T10:30:00+05:30',if(wrongHistory)'id':_markId(99)}]);
    }
    return _standard(r);
  });
  List<RequestOptions> get writes=>adapter.requests.where((r)=>r.method=='PUT').toList();
  List<RequestOptions> get checks=>adapter.requests.where((r)=>r.path==_verify).toList();
}

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late _Fixture fixture;
  final school=SchoolMembership.fromJson(_member);
  setUp((){
    fixture=_Fixture();
    session=WorkspaceSession(FakeAuth(),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'))..httpClientAdapter=fixture.adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control','no-store');handler.next(response);
    }));
    directory=SchoolDirectory(dio,session);
  });
  tearDown((){dio.close(force:true);session.dispose();});

  Future<void> login()async{await session.restore();await session.signIn();}
  Future<StaffHostelAttendancePage> page()async{
    final buildings=await directory.staffHostelBuildings(school);
    final rooms=await directory.staffHostelRooms(school,buildings.rows.first);
    return directory.staffHostelAttendance(school,rooms.rows.first);
  }
  Future<ReviewedHostelMark> review(StaffHostelAttendancePage page)=>
      directory.reviewHostelMark(school,page,page.entries.last,
        StaffHostelRollCallStatus.present,cancel:CancelToken());
  Future<ReviewedHostelMarkOutcome> send(ReviewedHostelMark value)=>
      directory.recordReviewedHostelMark(school,value,cancel:CancelToken());
  Future<void> tap(WidgetTester tester,String label,{bool settle=true})async{
    final target=find.text(label).hitTestable();
    await tester.scrollUntilVisible(target,150,scrollable:find.byType(Scrollable).first);
    await tester.tap(target);
    if(settle)await tester.pumpAndSettle();
  }
  Future<void> open(WidgetTester tester)async{
    await login();await tester.pumpWidget(ProviderScope(
      overrides:[workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
      child:const EduverseApp(initialLocation:'/workspace'),
    ));
    await tester.pumpAndSettle();await tester.tap(find.text('Oak Grove'));await tester.pumpAndSettle();
    await tap(tester,'Hostel roll call');await tap(tester,_main);await tap(tester,_roomName);
    await tap(tester,'Today’s roll call');await tap(tester,'Bed BED-2');
  }


  test('exact known unmarked bed and one immutable PUT, read-only operation plus history',()async{
    await login();final roster=await page();
    final start=fixture.adapter.requests.length;
    final value=await review(roster);
    expect(value.bedCode,'BED-2');expect(value.day,_today);
    expect(value.timezone,_zone);expect(fixture.writes,isEmpty);
    expect(await send(value),ReviewedHostelMarkOutcome.recorded);
    expect(fixture.writes,hasLength(1));expect(fixture.checks,hasLength(1));
    expect(fixture.checks.single.method,'POST');
    expect(fixture.adapter.requests.skip(start).where((r)=>r.path==_roster)
        .every((r)=>r.queryParameters['limit']==1),isTrue);
    expect(fixture.adapter.requests.skip(start).where((r)=>r.path==_history),hasLength(1));
    expect(await send(value),ReviewedHostelMarkOutcome.notSent);
    expect(fixture.writes,hasLength(1));
  });

  for(final fault in ['transfer','marked','midnight','role','capability']){
    test('stale $fault stops before mark',()async{
      await login();final roster=await page();final value=await review(roster);
      switch(fault){
        case 'transfer':fixture.transferred=true;
        case 'marked':fixture.already=true;
        case 'midnight':fixture.midnight=true;
        case 'role':fixture.manage=false;
        case 'capability':fixture.capManage=false;
      }
      expect(await send(value),ReviewedHostelMarkOutcome.notSent);
      expect(fixture.writes,isEmpty);expect(fixture.checks,isEmpty);
    });
  }

  for(final fault in ['lost','200','wrong-receipt','wrong-history','late-role']){
    test('uncertain $fault permits only original read-only operation check, never retry PUT',()async{
      await login();final roster=await page();final value=await review(roster);
      switch(fault){
        case 'lost':fixture.lost=true;
        case '200':fixture.writeStatus=200;
        case 'wrong-receipt':fixture.wrongReceipt=true;
        case 'wrong-history':fixture.wrongHistory=true;
        case 'late-role':fixture.loseAuthority=true;
      }
      expect(await send(value),ReviewedHostelMarkOutcome.uncertain);
      expect(fixture.writes,hasLength(1));
      expect(await send(value),ReviewedHostelMarkOutcome.notSent);
      fixture.manage=true;fixture.wrongHistory=false;fixture.wrongReceipt=false;
      await expectLater(review(roster),throwsA(isA<DirectoryFailure>()));
      expect(await directory.checkReviewedHostelMark(school,value,cancel:CancelToken()),
          ReviewedHostelMarkOutcome.observed);
      expect(fixture.writes,hasLength(1));
      expect(fixture.checks.every((r)=>r.method=='POST'),isTrue);
    });
  }

  testWidgets('explicit bed/status review; lost response exposes only read-only original check',(tester)async{
    fixture.lost=true;await open(tester);
    await tap(tester,'Review present mark');
    expect(fixture.writes,isEmpty);
    await tap(tester,'Confirm this exact hostel mark');
    expect(find.textContaining('The recorded mark could not be confirmed.'),findsOneWidget);
    expect(find.text('Confirm this exact hostel mark'),findsNothing);
    expect(fixture.writes,hasLength(1));expect(fixture.checks,isEmpty);
    await tap(tester,'Check original recorded operation (read-only)');
    expect(find.text('Original recorded operation and historical mark verified.'),findsOneWidget);
    expect(fixture.writes,hasLength(1));expect(fixture.checks,hasLength(1));
    expect(find.text(_allocationId(2),skipOffstage:false),findsNothing);
    expect(tester.takeException(),isNull);
  });

  testWidgets('lock cancels pending mark; late completion does not paint or auto resend',(tester)async{
    fixture.hold=Completer<(int,Object?)>();await open(tester);
    await tap(tester,'Review present mark');
    await tap(tester,'Confirm this exact hostel mark',settle:false);
    for(var i=0;i<40 && fixture.writes.isEmpty;i++){
      await tester.pump(const Duration(milliseconds:25));
    }
    final request=fixture.writes.single;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();expect(request.cancelToken?.isCancelled,isTrue);
    fixture.hold!.complete((201,fixture.receipt));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Exact hostel attendance mark recorded.'),findsNothing);
    expect(fixture.writes,hasLength(1));expect(fixture.checks,isEmpty);
    expect(tester.takeException(),isNull);
  });
}
