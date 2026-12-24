import 'dart:async';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,TextField,FilledButton;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,failure,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

final _configure={...allowedSchool,'permissions':['reports.cards.template']};
final _draft={...allowedSchool,'permissions':['reports.cards.draft']};
const _base='/api/v1/schools/$schoolId/report-card-templates';
const _id='dc72a4ad-2d28-415f-8d2a-000000000002',_point='$_base/$_id';
const _sections=<ReportTemplateVersionSection>[
  (kind:StaffReportSectionKind.examResults,heading:' Exam results '),
  (kind:StaffReportSectionKind.principalRemarks,heading:'Principal heading'),
];
const _wireSections=[
  {'kind':'EXAM_RESULTS','heading':'Exam results'},
  {'kind':'PRINCIPAL_REMARKS','heading':'Principal heading'},
];

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter api;
  final school=SchoolMembership.fromJson(_configure);
  late List<Map<String,Object>> members;
  Map<String,Object?>? saved,receiptOverride,pointOverride;
  bool unsafePost=false;
  int postStatus=201,pointStatus=200;
  Completer<(int,Object?)>? heldPost;
  Completer<void>? postStarted;
  setUp(()async{
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));directory=SchoolDirectory(dio,session);
    members=[_configure];saved=null;receiptOverride=null;pointOverride=null;
    unsafePost=false;postStatus=201;pointStatus=200;heldPost=null;postStarted=null;
    api=DirectoryAdapter((r){
      if(r.path==_base&&r.method=='POST'){
        final body=r.data as Map<String,Object?>;
        saved={'id':_id,'key':body['key'],'label':body['label'],'version':(body['expectedVersion'] as int)+1,
          'sections':body['sections']};
        if(heldPost!=null){postStarted?.complete();return heldPost!.future;}
        return (postStatus,receiptOverride??saved);
      }
      if(r.path==_point&&r.method=='GET'){return (pointStatus,pointOverride??saved);}
      return switch(r.path){
        '/api/v1/me/schools'=>(200,members),
        _base=>(200,[{'id':'dc72a4ad-2d28-415f-8d2a-000000000001','key':'existing-report','label':'Existing report','version':2}]),
        _=>(404,null),
      };
    });
    dio.httpClientAdapter=api;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control',unsafePost&&r.requestOptions.method=='POST'?'public':'no-store');h.next(r);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<ReviewedReportTemplateCreation> review({String key='new-report',String label=' New report ',
      List<ReportTemplateVersionSection> sections=_sections,SchoolMembership? member})=>
    directory.reviewReportTemplateCreation(member??school,key,label,sections,cancel:CancelToken());
  Future<ReportTemplateCreationOutcome> confirm(ReviewedReportTemplateCreation d,{bool checked=true})=>
    directory.confirmReportTemplateCreation(school,d,confirmed:checked,cancel:CancelToken());
  Future<ReportTemplateCreationOutcome> check(ReviewedReportTemplateCreation d)=>
    directory.checkReportTemplateCreation(school,d,cancel:CancelToken());
  int posts()=>api.requests.where((r)=>r.method=='POST').length;
  int points()=>api.requests.where((r)=>r.path==_point).length;
  int scans()=>api.requests.where((r)=>r.path==_base&&r.method=='GET').length;

  test('canonical first proposal, explicit checkbox, one exact CAS0 then exact private known ID',()async{
    final d=await review(),other=await review(label:'Different label'),before=api.requests.length;
    expect(d.key,'new-report');expect(d.label,'New report');
    expect(d.sections.map((s)=>s.heading),['Exam results','Principal heading']);
    expect(posts(),0);expect(points(),0);expect(scans(),0);
    expect(await confirm(d,checked:false),ReportTemplateCreationOutcome.notSent);
    expect(api.requests.length,before);
    expect(await confirm(d),ReportTemplateCreationOutcome.recorded);
    expect(await confirm(d),ReportTemplateCreationOutcome.notSent);
    expect(await confirm(other),ReportTemplateCreationOutcome.notSent);
    expect(posts(),1);expect(points(),1);expect(scans(),0);
    final post=api.requests.singleWhere((r)=>r.method=='POST');
    expect(post.path,_base);
    expect(post.data,{'key':'new-report','label':'New report','expectedVersion':0,'sections':_wireSections});
    expect(saved?['version'],1);expect(saved?['id'],_id);
    for(final r in api.requests){
      expect(r.headers['Authorization'],'Bearer access-initial');expect(r.followRedirects,isFalse);
      expect(r.queryParameters,isEmpty);expect(r.headers['Cache-Control'],'no-store');
    }
  });
  test('invalid key/raw text/duplicate or empty sections and reader grant denied before requests',()async{
    final before=api.requests.length;
    for(final key in [' New-report','New-report','1report','a'*41,'report\n']){
      await expectLater(review(key:key),failure(DirectoryFailureKind.forbidden));
    }
    for(final label in [' ', 'a'*121, '\u00a0','invalid\u0085text']){
      await expectLater(review(label:label),failure(DirectoryFailureKind.forbidden));
    }
    await expectLater(review(sections:[]),failure(DirectoryFailureKind.forbidden));
    await expectLater(review(sections:[_sections.first,_sections.first]),failure(DirectoryFailureKind.forbidden));
    await expectLater(review(sections:[(kind:StaffReportSectionKind.teacherRemarks,heading:'\ufeff')]),
      failure(DirectoryFailureKind.forbidden));
    await expectLater(review(member:SchoolMembership.fromJson(_draft)),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.length,before);expect(posts(),0);
  });
  test('current configure loss before send denies; same school identity drift denied',()async{
    final d=await review();members=[_draft];
    expect(await confirm(d),ReportTemplateCreationOutcome.notSent);
    members=[{..._configure,'displayName':'Different school'}];
    expect(await confirm(d),ReportTemplateCreationOutcome.notSent);
    expect(posts(),0);expect(points(),0);expect(scans(),0);
  });
  for(final status in [409,503,200]){
    test('native status $status cannot establish new ID nor resend; same key fenced across reopen',()async{
      final d=await review();postStatus=status;
      expect(await confirm(d),ReportTemplateCreationOutcome.uncertain);
      expect(d.mayCheck,isFalse);final before=api.requests.length;
      expect(await check(d),ReportTemplateCreationOutcome.uncertain);
      expect(await confirm(d),ReportTemplateCreationOutcome.notSent);
      await expectLater(review(label:'Changed'),failure(DirectoryFailureKind.forbidden));
      expect(api.requests.length,before);expect(posts(),1);expect(points(),0);expect(scans(),0);
      final distinct=await review(key:'other-report');expect(distinct.key,'other-report');
    });
  }
  test('unprivate 201 cannot authorize known ID',()async{
    final d=await review();unsafePost=true;
    expect(await confirm(d),ReportTemplateCreationOutcome.uncertain);
    expect(d.mayCheck,isFalse);expect(await check(d),ReportTemplateCreationOutcome.uncertain);
    expect(posts(),1);expect(points(),0);expect(scans(),0);
  });
  for(final drift in ['key','version','label','order']){
    test('valid wrong $drift receipt cannot authorize point or resend',()async{
      final d=await review();
      receiptOverride={'id':_id,'key':'new-report','label':'New report','version':1,'sections':_wireSections};
      if(drift=='key'){receiptOverride!['key']='other-report';}
      if(drift=='version'){receiptOverride!['version']=2;}
      if(drift=='label'){receiptOverride!['label']='Other label';}
      if(drift=='order'){receiptOverride!['sections']=_wireSections.reversed.toList();}
      expect(await confirm(d),ReportTemplateCreationOutcome.uncertain);
      expect(d.mayCheck,isFalse);expect(await check(d),ReportTemplateCreationOutcome.uncertain);
      expect(await confirm(d),ReportTemplateCreationOutcome.notSent);expect(posts(),1);expect(points(),0);
    });
  }
  test('trusted locator permits only exact immutable GET after temporary point failure',()async{
    final d=await review();pointStatus=503;
    expect(await confirm(d),ReportTemplateCreationOutcome.uncertain);expect(d.mayCheck,isTrue);
    pointStatus=200;expect(await check(d),ReportTemplateCreationOutcome.observed);
    expect(d.mayCheck,isFalse);expect(await confirm(d),ReportTemplateCreationOutcome.notSent);
    expect(posts(),1);expect(points(),2);expect(scans(),0);
  });
  test('valid contradictory known immutable point permanently blocks later matching observation',()async{
    final d=await review();pointOverride={'id':_id,'key':'new-report','label':'Other label','version':1,'sections':_wireSections};
    expect(await confirm(d),ReportTemplateCreationOutcome.uncertain);expect(d.mayCheck,isFalse);
    pointOverride=null;final before=api.requests.length;
    expect(await check(d),ReportTemplateCreationOutcome.uncertain);
    expect(await confirm(d),ReportTemplateCreationOutcome.notSent);
    expect(api.requests.length,before);expect(posts(),1);expect(points(),1);
  });
  test('raw suspension clears all proposal contents synchronously',()async{
    final d=await review();session.suspendProtectedReads();
    expect(d.key,isNull);expect(d.label,isNull);expect(d.sections,isEmpty);
    expect(await confirm(d),ReportTemplateCreationOutcome.notSent);expect(posts(),0);
  });
  test('held POST denies concurrent check/confirm, actual same-generation rotation clears proposal',()async{
    final d=await review(),lease=await session.access(),generation=session.generation;
    heldPost=Completer<(int,Object?)>();postStarted=Completer<void>();
    final pending=confirm(d);await postStarted!.future;
    try{
      final before=api.requests.length;
      expect(await confirm(d),ReportTemplateCreationOutcome.notSent);
      expect(await check(d),ReportTemplateCreationOutcome.uncertain);
      expect(api.requests.length,before);
      await session.access(rejected:lease);expect(session.generation,generation);
      expect(d.key,isNull);expect(d.label,isNull);expect(d.sections,isEmpty);
    }finally{heldPost!.complete((201,saved));}
    expect(await pending,ReportTemplateCreationOutcome.uncertain);
    expect(posts(),1);expect(points(),0);expect(scans(),0);
  });
  test('late configure loss after held POST cannot retain receipt locator',()async{
    final d=await review();
    heldPost=Completer<(int,Object?)>();postStarted=Completer<void>();
    final pending=confirm(d);await postStarted!.future;
    members=[_draft];heldPost!.complete((201,saved));
    expect(await pending,ReportTemplateCreationOutcome.uncertain);expect(d.mayCheck,isFalse);
    expect(await check(d),ReportTemplateCreationOutcome.uncertain);
    expect(posts(),1);expect(points(),0);expect(scans(),0);
  });
  Future<Finder> visible(WidgetTester tester,Finder target,{double step=140})async{
    if(target.hitTestable().evaluate().isEmpty){
      if(target.evaluate().length==1){await tester.ensureVisible(target);await tester.pump();}
      else{await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first);await tester.pump();}
    }
    expect(target.hitTestable(),findsOneWidget);
    return target.hitTestable();
  }
  Future<void> tap(WidgetTester tester,String text,String shown,{double step=140})async{
    final target=await visible(tester,find.text(text),step:step);
    await tester.runAsync(()async{await tester.tap(target);});
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(find.text(shown).evaluate().isNotEmpty){break;}
    }
    expect(find.text(shown),findsOneWidget);
  }
  Future<void> enter(WidgetTester tester,String label,String value)async{
    final field=find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText==label);
    await visible(tester,field);
    await tester.enterText(field,value);await tester.pump();
  }
  Future<void> openRegister(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tap(tester,'Oak Grove','School tools · Read only');
    await tap(tester,'Report card templates','Existing report');
    await visible(tester,find.text('Existing report'));
    expect(scans(),1);expect(posts(),0);expect(points(),0);
  }
  Future<void> openCreation(WidgetTester tester)async{
    await openRegister(tester);
    final before=api.requests.length;
    await tap(tester,'Review a new report template','Create a first immutable report template version',step:-140);
    expect(api.requests.length,before);
    final emptyReview=find.widgetWithText(FilledButton,'Review exact first template version');
    await visible(tester,emptyReview);
    expect(tester.widget<FilledButton>(emptyReview).onPressed,isNull);
    await visible(tester,find.text('Create a first immutable report template version'),step:-140);
    await enter(tester,'New template key','new-report');
    await enter(tester,'New template label','New report');
    final addExam=await visible(tester,find.text('Add Exam results section'));
    await tester.tap(addExam);await tester.pump();
    final addPrincipal=await visible(tester,find.text('Add Principal remarks section'));
    await tester.tap(addPrincipal);await tester.pump();
    await enter(tester,'Exam results heading','Exam results');
    await enter(tester,'Principal remarks heading','Principal heading');
    expect(posts(),0);expect(points(),0);expect(scans(),1);
    final start=api.requests.length,lease=await session.access();
    final prepare=await visible(tester,find.text('Review exact first template version'));
    await tester.runAsync(()async{await tester.tap(prepare);});
    final heading=find.text('Review proposed first immutable template version');
    final send=find.widgetWithText(FilledButton,'Request reviewed first template version');
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty){break;}
    }
    expect(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty,isTrue);
    final trace=api.requests.skip(start).toList();
    expect(trace.map((r)=>r.path),['/api/v1/me/schools']);
    for(final r in trace){
      expect(r.method,'GET');expect(r.data,isNull);expect(r.queryParameters,isEmpty);
      expect(r.headers['Authorization'],'Bearer ${lease.token}');
      expect(r.headers['Cache-Control'],'no-store');expect(r.followRedirects,isFalse);
    }
    await visible(tester,heading,step:-140);
    await visible(tester,find.text('new-report'));
    await visible(tester,find.text('New report'));
    await visible(tester,find.text('Section 1: Exam results'));
    await visible(tester,find.text('Section 2: Principal remarks'));
    await visible(tester,find.text('Principal heading'));
    await visible(tester,find.text('I confirm requesting this exact first immutable template version once.'));
    await visible(tester,send);
    expect(tester.widget<FilledButton>(send).onPressed,isNull);
    expect(posts(),0);expect(points(),0);expect(scans(),1);
  }
  const checkbox='I confirm requesting this exact first immutable template version once.';
  const send='Request reviewed first template version';
  testWidgets('current configure register explicit new key and ordered sections, one CAS0 and exact point',(tester)async{
    await openCreation(tester);
    await tap(tester,checkbox,send,step:-140);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,send)).onPressed,isNotNull);
    expect(posts(),0);
    await tap(tester,send,'Exact first immutable template version confirmed by its receipt and fresh read-back. No student report card was changed.');
    expect(posts(),1);expect(points(),1);expect(scans(),1);
    expect(api.requests.singleWhere((r)=>r.method=='POST').data,
      {'key':'new-report','label':'New report','expectedVersion':0,'sections':_wireSections});
    final before=api.requests.length;
    await tap(tester,'Return to report card templates','Load fresh report card templates',step:-140);
    expect(api.requests.length,before);
    await tap(tester,'Load fresh report card templates','Existing report');
    expect(scans(),2);expect(posts(),1);expect(tester.takeException(),isNull);
  });
  testWidgets('existing DRAFT reader cannot enter first-version creation',(tester)async{
    members=[_draft];await openRegister(tester);
    expect(find.text('Review a new report template'),findsNothing);
    expect(posts(),0);expect(points(),0);
  });
  testWidgets('late configure loss after review and checkbox prevents send',(tester)async{
    await openCreation(tester);await tap(tester,checkbox,send,step:-140);
    members=[_draft];
    await tap(tester,send,'No first template version request was sent by this confirmation. Return for a fresh review.');
    expect(posts(),0);expect(points(),0);expect(scans(),1);expect(tester.takeException(),isNull);
  });
  Future<void> clearedAndReopen(WidgetTester tester,int before)async{
    await tester.pumpAndSettle();
    expect(find.text('Existing report'),findsNothing);expect(find.text('New report'),findsNothing);
    expect(find.text('new-report'),findsNothing);expect(find.text('Principal heading'),findsNothing);
    expect(find.text(send),findsNothing);
    expect(find.text('Load fresh report card templates'),findsOneWidget);
    expect(api.requests.length,before);expect(posts(),0);expect(points(),0);
    await tap(tester,'Load fresh report card templates','Existing report');
    await tap(tester,'Review a new report template','Create a first immutable report template version',step:-140);
    final key=find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText=='New template key');
    await visible(tester,key);
    expect(tester.widget<TextField>(key).controller?.text,isEmpty);
    expect(find.text('New report'),findsNothing);expect(posts(),0);expect(scans(),2);expect(tester.takeException(),isNull);
  }
  testWidgets('raw suspension and immediate resume clear private creator and parent; explicit fresh register',(tester)async{
    await openCreation(tester);await tap(tester,checkbox,send,step:-140);
    final before=api.requests.length,epoch=session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch,revalidate:false);
    await clearedAndReopen(tester,before);
  });
  testWidgets('same-generation real rotation clears parent and editor; fresh register uses new token only',(tester)async{
    await openCreation(tester);await tap(tester,checkbox,send,step:-140);
    final before=api.requests.length,lease=await session.access(),generation=session.generation;
    final rotated=await session.access(rejected:lease);
    expect(rotated.token,'access-rotated');expect(session.generation,generation);
    await clearedAndReopen(tester,before);
    expect(api.requests.skip(before).every((r)=>r.method=='GET'&&r.headers['Authorization']=='Bearer access-rotated'),isTrue);
    expect(posts(),0);
  });
}
