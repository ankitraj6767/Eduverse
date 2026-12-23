import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable, TextField, LinearProgressIndicator;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'my_children_test.dart' show activeMember,membershipPath,anotherSchoolId;
import 'workspace_directory_test.dart' show DirectoryAdapter,failure,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _grant='schools.brand.configure',_old='#245ea8',_new='#2B674A',_alternate='#113355';
const _path='/api/v1/schools/$schoolId/branding/accent';
final _member={...activeMember,'permissions':[_grant]};
final _school=SchoolMembership.fromJson(_member);
Map<String,Object?> _state({int revision=3,String color=_old,bool published=true})=>{
  'schoolId':schoolId,'slug':_school.slug.value,'displayName':_school.displayName,
  'brandColor':color,'timezone':'Asia/Kolkata','locale':'en-in','publicEnabled':published,
  'brandRevision':revision,
};

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter adapter;
  late DateTime clock;
  late Map<String,Object?> state;
  bool denied=false,duplicate=false,lost=false,lateLoss=false,rotate=false;
  String? wireFault,wireMethod;
  Object? wrongReceipt;
  Completer<void>? hold,started;
  int puts=0;
  setUp(()async{
    denied=false;duplicate=false;lost=false;lateLoss=false;rotate=false;
    wireFault=null;wireMethod=null;wrongReceipt=null;hold=null;started=null;puts=0;clock=now;state=_state();
    final auth=FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600);
    session=WorkspaceSession(auth,MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control','no-store');
      if(r.requestOptions.path==_path&&(wireMethod==null||wireMethod==r.requestOptions.method)){
        if(wireFault=='cache')r.headers.set('Cache-Control','public');
        if(wireFault=='duplicate')r.headers.set('Cache-Control',['no-store','no-store']);
        if(wireFault=='age')r.headers.set('Age','8');
        if(wireFault=='length')r.headers.set('Content-Length','1');
        if(wireFault=='encoding')r.headers.set('Content-Encoding','br');
        if(wireFault=='range')r.headers.set('Content-Range','bytes 0-9/10');
        if(wireFault=='media')r.headers.set('Content-Type','text/html');
        if(wireFault=='oversize'){
          r.headers.set('Content-Encoding','gzip');
          r.headers.set('Content-Length','16385');
        }
      }
      h.next(r);
    }));
    adapter=DirectoryAdapter((r)async{
      if(r.path==membershipPath){
        expect(r.method,'GET');
        final m=denied?{..._member,'permissions':<String>[]}:_member;
        return (200,[m,if(duplicate)m]);
      }
      if(r.path!=_path)return (404,null);
      expect(r.queryParameters,isEmpty);
      expect(r.followRedirects,isFalse);
      expect(r.headers['Cache-Control'],'no-store');
      expect(r.headers['Authorization'],startsWith('Bearer '));
      if(r.method=='GET')return (200,state);
      expect(r.method,'PUT');
      final body=r.data as Map<String,Object?>;
      expect(body.keys.toSet(),{'expectedSlug','expectedColor','expectedRevision','expectedPublicEnabled','brandColor'});
      expect(body['expectedSlug'],state['slug']);
      if(body['expectedRevision']!=state['brandRevision']||body['expectedColor']!=state['brandColor']||
          body['expectedPublicEnabled']!=state['publicEnabled']){
        return (409,null);
      }
      puts++;
      state={...state,'brandColor':body['brandColor'],'brandRevision':(state['brandRevision'] as int)+1};
      started?.complete();
      await hold?.future;
      if(lateLoss)denied=true;
      if(rotate)clock=now.add(const Duration(seconds:280));
      if(lost)return (503,null);
      return (200,wrongReceipt??state);
    });
    dio.httpClientAdapter=adapter;
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<ReviewedSchoolAccentBasis> review([SchoolMembership? school]) =>
    directory.reviewSchoolAccent(school??_school,cancel:CancelToken());
  ReviewedSchoolAccentIntent prepare(ReviewedSchoolAccentBasis basis,[String target=_new]) =>
    directory.prepareSchoolAccent(_school,basis,target)!;
  Future<ReviewedSchoolAccentOutcome> confirm(ReviewedSchoolAccentIntent intent)=>
    directory.confirmSchoolAccent(_school,intent,cancel:CancelToken());
  Future<ReviewedSchoolAccentOutcome> observe(ReviewedSchoolAccentIntent intent)=>
    directory.checkSchoolAccent(_school,intent,cancel:CancelToken());

  test('exact public current review, one confirmed CAS and no unrelated fields in body or result',()async{
    final basis=await review();
    expect(basis.currentColor,_old);expect(basis.revision,3);expect(basis.publicEnabled,isTrue);
    expect(adapter.requests.map((r)=>r.path),[membershipPath,_path,membershipPath]);
    for(final invalid in ['#123',' #245ea8','#245EA8','#123456\n','not a color']){
      expect(directory.prepareSchoolAccent(_school,basis,invalid),isNull);
    }
    final intent=prepare(basis),held=prepare(basis,_alternate);
    expect(puts,0);
    expect(await confirm(intent),ReviewedSchoolAccentOutcome.recorded);
    expect(puts,1);expect(state,_state(revision:4,color:_new));
    expect(await confirm(intent),ReviewedSchoolAccentOutcome.notSent);
    expect(await confirm(held),ReviewedSchoolAccentOutcome.notSent);
    expect(puts,1);
    final refreshed=await review();
    expect(refreshed.revision,4);
    expect(await confirm(prepare(refreshed,_alternate)),ReviewedSchoolAccentOutcome.recorded);
    expect(puts,2);
    expect(adapter.requests.where((r)=>r.path!=membershipPath&&r.path!=_path),isEmpty);
  });
  test('private review stays private, case exact stale revision or flag denies before dispatch',()async{
    state=_state(published:false);
    final basis=await review();
    expect(basis.publicEnabled,isFalse);
    final intent=prepare(basis);
    state={...state,'publicEnabled':true,'brandRevision':4};
    expect(await confirm(intent),ReviewedSchoolAccentOutcome.notSent);
    expect(puts,0);
    state=_state(revision:5,published:false);
    expect(await confirm(prepare(await review())),ReviewedSchoolAccentOutcome.recorded);
    expect(state,_state(revision:6,color:_new,published:false));
  });
  test('current unique grant mandatory and malformed exact body/wire fails closed before change',()async{
    final noGrant=SchoolMembership.fromJson({..._member,'permissions':<String>[]});
    await expectLater(review(noGrant),failure(DirectoryFailureKind.forbidden));
    denied=true;await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    denied=false;duplicate=true;await expectLater(review(),throwsA(isA<DirectoryFailure>()));
    duplicate=false;
    for(final invalid in [
      {..._state(),'schoolId':anotherSchoolId},
      {..._state(),'slug':'other-school'},
      {..._state(),'brandColor':'#123'},
      {..._state(),'publicEnabled':1},
      {..._state(),'brandRevision':9007199254740991},
      {..._state(),'extra':'unsupported'},
      {..._state()}..remove('locale'),
    ]){
      state=invalid;
      await expectLater(review(),throwsA(isA<DirectoryFailure>()));
    }
    state=_state();
    for(final bad in ['cache','duplicate','age','encoding','length','oversize','range','media']){
      wireFault=bad;
      await expectLater(review(),failure(DirectoryFailureKind.invalidResponse));
    }
    expect(puts,0);
  });
  test('one unresolved attempt fenced across new review and different color; GET-only exact observation',()async{
    final basis=await review(),intent=prepare(basis),held=prepare(basis,_alternate);
    lost=true;
    expect(await confirm(intent),ReviewedSchoolAccentOutcome.uncertain);
    expect(puts,1);
    expect(await confirm(held),ReviewedSchoolAccentOutcome.notSent);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(await observe(intent),ReviewedSchoolAccentOutcome.observed);
    expect(puts,1);
    lost=false;
    expect(await confirm(held),ReviewedSchoolAccentOutcome.notSent);
    expect(await confirm(prepare(await review(),_alternate)),ReviewedSchoolAccentOutcome.recorded);
    expect(puts,2);
  });
  test('a later observed revision permanently defeats regressed apparent exact result',()async{
    final intent=prepare(await review());
    lost=true;
    expect(await confirm(intent),ReviewedSchoolAccentOutcome.uncertain);
    state=_state(revision:5,color:_new);
    expect(await observe(intent),ReviewedSchoolAccentOutcome.uncertain);
    state=_state(revision:4,color:_new);
    expect(await observe(intent),ReviewedSchoolAccentOutcome.uncertain);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(puts,1);
  });
  test('malformed or unrelated receipt does not confirm; late current grant loss withholds observation',()async{
    final intent=prepare(await review());
    wrongReceipt={..._state(revision:4,color:_new),'locale':'en-IN'};
    expect(await confirm(intent),ReviewedSchoolAccentOutcome.uncertain);
    expect(await observe(intent),ReviewedSchoolAccentOutcome.observed);
    wrongReceipt=null;lateLoss=true;
    final next=prepare(await review(),_alternate);
    expect(await confirm(next),ReviewedSchoolAccentOutcome.uncertain);
    expect(await observe(next),ReviewedSchoolAccentOutcome.uncertain);
    expect(puts,2);
  });
  test('same-generation bearer rotation and relock cannot authorize resend',()async{
    final intent=prepare(await review()),generation=session.generation;
    rotate=true;
    expect(await confirm(intent),ReviewedSchoolAccentOutcome.uncertain);
    expect(session.generation,generation);
    expect((await session.access()).token,'access-rotated');
    expect(await observe(intent),ReviewedSchoolAccentOutcome.uncertain);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    session.suspendProtectedReads();
    expect(await confirm(intent),ReviewedSchoolAccentOutcome.notSent);
    expect(puts,1);
  });
  testWidgets('school tools open explicit accent review and preview before one confirmed save', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_school.displayName));await tester.pumpAndSettle();
    Future<Finder> visible(String label,{double step=140}) async {
      final target=find.text(label);
      await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first);
      await tester.pump();
      expect(target.hitTestable(),findsOneWidget);
      return target.hitTestable();
    }
    Future<void> press(String label,{double step=140}) async {
      await tester.tap(await visible(label,step:step));
      await tester.pumpAndSettle();
    }
    Future<void> pressTransport(String label,Finder result) async {
      final target=await visible(label);
      await tester.runAsync(()async{await tester.tap(target);});
      for(var attempt=0;attempt<100;attempt++){
        await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
        await tester.pump();
        if(result.evaluate().isNotEmpty)break;
      }
      expect(result,findsWidgets);
      expect(find.byType(LinearProgressIndicator),findsNothing);
    }
    await press('Review school accent settings');
    expect(adapter.requests.where((r)=>r.path==_path),isEmpty);
    expect(find.byType(TextField),findsNothing);
    await pressTransport('Check exact current accent authority',find.text('Reviewed branding revision: 3'));
    expect(find.textContaining('This school is currently public'),findsOneWidget);
    final input=find.byType(TextField);
    await tester.scrollUntilVisible(input,120,scrollable:find.byType(Scrollable).first);
    await tester.pump();await tester.enterText(input,_new);
    await press('Review exact accent change');
    expect(find.text('Reviewed new accent preview: $_new'),findsOneWidget);
    expect(puts,0);expect(adapter.requests.where((r)=>r.path==_path&&r.method=='PUT'),isEmpty);
    await press('Confirm this exact accent change once');
    await pressTransport('Save reviewed accent once',
      find.textContaining('exact saved accent and readback matched'));
    expect(puts,1);
    expect(state,_state(revision:4,color:_new));
    expect(find.textContaining('Public or device delivery is not verified'),findsOneWidget);
    final back=find.text('Return to school settings');
    await tester.scrollUntilVisible(back,-140,scrollable:find.byType(Scrollable).first);
    await tester.pump();await tester.tap(back.hitTestable());await tester.pumpAndSettle();
    expect(find.textContaining('School tools'),findsOneWidget);
    expect(puts,1);
  });

  test('in-flight raw relock after dispatch holds opaque fence and no second PUT',()async{
    final intent=prepare(await review());
    hold=Completer<void>();started=Completer<void>();
    final pending=confirm(intent);
    await started!.future;
    final epoch=session.suspendProtectedReads();hold!.complete();
    expect(await pending,ReviewedSchoolAccentOutcome.uncertain);
    expect(await observe(intent),ReviewedSchoolAccentOutcome.uncertain);
    await session.resumeProtectedReads(epoch,revalidate:false);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(await confirm(intent),ReviewedSchoolAccentOutcome.notSent);
    expect(puts,1);
  });
}
