import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState,Scrollable,TextField;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstId,firstYear,yearsPath,firstClass,firstClassesPath;
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _grants=['academics.read','academics.manage','subject_groups.read','subject_groups.manage'];
final _member={...allowedSchool,'permissions':_grants};
final _school=SchoolMembership.fromJson(_member);
const _subjectsPath='$yearsPath/$firstId/subjects';
const _groups='$yearsPath/$firstId/subject-groups';
const _group='$_groups/NEW_GROUP';
const _review='$_group/creation-review';
const _a='87d99b8d-4c1e-4cc1-8bd1-3422977ab301',_b='87d99b8d-4c1e-4cc1-8bd1-3422977ab302';
const _one={'id':_a,'code':'BOT','label':'Botany'};
const _two={'id':_b,'code':'PHY','label':'Physics'};
const _canonical='Café';
const _typed=' Cafe\u0301 ';
const _header={'code':'NEW_GROUP','label':_canonical,'state':'ACTIVE','revision':1};
const _intent={'schoolId':schoolId,'yearId':firstId,'code':'NEW_GROUP','label':_canonical,
  'expectedRevision':0,'subjects':[_two,_one],'observation':'UNUSED_AT_REVIEW'};

void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter adapter;
  late bool granted,occupied,lost,recorded,rotate,lateGrantLoss;
  late int revision,reviewStatus,receiptStatus,pointStatus;
  late Object reviewWire,subjectWire,headerWire;
  Object? pointWire;
  late DateTime clock;
  String? fault;
  setUp(()async{
    clock=now;granted=true;occupied=false;lost=false;recorded=false;rotate=false;lateGrantLoss=false;
    revision=1;reviewStatus=200;receiptStatus=201;pointStatus=200;fault=null;
    reviewWire=_intent;subjectWire=[_one,_two];headerWire=_header;pointWire=null;
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    directory=SchoolDirectory(dio,session);
    adapter=DirectoryAdapter((r){
      if(r.path=='/api/v1/me/schools'){
        expect(r.method,'GET');
        return (200,[granted?_member:{..._member,'permissions':['academics.read','subject_groups.read','academics.manage']}]);
      }
      if(r.path==yearsPath)return (200,[firstYear]);
      if(r.path==firstClassesPath)return (200,[firstClass]);
      if(r.path==_groups){
        expect(r.method,'GET');
        return (200,[if(recorded)_header]);
      }
      expect(r.queryParameters,isEmpty);expect(r.followRedirects,isFalse);
      if(r.path==_subjectsPath){expect(r.method,'GET');return (200,subjectWire);}
      if(r.path==_review){
        expect(r.method,'POST');
        expect(r.data,{'expectedRevision':0,'label':(r.data as Map)['label'],'subjectIds':[_b,_a]});
        expect([_typed,_canonical],contains((r.data as Map)['label']));
        if(rotate)clock=now.add(const Duration(seconds:280));
        return occupied?(409,null):(reviewStatus,reviewWire);
      }
      if(r.path==_group&&r.method=='PUT'){
        expect(r.data,{'expectedRevision':0,'label':_canonical,'subjectIds':[_b,_a]});
        recorded=true;
        if(lateGrantLoss)granted=false;
        return lost?(503,null):(receiptStatus,headerWire);
      }
      if(r.path==_group&&r.method=='GET'){
        if(!recorded||pointStatus!=200)return (pointStatus==200?404:pointStatus,null);
        return (200,pointWire??{..._header,'revision':revision,'subjects':[_two,_one]});
      }
      throw StateError('Unexpected route or write');
    });
    dio.httpClientAdapter=adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control','no-store');
      if(response.requestOptions.path==_review||response.requestOptions.path==_group){
        if(fault=='age')response.headers.set('Age','3');
        if(fault=='coding')response.headers.set('Content-Encoding','br');
        if(fault=='length')response.headers.set('Content-Length','1');
        if(fault=='duplicate')response.headers.set('Cache-Control',['no-store','no-store']);
      }
      handler.next(response);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<SubjectGroupYear> year()async=>directory.subjectGroupYear(_school,(await directory.academicYears(_school)).single);
  Future<SubjectGroupCreationChoices> choices(SubjectGroupYear y)=>directory.subjectGroupCreationChoices(_school,y,cancel:CancelToken());
  SubjectGroupCreationProposal proposal(SubjectGroupCreationChoices c)=>SubjectGroupCreationProposal.prepare(c,'NEW_GROUP',_typed,c.subjects.reversed.toList())!;
  Future<ReviewedSubjectGroupCreation> review(SubjectGroupCreationProposal p)=>directory.reviewSubjectGroupCreation(_school,p,cancel:CancelToken());
  Future<SubjectGroupCreationOutcome> send(ReviewedSubjectGroupCreation p)=>directory.confirmSubjectGroupCreation(_school,p,cancel:CancelToken());
  Future<SubjectGroupCreationOutcome> check(ReviewedSubjectGroupCreation p)=>directory.checkSubjectGroupCreation(_school,p,cancel:CancelToken());
  int writes()=>adapter.requests.where((r)=>r.method=='PUT').length;
  int reviews()=>adapter.requests.where((r)=>r.path==_review).length;
  int points()=>adapter.requests.where((r)=>r.path==_group&&r.method=='GET').length;

  test('explicit native normalized exact ordered creation, one confirmed revision-zero PUT and exact readback',()async{
    final y=await year();expect(reviews(),0);expect(writes(),0);
    final c=await choices(y);expect(c.subjects.map((s)=>s.code),['BOT','PHY']);
    final p=proposal(c);
    final first=await review(p),stale=await review(p);
    expect(first.label,_canonical);expect(writes(),0);expect(points(),0);
    expect(await send(first),SubjectGroupCreationOutcome.recorded);
    expect(writes(),1);expect(points(),1);expect(reviews(),3);
    expect(await send(stale),SubjectGroupCreationOutcome.notSent);
    expect(await send(first),SubjectGroupCreationOutcome.notSent);
    expect(writes(),1);
  });
  test('no generic absence, invalid selection, malformed native review or occupied code permit creation',()async{
    final c=await choices(await year()),p=proposal(c);
    expect(SubjectGroupCreationProposal.prepare(c,'lower',_typed,c.subjects),isNull);
    expect(SubjectGroupCreationProposal.prepare(c,'NEW_GROUP',_typed,[]),isNull);
    expect(SubjectGroupCreationProposal.prepare(c,'NEW_GROUP',_typed,[c.subjects.first,c.subjects.first]),isNull);
    for(final code in [404,409,403]){
      reviewStatus=code;
      await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    }
    reviewStatus=200;
    for(final bad in [
      {..._intent,'schoolId':_a},{..._intent,'yearId':_a},{..._intent,'code':'OTHER'},
      {..._intent,'expectedRevision':1},{..._intent,'observation':'UNKNOWN'},
      {..._intent,'subjects':[_one,_two]},{..._intent,'subjects':[_two,{..._one,'label':'Changed'}]},
      {..._intent,'extra':true},{..._intent,'label':'www.example.com'},
    ]){
      reviewWire=bad;
      await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    }
    reviewWire=_intent;
    for(final bad in ['age','coding','length','duplicate']){
      fault=bad;
      await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    }
    fault=null;
    final prepared=await review(p);occupied=true;
    expect(await send(prepared),SubjectGroupCreationOutcome.notSent);
    expect(writes(),0);expect(points(),0);
  });
  test('read-only known exact observation after lost response and no resend or competing action',()async{
    final p=proposal(await choices(await year())),prepared=await review(p);
    lost=true;expect(await send(prepared),SubjectGroupCreationOutcome.uncertain);
    expect(writes(),1);expect(points(),0);
    await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    expect(await send(prepared),SubjectGroupCreationOutcome.notSent);
    pointStatus=404;
    expect(await check(prepared),SubjectGroupCreationOutcome.uncertain);
    pointStatus=200;pointWire={..._header,'subjects':[_one,_two]};
    expect(await check(prepared),SubjectGroupCreationOutcome.uncertain);
    pointWire=null;
    expect(await check(prepared),SubjectGroupCreationOutcome.observed);
    expect(points(),3);expect(writes(),1);
  });
  test('later recorded revision cannot regress to release an uncertain creation fence',()async{
    final p=proposal(await choices(await year())),prepared=await review(p);
    lost=true;expect(await send(prepared),SubjectGroupCreationOutcome.uncertain);
    revision=2;expect(await check(prepared),SubjectGroupCreationOutcome.uncertain);
    revision=1;expect(await check(prepared),SubjectGroupCreationOutcome.uncertain);
    await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    expect(writes(),1);
  });
  test('current four grants, token rotation and relock block stale review and late grant loss withholds success',()async{
    final y=await year(),c=await choices(y),p=proposal(c);
    granted=false;await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    expect(writes(),0);expect(reviews(),0);
    granted=true;
    final prepared=await review(p);
    rotate=true;
    expect(await send(prepared),SubjectGroupCreationOutcome.notSent);
    expect(writes(),0);
    rotate=false;
    final current=await review(proposal(await choices(y)));
    lateGrantLoss=true;
    expect(await send(current),SubjectGroupCreationOutcome.uncertain);
    expect(writes(),1);
    expect(await check(current),SubjectGroupCreationOutcome.uncertain);
    final epoch=session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch,revalidate:false);
    expect(await send(current),SubjectGroupCreationOutcome.notSent);
    expect(writes(),1);
  });

  testWidgets('selected academic year opens separate explicit creation and confirms the reviewed normalized order once',(tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    Future<void> tap(String label,String expected,{double step=125})async{
      final target=find.text(label);
      if(target.hitTestable().evaluate().isEmpty){
        await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first,maxScrolls:40);
        await tester.pump();
      }
      expect(target.hitTestable(),findsOneWidget);
      await tester.runAsync(()async{await tester.tap(target.hitTestable());});
      for(var i=0;i<100;i++){
        await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
        await tester.pump(const Duration(milliseconds:10));
        if(find.text(expected).evaluate().isNotEmpty){break;}
      }
      expect(find.text(expected),findsOneWidget);
    }
    await tap('Oak Grove','Academic years and classes');
    await tap('Academic years and classes','Year One');
    await tap('Year One','View subject groups');
    await tap('View subject groups','Review creation of a new subject group');
    expect(adapter.requests.where((r)=>r.path==_subjectsPath),isEmpty);
    await tap('Review creation of a new subject group','Load current year subject choices');
    expect(adapter.requests.where((r)=>r.path==_subjectsPath),isEmpty);
    expect(reviews(),0);expect(writes(),0);
    await tap('Load current year subject choices','New canonical group code');
    expect(find.text('1. Physics · PHY'),findsNothing);
    final fields=find.byType(TextField);
    expect(fields,findsNWidgets(2));
    await tester.enterText(fields.at(0),'NEW_GROUP');
    await tester.enterText(fields.at(1),_typed);
    await tester.pump();
    await tap('PHY · Physics','1. Physics · PHY');
    await tap('BOT · Botany','2. Botany · BOT');
    expect(reviews(),0);expect(writes(),0);
    await tap('Request exact unused-code creation review','Native normalized label: Café');
    expect(reviews(),1);expect(writes(),0);expect(points(),0);
    await tap('I confirm creating this exact normalized group and order once.','Confirm exact subject group creation');
    expect(writes(),0);
    await tap('Confirm exact subject group creation',
      'The exact new group and configured order are recorded and verified. This does not establish learner or teacher assignment.');
    expect(writes(),1);expect(reviews(),2);expect(points(),1);
    await tap('Return to subject groups','Café',step:-125);
    expect(find.text('Native normalized label: Café'),findsNothing);
    expect(writes(),1);
    await tap('Review creation of a new subject group','Load current year subject choices',step:-125);
    await tap('Load current year subject choices','New canonical group code');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);
    expect(find.text('New canonical group code'),findsNothing);
    expect(find.text('Native normalized label: Café'),findsNothing);
    expect(writes(),1);
  });
}
