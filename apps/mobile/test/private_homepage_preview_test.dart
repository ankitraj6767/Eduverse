import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState, LinearProgressIndicator, Scrollable, TextField, FilledButton, SizedBox;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'my_children_test.dart' show activeMember,membershipPath,anotherSchoolId;
import 'workspace_directory_test.dart' show DirectoryAdapter,failure,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _draftGrant='website.homepage.draft',_publishGrant='website.homepage.publish';
const _path='/api/v1/schools/$schoolId/website/homepage',_cap='$_path/capabilities';
const _newId='946aa001-0000-4000-8000-000000000003',_write='$_path/draft';
const _draftId='946aa001-0000-4000-8000-000000000001',_publicId='946aa001-0000-4000-8000-000000000002';
final _draftMember={...activeMember,'permissions':[_draftGrant]};
final _publisherMember={...activeMember,'permissions':[_publishGrant]};
final _draftSchool=SchoolMembership.fromJson(_draftMember);
final _publisherSchool=SchoolMembership.fromJson(_publisherMember);
const _about={'kind':'ABOUT','heading':'Our school','body':'Synthetic private description'};
const _admissions={'kind':'ADMISSIONS','heading':'Admissions','body':'Synthetic admissions information'};
const _faq={'kind':'FAQ','heading':'Questions',
  'entries':[{'question':'What is the programme','answer':'Synthetic answer'}]};
Map<String,Object?> _snapshot(String id,List<Object?> blocks)=>{'id':id,'blocks':blocks};
Map<String,Object?> _workspace({bool publisher=false,bool same=false})=>{
  'revision':3,
  'draft':_snapshot(_draftId,[_faq,_about]),
  'published':same?_snapshot(_draftId,[_faq,_about]):_snapshot(_publicId,[_admissions]),
  'canDraft':!publisher,
  'canPublish':publisher&&!same,
  'canWithdraw':publisher,
};

