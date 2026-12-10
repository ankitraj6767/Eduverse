import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter/widgets.dart' show SizedBox;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'workspace_directory_test.dart' show DirectoryAdapter, allowedSchool;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

class _DelayedLocalRemoval extends MemoryVault {
  final started = Completer<void>();
  final finish = Completer<void>();

  @override
  Future<void> erase() async {
    started.complete();
    await finish.future;
    await super.erase();
  }
}

class _ExplicitBrowserLogin extends FakeAuth {
  final finish = Completer<TokenSet?>();
  int attempts = 0;

  @override
  Future<TokenSet?> signIn() {
    attempts++;
    return finish.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'no browser hint warns after local removal and until explicit sign-in',
    (tester) async {
      const copy =
          'You are signed out of the app. Browser sign-out was not confirmed. '
          'On a shared device, sign out in the browser too.';
      final gateway = _ExplicitBrowserLogin()
        ..onRefresh = (_) => TokenSet(
          'synthetic-restored-access',
          now.add(const Duration(minutes: 5)),
        );
      final vault = _DelayedLocalRemoval()..token = 'synthetic-saved-session';
      final session = WorkspaceSession(gateway, vault, now: () => now);
      final adapter = DirectoryAdapter((_) => (200, [allowedSchool]));
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
        ..httpClientAdapter = adapter;
      final runtime = WorkspaceRuntime(session, SchoolDirectory(dio, session));
      addTearDown(session.dispose);
      addTearDown(() => dio.close(force: true));
      addTearDown(() {
        if (!vault.finish.isCompleted) vault.finish.complete();
        if (!gateway.finish.isCompleted) gateway.finish.complete(null);
      });

      Future<void> mount() async {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [workspaceProvider.overrideWithValue(runtime)],
            child: const EduverseApp(initialLocation: '/workspace'),
          ),
        );
        await tester.pumpAndSettle();
      }

      await session.restore();
      await mount();
      expect(find.text('Oak Grove'), findsOneWidget);
      expect(find.text(copy), findsNothing);
      final sent = adapter.requests.length;

      await tester.tap(find.byTooltip('Sign out'));
      await tester.pump();
      expect(vault.started.isCompleted, isTrue);
      expect(vault.finish.isCompleted, isFalse);
      expect(vault.token, 'synthetic-saved-session');
      expect(session.phase, SessionPhase.loading);
      expect(find.text('Oak Grove'), findsNothing);
      expect(find.text(copy), findsNothing);
      expect(find.text('Sign in'), findsNothing);
      expect(gateway.endSessions, isEmpty);

      vault.finish.complete();
      await tester.pumpAndSettle();
      expect(vault.token, isNull);
      expect(session.phase, SessionPhase.signedOut);
      expect(gateway.endSessions, isEmpty);
      expect(find.text(copy), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);

      // Only the widget tree is replaced; this is the same session controller,
      // not a cold process restart or persistence test.
      await tester.pumpWidget(const SizedBox.shrink());
      await mount();
      expect(find.text(copy), findsOneWidget);
      expect(find.text('Oak Grove'), findsNothing);
      expect(gateway.attempts, 0);
      expect(adapter.requests, hasLength(sent));

      await tester.tap(find.text('Sign in'));
      await tester.pump();
      expect(gateway.attempts, 1);
      expect(session.phase, SessionPhase.loading);
      expect(find.text(copy), findsNothing);
      expect(gateway.endSessions, isEmpty);
      gateway.finish.complete(null);
      await tester.pumpAndSettle();
      expect(session.phase, SessionPhase.signedOut);
      expect(adapter.requests, hasLength(sent));
    },
  );
}
