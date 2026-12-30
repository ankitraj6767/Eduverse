import 'dart:async';
import 'dart:typed_data' show Uint8List;
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,TextField,FilledButton,SizedBox;
import 'class_roster_test.dart' show studentAt;
import 'my_children_test.dart' show activeMember,membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _root='/api/v1/schools/$schoolId',_cap='$_root/recognition/capabilities',_students='$_root/students';
final _list='$_students/${studentAt(1)['id']}/recognition',_context='$_list/draft-context',
  _review='$_list/reviewed-draft/review',_confirm='$_list/reviewed-draft/confirm',_point='$_list/$_record';
const _year='10274131-70d2-43c0-9c66-000000000080',_operation='10274131-70d2-43c0-9c66-000000000081',
  _record='10274131-70d2-83c0-9c66-000000000082',_day='2028-02-29',_title='Synthetic positive teamwork',
  _fingerprint='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _grants=['students.read','recognition.records.read','recognition.draft'];
const _placement={'academicYearId':_year,'academicYearLabel':'Synthetic year','classLabel':'Synthetic class','section':'A'};
const _reviewWire={'academicYearLabel':'Synthetic year','classLabel':'Synthetic class','section':'A','schoolDay':_day,
  'kind':'TEAMWORK','title':_title,'operationId':_operation,'expectedFingerprint':_fingerprint};
const _receipt={'id':_record,'state':'DRAFT','revision':0,'operationId':_operation,'intentFingerprint':_fingerprint};
const _pointWire={'id':_record,'kind':'TEAMWORK','title':_title,'academicYearLabel':'Synthetic year','classLabel':'Synthetic class',
  'section':'A','recordedOn':_day,'releasedOn':null,'state':'DRAFT','revision':0};

