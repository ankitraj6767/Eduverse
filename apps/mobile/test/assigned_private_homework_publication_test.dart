import 'dart:ui' show AppLifecycleState;
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable, FilledButton;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'academic_browse_test.dart' show firstId;
import 'assigned_classes_test.dart' show firstAssignment,membershipPath,myClassesPath;
import 'class_roster_test.dart' show firstClassId;
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,failure,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now;

final _manager={...allowedSchool,'permissions':['academics.assignments.manage']};
const _class='/api/v1/schools/$schoolId/academic-years/$firstId/classes/$firstClassId';
const _list='$_class/homework',_options='$_class/homework-options';
String _id(int n)=>'ac7b0000-0000-4000-8000-${n.toString().padLeft(12,'0')}';
final _point='$_list/${_id(1)}',_publication='$_point/publication';
Map<String,Object?> _row({bool published=false,int? revision})=>{'id':_id(1),
  'termId':_id(100),'subjectId':_id(101),'subjectLabel':'Mathematics',
  'title':'Synthetic private homework','instructions':'Fictional written task.',
  'dueOn':'2028-02-29','published':published,'revision':revision??(published?1:0)};
Map<String,Object?> _choices({bool manage=true})=>{'canManage':manage,
  'terms':[{'id':_id(100),'label':'Term one','startsOn':'2028-02-28','endsOn':'2028-02-29'}],
  'subjects':[{'id':_id(101),'code':'MATH','label':'Mathematics'}]};

