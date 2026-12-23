import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'academic_browse_test.dart' show firstId, firstYear, firstClass, firstClassesPath, yearsPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, allowedSchool, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const memberPath = '/api/v1/me/schools';
const from = '2028-02-29', to = '2028-03-01';
final classId = firstClass['id']!;
final root = '$firstClassesPath/$classId/agenda';
final granted = {...allowedSchool, 'permissions': ['academics.read','academics.assignments.read']};
final manager = {...allowedSchool, 'permissions': ['academics.read','academics.assignments.manage']};
final reader = SchoolMembership.fromJson(granted);
final manageSchool = SchoolMembership.fromJson(manager);
final academicOnly = SchoolMembership.fromJson({...allowedSchool, 'permissions':['academics.read']});
final assignedOnly = SchoolMembership.fromJson({...allowedSchool, 'permissions':['academics.assignments.read']});
const itemId = '12340000-0000-4000-8000-000000000001';
Map<String,Object?> entry() => {'id':itemId,'title':'Synthetic task','dueOn':from};
Map<String,Object?> payload() => {'schoolId':schoolId,'yearId':firstId,'classId':classId,
  'from':from,'to':to,'timezone':'UTC','items':[entry()],'truncated':false};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter adapter;
  var revoked=false, loseGrant=false, duplicateMember=false, useManager=false;
  String? fault;
  late DateTime clock;
  var rotateOnReply = false;
  Map<String,Object?>? raw;
  setUp(() async {
    revoked=false;loseGrant=false;duplicateMember=false;useManager=false;raw=null;fault=null;rotateOnReply=false;
    clock = now;
    final auth = FakeAuth()..onRefresh = (_) => issued('access-rotated', expires: 600);
    session=WorkspaceSession(auth,MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control','no-store');
      if (response.requestOptions.path=='$root/homework') {
        if (fault=='cache') response.headers.set('Cache-Control','public');
        if (fault=='duplicate') response.headers.set('Cache-Control',['no-store','no-store']);
        if (fault=='age') response.headers.set('Age','10');
        if (fault=='encoding') response.headers.set('Content-Encoding','br');
        if (fault=='length') response.headers.set('Content-Length','1');
      }
      handler.next(response);
    }));
    adapter=DirectoryAdapter((r){
      expect(r.method,'GET');
      if(r.path==memberPath) {
        final selected=useManager?manager:granted;
        return (200,[revoked?{...allowedSchool,'permissions':['academics.read']}:selected,
          if(duplicateMember) selected]);
      }
      if(r.path==yearsPath)return (200,[firstYear]);
      if(r.path==firstClassesPath)return (200,[firstClass]);
      if(r.path=='$root/homework'){
        expect(r.queryParameters,{'from':from,'to':to});
        if(loseGrant)revoked=true;
        if(rotateOnReply) clock = now.add(const Duration(seconds: 280));
        return (200,raw??payload());
      }
      return (404,null);
    });
    dio.httpClientAdapter=adapter;
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<StaffClassAgendaRange> range(SchoolMembership school) async {
    final year=(await directory.academicYears(school)).single;
    final course=(await directory.academicClasses(school,year)).single;
    final access=directory.staffClassAgendaAccess(school,year,course);
    return StaffClassAgendaRange.review(access,from,to)!;
  }
  Future<StaffHomeworkAgenda> read(SchoolMembership school) async =>
    directory.staffHomeworkAgenda(school,await range(school),cancel:CancelToken());
  int gets()=>adapter.requests.where((r)=>r.path=='$root/homework').length;

  test('homework only reader and manager check exact published due dates without legacy or roster read',()async{
    final result=await read(reader);
    expect(result.items.single.title,'Synthetic task');
    expect(result.items.single.dueOn,DateTime.utc(2028,2,29));
    expect(result.truncated,isFalse);
    expect(gets(),1);
    expect(adapter.requests.where((r)=>r.path==root||r.path.endsWith('/students')),isEmpty);
    final selected=await range(reader);
    await expectLater(directory.staffClassAgenda(reader,selected,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    useManager=true;
    expect((await read(manageSchool)).items.single.title,'Synthetic task');
    expect(gets(),2);
  });
  test('missing either grant and current revocation deny without legacy fallback',()async{
    expect(academicOnly.canReadStaffHomeworkAgenda,isFalse);
    expect(assignedOnly.canReadStaffHomeworkAgenda,isFalse);
    final selected=await range(reader);
    revoked=true;
    await expectLater(directory.staffHomeworkAgenda(reader,selected,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(gets(),0);
    revoked=false;loseGrant=true;
    await expectLater(directory.staffHomeworkAgenda(reader,selected,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(gets(),1);
    expect(adapter.requests.where((r)=>r.path==root),isEmpty);
  });
  test('same-generation bearer rotation during response denies previously read content', () async {
    final selected = await range(reader);
    final generation = session.generation;
    rotateOnReply = true;
    await expectLater(directory.staffHomeworkAgenda(reader, selected, cancel: CancelToken()),
      failure(DirectoryFailureKind.signInRequired));
    expect(session.generation, generation);
    expect((await session.access()).token, 'access-rotated');
    expect(gets(), 1);
  });
  test('malformed scope, ordering, extra data, private envelope and truncation rejected',()async{
    final selected=await range(reader);
    for(final bad in [
      {...payload(),'schoolId':firstId},
      {...payload(),'from':'2028-02-28'},
      {...payload(),'items':[{...entry(),'instructions':'not allowed'}]},
      {...payload(),'items':[{...entry(),'dueOn':'2028-03-02'}]},
      {...payload(),'items':[entry(),entry()]},
      {...payload(),'items':[{...entry(),'id':'00000000-0000-0000-0000-000000000000'}]},
      {...payload(),'truncated':true},
    ]){
      raw=bad;
      await expectLater(directory.staffHomeworkAgenda(reader,selected,cancel:CancelToken()),
        failure(DirectoryFailureKind.invalidResponse));
    }
    raw=payload();
    for (final kind in ['cache','duplicate','age','encoding','length']) {
      fault=kind;
      await expectLater(directory.staffHomeworkAgenda(reader,selected,cancel:CancelToken()),
        failure(DirectoryFailureKind.invalidResponse));
    }
  });
  test('authorized empty and bounded truncated are distinct; duplicate grant proof denied',()async{
    final selected=await range(reader);
    raw={...payload(),'items':[]};
    final empty=await directory.staffHomeworkAgenda(reader,selected,cancel:CancelToken());
    expect(empty.items,isEmpty);expect(empty.truncated,isFalse);
    raw={...payload(),'truncated':true,'items':[
      for(var i=0;i<50;i++) {...entry(),'id':'12340000-0000-4000-8000-${i.toString().padLeft(12,'0')}'},
    ]};
    final limited=await directory.staffHomeworkAgenda(reader,selected,cancel:CancelToken());
    expect(limited.items,hasLength(50));expect(limited.truncated,isTrue);
    duplicateMember=true;
    await expectLater(directory.staffHomeworkAgenda(reader,selected,cancel:CancelToken()),
      throwsA(isA<DirectoryFailure>()));
    expect(gets(),2);
  });
}
