import 'dart:async';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable, SizedBox;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId,failure;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const path='/api/v1/schools/$schoolId/institution-profile',memberPath='/api/v1/me/schools';
const grant='schools.profile.configure';
const target=(category:'K12',framework:'CBSE');
const clear=(category:null,framework:null);
class _SilentProof implements HttpClientAdapter {
  _SilentProof({this.rejected=false});
  final bool rejected;
  final started=Completer<void>();
  final detached=Completer<void>();
  late final StreamController<Uint8List> body=StreamController<Uint8List>(onListen:()=>started.complete(),onCancel:()=>detached.complete());
  @override
  Future<ResponseBody> fetch(RequestOptions options,Stream<Uint8List>? data,Future<void>? cancel)async{
    expect(options.path,memberPath);
    return ResponseBody(body.stream,200,headers:{'content-type':[rejected?'text/html':'application/json'],'cache-control':['no-store']});
  }
  @override
  void close({bool force=false}){}
}
void main(){
  late WorkspaceSession session;
  late DateTime clock;
  late SchoolDirectory directory;
  late DirectoryAdapter adapter;
  late Dio dio;
  late Map<String,Object?> state;
  late bool enabled,allowed,lost,lateRevoke,contradict;
  Map<String,Object?>? previous;
  var puts=0;
  final member=SchoolMembership.fromJson({...allowedSchool,'permissions':[grant]});
  setUp(()async{
    enabled=true;allowed=true;lost=false;lateRevoke=false;contradict=false;previous=null;puts=0;clock=now;
    state={'schoolId':schoolId,'revision':0,'institutionCategory':null,'curriculumFramework':null};
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('rotated'),MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    adapter=DirectoryAdapter((r){
      if(r.path==memberPath)return (200,[{...allowedSchool,'permissions':allowed?[grant]:<String>[]}]);
      expect(r.path,path);expect(r.queryParameters,isEmpty);
      if(!enabled||!allowed)return (403,null);
      if(r.method=='GET')return (200,contradict&&puts>0?previous!:state);
      expect(r.method,'PUT');
      final body=r.data as Map<String,Object?>;
      expect(body.keys.toSet(),{'expectedRevision','expectedInstitutionCategory','expectedCurriculumFramework','institutionCategory','curriculumFramework'});
      expect(body['expectedRevision'],state['revision']);
      expect(body['expectedInstitutionCategory'],state['institutionCategory']);
      expect(body['expectedCurriculumFramework'],state['curriculumFramework']);
      puts++;
      previous=state;
      state={'schoolId':schoolId,'revision':(state['revision'] as int)+1,
        'institutionCategory':body['institutionCategory'],'curriculumFramework':body['curriculumFramework']};
      if(lateRevoke)allowed=false;
      return lost?(503,null):(200,state);
    });
    dio.httpClientAdapter=adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){r.headers.set('Cache-Control','no-store');h.next(r);}));
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<ReviewedInstitutionProfileBasis> review()=>directory.reviewInstitutionProfile(member,cancel:CancelToken());
  ReviewedInstitutionProfileIntent prepare(ReviewedInstitutionProfileBasis basis,InstitutionProfilePair pair)=>
    directory.prepareInstitutionProfile(member,basis,pair)!;
  Future<ReviewedInstitutionProfileOutcome> confirm(ReviewedInstitutionProfileIntent intent)=>
    directory.confirmInstitutionProfile(member,intent,cancel:CancelToken());
  test('unconfigured exact pair then one CAS and explicit clear append',()async{
    final basis=await review();
    expect(basis.current,clear);expect(basis.revision,0);
    expect(directory.prepareInstitutionProfile(member,basis,clear),isNull);
    expect(directory.prepareInstitutionProfile(member,basis,(category:'K12',framework:null)),isNull);
    final intent=prepare(basis,target),peer=prepare(basis,target);
    expect(await confirm(intent),ReviewedInstitutionProfileOutcome.recorded);
    expect(await confirm(intent),ReviewedInstitutionProfileOutcome.notSent);
    expect(await confirm(peer),ReviewedInstitutionProfileOutcome.notSent);
    expect(puts,1);
    final changed=await review();
    expect(changed.current,target);expect(changed.revision,1);
    expect(await confirm(prepare(changed,clear)),ReviewedInstitutionProfileOutcome.recorded);
    expect(state['revision'],2);expect(state['institutionCategory'],isNull);
  });
  test('module denial and exact literal grant independently fail closed',()async{
    enabled=false;await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    enabled=true;allowed=false;await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(puts,0);
  });
  test('uncertain confirmed write can only check exact known current pair',()async{
    final intent=prepare(await review(),target);
    lost=true;expect(await confirm(intent),ReviewedInstitutionProfileOutcome.uncertain);
    expect(await confirm(intent),ReviewedInstitutionProfileOutcome.notSent);
    expect(await directory.checkInstitutionProfile(member,intent,cancel:CancelToken()),ReviewedInstitutionProfileOutcome.observed);
    expect(puts,1);
  });
  test('late grant loss hides receipt and blocks recovery',()async{
    final intent=prepare(await review(),target);
    lateRevoke=true;expect(await confirm(intent),ReviewedInstitutionProfileOutcome.uncertain);
    expect(await directory.checkInstitutionProfile(member,intent,cancel:CancelToken()),ReviewedInstitutionProfileOutcome.uncertain);
    expect(puts,1);
  });
  test('authenticated receipt contradicting predecessor cannot later become observed',()async{
    final intent=prepare(await review(),target);
    contradict=true;
    expect(await confirm(intent),ReviewedInstitutionProfileOutcome.uncertain);
    contradict=false;
    final before=adapter.requests.length;
    expect(await directory.checkInstitutionProfile(member,intent,cancel:CancelToken()),ReviewedInstitutionProfileOutcome.uncertain);
    expect(adapter.requests.length,before);
    expect(puts,1);
  });
  for(final rotate in [true,false]){
    test('scope loss detaches silent membership proof: rotation $rotate',()async{
      final silent=_SilentProof();
      dio.httpClientAdapter=silent;
      final pending=review();
      final failureCheck=expectLater(pending,failure(DirectoryFailureKind.signInRequired));
      await silent.started.future;
      if(rotate){await session.access(rejected:await session.access());}
      else{session.suspendProtectedReads();}
      await silent.detached.future.timeout(const Duration(seconds:2));
      await failureCheck;
      await silent.body.close();
    });
  }
  test('rejected membership envelope cancels and detaches its silent body',()async{
    final silent=_SilentProof(rejected:true);
    dio.httpClientAdapter=silent;
    await expectLater(review(),failure(DirectoryFailureKind.invalidResponse));
    await silent.detached.future.timeout(const Duration(seconds:2));
    await silent.body.close();
  });
  test('expiry and explicit forget scrub private basis and intent getters',()async{
    final basis=await review(),intent=prepare(basis,target);
    intent.forget();
    expect(intent.current,isNull);expect(intent.target,isNull);expect(intent.revision,isNull);
    basis.forget();
    expect(basis.current,isNull);expect(basis.revision,isNull);
    final fresh=await review(),next=prepare(fresh,target);
    clock=now.add(const Duration(days:1));
    expect(fresh.current,isNull);expect(fresh.revision,isNull);
    expect(next.current,isNull);expect(next.target,isNull);
    expect(await confirm(next),ReviewedInstitutionProfileOutcome.notSent);
    expect(puts,0);
  });
  for(final rotate in [true,false]){
    test('obsolete selection cannot write after bearer or raw scope loss: $rotate',()async{
      final basis=await review(),intent=prepare(basis,target);
      if(rotate){await session.access(rejected:await session.access());}
      else{final epoch=session.suspendProtectedReads();await session.resumeProtectedReads(epoch,revalidate:false);}
      expect(basis.current,isNull);expect(basis.revision,isNull);
      expect(intent.current,isNull);expect(intent.target,isNull);
      expect(await confirm(intent),ReviewedInstitutionProfileOutcome.notSent);expect(puts,0);
    });
  }
  Future<void> tap(WidgetTester tester,String label,{double step=150})async{
    final target=find.text(label).hitTestable();
    await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first,maxScrolls:150);
    await tester.tap(target);await tester.pumpAndSettle();
  }
  Future<void> open(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
      child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tap(tester,member.displayName);await tap(tester,'Review institution profile');
    await tap(tester,'Check exact current profile authority');
  }
  testWidgets('review explicit pair then confirm once and separately clear',(tester)async{
    await open(tester);
    expect(find.text('Current profile: Unconfigured'),findsOneWidget);
    await tap(tester,'K12');await tap(tester,'CBSE');
    await tap(tester,'Review exact profile change');
    expect(puts,0);expect(find.text('Reviewed new profile: K12 / CBSE'),findsOneWidget);
    await tap(tester,'Confirm this exact profile change once');await tap(tester,'Save reviewed profile once');
    expect(puts,1);
    await tap(tester,'Check current profile again');
    expect(find.text('Current profile: K12 / CBSE'),findsOneWidget);
    await tap(tester,'Review clearing both profile fields');await tap(tester,'Review exact profile change');
    expect(find.text('Reviewed new profile: Unconfigured'),findsOneWidget);
    await tap(tester,'Confirm this exact profile change once');await tap(tester,'Save reviewed profile once');
    expect(puts,2);expect(state['institutionCategory'],isNull);expect(state['revision'],2);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('module denial never opens editable profile choices',(tester)async{
    enabled=false;await open(tester);
    expect(find.text('Current profile is unavailable to this account or disabled for this school. No saved status was inferred.'),findsOneWidget);
    expect(find.text('Choose institution category'),findsNothing);expect(puts,0);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for(final loss in ['rotation','raw','expiry','return']){
    testWidgets('owned reviewed profile is removed on $loss',(tester)async{
      await open(tester);await tap(tester,'K12');await tap(tester,'CBSE');await tap(tester,'Review exact profile change');
      expect(find.text('Reviewed new profile: K12 / CBSE'),findsOneWidget);
      final before=adapter.requests.length;
      if(loss=='rotation'){await session.access(rejected:await session.access());}
      else if(loss=='raw'){session.suspendProtectedReads();}
      else if(loss=='expiry'){clock=now.add(const Duration(days:1));await tester.pump(const Duration(milliseconds:300));}
      else{await tap(tester,'Return to school settings',step:-150);}
      await tester.pumpAndSettle();
      expect(find.text('Reviewed new profile: K12 / CBSE'),findsNothing);
      expect(find.text('Save reviewed profile once'),findsNothing);
      expect(adapter.requests.length,before);expect(puts,0);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets('uncertain result offers exact check only, no resend',(tester)async{
    await open(tester);await tap(tester,'K12');await tap(tester,'CBSE');await tap(tester,'Review exact profile change');
    await tap(tester,'Confirm this exact profile change once');
    lost=true;await tap(tester,'Save reviewed profile once');
    expect(find.text('Save reviewed profile once'),findsNothing);expect(puts,1);
    await tap(tester,'Check exact current profile without saving');expect(puts,1);
    expect(find.textContaining('does not establish which attempt caused it'),findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

}
