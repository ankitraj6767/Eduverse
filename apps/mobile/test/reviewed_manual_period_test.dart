import 'dart:convert';
import 'dart:ui' show AppLifecycleState;
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable, TextField, FilledButton;
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/manual_timetable_proof.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstYear,firstClass,firstId,yearsPath,firstClassesPath;
import 'assigned_timetable_test.dart' show firstTermId,termsPath,firstTable;
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _actor='synthetic-manual-manager';
const _operation='54caec5b-72c1-4249-b03a-890a4c9ba566';
const _subject='54caec5b-72c1-4249-b03a-890a4c9ba567';
final _scope=[schoolId,firstId,firstClass['id']!,firstTermId];
const _term={'id':firstTermId,'label':'Term one','startsOn':'2028-02-29','endsOn':'2028-03-07'};
const _subjectPath='$yearsPath/$firstId/subjects';
const _root='$firstTable/reviewed-placement';
final _member={...allowedSchool,'permissions':['academics.read','academics.manage']};
final _school=SchoolMembership.fromJson(_member);
final _period=ManualTimetableProof.period(_actor,_scope,_operation);
final _fingerprint=ManualTimetableProof.fingerprint(_actor,_scope,_operation,
  '2028-02-29','2028-03-07',_subject,2,540,585,'R-12');
final _review={'schoolId':schoolId,'yearId':firstId,'classId':firstClass['id'],'termId':firstTermId,
  'termStartsOn':'2028-02-29','termEndsOn':'2028-03-07','subjectId':_subject,'weekday':2,
  'startsAt':'09:00','endsAt':'09:45','room':'R-12','teacherSelected':false,
  'operationId':_operation,'expectedFingerprint':_fingerprint,'observation':'NO_RECORDED_CLASH'};
final _receipt={'schoolId':schoolId,'yearId':firstId,'classId':firstClass['id'],'termId':firstTermId,
  'operationId':_operation,'periodId':_period};
final _row={'id':_period,'subjectId':_subject,'subjectCode':'MATH1','subjectLabel':'Mathematics',
  'weekday':2,'startsAt':'09:00','endsAt':'09:45','room':'R-12'};
String _bearer()=> 'a.${base64Url.encode(utf8.encode(jsonEncode({'sub':_actor}))).replaceAll('=','')}.b';

