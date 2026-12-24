import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState,Scrollable,TextField;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const schoolId='a132f0ad-8f27-4018-8000-000000000001';
const sourceId='a132f0ad-8f27-4018-8000-000000000008';
const actor='synthetic-configurer',label='Next intake शिक्षा 🏫';
const fingerprint='665de11bdc0a711c062b9e0a6acb32e1d450f0bb563743a37d2fc7ef453d5e71';
const operation='f6fdae5f-a5b0-8ed3-9170-575ed4a5a67e';
const destination='83e5e96c-5237-85bd-9460-0e1ce0a7c04b';
const root='/api/v1/schools/$schoolId/admission-pipelines',exact='$root/$sourceId';
const source={
  'id':sourceId,'label':'Source intake','createdAt':'2027-01-01T18:00:00.123456+05:30',
  'stages':[
    {'key':'new','label':'Initial','entryPoint':true,'outcome':'OPEN'},
    {'key':'admitted','label':'Approved','entryPoint':false,'outcome':'ADMITTED'},
    {'key':'rejected','label':'Rejected','entryPoint':false,'outcome':'REJECTED'},
  ],
  'transitions':[
    {'fromStage':'new','toStage':'admitted'},{'fromStage':'new','toStage':'rejected'},
  ],
};
String jwt()=>[
  base64Url.encode(utf8.encode('{"alg":"RS256"}')).replaceAll('=',''),
  base64Url.encode(utf8.encode('{"sub":"$actor"}')).replaceAll('=',''),'synthetic'
].join('.');

