import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState,Scrollable,TextField,LinearProgressIndicator;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'my_children_test.dart' show activeMember,membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter,failure,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _grant='helpdesk.categories.manage';
const _root='/api/v1/schools/$schoolId/helpdesk';
const _list='$_root/categories',_cap='$_root/capabilities';
const _id='abcd1234-0000-4000-8000-000000000001';
const _point='$_list/$_id';
final _member={...activeMember,'permissions':[_grant]};
final _school=SchoolMembership.fromJson(_member);
const _old='Synthetic original category',_new='Synthetic replacement category';
Map<String,Object?> _row({int rev=2,String label=_old,bool enabled=true})=>{
  'id':_id,'code':'DEVICE','label':label,'enabled':enabled,'revision':rev,
};
Map<String,Object?> _pageRow(int n)=>{..._row(),
  'id':'abcd1234-0000-4000-8000-${n.toString().padLeft(12,'0')}','code':'CATEGORY_$n'};

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter api;
  late Map<String,Object?> point;
  late DateTime clock;
  Object? pageOverride,wrongReceipt;
  String? wireFault;
  bool denied=false,duplicate=false,capable=true,lost=false,loseAfterPut=false,
      rotateAfterPut=false,loseAfterPoint=false;
  Completer<void>? held,started;
  int puts=0;
  setUp(()async{
    point=_row();clock=now;pageOverride=null;wrongReceipt=null;wireFault=null;
    denied=false;duplicate=false;capable=true;lost=false;loseAfterPut=false;
    rotateAfterPut=false;loseAfterPoint=false;held=null;started=null;puts=0;
    final auth=FakeAuth()..onRefresh=(_)=>issued('category-rotated',expires:600);
    session=WorkspaceSession(auth,MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control','no-store');
      if(r.requestOptions.path==_point){
        if(wireFault=='age')r.headers.set('Age','8');
        if(wireFault=='duplicate')r.headers.set('Cache-Control',['no-store','no-store']);
        if(wireFault=='length')r.headers.set('Content-Length','2');
        if(wireFault=='encoding')r.headers.set('Content-Encoding','br');
        if(wireFault=='large'){
          r.headers.set('Content-Encoding','gzip');
          r.headers.set('Content-Length','32769');
        }
      }
      h.next(r);
    }));
    api=DirectoryAdapter((r)async{
      if(r.path==membershipPath){
        final row=denied?{..._member,'permissions':['helpdesk.queue.manage']}:_member;
        return (200,[row,if(duplicate)row]);
      }
      expect(r.followRedirects,isFalse);
      expect(r.headers['Cache-Control'],'no-store');
      expect(r.headers['Authorization'],startsWith('Bearer '));
      if(r.path==_cap){
        expect(r.method,'GET');expect(r.queryParameters,isEmpty);
        return (200,{'canRead':true,'canManage':true,'canConfigure':capable});
      }
      if(r.path==_list){
        expect(r.method,'GET');expect(r.queryParameters['limit'],20);
        expect(r.data,isNull);
        return (200,pageOverride??[point]);
      }
      if(r.path!=_point)return (404,null);
      expect(r.queryParameters,isEmpty);
      if(r.method=='GET'){
        if(loseAfterPoint)denied=true;
        return (200,point);
      }
      expect(r.method,'PUT');
      final body=r.data as Map<String,Object?>;
      expect(body.keys.toSet(),{'label','enabled','expectedRevision'});
      expect(body['expectedRevision'],point['revision']);
      puts++;
      point={...point,'label':body['label'],'enabled':body['enabled'],
        'revision':(point['revision'] as int)+1};
      started?.complete();await held?.future;
      if(loseAfterPut)denied=true;
      if(rotateAfterPut)clock=now.add(const Duration(seconds:280));
      return lost?(503,null):(200,wrongReceipt??point);
    });
    dio.httpClientAdapter=api;directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<ReviewedHelpdeskCategoryPage> page([SchoolMembership? school,ReviewedHelpdeskCategoryChoice? after])=>
    directory.reviewedHelpdeskCategoryPage(school??_school,after:after,cancel:CancelToken());
  Future<ReviewedHelpdeskCategoryBasis> review([ReviewedHelpdeskCategoryChoice? choice])async=>
    directory.reviewHelpdeskCategory(_school,choice??(await page()).rows.single,cancel:CancelToken());
  ReviewedHelpdeskCategoryIntent prepare(ReviewedHelpdeskCategoryBasis b,[String label=_new,bool enabled=false])=>
    directory.prepareHelpdeskCategory(_school,b,label,enabled)!;
  Future<ReviewedHelpdeskCategoryOutcome> confirm(ReviewedHelpdeskCategoryIntent i)=>
    directory.confirmHelpdeskCategory(_school,i,cancel:CancelToken());
  Future<ReviewedHelpdeskCategoryOutcome> check(ReviewedHelpdeskCategoryIntent i)=>
    directory.checkHelpdeskCategory(_school,i,cancel:CancelToken());

  test('explicit scoped page, exact selected category point, one confirmed CAS and point readback',()async{
    final p=await page();
    expect(p.rows.single.label,_old);expect(p.rows.single.code,'DEVICE');
    expect(p.rows.single.revision,2);expect(p.next,isNull);
    expect(api.requests.where((r)=>r.path==_point),isEmpty);
    final basis=await review(p.rows.single);
    expect(basis.enabled,isTrue);expect(basis.revision,2);
    for(final label in ['',' $_new','$_new\n','$_new\t','x'.padRight(121,'x')]){
      expect(directory.prepareHelpdeskCategory(_school,basis,label,false),isNull);
    }
    expect(directory.prepareHelpdeskCategory(_school,basis,_old,true),isNull);
    expect(reviewedHelpdeskCategoryLabel('Synthetic \u{1f642} label'),isTrue);
    expect(reviewedHelpdeskCategoryLabel(String.fromCharCode(0xd800)),isFalse);
    final intent=prepare(basis),stale=prepare(basis,'Another label');
    expect(puts,0);
    expect(await confirm(intent),ReviewedHelpdeskCategoryOutcome.recorded);
    expect(point,_row(rev:3,label:_new,enabled:false));
    expect(api.requests.where((r)=>r.path==_point&&r.method=='GET'),hasLength(3));
    expect(await confirm(intent),ReviewedHelpdeskCategoryOutcome.notSent);
    expect(api.requests.where((r)=>r.path==_point&&r.method=='GET'),hasLength(3));
    expect(await confirm(stale),ReviewedHelpdeskCategoryOutcome.notSent);
    expect(api.requests.where((r)=>r.path==_point&&r.method=='GET'),hasLength(4));
    expect(point,_row(rev:3,label:_new,enabled:false));
    expect(puts,1);
    expect(api.requests.where((r)=>r.method=='PUT').single.path,_point);
    expect(api.requests.where((r)=>r.path.contains('/queue')||r.path.contains('/tickets')),isEmpty);
    expect(await confirm(prepare(await review(),'Another label',true)),ReviewedHelpdeskCategoryOutcome.recorded);
    expect(puts,2);
  });

  test('strict bounded page cursor belongs to exact school/bearer and ordered rows',()async{
    pageOverride=List.generate(20,(n)=>_pageRow(n+1));
    final first=await page();
    expect(first.rows.length,20);expect(first.next,isNotNull);
    pageOverride=[_pageRow(21)];
    expect((await page(_school,first.next)).rows.single.code,'CATEGORY_21');
    expect(api.requests.where((r)=>r.path==_list).last.queryParameters['after'],_pageRow(20)['id']);
    for(final invalid in [
      [_pageRow(3),_pageRow(2)],
      [_pageRow(1),{..._pageRow(2),'code':'CATEGORY_1'}],
      [{..._pageRow(1),'id':'00000000-0000-0000-0000-000000000000'}],
      List.generate(21,(n)=>_pageRow(n+1)),
    ]){
      pageOverride=invalid;
      await expectLater(page(),failure(DirectoryFailureKind.invalidResponse));
    }
    expect(puts,0);
  });

  test('queue grants, duplicate scope, module denial and late role loss never authorize edits',()async{
    final queueOnly=SchoolMembership.fromJson({..._member,'permissions':['helpdesk.queue.manage']});
    await expectLater(page(queueOnly),failure(DirectoryFailureKind.forbidden));
    expect(api.requests,isEmpty);
    duplicate=true;
    await expectLater(page(),throwsA(isA<DirectoryFailure>()));
    duplicate=false;capable=false;
    await expectLater(page(),failure(DirectoryFailureKind.forbidden));
    capable=true;
    final choice=(await page()).rows.single;
    loseAfterPoint=true;
    await expectLater(review(choice),failure(DirectoryFailureKind.forbidden));
    denied=false;loseAfterPoint=false;
    final basis=await review();
    denied=true;
    expect(await confirm(prepare(basis)),ReviewedHelpdeskCategoryOutcome.notSent);
    denied=false;
    final fresh=prepare(await review());loseAfterPut=true;
    expect(await confirm(fresh),ReviewedHelpdeskCategoryOutcome.uncertain);
    expect(await check(fresh),ReviewedHelpdeskCategoryOutcome.uncertain);
    expect(puts,1);
  });

  test('point identity, exact immutable code, revision, label and strict wire fail closed',()async{
    final choice=(await page()).rows.single;
    for(final invalid in [
      {..._row(),'id':'abcd1234-0000-4000-8000-000000000009'},
      {..._row(),'code':'OTHER'},
      {..._row(),'revision':3},
      {..._row(),'enabled':false},
      {..._row(),'label':'Different label'},
      {..._row(),'extra':true},
      {..._row(),'revision':9007199254740992},
    ]){
      point=invalid;
      await expectLater(review(choice),throwsA(isA<DirectoryFailure>()));
    }
    point=_row();
    for(final fault in ['age','duplicate','length','encoding','large']){
      wireFault=fault;
      await expectLater(review(choice),failure(DirectoryFailureKind.invalidResponse));
    }
    wireFault=null;
    final intent=prepare(await review(choice));
    point=_row(rev:3);
    expect(await confirm(intent),ReviewedHelpdeskCategoryOutcome.notSent);
    expect(puts,0);
  });

  test('one uncertain CAS fences competing intents; explicit fresh point observation is noncausal',()async{
    final basis=await review(),intent=prepare(basis),stale=prepare(basis,'Alternate label');
    lost=true;
    expect(await confirm(intent),ReviewedHelpdeskCategoryOutcome.uncertain);
    expect(await confirm(stale),ReviewedHelpdeskCategoryOutcome.notSent);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(await check(intent),ReviewedHelpdeskCategoryOutcome.observed);
    expect(puts,1);
    lost=false;
    expect(await confirm(stale),ReviewedHelpdeskCategoryOutcome.notSent);
    expect(await confirm(prepare(await review(),'Alternate label')),ReviewedHelpdeskCategoryOutcome.recorded);
    expect(puts,2);
  });

  test('contradictory exact next or later current revision never releases held fence',()async{
    final intent=prepare(await review());lost=true;
    expect(await confirm(intent),ReviewedHelpdeskCategoryOutcome.uncertain);
    expect(intent.mayCheck,isTrue);
    point=_row(rev:3,label:'Other exact revision',enabled:false);
    expect(await check(intent),ReviewedHelpdeskCategoryOutcome.uncertain);
    expect(intent.mayCheck,isFalse);
    point=_row(rev:3,label:_new,enabled:false);
    expect(await check(intent),ReviewedHelpdeskCategoryOutcome.uncertain);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(puts,1);
  });

  test('later current revision followed by regression cannot be proof',()async{
    final intent=prepare(await review());lost=true;
    expect(await confirm(intent),ReviewedHelpdeskCategoryOutcome.uncertain);
    point=_row(rev:4,label:_new,enabled:false);
    expect(await check(intent),ReviewedHelpdeskCategoryOutcome.uncertain);
    point=_row(rev:3,label:_new,enabled:false);
    expect(await check(intent),ReviewedHelpdeskCategoryOutcome.uncertain);
    expect(puts,1);
  });

  test('malformed receipt is not success; fresh exact current GET can observe',()async{
    wrongReceipt={..._row(rev:3,label:_new,enabled:false),'extra':true};
    final intent=prepare(await review());
    expect(await confirm(intent),ReviewedHelpdeskCategoryOutcome.uncertain);
    expect(await check(intent),ReviewedHelpdeskCategoryOutcome.observed);
    expect(puts,1);
  });

  test('raw relock during dispatch prevents result and additional save',()async{
    final intent=prepare(await review());
    held=Completer<void>();started=Completer<void>();
    final pending=confirm(intent);await started!.future;
    final epoch=session.suspendProtectedReads();held!.complete();
    expect(await pending,ReviewedHelpdeskCategoryOutcome.uncertain);
    expect(await check(intent),ReviewedHelpdeskCategoryOutcome.uncertain);
    await session.resumeProtectedReads(epoch,revalidate:false);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(await confirm(intent),ReviewedHelpdeskCategoryOutcome.notSent);expect(puts,1);
  });

  test('same-generation bearer rotation invalidates current known selection and held send',()async{
    final intent=prepare(await review()),generation=session.generation;
    rotateAfterPut=true;
    expect(await confirm(intent),ReviewedHelpdeskCategoryOutcome.uncertain);
    expect(session.generation,generation);
    expect((await session.access()).token,'category-rotated');
    expect(await check(intent),ReviewedHelpdeskCategoryOutcome.uncertain);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(puts,1);
  });
  testWidgets('existing category list opens separate explicit current review and one save; return and relock clear',
    (tester)async{
      await tester.pumpWidget(ProviderScope(overrides:[
        workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
      ],child:const EduverseApp(initialLocation:'/workspace')));
      await tester.pumpAndSettle();
      Future<void> expose(Finder target,{double step=140})async{
        if(target.hitTestable().evaluate().isEmpty){
          await tester.scrollUntilVisible(target.hitTestable(),step,
            scrollable:find.byType(Scrollable).first,maxScrolls:35);
          await tester.pump();
        }
        expect(target.hitTestable(),findsOneWidget);
      }
      Future<void> tap(String label,Finder expected,{double step=140,bool scrollExpected=false})async{
        final target=find.text(label);
        await expose(target,step:step);
        await tester.runAsync(()async{await tester.tap(target.hitTestable());});
        for(var i=0;i<100;i++){
          await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
          await tester.pump(const Duration(milliseconds:10));
          if(expected.evaluate().isNotEmpty){break;}
        }
        if(scrollExpected)await expose(expected,step:step);
        expect(scrollExpected?expected.hitTestable():expected,findsOneWidget);
      }
      int pages()=>api.requests.where((q)=>q.path==_list).length;
      int points()=>api.requests.where((q)=>q.path==_point).length;
      await tap('Oak Grove',find.text('School tools · Read only'));
      await tap('Helpdesk categories',find.text('Refresh categories'),scrollExpected:true);
      expect(pages(),1);expect(points(),0);expect(puts,0);
      await expose(find.text(_old));
      await tap('Review category settings',find.text('Review existing helpdesk category'),step:-140);
      expect(pages(),1);expect(points(),0);expect(puts,0);expect(find.byType(TextField),findsNothing);
      await tap('Load current categories for review',find.text(_old),scrollExpected:true);
      expect(pages(),2);expect(points(),0);expect(puts,0);
      await tap(_old,find.text('Current label: $_old'),scrollExpected:true);
      expect(points(),1);expect(puts,0);
      final input=find.byType(TextField);
      await expose(input);
      await tester.enterText(input,_new);
      await tester.pump();
      await tap('Enable this category for new use',find.text('Review exact category change'),scrollExpected:true);
      await tap('Review exact category change',find.text('Reviewed label: $_new'),scrollExpected:true);
      expect(puts,0);
      await tap('Confirm this exact category change once',find.text('Save reviewed category once'),scrollExpected:true);
      expect(puts,0);
      await tap('Save reviewed category once',find.text('The exact saved category and fresh current readback matched at this check.'));
      expect(find.byType(LinearProgressIndicator),findsNothing);
      expect(puts,1);expect(point,_row(rev:3,label:_new,enabled:false));
      await tap('Return to helpdesk categories',find.text('Refresh categories'),step:-140);
      expect(find.text('Review existing helpdesk category'),findsNothing);
      await expose(find.text(_new));
      await tap('Review category settings',find.text('Review existing helpdesk category'),step:-140);
      await tap('Load current categories for review',find.text(_new),scrollExpected:true);
      await tap(_new,find.text('Current label: $_new'),scrollExpected:true);
      expect(find.text(_id),findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(find.text('Workspace hidden'),findsOneWidget);
      expect(find.byType(TextField),findsNothing);
      expect(find.text('Current label: $_new'),findsNothing);
      expect(puts,1);
    });

}
