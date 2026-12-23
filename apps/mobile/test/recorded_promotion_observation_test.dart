import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable, AppLifecycleState;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'my_children_test.dart' show activeMember,membershipPath;
import 'class_roster_test.dart' show studentAt;
import 'workspace_directory_test.dart' show DirectoryAdapter,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _base='/api/v1/schools/$schoolId';
const _students='$_base/students';
const _years='$_base/academic-years';
const _cap='$_base/academic-rollover/capabilities';
const _grants=['academic_rollover.preview','academics.manage','academics.read','students.read'];
final _member={...activeMember,'permissions':_grants};
String _id(int n)=>'01faf405-46c1-4d93-835f-${n.toString().padLeft(12,'0')}';
String _classes(int year)=>'$_years/${_id(year)}/classes';
const _labels=('2026–27','2027–28');
const _dates=(('2026-06-01','2027-05-31'),('2027-06-01','2028-05-31'));
const _classLabels=('Grade Seven','Grade Eight');
const _sections=('A','B');
final _student=studentAt(1);
final _placement='$_students/${_student['id']}/placements';
final _point='${_classes(1)}/${_id(11)}/rollover-preview/students/${_student['id']}';
final _snapshot=List.filled(64,'d').join();
Map<String,Object?> _year(int n)=>{'id':_id(n),'label':n==1?_labels.$1:_labels.$2,
  'startsOn':n==1?_dates.$1.$1:_dates.$2.$1,'endsOn':n==1?_dates.$1.$2:_dates.$2.$2};
Map<String,Object?> _course(int n)=>{'id':_id(n+10),'yearId':_id(n),
  'label':n==1?_classLabels.$1:_classLabels.$2,'section':n==1?_sections.$1:_sections.$2};
Map<String,Object?> _offering(int n)=>{'yearId':_year(n)['id'],'yearLabel':_year(n)['label'],
  'startsOn':_year(n)['startsOn'],'endsOn':_year(n)['endsOn'],'classId':_course(n)['id'],
  'classLabel':_course(n)['label'],'section':_course(n)['section']};
Map<String,Object?> _reason(String reason,bool policy)=>{'reason':reason,'canUseManualPromotion':policy,'snapshot':_snapshot};

