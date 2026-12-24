import 'dart:async';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,FilledButton;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'academic_browse_test.dart' show firstId;
import 'assigned_classes_test.dart' show firstAssignment,membershipPath,myClassesPath;
import 'class_roster_test.dart' show firstClassId;
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,failure,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

final _manager={...allowedSchool,'permissions':['academics.assignments.manage']};
const _class='/api/v1/schools/$schoolId/academic-years/$firstId/classes/$firstClassId';
const _list='$_class/homework',_options='$_class/homework-options';
String _id(int n)=>'ac7b0000-0000-4000-8000-${n.toString().padLeft(12,'0')}';
final _point='$_list/${_id(1)}',_publication='$_point/publication';
Map<String,Object?> _row({int id=1,bool published=true,int revision=4})=>{'id':_id(id),
  'termId':_id(100),'subjectId':_id(101),'subjectLabel':'Mathematics',
  'title':'Synthetic homework $id','instructions':'Fictional written task $id.',
  'dueOn':'2028-02-29','published':published,'revision':revision};
Map<String,Object?> _choices({bool manage=true})=>{'canManage':manage,
  'terms':[{'id':_id(100),'label':'Term one','startsOn':'2028-02-28','endsOn':'2028-02-29'}],
  'subjects':[{'id':_id(101),'code':'MATH','label':'Mathematics'}]};

