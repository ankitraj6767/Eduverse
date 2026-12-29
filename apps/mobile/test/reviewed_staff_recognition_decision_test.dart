import 'dart:async';
import 'dart:typed_data' show Uint8List;
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scrollable;
import 'class_roster_test.dart' show studentAt;
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const root='/api/v1/schools/$schoolId',membership='/api/v1/me/schools';
const id='10274131-70d2-43c0-9c66-000000000001',title='Synthetic positive recognition';
final list='$root/students/${studentAt(1)['id']}/recognition',point='$list/$id';
const grants=['students.read','recognition.records.read','recognition.review'];
Map<String,Object?> row(String state,{String name=title})=>{'id':id,'kind':'SERVICE','title':name,
  'academicYearLabel':'Synthetic year','classLabel':'Recorded class','section':'A','recordedOn':'2028-02-29',
  'releasedOn':null,'state':state,'revision':state=='DRAFT'?0:1};
class _WireAdapter extends DirectoryAdapter{
  _WireAdapter(super.reply);
  String? duplicatePath;
  String? duplicateBody;
  @override
  Future<ResponseBody> fetch(RequestOptions request,Stream<Uint8List>? data,Future<void>? cancel)async{
    if(request.path==duplicatePath){
      requests.add(request);
      return ResponseBody.fromString(duplicateBody!,200,headers:{Headers.contentTypeHeader:['application/json']});
    }
    return super.fetch(request,data,cancel);
  }
}
void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late _WireAdapter adapter;
  late SchoolMembership school;
  late DateTime clock;
  late List<String> currentGrants;
  late bool eligible,module,dropReceipt,lateLoss,pointUnavailable,wrongPoint,noChange;
  late String state;
  late int pointStatus;
  Completer<(int,Object?)>? held;
  var writes=0;
  setUp(()async{
    clock=now;currentGrants=[...grants];eligible=true;module=true;dropReceipt=false;lateLoss=false;
    pointUnavailable=false;wrongPoint=false;noChange=false;state='DRAFT';pointStatus=200;held=null;writes=0;
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('rotated'),MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    adapter=_WireAdapter((r)async{
      if(r.path==membership)return (200,[{...allowedSchool,'permissions':currentGrants}]);
      if(r.path=='$root/students')return (200,[studentAt(1)]);
      if(r.path=='$root/recognition/capabilities'){
        return module?(200,{'canRead':currentGrants.contains(grants[1]),'canDraft':false,
          'canReview':currentGrants.contains(grants[2]),'canPublish':false,'schoolToday':'2028-02-29',
          'titleGuidance':'Positive recognition only.'}):(403,null);
      }
      if(r.path==list)return (200,[row(state)]);
      if(r.path=='$point/actions'){
        return (200,{'canApprove':eligible&&state=='DRAFT','canDecline':eligible&&state=='DRAFT','canRelease':false,'canWithdraw':false});
      }
      if(r.path==point){
        return writes>0&&pointUnavailable?(503,null):(pointStatus,row(state,name:writes>0&&wrongPoint?'Different title':title));
      }
      if(r.path=='$point/state'&&r.method=='PUT'){
        final data=r.data as Map<String,Object?>;
        expect(data.keys.toSet(),{'state','expectedRevision'});expect(data['expectedRevision'],0);
        expect(['APPROVED','DECLINED'],contains(data['state']));expect(r.queryParameters,isEmpty);
        writes++;
        if(held!=null)return held!.future;
        if(!noChange){state=data['state'] as String;}
        if(lateLoss){currentGrants.remove(grants[2]);}
        return dropReceipt?(503,null):(200,{'id':id,'state':data['state'],'revision':1});
      }
      throw StateError('Unexpected recognition route ${r.path}');
    });
    dio.httpClientAdapter=adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){r.headers.set('Cache-Control','no-store');h.next(r);}));
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();school=(await directory.memberships()).single;
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<ReviewedRecognitionDecision> open()async{
    final students=await directory.currentStudentDirectory(school,cancel:CancelToken());
    final selected=(await directory.staffRecognitionPage(school,students.students.single.recognitionStudent!,cancel:CancelToken())).records.single;
    return directory.openRecognitionReview(school,selected,await session.access(),cancel:CancelToken());
  }
  Future<void> prepare(ReviewedRecognitionDecision review,[RecognitionReviewChoice choice=RecognitionReviewChoice.approve])=>
    directory.prepareRecognitionReview(school,review,choice,cancel:CancelToken());
  Future<RecognitionReviewOutcome> submit(ReviewedRecognitionDecision review,{bool confirmed=true})=>
    directory.confirmRecognitionReview(school,review,confirmed:confirmed,cancel:CancelToken());
  Future<RecognitionReviewOutcome> check(ReviewedRecognitionDecision review)=>
    directory.checkRecognitionReview(school,review,cancel:CancelToken());

  for(final choice in RecognitionReviewChoice.values){
    test('exact private ${choice.name} confirmation sends one CAS and verifies immutable successor',()async{
      final review=await open();await prepare(review,choice);expect(review.choice,choice);
      expect(await submit(review,confirmed:false),RecognitionReviewOutcome.notSent);
      expect(await submit(review),RecognitionReviewOutcome.recorded);
      expect(state,choice==RecognitionReviewChoice.approve?'APPROVED':'DECLINED');
      expect(await submit(review),RecognitionReviewOutcome.notSent);expect(writes,1);
      expect(adapter.requests.where((r)=>r.method!='GET'),hasLength(1));
    });
  }
  for(final loss in ['students','read','review','module','author or placement']){
    test('late $loss before dispatch denies exact decision',()async{
      final review=await open();await prepare(review);
      switch(loss){
        case 'students':currentGrants.remove(grants[0]);break;
        case 'read':currentGrants.remove(grants[1]);break;
        case 'review':currentGrants.remove(grants[2]);break;
        case 'module':module=false;break;
        default:eligible=false;break;
      }
      expect(await submit(review),RecognitionReviewOutcome.notSent);expect(writes,0);
      expect(review.record,isNull);expect(review.choice,isNull);expect(review.mayCheck,isFalse);
      currentGrants=[...grants];module=true;eligible=true;
      final before=adapter.requests.length;
      expect(await submit(review),RecognitionReviewOutcome.notSent);
      expect(await check(review),RecognitionReviewOutcome.uncertain);
      expect(adapter.requests.length,before);
    });
  }
  test('duplicate grant or action keys are rejected before dispatch',()async{
    final review=await open();await prepare(review);
    currentGrants.add(grants[2]);
    expect(await submit(review),RecognitionReviewOutcome.notSent);expect(writes,0);
    currentGrants.removeLast();
    adapter.duplicatePath='$point/actions';
    adapter.duplicateBody='{"canApprove":false,"canApprove":true,"canDecline":true,"canRelease":false,"canWithdraw":false}';
    expect(await submit(review),RecognitionReviewOutcome.notSent);expect(writes,0);
  });
  test('receipt missing can observe known chosen state but cannot resend or change decision',()async{
    final review=await open();await prepare(review);dropReceipt=true;
    expect(await submit(review),RecognitionReviewOutcome.uncertain);
    expect(await check(review),RecognitionReviewOutcome.observed);
    expect(await submit(review),RecognitionReviewOutcome.notSent);
    await expectLater(prepare(review,RecognitionReviewChoice.decline),throwsA(isA<DirectoryFailure>()));
    expect(writes,1);
  });
  test('missing receipt unchanged predecessor permits GET only without claiming success',()async{
    final review=await open();await prepare(review);dropReceipt=true;noChange=true;
    expect(await submit(review),RecognitionReviewOutcome.uncertain);
    expect(await check(review),RecognitionReviewOutcome.uncertain);
    expect(review.mayCheck,isTrue);
    await expectLater(open(),throwsA(isA<DirectoryFailure>()));
    state='APPROVED';expect(await check(review),RecognitionReviewOutcome.observed);expect(writes,1);
  });
  for(final changed in ['predecessor','immutable title']){
    test('authenticated receipt with contradictory $changed latches without resend',()async{
      final review=await open();await prepare(review);
      noChange=changed=='predecessor';wrongPoint=!noChange;
      expect(await submit(review),RecognitionReviewOutcome.uncertain);expect(review.mayCheck,isFalse);
      state='APPROVED';wrongPoint=false;final before=adapter.requests.length;
      expect(await check(review),RecognitionReviewOutcome.uncertain);expect(adapter.requests.length,before);expect(writes,1);
    });
  }
  test('late reviewer loss after private receipt cannot verify a saved outcome',()async{
    final review=await open();await prepare(review);lateLoss=true;
    expect(await submit(review),RecognitionReviewOutcome.uncertain);
    expect(review.record,isNull);expect(review.choice,isNull);expect(review.mayCheck,isFalse);
    currentGrants=[...grants];final before=adapter.requests.length;
    expect(await check(review),RecognitionReviewOutcome.uncertain);expect(writes,1);
    expect(adapter.requests.length,before);
  });
  test('authority denied while preparing permanently closes private reviewed recognition',()async{
    final review=await open();module=false;
    await expectLater(prepare(review),throwsA(isA<DirectoryFailure>()));
    expect(review.record,isNull);expect(review.choice,isNull);expect(review.mayCheck,isFalse);
    module=true;final before=adapter.requests.length;
    await expectLater(prepare(review),throwsA(isA<DirectoryFailure>()));
    expect(await submit(review),RecognitionReviewOutcome.notSent);
    expect(adapter.requests.length,before);expect(writes,0);
  });
  for(final loss in ['grant','module','sign-in']){
    test('known recognition readback explicit $loss denial scrubs and cannot revive',()async{
      final review=await open();await prepare(review);pointUnavailable=true;
      expect(await submit(review),RecognitionReviewOutcome.uncertain);expect(review.mayCheck,isTrue);
      pointUnavailable=false;
      if(loss=='grant'){currentGrants.remove(grants[2]);}
      else if(loss=='module'){module=false;}
      else{pointStatus=401;}
      expect(await check(review),RecognitionReviewOutcome.uncertain);
      expect(review.record,isNull);expect(review.choice,isNull);expect(review.mayCheck,isFalse);
      currentGrants=[...grants];module=true;pointStatus=200;
      final before=adapter.requests.length;
      expect(await check(review),RecognitionReviewOutcome.uncertain);
      expect(await submit(review),RecognitionReviewOutcome.notSent);
      expect(adapter.requests.length,before);expect(writes,1);
    });
  }
  for(final rotate in [true,false]){
    test('held PUT raw or bearer loss clears reviewed record $rotate',()async{
      final review=await open();await prepare(review);held=Completer<(int,Object?)>();
      final result=submit(review);
      for(var i=0;i<100&&writes==0;i++){await Future<void>.delayed(const Duration(milliseconds:10));}
      expect(writes,1);
      if(rotate){await session.access(rejected:await session.access());}else{session.suspendProtectedReads();}
      expect(await result.timeout(const Duration(seconds:2)),RecognitionReviewOutcome.uncertain);
      expect(review.record,isNull);expect(review.choice,isNull);
      held!.complete((200,{'id':id,'state':'APPROVED','revision':1}));
      expect(await submit(review),RecognitionReviewOutcome.notSent);expect(await check(review),RecognitionReviewOutcome.uncertain);
      expect(writes,1);
    });
  }
  Future<void> tap(WidgetTester tester,String label)async{
    final target=find.text(label).hitTestable();
    await tester.scrollUntilVisible(target,130,maxScrolls:100,scrollable:find.byType(Scrollable).first);
    await tester.tap(target);await tester.pumpAndSettle();
  }
  Future<void> enter(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
      child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tap(tester,'Oak Grove');await tap(tester,'Student directory');
    await tap(tester,'View recorded recognition');await tap(tester,title);
    await tap(tester,'Review exact recognition decision');
  }
  testWidgets('existing selected detail offers explicit review and one private decline', (tester)async{
    await enter(tester);await tap(tester,'Review decline');
    expect(find.text('Selected decision: Declined'),findsOneWidget);expect(writes,0);
    await tap(tester,'Confirm this exact recognition decision once');await tap(tester,'Save recognition decision once');
    expect(find.textContaining('Exact review receipt'),findsOneWidget);expect(writes,1);expect(state,'DECLINED');
  });
  testWidgets('native author or placement action false offers no review controls',(tester)async{
    eligible=false;await enter(tester);
    expect(find.textContaining('No decision is offered'),findsOneWidget);
    expect(find.text('Review approval'),findsNothing);expect(writes,0);
  });
  for(final loss in ['raw','rotation','expiry','return']){
    testWidgets('recognition review private ownership retires on $loss',(tester)async{
      await enter(tester);await tap(tester,'Review approval');
      expect(find.text('Selected decision: Approved'),findsOneWidget);
      switch(loss){
        case 'raw':session.suspendProtectedReads();break;
        case 'rotation':await tester.runAsync(()async{await session.access(rejected:await session.access());});break;
        case 'expiry':clock=clock.add(const Duration(hours:2));await tester.pump(const Duration(milliseconds:300));break;
        default:await tap(tester,'Return to recorded recognition');break;
      }
      await tester.pumpAndSettle();
      expect(find.text('Selected decision: Approved'),findsNothing);
      expect(find.text('Save recognition decision once'),findsNothing);expect(writes,0);
    });
  }
}
