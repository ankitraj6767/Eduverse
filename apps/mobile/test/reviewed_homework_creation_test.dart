import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/homework_creation_proof.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstId;
import 'assigned_classes_test.dart' show firstAssignment,membershipPath,myClassesPath;
import 'class_roster_test.dart' show firstClassId;
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId,failure;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _class='/api/v1/schools/$schoolId/academic-years/$firstId/classes/$firstClassId';
const _options='$_class/homework-options',_root='$_class/homework/reviewed-creation';
const _term='df120000-0000-4000-8000-000000000100',_subject='df120000-0000-4000-8000-000000000101';
const _operation='df120000-0000-4000-8000-000000000199';
const _actor='synthetic-homework-manager',_due='2028-02-29';
const _title='Synthetic private task';
const _instructions='Fictional lesson 🧪.\nWrite one observation.';
const _scope=[schoolId,firstId,firstClassId];
final _manager={...allowedSchool,'permissions':['academics.assignments.manage']};
final _school=SchoolMembership.fromJson(_manager);
final _fingerprint=HomeworkCreationProof.fingerprint(_actor,_scope,_operation,_term,_subject,
    _due,_title,_instructions);
final _homeworkId=HomeworkCreationProof.homeworkId(_actor,_scope,_operation);
final _intent={'termId':_term,'subjectId':_subject,'dueOn':_due,'title':_title,'instructions':_instructions};
final _review={'schoolId':schoolId,'yearId':firstId,'classId':firstClassId,..._intent,
  'termStartsOn':'2028-02-28','termEndsOn':'2028-02-29',
  'operationId':_operation,'expectedFingerprint':_fingerprint};
final _receipt={'schoolId':schoolId,'yearId':firstId,'classId':firstClassId,
  'operationId':_operation,'homeworkId':_homeworkId,'intentFingerprint':_fingerprint};
