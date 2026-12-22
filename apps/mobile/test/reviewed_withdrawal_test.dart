import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstId;
import 'class_roster_test.dart' show firstClassId,member,studentAt;
import 'my_children_test.dart' show membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now;

const _author='enrollment_withdrawal.draft',_reviewer='enrollment_withdrawal.approve';
const _grants=['academics.read','academics.manage','students.read',_author,_reviewer];
Map<String,Object?> _member([List<String> permissions=_grants])=>{...member,'permissions':permissions};
final _student=studentAt(1),_other=studentAt(2);
const _students='/api/v1/schools/$schoolId/students';
final _history='$_students/${_student['id']}/placements';
final _placementRoot='/api/v1/schools/$schoolId/academic-years/$firstId/classes/$firstClassId/students/${_student['id']}/withdrawal-intents';
final _wholeRoot='$_students/${_student['id']}/withdrawal-intents';
const _intent='a127f266-0000-4000-8000-000000000005',_approval='a127f266-0000-4000-8000-000000000006';
const _row={'yearId':firstId,'yearLabel':'Synthetic year','startsOn':'2029-01-01','endsOn':'2029-12-31',
  'classId':firstClassId,'classLabel':'Synthetic class','section':'A'};
final _day=DateTime.utc(2029,7,2);
Map<String,Object?> evidence({bool whole=false,int revision=1})=>{
  'schoolId':schoolId,'studentId':_student['id'],'scope':whole?'SCHOOL':'PLACEMENT',
  'yearId':whole?null:firstId,'classId':whole?null:firstClassId,'intentId':_intent,'revision':revision,
  'reviewedOn':'2029-07-01','reviewedTimezone':'UTC','effectiveOn':'2029-07-02','effectiveOnset':'2029-07-02T00:00:00Z',
};
Map<String,Object?> receipt()=>{'intent':evidence(),'approvalId':_approval,'approvedAt':'2029-07-01T12:00:00Z'};

class _Adapter extends DirectoryAdapter {
  _Adapter():super((r)=>switch(r.path){
    membershipPath=>(200,[_member()]),_students=>(200,[_student,_other]),
    _ when r.path==_history=>(200,[_row]),_ =>(404,null),
  });
  List<String> permissions=_grants;
  bool enabled=true,lost=false,lateRevocation=false,range=false;
  String? malformed;
  String cache='no-store',fingerprint='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  Map<String,Object?>? current;
  Map<String,Object?>? approved;
  int posts=0;
  @override
  Future<ResponseBody> fetch(RequestOptions options,Stream<Uint8List>? data,Future<void>? cancel)async{
    if(options.path==membershipPath){
      requests.add(options);
      return ResponseBody.fromString(jsonEncode([_member(permissions)]),200,headers:{
        'content-type':['application/json'],'cache-control':['no-store'],
      });
    }
    if(!options.path.contains('/withdrawal-intents'))return super.fetch(options,data,cancel);
    requests.add(options);
    final path=options.path,whole=path.startsWith(_wholeRoot),root=whole?_wholeRoot:_placementRoot;
    var status=200;
    Object? body;
    if(path.endsWith('/draft-availability')||path.endsWith('/review-availability')){
      status=enabled?204:404;
    }else if(options.method=='POST'){
      posts++;
      if(path.endsWith('/approval')){
        approved=receipt();body=approved;status=201;
      }else{
        current=evidence(whole:whole,revision:path.endsWith('/revisions')?2:1);body=current;status=201;
      }
      if(lateRevocation)permissions=['academics.read','academics.manage','students.read'];
      if(lost)throw DioException(requestOptions:options,type:DioExceptionType.connectionError);
    }else if(path=='$root/current'){
      status=current==null?404:200;body=current;
    }else if(path=='$root/$_intent/review'){
      body={'intent':evidence(whole:whole),'fingerprint':fingerprint};
    }else if(path=='$root/$_intent/approval/1'){
      status=approved==null?404:200;body=approved;
    }else{status=404;}
    final raw=status==204?'':(malformed!=null&&status==200?malformed!:jsonEncode(body));
    return ResponseBody.fromString(raw,status,headers:{
      'content-type':['application/json'],'cache-control':[cache],
      if(range)'content-range':['bytes 0-1/2'],
    });
  }
}

