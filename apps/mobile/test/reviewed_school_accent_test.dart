import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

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
  late FakeAuth auth;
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
    auth=FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600);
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

  test('explicit metadata read preserves exact case/timezone and max revision without mutation proof',()async{
    state={..._state(revision:9007199254740991,published:false),'locale':'en-in','timezone':'Asia/Kolkata'};
    final lease=await session.access();
    final meta=await directory.readCurrentSchoolBrandingMetadata(_school,lease,cancel:CancelToken());
    expect(meta.current?.locale,'en-in');expect(meta.current?.timezone,'Asia/Kolkata');
    expect(meta.current?.color,_old);expect(meta.current?.revision,9007199254740991);
    expect(meta.current?.publicEnabled,isFalse);
    expect(adapter.requests.map((r)=>r.path),[membershipPath,_path,membershipPath]);
    expect(adapter.requests.every((r)=>r.method=='GET'&&r.headers['Authorization']=='Bearer ${lease.token}'),isTrue);
    final start=adapter.requests.length;
    meta.forget();expect(meta.current,isNull);
    expect(adapter.requests.length,start);expect(puts,0);
  });
  test('metadata requires current unique literal membership and exact private closed eight fields',()async{
    final noGrant=SchoolMembership.fromJson({..._member,'permissions':<String>[]});
    final other=SchoolMembership.fromJson({..._member,'id':anotherSchoolId});
    final lease=await session.access();
    Future<CurrentSchoolBrandingMetadata> read([SchoolMembership? school])=>
      directory.readCurrentSchoolBrandingMetadata(school??_school,lease,cancel:CancelToken());
    await expectLater(read(noGrant),failure(DirectoryFailureKind.forbidden));
    await expectLater(read(other),failure(DirectoryFailureKind.forbidden));
    denied=true;await expectLater(read(),failure(DirectoryFailureKind.forbidden));
    denied=false;duplicate=true;await expectLater(read(),throwsA(isA<DirectoryFailure>()));duplicate=false;
    for(final invalid in [
      {..._state(),'schoolId':anotherSchoolId},{..._state(),'slug':'other-school'},
      {..._state(),'brandColor':'#123'},{..._state(),'publicEnabled':1},
      {..._state(),'brandRevision':9007199254740992},{..._state(),'extra':'unsupported'},
      {..._state()}..remove('locale'),
    ]){
      state=invalid;await expectLater(read(),throwsA(isA<DirectoryFailure>()));
    }
    state=_state();
    for(final bad in ['cache','duplicate','age','encoding','length','oversize','range','media']){
      wireFault=bad;await expectLater(read(),failure(DirectoryFailureKind.invalidResponse));
    }
    expect(puts,0);
  });

  test('late grant loss discards exact metadata even after a private point reply',()async{
    var point=false;
    final api=DirectoryAdapter((r){
      if(r.path==membershipPath)return (200,[point?{..._member,'permissions':<String>[]}:_member]);
      if(r.path==_path){point=true;return (200,_state());}
      return (404,null);
    });
    dio.httpClientAdapter=api;
    final lease=await session.access();
    await expectLater(directory.readCurrentSchoolBrandingMetadata(_school,lease,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.map((r)=>r.path),[membershipPath,_path,membershipPath]);
    expect(api.requests.every((r)=>r.method=='GET'),isTrue);
  });
  test('recorded metadata owner forgets on bearer rotation and same token reuse, or raw lock',()async{
    final lease=await session.access();
    final first=await directory.readCurrentSchoolBrandingMetadata(_school,lease,cancel:CancelToken());
    expect(first.current?.locale,'en-in');
    auth.onRefresh=(_)=>issued('synthetic-metadata-replaced');
    final rotated=await session.access(rejected:lease);
    expect(first.current,isNull);
    auth.onRefresh=(_)=>issued(lease.token);
    final reused=await session.access(rejected:rotated);
    expect(reused.token,lease.token);expect(first.current,isNull);
    final next=await directory.readCurrentSchoolBrandingMetadata(_school,reused,cancel:CancelToken());
    expect(next.current?.timezone,'Asia/Kolkata');
    final epoch=session.suspendProtectedReads();
    expect(next.current,isNull);
    await session.resumeProtectedReads(epoch,revalidate:true);
    expect(next.current,isNull);expect(puts,0);
  });
  test('independent metadata read never releases an unresolved accent send fence',()async{
    final intent=prepare(await review());lost=true;
    expect(await confirm(intent),ReviewedSchoolAccentOutcome.uncertain);expect(puts,1);
    final lease=await session.access();
    final start=adapter.requests.length;
    final result=await directory.readCurrentSchoolBrandingMetadata(_school,lease,cancel:CancelToken());
    expect(result.current?.color,_new);expect(result.current?.revision,4);
    expect(adapter.requests.skip(start).map((r)=>r.path),[membershipPath,_path,membershipPath]);
    expect(adapter.requests.skip(start).every((r)=>r.method=='GET'),isTrue);
    result.forget();
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(await confirm(intent),ReviewedSchoolAccentOutcome.notSent);expect(puts,1);
  });
  for(final rotation in [true,false]){
    test('held metadata body detaches on raw suspension or bearer rotation and same raw-text reuse: $rotation',()async{
      final listening=Completer<void>(),detached=Completer<void>();
      final stream=StreamController<Uint8List>(onListen:()=>listening.complete(),onCancel:()=>detached.complete());
      final held=_HeldBrandingMetadataAdapter(stream);
      dio.httpClientAdapter=held;
      final lease=await session.access(),caller=CancelToken();
      final pending=directory.readCurrentSchoolBrandingMetadata(_school,lease,cancel:caller);
      final rejected=expectLater(pending,throwsA(isA<DirectoryFailure>()));
      await listening.future.timeout(const Duration(seconds:2));
      stream.add(Uint8List.fromList(utf8.encode('{"schoolId":')));
      await Future<void>.delayed(Duration.zero);
      int? epoch;
      if(rotation){
        auth.onRefresh=(_)=>issued('synthetic-rotated-metadata-access');
        final rotated=await session.access(rejected:lease);
        auth.onRefresh=(_)=>issued(lease.token);
        final reused=await session.access(rejected:rotated);
        expect(reused.token,lease.token);expect(session.isCurrentBearer(lease),isFalse);
      }else{epoch=session.suspendProtectedReads();}
      expect(held.requests.singleWhere((r)=>r.path==_path).cancelToken?.isCancelled,isTrue);
      expect(caller.isCancelled,isFalse);
      await detached.future.timeout(const Duration(seconds:2));
      await rejected.timeout(const Duration(seconds:2));
      stream.add(Uint8List.fromList(utf8.encode('"$schoolId"}')));
      await stream.close().timeout(const Duration(seconds:2));
      if(epoch!=null)await session.resumeProtectedReads(epoch,revalidate:true);
      final count=held.requests.length;
      await expectLater(directory.readCurrentSchoolBrandingMetadata(_school,lease,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
      expect(held.requests.length,count);expect(held.requests.where((r)=>r.path==_path),hasLength(1));
      expect(held.requests.every((r)=>r.method=='GET'),isTrue);
    });
  }
  test('metadata current lease expiry observed before clock rollback is irreversible',()async{
    final lease=await session.access();
    final result=await directory.readCurrentSchoolBrandingMetadata(_school,lease,cancel:CancelToken());
    expect(result.current?.timezone,'Asia/Kolkata');
    final count=adapter.requests.length;
    clock=now.add(const Duration(minutes:6));expect(result.current,isNull);
    clock=now;expect(result.current,isNull);
    expect(adapter.requests.length,count);
  });

  testWidgets('current stored metadata is explicit and forced expiry rebuild removes it before timer and rollback',(tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();await tester.tap(find.text(_school.displayName));await tester.pumpAndSettle();
    Future<Finder> visible(String label)async{
      final target=find.text(label);await tester.scrollUntilVisible(target,125,scrollable:find.byType(Scrollable).first);await tester.pump();
      return target.hitTestable();
    }
    await tester.tap(await visible('Review school accent settings'));await tester.pumpAndSettle();
    expect(adapter.requests.where((r)=>r.path==_path),isEmpty);
    final button=await visible('Check current stored branding settings');
    await tester.runAsync(()async{await tester.tap(button);});
    for(var attempt=0;attempt<100;attempt++){
      await tester.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:10)));
      await tester.pump();
      if(find.text('Configured locale: en-in').evaluate().isNotEmpty)break;
    }
    expect(find.text('Configured locale: en-in'),findsOneWidget);
    expect(find.text('Configured time zone: Asia/Kolkata'),findsOneWidget);
    expect(find.text('Stored branding revision: 3'),findsOneWidget);
    expect(find.byType(TextField),findsNothing);expect(puts,0);
    final count=adapter.requests.length;
    final pane=find.byWidgetPredicate((widget)=>widget.runtimeType.toString()=='_CurrentBrandingMetadataPanel');
    expect(pane,findsOneWidget);
    clock=now.add(const Duration(minutes:6));tester.element(pane).markNeedsBuild();await tester.pump();
    expect(find.text('Configured locale: en-in'),findsNothing);expect(find.text('Configured time zone: Asia/Kolkata'),findsNothing);
    clock=now;await tester.pump();
    expect(find.text('Stored branding revision: 3'),findsNothing);
    expect(find.text('Check current stored branding settings'),findsNothing);
    expect(adapter.requests.length,count);expect(puts,0);
  });

}

class _HeldBrandingMetadataAdapter extends DirectoryAdapter {
  _HeldBrandingMetadataAdapter(this.stream):super((r)=>r.path==membershipPath?(200,[_member]):(404,null));
  final StreamController<Uint8List> stream;
  @override
  Future<ResponseBody> fetch(RequestOptions options,Stream<Uint8List>? data,Future<void>? cancel)async{
    if(options.path!=_path)return super.fetch(options,data,cancel);
    requests.add(options);
    return ResponseBody(stream.stream,200,headers:{
      'content-type':['application/json'],'cache-control':['no-store'],
    });
  }
}
