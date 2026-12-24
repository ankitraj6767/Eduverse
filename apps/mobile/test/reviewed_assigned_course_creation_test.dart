import 'dart:async';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,FilledButton,TextField;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstId;
import 'assigned_classes_test.dart' show firstAssignment,membershipPath,myClassesPath;
import 'class_roster_test.dart' show firstClassId;
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,failure,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _base='/api/v1/schools/$schoolId/academic-years/$firstId/classes/$firstClassId';
const _options='$_base/learning-options',_create='$_base/learning-courses';
const _subject='be670000-0000-4000-8000-000000000001',_other='be670000-0000-4000-8000-000000000002';
const _course='be670000-0000-4000-8000-000000000003',_newCourse='be670000-0000-4000-8000-000000000004';
const _title='Fictional new course',_summary='Synthetic\ncourse outline.';
final _manager={...allowedSchool,'permissions':['learning.courses.manage']};
Map<String,Object?> _subjectRow(String id,String code,String label)=>{'id':id,'code':code,'label':label};

void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter api;
  late SchoolMembership school;
  late AssignedClass assigned;
  late bool manage,assignedNow,module,drop,pointUnavailable,lateLoss,commit,allowList;
  late String bearer;
  String? badWire;
  Map<String,Object?>? receiptOverride,pointOverride,stored;
  Future<void> Function()? afterPost;
  List<Map<String,Object?>>? subjects;
  late int serial;
  setUp(()async{
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));directory=SchoolDirectory(dio,session);
    manage=true;assignedNow=true;module=true;drop=false;pointUnavailable=false;lateLoss=false;commit=true;allowList=false;
    bearer='Bearer access-initial';badWire=null;receiptOverride=null;pointOverride=null;stored=null;
    afterPost=null;subjects=null;serial=0;
    api=DirectoryAdapter((r)async{
      expect(r.headers['Authorization'],bearer);expect(r.headers['Cache-Control'],'no-store');
      expect(r.followRedirects,isFalse);
      if(r.path==_create&&r.method=='GET'){
        expect(allowList,isTrue);expect(r.queryParameters,{'limit':25});expect(r.data,isNull);
        return (200,[?stored]);
      }
      expect(r.queryParameters,isEmpty);
      if(r.method=='POST'){
        expect(r.path,_create);
        expect(r.data,{'subjectId':_subject,'title':_title,'summary':_summary});
        serial++;
        final row={'id':serial==1?_course:_newCourse,'subjectId':_subject,'subjectLabel':'Science',
          'title':_title,'summary':_summary,'state':'DRAFT','revision':0};
        if(commit){stored=row;}
        if(lateLoss){manage=false;}
        await afterPost?.call();
        return drop?(503,null):(201,receiptOverride??row);
      }
      expect(r.method,'GET');expect(r.data,isNull);
      if(r.path==membershipPath){return (200,[manage?_manager:{..._manager,'permissions':['learning.courses.read','academics.manage']}]);}
      if(r.path==myClassesPath){return (200,[if(assignedNow)firstAssignment]);}
      if(r.path=='/api/v1/schools/$schoolId/learning-capabilities'){
        expect(allowList,isTrue);return (200,{'canRead':true,'canManage':manage});
      }
      if(r.path==_options){
        if(!module){return (403,null);}
        return (200,{'canManage':manage,'classLabel':firstAssignment['label'],'yearLabel':firstAssignment['yearLabel'],
          'section':firstAssignment['section'],'subjects':subjects??[
            _subjectRow(_subject,'SCI','Science'),_subjectRow(_other,'MATH','Mathematics'),
          ]});
      }
      if(r.path=='$_create/$_course'||r.path=='$_create/$_newCourse'){
        if(pointUnavailable||stored==null){return (503,null);}
        expect(r.path,'$_create/${stored!['id']}');
        return (200,pointOverride??{'course':stored,'lessons':[]});
      }
      throw StateError('Unexpected catalogue scan or other private workflow');
    });
    dio.httpClientAdapter=api;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control','no-store');
      if(r.requestOptions.method=='POST'){
        if(badWire=='age'){r.headers.set('Age','2');}
        if(badWire=='length'){r.headers.set('Content-Length','1');}
        if(badWire=='encoding'){r.headers.set('Content-Encoding','br');}
        if(badWire=='public'){r.headers.set('Cache-Control','public');}
      }
      if(badWire=='options'&&r.requestOptions.path==_options){r.headers.set('Cache-Control','public');}
      h.next(r);
    }));
    await session.restore();await session.signIn();
    school=(await directory.memberships()).single;assigned=(await directory.myClasses(school)).single;
    api.requests.clear();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<AssignedCourseCreationOptions> options()=>directory.assignedCourseCreationOptions(school,assigned,cancel:CancelToken());
  Future<ReviewedAssignedCourseCreation> review(AssignedCourseCreationOptions o,{int subjectIndex=0})=>
    directory.reviewAssignedCourseCreation(school,assigned,o,o.subjects[subjectIndex],
      ' $_title ', ' $_summary ',cancel:CancelToken());
  Future<AssignedCourseCreationOutcome> confirm(ReviewedAssignedCourseCreation r,{bool checked=true})=>
    directory.confirmAssignedCourseCreation(school,assigned,r,confirmed:checked,cancel:CancelToken());
  Future<AssignedCourseCreationOutcome> check(ReviewedAssignedCourseCreation r)=>
    directory.checkAssignedCourseCreation(school,assigned,r,cancel:CancelToken());
  int posts()=>api.requests.where((r)=>r.method=='POST').length;
  int points()=>api.requests.where((r)=>r.path=='$_create/$_course'||r.path=='$_create/$_newCourse').length;

  test('Java canonical title/summary raw UTF-16 and whole-course parser parity, no invented normalization',(){
    expect(reviewAssignedCourseCreationText(' \u3000$_title\t',' $_summary '),(title:_title,summary:_summary));
    expect(reviewAssignedCourseCreationText('\u00a0Title\u00a0','\u00a0Body\u00a0'),
      (title:'\u00a0Title\u00a0',summary:'\u00a0Body\u00a0'));
    expect(reviewAssignedCourseCreationText('\u00a0','Body'),isNull);
    expect(reviewAssignedCourseCreationText('Title','\ufeff'),isNull);
    expect(reviewAssignedCourseCreationText('Title\u0000','Body'),isNull);
    expect(reviewAssignedCourseCreationText('Title','Body\u0085'),isNull);
    expect(reviewAssignedCourseCreationText('Title',String.fromCharCode(0xd800)),isNull);
    expect(reviewAssignedCourseCreationText(' ${List.filled(140,'x').join()}','Body'),isNull);
    expect(reviewAssignedCourseCreationText(List.filled(140,'x').join(),List.filled(1200,'y').join()),isNotNull);
  });

  test('explicit assigned options, exact subject proposal, one checked private create and fresh empty DRAFT0 point',()async{
    final o=await options();
    expect(o.subjects.map((s)=>s.label),['Science','Mathematics']);expect(posts(),0);expect(points(),0);
    final r=await review(o),competing=await review(o);
    expect(r.text,(title:_title,summary:_summary));expect(r.subjectLabel,'Science');expect(posts(),0);
    final before=api.requests.length;
    expect(await confirm(r,checked:false),AssignedCourseCreationOutcome.notSent);expect(api.requests.length,before);
    expect(await confirm(r),AssignedCourseCreationOutcome.recorded);expect(posts(),1);expect(points(),1);
    expect(stored?['state'],'DRAFT');expect(stored?['revision'],0);
    final after=api.requests.length;
    expect(await confirm(r),AssignedCourseCreationOutcome.notSent);
    expect(await confirm(competing),AssignedCourseCreationOutcome.notSent);
    expect(await check(r),AssignedCourseCreationOutcome.uncertain);expect(api.requests.length,after);
    // Existing native permits multiple explicit courses, not title uniqueness.
    final fresh=await review(await options());
    expect(await confirm(fresh),AssignedCourseCreationOutcome.recorded);expect(posts(),2);expect(points(),2);
    expect(stored?['id'],_newCourse);
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),[_create,_create]);
  });

  test('local read/broad manager, current assignment/module/options drift and malformed choices fail closed',()async{
    final reader=SchoolMembership.fromJson({..._manager,'permissions':['learning.courses.read','academics.manage']});
    final before=api.requests.length;
    await expectLater(directory.assignedCourseCreationOptions(reader,assigned,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.length,before);
    final o=await options(),r=await review(o);
    subjects=[_subjectRow(_subject,'SCI','Changed')];
    expect(await confirm(r),AssignedCourseCreationOutcome.notSent);
    subjects=null;assignedNow=false;expect(await confirm(r),AssignedCourseCreationOutcome.notSent);
    assignedNow=true;module=false;expect(await confirm(r),AssignedCourseCreationOutcome.notSent);
    module=true;manage=false;expect(await confirm(r),AssignedCourseCreationOutcome.notSent);
    manage=true;subjects=[_subjectRow(_subject,'SCI','Science'),_subjectRow(_subject,'MATH','Mathematics')];
    await expectLater(options(),failure(DirectoryFailureKind.invalidResponse));
    subjects=null;badWire='options';await expectLater(options(),failure(DirectoryFailureKind.invalidResponse));
    expect(posts(),0);expect(points(),0);
  });

  test('unknown random ID forbids lookup, resend and another changed-subject intent across reopen',()async{
    final o=await options(),r=await review(o),competing=await review(o,subjectIndex:1);
    drop=true;
    expect(await confirm(r),AssignedCourseCreationOutcome.uncertain);expect(posts(),1);
    expect(stored?['id'],_course);expect(r.mayCheck,isFalse);expect(points(),0);
    final before=api.requests.length;
    expect(await check(r),AssignedCourseCreationOutcome.uncertain);
    expect(await confirm(r),AssignedCourseCreationOutcome.notSent);
    expect(await confirm(competing),AssignedCourseCreationOutcome.notSent);
    await expectLater(options(),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.length,before);expect(posts(),1);expect(points(),0);
  });
  for(final kind in ['age','encoding','length','public']){
    test('untrusted $kind 201 response never authorizes any point or resend',()async{
      final r=await review(await options());badWire=kind;
      expect(await confirm(r),AssignedCourseCreationOutcome.uncertain);expect(r.mayCheck,isFalse);
      final before=api.requests.length;
      expect(await check(r),AssignedCourseCreationOutcome.uncertain);
      expect(await confirm(r),AssignedCourseCreationOutcome.notSent);
      expect(api.requests.length,before);expect(posts(),1);expect(points(),0);
    });
  }
  test('wrong summary or non-v4 response ID is not a trusted locator',()async{
    final r=await review(await options());
    receiptOverride={'id':'be670000-0000-1000-8000-000000000003','subjectId':_subject,'subjectLabel':'Science',
      'title':_title,'summary':_summary,'state':'DRAFT','revision':0};
    expect(await confirm(r),AssignedCourseCreationOutcome.uncertain);expect(r.mayCheck,isFalse);
    final before=api.requests.length;
    expect(await check(r),AssignedCourseCreationOutcome.uncertain);expect(api.requests.length,before);
    expect(posts(),1);expect(points(),0);
  });
  test('valid trusted random ID permits only explicit point check if immediate point unavailable',()async{
    final r=await review(await options());pointUnavailable=true;
    expect(await confirm(r),AssignedCourseCreationOutcome.uncertain);expect(r.mayCheck,isTrue);
    expect(posts(),1);expect(points(),1);
    pointUnavailable=false;final before=api.requests.length;
    expect(await check(r),AssignedCourseCreationOutcome.observed);
    expect(api.requests.skip(before).every((r)=>r.method=='GET'),isTrue);
    expect(points(),2);expect(posts(),1);
    expect(await confirm(r),AssignedCourseCreationOutcome.notSent);
    await expectLater(options(),failure(DirectoryFailureKind.forbidden));
  });
  for(final kind in ['state','summary','lesson','identity']){
    test('valid contradictory exact-point $kind after receipt permanently prevents success',()async{
      final r=await review(await options());
      afterPost=()async{
        pointOverride={'course':{...stored!,
          if(kind=='state') 'state':'PUBLISHED',
          if(kind=='summary') 'summary':'Different body',
          if(kind=='identity') 'id':_newCourse,
        },'lessons':[if(kind=='lesson') {'id':_other,'position':1,'title':'New lesson','body':'Body'}]};
      };
      expect(await confirm(r),AssignedCourseCreationOutcome.uncertain);expect(r.mayCheck,isFalse);
      expect(points(),1);expect(posts(),1);pointOverride=null;
      final before=api.requests.length;
      expect(await check(r),AssignedCourseCreationOutcome.uncertain);
      expect(await confirm(r),AssignedCourseCreationOutcome.notSent);
      expect(api.requests.length,before);
    });
  }
  test('late manage revocation before receipt readback suppresses outcome and no point',()async{
    final r=await review(await options());lateLoss=true;
    expect(await confirm(r),AssignedCourseCreationOutcome.uncertain);
    expect(posts(),1);expect(points(),0);
    expect(await check(r),AssignedCourseCreationOutcome.uncertain);expect(posts(),1);
  });
  test('held POST rejects competing send and observation; real bearer rotation clears opaque subject and intent',()async{
    final o=await options(),selected=o.subjects.first,r=await review(o),lease=await session.access();
    final started=Completer<void>(),release=Completer<void>();
    afterPost=()async{started.complete();await release.future;};
    final pending=confirm(r);await started.future;
    try{
      final before=api.requests.length;
      expect(await confirm(r),AssignedCourseCreationOutcome.notSent);
      expect(await check(r),AssignedCourseCreationOutcome.uncertain);expect(api.requests.length,before);
      final generation=session.generation;await session.access(rejected:lease);
      expect(session.generation,generation);bearer='Bearer access-rotated';
      expect(o.subjects,isEmpty);expect(selected.label,isNull);expect(r.text,isNull);
    }finally{release.complete();}
    expect(await pending,AssignedCourseCreationOutcome.uncertain);
    expect(await check(r),AssignedCourseCreationOutcome.uncertain);expect(posts(),1);expect(points(),0);
  });
  test('raw suspend and immediate resume clears all private choices and proposal without traffic',()async{
    final o=await options(),selected=o.subjects.first,r=await review(o);
    final before=api.requests.length,epoch=session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch,revalidate:false);
    expect(selected.label,isNull);expect(o.subjects,isEmpty);expect(r.text,isNull);
    expect(await confirm(r),AssignedCourseCreationOutcome.notSent);
    expect(api.requests.length,before);expect(posts(),0);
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
  Future<void> openList(WidgetTester tester)async{
    allowList=true;
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tap(tester,'Oak Grove','My classes');
    await tap(tester,'My classes','My assigned Grade One');
    await tap(tester,'My assigned Grade One','Review class courses');
    await tap(tester,'Review class courses','No courses are available on this page.');
    expect(posts(),0);expect(points(),0);
  }
  Future<void> openCreation(WidgetTester tester)async{
    await openList(tester);
    final before=api.requests.length;
    await tap(tester,'Review creation of a private course','Load current course subject choices');
    expect(api.requests.length,before);expect(posts(),0);
    await tap(tester,'Load current course subject choices','SCI · Science');
    expect(find.text('Selected subject: SCI · Science'),findsNothing);
    expect(find.text('Create reviewed private course draft'),findsNothing);
    await tap(tester,'SCI · Science','Selected subject: SCI · Science');
    final title=find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText=='Private course title');
    final summary=find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText=='Private course summary');
    await visible(tester,title);await tester.enterText(title,' $_title ');
    await visible(tester,summary);await tester.enterText(summary,' $_summary ');
    await tester.pump();
    final prep=await visible(tester,find.text('Review exact private course draft'));
    final start=api.requests.length;
    await tester.runAsync(()async{await tester.tap(prep);});
    final heading=find.text('Exact reviewed private course draft');
    final send=find.widgetWithText(FilledButton,'Create reviewed private course draft');
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty){break;}
    }
    expect(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty,isTrue);
    final trace=api.requests.skip(start).toList();
    expect(trace.map((r)=>r.path),[membershipPath,myClassesPath,_options,membershipPath,myClassesPath]);
    for(final r in trace){
      expect(r.method,'GET');expect(r.queryParameters,isEmpty);expect(r.data,isNull);
      expect(r.headers['Authorization'],bearer);expect(r.headers['Cache-Control'],'no-store');expect(r.followRedirects,isFalse);
    }
    await visible(tester,heading,step:-140);
    await visible(tester,find.text(_title));
    await visible(tester,find.text(_summary));
    await visible(tester,find.text('I confirm creating this exact private course draft once.'));
    await visible(tester,send);
    expect(tester.widget<FilledButton>(send).onPressed,isNull);
    expect(posts(),0);expect(points(),0);
  }
  testWidgets('actual assigned course draft create is explicit, one POST, exact empty draft readback, return requires fresh page',(tester)async{
    await openCreation(tester);
    final send=find.widgetWithText(FilledButton,'Create reviewed private course draft');
    await tap(tester,'I confirm creating this exact private course draft once.','Create reviewed private course draft',step:-140);
    expect(tester.widget<FilledButton>(send).onPressed,isNotNull);expect(posts(),0);
    const saved='Exact empty private course draft confirmed by fresh read-back. No publication was requested.';
    await tap(tester,'Create reviewed private course draft',saved);
    expect(stored?['state'],'DRAFT');expect(stored?['revision'],0);expect(posts(),1);expect(points(),1);
    final before=api.requests.length;
    await tap(tester,'Return to class courses','Load fresh course page',step:-140);
    expect(api.requests.length,before);expect(find.text(_title),findsNothing);expect(find.text(saved),findsNothing);
    await tap(tester,'Load fresh course page',_title);
    expect(posts(),1);expect(points(),1);
    await tap(tester,_title,'No lessons were returned.');
    expect(points(),2);expect(posts(),1);expect(tester.takeException(),isNull);
  });
  testWidgets('read-only course list remains accessible but no private creation entry',(tester)async{
    manage=false;await openList(tester);
    expect(find.text('Review creation of a private course'),findsNothing);
    expect(posts(),0);expect(points(),0);expect(tester.takeException(),isNull);
  });
  for(final roleLoss in [false,true]){
    testWidgets('late current scope loss (role=$roleLoss) before confirm prevents course creation',(tester)async{
      await openCreation(tester);
      await tap(tester,'I confirm creating this exact private course draft once.','Create reviewed private course draft',step:-140);
      if(roleLoss){manage=false;}else{assignedNow=false;}
      await tap(tester,'Create reviewed private course draft','No course creation request was sent by this confirmation. Return for a fresh review.');
      expect(posts(),0);expect(points(),0);expect(tester.takeException(),isNull);
    });
  }
  for(final rotate in [false,true]){
    testWidgets('raw scope invalidation (rotate=$rotate) wipes parent and child, requires explicit fresh school/class selection',(tester)async{
      await openCreation(tester);
      await tap(tester,'I confirm creating this exact private course draft once.','Create reviewed private course draft',step:-140);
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
      expect(find.text(_title),findsNothing);expect(find.text(_summary),findsNothing);
      expect(find.text('Create reviewed private course draft'),findsNothing);
      expect(find.text('My assigned Grade One'),findsNothing);
      expect(api.requests.length,before);expect(posts(),0);
      await tap(tester,'Load fresh schools and classes','Oak Grove');
      await tap(tester,'Oak Grove','My classes');
      await tap(tester,'My classes','My assigned Grade One');
      expect(api.requests.skip(before).map((r)=>r.path),[membershipPath,myClassesPath]);
      for(final r in api.requests.skip(before)){expect(r.method,'GET');expect(r.headers['Authorization'],bearer);}
      await tap(tester,'My assigned Grade One','Review class courses');
      await tap(tester,'Review class courses','No courses are available on this page.');
      final exact=api.requests.length;
      await tap(tester,'Review creation of a private course','Load current course subject choices');
      expect(api.requests.length,exact);expect(posts(),0);expect(points(),0);
      expect(find.text(_title),findsNothing);expect(find.text('Create reviewed private course draft'),findsNothing);
      expect(tester.takeException(),isNull);
    });
  }
}
