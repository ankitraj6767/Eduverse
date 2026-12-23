import 'dart:ui' show AppLifecycleState;
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable, FilledButton;
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'workspace_directory_test.dart' show DirectoryAdapter, allowedSchool, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth,MemoryVault,now;

final _manager={...allowedSchool,'permissions':['fees.read','fees.issue']};
const _base='/api/v1/schools/$schoolId/fee-invoices';
String _id(int n)=>'a5210000-0000-4000-8000-${n.toString().padLeft(12,'0')}';
String _reference(int n)=>'FEE-${n.toString().padLeft(32,'0')}';
final _detail='$_base/${_id(1)}',_issue='$_base/${_id(1)}/issue';
Map<String,Object?> _header(int n,{bool issued=false,int? revision})=>{
  'id':_id(n),'planId':_id(100),'studentId':_id(200+n),
  'reference':_reference(n),'currency':'INR','currencyMinorDigits':2,
  'state':issued?'ISSUED':'DRAFT','createdAt':'2026-01-01T09:00:00Z',
  'revision':revision??(issued?1:0),'issuedAt':issued?'2026-01-02T09:00:00Z':null,
};
Map<String,Object?> _invoice({bool issued=false,int? revision})=>{
  'invoice':_header(1,issued:issued,revision:revision),
  'lines':[{'label':'Synthetic tuition','amountMinor':12500,'dueOn':'2026-02-01'},
    {'label':'Synthetic material','amountMinor':500,'dueOn':'2026-02-03'}],
  'totalMinor':13000,
};