void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter adapter;
  final school=SchoolMembership.fromJson(_manager);
  late Object? draft,receipt,readback;
  late bool published,granted,assigned,manage,drop,loseAssignmentAfterSend;
  String? fault;
  setUp(()async{
    session=WorkspaceSession(FakeAuth(),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    directory=SchoolDirectory(dio,session);
    draft=_row();receipt=_row(published:true);readback=_row(published:true);
    published=false;granted=true;assigned=true;manage=true;drop=false;
    loseAssignmentAfterSend=false;fault=null;
    adapter=DirectoryAdapter((r){
      if(r.path==membershipPath) return (200,[granted?_manager:{..._manager,'permissions':['academics.assignments.read','academics.manage']}]);
      if(r.path==myClassesPath) return (200,[if(assigned)firstAssignment]);
      if(r.path==_options) return (200,_choices(manage:manage));
      if(r.path==_list) return (200,[_row()]);
      if(r.path==_point) {
        expect(r.method,'GET');
        return (200,published?readback:draft);
      }
      if(r.path==_publication) {
        expect(r.method,'PUT');expect(r.queryParameters,isEmpty);
        expect(r.data,{'published':true,'expectedRevision':0});
        published=true;
        if(loseAssignmentAfterSend) assigned=false;
        return drop?(503,null):(200,receipt);
      }
      return (404,null);
    });
    dio.httpClientAdapter=adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control','no-store');
      if(response.requestOptions.path==_publication){
        if(fault=='age') response.headers.set('Age','10');
        if(fault=='length') response.headers.set('Content-Length','1');
      }
      handler.next(response);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<PrivateHomeworkTaskReview> basis(AssignedClass course) async {
    final page=await directory.assignedPrivateHomeworkDrafts(school,course,cancel:CancelToken());
    return directory.readAssignedPrivateHomeworkDraft(school,course,page.drafts.single,cancel:CancelToken());
  }
  Future<({AssignedClass course,ReviewedPrivateHomeworkPublication review})> prepared()async{
    final course=(await directory.myClasses(school)).single;
    final exact=await basis(course);
    final review=await directory.preparePrivateHomeworkPublication(school,course,exact,cancel:CancelToken());
    return (course:course,review:review);
  }
  Future<PrivateHomeworkPublishOutcome> confirm(AssignedClass c,ReviewedPrivateHomeworkPublication review)=>
    directory.confirmPrivateHomeworkPublication(school,c,review,cancel:CancelToken());
  Future<PrivateHomeworkPublishOutcome> check(AssignedClass c,ReviewedPrivateHomeworkPublication review)=>
    directory.checkPrivateHomeworkPublication(school,c,review,cancel:CancelToken());
  int puts()=>adapter.requests.where((r)=>r.method=='PUT').length;

  test('explicit known draft review, one CAS, unchanged receipt and point readback',()async{
    final p=await prepared();
    expect(p.review.title,'Synthetic private homework');expect(p.review.revision,0);
    expect(puts(),0);
    expect(await confirm(p.course,p.review),PrivateHomeworkPublishOutcome.recorded);
    expect(puts(),1);
    expect(await confirm(p.course,p.review),PrivateHomeworkPublishOutcome.notSent);
    expect(puts(),1);
    expect(adapter.requests.where((r)=>r.method!='GET').every((r)=>r.path==_publication),isTrue);
    expect(adapter.requests.where((r)=>r.path.contains('/students')||r.path.contains('/submissions')),isEmpty);
    expect(adapter.requests.every((r)=>r.headers['Authorization']=='Bearer access-initial'&&!r.followRedirects),isTrue);
  });
  test('stale exact private row, manager and assignment loss deny before send',()async{
    final p=await prepared();
    draft={..._row(),'instructions':'Changed immutable instruction'};
    expect(await confirm(p.course,p.review),PrivateHomeworkPublishOutcome.notSent);
    draft=_row();manage=false;
    expect(await confirm(p.course,p.review),PrivateHomeworkPublishOutcome.notSent);
    manage=true;granted=false;
    expect(await confirm(p.course,p.review),PrivateHomeworkPublishOutcome.notSent);
    granted=true;assigned=false;
    expect(await confirm(p.course,p.review),PrivateHomeworkPublishOutcome.notSent);
    expect(puts(),0);
  });
  test('lost response remains fenced; read-only observation not a resend or causal proof',()async{
    final p=await prepared();
    drop=true;
    expect(await confirm(p.course,p.review),PrivateHomeworkPublishOutcome.uncertain);
    expect(p.review.mayCheck,isTrue);
    expect(await check(p.course,p.review),PrivateHomeworkPublishOutcome.observed);
    expect(await confirm(p.course,p.review),PrivateHomeworkPublishOutcome.notSent);
    published=false;
    final stale=await basis(p.course);
    await expectLater(directory.preparePrivateHomeworkPublication(school,p.course,stale,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(puts(),1);
  });
  test('changed receipt, later observed revision and regression stay uncertain, no repeat',()async{
    final p=await prepared();
    receipt={..._row(published:true),'title':'Changed title'};
    expect(await confirm(p.course,p.review),PrivateHomeworkPublishOutcome.uncertain);
    readback=_row(published:true,revision:2);
    expect(await check(p.course,p.review),PrivateHomeworkPublishOutcome.uncertain);
    readback=_row(published:true);
    expect(await check(p.course,p.review),PrivateHomeworkPublishOutcome.uncertain);
    expect(puts(),1);
  });
  test('malformed private receipt or late lost assignment is not success',()async{
    final p=await prepared();
    fault='age';loseAssignmentAfterSend=true;
    expect(await confirm(p.course,p.review),PrivateHomeworkPublishOutcome.uncertain);
    expect(await check(p.course,p.review),PrivateHomeworkPublishOutcome.uncertain);
    expect(puts(),1);
  });
  test('forget and relock invalidate reviewed token, including same account',()async{
    final p=await prepared();
    p.review.forget();
    expect(await confirm(p.course,p.review),PrivateHomeworkPublishOutcome.notSent);
    final next=await prepared();
    session.suspendProtectedReads();
    expect(await confirm(next.course,next.review),PrivateHomeworkPublishOutcome.notSent);
    expect(puts(),0);
  });

  testWidgets('assigned private task publication explicitly confirms, reads back and clears on return', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    Future<Finder> visible(Finder target,{double step=140})async{
      if(target.hitTestable().evaluate().isEmpty){
        await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first);
        await tester.pump();
      }
      expect(target.hitTestable(),findsOneWidget);
      return target.hitTestable();
    }
    Future<void> tap(String label,String expected,{double step=140})async{
      final target=await visible(find.text(label),step:step);
      await tester.runAsync(()async{await tester.tap(target);});
      for(var i=0;i<100;i++){
        await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
        await tester.pump(const Duration(milliseconds:10));
        if(find.text(expected).evaluate().isNotEmpty) {
          break;
        }
      }
      expect(find.text(expected),findsOneWidget,
        reason:'Exact synthetic request paths: ${adapter.requests.map((r)=>r.path).join(', ')}');
    }
    await tap('Oak Grove','My classes');
    await tap('My classes','My assigned Grade One');
    await tap('My assigned Grade One','Review private homework drafts');
    await tap('Review private homework drafts','Load first homework page');
    expect(adapter.requests.where((r)=>r.path==_list||r.path==_options),isEmpty);
    await tap('Load first homework page','Synthetic private homework');
    expect(puts(),0);
    await tap('Synthetic private homework','Review publication of this exact draft');
    expect(puts(),0);
    await tap('Review publication of this exact draft','Verify exact existing draft for publication');
    expect(puts(),0);
    await tap('Verify exact existing draft for publication','I confirm publication of this exact reviewed assignment.');
    final publish=find.widgetWithText(FilledButton,'Publish exact reviewed homework');
    await visible(publish);
    expect(tester.widget<FilledButton>(publish).onPressed,isNull);
    await tap('I confirm publication of this exact reviewed assignment.','Publish exact reviewed homework',step:-140);
    expect(tester.widget<FilledButton>(publish).onPressed,isNotNull);
    expect(puts(),0);
    const recorded='Exact publication and unchanged stored homework confirmed by fresh read-back. No actual delivery or learner activity is proved.';
    await tap('Publish exact reviewed homework',recorded);
    expect(puts(),1);
    expect(adapter.requests.where((r)=>r.path==_point).length,greaterThanOrEqualTo(4));
    expect(adapter.requests.where((r)=>r.method!='GET').every((r)=>r.path==_publication),isTrue);
    expect(adapter.requests.where((r)=>r.path.contains('/students')||r.path.contains('/submissions')),isEmpty);
    final lists=adapter.requests.where((r)=>r.path==_list).length;
    await tap('Return to private homework review','Load first homework page',step:-140);
    expect(find.text('Fictional written task.'),findsNothing);
    expect(find.text('Synthetic private homework'),findsNothing);
    expect(adapter.requests.where((r)=>r.path==_list),hasLength(lists));
    expect(puts(),1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);
    expect(puts(),1);
  });

}
