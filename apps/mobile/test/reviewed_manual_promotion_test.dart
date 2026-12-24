import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show FilledButton,Scrollable;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

const _grants=['academics.read','academics.manage','students.read','placement_provenance.read'];
final _member={...allowedSchool,'permissions':_grants};
final _school=SchoolMembership.fromJson(_member);
const _student='b1790000-8f27-4018-8000-000000000001',
  _source='b1790000-8f27-4018-8000-000000000002',_sourceClass='b1790000-8f27-4018-8000-000000000003',
  _target='b1790000-8f27-4018-8000-000000000004',_targetClass='b1790000-8f27-4018-8000-000000000005',
  _alternate='b1790000-8f27-4018-8000-000000000006',_tie='b1790000-8f27-4018-8000-000000000007',
  _later='b1790000-8f27-4018-8000-000000000008';
const _students='/api/v1/schools/$schoolId/students',_identity='$_students/$_student',_history='$_identity/placements',
  _years='/api/v1/schools/$schoolId/academic-years',
  _sourceClasses='$_years/$_source/classes',_targetClasses='$_years/$_target/classes',
  _provenance='$_years/$_source/classes/$_sourceClass/students/$_student/placement-provenance',
  _write='$_years/$_source/students/$_student/promotion';
const _learner={'id':_student,'studentNumber':'SYN-ONE','displayName':'Synthetic learner'};
const _sourceYear={'id':_source,'label':'Source year','startsOn':'2030-01-01','endsOn':'2030-12-31'};
const _targetYear={'id':_target,'label':'Target year','startsOn':'2031-01-01','endsOn':'2031-12-31'};
const _tieYear={'id':_tie,'label':'Another next year','startsOn':'2031-01-01','endsOn':'2031-09-01'};
const _laterYear={'id':_later,'label':'Later year','startsOn':'2032-01-01','endsOn':'2032-12-31'};
const _sourceRow={'id':_sourceClass,'yearId':_source,'label':'Source class','section':'A'};
const _targetRow={'id':_targetClass,'yearId':_target,'label':'Target class','section':'A'};
const _altRow={'id':_alternate,'yearId':_target,'label':'Target class','section':'B'};
const _sourcePlacement={'yearId':_source,'classId':_sourceClass,'yearLabel':'Source year',
  'startsOn':'2030-01-01','endsOn':'2030-12-31','classLabel':'Source class','section':'A'};
const _placedAt='2030-01-02T10:00:00.123456+00:00',_promotedAt='2030-12-01T10:00:00.654321+00:00';
Map<String,Object> _targetPlacement(String cls)=>{'yearId':_target,'classId':cls,'yearLabel':'Target year',
  'startsOn':'2031-01-01','endsOn':'2031-12-31','classLabel':'Target class','section':cls==_targetClass?'A':'B'};

