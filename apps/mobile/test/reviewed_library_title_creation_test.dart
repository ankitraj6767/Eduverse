import 'dart:async';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/library_navigation_capability.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,FilledButton,TextField;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'my_children_test.dart' show activeMember,membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter,failure,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _base='/api/v1/schools/$schoolId/library/books';
const _capability='/api/v1/schools/$schoolId/my-library/capability';
const _id='ad510321-0000-4000-8000-000000000001',_nextId='ad510321-0000-4000-8000-000000000002';
const _point='$_base/$_id',_nextPoint='$_base/$_nextId';
const _title='Synthetic title',_author='Synthetic author',_isbn='9780306406157';
final _member={...activeMember,'permissions':['library.manage']};
final _school=SchoolMembership.fromJson(_member);
Map<String,Object?> _row({String id=_id,String title=_title,String? author=_author,String? isbn=_isbn,
    String state='DRAFT',int revision=0,int copies=0,int available=0})=>{
  'id':id,'title':title,'author':author,'isbn':isbn,'state':state,'revision':revision,
  'activeCopies':copies,'availableCopies':available,
};

void main(){
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter api;
  late bool granted,duplicate,enabled,drop,pointUnavailable,lateLoss,commit,allowRegister;
  late String bearer,title;
  String? author,isbn,fault;
  Map<String,Object?>? stored,receiptOverride,pointOverride;
  Future<void> Function()? afterPost;
  late int serial;
  setUp(()async{
    granted=true;duplicate=false;enabled=true;drop=false;pointUnavailable=false;lateLoss=false;commit=true;allowRegister=false;
    bearer='Bearer access-initial';title=_title;author=_author;isbn=_isbn;fault=null;
    stored=null;receiptOverride=null;pointOverride=null;afterPost=null;serial=0;
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('library-rotated',expires:600),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control','no-store');
      if(r.requestOptions.method=='POST'){
        if(fault=='age'){r.headers.set('Age','2');}
        if(fault=='cache'){r.headers.set('Cache-Control',['no-store','no-store']);}
        if(fault=='length'){r.headers.set('Content-Length','1');}
        if(fault=='encoding'){r.headers.set('Content-Encoding','br');}
        if(fault=='public'){r.headers.set('Cache-Control','public');}
      }
      if(r.requestOptions.path==_capability&&fault=='cap'){r.headers.set('Cache-Control','public');}
      h.next(r);
    }));
    api=DirectoryAdapter((r)async{
      expect(r.headers['Authorization'],bearer);expect(r.headers['Cache-Control'],'no-store');
      expect(r.followRedirects,isFalse);
      if(r.method=='GET'&&r.path==_base){
        expect(allowRegister,isTrue);expect(r.queryParameters,{'limit':16});expect(r.data,isNull);
        return (200,[?stored]);
      }
      if(r.method=='GET'&&r.path=='/api/v1/schools/$schoolId/my-library'){
        expect(allowRegister,isTrue);expect(r.data,isNull);return (200,[]);
      }
      expect(r.queryParameters,isEmpty);
      if(r.method=='POST'){
        expect(r.path,_base);expect(r.data,{'title':title,'author':author,'isbn':isbn});
        serial++;
        final row=_row(id:serial==1?_id:_nextId,title:title,author:author,isbn:isbn);
        if(commit){stored=row;}
        if(lateLoss){granted=false;}
        await afterPost?.call();
        return drop?(503,null):(201,receiptOverride??row);
      }
      expect(r.method,'GET');expect(r.data,isNull);
      if(r.path==membershipPath){
        final member=granted?_member:{..._member,'permissions':['library.read','academics.manage']};
        return (200,[member,if(duplicate)member]);
      }
      if(r.path==_capability){return (200,{'enabled':enabled});}
      if(r.path==_point||r.path==_nextPoint){
        if(pointUnavailable||stored==null){return (503,null);}
        expect(r.path,'$_base/${stored!['id']}');
        return (200,pointOverride??{...stored!,'activeCopies':9007199254740992,'availableCopies':9007199254740991});
      }
      throw StateError('Unexpected title scan, circulation or other private route');
    });
    dio.httpClientAdapter=api;directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<ReviewedLibraryTitleCreation> review({String inputTitle=' $_title ',String inputAuthor=' $_author ',String inputIsbn='0-306-40615-2'})=>
    directory.reviewLibraryTitleCreation(_school,inputTitle,inputAuthor,inputIsbn,cancel:CancelToken());
  Future<LibraryTitleCreationOutcome> confirm(ReviewedLibraryTitleCreation r,{bool checked=true})=>
    directory.confirmLibraryTitleCreation(_school,r,confirmed:checked,cancel:CancelToken());
  Future<LibraryTitleCreationOutcome> check(ReviewedLibraryTitleCreation r)=>
    directory.checkLibraryTitleCreation(_school,r,cancel:CancelToken());
  int posts()=>api.requests.where((r)=>r.method=='POST').length;
  int points()=>api.requests.where((r)=>r.path==_point||r.path==_nextPoint).length;

  test('native Java strip, raw bounds, ISOControl/format and valid canonical ISBN checksums',(){
    expect(reviewLibraryTitleCreationText('\u3000$_title\t',' $_author ','0-306-40615-2'),
      (title:_title,author:_author,isbn:_isbn));
    expect(reviewLibraryTitleCreationText('Title','\u3000','\t'),(title:'Title',author:null,isbn:null));
    expect(reviewLibraryTitleCreationText('\u00a0Title\u00a0','\u00a0Author\u00a0','0-8044-2957-x'),
      (title:'\u00a0Title\u00a0',author:'\u00a0Author\u00a0',isbn:'9780804429573'));
    expect(reviewLibraryTitleCreationText('Title','Author','978 0 306 40615 7')?.isbn,_isbn);
    expect(reviewLibraryTitleCreationText('Title','Author','9780306406158'),isNull);
    expect(reviewLibraryTitleCreationText('Title','Author','0306406153'),isNull);
    expect(reviewLibraryTitleCreationText('Title','Author','\t0306406152'),isNull);
    expect(reviewLibraryTitleCreationText('Title','Author','\u00a0'),isNull);
    expect(reviewLibraryTitleCreationText('\u00a0','Author',''),isNull);
    expect(reviewLibraryTitleCreationText('Title','\u00a0',''),isNull);
    for(final bad in ['A\u0000B','A\u0085B','A\u200dB','A\u202eB',String.fromCharCode(0xd800)]){
      expect(reviewLibraryTitleCreationText(bad,'Author',''),isNull);
      expect(reviewLibraryTitleCreationText('Title',bad,''),isNull);
    }
    expect(reviewLibraryTitleCreationText(' ${List.filled(180,'a').join()}','Author',''),isNull);
    expect(reviewLibraryTitleCreationText('Title',' ${List.filled(160,'a').join()}',''),isNull);
    expect(reviewLibraryTitleCreationText('Title','Author','${List.filled(15,' ').join()}0306406152'),isNull);
  });

  test('exact reviewed metadata with explicit confirmation, one POST201 and known-ID point; counts not matching identity',()async{
    final r=await review(),competing=await review();
    expect(r.text,(title:_title,author:_author,isbn:_isbn));expect(posts(),0);expect(points(),0);
    final before=api.requests.length;
    expect(await confirm(r,checked:false),LibraryTitleCreationOutcome.notSent);expect(api.requests.length,before);
    expect(await confirm(r),LibraryTitleCreationOutcome.recorded);expect(posts(),1);expect(points(),1);
    expect(stored?['state'],'DRAFT');expect(stored?['revision'],0);
    final after=api.requests.length;
    expect(await confirm(r),LibraryTitleCreationOutcome.notSent);
    expect(await confirm(competing),LibraryTitleCreationOutcome.notSent);
    expect(await check(r),LibraryTitleCreationOutcome.uncertain);
    expect(api.requests.length,after);
    // No new title or author uniqueness policy; explicit distinct next
    // creation can use the same metadata when native permits it.
    final next=await review();
    expect(await confirm(next),LibraryTitleCreationOutcome.recorded);expect(posts(),2);expect(points(),2);
    expect(stored?['id'],_nextId);
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),[_base,_base]);
  });
  test('optional blank author/ISBN native null is preserved exactly',()async{
    author=null;isbn=null;
    final r=await review(inputAuthor:' \u3000',inputIsbn:'');
    expect(r.text,(title:_title,author:null,isbn:null));
    expect(await confirm(r),LibraryTitleCreationOutcome.recorded);expect(posts(),1);
    expect(stored?['author'],isNull);expect(stored?['isbn'],isNull);
  });
  test('read-only/broad substitution, duplicate membership and disabled module fail closed before POST',()async{
    final school=SchoolMembership.fromJson({..._member,'permissions':['library.read','academics.manage']});
    final before=api.requests.length;
    await expectLater(directory.reviewLibraryTitleCreation(school,_title,_author,_isbn,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.length,before);
    final r=await review();
    duplicate=true;expect(await confirm(r),LibraryTitleCreationOutcome.notSent);
    duplicate=false;granted=false;expect(await confirm(r),LibraryTitleCreationOutcome.notSent);
    granted=true;enabled=false;expect(await confirm(r),LibraryTitleCreationOutcome.notSent);
    enabled=true;fault='cap';await expectLater(review(),failure(DirectoryFailureKind.invalidResponse));
    expect(posts(),0);expect(points(),0);
  });
  test('lost random locator never enables a title scan, check or a changed-metadata send across reopen',()async{
    final r=await review(),competing=await review(inputTitle:'Different proposed title');
    drop=true;
    expect(await confirm(r),LibraryTitleCreationOutcome.uncertain);expect(r.mayCheck,isFalse);
    final before=api.requests.length;
    expect(await check(r),LibraryTitleCreationOutcome.uncertain);
    expect(await confirm(r),LibraryTitleCreationOutcome.notSent);
    expect(await confirm(competing),LibraryTitleCreationOutcome.notSent);
    await expectLater(review(inputTitle:'New title'),failure(DirectoryFailureKind.forbidden));
    expect(api.requests.length,before);expect(posts(),1);expect(points(),0);
  });
  for(final kind in ['age','cache','length','encoding','public']){
    test('unsafe $kind create receipt never supplies a trusted locator',()async{
      final r=await review();fault=kind;
      expect(await confirm(r),LibraryTitleCreationOutcome.uncertain);expect(r.mayCheck,isFalse);
      final before=api.requests.length;
      expect(await check(r),LibraryTitleCreationOutcome.uncertain);
      expect(await confirm(r),LibraryTitleCreationOutcome.notSent);
      expect(api.requests.length,before);expect(posts(),1);expect(points(),0);
    });
  }
  for(final kind in ['id','title','isbn','state']){
    test('validly framed but wrong receipt $kind never supplies a known locator',()async{
      final r=await review();
      receiptOverride=_row(id:kind=='id'?'ad510321-0000-1000-8000-000000000001':_id,
        title:kind=='title'?'Wrong title':_title,isbn:kind=='isbn'?'9780306406158':_isbn,
        state:kind=='state'?'PUBLISHED':'DRAFT');
      expect(await confirm(r),LibraryTitleCreationOutcome.uncertain);expect(r.mayCheck,isFalse);
      final before=api.requests.length;
      expect(await check(r),LibraryTitleCreationOutcome.uncertain);
      expect(await confirm(r),LibraryTitleCreationOutcome.notSent);
      expect(api.requests.length,before);expect(posts(),1);expect(points(),0);
    });
  }
  test('trusted exact locator but unavailable point permits only explicit known-ID observation',()async{
    final r=await review();pointUnavailable=true;
    expect(await confirm(r),LibraryTitleCreationOutcome.uncertain);expect(r.mayCheck,isTrue);
    expect(posts(),1);expect(points(),1);
    pointUnavailable=false;final before=api.requests.length;
    expect(await check(r),LibraryTitleCreationOutcome.observed);
    expect(api.requests.skip(before).every((r)=>r.method=='GET'),isTrue);
    expect(posts(),1);expect(points(),2);
    expect(await confirm(r),LibraryTitleCreationOutcome.notSent);
    await expectLater(review(),failure(DirectoryFailureKind.forbidden));
  });
  for(final kind in ['id','author','state','revision']){
    test('structurally valid wrong point $kind permanently contradicts receipt',()async{
      final r=await review();
      pointOverride=_row(id:kind=='id'?_nextId:_id,
        author:kind=='author'?'Different author':_author,state:kind=='state'?'PUBLISHED':'DRAFT',
        revision:kind=='revision'?1:0);
      expect(await confirm(r),LibraryTitleCreationOutcome.uncertain);expect(r.mayCheck,isFalse);
      expect(posts(),1);expect(points(),1);
      pointOverride=null;final before=api.requests.length;
      expect(await check(r),LibraryTitleCreationOutcome.uncertain);
      expect(await confirm(r),LibraryTitleCreationOutcome.notSent);
      expect(api.requests.length,before);expect(posts(),1);
    });
  }
  test('impossible volatile count relation in point is invalid, exact later known point may be observed only',()async{
    final r=await review();pointOverride=_row(copies:1,available:2);
    expect(await confirm(r),LibraryTitleCreationOutcome.uncertain);expect(r.mayCheck,isTrue);
    pointOverride=null;expect(await check(r),LibraryTitleCreationOutcome.observed);
    expect(posts(),1);expect(points(),2);
  });
  test('late manager permission revoke suppresses receipt and observation without resend',()async{
    final r=await review();lateLoss=true;
    expect(await confirm(r),LibraryTitleCreationOutcome.uncertain);
    expect(await check(r),LibraryTitleCreationOutcome.uncertain);expect(posts(),1);expect(points(),0);
  });
  test('held POST blocks competing dispatch/check; same-generation bearer rotation clears review',()async{
    final r=await review(),lease=await session.access(),started=Completer<void>(),release=Completer<void>();
    afterPost=()async{started.complete();await release.future;};
    final pending=confirm(r);await started.future;
    try{
      final before=api.requests.length;
      expect(await confirm(r),LibraryTitleCreationOutcome.notSent);
      expect(await check(r),LibraryTitleCreationOutcome.uncertain);expect(api.requests.length,before);
      final generation=session.generation;await session.access(rejected:lease);
      expect(session.generation,generation);bearer='Bearer library-rotated';expect(r.text,isNull);
    }finally{release.complete();}
    expect(await pending,LibraryTitleCreationOutcome.uncertain);
    expect(await check(r),LibraryTitleCreationOutcome.uncertain);expect(posts(),1);expect(points(),0);
  });
  test('raw protected relock and immediate resume wipes review, no traffic or local resend',()async{
    final r=await review(),before=api.requests.length,epoch=session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch,revalidate:false);
    expect(r.text,isNull);expect(await confirm(r),LibraryTitleCreationOutcome.notSent);
    expect(api.requests.length,before);expect(posts(),0);
  });

  Future<Finder> visible(WidgetTester tester,Finder target,{double step=140})async{
    if(target.hitTestable().evaluate().isEmpty){
      if(target.evaluate().length==1){await tester.ensureVisible(target);await tester.pump();}
      else{await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first,maxScrolls:35);await tester.pump();}
    }
    expect(target.hitTestable(),findsOneWidget);return target.hitTestable();
  }
  Future<void> tap(WidgetTester tester,String label,String shown,{double step=140,bool expose=false})async{
    final target=await visible(tester,find.text(label),step:step);
    await tester.runAsync(()async{await tester.tap(target);});
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(find.text(shown).evaluate().isNotEmpty){break;}
    }
    if(expose){await visible(tester,find.text(shown));}
    expect(find.text(shown),findsOneWidget);
  }
  Future<void> openRegister(WidgetTester tester)async{
    allowRegister=true;
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory,
        libraryNavigation:LibraryNavigationCapabilityGateway(dio,session))),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tap(tester,'Oak Grove','School tools · Read only');
    await tap(tester,'Library catalog','Review staff book register',expose:true);
    await tap(tester,'Review staff book register','Choose an exact book to review its record.',expose:true);
    expect(posts(),0);expect(points(),0);
  }
  Future<void> openCreation(WidgetTester tester)async{
    await openRegister(tester);
    final before=api.requests.length;
    await tap(tester,'Review creation of a private library title','Create one private library title draft');
    expect(api.requests.length,before);expect(posts(),0);
    final titleField=find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText=='Private library title');
    final authorField=find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText=='Author (optional)');
    final isbnField=find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText=='ISBN (optional)');
    await visible(tester,titleField);await tester.enterText(titleField,' $_title ');
    await visible(tester,authorField);await tester.enterText(authorField,' $_author ');
    await visible(tester,isbnField);await tester.enterText(isbnField,'0-306-40615-2');
    await tester.pump();
    final prepare=await visible(tester,find.text('Review exact private library title draft'));
    final start=api.requests.length;
    await tester.runAsync(()async{await tester.tap(prepare);});
    final heading=find.text('Exact reviewed library title draft');
    final send=find.widgetWithText(FilledButton,'Create reviewed library title draft');
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty){break;}
    }
    expect(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty,isTrue);
    final trace=api.requests.skip(start).toList();
    expect(trace.map((r)=>r.path),[membershipPath,_capability,membershipPath]);
    for(final r in trace){
      expect(r.method,'GET');expect(r.queryParameters,isEmpty);expect(r.data,isNull);
      expect(r.headers['Authorization'],bearer);expect(r.headers['Cache-Control'],'no-store');expect(r.followRedirects,isFalse);
    }
    await visible(tester,heading,step:-140);
    await visible(tester,find.text('Title: $_title'));
    await visible(tester,find.text('Author: $_author'));
    await visible(tester,find.text('Canonical ISBN: $_isbn'));
    await visible(tester,find.text('I confirm creating this exact private library title draft once.'));
    await visible(tester,send);
    expect(tester.widget<FilledButton>(send).onPressed,isNull);expect(posts(),0);expect(points(),0);
  }
  testWidgets('real current library register creation checkbox, one metadata POST, exact DRAFT point and fresh explicit register',(tester)async{
    await openCreation(tester);
    final send=find.widgetWithText(FilledButton,'Create reviewed library title draft');
    await tap(tester,'I confirm creating this exact private library title draft once.','Create reviewed library title draft',step:-140);
    expect(tester.widget<FilledButton>(send).onPressed,isNotNull);expect(posts(),0);
    const saved='Exact private library title draft confirmed by fresh read-back. No publication or physical inventory change was requested.';
    await tap(tester,'Create reviewed library title draft',saved);
    expect(stored?['state'],'DRAFT');expect(stored?['revision'],0);expect(posts(),1);expect(points(),1);
    final before=api.requests.length;
    await tap(tester,'Return to library titles','Fresh library register required',step:-140);
    expect(api.requests.length,before);expect(find.text(saved),findsNothing);expect(find.text('Title: $_title'),findsNothing);
    await tap(tester,'Load fresh library register',_title);
    expect(posts(),1);expect(points(),1);expect(find.text('Draft'),findsOneWidget);
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),[_base]);
    expect(tester.takeException(),isNull);
  });
  testWidgets('reader register stays available but no library title creation action',(tester)async{
    granted=false;await openRegister(tester);
    expect(find.text('Review creation of a private library title'),findsNothing);
    expect(posts(),0);expect(points(),0);expect(tester.takeException(),isNull);
  });
  for(final moduleLoss in [false,true]){
    testWidgets('late scope denial (module=$moduleLoss) prevents metadata POST',(tester)async{
      await openCreation(tester);
      await tap(tester,'I confirm creating this exact private library title draft once.','Create reviewed library title draft',step:-140);
      if(moduleLoss){enabled=false;}else{granted=false;}
      await tap(tester,'Create reviewed library title draft','No library title creation request was sent by this confirmation. Return for a fresh review.');
      expect(posts(),0);expect(points(),0);expect(tester.takeException(),isNull);
    });
  }
  for(final rotate in [false,true]){
    testWidgets('raw relock or same-generation rotation (rotate=$rotate) wipes metadata and requires fresh explicit register',(tester)async{
      await openCreation(tester);
      await tap(tester,'I confirm creating this exact private library title draft once.','Create reviewed library title draft',step:-140);
      final before=api.requests.length;
      if(rotate){
        final lease=await session.access(),generation=session.generation;
        final rotated=await session.access(rejected:lease);
        expect(rotated.token,'library-rotated');expect(session.generation,generation);
        bearer='Bearer library-rotated';
      }else{
        final epoch=session.suspendProtectedReads();
        await session.resumeProtectedReads(epoch,revalidate:false);
      }
      await tester.pumpAndSettle();
      expect(find.text('Fresh library register required'),findsOneWidget);
      expect(find.text('Title: $_title'),findsNothing);
      expect(find.text('Author: $_author'),findsNothing);
      expect(find.text('Canonical ISBN: $_isbn'),findsNothing);
      expect(find.text('Create reviewed library title draft'),findsNothing);
      expect(api.requests.length,before);expect(posts(),0);
      await tap(tester,'Load fresh library register','Choose an exact book to review its record.');
      final trace=api.requests.skip(before).toList();
      expect(trace.map((r)=>r.path),[membershipPath,_base,membershipPath]);
      for(final r in trace){expect(r.method,'GET');expect(r.headers['Authorization'],bearer);}
      final exact=api.requests.length;
      await tap(tester,'Review creation of a private library title','Create one private library title draft');
      expect(api.requests.length,exact);expect(posts(),0);expect(points(),0);
      expect(find.text('Title: $_title'),findsNothing);expect(find.text('Create reviewed library title draft'),findsNothing);
      expect(tester.takeException(),isNull);
    });
  }
}
