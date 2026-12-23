import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState, Scrollable;

import 'my_children_test.dart' show activeMember, membershipPath;
import 'class_roster_test.dart' show studentAt;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _base='/api/v1/schools/$schoolId';
const _students='$_base/students';
const _years='$_base/academic-years';
const _cap='$_base/academic-rollover/capabilities';
const _grants=['academic_rollover.preview','academic_rollover.apply',
  'academics.manage','academics.read','students.read'];
final _member={...activeMember,'permissions':_grants};
String _id(int n)=>'01faf405-46c1-4d93-835f-${n.toString().padLeft(12,'0')}';
String _classes(int year)=>'$_years/${_id(year)}/classes';
const _labels=('2026–27','2027–28');
const _dates=(('2026-06-01','2027-05-31'),('2027-06-01','2028-05-31'));
const _classLabels=('Grade Seven','Grade Eight');
const _sections=('A','B');
final _student=studentAt(1);
final _placement='$_students/${_student['id']}/placements';
final _reviewPath='${_classes(1)}/${_id(11)}/rollover-review/students/${_student['id']}';
final _apply='$_reviewPath/apply';
final _recordedPath='${_classes(1)}/${_id(11)}/rollover-preview/students/${_student['id']}';
final _fingerprint=List.filled(64,'d').join();
const _entry='Review exact single-learner apply';
const _check='Check exact apply review';
const _confirm='Confirm this exact learner rollover';
Map<String,Object?> _year(int year)=>{'id':_id(year),'label':year==1?_labels.$1:_labels.$2,
  'startsOn':year==1?_dates.$1.$1:_dates.$2.$1,'endsOn':year==1?_dates.$1.$2:_dates.$2.$2};
Map<String,Object?> _course(int year)=>{'id':_id(year+10),'yearId':_id(year),
  'label':year==1?_classLabels.$1:_classLabels.$2,'section':year==1?_sections.$1:_sections.$2};
Map<String,Object?> _offering(int year)=>{'yearId':_year(year)['id'],'yearLabel':_year(year)['label'],
  'startsOn':_year(year)['startsOn'],'endsOn':_year(year)['endsOn'],'classId':_course(year)['id'],
  'classLabel':_course(year)['label'],'section':_course(year)['section']};