void main() {
  late Dio dio;
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late DirectoryAdapter adapter;
  final school=SchoolMembership.fromJson(_manager);
  late List<Map<String,Object?>> rows;
  late Object? draft,receipt,readback;
  late bool allow,issued,drop,revokeAfterWrite,readGranted,loseReadAfterWrite;
  String? fault;
  setUp(() async {
    session=WorkspaceSession(FakeAuth(),MemoryVault(),now:()=>now);
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'));
    directory=SchoolDirectory(dio,session);
    rows=[_header(1),_header(2,issued:true)];draft=_invoice();
    receipt=_invoice(issued:true);readback=_invoice(issued:true);
    allow=true;issued=false;drop=false;revokeAfterWrite=false;fault=null;
    readGranted=true;loseReadAfterWrite=false;
    adapter=DirectoryAdapter((r){
      if(r.path=='/api/v1/me/schools') {
        return (200,[!readGranted?{..._manager,'permissions':['fees.manage','fees.issue']}:
          allow?_manager:{..._manager,'permissions':['fees.read']}]);
      }
      if(r.path==_base) {
        expect(r.method,'GET');
        expect(r.queryParameters['limit'],25);
        return (200,rows);
      }
      if(r.path==_detail) {
        expect(r.method,'GET');expect(r.queryParameters,isEmpty);
        return (200,issued?readback:draft);
      }
      if(r.path==_issue) {
        expect(r.method,'PUT');expect(r.data,{'expectedRevision':0});
        expect(r.queryParameters,isEmpty);
        issued=true;
        if(revokeAfterWrite) allow=false;
        if(loseReadAfterWrite) readGranted=false;
        return drop?(503,null):(200,receipt);
      }
      return (404,null);
    });
    dio.httpClientAdapter=adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
      response.headers.set('Cache-Control','no-store');
      if(response.requestOptions.path==_detail&&fault!=null) {
        if(fault=='age') response.headers.set('Age','2');
        if(fault=='length') response.headers.set('Content-Length','1');
        if(fault=='encoding') response.headers.set('Content-Encoding','br');
      }
      handler.next(response);
    }));
    await session.restore();await session.signIn();
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<StaffInvoiceIssueReview> review() async {
    final page=await directory.staffExistingDraftInvoices(school,cancel:CancelToken());
    expect(page.drafts,hasLength(1));
    return directory.reviewExistingStaffInvoice(school,page.drafts.single,cancel:CancelToken());
  }
  Future<StaffInvoiceIssueOutcome> confirm(StaffInvoiceIssueReview value)=>
    directory.confirmStaffInvoiceIssue(school,value,cancel:CancelToken());
  Future<StaffInvoiceIssueOutcome> check(StaffInvoiceIssueReview value)=>
    directory.checkStaffInvoiceIssue(school,value,cancel:CancelToken());
  int puts()=>adapter.requests.where((r)=>r.method=='PUT').length;

  test('selected existing draft only, one expected revision PUT, exact immutable issued readback',() async {
    final basis=await review();
    expect(basis.reference,_reference(1));expect(basis.revision,0);
    expect(basis.formattedTotal,contains('130.00'));expect(basis.lines,hasLength(2));
    expect(puts(),0);
    expect(await confirm(basis),StaffInvoiceIssueOutcome.recorded);
    expect(puts(),1);
    expect(await confirm(basis),StaffInvoiceIssueOutcome.notSent);
    expect(puts(),1);
    expect(adapter.requests.where((r)=>r.method!='GET').every((r)=>r.path==_issue),isTrue);
    expect(adapter.requests.every((r)=>r.headers['Authorization']=='Bearer access-initial'&&!r.followRedirects),isTrue);
  });

  test('first page cursor uses authoritative full page, not a draft-only count or automatic scan',() async {
    rows=[for(var i=1;i<=25;i++)_header(i,issued:i.isEven)];
    final first=await directory.staffExistingDraftInvoices(school,cancel:CancelToken());
    expect(first.drafts,hasLength(12));expect(first.next,isNotNull);
    expect(adapter.requests.where((r)=>r.path==_base),hasLength(1));
    rows=[_header(25)];
    final next=await directory.staffExistingDraftInvoices(school,after:first.next,cancel:CancelToken());
    expect(next.drafts.single.reference,_reference(25));expect(next.next,isNull);
    expect(adapter.requests.where((r)=>r.path==_base).last.queryParameters,
      {'limit':25,'after':_id(24)});
    expect(puts(),0);
  });

  test('stale point and foreign/altered fields never enable issue, strict private wire',() async {
    final page=await directory.staffExistingDraftInvoices(school,cancel:CancelToken());
    final selected=page.drafts.single;
    for(final bad in [
      {..._invoice(),'invoice':{..._header(1),'studentId':_id(999)}},
      {..._invoice(),'invoice':_header(1,revision:2)},
      {..._invoice(),'invoice':_header(1,issued:true)},
      {..._invoice(),'totalMinor':1},
    ]) {
      draft=bad;
      await expectLater(directory.reviewExistingStaffInvoice(school,selected,cancel:CancelToken()),
        throwsA(isA<DirectoryFailure>()));
    }
    draft=_invoice();
    for(final bad in ['age','length','encoding']) {
      fault=bad;
      await expectLater(directory.reviewExistingStaffInvoice(school,selected,cancel:CancelToken()),
        failure(DirectoryFailureKind.invalidResponse));
    }
    expect(puts(),0);
  });

  test('lost write cue is uncertain; GET-only exact observation does not resend',() async {
    final basis=await review();
    drop=true;
    expect(await confirm(basis),StaffInvoiceIssueOutcome.uncertain);
    expect(basis.mayCheck,isTrue);
    expect(await check(basis),StaffInvoiceIssueOutcome.observed);
    expect(await confirm(basis),StaffInvoiceIssueOutcome.notSent);
    // A stale draft page and point response cannot defeat the account fence.
    issued=false;
    final stale=await review();
    expect(await confirm(stale),StaffInvoiceIssueOutcome.notSent);
    expect(puts(),1);
  });

  test('drifted immutable response and later revision cannot claim or release uncertainty',() async {
    final basis=await review();
    receipt={..._invoice(issued:true),'totalMinor':12500,
      'lines':[{'label':'Synthetic tuition','amountMinor':12500,'dueOn':'2026-02-01'}]};
    expect(await confirm(basis),StaffInvoiceIssueOutcome.uncertain);
    readback=_invoice(issued:true,revision:2);
    expect(await check(basis),StaffInvoiceIssueOutcome.uncertain);
    readback=_invoice(issued:true);
    expect(await check(basis),StaffInvoiceIssueOutcome.uncertain);
    expect(await confirm(basis),StaffInvoiceIssueOutcome.notSent);
    expect(puts(),1);
  });

  test('fresh current authority before dispatch and after receipt; no resend',() async {
    final basis=await review();
    allow=false;
    expect(await confirm(basis),StaffInvoiceIssueOutcome.notSent);
    expect(puts(),0);
    allow=true;revokeAfterWrite=true;
    expect(await confirm(basis),StaffInvoiceIssueOutcome.uncertain);
    expect(await check(basis),StaffInvoiceIssueOutcome.uncertain);
    expect(puts(),1);
  });

  test('old selected page and review after privacy relock cannot send',() async {
    final basis=await review();
    session.suspendProtectedReads();
    expect(await confirm(basis),StaffInvoiceIssueOutcome.notSent);
    expect(puts(),0);
  });

  test('fees.manage is not fees.read: local and current read loss cannot issue',() async {
    final managerOnly=SchoolMembership.fromJson({..._manager,'permissions':['fees.manage','fees.issue']});
    await expectLater(directory.staffExistingDraftInvoices(managerOnly,cancel:CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(adapter.requests,isEmpty);
    final basis=await review();
    readGranted=false;
    expect(await confirm(basis),StaffInvoiceIssueOutcome.notSent);
    expect(puts(),0);
    readGranted=true;loseReadAfterWrite=true;
    expect(await confirm(basis),StaffInvoiceIssueOutcome.uncertain);
    expect(await check(basis),StaffInvoiceIssueOutcome.uncertain);
    expect(puts(),1);
  });


  testWidgets('staff school route selects existing draft and explicitly issues one reviewed invoice', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    Future<Finder> visible(Finder target,{double step=140}) async {
      if(target.hitTestable().evaluate().isEmpty){
        await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first);
        await tester.pump();
      }
      expect(target.hitTestable(),findsOneWidget);
      return target.hitTestable();
    }
    Future<void> tap(String label,String expected,{double step=140}) async {
      final target=await visible(find.text(label),step:step);
      await tester.runAsync(()async{await tester.tap(target);});
      for(var i=0;i<100;i++){
        await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
        await tester.pump(const Duration(milliseconds:10));
        if(find.text(expected).evaluate().isNotEmpty) {
          break;
        }
      }
      expect(find.text(expected),findsOneWidget,
        reason:'Synthetic request paths: ${adapter.requests.map((r)=>r.path).join(', ')}');
    }
    await tap('Oak Grove','Student directory');
    await tap('Issue an existing draft invoice','Load first existing invoice page');
    expect(adapter.requests.where((r)=>r.path==_base),isEmpty);
    await tap('Load first existing invoice page',_reference(1));
    expect(find.text(_reference(2)),findsNothing);
    expect(adapter.requests.where((r)=>r.path==_detail),isEmpty);
    await tap(_reference(1),'Review exact stored draft');
    await visible(find.textContaining('130.00'));
    expect(puts(),0);
    final send=find.widgetWithText(FilledButton,'Issue exact existing draft');
    await visible(send);
    expect(tester.widget<FilledButton>(send).onPressed,isNull);
    await tap('I confirm issuance of this exact reviewed draft.','Issue exact existing draft',step:-140);
    expect(tester.widget<FilledButton>(send).onPressed,isNotNull);
    expect(puts(),0);
    const verified='Exact issued record confirmed by fresh read-back. No payment, notification or actual guardian delivery is proved.';
    await tap('Issue exact existing draft',verified);
    expect(puts(),1);
    expect(adapter.requests.where((r)=>r.method!='GET').every((r)=>r.path==_issue),isTrue);
    expect(adapter.requests.where((r)=>r.path==_detail).length,greaterThanOrEqualTo(3));
    expect(find.text('Synthetic tuition'),findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);
    expect(find.text(verified),findsNothing);
    expect(puts(),1);
  });
}
