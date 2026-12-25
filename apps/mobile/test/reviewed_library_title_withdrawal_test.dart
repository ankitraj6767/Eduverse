import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/library_navigation_capability.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,FilledButton,TextField;

import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const _base = '/api/v1/schools/$schoolId/library/books';
const _id = 'ad510321-0000-4000-8000-000000000001';
const _point = '$_base/$_id', _state = '$_point/state';
const _replacementReviewPath='$_point/draft-replacement-review',_replacementPostPath='$_point/reviewed-draft-replacement';
const _replacementId='ad510321-0000-4000-8000-000000000009',_replacementPoint='$_base/$_replacementId';
const _title = 'Synthetic title', _author = 'Synthetic author', _isbn = '9780306406157';
final _member = {...activeMember, 'permissions': ['library.manage']};
final _school = SchoolMembership.fromJson(_member);

Map<String, Object?> row({String state = 'PUBLISHED', int revision = 2,
    String? author = _author, String? isbn = _isbn}) => {
  'id': _id, 'title': _title, 'author': author, 'isbn': isbn,
  'state': state, 'revision': revision, 'activeCopies': 2, 'availableCopies': 1,
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter api;
  late DateTime clock;
  late Map<String, Object?> current;
  Object? receiptOverride, pointOverride;
  bool granted = true, duplicate = false, lost = false, lateLoss = false, unauthorized = false;
  String? fault;
  int puts = 0, pointStatus = 200;
  Completer<void>? held, started;
  bool replaceEnabled=false,replaceEligible=true,loseReplacementReceipt=false;
  int replacementPosts=0,replacementPointStatus=200;
  Map<String,Object?>? newDraft;
  Object? replacementReceiptOverride;
  String? malformedReplacementMembership,silentReplacementPath;
  bool malformedAfterReceipt=false,rejectSilentEnvelope=false;
  StreamController<Uint8List>? silentReplacementBody;
  Completer<void>? silentReplacementReady,silentReplacementDetached;

  setUp(() async {
    clock = now; current = row(); receiptOverride = null; pointOverride = null;
    granted = true; duplicate = false; lost = false; lateLoss = false; unauthorized = false;
    fault = null; puts = 0; pointStatus = 200; held = null; started = null;
    replaceEnabled=false;replaceEligible=true;loseReplacementReceipt=false;replacementPosts=0;replacementPointStatus=200;newDraft=null;replacementReceiptOverride=null;
    malformedReplacementMembership=null;malformedAfterReceipt=false;silentReplacementPath=null;rejectSilentEnvelope=false;
    silentReplacementBody=null;silentReplacementReady=null;silentReplacementDetached=null;
    session = WorkspaceSession(FakeAuth()..onRefresh = (_) => issued('withdraw-rotated', expires: 600),
        MemoryVault(), now: () => clock);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse: (reply, handler) {
      reply.headers.set('Cache-Control', 'no-store');
      if(replaceEnabled&&reply.data is ResponseBody){
        final path=reply.requestOptions.path;
        if(path==membershipPath&&malformedReplacementMembership!=null&&(!malformedAfterReceipt||replacementPosts>0)){
          final original=reply.data as ResponseBody;
          unawaited(original.stream.listen((_){}).cancel());
          final member=jsonEncode(_member);
          final raw=switch(malformedReplacementMembership){
            'duplicate id'=>'[${member.substring(0,member.length-1)},"id":"$schoolId"}]',
            'duplicate permissions'=>'[${member.substring(0,member.length-1)},"permissions":["library.manage"]}]',
            _=>jsonEncode([{..._member,'permissions':['library.manage','library.manage']}]),
          };
          reply.data=ResponseBody.fromString(raw,200,headers:{'content-type':['application/json'],'cache-control':['no-store']});
        }
        if(path==silentReplacementPath){
          final original=reply.data as ResponseBody;
          unawaited(original.stream.listen((_){}).cancel());
          final detached=silentReplacementDetached=Completer<void>();
          final stream=silentReplacementBody=StreamController<Uint8List>(onCancel:(){if(!detached.isCompleted)detached.complete();});
          stream.add(Uint8List.fromList(utf8.encode('{"partial":')));
          if(rejectSilentEnvelope)reply.headers.set('Cache-Control','public');
          reply.data=ResponseBody(stream.stream,200,headers:{'content-type':['application/json'],'cache-control':[rejectSilentEnvelope?'public':'no-store']});
          silentReplacementReady?.complete();
        }
      }
      if (reply.requestOptions.path == _point || reply.requestOptions.path == _state) {
        switch (fault) {
          case 'public': reply.headers.set('Cache-Control', 'public');
          case 'range': reply.headers.set('Content-Range', 'bytes 0-15/30');
          case 'length': reply.headers.set('Content-Length', '1');
          case 'charset': reply.headers.set('Content-Type', 'application/json; charset=iso-8859-1');
          case 'status': reply.statusCode = 201;
        }
      }
      handler.next(reply);
    }));
    api = DirectoryAdapter((r) async {
      if (r.path == membershipPath) {
        final member = granted ? _member : {..._member, 'permissions': ['library.read']};
        return (200, [member, if (duplicate) member]);
      }
      if (r.path == _base && r.method == 'GET') return (200, [current]);
      if(r.path=='/api/v1/schools/$schoolId/my-library/capability')return (200,{'enabled':true});
      expect(r.followRedirects, isFalse);
      expect(r.queryParameters, isEmpty);
      expect(r.headers['Cache-Control'], 'no-store');
      if(replaceEnabled&&r.path==_replacementReviewPath&&r.method=='GET'){
        if(!replaceEligible||current['state']!='DRAFT'||current['revision']!=0)return (409,null);
        return (200,{'schoolId':schoolId,'originalId':_id,'revision':0,'original':{
          'title':current['title'],'author':current['author'],'isbn':current['isbn'],
        }});
      }
      if(replaceEnabled&&r.path==_replacementPostPath&&r.method=='POST'){
        expect(r.data,{'expectedRevision':0,'expectedTitle':_title,'expectedAuthor':_author,'expectedIsbn':_isbn,
          'title':'Corrected synthetic title','author':null,'isbn':null});
        replacementPosts++;
        current={...current,'state':'ARCHIVED','revision':1};
        newDraft={'id':_replacementId,'title':'Corrected synthetic title','author':null,'isbn':null,
          'state':'DRAFT','revision':0,'activeCopies':0,'availableCopies':0};
        started?.complete();await held?.future;
        return loseReplacementReceipt?(503,null):(201,replacementReceiptOverride??{
          'schoolId':schoolId,'originalId':_id,'originalRevision':1,'replacementId':_replacementId,'replacementRevision':0,
          'original':{'title':_title,'author':_author,'isbn':_isbn},'replacement':{'title':'Corrected synthetic title','author':null,'isbn':null},
        });
      }
      if(replaceEnabled&&r.path==_replacementPoint&&r.method=='GET')return (replacementPointStatus,newDraft);
      if (r.path == _point && r.method == 'GET') {
        return unauthorized ? (401, null) : (pointStatus, pointOverride ?? current);
      }
      if (r.path != _state || r.method != 'PUT') return (404, null);
      expect(r.data, {'state': 'DRAFT', 'expectedRevision': current['revision']});
      expect(current['state'], 'PUBLISHED');
      puts++;
      current = {...current, 'state': 'DRAFT', 'revision': (current['revision'] as int) + 1,
        'activeCopies': 3, 'availableCopies': 2};
      started?.complete(); await held?.future;
      if (lateLoss) granted = false;
      return lost ? (503, null) : (200, receiptOverride ?? {...current, 'availableCopies': 1});
    });
    dio.httpClientAdapter = api;
    directory = SchoolDirectory(dio, session);
    await session.restore(); await session.signIn();
  });
  tearDown(() { session.dispose(); dio.close(force: true); });

  Future<(StaffCatalogBook, AccessLease)> selection([SchoolMembership? school]) async {
    final lease = await session.access();
    final selected = (await directory.staffLibraryBooks(school ?? _school, cancel: CancelToken())).rows.single;
    return (selected, lease);
  }

  Future<ReviewedLibraryTitleWithdrawal> review({CancelToken? lifetime}) async {
    final (book, lease) = await selection();
    return directory.reviewLibraryTitleWithdrawal(_school, book, lease, cancel: lifetime ?? CancelToken());
  }
  Future<LibraryTitleWithdrawalOutcome> confirm(ReviewedLibraryTitleWithdrawal review, {bool checked = true}) =>
      directory.confirmLibraryTitleWithdrawal(_school, review, confirmed: checked, cancel: CancelToken());
  Future<LibraryTitleWithdrawalOutcome> check(ReviewedLibraryTitleWithdrawal review) =>
      directory.checkLibraryTitleWithdrawal(_school, review, cancel: CancelToken());
  int lists() => api.requests.where((r) => r.path == _base).length;
  int points() => api.requests.where((r) => r.path == _point).length;

  test('exact published selection and current manager confirm one DRAFT CAS only', () async {
    final r = await review();
    final alternate = await review();
    expect(r.title, _title); expect(r.author, _author); expect(r.isbn, _isbn);
    expect(r.expectedRevision, 2);
    final before = api.requests.length;
    expect(await confirm(r, checked: false), LibraryTitleWithdrawalOutcome.notSent);
    expect(api.requests, hasLength(before));
    expect(await confirm(r), LibraryTitleWithdrawalOutcome.recorded);
    expect(await confirm(r), LibraryTitleWithdrawalOutcome.notSent);
    expect(await confirm(alternate), LibraryTitleWithdrawalOutcome.notSent);
    expect(puts, 1); expect(points(), 4); expect(lists(), 2);
    expect(current['state'], 'DRAFT'); expect(current['revision'], 3);
    expect(api.requests.where((r) => r.method == 'PUT').single.path, _state);
    expect(api.requests.where((r) => r.path.contains('/copies') || r.path.contains('/loans')), isEmpty);
  });

  test('reader, foreign selection, wrong state and stale same-generation lease cannot begin review', () async {
    final (book, lease) = await selection();
    final other = SchoolMembership.fromJson(_member);
    await expectLater(directory.reviewLibraryTitleWithdrawal(other, book, lease, cancel: CancelToken()),
      throwsA(isA<DirectoryFailure>()));
    await session.access(rejected: lease);
    await expectLater(directory.reviewLibraryTitleWithdrawal(_school, book, lease, cancel: CancelToken()),
      throwsA(isA<DirectoryFailure>()));
    final reader = SchoolMembership.fromJson({..._member, 'permissions': ['library.read']});
    final (readChoice, currentLease) = await selection(reader);
    expect(directory.canReviewLibraryTitleWithdrawal(reader, readChoice), isFalse);
    await expectLater(directory.reviewLibraryTitleWithdrawal(reader, readChoice, currentLease, cancel: CancelToken()),
      throwsA(isA<DirectoryFailure>()));
    for (final state in ['DRAFT', 'ARCHIVED']) {
      current = row(state: state);
      await expectLater(review(), throwsA(isA<DirectoryFailure>()));
    }
    expect(puts, 0); expect(points(), 0);
  });

  test('strict private point and exact immutable metadata required; coverage is not physical availability', () async {
    final (book, lease) = await selection();
    for (final point in [
      {...row(), 'title': 'Wrong'},
      row(author: null), row(isbn: null), row(revision: 3),
      {...row(), 'extra': true}, {...row(), 'availableCopies': 3},
      {...row(), 'id': 'ad510321-0000-4000-8000-000000000002'},
    ]) {
      pointOverride = point;
      await expectLater(directory.reviewLibraryTitleWithdrawal(_school, book, lease, cancel: CancelToken()),
        throwsA(isA<DirectoryFailure>()));
    }
    pointOverride = null;
    for (final mode in ['public', 'range', 'length', 'charset', 'status']) {
      fault = mode;
      await expectLater(directory.reviewLibraryTitleWithdrawal(_school, book, lease, cancel: CancelToken()),
        throwsA(isA<DirectoryFailure>()));
    }
    fault = null;
    duplicate = true;
    await expectLater(directory.reviewLibraryTitleWithdrawal(_school, book, lease, cancel: CancelToken()),
      throwsA(isA<DirectoryFailure>()));
    expect(puts, 0);
  });

  test('changed selected revision and late current grant loss prevent dispatch', () async {
    final r = await review();
    current = row(revision: 3);
    expect(await confirm(r), LibraryTitleWithdrawalOutcome.notSent);
    current = row();
    granted = false;
    expect(await confirm(r), LibraryTitleWithdrawalOutcome.notSent);
    expect(puts, 0);
  });

  test('lost write response can only check the exact known title, no duplicate dispatch or list scan', () async {
    final r = await review();
    final competing = await review();
    lost = true;
    expect(await confirm(r), LibraryTitleWithdrawalOutcome.uncertain);
    expect(r.mayCheck, isTrue);
    expect(await confirm(competing), LibraryTitleWithdrawalOutcome.notSent);
    final before = lists();
    expect(await check(r), LibraryTitleWithdrawalOutcome.observed);
    expect(r.mayCheck, isFalse);
    expect(await confirm(r), LibraryTitleWithdrawalOutcome.notSent);
    expect(lists(), before); expect(puts, 1);
  });

  test('wrong exact receipt or later contradictory point is sticky', () async {
    final r = await review();
    receiptOverride = {...row(state: 'DRAFT', revision: 3), 'title': 'Different'};
    expect(await confirm(r), LibraryTitleWithdrawalOutcome.uncertain);
    expect(r.mayCheck, isFalse);
    expect(await check(r), LibraryTitleWithdrawalOutcome.uncertain);
    current = row(revision: 4); receiptOverride = null;
    final next = await review(); lost = true;
    expect(await confirm(next), LibraryTitleWithdrawalOutcome.uncertain);
    current = row(state: 'DRAFT', revision: 6);
    expect(await check(next), LibraryTitleWithdrawalOutcome.uncertain);
    current = row(state: 'DRAFT', revision: 5);
    expect(await check(next), LibraryTitleWithdrawalOutcome.uncertain);
    expect(next.mayCheck, isFalse);
    expect(puts, 2);
  });

  for (final drift in ['same revision metadata', 'same revision state', 'regressed revision']) {
    test('contradictory $drift is sticky even if a later point matches', () async {
      final r = await review();
      lost = true;
      expect(await confirm(r), LibraryTitleWithdrawalOutcome.uncertain);
      final exact = current;
      pointOverride = switch (drift) {
        'same revision metadata' => {...row(), 'title': 'Different'},
        'same revision state' => row(state: 'DRAFT'),
        _ => row(revision: 1),
      };
      expect(await check(r), LibraryTitleWithdrawalOutcome.uncertain);
      expect(r.mayCheck, isFalse);
      pointOverride = exact;
      final before = api.requests.length;
      expect(await check(r), LibraryTitleWithdrawalOutcome.uncertain);
      expect(api.requests, hasLength(before));
      expect(puts, 1);
    });
  }

  test('exact unchanged original is not proof of failure and permits a later GET-only observation', () async {
    final r = await review();
    lost = true;
    expect(await confirm(r), LibraryTitleWithdrawalOutcome.uncertain);
    final exact = current;
    pointOverride = row();
    expect(await check(r), LibraryTitleWithdrawalOutcome.uncertain);
    expect(r.mayCheck, isTrue);
    pointOverride = exact;
    expect(await check(r), LibraryTitleWithdrawalOutcome.observed);
    expect(r.mayCheck, isFalse);
    expect(puts, 1);
  });

  test('late grant loss prevents success and known-only check cannot authorize itself', () async {
    final r = await review(); lateLoss = true;
    expect(await confirm(r), LibraryTitleWithdrawalOutcome.uncertain);
    expect(await check(r), LibraryTitleWithdrawalOutcome.uncertain);
    expect(puts, 1); expect(points(), 2);
  });

  for (final loss in ['rotation', 'raw suspension']) {
    test('held withdrawal on $loss clears retained metadata and suppresses receipt', () async {
      final r = await review();
      held = Completer<void>(); started = Completer<void>();
      final pending = confirm(r);
      await started!.future;
      final lease = await session.access();
      if (loss == 'rotation') {
        await session.access(rejected: lease);
      } else {
        session.suspendProtectedReads();
      }
      expect(r.title, isNull); expect(r.expectedRevision, isNull);
      expect(r.mayCheck, isFalse);
      held!.complete();
      expect(await pending, LibraryTitleWithdrawalOutcome.uncertain);
      expect(await confirm(r), LibraryTitleWithdrawalOutcome.notSent);
      expect(await check(r), LibraryTitleWithdrawalOutcome.uncertain);
      expect(puts, 1); expect(points(), 2);
    });
  }

  test('expiry or cancelled review lifetime cannot reopen a title', () async {
    final lifetime = CancelToken(), r = await review(lifetime: lifetime);
    lifetime.cancel();
    expect(r.title, isNull);
    expect(await confirm(r), LibraryTitleWithdrawalOutcome.notSent);
    final other = await review();
    clock = now.add(const Duration(days: 1));
    expect(other.expectedRevision, isNull);
    expect(await confirm(other), LibraryTitleWithdrawalOutcome.notSent);
    expect(puts, 0);
  });

  test('transport 401 does not refresh/retry the selected old title', () async {
    final (book, lease) = await selection();
    unauthorized = true;
    await expectLater(directory.reviewLibraryTitleWithdrawal(_school, book, lease, cancel: CancelToken()),
      throwsA(isA<DirectoryFailure>()));
    expect(points(), 1); expect(puts, 0);
    expect(session.isCurrentBearer(lease), isTrue);
  });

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

  Future<void> openWithdrawal(WidgetTester tester)async{
    await openDetail(tester);await tap(tester,'Review withdrawal of this published title');
  }
  testWidgets('selected published title withdraws exact one revision with private read-back',(tester)async{
    await openWithdrawal(tester);
    expect(find.text('Expected revision: 2'),findsOneWidget);
    final button=find.widgetWithText(FilledButton,'Confirm exact title withdrawal');
    await visible(tester,button);expect(tester.widget<FilledButton>(button).onPressed,isNull);expect(puts,0);
    await tap(tester,'I confirm withdrawing this exact title once.',step:-130);await tap(tester,'Confirm exact title withdrawal');
    expect(find.text('Exact title withdrawn to private draft and matching revision verified.'),findsOneWidget);
    expect(puts,1);expect(current['state'],'DRAFT');expect(current['revision'],3);
    expect(api.requests.where((r)=>r.path.contains('/copies')||r.path.contains('/loans')),isEmpty);
    expect(find.text('Confirm exact title withdrawal'),findsNothing);
  });
  testWidgets('withdrawal review scrubs on raw scope suspension without mutation',(tester)async{
    await openWithdrawal(tester);final before=api.requests.length;
    session.suspendProtectedReads();await tester.pumpAndSettle();
    expect(find.text('Expected revision: 2'),findsNothing);expect(find.text('Confirm exact title withdrawal'),findsNothing);
    expect(puts,0);expect(api.requests.length,before);
  });
  testWidgets('withdrawal uncertain can only check exact title and never resend',(tester)async{
    await openWithdrawal(tester);lost=true;
    await tap(tester,'I confirm withdrawing this exact title once.');await tap(tester,'Confirm exact title withdrawal');
    expect(find.text('Title withdrawal could not be confirmed. Do not resend.'),findsOneWidget);expect(puts,1);
    final before=lists();await tap(tester,'Check exact title revision only');
    expect(find.textContaining('does not prove which request changed it.'),findsOneWidget);
    expect(puts,1);expect(lists(),before);
  });
  void emptyDraft(){
    replaceEnabled=true;
    current={...row(state:'DRAFT',revision:0),'activeCopies':0,'availableCopies':0};
  }
  Future<ReviewedLibraryDraftReplacement> replacementReview({CancelToken? lifetime})async{
    final (book,lease)=await selection();
    return directory.reviewLibraryDraftReplacement(_school,book,lease,' Corrected synthetic title ','','',
      explicitNullIsbn:true,cancel:lifetime??CancelToken());
  }
  Future<LibraryDraftReplacementOutcome> replace(ReviewedLibraryDraftReplacement review,{bool confirmed=true})=>
    directory.confirmLibraryDraftReplacement(_school,review,confirmed:confirmed,cancel:CancelToken());
  Future<LibraryDraftReplacementOutcome> observeReplacement(ReviewedLibraryDraftReplacement review)=>
    directory.checkLibraryDraftReplacement(_school,review,cancel:CancelToken());

  test('replacement uses exact server DRAFT0 proof, explicit null and single immutable archived/new receipt',()async{
    emptyDraft();
    final r=await replacementReview(),other=await replacementReview();
    expect(r.originalTitle,_title);expect(r.title,'Corrected synthetic title');expect(r.isbn,isNull);
    final before=api.requests.length;
    expect(await replace(r,confirmed:false),LibraryDraftReplacementOutcome.notSent);
    expect(api.requests.length,before);
    expect(await replace(r),LibraryDraftReplacementOutcome.recorded);
    expect(current['state'],'ARCHIVED');expect(newDraft!['state'],'DRAFT');
    expect(await replace(other),LibraryDraftReplacementOutcome.notSent);
    expect(replacementPosts,1);
    expect(api.requests.where((x)=>x.path==_replacementPoint),hasLength(1));
    expect(api.requests.where((x)=>x.path.contains('/copies')||x.path.contains('/loans')),isEmpty);
  });

  test('local ISBN requires explicit null or valid different value and exact eligible server proof',()async{
    emptyDraft();
    expect(reviewLibraryDraftReplacementText('Title','','',explicitNullIsbn:false),isNull);
    expect(reviewLibraryDraftReplacementText('Title','',' ',explicitNullIsbn:false),isNull);
    expect(reviewLibraryDraftReplacementText('Title','','9780134685991',explicitNullIsbn:true),isNull);
    expect(reviewLibraryDraftReplacementText('Title','','9780134685991',explicitNullIsbn:false)?.isbn,'9780134685991');
    final (book,lease)=await selection();
    await expectLater(directory.reviewLibraryDraftReplacement(_school,book,lease,'Other','','0-306-40615-2',
      explicitNullIsbn:false,cancel:CancelToken()),throwsA(isA<DirectoryFailure>()));
    replaceEligible=false;
    await expectLater(replacementReview(),throwsA(isA<DirectoryFailure>()));
    replaceEligible=true;
    final r=await replacementReview();
    granted=false;
    expect(await replace(r),LibraryDraftReplacementOutcome.notSent);
    expect(replacementPosts,0);
  });

  for(final known in [true,false]){
    test('replacement uncertainty known=$known checks exact receipt IDs only, no list or resend',()async{
      emptyDraft();
      final r=await replacementReview();
      loseReplacementReceipt=!known;replacementPointStatus=503;
      expect(await replace(r),LibraryDraftReplacementOutcome.uncertain);
      expect(r.mayCheck,known);
      final before=api.requests.length,priorLists=lists();
      replacementPointStatus=200;
      expect(await observeReplacement(r),known?LibraryDraftReplacementOutcome.observed:LibraryDraftReplacementOutcome.uncertain);
      expect(lists(),priorLists);
      expect(api.requests.skip(before).where((x)=>x.path==_replacementPoint),hasLength(known?1:0));
      expect(await replace(r),LibraryDraftReplacementOutcome.notSent);
      expect(replacementPosts,1);
    });
  }

  test('known receipt with contradictory replacement target latches without another write',()async{
    emptyDraft();
    final r=await replacementReview();
    replacementPointStatus=503;
    expect(await replace(r),LibraryDraftReplacementOutcome.uncertain);
    replacementPointStatus=200;
    newDraft={...newDraft!,'title':'Different'};
    expect(await observeReplacement(r),LibraryDraftReplacementOutcome.uncertain);
    expect(r.mayCheck,isFalse);
    final before=api.requests.length;
    expect(await observeReplacement(r),LibraryDraftReplacementOutcome.uncertain);
    expect(api.requests.length,before);expect(replacementPosts,1);
  });

  for(final loss in ['raw','rotation','lifetime']){
    test('owned held replacement $loss erases exact metadata and suppresses known readback',()async{
      emptyDraft();
      final lifetime=CancelToken(),r=await replacementReview(lifetime:lifetime),caller=CancelToken();
      started=Completer<void>();held=Completer<void>();
      final pending=directory.confirmLibraryDraftReplacement(_school,r,confirmed:true,cancel:caller);
      await started!.future;
      if(loss=='raw'){session.suspendProtectedReads();}
      else if(loss=='rotation'){await session.access(rejected:await session.access());}
      else{lifetime.cancel();}
      expect(await pending.timeout(const Duration(seconds:2)),LibraryDraftReplacementOutcome.uncertain);
      expect(caller.isCancelled,isFalse);expect(r.title,isNull);expect(r.originalTitle,isNull);expect(r.mayCheck,isFalse);
      held!.complete();await Future<void>.delayed(Duration.zero);
      expect(await replace(r),LibraryDraftReplacementOutcome.notSent);
      expect(replacementPosts,1);
      expect(api.requests.where((x)=>x.path==_replacementPoint),isEmpty);
    });
  }


  for(final malformed in ['duplicate id','duplicate permissions','duplicate permission array']){
    test('replacement strict membership denies $malformed before dispatch and after authenticated receipt',()async{
      emptyDraft();
      final first=await replacementReview();
      malformedReplacementMembership=malformed;
      expect(await replace(first),LibraryDraftReplacementOutcome.notSent);
      expect(replacementPosts,0);
      malformedReplacementMembership=null;
      final review=await replacementReview();
      malformedAfterReceipt=true;malformedReplacementMembership=malformed;
      expect(await replace(review),LibraryDraftReplacementOutcome.uncertain);
      expect(review.mayCheck,isTrue);expect(replacementPosts,1);
      final before=api.requests.length;
      expect(await observeReplacement(review),LibraryDraftReplacementOutcome.uncertain);
      expect(api.requests.skip(before).where((r)=>r.path==_replacementPoint),isEmpty);
      malformedReplacementMembership=null;
      expect(await observeReplacement(review),LibraryDraftReplacementOutcome.observed);
      expect(await replace(review),LibraryDraftReplacementOutcome.notSent);
      expect(replacementPosts,1);
    });
  }

  for(final loss in ['raw','rotation']){
    test('replacement silent postheader membership detaches on $loss before write',()async{
      emptyDraft();
      final review=await replacementReview(),caller=CancelToken();
      silentReplacementPath=membershipPath;silentReplacementReady=Completer<void>();
      final pending=directory.confirmLibraryDraftReplacement(_school,review,confirmed:true,cancel:caller);
      await silentReplacementReady!.future;
      await Future<void>.delayed(Duration.zero);
      if(loss=='raw'){session.suspendProtectedReads();}
      else{await session.access(rejected:await session.access());}
      expect(await pending.timeout(const Duration(seconds:2)),LibraryDraftReplacementOutcome.notSent);
      await silentReplacementDetached!.future.timeout(const Duration(seconds:2));
      expect(caller.isCancelled,isFalse);
      expect(review.title,isNull);expect(review.mayCheck,isFalse);expect(replacementPosts,0);
      await silentReplacementBody!.close();
    });
  }
  for(final loss in ['raw','rotation']){
    test('replacement silent known point detaches on $loss after one POST',()async{
      emptyDraft();
      final review=await replacementReview(),caller=CancelToken();
      silentReplacementPath=_replacementPoint;silentReplacementReady=Completer<void>();
      final pending=directory.confirmLibraryDraftReplacement(_school,review,confirmed:true,cancel:caller);
      await silentReplacementReady!.future;
      await Future<void>.delayed(Duration.zero);
      if(loss=='raw'){session.suspendProtectedReads();}
      else{await session.access(rejected:await session.access());}
      expect(await pending.timeout(const Duration(seconds:2)),LibraryDraftReplacementOutcome.uncertain);
      await silentReplacementDetached!.future.timeout(const Duration(seconds:2));
      expect(caller.isCancelled,isFalse);expect(review.title,isNull);expect(review.mayCheck,isFalse);expect(replacementPosts,1);
      await silentReplacementBody!.close();
      expect(await replace(review),LibraryDraftReplacementOutcome.notSent);
    });
  }

  test('replacement rejected private membership envelope detaches unread stream without cancelling caller',()async{
    emptyDraft();
    final review=await replacementReview(),caller=CancelToken();
    silentReplacementPath=membershipPath;silentReplacementReady=Completer<void>();rejectSilentEnvelope=true;
    expect(await directory.confirmLibraryDraftReplacement(_school,review,confirmed:true,cancel:caller)
      .timeout(const Duration(seconds:2)),LibraryDraftReplacementOutcome.notSent);
    await silentReplacementDetached!.future.timeout(const Duration(seconds:2));
    expect(caller.isCancelled,isFalse);expect(replacementPosts,0);
    await silentReplacementBody!.close();
  });

  Future<void> prepareReplacementWidget(WidgetTester tester)async{
    emptyDraft();await openDetail(tester);
    await tap(tester,'Review replacement of this empty draft title');
    await tester.enterText(await visible(tester,find.widgetWithText(TextField,'Corrected title')),'Corrected synthetic title');
    await tester.pumpAndSettle();
    await tap(tester,'Explicitly create replacement without ISBN');
    await tap(tester,'Review exact draft replacement');
    expect(find.text('New private draft: Corrected synthetic title'),findsOneWidget);
    expect(find.text('New ISBN: Explicitly none'),findsOneWidget);
  }
  testWidgets('selected draft replacement explicitly reviews archive/new and confirms once',(tester)async{
    await prepareReplacementWidget(tester);
    expect(replacementPosts,0);
    final button=find.widgetWithText(FilledButton,'Confirm exact draft replacement');
    await visible(tester,button);expect(tester.widget<FilledButton>(button).onPressed,isNull);
    await tap(tester,'I confirm this exact draft replacement once.',step:-130);
    await tap(tester,'Confirm exact draft replacement');
    expect(find.text('Exact original archived and replacement draft confirmed by receipt and read-back.'),findsOneWidget);
    expect(replacementPosts,1);
  });
  testWidgets('replacement review raw scope loss removes corrected metadata without write',(tester)async{
    await prepareReplacementWidget(tester);
    final before=api.requests.length;
    session.suspendProtectedReads();await tester.pumpAndSettle();
    expect(find.text('New private draft: Corrected synthetic title'),findsNothing);
    expect(find.text('Confirm exact draft replacement'),findsNothing);
    expect(api.requests.length,before);expect(replacementPosts,0);
  });


}
