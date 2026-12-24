import 'dart:async';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,FilledButton,TextField;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId,failure;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _base='/api/v1/schools/$schoolId/calendar-events';
const _membership='/api/v1/me/schools';
const _event='54caec5b-72c1-4249-b03a-890a4c9ba566',_year='54caec5b-72c1-4249-b03a-890a4c9ba567',_class='54caec5b-72c1-4249-b03a-890a4c9ba568';
const _point='$_base/$_event',_state='$_point/state';
const _replacementReview='$_point/replacement-review',_replacementConfirm='$_point/reviewed-replacement';
const _operation='aaaaaaaa-aaaa-8aaa-8aaa-aaaaaaaaaaaa';
const _row={'id':_event,'yearId':_year,'classId':_class,'title':'Synthetic class event',
  'kind':'EVENT','startsOn':'2028-02-03','endsOn':'2028-02-04','state':'DRAFT','revision':0,
  'yearLabel':'Synthetic year','classLabel':'Synthetic class','section':'A'};
final _manager={...allowedSchool,'permissions':['calendar.manage']};
final _school=SchoolMembership.fromJson(_manager);
final _month=SchoolCalendarRange.tryFromAnchor('2028-02-01',SchoolCalendarWindow.month)!;
final _proof={
  'schoolId':schoolId,'originalId':_event,'scope':{'yearId':_year,'classId':_class,'title':_row['title'],'kind':'EVENT'},
  'source':{'startsOn':'2028-02-03','endsOn':'2028-02-04'},
  'target':{'startsOn':'2028-03-10','endsOn':'2028-03-11'},
  'reviewedTimezone':'Asia/Kolkata','reviewedSchoolDay':'2028-02-01',
  'fingerprint':List.filled(64,'a').join(),'operationId':_operation,
};