void main(){
  test('exact Java and Web golden retains offset instant microseconds and unicode label',(){
    final proof=pipelineCopyReviewProof(actor,schoolId,jsonEncode(source),label);
    expect(proof.fingerprint,fingerprint);expect(proof.operation,operation);expect(proof.destination,destination);
    expect(pipelineCopyReviewProof(actor,schoolId,jsonEncode({...source,'createdAt':'2027-01-01T12:30:00.123456Z'}),label),proof);
    expect(pipelineCopyReviewProof(actor,schoolId,jsonEncode({...source,'createdAt':'2027-01-01T12:30:00.123457Z'}),label).fingerprint,isNot(fingerprint));
    expect(()=>pipelineCopyReviewProof(actor,schoolId,jsonEncode(source),'Source intake'),throwsA(isA<DirectoryFailure>()));
    expect(()=>pipelineCopyReviewProof(actor,schoolId,jsonEncode(source),'bad\u0000name'),throwsA(isA<DirectoryFailure>()));
    for(final invalid in ['bad\u0001name','bad\u001fname','bad\u007fname','bad\u0085name','bad\u009fname','\t$label','$label\n']){
      expect(()=>pipelineCopyReviewProof(actor,schoolId,jsonEncode(source),invalid),throwsA(isA<DirectoryFailure>()));
    }
    expect(pipelineCopyReviewProof(actor,schoolId,jsonEncode(source),' \u2002$label\u3000 '),proof);
    expect(pipelineCopyReviewProof(actor,schoolId,jsonEncode(source),'\u00a0$label\u00a0').operation,isNot(operation));
  });
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter api;
  late bool granted,lateLoss;
  late Object reviewedSource;
  late String reviewedFingerprint;
  final member={...allowedSchool,'id':schoolId,'permissions':['admissions.configure']};
  setUp(()async{
    granted=true;lateLoss=false;reviewedSource=source;reviewedFingerprint=fingerprint;
    session=WorkspaceSession(FakeAuth()..login=issued(jwt(),refresh:'synthetic-refresh'),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));directory=SchoolDirectory(dio,session);
    api=DirectoryAdapter((r){
      expect(r.headers['Authorization'],'Bearer ${jwt()}');expect(r.followRedirects,isFalse);
      if(r.path=='/api/v1/me/schools')return (200,[granted?member:{...member,'permissions':['admissions.read']}]);
      if(r.path==root){expect(r.method,'GET');return (200,[{'id':sourceId,'label':'Source intake','createdAt':source['createdAt']}]);}
      if(r.path==exact){expect(r.method,'GET');return (200,source);}
      if(r.path=='$exact/copy-review'){
        expect(r.method,'POST');expect(r.queryParameters,isEmpty);expect(r.data,{'label':label});
        if(lateLoss)granted=false;
        return (200,{'source':reviewedSource,'newLabel':label,'sourceFingerprint':reviewedFingerprint,'operationId':operation});
      }
      fail('Unexpected route: ${r.path}');
    });
    dio.httpClientAdapter=api;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control','no-store');handler.next(response);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<(SchoolMembership,StaffAdmissionPipelineLink)> select()async{
    final school=(await directory.memberships()).single;
    final link=(await directory.staffAdmissionPipelines(school,cancel:CancelToken())).single.link;
    return (school,link);
  }
  test('known exact configure-only source and independent proof, review never creates',()async{
    final (school,link)=await select();
    final checked=await directory.reviewKnownAdmissionPipelineCopy(school,link,label,cancel:CancelToken());
    expect(checked.sourceLabel,'Source intake');expect(checked.newLabel,label);expect(checked.graph?.stages.length,3);
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),['$exact/copy-review']);
    session.suspendProtectedReads();
    expect(checked.sourceLabel,isNull);expect(checked.newLabel,isNull);expect(checked.graph,isNull);
  });
  test('raw ISO controls deny before native copy review',()async{
    final (school,link)=await select();
    final before=api.requests.length;
    for(final invalid in ['bad\u0001name','bad\u007fname','bad\u0085name','\t$label','$label\n']){
      await expectLater(directory.reviewKnownAdmissionPipelineCopy(school,link,invalid,cancel:CancelToken()),throwsA(isA<DirectoryFailure>()));
    }
    expect(api.requests.length,before);
    expect(api.requests.where((r)=>r.method=='POST'),isEmpty);
  });
  Future<void> tapEntry(WidgetTester t,String text)async{
    final raw=find.text(text),target=raw.hitTestable();
    if(target.evaluate().isEmpty){
      if(raw.evaluate().length==1){await t.ensureVisible(raw);await t.pump();}
      else{await t.scrollUntilVisible(target,120,maxScrolls:50,scrollable:find.byType(Scrollable).first);}
    }
    expect(target,findsOneWidget);
    await t.tap(target);await t.pumpAndSettle();
  }
  Future<void> enterPipeline(WidgetTester t)async{
    await t.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await t.pumpAndSettle();
    await t.tap(find.text('Oak Grove'));await t.pumpAndSettle();
    await tapEntry(t,'Admissions pipelines');
    await tapEntry(t,'Source intake');
  }


  testWidgets('configure-only selected pipeline proposes exact reviewed copy without creation and clears on relock',(t)async{
    await enterPipeline(t);
    expect(api.requests.where((r)=>r.method=='POST'),isEmpty);
    await tapEntry(t,'Review independent pipeline copy');
    expect(api.requests.where((r)=>r.method=='POST'),isEmpty);
    expect(find.byType(TextField),findsOneWidget);
    expect(t.widget<TextField>(find.byType(TextField)).controller?.text,isEmpty);
    await t.enterText(find.byType(TextField),label);
    await tapEntry(t,'Review exact pipeline copy proposal');
    expect(find.text('Source: Source intake'),findsOneWidget);
    expect(find.text('Proposed independent name: $label'),findsOneWidget);
    expect(find.text('Verified immutable stage graph'),findsOneWidget);
    if(find.text('Review only. Nothing was created.').hitTestable().evaluate().isEmpty){
      await t.scrollUntilVisible(find.text('Review only. Nothing was created.'),120,maxScrolls:25,scrollable:find.byType(Scrollable).first);
      await t.pump();
    }
    expect(find.text('Review only. Nothing was created.'),findsOneWidget);
    expect(find.text('Create pipeline'),findsNothing);
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),['$exact/copy-review']);
    session.suspendProtectedReads();
    await t.pumpAndSettle();
    expect(find.text('Source: Source intake'),findsNothing);
    expect(find.text('Proposed independent name: $label'),findsNothing);
    expect(find.text('Verified immutable stage graph'),findsNothing);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),['$exact/copy-review']);
    expect(t.takeException(),isNull);
  });

  testWidgets('read-only selected pipeline has no copy-review entry and no native POST',(t)async{
    granted=false;
    await enterPipeline(t);
    expect(api.requests.where((r)=>r.path==exact&&r.method=='GET'),hasLength(1));
    for(final label in ['Stages','Recorded admission stage summary']){
      final raw=find.text(label),target=raw.hitTestable();
      if(target.evaluate().isEmpty){
        if(raw.evaluate().length==1){await t.ensureVisible(raw);await t.pump();}
        else{await t.scrollUntilVisible(target,120,maxScrolls:20,scrollable:find.byType(Scrollable).first);await t.pump();}
      }
      expect(target,findsOneWidget);
    }
    expect(find.text('Review independent pipeline copy'),findsNothing);
    expect(find.text('Review exact pipeline copy proposal'),findsNothing);
    expect(api.requests.where((r)=>r.method!='GET'),isEmpty);
    expect(t.takeException(),isNull);
  });
  test('source drift, wrong canonical proof and late grant loss do not reveal review',()async{
    final (school,link)=await select();
    reviewedSource={...source,'label':'Changed source'};
    await expectLater(directory.reviewKnownAdmissionPipelineCopy(school,link,label,cancel:CancelToken()),throwsA(isA<DirectoryFailure>()));
    reviewedSource=source;reviewedFingerprint='0'*64;
    await expectLater(directory.reviewKnownAdmissionPipelineCopy(school,link,label,cancel:CancelToken()),throwsA(isA<DirectoryFailure>()));
    reviewedFingerprint=fingerprint;lateLoss=true;
    await expectLater(directory.reviewKnownAdmissionPipelineCopy(school,link,label,cancel:CancelToken()),throwsA(isA<DirectoryFailure>()));
    final prior=api.requests.where((r)=>r.path=='$exact/copy-review').length;
    await expectLater(directory.reviewKnownAdmissionPipelineCopy(school,link,label,cancel:CancelToken()),throwsA(isA<DirectoryFailure>()));
    expect(api.requests.where((r)=>r.path=='$exact/copy-review'),hasLength(prior));
    expect(api.requests.where((r)=>r.method!='GET').every((r)=>r.path=='$exact/copy-review'),isTrue);
  });
}
