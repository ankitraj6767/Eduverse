import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,TextField;

import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,restrictedSchool,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now;

const _lookup='/api/v1/schools/$schoolId/fee-invoices/issued/reference-lookup';
const _ref='FEE-A059B02C76DF9371D1A50F8317C7ECAF';
const _invoice='6c7de460-14c2-4954-a12e-000000000072';
const _base='/api/v1/schools/$schoolId/fee-invoices/$_invoice/recorded-payments';
const _integrity='$_base/integrity',_observe='$_base/recorded-observation';
final _member={...allowedSchool,'permissions':['fees.read','fees.payments.record']};
const _locator={'id':_invoice,'planId':'6c7de460-14c2-4954-a12e-000000000073','issuedAt':'2026-12-11T10:15:00+05:30'};
const _healthy={'currency':'INR','currencyMinorDigits':2,'schoolToday':'2026-12-12',
  'invoiceMinor':'100000','scheduledThroughTodayMinor':'37890','grossRecordedMinor':'40500',
  'reversedMinor':'500','activeRecordedMinor':'40000','remainingMinor':'60000',
  'status':'PARTIALLY_RECORDED','discrepancies':<String>[]};
const _receipt={'id':'6c7de460-14c2-4954-a12e-000000000082',
  'receiptReference':'RCPT-6C7DE46014C24954A12E000000000082','method':'CASH','receivedOn':'2026-12-12',
  'amountMinor':500,'createdAt':'2026-12-12T10:10:00Z','reversed':false,'reversedAt':null};
final _reversed={..._receipt,'reversed':true,'reversedAt':'2026-12-12T11:10:00Z'};

