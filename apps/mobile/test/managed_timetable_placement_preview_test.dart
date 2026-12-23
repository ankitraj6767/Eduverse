import 'dart:async';
import 'dart:ui' show AppLifecycleState;
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable, TextField;
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstYear, firstClass, firstId, yearsPath, firstClassesPath;
import 'assigned_timetable_test.dart' show firstTermId, termsPath, firstTable;
import 'workspace_directory_test.dart' show DirectoryAdapter, allowedSchool, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

final _manager = {...allowedSchool,'permissions':['academics.read','academics.manage']};
const _term = {'id':firstTermId,'label':'Term one','startsOn':'2028-02-29','endsOn':'2028-03-07'};
const _subjectId = '54caec5b-72c1-4249-b03a-890a4c9ba566';
const _subjectPath = '$yearsPath/$firstId/subjects';
const _preview = '$firstTable/placement-preview';
const _subject = {'id':_subjectId,'code':'MATH1','label':'Mathematics'};
Map<String,Object?> _result(String state) => {'schoolId':schoolId,'yearId':firstId,
  'classId':firstClass['id'],'termId':firstTermId,'observation':state};

void main() {
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter adapter;
  final school=SchoolMembership.fromJson(_manager);
  late Object? result;
  late Object? termRows;
  late Object? subjectRows;
  late bool allow;
  Completer<(int,Object?)>? held;
  Completer<void>? started;
  String? fault;
  setUp(() async {
    session=WorkspaceSession(FakeAuth(),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    directory=SchoolDirectory(dio,session);
    result=_result('NO_RECORDED_CLASH');
    termRows=[_term]; subjectRows=[_subject];
    allow=true; held=null; started=null; fault=null;
    adapter=DirectoryAdapter((r) {
      if(r.path==_preview) {
        expect(r.method,'POST');
        expect(r.data,{'subjectId':_subjectId,'weekday':2,'startsAt':'09:00',
          'endsAt':'09:45','room':'R-12','teacherSubject':null});
        expect(r.queryParameters,isEmpty);
        expect(r.headers['Authorization'],'Bearer access-initial');
        expect(r.followRedirects,isFalse);
        if(held!=null) {
          started?.complete();
          return held!.future;
        }
        return (200,result);
      }
      return switch(r.path) {
        '/api/v1/me/schools'=>(200,[allow?_manager:{..._manager,'permissions':['academics.read']}]),
        yearsPath=>(200,[firstYear]),
        firstClassesPath=>(200,[firstClass]),
        termsPath=>(200,termRows),
        _subjectPath=>(200,subjectRows),
        firstTable=>(200,[]),
        _=>(404,null),
      };
    });
    dio.httpClientAdapter=adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler) {
      response.headers.set('Cache-Control','no-store');
      if(response.requestOptions.path==_preview) {
        switch(fault) {
          case 'age': response.headers.set('Age','10'); break;
          case 'encoding': response.headers.set('Content-Encoding','br'); break;
          case 'length': response.headers.set('Content-Length','2'); break;
          case 'cache': response.headers.set('Cache-Control',['no-store','no-store']); break;
        }
      }
      handler.next(response);
    }));
    await session.restore();
    await session.signIn();
  });
  tearDown(() { session.dispose(); dio.close(force:true); });
  Future<({ManagedTimetableTerm term,ManagedPlacementSubject subject})> select() async {
    final year=(await directory.managedTimetableYears(school,cancel:CancelToken())).single;
    final course=(await directory.managedTimetableClasses(school,year,cancel:CancelToken())).single;
    final term=(await directory.managedTimetableTerms(school,year,course,cancel:CancelToken())).single;
    expect(adapter.requests.where((r)=>r.path==_preview),isEmpty);
    final subject=(await directory.managedPlacementSubjects(school,term,cancel:CancelToken())).single;
    return (term:term,subject:subject);
  }
  ManagedPlacementProposal proposal(ManagedTimetableTerm term,ManagedPlacementSubject subject) =>
    ManagedPlacementProposal.review(term,subject,2,'09:00','09:45','R-12')!;
  Future<ManagedPlacementObservation> check(ManagedTimetableTerm term,ManagedPlacementSubject subject) =>
    directory.checkManagedPlacement(school,term,proposal(term,subject),cancel:CancelToken());
  int posts()=>adapter.requests.where((r)=>r.path==_preview).length;

  test('exact read-only proposal, both observations, no schedule or teacher discovery',() async {
    final picked=await select();
    expect(await check(picked.term,picked.subject),ManagedPlacementObservation.noRecordedClash);
    result=_result('CLASH');
    expect(await check(picked.term,picked.subject),ManagedPlacementObservation.clash);
    expect(posts(),2);
    expect(adapter.requests.where((r)=>r.method!='GET').every((r)=>r.path==_preview),isTrue);
    expect(adapter.requests.where((r)=>r.path==firstTable || r.path.endsWith('/staff')),isEmpty);
  });

  test('strict local wall clocks, term recurrence, room and token-bound known subject',() async {
    termRows=[{..._term,'endsOn':'2028-02-29'}];
    final picked=await select();
    final term=picked.term, subject=picked.subject;
    expect(ManagedPlacementProposal.review(term,subject,1,'09:00','09:45',''),isNull);
    expect(ManagedPlacementProposal.review(term,subject,2,'9:00','09:45',''),isNull);
    expect(ManagedPlacementProposal.review(term,subject,2,'10:00','09:45',''),isNull);
    expect(ManagedPlacementProposal.review(term,subject,2,'09:00','09:45',' R '),isNull);
    expect(ManagedPlacementProposal.review(term,subject,2,'09:00','09:45','R\u0000'),isNull);
    final other=await select();
    expect(ManagedPlacementProposal.review(other.term,subject,2,'09:00','09:45',''),isNull);
    expect(posts(),0);
  });

  test('fresh exact term and subject proof before send; changed evidence fails closed',() async {
    final picked=await select();
    termRows=[{..._term,'label':'Changed term'}];
    await expectLater(check(picked.term,picked.subject),failure(DirectoryFailureKind.forbidden));
    termRows=[_term]; subjectRows=[{..._subject,'label':'Changed subject'}];
    await expectLater(check(picked.term,picked.subject),failure(DirectoryFailureKind.forbidden));
    subjectRows=[_subject]; allow=false;
    await expectLater(check(picked.term,picked.subject),failure(DirectoryFailureKind.forbidden));
    expect(posts(),0);
  });

  test('foreign or surplus result and malformed private headers never become observations',() async {
    final picked=await select();
    for(final bad in [
      {..._result('CLASH'),'schoolId':firstId},
      {..._result('CLASH'),'teacher':'unknown'},
      _result('AVAILABLE'),
    ]) {
      result=bad;
      await expectLater(check(picked.term,picked.subject),failure(DirectoryFailureKind.invalidResponse));
    }
    result=_result('CLASH');
    for(final value in ['age','encoding','length','cache']) {
      fault=value;
      await expectLater(check(picked.term,picked.subject),failure(DirectoryFailureKind.invalidResponse));
    }
  });

  test('late scope loss withholds result and relock invalidates selection',() async {
    final picked=await select();
    held=Completer<(int,Object?)>(); started=Completer<void>();
    final pending=expectLater(check(picked.term,picked.subject),failure(DirectoryFailureKind.forbidden));
    await started!.future;
    allow=false;
    held!.complete((200,_result('CLASH')));
    await pending;
    allow=true; held=null;
    session.suspendProtectedReads();
    await expectLater(check(picked.term,picked.subject),throwsA(isA<DirectoryFailure>()));
    expect(posts(),1);
  });

  testWidgets('known term preview entry is explicit, editable read-only observation and relock', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ], child: const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    Future<Finder> visible(Finder target, {double step=140}) async {
      if(target.hitTestable().evaluate().isEmpty) {
        await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first);
        await tester.pump();
      }
      expect(target.hitTestable(),findsOneWidget);
      return target.hitTestable();
    }
    Future<void> tap(String label, String expected, {String? expectedPath}) async {
      final prior = expectedPath == null ? 0 : adapter.requests.where((r) => r.path == expectedPath).length;
      final target=await visible(find.text(label));
      await tester.runAsync(() async { await tester.tap(target); });
      for(var i=0;i<100;i++) {
        await tester.runAsync(() async { await Future<void>.delayed(const Duration(milliseconds:10)); });
        await tester.pump(const Duration(milliseconds:10));
        if(find.text(expected).evaluate().isNotEmpty) {
          break;
        }
      }
      expect(find.text(expected), findsOneWidget,
        reason: 'Exact request paths: ${adapter.requests.map((r) => r.path).join(', ')}');
      if (expectedPath != null) {
        expect(adapter.requests.where((r) => r.path == expectedPath), hasLength(prior + 1));
      }
    }
    await tap('Oak Grove','Read school timetable');
    await tap('Read school timetable','Choose timetable academic year');
    await tap('Choose timetable academic year','Year One',expectedPath:yearsPath);
    await tap('Year One','Grade One',expectedPath:firstClassesPath);
    await tap('Grade One','Term one',expectedPath:termsPath);
    await tap('Term one','Check proposed weekly placement',expectedPath:firstTable);
    expect(posts(),0);
    expect(adapter.requests.where((r)=>r.path==_subjectPath),isEmpty);
    await tap('Check proposed weekly placement','Load subjects in this selected year');
    expect(find.textContaining('Year One · Grade One · Section A · Term one'),findsOneWidget);
    expect(adapter.requests.where((r)=>r.path==_subjectPath),isEmpty);
    await tap('Load subjects in this selected year','MATH1 · Mathematics',expectedPath:_subjectPath);
    expect(posts(),0);
    await tap('MATH1 · Mathematics','No weekday selected');
    await tap('Tuesday','Selected weekday: Tuesday');
    Future<void> enter(String label,String value,{double step=140}) async {
      final field=find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText==label);
      await tester.enterText(await visible(field,step:step),value);
      await tester.pump();
    }
    await enter('Start school-local time','09:00');
    await enter('End school-local time','09:45');
    await enter('Room (optional)','R-12');
    expect(posts(),0);
    const noClash='No recorded clash was found at this check. This is not an availability guarantee or reservation.';
    await tap('Check exact proposed placement',noClash,expectedPath:_preview);
    expect(posts(),1);
    expect(adapter.requests.where((r)=>r.method!='GET').every((r)=>r.path==_preview),isTrue);
    expect(adapter.requests.where((r)=>r.path.endsWith('/staff')),isEmpty);
    // Edit an input; the exact prior observation is no longer applicable.
    await enter('Room (optional)','R-13',step:-140);
    expect(find.text(noClash),findsNothing);
    expect(posts(),1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);
    expect(find.text('Subject: MATH1 · Mathematics'),findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Oak Grove'),findsOneWidget);
    expect(posts(),1);
  });

}
