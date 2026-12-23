import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState,Scrollable,TextField;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstYear,yearsPath;
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _grants=['academics.read','academics.manage'];
final _member={...allowedSchool,'permissions':_grants};
final _school=SchoolMembership.fromJson(_member);
const _base=yearsPath,_review='$_base/creation-review',_observation='$_base/creation-observation';
const _year='dd252db6-aa55-4fca-8431-33ac5a41c53a';
const _label='Synthetic Year',_start='2028-02-29',_end='2028-02-29';
const _intent={'schoolId':schoolId,'label':_label,'startsOn':_start,'endsOn':_end,'observation':'UNUSED_AT_REVIEW'};
const _record={'id':_year,'label':_label,'startsOn':_start,'endsOn':_end};

void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter adapter;
  late DateTime clock;
  late bool granted,occupied,lost,recorded,rotate,lateLoss,duplicate;
  late int reviewStatus,receiptStatus,observeStatus;
  late Object reviewWire,receiptWire,observeWire;
  String? fault;
  setUp(()async{
    clock=now;granted=true;occupied=false;lost=false;recorded=false;rotate=false;lateLoss=false;duplicate=false;
    reviewStatus=200;receiptStatus=201;observeStatus=200;
    reviewWire=_intent;receiptWire=_record;observeWire=_record;fault=null;
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    directory=SchoolDirectory(dio,session);
    adapter=DirectoryAdapter((r){
      if(r.path=='/api/v1/me/schools'){
        return (200,[granted?_member:{..._member,'permissions':['academics.read']},if(duplicate)_member]);
      }
      if(r.path==_base&&r.method=='GET')return (200,[firstYear,if(recorded)_record]);
      expect(r.method,'POST');expect(r.queryParameters,isEmpty);expect(r.followRedirects,isFalse);
      expect(r.headers['Authorization'],'Bearer access-initial');
      if(r.path==_review){
        expect(r.data,anyOf({'label':' Synthetic Year ','startsOn':_start,'endsOn':_end},
          {'label':_label,'startsOn':_start,'endsOn':_end}));
        if(rotate)clock=now.add(const Duration(seconds:280));
        return occupied?(409,null):(reviewStatus,reviewWire);
      }
      expect(r.data,{'label':_label,'startsOn':_start,'endsOn':_end});
      if(r.path==_base){
        recorded=true;
        if(lateLoss)granted=false;
        return lost?(503,null):(receiptStatus,receiptWire);
      }
      if(r.path==_observation)return !recorded?(404,null):(observeStatus,observeStatus==200?observeWire:null);
      throw StateError('Unexpected discovery or write');
    });
    dio.httpClientAdapter=adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control','no-store');
      if(response.requestOptions.path==_review||response.requestOptions.path==_observation){
        if(fault=='age')response.headers.set('Age','2');
        if(fault=='coding')response.headers.set('Content-Encoding','br');
        if(fault=='length')response.headers.set('Content-Length','1');
        if(fault=='duplicate')response.headers.set('Cache-Control',['no-store','no-store']);
      }
      handler.next(response);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){dio.close(force:true);session.dispose();});
  ReviewedYearCreationProposal proposal()=>ReviewedYearCreationProposal.prepare(_school,' Synthetic Year ',_start,_end)!;
  Future<ReviewedYearCreation> review(ReviewedYearCreationProposal p)=>directory.reviewManualYearCreation(_school,p,cancel:CancelToken());
  Future<ReviewedYearCreationOutcome> send(ReviewedYearCreation p)=>directory.confirmManualYearCreation(_school,p,cancel:CancelToken());
  Future<ReviewedYearCreationOutcome> check(ReviewedYearCreation p)=>directory.checkManualYearCreation(_school,p,cancel:CancelToken());
  int count(String path)=>adapter.requests.where((r)=>r.path==path).length;

  test('explicit one-day leap year dates, canonical review, one POST201 then exact label/date observation',()async{
    final p=proposal();expect(count(_base),0);expect(count(_review),0);
    final a=await review(p),b=await review(p);
    expect(a.label,_label);expect(a.startsOn,_start);expect(a.endsOn,_end);
    expect(count(_base),0);expect(count(_observation),0);
    expect(await send(a),ReviewedYearCreationOutcome.recorded);
    expect(count(_review),3);expect(count(_base),1);expect(count(_observation),1);
    expect(await send(a),ReviewedYearCreationOutcome.notSent);
    expect(await send(b),ReviewedYearCreationOutcome.notSent);
    expect(count(_base),1);
  });
  test('native inclusive date bounds and Java strip; no default/current year or overlap inference',(){
    ReviewedYearCreationProposal? p(String label,String start,String end)=>
      ReviewedYearCreationProposal.prepare(_school,label,start,end);
    expect(p('Year','1900-01-01','9999-12-31'),isNotNull);
    expect(p('Year','2028-01-01','2028-12-31'),isNotNull);
    expect(p('Other','2028-01-01','2028-12-31'),isNotNull);
    expect(p('Year','2028-02-29','2028-02-29'),isNotNull);
    expect(p('  ','2028-01-01','2028-12-31'),isNull);
    expect(p('bad\u0000',_start,_end),isNull);
    expect(p(String.fromCharCode(0xd800),_start,_end),isNull);
    expect(p(List.filled(101,'a').join(),_start,_end),isNull);
    for(final bad in ['', '1899-12-31','10000-01-01','2027-02-29','2028-2-29','2028-02-30','2028-02-29\n']){
      expect(p('Year',bad,_end),isNull);
    }
    expect(p('Year','2028-03-01',_end),isNull);
    expect(count(_base),0);expect(count(_review),0);
  });
  test('generic absence or occupied label and wrong native canonical review never authorize write',()async{
    final p=proposal();
    for(final status in [404,403,409]){
      reviewStatus=status;await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    }
    reviewStatus=200;
    for(final bad in [
      {..._intent,'schoolId':_year},{..._intent,'label':'Other'},
      {..._intent,'startsOn':'2028-02-28'},{..._intent,'endsOn':'2028-03-01'},
      {..._intent,'observation':'RESERVED'},{..._intent,'extra':true},
    ]){
      reviewWire=bad;await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    }
    reviewWire=_intent;
    for(final bad in ['age','coding','length','duplicate']){
      fault=bad;await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    }
    fault=null;
    final a=await review(p);occupied=true;
    expect(await send(a),ReviewedYearCreationOutcome.notSent);
    expect(count(_base),0);expect(count(_observation),0);
  });
  test('lost response, exact read-only noncausal observation; same label with different dates cannot resend',()async{
    final p=proposal(),a=await review(p),b=await review(p);
    lost=true;expect(await send(a),ReviewedYearCreationOutcome.uncertain);
    expect(count(_base),1);expect(count(_observation),0);
    expect(await send(b),ReviewedYearCreationOutcome.notSent);
    expect(await send(a),ReviewedYearCreationOutcome.notSent);
    final changed=ReviewedYearCreationProposal.prepare(_school,_label,'2028-01-01','2028-12-31')!;
    await expectLater(review(changed),throwsA(isA<DirectoryFailure>()));
    observeStatus=404;expect(await check(a),ReviewedYearCreationOutcome.uncertain);
    observeStatus=409;expect(await check(a),ReviewedYearCreationOutcome.uncertain);
    observeStatus=200;observeWire={..._record,'endsOn':'2028-03-01'};
    expect(await check(a),ReviewedYearCreationOutcome.uncertain);
    observeWire=_record;expect(await check(a),ReviewedYearCreationOutcome.observed);
    expect(count(_observation),4);expect(count(_base),1);
    await expectLater(review(changed),throwsA(isA<DirectoryFailure>()));
  });
  test('receipt id contradiction with exact observed stored year never reports verified create',()async{
    final a=await review(proposal());receiptWire={..._record,'id':schoolId};
    expect(await send(a),ReviewedYearCreationOutcome.uncertain);
    expect(count(_base),1);expect(count(_observation),1);
    expect(await check(a),ReviewedYearCreationOutcome.observed);
    expect(count(_base),1);
  });
  test('school selection exact, duplicate membership and current grant loss fail before review',()async{
    final p=proposal();
    final other=SchoolMembership.fromJson({..._member,'id':_year,'slug':'other-school'});
    await expectLater(directory.reviewManualYearCreation(other,p,cancel:CancelToken()),throwsA(isA<DirectoryFailure>()));
    granted=false;await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    granted=true;duplicate=true;await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    duplicate=false;expect(count(_review),0);
    final a=await review(p);lateLoss=true;
    expect(await send(a),ReviewedYearCreationOutcome.uncertain);expect(count(_base),1);
    expect(await check(a),ReviewedYearCreationOutcome.uncertain);expect(count(_observation),0);
    final epoch=session.suspendProtectedReads();await session.resumeProtectedReads(epoch,revalidate:false);
    expect(await send(a),ReviewedYearCreationOutcome.notSent);expect(count(_base),1);
  });
  test('same-generation bearer rotation during renewed native review prevents create',()async{
    final a=await review(proposal());rotate=true;
    expect(await send(a),ReviewedYearCreationOutcome.notSent);
    expect(count(_base),0);expect(count(_observation),0);
  });

  testWidgets('explicit year picker opens blank creation review, confirms one exact year, then returns for a fresh read',(tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    int writes()=>adapter.requests.where((r)=>r.path==_base&&r.method=='POST').length;
    int yearReads()=>adapter.requests.where((r)=>r.path==_base&&r.method=='GET').length;
    Future<void> tap(String label,String expected,{bool scrollExpected=false})async{
      final target=find.text(label).hitTestable();
      if(target.evaluate().isEmpty){
        await tester.scrollUntilVisible(target,140,scrollable:find.byType(Scrollable).first,maxScrolls:20);
        await tester.pump();
      }
      expect(target,findsOneWidget);
      await tester.runAsync(()async{await tester.tap(target);});
      for(var i=0;i<100;i++){
        await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
        await tester.pump(const Duration(milliseconds:10));
        if(find.text(expected).evaluate().isNotEmpty){break;}
      }
      if(scrollExpected&&find.text(expected).hitTestable().evaluate().isEmpty){
        await tester.scrollUntilVisible(find.text(expected).hitTestable(),140,
          scrollable:find.byType(Scrollable).first,maxScrolls:20);
        await tester.pump();
      }
      expect(scrollExpected?find.text(expected).hitTestable():find.text(expected),findsOneWidget);
    }
    Future<void> enter(String label,String value)async{
      final field=find.widgetWithText(TextField,label);
      if(field.hitTestable().evaluate().isEmpty){
        await tester.scrollUntilVisible(field.hitTestable(),140,scrollable:find.byType(Scrollable).first,maxScrolls:20);
        await tester.pump();
      }
      expect(field.hitTestable(),findsOneWidget);
      expect(tester.widget<TextField>(field).controller!.text,isEmpty);
      await tester.enterText(field,value);await tester.pump();
    }
    await tap('Oak Grove','School tools · Read only');
    expect(yearReads(),0);expect(count(_review),0);expect(writes(),0);
    await tap('Academic years and classes','Academic years');
    expect(yearReads(),1);expect(count(_review),0);expect(writes(),0);
    await tap('Review creation of a new academic year','Review creation of one academic year');
    expect(yearReads(),1);expect(count(_review),0);expect(writes(),0);
    await enter('New academic year label',' Synthetic Year ');
    await enter('Start date YYYY-MM-DD',_start);
    await enter('End date YYYY-MM-DD',_end);
    await tap('Request exact academic-year creation review','Exact reviewed academic year');
    expect(find.text('Year label: $_label'),findsOneWidget);
    expect(find.text('Start date: $_start'),findsOneWidget);
    expect(find.text('End date: $_end'),findsOneWidget);
    expect(count(_review),1);expect(writes(),0);expect(count(_observation),0);
    await tap('I confirm creating this exact normalized year label and dates once.','Confirm exact academic-year creation',scrollExpected:true);
    await tap('Confirm exact academic-year creation','The exact new academic year and dates were recorded and verified. This does not establish an active year, enrollment or rollover.');
    expect(writes(),1);expect(count(_review),2);expect(count(_observation),1);
    await tap('Return to school tools','School tools · Read only');
    expect(yearReads(),1);expect(find.text(_label),findsNothing);
    await tap('Academic years and classes','Academic years');
    await tester.scrollUntilVisible(find.text(_label).hitTestable(),140,
      scrollable:find.byType(Scrollable).first,maxScrolls:20);
    expect(find.text(_label).hitTestable(),findsOneWidget);
    expect(yearReads(),2);expect(writes(),1);expect(find.text(_year),findsNothing);
    expect(adapter.requests.where((r)=>r.path.contains('/classes')),isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);expect(find.text(_label),findsNothing);
    expect(writes(),1);
  });
}
