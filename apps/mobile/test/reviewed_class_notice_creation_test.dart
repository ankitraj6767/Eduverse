import 'dart:async';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'assigned_classes_test.dart' show firstAssignment,membershipPath,myClassesPath,secondAssignment;
import 'academic_browse_test.dart' show firstId;
import 'class_roster_test.dart' show firstClassId,secondClassId;
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _root='/api/v1/schools/$schoolId/announcements';
const _notice='7daa7ca4-3c00-4306-abcd-000000000081';
const _point='$_root/$_notice';
void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter adapter;
  late SchoolMembership school;
  late AssignedClass assigned;
  late bool allowed,enabled,assignment,dropReceipt,wrongScope,lateLoss,pointUnavailable,wrongPoint,broadManager,lateAssignmentLoss;
  late Map<String,Object?> row;
  late int writes;
  Completer<(int,Object?)>? held;
  setUp(()async{
    allowed=true;enabled=true;assignment=true;dropReceipt=false;wrongScope=false;lateLoss=false;
    pointUnavailable=false;wrongPoint=false;broadManager=false;lateAssignmentLoss=false;held=null;writes=0;
    row={'id':_notice,'yearId':firstId,'classId':firstClassId,'title':'Class notice','body':'Bring a notebook.',
      'state':'DRAFT','revision':0,'publishedAt':null};
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('rotated'),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    adapter=DirectoryAdapter((r)async{
      if(r.path==membershipPath)return (200,[{...allowedSchool,'permissions':allowed?['announcements.manage',if(broadManager)'academics.manage']:<String>[]}]);
      if(r.path==myClassesPath)return (200,[if(assignment)firstAssignment,secondAssignment]);
      if(r.path=='$_root/capabilities')return enabled?(200,{'canRead':true,'canManage':true,'schoolWideManage':false}):(403,null);
      if(r.path==_root&&r.method=='POST'){
        expect(r.queryParameters,isEmpty);
        expect(r.data,{'yearId':firstId,'classId':firstClassId,'title':'Class notice','body':'Bring a notebook.'});
        writes++;
        if(held!=null)return held!.future;
        if(lateLoss)allowed=false;
        if(lateAssignmentLoss)assignment=false;
        return dropReceipt?(503,null):(201,wrongScope?{...row,'classId':secondClassId}:row);
      }
      if(r.path==_point&&r.method=='GET'){
        expect(r.queryParameters,{'year':firstId,'schoolClass':firstClassId});
        return pointUnavailable?(503,null):(200,wrongPoint?{...row,'revision':1}:row);
      }
      throw StateError('Unexpected class notice route: ${r.path}');
    });
    dio.httpClientAdapter=adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){r.headers.set('Cache-Control','no-store');h.next(r);}));
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
    school=(await directory.memberships()).single;
    assigned=(await directory.myClasses(school)).first;
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<ReviewedClassNoticeCreation> review({CancelToken? cancel})async=>
    directory.reviewClassNoticeCreation(school,assigned,await session.access(),' Class notice ',' Bring a notebook. ',cancel:cancel??CancelToken());
  Future<ClassNoticeCreationOutcome> confirm(ReviewedClassNoticeCreation value,{bool confirmed=true})=>
    directory.confirmClassNoticeCreation(school,value,confirmed:confirmed,cancel:CancelToken());
  Future<ClassNoticeCreationOutcome> check(ReviewedClassNoticeCreation value)=>
    directory.checkClassNoticeCreation(school,value,cancel:CancelToken());

  test('exact assigned class draft receipt and current readback, one local send only',()async{
    final a=await review(),b=await review();
    expect(a.text,(title:'Class notice',body:'Bring a notebook.'));
    expect(await confirm(a,confirmed:false),ClassNoticeCreationOutcome.notSent);
    expect(await confirm(a),ClassNoticeCreationOutcome.recorded);
    expect(await confirm(a),ClassNoticeCreationOutcome.notSent);
    expect(await confirm(b),ClassNoticeCreationOutcome.notSent);
    expect(writes,1);expect(adapter.requests.where((r)=>r.path==_point),hasLength(1));
    expect(adapter.requests.where((r)=>r.method=='PUT'),isEmpty);
  });
  for(final loss in ['grant','assignment','module']){
    test('fresh exact scope denies class draft creation on $loss',()async{
      final value=await review();
      if(loss=='grant'){allowed=false;}
      else if(loss=='assignment'){assignment=false;}
      else{enabled=false;}
      expect(await confirm(value),ClassNoticeCreationOutcome.notSent);expect(writes,0);
    });
  }
  test('wrong class receipt or missing receipt cannot become arbitrary recovery',()async{
    final value=await review();
    wrongScope=true;
    expect(await confirm(value),ClassNoticeCreationOutcome.uncertain);
    expect(await check(value),ClassNoticeCreationOutcome.uncertain);
    expect(await confirm(value),ClassNoticeCreationOutcome.notSent);
    expect(adapter.requests.where((r)=>r.path==_point),isEmpty);expect(writes,1);
  });
  test('lost creation response cannot scan or resend',()async{
    final value=await review();dropReceipt=true;
    expect(await confirm(value),ClassNoticeCreationOutcome.uncertain);
    expect(await check(value),ClassNoticeCreationOutcome.uncertain);
    expect(await confirm(value),ClassNoticeCreationOutcome.notSent);
    expect(adapter.requests.where((r)=>r.path==_point),isEmpty);expect(writes,1);
  });
  test('known receipt permits only exact scoped current point check',()async{
    final value=await review();pointUnavailable=true;
    expect(await confirm(value),ClassNoticeCreationOutcome.uncertain);
    expect(value.mayCheck,isTrue);pointUnavailable=false;
    expect(await check(value),ClassNoticeCreationOutcome.observed);
    expect(await confirm(value),ClassNoticeCreationOutcome.notSent);expect(writes,1);
  });
  test('post-write grant loss prevents verified receipt and point recovery',()async{
    final value=await review();lateLoss=true;
    expect(await confirm(value),ClassNoticeCreationOutcome.uncertain);
    expect(await check(value),ClassNoticeCreationOutcome.uncertain);
    expect(adapter.requests.where((r)=>r.path==_point),isEmpty);expect(writes,1);
  });
  test('broader manager may retain native authority but lost exact assignment hides class creation outcome',()async{
    // The synthetic native route returns a committed exact receipt because
    // academics.manage can independently satisfy the server class policy.
    // This mobile assigned-class flow deliberately requires the exact row.
    broadManager=true;lateAssignmentLoss=true;
    final value=await review();
    expect(await confirm(value),ClassNoticeCreationOutcome.uncertain);
    expect(writes,1);
    expect(await check(value),ClassNoticeCreationOutcome.uncertain);
    expect(adapter.requests.where((r)=>r.path==_point),isEmpty);
    expect(await confirm(value),ClassNoticeCreationOutcome.notSent);
    expect(writes,1);
  });
  test('known differing point permanently prevents recovery',()async{
    final value=await review();wrongPoint=true;
    expect(await confirm(value),ClassNoticeCreationOutcome.uncertain);
    wrongPoint=false;final before=adapter.requests.length;
    expect(await check(value),ClassNoticeCreationOutcome.uncertain);
    expect(adapter.requests.length,before);expect(writes,1);
  });
  for(final rotate in [true,false]){
    test('scope loss during held POST clears proposal and guards resend $rotate',()async{
      final value=await review();held=Completer<(int,Object?)>();
      final result=confirm(value);
      for(var i=0;i<100&&writes==0;i++){await Future<void>.delayed(const Duration(milliseconds:10));}
      expect(writes,1);
      if(rotate){await session.access(rejected:await session.access());}
      else{session.suspendProtectedReads();}
      expect(await result.timeout(const Duration(seconds:2)),ClassNoticeCreationOutcome.uncertain);
      expect(value.text,isNull);
      held!.complete((201,row));
      expect(await confirm(value),ClassNoticeCreationOutcome.notSent);
      expect(await check(value),ClassNoticeCreationOutcome.uncertain);expect(writes,1);
    });
  }
}
