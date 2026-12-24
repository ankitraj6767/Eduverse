import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,TextField,FilledButton;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'workspace_directory_test.dart' show DirectoryAdapter,allowedSchool,schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now;

const _lookup='/api/v1/schools/$schoolId/fee-invoices/issued/reference-lookup';
const _ref='FEE-A059B02C76DF9371D1A50F8317C7ECAF';
const _invoice='6c7de460-14c2-4954-a12e-000000000072';
const _base='/api/v1/schools/$schoolId/fee-invoices/$_invoice/recorded-payments';
const _integrity='$_base/integrity';
final _member={...allowedSchool,'permissions':['fees.read','fees.payments.reverse']};
const _locator={'id':_invoice,'planId':'6c7de460-14c2-4954-a12e-000000000073','issuedAt':'2026-12-11T10:15:00+05:30'};
const _healthy={'currency':'INR','currencyMinorDigits':2,'schoolToday':'2026-12-12',
  'invoiceMinor':'100000','scheduledThroughTodayMinor':'37890','grossRecordedMinor':'40500',
  'reversedMinor':'500','activeRecordedMinor':'40000','remainingMinor':'60000',
  'status':'PARTIALLY_RECORDED','discrepancies':<String>[]};
const _receipt={'id':'6c7de460-14c2-4954-a12e-000000000082',
  'receiptReference':'RCPT-6C7DE46014C24954A12E000000000082','method':'CASH','receivedOn':'2026-12-12',
  'amountMinor':500,'createdAt':'2026-12-12T10:10:00Z','reversed':false,'reversedAt':null};
final _reversed={..._receipt,'reversed':true,'reversedAt':'2026-12-12T11:10:00Z'};

const _reference='RCPT-6C7DE46014C24954A12E000000000082';
Map<String,Object?> ledger(List<Object?> rows)=>{'balance':{
  'currency':'INR','currencyMinorDigits':2,'invoiceMinor':100000,
  'recordedMinor':40000,'remainingMinor':60000},'payments':rows};
