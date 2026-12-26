import 'dart:async';
import 'dart:typed_data';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,SizedBox;
import 'workspace_directory_test.dart' show allowedSchool,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const root='/api/v1/schools/$schoolId',years='$root/academic-years',cap='$root/curriculum-objectives/capabilities';
const memberPath='/api/v1/me/schools',publishGrant='curriculum_objectives.publish',readGrant='curriculum_objectives.read';
const grants=['academics.read',publishGrant];
String id(int i)=>'0f1b742a-0fac-4a65-93c4-${i.toString().padLeft(12,'0')}';
final exact='$years/${id(1)}/terms/${id(21)}/classes/${id(11)}/subjects/${id(31)}/curriculum-objectives';
final pointer='$exact/publication-pointer',withdraw='$exact/withdraw';
const context={'academicYearLabel':'Learning year 1','termLabel':'Spring term 1','classLabel':'Learning class 1',
  'section':'East','subjectCode':'MATH-1','subjectLabel':'Geometry 1'};
class _Fixture implements HttpClientAdapter{
  List<String> currentGrants=[...grants];
  bool allowed=true,drop=false,lateLoss=false,old=false,wrongReceipt=false,wrongPoint=false,changeDraftAfterWrite=false;
  bool extraField=false;
  String? published=id(40);
  String draft=id(41);
  int revision=3,writes=0;
  Completer<(int,Object?)>? heldWrite;
  final calls=<RequestOptions>[];
  @override
  Future<ResponseBody> fetch(RequestOptions r,Stream<Uint8List>? data,Future<void>? cancel)async{
    calls.add(r);
    final (status,body)=await reply(r);
    return ResponseBody.fromString(jsonEncode(body),status,headers:{'content-type':['application/json'],'cache-control':['no-store']});
  }
  Future<(int,Object?)> reply(RequestOptions r)async{
    if(r.path==memberPath)return (200,[{...allowedSchool,'permissions':currentGrants}]);
    if(r.path==cap)return (200,{'canRead':currentGrants.contains(readGrant),'canDraft':false,'canPublish':allowed});
    if(r.path==years)return (200,[{'id':id(1),'label':'Learning year 1','startsOn':'2028-01-01','endsOn':'2028-12-31'}]);
    if(r.path=='$years/${id(1)}/classes')return (200,[{'id':id(11),'yearId':id(1),'label':'Learning class 1','section':'East'}]);
    if(r.path=='$years/${id(1)}/terms')return (200,[{'id':id(21),'label':'Spring term 1','startsOn':'2028-02-29','endsOn':'2028-05-31'}]);
    if(r.path=='$years/${id(1)}/subjects')return (200,[{'id':id(31),'label':'Geometry 1','code':'MATH-1'}]);
    if(r.path=='$exact/context')return (200,context);
    if(r.path==pointer){
      return (200,{'draftId':wrongPoint?id(42):draft,'publishedId':published,'revision':revision,
        'canWithdraw':published!=null,if(extraField)'objectives':['Forbidden text']});
    }
    if(r.path==withdraw&&r.method=='POST'){
      expect(r.data,{'snapshotId':id(40),'expectedRevision':3});
      expect(r.queryParameters,isEmpty);writes++;
      if(heldWrite!=null)return heldWrite!.future;
      if(!old){published=null;revision=4;}
      if(changeDraftAfterWrite){wrongPoint=true;}
      if(lateLoss){currentGrants.remove(publishGrant);}
      return drop?(503,null):(200,{'snapshotId':wrongReceipt?id(42):id(40),'revision':4});
    }
    if(r.path=='$exact/publish'&&r.method=='POST'&&currentGrants.contains(readGrant)){return (503,null);}
    if(r.path=='$exact/draft'&&currentGrants.contains(readGrant)){
      return (200,{'snapshotId':draft,'revision':revision,'publishedId':published,'objectives':['Synthetic objective.'],
        'canPublish':true,'canWithdraw':published!=null});
    }
    throw StateError('Unexpected curriculum withdrawal route ${r.path}');
  }
  @override
  void close({bool force=false}){}
}
void main(){
  late _Fixture api;
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late SchoolMembership school;
  late DateTime clock;
  setUp(()async{
    api=_Fixture();clock=now;
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('rotated'),MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'))..httpClientAdapter=api;
    directory=SchoolDirectory(dio,session);await session.restore();await session.signIn();
    school=(await directory.memberships()).single;
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<CurriculumSelection> select(SchoolMembership actor)async{
    final year=(await directory.curriculumYears(actor,publicationOnly:true)).single;
    final course=(await directory.curriculumClasses(actor,year,publicationOnly:true)).single;
    final term=(await directory.curriculumTerms(actor,course,publicationOnly:true)).single;
    final subject=(await directory.curriculumSubjects(actor,course,term,publicationOnly:true)).single;
    return CurriculumSelection.review(course,term,subject)!;
  }
  Future<ReviewedCurriculumWithdrawal> open([CurriculumSelection? selection,CancelToken? lifetime])async=>
    directory.openCurriculumWithdrawal(school,selection??await select(school),await session.access(),cancel:lifetime??CancelToken());
  Future<CurriculumWithdrawalOutcome> confirm(ReviewedCurriculumWithdrawal review,{bool confirmed=true})=>
    directory.confirmCurriculumWithdrawal(school,review,confirmed:confirmed,cancel:CancelToken());
  Future<CurriculumWithdrawalOutcome> check(ReviewedCurriculumWithdrawal review)=>
    directory.checkCurriculumWithdrawal(school,review,cancel:CancelToken());

  test('publisher only exact pointer withdrawal retains later draft, no text route',()async{
    final review=await open();
    expect(review.hasPublication,isTrue);
    expect(await confirm(review,confirmed:false),CurriculumWithdrawalOutcome.notSent);
    expect(await confirm(review),CurriculumWithdrawalOutcome.recorded);
    expect(api.draft,id(41));expect(api.published,isNull);expect(api.revision,4);
    expect(await confirm(review),CurriculumWithdrawalOutcome.uncertain);
    expect(await check(review),CurriculumWithdrawalOutcome.uncertain);
    expect(api.writes,1);
    expect(api.calls.where((r)=>r.path.endsWith('/draft')||r.path.endsWith('/published')),isEmpty);
  });
  test('empty current publication never offers mutation',()async{
    api.published=null;final review=await open();
    expect(review.hasPublication,isFalse);expect(await confirm(review),CurriculumWithdrawalOutcome.notSent);expect(api.writes,0);
  });
  test('closed metadata rejects unexpected objective text',()async{
    api.extraField=true;
    await expectLater(open(),throwsA(anything));expect(api.writes,0);
  });
  for(final loss in ['grant','module','changed revision']){
    test('fresh exact pointer blocks $loss before dispatch',()async{
      final review=await open();
      switch(loss){
        case 'grant':api.currentGrants.remove(publishGrant);break;
        case 'module':api.allowed=false;break;
        default:api.revision=4;break;
      }
      expect(await confirm(review),CurriculumWithdrawalOutcome.notSent);expect(api.writes,0);
    });
  }
  test('unknown unchanged pointer, explicit known observation, same-scope unresolved fence',()async{
    final choice=await select(school),review=await open(choice);
    api.drop=true;api.old=true;
    expect(await confirm(review),CurriculumWithdrawalOutcome.uncertain);
    expect(await check(review),CurriculumWithdrawalOutcome.uncertain);expect(review.mayCheck,isTrue);
    final again=await open(choice);expect(again.attempted,isTrue);
    expect(await confirm(again),CurriculumWithdrawalOutcome.notSent);
    api.published=null;api.revision=4;
    expect(await check(review),CurriculumWithdrawalOutcome.observed);expect(review.mayCheck,isFalse);
    expect(api.writes,1);
  });
  for(final mismatch in ['receipt','predecessor','draft']){
    test('authenticated $mismatch contradiction latches',()async{
      final review=await open();
      api.wrongReceipt=mismatch=='receipt';api.old=mismatch=='predecessor';
      api.changeDraftAfterWrite=mismatch=='draft';
      expect(await confirm(review),CurriculumWithdrawalOutcome.uncertain);
      expect(review.mayCheck,isFalse);final count=api.calls.length;
      api.published=null;api.revision=4;api.wrongPoint=false;
      expect(await check(review),CurriculumWithdrawalOutcome.uncertain);expect(api.calls.length,count);expect(api.writes,1);
    });
  }
  test('late authority loss cannot expose saved withdrawal and old owner never returns',()async{
    final review=await open();api.lateLoss=true;
    expect(await confirm(review),CurriculumWithdrawalOutcome.uncertain);expect(review.current,isFalse);
    api.currentGrants=[...grants];final before=api.calls.length;
    expect(await check(review),CurriculumWithdrawalOutcome.uncertain);expect(api.calls.length,before);
  });
  test('unknown withdrawal shares fence with existing read-and-publish workflow',()async{
    api.currentGrants=[...grants,readGrant];
    school=(await directory.memberships()).single;
    final choice=await select(school),review=await open(choice);
    api.drop=true;api.old=true;
    expect(await confirm(review),CurriculumWithdrawalOutcome.uncertain);
    final draft=await directory.reviewCurriculumDraft(school,choice,cancel:CancelToken());
    expect(draft.publishAttempted,isTrue);expect(draft.canPublish,isFalse);
    expect(await directory.publishReviewedCurriculumDraft(school,choice,draft,cancel:CancelToken()),ReviewedCurriculumPublishOutcome.notSent);
    expect(api.calls.where((r)=>r.path.endsWith('/publish')),isEmpty);expect(api.writes,1);
  });
  test('uncertain existing publication prevents withdrawal of the same exact scope',()async{
    api.currentGrants=[...grants,readGrant];school=(await directory.memberships()).single;
    final choice=await select(school);
    final draft=await directory.reviewCurriculumDraft(school,choice,cancel:CancelToken());
    expect(draft.canPublish,isTrue);
    expect(await directory.publishReviewedCurriculumDraft(school,choice,draft,cancel:CancelToken()),ReviewedCurriculumPublishOutcome.uncertain);
    final review=await open(choice);expect(review.attempted,isTrue);
    expect(await confirm(review),CurriculumWithdrawalOutcome.notSent);expect(api.writes,0);
  });
  for(final rotate in [true,false]){
    test('held exact withdrawal retires on raw or bearer loss $rotate',()async{
      final review=await open();api.heldWrite=Completer<(int,Object?)>();
      final result=confirm(review);
      for(var i=0;i<100&&api.writes==0;i++){await Future<void>.delayed(const Duration(milliseconds:10));}
      expect(api.writes,1);
      if(rotate){await session.access(rejected:await session.access());}else{session.suspendProtectedReads();}
      expect(await result.timeout(const Duration(seconds:2)),CurriculumWithdrawalOutcome.uncertain);
      expect(review.current,isFalse);expect(review.hasPublication,isFalse);expect(review.mayCheck,isFalse);
      api.heldWrite!.complete((200,{'snapshotId':id(40),'revision':4}));
      expect(await check(review),CurriculumWithdrawalOutcome.uncertain);expect(api.writes,1);
    });
  }
  test('observed expiry retires direct review irreversibly after clock rollback',()async{
    final review=await open();clock=now.add(const Duration(minutes:6));
    expect(review.current,isFalse);expect(review.hasPublication,isFalse);
    clock=now;final before=api.calls.length;
    expect(await confirm(review),CurriculumWithdrawalOutcome.notSent);
    expect(await check(review),CurriculumWithdrawalOutcome.uncertain);expect(api.calls.length,before);
  });

  Future<void> tap(WidgetTester tester,String text)async{
    final target=find.text(text).hitTestable();
    if(target.evaluate().isEmpty){
      await tester.scrollUntilVisible(target,130,maxScrolls:100,scrollable:find.byType(Scrollable).first);
    }
    await tester.tap(target);await tester.pumpAndSettle();
  }
  Future<void> enter(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
      child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    for(final text in ['Oak Grove','Curriculum publication withdrawal','Learning year 1','Learning class 1 · Section East','Spring term 1','Geometry 1']){
      await tap(tester,text);
    }
    expect(find.text('View published objectives'),findsNothing);expect(find.text('Review exact staff draft'),findsNothing);
    await tap(tester,'Review publication withdrawal (metadata only)');
  }
  testWidgets('publisher-only metadata UI confirms one withdrawal with no objective text',(tester)async{
    await enter(tester);
    expect(find.text('A current publication pointer exists.'),findsOneWidget);expect(api.writes,0);
    await tap(tester,'Confirm withdrawal of this exact existing publication once');
    await tap(tester,'Withdraw exact publication once');
    expect(find.textContaining('Exact publication withdrawal receipt'),findsOneWidget);
    expect(api.calls.where((r)=>r.path.endsWith('/draft')||r.path.endsWith('/published')),isEmpty);expect(api.writes,1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for(final loss in ['raw','rotation','expiry','return']){
    testWidgets('private metadata review retires on $loss before confirmation',(tester)async{
      await enter(tester);
      expect(find.text('A current publication pointer exists.'),findsOneWidget);
      switch(loss){
        case 'raw':session.suspendProtectedReads();break;
        case 'rotation':await session.access(rejected:await session.access());break;
        case 'expiry':clock=now.add(const Duration(minutes:6));await tester.pump(const Duration(milliseconds:300));break;
        default:await tap(tester,'Return to fresh curriculum selection');break;
      }
      await tester.pumpAndSettle();
      expect(find.text('A current publication pointer exists.'),findsNothing);
      expect(find.text('Withdraw exact publication once'),findsNothing);expect(api.writes,0);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
