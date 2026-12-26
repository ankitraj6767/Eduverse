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

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _grant = 'schools.roles.manage';
const _path = '/api/v1/schools/$schoolId/member-invites';
const _code = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';
const _email = 'Recipient@example.test';
final _school = SchoolMembership.fromJson({...activeMember, 'permissions': [_grant]});
const _headers = {'content-type': ['application/json'], 'cache-control': ['no-store']};

class _Wire extends DirectoryAdapter {
  _Wire() : super((_) => (404, null));
  bool grant = true, revokeAfter = false, duplicateMembership = false, duplicateAfter = false;
  String? raw;
  bool unavailable = false;
  int status = 201;
  Map<String, List<String>> headers = _headers;
  Completer<void>? hold;
  Stream<Uint8List>? heldBody;
  int get posts => requests.where((r) => r.method == 'POST').length;

  @override
  Future<ResponseBody> fetch(RequestOptions request, Stream<Uint8List>? data,
      Future<void>? cancel) async {
    requests.add(request);
    expect(request.followRedirects, isFalse);
    expect(request.queryParameters, isEmpty);
    if (request.path == membershipPath) {
      if (unavailable) {
        throw DioException(requestOptions: request, error: 'synthetic private request failure');
      }
      final record = {...activeMember, 'permissions': [if (grant) _grant]};
      final encoded = jsonEncode([record]);
      return ResponseBody.fromString(duplicateMembership
        ? encoded.replaceFirst('"permissions":', '"permissions":[],"permissions":') : encoded,
        200, headers: _headers);
    }
    expect(request.path, _path);
    expect(request.method, 'POST');
    expect(request.data, {'email': _email});
    expect(request.headers['Authorization'], 'Bearer access-initial');
    expect(request.headers['Cache-Control'], 'no-store');
    await hold?.future;
    if (revokeAfter) {
      grant = false;
    }
    if (duplicateAfter) {
      duplicateMembership = true;
    }
    if (heldBody case final stream?) {
      return ResponseBody(stream, status, headers: headers);
    }
    return ResponseBody.fromString(raw ?? jsonEncode({
      'id': '11111111-1111-4111-8111-111111111111',
      'expiresAt': DateTime.now().toUtc().add(const Duration(hours: 1)).toIso8601String(),
      'token': _code,
    }), status, headers: headers);
  }
}

