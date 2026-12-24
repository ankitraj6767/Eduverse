import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,FilledButton,TextField;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId,student,failure;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const listPath='/api/v1/schools/$schoolId/students';
const studentId='37aaf772-e312-4234-b392-cd2a7ff69c6a';
const native='$listPath/$studentId';
void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter api;
  late SchoolMembership school;
  late bool canRead,canUpdate,drop,lateLoss;
  late String name,number,id,expectedBearer;
  late int revision;
  Map<String,Object?>? receiptOverride;
  Map<String,Object?> row()=>{'id':id,'studentNumber':number,'displayName':name};
  Map<String,Object?> snapshot()=>{...row(),'revision':revision};

  setUp(()async{
    canRead=true;canUpdate=true;drop=false;lateLoss=false;
    name='Example Student';number='C-42';id=studentId;revision=9;receiptOverride=null;expectedBearer='Bearer access-initial';
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));directory=SchoolDirectory(dio,session);
    api=DirectoryAdapter((r){
      expect(r.headers['Authorization'],expectedBearer);expect(r.followRedirects,isFalse);
      if(r.path=='/api/v1/me/schools'){
        return (200,[{...allowedSchool,'permissions':[
          if(canRead)'students.read',if(canUpdate)'students.update',
        ]}]);
      }
      if(r.path==listPath)return (200,[row()]);
      if(r.path==native&&r.method=='GET')return (200,snapshot());
      if(r.path==native&&r.method=='PUT'){
        expect(r.data,{'displayName':'Corrected Student','expectedRevision':9});
        expect(r.queryParameters,isEmpty);
        name='Corrected Student';revision++;
        if(lateLoss)canUpdate=false;
        return drop?(503,null):(200,receiptOverride??snapshot());
      }
      fail('Unexpected request: ${r.path}');
    });
    dio.httpClientAdapter=api;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control','no-store');handler.next(response);
    }));
    await session.restore();await session.signIn();
    school=(await directory.memberships()).single;
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<StudentSummary> select()async=>(await directory.currentStudentDirectory(school,cancel:CancelToken())).students.single;
  Future<ReviewedStudentName> review(StudentSummary row)=>directory.reviewKnownStudentName(school,row,cancel:CancelToken());
  Future<StudentNameCorrectionOutcome> confirm(StudentSummary row,ReviewedStudentName r)=>
    directory.confirmStudentName(school,row,r,cancel:CancelToken());
  Future<StudentNameCorrectionOutcome> check(StudentSummary row,ReviewedStudentName r)=>
    directory.checkStudentName(school,row,r,cancel:CancelToken());
  int writes()=>api.requests.where((r)=>r.method=='PUT').length;
  bool prepare(StudentSummary row,ReviewedStudentName r)=>directory.prepareStudentName(school,row,r,'  Corrected Student ');
  
  test('native Java strip and raw limit, NUL and malformed UTF16 rejected, NBSP preserved',(){
    expect(reviewStudentDisplayName('\u2000 Name \t'),'Name');
    expect(reviewStudentDisplayName('\u00a0Name\u00a0'),'\u00a0Name\u00a0');
    expect(reviewStudentDisplayName('a'*160),'a'*160);
    expect(reviewStudentDisplayName('a'*160+' '),isNull);
    expect(reviewStudentDisplayName('bad\u0000name'),isNull);
    expect(reviewStudentDisplayName(String.fromCharCode(0xd800)),isNull);
    expect(reviewStudentDisplayName('  '),isNull);
    expect(reviewStudentDisplayName('A? B'),'A? B');
  });
  test('opaque exact directory row only, review and deliberate correction one native PUT200 plus fresh GET',()async{
    final row=await select();expect(directory.canReviewStudentName(school,row),isTrue);
    final r=await review(row);expect(r.name,'Example Student');expect(r.number,'C-42');expect(r.revision,9);
    expect(writes(),0);
    expect(await confirm(row,r),StudentNameCorrectionOutcome.notSent);
    expect(directory.prepareStudentName(school,row,r,'Example Student'),isFalse);
    expect(prepare(row,r),isTrue);expect(r.proposedName,'Corrected Student');expect(writes(),0);
    expect(await confirm(row,r),StudentNameCorrectionOutcome.recorded);
    expect(name,'Corrected Student');expect(number,'C-42');expect(revision,10);
    expect(api.requests.where((x)=>x.path==native&&x.method=='GET'),hasLength(3));
    expect(api.requests.where((x)=>x.method!='GET').map((x)=>x.path),[native]);
    expect(await confirm(row,r),StudentNameCorrectionOutcome.notSent);expect(writes(),1);
  });
  test('forged and ordinary broad list rows, foreign school object and read-only grant do not obtain exact point',()async{
    final row=await select(),fake=StudentSummary.fromJson(student);
    expect(directory.canReviewStudentName(school,fake),isFalse);
    await expectLater(review(fake),failure(DirectoryFailureKind.forbidden));
    final broad=(await directory.students(school)).students.single;
    await expectLater(review(broad),failure(DirectoryFailureKind.forbidden));
    final clone=SchoolMembership.fromJson({...allowedSchool,'permissions':['students.read','students.update']});
    await expectLater(directory.reviewKnownStudentName(clone,row,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    canUpdate=false;
    final readOnly=(await directory.memberships()).single;
    final readOnlyRow=(await directory.currentStudentDirectory(readOnly,cancel:CancelToken())).students.single;
    expect(directory.canReviewStudentName(readOnly,readOnlyRow),isFalse);
    expect(api.requests.where((x)=>x.path==native),isEmpty);expect(writes(),0);
  });
  test('stale directory name and wrong point identity or number do not produce review',()async{
    final row=await select();
    name='Changed elsewhere';await expectLater(review(row),failure(DirectoryFailureKind.forbidden));
    name='Example Student';id='37aaf772-e312-4234-b392-cd2a7ff69c6b';
    await expectLater(review(row),failure(DirectoryFailureKind.forbidden));
    id=studentId;number='C-43';await expectLater(review(row),failure(DirectoryFailureKind.forbidden));
    expect(writes(),0);
  });
  test('late grant loss, name and revision drift before confirmation all deny',()async{
    final row=await select(),r=await review(row);expect(prepare(row,r),isTrue);
    revision=10;expect(await confirm(row,r),StudentNameCorrectionOutcome.notSent);
    revision=9;name='Changed elsewhere';expect(await confirm(row,r),StudentNameCorrectionOutcome.notSent);
    name='Example Student';canRead=false;expect(await confirm(row,r),StudentNameCorrectionOutcome.notSent);
    canRead=true;canUpdate=false;expect(await confirm(row,r),StudentNameCorrectionOutcome.notSent);expect(writes(),0);
  });
  test('lost response GET-only noncausal and shared selection fence prevents another write',()async{
    final row=await select(),r=await review(row);expect(prepare(row,r),isTrue);drop=true;
    expect(await confirm(row,r),StudentNameCorrectionOutcome.uncertain);
    expect(await confirm(row,r),StudentNameCorrectionOutcome.notSent);
    expect(await check(row,r),StudentNameCorrectionOutcome.observed);
    final fresh=await select();expect(directory.canReviewStudentName(school,fresh),isFalse);expect(writes(),1);
  });
  test('lost response then valid foreign point identity is a permanent contradiction, no resend',()async{
    final row=await select(),r=await review(row);expect(prepare(row,r),isTrue);drop=true;
    expect(await confirm(row,r),StudentNameCorrectionOutcome.uncertain);
    id='37aaf772-e312-4234-b392-cd2a7ff69c6b';
    expect(await check(row,r),StudentNameCorrectionOutcome.uncertain);
    expect(r.mayCheck,isFalse);
    id=studentId;
    final count=api.requests.length;
    expect(await check(row,r),StudentNameCorrectionOutcome.uncertain);
    expect(await confirm(row,r),StudentNameCorrectionOutcome.notSent);
    expect(api.requests.length,count);expect(writes(),1);
  });
  test('valid contradictory receipt number latches uncertainty even when later point matches',()async{
    final row=await select(),r=await review(row);expect(prepare(row,r),isTrue);
    receiptOverride={'id':studentId,'studentNumber':'C-43','displayName':'Corrected Student','revision':10};
    expect(await confirm(row,r),StudentNameCorrectionOutcome.uncertain);expect(r.mayCheck,isFalse);
    expect(await check(row,r),StudentNameCorrectionOutcome.uncertain);expect(writes(),1);
  });
  test('late grant lost after PUT cannot expose outcome or send again',()async{
    final row=await select(),r=await review(row);expect(prepare(row,r),isTrue);lateLoss=true;
    expect(await confirm(row,r),StudentNameCorrectionOutcome.uncertain);
    expect(await check(row,r),StudentNameCorrectionOutcome.uncertain);expect(writes(),1);
  });
  test('same-generation bearer refresh clears retained private name and proposed correction',()async{
    final row=await select(),r=await review(row);expect(prepare(row,r),isTrue);
    final lease=await session.access(),generation=session.generation;
    final rotated=await session.access(rejected:lease);
    expect(rotated.token,'access-rotated');expect(session.generation,generation);
    expect(r.name,isNull);expect(r.proposedName,isNull);expect(r.number,isNull);
    expect(await confirm(row,r),StudentNameCorrectionOutcome.notSent);expect(writes(),0);
  });

  Future<Finder> visible(WidgetTester tester,Finder target,{double step=120})async{
    if(target.hitTestable().evaluate().isEmpty){
      if(target.evaluate().length==1){
        await tester.ensureVisible(target);await tester.pump();
      }else{
        await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first);
        await tester.pump();
      }
    }
    expect(target.hitTestable(),findsOneWidget);return target.hitTestable();
  }
  Future<void> tap(WidgetTester tester,String label,String shown,{double step=120})async{
    final target=await visible(tester,find.text(label),step:step);
    await tester.runAsync(()async{await tester.tap(target);});
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(find.text(shown).evaluate().isNotEmpty){break;}
    }
    expect(find.text(shown),findsOneWidget);
  }
  Future<void> openDirectory(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tap(tester,'Oak Grove','Student directory');
    await tap(tester,'Student directory','Example Student');
    expect(api.requests.where((r)=>r.path==listPath),hasLength(1));
    expect(api.requests.where((r)=>r.path==native),isEmpty);
  }
  Future<void> openCorrection(WidgetTester tester)async{
    await openDirectory(tester);
    await tap(tester,'Review display-name correction','Check exact selected student');
    expect(api.requests.where((r)=>r.path==native),isEmpty);
    await tap(tester,'Check exact selected student','Current display name: Example Student');
    expect(find.text('Student number: C-42'),findsOneWidget);
    expect(find.text('Recorded revision: 9'),findsOneWidget);
    final field=find.byType(TextField);await visible(tester,field);
    await tester.enterText(field,'  Corrected Student ');
    await tester.pump();
    await tap(tester,'Review corrected display name','Proposed display name: Corrected Student');
    expect(api.requests.where((r)=>r.path==native&&r.method=='GET'),hasLength(1));expect(writes(),0);
  }
  testWidgets('known current directory row explicitly reviewed and confirmed, one PUT then independent GET and fresh directory',(tester)async{
    await openCorrection(tester);
    final send=find.widgetWithText(FilledButton,'Save reviewed display name');
    await visible(tester,send);expect(tester.widget<FilledButton>(send).onPressed,isNull);
    await tap(tester,'I confirm changing only this exact student display name once.','Save reviewed display name',step:-120);
    expect(tester.widget<FilledButton>(send).onPressed,isNotNull);expect(writes(),0);
    const saved='Exact display-name correction recorded and independently verified.';
    await tap(tester,'Save reviewed display name',saved);
    expect(writes(),1);expect(api.requests.where((r)=>r.path==native&&r.method=='GET'),hasLength(3));
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),[native]);
    expect(name,'Corrected Student');expect(number,'C-42');expect(revision,10);
    await tap(tester,'Return to fresh student directory','Corrected Student',step:-120);
    expect(api.requests.where((r)=>r.path==listPath),hasLength(2));
    expect(find.text('Example Student'),findsNothing);expect(find.text(saved),findsNothing);
    expect(writes(),1);expect(tester.takeException(),isNull);
  });
  testWidgets('read-only directory retains row, no correction route or exact native traffic',(tester)async{
    canUpdate=false;await openDirectory(tester);
    expect(find.text('Student number: C-42'),findsOneWidget);
    expect(find.text('Review display-name correction'),findsNothing);
    expect(api.requests.where((r)=>r.path==native),isEmpty);expect(writes(),0);
  });
  testWidgets('raw privacy relock clears reviewed record and proposed name, no write',(tester)async{
    await openCorrection(tester);
    await tap(tester,'I confirm changing only this exact student display name once.','Save reviewed display name');
    final count=api.requests.length;session.suspendProtectedReads();await tester.pumpAndSettle();
    expect(find.text('Proposed display name: Corrected Student'),findsNothing);
    expect(find.text('Current display name: Example Student'),findsNothing);
    expect(find.text('Save reviewed display name'),findsNothing);
    expect(api.requests.length,count);expect(writes(),0);expect(tester.takeException(),isNull);
  });
  Future<void> expectFreshReopen(WidgetTester tester)async{
    for(var i=0;i<100&&find.text('Review display-name correction').evaluate().isEmpty;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
    }
    expect(find.text('Example Student'),findsOneWidget);
    expect(find.text('Proposed display name: Corrected Student'),findsNothing);
    expect(api.requests.where((r)=>r.path==listPath),hasLength(2));
    await tap(tester,'Review display-name correction','Check exact selected student');
    expect(find.text('Save reviewed display name'),findsNothing);
    await tap(tester,'Check exact selected student','Current display name: Example Student');
    expect(find.text('Proposed display name: Corrected Student'),findsNothing);
    expect(writes(),0);expect(tester.takeException(),isNull);
  }
  testWidgets('raw relock and resume clear parent correction selection, reload fresh directory and reopen',(tester)async{
    await openCorrection(tester);
    final epoch=session.suspendProtectedReads();
    // No lifecycle notification between suspend and resume: owned access
    // cleanup must synchronously drop the parent selection.
    await session.resumeProtectedReads(epoch,revalidate:false);
    await expectFreshReopen(tester);
  });
  testWidgets('same-generation bearer rotation drops parent selection and fresh directory can reopen',(tester)async{
    await openCorrection(tester);
    final lease=await session.access(),generation=session.generation;
    expectedBearer='Bearer access-rotated';
    final rotated=await session.access(rejected:lease);
    expect(rotated.token,'access-rotated');expect(session.generation,generation);
    await expectFreshReopen(tester);
  });
}
