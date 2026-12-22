import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleState, Scrollable, TextField;

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _route = '2bf54720-5294-4f96-a046-60d82ae768cb';
const _stop = 'de36c68f-0f21-401c-8f2c-4098df18e89d';
const _grant = '0fd2be53-4114-49f0-9154-39f058c377d0';
const _subject = 'synthetic-known-supervisor';
const _routePath = '/api/v1/schools/$schoolId/transport/routes/$_route';
const _issues = '$_routePath/supervisor-issues';
const _entry = 'Review route supervisor issuance';
const _review = 'Review known supervisor grant';
const _confirm = 'Confirm exact supervisor grant';
const _manage = 'transport.supervisors.manage';
const _ordinary = 'transport.routes.read';
Map<String,Object?> _member(List<String> grants) => {...activeMember,'permissions':grants};

class _Fixture {
  bool manage = true, ordinary = true, revoked = false, loseAfterWrite = false;
  bool badReceipt = false, badReadback = false, lost = false, malformedPlan = false;
  int revision = 4, postStatus = 201;
  Completer<(int, Object?)>? hold;
  Map<String,Object?>? receipt;
  late final adapter = DirectoryAdapter((r) {
    if (r.path == membershipPath) {
      return (200, [_member([if (manage) _manage, if (ordinary) _ordinary])]);
    }
    if (r.path == _routePath) {
      return (200, {
        'route': {'id':_route,'label':'Synthetic route','code':'SCHOOL_BUS',
          'state':'PUBLISHED','revision':revision},
        'stops': [{'id':_stop,'position':1,'label':'Synthetic stop',
          'pickup':'07:30','dropOff':null, if (malformedPlan) 'member':'hidden'}],
      });
    }
    if (r.path == _issues && r.method == 'POST') {
      final raw = r.data;
      final body = raw is String ? jsonDecode(raw) as Map<String,Object?> : raw as Map<String,Object?>;
      expect(body.keys.toSet(), {'operationId','subject','expectedRouteRevision'});
      expect(body['subject'], _subject);
      expect(body['expectedRouteRevision'], revision);
      receipt = {'operationId':body['operationId'],'grantId':_grant,
        'subject':body['subject'],'expectedRouteRevision':body['expectedRouteRevision'],'revoked':false};
      if (loseAfterWrite) manage = false;
      if (lost) return (503, null);
      if (hold != null) return hold!.future;
      return (postStatus, badReceipt ? {...receipt!, 'subject':'wrong'} : receipt);
    }
    if (r.path.startsWith('$_issues/') && receipt != null &&
        r.path == '$_issues/${receipt!['operationId']}') {
      return (200, {...receipt!, 'revoked':revoked, if (badReadback) 'grantId':_stop});
    }
    throw StateError('Unexpected route/member discovery: ${r.path}');
  });
  List<RequestOptions> get posts => adapter.requests.where((r) => r.method == 'POST').toList();
}

