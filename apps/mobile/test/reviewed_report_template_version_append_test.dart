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
const _old='dc72a4ad-2d28-415f-8d2a-000000000001',_newId='dc72a4ad-2d28-415f-8d2a-000000000002';
const _source='$_base/$_old',_point='$_base/$_newId';
const _sections=[
  {'kind':'EXAM_RESULTS','heading':'Exam results'},
  {'kind':'TEACHER_REMARKS','heading':'Teacher notes'},
  {'kind':'PRINCIPAL_REMARKS','heading':'Principal notes'},
  {'kind':'ATTENDANCE_SUMMARY','heading':'Attendance summary'},
];
const _headings=['Revised outcomes','Teacher notes','Principal notes','Revised attendance'];
const _editedSections=[
  {'kind':'EXAM_RESULTS','heading':'Revised outcomes'},
  {'kind':'TEACHER_REMARKS','heading':'Teacher notes'},
  {'kind':'PRINCIPAL_REMARKS','heading':'Principal notes'},
  {'kind':'ATTENDANCE_SUMMARY','heading':'Revised attendance'},
];

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter api;
  final school=SchoolMembership.fromJson(_configure);
  late List<Map<String,Object>> members;
  late Map<String,Object?> source,summary;
  Map<String,Object?>? saved,receiptOverride,pointOverride;
  bool unsafePost=false,unsafeSource=false,latestCatalogue=false;
  int postStatus=201,pointStatus=200,sourceStatus=200;
  Completer<(int,Object?)>? heldPost;
  Completer<void>? postStarted;
  setUp(()async{
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));directory=SchoolDirectory(dio,session);
    members=[_configure];summary={'id':_old,'key':'synthetic-report','label':'Synthetic report','version':2};
    source={...summary,'sections':_sections};
    saved=null;receiptOverride=null;pointOverride=null;unsafePost=false;unsafeSource=false;latestCatalogue=false;
    postStatus=201;pointStatus=200;sourceStatus=200;heldPost=null;postStarted=null;
    api=DirectoryAdapter((r){
      if(r.path==_base&&r.method=='POST'){
        final body=r.data as Map<String,Object?>;
        saved={'id':_newId,'key':body['key'],'label':body['label'],'version':(body['expectedVersion'] as int)+1,
          'sections':body['sections']};
        if(heldPost!=null){postStarted?.complete();return heldPost!.future;}
        return (postStatus,receiptOverride??saved);
      }
      if(r.path==_point&&r.method=='GET'){return (pointStatus,pointOverride??saved);}
      if(r.path==_source&&r.method=='GET'){return (sourceStatus,source);}
      return switch(r.path){
        '/api/v1/me/schools'=>(200,members),
        _base=>(200,[if(latestCatalogue&&saved!=null)
          {for(final k in ['id','key','label','version'])k:saved![k]}
          else summary]),
        _=>(404,null),
      };
    });
    dio.httpClientAdapter=api;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      final invalid=(unsafePost&&r.requestOptions.path==_base&&r.requestOptions.method=='POST')||
        (unsafeSource&&r.requestOptions.path==_source);
      r.headers.set('Cache-Control',invalid?'public':'no-store');h.next(r);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<StaffReportTemplate> selected({SchoolMembership? member})async=>
    (await directory.staffReportTemplates(member??school,cancel:CancelToken())).rows.single;
  Future<ReportTemplateVersionBasis> basis()async=>
    directory.loadReportTemplateVersionBasis(school,await selected(),cancel:CancelToken());
  Future<ReviewedReportTemplateVersionAppend> review(ReportTemplateVersionBasis b,
      {String label='  Revised report  ',List<String> headings=_headings})=>
    directory.reviewReportTemplateVersionAppend(school,b,label,headings,cancel:CancelToken());
  Future<ReportTemplateVersionAppendOutcome> confirm(ReviewedReportTemplateVersionAppend d,{bool checked=true})=>
    directory.confirmReportTemplateVersionAppend(school,d,confirmed:checked,cancel:CancelToken());
  Future<ReportTemplateVersionAppendOutcome> check(ReviewedReportTemplateVersionAppend d)=>
    directory.checkReportTemplateVersionAppend(school,d,cancel:CancelToken());
  int posts()=>api.requests.where((r)=>r.method=='POST').length;
  int points()=>api.requests.where((r)=>r.path==_point).length;

  test('native Java strip raw UTF16, point trim-empty parity, Unicode15 format/control rejection',(){
    expect(normalizeReportTemplateVersionText(' \u2000Title\t ',120),'Title');
    expect(normalizeReportTemplateVersionText('\u00a0Title\u00a0',120),'\u00a0Title\u00a0');
    expect(normalizeReportTemplateVersionText('\u00a0',120),isNull);
    expect(normalizeReportTemplateVersionText('\uFEFF',120),isNull);
    expect(normalizeReportTemplateVersionText('A\uFEFFB',120),isNull);
    for(final invalid in ['A\u0000B','A\u0085B','A\u202eB','A\u{1343f}B']){
      expect(normalizeReportTemplateVersionText(invalid,90),isNull);
    }
    expect(normalizeReportTemplateVersionText('a'*120,120),'a'*120);
    expect(normalizeReportTemplateVersionText('a'*120+' ',120),isNull);
    expect(normalizeReportTemplateVersionText('a'*90,90),'a'*90);
    expect(normalizeReportTemplateVersionText('a'*91,90),isNull);
  });
  test('known selected immutable basis, literal configure, exact kind/order and principal heading no write',()async{
    final b=await basis();
    expect(b.version,2);expect(b.label,'Synthetic report');
    expect(b.sections.map((s)=>s.kind),[
      StaffReportSectionKind.examResults,StaffReportSectionKind.teacherRemarks,
      StaffReportSectionKind.principalRemarks,StaffReportSectionKind.attendanceSummary,
    ]);
    final d=await review(b);
    expect(d.label,'Revised report');expect(d.sourceVersion,2);
    expect(d.sections.map((s)=>s.heading),_headings);
    expect(d.sections.map((s)=>s.kind),b.sections.map((s)=>s.kind));
    expect(api.requests.where((r)=>r.path==_source),hasLength(2));
    expect(posts(),0);expect(points(),0);
  });
  test('existing DRAFT author reader is not configure authority; no wrong-scope or raw request',()async{
    members=[_draft];
    final reader=SchoolMembership.fromJson(_draft);
    final choice=await selected(member:reader);
    final before=api.requests.length;
    await expectLater(directory.loadReportTemplateVersionBasis(reader,choice,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    await expectLater(directory.loadReportTemplateVersionBasis(school,choice,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.length,before);
    expect(posts(),0);expect(points(),0);
  });
  test('no principal heading edit/raw reformat, section count change or unchanged proposal',()async{
    final b=await basis(),before=api.requests.length;
    for(final labels in [
      ['Revised outcomes','Teacher notes','Changed principal','Revised attendance'],
      ['Revised outcomes','Teacher notes',' Principal notes ','Revised attendance'],
      ['Revised outcomes','Teacher notes','Principal notes'],
    ]){
      await expectLater(review(b,headings:labels),failure(DirectoryFailureKind.forbidden));
    }
    await expectLater(review(b,label:'Synthetic report',headings:_sections.map((s)=>s['heading']!).toList()),
      failure(DirectoryFailureKind.forbidden));
    expect(api.requests.length,before);expect(posts(),0);
  });
  test('stale source, malformed duplicate sections and late configure loss deny review',()async{
    final b=await basis();
    source={...summary,'sections':[
      _sections[0],_sections[1],{'kind':'PRINCIPAL_REMARKS','heading':'Changed'},_sections[3],
    ]};
    await expectLater(review(b),failure(DirectoryFailureKind.forbidden));
    source={...summary,'sections':[_sections[0],_sections[0]]};
    await expectLater(review(b),failure(DirectoryFailureKind.invalidResponse));
    source={...summary,'sections':_sections};unsafeSource=true;
    await expectLater(review(b),failure(DirectoryFailureKind.invalidResponse));unsafeSource=false;
    members=[_draft];
    await expectLater(review(b),failure(DirectoryFailureKind.forbidden));
    expect(posts(),0);expect(points(),0);
  });
  test('explicit unchecked sends zero; one POST201 new UUID same key/version+1 and exact known point',()async{
    final b=await basis(),d=await review(b),other=await review(b),before=api.requests.length;
    expect(await confirm(d,checked:false),ReportTemplateVersionAppendOutcome.notSent);
    expect(api.requests.length,before);
    expect(await confirm(d),ReportTemplateVersionAppendOutcome.recorded);
    expect(await confirm(d),ReportTemplateVersionAppendOutcome.notSent);
    expect(await confirm(other),ReportTemplateVersionAppendOutcome.notSent);
    expect(posts(),1);expect(points(),1);
    final post=api.requests.singleWhere((r)=>r.method=='POST');
    expect(post.path,_base);
    expect(post.data,{'key':'synthetic-report','label':'Revised report','expectedVersion':2,'sections':_editedSections});
    expect(saved?['id'],_newId);expect(saved?['version'],3);
    expect(source['id'],_old);expect(source['version'],2);expect(source['sections'],_sections);
    for(final r in api.requests.where((r)=>r.path!=_base||r.method=='POST')){
      expect(r.headers['Authorization'],'Bearer access-initial');
      expect(r.followRedirects,isFalse);expect(r.queryParameters,isEmpty);
    }
  });
  test('late source immutable drift or literal configure loss before POST sends zero',()async{
    final d=await review(await basis());
    source={...summary,'label':'Changed source','sections':_sections};
    expect(await confirm(d),ReportTemplateVersionAppendOutcome.notSent);
    source={...summary,'sections':_sections};members=[_draft];
    expect(await confirm(d),ReportTemplateVersionAppendOutcome.notSent);
    expect(posts(),0);expect(points(),0);
  });
  test('lost response no trusted ID or catalogue scan, same key/version fence across changed proposal',()async{
    final d=await review(await basis());postStatus=503;
    expect(await confirm(d),ReportTemplateVersionAppendOutcome.uncertain);
    expect(d.mayCheck,isFalse);expect(saved?['id'],_newId);
    final before=api.requests.length;
    expect(await check(d),ReportTemplateVersionAppendOutcome.uncertain);
    expect(await confirm(d),ReportTemplateVersionAppendOutcome.notSent);
    expect(api.requests.length,before);
    final reopened=await basis(),count=api.requests.length;
    await expectLater(review(reopened,label:'Different reviewed label'),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.length,count);expect(posts(),1);expect(points(),0);
  });
  test('wrong status200 exact body cannot authorize known-ID read',()async{
    final d=await review(await basis());postStatus=200;
    expect(await confirm(d),ReportTemplateVersionAppendOutcome.uncertain);
    expect(d.mayCheck,isFalse);expect(await check(d),ReportTemplateVersionAppendOutcome.uncertain);
    expect(posts(),1);expect(points(),0);
  });
  test('unprivate 201 exact body cannot authorize known-ID read',()async{
    final d=await review(await basis());unsafePost=true;
    expect(await confirm(d),ReportTemplateVersionAppendOutcome.uncertain);
    expect(d.mayCheck,isFalse);expect(await check(d),ReportTemplateVersionAppendOutcome.uncertain);
    expect(posts(),1);expect(points(),0);
  });
  for(final drift in ['source-id','key','version','principal','order']){
    test('private exact-shaped wrong $drift receipt cannot establish new ID',()async{
      final d=await review(await basis());
      receiptOverride={'id':_newId,'key':'synthetic-report','label':'Revised report','version':3,'sections':_editedSections};
      if(drift=='source-id'){receiptOverride!['id']=_old;}
      if(drift=='key'){receiptOverride!['key']='different-key';}
      if(drift=='version'){receiptOverride!['version']=4;}
      if(drift=='principal'){receiptOverride!['sections']=[
        _editedSections[0],_editedSections[1],{'kind':'PRINCIPAL_REMARKS','heading':'Changed'},_editedSections[3],
      ];}
      if(drift=='order'){receiptOverride!['sections']=[_editedSections[1],_editedSections[0],_editedSections[2],_editedSections[3]];}
      expect(await confirm(d),ReportTemplateVersionAppendOutcome.uncertain);
      expect(d.mayCheck,isFalse);expect(await check(d),ReportTemplateVersionAppendOutcome.uncertain);
      expect(await confirm(d),ReportTemplateVersionAppendOutcome.notSent);expect(posts(),1);expect(points(),0);
    });
  }
  test('trusted 201 new ID, transient point error then exact read-only immutable observation',()async{
    final d=await review(await basis());pointStatus=503;
    expect(await confirm(d),ReportTemplateVersionAppendOutcome.uncertain);expect(d.mayCheck,isTrue);
    pointStatus=200;expect(await check(d),ReportTemplateVersionAppendOutcome.observed);
    expect(d.mayCheck,isFalse);expect(await confirm(d),ReportTemplateVersionAppendOutcome.notSent);
    expect(posts(),1);expect(points(),2);
  });
  test('contradictory valid exact new ID version content latches, subsequent perfect match cannot release',()async{
    final d=await review(await basis());pointStatus=503;
    expect(await confirm(d),ReportTemplateVersionAppendOutcome.uncertain);expect(d.mayCheck,isTrue);
    pointStatus=200;pointOverride={...saved!,'label':'Changed immutable version'};
    expect(await check(d),ReportTemplateVersionAppendOutcome.uncertain);expect(d.mayCheck,isFalse);
    pointOverride=null;final before=api.requests.length;
    expect(await check(d),ReportTemplateVersionAppendOutcome.uncertain);
    expect(await confirm(d),ReportTemplateVersionAppendOutcome.notSent);expect(api.requests.length,before);
    expect(posts(),1);expect(points(),2);
  });
  test('raw suspension synchronously clears source and proposal before write',()async{
    final b=await basis(),d=await review(b);
    session.suspendProtectedReads();
    expect(b.label,isNull);expect(b.sections,isEmpty);expect(d.label,isNull);expect(d.sections,isEmpty);
    expect(await confirm(d),ReportTemplateVersionAppendOutcome.notSent);expect(posts(),0);
  });
  test('held POST concurrent check/confirm zero extra traffic; same-generation rotation clears review',()async{
    final d=await review(await basis()),lease=await session.access(),generation=session.generation;
    heldPost=Completer<(int,Object?)>();postStarted=Completer<void>();
    final pending=confirm(d);await postStarted!.future;
    try{
      final before=api.requests.length;
      expect(await confirm(d),ReportTemplateVersionAppendOutcome.notSent);
      expect(await check(d),ReportTemplateVersionAppendOutcome.uncertain);
      expect(api.requests.length,before);expect(posts(),1);expect(points(),0);
      await session.access(rejected:lease);expect(session.generation,generation);
      expect(d.label,isNull);expect(d.sections,isEmpty);expect(d.mayCheck,isFalse);
    }finally{heldPost!.complete((201,saved));}
    expect(await pending,ReportTemplateVersionAppendOutcome.uncertain);
    expect(await check(d),ReportTemplateVersionAppendOutcome.uncertain);
    expect(posts(),1);expect(points(),0);
  });
  test('late configure loss before accepting complete receipt denies known point',()async{
    final d=await review(await basis());
    heldPost=Completer<(int,Object?)>();postStarted=Completer<void>();
    final pending=confirm(d);await postStarted!.future;
    members=[_draft];heldPost!.complete((201,saved));
    expect(await pending,ReportTemplateVersionAppendOutcome.uncertain);
    expect(d.mayCheck,isFalse);expect(await check(d),ReportTemplateVersionAppendOutcome.uncertain);
    expect(await confirm(d),ReportTemplateVersionAppendOutcome.notSent);expect(posts(),1);expect(points(),0);
  });
  int sourceReads()=>api.requests.where((r)=>r.path==_source).length;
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
  Future<void> openSource(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tap(tester,'Oak Grove','School tools · Read only');
    await tap(tester,'Report card templates','Synthetic report');
    await tap(tester,'Synthetic report','Refresh template sections');
    await visible(tester,find.text('Teacher notes'));
    expect(sourceReads(),1);expect(posts(),0);expect(points(),0);
  }
  Future<void> enter(WidgetTester tester,String label,String value)async{
    final field=find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText==label);
    await visible(tester,field);
    await tester.enterText(field,value);await tester.pump();
  }
  Future<void> openAppend(WidgetTester tester)async{
    await openSource(tester);
    await tap(tester,'Review append of a template version','Load exact selected template version',step:-140);
    expect(sourceReads(),1);
    await tap(tester,'Load exact selected template version','Saved version 2');
    expect(sourceReads(),2);
    await enter(tester,'Template label','Revised report');
    await enter(tester,'Exam results heading','Revised outcomes');
    await visible(tester,find.text('Principal remarks heading (unchanged)'));
    expect(find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText=='Principal remarks heading'),findsNothing);
    await visible(tester,find.text('Principal notes'));
    await enter(tester,'Attendance summary heading','Revised attendance');
    expect(posts(),0);expect(points(),0);
    final before=api.requests.length,lease=await session.access();
    final prepare=await visible(tester,find.text('Review exact template version append'));
    await tester.runAsync(()async{await tester.tap(prepare);});
    final heading=find.text('Review proposed immutable template version');
    final send=find.widgetWithText(FilledButton,'Request reviewed template version');
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty){break;}
    }
    expect(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty,isTrue);
    final trace=api.requests.skip(before).toList();
    expect(trace.map((r)=>r.path),['/api/v1/me/schools',_source,'/api/v1/me/schools']);
    for(final r in trace){
      expect(r.method,'GET');expect(r.data,isNull);expect(r.queryParameters,isEmpty);
      expect(r.headers['Authorization'],'Bearer ${lease.token}');
      expect(r.headers['Cache-Control'],'no-store');expect(r.followRedirects,isFalse);
    }
    expect(sourceReads(),3);expect(posts(),0);expect(points(),0);
    await visible(tester,heading,step:-140);
    await visible(tester,find.text('Revised report'));
    await visible(tester,find.text('Revised outcomes'));
    await visible(tester,find.text('Principal remarks heading remains exactly unchanged'));
    await visible(tester,find.text('Principal notes'));
    await visible(tester,find.text('Revised attendance'));
    await visible(tester,find.text('I confirm requesting this exact next immutable template version once.'));
    await visible(tester,send);
    expect(tester.widget<FilledButton>(send).onPressed,isNull);
    expect(posts(),0);expect(points(),0);
  }
  testWidgets('real selected saved version changes label and permitted headings only, one POST and exact point',(tester)async{
    await openAppend(tester);
    final button=find.widgetWithText(FilledButton,'Request reviewed template version');
    await tap(tester,'I confirm requesting this exact next immutable template version once.','Request reviewed template version',step:-140);
    expect(tester.widget<FilledButton>(button).onPressed,isNotNull);
    expect(posts(),0);
    await tap(tester,'Request reviewed template version',
      'Exact new immutable template version confirmed by its receipt and fresh read-back. No student report card was changed.');
    expect(posts(),1);expect(points(),1);
    expect(saved?['id'],_newId);expect(saved?['version'],3);expect(saved?['sections'],_editedSections);
    final before=api.requests.length;
    await tap(tester,'Return to report card templates','Load fresh report card templates',step:-140);
    expect(find.text('Review proposed immutable template version'),findsNothing);
    expect(api.requests.length,before);expect(posts(),1);
    latestCatalogue=true;
    await tap(tester,'Load fresh report card templates','Revised report');
    expect(find.text('Version 3'),findsOneWidget);expect(posts(),1);expect(tester.takeException(),isNull);
  });
  testWidgets('existing DRAFT template reader cannot enter version append',(tester)async{
    members=[_draft];
    await openSource(tester);
    await visible(tester,find.text('Back to report card templates'),step:-140);
    expect(find.text('Review append of a template version'),findsNothing);
    expect(posts(),0);expect(points(),0);
  });
  testWidgets('current configure loss after exact reviewed version prevents POST',(tester)async{
    await openAppend(tester);
    await tap(tester,'I confirm requesting this exact next immutable template version once.','Request reviewed template version',step:-140);
    members=[_draft];
    await tap(tester,'Request reviewed template version',
      'No template version request was sent by this confirmation. Return for a fresh review.');
    expect(posts(),0);expect(points(),0);expect(tester.takeException(),isNull);
  });
  Future<void> clearedAndReopen(WidgetTester tester,int before)async{
    await tester.pumpAndSettle();
    expect(find.text('Synthetic report'),findsNothing);
    expect(find.text('Teacher notes'),findsNothing);
    expect(find.text('Principal notes'),findsNothing);
    expect(find.text('Revised outcomes'),findsNothing);
    expect(find.text('Request reviewed template version'),findsNothing);
    expect(find.text('Load exact selected template version'),findsNothing);
    expect(find.text('Load fresh report card templates'),findsOneWidget);
    expect(api.requests.length,before);expect(posts(),0);expect(points(),0);
    await tap(tester,'Load fresh report card templates','Synthetic report');
    await tap(tester,'Synthetic report','Refresh template sections');
    await visible(tester,find.text('Teacher notes'));
    final reads=sourceReads();
    await tap(tester,'Review append of a template version','Load exact selected template version',step:-140);
    expect(sourceReads(),reads);
    expect(find.text('Revised outcomes'),findsNothing);expect(posts(),0);expect(tester.takeException(),isNull);
  }
  testWidgets('raw suspend/resume before pump clears parent selected template and editors, fresh explicit reopen',(tester)async{
    await openAppend(tester);
    await tap(tester,'I confirm requesting this exact next immutable template version once.','Request reviewed template version',step:-140);
    final before=api.requests.length,epoch=session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch,revalidate:false);
    await clearedAndReopen(tester,before);
  });
  testWidgets('real same-generation bearer rotation clears selected template and editors; fresh new bearer reads only',(tester)async{
    await openAppend(tester);
    await tap(tester,'I confirm requesting this exact next immutable template version once.','Request reviewed template version',step:-140);
    final before=api.requests.length,lease=await session.access(),generation=session.generation;
    final rotated=await session.access(rejected:lease);
    expect(rotated.token,'access-rotated');expect(session.generation,generation);
    await clearedAndReopen(tester,before);
    expect(api.requests.skip(before).where((r)=>r.path==_base&&r.method=='GET'),hasLength(1));
    expect(api.requests.skip(before).every((r)=>r.method=='GET'&&r.headers['Authorization']=='Bearer access-rotated'),isTrue);
    expect(posts(),0);expect(points(),0);expect(tester.takeException(),isNull);
  });

}
