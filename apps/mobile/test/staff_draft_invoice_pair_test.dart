import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show AppLifecycleState;
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable, FilledButton;
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,failure,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now;

final _member={...allowedSchool,'permissions':['fees.read','fees.issue','academics.read','students.read']};
String _id(int n)=>'b1500000-0000-4000-8000-${n.toString().padLeft(12,'0')}';
const _students='/api/v1/schools/$schoolId/students';
const _plans='/api/v1/schools/$schoolId/fee-plans';
final _studentPoint='$_students/${_id(1)}';
final _placements='$_studentPoint/placements';
final _plan='$_plans/${_id(2)}',_pair='$_plan/draft-invoices/${_id(1)}';
final _point='/api/v1/schools/$schoolId/fee-invoices/${_id(5)}';
final _learner={'id':_id(1),'studentNumber':'S-1','displayName':'Fictional selected learner'};
final _placement={'yearId':_id(3),'classId':_id(4),'yearLabel':'Year one','classLabel':'Grade one',
  'section':'A','startsOn':'2028-01-01','endsOn':'2028-12-31'};
Map<String,Object?> _planSummary({bool published=true,int revision=1})=>{
  'id':_id(2),'yearId':_id(3),'classId':_id(4),'label':'Synthetic applicable plan',
  'currency':'INR','currencyMinorDigits':2,'published':published,'revision':revision};
const _lines=[{'label':'Synthetic tuition','amountMinor':12500,'dueOn':'2028-02-01'},
  {'label':'Synthetic material','amountMinor':500,'dueOn':'2028-02-03'}];
Map<String,Object?> _planDetail({bool published=true,int revision=1})=>{
  'plan':_planSummary(published:published,revision:revision),'lines':_lines,'totalMinor':13000};
Map<String,Object?> _receipt({bool issued=false,int revision=0})=>{
  'invoice':{'id':_id(5),'planId':_id(2),'studentId':_id(1),
    'reference':'FEE-00000000000000000000000000000001','currency':'INR','currencyMinorDigits':2,
    'state':issued?'ISSUED':'DRAFT','createdAt':'2028-01-01T09:00:00Z','revision':revision,
    'issuedAt':issued?'2028-01-02T09:00:00Z':null},
  'lines':_lines,'totalMinor':13000};
Map<String,Object?> _locator()=>{'schoolId':schoolId,'planId':_id(2),'studentId':_id(1),'invoiceId':_id(5)};

class _PairAdapter extends DirectoryAdapter{
  _PairAdapter(super.reply);
  bool marker=true;
  bool nonemptyAbsence=false;
  @override
  Future<ResponseBody> fetch(RequestOptions options,Stream<Uint8List>? data,Future<void>? cancel)async{
    requests.add(options);
    final(status,body)=await reply(options);
    final pairGet=options.path==_pair&&options.method=='GET';
    final empty=pairGet&&status==404&&!nonemptyAbsence;
    return ResponseBody.fromString(empty?'':jsonEncode(body),status,headers:{
      if(!empty)'content-type':['application/json'],
      'cache-control':['no-store'],
      if(pairGet&&marker)'x-eduverse-fee-invoice-pair-scope':['current-v1'],
    });
  }
}