void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter api;
  late SchoolMembership school;
  late AssignedClass assigned;
  late bool published,granted,assignedNow,manage,drop,commit,lateLoss;
  late int revision;
  late String bearer;
  Map<String,Object?>? receiptOverride,pointOverride;
  List<Map<String,Object?>>? listOverride;
  String? fault;
  Future<void> Function()? afterPut;
  setUp(()async{
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));directory=SchoolDirectory(dio,session);
    school=SchoolMembership.fromJson(_manager);
    published=true;granted=true;assignedNow=true;manage=true;drop=false;commit=true;lateLoss=false;
    revision=4;bearer='Bearer access-initial';receiptOverride=null;pointOverride=null;listOverride=null;fault=null;afterPut=null;
    api=DirectoryAdapter((r)async{
      expect(r.headers['Authorization'],bearer);expect(r.followRedirects,isFalse);
      if(r.method=='PUT'){
        expect(r.path,_publication);expect(r.queryParameters,isEmpty);
        expect(r.data,{'published':!published,'expectedRevision':revision});
        if(commit){published=!published;revision++;}
        if(lateLoss){assignedNow=false;}
        await afterPut?.call();
        return drop?(503,null):(200,receiptOverride??_row(published:published,revision:revision));
      }
      expect(r.method,'GET');expect(r.data,isNull);
      if(r.path==membershipPath){return (200,[granted?_manager:{..._manager,'permissions':['academics.assignments.read','academics.manage']}]);}
      if(r.path==myClassesPath){return (200,[if(assignedNow)firstAssignment]);}
      if(r.path==_options){return (200,_choices(manage:manage));}
      if(r.path==_list){
        expect(r.queryParameters['limit'],13);
        return (200,listOverride??[_row(published:published,revision:revision),_row(id:2,published:false,revision:0)]);
      }
      if(r.path==_point){expect(r.queryParameters,isEmpty);return (200,pointOverride??_row(published:published,revision:revision));}
      throw StateError('Unexpected request, no roster or submission access');
    });
    dio.httpClientAdapter=api;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control','no-store');
      if(response.requestOptions.path==_publication){
        if(fault=='age'){response.headers.set('Age','2');}
        if(fault=='length'){response.headers.set('Content-Length','1');}
        if(fault=='unprivate'){response.headers.set('Cache-Control','public');}
      }
      handler.next(response);
    }));
    await session.restore();await session.signIn();
    assigned=(await directory.myClasses(school)).single;
    api.requests.clear();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<PublishedHomeworkPage> page({PublishedHomeworkCursor? after})=>
    directory.publishedHomeworkTasks(school,assigned,after:after,cancel:CancelToken());
  Future<ReviewedHomeworkUnpublish> review(PublishedHomeworkChoice selected)=>
    directory.reviewHomeworkUnpublish(school,assigned,selected,cancel:CancelToken());
  Future<HomeworkUnpublishOutcome> confirm(ReviewedHomeworkUnpublish r,{bool checked=true})=>
    directory.confirmHomeworkUnpublish(school,assigned,r,confirmed:checked,cancel:CancelToken());
  Future<HomeworkUnpublishOutcome> check(ReviewedHomeworkUnpublish r)=>
    directory.checkHomeworkUnpublish(school,assigned,r,cancel:CancelToken());
  int puts()=>api.requests.where((r)=>r.method=='PUT').length;
  int points()=>api.requests.where((r)=>r.path==_point).length;

  test('explicit current published page and exact known point, checkbox one existing false CAS and exact readback',()async{
    final p=await page();
    expect(p.tasks.map((v)=>v.title),['Synthetic homework 1']);
    expect(points(),0);expect(puts(),0);
    final r=await review(p.tasks.single),competing=await review(p.tasks.single);
    expect(r.title,'Synthetic homework 1');expect(r.instructions,'Fictional written task 1.');
    expect(r.termLabel,'Term one');expect(r.revision,4);expect(points(),2);expect(puts(),0);
    final before=api.requests.length;
    expect(await confirm(r,checked:false),HomeworkUnpublishOutcome.notSent);expect(api.requests.length,before);
    expect(await confirm(r),HomeworkUnpublishOutcome.recorded);expect(points(),4);
    expect(published,isFalse);expect(revision,5);expect(puts(),1);
    expect(await confirm(r),HomeworkUnpublishOutcome.notSent);
    expect(await confirm(competing),HomeworkUnpublishOutcome.notSent);
    expect(puts(),1);expect(r.mayCheck,isFalse);
    expect(api.requests.where((v)=>v.method!='GET').map((v)=>v.path),[_publication]);
    expect(api.requests.where((v)=>v.path.contains('/students')||v.path.contains('/submissions')),isEmpty);
  });
  test('explicit bounded continuation never selects drafts or automatically scans',()async{
    listOverride=[for(var i=1;i<=13;i++) _row(id:i,published:i==12)];
    final first=await page();expect(first.tasks.single.title,'Synthetic homework 12');expect(first.next,isNotNull);
    expect(api.requests.where((r)=>r.path==_list),hasLength(1));
    listOverride=[_row(id:13)];
    final second=await page(after:first.next);
    expect(second.tasks.single.title,'Synthetic homework 13');
    final calls=api.requests.where((r)=>r.path==_list).toList();
    expect(calls,hasLength(2));expect(calls.last.queryParameters['after'],_id(12));
    expect(points(),0);expect(puts(),0);
  });
  test('current exact assigned manager, selected point drift and local role refusal no writes',()async{
    final p=await page(),r=await review(p.tasks.single);
    pointOverride={..._row(),'instructions':'Different content'};
    expect(await confirm(r),HomeworkUnpublishOutcome.notSent);pointOverride=null;
    manage=false;expect(await confirm(r),HomeworkUnpublishOutcome.notSent);
    manage=true;granted=false;expect(await confirm(r),HomeworkUnpublishOutcome.notSent);
    granted=true;assignedNow=false;expect(await confirm(r),HomeworkUnpublishOutcome.notSent);
    assignedNow=true;published=false;revision=5;expect(await confirm(r),HomeworkUnpublishOutcome.notSent);
    expect(puts(),0);
    final localReader=SchoolMembership.fromJson({..._manager,'permissions':['academics.assignments.read','academics.manage']});
    final before=api.requests.length;
    await expectLater(directory.publishedHomeworkTasks(localReader,assigned,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.length,before);
  });
  test('lost response only exact known GET observation, shared task fence prevents later opposite publication',()async{
    final p=await page(),r=await review(p.tasks.single);drop=true;
    expect(await confirm(r),HomeworkUnpublishOutcome.uncertain);expect(r.mayCheck,isTrue);expect(puts(),1);
    final before=api.requests.length;
    expect(await check(r),HomeworkUnpublishOutcome.observed);
    expect(api.requests.skip(before).every((v)=>v.method=='GET'),isTrue);
    final drafts=await directory.assignedPrivateHomeworkDrafts(school,assigned,cancel:CancelToken());
    final basis=await directory.readAssignedPrivateHomeworkDraft(school,assigned,drafts.drafts.first,cancel:CancelToken());
    expect(basis.choice.title,'Synthetic homework 1');
    await expectLater(directory.preparePrivateHomeworkPublication(school,assigned,basis,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(await confirm(r),HomeworkUnpublishOutcome.notSent);expect(puts(),1);
  });
  test('prior ordinary publication fences opposite action even after reopening published page',()async{
    published=false;revision=3;
    final drafts=await directory.assignedPrivateHomeworkDrafts(school,assigned,cancel:CancelToken());
    final basis=await directory.readAssignedPrivateHomeworkDraft(school,assigned,drafts.drafts.first,cancel:CancelToken());
    final publish=await directory.preparePrivateHomeworkPublication(school,assigned,basis,cancel:CancelToken());
    expect(await directory.confirmPrivateHomeworkPublication(school,assigned,publish,cancel:CancelToken()),
      PrivateHomeworkPublishOutcome.recorded);
    expect(published,isTrue);expect(revision,4);expect(puts(),1);
    final p=await page();expect(p.tasks.single.title,'Synthetic homework 1');
    await expectLater(review(p.tasks.single),failure(DirectoryFailureKind.forbidden));expect(puts(),1);
  });
  test('unknown no commit fences repeated unpublication across reopen',()async{
    final p=await page(),r=await review(p.tasks.single);drop=true;commit=false;
    expect(await confirm(r),HomeworkUnpublishOutcome.uncertain);
    expect(await check(r),HomeworkUnpublishOutcome.uncertain);
    expect(await confirm(r),HomeworkUnpublishOutcome.notSent);
    final renewed=await page();await expectLater(review(renewed.tasks.single),failure(DirectoryFailureKind.forbidden));
    expect(published,isTrue);expect(revision,4);expect(puts(),1);
  });
  for(final kind in ['age','length','unprivate']){
    test('malformed $kind response is not acknowledgement; exact known GET-only observation',()async{
      final p=await page(),r=await review(p.tasks.single);fault=kind;
      expect(await confirm(r),HomeworkUnpublishOutcome.uncertain);
      expect(await check(r),HomeworkUnpublishOutcome.observed);expect(puts(),1);
    });
  }
  test('valid contradictory receipt or later observed revision cannot regress into success',()async{
    final p=await page(),r=await review(p.tasks.single);
    receiptOverride={..._row(published:false,revision:5),'title':'Different title'};
    expect(await confirm(r),HomeworkUnpublishOutcome.uncertain);expect(r.mayCheck,isFalse);
    final before=api.requests.length;
    expect(await check(r),HomeworkUnpublishOutcome.uncertain);
    expect(await confirm(r),HomeworkUnpublishOutcome.notSent);expect(api.requests.length,before);expect(puts(),1);
  });
  test('valid unpublish receipt then original published point permanently contradicts acknowledgement',()async{
    final p=await page(),r=await review(p.tasks.single);
    afterPut=()async{pointOverride=_row();};
    expect(await confirm(r),HomeworkUnpublishOutcome.uncertain);expect(r.mayCheck,isFalse);
    expect(published,isFalse);expect(revision,5);expect(points(),3);expect(puts(),1);
    pointOverride=null;
    final before=api.requests.length;
    expect(await check(r),HomeworkUnpublishOutcome.uncertain);
    expect(await confirm(r),HomeworkUnpublishOutcome.notSent);
    expect(api.requests.length,before);expect(puts(),1);
  });
  test('later valid point revision then regression remains uncertain',()async{
    final p=await page(),r=await review(p.tasks.single);drop=true;
    expect(await confirm(r),HomeworkUnpublishOutcome.uncertain);
    pointOverride=_row(published:false,revision:6);
    expect(await check(r),HomeworkUnpublishOutcome.uncertain);expect(r.mayCheck,isFalse);
    pointOverride=_row(published:false,revision:5);final before=api.requests.length;
    expect(await check(r),HomeworkUnpublishOutcome.uncertain);expect(api.requests.length,before);expect(puts(),1);
  });
  test('late assigned loss suppresses successful receipt, no repeat',()async{
    final p=await page(),r=await review(p.tasks.single);lateLoss=true;
    expect(await confirm(r),HomeworkUnpublishOutcome.uncertain);expect(await check(r),HomeworkUnpublishOutcome.uncertain);
    expect(await confirm(r),HomeworkUnpublishOutcome.notSent);expect(puts(),1);
  });
  test('raw suspend clears options and selected text, no sent request',()async{
    final p=await page(),choice=p.tasks.single,r=await review(choice);
    final epoch=session.suspendProtectedReads();
    expect(p.tasks,isEmpty);expect(choice.title,isNull);expect(r.instructions,isNull);
    await session.resumeProtectedReads(epoch,revalidate:false);
    final before=api.requests.length;
    expect(await confirm(r),HomeworkUnpublishOutcome.notSent);expect(api.requests.length,before);expect(puts(),0);
  });
  test('pending confirm no competing send/check; same-generation bearer change clears old private data',()async{
    final p=await page(),choice=p.tasks.single,r=await review(choice),lease=await session.access();
    final started=Completer<void>(),release=Completer<void>();
    afterPut=()async{started.complete();await release.future;};
    final pending=confirm(r);await started.future;
    try{
      final before=api.requests.length;
      expect(await confirm(r),HomeworkUnpublishOutcome.notSent);expect(await check(r),HomeworkUnpublishOutcome.uncertain);
      expect(api.requests.length,before);expect(puts(),1);
      final generation=session.generation;
      await session.access(rejected:lease);expect(session.generation,generation);
      bearer='Bearer access-rotated';
      expect(p.tasks,isEmpty);expect(choice.title,isNull);expect(r.instructions,isNull);
    }finally{release.complete();}
    expect(await pending,HomeworkUnpublishOutcome.uncertain);
    expect(await check(r),HomeworkUnpublishOutcome.uncertain);expect(puts(),1);
  });

  Future<Finder> visible(WidgetTester tester,Finder target,{double step=140})async{
    if(target.hitTestable().evaluate().isEmpty){
      if(target.evaluate().length==1){await tester.ensureVisible(target);await tester.pump();}
      else{await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first);await tester.pump();}
    }
    expect(target.hitTestable(),findsOneWidget);return target.hitTestable();
  }
  Future<void> tap(WidgetTester tester,String label,String shown,{double step=140})async{
    final target=await visible(tester,find.text(label),step:step);
    await tester.runAsync(()async{await tester.tap(target);});
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(find.text(shown).evaluate().isNotEmpty){break;}
    }
    expect(find.text(shown),findsOneWidget);
  }
  Future<void> openAssigned(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tap(tester,'Oak Grove','My classes');
    await tap(tester,'My classes','My assigned Grade One');
  }
  Future<void> openUnpublish(WidgetTester tester)async{
    await tap(tester,'My assigned Grade One','Review private homework drafts');
    await tap(tester,'Review private homework drafts','Load first homework page');
    final before=api.requests.length;
    await tap(tester,'Review unpublication of currently published homework','Load first published homework page');
    expect(api.requests.length,before);expect(puts(),0);
    expect(find.text('Synthetic homework 1'),findsNothing);
    expect(find.text('Fictional written task 1.'),findsNothing);
    await tap(tester,'Load first published homework page','Synthetic homework 1');
    expect(find.text('Synthetic homework 2'),findsNothing);
    expect(find.text('Fictional written task 1.'),findsNothing);
    expect(points(),0);expect(puts(),0);
    final traceStart=api.requests.length;
    final selected=await visible(tester,find.text('Synthetic homework 1'));
    await tester.runAsync(()async{await tester.tap(selected);});
    final heading=find.text('Exact currently published homework');
    final send=find.widgetWithText(FilledButton,'Unpublish exact reviewed homework');
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty){break;}
    }
    expect(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty,isTrue);
    final trace=api.requests.skip(traceStart).toList();
    expect(trace.map((r)=>r.path),[
      membershipPath,myClassesPath,_options,membershipPath,myClassesPath,_point,
      membershipPath,myClassesPath,_options,membershipPath,myClassesPath,
    ]);
    for(final r in trace){
      expect(r.method,'GET');expect(r.data,isNull);expect(r.queryParameters,isEmpty);
      expect(r.headers['Authorization'],bearer);
      expect(r.headers['Cache-Control'],'no-store');expect(r.followRedirects,isFalse);
    }
    await visible(tester,heading,step:-140);
    await visible(tester,find.text('Fictional written task 1.'));
    await visible(tester,find.text('I confirm unpublishing only this exact reviewed assignment.'));
    await visible(tester,send);
    expect(tester.widget<FilledButton>(send).onPressed,isNull);expect(puts(),0);
  }
  testWidgets('real assigned published homework review checkbox, one exact PUT and fresh point; back clears private detail',(tester)async{
    await openAssigned(tester);await openUnpublish(tester);
    final send=find.widgetWithText(FilledButton,'Unpublish exact reviewed homework');
    await tap(tester,'I confirm unpublishing only this exact reviewed assignment.','Unpublish exact reviewed homework',step:-140);
    expect(tester.widget<FilledButton>(send).onPressed,isNotNull);expect(puts(),0);
    await tap(tester,'Unpublish exact reviewed homework','Exact unpublication and unchanged homework confirmed by fresh read-back.');
    expect(points(),3);expect(puts(),1);expect(published,isFalse);expect(revision,5);
    await tap(tester,'Return to private homework drafts','Load first homework page',step:-140);
    expect(find.text('Fictional written task 1.'),findsNothing);expect(find.text('Synthetic homework 1'),findsNothing);
    expect(puts(),1);expect(tester.takeException(),isNull);
  });
  testWidgets('late exact assignment revoke before confirmation prevents native PUT',(tester)async{
    await openAssigned(tester);await openUnpublish(tester);
    await tap(tester,'I confirm unpublishing only this exact reviewed assignment.','Unpublish exact reviewed homework',step:-140);
    assignedNow=false;
    await tap(tester,'Unpublish exact reviewed homework','No unpublication request was sent by this confirmation. Return for a fresh review.');
    expect(puts(),0);expect(published,isTrue);expect(tester.takeException(),isNull);
  });
  for(final rotate in [false,true]){
    testWidgets('raw scope invalidation (rotate=$rotate) clears private published selection immediately and requires explicit fresh selection',(tester)async{
      await openAssigned(tester);await openUnpublish(tester);
      await tap(tester,'I confirm unpublishing only this exact reviewed assignment.','Unpublish exact reviewed homework',step:-140);
      final before=api.requests.length;
      if(rotate){
        final lease=await session.access(),generation=session.generation;
        final rotated=await session.access(rejected:lease);
        expect(rotated.token,'access-rotated');expect(session.generation,generation);
        bearer='Bearer access-rotated';
      }else{
        final epoch=session.suspendProtectedReads();
        await session.resumeProtectedReads(epoch,revalidate:false);
      }
      await tester.pumpAndSettle();
      expect(find.text('Fresh school and class selection required'),findsOneWidget);
      expect(find.text('Fictional written task 1.'),findsNothing);
      expect(find.text('Synthetic homework 1'),findsNothing);
      expect(find.text('Unpublish exact reviewed homework'),findsNothing);
      expect(find.text('My assigned Grade One'),findsNothing);
      expect(api.requests.length,before);expect(puts(),0);
      await tap(tester,'Load fresh schools and classes','Oak Grove');
      await tap(tester,'Oak Grove','My classes');
      await tap(tester,'My classes','My assigned Grade One');
      expect(api.requests.skip(before).map((r)=>r.path),[membershipPath,myClassesPath]);
      for(final r in api.requests.skip(before)){
        expect(r.method,'GET');expect(r.data,isNull);expect(r.headers['Authorization'],bearer);
      }
      await tap(tester,'My assigned Grade One','Review private homework drafts');
      await tap(tester,'Review private homework drafts','Load first homework page');
      await tap(tester,'Review unpublication of currently published homework','Load first published homework page');
      expect(api.requests.length,before+2);expect(puts(),0);
      expect(find.text('Fictional written task 1.'),findsNothing);
      expect(find.text('Unpublish exact reviewed homework'),findsNothing);
      expect(tester.takeException(),isNull);
    });
  }
}
