import 'dart:async';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable, ScrollableState, TextField, FilledButton, OutlinedButton;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/fee_currency.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,failure,schoolId,restrictedSchool;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now,issued;

final _manage={...allowedSchool,'permissions':['academics.read','fees.manage']};
final _feesOnly={...allowedSchool,'permissions':['fees.manage']};
final _readOnly={...allowedSchool,'permissions':['academics.read','fees.read']};
const _base='/api/v1/schools/$schoolId/fee-plans',_years='/api/v1/schools/$schoolId/academic-years';
const _year='c33f0baa-5d2d-4430-861a-e864231b1a95',_class='b12efd11-35a6-41ff-9cd0-123456789123';
const _classes='$_years/$_year/classes',_id='a011fe88-75a3-4fd1-8ab1-000000000001',_point='$_base/$_id';
const _yearRow={'id':_year,'label':'Reviewed academic year','startsOn':'2028-01-01','endsOn':'2028-12-31'};
const _classRow={'id':_class,'yearId':_year,'label':'Reviewed class','section':'A'};
const _currencyRows=[{'code':'INR','currencyMinorDigits':2},{'code':'JPY','currencyMinorDigits':0},{'code':'KWD','currencyMinorDigits':3}];
const _lines=<FeeDraftInstallment>[
  (label:' First installment ',dueOn:'2028-02-29',amountMinor:12345),
  (label:'Second installment',dueOn:'2028-06-01',amountMinor:250),
];
const _wireLines=[
  {'label':'First installment','dueOn':'2028-02-29','amountMinor':12345},
  {'label':'Second installment','dueOn':'2028-06-01','amountMinor':250},
];