void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter api;
  late bool granted,duplicate,module,drop,commit,lateLoss,permitReplacement;
  late String bearer;
  late Map<String,Object?> current;
  Map<String,Object?>? listOverride,pointOverride,receiptOverride;
  String? fault;
  Future<void> Function()? afterPut;
  setUp(()async{
    granted=true;duplicate=false;module=true;drop=false;commit=true;lateLoss=false;permitReplacement=false;
    bearer='Bearer access-initial';current={..._row};listOverride=null;pointOverride=null;receiptOverride=null;fault=null;afterPut=null;
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));directory=SchoolDirectory(dio,session);
    api=DirectoryAdapter((r)async{
      expect(r.headers['Authorization'],bearer);expect(r.headers['Cache-Control'],'no-store');expect(r.followRedirects,isFalse);
      if(r.method=='PUT'){
        expect(r.path,_state);expect(r.queryParameters,isEmpty);
        expect(r.data,{'state':'PUBLISHED','expectedRevision':0});
        expect(current['state'],'DRAFT');expect(current['revision'],0);
        if(commit){current={...current,'state':'PUBLISHED','revision':1};}
        if(lateLoss){granted=false;}
        await afterPut?.call();
        return drop?(503,null):(200,receiptOverride??current);
      }
      if(r.method=='POST'){
        expect(permitReplacement,isTrue);
        if(r.path==_replacementReview){
          expect(r.data,{'targetStartsOn':'2028-03-10','targetEndsOn':'2028-03-11'});
          return (200,_proof);
        }
        expect(r.path,_replacementConfirm);
        return (503,null); // unknown operation: do not assert any replacement happened
      }
      expect(r.method,'GET');expect(r.data,isNull);
      if(r.path==_membership){
        final member=granted?_manager:{..._manager,'permissions':['calendar.read','academics.manage']};
        return (200,[member,if(duplicate)member]);
      }
      if(r.path==_base){
        expect(r.queryParameters,{'from':'2028-02-01','to':'2028-02-29','limit':25});
        return (200,[listOverride??current]);
      }
      if(r.path==_point){
        expect(r.queryParameters,isEmpty);
        return module?(200,pointOverride??current):(403,null);
      }
      throw StateError('Unexpected list scan, registration, closure or other operation');
    });
    dio.httpClientAdapter=api;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control','no-store');
      if(r.requestOptions.path==_state){
        if(fault=='age'){r.headers.set('Age','2');}
        if(fault=='length'){r.headers.set('Content-Length','1');}
        if(fault=='coding'){r.headers.set('Content-Encoding','br');}
        if(fault=='public'){r.headers.set('Cache-Control','public');}
        if(fault=='duplicate'){r.headers.set('Cache-Control',['no-store','no-store']);}
      }
      h.next(r);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<StaffCalendarRegisterItem> selected({bool replacement=false})async=>
    (await directory.staffCalendarMonth(_school,_month,includeDraftReplacement:replacement,cancel:CancelToken())).events.single;
  Future<ReviewedClassCalendarEventPublication> review(StaffCalendarRegisterItem row)=>
    directory.reviewClassCalendarEventPublication(_school,row,cancel:CancelToken());
  Future<ClassCalendarEventPublicationOutcome> confirm(ReviewedClassCalendarEventPublication r,{bool checked=true})=>
    directory.confirmClassCalendarEventPublication(_school,r,confirmed:checked,cancel:CancelToken());
  Future<ClassCalendarEventPublicationOutcome> check(ReviewedClassCalendarEventPublication r)=>
    directory.checkClassCalendarEventPublication(_school,r,cancel:CancelToken());
  int puts()=>api.requests.where((r)=>r.method=='PUT').length;
  int points()=>api.requests.where((r)=>r.path==_point).length;
  int replacementSends()=>api.requests.where((r)=>r.path==_replacementConfirm).length;
  Future<ReviewedCalendarDraftReplacement> replacement(StaffCalendarRegisterItem row)=>
    directory.prepareCalendarDraftReplacement(_school,row,'2028-03-10','2028-03-11',cancel:CancelToken());

  test('strict selected class EVENT draft current point, explicit checkbox, one existing state CAS and exact fresh point',()async{
    final row=await selected();expect(points(),0);expect(puts(),0);
    final r=await review(row),competing=await review(row);
    expect(r.event?.title,'Synthetic class event');expect(r.event?.classLabel,'Synthetic class');
    expect(r.event?.section,'A');expect(r.event?.revision,0);expect(points(),2);
    final before=api.requests.length;
    expect(await confirm(r,checked:false),ClassCalendarEventPublicationOutcome.notSent);expect(api.requests.length,before);
    expect(await confirm(r),ClassCalendarEventPublicationOutcome.recorded);
    expect(points(),4);expect(puts(),1);expect(current,{..._row,'state':'PUBLISHED','revision':1});
    final after=api.requests.length;
    expect(await confirm(r),ClassCalendarEventPublicationOutcome.notSent);
    expect(await confirm(competing),ClassCalendarEventPublicationOutcome.notSent);
    expect(await check(r),ClassCalendarEventPublicationOutcome.uncertain);
    expect(api.requests.length,after);expect(puts(),1);
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),[_state]);
  });
  test('returned draft, closure, school-wide, published/cancelled or non-closed row remains unoffered and unchanged',()async{
    for(final row in [
      {..._row,'revision':2},{..._row,'kind':'CLOSURE'},
      {..._row,'classId':null,'classLabel':null,'section':null},
      {..._row,'state':'PUBLISHED','revision':1},{..._row,'state':'CANCELLED','revision':1},
      {..._row,'extra':true},
    ]){
      listOverride=row;final item=await selected(),before=api.requests.length;
      expect(directory.canReviewClassCalendarEventPublication(_school,item),isFalse);
      await expectLater(review(item),failure(DirectoryFailureKind.forbidden));expect(api.requests.length,before);
    }
    expect(points(),0);expect(puts(),0);
  });
  test('literal current manage not read/broad, current module/identity/revision drift prevents send',()async{
    final row=await selected(),r=await review(row);
    final reader=SchoolMembership.fromJson({..._manager,'permissions':['calendar.read','academics.manage']});
    final before=api.requests.length;
    await expectLater(directory.reviewClassCalendarEventPublication(reader,row,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.length,before);
    for(final wrong in [
      {..._row,'title':'Changed title'},{..._row,'yearId':_class},
      {..._row,'classLabel':'Changed class'},{..._row,'startsOn':'2028-02-04'},
      {..._row,'state':'PUBLISHED','revision':1},
    ]){
      pointOverride=wrong;expect(await confirm(r),ClassCalendarEventPublicationOutcome.notSent);
    }
    pointOverride=null;duplicate=true;expect(await confirm(r),ClassCalendarEventPublicationOutcome.notSent);
    duplicate=false;granted=false;expect(await confirm(r),ClassCalendarEventPublicationOutcome.notSent);
    granted=true;module=false;expect(await confirm(r),ClassCalendarEventPublicationOutcome.notSent);
    expect(puts(),0);
  });
  test('lost ordinary publication holds same replacement fence across mode/selection and held replacement review',()async{
    permitReplacement=true;
    final replacementRow=await selected(replacement:true),held=await replacement(replacementRow);
    final r=await review(await selected());
    drop=true;commit=false;
    expect(await confirm(r),ClassCalendarEventPublicationOutcome.uncertain);
    expect(r.mayCheck,isTrue);expect(puts(),1);
    expect(directory.canReviewCalendarDraftReplacement(_school,replacementRow),isFalse);
    expect(await directory.confirmCalendarDraftReplacement(_school,held,cancel:CancelToken()),CalendarDraftReplacementOutcome.notSent);
    expect(replacementSends(),0);
    final fresh=await selected(replacement:true);
    expect(directory.canReviewClassCalendarEventPublication(_school,fresh),isFalse);
    expect(directory.canReviewCalendarDraftReplacement(_school,fresh),isFalse);
    await expectLater(review(fresh),failure(DirectoryFailureKind.forbidden));
    expect(await confirm(r),ClassCalendarEventPublicationOutcome.notSent);
    expect(puts(),1);expect(replacementSends(),0);expect(current,_row);
  });
  test('lost reviewed replacement holds same event fence; ordinary held review and fresh selection cannot dispatch',()async{
    permitReplacement=true;
    final held=await review(await selected()),replacementRow=await selected(replacement:true),r=await replacement(replacementRow);
    expect(await directory.confirmCalendarDraftReplacement(_school,r,cancel:CancelToken()),CalendarDraftReplacementOutcome.uncertain);
    expect(replacementSends(),1);
    final before=api.requests.length;
    expect(await confirm(held),ClassCalendarEventPublicationOutcome.notSent);expect(api.requests.length,before);
    final fresh=await selected();expect(directory.canReviewClassCalendarEventPublication(_school,fresh),isFalse);
    await expectLater(review(fresh),failure(DirectoryFailureKind.forbidden));
    expect(puts(),0);expect(replacementSends(),1);
  });
  test('lost response exact known GET-only observation; no causality or another mutation',()async{
    final r=await review(await selected());drop=true;
    expect(await confirm(r),ClassCalendarEventPublicationOutcome.uncertain);
    expect(r.mayCheck,isTrue);expect(puts(),1);
    final before=api.requests.length;
    expect(await check(r),ClassCalendarEventPublicationOutcome.observed);
    expect(api.requests.skip(before).every((r)=>r.method=='GET'),isTrue);
    expect(await confirm(r),ClassCalendarEventPublicationOutcome.notSent);expect(puts(),1);
  });
  test('lost response without commit may observe exact unchanged prior only as unknown; no resend',()async{
    final r=await review(await selected());drop=true;commit=false;
    expect(await confirm(r),ClassCalendarEventPublicationOutcome.uncertain);
    expect(await check(r),ClassCalendarEventPublicationOutcome.uncertain);expect(r.mayCheck,isTrue);
    expect(await confirm(r),ClassCalendarEventPublicationOutcome.notSent);expect(puts(),1);
  });
  for(final kind in ['age','length','coding','public','duplicate']){
    test('malformed private $kind receipt gives only a fresh exact read-only observation',()async{
      final r=await review(await selected());fault=kind;
      expect(await confirm(r),ClassCalendarEventPublicationOutcome.uncertain);expect(r.mayCheck,isTrue);
      expect(await check(r),ClassCalendarEventPublicationOutcome.observed);expect(puts(),1);
    });
  }
  test('valid wrong receipt immutable class/event or state never regresses to matching point',()async{
    final r=await review(await selected());
    receiptOverride={..._row,'state':'PUBLISHED','revision':1,'title':'Different title'};
    expect(await confirm(r),ClassCalendarEventPublicationOutcome.uncertain);expect(r.mayCheck,isFalse);
    final before=api.requests.length;
    expect(await check(r),ClassCalendarEventPublicationOutcome.uncertain);
    expect(await confirm(r),ClassCalendarEventPublicationOutcome.notSent);
    expect(api.requests.length,before);expect(puts(),1);
  });
  test('valid publication receipt then exact original draft point permanently contradicts',()async{
    final r=await review(await selected());
    afterPut=()async{pointOverride={..._row};};
    expect(await confirm(r),ClassCalendarEventPublicationOutcome.uncertain);expect(r.mayCheck,isFalse);
    expect(current['state'],'PUBLISHED');expect(current['revision'],1);expect(points(),3);
    pointOverride=null;final before=api.requests.length;
    expect(await check(r),ClassCalendarEventPublicationOutcome.uncertain);
    expect(await confirm(r),ClassCalendarEventPublicationOutcome.notSent);
    expect(api.requests.length,before);expect(puts(),1);
  });
  for(final kind in ['id','date','class','revision']){
    test('lost receipt and structurally valid contradictory point $kind never regress to matching',()async{
      final r=await review(await selected());drop=true;
      expect(await confirm(r),ClassCalendarEventPublicationOutcome.uncertain);
      pointOverride={...current,
        if(kind=='id')'id':_year,
        if(kind=='date')'endsOn':'2028-02-07',
        if(kind=='class')'classId':_year,
        if(kind=='revision')'revision':2,
      };
      expect(await check(r),ClassCalendarEventPublicationOutcome.uncertain);expect(r.mayCheck,isFalse);
      pointOverride=null;final before=api.requests.length;
      expect(await check(r),ClassCalendarEventPublicationOutcome.uncertain);
      expect(await confirm(r),ClassCalendarEventPublicationOutcome.notSent);
      expect(api.requests.length,before);expect(puts(),1);
    });
  }
  test('late grant loss suppresses accepted state and prevents resend',()async{
    final r=await review(await selected());lateLoss=true;
    expect(await confirm(r),ClassCalendarEventPublicationOutcome.uncertain);
    expect(await check(r),ClassCalendarEventPublicationOutcome.uncertain);
    expect(await confirm(r),ClassCalendarEventPublicationOutcome.notSent);expect(puts(),1);
  });
  test('held dispatch blocks concurrent confirm/check and raw bearer rotation clears review',()async{
    final r=await review(await selected()),lease=await session.access(),started=Completer<void>(),release=Completer<void>();
    afterPut=()async{started.complete();await release.future;};
    final pending=confirm(r);await started.future;
    try{
      final before=api.requests.length;
      expect(await confirm(r),ClassCalendarEventPublicationOutcome.notSent);
      expect(await check(r),ClassCalendarEventPublicationOutcome.uncertain);expect(api.requests.length,before);
      final generation=session.generation;await session.access(rejected:lease);expect(session.generation,generation);
      bearer='Bearer access-rotated';expect(r.event,isNull);
    }finally{release.complete();}
    expect(await pending,ClassCalendarEventPublicationOutcome.uncertain);
    expect(await check(r),ClassCalendarEventPublicationOutcome.uncertain);expect(puts(),1);
  });
  test('raw suspend and immediate resume clears reviewed private event and blocks confirmation without traffic',()async{
    final r=await review(await selected()),before=api.requests.length,epoch=session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch,revalidate:false);
    expect(r.event,isNull);expect(await confirm(r),ClassCalendarEventPublicationOutcome.notSent);
    expect(api.requests.length,before);expect(puts(),0);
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
  Future<void> openMonth(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tap(tester,'Oak Grove','School tools · Read only');
    await tap(tester,'School calendar','Staff calendar register');
    await tap(tester,'Staff calendar register','Show staff calendar month');
    await tester.enterText(find.byType(TextField),'2028-02');
    await tap(tester,'Show staff calendar month','Synthetic class event');
    expect(puts(),0);expect(points(),0);
  }
  Future<void> openPublication(WidgetTester tester)async{
    await openMonth(tester);
    final before=api.requests.length;
    await tap(tester,'Review publication of this class event draft','Check exact initial class event draft');
    expect(api.requests.length,before);expect(points(),0);expect(puts(),0);
    final prepare=await visible(tester,find.text('Check exact initial class event draft'));
    await tester.runAsync(()async{await tester.tap(prepare);});
    final heading=find.text('Exact reviewed class event draft');
    final send=find.widgetWithText(FilledButton,'Publish reviewed class event');
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty){break;}
    }
    expect(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty,isTrue);
    final trace=api.requests.skip(before).toList();
    expect(trace.map((r)=>r.path),[_membership,_point,_membership]);
    for(final r in trace){
      expect(r.method,'GET');expect(r.data,isNull);expect(r.queryParameters,isEmpty);
      expect(r.headers['Authorization'],bearer);expect(r.headers['Cache-Control'],'no-store');expect(r.followRedirects,isFalse);
    }
    await visible(tester,heading,step:-140);
    await visible(tester,find.text('Synthetic class event'));
    await visible(tester,find.text('Academic year: Synthetic year'));
    await visible(tester,find.text('Synthetic class · Section A'));
    await visible(tester,find.text('Ordinary event · Draft · Revision 0'));
    await visible(tester,find.text('I confirm publishing only this exact initial class event draft.'));
    await visible(tester,send);
    expect(tester.widget<FilledButton>(send).onPressed,isNull);expect(points(),1);expect(puts(),0);
  }
  testWidgets('actual register initial class EVENT explicit review and checkbox, one CAS/current readback and return fresh month',(tester)async{
    await openPublication(tester);
    final send=find.widgetWithText(FilledButton,'Publish reviewed class event');
    await tap(tester,'I confirm publishing only this exact initial class event draft.','Publish reviewed class event',step:-140);
    expect(tester.widget<FilledButton>(send).onPressed,isNotNull);expect(puts(),0);
    const saved='Exact published class event and unchanged dates confirmed by fresh read-back.';
    await tap(tester,'Publish reviewed class event',saved);
    expect(puts(),1);expect(points(),3);expect(current,{..._row,'state':'PUBLISHED','revision':1});
    final before=api.requests.length;
    await tap(tester,'Return to staff calendar register','Show staff calendar month',step:-140);
    expect(api.requests.length,before);expect(find.text(saved),findsNothing);
    expect(find.text('Synthetic class event'),findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField)).controller?.text,isEmpty);
    await tester.enterText(find.byType(TextField),'2028-02');
    await tap(tester,'Show staff calendar month','Synthetic class event');
    expect(find.text('Review publication of this class event draft'),findsNothing);
    expect(puts(),1);expect(points(),3);expect(tester.takeException(),isNull);
  });
  testWidgets('reader can open current register and exact record but never initial publication route',(tester)async{
    granted=false;await openMonth(tester);
    expect(find.text('Review publication of this class event draft'),findsNothing);
    await tap(tester,'Open exact staff calendar record','Check this exact staff calendar record');
    expect(puts(),0);expect(points(),0);expect(tester.takeException(),isNull);
  });
  testWidgets('manager returned draft revision2 remains readable, publication is unoffered',(tester)async{
    current={..._row,'revision':2};await openMonth(tester);
    expect(find.text('Review publication of this class event draft'),findsNothing);
    await tap(tester,'Open exact staff calendar record','Check this exact staff calendar record');
    expect(puts(),0);expect(points(),0);expect(tester.takeException(),isNull);
  });
  for(final loss in ['grant','module','selected class']){
    testWidgets('late $loss loss or drift before confirmation denies ordinary publication',(tester)async{
      await openPublication(tester);
      await tap(tester,'I confirm publishing only this exact initial class event draft.','Publish reviewed class event',step:-140);
      if(loss=='grant'){granted=false;}
      else if(loss=='module'){module=false;}
      else{pointOverride={..._row,'classId':_year,'classLabel':'Different class'};}
      await tap(tester,'Publish reviewed class event','No class event publication request was sent by this confirmation. Return for a fresh review.');
      expect(puts(),0);expect(current['state'],'DRAFT');expect(tester.takeException(),isNull);
    });
  }
  for(final rotate in [false,true]){
    testWidgets('raw lock or bearer rotation (rotate=$rotate) clears parent and exact event review, explicit fresh month only',(tester)async{
      await openPublication(tester);
      await tap(tester,'I confirm publishing only this exact initial class event draft.','Publish reviewed class event',step:-140);
      final before=api.requests.length;
      if(rotate){
        final lease=await session.access(),generation=session.generation;
        final rotated=await session.access(rejected:lease);
        expect(rotated.token,'access-rotated');expect(session.generation,generation);bearer='Bearer access-rotated';
      }else{
        final epoch=session.suspendProtectedReads();
        await session.resumeProtectedReads(epoch,revalidate:false);
      }
      await tester.pumpAndSettle();
      expect(find.text('Show staff calendar month'),findsOneWidget);
      expect(find.text('Synthetic class event'),findsNothing);
      expect(find.text('Academic year: Synthetic year'),findsNothing);
      expect(find.text('Synthetic class · Section A'),findsNothing);
      expect(find.text('Publish reviewed class event'),findsNothing);
      expect(tester.widget<TextField>(find.byType(TextField)).controller?.text,isEmpty);
      expect(api.requests.length,before);expect(puts(),0);
      await tester.enterText(find.byType(TextField),'2028-02');
      await tap(tester,'Show staff calendar month','Synthetic class event');
      final trace=api.requests.skip(before).toList();
      expect(trace.map((r)=>r.path),[_membership,_base,_membership]);
      for(final r in trace){expect(r.method,'GET');expect(r.headers['Authorization'],bearer);}
      final exact=api.requests.length;
      await tap(tester,'Review publication of this class event draft','Check exact initial class event draft');
      expect(api.requests.length,exact);expect(puts(),0);
      expect(find.text('Academic year: Synthetic year'),findsNothing);
      expect(find.text('Publish reviewed class event'),findsNothing);
      expect(tester.takeException(),isNull);
    });
  }
}
