import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'workspace_directory_test.dart'
    show DirectoryAdapter, allowedSchool, failure, student;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, issued, now;

class _BrowserAuth extends FakeAuth {
  final browser = Completer<TokenSet?>();

  @override
  Future<TokenSet?> signIn() => browser.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Dio dio;
  late WorkspaceSession session;
  late FakeAuth auth;
  late MemoryVault vault;
  late SchoolDirectory directory;

  void init(FakeAuth gateway) {
    auth = gateway;
    vault = MemoryVault();
    session = WorkspaceSession(auth, vault, now: () => now);
    directory = SchoolDirectory(dio, session);
  }

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    init(FakeAuth());
  });

  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> signIn() async {
    await session.restore();
    await session.signIn();
  }

  Future<void> mount(WidgetTester tester) async {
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

  Future<void> hide(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'), findsOneWidget);
  }

  test(
    'in-flight responses and old leases cannot survive a lifecycle epoch',
    () async {
      await signIn();
      final oldLease = await session.access();
      final reply = Completer<(int, Object?)>();
      final started = Completer<void>();
      dio.httpClientAdapter = DirectoryAdapter((_) {
        started.complete();
        return reply.future;
      });
      final outcome = expectLater(
        directory.memberships(),
        failure(DirectoryFailureKind.signInRequired),
      );
      await started.future;

      final epoch = session.suspendProtectedReads();
      expect(session.isCurrent(oldLease), isFalse);
      await expectLater(session.access(), throwsA(isA<NoWorkspaceSession>()));
      await session.resumeProtectedReads(epoch, revalidate: true);
      expect(session.isCurrent(oldLease), isFalse);
      expect((await session.access()).token, 'access-refresh');

      reply.complete((200, [allowedSchool]));
      await outcome;
    },
  );

  test(
    'late revalidation cannot unblock newer suspension or resurrect failed refresh',
    () async {
      await signIn();
      final pending = Completer<TokenSet>();
      auth.onRefresh = (_) => pending.future;
      final oldEpoch = session.suspendProtectedReads();
      final old = expectLater(
        session.resumeProtectedReads(oldEpoch, revalidate: true),
        throwsA(isA<NoWorkspaceSession>()),
      );
      final epoch = session.suspendProtectedReads();
      pending.complete(issued('stale-access'));
      await old;
      expect(session.protectedReadsSuspended, isTrue);
      auth.onRefresh = (_) => throw StateError('refresh refused');
      await expectLater(
        session.resumeProtectedReads(epoch, revalidate: true),
        throwsStateError,
      );
      expect(session.protectedReadsSuspended, isTrue);
      await expectLater(session.access(), throwsA(isA<NoWorkspaceSession>()));
    },
  );

  testWidgets(
    'masks student data and verifies memberships anew after fresh credentials',
    (tester) async {
      final sessionReply = Completer<TokenSet>();
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == '/api/v1/me/schools'
            ? (200, revoked ? [] : [allowedSchool])
            : (200, [student]),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      await mount(tester);
      await tester.tap(find.text('Oak Grove'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Student directory'));
      await tester.pumpAndSettle();
      expect(find.text('Example Student'), findsOneWidget);

      await hide(tester);
      expect(find.text('Example Student'), findsNothing);
      revoked = true;
      auth.onRefresh = (_) => sessionReply.future;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Verifying current access'), findsOneWidget);
      expect(find.text('Example Student'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path == '/api/v1/me/schools'),
        hasLength(3), // Initial discovery and both Directory grant checks.
      );
      sessionReply.complete(issued('access-new-foreground'));
      await tester.pumpAndSettle();
      expect(find.text('No schools assigned'), findsOneWidget);
      expect(find.text('Oak Grove'), findsNothing);
      expect(find.text('Example Student'), findsNothing);
      expect(
        adapter.requests.last.headers['Authorization'],
        'Bearer access-new-foreground',
      );
    },
  );

  testWidgets('a browser login can finish while hidden without extra refresh', (
    tester,
  ) async {
    session.dispose();
    final browser = _BrowserAuth();
    init(browser);
    dio.httpClientAdapter = DirectoryAdapter((_) => (200, [allowedSchool]));
    await session.restore();
    await mount(tester);
    await tester.tap(find.text('Sign in'));
    await tester.pump();
    await hide(tester);
    browser.browser.complete(
      issued('browser-access', refresh: 'browser-refresh'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'), findsOneWidget);
    expect(find.text('Oak Grove'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Oak Grove'), findsOneWidget);
    expect(browser.refreshes, isEmpty);
  });

  testWidgets('refresh failure remains hidden and retry remains available', (
    tester,
  ) async {
    dio.httpClientAdapter = DirectoryAdapter((_) => (200, [allowedSchool]));
    await signIn();
    await mount(tester);
    expect(find.text('Oak Grove'), findsOneWidget);
    auth.onRefresh = (_) => throw StateError('expired');
    await hide(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Could not verify current access'), findsOneWidget);
    expect(find.text('Oak Grove'), findsNothing);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
    auth.onRefresh = (_) => issued('foreground-access');
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Oak Grove'), findsOneWidget);
  });
}
