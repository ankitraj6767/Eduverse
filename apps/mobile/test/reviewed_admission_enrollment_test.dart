import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState, Scrollable, TextField;

import 'admissions_cases_test.dart' show membershipPath, casesPath, firstCasePath,
    firstCaseId, secondCaseId, historyPath, pipelinePath, pipeline, caseAt, event,
    admissionsMember, enrollmentPath, syntheticStudentId;
import 'workspace_directory_test.dart' show DirectoryAdapter;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const _number = 'SYN-REVIEW-42';
const _otherNumber = 'SYN-OTHER-42';
const _otherStudent = '4fa13c69-86ba-4d87-b013-5892d5f2162f';
const _grants = ['admissions.read','admissions.enroll','students.create','students.read'];
final _member = {...admissionsMember,'permissions':_grants};
Map<String,Object?> _admitted() => caseAt(1, decided:true, revision:2);
Map<String,Object?> _recorded([String number = _number]) => {
  'caseId':firstCaseId,'studentId':syntheticStudentId,'studentNumber':number,
  'enrolledAt':'2026-11-25T10:15:00.123456+05:30',
};
const _marker = 'x-eduverse-enrollment-scope';
const _currentMarker = ['current-v1'];

class _EnrollmentReviewWire extends DirectoryAdapter {
  _EnrollmentReviewWire() : super((_) => (404,null));
  List<String> permissions = [..._grants];
  Map<String,Object?> row = _admitted();
  Map<String,Object?>? receipt;
  Map<String,Object?>? putOverride;
  Map<String,Object?>? readOverride;
  Map<String,Object?>? absenceOverride;
  List<String> marker = [..._currentMarker];
  List<String>? putMarker;
  String? rawReceipt;
  String cache = 'no-store';
  String? advertisedLength;
  String? encoding;
  bool lose = false, duplicate = false, revokeAfterSend = false;
  Completer<void>? hold, started;
  void Function()? afterSend;
  final writes = <RequestOptions>[];

  ResponseBody privateJson(Object? raw, {int status=200,
      bool enrollment=false, bool put=false}) {
    final selectedMarker = put ? putMarker ?? marker : marker;
    return ResponseBody.fromString(
      enrollment && status==200 && rawReceipt!=null ? rawReceipt! : jsonEncode(raw),
      status,
      headers: {
        'content-type':[enrollment && status==404?'application/problem+json':'application/json'],
        'cache-control':[enrollment?cache:'no-store'],
        if(enrollment && selectedMarker.isNotEmpty) _marker:selectedMarker,
        if(enrollment && advertisedLength!=null) 'content-length':[advertisedLength!],
        if(enrollment && encoding!=null) 'content-encoding':[encoding!],
      });
  }
  @override
  Future<ResponseBody> fetch(RequestOptions request, Stream<Uint8List>? data,
      Future<void>? cancel) async {
    requests.add(request);
    if(request.path==membershipPath) {
      return privateJson([{..._member,'permissions':permissions},if(duplicate) _member]);
    }
    if(request.path==casesPath) return privateJson([row]);
    if(request.path==firstCasePath) return privateJson(row);
    if(request.path==pipelinePath) return privateJson(pipeline);
    if(request.path==historyPath) return privateJson([event(0),event(1),event(2)]);
    if(request.path==enrollmentPath) {
      expect(request.queryParameters,isEmpty);
      expect(request.followRedirects,isFalse);
      expect(request.responseType,ResponseType.stream);
      expect(request.headers['Cache-Control'],'no-store');
      if(request.method=='PUT') {
        final body=request.data as Map<String,Object?>;
        expect(body,{'studentNumber':_number,'expectedRevision':2});
        writes.add(request);
        receipt=_recorded();
        if(revokeAfterSend) {
          permissions=['admissions.read','students.read','students.create'];
        }
        afterSend?.call();
        return lose?privateJson(null,status:503):privateJson(putOverride??receipt,enrollment:true,put:true);
      }
      expect(request.method,'GET');
      started?.complete();
      await hold?.future;
      if(receipt!=null) {
        return privateJson(readOverride??receipt,enrollment:true);
      }
      return privateJson(absenceOverride??{
        'type':'about:blank','title':'Not Found','status':404,'instance':enrollmentPath,
      },status:404,enrollment:true);
    }
    return privateJson(null,status:404);
  }
}

