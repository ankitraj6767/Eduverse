import 'dart:async';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/library_navigation_capability.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,TextField,FilledButton,OutlinedButton;

import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'my_children_test.dart' show activeMember,membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter,failure,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _root='/api/v1/schools/$schoolId/library/books';
const _bookId='ad510321-0000-4000-8000-000000000001',_otherId='ad510321-0000-4000-8000-000000000002';
const _point='$_root/$_bookId',_otherPoint='$_root/$_otherId',_copies='$_point/copies',_lookup='$_copies/lookup';
const _id='ad510321-0000-4000-8000-000000000003',_code='COPY-123.01';
const _receipt={'id':_id,'accessionCode':_code,'status':'ACTIVE','revision':0};
const _observation={'bookId':_bookId,'accessionCode':_code,'status':'ACTIVE','revision':0};
final _member={...activeMember,'permissions':['library.manage']};
final _school=SchoolMembership.fromJson(_member);
Map<String,Object?> _row({String id=_bookId,String title='Synthetic title',String state='DRAFT',int revision=0,
    int copies=1,int available=0})=>{'id':id,'title':title,'author':'Synthetic author','isbn':'9780306406157',
      'state':state,'revision':revision,'activeCopies':copies,'availableCopies':available};

void main(){
  late WorkspaceSession session;
  late DateTime clock;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter api;
  late List<Map<String,Object>> members;
  late Map<String,Object?> titleRow,otherRow;
  Map<String,Object?>? receiptOverride,lookupOverride;
  bool unsafeReceipt=false,downgrade=false,loseGrantAfter=false;
  int postStatus=201,lookupStatus=200,proofResponses=0;
  CancelToken? reviewCancel;
  Completer<(int,Object?)>? heldPost;
  Completer<void>? postStarted;
  setUp(()async{
    members=[_member];titleRow=_row();otherRow=_row(id:_otherId,title:'Other title',state:'PUBLISHED');
    receiptOverride=null;lookupOverride=null;unsafeReceipt=false;downgrade=false;loseGrantAfter=false;
    postStatus=201;lookupStatus=200;proofResponses=0;reviewCancel=null;heldPost=null;postStarted=null;
    clock=now;
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('copy-rotated',expires:600),MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    api=DirectoryAdapter((r){
      if(r.path==membershipPath)return (200,members);
      if(r.path=='/api/v1/schools/$schoolId/my-library/capability')return (200,{'enabled':true});
      if(r.path==_root&&r.method=='GET')return (200,[titleRow,otherRow]);
      if(r.path==_point&&r.method=='GET')return (200,titleRow);
      if(r.path==_otherPoint&&r.method=='GET')return (200,otherRow);
      if(r.path==_copies&&r.method=='POST'){
        expect(r.data,{'accessionCode':_code});
        if(loseGrantAfter)members=[{..._member,'permissions':['library.read']}];
        if(heldPost!=null){postStarted?.complete();return heldPost!.future;}
        return(postStatus,receiptOverride??_receipt);
      }
      if(r.path==_lookup&&r.method=='POST'){
        expect(r.data,{'accessionCode':_code});
        return(lookupStatus,lookupOverride??_observation);
      }
      throw StateError('Unexpected list scan, mutation, loan or reservation route');
    });
    dio.httpClientAdapter=api;directory=SchoolDirectory(dio,session);
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control',unsafeReceipt&&r.requestOptions.path==_copies?'public':'no-store');
      if(downgrade&&r.requestOptions.path==_copies&&r.statusCode==201)r.statusCode=200;
      if(reviewCancel!=null&&r.requestOptions.path==membershipPath&&++proofResponses==2)reviewCancel!.cancel();
      h.next(r);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<List<StaffCatalogBook>> selection()async{
    final books=await directory.staffLibraryBooks(_school,cancel:CancelToken());
    api.requests.clear();return books.rows;
  }
  Future<ReviewedLibraryCopyCreation> review(StaffCatalogBook book,{String code=' copy-123.01 '})=>
    directory.reviewLibraryCopyCreation(_school,book,code,cancel:CancelToken());
  Future<LibraryCopyCreationOutcome> confirm(ReviewedLibraryCopyCreation r,{bool confirmed=true})=>
    directory.confirmLibraryCopyCreation(_school,r,confirmed:confirmed,cancel:CancelToken());
  Future<LibraryCopyCreationOutcome> check(ReviewedLibraryCopyCreation r)=>
    directory.checkLibraryCopyCreation(_school,r,cancel:CancelToken());
  int creates()=>api.requests.where((r)=>r.path==_copies&&r.method=='POST').length;
  int lookups()=>api.requests.where((r)=>r.path==_lookup&&r.method=='POST').length;
  void noOtherPaths(){
    expect(api.requests.every((r)=>
      (r.method=='GET'&&(r.path==membershipPath||r.path==_point||r.path==_otherPoint))||
      (r.method=='POST'&&(r.path==_copies||r.path==_lookup))),isTrue);
    expect(api.requests.every((r)=>r.queryParameters.isEmpty),isTrue);
  }

  test('canonical accession honors raw native bound and exact ASCII grammar',(){
    expect(reviewLibraryCopyAccession(' \u3000copy-123.01\t'),_code);
    for(final bad in ['', ' X Y ','.first','-first','A\u0000B','\u00a0A','A\u202eb',
      String.fromCharCode(0xd800),List.filled(41,'a').join()]){
      expect(reviewLibraryCopyAccession(bad),isNull);
    }
    expect(reviewLibraryCopyAccession(List.filled(40,'b').join()),List.filled(40,'B').join());
  });

  test('explicit exact reviewed title and code, one 201 plus known read-only lookup not a second mutation',()async{
    final books=await selection(),r=await review(books.first),competing=await review(books.last);
    expect(r.title,'Synthetic title');expect(r.accession,_code);
    final before=api.requests.length;
    expect(await confirm(r,confirmed:false),LibraryCopyCreationOutcome.notSent);
    expect(api.requests,hasLength(before));
    // Counts are validated by the title wire but are not identity or physical proof.
    titleRow=_row(copies:5,available:2);
    expect(await confirm(r),LibraryCopyCreationOutcome.recorded);
    expect(await confirm(r),LibraryCopyCreationOutcome.notSent);
    expect(await confirm(competing),LibraryCopyCreationOutcome.notSent);
    expect(r.mayCheck,isFalse);expect(await check(r),LibraryCopyCreationOutcome.uncertain);
    expect(api.requests.where((r)=>r.method!='GET').map((r)=>r.path),[_copies,_lookup]);
    expect(creates(),1);expect(lookups(),1);
    for(final call in api.requests){
      expect(call.headers['Authorization'],'Bearer access-initial');
      expect(call.headers['Cache-Control'],'no-store');expect(call.followRedirects,isFalse);
    }
    noOtherPaths();
  });

  for(final state in ['ARCHIVED','PUBLISHED']){
    test('selected $state title receives only existing DRAFT/PUBLISHED create authority',()async{
      titleRow=_row(state:state,revision:state=='PUBLISHED'?1:2);
      final book=(await selection()).first;
      if(state=='ARCHIVED'){
        expect(directory.canReviewLibraryCopyCreation(_school,book),isFalse);
        await expectLater(review(book),failure(DirectoryFailureKind.forbidden));
        expect(api.requests,isEmpty);
      }else{
        expect(await confirm(await review(book)),LibraryCopyCreationOutcome.recorded);
        expect(creates(),1);expect(lookups(),1);
      }
      noOtherPaths();
    });
  }

  for(final fault in ['grant','duplicate membership','changed title','archived','revision','relock']){
    test('$fault after review prevents dispatch',()async{
      final book=(await selection()).first,r=await review(book);
      switch(fault){
        case 'grant':members=[{..._member,'permissions':['library.read']}];
        case 'duplicate membership':members=[_member,_member];
        case 'changed title':titleRow=_row(title:'Changed title');
        case 'archived':titleRow=_row(state:'ARCHIVED');
        case 'revision':titleRow=_row(revision:1);
        case 'relock':session.suspendProtectedReads();
      }
      expect(await confirm(r),LibraryCopyCreationOutcome.notSent);
      if(fault=='relock'){expect(r.accession,isNull);expect(r.title,isNull);}
      expect(creates(),0);expect(lookups(),0);noOtherPaths();
    });
  }

  test('final review proof cancellation cannot return a proposal',()async{
    final book=(await selection()).first;
    reviewCancel=CancelToken();
    await expectLater(directory.reviewLibraryCopyCreation(_school,book,_code,cancel:reviewCancel!),throwsA(isA<DirectoryFailure>()));
    expect(reviewCancel!.isCancelled,isTrue);expect(proofResponses,2);
    expect(creates(),0);expect(lookups(),0);noOtherPaths();
  });

  for(final fault in ['status200','status409','status503','downgrade','cache','id','code','state','revision','extra','grant']){
    test('invalid or uncertain $fault receipt never enables lookup or same-school accession replay',()async{
      final books=await selection(),r=await review(books.first);
      switch(fault){
        case 'status200':postStatus=200;
        case 'status409':postStatus=409;
        case 'status503':postStatus=503;
        case 'downgrade':downgrade=true;
        case 'cache':unsafeReceipt=true;
        case 'id':receiptOverride={..._receipt,'id':'bad'};
        case 'code':receiptOverride={..._receipt,'accessionCode':'OTHER'};
        case 'state':receiptOverride={..._receipt,'status':'RETIRED'};
        case 'revision':receiptOverride={..._receipt,'revision':1};
        case 'extra':receiptOverride={..._receipt,'bookId':_bookId};
        case 'grant':loseGrantAfter=true;
      }
      expect(await confirm(r),LibraryCopyCreationOutcome.uncertain);
      expect(r.mayCheck,isFalse);final count=api.requests.length;
      expect(await check(r),LibraryCopyCreationOutcome.uncertain);
      expect(await confirm(r),LibraryCopyCreationOutcome.notSent);
      expect(api.requests,hasLength(count));
      members=[_member];
      await expectLater(review(books.last),failure(DirectoryFailureKind.forbidden));
      expect(creates(),1);expect(lookups(),0);noOtherPaths();
    });
  }

  test('valid acknowledgement with failed lookup permits read-only known accession observation only',()async{
    final r=await review((await selection()).first);lookupStatus=503;
    expect(await confirm(r),LibraryCopyCreationOutcome.uncertain);
    expect(r.mayCheck,isTrue);final count=api.requests.length;lookupStatus=200;
    expect(await check(r),LibraryCopyCreationOutcome.observed);
    expect(api.requests.skip(count).where((r)=>r.method!='GET').map((r)=>r.path),[_lookup]);
    expect(await confirm(r),LibraryCopyCreationOutcome.notSent);
    expect(creates(),1);expect(lookups(),2);noOtherPaths();
  });

  for(final field in ['bookId','accessionCode','status','revision']){
    test('contradictory known accession $field cannot later prove receipt',()async{
      final r=await review((await selection()).first);
      lookupOverride={..._observation};
      switch(field){
        case 'bookId':lookupOverride!['bookId']=_otherId;
        case 'accessionCode':lookupOverride!['accessionCode']='OTHER';
        case 'status':lookupOverride!['status']='RETIRED';
        case 'revision':lookupOverride!['revision']=1;
      }
      expect(await confirm(r),LibraryCopyCreationOutcome.uncertain);
      expect(r.mayCheck,isFalse);lookupOverride=null;final count=api.requests.length;
      expect(await check(r),LibraryCopyCreationOutcome.uncertain);
      expect(api.requests,hasLength(count));expect(creates(),1);expect(lookups(),1);noOtherPaths();
    });
  }

  test('hostile rejected receipt cancellation is bounded and does not cancel caller',()async{
    final r=await review((await selection()).first),caller=CancelToken(),
      cancelStarted=Completer<void>(),release=Completer<void>();
    final body=StreamController<Uint8List>(onCancel:(){
      if(!cancelStarted.isCompleted)cancelStarted.complete();return release.future;
    });
    dio.interceptors.add(InterceptorsWrapper(onResponse:(reply,handler){
      if(reply.requestOptions.path==_copies){
        reply.headers.set('Cache-Control','public');
        reply.data=ResponseBody(body.stream,201,headers:{
          'content-type':['application/json'],'cache-control':['public'],
        });
      }
      handler.next(reply);
    }));
    try{
      expect(await directory.confirmLibraryCopyCreation(_school,r,confirmed:true,cancel:caller)
        .timeout(const Duration(seconds:2)),LibraryCopyCreationOutcome.uncertain);
      await cancelStarted.future.timeout(const Duration(seconds:2));
      expect(release.isCompleted,isFalse);expect(caller.isCancelled,isFalse);
      expect(api.requests.singleWhere((q)=>q.path==_copies).cancelToken!.isCancelled,isTrue);
      expect(r.mayCheck,isFalse);expect(creates(),1);expect(lookups(),0);noOtherPaths();
    }finally{release.complete();await body.close();}
  });


  test('silent accepted receipt stream detaches on raw relock before hostile cleanup',()async{
    final r=await review((await selection()).first),caller=CancelToken();
    final listening=Completer<void>(),detached=Completer<void>(),release=Completer<void>();
    final body=StreamController<Uint8List>(onListen:(){
      listening.complete();
    },onCancel:(){
      detached.complete();return release.future;
    });
    dio.interceptors.add(InterceptorsWrapper(onResponse:(reply,handler){
      if(reply.requestOptions.path==_copies){
        reply.data=ResponseBody(body.stream,201,headers:{
          'content-type':['application/json'],'cache-control':['no-store'],
        });
      }
      handler.next(reply);
    }));
    final pending=directory.confirmLibraryCopyCreation(_school,r,confirmed:true,cancel:caller);
    try{
      await listening.future.timeout(const Duration(seconds:2));
      body.add(Uint8List.fromList([123,34]));
      await Future<void>.delayed(Duration.zero);
      final epoch=session.suspendProtectedReads();
      expect(await pending.timeout(const Duration(seconds:2)),LibraryCopyCreationOutcome.uncertain);
      await detached.future.timeout(const Duration(seconds:2));
      expect(release.isCompleted,isFalse);expect(caller.isCancelled,isFalse);
      expect(api.requests.singleWhere((q)=>q.path==_copies).cancelToken!.isCancelled,isTrue);
      expect(r.title,isNull);expect(r.accession,isNull);expect(r.mayCheck,isFalse);
      body.add(Uint8List.fromList([125]));
      await session.resumeProtectedReads(epoch,revalidate:false);
      expect(await check(r),LibraryCopyCreationOutcome.uncertain);
      expect(await confirm(r),LibraryCopyCreationOutcome.notSent);
      expect(creates(),1);expect(lookups(),0);noOtherPaths();
    }finally{release.complete();await body.close();}
  });

  test('idle expiry clears owned title/accession without waiting for session notification',()async{
    final book=(await selection()).first,r=await review(book);
    expect(r.title,'Synthetic title');expect(r.accession,_code);
    clock=clock.add(const Duration(days:1));
    expect(r.title,isNull);expect(r.accession,isNull);expect(r.mayCheck,isFalse);
    expect(await confirm(r),LibraryCopyCreationOutcome.notSent);
    expect(creates(),0);expect(lookups(),0);noOtherPaths();
  });

  for(final loss in ['rotation','raw relock']){
    test('$loss after dispatch cancels owned request, not caller, without waiting for late 201',()async{
      final book=(await selection()).first,r=await review(book),caller=CancelToken();
      heldPost=Completer<(int,Object?)>();postStarted=Completer<void>();
      final pending=directory.confirmLibraryCopyCreation(_school,r,confirmed:true,cancel:caller);
      await postStarted!.future;
      final epoch=loss=='raw relock'?session.suspendProtectedReads():null;
      if(loss=='rotation'){
        final old=await session.access();await session.access(rejected:old);
      }
      expect(r.title,isNull);expect(r.accession,isNull);expect(r.mayCheck,isFalse);
      try{
        expect(await pending.timeout(const Duration(seconds:2)),LibraryCopyCreationOutcome.uncertain);
        expect(caller.isCancelled,isFalse);
        expect(api.requests.singleWhere((q)=>q.path==_copies).cancelToken!.isCancelled,isTrue);
        expect(heldPost!.isCompleted,isFalse);
      }finally{heldPost!.complete((201,_receipt));}
      await Future<void>.delayed(Duration.zero);
      if(epoch!=null)await session.resumeProtectedReads(epoch,revalidate:false);
      expect(await check(r),LibraryCopyCreationOutcome.uncertain);
      expect(await confirm(r),LibraryCopyCreationOutcome.notSent);
      expect(creates(),1);expect(lookups(),0);noOtherPaths();
      // A new selected title after relock cannot replay this same accession.
      final selected=(await selection()).first;
      await expectLater(review(selected),failure(DirectoryFailureKind.forbidden));
      // selection() clears recorded requests, so verify no new mutation or
      // lookup after reopening the catalogue, and original one was asserted.
      expect(creates(),0);expect(lookups(),0);noOtherPaths();
    });
  }

  Future<Finder> visible(WidgetTester tester,Finder finder,{double step=130})async{
    if(finder.hitTestable().evaluate().isEmpty){
      if(finder.evaluate().length==1){await tester.ensureVisible(finder);await tester.pump();}
      else{await tester.scrollUntilVisible(finder,step,scrollable:find.byType(Scrollable).first,maxScrolls:100);await tester.pump();}
    }
    expect(finder.hitTestable(),findsOneWidget);return finder.hitTestable();
  }
  Future<void> tap(WidgetTester tester,String label,{double step=130})async{
    await tester.tap(await visible(tester,find.text(label),step:step));await tester.pumpAndSettle();
  }
  Future<void> openDetail(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[workspaceProvider.overrideWithValue(
      WorkspaceRuntime(session,directory,libraryNavigation:LibraryNavigationCapabilityGateway(dio,session)),
    )],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tap(tester,'Oak Grove');await tap(tester,'Library catalog');await tap(tester,'Review staff book register');
    await tap(tester,'Synthetic title');
  }

  Future<void> openCopy(WidgetTester tester)async{
    await openDetail(tester);await tap(tester,'Review creation of one copy record');
  }
  Future<void> prepareCopy(WidgetTester tester)async{
    await openCopy(tester);
    final input=find.widgetWithText(TextField,'New accession code');
    await tester.enterText(await visible(tester,input),' copy-123.01 ');
    await tap(tester,'Review exact copy record');
    expect(find.text('Accession: COPY-123.01'),findsOneWidget);
  }

  testWidgets('selected draft copy exact reviewed receipt and no loan or physical inference',(tester)async{
    await prepareCopy(tester);
    final button=find.widgetWithText(FilledButton,'Create reviewed copy record');
    await visible(tester,button);expect(tester.widget<FilledButton>(button).onPressed,isNull);
    expect(creates(),0);
    await tap(tester,'I confirm creating this exact copy record once.',step:-130);
    await tap(tester,'Create reviewed copy record');
    expect(find.text('Exact active copy record confirmed by private receipt and read-back.'),findsOneWidget);
    expect(creates(),1);expect(lookups(),1);
    expect(api.requests.where((r)=>r.path.contains('/loans')||r.path.contains('/reservations')),isEmpty);
    expect(find.text('Create reviewed copy record'),findsNothing);
  });
  testWidgets('unknown copy receipt offers no lookup or resend',(tester)async{
    await prepareCopy(tester);postStatus=503;
    await tap(tester,'I confirm creating this exact copy record once.');await tap(tester,'Create reviewed copy record');
    expect(find.text('Copy creation could not be confirmed. Do not resend.'),findsOneWidget);
    expect(find.text('Check exact known copy record only'),findsNothing);
    expect(creates(),1);expect(lookups(),0);
  });
  testWidgets('trusted copy receipt allows only exact known accession observation',(tester)async{
    await prepareCopy(tester);lookupStatus=503;
    await tap(tester,'I confirm creating this exact copy record once.');await tap(tester,'Create reviewed copy record');
    expect(find.text('Copy creation could not be confirmed. Do not resend.'),findsOneWidget);
    expect(creates(),1);expect(lookups(),1);
    lookupStatus=200;await tap(tester,'Check exact known copy record only');
    expect(find.textContaining('does not prove which request created it.'),findsOneWidget);
    expect(creates(),1);expect(lookups(),2);
  });

  testWidgets('raw rotation clears exact copy review without mutation',(tester)async{
    await prepareCopy(tester);final before=api.requests.length;
    final old=await session.access();await session.access(rejected:old);await tester.pumpAndSettle();
    expect(find.text('Accession: COPY-123.01'),findsNothing);expect(find.text('Create reviewed copy record'),findsNothing);
    expect(creates(),0);expect(api.requests.length,before);
  });

  testWidgets('owned copy input scrubs on idle expiry before next frame',(tester)async{
    await openCopy(tester);
    final input=find.widgetWithText(TextField,'New accession code');
    await tester.enterText(await visible(tester,input),'SECRET-CODE');
    final controller=tester.widget<TextField>(input).controller!;
    final action=tester.widget<FilledButton>(await visible(tester,find.widgetWithText(FilledButton,'Review exact copy record'))).onPressed!;
    final before=api.requests.length;
    (String,int)? snapshot;
    clock=now.add(const Duration(days:1));
    Timer(const Duration(milliseconds:300),(){final text=controller.text;action();snapshot=(text,api.requests.length);});
    await tester.pump(const Duration(milliseconds:300));
    expect(snapshot,('',before));await tester.pumpAndSettle();
    expect(find.text('SECRET-CODE'),findsNothing);expect(creates(),0);expect(api.requests.length,before);
  });
  testWidgets('explicit return clears copy review and cannot resend',(tester)async{
    await prepareCopy(tester);
    final close=tester.widget<OutlinedButton>(await visible(tester,find.widgetWithText(OutlinedButton,'Return to library register'),step:-130)).onPressed!;
    final before=api.requests.length;
    close();await tester.pumpAndSettle();
    expect(find.text('Accession: COPY-123.01'),findsNothing);expect(creates(),0);expect(api.requests.length,before);
  });
}
