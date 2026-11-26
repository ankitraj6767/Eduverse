import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_config.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter/widgets.dart' show EditableText;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show TextFormField;

import 'workspace_directory_test.dart'
    show DirectoryAdapter, allowedSchool, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const code = 'X0123456789abcdefghijklmnopqrstuvwxyzABCDEF';
const redeemPath = '/api/v1/schools/$schoolId/member-invites/redeem';
const membershipPath = '/api/v1/me/schools';

Matcher rejected(InvitationFailureKind kind) =>
    throwsA(isA<InvitationFailure>().having((err) => err.kind, 'kind', kind));

void main() {
  late FakeAuth auth;
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;

  setUp(() {
    auth = FakeAuth();
    session = WorkspaceSession(auth, MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> signIn() async {
    await session.restore();
    await session.signIn();
  }

  Future<void> showPicker(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWithValue(
            WorkspaceRuntime(session, directory),
          ),
        ],
        child: const EduverseApp(initialLocation: '/workspace'),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openForm(WidgetTester tester) async {
    await tester.tap(find.text('Use school invitation'));
    await tester.pumpAndSettle();
  }

  Future<void> fill(WidgetTester tester) async {
    await tester.enterText(
      find.byType(TextFormField).at(0),
      ' ${schoolId.toUpperCase()} ',
    );
    await tester.enterText(find.byType(TextFormField).at(1), ' $code ');
  }

  test(
    'uses minimal OIDC scopes and sends exactly one body-only invitation POST',
    () async {
      expect(WorkspaceConfig.authorizationScopes, ['openid', 'email']);
      final adapter = DirectoryAdapter((_) => (204, null));
      dio.httpClientAdapter = adapter;
      await signIn();
      await directory.redeemInvitation(schoolId, code);
      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.uri.toString(), 'https://api.example.test$redeemPath');
      expect(request.uri.hasQuery, isFalse);
      expect(request.data, {'token': code});
      expect(request.headers['Authorization'], 'Bearer access-initial');
      expect(request.headers['Cache-Control'], 'no-store');
      expect(request.followRedirects, isFalse);
      expect(request.contentType, Headers.jsonContentType);
    },
  );

  test(
    'rejects path and token input and requires an authenticated lease',
    () async {
      final adapter = DirectoryAdapter((_) => (204, null));
      dio.httpClientAdapter = adapter;
      await expectLater(
        directory.redeemInvitation('../schools', code),
        rejected(InvitationFailureKind.invalidInput),
      );
      await expectLater(
        directory.redeemInvitation(schoolId, '$code/'),
        rejected(InvitationFailureKind.invalidInput),
      );
      await expectLater(
        directory.redeemInvitation(schoolId, code),
        rejected(InvitationFailureKind.signInRequired),
      );
      expect(adapter.requests, isEmpty);
    },
  );

  test(
    'sign-in, denial, unavailable and unconfirmed responses never replay the POST',
    () async {
      await signIn();
      for (final (status, expected) in [
        (400, InvitationFailureKind.invalidInput),
        (401, InvitationFailureKind.signInRequired),
        (403, InvitationFailureKind.denied),
        (404, InvitationFailureKind.unavailable),
        (500, InvitationFailureKind.unconfirmed),
        (302, InvitationFailureKind.unconfirmed),
        (200, InvitationFailureKind.unconfirmed),
      ]) {
        final adapter = DirectoryAdapter((_) => (status, {'message': code}));
        dio.httpClientAdapter = adapter;
        try {
          await directory.redeemInvitation(schoolId, code);
          fail('unexpected write success');
        } on InvitationFailure catch (error) {
          expect(error.kind, expected);
          expect(error.toString(), isNot(contains(code)));
        }
        expect(adapter.requests, hasLength(1));
      }
      expect(auth.refreshes, isEmpty);
    },
  );

  test('late 204 cannot attach to a different signed-in session', () async {
    await signIn();
    final posted = Completer<void>();
    final reply = Completer<(int, Object?)>();
    dio.httpClientAdapter = DirectoryAdapter((_) {
      posted.complete();
      return reply.future;
    });
    final result = expectLater(
      directory.redeemInvitation(schoolId, code),
      rejected(InvitationFailureKind.signInRequired),
    );
    await posted.future;
    await session.signOut();
    await session.signIn();
    reply.complete((204, null));
    await result;
  });

  testWidgets('only signed-in members can open the private invitation form', (
    tester,
  ) async {
    dio.httpClientAdapter = DirectoryAdapter((_) => (200, []));
    await session.restore();
    await showPicker(tester);
    expect(find.text('Use school invitation'), findsNothing);
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('No schools assigned'), findsOneWidget);
    await openForm(tester);
    final input = tester.widget<EditableText>(find.byType(EditableText).at(1));
    expect(input.obscureText, isTrue);
    expect(input.autocorrect, isFalse);
    expect(input.enableSuggestions, isFalse);
    expect(input.enableIMEPersonalizedLearning, isFalse);
    expect(find.textContaining('Email address'), findsNothing);
  });

  testWidgets(
    'confirms a successful invitation and refreshes schools; secrets clear on submit',
    (tester) async {
      final sent = Completer<(int, Object?)>();
      bool accepted = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, accepted ? [allowedSchool] : []),
          redeemPath => sent.future,
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      await showPicker(tester);
      await openForm(tester);
      await fill(tester);
      await tester.tap(find.text('Join school'));
      await tester.pump();
      final input = tester.widget<EditableText>(
        find.byType(EditableText).at(1),
      );
      expect(input.controller.text, isEmpty);
      accepted = true;
      sent.complete((204, null));
      await tester.pumpAndSettle();
      expect(find.text('Oak Grove'), findsOneWidget);
      expect(find.textContaining('Invitation accepted.'), findsOneWidget);
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        redeemPath,
        membershipPath,
      ]);
      expect(adapter.requests[1].data, {'token': code});
    },
  );

  testWidgets(
    'drafts clear synchronously on background and do not reappear after resume',
    (tester) async {
      final adapter = DirectoryAdapter((_) => (200, []));
      dio.httpClientAdapter = adapter;
      await signIn();
      await showPicker(tester);
      await openForm(tester);
      await fill(tester);
      final draft = tester
          .widget<EditableText>(find.byType(EditableText).at(1))
          .controller;
      expect(draft.text.trim(), code);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(draft.text, isEmpty);
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      await openForm(tester);
      for (var i = 0; i < 2; i++) {
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText).at(i))
              .controller
              .text,
          isEmpty,
        );
      }
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'leaving a submitted form cancels it and cannot show stale confirmation',
    (tester) async {
      final reply = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == redeemPath ? reply.future : (200, []),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      await showPicker(tester);
      await openForm(tester);
      await fill(tester);
      await tester.tap(find.text('Join school'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      expect(adapter.requests.last.path, redeemPath);
      final cancel = adapter.requests.last.cancelToken!;
      await tester.tap(find.byTooltip('Back'));
      expect(cancel.isCancelled, isTrue);
      await tester.pumpAndSettle();
      reply.complete((204, null));
      await tester.pumpAndSettle();
      expect(find.textContaining('Invitation accepted.'), findsNothing);
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        redeemPath,
        membershipPath,
      ]);
      await openForm(tester);
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).at(1))
            .controller
            .text,
        isEmpty,
      );
    },
  );
}
