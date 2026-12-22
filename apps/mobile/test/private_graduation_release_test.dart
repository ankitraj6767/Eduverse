import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable;

import 'academic_browse_test.dart' show firstId;
import 'class_roster_test.dart' show firstClassId, member, studentAt;
import 'my_children_test.dart' show membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _staffGrant = 'graduation.read';
const _students = '/api/v1/schools/$schoolId/students';
const _cap = '/api/v1/schools/$schoolId/graduation/capabilities';
final _first = studentAt(1);
final _second = studentAt(2);
final _placement = '$_students/${_first['id']}/placements';
final _graduation = '$_students/${_first['id']}/graduation';
final _otherGraduation = '$_students/${_second['id']}/graduation';
const _id = '10274131-70d2-43c0-9c66-384276b91c25';
const _grants = ['academics.read', 'students.read', _staffGrant];
final _member = {...member, 'permissions': _grants};
const _place = {
  'yearId': firstId,
  'yearLabel': 'Current placement',
  'startsOn': '2028-01-01',
  'endsOn': '2028-12-31',
  'classId': firstClassId,
  'classLabel': 'New class',
  'section': 'North',
};
Map<String, Object?> _capability({bool allowed = true}) => {
  'canRead': allowed,
  'canDraft': true,
  'canRelease': true,
  'schoolToday': '2028-03-01',
};
Map<String, Object?> _record({bool released = true}) => {
  'id': _id,
  'academicYearId': firstId,
  'classId': firstClassId,
  'academicYearLabel': 'Original academic year',
  'classLabel': 'Original class',
  'section': 'East',
  'draftedOn': '2028-02-29',
  'releasedOn': released ? '2028-03-01' : null,
  'state': released ? 'RELEASED' : 'DRAFT',
  'revision': released ? 2 : 1,
};
(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [_member]),
  _students => (200, [_first, _second]),
  _cap => (200, _capability()),
  _ when r.path == _placement => (200, [_place]),
  _ when r.path == _graduation => (200, _record()),
  _ when r.path == _otherGraduation => (200, _record(released: false)),
  _ => (404, null),
};


final _detail='$_graduation/$_id',_actions='$_detail/actions',
    _release='$_detail/release',_cancel='$_detail/cancel';
const _releaseGrant='graduation.release';
final _manager={..._member,'permissions':[..._grants,_releaseGrant]};
final _school=SchoolMembership.fromJson(_manager);