void main(){
  late WorkspaceSession session;late SchoolDirectory directory;late SchoolMembership school;late Dio dio;late DirectoryAdapter api;
  late DateTime clock;
  late List<String> grants;
  bool disabled=false,lateLoss=false,drop=false,pointUnavailable=false;
  Object? reviewWire,receiptWire,pointWire,contextWire;String day=_day;
  setUp(()async{
    grants=[..._grants];disabled=lateLoss=drop=pointUnavailable=false;clock=now;day=_day;
    reviewWire=_reviewWire;receiptWire=_receipt;pointWire=_pointWire;contextWire={'placements':[_placement]};
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('recognition-author-rotated',expires:600),MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){r.headers.set('Cache-Control','no-store');h.next(r);}));
    api=DirectoryAdapter((r)async{
      if(r.path==membershipPath)return (200,[{...activeMember,'permissions':grants}]);
      if(r.path==_students)return (200,[studentAt(1)]);
      if(r.path==_cap) {
        return (200,{'canRead':!disabled&&grants.contains(_grants[1]),'canDraft':!disabled&&grants.contains(_grants[2]),
          'canReview':false,'canPublish':false,'schoolToday':day,'titleGuidance':'Use one positive title.'});
      }
      if(r.path==_context)return (200,contextWire);
      if(r.path==_list&&r.method=='GET')return (200,[]);
      expect(r.queryParameters,isEmpty);expect(r.followRedirects,isFalse);
      expect(r.headers['Cache-Control'],'no-store');
      if(r.path==_review){
        expect(r.method,'POST');expect(r.data,{'academicYearId':_year,'kind':'TEAMWORK','title':_title});
        return (200,reviewWire);
      }
      if(r.path==_confirm){
        expect(r.method,'POST');expect(r.data,{'academicYearId':_year,'kind':'TEAMWORK','title':_title,
          'operationId':_operation,'expectedFingerprint':_fingerprint});
        if(lateLoss){grants.remove(_grants[2]);}
        return drop?(503,null):(201,receiptWire);
      }
      if(r.path==_point){expect(r.method,'GET');return pointUnavailable?(503,null):(200,pointWire);}
      throw StateError('Unexpected recognition discovery, replay or mutation');
    });
    dio.httpClientAdapter=api;directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();school=(await directory.memberships()).single;
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<RecognitionDraftAuthoring> open([CancelToken? lifetime])async{
    final student=(await directory.currentStudentDirectory(school,cancel:CancelToken())).students.single.recognitionStudent!;
    return directory.openRecognitionDraftAuthoring(school,student,await session.access(),cancel:lifetime??CancelToken());
  }
  Future<void> prepare(RecognitionDraftAuthoring a)=>directory.prepareRecognitionDraftAuthor(
    school,a,a.placements.single,RecognitionKind.teamwork,_title,cancel:CancelToken());
  Future<RecognitionAuthorOutcome> confirm(RecognitionDraftAuthoring a,{bool confirmed=true,CancelToken? caller})=>
    directory.confirmRecognitionDraftAuthor(school,a,confirmed:confirmed,cancel:caller??CancelToken());
  Future<RecognitionAuthorOutcome> check(RecognitionDraftAuthoring a)=>directory.checkRecognitionDraftAuthor(school,a,cancel:CancelToken());
  int sent()=>api.requests.where((r)=>r.path==_confirm).length;
  int points()=>api.requests.where((r)=>r.path==_point).length;

  test('current author grant and independent read are both required before opening editor',()async{
    grants.remove(_grants[2]);
    await expectLater(open(),throwsA(isA<DirectoryFailure>()));
    expect(sent(),0);
    expect(api.requests.where((q)=>q.path==_review),isEmpty);
  });
  test('canonical single positive title refuses controls and silent trim',(){
    expect(validRecognitionAuthorTitle(_title),isTrue);
    for(final x in ['',' $_title','$_title ','a\nb',String.fromCharCode(0xd800),List.filled(101,'a').join()]){
      expect(validRecognitionAuthorTitle(x),isFalse);
    }
  });
  test('review exact native placement and one confirmed draft with private known-ID point',()async{
    final a=await open(),b=await open();
    expect(a.placements.single.year,'Synthetic year');
    expect(a.placements.single.toString(),isNot(contains(_year)));
    await prepare(a);await prepare(b);
    expect(a.preview?.title,_title);expect(a.preview.toString(),isNot(contains(_operation)));
    expect(await confirm(a,confirmed:false),RecognitionAuthorOutcome.notSent);expect(sent(),0);expect(points(),0);
    expect(await confirm(a),RecognitionAuthorOutcome.recorded);expect(a.preview,isNull);expect(sent(),1);expect(points(),1);
    expect(await confirm(b),RecognitionAuthorOutcome.notSent);
    expect(await confirm(a),RecognitionAuthorOutcome.notSent);expect(sent(),1);
    final next=await open();await expectLater(prepare(next),throwsA(isA<DirectoryFailure>()));
    expect(sent(),1);
  });
  for(final loss in ['read','draft','module','day','changed placement']){
    test('current $loss before confirmation denies without mutation',()async{
      final a=await open();await prepare(a);
      if(loss=='read'){grants.remove(_grants[1]);}
      else if(loss=='draft'){grants.remove(_grants[2]);}
      else if(loss=='module'){disabled=true;}
      else if(loss=='day'){day='2028-03-01';}
      else{contextWire={'placements':[{..._placement,'classLabel':'Different class'}]};}
      expect(await confirm(a),RecognitionAuthorOutcome.notSent);
      expect(a.preview,isNull);expect(a.placements,isEmpty);expect(sent(),0);expect(points(),0);
    });
  }
  for(final fault in ['day','label','title','op','hash','raw id']){
    test('wrong reviewed $fault never exposes confirmation',()async{
      final a=await open();
      reviewWire=switch(fault){
        'day'=>{..._reviewWire,'schoolDay':'2028-03-01'},'label'=>{..._reviewWire,'classLabel':'Other'},
        'title'=>{..._reviewWire,'title':'Other'},'op'=>{..._reviewWire,'operationId':_record},
        'hash'=>{..._reviewWire,'expectedFingerprint':'bad'},_=>{..._reviewWire,'classId':_year},
      };
      await expectLater(prepare(a),throwsA(isA<DirectoryFailure>()));
      expect(a.preview,isNull);expect(await confirm(a),RecognitionAuthorOutcome.notSent);expect(sent(),0);
    });
  }
  for(final fault in ['lost','record','op','hash','state','late grant','point mismatch']){
    test('uncertain $fault permanently prevents attempt replay or unknown-ID recovery',()async{
      final a=await open();await prepare(a);
      if(fault=='lost'){drop=true;}
      else if(fault=='record'){receiptWire={..._receipt,'id':_operation};}
      else if(fault=='op'){receiptWire={..._receipt,'operationId':_year};}
      else if(fault=='hash'){receiptWire={..._receipt,'intentFingerprint':'wrong'};}
      else if(fault=='state'){receiptWire={..._receipt,'state':'APPROVED'};}
      else if(fault=='late grant'){lateLoss=true;}
      else{pointWire={..._pointWire,'title':'Different'};}
      expect(await confirm(a),RecognitionAuthorOutcome.uncertain);expect(a.preview,isNull);expect(a.mayCheck,isFalse);
      final before=api.requests.length;
      expect(await check(a),RecognitionAuthorOutcome.uncertain);expect(await confirm(a),RecognitionAuthorOutcome.notSent);
      expect(api.requests.length,before);expect(sent(),1);expect(points(),fault=='point mismatch'?1:0);
    });
  }
  for(final deny in [false,true]){
    test('valid receipt permits only exact one readback after temporary point loss, denial=$deny',()async{
      final a=await open();await prepare(a);pointUnavailable=true;
      expect(await confirm(a),RecognitionAuthorOutcome.uncertain);expect(a.mayCheck,isTrue);
      pointUnavailable=false;if(deny){disabled=true;}
      final before=api.requests.length;
      expect(await check(a),deny?RecognitionAuthorOutcome.uncertain:RecognitionAuthorOutcome.observed);
      expect(api.requests.skip(before).every((q)=>q.method=='GET'),isTrue);
      expect(a.preview,isNull);expect(a.mayCheck,isFalse);expect(sent(),1);
    });
  }
  for(final loss in ['expiry','rotation','lifetime']){
    test('held confirm body loses $loss and scrubs without caller cancellation',()async{
      final life=CancelToken(),a=await open(life),lease=await session.access(),caller=CancelToken();await prepare(a);
      final listening=Completer<void>(),detached=Completer<void>(),prefix=Completer<void>();var delivered=0;
      final stream=StreamController<Uint8List>.broadcast(onListen:(){listening.complete();},onCancel:(){detached.complete();});
      dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
        if(response.requestOptions.path==_confirm){
          response.data=ResponseBody(stream.stream.map((chunk){delivered++;if(!prefix.isCompleted){prefix.complete();}return chunk;}),
            201,headers:{'content-type':['application/json'],'cache-control':['no-store']});
        }handler.next(response);
      }));
      final pending=confirm(a,caller:caller);
      try{
        await listening.future.timeout(const Duration(seconds:2));
        stream.add(Uint8List.fromList('{"id":"'.codeUnits));await prefix.future.timeout(const Duration(seconds:2));
        if(loss=='expiry'){clock=now.add(const Duration(hours:2));expect(a.preview,isNull);}
        else if(loss=='rotation'){await session.access(rejected:lease);}
        else{life.cancel();}
        expect(await pending.timeout(const Duration(seconds:2)),RecognitionAuthorOutcome.uncertain);
        await detached.future.timeout(const Duration(seconds:2));expect(caller.isCancelled,isFalse);
        clock=now;stream.add(Uint8List.fromList('late'.codeUnits));await Future<void>.delayed(Duration.zero);
        expect(delivered,1);expect(a.preview,isNull);expect(a.placements,isEmpty);
        expect(await confirm(a),RecognitionAuthorOutcome.notSent);expect(sent(),1);expect(points(),0);
      }finally{await stream.close().timeout(const Duration(seconds:2));}
    });
  }
  for(final save in [false,true]){
  testWidgets('new recognition draft exact preview ${save?'confirms one write':'does not write'}',(tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
      child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    Future<void> tap(String label)async{
      final target=find.text(label).hitTestable();
      await tester.scrollUntilVisible(target,130,maxScrolls:100,scrollable:find.byType(Scrollable).first);
      await tester.tap(target);await tester.pumpAndSettle();
    }
    await tap(activeMember['displayName'] as String);await tap('Student directory');
    await tap('View recorded recognition');await tap('Review new private recognition draft');
    await tap('Synthetic year · Synthetic class · Section A');await tap('Teamwork');
    final field=find.widgetWithText(TextField,'Positive achievement title');
    await tester.scrollUntilVisible(field,130,scrollable:find.byType(Scrollable).first);
    await tester.enterText(field,_title);await tester.pumpAndSettle();
    await tap('Review exact private recognition draft');
    expect(find.text(_title),findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Create reviewed recognition draft once')).onPressed,isNull);
    expect(sent(),0);expect(points(),0);
    if(save){
      await tap('Confirm this exact private recognition draft once');await tap('Create reviewed recognition draft once');
      expect(find.text('Exact private recognition draft receipt and current readback matched. Nothing was released.'),findsOneWidget);
      expect(sent(),1);expect(points(),1);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
  }

  for(final loss in ['expiry','rotation']){
    testWidgets('idle reviewed recognition preview closes on bearer $loss before confirmation',(tester)async{
      await tester.pumpWidget(ProviderScope(overrides:[workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
        child:const EduverseApp(initialLocation:'/workspace')));
      try{
        await tester.pumpAndSettle();
        Future<void> tap(String label)async{
          final target=find.text(label).hitTestable();
          await tester.scrollUntilVisible(target,130,maxScrolls:100,scrollable:find.byType(Scrollable).first);
          await tester.tap(target);await tester.pumpAndSettle();
        }
        await tap(activeMember['displayName'] as String);await tap('Student directory');
        await tap('View recorded recognition');await tap('Review new private recognition draft');
        await tap('Synthetic year · Synthetic class · Section A');await tap('Teamwork');
        final field=find.widgetWithText(TextField,'Positive achievement title');
        await tester.scrollUntilVisible(field,130,scrollable:find.byType(Scrollable).first);
        await tester.enterText(field,_title);await tester.pumpAndSettle();
        await tap('Review exact private recognition draft');
        expect(find.text(_title),findsOneWidget);
        expect(find.text('Placement: Synthetic year · Synthetic class · Section A'),findsOneWidget);
        await tap('Confirm this exact private recognition draft once');
        final confirmation=find.widgetWithText(FilledButton,'Create reviewed recognition draft once');
        await tester.scrollUntilVisible(confirmation,130,scrollable:find.byType(Scrollable).first);
        final staleConfirm=tester.widget<FilledButton>(confirmation).onPressed;
        expect(staleConfirm,isNotNull);
        final before=api.requests.where((q)=>q.path==_review).length;
        expect(before,1);expect(sent(),0);expect(points(),0);
        final lease=await session.access();
        expect(session.isCurrentBearer(lease),isTrue);
        if(loss=='expiry'){
          clock=now.add(const Duration(hours:2));
        }else{
          final fresh=await session.access(rejected:lease);
          expect(session.isCurrentBearer(fresh),isTrue);
        }
        expect(session.isCurrentBearer(lease),isFalse);
        await tester.pump(const Duration(milliseconds:250));
        await tester.pumpAndSettle();
        expect(find.text('Recognition authoring closed'),findsOneWidget);
        expect(find.text(_title),findsNothing);
        expect(find.text('Placement: Synthetic year · Synthetic class · Section A'),findsNothing);
        expect(find.text('Confirm this exact private recognition draft once'),findsNothing);
        expect(confirmation,findsNothing);
        // No user action or new review occurred. Even a retained callback
        // cannot submit or restore the old reviewed draft after access loss.
        staleConfirm!();await tester.pumpAndSettle();
        clock=now;await tester.pump(const Duration(milliseconds:250));
        await tester.pumpAndSettle();
        expect(find.text('Recognition authoring closed'),findsOneWidget);
        expect(find.text(_title),findsNothing);expect(confirmation,findsNothing);
        expect(api.requests.where((q)=>q.path==_review).length,before);
        expect(sent(),0);expect(points(),0);
      }finally{
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });
  }
}
