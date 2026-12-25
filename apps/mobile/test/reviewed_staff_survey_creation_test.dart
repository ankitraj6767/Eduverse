import 'dart:async';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,failure,schoolId,restrictedSchool;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _root='/api/v1/schools/$schoolId/staff-surveys',_caps='$_root/capabilities';
const _id='ca02400c-7a20-41a0-8dc1-88ac07076902',_point='$_root/$_id';
const _notice='Confidential, not anonymous. Your staff account is used to prevent duplicate responses. Only sufficiently large combined results are available to authorized staff.';
const _guidance='Ask about school work only. Do not include student or staff names, contact details, health information, or other sensitive personal information.';
const _questions=[
  (prompt:' Choose a process ',choices:[' Written ','Meeting']),
  (prompt:'Choose a time',choices:['Morning','Afternoon']),
];
const _wireQuestions=[
  {'prompt':'Choose a process','choices':['Written','Meeting']},
  {'prompt':'Choose a time','choices':['Morning','Afternoon']},
];
const _receipt={'id':_id,'state':'DRAFT','revision':0};
final _manage={...allowedSchool,'permissions':['surveys.manage']};
final _readOnly={...allowedSchool,'permissions':['surveys.results.read']};
void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter api;
  final school=SchoolMembership.fromJson(_manage);
  late List<Map<String,Object>> members;
  Map<String,Object?>? saved,receiptOverride,pointOverride;
  bool capable=true,unsafePost=false,downgradePost=false,revokeAfterPost=false;
  int postStatus=201,pointStatus=200,proofResponses=0;
  CancelToken? reviewCancel;
  Completer<(int,Object?)>? heldPost;
  Completer<void>? postStarted;
  setUp(()async{
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    directory=SchoolDirectory(dio,session);
    members=[_manage];saved=null;receiptOverride=null;pointOverride=null;
    capable=true;unsafePost=false;downgradePost=false;revokeAfterPost=false;
    postStatus=201;pointStatus=200;proofResponses=0;reviewCancel=null;
    heldPost=null;postStarted=null;
    api=DirectoryAdapter((r){
      if(r.path==_root&&r.method=='POST'){
        final body=r.data as Map<String,Object?>;
        saved={..._receipt,'title':body['title'],'questions':body['questions']};
        if(revokeAfterPost)members=[_readOnly];
        if(heldPost!=null){postStarted?.complete();return heldPost!.future;}
        return(postStatus,receiptOverride??_receipt);
      }
      if(r.path==_point&&r.method=='GET')return(pointStatus,pointOverride??saved);
      return switch(r.path){
        '/api/v1/me/schools'=>(200,members),
        _caps=>(200,{'canManage':capable,'canRespond':false,'canReadResults':false,
          'privacyNotice':_notice,'authorGuidance':_guidance}),
        _=>(404,null),
      };
    });
    dio.httpClientAdapter=api;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control',unsafePost&&r.requestOptions.method=='POST'?'public':'no-store');
      if(downgradePost&&r.requestOptions.method=='POST'&&r.statusCode==201)r.statusCode=200;
      if(reviewCancel!=null&&r.requestOptions.path=='/api/v1/me/schools'&&++proofResponses==2)reviewCancel!.cancel();
      h.next(r);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  StaffSurveyCreationProposal proposal()=>StaffSurveyCreationProposal.prepare(' Synthetic new team survey ',_questions)!;
  Future<ReviewedStaffSurveyCreation> review()=>directory.reviewStaffSurveyCreation(school,proposal(),cancel:CancelToken());
  Future<StaffSurveyCreationOutcome> confirm(ReviewedStaffSurveyCreation r,{bool confirmed=true})=>
    directory.confirmStaffSurveyCreation(school,r,confirmed:confirmed,cancel:CancelToken());
  Future<StaffSurveyCreationOutcome> check(ReviewedStaffSurveyCreation r)=>
    directory.checkStaffSurveyCreation(school,r,cancel:CancelToken());
  int posts()=>api.requests.where((r)=>r.method=='POST').length;
  int points()=>api.requests.where((r)=>r.path==_point).length;
  void noOtherPaths(){
    expect(api.requests.every((r)=>r.path=='/api/v1/me/schools'||r.path==_caps||
      (r.path==_root&&r.method=='POST')||(r.path==_point&&r.method=='GET')),isTrue);
  }

  test('existing author grammar and Java strip preserve ordered draft content',(){
    final p=proposal();
    expect(p.title,'Synthetic new team survey');
    expect(p.questions.map((q)=>q.prompt),['Choose a process','Choose a time']);
    expect(p.questions.first.choices,['Written','Meeting']);
    for(final bad in ['', 'a\u0000b','a\u202eb',List.filled(121,'x').join()]){
      expect(StaffSurveyCreationProposal.prepare(bad,_questions),isNull);
    }
    for(final bad in [
      <({String prompt,List<String> choices})>[],
      [(prompt:'Question',choices:['A',' a '])],
      [(prompt:'Question',choices:['a'])],
      [(prompt:'Question',choices:List.generate(6,(i)=>'Option $i'))],
      List.filled(9,_questions.first),
    ]){
      expect(StaffSurveyCreationProposal.prepare('Good',bad),isNull);
    }
    expect(api.requests,isEmpty);
  });

  test('explicit current review exactly one private201 and exact known point; excludes lists and ballots',()async{
    final r=await review(),same=await review(),before=api.requests.length;
    expect(r.guidance,_guidance);expect(r.privacyNotice,_notice);
    expect(await confirm(r,confirmed:false),StaffSurveyCreationOutcome.notSent);
    expect(api.requests.length,before);
    expect(await confirm(r),StaffSurveyCreationOutcome.recorded);
    expect(r.mayCheck,isFalse);
    expect(await confirm(r),StaffSurveyCreationOutcome.notSent);
    expect(await confirm(same),StaffSurveyCreationOutcome.notSent);
    final sent=api.requests.singleWhere((r)=>r.method=='POST');
    expect(sent.data,{'title':'Synthetic new team survey','questions':_wireQuestions});
    expect(sent.path,_root);expect(sent.followRedirects,isFalse);
    for(final row in api.requests){
      expect(row.headers['Authorization'],'Bearer access-initial');
      expect(row.headers['Cache-Control'],'no-store');
      expect(row.queryParameters,isEmpty);expect(row.followRedirects,isFalse);
    }
    expect(posts(),1);expect(points(),1);noOtherPaths();
  });

  test('review current membership and capability independently, wrong school and cancel final proof',()async{
    final p=proposal();
    expect(directory.canReviewStaffSurveyCreation(SchoolMembership.fromJson(_readOnly)),isFalse);
    final other=SchoolMembership.fromJson({...restrictedSchool,'permissions':['surveys.manage']});
    await expectLater(directory.reviewStaffSurveyCreation(other,p,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    members=[_readOnly];
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    members=[_manage];capable=false;
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    capable=true;reviewCancel=CancelToken();
    await expectLater(directory.reviewStaffSurveyCreation(school,p,cancel:reviewCancel!),throwsA(isA<DirectoryFailure>()));
    expect(reviewCancel!.isCancelled,isTrue);expect(proofResponses,2);
    expect(posts(),0);expect(points(),0);noOtherPaths();
  });

  for(final fault in ['grant','capability','relock']){
    test('$fault after review forbids dispatch',()async{
      final r=await review();
      if(fault=='grant')members=[_readOnly];
      if(fault=='capability')capable=false;
      if(fault=='relock')session.suspendProtectedReads();
      expect(await confirm(r),StaffSurveyCreationOutcome.notSent);
      if(fault=='relock')expect(r.proposal,isNull);
      expect(posts(),0);expect(points(),0);noOtherPaths();
    });
  }

  for(final fault in ['status200','status503','downgrade','cache','wrongId','state','revision','extra','revoke']){
    test('$fault after dispatch cannot establish locator or permit same-proposal replay',()async{
      final r=await review();
      switch(fault){
        case 'status200':postStatus=200;
        case 'status503':postStatus=503;
        case 'downgrade':downgradePost=true;
        case 'cache':unsafePost=true;
        case 'wrongId':receiptOverride={..._receipt,'id':'not-a-uuid'};
        case 'state':receiptOverride={..._receipt,'state':'OPEN'};
        case 'revision':receiptOverride={..._receipt,'revision':1};
        case 'extra':receiptOverride={..._receipt,'title':'Unexpected'};
        case 'revoke':revokeAfterPost=true;
      }
      expect(await confirm(r),StaffSurveyCreationOutcome.uncertain);
      expect(r.mayCheck,isFalse);final count=api.requests.length;
      expect(await check(r),StaffSurveyCreationOutcome.uncertain);
      expect(await confirm(r),StaffSurveyCreationOutcome.notSent);
      expect(api.requests,hasLength(count));
      members=[_manage];
      await expectLater(review(),failure(DirectoryFailureKind.forbidden));
      expect(posts(),1);expect(points(),0);noOtherPaths();
    });
  }

  test('hostile rejected unread response cancellation cannot stall or cancel the caller',()async{
    final r=await review(),caller=CancelToken(),cancelStarted=Completer<void>(),release=Completer<void>();
    final body=StreamController<Uint8List>(onCancel:(){
      if(!cancelStarted.isCompleted)cancelStarted.complete();
      return release.future;
    });
    dio.interceptors.add(InterceptorsWrapper(onResponse:(reply,handler){
      if(reply.requestOptions.method=='POST'){
        reply.headers.set('Cache-Control','public');
        reply.data=ResponseBody(body.stream,201,headers:{
          'content-type':['application/json'],'cache-control':['public'],
        });
      }
      handler.next(reply);
    }));
    try{
      final result=await directory.confirmStaffSurveyCreation(school,r,confirmed:true,cancel:caller)
        .timeout(const Duration(seconds:2));
      expect(result,StaffSurveyCreationOutcome.uncertain);
      await cancelStarted.future.timeout(const Duration(seconds:2));
      expect(release.isCompleted,isFalse);
      expect(caller.isCancelled,isFalse);
      expect(api.requests.singleWhere((request)=>request.method=='POST').cancelToken!.isCancelled,isTrue);
      expect(r.mayCheck,isFalse);expect(await check(r),StaffSurveyCreationOutcome.uncertain);
      expect(posts(),1);expect(points(),0);noOtherPaths();
    }finally{
      release.complete();
      await body.close();
    }
  });

  test('known point unavailable permits GET-only observation, not resend or causal claim',()async{
    final r=await review();pointStatus=503;
    expect(await confirm(r),StaffSurveyCreationOutcome.uncertain);
    expect(r.mayCheck,isTrue);
    final count=api.requests.length;pointStatus=200;
    expect(await check(r),StaffSurveyCreationOutcome.observed);
    expect(api.requests.skip(count).every((r)=>r.method=='GET'),isTrue);
    expect(await confirm(r),StaffSurveyCreationOutcome.notSent);
    expect(posts(),1);expect(points(),2);noOtherPaths();
  });

  for(final field in ['id','state','revision','title','order']){
    test('contradictory exact point $field permanently prevents confirmation',()async{
      final r=await review();
      pointOverride={..._receipt,'title':'Synthetic new team survey','questions':_wireQuestions};
      switch(field){
        case 'id':pointOverride!['id']='ca02400c-7a20-41a0-8dc1-88ac07076903';
        case 'state':pointOverride!['state']='OPEN';
        case 'revision':pointOverride!['revision']=1;
        case 'title':pointOverride!['title']='Other survey';
        case 'order':pointOverride!['questions']=_wireQuestions.reversed.toList();
      }
      expect(await confirm(r),StaffSurveyCreationOutcome.uncertain);
      expect(r.mayCheck,isFalse);pointOverride=null;
      final count=api.requests.length;
      expect(await check(r),StaffSurveyCreationOutcome.uncertain);
      expect(api.requests,hasLength(count));expect(posts(),1);expect(points(),1);noOtherPaths();
    });
  }

  test('rotation while POST is held clears owner synchronously and never attaches returned locator',()async{
    final r=await review();heldPost=Completer<(int,Object?)>();postStarted=Completer<void>();
    final pending=confirm(r);await postStarted!.future;
    final old=await session.access();
    await session.access(rejected:old);
    expect(r.proposal,isNull);expect(r.guidance,isEmpty);expect(r.mayCheck,isFalse);
    heldPost!.complete((201,_receipt));
    expect(await pending,StaffSurveyCreationOutcome.uncertain);
    expect(await check(r),StaffSurveyCreationOutcome.uncertain);
    expect(await confirm(r),StaffSurveyCreationOutcome.notSent);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(posts(),1);expect(points(),0);noOtherPaths();
  });
}