class _Fixture{
  bool allowed=true,actionable=true,released=false,lostBefore=false,lostAfter=false,
      wrongReceipt=false,wrongDetail=false,lateGrant=false,cancelLost=false;
  String day='2028-03-01',zone='Asia/Kolkata',releaseDay='2028-03-01';
  Completer<(int,Object?)>? held;
  late final adapter=DirectoryAdapter((r){
    if(r.path==membershipPath)return(200,[allowed?_manager:_member]);
    if(r.path==_cap)return(200,{..._capability(),'canRelease':allowed,'schoolToday':day});
    if(r.path==_graduation || r.path==_detail){
      return(200,{..._record(released:released),
        if(released)'releasedOn':releaseDay,
        if(wrongDetail && released)'id':_first['id'],
      });
    }
    if(r.path==_actions) {
      return(200,{
        'canRelease':actionable && allowed && !released,
        'canCancel':!released,
        'schoolToday':actionable && allowed && !released?day:null,
        'timezone':actionable && allowed && !released?zone:null,
      });
    }
    if(r.path==_release && r.method=='POST'){
      final raw=r.data;
      expect(raw is String?jsonDecode(raw):raw,{'expectedRevision':1,
        'expectedSchoolDay':'2028-03-01','expectedTimezone':'Asia/Kolkata'});
      if(lostBefore)return(503,null);
      released=true;
      if(lateGrant)allowed=false;
      if(lostAfter)return(503,null);
      if(held!=null)return held!.future;
      return(200,{'id':wrongReceipt?_second['id']:_id,'state':'RELEASED','revision':2});
    }
    if(r.path==_cancel && r.method=='POST'){
      if(cancelLost)return(503,null);
      throw StateError('Competing cancellation must not be sent');
    }
    return _standard(r);
  });
  List<RequestOptions> get posts=>adapter.requests.where((r)=>r.method=='POST').toList();
}
void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _Fixture fixture;
  setUp((){
    fixture=_Fixture();
    session=WorkspaceSession(FakeAuth(),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'))..httpClientAdapter=fixture.adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control','no-store');handler.next(response);
    }));
    directory=SchoolDirectory(dio,session);
  });
  tearDown((){dio.close(force:true);session.dispose();});
  Future<void> login()async{await session.restore();await session.signIn();}
  Future<({StudentPlacementLink learner,StudentGraduationRecord record})> selection()async{
    final learner=(await directory.students(_school)).students.first.placement!;
    final record=(await directory.graduationForKnownStudent(_school,learner))!;
    return(learner:learner,record:record);
  }
  Future<PrivateGraduationReleaseReview> review(
      ({StudentPlacementLink learner,StudentGraduationRecord record}) selected)=>
    directory.reviewPrivateGraduationRelease(_school,selected.learner,selected.record,cancel:CancelToken());
  Future<PrivateGraduationReleaseOutcome> send(PrivateGraduationReleaseReview value)=>
    directory.releaseReviewedPrivateGraduation(_school,value,cancel:CancelToken());
  Future<void> tap(WidgetTester tester,String label,{bool settle=true})async{
    final target=find.text(label).hitTestable();
    await tester.scrollUntilVisible(target,145,maxScrolls:100,scrollable:find.byType(Scrollable).first);
    await tester.tap(target);if(settle)await tester.pumpAndSettle();
  }
  Future<void> open(WidgetTester tester)async{
    await login();
    await tester.pumpWidget(ProviderScope(
      overrides:[workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
      child:const EduverseApp(initialLocation:'/workspace'),
    ));
    await tester.pumpAndSettle();await tester.tap(find.text('Oak Grove'));await tester.pumpAndSettle();
    await tap(tester,'Student directory');await tap(tester,_first['displayName']!);
    await tap(tester,'View graduation record');
  }

  test('explicit independent review same-day zone and one release then exact recorded read',()async{
    await login();final selected=await selection();
    final value=await review(selected);
    expect(value.schoolDay,DateTime.utc(2028,3,1));expect(value.timezone,'Asia/Kolkata');
    expect(value.draftedOn,DateTime.utc(2028,2,29));expect(fixture.posts,isEmpty);
    expect(await send(value),PrivateGraduationReleaseOutcome.released);
    expect(fixture.posts.map((r)=>r.path),[_release]);
    expect(fixture.adapter.requests.last.path,_cap);
    expect(await send(value),PrivateGraduationReleaseOutcome.notSent);
    expect(fixture.posts,hasLength(1));
  });

  for(final fault in ['author','role','new-day','zone']){
    test('stale $fault no release request',()async{
      await login();final selected=await selection();final value=await review(selected);
      switch(fault){
        case 'author':fixture.actionable=false;
        case 'role':fixture.allowed=false;
        case 'new-day':fixture.day='2028-03-02';
        case 'zone':fixture.zone='Asia/Tokyo';
      }
      expect(await send(value),PrivateGraduationReleaseOutcome.notSent);
      expect(fixture.posts,isEmpty);
    });
  }

  test('native canRelease false (same author) never creates review',()async{
    await login();final selected=await selection();fixture.actionable=false;
    await expectLater(review(selected),throwsA(isA<DirectoryFailure>()));
    expect(fixture.posts,isEmpty);
  });

  for(final fault in ['lost','wrong-receipt','wrong-detail','wrong-date','late-role']){
    test('uncertain $fault never resends; manual exact status is independent',()async{
      await login();final selected=await selection();final value=await review(selected);
      switch(fault){
        case 'lost':fixture.lostAfter=true;
        case 'wrong-receipt':fixture.wrongReceipt=true;
        case 'wrong-detail':fixture.wrongDetail=true;
        case 'wrong-date':fixture.releaseDay='2028-03-02';
        case 'late-role':fixture.lateGrant=true;
      }
      expect(await send(value),PrivateGraduationReleaseOutcome.uncertain);
      expect(await send(value),PrivateGraduationReleaseOutcome.notSent);
      fixture.allowed=true;fixture.wrongDetail=false;fixture.releaseDay='2028-03-01';
      expect(await directory.checkReviewedPrivateGraduationRelease(_school,value,cancel:CancelToken()),
          PrivateGraduationReleaseOutcome.observed);
      expect(fixture.posts.map((r)=>r.path),[_release]);
    });
  }

  test('interrupted release blocks competing cancellation across same record review',()async{
    await login();final selected=await selection();final value=await review(selected);
    fixture.lostBefore=true;
    expect(await send(value),PrivateGraduationReleaseOutcome.uncertain);
    final cancel=await directory.reviewPrivateGraduationCancellation(
      _school,selected.learner,selected.record,cancel:CancelToken());
    expect(await directory.cancelReviewedPrivateGraduation(_school,cancel,cancel:CancelToken()),
        PrivateGraduationCancellation.notSent);
    expect(fixture.posts.map((r)=>r.path),[_release]);
  });

  test('interrupted cancellation blocks even preparing a competing release',()async{
    await login();final selected=await selection();
    final cancel=await directory.reviewPrivateGraduationCancellation(
      _school,selected.learner,selected.record,cancel:CancelToken());
    fixture.cancelLost=true;
    expect(await directory.cancelReviewedPrivateGraduation(_school,cancel,cancel:CancelToken()),
        PrivateGraduationCancellation.unconfirmed);
    await expectLater(review(selected),throwsA(isA<DirectoryFailure>()));
    expect(fixture.posts.map((r)=>r.path),[_cancel]);
  });

  test('same account relock does not clear opaque terminal fence',()async{
    await login();final selected=await selection();final value=await review(selected);
    fixture.lostBefore=true;
    expect(await send(value),PrivateGraduationReleaseOutcome.uncertain);
    final epoch=session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch,revalidate:false);
    final fresh=await selection();
    final cancel=await directory.reviewPrivateGraduationCancellation(
      _school,fresh.learner,fresh.record,cancel:CancelToken());
    expect(await directory.cancelReviewedPrivateGraduation(_school,cancel,cancel:CancelToken()),
        PrivateGraduationCancellation.notSent);
    await expectLater(review(fresh),throwsA(isA<DirectoryFailure>()));
    expect(fixture.posts.map((r)=>r.path),[_release]);
  });

  testWidgets('known draft explicit separate review and confirmation; lost reply only status check',(tester)async{
    fixture.lostAfter=true;await open(tester);
    await tap(tester,'Review independent release of this draft');
    await tap(tester,'Check exact release review');
    expect(fixture.posts,isEmpty);
    await tap(tester,'Confirm this private graduation release');
    expect(find.textContaining('Graduation release could not be confirmed.'),findsOneWidget);
    expect(find.text('Confirm this private graduation release'),findsNothing);
    await tap(tester,'Check exact recorded release (read-only)');
    expect(find.textContaining('The exact record is now released on the reviewed day'),findsOneWidget);
    expect(fixture.posts.map((r)=>r.path),[_release]);
    expect(tester.takeException(),isNull);
  });

  testWidgets('foreground lock cancels pending release and drops late response',(tester)async{
    fixture.held=Completer<(int,Object?)>();await open(tester);
    await tap(tester,'Review independent release of this draft');
    await tap(tester,'Check exact release review');
    await tap(tester,'Confirm this private graduation release',settle:false);
    for(var i=0;i<40 && fixture.posts.isEmpty;i++){
      await tester.pump(const Duration(milliseconds:25));
    }
    final request=fixture.posts.single;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(request.cancelToken?.isCancelled,isTrue);
    fixture.held!.complete((200,{'id':_id,'state':'RELEASED','revision':2}));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Exact private graduation release recorded.'),findsNothing);
    expect(fixture.posts.map((r)=>r.path),[_release]);
    expect(tester.takeException(),isNull);
  });
}
