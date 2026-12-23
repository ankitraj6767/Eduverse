import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState,Scrollable,TextField;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstId,firstYear,firstClass,yearsPath;
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _grants=['academics.read','academics.manage'];
final _member={...allowedSchool,'permissions':_grants};
final _school=SchoolMembership.fromJson(_member);
const _base='$yearsPath/$firstId/classes',_review='$_base/creation-review',_observation='$_base/creation-observation';
const _class='86b72a39-e71f-4734-819a-2db1305131a1';
const _canonicalLabel='Grade One',_canonicalSection='B';
const _intent={'schoolId':schoolId,'yearId':firstId,'label':_canonicalLabel,
  'section':_canonicalSection,'observation':'UNUSED_AT_REVIEW'};
const _record={'id':_class,'yearId':firstId,'label':_canonicalLabel,'section':_canonicalSection};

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
      if(r.path==_base&&r.method=='GET')return (200,[firstClass,if(recorded)_record]);
      expect(r.method,'POST');expect(r.queryParameters,isEmpty);expect(r.followRedirects,isFalse);
      expect(r.headers['Authorization'],'Bearer access-initial');
      if(r.path==_review){
        expect(r.data,anyOf({'label':' Grade One ','section':' B '},{'label':_canonicalLabel,'section':_canonicalSection}));
        if(rotate)clock=now.add(const Duration(seconds:280));
        return occupied?(409,null):(reviewStatus,reviewWire);
      }
      expect(r.data,{'label':_canonicalLabel,'section':_canonicalSection});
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
  ReviewedClassCreationProposal proposal(AcademicYear y)=>ReviewedClassCreationProposal.prepare(y,' Grade One ',' B ')!;
  Future<ReviewedClassCreation> review(ReviewedClassCreationProposal p)=>directory.reviewManualClassCreation(_school,p,cancel:CancelToken());
  Future<ReviewedClassCreationOutcome> send(ReviewedClassCreation p)=>directory.confirmManualClassCreation(_school,p,cancel:CancelToken());
  Future<ReviewedClassCreationOutcome> check(ReviewedClassCreation p)=>directory.checkManualClassCreation(_school,p,cancel:CancelToken());
  int count(String path)=>adapter.requests.where((r)=>r.path==path).length;

  test('explicit selected year, exact native canonical review, one POST201 then exact pair observation',()async{
    final p=proposal(await year());expect(count(_base),0);expect(count(_review),0);
    final a=await review(p),b=await review(p);
    expect(a.label,_canonicalLabel);expect(a.section,_canonicalSection);expect(count(_base),0);expect(count(_observation),0);
    expect(await send(a),ReviewedClassCreationOutcome.recorded);
    expect(count(_review),3);expect(count(_base),1);expect(count(_observation),1);
    expect(await send(a),ReviewedClassCreationOutcome.notSent);
    expect(await send(b),ReviewedClassCreationOutcome.notSent);
    expect(count(_base),1);
  });
  test('generic absence or occupied pair, malformed scope and normalization never authorize write',()async{
    final y=await year(),p=proposal(y);
    expect(ReviewedClassCreationProposal.prepare(y,'  ',' B '),isNull);
    expect(ReviewedClassCreationProposal.prepare(y,'bad\u0000',' B '),isNull);
    expect(ReviewedClassCreationProposal.prepare(y,String.fromCharCode(0xd800),' B '),isNull);
    expect(ReviewedClassCreationProposal.prepare(y,List.filled(101,'a').join(),'B'),isNull);
    for(final status in [404,403,409]){
      reviewStatus=status;
      await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    }
    reviewStatus=200;
    for(final bad in [
      {..._intent,'schoolId':_class},{..._intent,'yearId':_class},
      {..._intent,'label':'Other'},{..._intent,'section':'C'},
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
    expect(await send(a),ReviewedClassCreationOutcome.notSent);
    expect(count(_base),0);expect(count(_observation),0);
  });
  test('lost response, exact noncausal observation only, no resending or competing prepared review',()async{
    final p=proposal(await year()),a=await review(p),b=await review(p);
    lost=true;
    expect(await send(a),ReviewedClassCreationOutcome.uncertain);
    expect(count(_base),1);expect(count(_observation),0);
    expect(await send(b),ReviewedClassCreationOutcome.notSent);
    expect(await send(a),ReviewedClassCreationOutcome.notSent);
    observeStatus=404;expect(await check(a),ReviewedClassCreationOutcome.uncertain);
    observeStatus=200;observeWire={..._record,'id':schoolId,'section':'C'};
    expect(await check(a),ReviewedClassCreationOutcome.uncertain);
    observeWire=_record;expect(await check(a),ReviewedClassCreationOutcome.observed);
    expect(count(_observation),3);expect(count(_base),1);
    await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
  });
  test('receipt with wrong identity or changed pair cannot report verified creation',()async{
    final p=proposal(await year()),a=await review(p);
    receiptWire={..._record,'id':schoolId};
    expect(await send(a),ReviewedClassCreationOutcome.uncertain);
    expect(count(_base),1);expect(count(_observation),1);
    expect(await check(a),ReviewedClassCreationOutcome.observed);
    expect(count(_base),1);
  });
  test('grant loss or duplicate membership denies before review, late revoke and relock do not release uncertainty',()async{
    final p=proposal(await year());
    granted=false;await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    granted=true;duplicate=true;await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    duplicate=false;expect(count(_review),0);
    final a=await review(p);lateLoss=true;
    expect(await send(a),ReviewedClassCreationOutcome.uncertain);expect(count(_base),1);
    expect(await check(a),ReviewedClassCreationOutcome.uncertain);expect(count(_observation),0);
    final epoch=session.suspendProtectedReads();await session.resumeProtectedReads(epoch,revalidate:false);
    expect(await send(a),ReviewedClassCreationOutcome.notSent);expect(count(_base),1);
  });
  test('same generation bearer rotation during refreshed exact review prevents POST',()async{
    final a=await review(proposal(await year()));rotate=true;
    expect(await send(a),ReviewedClassCreationOutcome.notSent);
    expect(count(_base),0);expect(count(_observation),0);
  });

  testWidgets('known selected year opens explicit review, one create then back requires explicit fresh class read and lock clears',(tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    int writes()=>adapter.requests.where((r)=>r.path==_base&&r.method=='POST').length;
    int classReads()=>adapter.requests.where((r)=>r.path==_base&&r.method=='GET').length;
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
    await tap('Oak Grove','School tools · Read only');
    await tap('Academic years and classes','Academic years');
    expect(classReads(),0);expect(count(_review),0);expect(writes(),0);
    await tap('Year One','View academic terms');
    expect(classReads(),1);expect(count(_review),0);expect(writes(),0);
    await tap('Review creation of a new class and section','Review creation of one class and section');
    expect(classReads(),1);expect(count(_review),0);expect(writes(),0);
    final fields=find.byType(TextField);
    expect(fields,findsNWidgets(2));
    await tester.enterText(fields.first,' Grade One ');
    await tester.enterText(fields.last,' B ');
    await tap('Request exact class creation review','Exact reviewed class and section');
    expect(find.text('Class: Grade One'),findsOneWidget);
    expect(find.text('Section: B'),findsOneWidget);
    expect(count(_review),1);expect(writes(),0);expect(count(_observation),0);
    await tap('I confirm creating this exact normalized class and section once.','Confirm exact class creation',scrollExpected:true);
    await tap('Confirm exact class creation','The exact new class and section were recorded and verified. No learner or teacher assignment is established.');
    expect(writes(),1);expect(count(_review),2);expect(count(_observation),1);
    await tap('Return to academic year choices','Academic years');
    expect(classReads(),1);expect(find.text('Section: B'),findsNothing);
    await tap('Year One','View academic terms');
    await tester.scrollUntilVisible(find.text('Section: B').hitTestable(),140,
      scrollable:find.byType(Scrollable).first,maxScrolls:20);
    expect(find.text('Section: B').hitTestable(),findsOneWidget);
    expect(classReads(),2);expect(writes(),1);expect(find.text(_class),findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);expect(find.text('Section: B'),findsNothing);
    expect(writes(),1);
  });
}
