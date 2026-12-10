import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:eduverse_mobile/features/workspace/presentation/workspace_capture.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'workspace_directory_test.dart' show DirectoryAdapter, allowedSchool;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, issued, now;

class _BrowserAuth extends FakeAuth {
  final browser = Completer<TokenSet?>();

  @override
  Future<TokenSet?> signIn() => browser.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test(
    'native protocol sends only command names and requires affirmative acknowledgment',
    () async {
      final requests = <MethodCall>[];
      messenger.setMockMethodCallHandler(workspaceCaptureChannel, (call) async {
        requests.add(call);
        return call.method != 'foregroundReady';
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(workspaceCaptureChannel, null),
      );
      await sendNativeWorkspaceCapture(WorkspaceCaptureCommand.arm);
      await expectLater(
        sendNativeWorkspaceCapture(WorkspaceCaptureCommand.foregroundReady),
        throwsA(isA<WorkspaceCaptureUnavailable>()),
      );
      await sendNativeWorkspaceCapture(WorkspaceCaptureCommand.disarm);
      expect(requests.map((r) => r.method), [
        'arm',
        'foregroundReady',
        'disarm',
      ]);
      expect(requests.every((r) => r.arguments == null), isTrue);
    },
  );

  test(
    'public release waits; old route cannot disarm beneath new owner',
    () async {
      final commands = <WorkspaceCaptureCommand>[];
      final safeFrame = Completer<void>();
      final guard = WorkspaceCaptureCoordinator(
        send: (command) async => commands.add(command),
        safeFrame: () => safeFrame.future,
      );
      addTearDown(guard.dispose);
      guard.didChangeAppLifecycleState(AppLifecycleState.resumed);
      final first = guard.claim();
      await guard.arm(first);
      guard.release(first);
      final another = guard.claim();
      await guard.arm(another);
      safeFrame.complete();
      await Future<void>.delayed(Duration.zero);
      expect(commands, [
        WorkspaceCaptureCommand.arm,
        WorkspaceCaptureCommand.arm,
      ]);
      guard.release(another);
      await Future<void>.delayed(Duration.zero);
      expect(commands.last, WorkspaceCaptureCommand.disarm);
    },
  );

  test(
    'no public deactivation while inactive; release is deferred until resume',
    () async {
      final commands = <WorkspaceCaptureCommand>[];
      final guard = WorkspaceCaptureCoordinator(
        send: (command) async => commands.add(command),
        safeFrame: () async {},
      );
      addTearDown(guard.dispose);
      final owner = guard.claim();
      await guard.arm(owner);
      guard.didChangeAppLifecycleState(AppLifecycleState.inactive);
      guard.release(owner);
      await Future<void>.delayed(Duration.zero);
      expect(commands, [WorkspaceCaptureCommand.arm]);
      guard.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(Duration.zero);
      expect(commands, [
        WorkspaceCaptureCommand.arm,
        WorkspaceCaptureCommand.disarm,
      ]);
    },
  );

  Future<void> mount(
    WidgetTester tester,
    WorkspaceCaptureCoordinator capture,
    WorkspaceSession session,
    SchoolDirectory directory, {
    String location = '/workspace',
  }) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceCaptureProvider.overrideWithValue(capture),
          workspaceProvider.overrideWithValue(
            WorkspaceRuntime(session, directory),
          ),
        ],
        child: EduverseApp(initialLocation: location),
      ),
    );
    await tester.pump();
  }

  testWidgets(
    'public widgets never arm native privacy; private data waits for arm and safe frame',
    (tester) async {
      final arm = Completer<void>();
      final frame = Completer<void>();
      final commands = <WorkspaceCaptureCommand>[];
      final guard = WorkspaceCaptureCoordinator(
        send: (command) {
          commands.add(command);
          return command == WorkspaceCaptureCommand.arm
              ? arm.future
              : Future<void>.value();
        },
        safeFrame: () => frame.future,
      );
      final session = WorkspaceSession(
        FakeAuth(),
        MemoryVault(),
        now: () => now,
      );
      final adapter = DirectoryAdapter((_) => (200, [allowedSchool]));
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))
        ..httpClientAdapter = adapter;
      addTearDown(guard.dispose);
      addTearDown(session.dispose);
      addTearDown(() => dio.close(force: true));
      await session.restore();
      await session.signIn();
      await mount(
        tester,
        guard,
        session,
        SchoolDirectory(dio, session),
        location: '/',
      );
      expect(find.text('Find your school'), findsOneWidget);
      expect(commands, isEmpty);
      await tester.tap(find.text('Private school workspace'));
      await tester.pumpAndSettle();
      expect(find.text('Preparing workspace protection'), findsOneWidget);
      expect(commands, [WorkspaceCaptureCommand.arm]);
      expect(adapter.requests, isEmpty);
      arm.complete();
      await tester.pumpAndSettle();
      expect(find.text('Oak Grove'), findsNothing);
      expect(adapter.requests, isEmpty);
      frame.complete();
      await tester.pumpAndSettle();
      expect(find.text('Oak Grove'), findsOneWidget);
      expect(commands, [
        WorkspaceCaptureCommand.arm,
        WorkspaceCaptureCommand.foregroundReady,
      ]);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Find your school'), findsOneWidget);
      expect(commands.last, WorkspaceCaptureCommand.disarm);
    },
  );

  testWidgets(
    'native failure leaves workspace fail closed and retry can recover',
    (tester) async {
      var failed = true;
      final guard = WorkspaceCaptureCoordinator(
        send: (command) async {
          if (failed && command == WorkspaceCaptureCommand.arm) {
            throw const WorkspaceCaptureUnavailable();
          }
        },
        safeFrame: () async {},
      );
      final session = WorkspaceSession(
        FakeAuth(),
        MemoryVault(),
        now: () => now,
      );
      final adapter = DirectoryAdapter((_) => (200, [allowedSchool]));
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))
        ..httpClientAdapter = adapter;
      addTearDown(guard.dispose);
      addTearDown(session.dispose);
      addTearDown(() => dio.close(force: true));
      await session.restore();
      await session.signIn();
      await mount(tester, guard, session, SchoolDirectory(dio, session));
      await tester.pumpAndSettle();
      expect(
        find.text('Could not protect the private workspace'),
        findsOneWidget,
      );
      expect(find.text('Oak Grove'), findsNothing);
      expect(adapter.requests, isEmpty);
      failed = false;
      await tester.tap(find.text('Retry protection'));
      await tester.pumpAndSettle();
      expect(find.text('Oak Grove'), findsOneWidget);
      expect(adapter.requests, hasLength(1));
    },
  );

  testWidgets(
    'failed native capture can remove a restored session without unlocking',
    (tester) async {
      final restore = Completer<TokenSet>();
      final auth = FakeAuth()
        ..failLogout = true
        ..onRefresh = (_) => restore.future;
      final vault = MemoryVault()
        ..token = 'synthetic-saved-session'
        ..failErase = true;
      final session = WorkspaceSession(auth, vault, now: () => now);
      final commands = <WorkspaceCaptureCommand>[];
      final guard = WorkspaceCaptureCoordinator(
        send: (command) async {
          commands.add(command);
          if (command == WorkspaceCaptureCommand.arm) {
            throw const WorkspaceCaptureUnavailable();
          }
        },
        safeFrame: () async {},
      );
      final adapter = DirectoryAdapter((_) => (200, [allowedSchool]));
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))
        ..httpClientAdapter = adapter;
      addTearDown(guard.dispose);
      addTearDown(session.dispose);
      addTearDown(() => dio.close(force: true));
      final restoring = session.restore();
      await mount(tester, guard, session, SchoolDirectory(dio, session));
      await tester.pumpAndSettle();
      expect(
        find.text('Could not protect the private workspace'),
        findsOneWidget,
      );
      expect(find.text('Sign out'), findsNothing);
      expect(adapter.requests, isEmpty);

      restore.complete(issued('synthetic-capture-failure-account'));
      await restoring;
      await tester.pumpAndSettle();
      expect(find.text('Sign out'), findsOneWidget);
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(session.phase, SessionPhase.eraseFailed);
      expect(vault.token, 'synthetic-saved-session');
      expect(
        find.text('The saved session could not be removed.'),
        findsOneWidget,
      );
      expect(find.text('Retry session removal'), findsOneWidget);
      expect(auth.endSessions, isEmpty);
      expect(adapter.requests, isEmpty);

      vault.failErase = false;
      await tester.tap(find.text('Retry session removal'));
      await tester.pumpAndSettle();
      expect(session.phase, SessionPhase.signedOut);
      expect(vault.token, isNull);
      expect(auth.endSessions, ['logout-id']);
      expect(
        find.textContaining('browser sign-out was not confirmed'),
        findsOneWidget,
      );
      expect(find.text('Sign out'), findsNothing);
      expect(find.text('Retry session removal'), findsNothing);
      expect(find.text('Oak Grove'), findsNothing);
      expect(adapter.requests, isEmpty);
      expect(commands, [WorkspaceCaptureCommand.arm]);
    },
  );

  testWidgets(
    'resume after failed erase reveals only accessible local removal recovery',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final resumedFrame = Completer<void>();
        addTearDown(() {
          if (!resumedFrame.isCompleted) resumedFrame.complete();
        });
        var holdFrame = false;
        final commands = <WorkspaceCaptureCommand>[];
        final guard = WorkspaceCaptureCoordinator(
          send: (command) async => commands.add(command),
          safeFrame: () => holdFrame ? resumedFrame.future : Future<void>.value(),
        );
        final auth = FakeAuth();
        final vault = MemoryVault()..failErase = true;
        final session = WorkspaceSession(auth, vault, now: () => now);
        final adapter = DirectoryAdapter((_) => (200, [allowedSchool]));
        final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))
          ..httpClientAdapter = adapter;
        addTearDown(guard.dispose);
        addTearDown(session.dispose);
        addTearDown(() => dio.close(force: true));
        await session.restore();
        await session.signIn();
        await mount(tester, guard, session, SchoolDirectory(dio, session));
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel(RegExp('Oak Grove')), findsWidgets);
        expect(adapter.requests, hasLength(1));

        final retry = find.bySemanticsLabel(RegExp(r'^Retry removal$'));
        await tester.tap(find.byTooltip('Sign out'));
        await tester.pumpAndSettle();
        expect(session.phase, SessionPhase.eraseFailed);
        expect(retry, findsOneWidget);

        holdFrame = true;
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel(RegExp('Workspace hidden')), findsWidgets);
        expect(retry, findsNothing);
        expect(find.bySemanticsLabel(RegExp('Oak Grove')), findsNothing);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpAndSettle();
        expect(find.text('Preparing workspace protection'), findsOneWidget);
        expect(retry, findsNothing);
        expect(find.bySemanticsLabel(RegExp('Oak Grove')), findsNothing);
        expect(commands, [
          WorkspaceCaptureCommand.arm,
          WorkspaceCaptureCommand.foregroundReady,
          WorkspaceCaptureCommand.arm,
        ]);

        resumedFrame.complete();
        await tester.pumpAndSettle();
        expect(session.phase, SessionPhase.eraseFailed);
        expect(retry, findsOneWidget);
        expect(find.text('Could not remove saved session'), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('Oak Grove')), findsNothing);
        expect(find.text('Sign in'), findsNothing);
        expect(auth.refreshes, isEmpty);
        expect(auth.endSessions, isEmpty);
        expect(adapter.requests, hasLength(1));
        expect(commands, [
          WorkspaceCaptureCommand.arm,
          WorkspaceCaptureCommand.foregroundReady,
          WorkspaceCaptureCommand.arm,
          WorkspaceCaptureCommand.foregroundReady,
        ]);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'browser auth can finish while masked; no disarm or extra token refresh',
    (tester) async {
      final commands = <WorkspaceCaptureCommand>[];
      final guard = WorkspaceCaptureCoordinator(
        send: (command) async => commands.add(command),
        safeFrame: () async {},
      );
      final auth = _BrowserAuth();
      final session = WorkspaceSession(auth, MemoryVault(), now: () => now);
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))
        ..httpClientAdapter = DirectoryAdapter((_) => (200, [allowedSchool]));
      addTearDown(guard.dispose);
      addTearDown(session.dispose);
      addTearDown(() => dio.close(force: true));
      await session.restore();
      await mount(tester, guard, session, SchoolDirectory(dio, session));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign in'));
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(find.text('Workspace hidden'), findsOneWidget);
      auth.browser.complete(
        issued('browser-access', refresh: 'browser-refresh'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Oak Grove'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Oak Grove'), findsOneWidget);
      expect(auth.refreshes, isEmpty);
      expect(commands, [
        WorkspaceCaptureCommand.arm,
        WorkspaceCaptureCommand.foregroundReady,
        WorkspaceCaptureCommand.arm,
        WorkspaceCaptureCommand.foregroundReady,
      ]);
    },
  );
}