void main(){
  late WorkspaceSession session;
  late DateTime clock;
  bool allowList=false;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter api;
  final school=SchoolMembership.fromJson(_manage);
  late List<Map<String,Object>> members;
  late List<Map<String,Object?>> years,classes,currencies;
  Map<String,Object?>? saved,receiptOverride,pointOverride;
  int postStatus=201,pointStatus=200;
  bool unsafePost=false,downgradePost=false;
  CancelToken? cancelAtLastProof;
  int reviewProofResponses=0;
  Completer<(int,Object?)>? heldPost;
  Completer<void>? postStarted;

  setUp(()async{
    clock=now;allowList=false;
    session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),MemoryVault(),now:()=>clock);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));directory=SchoolDirectory(dio,session);
    members=[_manage];years=[_yearRow];classes=[_classRow];currencies=[..._currencyRows];
    saved=null;receiptOverride=null;pointOverride=null;postStatus=201;pointStatus=200;unsafePost=false;downgradePost=false;
    cancelAtLastProof=null;reviewProofResponses=0;
    heldPost=null;postStarted=null;
    api=DirectoryAdapter((r){
      if(r.path==_base&&r.method=='GET'&&allowList)return (200,[]);
      if(r.path==_base&&r.method=='POST'){
        final body=r.data as Map<String,Object?>;
        final lines=(body['lines']! as List).cast<Map<String,Object?>>();
        saved={'plan':{
          'id':_id,'yearId':body['yearId'],'classId':body['classId'],'label':body['label'],
          'currency':body['currency'],'currencyMinorDigits':2,'published':false,'revision':0,
        },'lines':lines,'totalMinor':lines.fold<int>(0,(sum,row)=>sum+(row['amountMinor']! as int))};
        if(heldPost!=null){postStarted?.complete();return heldPost!.future;}
        return (postStatus,receiptOverride??saved);
      }
      if(r.path==_point&&r.method=='GET')return (pointStatus,pointOverride??saved);
      return switch(r.path){
        '/api/v1/me/schools'=>(200,members),
        _years=>(200,years),
        _classes=>(200,classes),
        '$_base/currencies'=>(200,currencies),
        _=>(404,null),
      };
    });
    dio.httpClientAdapter=api;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control',unsafePost&&r.requestOptions.method=='POST'?'public':'no-store');
      if(downgradePost&&r.requestOptions.method=='POST'&&r.statusCode==201)r.statusCode=200;
      if(cancelAtLastProof!=null&&r.requestOptions.path=='/api/v1/me/schools'&&++reviewProofResponses==2){
        cancelAtLastProof!.cancel();
      }
      h.next(r);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});

  Future<ReviewedFeeDraftProposal> proposal({bool withClass=true,String label=' New tuition ',
      List<FeeDraftInstallment> lines=_lines})async{
    final year=(await directory.academicYears(school)).single;
    final selected=withClass?(await directory.academicClasses(school,year)).single:null;
    final currency=(await directory.feeDraftCreationCurrencies(school,cancel:CancelToken())).first;
    return ReviewedFeeDraftProposal.prepare(year:year,selectedClass:selected,currency:currency,label:label,lines:lines)!;
  }
  Future<ReviewedFeeDraftCreation> review({bool withClass=true,String label=' New tuition '})async=>
    directory.reviewFeeDraftCreation(school,await proposal(withClass:withClass,label:label),cancel:CancelToken());
  Future<FeeDraftCreationOutcome> confirm(ReviewedFeeDraftCreation r,{bool checked=true})=>
    directory.confirmFeeDraftCreation(school,r,confirmed:checked,cancel:CancelToken());
  Future<FeeDraftCreationOutcome> check(ReviewedFeeDraftCreation r)=>
    directory.checkFeeDraftCreation(school,r,cancel:CancelToken());
  int posts()=>api.requests.where((r)=>r.method=='POST').length;
  int points()=>api.requests.where((r)=>r.path==_point).length;
  int scans()=>api.requests.where((r)=>r.path==_base&&r.method=='GET').length;

  test('exact integer currency precision and dates, no rounded amounts or invalid raw labels',()async{
    final p=await proposal(),year=p.year,currency=p.currency;
    expect(p.label,'New tuition');expect(p.lines.map((l)=>l.label),['First installment','Second installment']);
    expect(p.formattedTotal,'INR 125.95');
    expect(parseFeeDraftAmountMinor(currency,'0.01'),1);
    expect(parseFeeDraftAmountMinor(currency,'001.00'),100);
    expect(parseFeeDraftAmountMinor(currency,'100000000.00'),10000000000);
    for(final amount in ['0','0.001','100000000.01','1e2','-1.00','1,000.00','1.']){
      expect(parseFeeDraftAmountMinor(currency,amount),isNull);
    }
    expect(parseFeeDraftAmountMinor(FeeCurrency.tryParse('JPY',0)!,'15'),15);
    expect(parseFeeDraftAmountMinor(FeeCurrency.tryParse('JPY',0)!,'15.0'),isNull);
    expect(parseFeeDraftAmountMinor(FeeCurrency.tryParse('KWD',3)!,'0.001'),1);
    for(final line in [
      (label:'',dueOn:'2028-01-01',amountMinor:1),
      (label:'a\u0000b',dueOn:'2028-01-01',amountMinor:1),
      (label:'Invalid',dueOn:'2028-02-30',amountMinor:1),
      (label:'Outside',dueOn:'2029-01-01',amountMinor:1),
      (label:'Zero',dueOn:'2028-01-01',amountMinor:0),
      (label:'Too much',dueOn:'2028-01-01',amountMinor:10000000001),
    ]){
      expect(ReviewedFeeDraftProposal.prepare(year:year,selectedClass:null,currency:currency,label:'Good',lines:[line]),isNull);
    }
    expect(ReviewedFeeDraftProposal.prepare(year:year,selectedClass:null,currency:currency,label:'Good',lines:List.filled(21,_lines.first)),isNull);
    expect(posts(),0);expect(scans(),0);
  });

  test('class-specific reviewed draft one private POST and matching known GET, no list scan or resend',()async{
    final r=await review(),before=api.requests.length;
    expect(await confirm(r,checked:false),FeeDraftCreationOutcome.notSent);
    expect(api.requests.length,before);
    final held=await review(withClass:false);
    expect(await confirm(r),FeeDraftCreationOutcome.recorded);
    expect(await confirm(r),FeeDraftCreationOutcome.notSent);
    expect(await confirm(held),FeeDraftCreationOutcome.notSent);
    expect(posts(),1);expect(points(),1);expect(scans(),0);
    final request=api.requests.singleWhere((r)=>r.method=='POST');
    expect(request.path,_base);
    expect(request.data,{'yearId':_year,'classId':_class,'label':'New tuition','currency':'INR','lines':_wireLines});
    for(final r in api.requests){
      expect(r.headers['Authorization'],'Bearer access-initial');expect(r.followRedirects,isFalse);
      expect(r.headers['Cache-Control'],'no-store');expect(r.queryParameters,isEmpty);
    }
  });

  test('explicit year-only proposal sends null class, no guessed class ID',()async{
    final r=await review(withClass:false);
    expect(await confirm(r),FeeDraftCreationOutcome.recorded);
    expect(api.requests.singleWhere((r)=>r.method=='POST').data,
      {'yearId':_year,'classId':null,'label':'New tuition','currency':'INR','lines':_wireLines});
    expect(api.requests.where((r)=>r.path==_classes),isEmpty);
    expect(posts(),1);expect(points(),1);expect(scans(),0);
  });

  test('current manage and academic selection are independent prerequisites; no fabricated currency',()async{
    final p=await proposal();
    expect(directory.canReviewFeeDraftCreation(SchoolMembership.fromJson(_feesOnly)),isFalse);
    expect(directory.canReviewFeeDraftCreation(SchoolMembership.fromJson(_readOnly)),isFalse);
    final wrong=SchoolMembership.fromJson({...restrictedSchool,'permissions':['academics.read','fees.manage']});
    await expectLater(directory.reviewFeeDraftCreation(wrong,p,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    final fabricated=ReviewedFeeDraftProposal.prepare(year:p.year,selectedClass:p.selectedClass,
      currency:FeeCurrency.tryParse('INR',3)!,label:p.label,lines:p.lines)!;
    await expectLater(directory.reviewFeeDraftCreation(school,fabricated,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    expect(posts(),0);expect(scans(),0);
  });

  for(final reason in ['role','year','class','currency']){
    test('changed $reason after review prevents dispatch without treating capped lists as absence proof',()async{
      final r=await review();
      switch(reason){
        case 'role':members=[_readOnly];
        case 'year':years=[{..._yearRow,'endsOn':'2028-11-30'}];
        case 'class':classes=[];
        case 'currency':currencies=[{'code':'INR','currencyMinorDigits':3}];
      }
      expect(await confirm(r),FeeDraftCreationOutcome.notSent);
      expect(posts(),0);expect(points(),0);expect(scans(),0);
    });
  }

  for(final code in [200,409,503]){
    test('native $code cannot establish known ID or resend same school-year-label',()async{
      final r=await review();postStatus=code;
      expect(await confirm(r),FeeDraftCreationOutcome.uncertain);
      expect(r.mayCheck,isFalse);final before=api.requests.length;
      expect(await check(r),FeeDraftCreationOutcome.uncertain);
      expect(await confirm(r),FeeDraftCreationOutcome.notSent);
      expect(api.requests.length,before);
      await expectLater(review(withClass:false),failure(DirectoryFailureKind.forbidden));
      expect(posts(),1);expect(points(),0);expect(scans(),0);
    });
  }

  test('interceptor downgrade of transport-accepted 201 to 200 cannot establish known ID',()async{
    final r=await review();downgradePost=true;
    expect(await confirm(r),FeeDraftCreationOutcome.uncertain);
    expect(r.mayCheck,isFalse);expect(await check(r),FeeDraftCreationOutcome.uncertain);
    expect(posts(),1);expect(points(),0);expect(scans(),0);
  });

  test('cancellation at final review proof cannot return a proposal',()async{
    final p=await proposal(),cancel=CancelToken();
    cancelAtLastProof=cancel;
    await expectLater(directory.reviewFeeDraftCreation(school,p,cancel:cancel),throwsA(isA<DirectoryFailure>()));
    expect(cancel.isCancelled,isTrue);expect(reviewProofResponses,2);
    expect(posts(),0);expect(points(),0);expect(scans(),0);
  });

  test('unprivate 201 cannot establish known point',()async{
    final r=await review();unsafePost=true;
    expect(await confirm(r),FeeDraftCreationOutcome.uncertain);
    expect(r.mayCheck,isFalse);expect(await check(r),FeeDraftCreationOutcome.uncertain);
    expect(posts(),1);expect(points(),0);expect(scans(),0);
  });

  for(final drift in ['id','class','precision','revision','order','amount']){
    test('wrong private receipt $drift cannot establish known point',()async{
      final r=await review();
      final plan=<String,Object?>{'id':_id,'yearId':_year,'classId':_class,'label':'New tuition','currency':'INR',
        'currencyMinorDigits':2,'revision':0,'published':false};
      receiptOverride={'plan':plan,'lines':_wireLines,'totalMinor':12595};
      switch(drift){
        case 'id':plan['id']='a011fe88-75a3-1fd1-8ab1-000000000001';
        case 'class':plan['classId']=null;
        case 'precision':plan['currencyMinorDigits']=3;
        case 'revision':plan['revision']=1;
        case 'order':receiptOverride!['lines']=_wireLines.reversed.toList();
        case 'amount':receiptOverride!['lines']=[{..._wireLines.first,'amountMinor':12346},_wireLines.last];
          receiptOverride!['totalMinor']=12596;
      }
      expect(await confirm(r),FeeDraftCreationOutcome.uncertain);
      expect(r.mayCheck,isFalse);expect(await check(r),FeeDraftCreationOutcome.uncertain);
      expect(posts(),1);expect(points(),0);expect(scans(),0);
    });
  }

  test('trusted private 201 permits exact GET only after temporary readback failure',()async{
    final r=await review();pointStatus=503;
    expect(await confirm(r),FeeDraftCreationOutcome.uncertain);expect(r.mayCheck,isTrue);
    pointStatus=200;expect(await check(r),FeeDraftCreationOutcome.observed);
    expect(r.mayCheck,isFalse);expect(await confirm(r),FeeDraftCreationOutcome.notSent);
    expect(posts(),1);expect(points(),2);expect(scans(),0);
  });

  test('contradictory later revision is sticky, matching regression cannot clear uncertainty',()async{
    final r=await review();
    pointOverride={'plan':{'id':_id,'yearId':_year,'classId':_class,'label':'New tuition','currency':'INR',
      'currencyMinorDigits':2,'published':true,'revision':1},'lines':_wireLines,'totalMinor':12595};
    expect(await confirm(r),FeeDraftCreationOutcome.uncertain);expect(r.mayCheck,isFalse);
    pointOverride=null;final before=api.requests.length;
    expect(await check(r),FeeDraftCreationOutcome.uncertain);
    expect(api.requests.length,before);expect(posts(),1);expect(points(),1);expect(scans(),0);
  });

  test('raw suspension clears held proposal before dispatch',()async{
    final r=await review();session.suspendProtectedReads();
    expect(r.proposal,isNull);expect(await confirm(r),FeeDraftCreationOutcome.notSent);expect(posts(),0);
  });
  test('actual same-generation bearer rotation during POST clears proposal and denies receipt',()async{
    final r=await review(),lease=await session.access(),generation=session.generation;
    heldPost=Completer<(int,Object?)>();postStarted=Completer<void>();
    final pending=confirm(r);await postStarted!.future;
    try{
      final before=api.requests.length;
      expect(await confirm(r),FeeDraftCreationOutcome.notSent);
      expect(await check(r),FeeDraftCreationOutcome.uncertain);
      expect(api.requests.length,before);
      await session.access(rejected:lease);expect(session.generation,generation);
      expect(r.proposal,isNull);
    }finally{heldPost!.complete((201,saved));}
    expect(await pending,FeeDraftCreationOutcome.uncertain);
    expect(posts(),1);expect(points(),0);expect(scans(),0);
  });
  test('late manage loss after held POST cannot retain trusted locator',()async{
    final r=await review();
    heldPost=Completer<(int,Object?)>();postStarted=Completer<void>();
    final pending=confirm(r);await postStarted!.future;
    members=[_readOnly];heldPost!.complete((201,saved));
    expect(await pending,FeeDraftCreationOutcome.uncertain);
    expect(r.mayCheck,isFalse);expect(await check(r),FeeDraftCreationOutcome.uncertain);
    expect(posts(),1);expect(points(),0);expect(scans(),0);
  });

  Future<Finder> visible(WidgetTester tester,Finder finder,{double step=120})async{
    if(finder.hitTestable().evaluate().isEmpty){
      if(finder.evaluate().length==1){
        await tester.ensureVisible(finder);await tester.pump();
      }else{
        await tester.scrollUntilVisible(finder,step,scrollable:find.byType(Scrollable).first,maxScrolls:100);
        await tester.pump();
      }
    }
    expect(finder.hitTestable(),findsOneWidget);
    return finder.hitTestable();
  }
  Future<void> tap(WidgetTester tester,String label,{double step=120})async{
    await tester.tap(await visible(tester,find.text(label),step:step));
    await tester.pumpAndSettle();
  }
  Future<void> enter(WidgetTester tester,String label,String value)async{
    await tester.enterText(await visible(tester,find.widgetWithText(TextField,label)),value);
    await tester.pumpAndSettle();
  }
  Future<void> mountCreation(WidgetTester tester,{bool open=true})async{
    allowList=true;
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oak Grove'));await tester.pumpAndSettle();
    await tap(tester,'Fee plans');
    if(open){await tap(tester,'Review new fee plan draft');}
  }
  Future<void> choose(WidgetTester tester,{bool withClass=true})async{
    await tap(tester,'Select exact academic year');
    await tap(tester,'Reviewed academic year');
    if(withClass){await tap(tester,'Select exact class');}
    await tap(tester,withClass?'Reviewed class · A':'Choose whole selected year');
    await tap(tester,'Select verified currency');
    await tap(tester,'INR · 2 decimals');
  }
  Future<void> form(WidgetTester tester,{bool two=true})async{
    await enter(tester,'Draft fee plan label',' New tuition ');
    await enter(tester,'Installment 1 label',' First installment ');
    await enter(tester,'Installment 1 due date (YYYY-MM-DD)','2028-02-29');
    await enter(tester,'Installment 1 amount (INR)','123.45');
    if(two){
      await tap(tester,'Add installment');
      await enter(tester,'Installment 2 label','Second installment');
      await enter(tester,'Installment 2 due date (YYYY-MM-DD)','2028-06-01');
      await enter(tester,'Installment 2 amount (INR)','2.50');
    }
    await tap(tester,'Review exact fee plan draft');
    final scroll=tester.state<ScrollableState>(find.byType(Scrollable).first);
    scroll.position.jumpTo(scroll.position.minScrollExtent);
    await tester.pumpAndSettle();
  }

  for(final withClass in [true,false]){
    testWidgets('exact ${withClass?'class':'year-only'} fee draft review and private receipt only',(tester)async{
      await mountCreation(tester);
      await choose(tester,withClass:withClass);
      await form(tester);
      expect(find.text('Exact reviewed unpublished plan'),findsOneWidget);
      expect(find.text('Label: New tuition'),findsOneWidget);
      await visible(tester,find.text('Planned total: INR 125.95'));
      expect(posts(),0);
      final button=find.widgetWithText(FilledButton,'Create reviewed fee plan draft');
      await visible(tester,button);
      expect(tester.widget<FilledButton>(button).onPressed,isNull);
      await tap(tester,'I confirm creating this exact unpublished plan once.',step:-120);
      await tap(tester,'Create reviewed fee plan draft');
      expect(find.text('Exact unpublished fee plan draft confirmed by private receipt and read-back.'),findsOneWidget);
      final write=api.requests.singleWhere((r)=>r.method=='POST');
      expect(write.data,{
        'yearId':_year,'classId':withClass?_class:null,'label':'New tuition','currency':'INR','lines':_wireLines,
      });
      expect(posts(),1);expect(points(),1);expect(scans(),1);
      expect(find.text('Create reviewed fee plan draft'),findsNothing);
      expect(find.text('Check exact known fee draft only'),findsNothing);
    });
  }

  testWidgets('uncertain known fee draft allows exact point check only, no resend or scan',(tester)async{
    await mountCreation(tester);await choose(tester);await form(tester);
    pointStatus=503;
    await tap(tester,'I confirm creating this exact unpublished plan once.');
    await tap(tester,'Create reviewed fee plan draft');
    expect(find.textContaining('Do not resend or search by label.'),findsOneWidget);
    expect(posts(),1);expect(points(),1);expect(scans(),1);
    pointStatus=200;
    await tap(tester,'Check exact known fee draft only');
    expect(find.textContaining('does not prove which request created it.'),findsOneWidget);
    expect(posts(),1);expect(points(),2);expect(scans(),1);
    expect(find.text('Create reviewed fee plan draft'),findsNothing);
  });

  testWidgets('unknown private receipt has no check or resend',(tester)async{
    await mountCreation(tester);await choose(tester);await form(tester);
    postStatus=503;
    await tap(tester,'I confirm creating this exact unpublished plan once.');
    await tap(tester,'Create reviewed fee plan draft');
    expect(find.textContaining('Do not resend or search by label.'),findsOneWidget);
    expect(find.text('Check exact known fee draft only'),findsNothing);
    expect(find.text('Create reviewed fee plan draft'),findsNothing);
    expect(posts(),1);expect(points(),0);expect(scans(),1);
  });

  for(final loss in ['raw suspension','rotation','idle expiry']){
    testWidgets('fee draft review clears on $loss without traffic',(tester)async{
      await mountCreation(tester);await choose(tester);await form(tester);
      expect(find.text('Label: New tuition'),findsOneWidget);
      final before=api.requests.length;
      if(loss=='raw suspension'){
        session.suspendProtectedReads();
      }else if(loss=='rotation'){
        final old=await session.access();await session.access(rejected:old);
      }else{
        clock=now.add(const Duration(days:1));
        await tester.pump(const Duration(milliseconds:300));
      }
      await tester.pumpAndSettle();
      expect(find.text('Label: New tuition'),findsNothing);
      expect(find.text('Create reviewed fee plan draft'),findsNothing);
      expect(find.byType(TextField),findsNothing);
      expect(posts(),0);expect(api.requests.length,before);
    });
  }

  testWidgets('close clears owned input before next frame and stale review is inert',(tester)async{
    await mountCreation(tester);await choose(tester);
    final label=find.widgetWithText(TextField,'Draft fee plan label');
    await enter(tester,'Draft fee plan label','SECRET DRAFT');
    final controller=tester.widget<TextField>(label).controller!;
    final review=tester.widget<FilledButton>(await visible(tester,
      find.widgetWithText(FilledButton,'Review exact fee plan draft'))).onPressed!;
    final close=tester.widget<OutlinedButton>(await visible(tester,
      find.widgetWithText(OutlinedButton,'Return to fee plans'),step:-120)).onPressed!;
    final before=api.requests.length;
    close();
    expect(controller.text,isEmpty);
    review();
    expect(api.requests.length,before);expect(posts(),0);
    await tester.pumpAndSettle();
    expect(find.text('SECRET DRAFT'),findsNothing);
  });

  testWidgets('idle expiry clears owned draft before the next frame',(tester)async{
    await mountCreation(tester);await choose(tester);
    final label=find.widgetWithText(TextField,'Draft fee plan label');
    await enter(tester,'Draft fee plan label','SECRET DRAFT');
    final controller=tester.widget<TextField>(label).controller!;
    final review=tester.widget<FilledButton>(await visible(tester,
      find.widgetWithText(FilledButton,'Review exact fee plan draft'))).onPressed!;
    final before=api.requests.length;
    (String,int,int)? beforeFrame;
    clock=now.add(const Duration(days:1));
    Timer(const Duration(milliseconds:300),(){
      final text=controller.text;
      review();
      beforeFrame=(text,api.requests.length,posts());
    });
    await tester.pump(const Duration(milliseconds:300));
    expect(beforeFrame,('',before,0));
    await tester.pumpAndSettle();
    expect(find.byType(TextField),findsNothing);
  });

  testWidgets('raw access loss while exact year options expanded hides them and stale selection cannot read',(tester)async{
    await mountCreation(tester);
    await tap(tester,'Select exact academic year');
    final choice=tester.widget<OutlinedButton>(await visible(tester,
      find.widgetWithText(OutlinedButton,'Reviewed academic year'))).onPressed!;
    final before=api.requests.length;
    session.suspendProtectedReads();
    choice();
    await tester.pumpAndSettle();
    expect(find.text('Reviewed academic year'),findsNothing);
    expect(find.text('Select exact class'),findsNothing);
    expect(find.byType(TextField),findsNothing);
    expect(posts(),0);expect(api.requests.length,before);
  });

  testWidgets('read only cannot enter fee creation',(tester)async{
    members=[_readOnly];
    await mountCreation(tester,open:false);
    expect(find.text('Review new fee plan draft'),findsNothing);
    expect(posts(),0);
    expect(api.requests.where((r)=>r.path==_years||r.path=='$_base/currencies'),isEmpty);
  });

  testWidgets('fresh gate revocation fails before displaying any proposal fields',(tester)async{
    await mountCreation(tester,open:false);
    members=[_readOnly];
    await tap(tester,'Review new fee plan draft');
    expect(find.text('Fee plan draft creation unavailable'),findsOneWidget);
    expect(find.byType(TextField),findsNothing);
    expect(posts(),0);
    expect(api.requests.where((r)=>r.path==_years||r.path=='$_base/currencies'),isEmpty);
  });
}