void main() {
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late _Fixture fixture;
  final school = SchoolMembership.fromJson(_member([_manage,_ordinary]));

  setUp(() {
    fixture = _Fixture();
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now:() => now);
    dio = Dio(BaseOptions(baseUrl:'https://api.example.test'))..httpClientAdapter = fixture.adapter;
    dio.interceptors.add(InterceptorsWrapper(onResponse:(response, handler) {
      response.headers.set('Cache-Control','no-store');
      handler.next(response);
    }));
    directory = SchoolDirectory(dio, session);
  });

  tearDown(() { dio.close(force:true); session.dispose(); });

  Future<void> login() async { await session.restore(); await session.signIn(); }
  Future<ReviewedTransportIssue> review() => directory.reviewKnownTransportIssue(
      school, _route, _subject, cancel:CancelToken());
  Future<ReviewedTransportIssueOutcome> send(ReviewedTransportIssue value) =>
      directory.issueReviewedTransportSupervisor(school,value,cancel:CancelToken());

  Future<void> open(WidgetTester tester) async {
    await login();
    await tester.pumpWidget(ProviderScope(
      overrides:[workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory))],
      child:const EduverseApp(initialLocation:'/workspace'),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oak Grove'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester,String label,{bool settle=true}) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(target,140,scrollable:find.byType(Scrollable).first);
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  test('explicit exact route review, one 201 and same operation readback, no member discovery', () async {
    await login();
    final value = await review();
    expect(value.reviewedSubject,_subject);
    expect(value.routeRevision,4);
    expect(value.stopCount,1);
    expect(value.stops.single.label,'Synthetic stop');
    expect(fixture.posts,isEmpty);
    expect(fixture.adapter.requests.map((r) => r.path), [membershipPath,_routePath,membershipPath]);
    final expectedOp = value.operationId;
    expect(expectedOp, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
    final before = fixture.adapter.requests.length;
    expect(await send(value),ReviewedTransportIssueOutcome.recorded);
    expect(value.reviewedSubject,isNull);
    expect(fixture.adapter.requests.skip(before).map((r)=>r.path), [
      membershipPath,_routePath,membershipPath,_issues,membershipPath,
      '$_issues/$expectedOp',membershipPath,
    ]);
    expect(fixture.posts,hasLength(1));
    expect(await send(value),ReviewedTransportIssueOutcome.notSent);
    expect(fixture.posts,hasLength(1));
  });

  test('new review denied without both grants and malformed stop or changed revision never POST', () async {
    await login();
    fixture.ordinary = false;
    await expectLater(review(), throwsA(isA<DirectoryFailure>()));
    fixture.ordinary = true;
    fixture.malformedPlan = true;
    await expectLater(review(), throwsA(isA<DirectoryFailure>()));
    fixture.malformedPlan = false;
    final value = await review();
    fixture.revision++;
    expect(await send(value),ReviewedTransportIssueOutcome.notSent);
    expect(fixture.posts,isEmpty);
    expect(value.reviewedSubject,isNull);
  });

  for (final fault in ['lost','200','malformed','wrong-readback','late-revoke']) {
    test('uncertain $fault never permits another POST for route in same account generation', () async {
      await login();
      final value = await review();
      switch (fault) {
        case 'lost': fixture.lost = true;
        case '200': fixture.postStatus = 200;
        case 'malformed': fixture.badReceipt = true;
        case 'wrong-readback': fixture.badReadback = true;
        case 'late-revoke': fixture.loseAfterWrite = true;
      }
      expect(await send(value),ReviewedTransportIssueOutcome.uncertain);
      expect(value.reviewedSubject,isNull);
      expect(fixture.posts,hasLength(1));
      expect(await send(value),ReviewedTransportIssueOutcome.notSent);
      fixture.manage = true;
      fixture.loseAfterWrite = false;
      fixture.badReadback = false;
      await expectLater(review(),throwsA(isA<DirectoryFailure>()));
      // Existing exact known operation recovery remains available; it reads
      // the stored flag only without confirming the historical target.
      final ref = TransportIssueReceiptReference.tryParse(_route,value.operationId)!;
      expect(await directory.exactTransportIssueReceipt(school,ref,cancel:CancelToken()),
          RecordedTransportIssueRevocation.notRecorded);
      expect(fixture.posts,hasLength(1));
    });
  }

  test('201 then terminal revoked readback is recorded history, not new entitlement', () async {
    await login();
    final value = await review();
    fixture.revoked = true;
    expect(await send(value),ReviewedTransportIssueOutcome.recordedRevoked);
    expect(fixture.posts,hasLength(1));
  });

  test('foreground relock after uncertain send preserves opaque route hold', () async {
    await login();
    final value = await review();
    fixture.lost = true;
    expect(await send(value),ReviewedTransportIssueOutcome.uncertain);
    final epoch = session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch,revalidate:false);
    await expectLater(review(),throwsA(isA<DirectoryFailure>()));
    expect(fixture.posts,hasLength(1));
  });

  testWidgets('explicit review then confirmation; uncertainty removes target and any resend button',(tester) async {
    fixture.lost = true;
    await open(tester);
    await tap(tester,_entry);
    final routeField = find.byType(TextField).at(0);
    final subjectField = find.byType(TextField).at(1);
    await tester.ensureVisible(routeField);
    await tester.enterText(routeField,_route);
    await tester.ensureVisible(subjectField);
    await tester.enterText(subjectField,_subject);
    await tap(tester,_review);
    expect(find.text('Account identifier: $_subject'),findsOneWidget);
    expect(fixture.posts,isEmpty);
    await tap(tester,_confirm);
    expect(find.textContaining('The recorded operation could not be confirmed.'),findsOneWidget);
    expect(find.text('Account identifier: $_subject'),findsNothing);
    expect(find.text(_confirm),findsNothing);
    expect(fixture.posts,hasLength(1));
    expect(find.textContaining(fixture.receipt!['operationId'] as String),findsOneWidget);
    expect(tester.takeException(),isNull);
  });

  testWidgets('lock discards pending response and private review; no auto reread or resend',(tester) async {
    fixture.hold = Completer<(int,Object?)>();
    await open(tester);
    await tap(tester,_entry);
    final routeField = find.byType(TextField).at(0);
    final subjectField = find.byType(TextField).at(1);
    await tester.ensureVisible(routeField);
    await tester.enterText(routeField,_route);
    await tester.ensureVisible(subjectField);
    await tester.enterText(subjectField,_subject);
    await tap(tester,_review);
    await tap(tester,_confirm,settle:false);
    for (var i=0;i<40 && fixture.posts.isEmpty;i++) {
      await tester.pump(const Duration(milliseconds:25));
    }
    final pending = fixture.posts.single;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(pending.cancelToken?.isCancelled,isTrue);
    fixture.hold!.complete((201,fixture.receipt));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Account identifier: $_subject'),findsNothing);
    expect(find.textContaining('Exact operation recorded.'),findsNothing);
    expect(fixture.posts,hasLength(1));
    expect(tester.takeException(),isNull);
  });
}