void main(){
  late Dio dio;
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late _PairAdapter adapter;
  final school=SchoolMembership.fromJson(_member);
  late bool exists,closed,drop,feeRead,placementAvailable,loseFeeReadAfterPut;
  late Object? planDetail,receipt,point,locator;
  late Object studentPoint;
  late bool oversizedHistory,selectionLost,loseSelectionAfterReview;
  late int proofAfterIdentity;
  late bool planReadForReview;
  setUp(()async{
    session=WorkspaceSession(FakeAuth(),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    directory=SchoolDirectory(dio,session);
    exists=false;closed=false;drop=false;feeRead=true;placementAvailable=true;
    loseFeeReadAfterPut=false;planDetail=null;receipt=_receipt();point=_receipt();locator=_locator();
    studentPoint={..._learner,'revision':0};oversizedHistory=false;selectionLost=false;
    loseSelectionAfterReview=false;proofAfterIdentity=0;planReadForReview=false;
    adapter=_PairAdapter((r){
      if(r.path=='/api/v1/me/schools') {
        if(proofAfterIdentity>0&&++proofAfterIdentity>=3) {
          selectionLost=true;
        }
        return (200,[!feeRead?{..._member,'permissions':['fees.manage','fees.issue','academics.read','students.read']}:
          selectionLost?{..._member,'permissions':['fees.read','fees.issue']}:_member]);
      }
      if(r.path==_students)return (200,[_learner]);
      if(r.path==_placements)return (200,oversizedHistory?List.filled(101,_placement):[if(placementAvailable)_placement]);
      if(r.path==_studentPoint) {
        if(loseSelectionAfterReview&&planReadForReview) {
          proofAfterIdentity=1;
        }
        return (200,studentPoint);
      }
      if(r.path==_plans){
        expect(r.method,'GET');expect(r.queryParameters['limit'],25);
        return (200,[_planSummary(published:!closed,revision:closed?2:1)]);
      }
      if(r.path==_plan) {
        planReadForReview=true;
        return (200,planDetail??_planDetail(published:!closed,revision:closed?2:1));
      }
      if(r.path==_pair){
        expect(r.queryParameters,isEmpty);
        if(r.method=='GET'){
          expect(r.data,isNull);
          return exists?(200,locator):(404,null);
        }
        expect(r.method,'PUT');expect(r.data,{'expectedPlanRevision':1});
        exists=true;
        if(loseFeeReadAfterPut)feeRead=false;
        return drop?(503,null):(200,receipt);
      }
      if(r.path==_point){expect(r.method,'GET');return (200,point);}
      return (404,null);
    });
    dio.httpClientAdapter=adapter;
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<StudentPlacement> selected()async{
    final learner=(await directory.students(school)).students.single;
    return (await directory.studentPlacements(school,learner.placement!)).single;
  }
  Future<StaffDraftPairPlan> choice()async{
    final placement=await selected();
    return (await directory.staffDraftPairPlans(school,placement,cancel:CancelToken())).plans.single;
  }
  Future<StaffDraftPairReview> review()async=>
    directory.reviewStaffDraftPair(school,await choice(),cancel:CancelToken());
  Future<StaffDraftPairOutcome> confirm(StaffDraftPairReview r)=>
    directory.confirmStaffDraftPair(school,r,cancel:CancelToken());
  Future<StaffDraftPairOutcome> check(StaffDraftPairReview r)=>
    directory.checkStaffDraftPair(school,r,cancel:CancelToken());
  int puts()=>adapter.requests.where((r)=>r.method=='PUT').length;

  test('typed known placement and plan, marked empty absence, one exact draft PUT with fresh pair and point',()async{
    final r=await review();
    expect(r.existingReference,isNull);expect(r.planRevision,1);
    expect(r.selectedLearnerName,'Fictional selected learner');
    expect(r.reviewedPlan?.lines,hasLength(2));expect(puts(),0);
    expect(await confirm(r),StaffDraftPairOutcome.recordedMatchingDraft);
    expect(puts(),1);
    expect(await confirm(r),StaffDraftPairOutcome.notSent);
    expect(adapter.requests.where((r)=>r.method!='GET').every((r)=>r.path==_pair),isTrue);
    expect(adapter.requests.where((r)=>r.path.endsWith('/issue')),isEmpty);
    expect(adapter.requests.every((r)=>r.headers['Authorization']=='Bearer access-initial'&&!r.followRedirects),isTrue);
  });
  test('prior recorded pair on closed plan is historical read-only without current plan detail',()async{
    exists=true;closed=true;point=_receipt(issued:true,revision:1);
    final r=await review();
    expect(r.existingReference,'FEE-00000000000000000000000000000001');
    expect(r.reviewedPlan,isNull);
    expect(r.selectedLearnerName,isNull);expect(r.selectedLearnerNumber,isNull);
    expect(adapter.requests.where((r)=>r.path==_plan),isEmpty);
    expect(await confirm(r),StaffDraftPairOutcome.notSent);expect(puts(),0);
  });
  test('unmarked or nonempty 404 and foreign locator never authorize draft',()async{
    final selectedPlan=await choice();
    adapter.marker=false;
    await expectLater(directory.reviewStaffDraftPair(school,selectedPlan,cancel:CancelToken()),
      failure(DirectoryFailureKind.invalidResponse));
    adapter.marker=true;adapter.nonemptyAbsence=true;
    await expectLater(directory.reviewStaffDraftPair(school,selectedPlan,cancel:CancelToken()),
      failure(DirectoryFailureKind.invalidResponse));
    adapter.nonemptyAbsence=false;exists=true;
    locator={..._locator(),'studentId':_id(99)};
    await expectLater(directory.reviewStaffDraftPair(school,selectedPlan,cancel:CancelToken()),
      failure(DirectoryFailureKind.invalidResponse));
    expect(puts(),0);
  });
  test('stale plan and placement or direct fee read loss stop before write',()async{
    final r=await review();
    planDetail=_planDetail(revision:2);
    expect(await confirm(r),StaffDraftPairOutcome.notSent);
    planDetail=null;placementAvailable=false;
    expect(await confirm(r),StaffDraftPairOutcome.notSent);
    placementAvailable=true;feeRead=false;
    expect(await confirm(r),StaffDraftPairOutcome.notSent);
    expect(puts(),0);
  });
  test('oversized placement history and changed exact selected identity stop before write',()async{
    final placement=await selected();oversizedHistory=true;
    await expectLater(directory.staffDraftPairPlans(school,placement,cancel:CancelToken()),
      failure(DirectoryFailureKind.invalidResponse));
    oversizedHistory=false;
    final r=await review();
    studentPoint={..._learner,'revision':1,'displayName':'Changed synthetic name'};
    expect(await confirm(r),StaffDraftPairOutcome.notSent);
    studentPoint={..._learner,'revision':1,'studentNumber':'CHANGED'};
    expect(await confirm(r),StaffDraftPairOutcome.notSent);
    expect(puts(),0);
  });
  test('late selection grant loss after the final fee-only proof returns no new review',()async{
    final selectedPlan=await choice();
    loseSelectionAfterReview=true;
    await expectLater(directory.reviewStaffDraftPair(school,selectedPlan,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(puts(),0);
  });
  test('lost response stays fenced; exact pair recovered even if the plan later closes',()async{
    final r=await review();drop=true;
    expect(await confirm(r),StaffDraftPairOutcome.uncertain);
    closed=true;placementAvailable=false;selectionLost=true;
    expect(await check(r),StaffDraftPairOutcome.observedMatchingDraft);
    expect(await confirm(r),StaffDraftPairOutcome.notSent);expect(puts(),1);
    expect(adapter.requests.where((r)=>r.path.endsWith('/issue')),isEmpty);
  });
  test('issued later or changed immutable receipt cannot count as matching draft, no retry',()async{
    final r=await review();receipt=_receipt(issued:true,revision:1);
    expect(await confirm(r),StaffDraftPairOutcome.uncertain);
    point=_receipt(issued:true,revision:1);
    expect(await check(r),StaffDraftPairOutcome.observedExisting);
    point=_receipt();
    expect(await check(r),StaffDraftPairOutcome.observedExisting);
    expect(await confirm(r),StaffDraftPairOutcome.notSent);expect(puts(),1);
  });
  test('late lost fee.read (fees.manage cannot substitute) and privacy relock',()async{
    final r=await review();loseFeeReadAfterPut=true;
    expect(await confirm(r),StaffDraftPairOutcome.uncertain);
    expect(await check(r),StaffDraftPairOutcome.uncertain);
    session.suspendProtectedReads();
    expect(await check(r),StaffDraftPairOutcome.uncertain);
    expect(puts(),1);
  });

  testWidgets('known learner placement deliberately chooses fee plan and requests one reviewed matching draft', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    Future<Finder> visible(Finder target,{double step=140}) async {
      if(target.hitTestable().evaluate().isEmpty){
        await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first);
        await tester.pump();
      }
      expect(target.hitTestable(),findsOneWidget);
      return target.hitTestable();
    }
    Future<void> tap(String label,String expected,{double step=140}) async {
      final target=await visible(find.text(label),step:step);
      await tester.runAsync(()async{await tester.tap(target);});
      for(var i=0;i<100;i++){
        await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
        await tester.pump(const Duration(milliseconds:10));
        if(find.text(expected).evaluate().isNotEmpty) {
          break;
        }
      }
      expect(find.text(expected),findsOneWidget,
        reason:'Synthetic request paths: ${adapter.requests.map((r)=>r.path).join(', ')}');
    }
    await tap('Oak Grove','Student directory');
    await tap('Student directory','Fictional selected learner');
    await tap('Fictional selected learner','Placement history');
    expect(adapter.requests.where((r)=>r.path==_plans||r.path==_pair),isEmpty);
    await tap('Review fee plan and draft invoice for this placement','Load first fee plan page');
    expect(adapter.requests.where((r)=>r.path==_plans||r.path==_pair),isEmpty);
    await tap('Load first fee plan page','Synthetic applicable plan');
    expect(adapter.requests.where((r)=>r.path==_pair),isEmpty);
    await tap('Synthetic applicable plan','Review exact published fee plan');
    await visible(find.text('Selected learner: Fictional selected learner · S-1'));
    await visible(find.textContaining('Plan revision 1 · Total'),step:90);
    expect(adapter.requests.where((r)=>r.path==_studentPoint).length,greaterThanOrEqualTo(1));
    expect(puts(),0);
    final send=find.widgetWithText(FilledButton,'Request exact invoice draft');
    await visible(send);
    expect(tester.widget<FilledButton>(send).onPressed,isNull);
    await tap('I confirm requesting a draft for this exact selected plan and learner.','Request exact invoice draft',step:-140);
    expect(tester.widget<FilledButton>(send).onPressed,isNotNull);
    expect(puts(),0);
    const verified='Matching stored draft confirmed by exact receipt and read-back. This does not establish which attempt created it. No issue, payment or notice was requested.';
    await tap('Request exact invoice draft',verified);
    expect(puts(),1);
    expect(adapter.requests.where((r)=>r.method!='GET').every((r)=>r.path==_pair),isTrue);
    expect(adapter.requests.where((r)=>r.path==_point),hasLength(1));
    expect(adapter.requests.where((r)=>r.path.endsWith('/issue')),isEmpty);
    expect(find.text('Synthetic tuition'),findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);
    expect(find.text(verified),findsNothing);
    expect(puts(),1);
  });
}
