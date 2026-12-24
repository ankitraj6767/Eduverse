import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState,Scrollable,TextField;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstId,firstYear,firstClass,firstClassesPath,yearsPath,secondId,secondYear;
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _grants=['academics.read','academics.manage'];
final _member={...allowedSchool,'permissions':_grants};
final _school=SchoolMembership.fromJson(_member);
const _base='$yearsPath/$firstId/terms',_review='$_base/creation-review',_observation='$_base/creation-observation';
const _term='dd252db6-aa55-4fca-8431-33ac5a41c53a';
const _label='Synthetic Term',_start='2028-02-29',_end='2028-02-29';
const _intent={'schoolId':schoolId,'yearId':firstId,'label':_label,'startsOn':_start,'endsOn':_end,'observation':'UNUSED_AT_REVIEW'};
const _record={'id':_term,'label':_label,'startsOn':_start,'endsOn':_end};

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
      if(r.path==yearsPath)return (200,[firstYear]);
      if(r.path==firstClassesPath)return (200,[firstClass]);
      if(r.path==_base&&r.method=='GET'){
        return (200,[
          {'id':'dd252db6-aa55-4fca-8431-33ac5a41c53b','label':'Existing term','startsOn':_start,'endsOn':'2028-03-01'},
          if(recorded)_record,
        ]);
      }
      expect(r.method,'POST');expect(r.queryParameters,isEmpty);expect(r.followRedirects,isFalse);
      expect(r.headers['Authorization'],'Bearer access-initial');
      if(r.path==_review){
        expect(r.data,anyOf({'label':' Synthetic Term ','startsOn':_start,'endsOn':_end},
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
  Future<AcademicYear> year()async=>(await directory.academicYears(_school)).single;
  ReviewedTermCreationProposal proposal(AcademicYear y)=>ReviewedTermCreationProposal.prepare(_school,y,' Synthetic Term ',_start,_end)!;
  Future<ReviewedTermCreation> review(ReviewedTermCreationProposal p)=>directory.reviewManualTermCreation(_school,p,cancel:CancelToken());
  Future<ReviewedTermCreationOutcome> send(ReviewedTermCreation p)=>directory.confirmManualTermCreation(_school,p,cancel:CancelToken());
  Future<ReviewedTermCreationOutcome> check(ReviewedTermCreation p)=>directory.checkManualTermCreation(_school,p,cancel:CancelToken());
  int count(String path)=>adapter.requests.where((r)=>r.path==path).length;

  test('explicit one-day leap selected-year dates, canonical review, one POST201 then exact label/date observation',()async{
    final p=proposal(await year());expect(count(_base),0);expect(count(_review),0);
    final a=await review(p),b=await review(p);
    expect(a.label,_label);expect(a.startsOn,_start);expect(a.endsOn,_end);
    expect(count(_base),0);expect(count(_observation),0);
    expect(await send(a),ReviewedTermCreationOutcome.recorded);
    expect(count(_review),3);expect(count(_base),1);expect(count(_observation),1);
    expect(await send(a),ReviewedTermCreationOutcome.notSent);
    expect(await send(b),ReviewedTermCreationOutcome.notSent);
    expect(count(_base),1);
  });
  test('native selected-year inclusive date bounds and Java strip; no default dates or overlap inference',()async{
    final y=await year();
    ReviewedTermCreationProposal? p(String label,String start,String end)=>
      ReviewedTermCreationProposal.prepare(_school,y,label,start,end);
    expect(p('Term','2028-02-29','2029-02-28'),isNotNull);
    expect(p('Term','1900-01-01','9999-12-31'),isNull);
    expect(p('Term','2028-03-01','2028-12-31'),isNotNull);
    expect(p('Other','2028-03-01','2028-12-31'),isNotNull);
    expect(p('Term','2028-02-29','2028-02-29'),isNotNull);
    expect(p('  ',_start,_end),isNull);
    expect(p('bad\u0000',_start,_end),isNull);
    expect(p(String.fromCharCode(0xd800),_start,_end),isNull);
    expect(p(List.filled(101,'a').join(),_start,_end),isNull);
    for(final bad in ['', '1899-12-31','10000-01-01','2027-02-29','2028-2-29','2028-02-30','2028-02-29\n']){
      expect(p('Term',bad,_end),isNull);
    }
    expect(p('Term','2028-03-01',_end),isNull);
    expect(p('Term','2028-02-28','2028-12-31'),isNull);
    expect(p('Term','2028-03-01','2029-03-01'),isNull);
    expect(count(_base),0);expect(count(_review),0);
  });
  test('generic absence or occupied label and wrong native canonical review never authorize write',()async{
    final p=proposal(await year());
    for(final status in [404,403,409]){
      reviewStatus=status;await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    }
    reviewStatus=200;
    for(final bad in [
      {..._intent,'schoolId':_term},{..._intent,'yearId':_term},{..._intent,'label':'Other'},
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
    expect(await send(a),ReviewedTermCreationOutcome.notSent);
    expect(count(_base),0);expect(count(_observation),0);
  });
  test('lost response, exact read-only noncausal observation; same label with different dates cannot resend',()async{
    final p=proposal(await year()),a=await review(p),b=await review(p);
    lost=true;expect(await send(a),ReviewedTermCreationOutcome.uncertain);
    expect(count(_base),1);expect(count(_observation),0);
    expect(await send(b),ReviewedTermCreationOutcome.notSent);
    expect(await send(a),ReviewedTermCreationOutcome.notSent);
    final changed=ReviewedTermCreationProposal.prepare(_school,await year(),_label,'2028-03-01','2028-12-31')!;
    await expectLater(review(changed),throwsA(isA<DirectoryFailure>()));
    observeStatus=404;expect(await check(a),ReviewedTermCreationOutcome.uncertain);
    observeStatus=409;expect(await check(a),ReviewedTermCreationOutcome.uncertain);
    observeStatus=200;observeWire={..._record,'endsOn':'2028-03-01'};
    expect(await check(a),ReviewedTermCreationOutcome.uncertain);
    observeWire=_record;expect(await check(a),ReviewedTermCreationOutcome.observed);
    expect(count(_observation),4);expect(count(_base),1);
    await expectLater(review(changed),throwsA(isA<DirectoryFailure>()));
  });
  test('uncertain exact term creation fences only its selected academic year',()async{
    const secondBase='$yearsPath/$secondId/terms';
    const secondStart='2029-03-01';
    const secondTerm='dd252db6-aa55-4fca-8431-33ac5a41c53c';
    const pathsByYear={firstId:_base,secondId:secondBase};
    const datesByYear={firstId:_start,secondId:secondStart};
    const termByYear={firstId:_term,secondId:secondTerm};
    final recordedYears=<String>{};
    adapter=DirectoryAdapter((r){
      if(r.path=='/api/v1/me/schools')return (200,[_member]);
      if(r.path==yearsPath)return (200,[firstYear,secondYear]);
      expect(r.method,'POST');expect(r.queryParameters,isEmpty);expect(r.followRedirects,isFalse);
      expect(r.headers['Authorization'],'Bearer access-initial');
      final selected=pathsByYear.entries.singleWhere((entry)=>
        r.path==entry.value||r.path=='${entry.value}/creation-review'||r.path=='${entry.value}/creation-observation');
      final yearId=selected.key,base=selected.value,day=datesByYear[yearId]!;
      expect(r.data,{'label':_label,'startsOn':day,'endsOn':day});
      if(r.path=='$base/creation-review'){
        if(recordedYears.contains(yearId))return (409,null);
        return (200,{'schoolId':schoolId,'yearId':yearId,'label':_label,'startsOn':day,
          'endsOn':day,'observation':'UNUSED_AT_REVIEW'});
      }
      final row={'id':termByYear[yearId]!,'label':_label,'startsOn':day,'endsOn':day};
      if(r.path==base){
        expect(recordedYears.add(yearId),isTrue);
        return yearId==firstId?(503,null):(201,row);
      }
      if(r.path=='$base/creation-observation')return recordedYears.contains(yearId)?(200,row):(404,null);
      throw StateError('Unexpected exact-year operation');
    });
    dio.httpClientAdapter=adapter;
    final years=await directory.academicYears(_school);
    final first=years.singleWhere((y)=>y.id==firstId),second=years.singleWhere((y)=>y.id==secondId);
    final firstProposal=ReviewedTermCreationProposal.prepare(_school,first,_label,_start,_end)!;
    final secondProposal=ReviewedTermCreationProposal.prepare(_school,second,_label,secondStart,secondStart)!;
    final uncertain=await review(firstProposal);
    expect(await send(uncertain),ReviewedTermCreationOutcome.uncertain);
    expect(count(_base),1);expect(count(_observation),0);expect(count(secondBase),0);
    final independent=await review(secondProposal);
    expect(await send(independent),ReviewedTermCreationOutcome.recorded);
    expect(count(secondBase),1);expect(count('$secondBase/creation-observation'),1);
    expect(count(_base),1);expect(count(_observation),0);
    final firstReviews=count(_review);
    await expectLater(review(firstProposal),throwsA(isA<DirectoryFailure>()));
    expect(count(_review),firstReviews);
    expect(await send(uncertain),ReviewedTermCreationOutcome.notSent);
    expect(await check(uncertain),ReviewedTermCreationOutcome.observed);
    expect(count(_base),1);expect(count(_observation),1);
    expect(count(secondBase),1);expect(count('$secondBase/creation-observation'),1);
    expect(recordedYears,unorderedEquals([firstId,secondId]));
  });
  test('receipt id contradiction with exact observed stored term never reports verified create',()async{
    final a=await review(proposal(await year()));receiptWire={..._record,'id':schoolId};
    expect(await send(a),ReviewedTermCreationOutcome.uncertain);
    expect(count(_base),1);expect(count(_observation),1);
    expect(await check(a),ReviewedTermCreationOutcome.observed);
    expect(count(_base),1);
  });
  test('school selection exact, duplicate membership and current grant loss fail before review',()async{
    final p=proposal(await year());
    final other=SchoolMembership.fromJson({..._member,'id':_term,'slug':'other-school'});
    await expectLater(directory.reviewManualTermCreation(other,p,cancel:CancelToken()),throwsA(isA<DirectoryFailure>()));
    granted=false;await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    granted=true;duplicate=true;await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    duplicate=false;expect(count(_review),0);
    final a=await review(p);lateLoss=true;
    expect(await send(a),ReviewedTermCreationOutcome.uncertain);expect(count(_base),1);
    expect(await check(a),ReviewedTermCreationOutcome.uncertain);expect(count(_observation),0);
    final epoch=session.suspendProtectedReads();await session.resumeProtectedReads(epoch,revalidate:false);
    expect(await send(a),ReviewedTermCreationOutcome.notSent);expect(count(_base),1);
  });
  test('a previously selected academic year cannot authorize a new review after relock',()async{
    final p=proposal(await year());
    final epoch=session.suspendProtectedReads();await session.resumeProtectedReads(epoch,revalidate:false);
    await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    expect(count(_review),0);expect(count(_base),0);
  });
  test('same-generation bearer rotation during renewed native review prevents create',()async{
    final a=await review(proposal(await year()));rotate=true;
    expect(await send(a),ReviewedTermCreationOutcome.notSent);
    expect(count(_base),0);expect(count(_observation),0);
  });

  testWidgets('explicit known year terms open blank manual creation, one native save and fresh term selection',(tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    int writes()=>adapter.requests.where((r)=>r.path==_base&&r.method=='POST').length;
    int termReads()=>adapter.requests.where((r)=>r.path==_base&&r.method=='GET').length;
    Future<void> expose(Finder raw,{double step=140})async{
      if(raw.hitTestable().evaluate().isEmpty){
        if(raw.evaluate().length==1){
          await tester.ensureVisible(raw);await tester.pump();
        }else{
          await tester.scrollUntilVisible(raw.hitTestable(),step,scrollable:find.byType(Scrollable).first,maxScrolls:25);
          await tester.pump();
        }
      }
      expect(raw.hitTestable(),findsOneWidget);
    }
    Future<void> tap(String label,String expected,{double step=140,bool scrollExpected=false,double? expectedStep})async{
      final target=find.text(label);
      await expose(target,step:step);
      await tester.runAsync(()async{await tester.tap(target.hitTestable());});
      for(var i=0;i<100;i++){
        await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
        await tester.pump(const Duration(milliseconds:10));
        if(find.text(expected).evaluate().isNotEmpty){break;}
      }
      if(scrollExpected)await expose(find.text(expected),step:expectedStep??step);
      expect(scrollExpected?find.text(expected).hitTestable():find.text(expected),findsOneWidget);
    }
    Future<void> enter(String label,String value)async{
      final field=find.widgetWithText(TextField,label);
      await expose(field);
      expect(tester.widget<TextField>(field).controller!.text,isEmpty);
      await tester.enterText(field,value);await tester.pump();
    }
    await tap('Oak Grove','School tools · Read only');
    await tap('Academic years and classes','Academic years');
    expect(termReads(),0);expect(writes(),0);
    await tap('Year One','View academic terms');
    expect(termReads(),0);expect(count(_review),0);expect(writes(),0);
    await tap('View academic terms','Academic terms');
    expect(termReads(),1);expect(count(_review),0);expect(writes(),0);
    await tap('Review creation of a new academic term','Review creation of one academic term');
    expect(termReads(),1);expect(count(_review),0);expect(writes(),0);
    await enter('New academic term label',' Synthetic Term ');
    await enter('Start date YYYY-MM-DD',_start);
    await enter('End date YYYY-MM-DD',_end);
    await tap('Request exact academic-term creation review','Exact reviewed academic term',scrollExpected:true,expectedStep:-140);
    expect(find.text('Term label: $_label'),findsOneWidget);
    expect(find.text('Start date: $_start'),findsOneWidget);
    expect(find.text('End date: $_end'),findsOneWidget);
    expect(count(_review),1);expect(writes(),0);expect(count(_observation),0);
    await tap('I confirm creating this exact normalized term label and dates once.','Confirm exact academic-term creation',scrollExpected:true);
    await tap('Confirm exact academic-term creation','The exact new academic term and dates were recorded and verified. This does not establish a timetable, enrollment or rollover.');
    expect(writes(),1);expect(count(_review),2);expect(count(_observation),1);
    await tap('Return to academic year choices','Academic years',step:-140);
    expect(termReads(),1);expect(find.text(_label),findsNothing);
    await tap('Year One','View academic terms');
    expect(termReads(),1);
    await tap('View academic terms','Academic terms');
    await expose(find.text(_label));
    expect(termReads(),2);expect(writes(),1);expect(find.text(_term),findsNothing);
    expect(adapter.requests.where((r)=>r.path.contains('/timetable')||r.path.contains('/rollover')),isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);expect(find.text(_label),findsNothing);
    expect(writes(),1);
  });
}
