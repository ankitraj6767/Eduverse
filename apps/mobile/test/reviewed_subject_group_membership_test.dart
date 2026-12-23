import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState,Scrollable;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstId,firstYear,firstClass,firstClassesPath,yearsPath;
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _grants=['academics.read','academics.manage','subject_groups.read','subject_groups.manage'];
final _member={...allowedSchool,'permissions':_grants};
final _school=SchoolMembership.fromJson(_member);
const _groups='$yearsPath/$firstId/subject-groups',_point='$_groups/CORE';
const _catalogue='$yearsPath/$firstId/subjects';
const _a='dd661b8d-bc8d-4b2c-926b-ba3a82374001',_b='dd661b8d-bc8d-4b2c-926b-ba3a82374002',
  _c='dd661b8d-bc8d-4b2c-926b-ba3a82374003';
const _bot={'id':_a,'code':'BOT','label':'Botany'};
const _phy={'id':_b,'code':'PHY','label':'Physics'};
const _chem={'id':_c,'code':'CHEM','label':'Chemistry'};
const _header={'code':'CORE','label':'Core Sciences','state':'ACTIVE','revision':1};
const _old={..._header,'subjects':[_phy,_bot]};
final _next={..._header,'revision':2,'subjects':[_chem,_phy]};

void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter adapter;
  late DateTime clock;
  late bool granted,lost,lateLoss,rotate,duplicate;
  late int pointStatus,receiptStatus;
  late Object current,catalogue,receipt;
  String? fault;
  setUp(()async{
    clock=now;granted=true;lost=false;lateLoss=false;rotate=false;duplicate=false;
    pointStatus=200;receiptStatus=200;fault=null;
    current=_old;catalogue=[_bot,_phy,_chem];receipt={..._header,'revision':2};
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));directory=SchoolDirectory(dio,session);
    adapter=DirectoryAdapter((r){
      expect(r.followRedirects,isFalse);
      if(r.path=='/api/v1/me/schools'){
        return (200,[granted?_member:{..._member,'permissions':_grants.take(3).toList()},if(duplicate)_member]);
      }
      if(r.path==yearsPath)return (200,[firstYear]);
      if(r.path==firstClassesPath)return (200,[firstClass]);
      if(r.path==_groups){
        expect(r.method,'GET');
        final row=current as Map<String,Object?>;
        return (200,[{for(final key in ['code','label','state','revision'])key:row[key]}]);
      }
      if(r.path==_catalogue){
        expect(r.method,'GET');expect(r.queryParameters,isEmpty);
        if(rotate)clock=now.add(const Duration(seconds:280));
        return (200,catalogue);
      }
      if(r.path==_point&&r.method=='GET'){
        expect(r.queryParameters,isEmpty);return (pointStatus,pointStatus==200?current:null);
      }
      if(r.path==_point&&r.method=='PUT'){
        expect(r.queryParameters,isEmpty);
        expect(r.data,{'expectedRevision':1,'label':'Core Sciences','subjectIds':[_c,_b]});
        current=_next;
        if(lateLoss)granted=false;
        return lost?(503,null):(receiptStatus,receipt);
      }
      throw StateError('Unexpected discovery or mutation');
    });
    dio.httpClientAdapter=adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control','no-store');
      if(r.requestOptions.path==_point||r.requestOptions.path==_catalogue){
        if(fault=='age')r.headers.set('Age','2');
        if(fault=='coding')r.headers.set('Content-Encoding','br');
        if(fault=='length')r.headers.set('Content-Length','1');
        if(fault=='duplicate')r.headers.set('Cache-Control',['no-store','no-store']);
      }
      h.next(r);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<SubjectGroupDetail> selected()async{
    final year=directory.subjectGroupYear(_school,(await directory.academicYears(_school)).single);
    final row=(await directory.subjectGroups(_school,year)).groups.single;
    return directory.subjectGroupDetail(_school,year,row);
  }
  Future<SubjectGroupMembershipBasis> open(SubjectGroupDetail group)=>
    directory.openSubjectGroupMembership(_school,group,cancel:CancelToken());
  SubjectGroupMembershipProposal proposal(SubjectGroupMembershipBasis basis)=>
    SubjectGroupMembershipProposal.prepare(basis,[
      basis.catalogue.singleWhere((s)=>s.code=='CHEM'),basis.catalogue.singleWhere((s)=>s.code=='PHY'),
    ])!;
  Future<ReviewedSubjectGroupMembership> review(SubjectGroupMembershipProposal p)=>
    directory.reviewSubjectGroupMembership(_school,p,cancel:CancelToken());
  Future<SubjectGroupMembershipOutcome> confirm(ReviewedSubjectGroupMembership r)=>
    directory.confirmSubjectGroupMembership(_school,r,cancel:CancelToken());
  Future<SubjectGroupMembershipOutcome> check(ReviewedSubjectGroupMembership r)=>
    directory.checkSubjectGroupMembership(_school,r,cancel:CancelToken());
  int writes()=>adapter.requests.where((r)=>r.method=='PUT').length;

  test('explicit known current ACTIVE group and exact same-year desired replacement, one CAS and full exact order readback',()async{
    final group=await selected();
    expect(adapter.requests.where((r)=>r.path==_catalogue),isEmpty);
    final b=await open(group);
    expect(b.current.map((s)=>s.code),['PHY','BOT']);
    expect(SubjectGroupMembershipProposal.prepare(b,b.current.reversed.toList()),isNull);
    expect(SubjectGroupMembershipProposal.prepare(b,[]),isNull);
    expect(SubjectGroupMembershipProposal.prepare(b,[b.catalogue.first,b.catalogue.first]),isNull);
    final p=proposal(b),a=await review(p),held=await review(p);
    expect(writes(),0);
    expect(await confirm(a),SubjectGroupMembershipOutcome.recorded);
    expect(await confirm(held),SubjectGroupMembershipOutcome.notSent);
    expect(await confirm(a),SubjectGroupMembershipOutcome.notSent);
    expect(writes(),1);
    expect(adapter.requests.where((r)=>r.path.contains('/students')||r.path.contains('/teachers')||r.method=='POST'),isEmpty);
  });

  test('different current revision, malformed catalogue or selected labels, scope loss block before CAS',()async{
    final group=await selected();
    current={..._old,'revision':2};
    await expectLater(open(group),throwsA(isA<DirectoryFailure>()));
    current=_old;
    catalogue=[_bot,_phy,_phy];
    await expectLater(open(group),throwsA(isA<DirectoryFailure>()));
    catalogue=[_bot,_phy,_chem];
    final b=await open(group),other=await open(group);
    expect(SubjectGroupMembershipProposal.prepare(b,other.catalogue),isNull);
    final p=proposal(b);
    final r=await review(p);
    catalogue=[_bot,_phy,{..._chem,'label':'Changed chemistry'}];
    expect(await confirm(r),SubjectGroupMembershipOutcome.notSent);
    catalogue=[_bot,_phy,_chem];
    for(final issue in ['age','coding','length','duplicate']){
      fault=issue;await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    }
    fault=null;granted=false;
    await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    granted=true;duplicate=true;
    await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    expect(writes(),0);
  });

  test('uncertain membership holds shared reorder and retirement fence, GET only exact observed result',()async{
    final group=await selected(),b=await open(group),p=proposal(b);
    final oldOrder=directory.reviewSubjectGroupOrder(group,group.subjects.reversed.toList());
    final r=await review(p);
    lost=true;expect(await confirm(r),SubjectGroupMembershipOutcome.uncertain);
    expect(writes(),1);
    expect(await confirm(r),SubjectGroupMembershipOutcome.notSent);
    expect(directory.canReviewSubjectGroupRetirement(_school,group),isFalse);
    current=_old; // Even if the current row still appears unchanged, the shared pending fence blocks another action.
    final outcome=await directory.saveReviewedSubjectGroupOrder(_school,oldOrder,cancel:CancelToken());
    expect(outcome,SubjectGroupOrderOutcome.notSent);
    await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    pointStatus=404;expect(await check(r),SubjectGroupMembershipOutcome.uncertain);
    pointStatus=200;current=_next;
    expect(await check(r),SubjectGroupMembershipOutcome.observed);
    expect(writes(),1);
  });

  test('later or contradictory exact revision latches neutral fence even if subsequent response regresses',()async{
    final p=proposal(await open(await selected())),r=await review(p);
    lost=true;expect(await confirm(r),SubjectGroupMembershipOutcome.uncertain);
    current={..._next,'revision':3};
    expect(await check(r),SubjectGroupMembershipOutcome.uncertain);expect(r.mayCheck,isFalse);
    current=_next;expect(await check(r),SubjectGroupMembershipOutcome.uncertain);
    await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    expect(writes(),1);
  });

  test('exact next revision with contradictory immutable membership cannot release fence',()async{
    final p=proposal(await open(await selected())),r=await review(p);
    lost=true;expect(await confirm(r),SubjectGroupMembershipOutcome.uncertain);
    current={..._next,'subjects':[_phy,_chem]};
    expect(await check(r),SubjectGroupMembershipOutcome.uncertain);expect(r.mayCheck,isFalse);
    current=_next;expect(await check(r),SubjectGroupMembershipOutcome.uncertain);expect(writes(),1);
  });

  test('late grant loss withholds verified result and token rotation or relock blocks stale prepared action',()async{
    final group=await selected(),p=proposal(await open(group)),r=await review(p);
    rotate=true;expect(await confirm(r),SubjectGroupMembershipOutcome.notSent);expect(writes(),0);
    rotate=false;
    final renewed=await review(proposal(await open(group)));
    lateLoss=true;expect(await confirm(renewed),SubjectGroupMembershipOutcome.uncertain);
    expect(await check(renewed),SubjectGroupMembershipOutcome.uncertain);
    final epoch=session.suspendProtectedReads();await session.resumeProtectedReads(epoch,revalidate:false);
    expect(await confirm(renewed),SubjectGroupMembershipOutcome.notSent);expect(writes(),1);
  });

  testWidgets('selected ACTIVE group opens separate changed membership review, one exact CAS, fresh selection and relock',(tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    Future<void> expose(Finder target,{double step=140})async{
      if(target.hitTestable().evaluate().isEmpty){
        await tester.scrollUntilVisible(target.hitTestable(),step,scrollable:find.byType(Scrollable).first,maxScrolls:35);
        await tester.pump();
      }
      expect(target.hitTestable(),findsOneWidget);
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
    int catalogues()=>adapter.requests.where((r)=>r.path==_catalogue).length;
    await tap('Oak Grove','School tools · Read only');
    await tap('Academic years and classes','Academic years');
    await tap('Year One','View academic terms');
    await tap('View subject groups','Subject groups');
    await tap('Core Sciences','Subjects in configured order',scrollExpected:true);
    await expose(find.text('Review subject order'));
    await expose(find.text('Review subject group retirement'));
    await tap('Review subject membership change','Review configured subject membership');
    expect(catalogues(),0);expect(writes(),0);
    await tap('Load exact current membership and year subjects','Current configured subjects');
    expect(catalogues(),1);expect(writes(),0);
    await tap('Remove BOT','Add known subjects from this exact year',scrollExpected:true);
    await tap('CHEM · Chemistry','2. Chemistry · CHEM',scrollExpected:true,expectedStep:-140);
    final move=find.byTooltip('Move Chemistry up');
    await expose(move,step:-140);
    await tester.tap(move.hitTestable());await tester.pump();
    expect(find.text('1. Chemistry · CHEM'),findsOneWidget);
    await tap('Review exact changed membership','Exact configured membership review',scrollExpected:true);
    expect(writes(),0);
    await tap('I confirm this exact changed subject set and order once.','Confirm exact subject membership change',scrollExpected:true);
    expect(writes(),0);
    await tap('Confirm exact subject membership change',
      'Matching configured subject membership and order recorded and verified. No learner or teacher assignment is established.');
    expect(writes(),1);
    await tap('Return to subject group selection','Subject groups',step:-140);
    expect(find.text('Exact configured membership review'),findsNothing);
    await tap('Core Sciences','Subjects in configured order',scrollExpected:true);
    await expose(find.text('1. Chemistry'));
    expect(writes(),1);expect(find.text(_c),findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);expect(find.text('1. Chemistry'),findsNothing);
    expect(writes(),1);
  });
}
