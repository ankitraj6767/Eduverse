import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState,Scrollable,TextField;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _base='/api/v1/schools/$schoolId/calendar-events';
const _event='54caec5b-72c1-4249-b03a-890a4c9ba566';
const _year='54caec5b-72c1-4249-b03a-890a4c9ba567';
const _class='54caec5b-72c1-4249-b03a-890a4c9ba568';
const _point='$_base/$_event';
const _row={'id':_event,'yearId':_year,'classId':_class,'title':'Synthetic class event',
  'kind':'EVENT','startsOn':'2028-02-01','endsOn':'2028-02-02','state':'DRAFT','revision':0,
  'yearLabel':'Synthetic year','classLabel':'Synthetic class','section':'A'};
final _staff={...allowedSchool,'permissions':['calendar.read']};
final _school=SchoolMembership.fromJson(_staff);
final _month=SchoolCalendarRange.tryFromAnchor('2028-02-01',SchoolCalendarWindow.month)!;

void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter adapter;
  late DateTime clock;
  late bool allowed,lateLoss,duplicate,rotate,managerOnly;
  late int status;
  late Map<String,Object?> listRow,pointRow;
  String? wireFault;
  setUp(()async{
    clock=now;allowed=true;lateLoss=false;duplicate=false;rotate=false;managerOnly=false;status=200;
    listRow={..._row};pointRow={..._row};wireFault=null;
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),
      MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    directory=SchoolDirectory(dio,session);
    adapter=DirectoryAdapter((r){
      expect(r.method,'GET');expect(r.followRedirects,isFalse);
      if(r.path=='/api/v1/me/schools') {
        return (200,[!allowed?{..._staff,'permissions':[]}:managerOnly?{..._staff,'permissions':['calendar.manage']}:_staff,if(duplicate)_staff]);
      }
      if(r.path==_base) {
        expect(r.queryParameters,{'from':'2028-02-01','to':'2028-02-29','limit':25});
        return (200,[listRow]);
      }
      if(r.path==_point) {
        expect(r.queryParameters,isEmpty);
        expect(r.headers['Authorization'],'Bearer access-initial');
        if(lateLoss) allowed=false;
        if(rotate) clock=now.add(const Duration(seconds:280));
        return status==200?(200,pointRow):(status,null);
      }
      throw StateError('Unexpected discovery or write');
    });
    dio.httpClientAdapter=adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control','no-store');
      if(r.requestOptions.path==_point) {
        if(wireFault=='age')r.headers.set('Age','2');
        if(wireFault=='coding')r.headers.set('Content-Encoding','br');
        if(wireFault=='length')r.headers.set('Content-Length','1');
        if(wireFault=='duplicate')r.headers.set('Cache-Control',['no-store','no-store']);
      }
      h.next(r);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){dio.close(force:true);session.dispose();});
  Future<StaffCalendarRegisterItem> select()async =>
    (await directory.staffCalendarMonth(_school,_month,cancel:CancelToken())).events.single;
  Future<StaffCalendarEventObservation> check(StaffCalendarRegisterItem item)=>
    directory.checkStaffCalendarEvent(_school,item,cancel:CancelToken());
  int points()=>adapter.requests.where((r)=>r.path==_point).length;

  test('one known selected staff event exact GET no page scan or automatic point',()async{
    final item=await select();expect(points(),0);
    expect(directory.canCheckStaffCalendarEvent(_school,item),isTrue);
    final observed=await check(item);
    expect(observed.title,'Synthetic class event');expect(observed.yearLabel,'Synthetic year');
    expect(observed.classLabel,'Synthetic class');expect(observed.section,'A');
    expect(observed.state,StaffCalendarRegisterState.draft);expect(observed.revision,0);
    managerOnly=true;
    expect((await check(item)).revision,0); // existing alternate current management permission
    expect(points(),2);expect(adapter.requests.where((r)=>r.path==_base),hasLength(1));
  });
  test('published school-wide and cancelled closure exact staff history are read only',()async{
    listRow={..._row,'classId':null,'classLabel':null,'section':null,'state':'PUBLISHED','revision':1};
    pointRow={...listRow};
    final item=await select();
    final published=await check(item);
    expect(published.classLabel,isNull);expect(published.section,isNull);
    expect(published.state,StaffCalendarRegisterState.published);
    listRow={..._row,'kind':'CLOSURE','state':'CANCELLED','revision':2};
    pointRow={...listRow};
    final cancelled=await check(await select());
    expect(cancelled.kind,PublishedCalendarKind.closure);
    expect(cancelled.state,StaffCalendarRegisterState.cancelled);
    expect(points(),2);
  });
  test('ordinary tolerant list is unchanged but surplus or incomplete rows do not become point choices',()async{
    listRow={..._row,'sentinel':'not a native point field'};
    final item=await select();expect(item.title,'Synthetic class event');
    expect(directory.canCheckStaffCalendarEvent(_school,item),isFalse);
    await expectLater(check(item),throwsA(isA<DirectoryFailure>()));
    listRow={..._row}..remove('revision');
    final incomplete=await select();
    expect(directory.canCheckStaffCalendarEvent(_school,incomplete),isFalse);
    expect(points(),0);
  });
  test('exact state, revision, scope, labels, date and audience drift return no stale point',()async{
    final item=await select();
    for(final bad in [
      {..._row,'state':'PUBLISHED','revision':1},
      {..._row,'id':_class},{..._row,'yearLabel':'Changed year'},
      {..._row,'classId':null},{..._row,'startsOn':'2028-02-03'},
      {..._row,'surplus':'private'},
    ]) {
      pointRow=bad;
      await expectLater(check(item),throwsA(isA<DirectoryFailure>()));
    }
    pointRow={..._row};
    for(final fault in ['age','coding','length','duplicate']){
      wireFault=fault;
      await expectLater(check(item),throwsA(isA<DirectoryFailure>()));
    }
  });
  test('unknown absence, current grant loss and duplicate membership never produce empty proof',()async{
    final item=await select();
    duplicate=true;
    await expectLater(check(item),throwsA(isA<DirectoryFailure>()));expect(points(),0);
    duplicate=false;allowed=false;
    await expectLater(check(item),throwsA(isA<DirectoryFailure>()));expect(points(),0);
    allowed=true;status=404;
    await expectLater(check(item),throwsA(isA<DirectoryFailure>()));expect(points(),1);
    status=200;lateLoss=true;
    await expectLater(check(item),throwsA(isA<DirectoryFailure>()));expect(points(),2);
  });
  test('same-generation bearer rotation and relock withhold prior selection',()async{
    final item=await select();rotate=true;
    await expectLater(check(item),throwsA(isA<DirectoryFailure>()));expect(points(),1);
    final epoch=session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch,revalidate:false);
    expect(directory.canCheckStaffCalendarEvent(_school,item),isFalse);
    await expectLater(check(item),throwsA(isA<DirectoryFailure>()));expect(points(),1);
  });

  testWidgets('staff month selects exact known record, explicit GET, stale hides detail and relock clears',(tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    Future<void> tap(String label,String expected,{double step=140}) async {
      final target=find.text(label);
      if(target.hitTestable().evaluate().isEmpty) {
        await tester.scrollUntilVisible(target.hitTestable(),step,scrollable:find.byType(Scrollable).first);
        await tester.pump();
      }
      expect(target.hitTestable(),findsOneWidget);
      await tester.runAsync(()async{await tester.tap(target.hitTestable());});
      for(var i=0;i<100;i++){
        await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
        await tester.pump(const Duration(milliseconds:10));
        if(find.text(expected).evaluate().isNotEmpty) {
          break;
        }
      }
      expect(find.text(expected),findsOneWidget);
    }
    // School tools uses a lazy list: the calendar tile is deliberately
    // materialized by the next bounded scroll, not by waiting for it to build.
    await tap('Oak Grove','School tools · Read only');
    await tap('School calendar','Staff calendar register');
    await tap('Staff calendar register','Show staff calendar month');
    await tester.enterText(find.byType(TextField),'2028-02');
    await tap('Show staff calendar month','Synthetic class event');
    expect(points(),0);
    expect(find.text('Academic year: Synthetic year'),findsNothing);
    expect(find.text(_event),findsNothing);
    await tap('Open exact staff calendar record','Check this exact staff calendar record');
    expect(points(),0);
    expect(find.text('Academic year: Synthetic year'),findsNothing);
    await tap('Check this exact staff calendar record','Recorded Draft · Revision 0');
    expect(points(),1);
    expect(find.text('Synthetic class · Section A'),findsOneWidget);
    expect(find.text('Academic year: Synthetic year'),findsOneWidget);
    expect(find.text(_event),findsNothing);
    pointRow={..._row,'state':'PUBLISHED','revision':1};
    const failed='This exact record could not be verified or has changed. No current details are shown. Return to refresh the staff calendar month.';
    await tap('Check this exact staff calendar record',failed,step:-140);
    expect(points(),2);
    expect(find.text('Recorded Draft · Revision 0'),findsNothing);
    expect(find.text('Academic year: Synthetic year'),findsNothing);
    expect(find.text('Recorded Published · Revision 1'),findsNothing);
    await tap('Return to staff calendar month','Synthetic class event',step:-140);
    expect(find.text(failed),findsNothing);
    expect(adapter.requests.where((r)=>r.path==_base),hasLength(2));
    pointRow={..._row};
    await tap('Open exact staff calendar record','Check this exact staff calendar record');
    await tap('Check this exact staff calendar record','Recorded Draft · Revision 0');
    expect(points(),3);
    final lease=(await tester.runAsync(()=>session.access()))!;
    await tester.runAsync(()=>session.access(rejected:lease));
    await tester.pumpAndSettle();
    expect(find.text('Recorded Draft · Revision 0'),findsNothing);
    expect(find.text('Academic year: Synthetic year'),findsNothing);
    expect(points(),3);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);
    expect(find.text('Recorded Draft · Revision 0'),findsNothing);
    expect(adapter.requests.every((r)=>r.method=='GET'),isTrue);
  });
}