void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter adapter;
  late DateTime clock;
  late bool allowed,enabled,lateGrantLoss,lateDisable,duplicateOther,rotate,wrongSchoolMetadata;
  late Map<String,Object?> response;
  String? wireFault;
  final school=SchoolMembership.fromJson(_member);
  setUp(()async{
    clock=now;allowed=true;enabled=true;lateGrantLoss=false;lateDisable=false;
    duplicateOther=false;rotate=false;wrongSchoolMetadata=false;wireFault=null;
    response=_reason('ALREADY_PROMOTED',true);
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),
      MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    directory=SchoolDirectory(dio,session);
    adapter=DirectoryAdapter((r){
      expect(r.method,'GET');expect(r.followRedirects,isFalse);
      if(r.path==membershipPath) {
        return (200,[{..._member,'permissions':[for(final g in _grants) if(allowed||g!='academic_rollover.preview')g],
          if(wrongSchoolMetadata)'displayName':'Changed synthetic school'},
          if(duplicateOther) ...[{..._member,'id':_id(99)},{..._member,'id':_id(99)}]]);
      }
      if(r.path==_students) return (200,[_student]);
      if(r.path==_placement) return (200,[_offering(1)]);
      if(r.path==_cap) return (200,{'enabled':enabled});
      if(r.path==_years) return (200,[_year(1),_year(2)]);
      if(r.path==_classes(1)) return (200,[_course(1)]);
      if(r.path==_classes(2)) return (200,[_course(2)]);
      if(r.path==_point) {
        expect(r.queryParameters,{'targetYearId':_id(2),'targetClassId':_id(12)});
        expect(r.headers['Authorization'],'Bearer access-initial');
        if(lateGrantLoss) allowed=false;
        if(lateDisable) enabled=false;
        if(rotate) clock=now.add(const Duration(seconds:280));
        return (200,response);
      }
      throw StateError('Unexpected read or discovery');
    });
    dio.httpClientAdapter=adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(reply,handler){
      reply.headers.set('Cache-Control','no-store');
      if(reply.requestOptions.path==_point) {
        if(wireFault=='age') reply.headers.set('Age','2');
        if(wireFault=='coding') reply.headers.set('Content-Encoding','br');
        if(wireFault=='length') reply.headers.set('Content-Length','1');
        if(wireFault=='duplicate') reply.headers.set('Cache-Control',['no-store','no-store']);
      }
      handler.next(reply);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){dio.close(force:true);session.dispose();});
  Future<({StudentPlacement placement,RolloverSelection selection})> basis()async{
    final known=(await directory.students(school)).students.single.placement!;
    final placement=(await directory.studentPlacements(school,known)).single;
    final source=await directory.openLearnerRolloverSource(school,placement,cancel:CancelToken());
    final year=(await directory.rolloverYears(school,source:source)).single;
    final target=(await directory.rolloverClasses(school,year)).single;
    return (placement:placement,selection:RolloverSelection.review(source,target)!);
  }
  Future<RecordedPromotionObservation> observe(({StudentPlacement placement,RolloverSelection selection}) selected)=>
    directory.observeRecordedPromotion(school,selected.placement,selected.selection,cancel:CancelToken());
  int points()=>adapter.requests.where((r)=>r.path==_point).length;
  test('exact recorded promotion can be independently observed without apply grant or cohort read',()async{
    final selected=await basis();
    expect(school.canApplyReviewedLearnerRollover,isFalse);
    expect(points(),0);
    expect(await observe(selected),RecordedPromotionObservation.matching);
    expect(points(),1);
    for(final (reason,policy) in [
      ('READY_NEW_PLACEMENT',true),('READY_EXISTING_TARGET_PLACEMENT',true),
      ('OTHER_PROMOTION',false),('TARGET_CLASS_CONFLICT',false),('TARGET_NOT_NEXT_YEAR',false),
    ]) {
      response=_reason(reason,policy);
      expect(await observe(selected),RecordedPromotionObservation.notObserved);
    }
    expect(points(),6);
    expect(adapter.requests.where((r)=>r.path.endsWith('/rollover-preview')||r.path.endsWith('/apply')),isEmpty);
    expect(adapter.requests.every((r)=>r.method=='GET'),isTrue);
  });
  test('strict diagnostic bit, private envelope and snapshot; no partial result',()async{
    final selected=await basis();
    for(final bad in [
      _reason('ALREADY_PROMOTED',false),_reason('OTHER_PROMOTION',true),_reason('UNKNOWN',true),
      {..._reason('ALREADY_PROMOTED',true),'snapshot':'$_snapshot\n'},
      {..._reason('ALREADY_PROMOTED',true),'studentId':_student['id']},
    ]) {
      response=bad;
      await expectLater(observe(selected),throwsA(isA<DirectoryFailure>()));
    }
    response=_reason('ALREADY_PROMOTED',true);
    for(final fault in ['age','coding','length','duplicate']) {
      wireFault=fault;
      await expectLater(observe(selected),throwsA(isA<DirectoryFailure>()));
    }
  });
  test('current complete membership and capability required before and after exact read',()async{
    final selected=await basis();
    duplicateOther=true;
    await expectLater(observe(selected),throwsA(isA<DirectoryFailure>()));
    duplicateOther=false;wrongSchoolMetadata=true;
    await expectLater(observe(selected),throwsA(isA<DirectoryFailure>()));
    wrongSchoolMetadata=false;enabled=false;
    await expectLater(observe(selected),throwsA(isA<DirectoryFailure>()));
    expect(points(),0);
    enabled=true;lateGrantLoss=true;
    await expectLater(observe(selected),throwsA(isA<DirectoryFailure>()));expect(points(),1);
    lateGrantLoss=false;allowed=true;lateDisable=true;
    await expectLater(observe(selected),throwsA(isA<DirectoryFailure>()));expect(points(),2);
  });
  test('post-response bearer rotation and old privacy selection cannot yield observed content',()async{
    final selected=await basis();
    rotate=true;
    await expectLater(observe(selected),throwsA(isA<DirectoryFailure>()));
    expect(points(),1);
    final epoch=session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch,revalidate:false);
    await expectLater(observe(selected),throwsA(isA<DirectoryFailure>()));
    expect(points(),1);
  });

  testWidgets('preview-only known exact target has independent explicit recorded observation and clears on relock',(tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    Future<void> tap(String label,String next)async {
      final target=find.text(label);
      if(target.hitTestable().evaluate().isEmpty) {
        await tester.scrollUntilVisible(target,140,scrollable:find.byType(Scrollable).first);
        await tester.pump();
      }
      expect(target.hitTestable(),findsOneWidget);
      await tester.runAsync(()async{await tester.tap(target.hitTestable());});
      for(var i=0;i<100;i++){
        await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
        await tester.pump(const Duration(milliseconds:10));
        if(find.text(next).evaluate().isNotEmpty) {
          break;
        }
      }
      expect(find.text(next),findsOneWidget);
    }
    await tap('Oak Grove','Student directory');
    await tap('Student directory',_student['displayName']!);
    await tap(_student['displayName']!,'Review rollover for this placement');
    await tap('Review rollover for this placement',_labels.$2);
    await tap(_labels.$2,'Grade Eight · Section B');
    await tap('Grade Eight · Section B','Observe recorded promotion independently');
    expect(find.text('Review exact single-learner apply'),findsNothing);
    expect(points(),0);
    await tap('Observe recorded promotion independently','Check matching recorded promotion only');
    expect(points(),0);
    const observed='A matching recorded promotion to this exact target was observed. This does not establish which request recorded it or current enrollment.';
    await tap('Check matching recorded promotion only',observed);
    expect(points(),1);
    expect(adapter.requests.where((r)=>r.method!='GET'),isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);
    expect(find.text(observed),findsNothing);
    expect(points(),1);
  });
}
