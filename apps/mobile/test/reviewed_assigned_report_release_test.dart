import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState,FilledButton,Scrollable;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now;

const year='82de3719-2e7f-4cb4-9cd5-223d06f0b825',term='7891ab15-14b0-438d-b087-f68df2431e04';
const clazz='ac4d1519-7e67-452b-8d2b-7344320519d3',learnerId='dc72a4ad-2d28-415f-8d2a-000000000001';
const card='bcb1254f-f9fb-430c-b34f-9d7a0424ae14',template='bcb1254f-f9fb-430c-b34f-9d7a0424ae15';
const exam='bcb1254f-f9fb-430c-b34f-9d7a0424ae16';
const root='/api/v1/schools/$schoolId',cohorts='$root/assigned-report-review-cohorts';
const learners='$cohorts/$year/terms/$term/classes/$clazz/existing-report-learners';
const status='$root/academic-years/$year/terms/$term/classes/$clazz/students/$learnerId/report-review-status';
const native='$root/academic-years/$year/terms/$term/students/$learnerId/report-card/review';
const scope={'schoolId':schoolId,'yearId':year,'termId':term,'classId':clazz};
const cohort={...scope,'cursor':'$term~$clazz','yearLabel':'Synthetic year','termLabel':'Synthetic term',
  'classLabel':'Synthetic class','section':'B'};

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter api;
  late bool granted,both,drop,lateLoss,drift,assigned,conflictingReceipt;
  late int revision,approved,released;
  Map<String,Object?> member()=>{...allowedSchool,'permissions':[
    if(granted)'reports.cards.publish',if(!granted||both)'reports.cards.approve',
  ]};
  Map<String,Object?> evidence()=>{...scope,'studentId':learnerId,'cardId':card,'currentDraftVersion':4,
    'reviewRevision':revision,'approvedVersion':approved,'releasedVersion':released};
  Map<String,Object?> snapshot({bool conflict=false})=>{'review':{'reviewRevision':revision,
    'approvedVersion':approved,'releasedVersion':released},'current':{
      'id':card,'templateId':template,'cardRevision':4,'version':4,'content':{
        'studentName':'Synthetic learner','classLabel':'Synthetic class','section':'B','termLabel':'Synthetic term',
        'templateLabel':'Synthetic report',
        'sections':[{'kind':'EXAM_RESULTS','heading':'Recorded results'},{'kind':'TEACHER_REMARKS','heading':'Teacher remarks'}],
        'exams':[{'examId':exam,'markVersion':2,'examTitle':'Synthetic exam','subjectLabel':'Synthetic subject',
          'status':'SCORED','points':77.25,'maximumPoints':100,'gradeLabel':'Recorded grade'}],
        'attendance':<Object>[],
        'teacherRemarks':drift||conflict?'Changed private remark':'Synthetic saved remark','principalRemarks':null,
      },
    }};
  setUp(()async{
    granted=true;both=false;drop=false;lateLoss=false;drift=false;assigned=true;conflictingReceipt=false;
    revision=5;approved=4;released=2;
    session=WorkspaceSession(FakeAuth(),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));directory=SchoolDirectory(dio,session);
    api=DirectoryAdapter((r){
      expect(r.headers['Authorization'],'Bearer access-initial');expect(r.followRedirects,isFalse);
      if(r.path=='/api/v1/me/schools')return (200,[member()]);
      if(r.path==cohorts)return (200,[cohort]);
      if(r.path==learners)return (200,{...scope,'learners':[{'studentId':learnerId,'displayName':'Synthetic learner'}]});
      if(r.path==status)return assigned?(200,evidence()):(404,null);
      if(r.path=='$status/preflight'){
        final intent=approved==4?'RELEASE':'APPROVE';
        expect(r.method,'GET');expect(r.headers['X-Eduverse-Report-Review-Intent'],intent);
        expect(r.headers['X-Eduverse-Report-Card'],card);expect(r.headers['X-Eduverse-Report-Version'],'4');
        expect(r.headers['X-Eduverse-Review-Revision'],revision.toString());
        return (200,{...scope,'studentId':learnerId,'cardId':card,'currentDraftVersion':4,'reviewRevision':revision,
          'intent':intent,'observedState':'MATCHES_RECORDED_STATE'});
      }
      if(r.path==native&&r.method=='GET')return (200,snapshot());
      if(r.path==native&&r.method=='PUT'){
        expect(r.queryParameters,isEmpty);
        final action=approved==4?'RELEASE':'APPROVE';
        expect(r.data,{'action':action,'expectedReviewRevision':revision,'version':4});
        if(action=='RELEASE'){released=4;}else{approved=4;}
        revision++;
        if(lateLoss)granted=false;
        return drop?(503,null):(200,snapshot(conflict:conflictingReceipt));
      }
      fail('Unexpected request: ${r.path}');
    });
    dio.httpClientAdapter=api;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control','no-store');handler.next(response);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<(SchoolMembership,StaffReviewCohort,StaffReviewLearner,StaffReportReviewObservation)> select()async{
    final school=(await directory.memberships()).single;
    final cohort=(await directory.staffReportReviewCohorts(school,cancel:CancelToken())).rows.single;
    final student=(await directory.staffReportReviewLearners(school,cohort,cancel:CancelToken())).rows.single;
    final selected=await directory.staffReportReviewStatus(school,cohort,student,cancel:CancelToken());
    return (school,cohort,student,selected);
  }
  Future<ReviewedAssignedReportRelease> review((SchoolMembership,StaffReviewCohort,StaffReviewLearner,StaffReportReviewObservation) s)=>
    directory.reviewAssignedReportRelease(s.$1,s.$2,s.$3,s.$4,cancel:CancelToken());
  Future<AssignedReportReleaseOutcome> confirm((SchoolMembership,StaffReviewCohort,StaffReviewLearner,StaffReportReviewObservation) s,ReviewedAssignedReportRelease r)=>
    directory.confirmAssignedReportRelease(s.$1,s.$2,s.$3,r,cancel:CancelToken());
  Future<AssignedReportReleaseOutcome> check((SchoolMembership,StaffReviewCohort,StaffReviewLearner,StaffReportReviewObservation) s,ReviewedAssignedReportRelease r)=>
    directory.checkAssignedReportRelease(s.$1,s.$2,s.$3,r,cancel:CancelToken());
  int writes()=>api.requests.where((r)=>r.method=='PUT').length;

  Future<void> expose(WidgetTester t,Finder raw)async{
    if(raw.hitTestable().evaluate().isEmpty){
      if(raw.evaluate().length==1){await t.ensureVisible(raw);await t.pump();}
      else{await t.scrollUntilVisible(raw.hitTestable(),120,maxScrolls:40,scrollable:find.byType(Scrollable).first);await t.pump();}
    }
    expect(raw.hitTestable(),findsOneWidget);
  }
  Future<void> tap(WidgetTester t,String label,{String? until})async{
    final target=find.text(label);await expose(t,target);
    if(until==null){await t.tap(target.hitTestable());await t.pumpAndSettle();return;}
    await t.runAsync(()async{await t.tap(target.hitTestable());});
    for(var i=0;i<100&&find.text(until).evaluate().isEmpty;i++){
      await t.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await t.pump(const Duration(milliseconds:10));
    }
    expect(find.text(until),findsOneWidget);
  }
  Future<void> openStatus(WidgetTester t)async{
    await t.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await t.pumpAndSettle();
    await t.tap(find.text('Oak Grove'));await t.pumpAndSettle();
    await tap(t,'Assigned report review');
    await tap(t,'Synthetic class · B');
    await tap(t,'Synthetic learner');
    expect(find.text('Recorded report review status'),findsOneWidget);
  }

  testWidgets('selected approved report release requires its own checkbox, one exact PUT and independent GET',(t)async{
    await openStatus(t);
    expect(api.requests.where((r)=>r.path==native),isEmpty);
    await tap(t,'Review approved saved report for exact release');
    expect(api.requests.where((r)=>r.path==native),isEmpty);
    await tap(t,'Check exact approved report for release',until:'Template: Synthetic report');
    expect(writes(),0);
    expect(api.requests.where((r)=>r.path==native&&r.method=='GET'),hasLength(1));
    expect(find.text('Synthetic saved remark'),findsNothing);
    expect(find.text('Synthetic exam'),findsNothing);
    final button=find.widgetWithText(FilledButton,'Release reviewed approved report');
    await expose(t,button);
    expect(t.widget<FilledButton>(button).onPressed,isNull);
    expect(writes(),0);
    await tap(t,'I confirm releasing this exact already-approved saved report once.');
    expect(t.widget<FilledButton>(button).onPressed,isNotNull);
    await tap(t,'Release reviewed approved report',until:'Exact approved report release recorded and independently verified. This does not establish delivery or reading.');
    expect(writes(),1);
    expect(api.requests.where((r)=>r.path==native&&r.method=='GET'),hasLength(3));
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),[native]);
    expect(approved,4);expect(released,4);expect(revision,6);
    expect(find.text('Release reviewed approved report'),findsNothing);
    expect(t.takeException(),isNull);
  });

  testWidgets('approval-only exact assigned status offers no release review or write',(t)async{
    granted=false;
    await openStatus(t);
    await expose(t,find.text('Check recorded approval state'));
    expect(api.requests.where((r)=>r.path==status&&r.method=='GET'),hasLength(1));
    expect(find.text('Review approved saved report for exact release'),findsNothing);
    expect(api.requests.where((r)=>r.path==native),isEmpty);
    expect(writes(),0);expect(t.takeException(),isNull);
  });

  testWidgets('unassigned status cannot open or write a report release',(t)async{
    assigned=false;
    await t.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await t.pumpAndSettle();
    await t.tap(find.text('Oak Grove'));await t.pumpAndSettle();
    await tap(t,'Assigned report review');
    await tap(t,'Synthetic class · B');
    await tap(t,'Synthetic learner');
    expect(api.requests.where((r)=>r.path==status&&r.method=='GET'),hasLength(1));
    expect(find.text('Recorded report review status'),findsNothing);
    expect(find.text('Review approved saved report for exact release'),findsNothing);
    expect(api.requests.where((r)=>r.path==native),isEmpty);
    expect(writes(),0);expect(t.takeException(),isNull);
  });

  testWidgets('back and privacy relock clear exact release review and confirmation without PUT',(t)async{
    await openStatus(t);
    await tap(t,'Review approved saved report for exact release');
    await tap(t,'Check exact approved report for release',until:'Template: Synthetic report');
    await tap(t,'I confirm releasing this exact already-approved saved report once.');
    await tap(t,'Back to report status');
    expect(find.text('Template: Synthetic report'),findsNothing);
    await tap(t,'Review approved saved report for exact release');
    expect(find.text('Template: Synthetic report'),findsNothing);
    await tap(t,'Check exact approved report for release',until:'Template: Synthetic report');
    final button=find.widgetWithText(FilledButton,'Release reviewed approved report');
    await expose(t,button);
    expect(t.widget<FilledButton>(button).onPressed,isNull);
    session.suspendProtectedReads();
    await t.pumpAndSettle();
    expect(find.text('Template: Synthetic report'),findsNothing);
    expect(find.text('Release reviewed approved report'),findsNothing);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);
    expect(writes(),0);expect(t.takeException(),isNull);
  });

  test('publish-only exact already approved draft releases one version with fresh exact receipt, approval unchanged',()async{
    final s=await select(),r=await review(s);
    expect(r.pointers?.draft,4);expect(r.pointers?.approved,4);expect(r.pointers?.released,2);
    expect(r.templateLabel,'Synthetic report');expect(writes(),0);
    expect(await confirm(s,r),AssignedReportReleaseOutcome.recorded);
    expect(approved,4);expect(released,4);expect(revision,6);expect(writes(),1);
    expect(await confirm(s,r),AssignedReportReleaseOutcome.notSent);
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),[native]);
  });
  test('unapproved or already released draft and approval-only grant cannot open exact release review',()async{
    approved=3;var s=await select();
    await expectLater(review(s),throwsA(isA<DirectoryFailure>()));
    approved=4;released=4;s=await select();
    await expectLater(review(s),throwsA(isA<DirectoryFailure>()));
    released=2;granted=false;s=await select();
    await expectLater(review(s),throwsA(isA<DirectoryFailure>()));
    expect(api.requests.where((r)=>r.path==native),isEmpty);expect(writes(),0);
  });
  test('immutable drift, late assignment or publish grant loss before dispatch deny',()async{
    final s=await select(),r=await review(s);
    drift=true;expect(await confirm(s,r),AssignedReportReleaseOutcome.notSent);
    drift=false;assigned=false;expect(await confirm(s,r),AssignedReportReleaseOutcome.notSent);
    assigned=true;granted=false;expect(await confirm(s,r),AssignedReportReleaseOutcome.notSent);
    expect(writes(),0);
  });
  test('lost release response remains fenced and read-only exact observation noncausal',()async{
    final s=await select(),r=await review(s);
    drop=true;expect(await confirm(s,r),AssignedReportReleaseOutcome.uncertain);
    expect(await confirm(s,r),AssignedReportReleaseOutcome.notSent);
    expect(await check(s,r),AssignedReportReleaseOutcome.observed);expect(writes(),1);
  });
  test('uncertain previous approval shares same card fence, never allows release even if approval exists',()async{
    both=true;approved=3;
    final s=await select();
    final approval=await directory.reviewAssignedReportApproval(s.$1,s.$2,s.$3,s.$4,cancel:CancelToken());
    drop=true;
    expect(await directory.confirmAssignedReportApproval(s.$1,s.$2,s.$3,approval,cancel:CancelToken()),AssignedReportApprovalOutcome.uncertain);
    expect(approved,4);
    final current=await directory.staffReportReviewStatus(s.$1,s.$2,s.$3,cancel:CancelToken());
    await expectLater(review((s.$1,s.$2,s.$3,current)),throwsA(isA<DirectoryFailure>()));
    expect(writes(),1);expect(released,2);
  });
  test('valid contradictory release receipt never regresses to matching observation',()async{
    final s=await select(),r=await review(s);
    conflictingReceipt=true;
    expect(await confirm(s,r),AssignedReportReleaseOutcome.uncertain);
    expect(r.mayCheck,isFalse);
    expect(await check(s,r),AssignedReportReleaseOutcome.uncertain);expect(writes(),1);
  });
  test('late loss of publish grant with approval still held suppresses receipt and retry',()async{
    final s=await select(),r=await review(s);
    lateLoss=true;
    expect(await confirm(s,r),AssignedReportReleaseOutcome.uncertain);
    expect(await check(s,r),AssignedReportReleaseOutcome.uncertain);expect(writes(),1);
  });
  test('raw protected relock clears review without any write',()async{
    final s=await select(),r=await review(s);
    session.suspendProtectedReads();
    expect(r.templateLabel,isNull);expect(r.pointers,isNull);
    expect(await confirm(s,r),AssignedReportReleaseOutcome.notSent);expect(writes(),0);
  });
}
