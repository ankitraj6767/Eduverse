import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState,Scrollable,TextField;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstId,firstYear,firstClass,firstClassesPath,yearsPath;
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _grants=['academics.read','academics.manage'];
final _member={...allowedSchool,'permissions':_grants};
final _school=SchoolMembership.fromJson(_member);
const _base='$yearsPath/$firstId/subjects',_review='$_base/creation-review',_observation='$_base/creation-observation';
const _subject='dd252db6-aa55-4fca-8431-33ac5a41c53a';
const _label='Synthetic subject',_code='PHY_1';
const _intent={'schoolId':schoolId,'yearId':firstId,'code':_code,'label':_label,'observation':'UNUSED_AT_REVIEW'};
const _record={'id':_subject,'code':_code,'label':_label};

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
        return (200,[{'id':'dd252db6-aa55-4fca-8431-33ac5a41c53b','code':'CHEM','label':'Existing subject'},if(recorded)_record]);
      }
      expect(r.method,'POST');expect(r.queryParameters,isEmpty);expect(r.followRedirects,isFalse);
      expect(r.headers['Authorization'],'Bearer access-initial');
      if(r.path==_review){
        expect(r.data,anyOf({'code':'phy_1','label':' Synthetic subject '},
          {'code':_code,'label':_label}));
        if(rotate)clock=now.add(const Duration(seconds:280));
        return occupied?(409,null):(reviewStatus,reviewWire);
      }
      expect(r.data,{'code':_code,'label':_label});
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
  ReviewedSubjectCreationProposal proposal(AcademicYear y)=>ReviewedSubjectCreationProposal.prepare(_school,y,'phy_1',' Synthetic subject ')!;
  Future<ReviewedSubjectCreation> review(ReviewedSubjectCreationProposal p)=>directory.reviewManualSubjectCreation(_school,p,cancel:CancelToken());
  Future<ReviewedSubjectCreationOutcome> send(ReviewedSubjectCreation p)=>directory.confirmManualSubjectCreation(_school,p,cancel:CancelToken());
  Future<ReviewedSubjectCreationOutcome> check(ReviewedSubjectCreation p)=>directory.checkManualSubjectCreation(_school,p,cancel:CancelToken());
  int count(String path)=>adapter.requests.where((r)=>r.path==path).length;

  test('explicit selected-year canonical code/label review, one POST201 then exact observation',()async{
    final p=proposal(await year());expect(count(_base),0);expect(count(_review),0);
    final a=await review(p),b=await review(p);
    expect(a.label,_label);expect(a.code,_code);
    expect(count(_base),0);expect(count(_observation),0);
    expect(await send(a),ReviewedSubjectCreationOutcome.recorded);
    expect(count(_review),3);expect(count(_base),1);expect(count(_observation),1);
    expect(await send(a),ReviewedSubjectCreationOutcome.notSent);
    expect(await send(b),ReviewedSubjectCreationOutcome.notSent);
    expect(count(_base),1);
  });
  test('strict full ASCII code, existing Java-strip label and no label uniqueness inference',()async{
    final y=await year();
    ReviewedSubjectCreationProposal? p(String code,String label)=>
      ReviewedSubjectCreationProposal.prepare(_school,y,code,label);
    expect(p('phy_1',' Synthetic subject '),isNotNull);
    expect(p('PHY_1','Other label'),isNotNull);
    expect(p('CHEM','Synthetic subject'),isNotNull);
    expect(p('A','One'),isNotNull);
    expect(p('A-1','One'),isNotNull);
    expect(p(List.filled(24,'a').join(),'One'),isNotNull);
    for(final bad in ['', 'A B',' A','A ','A\n','A\t','_A','-A','A.1','ß','Ｐ',List.filled(25,'a').join()]){
      expect(p(bad,'One'),isNull);
    }
    expect(p('A','  '),isNull);
    expect(p('A','bad\u0000'),isNull);
    expect(p('A',String.fromCharCode(0xd800)),isNull);
    expect(p('A',List.filled(101,'a').join()),isNull);
    expect(count(_base),0);expect(count(_review),0);
  });
  test('generic absence or occupied code and wrong native canonical review never authorize write',()async{
    final p=proposal(await year());
    for(final status in [404,403,409]){
      reviewStatus=status;await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    }
    reviewStatus=200;
    for(final bad in [
      {..._intent,'schoolId':_subject},{..._intent,'yearId':_subject},{..._intent,'label':'Other'},
      {..._intent,'code':'phy_1'},{..._intent,'code':'OTHER'},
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
    expect(await send(a),ReviewedSubjectCreationOutcome.notSent);
    expect(count(_base),0);expect(count(_observation),0);
  });
  test('lost response, exact read-only noncausal observation; same code with another case or label cannot resend',()async{
    final p=proposal(await year()),a=await review(p),b=await review(p);
    lost=true;expect(await send(a),ReviewedSubjectCreationOutcome.uncertain);
    expect(count(_base),1);expect(count(_observation),0);
    expect(await send(b),ReviewedSubjectCreationOutcome.notSent);
    expect(await send(a),ReviewedSubjectCreationOutcome.notSent);
    final changed=ReviewedSubjectCreationProposal.prepare(_school,await year(),'Phy_1','Other label')!;
    await expectLater(review(changed),throwsA(isA<DirectoryFailure>()));
    observeStatus=404;expect(await check(a),ReviewedSubjectCreationOutcome.uncertain);
    observeStatus=409;expect(await check(a),ReviewedSubjectCreationOutcome.uncertain);
    observeStatus=200;observeWire={..._record,'label':'Other label'};
    expect(await check(a),ReviewedSubjectCreationOutcome.uncertain);
    observeWire=_record;expect(await check(a),ReviewedSubjectCreationOutcome.observed);
    expect(count(_observation),4);expect(count(_base),1);
    await expectLater(review(changed),throwsA(isA<DirectoryFailure>()));
  });
  test('receipt id contradiction with exact observed stored subject never reports verified create',()async{
    final a=await review(proposal(await year()));receiptWire={..._record,'id':schoolId};
    expect(await send(a),ReviewedSubjectCreationOutcome.uncertain);
    expect(count(_base),1);expect(count(_observation),1);
    expect(await check(a),ReviewedSubjectCreationOutcome.observed);
    expect(count(_base),1);
  });
  test('school selection exact, duplicate membership and current grant loss fail before review',()async{
    final p=proposal(await year());
    final other=SchoolMembership.fromJson({..._member,'id':_subject,'slug':'other-school'});
    await expectLater(directory.reviewManualSubjectCreation(other,p,cancel:CancelToken()),throwsA(isA<DirectoryFailure>()));
    granted=false;await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    granted=true;duplicate=true;await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    duplicate=false;expect(count(_review),0);
    final a=await review(p);lateLoss=true;
    expect(await send(a),ReviewedSubjectCreationOutcome.uncertain);expect(count(_base),1);
    expect(await check(a),ReviewedSubjectCreationOutcome.uncertain);expect(count(_observation),0);
    final epoch=session.suspendProtectedReads();await session.resumeProtectedReads(epoch,revalidate:false);
    expect(await send(a),ReviewedSubjectCreationOutcome.notSent);expect(count(_base),1);
  });
  test('a previously selected academic year cannot authorize a new review after relock',()async{
    final p=proposal(await year());
    final epoch=session.suspendProtectedReads();await session.resumeProtectedReads(epoch,revalidate:false);
    await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    expect(count(_review),0);expect(count(_base),0);
  });
  test('same-generation bearer rotation during renewed native review prevents create',()async{
    final a=await review(proposal(await year()));rotate=true;
    expect(await send(a),ReviewedSubjectCreationOutcome.notSent);
    expect(count(_base),0);expect(count(_observation),0);
  });

  testWidgets('explicit known year subjects open blank manual creation, one native save and fresh subject selection',(tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    int writes()=>adapter.requests.where((r)=>r.path==_base&&r.method=='POST').length;
    int subjectReads()=>adapter.requests.where((r)=>r.path==_base&&r.method=='GET').length;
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
    expect(subjectReads(),0);expect(writes(),0);
    await tap('Year One','View academic subjects');
    expect(subjectReads(),0);expect(count(_review),0);expect(writes(),0);
    await tap('View academic subjects','Academic subjects');
    expect(subjectReads(),1);expect(count(_review),0);expect(writes(),0);
    await tap('Review creation of a new academic subject','Review creation of one academic subject');
    expect(subjectReads(),1);expect(count(_review),0);expect(writes(),0);
    await enter('New academic subject code','phy_1');
    await enter('New academic subject label',' Synthetic subject ');
    await tap('Request exact academic-subject creation review','Exact reviewed academic subject',scrollExpected:true,expectedStep:-140);
    expect(find.text('Subject code: $_code'),findsOneWidget);
    expect(find.text('Subject label: $_label'),findsOneWidget);
    expect(count(_review),1);expect(writes(),0);expect(count(_observation),0);
    await tap('I confirm creating this exact normalized subject code and label once.','Confirm exact academic-subject creation',scrollExpected:true);
    await tap('Confirm exact academic-subject creation','The exact new academic subject code and label were recorded and verified. This does not establish a timetable, enrollment or rollover.');
    expect(writes(),1);expect(count(_review),2);expect(count(_observation),1);
    await tap('Return to academic year choices','Academic years',step:-140);
    expect(subjectReads(),1);expect(find.text(_label),findsNothing);
    await tap('Year One','View academic subjects');
    expect(subjectReads(),1);
    await tap('View academic subjects','Academic subjects');
    await expose(find.text(_label));
    expect(subjectReads(),2);expect(writes(),1);expect(find.text(_subject),findsNothing);
    expect(adapter.requests.where((r)=>r.path.contains('/timetable')||r.path.contains('/rollover')),isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);expect(find.text(_label),findsNothing);
    expect(writes(),1);
  });
}
