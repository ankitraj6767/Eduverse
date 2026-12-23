import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState,Scrollable;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _manage='surveys.manage';
final _member={...allowedSchool,'permissions':[_manage]};
final _school=SchoolMembership.fromJson(_member);
const _root='/api/v1/schools/$schoolId/staff-surveys',_caps='$_root/capabilities';
const _id='b0a9846f-2b2c-40da-9c55-3a0b9da92101',_other='b0a9846f-2b2c-40da-9c55-3a0b9da92102';
const _exact='$_root/$_id',_state='$_exact/state';
const _title='Synthetic staff workflow';
const _notice='Confidential, not anonymous. Your staff account is used to prevent duplicate responses. Only sufficiently large combined results are available to authorized staff.';
const _guide='Ask about school work only. Do not include student or staff names, contact details, health information, or other sensitive personal information.';
const _questions=[
  {'prompt':'Choose a team process','choices':['Written','Meeting']},
  {'prompt':'Choose a planning cadence','choices':['Weekly','Monthly']},
];

void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter api;
  late DateTime clock;
  late bool manager,capable,duplicate,rotate,lost,noCommit,lateLoss,wrongReceipt,editLost;
  late String state,title,notice,guidance;
  late int revision;
  late Object questions;
  String? fault;
  setUp(()async{
    clock=now;manager=true;capable=true;duplicate=false;rotate=false;lost=false;noCommit=false;
    lateLoss=false;wrongReceipt=false;editLost=false;state='DRAFT';title=_title;revision=3;
    notice=_notice;guidance=_guide;questions=_questions;fault=null;
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));directory=SchoolDirectory(dio,session);
    api=DirectoryAdapter((r){
      expect(r.followRedirects,isFalse);
      if(r.path=='/api/v1/me/schools'){
        return (200,[manager?_member:{..._member,'permissions':['surveys.respond']},if(duplicate)_member]);
      }
      if(r.path==_caps&&r.method=='GET'){
        return (200,{'canManage':capable,'canRespond':false,'canReadResults':false,'privacyNotice':notice,'authorGuidance':guidance});
      }
      if(r.path==_root&&r.method=='GET'){
        expect(r.queryParameters,{'limit':13});
        return (200,[{'id':_id,'title':title,'state':state,'revision':revision},
          {'id':_other,'title':'Existing open survey','state':'OPEN','revision':1}]);
      }
      if(r.path==_exact&&r.method=='GET'){
        expect(r.queryParameters,isEmpty);
        if(rotate)clock=now.add(const Duration(seconds:280));
        return (200,{'id':_id,'title':title,'state':state,'revision':revision,'questions':questions});
      }
      if(r.path==_exact&&r.method=='PUT'&&editLost)return (503,null);
      if(r.path==_state&&r.method=='PUT'){
        expect(r.queryParameters,isEmpty);expect(r.data,{'state':'OPEN','expectedRevision':3});
        expect(r.headers['Authorization'],'Bearer access-initial');
        if(!noCommit){state='OPEN';revision=4;}
        if(lateLoss)manager=false;
        return lost?(503,null):(200,{'id':wrongReceipt?_other:_id,'state':'OPEN','revision':4});
      }
      throw StateError('Unexpected discovery or mutation');
    });
    dio.httpClientAdapter=api;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control','no-store');
      if(response.requestOptions.path==_exact||response.requestOptions.path==_state){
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
  Future<StaffSurveyPublicationPage> page()=>directory.staffSurveyPublicationDrafts(_school,cancel:CancelToken());
  Future<StaffSurveyPublicationBasis> basis(StaffSurveyPublicationChoice choice)=>
    directory.openStaffSurveyPublication(_school,choice,cancel:CancelToken());
  Future<ReviewedStaffSurveyPublication> review(StaffSurveyPublicationBasis b)=>
    directory.reviewStaffSurveyPublication(_school,b,cancel:CancelToken());
  Future<ReviewedStaffSurveyPublication> prepared()async=>review(await basis((await page()).rows.single));
  Future<StaffSurveyPublicationOutcome> confirm(ReviewedStaffSurveyPublication r)=>
    directory.confirmStaffSurveyPublication(_school,r,cancel:CancelToken());
  Future<StaffSurveyPublicationOutcome> check(ReviewedStaffSurveyPublication r)=>
    directory.checkStaffSurveyPublication(_school,r,cancel:CancelToken());
  int states()=>api.requests.where((r)=>r.path==_state&&r.method=='PUT').length;
  int points()=>api.requests.where((r)=>r.path==_exact&&r.method=='GET').length;

  test('explicit existing DRAFT selection, unchanged definition and one reviewed OPEN CAS plus exact fresh point',()async{
    final list=await page();expect(list.rows.single.title,_title);
    expect(points(),0);expect(states(),0);
    final b=await basis(list.rows.single);expect(b.questions.first.prompt,'Choose a team process');
    expect(b.guidance,_guide);expect(b.privacyNotice,_notice);
    final a=await review(b),held=await review(b);
    expect(states(),0);
    expect(await confirm(a),StaffSurveyPublicationOutcome.recorded);
    expect(states(),1);
    expect(await confirm(a),StaffSurveyPublicationOutcome.notSent);
    expect(await confirm(held),StaffSurveyPublicationOutcome.notSent);
    expect(states(),1);
    expect(api.requests.where((r)=>r.method!='GET').single.path,_state);
    expect(api.requests.where((r)=>r.path.contains('/my-staff-surveys')||r.path.endsWith('/results')),isEmpty);
  });
  test('literal current manager, private capability, duplicate membership and exact content reject stale publication',()async{
    manager=false;await expectLater(page(),throwsA(isA<DirectoryFailure>()));
    manager=true;duplicate=true;await expectLater(page(),throwsA(isA<DirectoryFailure>()));
    duplicate=false;capable=false;await expectLater(page(),throwsA(isA<DirectoryFailure>()));
    capable=true;notice='Anonymous';await expectLater(page(),throwsA(isA<DirectoryFailure>()));
    notice=_notice;guidance='Changed';await expectLater(page(),throwsA(isA<DirectoryFailure>()));
    guidance=_guide;final row=(await page()).rows.single;
    for(final bad in ['age','coding','length','duplicate']){
      fault=bad;await expectLater(basis(row),throwsA(isA<DirectoryFailure>()));
    }
    fault=null;final r=await review(await basis(row));questions=_questions.reversed.toList();
    expect(await confirm(r),StaffSurveyPublicationOutcome.notSent);expect(states(),0);
    questions=_questions;final second=await prepared();revision=4;
    expect(await confirm(second),StaffSurveyPublicationOutcome.notSent);expect(states(),0);
  });
  test('lost publication response may only observe exact known current OPEN next revision, never resend',()async{
    final r=await prepared(),held=await prepared();
    lost=true;noCommit=true;expect(await confirm(r),StaffSurveyPublicationOutcome.uncertain);
    expect(states(),1);expect(await check(r),StaffSurveyPublicationOutcome.uncertain);
    expect(await confirm(held),StaffSurveyPublicationOutcome.notSent);
    expect(await confirm(r),StaffSurveyPublicationOutcome.notSent);
    state='OPEN';revision=4;
    expect(await check(r),StaffSurveyPublicationOutcome.observed);
    expect(states(),1);expect((await page()).rows,isEmpty);
  });
  test('later CLOSED or contradictory immutable successor cannot permit retry or later regression',()async{
    final r=await prepared();lost=true;
    expect(await confirm(r),StaffSurveyPublicationOutcome.uncertain);
    state='CLOSED';revision=5;
    expect(await check(r),StaffSurveyPublicationOutcome.uncertain);expect(r.mayCheck,isFalse);
    final before=points();state='OPEN';revision=4;
    expect(await check(r),StaffSurveyPublicationOutcome.uncertain);expect(points(),before);expect(states(),1);
  });
  test('wrong receipt requires explicit noncausal exact read and question-order disagreement stays neutral',()async{
    final r=await prepared();wrongReceipt=true;
    expect(await confirm(r),StaffSurveyPublicationOutcome.uncertain);expect(states(),1);
    questions=_questions.reversed.toList();
    expect(await check(r),StaffSurveyPublicationOutcome.uncertain);expect(r.mayCheck,isFalse);
    questions=_questions;expect(await check(r),StaffSurveyPublicationOutcome.uncertain);expect(states(),1);
  });
  test('uncertain prior exact DRAFT edit attempt at same revision prevents publication',()async{
    final r=await prepared();
    final editList=await directory.staffSurveyDraftsForEdit(_school,cancel:CancelToken());
    final saved=await directory.openStaffSurveyDraftEditor(_school,editList.drafts.single,cancel:CancelToken());
    final edit=directory.reviewStaffSurveyDraftEdit(_school,saved,'Different title',[
      (prompt:'Choose a team process',choices:['Written','Meeting']),
    ]);
    editLost=true;
    expect(await directory.saveReviewedStaffSurveyDraftEdit(_school,edit,cancel:CancelToken()),StaffSurveyDraftEditResult.uncertain);
    expect(await confirm(r),StaffSurveyPublicationOutcome.notSent);expect(states(),0);
    expect((await page()).rows,isEmpty);
  });
  test('a previously prepared exact DRAFT edit cannot send after uncertain publication',()async{
    final r=await prepared();
    final editList=await directory.staffSurveyDraftsForEdit(_school,cancel:CancelToken());
    final saved=await directory.openStaffSurveyDraftEditor(_school,editList.drafts.single,cancel:CancelToken());
    final edit=directory.reviewStaffSurveyDraftEdit(_school,saved,'Different title',[
      (prompt:'Choose a team process',choices:['Written','Meeting']),
    ]);
    lost=true;noCommit=true;editLost=true;
    expect(await confirm(r),StaffSurveyPublicationOutcome.uncertain);
    expect(states(),1);
    expect(await directory.saveReviewedStaffSurveyDraftEdit(_school,edit,cancel:CancelToken()),StaffSurveyDraftEditResult.notSent);
    expect(api.requests.where((r)=>r.path==_exact&&r.method=='PUT'),isEmpty);
    expect(await check(r),StaffSurveyPublicationOutcome.uncertain);
    expect(await confirm(r),StaffSurveyPublicationOutcome.notSent);
    expect(states(),1);
  });
  test('late grant loss or token rotation withholds result and no stale retry after relock',()async{
    final r=await prepared();lateLoss=true;
    expect(await confirm(r),StaffSurveyPublicationOutcome.uncertain);expect(states(),1);
    expect(await check(r),StaffSurveyPublicationOutcome.uncertain);
    final epoch=session.suspendProtectedReads();await session.resumeProtectedReads(epoch,revalidate:false);
    expect(await confirm(r),StaffSurveyPublicationOutcome.notSent);expect(states(),1);
  });
  test('same-generation bearer rotation during fresh exact DRAFT proof blocks publication',()async{
    final r=await prepared();rotate=true;
    expect(await confirm(r),StaffSurveyPublicationOutcome.notSent);expect(states(),0);
  });

  testWidgets('explicit manager publication route, one uncertain CAS and exact read-only recovery',(tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    int surveyReads()=>api.requests.where((r)=>r.path.startsWith(_root)&&r.method=='GET').length;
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
    Future<void> tap(String label,String expected,{double step=140,bool scrollExpected=false})async{
      final target=find.text(label);await expose(target,step:step);
      await tester.runAsync(()async{await tester.tap(target.hitTestable());});
      for(var i=0;i<100;i++){
        await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
        await tester.pump(const Duration(milliseconds:10));
        if(find.text(expected).evaluate().isNotEmpty){break;}
      }
      if(scrollExpected){await expose(find.text(expected));}
      expect(scrollExpected?find.text(expected).hitTestable():find.text(expected),findsOneWidget);
    }

    const entry='Review staff survey publication',heading='Review publication of one private staff survey';
    const loadLabel='Load current unpublished staff survey drafts';
    await tap('Oak Grove','School tools · Read only');
    await tap(entry,heading);
    expect(surveyReads(),0);expect(states(),0);
    await tap(loadLabel,_title,scrollExpected:true);
    expect(find.text('Existing open survey'),findsNothing);expect(points(),0);
    await tap(_title,'Check exact saved draft for publication',scrollExpected:true);
    expect(points(),0);expect(states(),0);
    await tap('Check exact saved draft for publication','Exact saved title: $_title',scrollExpected:true);
    await tap('Review unchanged private draft for opening','I confirm opening this exact unchanged staff survey once.',scrollExpected:true);
    expect(states(),0);
    await tap('I confirm opening this exact unchanged staff survey once.','Confirm exact staff survey publication',scrollExpected:true);
    lost=true;
    await tap('Confirm exact staff survey publication','The publication outcome could not be verified. Do not resend. Check this exact survey only.');
    expect(states(),1);expect(find.text('Confirm exact staff survey publication'),findsNothing);
    final checkedBefore=points();
    await tap('Check exact recorded publication only','A matching OPEN survey and exact unchanged next revision were observed in a read-only check. This does not prove which attempt opened it or any staff response.');
    expect(points(),checkedBefore+1);expect(states(),1);
    expect(api.requests.where((r)=>r.method!='GET').single.path,_state);
    final beforeReturn=surveyReads();
    await tap('Return to school tools','School tools · Read only',step:-140);
    await tap(entry,heading);
    expect(surveyReads(),beforeReturn);expect(find.text(_title),findsNothing);
    await tap(loadLabel,'No available draft was returned on this page.',scrollExpected:true);
    expect(states(),1);expect(find.text(_id),findsNothing);
    expect(api.requests.where((r)=>r.path.contains('/my-staff-surveys')||r.path.endsWith('/results')||r.path.contains('/responses')),isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);expect(find.text(_title),findsNothing);
    expect(states(),1);
  });
}

