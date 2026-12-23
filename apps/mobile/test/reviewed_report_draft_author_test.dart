import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState,Scrollable,TextField;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'workspace_directory_test.dart' show allowedSchool,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _year='f7a30bba-699d-4290-839c-100000000001';
const _term='f7a30bba-699d-4290-839c-100000000002';
const _class='f7a30bba-699d-4290-839c-100000000003';
const _student='f7a30bba-699d-4290-839c-100000000004';
const _template='f7a30bba-699d-4290-839c-100000000005';
const _card='f7a30bba-699d-4290-839c-100000000006';
const _exam='f7a30bba-699d-4290-839c-100000000007';
const _other='f7a30bba-699d-4290-839c-100000000008';
const _base='/api/v1/schools/$schoolId',_cohorts='$_base/report-card-cohorts';
const _roster='$_base/academic-years/$_year/terms/$_term/classes/$_class/report-card-roster';
const _path='$_base/academic-years/$_year/terms/$_term/students/$_student/report-card';
const _templates='$_base/report-card-templates',_detail='$_templates/$_template';
const _draft='reports.cards.draft',_approve='reports.cards.approve';
const _cohort={'cursor':'$_term~$_class','yearId':_year,'yearLabel':'Year one',
  'termId':_term,'termLabel':'Term one','classId':_class,'classLabel':'Grade One','section':'A'};
const _learner={'studentId':_student,'studentName':'Synthetic Learner'};
const _context={'classId':_class,'classLabel':'Grade One','section':'A','studentName':'Synthetic Learner',
  'termLabel':'Term one','startsOn':'2028-01-01','endsOn':'2028-06-30'};
const _templateRow={'id':_template,'key':'synthetic-template','label':'Synthetic template','version':1};
const _sections=[{'kind':'EXAM_RESULTS','heading':'Recorded exams'},
  {'kind':'ATTENDANCE_SUMMARY','heading':'Recorded attendance'},
  {'kind':'TEACHER_REMARKS','heading':'Teacher remarks'},
  {'kind':'PRINCIPAL_REMARKS','heading':'Principal remarks'}];
const _source={'examId':_exam,'markVersion':2,'examTitle':'Synthetic exam','subjectLabel':'Mathematics',
  'status':'SCORED','points':74.50,'maximumPoints':80,'gradeLabel':'Synthetic grade'};
const _attendance=[{'status':'PRESENT','recordedDays':2}];
Map<String,Object?> _snapshot({int version=1,int? revision,String card=_card,
    String? teacher='Synthetic note',String? principal,List<Map<String,Object?>> exams=const [_source]})=>
  {'id':card,'templateId':_template,'cardRevision':revision??version,'version':version,'content':{
    'studentName':'Synthetic Learner','classLabel':'Grade One','section':'A','termLabel':'Term one',
    'templateLabel':'Synthetic template','sections':_sections,'exams':exams,'attendance':_attendance,
    'teacherRemarks':teacher,'principalRemarks':principal,
  }};

class _AuthorAdapter implements HttpClientAdapter{
  _AuthorAdapter(this.reply);
  final ResponseBody Function(RequestOptions) reply;
  final calls=<RequestOptions>[];
  @override
  Future<ResponseBody> fetch(RequestOptions request,Stream<Uint8List>? bytes,Future<void>? cancel)async{
    calls.add(request);return reply(request);
  }
  @override
  void close({bool force=false}){}
}
ResponseBody _wire(Object? value,{int status=200,bool marker=false,bool empty=false,String? fault}){
  final raw=empty?'':jsonEncode(value);
  return ResponseBody.fromString(raw,status,headers:{
    'Cache-Control':fault=='duplicate-cache'?['no-store','no-store']:['no-store'],
    if(!empty)'Content-Type':['application/json'],
    if(marker)'X-Eduverse-Report-Draft-Scope':fault=='duplicate-marker'?['current-v1','current-v1']:['current-v1'],
    if(fault=='age')'Age':['3'],
    if(fault=='length')'Content-Length':['1'],
    if(fault=='coding')'Content-Encoding':['br'],
  });
}

