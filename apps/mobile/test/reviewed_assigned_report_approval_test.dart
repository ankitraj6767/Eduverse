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
  late bool grant,drop,lateLoss,drift,assigned,conflictingReceipt;
  late int revision;
  int? approved;
  const released=2;
  final member={...allowedSchool,'permissions':['reports.cards.approve']};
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
    grant=true;drop=false;lateLoss=false;drift=false;assigned=true;conflictingReceipt=false;
    revision=5;approved=3;
    session=WorkspaceSession(FakeAuth(),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));directory=SchoolDirectory(dio,session);
    api=DirectoryAdapter((r){
      expect(r.headers['Authorization'],'Bearer access-initial');expect(r.followRedirects,isFalse);
      if(r.path=='/api/v1/me/schools')return (200,[grant?member:{...member,'permissions':['reports.cards.publish']}]);
      if(r.path==cohorts)return (200,[cohort]);
      if(r.path==learners)return (200,{...scope,'learners':[{'studentId':learnerId,'displayName':'Synthetic learner'}]});
      if(r.path==status)return assigned?(200,evidence()):(404,null);
      if(r.path=='$status/preflight'){
        expect(r.method,'GET');expect(r.headers['X-Eduverse-Report-Review-Intent'],'APPROVE');
        expect(r.headers['X-Eduverse-Report-Card'],card);expect(r.headers['X-Eduverse-Report-Version'],'4');
        expect(r.headers['X-Eduverse-Review-Revision'],'5');
        return (200,{...scope,'studentId':learnerId,'cardId':card,'currentDraftVersion':4,'reviewRevision':5,
          'intent':'APPROVE','observedState':'MATCHES_RECORDED_STATE'});
      }
      if(r.path==native&&r.method=='GET')return (200,snapshot());
      if(r.path==native&&r.method=='PUT'){
        expect(r.queryParameters,isEmpty);
        expect(r.data,{'action':'APPROVE','expectedReviewRevision':5,'version':4});
        approved=4;revision++;
        if(lateLoss)grant=false;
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
  Future<ReviewedAssignedReportApproval> review((SchoolMembership,StaffReviewCohort,StaffReviewLearner,StaffReportReviewObservation) s)=>
    directory.reviewAssignedReportApproval(s.$1,s.$2,s.$3,s.$4,cancel:CancelToken());
  Future<AssignedReportApprovalOutcome> confirm((SchoolMembership,StaffReviewCohort,StaffReviewLearner,StaffReportReviewObservation) s,ReviewedAssignedReportApproval r)=>
    directory.confirmAssignedReportApproval(s.$1,s.$2,s.$3,r,cancel:CancelToken());
  Future<AssignedReportApprovalOutcome> check((SchoolMembership,StaffReviewCohort,StaffReviewLearner,StaffReportReviewObservation) s,ReviewedAssignedReportApproval r)=>
    directory.checkAssignedReportApproval(s.$1,s.$2,s.$3,r,cancel:CancelToken());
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

  testWidgets('selected saved draft approval requires checkbox and one exact PUT with independent readback',(t)async{
    await openStatus(t);
    expect(api.requests.where((r)=>r.path==native),isEmpty);
    await tap(t,'Review saved draft for exact approval');
    expect(api.requests.where((r)=>r.path==native),isEmpty);
    await tap(t,'Check exact saved draft for approval',until:'Template: Synthetic report');
    expect(writes(),0);
    expect(api.requests.where((r)=>r.path==native&&r.method=='GET'),hasLength(1));
    await expose(t,find.text('Synthetic saved remark'));
    final button=find.widgetWithText(FilledButton,'Approve reviewed saved draft');
    await expose(t,button);
    expect(t.widget<FilledButton>(button).onPressed,isNull);
    expect(writes(),0);
    await tap(t,'I confirm approving this exact saved draft version once.');
    expect(t.widget<FilledButton>(button).onPressed,isNotNull);
    await tap(t,'Approve reviewed saved draft',until:'Exact saved draft approval recorded and independently verified. No report was released.');
    expect(writes(),1);
    expect(api.requests.where((r)=>r.path==native&&r.method=='GET'),hasLength(3));
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),[native]);
    expect(approved,4);expect(revision,6);
    expect(find.text('Approve reviewed saved draft'),findsNothing);
    expect(t.takeException(),isNull);
  });

  testWidgets('publish-only assigned status does not offer or send approval',(t)async{
    grant=false;
    await openStatus(t);
    await expose(t,find.text('Check recorded release state'));
    expect(find.text('Review saved draft for exact approval'),findsNothing);
    expect(api.requests.where((r)=>r.path==native),isEmpty);
    expect(writes(),0);expect(t.takeException(),isNull);
  });

  testWidgets('privacy relock clears reviewed approval content and confirmation without PUT',(t)async{
    await openStatus(t);
    await tap(t,'Review saved draft for exact approval');
    await tap(t,'Check exact saved draft for approval',until:'Template: Synthetic report');
    await expose(t,find.text('Synthetic saved remark'));
    expect(find.text('Synthetic saved remark'),findsOneWidget);
    session.suspendProtectedReads();
    await t.pumpAndSettle();
    expect(find.text('Synthetic saved remark'),findsNothing);
    expect(find.text('Approve reviewed saved draft'),findsNothing);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);
    expect(writes(),0);expect(t.takeException(),isNull);
  });

  test('exact existing draft snapshot review and one approval CAS, retained release pointer',()async{
    final s=await select();
    final r=await review(s);
    expect(r.pointers?.draft,4);expect(r.pointers?.released,released);expect(r.preview?.teacherRemarks,'Synthetic saved remark');
    expect(r.preview?.exams.single.points,'77.25');expect(writes(),0);
    expect(await confirm(s,r),AssignedReportApprovalOutcome.recorded);
    expect(approved,4);expect(revision,6);expect(writes(),1);
    expect(await confirm(s,r),AssignedReportApprovalOutcome.notSent);expect(writes(),1);
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),[native]);
  });
  test('immutable drift, assignment loss and approve grant loss deny before send',()async{
    final s=await select(),r=await review(s);
    drift=true;expect(await confirm(s,r),AssignedReportApprovalOutcome.notSent);
    drift=false;assigned=false;expect(await confirm(s,r),AssignedReportApprovalOutcome.notSent);
    assigned=true;grant=false;expect(await confirm(s,r),AssignedReportApprovalOutcome.notSent);
    expect(writes(),0);
  });
  test('lost response remains fenced, exact GET only observation is noncausal',()async{
    final s=await select(),r=await review(s);
    drop=true;expect(await confirm(s,r),AssignedReportApprovalOutcome.uncertain);
    expect(await confirm(s,r),AssignedReportApprovalOutcome.notSent);
    expect(await check(s,r),AssignedReportApprovalOutcome.observed);expect(writes(),1);
  });
  test('contradictory valid same-next receipt never regresses to an observed approval',()async{
    final s=await select(),r=await review(s);
    conflictingReceipt=true;
    expect(await confirm(s,r),AssignedReportApprovalOutcome.uncertain);
    expect(r.mayCheck,isFalse);
    expect(await check(s,r),AssignedReportApprovalOutcome.uncertain);expect(writes(),1);
  });
  test('late lost approve grant with publish still held cannot establish receipt',()async{
    final s=await select(),r=await review(s);
    lateLoss=true;
    expect(await confirm(s,r),AssignedReportApprovalOutcome.uncertain);
    expect(await check(s,r),AssignedReportApprovalOutcome.uncertain);expect(writes(),1);
  });
  test('raw protected relock scrubs private approval snapshot',()async{
    final s=await select(),r=await review(s);
    session.suspendProtectedReads();
    expect(r.preview,isNull);expect(r.pointers,isNull);
    expect(await confirm(s,r),AssignedReportApprovalOutcome.notSent);expect(writes(),0);
  });
}