void main() {
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late _EnrollmentReviewWire wire;
  late DateTime clock;
  final school=SchoolMembership.fromJson(_member);

  setUp(() {
    clock=now;
    final auth=FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600);
    session=WorkspaceSession(auth,MemoryVault(),now:()=>clock);
    wire=_EnrollmentReviewWire();
    dio=Dio(BaseOptions(baseUrl:'https://api.example.test'))..httpClientAdapter=wire;
    directory=SchoolDirectory(dio,session);
  });
  tearDown((){session.dispose();dio.close(force:true);});
  Future<void> signIn() async {await session.restore();await session.signIn();}
  Future<AdmissionCase> selected() async => (await directory.admissionCases(school)).cases.single;
  Future<ReviewedAdmissionEnrollment> prepare(AdmissionCase selected,{String number=_number}) =>
      directory.prepareReviewedAdmissionEnrollment(school,selected,number,cancel:CancelToken());
  Future<ReviewedAdmissionEnrollmentOutcome> confirm(ReviewedAdmissionEnrollment review) =>
      directory.confirmReviewedAdmissionEnrollment(school,review,cancel:CancelToken());
  Future<ReviewedAdmissionEnrollmentOutcome> check(AdmissionCase selected,{String number=_number}) =>
      directory.checkKnownReviewedAdmissionEnrollment(school,selected,number,cancel:CancelToken());

  test('same exact admitted case and native marked absence, one reviewed PUT and fresh immutable receipt',()async{
    await signIn();
    final basis=await selected();
    wire.requests.clear();
    final review=await prepare(basis), held=await prepare(basis);
    expect(review.studentNumber,_number);
    expect(review.revision,2);
    expect(wire.writes,isEmpty);
    expect(wire.requests.map((r)=>r.path).take(5),
        [membershipPath,firstCasePath,enrollmentPath,firstCasePath,membershipPath]);
    expect(await confirm(review),ReviewedAdmissionEnrollmentOutcome.recorded);
    expect(wire.writes.single.data,{'studentNumber':_number,'expectedRevision':2});
    expect(await confirm(held),ReviewedAdmissionEnrollmentOutcome.notSent);
    expect(await confirm(review),ReviewedAdmissionEnrollmentOutcome.notSent);
    expect(directory.canPrepareReviewedAdmissionEnrollment(school,basis),isFalse);
    expect(await check(basis),ReviewedAdmissionEnrollmentOutcome.observed);
    expect(await check(basis,number:_otherNumber),ReviewedAdmissionEnrollmentOutcome.uncertain);
    expect(wire.writes,hasLength(1));
    expect(wire.requests.where((r)=>r.path.contains('/students') ||
        r.path.contains('/placement') || r.path.contains('/fee') ||
        r.path.contains('/guardian')),isEmpty);
  });

  test('old native unmarked absence, generic or malformed marked 404 never opens a write review',()async{
    await signIn();final basis=await selected();
    for(final marker in [<String>[],['legacy'],['current-v1','current-v1']]){
      wire.marker=marker;
      await expectLater(prepare(basis),throwsA(isA<DirectoryFailure>()));
    }
    wire.marker=[..._currentMarker];
    for(final absence in [
      {'type':'about:blank','title':'Not Found','status':404,'instance':'$casesPath/$secondCaseId/enrollment'},
      {'type':'about:blank','title':'Not Found','status':403,'instance':enrollmentPath},
      {'type':'about:blank','title':'Not Found','status':404,'instance':enrollmentPath,'studentId':syntheticStudentId},
    ]){
      wire.absenceOverride=absence;
      await expectLater(prepare(basis),throwsA(isA<DirectoryFailure>()));
    }
    wire.absenceOverride=null;
    wire.cache='public, no-store';
    await expectLater(prepare(basis),throwsA(isA<DirectoryFailure>()));
    wire.cache='no-store';wire.advertisedLength='4097';wire.encoding='gzip';
    await expectLater(prepare(basis),throwsA(isA<DirectoryFailure>()));
    wire.advertisedLength=null;wire.encoding=null;
    wire.receipt=_recorded();
    await expectLater(prepare(basis),throwsA(isA<DirectoryFailure>()));
    wire.receipt=null;
    final valid=await prepare(basis);
    wire.marker=[];
    expect(await confirm(valid),ReviewedAdmissionEnrollmentOutcome.notSent);
    expect(wire.writes,isEmpty);
  });

  test('strict number, current case revision/pipeline, duplicate or lost grant and same-generation bearer change',()async{
    await signIn();final basis=await selected();
    for(final number in ['',' invalid','SYN 42','SYN\n','x'*41]){
      expect(validReviewedEnrollmentNumber(number),isFalse);
      await expectLater(prepare(basis,number:number),throwsA(isA<DirectoryFailure>()));
    }
    final valid=await prepare(basis);
    for(final grant in _grants){
      wire.permissions=_grants.where((p)=>p!=grant).toList();
      expect(await confirm(valid),ReviewedAdmissionEnrollmentOutcome.notSent);
    }
    wire.permissions=[..._grants];wire.duplicate=true;
    expect(await confirm(valid),ReviewedAdmissionEnrollmentOutcome.notSent);
    wire.duplicate=false;
    for(final change in [{'revision':3},{'outcome':'OPEN'},{'pipelineId':_otherStudent}]){
      wire.row={..._admitted(),...change};
      expect(await confirm(valid),ReviewedAdmissionEnrollmentOutcome.notSent);
    }
    wire.row=_admitted();
    final generation=session.generation;
    clock=now.add(const Duration(seconds:280));
    expect(await confirm(valid),ReviewedAdmissionEnrollmentOutcome.notSent);
    expect(session.generation,generation);
    expect((await session.access()).token,'access-rotated');
    expect(wire.writes,isEmpty);
  });

  test('lost response is fenced across foreground and GET-only exact receipt recovery, no implicit replay',()async{
    await signIn();final basis=await selected(),review=await prepare(basis);
    wire.lose=true;
    expect(await confirm(review),ReviewedAdmissionEnrollmentOutcome.uncertain);
    expect(await confirm(review),ReviewedAdmissionEnrollmentOutcome.notSent);
    expect(directory.canPrepareReviewedAdmissionEnrollment(school,basis),isFalse);
    expect(await check(basis),ReviewedAdmissionEnrollmentOutcome.observed);
    final epoch=session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch,revalidate:false);
    expect(await check(basis),ReviewedAdmissionEnrollmentOutcome.uncertain);
    final refreshed=await selected();
    expect(directory.canPrepareReviewedAdmissionEnrollment(school,refreshed),isFalse);
    expect(await check(refreshed),ReviewedAdmissionEnrollmentOutcome.observed);
    expect(wire.writes,hasLength(1));
  });

  test('malformed write marker or mismatching fresh receipt cannot confirm a send',()async{
    await signIn();final basis=await selected(),review=await prepare(basis);
    wire.putMarker=['current-v1','current-v1'];
    expect(await confirm(review),ReviewedAdmissionEnrollmentOutcome.uncertain);
    expect(await check(basis),ReviewedAdmissionEnrollmentOutcome.observed);
    expect(wire.writes,hasLength(1));
  });

  test('matching PUT but contradictory student identity in marked GET is uncertain',()async{
    await signIn();final basis=await selected(),review=await prepare(basis);
    wire.readOverride={..._recorded(),'studentId':_otherStudent};
    expect(await confirm(review),ReviewedAdmissionEnrollmentOutcome.uncertain);
    expect(await confirm(review),ReviewedAdmissionEnrollmentOutcome.notSent);
    expect(wire.writes,hasLength(1));
  });

  test('late role loss or changed bearer withholds historical receipt after dispatch',()async{
    await signIn();final basis=await selected(),review=await prepare(basis);
    wire.revokeAfterSend=true;
    expect(await confirm(review),ReviewedAdmissionEnrollmentOutcome.uncertain);
    expect(await check(basis),ReviewedAdmissionEnrollmentOutcome.uncertain);
    expect(wire.writes,hasLength(1));
  });
  test('same-generation bearer rotation during PUT rejects old response and never resends',()async{
    await signIn();final basis=await selected(),review=await prepare(basis);
    final generation=session.generation;
    wire.afterSend=()=>clock=now.add(const Duration(seconds:280));
    expect(await confirm(review),ReviewedAdmissionEnrollmentOutcome.uncertain);
    expect(session.generation,generation);
    expect((await session.access()).token,'access-rotated');
    expect(await confirm(review),ReviewedAdmissionEnrollmentOutcome.notSent);
    expect(wire.writes,hasLength(1));
  });

  test('raw relock during marked absence review cancels stale proof before any write',()async{
    await signIn();final basis=await selected();
    wire.hold=Completer<void>();wire.started=Completer<void>();
    final waiting=expectLater(prepare(basis),throwsA(isA<DirectoryFailure>()));
    await wire.started!.future;
    session.suspendProtectedReads();wire.hold!.complete();
    await waiting;
    expect(wire.writes,isEmpty);
  });

  testWidgets('admitted case opens separate explicit enrollment, uncertain PUT can only check exact receipt', (tester) async {
    await signIn();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final target=find.text(label);
      if(target.hitTestable().evaluate().isEmpty) {
        await tester.scrollUntilVisible(target,100,scrollable:find.byType(Scrollable).first,maxScrolls:40);
        await tester.pump();
      }
      expect(target.hitTestable(),findsOneWidget);
      await tester.tap(target.hitTestable());
      await tester.pumpAndSettle();
    }
    await tap('Oak Grove');
    await tap('Admissions cases');
    await tap('Synthetic applicant 1');
    await tap('Review exact new enrollment');
    final input=find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText=='Reviewed student number');
    expect(input,findsOneWidget);
    await tester.enterText(input,_number);
    await tester.pumpAndSettle();
    await tap('Review new enrollment');
    expect(find.text('Reviewed admitted case revision: 2'),findsOneWidget);
    expect(wire.writes,isEmpty);
    wire.lose=true;
    await tap('Confirm exact enrollment');
    expect(find.text('Confirm exact enrollment'),findsNothing);
    expect(find.textContaining('do not resend'),findsOneWidget);
    await tap('Check exact recorded enrollment only');
    expect(find.textContaining('does not prove which attempt'),findsOneWidget);
    expect(wire.writes,hasLength(1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);
    expect(find.textContaining('does not prove which attempt'),findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Oak Grove'),findsOneWidget);
    expect(wire.writes,hasLength(1));
  });
}
