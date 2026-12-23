import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/library_navigation_capability.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState,Scrollable,LinearProgressIndicator;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'my_children_test.dart' show activeMember,membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter,failure,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _base='/api/v1/schools/$schoolId/library/books';
const _id='ad510321-0000-4000-8000-000000000001';
const _point='$_base/$_id',_state='$_point/state';
const _title='Synthetic title',_author='Synthetic author',_isbn='9780306406157';
final _member={...activeMember,'permissions':['library.manage']};
final _school=SchoolMembership.fromJson(_member);
Map<String,Object?> _row({String state='DRAFT',int rev=2,int copies=2,int available=1,
    String? author=_author,String? isbn=_isbn})=>{
  'id':_id,'title':_title,'author':author,'isbn':isbn,'state':state,'revision':rev,
  'activeCopies':copies,'availableCopies':available,
};

void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter api;
  late DateTime clock;
  late Map<String,Object?> current;
  Object? receiptOverride,pointOverride;
  bool granted=true,duplicate=false,lost=false,lateLoss=false,rotate=false,loseAfterPoint=false;
  String? fault;
  Completer<void>? held,started;
  int puts=0;
  setUp(()async{
    clock=now;current=_row();receiptOverride=null;pointOverride=null;
    granted=true;duplicate=false;lost=false;lateLoss=false;rotate=false;loseAfterPoint=false;
    fault=null;held=null;started=null;puts=0;
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('library-rotated',expires:600),MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control','no-store');
      if(r.requestOptions.path==_point){
        if(fault=='age')r.headers.set('Age','3');
        if(fault=='cache')r.headers.set('Cache-Control',['no-store','no-store']);
        if(fault=='length')r.headers.set('Content-Length','1');
        if(fault=='encoding')r.headers.set('Content-Encoding','br');
      }
      h.next(r);
    }));
    api=DirectoryAdapter((r)async{
      if(r.path==membershipPath){
        final member=granted?_member:{..._member,'permissions':['library.read']};
        return (200,[member,if(duplicate)member]);
      }
      if(r.path=='/api/v1/schools/$schoolId/my-library/capability')return (200,{'enabled':true});
      if(r.path==_base)return (200,[current]);
      expect(r.followRedirects,isFalse);expect(r.queryParameters,isEmpty);
      expect(r.headers['Cache-Control'],'no-store');
      expect(r.headers['Authorization'],startsWith('Bearer '));
      if(r.path==_point){
        expect(r.method,'GET');
        if(loseAfterPoint)granted=false;
        return (200,pointOverride??current);
      }
      if(r.path!=_state)return (404,null);
      expect(r.method,'PUT');
      expect(r.data,{'state':'PUBLISHED','expectedRevision':current['revision']});
      expect(current['state'],'DRAFT');
      puts++;
      current={...current,'state':'PUBLISHED','revision':(current['revision'] as int)+1,
        'activeCopies':3,'availableCopies':2};
      started?.complete();await held?.future;
      if(lateLoss)granted=false;
      if(rotate)clock=now.add(const Duration(seconds:280));
      return lost?(503,null):(200,receiptOverride??{...current,'availableCopies':1});
    });
    dio.httpClientAdapter=api;directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<StaffCatalogBook> selected()async=>
    (await directory.staffLibraryBooks(_school,cancel:CancelToken())).rows.single;
  Future<LibraryTitlePublicationReview> review([StaffCatalogBook? book])async=>
    directory.reviewLibraryTitlePublication(_school,book??await selected(),cancel:CancelToken());
  LibraryTitlePublicationIntent prepare(LibraryTitlePublicationReview r)=>
    directory.prepareLibraryTitlePublication(_school,r)!;
  Future<LibraryTitlePublicationOutcome> confirm(LibraryTitlePublicationIntent i)=>
    directory.confirmLibraryTitlePublication(_school,i,cancel:CancelToken());
  Future<LibraryTitlePublicationOutcome> check(LibraryTitlePublicationIntent i)=>
    directory.checkLibraryTitlePublication(_school,i,cancel:CancelToken());

  test('manager-only title review, exact unchanged metadata, one CAS; volatile counts are not identity',()async{
    final choice=await selected();
    pointOverride=_row(copies:9007199254740992,available:9007199254740991);
    final r=await review(choice);
    expect(r.title,_title);expect(r.author,_author);expect(r.isbn,_isbn);expect(r.revision,2);
    pointOverride=null;
    final i=prepare(r),competing=prepare(r);
    expect(puts,0);
    expect(await confirm(i),LibraryTitlePublicationOutcome.recorded);
    expect(puts,1);expect(current,_row(state:'PUBLISHED',rev:3,copies:3,available:2));
    expect(api.requests.where((q)=>q.path==_point),hasLength(3));
    expect(await confirm(i),LibraryTitlePublicationOutcome.notSent);
    expect(api.requests.where((q)=>q.path==_point),hasLength(3));
    expect(await confirm(competing),LibraryTitlePublicationOutcome.notSent);
    expect(api.requests.where((q)=>q.path==_point),hasLength(4));
    expect(puts,1);expect(current,_row(state:'PUBLISHED',rev:3,copies:3,available:2));
    expect(api.requests.where((q)=>q.method=='PUT').single.path,_state);
    expect(api.requests.where((q)=>q.path.contains('/copies')||q.path.contains('/loans')),isEmpty);
  });

  test('nullable metadata is preserved exactly; published and archived choices cannot review',()async{
    current=_row(author:null,isbn:null);
    final r=await review();
    expect(r.author,isNull);expect(r.isbn,isNull);
    expect(await confirm(prepare(r)),LibraryTitlePublicationOutcome.recorded);
    expect(current['author'],isNull);expect(current['isbn'],isNull);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    current=_row(state:'ARCHIVED',rev:4);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(puts,1);
  });

  test('reader-only or duplicate exact membership and late manage loss deny',()async{
    final choice=await selected();
    final reader=SchoolMembership.fromJson({..._member,'permissions':['library.read']});
    // The existing catalogue scope is bound to the exact school object.
    final beforeForeignChoice=api.requests.length;
    await expectLater(directory.reviewLibraryTitlePublication(reader,choice,cancel:CancelToken()),
      failure(DirectoryFailureKind.signInRequired));
    expect(api.requests,hasLength(beforeForeignChoice));
    // A reader's own current typed selection still lacks literal management.
    granted=false;
    final readerChoice=(await directory.staffLibraryBooks(reader,cancel:CancelToken())).rows.single;
    final beforeReaderReview=api.requests.length;
    await expectLater(directory.reviewLibraryTitlePublication(reader,readerChoice,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(api.requests,hasLength(beforeReaderReview));
    expect(api.requests.where((q)=>q.path==_point),isEmpty);
    expect(puts,0);
    granted=true;
    duplicate=true;await expectLater(review(choice),throwsA(isA<DirectoryFailure>()));
    duplicate=false;loseAfterPoint=true;
    await expectLater(review(choice),failure(DirectoryFailureKind.forbidden));
    granted=true;loseAfterPoint=false;
    final i=prepare(await review(choice));granted=false;
    expect(await confirm(i),LibraryTitlePublicationOutcome.notSent);expect(puts,0);
    granted=true;lateLoss=true;
    final next=prepare(await review(choice));
    expect(await confirm(next),LibraryTitlePublicationOutcome.uncertain);
    expect(await check(next),LibraryTitlePublicationOutcome.uncertain);expect(puts,1);
  });

  test('known exact old metadata and revision, strict closed envelope and counts required',()async{
    final choice=await selected();
    for(final invalid in [
      {..._row(),'title':'Different title'},
      _row(author:null),_row(isbn:null),_row(state:'PUBLISHED'),_row(rev:3),
      {..._row(),'id':'ad510321-0000-4000-8000-000000000002'},
      {..._row(),'extra':true},_row(copies:1,available:2),
      {..._row(),'activeCopies':-1},{..._row(),'availableCopies':1.5},
    ]){
      pointOverride=invalid;
      await expectLater(review(choice),throwsA(isA<DirectoryFailure>()));
    }
    pointOverride=null;
    for(final bad in ['age','cache','length','encoding']){
      fault=bad;
      await expectLater(review(choice),failure(DirectoryFailureKind.invalidResponse));
    }
    fault=null;
    final i=prepare(await review(choice));
    current=_row(rev:3);
    expect(await confirm(i),LibraryTitlePublicationOutcome.notSent);
    expect(puts,0);
  });

  test('uncertain save has one local fence and GET-only noncausal current observation',()async{
    final r=await review(),i=prepare(r),competing=prepare(r);
    lost=true;
    expect(await confirm(i),LibraryTitlePublicationOutcome.uncertain);
    expect(await confirm(competing),LibraryTitlePublicationOutcome.notSent);
    expect(i.mayCheck,isTrue);
    expect(await check(i),LibraryTitlePublicationOutcome.observed);
    expect(puts,1);
    expect(await confirm(competing),LibraryTitlePublicationOutcome.notSent);
  });

  test('valid later or contradictory intended exact revision does not release pending fence',()async{
    final i=prepare(await review());lost=true;
    expect(await confirm(i),LibraryTitlePublicationOutcome.uncertain);
    current=_row(state:'DRAFT',rev:3);
    expect(await check(i),LibraryTitlePublicationOutcome.uncertain);
    expect(i.mayCheck,isFalse);
    current=_row(state:'PUBLISHED',rev:3);
    expect(await check(i),LibraryTitlePublicationOutcome.uncertain);
    expect(puts,1);
    current=_row(rev:4);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
  });

  test('later exact state cannot be treated as historical outcome if current response regresses',()async{
    final i=prepare(await review());lost=true;
    expect(await confirm(i),LibraryTitlePublicationOutcome.uncertain);
    current=_row(state:'PUBLISHED',rev:4);
    expect(await check(i),LibraryTitlePublicationOutcome.uncertain);
    current=_row(state:'PUBLISHED',rev:3);
    expect(await check(i),LibraryTitlePublicationOutcome.uncertain);expect(puts,1);
  });

  test('malformed receipt may be independently observed, without retrying mutation',()async{
    final i=prepare(await review());
    receiptOverride={..._row(state:'PUBLISHED',rev:3),'extra':true};
    expect(await confirm(i),LibraryTitlePublicationOutcome.uncertain);
    expect(await check(i),LibraryTitlePublicationOutcome.observed);
    expect(puts,1);
  });

  test('raw relock during confirmed dispatch retains fence and cancels private result',()async{
    final i=prepare(await review());held=Completer<void>();started=Completer<void>();
    final pending=confirm(i);await started!.future;
    final epoch=session.suspendProtectedReads();held!.complete();
    expect(await pending,LibraryTitlePublicationOutcome.uncertain);
    expect(await check(i),LibraryTitlePublicationOutcome.uncertain);
    await session.resumeProtectedReads(epoch,revalidate:false);
    current=_row(rev:4);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
    expect(await confirm(i),LibraryTitlePublicationOutcome.notSent);expect(puts,1);
  });

  test('same-generation bearer refresh cannot establish old operation intent',()async{
    final i=prepare(await review()),generation=session.generation;
    rotate=true;
    expect(await confirm(i),LibraryTitlePublicationOutcome.uncertain);
    expect(session.generation,generation);
    expect((await session.access()).token,'library-rotated');
    expect(await check(i),LibraryTitlePublicationOutcome.uncertain);
    expect(puts,1);
  });
  Future<void> openBook(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory,
        libraryNavigation:LibraryNavigationCapabilityGateway(dio,session))),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tapLibrary(tester,'Oak Grove',find.text('School tools · Read only'));
    await tapLibrary(tester,'Library catalog',find.text('Review staff book register'),scrollExpected:true);
    await tapLibrary(tester,'Review staff book register',find.text(_title),scrollExpected:true);
    await tapLibrary(tester,_title,find.text('Review this book’s physical copies'),scrollExpected:true);
  }

  testWidgets('known draft in existing staff register opens exact publication once and returns fresh selection',
    (tester)async{
      await openBook(tester);
      final pointsBefore=api.requests.where((q)=>q.path==_point).length;
      await tapLibrary(tester,'Review publication of this draft title',find.text('Review existing library title publication'),step:-140);
      expect(api.requests.where((q)=>q.path==_point),hasLength(pointsBefore));expect(puts,0);
      await tapLibrary(tester,'Check exact current draft title',find.text('Current state: Draft · Revision 2'),scrollExpected:true);
      expect(api.requests.where((q)=>q.path==_point),hasLength(pointsBefore+1));expect(puts,0);
      await tapLibrary(tester,'Review exact title publication',find.text('Reviewed change: Draft → Published. Title, author and ISBN remain unchanged.'),scrollExpected:true);
      expect(puts,0);
      await tapLibrary(tester,'Confirm this exact title publication once',find.text('Publish reviewed title once'),scrollExpected:true);
      expect(puts,0);
      await tapLibrary(tester,'Publish reviewed title once',find.text('The exact published title state and fresh current readback matched at this check. Member delivery and physical availability are not verified.'));
      expect(find.byType(LinearProgressIndicator),findsNothing);
      expect(puts,1);expect(current['state'],'PUBLISHED');
      await tapLibrary(tester,'Return to library titles',find.text(_title),step:-140);
      expect(find.text('Review existing library title publication'),findsNothing);
      await tapLibrary(tester,_title,find.text('Review this book’s physical copies'),scrollExpected:true);
      expect(find.text('Published'),findsOneWidget);
      expect(find.text('Review publication of this draft title'),findsNothing);
      expect(puts,1);
    });

  testWidgets('reader has no publication entry',(tester)async{
      granted=false;
      await openBook(tester);
      expect(find.text('Review publication of this draft title'),findsNothing);
      expect(puts,0);
    });

  testWidgets('manager exact private draft review is cleared on relock',(tester)async{
      await openBook(tester);
      await tapLibrary(tester,'Review publication of this draft title',find.text('Review existing library title publication'),step:-140);
      await tapLibrary(tester,'Check exact current draft title',find.text('Current state: Draft · Revision 2'),scrollExpected:true);
      expect(find.text('Title: $_title'),findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(find.text('Workspace hidden'),findsOneWidget);
      expect(find.text('Title: $_title'),findsNothing);
      expect(puts,0);
    });

}

Future<void> tapLibrary(WidgetTester tester,String label,Finder expected,
    {double step=140,bool scrollExpected=false})async{
  Future<void> expose(Finder target)async{
    if(target.hitTestable().evaluate().isEmpty){
      await tester.scrollUntilVisible(target.hitTestable(),step,
        scrollable:find.byType(Scrollable).first,maxScrolls:35);
      await tester.pump();
    }
    expect(target.hitTestable(),findsOneWidget);
  }
  final target=find.text(label);
  await expose(target);
  await tester.runAsync(()async{await tester.tap(target.hitTestable());});
  for(var i=0;i<100;i++){
    await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
    await tester.pump(const Duration(milliseconds:10));
    if(expected.evaluate().isNotEmpty){break;}
  }
  if(scrollExpected)await expose(expected);
  expect(scrollExpected?expected.hitTestable():expected,findsOneWidget);
}
