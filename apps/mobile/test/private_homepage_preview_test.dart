import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState, LinearProgressIndicator, Scrollable;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'my_children_test.dart' show activeMember,membershipPath,anotherSchoolId;
import 'workspace_directory_test.dart' show DirectoryAdapter,failure,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _draftGrant='website.homepage.draft',_publishGrant='website.homepage.publish';
const _path='/api/v1/schools/$schoolId/website/homepage',_cap='$_path/capabilities';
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
  Completer<void>? hold,started;
  setUp(()async{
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
}