void main(){
  late Dio dio;
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late DirectoryAdapter adapter;
  late List<Map<String,Object?>> memberships;
  late Object evidence,receipt,observed;
  late bool drop,revokeAfter;
  String? fault;
  Map<String,Object?>? submitted;
  final school=SchoolMembership.fromJson(_member);
  setUp(()async{
    session=WorkspaceSession(FakeAuth(),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    directory=SchoolDirectory(dio,session);
    memberships=[_member];evidence=_healthy;receipt=_receipt;observed=_receipt;
    submitted=null;drop=false;revokeAfter=false;fault=null;
    adapter=DirectoryAdapter((r){
      if(r.path=='/api/v1/me/schools')return (200,memberships);
      if(r.path==_lookup){expect(r.method,'POST');expect(r.data,{'reference':_ref});return (200,_locator);}
      if(r.path==_integrity){expect(r.method,'GET');return (200,evidence);}
      if(r.path==_base){
        expect(r.method,'POST');expect(r.queryParameters,isEmpty);
        submitted=Map<String,Object?>.from(r.data as Map);
        expect(submitted!.keys,unorderedEquals(['operationId','method','receivedOn','amountMinor']));
        expect(submitted!['operationId'],matches(RegExp(r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$')));
        expect(submitted!['method'],'CASH');expect(submitted!['receivedOn'],'2026-12-12');expect(submitted!['amountMinor'],500);
        if(revokeAfter)memberships=[{..._member,'permissions':['fees.read']}];
        return drop?(503,null):(201,receipt);
      }
      if(r.path==_observe){
        expect(r.method,'POST');expect(r.data,submitted);expect(r.queryParameters,isEmpty);
        return (200,observed);
      }
      if(r.method=='GET')return (404,null);
      fail('Unexpected non-read request: ${r.path}');
    });
    dio.httpClientAdapter=adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control','no-store');
      if(response.requestOptions.path==_base||response.requestOptions.path==_observe){
        if(fault=='cache')response.headers.set('Cache-Control','public, no-store');
        if(fault=='length')response.headers.set('Content-Length','1');
        if(fault=='encoding')response.headers.set('Content-Encoding','br');
      }
      handler.next(response);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});

  Future<IssuedInvoiceReferenceMatch> match()=>directory.readIssuedInvoiceReference(school,_ref,cancel:CancelToken());
  Future<StaffRecordedFeeReview> review(IssuedInvoiceReferenceMatch selected)async{
    final basis=await directory.readStaffRecordedFeeBasis(school,selected,cancel:CancelToken());
    expect(basis.currency.code,'INR');expect(basis.recordedRemainder,contains('600.00'));
    return directory.reviewStaffRecordedFee(school,basis,method:'CASH',day:'2026-12-12',amount:'5.00',cancel:CancelToken());
  }
  int writes()=>adapter.requests.where((r)=>r.path==_base).length;
  int checks()=>adapter.requests.where((r)=>r.path==_observe).length;
  Future<StaffRecordedFeeOutcome> confirm(StaffRecordedFeeReview r)=>directory.confirmStaffRecordedFee(school,r,cancel:CancelToken());
  Future<StaffRecordedFeeOutcome> check(IssuedInvoiceReferenceMatch m)=>directory.checkPendingStaffRecordedFee(school,m,cancel:CancelToken());

  test('exact integer currency conversion never rounds',(){
    expect(staffRecordedFeeMinor('5.00',2),500);
    expect(staffRecordedFeeMinor('0.001',3),1);
    expect(staffRecordedFeeMinor('123',0),123);
    expect(staffRecordedFeeMinor('90071992547409.91',2),9007199254740991);
    for(final bad in ['0','-1','1e2','1.001','NaN',' 2','2.','1,000','90071992547409.92']){
      expect(staffRecordedFeeMinor(bad,2),isNull);
    }
  });

  test('one explicit same-bearer recording with exact independent observation',()async{
    final selected=await match(),r=await review(selected);
    expect(writes(),0);expect(checks(),0);
    expect(await confirm(r),StaffRecordedFeeOutcome.recorded);
    expect(await confirm(r),StaffRecordedFeeOutcome.notSent);
    expect(writes(),1);expect(checks(),1);
    expect(directory.hasPendingStaffRecordedFee(school,selected),isFalse);
    expect(adapter.requests.every((q)=>q.headers['Authorization']=='Bearer access-initial'&&!q.followRedirects),isTrue);
  });

  test('unknown response locks invoice across new handle; observation only can resolve reversed history',()async{
    final first=await match(),r=await review(first);
    drop=true;
    expect(await confirm(r),StaffRecordedFeeOutcome.uncertain);
    expect(writes(),1);expect(checks(),0);
    final reopened=await match();
    expect(directory.hasPendingStaffRecordedFee(school,reopened),isTrue);
    await expectLater(directory.readStaffRecordedFeeBasis(school,reopened,cancel:CancelToken()),throwsA(isA<DirectoryFailure>()));
    observed=_reversed;
    expect(await check(reopened),StaffRecordedFeeOutcome.observedReversed);
    expect(await confirm(r),StaffRecordedFeeOutcome.notSent);
    expect(writes(),1);expect(checks(),1);
    expect(directory.hasPendingStaffRecordedFee(school,reopened),isFalse);
  });

  test('changed integrity, missing exact dual grant, duplicate membership and relock never send',()async{
    final selected=await match(),r=await review(selected);
    evidence={..._healthy,'grossRecordedMinor':'40600','activeRecordedMinor':'40100','remainingMinor':'59900'};
    expect(await confirm(r),StaffRecordedFeeOutcome.notSent);
    evidence=_healthy;
    memberships=[{..._member,'permissions':['fees.read','fees.manage']}];
    expect(await confirm(r),StaffRecordedFeeOutcome.notSent);
    memberships=[_member,restrictedSchool,{...restrictedSchool,'id':(restrictedSchool['id']! as String).toUpperCase()}];
    expect(await confirm(r),StaffRecordedFeeOutcome.notSent);
    memberships=[_member];
    session.suspendProtectedReads();
    expect(await confirm(r),StaffRecordedFeeOutcome.notSent);
    expect(writes(),0);expect(checks(),0);
  });

  test('malformed observation and late grant loss retain unresolved fence',()async{
    final selected=await match(),r=await review(selected);
    observed={..._receipt,'amountMinor':501};
    expect(await confirm(r),StaffRecordedFeeOutcome.uncertain);
    expect(directory.hasPendingStaffRecordedFee(school,selected),isTrue);
    observed=_receipt;fault='cache';
    expect(await check(selected),StaffRecordedFeeOutcome.uncertain);
    fault='length';expect(await check(selected),StaffRecordedFeeOutcome.uncertain);
    fault='encoding';expect(await check(selected),StaffRecordedFeeOutcome.uncertain);
    fault=null;memberships=[{..._member,'permissions':['fees.read']}];
    expect(await check(selected),StaffRecordedFeeOutcome.uncertain);
    memberships=[_member];
    expect(await check(selected),StaffRecordedFeeOutcome.observed);
    expect(writes(),1);
  });

  for(final contradiction in [
    {..._receipt,'id':'6c7de460-14c2-4954-a12e-000000000083','receiptReference':'RCPT-6C7DE46014C24954A12E000000000083'},
    {..._receipt,'createdAt':'2026-12-12T10:11:00Z'},
  ]){
  test('valid conflicting receipt identity permanently retains pending fence: ${contradiction['id']} ${contradiction['createdAt']}',()async{
    final selected=await match(),r=await review(selected);
    observed=contradiction;
    expect(await confirm(r),StaffRecordedFeeOutcome.uncertain);
    expect(writes(),1);expect(checks(),1);
    final reopened=await match();
    expect(directory.hasPendingStaffRecordedFee(school,reopened),isTrue);
    expect(directory.canCheckPendingStaffRecordedFee(school,reopened),isFalse);
    observed=_receipt;
    expect(await check(reopened),StaffRecordedFeeOutcome.uncertain);
    expect(checks(),1);
    await expectLater(directory.readStaffRecordedFeeBasis(school,reopened,cancel:CancelToken()),throwsA(isA<DirectoryFailure>()));
    expect(await confirm(r),StaffRecordedFeeOutcome.notSent);
    expect(writes(),1);
  });

  }
  for(final contradiction in [_receipt,{..._reversed,'reversedAt':'2026-12-12T11:11:00Z'}]){
  test('valid reversal cannot regress or change after confirmed response: ${contradiction['reversedAt']}',()async{
    final selected=await match(),r=await review(selected);
    receipt=_reversed;observed=contradiction;
    expect(await confirm(r),StaffRecordedFeeOutcome.uncertain);
    final reopened=await match();
    observed=_reversed;
    expect(await check(reopened),StaffRecordedFeeOutcome.uncertain);
    expect(directory.hasPendingStaffRecordedFee(school,reopened),isTrue);
    expect(directory.canCheckPendingStaffRecordedFee(school,reopened),isFalse);
    expect(writes(),1);expect(checks(),1);
  });

  }
  test('first valid receipt survives malformed observation and reopen; later valid different identity latches',()async{
    final selected=await match(),r=await review(selected);
    observed={..._receipt,'amountMinor':501};
    expect(await confirm(r),StaffRecordedFeeOutcome.uncertain);
    final reopened=await match();
    observed={..._receipt,'id':'6c7de460-14c2-4954-a12e-000000000083','receiptReference':'RCPT-6C7DE46014C24954A12E000000000083'};
    expect(await check(reopened),StaffRecordedFeeOutcome.uncertain);
    expect(directory.canCheckPendingStaffRecordedFee(school,reopened),isFalse);
    observed=_receipt;
    expect(await check(reopened),StaffRecordedFeeOutcome.uncertain);
    expect(writes(),1);expect(checks(),2);
  });

  test('valid later reversal progression is not a contradiction',()async{
    final selected=await match(),r=await review(selected);
    observed=_reversed;
    expect(await confirm(r),StaffRecordedFeeOutcome.recordedReversed);
    expect(directory.hasPendingStaffRecordedFee(school,selected),isFalse);
    expect(writes(),1);expect(checks(),1);
  });

  test('lost authority after actual send does not attempt readback or replay',()async{
    final selected=await match(),r=await review(selected);
    revokeAfter=true;
    expect(await confirm(r),StaffRecordedFeeOutcome.uncertain);
    expect(writes(),1);expect(checks(),0);
    expect(await check(selected),StaffRecordedFeeOutcome.uncertain);
    expect(await confirm(r),StaffRecordedFeeOutcome.notSent);
    expect(writes(),1);expect(checks(),0);
  });

  Future<void> tap(WidgetTester t,String label)async{
    final target=find.text(label).hitTestable();
    if(target.evaluate().isEmpty)await t.scrollUntilVisible(target,110,maxScrolls:35,scrollable:find.byType(Scrollable).first);
    expect(target,findsOneWidget);
    await t.tap(target);await t.pumpAndSettle();
  }
  Future<void> openKnown(WidgetTester t)async{
    await t.pumpWidget(ProviderScope(overrides:[workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
      child:const EduverseApp(initialLocation:'/workspace')));
    await t.pumpAndSettle();
    await tap(t,'Oak Grove');
    await tap(t,'Check an issued invoice reference');
    await t.enterText(find.byType(TextField).first,_ref);
    await tap(t,'Check exact reference');
  }
  Future<void> prepareReceipt(WidgetTester t)async{
    await tap(t,'Record money already received outside Eduverse');
    await tap(t,'CASH');
    Future<void> enter(String label,String text)async{
      final target=find.widgetWithText(TextField,label).hitTestable();
      if(target.evaluate().isEmpty)await t.scrollUntilVisible(target,110,maxScrolls:35,scrollable:find.byType(Scrollable).first);
      expect(target,findsOneWidget);
      await t.enterText(target,text);await t.pumpAndSettle();
    }
    await enter('Received date (YYYY-MM-DD)','2026-12-12');
    await enter('Received amount (INR)','5.00');
    await tap(t,'Review exact receipt entry');
  }

  testWidgets('known-reference recorder requires separate review and checkbox, no hidden payment action',(t)async{
    await openKnown(t);
    expect(writes(),0);
    await prepareReceipt(t);
    expect(writes(),0);
    await tap(t,'I confirm this exact money-already-received entry.');
    await tap(t,'Record exact offline receipt');
    expect(writes(),1);expect(checks(),1);
    expect(find.textContaining('does not prove which attempt or actor'),findsOneWidget);
    expect(find.text('Pay invoice'),findsNothing);
    expect(t.takeException(),isNull);
  });

  testWidgets('existing read-only reference and evidence stay available without recorder grant',(t)async{
    memberships=[{..._member,'permissions':['fees.read']}];
    await openKnown(t);
    expect(find.textContaining('School recorded a matching issued invoice'),findsOneWidget);
    expect(find.text('Record money already received outside Eduverse'),findsNothing);
    await tap(t,'Review internal recorded amounts');
    expect(find.textContaining('Active internally recorded:'),findsOneWidget);
    expect(writes(),0);expect(checks(),0);
    expect(t.takeException(),isNull);
  });

  testWidgets('unknown recording survives close and reopened known reference, only exact observation can resolve',(t)async{
    await openKnown(t);
    await prepareReceipt(t);
    drop=true;
    await tap(t,'I confirm this exact money-already-received entry.');
    await tap(t,'Record exact offline receipt');
    expect(writes(),1);expect(checks(),0);
    expect(find.textContaining('Do not submit it again'),findsOneWidget);
    await tap(t,'Close receipt recording');
    // Deliberately discard the existing opaque match and verify the same known reference again.
    final field=find.byType(TextField).first;
    await t.ensureVisible(field);
    await t.enterText(field,_ref);await t.pumpAndSettle();
    await tap(t,'Check exact reference');
    await tap(t,'Check unresolved recorded receipt');
    expect(find.text('Record exact offline receipt'),findsNothing);
    observed=_reversed;
    await tap(t,'Check exact recorded entry only');
    expect(find.textContaining('observed with a recorded reversal'),findsOneWidget);
    expect(writes(),1);expect(checks(),1);
    expect(t.takeException(),isNull);
  });

  testWidgets('privacy relock clears unconfirmed exact receipt review without any recording',(t)async{
    await openKnown(t);
    await prepareReceipt(t);
    expect(find.textContaining('CASH · 2026-12-12'),findsOneWidget);
    session.suspendProtectedReads();
    await t.pumpAndSettle();
    expect(find.textContaining('CASH · 2026-12-12'),findsNothing);
    expect(find.text('Record exact offline receipt'),findsNothing);
    expect(writes(),0);expect(checks(),0);
    expect(t.takeException(),isNull);
  });
  testWidgets('same-generation bearer rotation clears unconfirmed exact receipt review without recording',(t)async{
    await openKnown(t);
    await prepareReceipt(t);
    expect(find.textContaining('CASH · 2026-12-12'),findsOneWidget);
    final lease=await session.access(),generation=session.generation;
    expect((await session.access(rejected:lease)).token,'access-refresh');
    expect(session.generation,generation);
    await t.pumpAndSettle();
    expect(find.textContaining('CASH · 2026-12-12'),findsNothing);
    expect(find.text('Record exact offline receipt'),findsNothing);
    expect(find.text('Record money already received outside Eduverse'),findsOneWidget);
    expect(writes(),0);expect(checks(),0);
    expect(t.takeException(),isNull);
  });

}
