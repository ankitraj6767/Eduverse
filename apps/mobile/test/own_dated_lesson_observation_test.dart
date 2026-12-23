import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,AppLifecycleState;
import 'assigned_classes_test.dart' show firstAssignment,membershipPath,myClassesPath,staffMember;
import 'assigned_timetable_test.dart' show earlyTerm,firstTable,termsPath,mathematics;
import 'workspace_directory_test.dart' show DirectoryAdapter,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _day='2028-02-28',_period='29c75a92-959c-4f9b-ac30-000000000001';
const _snapshot='29c75a92-959c-4f9b-ac30-000000000009';
final _member={...staffMember,'permissions':['lesson_plans.assigned']};
final _school=SchoolMembership.fromJson(_member);
final _assigned={...firstAssignment,'attendanceAvailable':false,'canMarkAttendance':false};
final _weekly=firstTable.replaceFirst('/timetable','/my-regular-timetable');
final _dated='$_weekly/day',_today='$_dated/today';
final _lesson='$firstTable/$_period/lesson-plans/$_day';
final _context='$_lesson/context';
final _row={'id':_period,'subjectCode':mathematics['subjectCode'],'subjectLabel':'Mathematics',
  'weekday':1,'startsAt':'09:00','endsAt':'09:45'};
Map<String,Object?> _dayBody(Map<String,Object?> row)=>{'schoolId':schoolId,
  'yearId':_assigned['yearId'],'classId':_assigned['classId'],'termId':earlyTerm['id'],
  'termStartsOn':earlyTerm['startsOn'],'termEndsOn':earlyTerm['endsOn'],
  'on':_day,'regularPeriods':[row]};
final _baseContext={'lessonOn':_day,'startsAt':'09:00','endsAt':'09:45','timezone':'Asia/Kolkata',
  'schoolToday':_day,'classLabel':_assigned['label'],'subjectLabel':'Mathematics','closed':false,'canDraft':true};
const _basePlan={'snapshotId':_snapshot,'revision':1,'lessonOn':_day,'plannedTimezone':'Asia/Kolkata',
  'objective':'Synthetic lesson objective','activities':['Synthetic recorded activity'],'wrapUp':'Synthetic closing'};

