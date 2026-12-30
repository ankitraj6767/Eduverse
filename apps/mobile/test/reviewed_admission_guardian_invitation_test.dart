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
import 'package:material_ui/material_ui.dart' show Scrollable, TextField;

import 'admissions_cases_test.dart' show membershipPath, casesPath, firstCasePath,
    firstCaseId, historyPath, pipelinePath, pipeline, caseAt, event,
    admissionsMember, enrollmentPath, syntheticStudentId, syntheticStudentNumber;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const _grants = ['admissions.read', 'students.read', 'students.guardians.manage'];
final _school = SchoolMembership.fromJson({...admissionsMember, 'permissions': _grants});
const _path = '/api/v1/schools/$schoolId/students/$syntheticStudentId/guardian-invites';
const _pointPath = '/api/v1/schools/$schoolId/students/$syntheticStudentId/guardians';
const _syntheticLink = {'subject': 'synthetic-linked-guardian', 'verifiedAt': '2026-11-25T10:15:00.123456+05:30'};
const _email = 'SyntheticGuardian@example.test';
const _code = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';
const _headers = {'content-type': ['application/json'], 'cache-control': ['no-store']};
const _other = '4fa13c69-86ba-4d87-b013-5892d5f2162f';
Map<String, Object?> _recorded() => {
  'caseId': firstCaseId, 'studentId': syntheticStudentId, 'studentNumber': syntheticStudentNumber,
  'enrolledAt': '2026-11-25T10:15:00.123456+05:30',
};

class _GuardianWire extends DirectoryAdapter {
  _GuardianWire() : super((_) => (404, null));
  List<String> permissions = [..._grants];
  Map<String, Object?> caseRow = caseAt(1, decided: true, revision: 2);
  Map<String, Object?> enrollment = _recorded();
  bool duplicate = false, revokeAfter = false, changeAfter = false;
  String? raw;
  int status = 201;
  Stream<Uint8List>? heldBody;
  Object? guardianRows = const [_syntheticLink];
  String? pointRaw;
  Map<String,List<String>> pointHeaders = _headers;
  int get linkReads => requests.where((r) => r.path == _pointPath).length;
  int get posts => requests.where((r) => r.method == 'POST').length;

  ResponseBody json(Object? body, {int status = 200}) =>
      ResponseBody.fromString(jsonEncode(body), status, headers: _headers);

  @override
  Future<ResponseBody> fetch(RequestOptions request, Stream<Uint8List>? data,
      Future<void>? cancel) async {
    requests.add(request);
    if (request.path == membershipPath) {
      final record = {...admissionsMember, 'permissions': permissions};
      return json([record, if (duplicate) record]);
    }
    if (request.path == casesPath) {
      return json([caseRow]);
    }
    if (request.path == firstCasePath) {
      return json(caseRow);
    }
    if (request.path == historyPath) {
      return json([event(0), event(1), event(2)]);
    }
    if (request.path == pipelinePath) {
      return json(pipeline);
    }
    if (request.path == enrollmentPath) {
      return json(enrollment);
    }
    if (request.path == _pointPath) {
      expect(request.method, 'GET');
      expect(request.data, isNull);
      expect(request.queryParameters, {'limit': 1});
      expect(request.followRedirects, isFalse);
      expect(request.headers['Cache-Control'], 'no-store');
      expect(request.headers['Authorization'], 'Bearer access-initial');
      if (revokeAfter) {
        permissions = ['admissions.read', 'students.read'];
      }
      if (changeAfter) {
        enrollment = {...enrollment, 'studentId': _other};
      }
      if (heldBody case final stream?) {
        return ResponseBody(stream, 200, headers: pointHeaders);
      }
      return ResponseBody.fromString(pointRaw ?? jsonEncode(guardianRows), 200, headers: pointHeaders);
    }
    expect(request.path, _path);
    expect(request.method, 'POST');
    expect(request.data, {'email': _email});
    expect(request.queryParameters, isEmpty);
    expect(request.followRedirects, isFalse);
    expect(request.headers['Cache-Control'], 'no-store');
    expect(request.headers['Authorization'], 'Bearer access-initial');
    if (revokeAfter) {
      permissions = ['admissions.read', 'students.read'];
    }
    if (changeAfter) {
      enrollment = {...enrollment, 'studentId': _other};
    }
    if (heldBody case final stream?) {
      return ResponseBody(stream, status, headers: _headers);
    }
    return ResponseBody.fromString(raw ?? jsonEncode({
      'id': '11111111-1111-4111-8111-111111111111',
      'expiresAt': DateTime.now().toUtc().add(const Duration(hours: 1)).toIso8601String(),
      'token': _code,
    }), status, headers: _headers);
  }
}