void main(){
  late Dio dio;
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late DirectoryAdapter adapter;
  late List<Map<String,Object?>> memberships;
  late Object evidence,receipt;
  late bool revokeAfter,dropWrite,lateWriteRevoke,keepActive;
  late Object writeReceipt;
  const reversePath='$_base/6c7de460-14c2-4954-a12e-000000000082/reverse';
  final school=SchoolMembership.fromJson(_member);
  setUp(()async{
    session=WorkspaceSession(FakeAuth(),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    directory=SchoolDirectory(dio,session);
    memberships=[_member];evidence=_healthy;receipt=ledger([_receipt]);revokeAfter=false;
    dropWrite=false;lateWriteRevoke=false;keepActive=false;writeReceipt=_reversed;
    adapter=DirectoryAdapter((r){
      if(r.path=='/api/v1/me/schools')return (200,memberships);
      if(r.path==_lookup){expect(r.method,'POST');expect(r.data,{'reference':_ref});return (200,_locator);}
      if(r.path==_integrity){expect(r.method,'GET');return (200,evidence);}
      if(r.path==_base){
        expect(r.method,'GET');expect(r.data,isNull);
        expect(r.queryParameters,{'limit':1,'after':'6c7de460-14c2-4954-a12e-000000000081'});
        if(revokeAfter)memberships=[{..._member,'permissions':['fees.read']}];
        return (200,receipt);
      }
      if(r.path==reversePath){
        expect(r.method,'PUT');expect(r.data,{'reason':'Internal duplicate'});expect(r.queryParameters,isEmpty);
        if(!keepActive)receipt=ledger([_reversed]);
        if(lateWriteRevoke)memberships=[{..._member,'permissions':['fees.read']}];
        return dropWrite?(503,null):(200,writeReceipt);
      }
      if(r.method=='GET')return (404,null);
      fail('Unexpected request: ${r.method} ${r.path}');
    });
    dio.httpClientAdapter=adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control','no-store');handler.next(response);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<IssuedInvoiceReferenceMatch> match()=>directory.readIssuedInvoiceReference(school,_ref,cancel:CancelToken());
  Future<StaffReceiptReversalReview> review(IssuedInvoiceReferenceMatch selected,{String reason='Internal duplicate'})=>
    directory.reviewKnownStaffReceiptReversal(school,selected,_reference,reason,cancel:CancelToken());
  void noReversal(){
    expect(adapter.requests.where((r)=>r.method!='GET'&&r.path!=_lookup),isEmpty);
  }

  test('review reason applies native Java strip before exact control and UTF16 limit',(){
    final whitespace=[0x09,0x0a,0x0b,0x0c,0x0d,0x1c,0x1d,0x1e,0x1f,0x20,0x1680,
      0x2000,0x2001,0x2002,0x2003,0x2004,0x2005,0x2006,0x2008,0x2009,0x200a,0x2028,0x2029,0x205f,0x3000];
    for(final c in whitespace){
      expect(normalizeStaffReceiptReversalReason(String.fromCharCodes([c,0x61,c])),'a');
      expect(normalizeStaffReceiptReversalReason(String.fromCharCodes([c,c])),isNull);
    }
    for(final c in [0xa0,0x2007,0x202f]){
      final exact=String.fromCharCodes([c,0x61,c]);
      expect(normalizeStaffReceiptReversalReason(exact),exact);
      final only=String.fromCharCode(c);
      expect(normalizeStaffReceiptReversalReason(only),only);
    }
    for(final c in [0x0000,0x0085,0x009f,0xfeff,0x200b,0xd800,0xdc00,0x1343f]){
      expect(normalizeStaffReceiptReversalReason(String.fromCharCodes([c,0x61])),isNull);
      expect(normalizeStaffReceiptReversalReason(String.fromCharCodes([0x61,c])),isNull);
    }
    // Unicode 15.0 Cf ends at U+1343F for this block; adjacent assigned
    // non-format characters must not be mistaken for formatting controls.
    for(final c in [0x13440,0x13441,0x13455]){
      final exact=String.fromCharCodes([0x61,c,0x62]);
      expect(normalizeStaffReceiptReversalReason(exact),exact);
    }
    final exactLimit=List.filled(150,'🙂').join();
    expect(exactLimit.length,300);
    expect(normalizeStaffReceiptReversalReason(exactLimit),exactLimit);
    expect(normalizeStaffReceiptReversalReason(' $exactLimit'),isNull);
    expect(normalizeStaffReceiptReversalReason(List.filled(151,'🙂').join()),isNull);
  });
  test('internal review normalizes reason without invisible controls or invalid UTF16',(){
    expect(normalizeStaffReceiptReversalReason(' Internal duplicate '),'Internal duplicate');
    expect(normalizeStaffReceiptReversalReason('Duplicate 🙂'),'Duplicate 🙂');
    // Literal backslash text is not a control character in the native reason policy.
    expect(normalizeStaffReceiptReversalReason(r'a\nb'),r'a\nb');
    expect(normalizeStaffReceiptReversalReason(r'a\u200bb'),r'a\u200bb');
    // Java's native ISO-control/format test does not reject these internal separators.
    for(final separator in [0x2028,0x2029]){
      final value=String.fromCharCodes([0x61,separator,0x62]);
      expect(normalizeStaffReceiptReversalReason(value),value);
    }
    for(final bad in ['', ' ', ...[0x0a,0x0d,0x00,0x85,0x9f,0x200b,0x202e]
        .map((code)=>String.fromCharCodes([0x61,code,0x62])),
        String.fromCharCode(0xd800),List.filled(301,'a').join()]){
      expect(normalizeStaffReceiptReversalReason(bad),isNull);
    }
  });
  test('review one active exact known receipt with same bearer and explicit internal reason, no dispatch',()async{
    final selected=await match();
    final r=await review(selected,reason:' Internal duplicate ');
    expect(r.method,'CASH');expect(r.receivedOn,'2026-12-12');expect(r.formattedAmount,contains('5.00'));expect(r.reason,'Internal duplicate');
    expect(adapter.requests.where((q)=>q.path==_base),hasLength(1));
    expect(adapter.requests.every((q)=>q.headers['Authorization']=='Bearer access-initial'&&!q.followRedirects),isTrue);
    noReversal();
    r.forget();
    expect(r.method,isNull);expect(r.reason,isNull);expect(r.formattedAmount,isNull);
  });
  test('empty, already reversed or next-row reference never produce active review',()async{
    final selected=await match();
    for(final row in [ledger([]),ledger([_reversed]),ledger([{..._receipt,
      'id':'6c7de460-14c2-4954-a12e-000000000083','receiptReference':'RCPT-6C7DE46014C24954A12E000000000083'}])]){
      receipt=row;
      await expectLater(review(selected),throwsA(isA<DirectoryFailure>()));
    }
    noReversal();
  });
  test('no dual grant, duplicate membership and late grant loss after point response deny review',()async{
    final selected=await match();
    memberships=[{..._member,'permissions':['fees.read','fees.payments.record']}];
    await expectLater(review(selected),throwsA(isA<DirectoryFailure>()));
    expect(adapter.requests.where((q)=>q.path==_base),isEmpty);
    memberships=[_member,_member];
    await expectLater(review(selected),throwsA(isA<DirectoryFailure>()));
    expect(adapter.requests.where((q)=>q.path==_base),isEmpty);
    memberships=[_member];revokeAfter=true;
    await expectLater(review(selected),throwsA(isA<DirectoryFailure>()));
    expect(adapter.requests.where((q)=>q.path==_base),hasLength(1));noReversal();
  });
  test('raw protected relock clears retained private receipt and reason without a request',()async{
    final selected=await match(),r=await review(selected);
    session.suspendProtectedReads();
    expect(r.reason,isNull);expect(r.method,isNull);expect(r.formattedAmount,isNull);
    await expectLater(review(selected),throwsA(isA<DirectoryFailure>()));noReversal();
  });
  int puts()=>adapter.requests.where((q)=>q.method=='PUT').length;
  Future<StaffReceiptReversalOutcome> confirm(IssuedInvoiceReferenceMatch selected,StaffReceiptReversalReview r)=>
    directory.confirmStaffReceiptReversal(school,selected,r,cancel:CancelToken());
  Future<StaffReceiptReversalOutcome> observe(IssuedInvoiceReferenceMatch selected)=>
    directory.checkKnownStaffReceiptReversal(school,selected,_reference,cancel:CancelToken());

  test('exact reviewed active receipt sends one internal reversal and independent same-row readback',()async{
    final selected=await match(),r=await review(selected);
    expect(puts(),0);
    expect(await confirm(selected,r),StaffReceiptReversalOutcome.recorded);
    expect(puts(),1);expect(r.attempted,isTrue);
    expect(await confirm(selected,r),StaffReceiptReversalOutcome.notSent);
    expect(await observe(selected),StaffReceiptReversalOutcome.observed);
    expect(puts(),1);
  });
  test('unknown response and active observation retain original session fence, no resend',()async{
    final selected=await match(),r=await review(selected);
    dropWrite=true;keepActive=true;
    expect(await confirm(selected,r),StaffReceiptReversalOutcome.uncertain);
    expect(puts(),1);
    expect(await observe(selected),StaffReceiptReversalOutcome.uncertain);
    final reopened=await match();
    await expectLater(review(reopened),throwsA(isA<DirectoryFailure>()));
    expect(await confirm(selected,r),StaffReceiptReversalOutcome.notSent);
    receipt=ledger([_reversed]);
    expect(await observe(reopened),StaffReceiptReversalOutcome.observed);
    expect(puts(),1);
  });
  test('changed exact row or dual grant before dispatch never sends',()async{
    final selected=await match(),r=await review(selected);
    receipt=ledger([{..._receipt,'amountMinor':501}]);
    expect(await confirm(selected,r),StaffReceiptReversalOutcome.notSent);
    receipt=ledger([_receipt]);
    memberships=[{..._member,'permissions':['fees.read']}];
    expect(await confirm(selected,r),StaffReceiptReversalOutcome.notSent);
    expect(puts(),0);
  });
  test('valid contradictory returned reversal identity latches and cannot become observed',()async{
    final selected=await match(),r=await review(selected);
    writeReceipt={..._reversed,'amountMinor':501};
    expect(await confirm(selected,r),StaffReceiptReversalOutcome.uncertain);
    final before=adapter.requests.length;
    expect(await observe(selected),StaffReceiptReversalOutcome.uncertain);
    expect(adapter.requests.length,before);expect(puts(),1);
  });
  test('late grant loss after dispatch remains uncertain and fresh read-only authority needed',()async{
    final selected=await match(),r=await review(selected);
    lateWriteRevoke=true;
    expect(await confirm(selected,r),StaffReceiptReversalOutcome.uncertain);
    expect(puts(),1);
    expect(await observe(selected),StaffReceiptReversalOutcome.uncertain);
    memberships=[_member];
    expect(await observe(selected),StaffReceiptReversalOutcome.observed);
    expect(puts(),1);
  });
  test('same generation bearer rotation clears private review but keeps hashed unresolved no-resend fence',()async{
    final selected=await match(),r=await review(selected);
    dropWrite=true;keepActive=true;
    expect(await confirm(selected,r),StaffReceiptReversalOutcome.uncertain);
    final lease=await session.access(),generation=session.generation;
    expect((await session.access(rejected:lease)).token,'access-refresh');
    expect(session.generation,generation);expect(r.reason,isNull);expect(r.method,isNull);
    final reopened=await match();
    await expectLater(review(reopened),throwsA(isA<DirectoryFailure>()));
    receipt=ledger([_reversed]);
    expect(await observe(reopened),StaffReceiptReversalOutcome.observed);
    expect(puts(),1);
  });
  test('two concurrently reviewed handles cannot claim a second reversal transport',()async{
    final selected=await match(),a=await review(selected),b=await review(selected);
    final results=await Future.wait([confirm(selected,a),confirm(selected,b)]);
    expect(results.where((x)=>x==StaffReceiptReversalOutcome.recorded),hasLength(1));
    expect(puts(),1);
  });

  Future<void> tap(WidgetTester t,String label)async{
    final target=find.text(label).hitTestable();
    if(target.evaluate().isEmpty)await t.scrollUntilVisible(target,110,maxScrolls:35,scrollable:find.byType(Scrollable).first);
    expect(target,findsOneWidget);
    await t.tap(target);await t.pumpAndSettle();
  }
  Future<void> enter(WidgetTester t,String label,String value)async{
    final target=find.widgetWithText(TextField,label).hitTestable();
    if(target.evaluate().isEmpty)await t.scrollUntilVisible(target,110,maxScrolls:35,scrollable:find.byType(Scrollable).first);
    expect(target,findsOneWidget);await t.enterText(target,value);await t.pumpAndSettle();
  }
  for(final rotate in [false,true]){
    for(final retained in [false,true]){
      testWidgets('owned lease clears ${retained?'retained review':'unsent fields'} on ${rotate?'same-generation rotation':'raw relock'} with zero writes',(t)async{
        await t.pumpWidget(ProviderScope(overrides:[workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
            child:const EduverseApp(initialLocation:'/workspace')));
        await t.pumpAndSettle();
        await tap(t,'Oak Grove');await tap(t,'Check an issued invoice reference');
        await t.enterText(find.byType(TextField).first,_ref);await tap(t,'Check exact reference');
        expect(adapter.requests.where((r)=>r.path==_base),isEmpty);
        await tap(t,'Review an internal receipt reversal');
        expect(adapter.requests.where((r)=>r.path==_base),isEmpty);
        await enter(t,'Known receipt reference for review',_reference);
        final refController=t.widget<TextField>(find.widgetWithText(TextField,'Known receipt reference for review')).controller!;
        await enter(t,'Reason for reviewing the internal correction','Internal duplicate');
        final reasonController=t.widget<TextField>(find.widgetWithText(TextField,'Reason for reviewing the internal correction')).controller!;
        if(retained){
          await tap(t,'Check exact active receipt for review');
          expect(find.text('Reviewed reason: Internal duplicate'),findsOneWidget);
          expect(find.textContaining('Review prepared. No reversal request has been sent.'),findsOneWidget);
        }else{
          expect(refController.text,_reference);expect(reasonController.text,'Internal duplicate');
        }
        final before=adapter.requests.length;
        if(rotate){
          final lease=await session.access(),generation=session.generation;
          expect((await session.access(rejected:lease)).token,'access-refresh');
          expect(session.generation,generation);
        }else{
          session.suspendProtectedReads();
        }
        // Controllers are cleared by the raw access cleanup, not waiting for
        // a frame, notification, navigation, or another directory request.
        expect(refController.text,isEmpty);expect(reasonController.text,isEmpty);
        expect(adapter.requests.length,before);
        await t.pumpAndSettle();
        expect(find.text('Reviewed reason: Internal duplicate'),findsNothing);
        expect(find.textContaining('Recorded amount:'),findsNothing);
        expect(find.widgetWithText(TextField,'Known receipt reference for review'),findsNothing);
        expect(find.widgetWithText(TextField,'Reason for reviewing the internal correction'),findsNothing);
        expect(find.text('Submit exact internal reversal request'),findsNothing);noReversal();
        expect(t.takeException(),isNull);
      });
    }
  }
  Future<void> openReversalReview(WidgetTester t)async{
    await t.pumpWidget(ProviderScope(overrides:[workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
        child:const EduverseApp(initialLocation:'/workspace')));
    await t.pumpAndSettle();
    await tap(t,'Oak Grove');await tap(t,'Check an issued invoice reference');
    await t.enterText(find.byType(TextField).first,_ref);await tap(t,'Check exact reference');
    await tap(t,'Review an internal receipt reversal');
    await enter(t,'Known receipt reference for review',_reference);
    await enter(t,'Reason for reviewing the internal correction','Internal duplicate');
    await tap(t,'Check exact active receipt for review');
  }
  testWidgets('separate checkbox gates one internal reversal request and exact fresh receipt observation',(t)async{
    await openReversalReview(t);
    final button=find.widgetWithText(FilledButton,'Submit exact internal reversal request');
    expect(button,findsOneWidget);
    expect(t.widget<FilledButton>(button).onPressed,isNull);
    expect(puts(),0);
    await tap(t,'I confirm the exact internal receipt reversal request.');
    expect(t.widget<FilledButton>(button).onPressed,isNotNull);
    await tap(t,'Submit exact internal reversal request');
    expect(puts(),1);
    expect(adapter.requests.where((r)=>r.path==_base),hasLength(3));
    expect(find.textContaining('An exact recorded internal reversal was observed.'),findsOneWidget);
    expect(find.text('Reviewed reason: Internal duplicate'),findsNothing);
    expect(button,findsNothing);
    expect(t.takeException(),isNull);
  });
  testWidgets('uncertain request closes and reopens with exact evidence check only, never resend',(t)async{
    await openReversalReview(t);
    dropWrite=true;keepActive=true;
    await tap(t,'I confirm the exact internal receipt reversal request.');
    await tap(t,'Submit exact internal reversal request');
    expect(puts(),1);
    expect(find.textContaining('Do not submit it again.'),findsOneWidget);
    await tap(t,'Close reversal review');
    await tap(t,'Review an internal receipt reversal');
    await tap(t,'Check unresolved internal reversal evidence');
    await enter(t,'Original receipt reference for evidence check',_reference);
    expect(find.text('Submit exact internal reversal request'),findsNothing);
    receipt=ledger([_reversed]);
    await tap(t,'Check exact reversal evidence only');
    expect(find.textContaining('An exact recorded internal reversal was observed.'),findsOneWidget);
    expect(puts(),1);
    expect(find.text('Submit exact internal reversal request'),findsNothing);
    expect(t.takeException(),isNull);
  });

}