void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _Adapter adapter;
  final school=SchoolMembership.fromJson(_member());
  setUp(()async{
    session=WorkspaceSession(FakeAuth(),MemoryVault(),now:()=>now);
    adapter=_Adapter();dio=Dio(BaseOptions(baseUrl:'https://api.example.test'))..httpClientAdapter=adapter;
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<(StudentPlacementLink,StudentPlacement)> choose()async{
    final learner=(await directory.students(school)).students.first.placement!;
    final placement=(await directory.studentPlacements(school,learner)).single;
    return(learner,placement);
  }
  test('only exact existing learner and placement scope, default-off and role denied remain hidden',()async{
    final(learner,placement)=await choose();
    final scope=directory.knownWithdrawalScope(school,learner,placement:placement);
    adapter.enabled=false;
    expect(await directory.reviewedWithdrawalAvailable(school,scope,WithdrawalMode.author,cancel:CancelToken()),isFalse);
    adapter.enabled=true;
    expect(await directory.reviewedWithdrawalAvailable(school,scope,WithdrawalMode.reviewer,cancel:CancelToken()),isTrue);
    adapter.permissions=['academics.read','academics.manage','students.read'];
    expect(await directory.reviewedWithdrawalAvailable(school,scope,WithdrawalMode.author,cancel:CancelToken()),isFalse);
    expect(adapter.posts,0);
    expect(()=>SchoolDirectory(dio,session).knownWithdrawalScope(school,learner,placement:placement),throwsA(anything));
  });
  test('one school-wide draft send and exact authorized fresh readback',()async{
    final(learner,_)=await choose();
    final scope=directory.knownWithdrawalScope(school,learner);
    final review=await directory.prepareAuthoredWithdrawal(school,scope,_day,cancel:CancelToken());
    final result=await directory.confirmReviewedWithdrawal(school,review,cancel:CancelToken());
    expect(result.disposition,WithdrawalDisposition.recorded);expect(result.intent?.intentId,_intent);
    expect(adapter.posts,1);
    final post=adapter.requests.singleWhere((request)=>request.method=='POST');
    expect(post.path,_wholeRoot);expect(post.followRedirects,isFalse);
    expect(post.data,{'effectiveOn':'2029-07-02'});
    expect((await directory.confirmReviewedWithdrawal(school,review,cancel:CancelToken())).disposition,WithdrawalDisposition.uncertain);
    expect(adapter.posts,1);
  });
  test('lost generated intent ID or late grant change only permits GET recovery',()async{
    final(learner,placement)=await choose();
    final scope=directory.knownWithdrawalScope(school,learner,placement:placement);
    adapter.lost=true;
    final review=await directory.prepareAuthoredWithdrawal(school,scope,_day,cancel:CancelToken());
    final result=await directory.confirmReviewedWithdrawal(school,review,cancel:CancelToken());
    expect(result.disposition,WithdrawalDisposition.uncertain);
    expect(adapter.posts,1);
    final recovered=await directory.checkReviewedWithdrawal(school,review,cancel:CancelToken());
    expect(recovered.disposition,WithdrawalDisposition.observed);expect(recovered.intent?.intentId,_intent);expect(adapter.posts,1);
    adapter.permissions=['academics.read','academics.manage','students.read'];
    expect((await directory.checkReviewedWithdrawal(school,review,cancel:CancelToken())).disposition,WithdrawalDisposition.uncertain);
    expect(adapter.posts,1);
  });
  test('independent exact proof and historical receipt, no stale approval send',()async{
    final(learner,placement)=await choose();
    final scope=directory.knownWithdrawalScope(school,learner,placement:placement);
    final stale=await directory.prepareWithdrawalApproval(school,scope,_intent,cancel:CancelToken());
    adapter.fingerprint='bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
    expect((await directory.confirmReviewedWithdrawal(school,stale,cancel:CancelToken())).disposition,WithdrawalDisposition.notSent);
    expect(adapter.posts,0);
    final review=await directory.prepareWithdrawalApproval(school,scope,_intent,cancel:CancelToken());
    final result=await directory.confirmReviewedWithdrawal(school,review,cancel:CancelToken());
    expect(result.disposition,WithdrawalDisposition.recorded);expect(result.approval?.approvalId,_approval);
    expect(adapter.posts,1);
    final historical=await directory.readKnownWithdrawalReceipt(school,scope,_intent,1,cancel:CancelToken());
    expect(historical.approvalId,_approval);expect(adapter.posts,1);
  });

  test('unresolved author dispatch fences opposing pre-reviewed approval and re-entered revision until exact observed recovery',()async{
    final(learner,placement)=await choose();
    final scope=directory.knownWithdrawalScope(school,learner,placement:placement);
    // Synthetic different-author eligible reviewer proof is already held;
    // it cannot be dispatched against this unresolved local scope.
    final held=await directory.prepareWithdrawalApproval(school,scope,_intent,cancel:CancelToken());
    final first=await directory.prepareAuthoredWithdrawal(school,scope,_day,cancel:CancelToken());
    adapter.lost=true;
    expect((await directory.confirmReviewedWithdrawal(school,first,cancel:CancelToken())).disposition,
      WithdrawalDisposition.uncertain);
    final reopened=directory.knownWithdrawalScope(school,learner,placement:placement);
    expect(directory.reviewedWithdrawalMutationFenced(school,reopened),isTrue);
    expect((await directory.confirmReviewedWithdrawal(school,held,cancel:CancelToken())).disposition,
      WithdrawalDisposition.notSent);
    final current=await directory.readAuthoredWithdrawal(school,reopened,cancel:CancelToken());
    await expectLater(directory.prepareAuthoredWithdrawal(school,reopened,_day,prior:current,
      cancel:CancelToken()),throwsA(anything));
    await expectLater(directory.prepareWithdrawalApproval(school,reopened,_intent,cancel:CancelToken()),throwsA(anything));
    expect(adapter.posts,1);
    final observed=await directory.checkReviewedWithdrawal(school,first,cancel:CancelToken());
    expect(observed.disposition,WithdrawalDisposition.observed);
    expect(directory.reviewedWithdrawalMutationFenced(school,reopened),isFalse);
    // A new explicit author revision can proceed after current exact evidence;
    // the original attempted review object itself can never dispatch again.
    adapter.lost=false;
    final next=await directory.prepareAuthoredWithdrawal(school,reopened,_day,prior:current,cancel:CancelToken());
    expect((await directory.confirmReviewedWithdrawal(school,next,cancel:CancelToken())).disposition,
      WithdrawalDisposition.recorded);
    expect(adapter.posts,2);
  });
  test('old recovery cannot clear a newer unresolved exact-scope fence',()async{
    final(learner,placement)=await choose();
    final scope=directory.knownWithdrawalScope(school,learner,placement:placement);
    final first=await directory.prepareAuthoredWithdrawal(school,scope,_day,cancel:CancelToken());
    expect((await directory.confirmReviewedWithdrawal(school,first,cancel:CancelToken())).disposition,
      WithdrawalDisposition.recorded);
    final current=await directory.readAuthoredWithdrawal(school,scope,cancel:CancelToken());
    final revision=await directory.prepareAuthoredWithdrawal(school,scope,_day,prior:current,cancel:CancelToken());
    adapter.lost=true;
    expect((await directory.confirmReviewedWithdrawal(school,revision,cancel:CancelToken())).disposition,
      WithdrawalDisposition.uncertain);
    // Simulate stale evidence showing the earlier exact revision. A successful
    // old observed lookup must not unlock the newer uncertain operation.
    adapter.current=evidence();
    expect((await directory.checkReviewedWithdrawal(school,first,cancel:CancelToken())).disposition,
      WithdrawalDisposition.observed);
    expect(directory.reviewedWithdrawalMutationFenced(school,scope),isTrue);
    expect(adapter.posts,2);
  });

  test('duplicate fields, wrong scope, decimal revision, range and stale cache cannot review',()async{
    final(learner,placement)=await choose();
    final scope=directory.knownWithdrawalScope(school,learner,placement:placement);
    adapter.current=evidence();
    final valid=jsonEncode(evidence());
    for(final wrong in [
      valid.replaceFirst('"revision":1','"revision":1,"revision":2'),
      valid.replaceFirst('"revision":1','"revision":1.0'),
      jsonEncode({...evidence(),'yearId':null}),
      jsonEncode({...evidence(),'studentId':_other['id']}),
    ]){
      adapter.malformed=wrong;
      await expectLater(directory.readAuthoredWithdrawal(school,scope,cancel:CancelToken()),throwsA(anything));
    }
    adapter.malformed=null;adapter.range=true;
    expect(await directory.reviewedWithdrawalAvailable(school,scope,WithdrawalMode.author,cancel:CancelToken()),isFalse);
    adapter.range=false;adapter.cache='public, no-store';
    expect(await directory.reviewedWithdrawalAvailable(school,scope,WithdrawalMode.author,cancel:CancelToken()),isFalse);
    expect(adapter.posts,0);
  });
}