class _Fixture {
  bool allowed=true, available=true, applied=false, existing=false, loseAfter=false;
  bool lost=false, wrong=false, wrongHistory=false, malformed=false, changeFingerprint=false;
  int status=201;
  Completer<(int,Object?)>? hold;
  Map<String,Object?> get receipt=>{'schoolId':schoolId,'studentId':_student['id'],
    'sourceYearId':_id(1),'sourceClassId':_id(11),'targetYearId':_id(2),
    'targetClassId':wrong?_id(99):_id(12),'promotedAt':'2027-05-31T10:00:00+05:30'};
  late final adapter=DirectoryAdapter((r) {
    if(r.path==membershipPath) {
      return (200,[{..._member,'permissions':[
        for(final grant in _grants) if(allowed || grant!='academic_rollover.apply') grant,
      ]}]);
    }
    if(r.path==_students) return (200,[_student]);
    if(r.path==_placement) {
      return (200,[
        if(applied || existing) {..._offering(2), if(wrongHistory) 'classId':_id(99)},_offering(1),
      ]);
    }
    if(r.path==_cap) return (200,{'enabled':true});
    if(r.path==_years) return (200,[_year(1),_year(2)]);
    if(r.path==_classes(1)) return (200,[_course(1)]);
    if(r.path==_classes(2)) return (200,[_course(2)]);
    if(r.path==_reviewPath){
      expect(r.method,'GET');
      expect(r.queryParameters,{'targetYearId':_id(2),'targetClassId':_id(12)});
      return (200,{'fingerprint':changeFingerprint?List.filled(64,'e').join():_fingerprint,
        'schoolDay':'2027-05-31','schoolTimezone':'Asia/Kolkata',
        'reason':existing?'READY_EXISTING_TARGET_PLACEMENT':'READY_NEW_PLACEMENT',
        'applyAvailable':available,if(malformed)'learner':'hidden'});
    }
    if(r.path==_recordedPath){
      expect(r.method,'GET');
      expect(r.queryParameters,{'targetYearId':_id(2),'targetClassId':_id(12)});
      return (200,{'reason':applied?'ALREADY_PROMOTED':'READY_NEW_PLACEMENT',
        'canUseManualPromotion':true,'snapshot':_fingerprint});
    }
    if(r.path==_apply && r.method=='POST'){
      final data=r.data;
      final body=data is String?jsonDecode(data):data;
      expect(body,{'targetYearId':_id(2),'targetClassId':_id(12),
        'fingerprint':_fingerprint,'confirmed':true});
      expect(r.queryParameters,isEmpty);
      applied=true;
      if(loseAfter) allowed=false;
      if(hold!=null) return hold!.future;
      return lost?(503,null):(status,receipt);
    }
    throw StateError('Unexpected discovery, cohort or write: ${r.path}');
  });
  List<RequestOptions> get posts=>adapter.requests.where((r)=>r.method=='POST').toList();
}

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late _Fixture fixture;
  final school=SchoolMembership.fromJson(_member);
  setUp((){
    fixture=_Fixture();
    session=WorkspaceSession(FakeAuth(),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'))..httpClientAdapter=fixture.adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control','no-store');handler.next(response);
    }));
    directory=SchoolDirectory(dio,session);
  });
  tearDown(() { dio.close(force:true); session.dispose(); });
  Future<void> login()async{await session.restore();await session.signIn();}
  Future<({StudentPlacement placement,RolloverSelection selection})> basis() async {
    final known=(await directory.students(school)).students.single.placement!;
    final placement=(await directory.studentPlacements(school,known))
        .where((row)=>row.yearLabel==_labels.$1).single;
    final source=await directory.openLearnerRolloverSource(school,placement,cancel:CancelToken());
    final targetYear=(await directory.rolloverYears(school,source:source)).single;
    final target=(await directory.rolloverClasses(school,targetYear)).single;
    return (placement:placement,selection:RolloverSelection.review(source,target)!);
  }
  Future<ReviewedLearnerRolloverApply> prepare(
    ({StudentPlacement placement,RolloverSelection selection}) selected,
  )=>directory.prepareReviewedLearnerRolloverApply(school,selected.placement,
      selected.selection,cancel:CancelToken());
  Future<ReviewedLearnerRolloverOutcome> send(ReviewedLearnerRolloverApply review)=>
      directory.applyReviewedLearnerRollover(school,review,cancel:CancelToken());
  Future<void> tap(WidgetTester tester,String label,{bool settle=true})async{
    final target=find.text(label).hitTestable();
    await tester.scrollUntilVisible(target,155,maxScrolls:100,scrollable:find.byType(Scrollable).first);
    await tester.tap(target);
    if(settle)await tester.pumpAndSettle();
  }
  Future<void> open(WidgetTester tester)async{
    await login();
    await tester.pumpWidget(ProviderScope(
      overrides:[workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
      child:const EduverseApp(initialLocation:'/workspace'),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oak Grove'));
    await tester.pumpAndSettle();
    await tap(tester,'Student directory');
    await tap(tester,_student['displayName']!);
    await tap(tester,'Review rollover for this placement');
    await tap(tester,_labels.$2);
    await tap(tester,'Grade Eight · Section B');
  }

  for(final existing in [false,true]){
    test('exact new or existing target $existing: one confirmed 201 and historical readback',()async{
      fixture.existing=existing;
      await login();
      final selected=await basis();
      final start=fixture.adapter.requests.length;
      final review=await prepare(selected);
      expect(review.targetAlreadyRecorded,existing);
      expect(review.schoolDay,DateTime.utc(2027,5,31));
      expect(review.timezone,'Asia/Kolkata');
      expect(fixture.posts,isEmpty);
      expect(await send(review),ReviewedLearnerRolloverOutcome.recorded);
      expect(review.schoolDay,isNull);
      expect(fixture.posts,hasLength(1));
      expect(await send(review),ReviewedLearnerRolloverOutcome.notSent);
      expect(fixture.posts,hasLength(1));
      expect(fixture.adapter.requests.skip(start).where((r)=>r.path==_reviewPath),hasLength(2));
      expect(fixture.adapter.requests.skip(start).where((r)=>r.path==_placement),hasLength(1));
      expect(fixture.adapter.requests.skip(start).where((r)=>r.path==_students),isEmpty);
      await expectLater(prepare(selected),throwsA(isA<DirectoryFailure>()));
    });
  }

  test('false, malformed, lost current apply grant and changed fingerprint deny before POST',()async{
    await login();
    final selected=await basis();
    fixture.available=false;
    await expectLater(prepare(selected),throwsA(isA<DirectoryFailure>()));
    fixture.available=true;fixture.malformed=true;
    await expectLater(prepare(selected),throwsA(isA<DirectoryFailure>()));
    fixture.malformed=false;fixture.allowed=false;
    await expectLater(prepare(selected),throwsA(isA<DirectoryFailure>()));
    fixture.allowed=true;
    final review=await prepare(selected);
    fixture.changeFingerprint=true;
    expect(await send(review),ReviewedLearnerRolloverOutcome.notSent);
    expect(fixture.posts,isEmpty);
  });

  for(final fault in ['lost','200','wrong-receipt','wrong-history','late-role']){
    test('uncertain $fault never resends or claims exact record',()async{
      await login();
      final selected=await basis();
      final review=await prepare(selected);
      switch(fault){
        case 'lost':fixture.lost=true;
        case '200':fixture.status=200;
        case 'wrong-receipt':fixture.wrong=true;
        case 'wrong-history':fixture.wrongHistory=true;
        case 'late-role':fixture.loseAfter=true;
      }
      expect(await send(review),ReviewedLearnerRolloverOutcome.uncertain);
      expect(fixture.posts,hasLength(1));
      fixture.allowed=true;
      expect(await send(review),ReviewedLearnerRolloverOutcome.notSent);
      await expectLater(prepare(selected),throwsA(isA<DirectoryFailure>()));
      expect(fixture.posts,hasLength(1));
    });
  }

  test('same account foreground relock preserves opaque attempted learner/source fence',()async{
    await login();
    final selected=await basis();
    final review=await prepare(selected);
    fixture.lost=true;
    expect(await send(review),ReviewedLearnerRolloverOutcome.uncertain);
    final epoch=session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch,revalidate:false);
    final fresh=await basis();
    await expectLater(prepare(fresh),throwsA(isA<DirectoryFailure>()));
    expect(fixture.posts,hasLength(1));
  });

  testWidgets('separate explicit exact preparation and confirm; no cohort or fingerprint display',(tester)async{
    fixture.lost=true;
    await open(tester);
    expect(fixture.posts,isEmpty);
    await tap(tester,_entry);
    await tap(tester,_check);
    expect(fixture.posts,isEmpty);
    expect(find.textContaining('Known learner:'),findsOneWidget);
    expect(find.text(_fingerprint),findsNothing);
    await tap(tester,_confirm);
    expect(find.textContaining('The promotion could not be confirmed.'),findsOneWidget);
    expect(find.text(_confirm),findsNothing);
    expect(find.textContaining('Known learner:'),findsNothing);
    expect(fixture.posts,hasLength(1));
    expect(fixture.adapter.requests.where((r)=>r.path.contains('/rollover-preview')),isEmpty);
    await tap(tester,'Check matching recorded promotion only');
    expect(find.textContaining('A matching recorded promotion to this exact target was observed.'),findsOneWidget);
    expect(fixture.adapter.requests.where((r)=>r.path==_recordedPath),hasLength(1));
    expect(fixture.posts,hasLength(1));
    expect(find.text(_confirm),findsNothing);
    expect(tester.takeException(),isNull);
  });

  testWidgets('lock discards private review and pending response; no automatic resend',(tester)async{
    fixture.hold=Completer<(int,Object?)>();
    await open(tester);
    await tap(tester,_entry);
    await tap(tester,_check);
    await tap(tester,_confirm,settle:false);
    for(var i=0;i<40 && fixture.posts.isEmpty;i++){
      await tester.pump(const Duration(milliseconds:25));
    }
    final request=fixture.posts.single;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(request.cancelToken?.isCancelled,isTrue);
    fixture.hold!.complete((201,fixture.receipt));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.textContaining('Known learner:'),findsNothing);
    expect(find.textContaining('Exact single-learner promotion recorded'),findsNothing);
    expect(fixture.posts,hasLength(1));
    expect(tester.takeException(),isNull);
  });
}