class _PreviewAdapter extends DirectoryAdapter {
  _PreviewAdapter(super.reply);
  String? raw;
  @override
  Future<ResponseBody> fetch(RequestOptions request,Stream<Uint8List>? data,Future<void>? cancel)async{
    if(raw==null||request.path!=_path)return super.fetch(request,data,cancel);
    requests.add(request);
    return ResponseBody.fromString(raw!,200,headers:{'content-type':['application/json'],'cache-control':['no-store']});
  }
}

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late _PreviewAdapter adapter;
  late DateTime clock;
  bool publisher=false,denied=false,duplicate=false,disabled=false,lateLoss=false,
      lateDisabled=false,rotate=false;
  String? wireFault,faultPath;
  Object? raw;
  int status=200;
  bool allowWrites=false,dropReceipt=false,pointUnavailable=false,lateWriteLoss=false,changedPublished=false;
  Object? receiptFault;
  bool allowPublish=false;
  int baseRevision=3;
  Completer<void>? hold,started;
  setUp(()async{
    allowPublish=false;allowWrites=false;dropReceipt=false;pointUnavailable=false;lateWriteLoss=false;changedPublished=false;receiptFault=null;baseRevision=3;
    publisher=false;denied=false;duplicate=false;disabled=false;lateLoss=false;lateDisabled=false;rotate=false;
    wireFault=null;faultPath=null;raw=null;status=200;hold=null;started=null;clock=now;
    final auth=FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600);
    session=WorkspaceSession(auth,MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control','no-store');
      if(r.requestOptions.path==faultPath){
        if(wireFault=='cache')r.headers.set('Cache-Control','public');
        if(wireFault=='duplicate')r.headers.set('Cache-Control',['no-store','no-store']);
        if(wireFault=='age')r.headers.set('Age','5');
        if(wireFault=='length')r.headers.set('Content-Length','1');
        if(wireFault=='encoding')r.headers.set('Content-Encoding','br');
        if(wireFault=='range')r.headers.set('Content-Range','bytes 0-9/10');
        if(wireFault=='media')r.headers.set('Content-Type','text/html');
        if(wireFault=='oversize'){
          r.headers.set('Content-Encoding','gzip');r.headers.set('Content-Length','65537');
        }
      }
      h.next(r);
    }));
    adapter=_PreviewAdapter((r)async{
      if(r.method=='PUT'&&r.path=='$_path/publish'){
        expect(allowPublish,isTrue);expect(r.queryParameters,isEmpty);
        expect(r.followRedirects,isFalse);expect(r.headers['Cache-Control'],'no-store');
        expect(r.data,{'expectedRevision':3,'snapshotId':_draftId});
        raw={..._workspace(publisher:true,same:true),'revision':4,
          if(changedPublished)'published':_snapshot(_publicId,[_admissions])};
        if(lateWriteLoss){denied=true;}
        return dropReceipt?(503,null):(200,receiptFault??{'revision':4,'snapshotId':_draftId});
      }
      if(r.method=='PUT'){
        expect(allowWrites,isTrue);expect(r.path,_write);expect(r.queryParameters,isEmpty);
        expect(r.followRedirects,isFalse);expect(r.headers['Cache-Control'],'no-store');
        final data=r.data as Map<String,Object?>;
        expect(data.keys.toSet(),{'expectedRevision','blocks'});expect(data['expectedRevision'],baseRevision);
        final blocks=data['blocks'] as List<Object?>;
        raw={..._workspace(),'revision':baseRevision+1,'draft':_snapshot(_newId,blocks),
          if(baseRevision==0)'published':null,
          if(changedPublished)'published':_snapshot('946aa001-0000-4000-8000-000000000004',[_admissions])};
        if(lateWriteLoss){denied=true;}
        return dropReceipt?(503,null):(200,receiptFault??{'revision':baseRevision+1,'snapshotId':_newId});
      }
      expect(r.method,'GET');
      if(r.path==membershipPath){
        final member=denied?{...activeMember,'permissions':<String>[]}:publisher?_publisherMember:_draftMember;
        return (200,[member,if(duplicate)member]);
      }
      if(r.path==_cap||r.path==_path){
        expect(r.queryParameters,isEmpty);expect(r.followRedirects,isFalse);
        expect(r.headers['Cache-Control'],'no-store');
        expect(r.headers['Authorization'],startsWith('Bearer '));
      }
      if(r.path==_cap)return (disabled?403:200,{'enabled':true});
      if(r.path==_path){
        if(pointUnavailable&&raw is Map<String,Object?>&&(raw as Map<String,Object?>)['revision']==baseRevision+1){return (503,null);}
        started?.complete();await hold?.future;
        if(lateLoss)denied=true;
        if(lateDisabled)disabled=true;
        if(rotate)clock=now.add(const Duration(seconds:280));
        return (status,raw??_workspace(publisher:publisher));
      }
      return (404,null);
    });
    dio.httpClientAdapter=adapter;
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<PrivateHomepagePreview> read([SchoolMembership? school])=>
    directory.readPrivateHomepagePreview(school??_draftSchool,cancel:CancelToken());
  int gets()=>adapter.requests.where((r)=>r.path==_path).length;

  test('exact separate draft and stored published typed order without snapshot IDs or public fallback',()async{
    final result=await read();
    expect(result.revision,3);
    expect(result.sameStoredSnapshot,isFalse);
    expect(result.draft!.map((b)=>b.kind),[PrivateHomepageKind.faq,PrivateHomepageKind.about]);
    expect(result.draft!.first.entries.single.answer,'Synthetic answer');
    expect(result.published!.single.kind,PrivateHomepageKind.admissions);
    expect(result.toString(),isNot(contains(_draftId)));
    expect(result.toString(),isNot(contains(_publicId)));
    expect(adapter.requests.map((r)=>r.path),[membershipPath,_cap,_path,_cap,membershipPath]);
    publisher=true;
    raw=_workspace(publisher:true,same:true);
    final same=await read(_publisherSchool);
    expect(same.sameStoredSnapshot,isTrue);
    expect(same.draft!.last.heading,same.published!.last.heading);
    expect(gets(),2);
    expect(adapter.requests.every((r)=>r.method=='GET'&&!r.path.contains('/public/')),isTrue);
  });
  test('absent at revision zero differs from deliberately empty private snapshot',()async{
    raw={'revision':0,'draft':null,'published':null,'canDraft':true,'canPublish':false,'canWithdraw':false};
    final absent=await read();
    expect(absent.draft,isNull);expect(absent.published,isNull);
    raw={'revision':1,'draft':_snapshot(_draftId,[]),'published':null,
      'canDraft':true,'canPublish':false,'canWithdraw':false};
    final empty=await read();
    expect(empty.draft,isEmpty);expect(empty.published,isNull);
  });
  test('current exact role and module capability before and after, no fallback',()async{
    final unrelated=SchoolMembership.fromJson({...activeMember,'permissions':['website.pages.draft']});
    await expectLater(read(unrelated),failure(DirectoryFailureKind.forbidden));
    denied=true;await expectLater(read(),failure(DirectoryFailureKind.forbidden));
    denied=false;duplicate=true;await expectLater(read(),throwsA(isA<DirectoryFailure>()));
    duplicate=false;disabled=true;await expectLater(read(),failure(DirectoryFailureKind.forbidden));
    expect(gets(),0);
    disabled=false;lateDisabled=true;
    await expectLater(read(),failure(DirectoryFailureKind.forbidden));
    disabled=false;lateDisabled=false;lateLoss=true;
    await expectLater(read(),failure(DirectoryFailureKind.forbidden));
    expect(gets(),2);
  });
  test('reject altered pointers, duplicate/unsupported block type, invalid typed content and stale action flags',()async{
    for(final bad in [
      {..._workspace(),'revision':0},
      {..._workspace(),'draft':null},
      {..._workspace(),'published':_snapshot(_publicId,[])},
      {..._workspace(),'published':_snapshot(_draftId,[_about])},
      {..._workspace(),'draft':_snapshot('00000000-0000-0000-0000-000000000000',[_about])},
      {..._workspace(),'draft':_snapshot(_draftId,[_about,_about])},
      {..._workspace(),'draft':_snapshot(_draftId,[{..._about,'kind':'CONTACT'}])},
      {..._workspace(),'draft':_snapshot(_draftId,[{..._about,'body':'https://example.com'}])},
      {..._workspace(),'draft':_snapshot(_draftId,[{..._about,'heading':'<script>'}])},
      {..._workspace(),'draft':_snapshot(_draftId,[{..._faq,'entries':[]}])},
      {..._workspace(),'draft':_snapshot(_draftId,[{..._faq,'entries':List.filled(7,{'question':'Q','answer':'A'})}])},
      {..._workspace(),'canPublish':true},
      {..._workspace(),'canWithdraw':true},
      {..._workspace(),'schoolId':anotherSchoolId},
    ]){
      raw=bad;
      await expectLater(read(),failure(DirectoryFailureKind.invalidResponse));
    }
    raw=null;
    adapter.raw='{"revision":0,"revision":1,"draft":null,"published":null,"canDraft":true,"canPublish":false,"canWithdraw":false}';
    await expectLater(read(),failure(DirectoryFailureKind.invalidResponse));
  });
  test('malformed private wire at capability or workspace is not empty data',()async{
    for(final path in [_cap,_path]){
      faultPath=path;
      for(final bad in ['cache','duplicate','age','encoding','length','oversize','range','media']){
        wireFault=bad;
        await expectLater(read(),failure(DirectoryFailureKind.invalidResponse));
      }
    }
    faultPath=null;wireFault=null;
    for(final code in [206,302,401,403,404,503]){
      status=code;await expectLater(read(),throwsA(isA<DirectoryFailure>()));
    }
  });
  testWidgets('private homepage preview opens selected school and checks explicitly, then relock clears content', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_draftSchool.displayName));await tester.pumpAndSettle();
    Future<Finder> visible(String label,{double step=140}) async {
      final target=find.text(label);
      await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first);
      await tester.pump();
      expect(target.hitTestable(),findsOneWidget);
      return target.hitTestable();
    }
    await tester.tap(await visible('Preview private homepage snapshots'));await tester.pumpAndSettle();
    expect(adapter.requests.where((r)=>r.path==_cap||r.path==_path),isEmpty);
    expect(find.text('Private homepage snapshot preview'),findsOneWidget);
    final check=await visible('Check exact stored homepage snapshots');
    await tester.runAsync(()async{await tester.tap(check);});
    final ready=find.text('Private homepage snapshot comparison ready for this exact school.');
    for(var attempt=0;attempt<100;attempt++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump();
      if(ready.evaluate().isNotEmpty)break;
    }
    expect(ready,findsOneWidget);
    expect(find.byType(LinearProgressIndicator),findsNothing);
    final draft=find.text('Synthetic private description');
    await tester.scrollUntilVisible(draft,140,scrollable:find.byType(Scrollable).first);
    await tester.pump();expect(draft,findsOneWidget);
    final published=find.text('Synthetic admissions information');
    await tester.scrollUntilVisible(published,140,scrollable:find.byType(Scrollable).first);
    await tester.pump();expect(published,findsOneWidget);
    expect(adapter.requests.where((r)=>r.path==_path),hasLength(1));
    expect(adapter.requests.where((r)=>r.path==_cap),hasLength(2));
    expect(adapter.requests.where((r)=>r.path.contains('/public/')),isEmpty);
    expect(adapter.requests.every((r)=>r.method=='GET'),isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);
    expect(draft,findsNothing);expect(published,findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(_draftSchool.displayName),findsOneWidget);
    expect(adapter.requests.where((r)=>r.path==_path),hasLength(1));
  });

  test('late same-generation token rotation and raw relock withhold all content',()async{
    final generation=session.generation;
    rotate=true;await expectLater(read(),failure(DirectoryFailureKind.signInRequired));
    expect(session.generation,generation);
    expect((await session.access()).token,'access-rotated');
    rotate=false;hold=Completer<void>();started=Completer<void>();
    final pending=expectLater(read(),throwsA(isA<DirectoryFailure>()));
    await started!.future;session.suspendProtectedReads();hold!.complete();await pending;
    expect(gets(),2);
  });


  const proposed=<PrivateHomepageBlock>[
    (kind:PrivateHomepageKind.admissions,heading:'Admission dates',body:'Ask the school office',entries:[]),
    (kind:PrivateHomepageKind.faq,heading:'Questions',body:null,
      entries:[(question:'What is the programme',answer:'Updated synthetic answer')]),
  ];
  const proposedWire=[
    {'kind':'ADMISSIONS','heading':'Admission dates','body':'Ask the school office'},
    {'kind':'FAQ','heading':'Questions','entries':[{'question':'What is the programme','answer':'Updated synthetic answer'}]},
  ];
  Future<HomepageDraftAuthoring> openAuthor([SchoolMembership? school])=>
    directory.openHomepageDraftAuthoring(school??_draftSchool,cancel:CancelToken());
  Future<HomepageDraftAuthoring> reviewed()async{
    final review=await openAuthor();
    await directory.reviewHomepageDraft(_draftSchool,review,proposed,cancel:CancelToken());
    return review;
  }
  Future<HomepageDraftOutcome> confirmDraft(HomepageDraftAuthoring review,{bool confirmed=true,CancelToken? caller})=>
    directory.confirmHomepageDraft(_draftSchool,review,confirmed:confirmed,cancel:caller??CancelToken());
  Future<HomepageDraftOutcome> checkDraft(HomepageDraftAuthoring review)=>
    directory.checkHomepageDraft(_draftSchool,review,cancel:CancelToken());
  List<RequestOptions> writes()=>adapter.requests.where((r)=>r.method!='GET').toList();

  test('one reviewed private homepage draft write and exact current pointer readback',()async{
    allowWrites=true;
    final a=await reviewed(),b=await reviewed();
    expect(a.revision,3);
    expect(a.draft!.first.kind,PrivateHomepageKind.faq);
    expect(a.published!.single.kind,PrivateHomepageKind.admissions);
    expect(await confirmDraft(a,confirmed:false),HomepageDraftOutcome.notSent);
    expect(writes(),isEmpty);
    expect(await confirmDraft(a),HomepageDraftOutcome.recorded);
    expect(await confirmDraft(a),HomepageDraftOutcome.notSent);
    expect(await confirmDraft(b),HomepageDraftOutcome.notSent);
    expect(writes().single.data,{'expectedRevision':3,'blocks':proposedWire});
    expect(adapter.requests.where((r)=>r.path.contains('/public/')||r.path.endsWith('/publish')||r.path.endsWith('/withdraw')),isEmpty);
  });

  test('first private homepage draft at revision zero has no published pointer',()async{
    allowWrites=true;baseRevision=0;
    raw={'revision':0,'draft':null,'published':null,'canDraft':true,'canPublish':false,'canWithdraw':false};
    final author=await reviewed();
    expect(author.revision,0);expect(author.draft,isNull);expect(author.published,isNull);
    expect(await confirmDraft(author),HomepageDraftOutcome.recorded);
    expect(writes().single.data,{'expectedRevision':0,'blocks':proposedWire});
  });

  test('idle observed expiry scrubs homepage draft proposal without another request',()async{
    final author=await reviewed(),before=adapter.requests.length;
    clock=now.add(const Duration(minutes:10));expect(author.proposal,isNull);
    clock=now;expect(author.proposal,isNull);expect(author.draft,isNull);expect(author.published,isNull);
    expect(await confirmDraft(author),HomepageDraftOutcome.notSent);
    expect(await checkDraft(author),HomepageDraftOutcome.uncertain);
    expect(adapter.requests.length,before);expect(writes(),isEmpty);
  });

  test('reviewer-only grant never opens private homepage draft authoring',()async{
    publisher=true;
    final before=adapter.requests.length;
    await expectLater(openAuthor(_publisherSchool),failure(DirectoryFailureKind.forbidden));
    expect(adapter.requests.length,before);
    expect(writes(),isEmpty);
  });

  test('homepage draft rejects no-op and noncanonical links controls duplicate or empty blocks',()async{
    final a=await openAuthor();
    expect(reviewHomepageDraftBlocks(const []),isNull);
    expect(reviewHomepageDraftBlocks([proposed.first,proposed.first]),isNull);
    for(final raw in [' https://example.com',' Body','<script>','Line\nBreak','']){
      expect(reviewHomepageDraftBlocks([(kind:PrivateHomepageKind.about,heading:'About',body:raw,entries:const [])]),isNull);
    }
    await expectLater(directory.reviewHomepageDraft(_draftSchool,a,a.draft!,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(writes(),isEmpty);
    expect(directory.canConfirmHomepageDraft(_draftSchool,a),isFalse);
  });

  for(final loss in ['grant','module','revision','published']){
    test('fresh exact homepage draft reproof denies $loss before dispatch',()async{
      allowWrites=true;final a=await reviewed();
      if(loss=='grant'){denied=true;}
      else if(loss=='module'){disabled=true;}
      else if(loss=='revision'){raw={..._workspace(),'revision':4};}
      else{raw={..._workspace(),'published':_snapshot('946aa001-0000-4000-8000-000000000004',[_admissions])};}
      expect(await confirmDraft(a),HomepageDraftOutcome.notSent);
      expect(writes(),isEmpty);
      if(loss=='grant'||loss=='module'){
        expect(a.revision,isNull);expect(a.draft,isNull);expect(a.published,isNull);expect(a.proposal,isNull);
        expect(a.mayCheck,isFalse);denied=false;disabled=false;
        final before=adapter.requests.length;
        expect(await checkDraft(a),HomepageDraftOutcome.uncertain);
        expect(await confirmDraft(a),HomepageDraftOutcome.notSent);
        expect(adapter.requests.length,before);
      }
    });
  }

  for(final loss in ['lost receipt','malformed receipt','late grant','changed published']){
    test('homepage draft $loss remains uncertain without replay',()async{
      allowWrites=true;final a=await reviewed();
      if(loss=='lost receipt'){dropReceipt=true;}
      else if(loss=='malformed receipt'){receiptFault={'revision':4,'snapshotId':null};}
      else if(loss=='late grant'){lateWriteLoss=true;}
      else{changedPublished=true;}
      expect(await confirmDraft(a),HomepageDraftOutcome.uncertain);
      if(loss=='late grant'){
        expect(a.revision,isNull);expect(a.draft,isNull);expect(a.published,isNull);expect(a.proposal,isNull);
        expect(a.mayCheck,isFalse);denied=false;
        final before=adapter.requests.length;
        expect(await checkDraft(a),HomepageDraftOutcome.uncertain);
        expect(adapter.requests.length,before);
      }
      expect(await confirmDraft(a),HomepageDraftOutcome.notSent);
      expect(await checkDraft(a),HomepageDraftOutcome.uncertain);
      expect(writes(),hasLength(1));
    });
  }

  test('valid known homepage receipt allows only explicit read-only exact point check after temporary loss',()async{
    allowWrites=true;final a=await reviewed();pointUnavailable=true;
    expect(await confirmDraft(a),HomepageDraftOutcome.uncertain);
    expect(a.mayCheck,isTrue);pointUnavailable=false;
    final before=adapter.requests.length;
    expect(await checkDraft(a),HomepageDraftOutcome.observed);
    expect(adapter.requests.skip(before).every((r)=>r.method=='GET'),isTrue);
    expect(adapter.requests.skip(before).where((r)=>r.path==_path),hasLength(1));
    expect(await confirmDraft(a),HomepageDraftOutcome.notSent);
    expect(writes(),hasLength(1));
  });

  for(final loss in ['grant','module','sign-in']){
    test('known homepage receipt verification permanently closes on explicit $loss denial',()async{
      allowWrites=true;final a=await reviewed();pointUnavailable=true;
      expect(await confirmDraft(a),HomepageDraftOutcome.uncertain);expect(a.mayCheck,isTrue);
      pointUnavailable=false;
      if(loss=='grant'){denied=true;}
      else if(loss=='module'){disabled=true;}
      else{status=401;}
      expect(await checkDraft(a),HomepageDraftOutcome.uncertain);
      expect(a.revision,isNull);expect(a.draft,isNull);expect(a.published,isNull);expect(a.proposal,isNull);
      expect(a.mayCheck,isFalse);denied=false;disabled=false;status=200;
      final before=adapter.requests.length;
      expect(await checkDraft(a),HomepageDraftOutcome.uncertain);
      expect(await confirmDraft(a),HomepageDraftOutcome.notSent);
      expect(adapter.requests.length,before);expect(writes(),hasLength(1));
    });
  }

  for(final loss in ['expiry','rotation']){
    test('held homepage draft response detaches on $loss and cannot revive or resend',()async{
      allowWrites=true;final a=await reviewed();
      final lease=await session.access(),caller=CancelToken();
      final listening=Completer<void>(),detached=Completer<void>(),prefix=Completer<void>();
      var delivered=0;
      final stream=StreamController<Uint8List>.broadcast(
        onListen:(){if(!listening.isCompleted)listening.complete();},
        onCancel:(){if(!detached.isCompleted)detached.complete();},
      );
      dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
        if(response.requestOptions.path==_write){
          response.data=ResponseBody(stream.stream.map((chunk){
            delivered++;if(!prefix.isCompleted)prefix.complete();return chunk;
          }),200,headers:{'content-type':['application/json'],'cache-control':['no-store']});
        }
        handler.next(response);
      }));
      final pending=confirmDraft(a,caller:caller);
      try{
        await listening.future.timeout(const Duration(seconds:2));
        stream.add(Uint8List.fromList('{"revision":4,'.codeUnits));
        await prefix.future.timeout(const Duration(seconds:2));
        expect(delivered,1);
        if(loss=='expiry'){clock=now.add(const Duration(minutes:10));expect(a.proposal,isNull);}
        else{await session.access(rejected:lease);}
        expect(await pending.timeout(const Duration(seconds:2)),HomepageDraftOutcome.uncertain);
        await detached.future.timeout(const Duration(seconds:2));
        expect(stream.hasListener,isFalse);expect(caller.isCancelled,isFalse);expect(a.proposal,isNull);
        clock=now;stream.add(Uint8List.fromList('"snapshotId":"$_newId"}'.codeUnits));
        await Future<void>.delayed(Duration.zero);expect(delivered,1);expect(a.proposal,isNull);
        final before=adapter.requests.length;
        expect(await confirmDraft(a),HomepageDraftOutcome.notSent);expect(await checkDraft(a),HomepageDraftOutcome.uncertain);
        expect(adapter.requests.length,before);expect(writes(),hasLength(1));
      }finally{await stream.close().timeout(const Duration(seconds:2));}
    });
  }

  for(final save in [false,true]){
  testWidgets('private homepage draft typed review ${save?'confirms exact write once':'opens without any write'}',(tester)async{
    allowWrites=true;
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();await tester.tap(find.text(_draftSchool.displayName));await tester.pumpAndSettle();
    Future<Finder> visible(Finder target)async{
      if(target.hitTestable().evaluate().isEmpty){
        await tester.scrollUntilVisible(target,140,scrollable:find.byType(Scrollable).first);
        await tester.pump();
      }
      expect(target.hitTestable(),findsOneWidget);return target.hitTestable();
    }
    Future<void> shown(String text)async{
      for(var attempt=0;attempt<100;attempt++){
        await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
        await tester.pump(const Duration(milliseconds:20));
        if(find.text(text).evaluate().isNotEmpty)break;
      }
      expect(find.text(text),findsOneWidget);
    }
    await tester.tap(await visible(find.text('Preview private homepage snapshots')));await tester.pumpAndSettle();
    final author=await visible(find.text('Author exact private homepage draft'));
    await tester.runAsync(()async{await tester.tap(author);});
    await shown('Reviewed stored pointer revision: 3');
    final field=await visible(find.widgetWithText(TextField,'About text'));
    await tester.enterText(field,'Updated synthetic private description');await tester.pumpAndSettle();
    final prepare=await visible(find.text('Review exact homepage draft'));
    await tester.runAsync(()async{await tester.tap(prepare);});await shown('Reviewed new private draft');
    expect(find.text('Updated synthetic private description'),findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Save private homepage draft once')).onPressed,isNull);
    expect(writes(),isEmpty);
    if(save){
      await tester.tap(await visible(find.text('Confirm this exact new private homepage draft once')));
      await tester.pumpAndSettle();
      final send=await visible(find.text('Save private homepage draft once'));
      await tester.runAsync(()async{await tester.tap(send);});
      await shown('Exact new private draft receipt and current readback matched. Nothing was published or sent.');
      expect(writes().single.data,{'expectedRevision':3,'blocks':[_faq,{..._about,'body':'Updated synthetic private description'}]});
      expect(find.text('Save private homepage draft once'),findsNothing);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
  }

  Future<HomepagePublicationReview> publication()async{
    publisher=true;allowPublish=true;
    return directory.openHomepagePublicationReview(_publisherSchool,cancel:CancelToken());
  }
  Future<HomepagePublishOutcome> publish(HomepagePublicationReview review,{bool confirmed=true})=>
    directory.confirmHomepagePublication(_publisherSchool,review,confirmed:confirmed,cancel:CancelToken());
  Future<HomepagePublishOutcome> checkPublication(HomepagePublicationReview review)=>
    directory.checkHomepagePublication(_publisherSchool,review,cancel:CancelToken());
  test('independent publisher reviews exact existing draft, confirms once and observes exact pointer',()async{
    final review=await publication();
    expect(review.revision,3);
    expect(review.draft!.map((r)=>r.kind),[PrivateHomepageKind.faq,PrivateHomepageKind.about]);
    expect(review.published!.single.kind,PrivateHomepageKind.admissions);
    expect(await publish(review,confirmed:false),HomepagePublishOutcome.notSent);
    expect(writes(),isEmpty);
    expect(await publish(review),HomepagePublishOutcome.recorded);
    expect(writes().single.path,'$_path/publish');
    expect(writes().single.data,{'expectedRevision':3,'snapshotId':_draftId});
    expect(gets(),3);
    expect(await publish(review),HomepagePublishOutcome.notSent);
    expect(writes(),hasLength(1));
    review.forget();expect(review.draft,isNull);
  });
  test('publisher cannot review when native exact publication proof is unavailable',()async{
    publisher=true;raw={..._workspace(publisher:true),'canPublish':false};
    await expectLater(directory.openHomepagePublicationReview(_publisherSchool,cancel:CancelToken()),throwsA(anything));
    expect(writes(),isEmpty);
  });
  for(final change in ['revision','grant','module','publish proof']){
    test('fresh publication review no longer matches $change and does not send',()async{
      final review=await publication();
      if(change=='revision'){raw={..._workspace(publisher:true),'revision':4};}
      else if(change=='grant'){denied=true;}
      else if(change=='module'){disabled=true;}
      else{raw={..._workspace(publisher:true),'canPublish':false};}
      expect(await publish(review),HomepagePublishOutcome.notSent);
      expect(writes(),isEmpty);
    });
  }
  for(final loss in ['missing receipt','wrong receipt','changed pointer','late grant']){
    test('publication $loss remains unconfirmed with no repeated request',()async{
      final review=await publication();
      if(loss=='missing receipt'){dropReceipt=true;}
      else if(loss=='wrong receipt'){receiptFault={'revision':4,'snapshotId':_publicId};}
      else if(loss=='changed pointer'){changedPublished=true;}
      else{lateWriteLoss=true;}
      expect(await publish(review),HomepagePublishOutcome.uncertain);
      expect(review.mayCheck,isFalse);
      expect(await checkPublication(review),HomepagePublishOutcome.uncertain);
      expect(await publish(review),HomepagePublishOutcome.notSent);
      expect(writes(),hasLength(1));
    });
  }
  test('known exact publication receipt permits explicit current readback only',()async{
    final review=await publication();pointUnavailable=true;
    expect(await publish(review),HomepagePublishOutcome.uncertain);
    expect(review.mayCheck,isTrue);
    pointUnavailable=false;
    final before=adapter.requests.length;
    expect(await checkPublication(review),HomepagePublishOutcome.observed);
    expect(adapter.requests.skip(before).every((r)=>r.method=='GET'),isTrue);
    expect(await publish(review),HomepagePublishOutcome.notSent);
    expect(writes(),hasLength(1));
  });
  test('relocking retires publisher review and cancels its pending read without publication',()async{
    final review=await publication();
    hold=Completer<void>();started=Completer<void>();
    final pending=publish(review);
    try{
      await started!.future.timeout(const Duration(seconds:2));
      session.suspendProtectedReads();
      hold!.complete();
      expect(await pending.timeout(const Duration(seconds:2)),HomepagePublishOutcome.notSent);
      expect(review.draft,isNull);expect(review.published,isNull);
      expect(await publish(review),HomepagePublishOutcome.notSent);
      expect(writes(),isEmpty);
    }finally{if(!hold!.isCompleted){hold!.complete();}}
  });

  testWidgets('independent homepage publisher sees exact review and confirms only once',(tester)async{
    publisher=true;allowPublish=true;
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();await tester.tap(find.text(_publisherSchool.displayName));await tester.pumpAndSettle();
    Future<Finder> visible(Finder target)async{
      if(target.hitTestable().evaluate().isEmpty){
        await tester.scrollUntilVisible(target,140,scrollable:find.byType(Scrollable).first);
        await tester.pump();
      }
      expect(target.hitTestable(),findsOneWidget);return target.hitTestable();
    }
    Future<void> shown(String text)async{
      for(var attempt=0;attempt<100;attempt++){
        await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
        await tester.pump(const Duration(milliseconds:20));
        if(find.text(text).evaluate().isNotEmpty)break;
      }
      expect(find.text(text),findsOneWidget);
    }
    await tester.tap(await visible(find.text('Preview private homepage snapshots')));await tester.pumpAndSettle();
    expect(find.text('Author exact private homepage draft'),findsNothing);
    final open=await visible(find.text('Review exact homepage publication'));
    await tester.runAsync(()async{await tester.tap(open);});
    await shown('Reviewed publication revision: 3');
    expect(find.text('Questions'),findsOneWidget);
    final disabledSend=find.widgetWithText(FilledButton,'Publish exact reviewed homepage draft once');
    await tester.scrollUntilVisible(disabledSend,140,scrollable:find.byType(Scrollable).first);
    await tester.pump();
    expect(disabledSend,findsOneWidget);
    expect(tester.widget<FilledButton>(disabledSend).onPressed,isNull);
    expect(writes(),isEmpty);
    final confirmation=find.text('Confirm this exact saved homepage draft for publication once');
    if(confirmation.hitTestable().evaluate().isEmpty){
      await tester.scrollUntilVisible(confirmation,-140,scrollable:find.byType(Scrollable).first);
      await tester.pump();
    }
    await tester.tap(await visible(confirmation));
    await tester.pumpAndSettle();
    final send=await visible(find.text('Publish exact reviewed homepage draft once'));
    await tester.runAsync(()async{await tester.tap(send);});
    await shown('Exact publication receipt and stored pointer readback matched. Public visibility was not verified.');
    expect(writes().single.data,{'expectedRevision':3,'snapshotId':_draftId});
    expect(find.text('Publish exact reviewed homepage draft once'),findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

}