void main() {
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late _GuardianWire wire;
  late FakeAuth auth;
  late DateTime clock;
  setUp(() {
    clock = now;
    auth = FakeAuth();
    session = WorkspaceSession(auth, MemoryVault(), now: () => clock);
    wire = _GuardianWire();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))..httpClientAdapter = wire;
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });
  Future<void> login() async {
    await session.restore();
    await session.signIn();
  }
  Future<ConfirmedAdmissionEnrollment> enrolled() async {
    final selected = (await directory.admissionCases(_school)).cases.single;
    return directory.checkExactRecordedEnrollment(_school, selected.link, cancel: CancelToken());
  }
  Future<ReviewedAdmissionGuardianInvitation> open(ConfirmedAdmissionEnrollment receipt) async =>
    directory.openAdmissionGuardianInvitation(_school, receipt, await session.access(), lifetime: CancelToken());
  Future<MemberInvitationOutcome> send(ConfirmedAdmissionEnrollment receipt, ReviewedAdmissionGuardianInvitation review,
      CancelToken caller, {bool confirmed = true}) =>
    directory.confirmAdmissionGuardianInvitation(_school, receipt, review, confirmed: confirmed, cancel: caller);

  const proof = [membershipPath, firstCasePath, enrollmentPath, firstCasePath, membershipPath];

  test('exact case and immutable enrollment reproof gates one private guardian invitation', () async {
    await login();
    final receipt = await enrolled();
    wire.requests.clear();
    final review = await open(receipt);
    expect(wire.requests.map((r) => r.path), proof);
    expect(review.invitationCode, isNull);
    expect(review.reviewEmail('SyntheticGuardian@EXAMPLE.TEST'), isTrue);
    expect(review.reviewedEmail, _email);
    final caller = CancelToken();
    expect(await send(receipt, review, caller, confirmed: false), MemberInvitationOutcome.notSent);
    expect(wire.posts, 0);
    expect(await send(receipt, review, caller), MemberInvitationOutcome.issued);
    expect(wire.requests.map((r) => r.path), [...proof, ...proof, _path, ...proof]);
    expect(wire.requests.every((r) => r.headers['Authorization'] == 'Bearer access-initial'), isTrue);
    expect(review.invitationCode, _code);
    expect(review.reviewedEmail, isNull);
    expect(await send(receipt, review, caller), MemberInvitationOutcome.notSent);
    review.forget();
    expect(review.invitationCode, isNull);
    final reopened = await open(receipt);
    expect(reopened.reviewEmail(_email), isTrue);
    expect(await send(receipt, reopened, caller), MemberInvitationOutcome.uncertain);
    expect(wire.posts, 1);
    expect(caller.isCancelled, isFalse);
  });

  for (final change in ['grant', 'duplicate', 'case', 'student', 'instant']) {
    test('changed $change before dispatch prevents any invitation', () async {
      await login();
      final receipt = await enrolled();
      final review = await open(receipt);
      expect(review.reviewEmail(_email), isTrue);
      switch (change) {
        case 'grant':
          wire.permissions = ['admissions.read', 'students.read'];
        case 'duplicate':
          wire.duplicate = true;
        case 'case':
          wire.caseRow = {...wire.caseRow, 'revision': 3};
        case 'student':
          wire.enrollment = {...wire.enrollment, 'studentId': _other};
        case 'instant':
          wire.enrollment = {...wire.enrollment, 'enrolledAt':'2026-11-25T10:16:00+05:30'};
      }
      expect(await send(receipt, review, CancelToken()), MemberInvitationOutcome.notSent);
      expect(wire.posts, 0);
      expect(review.invitationCode, isNull);
    });
  }

  for (final variant in ['late grant', 'late enrollment', 'duplicate receipt', 'status',
      'expired receipt', 'just-expired receipt', 'excess lifetime']) {
    test('$variant never exposes code or resends', () async {
      await login();
      final receipt = await enrolled();
      final review = await open(receipt);
      expect(review.reviewEmail(_email), isTrue);
      switch (variant) {
        case 'late grant':
          wire.revokeAfter = true;
        case 'late enrollment':
          wire.changeAfter = true;
        case 'duplicate receipt':
          wire.raw = '{"id":"11111111-1111-4111-8111-111111111111","expiresAt":"2099-01-01T00:00:00Z","token":"$_code","token":"$_code"}';
        case 'status':
          wire.status = 200;
        default:
          wire.raw = jsonEncode({
            'id': '11111111-1111-4111-8111-111111111111',
            'token': _code,
            'expiresAt': DateTime.now().toUtc().add(
              variant == 'expired receipt' ? const Duration(minutes: -1) :
              variant == 'just-expired receipt' ? const Duration(microseconds: -1) :
              const Duration(hours: 24, minutes: 6)).toIso8601String(),
          });
      }
      expect(await send(receipt, review, CancelToken()), MemberInvitationOutcome.uncertain);
      expect(review.invitationCode, isNull);
      expect(await send(receipt, review, CancelToken()), MemberInvitationOutcome.notSent);
      expect(wire.posts, 1);
    });
  }

  for (final rotate in [false, true]) {
    test('held private receipt detaches on raw lock or bearer reuse: $rotate', () async {
      await login();
      final receipt = await enrolled();
      final review = await open(receipt);
      expect(review.reviewEmail(_email), isTrue);
      final listening = Completer<void>(), detached = Completer<void>();
      final body = StreamController<Uint8List>(onListen: () {
        listening.complete();
      }, onCancel: () { if (!detached.isCompleted) detached.complete(); });
      wire.heldBody = body.stream;
      final caller = CancelToken();
      final pending = send(receipt, review, caller);
      await listening.future;
      body.add(Uint8List.fromList(utf8.encode('{"id":"11111111-1111-4111-8111-111111111111",')));
      await Future<void>.delayed(Duration.zero);
      if (rotate) {
        auth.onRefresh = (_) => issued('intermediate');
        final intermediate = await session.access(rejected: await session.access());
        auth.onRefresh = (_) => issued('access-initial');
        await session.access(rejected: intermediate);
      } else {
        final epoch = session.suspendProtectedReads();
        await session.resumeProtectedReads(epoch, revalidate: false);
      }
      expect(await pending, MemberInvitationOutcome.uncertain);
      await detached.future;
      expect(review.invitationCode, isNull);
      expect(caller.isCancelled, isFalse);
      body.add(Uint8List.fromList(utf8.encode('"expiresAt":"2099-01-01T00:00:00Z","token":"$_code"}')));
      await body.close();
      expect(await send(receipt, review, caller), MemberInvitationOutcome.notSent);
      expect(wire.posts, 1);
    });
  }

  testWidgets('enrolled case offers explicit review, one private code and observed bearer-expiry scrub', (tester) async {
    await login();
    await tester.pumpWidget(ProviderScope(
      overrides: [workspaceProvider.overrideWithValue(WorkspaceRuntime(session, directory))],
      child: const EduverseApp(initialLocation: '/workspace')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(admissionsMember['displayName']! as String));
    await tester.pumpAndSettle();
    Future<void> press(String label, {Finder? within}) async {
      final text = find.text(label);
      final target = within == null ? text : find.descendant(of: within, matching: text);
      // Resolve the actual widget before asking whether it is hit testable.
      // The enrolled-case pane is embedded in a longer ListView; editing the
      // email can move the viewport and the next button may be offscreen.
      if (target.evaluate().isEmpty) {
        await tester.scrollUntilVisible(target, 120,
          scrollable: find.byType(Scrollable).first);
      }
      expect(target, findsOneWidget);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      expect(target.hitTestable(), findsOneWidget);
      await tester.tap(target.hitTestable());
      await tester.pumpAndSettle();
    }
    await press('Admissions cases');
    await press('Synthetic applicant 1');
    expect(find.text('Review guardian invitation for this enrolled learner'), findsNothing);
    await press('Check recorded enrollment');
    expect(wire.posts, 0);
    final pane = find.byWidgetPredicate((widget) =>
      widget.runtimeType.toString() == '_ReviewedAdmissionGuardianInvitationView');
    expect(pane, findsOneWidget);
    final beforeOpen = wire.requests.length;
    await press('Review guardian invitation for this enrolled learner', within: pane);
    expect(wire.requests.skip(beforeOpen).map((r) => r.path), proof);
    final field = find.descendant(of: pane, matching: find.byType(TextField));
    expect(field, findsOneWidget);
    expect(tester.widget<TextField>(field).decoration?.labelText,
      'Recipient verified-account email');
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    expect(field.hitTestable(), findsOneWidget);
    await tester.enterText(field.hitTestable(), _email);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller?.text, _email);
    await press('Review exact recipient', within: pane);
    expect(find.descendant(of: pane, matching: find.text('Reviewed recipient: $_email')),
      findsOneWidget);
    expect(find.text(_code), findsNothing);
    expect(wire.posts, 0);
    expect(wire.requests.skip(beforeOpen).map((r) => r.path), proof);
    await press('I independently checked the guardian and exact account email and understand that this creates one invitation',
      within: pane);
    expect(wire.posts, 0);
    await press('Confirm one guardian invitation', within: pane);
    final privateCode = find.descendant(of: pane, matching: find.text(_code));
    expect(privateCode, findsOneWidget);
    await tester.ensureVisible(privateCode);
    await tester.pumpAndSettle();
    expect(privateCode.hitTestable(), findsOneWidget);
    expect(wire.posts, 1);
    expect(wire.requests.skip(beforeOpen).map((r) => r.path), [...proof, ...proof, _path, ...proof]);
    final before = wire.requests.length;
    clock = now.add(const Duration(minutes: 6));
    tester.element(pane).markNeedsBuild();
    await tester.pump();
    expect(find.text(_code), findsNothing);
    clock = now;
    await tester.pump();
    expect(find.text(_code), findsNothing);
    expect(find.descendant(of: pane, matching: find.byType(TextField)), findsNothing);
    expect(find.descendant(of: pane, matching: find.text('Confirm one guardian invitation')), findsNothing);
    expect(wire.posts, 1);
    expect(wire.requests.length, before);
    expect(tester.takeException(), isNull);
  });
  Future<RecordedEnrollmentGuardianLinkState> observe(ConfirmedAdmissionEnrollment receipt, CancelToken cancel) async =>
    directory.observeRecordedEnrollmentGuardianLink(_school, receipt, await session.access(), cancel: cancel);

  test('one exact recorded enrollment link observation discards identities and gives neutral status', () async {
    await login();
    final receipt = await enrolled();
    wire.requests.clear();
    expect(await observe(receipt, CancelToken()), RecordedEnrollmentGuardianLinkState.activeLinkObserved);
    expect(wire.requests.map((r) => r.path), [...proof, _pointPath, ...proof]);
    expect(wire.linkReads, 1);
    expect(wire.posts, 0);
    wire.guardianRows = const [];
    wire.requests.clear();
    expect(await observe(receipt, CancelToken()), RecordedEnrollmentGuardianLinkState.noActiveLinkObserved);
    expect(wire.requests.map((r) => r.path), [...proof, _pointPath, ...proof]);
    expect(wire.linkReads, 1);
    expect(wire.posts, 0);
  });

  for (final fault in ['extra row', 'unknown key', 'missing timestamp', 'bad timestamp', 'blank subject', 'duplicate key',
      'cache', 'partial']) {
    test('recorded enrollment guardian observation refuses $fault without replay', () async {
      await login();
      final receipt = await enrolled();
      wire.requests.clear();
      switch (fault) {
        case 'extra row':
          wire.guardianRows = const [_syntheticLink, _syntheticLink];
        case 'unknown key':
          wire.guardianRows = [{..._syntheticLink, 'email': _email}];
        case 'missing timestamp':
          wire.guardianRows = [{'subject': 'synthetic-linked-guardian'}];
        case 'bad timestamp':
          wire.guardianRows = [{..._syntheticLink, 'verifiedAt': '2026-02-31T10:15:00Z'}];
        case 'blank subject':
          wire.guardianRows = [{..._syntheticLink, 'subject': ' '}];
        case 'duplicate key':
          wire.pointRaw = '[{"subject":"synthetic-linked-guardian","subject":"synthetic-other","verifiedAt":"2026-11-25T10:15:00Z"}]';
        case 'cache':
          wire.pointHeaders = {'content-type': ['application/json'], 'cache-control': ['public']};
        case 'partial':
          wire.pointHeaders = {..._headers, 'content-range': ['bytes 0-3/8']};
      }
      await expectLater(observe(receipt, CancelToken()), throwsA(anything));
      expect(wire.linkReads, 1);
      expect(wire.posts, 0);
    });
  }

  for (final loss in ['grant before', 'enrollment before', 'grant after', 'enrollment after']) {
    test('guardian link observation withholds evidence when $loss is no longer current', () async {
      await login();
      final receipt = await enrolled();
      wire.requests.clear();
      switch (loss) {
        case 'grant before':
          wire.permissions = ['admissions.read', 'students.read'];
        case 'enrollment before':
          wire.enrollment = {...wire.enrollment, 'studentId': _other};
        case 'grant after':
          wire.revokeAfter = true;
        case 'enrollment after':
          wire.changeAfter = true;
      }
      await expectLater(observe(receipt, CancelToken()), throwsA(anything));
      expect(wire.linkReads, loss.endsWith('before') ? 0 : 1);
      expect(wire.posts, 0);
    });
  }

  test('held guardian link prefix detaches on relock and no observation returns', () async {
    await login();
    final receipt = await enrolled();
    wire.requests.clear();
    final listening = Completer<void>(), detached = Completer<void>(), prefix = Completer<void>();
    var delivered = 0;
    final stream = StreamController<Uint8List>.broadcast(
      onListen: () { if (!listening.isCompleted) { listening.complete(); } },
      onCancel: () { if (!detached.isCompleted) { detached.complete(); } });
    wire.heldBody = stream.stream.map((bytes) {
      delivered++;
      if (!prefix.isCompleted) {
        prefix.complete();
      }
      return bytes;
    });
    final caller = CancelToken();
    final pending = observe(receipt, caller);
    final failed = expectLater(pending, throwsA(anything));
    try {
      await listening.future.timeout(const Duration(seconds: 2));
      stream.add(Uint8List.fromList('[{"subject":"synthetic-linked-guardian",'.codeUnits));
      await prefix.future.timeout(const Duration(seconds: 2));
      expect(delivered, 1);
      session.suspendProtectedReads();
      await failed.timeout(const Duration(seconds: 2));
      await detached.future.timeout(const Duration(seconds: 2));
      expect(stream.hasListener, isFalse);
      expect(caller.isCancelled, isFalse);
      stream.add(Uint8List.fromList('"verifiedAt":"2026-11-25T10:15:00Z"}]'.codeUnits));
      await Future<void>.delayed(Duration.zero);
      expect(delivered, 1);
      await expectLater(pending, throwsA(anything));
      expect(wire.linkReads, 1);
      expect(wire.posts, 0);
    } finally {
      await stream.close().timeout(const Duration(seconds: 2));
    }
  });

  testWidgets('recorded enrollment shows neutral link observation only after explicit check and scrubs on expiry', (tester) async {
    await login();
    await tester.pumpWidget(ProviderScope(
      overrides: [workspaceProvider.overrideWithValue(WorkspaceRuntime(session, directory))],
      child: const EduverseApp(initialLocation: '/workspace')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(admissionsMember['displayName']! as String));
    await tester.pumpAndSettle();
    Future<void> press(String label) async {
      final target = find.text(label);
      if (target.evaluate().isEmpty) {
        await tester.scrollUntilVisible(target, 120, scrollable: find.byType(Scrollable).first);
      }
      expect(target, findsOneWidget);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target.hitTestable());
      await tester.pumpAndSettle();
    }
    await press('Admissions cases');
    await press('Synthetic applicant 1');
    expect(find.text('Check active guardian link for this enrollment'), findsNothing);
    await press('Check recorded enrollment');
    final pane = find.byWidgetPredicate((widget) =>
      widget.runtimeType.toString() == '_RecordedEnrollmentGuardianObservation');
    expect(pane, findsOneWidget);
    expect(wire.linkReads, 0);
    await press('Check active guardian link for this enrollment');
    expect(find.text('At least one active guardian link was observed.'), findsOneWidget);
    expect(find.text(_syntheticLink['subject']!), findsNothing);
    expect(find.text(_syntheticLink['verifiedAt']!), findsNothing);
    expect(wire.linkReads, 1);
    expect(wire.posts, 0);
    clock = now.add(const Duration(minutes: 6));
    tester.element(pane).markNeedsBuild();
    await tester.pump();
    expect(find.text('At least one active guardian link was observed.'), findsNothing);
    clock = now;
    await tester.pump();
    expect(find.text('At least one active guardian link was observed.'), findsNothing);
    expect(wire.linkReads, 1);
    expect(wire.posts, 0);
    expect(tester.takeException(), isNull);
  });

}
