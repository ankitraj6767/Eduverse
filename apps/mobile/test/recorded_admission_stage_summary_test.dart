import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'my_children_test.dart' show activeMember, membershipPath, anotherSchoolId;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const _root = '/api/v1/schools/$schoolId/admission-pipelines';
const _id = '9855ed36-4095-4cbf-b374-2f1c85048c87';
const _detail = '$_root/$_id', _summary = '$_detail/recorded-stage-summary';
final _member = {...activeMember,'permissions':['admissions.read']};
final _school = SchoolMembership.fromJson(_member);
const _pipeline = {'id':_id,'label':'Synthetic pipeline','createdAt':'2028-02-29T01:10:00+05:30'};
const _catalogue = {
  ..._pipeline,
  'stages':[
    {'key':'received','label':'Received','entryPoint':true,'outcome':'OPEN'},
    {'key':'review','label':'Staff review','entryPoint':false,'outcome':'OPEN'},
    {'key':'admitted','label':'Offer','entryPoint':false,'outcome':'ADMITTED'},
  ],
  'transitions':[
    {'fromStage':'received','toStage':'review'},
    {'fromStage':'review','toStage':'admitted'},
  ],
};
const _first = {'stageKey':'received','stageLabel':'Received','outcome':'OPEN','recordedCaseCount':2};
const _second = {'stageKey':'review','stageLabel':'Staff review','outcome':'OPEN','recordedCaseCount':0};
const _last = {'stageKey':'admitted','stageLabel':'Offer','outcome':'ADMITTED','recordedCaseCount':1};
Map<String,Object?> _body({Object? stages,int total=3}) => {
  'schoolId':schoolId,'pipelineId':_id,'recordedCaseCount':total,
  'stages':stages??[_first,_second,_last],
};

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter adapter;
  late DateTime clock;
  bool denied=false,duplicate=false,lateLoss=false,rotate=false;
  String? wireFault, faultPath;
  Object? raw;
  int status=200;
  Completer<void>? hold,started;
  setUp(()async{
    denied=false;duplicate=false;lateLoss=false;rotate=false;
    wireFault=null;faultPath=null;raw=null;status=200;hold=null;started=null;clock=now;
    final auth=FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600);
    session=WorkspaceSession(auth,MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control','no-store');
      if(r.requestOptions.path==faultPath){
        if(wireFault=='cache')r.headers.set('Cache-Control','public');
        if(wireFault=='duplicate')r.headers.set('Cache-Control',['no-store','no-store']);
        if(wireFault=='age')r.headers.set('Age','8');
        if(wireFault=='length')r.headers.set('Content-Length','1');
        if(wireFault=='encoding')r.headers.set('Content-Encoding','br');
        if(wireFault=='range')r.headers.set('Content-Range','bytes 0-9/10');
        if(wireFault=='media')r.headers.set('Content-Type','text/html');
        if(wireFault=='oversize'){
          r.headers.set('Content-Encoding','gzip');
          r.headers.set('Content-Length','196609');
        }
      }
      h.next(r);
    }));
    adapter=DirectoryAdapter((r)async{
      expect(r.method,'GET');
      if(r.path==membershipPath){
        final member=denied?{..._member,'permissions':['admissions.configure']}:_member;
        return (200,[member,if(duplicate)member]);
      }
      if(r.path==_root)return (200,[_pipeline]);
      if(r.path==_detail||r.path==_summary){
        expect(r.queryParameters,isEmpty);
        expect(r.followRedirects,isFalse);
        expect(r.headers['Cache-Control'],'no-store');
        expect(r.headers['Authorization'],startsWith('Bearer '));
      }
      if(r.path==_detail)return (200,_catalogue);
      if(r.path==_summary){
        started?.complete();
        await hold?.future;
        if(lateLoss)denied=true;
        if(rotate)clock=now.add(const Duration(seconds:280));
        return (status,raw??_body());
      }
      return (404,null);
    });
    dio.httpClientAdapter=adapter;
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<StaffAdmissionPipelineLink> selected([SchoolMembership? school]) async =>
      (await directory.staffAdmissionPipelines(school??_school,cancel:CancelToken())).single.link;
  Future<RecordedAdmissionStageSummary> read(StaffAdmissionPipelineLink link,{SchoolMembership? school}) =>
      directory.recordedAdmissionStageSummary(school??_school,link,cancel:CancelToken());
  int gets()=>adapter.requests.where((r)=>r.path==_summary).length;

  test('exact selected catalogue and complete current zero rows; no applicant or list fallbacks',()async{
    final link=await selected();
    adapter.requests.clear();
    final result=await read(link);
    expect(result.recordedCaseCount,3);
    expect(result.stages.map((r)=>r.label),['Received','Staff review','Offer']);
    expect(result.stages.map((r)=>r.recordedCaseCount),[2,0,1]);
    expect(result.stages.last.outcome,AdmissionOutcome.admitted);
    expect(adapter.requests.map((r)=>r.path),
      [membershipPath,_detail,membershipPath,_summary,membershipPath]);
    raw=_body(total:0,stages:[for(final row in [_first,_second,_last]){...row,'recordedCaseCount':0}]);
    final zero=await read(link);
    expect(zero.recordedCaseCount,0);
    expect(zero.stages.map((r)=>r.recordedCaseCount),[0,0,0]);
    expect(gets(),2);
    expect(adapter.requests.where((r)=>r.path.contains('/admission-cases')||r.path==_root),isEmpty);
  });
  test('configure-only, stale link, duplicate membership and late read grant loss deny',()async{
    final link=await selected();
    final configure=SchoolMembership.fromJson({..._member,'permissions':['admissions.configure']});
    await expectLater(read(link,school:configure),failure(DirectoryFailureKind.forbidden));
    denied=true;
    final configureLink=await selected(configure);
    await expectLater(read(configureLink,school:configure),failure(DirectoryFailureKind.forbidden));
    await expectLater(read(link),failure(DirectoryFailureKind.forbidden));
    denied=false;duplicate=true;
    await expectLater(read(link),throwsA(isA<DirectoryFailure>()));
    expect(gets(),0);
    duplicate=false;lateLoss=true;
    await expectLater(read(link),failure(DirectoryFailureKind.forbidden));
    expect(gets(),1);
  });
  test('strict known catalogue exact stage fields, order, complete sum and cap',()async{
    final link=await selected();
    for(final bad in [
      {..._body(),'schoolId':anotherSchoolId},
      {..._body(),'pipelineId':anotherSchoolId},
      {..._body(),'partial':true},
      _body(stages:[_first,_last]),_body(stages:[_second,_first,_last]),
      _body(stages:[_first,_first,_last]),
      _body(stages:[{..._first,'stageLabel':'Different'},_second,_last]),
      _body(stages:[{..._first,'stageKey':'different'},_second,_last]),
      _body(stages:[{..._first,'outcome':'REJECTED'},_second,_last]),
      _body(stages:[{..._first,'recordedCaseCount':-1},_second,_last]),
      _body(stages:[{..._first,'recordedCaseCount':1},_second,_last]),
      _body(stages:[{..._first,'applicantName':'private'},_second,_last]),
      _body(total:10001,stages:[{..._first,'recordedCaseCount':10000},_second,_last]),
      _body(stages:List.filled(25,_first)),
    ]){
      raw=bad;
      await expectLater(read(link),failure(DirectoryFailureKind.invalidResponse));
    }
  });
  test('malformed no-store wire on catalogue or summary never becomes authorized zero',()async{
    final link=await selected();
    for(final path in [_detail,_summary]){
      faultPath=path;
      for(final bad in ['cache','duplicate','age','encoding','length','oversize','range','media']){
        wireFault=bad;
        await expectLater(read(link),failure(DirectoryFailureKind.invalidResponse));
      }
    }
    faultPath=null;wireFault=null;
    for(final code in [206,302,401,403,404,409,503]){
      status=code;
      await expectLater(read(link),throwsA(isA<DirectoryFailure>()));
    }
  });
  test('same-generation token rotation and protected read epoch loss withhold exact aggregate',()async{
    final link=await selected(),generation=session.generation;
    rotate=true;
    await expectLater(read(link),failure(DirectoryFailureKind.signInRequired));
    expect(session.generation,generation);
    expect((await session.access()).token,'access-rotated');
    rotate=false;hold=Completer<void>();started=Completer<void>();
    final result=expectLater(read(link),throwsA(isA<DirectoryFailure>()));
    await started!.future;
    session.suspendProtectedReads();
    hold!.complete();
    await result;
    expect(gets(),2);
  });
}