void main() {
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late _Wire wire;
  late DateTime clock;

  setUp(() {
    clock = now;
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => clock);
    wire = _Wire();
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
  Future<ReviewedMemberInvitation> open(CancelToken lifetime) async =>
    directory.openMemberInvitation(_school, await session.access(), lifetime: lifetime);
  Future<MemberInvitationOutcome> send(ReviewedMemberInvitation review, CancelToken cancel) =>
    directory.confirmMemberInvitation(_school, review, confirmed: true, cancel: cancel);

  test('exact literal authority and one reviewed recipient, private code only after fresh reproof', () async {
    await login();
    final lifetime = CancelToken(), caller = CancelToken();
    final review = await open(lifetime);
    expect(review.invitationCode, isNull);
    expect(review.reviewEmail('invalid'), isFalse);
    expect(review.reviewEmail('Recipient@EXAMPLE.TEST'), isTrue);
    expect(review.reviewedEmail, _email);
    expect(await directory.confirmMemberInvitation(_school, review, confirmed: false, cancel: caller),
      MemberInvitationOutcome.notSent);
    expect(wire.posts, 0);
    expect(await send(review, caller), MemberInvitationOutcome.issued);
    expect(wire.requests.map((r) => r.path), [membershipPath, membershipPath, _path, membershipPath]);
    expect(review.invitationCode, _code);
    expect(review.reviewedEmail, isNull);
    expect(await send(review, caller), MemberInvitationOutcome.notSent);
    review.forget();
    expect(review.invitationCode, isNull);
    expect(review.codeExpiresAt, isNull);
    final next = await open(CancelToken());
    expect(next.reviewEmail(_email), isTrue);
    expect(await send(next, caller), MemberInvitationOutcome.uncertain);
    expect(wire.posts, 1);
    expect(caller.isCancelled, isFalse);
  });

  test('duplicate membership before dispatch or literal grant loss denies without issuance', () async {
    await login();
    wire.duplicateMembership = true;
    await expectLater(open(CancelToken()), throwsA(isA<DirectoryFailure>()));
    wire.duplicateMembership = false;
    final review = await open(CancelToken());
    expect(review.reviewEmail(_email), isTrue);
    wire.grant = false;
    expect(await send(review, CancelToken()), MemberInvitationOutcome.notSent);
    expect(wire.posts, 0);
    expect(review.invitationCode, isNull);
  });

  for (final variant in ['duplicate receipt', 'wrong status', 'missing cache', 'late revoke', 'late duplicate membership',
      'wrong UUID version', 'wrong UUID variant', 'noncanonical token final bits', 'expired receipt', 'excess lifetime']) {
    test('$variant cannot return code or resend', () async {
      await login();
      final review = await open(CancelToken());
      expect(review.reviewEmail(_email), isTrue);
      switch (variant) {
        case 'duplicate receipt':
          wire.raw = '{"id":"11111111-1111-4111-8111-111111111111","expiresAt":"2099-01-01T00:00:00Z","token":"$_code","token":"$_code"}';
        case 'wrong status':
          wire.status = 200;
        case 'missing cache':
          wire.headers = {'content-type': ['application/json']};
        case 'late revoke':
          wire.revokeAfter = true;
        case 'late duplicate membership':
          wire.duplicateAfter = true;
        default:
          wire.raw = jsonEncode({
            'id': variant == 'wrong UUID version' ? '11111111-1111-1111-8111-111111111111' :
              variant == 'wrong UUID variant' ? '11111111-1111-4111-7111-111111111111' :
              '11111111-1111-4111-8111-111111111111',
            'token': variant == 'noncanonical token final bits' ? '${_code.substring(0, 42)}B' : _code,
            'expiresAt': DateTime.now().toUtc().add(variant == 'expired receipt' ?
              const Duration(minutes: -1) : variant == 'excess lifetime' ?
              const Duration(hours: 24, minutes: 6) : const Duration(hours: 1)).toIso8601String(),
          });
      }
      expect(await send(review, CancelToken()), MemberInvitationOutcome.uncertain);
      expect(review.invitationCode, isNull);
      expect(await send(review, CancelToken()), MemberInvitationOutcome.notSent);
      expect(wire.posts, 1);
    });
  }

  test('opening transport failure has no raw exception or private request metadata', () async {
    await login();
    wire.unavailable = true;
    await expectLater(open(CancelToken()), throwsA(isA<DirectoryFailure>()));
    expect(wire.posts, 0);
  });

  test('lifetime cancel synchronously retires issued code before callback microtask', () async {
    await login();
    final lifetime = CancelToken(), caller = CancelToken();
    final review = await open(lifetime);
    expect(review.reviewEmail(_email), isTrue);
    expect(await send(review, caller), MemberInvitationOutcome.issued);
    expect(review.invitationCode, _code);
    lifetime.cancel();
    // No await between cancellation and these owner getters.
    expect(review.invitationCode, isNull);
    expect(review.codeExpiresAt, isNull);
    expect(review.reviewedEmail, isNull);
    expect(review.isCurrent, isFalse);
    expect(caller.isCancelled, isFalse);
    expect(wire.posts, 1);
  });

  test('same account bearer refresh immediately erases issued code and reviewed address', () async {
    await login();
    final lease = await session.access();
    final review = await directory.openMemberInvitation(_school, lease, lifetime: CancelToken());
    expect(review.reviewEmail(_email), isTrue);
    expect(await send(review, CancelToken()), MemberInvitationOutcome.issued);
    expect(review.invitationCode, _code);
    await session.access(rejected: lease);
    expect(review.invitationCode, isNull);
    expect(review.codeExpiresAt, isNull);
    expect(review.reviewedEmail, isNull);
    expect(wire.posts, 1);
  });

  for (final rawSuspend in [true, false]) {
    test('silent post-header cancellation detaches owned reader, raw=$rawSuspend', () async {
    await login();
    final lifetime = CancelToken(), caller = CancelToken();
    final review = await open(lifetime);
    expect(review.reviewEmail(_email), isTrue);
    final listening = Completer<void>(), detached = Completer<void>();
    final stream = StreamController<Uint8List>(
      onListen: () => listening.complete(), onCancel: () => detached.complete());
    wire.heldBody = stream.stream;
    final pending = send(review, caller);
    await listening.future;
    stream.add(Uint8List.fromList(utf8.encode('{"token":"')));
    if (rawSuspend) {
      session.suspendProtectedReads();
    } else {
      lifetime.cancel();
      // The review is immediately inaccessible, even before its callback.
      expect(review.isCurrent, isFalse);
      expect(review.invitationCode, isNull);
    }
    await detached.future;
    expect(await pending, MemberInvitationOutcome.uncertain);
    expect(review.invitationCode, isNull);
    expect(caller.isCancelled, isFalse);
    expect(wire.posts, 1);
    await stream.close();
    });
  }

  testWidgets('actual reviewed pane shows code only after confirmation and scrubs observed expiry', (tester) async {
    await login();
    await tester.pumpWidget(ProviderScope(
      overrides: [workspaceProvider.overrideWithValue(WorkspaceRuntime(session, directory))],
      child: const EduverseApp(initialLocation: '/workspace')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(activeMember['displayName']! as String));
    await tester.pumpAndSettle();
    Future<void> press(String label) async {
      final target = find.text(label).hitTestable();
      await tester.scrollUntilVisible(target, 120, scrollable: find.byType(Scrollable).first);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    await press('Delegable school permissions');
    await press('Review new member invitation');
    await tester.enterText(find.byType(TextField), _email);
    await press('Review exact recipient');
    expect(find.text('Reviewed recipient: $_email'), findsOneWidget);
    expect(find.text(_code), findsNothing);
    expect(wire.posts, 0);
    await press('I checked the exact email and understand that this creates one invitation');
    await press('Confirm one invitation');
    expect(find.text(_code), findsOneWidget);
    expect(wire.posts, 1);
    final before = wire.requests.length;
    clock = now.add(const Duration(minutes: 6));
    final pane = find.byWidgetPredicate((widget) =>
      widget.runtimeType.toString() == '_ReviewedMemberInvitationView');
    tester.element(pane).markNeedsBuild();
    await tester.pump();
    expect(find.text(_code), findsNothing);
    clock = now;
    await tester.pump();
    expect(find.text(_code), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(wire.requests.length, before);
    expect(tester.takeException(), isNull);
  });
}