void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter adapter;
  late bool allowed,lost,wrote;
  late Map<String,Object?> review,receipt,row;
  setUp(()async{
    allowed=true;lost=false;wrote=false;
    review={..._review};receipt={..._receipt};row={..._row};
    session=WorkspaceSession(FakeAuth()..login=issued(_bearer(),refresh:'refresh-initial'),
      MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    directory=SchoolDirectory(dio,session);
    adapter=DirectoryAdapter((r){
      if(r.path=='/api/v1/me/schools') {
        return (200,[allowed?_member:{..._member,'permissions':['academics.read']}]);
      }
      if(r.path==yearsPath) return (200,[firstYear]);
      if(r.path==firstClassesPath) return (200,[firstClass]);
      if(r.path==termsPath) return (200,[_term]);
      if(r.path==_subjectPath) return (200,[{'id':_subject,'code':'MATH1','label':'Mathematics'}]);
      if(r.path=='$_root/review'||r.path=='$_root/confirm'){
        expect(r.method,'POST');expect(r.queryParameters,isEmpty);
        final body=r.data is String?jsonDecode(r.data as String):r.data;
        expect(body,{'subjectId':_subject,'weekday':2,'startsAt':'09:00',
          'endsAt':'09:45','room':'R-12','teacherSubject':null,
          if(r.path.endsWith('/confirm')) ...{'operationId':_operation,'expectedFingerprint':_fingerprint}});
        expect(r.headers['Authorization'],'Bearer ${_bearer()}');
        if(r.path.endsWith('/review')) return (200,review);
        wrote=true;
        return lost?(503,null):(201,receipt);
      }
      if(r.path=='$_root/receipts/$_operation') {
        expect(r.method,'GET');expect(r.queryParameters,isEmpty);
        return wrote?(200,_receipt):(404,null);
      }
      if(r.path==firstTable) return (200,[if(wrote)row]);
      return (404,null);
    });
    dio.httpClientAdapter=adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control','no-store');h.next(r);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<ReviewedManualPeriod> prepare()async{
    final year=(await directory.managedTimetableYears(_school,cancel:CancelToken())).single;
    final course=(await directory.managedTimetableClasses(_school,year,cancel:CancelToken())).single;
    final term=(await directory.managedTimetableTerms(_school,year,course,cancel:CancelToken())).single;
    final subject=(await directory.managedPlacementSubjects(_school,term,cancel:CancelToken())).single;
    final p=ManagedPlacementProposal.review(term,subject,2,'09:00','09:45','R-12')!;
    return directory.reviewManualPeriod(_school,term,p,cancel:CancelToken());
  }
  int confirms()=>adapter.requests.where((r)=>r.path=='$_root/confirm').length;
  Future<ReviewedManualPeriodOutcome> confirm(ReviewedManualPeriod r)=>
    directory.confirmManualPeriod(_school,r,cancel:CancelToken());
  Future<ReviewedManualPeriodOutcome> check(ReviewedManualPeriod r)=>
    directory.checkManualPeriod(_school,r,cancel:CancelToken());

  test('native length-framed proof independent golden vectors, null and Unicode',(){
    expect(_fingerprint,'5fc591d2e22fbb476286e87ac8fd37862d25276462debf7dbde643cdd88dcfbf');
    expect(_period,'6b997772-8990-8e36-8ac5-8ac130406716');
    expect(ManualTimetableProof.fingerprint(_actor,_scope,_operation,
      '2028-02-29','2028-03-07',_subject,2,540,585,null),
      '6b7e5aac0c763ac071cd6d79e49938f1f552b6ef056d6cc47767514dcff13e95');
    expect(ManualTimetableProof.fingerprint('teacher-🧪',_scope,_operation,
      '2028-02-29','2028-03-07',_subject,2,540,585,'Étage 🧪'),
      'a13e0ccb6d6708d7b5a2ff90544c26b293f99df3a0f2140d37b3020b7224d8ac');
    expect(ManualTimetableProof.nonce('54caec5b-72c1-1249-b03a-890a4c9ba566'),isFalse);
    expect(ManualTimetableProof.nonce('54CAEC5B-72C1-4249-B03A-890A4C9BA566'),isFalse);
    expect(()=>ManualTimetableProof.fingerprint(_actor,_scope,_operation,
      '2028-02-29','2028-03-07',_subject,2,540,585,String.fromCharCode(0xd800)),
      throwsFormatException);
    expect(()=>ManualTimetableProof.fingerprint(_actor,_scope,_operation,
      '2028-02-29','2028-03-07',_subject,2,540,585,'Room\u0000'),
      throwsFormatException);
  });
  test('one exact confirmed POST then independent exact locator and visible stored period',()async{
    final r=await prepare();expect(r.mayConfirm,isTrue);expect(confirms(),0);
    expect(await confirm(r),ReviewedManualPeriodOutcome.recorded);
    expect(confirms(),1);
    expect(adapter.requests.where((r)=>r.path=='$_root/receipts/$_operation'),hasLength(1));
    expect(adapter.requests.where((r)=>r.path==firstTable),hasLength(1));
    expect(await confirm(r),ReviewedManualPeriodOutcome.notSent);
    expect(confirms(),1);
  });
  test('clash or mismatched review proof cannot send; changed grant also stops before send',()async{
    review['observation']='CLASH';
    final r=await prepare();expect(r.mayConfirm,isFalse);
    expect(await confirm(r),ReviewedManualPeriodOutcome.notSent);
    review={..._review,'teacherSelected':true};
    await expectLater(prepare(),throwsA(anything));
    review={..._review,'expectedFingerprint':List.filled(64,'0').join()};
    await expectLater(prepare(),throwsA(anything));
    review={..._review};
    final exact=await prepare();allowed=false;
    expect(await confirm(exact),ReviewedManualPeriodOutcome.notSent);expect(confirms(),0);
  });
  test('lost confirmation permits exact GET-only recovery; mismatched stored row uncertain',()async{
    final r=await prepare();lost=true;
    expect(await confirm(r),ReviewedManualPeriodOutcome.uncertain);expect(confirms(),1);
    row['room']='Different room';
    expect(await check(r),ReviewedManualPeriodOutcome.uncertain);
    row={..._row};
    expect(await check(r),ReviewedManualPeriodOutcome.observed);
    expect(await confirm(r),ReviewedManualPeriodOutcome.notSent);expect(confirms(),1);
    session.suspendProtectedReads();
    expect(await check(r),ReviewedManualPeriodOutcome.uncertain);
  });
  test('foreign receipt cannot become recorded even with matching list',()async{
    final r=await prepare();receipt['periodId']=_subject;
    expect(await confirm(r),ReviewedManualPeriodOutcome.uncertain);
    expect(confirms(),1);
    expect(await check(r),ReviewedManualPeriodOutcome.observed);
    expect(confirms(),1);
  });

  testWidgets('separate manager creation path has explicit review and one confirmation, never preview auto-create', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ], child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    Future<Finder> visible(Finder target,{double step=140}) async {
      if(target.hitTestable().evaluate().isEmpty) {
        await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first);
        await tester.pump();
      }
      expect(target.hitTestable(),findsOneWidget);
      return target.hitTestable();
    }
    Future<void> tap(String label,String expected,{double step=140}) async {
      final target=await visible(find.text(label),step:step);
      await tester.runAsync(()async{await tester.tap(target);});
      for(var i=0;i<100;i++){
        await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
        await tester.pump(const Duration(milliseconds:10));
        if(find.text(expected).evaluate().isNotEmpty) {
          break;
        }
      }
      expect(find.text(expected),findsOneWidget);
    }
    int reviews()=>adapter.requests.where((r)=>r.path=='$_root/review').length;
    await tap('Oak Grove','Read school timetable');
    await tap('Read school timetable','Choose timetable academic year');
    await tap('Choose timetable academic year','Year One');
    await tap('Year One','Grade One');
    await tap('Grade One','Term one');
    await tap('Term one','Review creation of a recurring period');
    expect(find.text('Check proposed weekly placement'),findsOneWidget);
    expect(reviews(),0);expect(confirms(),0);
    await tap('Review creation of a recurring period','Load subjects in this selected year');
    expect(reviews(),0);expect(confirms(),0);
    await tap('Load subjects in this selected year','MATH1 · Mathematics');
    await tap('MATH1 · Mathematics','No weekday selected');
    await tap('Tuesday','Selected weekday: Tuesday');
    Future<void> enter(String label,String value) async {
      final field=find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText==label);
      await tester.enterText(await visible(field),value);
      await tester.pump();
    }
    await enter('Start school-local time','09:00');
    await enter('End school-local time','09:45');
    await enter('Room (optional)','R-12');
    await tap('Continue to reviewed creation','Request fresh exact review');
    expect(reviews(),0);expect(confirms(),0);
    expect(adapter.requests.where((r)=>r.path=='$firstTable/placement-preview'),isEmpty);
    await tap('Request fresh exact review','Confirm exact period once');
    final send=find.widgetWithText(FilledButton,'Confirm exact period once');
    await visible(send);
    expect(tester.widget<FilledButton>(send).onPressed,isNull);
    await tap('I confirm requesting this exact recurring period.','Confirm exact period once',step:-140);
    expect(tester.widget<FilledButton>(send).onPressed,isNotNull);
    expect(reviews(),1);expect(confirms(),0);
    const verified='Exact recorded period and matching visible timetable row were confirmed. No delivery or current teacher assignment is proved.';
    await tap('Confirm exact period once',verified);
    expect(confirms(),1);
    expect(adapter.requests.where((r)=>r.path=='$_root/receipts/$_operation'),hasLength(1));
    expect(adapter.requests.where((r)=>r.method!='GET').every((r)=>r.path=='$_root/review'||r.path=='$_root/confirm'),isTrue);
    await tap('Return to selected timetable','Recorded weekly timetable',step:-140);
    expect(find.text(verified),findsNothing);
    expect(find.text('Review creation of a recurring period'),findsOneWidget);
    expect(confirms(),1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);
    expect(find.text(verified),findsNothing);
    expect(confirms(),1);
  });
}