String _bearer()=> 'a.${base64Url.encode(utf8.encode(jsonEncode({'sub':_actor}))).replaceAll('=','')}.b';

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter adapter;
  late bool grant,assigned,manage,changedTerm,lost,recorded,loseAfterSend,receiptUnavailable;
  late Map<String,Object?> review,confirmation,observed;
  String? wireFault;
  setUp(()async{
    grant=true;assigned=true;manage=true;changedTerm=false;lost=false;recorded=false;
    loseAfterSend=false;receiptUnavailable=false;wireFault=null;
    review={..._review};confirmation={..._receipt};observed={..._receipt};
    session=WorkspaceSession(FakeAuth()..login=issued(_bearer(),refresh:'refresh-initial'),
      MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    directory=SchoolDirectory(dio,session);
    adapter=DirectoryAdapter((r){
      expect(r.followRedirects,isFalse);
      expect(r.headers['Authorization'],'Bearer ${_bearer()}');
      if(r.path==membershipPath)return (200,[grant?_manager:{..._manager,'permissions':['academics.assignments.read','academics.manage']}]);
      if(r.path==myClassesPath)return (200,[if(assigned)firstAssignment]);
      if(r.path==_options){
        expect(r.method,'GET');expect(r.queryParameters,isEmpty);
        return (200,{'canManage':manage,'terms':[{'id':_term,'label':'Term one',
          'startsOn':'2028-02-28','endsOn':changedTerm?'2028-03-01':'2028-02-29'}],
          'subjects':[{'id':_subject,'code':'MATH','label':'Mathematics'}]});
      }
      if(r.path=='$_root/review'||r.path=='$_root/confirm'){
        expect(r.method,'POST');expect(r.queryParameters,isEmpty);
        final value=r.data is String?jsonDecode(r.data as String):r.data;
        if(r.path.endsWith('/review')){
          expect(value,_intent);
          return (200,review);
        }
        expect(value,{..._intent,'operationId':_operation,'expectedFingerprint':_fingerprint});
        recorded=true;
        if(loseAfterSend)grant=false;
        return lost?(503,null):(201,confirmation);
      }
      if(r.path=='$_root/receipts/$_operation'){
        expect(r.method,'GET');expect(r.queryParameters,isEmpty);expect(r.data,isNull);
        return recorded&&!receiptUnavailable?(200,observed):(404,null);
      }
      throw StateError('Unexpected discovery or write path');
    });
    dio.httpClientAdapter=adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control','no-store');
      if(r.requestOptions.path.startsWith(_root)){
        if(wireFault=='age')r.headers.set('Age','2');
        if(wireFault=='duplicate')r.headers.set('Cache-Control',['no-store','no-store']);
        if(wireFault=='encoding')r.headers.set('Content-Encoding','br');
        if(wireFault=='length')r.headers.set('Content-Length','1');
      }
      h.next(r);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<AssignedClass> selected()async=>(await directory.myClasses(_school)).single;
  Future<HomeworkCreationChoices> choices(AssignedClass course)=>
    directory.homeworkCreationChoices(_school,course,cancel:CancelToken());
  HomeworkCreationProposal proposal(HomeworkCreationChoices choices)=>
    HomeworkCreationProposal.prepare(choices,choices.terms.single,choices.subjects.single,_due,_title,_instructions)!;
  Future<ReviewedHomeworkCreation> prepare(AssignedClass course)async=>
    directory.reviewHomeworkCreation(_school,course,proposal(await choices(course)),cancel:CancelToken());
  Future<HomeworkCreationOutcome> send(AssignedClass course,ReviewedHomeworkCreation review)=>
    directory.confirmHomeworkCreation(_school,course,review,cancel:CancelToken());
  Future<HomeworkCreationOutcome> check(AssignedClass course,ReviewedHomeworkCreation review)=>
    directory.checkHomeworkCreation(_school,course,review,cancel:CancelToken());
  int confirms()=>adapter.requests.where((r)=>r.path=='$_root/confirm').length;
  int receipts()=>adapter.requests.where((r)=>r.path.startsWith('$_root/receipts/')).length;
  int optionReads()=>adapter.requests.where((r)=>r.path==_options).length;

  test('independently framed native Unicode intent and deterministic row golden vector',(){
    expect(_fingerprint,'fa4962052263224560d03aecf3ab7ef15db6681c43bba15e8004b4e77e71ef1b');
    expect(_homeworkId,'c7d1584d-d443-8496-bba6-ecd66fd7f565');
    expect(HomeworkCreationProof.nonce('df120000-0000-1000-8000-000000000199'),isFalse);
    expect(()=>HomeworkCreationProof.fingerprint(_actor,_scope,_operation,_term,_subject,
      _due,_title,String.fromCharCode(0xd800)),throwsFormatException);
    expect(()=>HomeworkCreationProof.fingerprint(_actor,_scope,_operation,_term,_subject,
      _due,_title,'invalid\u0000'),throwsFormatException);
  });
  test('exact typed assigned scope, one reviewed confirmation plus independent native receipt',()async{
    final course=await selected(),options=await choices(course);
    expect(options.terms.single.label,'Term one');expect(options.subjects.single.label,'Mathematics');
    expect(confirms(),0);
    expect(HomeworkCreationProposal.prepare(options,options.terms.single,options.subjects.single,
      '2028-03-03',_title,_instructions),isNull);
    expect(HomeworkCreationProposal.prepare(options,options.terms.single,options.subjects.single,
      _due,'bad\u0000',_instructions),isNull);
    final reviewed=await directory.reviewHomeworkCreation(_school,course,proposal(options),cancel:CancelToken());
    final stale=await directory.reviewHomeworkCreation(_school,course,proposal(options),cancel:CancelToken());
    expect(confirms(),0);expect(receipts(),0);
    expect(await send(course,reviewed),HomeworkCreationOutcome.recorded);
    expect(confirms(),1);expect(receipts(),1);
    expect(await send(course,reviewed),HomeworkCreationOutcome.notSent);
    expect(await send(course,stale),HomeworkCreationOutcome.notSent);
    expect(confirms(),1);
    await choices(course); // New explicit reviewed creation is allowed.
    expect(adapter.requests.where((r)=>r.method!='GET').every((r)=>
      r.path=='$_root/review'||r.path=='$_root/confirm'),isTrue);
  });
  test('native malformed review or stale term, current grant loss and relock stop before confirmation',()async{
    final course=await selected(),options=await choices(course);
    final p=proposal(options);
    for(final bad in [
      {..._review,'title':'different'}, {..._review,'termEndsOn':'2028-03-01'},
      {..._review,'operationId':'df120000-0000-1000-8000-000000000199'},
      {..._review,'expectedFingerprint':List.filled(64,'a').join()},
      {..._review,'schoolId':_term},
    ]){
      review=bad;
      await expectLater(directory.reviewHomeworkCreation(_school,course,p,cancel:CancelToken()),
        failure(DirectoryFailureKind.invalidResponse));
    }
    review={..._review};wireFault='duplicate';
    await expectLater(directory.reviewHomeworkCreation(_school,course,p,cancel:CancelToken()),
      failure(DirectoryFailureKind.invalidResponse));
    wireFault=null;
    final exact=await prepare(course);
    changedTerm=true;
    expect(await send(course,exact),HomeworkCreationOutcome.notSent);
    changedTerm=false;grant=false;
    expect(await send(course,exact),HomeworkCreationOutcome.notSent);
    grant=true;session.suspendProtectedReads();
    expect(await send(course,exact),HomeworkCreationOutcome.notSent);
    expect(confirms(),0);
  });
  test('lost confirmation retains class fence; immutable receipt recovery ignores changed term eligibility',()async{
    final course=await selected(),exact=await prepare(course);lost=true;
    expect(await send(course,exact),HomeworkCreationOutcome.uncertain);
    expect(confirms(),1);expect(receipts(),0);
    await expectLater(choices(course),failure(DirectoryFailureKind.forbidden));
    changedTerm=true;manage=false;
    final optionsBefore=optionReads();
    receiptUnavailable=true;
    expect(await check(course,exact),HomeworkCreationOutcome.uncertain);
    receiptUnavailable=false;
    observed={..._receipt,'intentFingerprint':List.filled(64,'f').join()};
    expect(await check(course,exact),HomeworkCreationOutcome.uncertain);
    observed={..._receipt};
    expect(await check(course,exact),HomeworkCreationOutcome.observed);
    expect(optionReads(),optionsBefore);
    expect(await send(course,exact),HomeworkCreationOutcome.notSent);
    expect(confirms(),1);expect(receipts(),3);
    expect(adapter.requests.where((r)=>r.path=='$_class/homework'),isEmpty);
  });
  test('wrong confirmation locator or late grant loss yields unknown only, never a resend',()async{
    final course=await selected(),exact=await prepare(course);
    confirmation={..._receipt,'homeworkId':_subject};loseAfterSend=true;
    expect(await send(course,exact),HomeworkCreationOutcome.uncertain);
    expect(await check(course,exact),HomeworkCreationOutcome.uncertain);
    expect(confirms(),1);expect(receipts(),0);
    grant=true;wireFault='age';
    expect(await check(course,exact),HomeworkCreationOutcome.uncertain);
    wireFault=null;session.suspendProtectedReads();
    expect(await check(course,exact),HomeworkCreationOutcome.uncertain);
    expect(confirms(),1);
  });
}