void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _AuthorAdapter api;
  late DateTime clock;
  late List<String> grants;
  late SchoolMembership school;
  late Object cohortRows,rosterRows,context,templateRows,templateDetail;
  Map<String,Object?>? prior,receipt,observed;
  late bool marker,knownAbsence,lost,defaultMissing,lateLoss,rotate,receiptMarker,versionMarker;
  String? fault;
  setUp(()async{
    clock=now;grants=[_draft];school=SchoolMembership.fromJson({...allowedSchool,'permissions':grants});
    cohortRows=[_cohort];rosterRows=[_learner];context=_context;templateRows=[_templateRow];
    templateDetail={..._templateRow,'sections':_sections};
    prior=null;receipt=null;observed=null;marker=true;knownAbsence=true;lost=false;defaultMissing=false;
    lateLoss=false;rotate=false;receiptMarker=true;versionMarker=true;fault=null;
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));directory=SchoolDirectory(dio,session);
    api=_AuthorAdapter((r){
      expect(r.followRedirects,isFalse);
      if(r.path=='/api/v1/me/schools')return _wire([{...allowedSchool,'permissions':grants}]);
      if(r.path==_cohorts){expect(r.method,'GET');expect(r.queryParameters,{'limit':15});return _wire(cohortRows);}
      if(r.path==_roster){expect(r.method,'GET');expect(r.queryParameters,{'limit':15});return _wire(rosterRows);}
      if(r.path==_templates){expect(r.method,'GET');expect(r.queryParameters,{'limit':15});return _wire(templateRows);}
      if(r.path==_detail){expect(r.method,'GET');expect(r.queryParameters,isEmpty);return _wire(templateDetail);}
      if(r.path=='$_path/context'){
        expect(r.method,'GET');expect(r.queryParameters,isEmpty);
        if(rotate)clock=now.add(const Duration(seconds:280));
        return _wire(context,marker:marker,fault:fault);
      }
      if(r.path==_path&&r.method=='GET'){
        if(r.queryParameters.isNotEmpty){
          expect(r.queryParameters.keys,['version']);
          return observed==null?_wire(null,status:404,empty:true):
            _wire(observed,marker:versionMarker,fault:fault);
        }
        if(defaultMissing||prior==null){
          return _wire(knownAbsence?null:{'status':404},status:404,
            marker:knownAbsence&&marker,empty:knownAbsence,fault:fault);
        }
        return _wire(prior,marker:marker,fault:fault);
      }
      if(r.path==_path&&r.method=='PUT'){
        expect(r.queryParameters,isEmpty);
        final body=r.data as Map;
        expect(body.keys.toSet(),{'templateId','expectedRevision','teacherRemarks','principalRemarks'});
        expect(body['templateId'],_template);
        final next=(body['expectedRevision'] as int)+1;
        final actual=_snapshot(version:next,teacher:body['teacherRemarks'] as String?,principal:body['principalRemarks'] as String?);
        observed??=actual;prior=actual;
        if(lateLoss)grants=[];
        return lost?_wire(null,status:503):_wire(receipt??actual,marker:receiptMarker,fault:fault);
      }
      throw StateError('Unexpected route or mutation');
    });
    dio.httpClientAdapter=api;await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<ReportAuthorLearner> learner()async{
    final c=(await directory.reportAuthorCohorts(school,cancel:CancelToken())).rows.single;
    return (await directory.reportAuthorLearners(school,c,cancel:CancelToken())).rows.single;
  }
  Future<ReportAuthorBasis> basis(ReportAuthorLearner l)=>directory.reportAuthorBasis(school,l,cancel:CancelToken());
  Future<ReportAuthorTemplate> template(ReportAuthorLearner l)async{
    final page=await directory.reportAuthorTemplates(school,l,cancel:CancelToken());
    return directory.reportAuthorTemplate(school,page,page.rows.single,cancel:CancelToken());
  }
  Future<ReportAuthorProposal> proposal({String teacher=' Synthetic note ',String principal=''})async{
    final l=await learner(),b=await basis(l),t=await template(l);
    return ReportAuthorProposal.prepare(b,t,teacher,principal)!;
  }
  Future<ReviewedReportAuthorDraft> review(ReportAuthorProposal p)=>
    directory.reviewReportAuthorDraft(school,p,cancel:CancelToken());
  Future<ReportDraftAuthorOutcome> confirm(ReviewedReportAuthorDraft r)=>
    directory.confirmReportAuthorDraft(school,r,cancel:CancelToken());
  Future<ReportDraftAuthorOutcome> check(ReviewedReportAuthorDraft r)=>
    directory.checkReportAuthorDraft(school,r,cancel:CancelToken());
  int writes()=>api.calls.where((r)=>r.method=='PUT').length;
  int observations()=>api.calls.where((r)=>r.path==_path&&r.method=='GET'&&r.queryParameters.isNotEmpty).length;

  test('draft-only exact cohort/learner/current marked absence and template, one confirmed CAS plus immutable historical read',()async{
    final p=await proposal();
    expect(p.basis.currentRevision,0);expect(p.teacher,'Synthetic note');
    expect(writes(),0);expect(observations(),0);
    final a=await review(p),b=await review(p);
    expect(writes(),0);expect(await confirm(a),ReportDraftAuthorOutcome.recorded);
    expect(writes(),1);expect(observations(),1);
    expect(api.calls.where((r)=>r.method=='PUT').single.data,{'templateId':_template,'expectedRevision':0,
      'teacherRemarks':'Synthetic note','principalRemarks':null});
    expect(await confirm(a),ReportDraftAuthorOutcome.notSent);
    expect(await confirm(b),ReportDraftAuthorOutcome.notSent);expect(writes(),1);
    expect(api.calls.where((r)=>r.path.contains('assigned-report-review')||r.path.contains('/publish')||
      r.path.contains('/approve')||r.path.contains('/family')),isEmpty);
  });
  test('approve or publish only cannot open author, generic missing and unmarked or malformed context never authorize creation',()async{
    final l=await learner();
    grants=[_approve];
    await expectLater(basis(l),throwsA(isA<DirectoryFailure>()));expect(writes(),0);
    grants=[_draft];knownAbsence=false;
    await expectLater(basis(l),throwsA(isA<DirectoryFailure>()));expect(writes(),0);
    knownAbsence=true;marker=false;
    await expectLater(basis(l),throwsA(isA<DirectoryFailure>()));
    marker=true;context={..._context,'classId':_other};
    await expectLater(basis(l),throwsA(isA<DirectoryFailure>()));
    context=_context;
    for(final bad in ['age','length','coding','duplicate-cache','duplicate-marker']){
      fault=bad;await expectLater(basis(l),throwsA(isA<DirectoryFailure>()));
    }
    expect(writes(),0);expect(observations(),0);
  });
  test('prior and proposed principal require existing approval and malformed remarks rejected before confirmation',()async{
    prior=_snapshot(principal:'Previous principal');
    final l=await learner(),b=await basis(l),t=await template(l);
    expect(b.priorPrincipalRemarks,'Previous principal');
    expect(ReportAuthorProposal.prepare(b,t,'Synthetic note',''),isNull);
    prior=null;
    final fresh=await basis(l);
    expect(ReportAuthorProposal.prepare(fresh,t,'Synthetic note','New principal'),isNull);
    expect(ReportAuthorProposal.prepare(fresh,t,String.fromCharCode(0xd800),''),isNull);
    expect(ReportAuthorProposal.prepare(fresh,t,List.filled(1601,'a').join(),''),isNull);
    expect(writes(),0);
    grants=[_draft,_approve];school=SchoolMembership.fromJson({...allowedSchool,'permissions':grants});
    prior=_snapshot(principal:'Previous principal');
    final p=await proposal(principal:'New principal'),r=await review(p);
    grants=[_draft];expect(await confirm(r),ReportDraftAuthorOutcome.notSent);expect(writes(),0);
  });
  test('current draft or template change invalidates prepared review before send',()async{
    prior=_snapshot();
    final p=await proposal(),r=await review(p);
    prior=_snapshot(version:2);
    expect(await confirm(r),ReportDraftAuthorOutcome.notSent);expect(writes(),0);
    prior=_snapshot();
    final second=await review(await proposal());
    templateDetail={..._templateRow,'sections':_sections.reversed.toList()};
    expect(await confirm(second),ReportDraftAuthorOutcome.notSent);expect(writes(),0);
  });
  test('lost confirmation allows only noncausal exact version observation, no retry or competing review',()async{
    final p=await proposal(),r=await review(p),held=await review(p);
    lost=true;expect(await confirm(r),ReportDraftAuthorOutcome.uncertain);expect(writes(),1);
    expect(await confirm(held),ReportDraftAuthorOutcome.notSent);
    await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
    final valid=observed;
    observed=null;expect(await check(r),ReportDraftAuthorOutcome.uncertain);
    observed=valid;versionMarker=false;expect(await check(r),ReportDraftAuthorOutcome.uncertain);
    versionMarker=true;observed=_snapshot(revision:3);
    expect(await check(r),ReportDraftAuthorOutcome.observed);expect(writes(),1);
    expect(api.calls.where((q)=>q.path==_path&&q.queryParameters.isNotEmpty).every((q)=>q.method=='GET'),isTrue);
  });
  test('valid immediate receipt requires exact hidden exam id/version and full immutable readback',()async{
    final p=await proposal(),r=await review(p);
    observed=_snapshot(exams:[{..._source,'examId':_other}]);
    expect(await confirm(r),ReportDraftAuthorOutcome.uncertain);expect(writes(),1);
    expect(r.mayCheck,isFalse);
    final count=observations();
    observed=_snapshot();expect(await check(r),ReportDraftAuthorOutcome.uncertain);
    expect(observations(),count);expect(writes(),1);
    await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
  });
  test('valid exact historical version with different intended remarks latches neutral conflict after lost response',()async{
    final p=await proposal(),r=await review(p);
    lost=true;expect(await confirm(r),ReportDraftAuthorOutcome.uncertain);
    observed=_snapshot(teacher:'Different');
    expect(await check(r),ReportDraftAuthorOutcome.uncertain);expect(r.mayCheck,isFalse);
    final count=observations();
    observed=_snapshot();
    expect(await check(r),ReportDraftAuthorOutcome.uncertain);
    expect(observations(),count);expect(writes(),1);
    await expectLater(review(p),throwsA(isA<DirectoryFailure>()));
  });
  test('late current grant loss and same-generation bearer rotation do not produce recorded result or resend',()async{
    final p=await proposal(),r=await review(p);
    rotate=true;expect(await confirm(r),ReportDraftAuthorOutcome.notSent);expect(writes(),0);
    rotate=false;
    final refreshed=await review(await proposal());
    lateLoss=true;expect(await confirm(refreshed),ReportDraftAuthorOutcome.uncertain);expect(writes(),1);
    expect(await check(refreshed),ReportDraftAuthorOutcome.uncertain);
    final epoch=session.suspendProtectedReads();await session.resumeProtectedReads(epoch,revalidate:false);
    expect(await confirm(refreshed),ReportDraftAuthorOutcome.notSent);expect(writes(),1);
  });
  testWidgets('draft-only staff deliberately selects exact learner, template and normalized remarks, then one private draft save',(tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    Future<void> tap(String label,String expected,{double step=140,bool scrollExpected=false})async{
      final target=find.text(label).hitTestable();
      if(target.evaluate().isEmpty){
        await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first,maxScrolls:35);
        await tester.pump();
      }
      expect(target,findsOneWidget);
      await tester.runAsync(()async{await tester.tap(target);});
      for(var i=0;i<100;i++){
        await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
        await tester.pump(const Duration(milliseconds:10));
        if(find.text(expected).evaluate().isNotEmpty){break;}
      }
      if(scrollExpected&&find.text(expected).hitTestable().evaluate().isEmpty){
        await tester.scrollUntilVisible(find.text(expected).hitTestable(),step,
          scrollable:find.byType(Scrollable).first,maxScrolls:20);
        await tester.pump();
      }
      expect(scrollExpected?find.text(expected).hitTestable():find.text(expected),findsOneWidget);
    }
    int calls(String path)=>api.calls.where((r)=>r.path==path).length;
    await tap('Oak Grove','School tools · Read only');
    await tap('Author private report draft','Load authorized report draft cohorts');
    expect(calls(_cohorts),0);expect(calls(_roster),0);expect(calls(_path),0);expect(writes(),0);
    await tap('Load authorized report draft cohorts','Year one · Term one');
    expect(calls(_cohorts),1);expect(calls(_roster),0);
    await tap('Year one · Term one','Load exact cohort report learners');
    expect(calls(_roster),0);expect(calls(_path),0);
    await tap('Load exact cohort report learners','Synthetic Learner');
    expect(calls(_roster),1);expect(calls(_path),0);
    await tap('Synthetic Learner','Check exact current private report draft');
    expect(calls(_path),0);expect(calls(_templates),0);
    await tap('Check exact current private report draft','The authorized current context has no recorded report card.');
    expect(calls(_templates),0);expect(writes(),0);
    await tap('Load current report templates','Synthetic template',scrollExpected:true);
    expect(calls(_detail),0);
    await tap('Synthetic template','Selected template: Synthetic template · Version 1',scrollExpected:true);
    expect(calls(_detail),1);expect(writes(),0);
    final remarks=find.byType(TextField).hitTestable();
    if(remarks.evaluate().isEmpty){
      await tester.scrollUntilVisible(remarks,140,scrollable:find.byType(Scrollable).first,maxScrolls:20);
    }
    expect(remarks,findsOneWidget);
    await tester.enterText(remarks,' Synthetic note ');await tester.pump();
    await tap('Review exact next report draft','Exact proposed draft version 1',scrollExpected:true);
    expect(writes(),0);expect(observations(),0);
    await tap('I confirm saving this exact private draft request once.','Confirm exact report draft save',scrollExpected:true);
    expect(writes(),0);
    await tap('Confirm exact report draft save',
      'Matching recorded report draft version verified by its exact receipt and historical read. This is not a current approval, release or delivery claim.');
    expect(writes(),1);expect(observations(),1);
    expect(api.calls.where((r)=>r.path.contains('/publish')||r.path.contains('/approve')||r.path.contains('/family')),isEmpty);
    await tap('Return to school tools','School tools · Read only',step:-140);
    expect(find.text('Synthetic Learner'),findsNothing);expect(find.text('Synthetic note'),findsNothing);
    await tap('Author private report draft','Load authorized report draft cohorts');
    expect(calls(_cohorts),1);
    await tap('Load authorized report draft cohorts','Year one · Term one');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);
    expect(find.text('Year one · Term one'),findsNothing);expect(writes(),1);
  });
}
