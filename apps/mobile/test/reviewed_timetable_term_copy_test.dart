import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstYear,firstClass,yearsPath,firstClassesPath;
import 'assigned_timetable_test.dart' show mathematics,firstTermId,nextTermId,termsPath,schoolClasses,firstTable;
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,failure;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _source={'id':firstTermId,'label':'Source term','startsOn':'2028-02-29','endsOn':'2028-03-31'};
const _target={'id':nextTermId,'label':'Target term','startsOn':'2028-04-01','endsOn':'2028-05-31'};
const _path='$schoolClasses/terms/$nextTermId/timetable-copy';
final _manager={...allowedSchool,'permissions':['academics.read','academics.manage']};
final _period={...mathematics,'weekday':2};
String _clockAt(int minutes)=>'${(minutes~/60).toString().padLeft(2,'0')}:${(minutes%60).toString().padLeft(2,'0')}';

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter api;
  final school=SchoolMembership.fromJson(_manager);
  late bool grant,lateLoss,lateIdentityDrift,reviewSeen;
  late String membershipName,expectedBearer;
  late List<Map<String,Object?>> terms;
  late Map<String,Object?> body;
  Map<String,Object?> basis()=>{'source':_source,'target':_target,'sourcePeriods':[_period],
    'fingerprint':'a'*64,'alreadyRecorded':false,'targetContainsOtherPeriods':false};
  setUp(()async{
    grant=true;lateLoss=false;lateIdentityDrift=false;reviewSeen=false;membershipName='Oak Grove';expectedBearer='Bearer access-initial';terms=[_source,_target];body=basis();
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));directory=SchoolDirectory(dio,session);
    api=DirectoryAdapter((r){
      expect(r.method,'GET');expect(r.data,isNull);expect(r.headers['Authorization'],expectedBearer);
      expect(r.followRedirects,isFalse);
      if(r.path==_path){
        expect(r.queryParameters,{'sourceTerm':firstTermId});
        reviewSeen=true;
        if(lateLoss)grant=false;
        return (200,body);
      }
      expect(r.queryParameters,isEmpty);
      if(r.path==termsPath&&reviewSeen&&lateIdentityDrift)membershipName='Changed school identity';
      return switch(r.path){
        '/api/v1/me/schools'=>(200,[grant?{..._manager,'displayName':membershipName}:{...allowedSchool,'permissions':['academics.read']}]),
        yearsPath=>(200,[firstYear]),
        firstClassesPath=>(200,[firstClass]),
        termsPath=>(200,terms),
        firstTable=>(200,[_period]),
        _=>(404,null),
      };
    });
    dio.httpClientAdapter=api;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control','no-store');handler.next(response);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<List<ManagedTimetableTerm>> select()async{
    final year=(await directory.managedTimetableYears(school,cancel:CancelToken())).single;
    final course=(await directory.managedTimetableClasses(school,year,cancel:CancelToken())).single;
    return directory.managedTimetableTerms(school,year,course,cancel:CancelToken());
  }
  Future<ReviewedTimetableTermCopy> review(List<ManagedTimetableTerm> terms)=>
    directory.reviewTimetableTermCopy(school,terms.first,terms.last,cancel:CancelToken());

  test('exact current same class source/target review, opaque native fingerprint, no mutation or teacher access',()async{
    final selected=await select();expect(api.requests.where((r)=>r.path==_path),isEmpty);
    final r=await review(selected);
    expect(r.sourceLabel,'Source term');expect(r.targetLabel,'Target term');
    expect(r.fingerprint,'a'*64);expect(r.alreadyRecorded,isFalse);expect(r.targetContainsOtherPeriods,isFalse);
    expect(r.sourcePeriods.single,(subjectCode:'MATH1',subjectLabel:'Mathematics',weekday:2,
      startsAt:'09:00',endsAt:'09:45',room:'R-12'));
    expect(api.requests.where((r)=>r.path==_path),hasLength(1));
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
    expect(api.requests.where((r)=>r.path.contains('/staff')||r.path.contains('/my-classes')),isEmpty);
  });
  test('strict 50 period bound and exact recorded target-other evidence preserved',()async{
    final selected=await select();
    body={...basis(),'sourcePeriods':List.generate(50,(i)=>{..._period,
      'id':'29c75a92-959c-4f9b-ac30-${i.toString().padLeft(12,'0')}',
      'startsAt':_clockAt(i*15),'endsAt':_clockAt((i+1)*15)}),
      'alreadyRecorded':true,'targetContainsOtherPeriods':true};
    final r=await review(selected);expect(r.sourcePeriods,hasLength(50));
    expect(r.alreadyRecorded,isTrue);expect(r.targetContainsOtherPeriods,isTrue);
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
  });
  test('refuse wrong scope/same term/different class selection instance and stale target metadata before point',()async{
    final selected=await select(),different=await select();
    await expectLater(directory.reviewTimetableTermCopy(school,selected.first,selected.first,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    await expectLater(directory.reviewTimetableTermCopy(school,selected.first,different.last,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    final readOnly=SchoolMembership.fromJson({...allowedSchool,'permissions':['academics.read']});
    await expectLater(directory.reviewTimetableTermCopy(readOnly,selected.first,selected.last,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    terms=[_source,{..._target,'label':'Changed target'}];
    await expectLater(review(selected),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.where((r)=>r.path==_path),isEmpty);
  });
  test('closed review rejects invalid scope, fingerprint, empty/cap, duplicate/order, unknown teacher and contradictory target flags',()async{
    final selected=await select();
    final earlier={..._period,'id':'335d2c0e-65e7-4388-bfcd-1764479bcba5','startsAt':'08:00','endsAt':'08:45'};
    final wrongs=[
      {...basis(),'source':_target},
      {...basis(),'target':{..._target,'endsOn':'2028-06-01'}},
      {...basis(),'fingerprint':'A'*64},
      {...basis(),'sourcePeriods':[]},
      {...basis(),'sourcePeriods':List.generate(51,(i)=>{..._period,'id':'29c75a92-959c-4f9b-ac30-${i.toString().padLeft(12,'0')}'})},
      {...basis(),'sourcePeriods':[_period,_period]},
      {...basis(),'sourcePeriods':[_period,earlier]},
      {...basis(),'sourcePeriods':[{..._period,'teacherSubject':'not-allowed'}]},
      {...basis(),'sourcePeriods':[{..._period,'weekday':8}]},
      {...basis(),'targetContainsOtherPeriods':true},
    ];
    for(final invalid in wrongs){
      body=invalid;
      await expectLater(review(selected),failure(DirectoryFailureKind.invalidResponse));
    }
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
  });
  test('current manage loss after native GET suppresses review',()async{
    final selected=await select();lateLoss=true;
    await expectLater(review(selected),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.where((r)=>r.path==_path),hasLength(1));
  });
  test('late school identity shape drift during final term proof suppresses exact review',()async{
    final selected=await select();lateIdentityDrift=true;
    await expectLater(review(selected),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.where((r)=>r.path==_path),hasLength(1));
    expect(membershipName,'Changed school identity');
    expect(api.requests.last.path,'/api/v1/me/schools');
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
  });
  test('raw privacy relock clears native fingerprint, terms, period data and flags',()async{
    final selected=await select(),r=await review(selected);session.suspendProtectedReads();
    expect(r.sourceLabel,isNull);expect(r.targetLabel,isNull);expect(r.fingerprint,isNull);
    expect(r.alreadyRecorded,isNull);expect(r.targetContainsOtherPeriods,isNull);expect(r.sourcePeriods,isEmpty);
  });
  test('same-generation bearer rotation clears review basis',()async{
    final selected=await select(),r=await review(selected);
    final lease=await session.access(),generation=session.generation;
    final rotated=await session.access(rejected:lease);
    expect(rotated.token,'access-rotated');expect(session.generation,generation);
    expect(r.fingerprint,isNull);expect(r.sourcePeriods,isEmpty);
    expect(directory.isCurrentTimetableTermCopy(school,selected.first,selected.last,r),isFalse);
  });

  test('copy target discovery excludes source and requires current exact original source metadata',()async{
    final selected=await select();
    final choices=await directory.timetableCopyTargets(school,selected.first,cancel:CancelToken());
    expect(choices.map((term)=>term.label),['Target term']);
    expect(api.requests.where((r)=>r.path==_path),isEmpty);
    terms=[{..._source,'label':'Changed source'},_target];
    await expectLater(directory.timetableCopyTargets(school,selected.first,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.where((r)=>r.path==_path),isEmpty);
  });
  Future<void> tap(WidgetTester tester,String label,String expected,{double step=140})async{
    final target=find.text(label);
    if(target.hitTestable().evaluate().isEmpty){
      if(target.evaluate().length==1){await tester.ensureVisible(target);await tester.pump();}
      else{await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first);await tester.pump();}
    }
    expect(target.hitTestable(),findsOneWidget);
    await tester.runAsync(()async{await tester.tap(target.hitTestable());});
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(find.text(expected).evaluate().isNotEmpty){break;}
    }
    expect(find.text(expected),findsOneWidget);
  }
  Future<void> openSource(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tap(tester,'Oak Grove','Read school timetable');
    await tap(tester,'Read school timetable','Choose timetable academic year');
    await tap(tester,'Choose timetable academic year','Year One');
    await tap(tester,'Year One','Grade One');
    await tap(tester,'Grade One','Source term');
    await tap(tester,'Source term','MATH1 · Mathematics');
    expect(api.requests.where((r)=>r.path==_path),isEmpty);
  }
  Future<void> selectTarget(WidgetTester tester)async{
    await openSource(tester);
    await tap(tester,'Review copy to another term','Load same-class target terms');
    expect(api.requests.where((r)=>r.path==_path),isEmpty);
    await tap(tester,'Load same-class target terms','Target term');
    expect(find.text('Source term'),findsNothing);
    await tap(tester,'Target term','Check exact source and target copy evidence');
    expect(api.requests.where((r)=>r.path==_path),isEmpty);
  }
  testWidgets('exact selected source and distinct target review is GET-only, recorded other periods not full schedule',(tester)async{
    body={...basis(),'alreadyRecorded':true,'targetContainsOtherPeriods':true};
    await selectTarget(tester);
    await tap(tester,'Check exact source and target copy evidence','Reviewed source periods: 1');
    expect(find.text('The exact reviewed copy is recorded; other target periods are also recorded. This is not a complete target timetable.'),findsOneWidget);
    expect(find.text('a'*64),findsNothing);
    expect(api.requests.where((r)=>r.path==_path),hasLength(1));
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
    await tap(tester,'Back to recorded timetable','Recorded weekly timetable',step:-140);
    expect(find.text('Reviewed source periods: 1'),findsNothing);
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);expect(tester.takeException(),isNull);
  });
  testWidgets('late dual grant loss suppresses native review without any copy request',(tester)async{
    await selectTarget(tester);lateLoss=true;
    await tap(tester,'Check exact source and target copy evidence','The exact selected terms, stored source periods, target evidence or current authority could not be verified. No copy request was sent.');
    expect(find.text('Reviewed source periods: 1'),findsNothing);
    expect(api.requests.where((r)=>r.path==_path),hasLength(1));
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);expect(tester.takeException(),isNull);
  });
  testWidgets('raw suspend/resume drops selected copy pane and returns fresh scoped catalogue',(tester)async{
    await selectTarget(tester);
    await tap(tester,'Check exact source and target copy evidence','Reviewed source periods: 1');
    final epoch=session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch,revalidate:false);
    for(var i=0;i<100&&find.text('Choose timetable year').evaluate().isEmpty;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
    }
    expect(find.text('Choose timetable year'),findsOneWidget);
    expect(find.text('Reviewed source periods: 1'),findsNothing);
    expect(find.text('Load same-class target terms'),findsNothing);
    expect(api.requests.where((r)=>r.path==_path),hasLength(1));
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);expect(tester.takeException(),isNull);
  });
  testWidgets('same-generation token refresh drops parent copy route and reopens fresh catalogue',(tester)async{
    await selectTarget(tester);
    await tap(tester,'Check exact source and target copy evidence','Reviewed source periods: 1');
    final lease=await session.access(),generation=session.generation;expectedBearer='Bearer access-rotated';
    final rotated=await session.access(rejected:lease);
    expect(rotated.token,'access-rotated');expect(session.generation,generation);
    for(var i=0;i<100&&find.text('Choose timetable year').evaluate().isEmpty;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
    }
    expect(find.text('Choose timetable year'),findsOneWidget);
    expect(find.text('Reviewed source periods: 1'),findsNothing);
    expect(api.requests.where((r)=>r.path==_path),hasLength(1));
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);expect(tester.takeException(),isNull);
  });
}