void main(){
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter api;
  late List<String> grants;
  late Object yearsWire,classesWire;
  late int identityRevision,provenanceStatus;
  late bool lose,commit,unsafe,wrongReceipt,lateLoss,hideOutgoing,wrongTimestamp,duplicateMember,capHistory;
  String? placed,promoted,targetMetadata;
  late bool wrongSourceTimestamp;
  late String name,expectedBearer;
  setUp(()async{
    grants=_grants;yearsWire=[_laterYear,_targetYear,_tieYear,_sourceYear];classesWire=[_targetRow,_altRow];
    identityRevision=2;provenanceStatus=200;lose=false;commit=true;unsafe=false;wrongReceipt=false;
    lateLoss=false;hideOutgoing=false;wrongTimestamp=false;duplicateMember=false;capHistory=false;
    placed=null;promoted=null;targetMetadata=null;wrongSourceTimestamp=false;name='Synthetic learner';expectedBearer='Bearer access-initial';
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));directory=SchoolDirectory(dio,session);
    api=DirectoryAdapter((r){
      expect(r.followRedirects,isFalse);
      if(r.path=='/api/v1/me/schools'){
        return (200,[{..._member,'permissions':grants},if(duplicateMember){..._member,'permissions':grants}]);
      }
      if(r.path==_students&&r.method=='GET'){return (200,[_learner]);}
      expect(r.queryParameters,isEmpty);expect(r.headers['Authorization'],expectedBearer);
      if(r.method=='PUT'){
        expect(r.path,_write);
        final cls=(r.data as Map<String,Object?>)['targetClassId'];
        expect(cls,anyOf(_targetClass,_alternate));expect(r.data,{'targetYearId':_target,'targetClassId':cls});
        if(commit){placed=cls as String;promoted=_promotedAt;}
        if(lateLoss){grants=['academics.read','academics.manage','students.read'];}
        return lose?(503,null):(200,{'studentId':_student,'sourceYearId':_source,'targetYearId':_target,
          'targetClassId':wrongReceipt?_alternate:cls,'promotedAt':_promotedAt});
      }
      expect(r.method,'GET');expect(r.data,isNull);
      if(r.path==_identity){return (200,{..._learner,'revision':identityRevision,'displayName':name});}
      if(r.path==_years){return (200,yearsWire);}
      if(r.path==_sourceClasses){return (200,[_sourceRow]);}
      if(r.path==_targetClasses){return (200,classesWire);}
      if(r.path==_history){
        return (200,[if(placed!=null){
          ..._targetPlacement(placed!),
          if(targetMetadata=='yearLabel')'yearLabel':'Different year label',
          if(targetMetadata=='startsOn')'startsOn':'2031-01-02',
          if(targetMetadata=='endsOn')'endsOn':'2031-12-30',
          if(targetMetadata=='classLabel')'classLabel':'Different class label',
          if(targetMetadata=='section')'section':'Z',
        },_sourcePlacement,
          if(capHistory)for(var i=0;i<99;i++) {
            ..._sourcePlacement,'yearId':'b1790000-8f27-4018-8000-${(100+i).toString().padLeft(12,'0')}',
          }]);
      }
      if(r.path==_provenance){
        return provenanceStatus!=200?(provenanceStatus,null):(200,{
          'schoolToday':'2030-12-01','timezone':'Asia/Kolkata',
          'academicYearStartsOn':'2030-01-01','academicYearEndsOn':'2030-12-31',
          'placementRecordedAt':wrongSourceTimestamp?'2030-01-03T10:00:00Z':_placedAt,
          'outgoingPromotionRecordedAt':hideOutgoing?null:wrongTimestamp?'2030-12-02T10:00:00Z':promoted,
        });
      }
      throw StateError('Unexpected route; no preview/apply or broad lookup');
    });
    dio.httpClientAdapter=api;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control',unsafe&&r.requestOptions.path==_write?'public':'no-store');h.next(r);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<StudentPlacement> selected()async{
    final student=(await directory.students(_school)).students.single.placement!;
    return (await directory.studentPlacements(_school,student)).single;
  }
  Future<ManualPromotionYears> years(StudentPlacement s)=>directory.manualPromotionYears(_school,s,cancel:CancelToken());
  Future<ManualPromotionClasses> classes(StudentPlacement s,ManualPromotionYears y)=>directory.manualPromotionClasses(
    _school,s,y,y.years.firstWhere((v)=>v.label=='Target year'),cancel:CancelToken());
  Future<ReviewedManualPromotion> review(StudentPlacement s,ManualPromotionClasses c,{bool alternative=false})=>
    directory.reviewManualPromotion(_school,s,c,alternative?c.classes.last:c.classes.first,cancel:CancelToken());
  Future<ManualPromotionOutcome> confirm(StudentPlacement s,ReviewedManualPromotion r,{bool checked=true})=>
    directory.confirmManualPromotion(_school,s,r,confirmed:checked,cancel:CancelToken());
  Future<ManualPromotionOutcome> check(StudentPlacement s,ReviewedManualPromotion r)=>
    directory.checkManualPromotion(_school,s,r,cancel:CancelToken());
  int writes()=>api.requests.where((r)=>r.method!='GET').length;
  int calls(String path)=>api.requests.where((r)=>r.path==path).length;

  test('known selected source, earliest later ties, exact target and one original PUT200 with fresh noncausal historical tuple',()async{
    final s=await selected(),y=await years(s);
    expect(y.years.map((v)=>v.label),unorderedEquals(['Target year','Another next year']));
    expect(calls(_targetClasses),0);expect(writes(),0);
    final c=await classes(s,y),r=await review(s,c),other=await review(s,c,alternative:true);
    expect(r.sourceYear,'Source year');expect(r.sourceClass,'Source class');expect(r.sourceSection,'A');
    expect(r.targetYear,'Target year');expect(r.targetClass,'Target class');expect(r.targetSection,'A');
    expect(r.targetAlreadyPlaced,isFalse);
    final before=api.requests.length,p=calls(_provenance),h=calls(_history);
    expect(await confirm(s,r,checked:false),ManualPromotionOutcome.notSent);
    expect(api.requests.length,before);
    expect(await confirm(s,r),ManualPromotionOutcome.recorded);
    expect(calls(_provenance),greaterThan(p));expect(calls(_history),greaterThan(h));
    expect(placed,_targetClass);expect(promoted,_promotedAt);
    expect(api.requests.where((v)=>v.method!='GET').map((v)=>v.path),[_write]);
    expect(await confirm(s,r),ManualPromotionOutcome.notSent);
    expect(await confirm(s,other),ManualPromotionOutcome.notSent);expect(writes(),1);
    expect(r.mayCheck,isFalse);
  });
  test('exact preexisting target placement does not itself prove promotion; other class conflicts',()async{
    final s=await selected(),c=await classes(s,await years(s));
    placed=_alternate;
    await expectLater(review(s,c),throwsA(isA<DirectoryFailure>()));
    final r=await review(s,c,alternative:true);
    expect(r.targetAlreadyPlaced,isTrue);expect(writes(),0);
    expect(await confirm(s,r),ManualPromotionOutcome.recorded);expect(writes(),1);
  });
  test('literal provenance authority, current complete membership, capped history/year and wrong catalogue deny',()async{
    final s=await selected();
    for(final grant in _grants){
      grants=_grants.where((g)=>g!=grant).toList();
      await expectLater(years(s),throwsA(isA<DirectoryFailure>()));
    }
    grants=_grants;duplicateMember=true;
    await expectLater(years(s),throwsA(isA<DirectoryFailure>()));duplicateMember=false;
    provenanceStatus=403;await expectLater(years(s),throwsA(isA<DirectoryFailure>()));provenanceStatus=200;
    capHistory=true;await expectLater(years(s),throwsA(isA<DirectoryFailure>()));capHistory=false;
    yearsWire=[_sourceYear,_targetYear,for(var i=0;i<198;i++) {
      ..._laterYear,'id':'b1790000-8f27-4018-8000-${(100+i).toString().padLeft(12,'0')}',
    }];
    await expectLater(years(s),throwsA(isA<DirectoryFailure>()));
    yearsWire=[_sourceYear,_targetYear];final y=await years(s);
    classesWire=[{..._targetRow,'yearId':_source}];
    await expectLater(classes(s,y),throwsA(isA<DirectoryFailure>()));
    expect(writes(),0);
  });
  test('outgoing record, changed learner identity, changed next-year catalogue or late grant loss deny before PUT',()async{
    final s=await selected(),c=await classes(s,await years(s)),r=await review(s,c);
    promoted=_promotedAt;expect(await confirm(s,r),ManualPromotionOutcome.notSent);promoted=null;
    name='Synthetic changed learner';expect(await confirm(s,r),ManualPromotionOutcome.notSent);name='Synthetic learner';
    identityRevision++;expect(await confirm(s,r),ManualPromotionOutcome.notSent);identityRevision--;
    yearsWire=[_sourceYear,_laterYear];expect(await confirm(s,r),ManualPromotionOutcome.notSent);
    yearsWire=[_sourceYear,_targetYear,_tieYear,_laterYear];
    grants=['academics.read','academics.manage','students.read'];
    expect(await confirm(s,r),ManualPromotionOutcome.notSent);expect(writes(),0);
  });
  for(final mode in ['lost','wrong','unprivate','late grant']){
    test('$mode receipt cannot establish destination from existing target placement and outgoing timestamp; no automatic resend',()async{
      final s=await selected(),c=await classes(s,await years(s)),r=await review(s,c),other=await review(s,c,alternative:true);
      lose=mode=='lost';wrongReceipt=mode=='wrong';unsafe=mode=='unprivate';lateLoss=mode=='late grant';
      expect(await confirm(s,r),ManualPromotionOutcome.uncertain);expect(writes(),1);
      expect(placed,_targetClass);expect(promoted,_promotedAt);expect(r.mayCheck,isFalse);
      final before=api.requests.length;
      expect(await check(s,r),ManualPromotionOutcome.uncertain);
      expect(await confirm(s,r),ManualPromotionOutcome.notSent);expect(await confirm(s,other),ManualPromotionOutcome.notSent);
      expect(api.requests.length,before);
      grants=_grants;
      await expectLater(years(s),throwsA(isA<DirectoryFailure>()));
      expect(writes(),1);
    });
  }
  test('ambiguous no-commit fences source year across target change and fresh reopen without any read or resend',()async{
    final s=await selected(),c=await classes(s,await years(s)),r=await review(s,c),other=await review(s,c,alternative:true);
    lose=true;commit=false;
    expect(await confirm(s,r),ManualPromotionOutcome.uncertain);
    expect(placed,isNull);expect(promoted,isNull);expect(r.mayCheck,isFalse);
    final before=api.requests.length;
    expect(await check(s,r),ManualPromotionOutcome.uncertain);
    expect(await confirm(s,other),ManualPromotionOutcome.notSent);
    await expectLater(years(s),throwsA(isA<DirectoryFailure>()));
    expect(api.requests.length,before);expect(writes(),1);
  });
  test('trusted exact receipt permits only explicit matching source timestamp and target placement check',()async{
    final s=await selected(),c=await classes(s,await years(s)),r=await review(s,c);
    hideOutgoing=true;
    expect(await confirm(s,r),ManualPromotionOutcome.uncertain);expect(r.mayCheck,isTrue);
    hideOutgoing=false;
    final before=api.requests.length;
    expect(await check(s,r),ManualPromotionOutcome.observed);
    expect(api.requests.skip(before).every((v)=>v.method=='GET'),isTrue);
    expect(await confirm(s,r),ManualPromotionOutcome.notSent);expect(writes(),1);
  });
  test('contradictory outgoing timestamp after trusted receipt cannot regress into observation',()async{
    final s=await selected(),c=await classes(s,await years(s)),r=await review(s,c);
    hideOutgoing=true;expect(await confirm(s,r),ManualPromotionOutcome.uncertain);hideOutgoing=false;
    wrongTimestamp=true;expect(await check(s,r),ManualPromotionOutcome.uncertain);expect(r.mayCheck,isFalse);
    wrongTimestamp=false;final before=api.requests.length;
    expect(await check(s,r),ManualPromotionOutcome.uncertain);expect(api.requests.length,before);expect(writes(),1);
  });
  test('different exact source timestamp latches even while outgoing is absent; later matching proof cannot recover',()async{
    final s=await selected(),c=await classes(s,await years(s)),r=await review(s,c);
    hideOutgoing=true;expect(await confirm(s,r),ManualPromotionOutcome.uncertain);expect(r.mayCheck,isTrue);
    wrongSourceTimestamp=true;
    expect(await check(s,r),ManualPromotionOutcome.uncertain);expect(r.mayCheck,isFalse);
    wrongSourceTimestamp=false;hideOutgoing=false;
    final before=api.requests.length;
    expect(await check(s,r),ManualPromotionOutcome.uncertain);
    expect(await confirm(s,r),ManualPromotionOutcome.notSent);
    expect(api.requests.length,before);expect(writes(),1);
  });
  for(final field in ['yearLabel','startsOn','endsOn','classLabel','section']){
    test('same target class with contradictory $field cannot later match or release the fence',()async{
      final s=await selected(),c=await classes(s,await years(s)),r=await review(s,c);
      hideOutgoing=true;expect(await confirm(s,r),ManualPromotionOutcome.uncertain);expect(r.mayCheck,isTrue);
      hideOutgoing=false;targetMetadata=field;
      expect(await check(s,r),ManualPromotionOutcome.uncertain);expect(r.mayCheck,isFalse);
      targetMetadata=null;final before=api.requests.length;
      expect(await check(s,r),ManualPromotionOutcome.uncertain);
      expect(await confirm(s,r),ManualPromotionOutcome.notSent);
      expect(api.requests.length,before);expect(writes(),1);
    });
  }
  test('raw lock immediately clears opaque options and review, no resend after immediate resume',()async{
    final s=await selected(),y=await years(s),c=await classes(s,y),r=await review(s,c);
    final epoch=session.suspendProtectedReads();
    expect(y.years,isEmpty);expect(c.classes,isEmpty);expect(r.sourceYear,isNull);expect(r.targetClass,isNull);
    await session.resumeProtectedReads(epoch,revalidate:false);
    final before=api.requests.length;expect(await confirm(s,r),ManualPromotionOutcome.notSent);
    expect(api.requests.length,before);expect(writes(),0);
  });
  test('same-generation bearer rotation clears held review and never dispatches',()async{
    final s=await selected(),y=await years(s),c=await classes(s,y),r=await review(s,c);
    final lease=await session.access(),generation=session.generation;
    await session.access(rejected:lease);expect(session.generation,generation);
    expect(y.years,isEmpty);expect(c.classes,isEmpty);expect(r.targetYear,isNull);
    final before=api.requests.length;expect(await confirm(s,r),ManualPromotionOutcome.notSent);
    expect(api.requests.length,before);expect(writes(),0);
  });

  Future<Finder> visible(WidgetTester tester,Finder target,{double step=140})async{
    if(target.hitTestable().evaluate().isEmpty){
      if(target.evaluate().length==1){await tester.ensureVisible(target);await tester.pump();}
      else{await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first,maxScrolls:30);await tester.pump();}
    }
    expect(target.hitTestable(),findsOneWidget);
    return target.hitTestable();
  }
  Future<void> tap(WidgetTester tester,String label,String shown,{double step=140})async{
    final target=await visible(tester,find.text(label),step:step);
    await tester.runAsync(()async{await tester.tap(target);});
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(find.text(shown).evaluate().isNotEmpty){break;}
    }
    expect(find.text(shown),findsOneWidget);
  }
  Future<void> start(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
  }
  Future<void> openHistory(WidgetTester tester)async{
    await tap(tester,'Oak Grove','School tools · Read only');
    await tap(tester,'Student directory','Student directory · Read only');
    await tap(tester,'Synthetic learner','Placement history');
  }
  Future<void> openSource(WidgetTester tester)async{
    await openHistory(tester);
    await tap(tester,'View recorded placement details','Recorded placement details');
  }
  Future<void> openReview(WidgetTester tester)async{
    await openSource(tester);
    expect(calls(_years),0);expect(writes(),0);
    final beforeEntry=api.requests.length;
    await tap(tester,'Review one original manual promotion','Review one original manual promotion');
    // The button title is also the new heading. Prove the actual new entry.
    await visible(tester,find.text('Load exact source and configured next years'));
    expect(api.requests.length,beforeEntry);expect(calls(_years),0);expect(writes(),0);
    await tap(tester,'Load exact source and configured next years','Select the configured next academic year');
    await tap(tester,'Target year','Selected target year: Target year');
    expect(calls(_targetClasses),0);expect(writes(),0);
    await tap(tester,'Load configured target classes','Select the exact target class and section');
    await tap(tester,'Target class · Section A','Selected target: Target class · Section A');
    expect(writes(),0);
    final before=api.requests.length,lease=await session.access();
    final prepare=await visible(tester,find.text('Review exact selected promotion'));
    await tester.runAsync(()async{await tester.tap(prepare);});
    final heading=find.text('Review exact source and destination');
    final send=find.widgetWithText(FilledButton,'Request reviewed original promotion');
    for(var i=0;i<100;i++){
      await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
      await tester.pump(const Duration(milliseconds:10));
      if(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty){break;}
    }
    expect(heading.evaluate().isNotEmpty||send.evaluate().isNotEmpty,isTrue);
    const member='/api/v1/me/schools';
    final trace=api.requests.skip(before).toList();
    expect(trace.map((r)=>r.path),[
      member,_identity,_years,_sourceClasses,_history,_provenance,member,_identity,member,
      _targetClasses,member,_provenance,_identity,member,
    ]);
    for(final r in trace){
      expect(r.method,'GET');expect(r.data,isNull);expect(r.queryParameters,isEmpty);
      expect(r.headers['Authorization'],'Bearer ${lease.token}');
      expect(r.headers['Cache-Control'],'no-store');expect(r.followRedirects,isFalse);
    }
    expect(writes(),0);
    await visible(tester,heading,step:-140);
    await visible(tester,find.text('From: Source year · Source class · Section A'));
    await visible(tester,find.text('To: Target year · Target class · Section A'));
    await visible(tester,find.text('I confirm requesting this exact original promotion once.'));
    await visible(tester,send);
    expect(tester.widget<FilledButton>(send).onPressed,isNull);expect(writes(),0);
  }
  Future<void> acknowledge(WidgetTester tester)async{
    await tap(tester,'I confirm requesting this exact original promotion once.','Request reviewed original promotion',step:-140);
    final send=find.widgetWithText(FilledButton,'Request reviewed original promotion');
    await visible(tester,send);expect(tester.widget<FilledButton>(send).onPressed,isNotNull);
    expect(writes(),0);
  }
  testWidgets('actual original promotion route explicit review, checkbox, one exact recorded historical result',(tester)async{
    await start(tester);await openReview(tester);await acknowledge(tester);
    await tap(tester,'Request reviewed original promotion',
      'Matching promotion recorded for the exact source and target. This does not establish which request recorded it or current enrollment.');
    expect(writes(),1);expect(api.requests.where((r)=>r.method=='PUT').single.path,_write);
    expect(placed,_targetClass);expect(promoted,_promotedAt);
    expect(find.text(_student),findsNothing);expect(find.text(_targetClass),findsNothing);
    final before=api.requests.length;
    await tap(tester,'Leave promotion review','Fresh school and learner selection required',step:-140);
    expect(api.requests.length,before);expect(find.text('Synthetic learner'),findsNothing);
    expect(tester.takeException(),isNull);
  });
  testWidgets('reader without original manage has no provenance or original promotion entry',(tester)async{
    grants=['academics.read','students.read','placement_provenance.read'];
    await start(tester);await openHistory(tester);
    await visible(tester,find.text('Source year'));
    expect(find.text('View recorded placement details'),findsNothing);
    expect(find.text('Review one original manual promotion'),findsNothing);
    expect(calls(_provenance),0);expect(writes(),0);
  });
  testWidgets('late original provenance loss denies confirm without a PUT',(tester)async{
    await start(tester);await openReview(tester);await acknowledge(tester);
    grants=['academics.read','academics.manage','students.read'];
    await tap(tester,'Request reviewed original promotion',
      'No promotion request was sent by this confirmation. Leave for a fresh selected source review.');
    expect(writes(),0);expect(tester.takeException(),isNull);
  });
  Future<void> cleared(WidgetTester tester,int before)async{
    await tester.pumpAndSettle();
    expect(find.text('Fresh school and learner selection required'),findsOneWidget);
    expect(find.text('Synthetic learner'),findsNothing);
    expect(find.text('Review one original manual promotion'),findsNothing);
    expect(find.text('From: Source year · Source class · Section A'),findsNothing);
    expect(find.text('To: Target year · Target class · Section A'),findsNothing);
    expect(find.text('Request reviewed original promotion'),findsNothing);
    expect(find.text(_placedAt),findsNothing);
    expect(api.requests.length,before);expect(writes(),0);
  }
  Future<void> reopen(WidgetTester tester,int before)async{
    await cleared(tester,before);
    await tap(tester,'Load fresh schools and learners','Oak Grove');
    expect(api.requests.skip(before).map((r)=>r.path),['/api/v1/me/schools']);
    await openSource(tester);
    final afterSource=api.requests.length;
    await tap(tester,'Review one original manual promotion','Review one original manual promotion');
    await visible(tester,find.text('Load exact source and configured next years'));
    expect(api.requests.length,afterSource);
    expect(find.text('Selected target year: Target year'),findsNothing);
    expect(find.text('Request reviewed original promotion'),findsNothing);
    expect(writes(),0);expect(tester.takeException(),isNull);
  }
  testWidgets('raw relock and immediate resume require fresh explicit learner/placement selection with no automatic read',(tester)async{
    await start(tester);await openReview(tester);await acknowledge(tester);
    final before=api.requests.length,epoch=session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch,revalidate:false);
    await reopen(tester,before);
  });
  testWidgets('same-generation bearer rotation clears parent private source and child review; fresh explicit new bearer only',(tester)async{
    await start(tester);await openReview(tester);await acknowledge(tester);
    final before=api.requests.length,lease=await session.access(),generation=session.generation;
    final rotated=await session.access(rejected:lease);
    expect(rotated.token,'access-rotated');expect(session.generation,generation);
    expectedBearer='Bearer access-rotated';
    await reopen(tester,before);
  });
}