void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter adapter;
  late DateTime clock;
  late Map<String,Object?> row,context,plan;
  late bool allowed,assigned,lateRoleLoss,latePeriodChange,lateContextChange,marker,missing,rotate;
  setUp(()async{
    clock=now;row={..._row};context={..._baseContext};plan={..._basePlan};
    allowed=true;assigned=true;lateRoleLoss=false;latePeriodChange=false;lateContextChange=false;
    marker=true;missing=false;rotate=false;
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),
      MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    directory=SchoolDirectory(dio,session);
    adapter=DirectoryAdapter((r){
      expect(r.method,'GET');expect(r.followRedirects,isFalse);
      if(r.path==membershipPath) return (200,[allowed?_member:{..._member,'permissions':<String>[]}]);
      if(r.path==myClassesPath) return (200,[if(assigned)_assigned]);
      if(r.path==termsPath) return (200,[earlyTerm]);
      if(r.path==_weekly) {
        final body=_dayBody(row)..remove('on')..remove('regularPeriods');
        return (200,{...body,'periods':[row]});
      }
      if(r.path==_dated||r.path==_today){
        expect(r.queryParameters,r.path==_today?isEmpty:equals({'on':_day}));
        return (200,_dayBody(row));
      }
      if(r.path==_context||r.path==_lesson) {
        expect(r.queryParameters,{'originalAssignmentOnly':'true'});
        expect(r.headers['Authorization'],'Bearer access-initial');
        if(r.path==_context)return (200,context);
        if(lateRoleLoss)allowed=false;
        if(latePeriodChange)row={..._row,'startsAt':'08:00'};
        if(lateContextChange)context={..._baseContext,'closed':true};
        if(rotate)clock=now.add(const Duration(seconds:280));
        return missing?(404,{'status':404}):(200,plan);
      }
      throw StateError('Unexpected query, discovery or write');
    });
    dio.httpClientAdapter=adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control','no-store');
      if(r.requestOptions.path==_context&&marker) {
        r.headers.set('X-Eduverse-Lesson-Write-Scope','original-v1');
      }
      if(r.requestOptions.path==_lesson&&r.statusCode==404) {
        r.headers.set('Content-Type','application/problem+json');
      }
      h.next(r);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<({AssignedClass assigned,AssignedTimetableTerm term,OwnTeacherDatedPeriodChoice choice})> select({bool today=true})async{
    final a=(await directory.myClasses(_school)).single;
    final t=(await directory.assignedTimetableTerms(_school,a)).single;
    final page=await directory.currentOwnTeacherDatedPeriodChoices(_school,a,t,today?null:_day,cancel:CancelToken());
    expect(page.on,_day);
    return (assigned:a,term:t,choice:page.choices.single);
  }
  Future<OwnDatedLessonObservation> read(({AssignedClass assigned,AssignedTimetableTerm term,OwnTeacherDatedPeriodChoice choice}) value)=>
    directory.readOwnDatedLesson(_school,value.assigned,value.term,value.choice,cancel:CancelToken());
  int calls(String path)=>adapter.requests.where((r)=>r.path==path).length;

  test('Today exact known choice uses explicit returned date for own-row proof and original stable context',()async{
    final selected=await select();
    expect(calls(_today),1);expect(calls(_context),0);expect(calls(_lesson),0);
    final result=await read(selected);
    expect(result.on,_day);expect(result.plan?.objective,_basePlan['objective']);
    expect(result.plan?.activities,['Synthetic recorded activity']);expect(result.closed,isFalse);
    expect(calls(_today),1);expect(calls(_dated),2);expect(calls(_context),2);expect(calls(_lesson),1);
    expect(adapter.requests.where((r)=>r.path==firstTable||r.path.contains('/curriculum-objectives')||r.method!='GET'),isEmpty);
  });
  test('stable authorized absence and historical closed plan are distinct from unavailable',()async{
    final selected=await select(today:false);
    context={..._baseContext,'closed':true,'canDraft':false};
    expect((await read(selected)).closed,isTrue);
    missing=true;
    expect((await read(selected)).plan,isNull);
    marker=false;
    await expectLater(read(selected),throwsA(isA<DirectoryFailure>()));
  });
  test('late role, assignment, exact own row, context or bearer drift never discloses content',()async{
    final selected=await select();
    allowed=false;
    await expectLater(read(selected),throwsA(isA<DirectoryFailure>()));expect(calls(_lesson),0);
    allowed=true;assigned=false;
    await expectLater(read(selected),throwsA(isA<DirectoryFailure>()));expect(calls(_lesson),0);
    assigned=true;row={..._row,'subjectLabel':'Changed subject'};
    await expectLater(read(selected),throwsA(isA<DirectoryFailure>()));expect(calls(_lesson),0);
    row={..._row};lateRoleLoss=true;
    await expectLater(read(selected),throwsA(isA<DirectoryFailure>()));
    allowed=true;lateRoleLoss=false;latePeriodChange=true;
    await expectLater(read(selected),throwsA(isA<DirectoryFailure>()));
    row={..._row};latePeriodChange=false;lateContextChange=true;
    await expectLater(read(selected),throwsA(isA<DirectoryFailure>()));
    context={..._baseContext};lateContextChange=false;rotate=true;
    await expectLater(read(selected),throwsA(isA<DirectoryFailure>()));
    expect(calls(_lesson),4);
    final epoch=session.suspendProtectedReads();await session.resumeProtectedReads(epoch,revalidate:false);
    expect(directory.canReadOwnDatedLesson(_school,selected.assigned,selected.term,selected.choice),isFalse);
    await expectLater(read(selected),throwsA(isA<DirectoryFailure>()));expect(calls(_lesson),4);
  });
  test('malformed context, lesson and marker are not an original observation',()async{
    final selected=await select();
    marker=false;
    await expectLater(read(selected),throwsA(isA<DirectoryFailure>()));expect(calls(_lesson),0);
    marker=true;context={..._baseContext,'subjectLabel':'Wrong subject'};
    await expectLater(read(selected),throwsA(isA<DirectoryFailure>()));expect(calls(_lesson),0);
    context={..._baseContext};plan={..._basePlan,'teacherSubject':'private'};
    await expectLater(read(selected),throwsA(isA<DirectoryFailure>()));
    plan={..._basePlan,'revision':0};
    await expectLater(read(selected),throwsA(isA<DirectoryFailure>()));
  });
  testWidgets('teacher Today opens explicit original lesson observation then clears on return and relock',(tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    Future<void> tap(String label,String expected,{double step=140,bool scrollExpected=false})async{
      final target=find.text(label);
      if(target.hitTestable().evaluate().isEmpty){
        await tester.scrollUntilVisible(target.hitTestable(),step,scrollable:find.byType(Scrollable).first);
        await tester.pump();
      }
      expect(target.hitTestable(),findsOneWidget);
      await tester.runAsync(()async{await tester.tap(target.hitTestable());});
      for(var i=0;i<100;i++){
        await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
        await tester.pump(const Duration(milliseconds:10));
        if(find.text(expected).evaluate().isNotEmpty) {
          break;
        }
      }
      if(scrollExpected&&find.text(expected).hitTestable().evaluate().isEmpty){
        await tester.scrollUntilVisible(find.text(expected).hitTestable(),step,
          scrollable:find.byType(Scrollable).first,maxScrolls:20);
        await tester.pump();
      }
      expect(scrollExpected?find.text(expected).hitTestable():find.text(expected),findsOneWidget);
    }
    await tap('Oak Grove','My classes');
    await tap('My classes','My assigned Grade One');
    await tap('My assigned Grade One','Weekly timetable');
    await tap('Weekly timetable','My regular periods: Early term');
    await tap('My regular periods: Early term','Check my recorded regular periods on a date');
    await tap('Check my recorded regular periods on a date','Check my recorded regular periods today');
    // Prove the exact returned server date, then separately scroll to and
    // activate the lazily materialized original lesson button.
    await tap('Check my recorded regular periods today','School today at check: $_day',scrollExpected:true);
    expect(calls(_today),1);expect(calls(_dated),0);expect(calls(_lesson),0);
    await tap('Open original lesson observation for this date','Check original lesson record only');
    expect(calls(_lesson),0);
    expect(find.text(_period),findsNothing);
    await tap('Check original lesson record only','Synthetic lesson objective');
    expect(calls(_lesson),1);expect(calls(_dated),2);
    expect(find.text('Synthetic recorded activity'),findsOneWidget);
    expect(find.text('Review original assigned draft authority'),findsNothing);
    await tap('Return to own date selection','Check my recorded regular periods today',step:-140);
    expect(find.text('Synthetic lesson objective'),findsNothing);expect(calls(_today),1);
    // Prove the exact returned server date, then separately scroll to and
    // activate the lazily materialized original lesson button.
    await tap('Check my recorded regular periods today','School today at check: $_day',scrollExpected:true);
    await tap('Open original lesson observation for this date','Check original lesson record only');
    await tap('Check original lesson record only','Synthetic lesson objective');
    expect(calls(_today),2);expect(calls(_lesson),2);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);
    expect(find.text('Synthetic lesson objective'),findsNothing);
    expect(calls(_lesson),2);
  });
}
