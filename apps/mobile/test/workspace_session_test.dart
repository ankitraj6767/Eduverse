import 'dart:async';

import 'package:eduverse_mobile/features/workspace/auth/workspace_config.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 11, 26, 12);
TokenSet issued(String access, {String? refresh, int expires = 300}) =>
    TokenSet(
      access,
      now.add(Duration(seconds: expires)),
      refreshToken: refresh,
      idToken: 'logout-id',
    );

class MemoryVault implements RefreshVault {
  String? token;
  bool failErase = false;
  final writes = <String>[];
  Future<void>? blockWrite;
  @override
  Future<String?> read() async => token;
  @override
  Future<void> write(String refreshToken) async {
    writes.add(refreshToken);
    await blockWrite;
    token = refreshToken;
  }

  @override
  Future<void> erase() async {
    if (failErase) throw StateError('locked');
    token = null;
  }
}

class FakeAuth implements AuthorizationGateway {
  TokenSet? login = issued('access-initial', refresh: 'refresh-initial');
  FutureOr<TokenSet> Function(String) onRefresh = (_) =>
      issued('access-refresh');
  final refreshes = <String>[];
  final endSessions = <String>[];
  bool failLogout = false;
  @override
  Future<TokenSet?> signIn() async => login;
  @override
  Future<TokenSet> refresh(String refreshToken) async {
    refreshes.add(refreshToken);
    return onRefresh(refreshToken);
  }

  @override
  Future<void> endSession(String idToken) async {
    endSessions.add(idToken);
    if (failLogout) throw StateError('browser cancellation');
  }
}

void main() {
  late MemoryVault vault;
  late FakeAuth auth;
  late WorkspaceSession session;

  setUp(() {
    vault = MemoryVault();
    auth = FakeAuth();
    session = WorkspaceSession(auth, vault, now: () => now);
  });
  tearDown(() => session.dispose());

  test('release, non-HTTPS origins and wrong issuer shape fail closed', () {
    WorkspaceConfig? config(String api, String issuer, bool debug) =>
        WorkspaceConfig.tryCreate(
          apiUrl: api,
          issuerUrl: issuer,
          allowDebugCallback: debug,
        );
    const api = 'https://api.example.test';
    const issuer = 'https://id.example.test/realms/eduverse';
    expect(config(api, issuer, false), isNull);
    expect(config('http://10.0.2.2:8080', issuer, true), isNull);
    expect(config(api, 'http://id.example.test/realms/eduverse', true), isNull);
    expect(
      config(api, 'https://id.example.test/realms/eduverse?state=x', true),
      isNull,
    );
    expect(config(api, 'https://id.example.test/not-a-realm', true), isNull);
    expect(config(api, issuer, true)!.issuer.toString(), issuer);
    expect(
      Uri.parse(WorkspaceConfig.redirectUri).scheme,
      'com.eduverse.mobile',
    );
  });

  test('browser cancellation leaves no session or token', () async {
    await session.restore();
    auth.login = null;
    await session.signIn();
    expect(session.phase, SessionPhase.signedOut);
    expect(vault.token, isNull);
    expect(vault.writes, isEmpty);
    await expectLater(session.access(), throwsA(isA<NoWorkspaceSession>()));
  });

  test(
    'restore refreshes rotated token without persisting access or ID tokens',
    () async {
      vault.token = 'saved-refresh';
      auth.onRefresh = (_) => issued('new-access', refresh: 'rotated-refresh');
      await session.restore();
      expect(session.phase, SessionPhase.signedIn);
      expect(auth.refreshes, ['saved-refresh']);
      expect((await session.access()).token, 'new-access');
      expect(vault.writes, ['rotated-refresh']);
    },
  );

  test(
    'concurrent expiry uses one refresh and keeps an unrotated refresh token',
    () async {
      await session.restore();
      auth.login = issued(
        'starts-short',
        refresh: 'refresh-initial',
        expires: 20,
      );
      await session.signIn();
      final result = Completer<TokenSet>();
      auth.onRefresh = (_) => result.future;
      final first = session.access();
      final second = session.access();
      expect(auth.refreshes, ['refresh-initial']);
      result.complete(issued('access-refresh'));
      expect((await Future.wait([first, second])).map((lease) => lease.token), [
        'access-refresh',
        'access-refresh',
      ]);
      expect(vault.token, 'refresh-initial');
      expect(vault.writes, ['refresh-initial']);
    },
  );

  test(
    'logout clears local secrets after in-flight write; rejects late lease',
    () async {
      await session.restore();
      await session.signIn();
      final old = await session.access();
      final writeGate = Completer<void>();
      vault.blockWrite = writeGate.future;
      auth.onRefresh = (_) => issued('next-access', refresh: 'next-refresh');
      final next = session.access(rejected: old);
      final unavailable = expectLater(next, throwsA(isA<NoWorkspaceSession>()));
      await Future<void>.delayed(Duration.zero);
      expect(vault.writes.last, 'next-refresh');
      final logout = session.signOut();
      expect(session.isCurrent(old), isFalse);
      writeGate.complete();
      await Future.wait([logout, unavailable]);
      expect(vault.token, isNull);
      expect(auth.endSessions, ['logout-id']);
      expect(session.phase, SessionPhase.signedOut);
      expect(session.browserLogoutUnconfirmed, isFalse);
    },
  );

  test(
    'a valid restored session without an ID token warns browser logout was unconfirmed',
    () async {
      vault.token = 'synthetic-saved-refresh';
      auth.onRefresh = (_) => TokenSet(
        'synthetic-restored-access',
        now.add(const Duration(minutes: 5)),
      );
      await session.restore();
      expect(session.phase, SessionPhase.signedIn);
      expect(auth.refreshes, ['synthetic-saved-refresh']);
      expect(session.browserLogoutUnconfirmed, isFalse);

      vault.failErase = true;
      await session.signOut();
      expect(session.phase, SessionPhase.eraseFailed);
      expect(session.browserLogoutUnconfirmed, isFalse);
      expect(vault.token, 'synthetic-saved-refresh');
      expect(auth.endSessions, isEmpty);
      await expectLater(session.access(), throwsA(isA<NoWorkspaceSession>()));

      vault.failErase = false;
      await session.signOut();
      expect(session.phase, SessionPhase.signedOut);
      expect(session.browserLogoutUnconfirmed, isTrue);
      expect(vault.token, isNull);
      expect(auth.endSessions, isEmpty);
      expect(auth.refreshes, ['synthetic-saved-refresh']);

      await session.signIn();
      expect(session.phase, SessionPhase.signedIn);
      expect(session.browserLogoutUnconfirmed, isFalse);
    },
  );

  test(
    'erase failure stays locked; browser failure cannot restore local data',
    () async {
      await session.restore();
      await session.signIn();
      vault.failErase = true;
      await session.signOut();
      expect(session.phase, SessionPhase.eraseFailed);
      expect(auth.endSessions, isEmpty);
      await expectLater(session.access(), throwsA(isA<NoWorkspaceSession>()));
      vault.failErase = false;
      auth.failLogout = true;
      await session.signOut();
      expect(session.phase, SessionPhase.signedOut);
      expect(session.browserLogoutUnconfirmed, isTrue);
      expect(vault.token, isNull);
    },
  );
  test('owned exact cleanup invalidates synchronously without notifier churn', () async {
    await session.restore();
    await session.signIn();
    final lease = await session.access();
    var calls = 0, notifications = 0;
    session.addListener(() => notifications++);
    final unregister = session.registerAccessCleanup(lease, () => calls++);
    final removed = session.registerAccessCleanup(lease, () => calls += 100);
    removed();
    removed();
    final epoch = session.suspendProtectedReads();
    expect(calls, 1);
    expect(notifications, 0);
    unregister();
    expect(() => session.registerAccessCleanup(lease, () {}),
        throwsA(isA<NoWorkspaceSession>()));
    await session.resumeProtectedReads(epoch, revalidate: false);
    expect(() => session.registerAccessCleanup(lease, () {}),
        throwsA(isA<NoWorkspaceSession>()));
    final current = await session.access();
    session.registerAccessCleanup(current, () => calls++);
    final logout = session.signOut();
    expect(calls, 2);
    await logout;
  });

  test('cleanup is same exact bearer, one shot and reentrancy safe', () async {
    await session.restore();
    await session.signIn();
    final lease = await session.access();
    var first = 0, second = 0, removed = 0, blocked = false;
    late void Function() removeSecond;
    session.registerAccessCleanup(lease, () {
      first++;
      removeSecond();
      try {
        session.registerAccessCleanup(lease, () => removed++);
      } on NoWorkspaceSession {
        blocked = true;
      }
      throw StateError('synthetic cleanup failure');
    });
    removeSecond = session.registerAccessCleanup(lease, () => second++);
    auth.onRefresh = (_) => issued(lease.token);
    final unchanged = await session.access(rejected: lease);
    expect(first, 0);
    expect(unchanged.generation, lease.generation);
    auth.onRefresh = (_) => issued('rotated-access');
    final rotated = await session.access(rejected: unchanged);
    expect(rotated.generation, lease.generation);
    expect(first, 1);
    expect(second, 1);
    expect(blocked, isTrue);
    expect(removed, 0);
    expect(() => session.registerAccessCleanup(lease, () {}),
        throwsA(isA<NoWorkspaceSession>()));
    session.registerAccessCleanup(rotated, () => second++);
    session.dispose();
    expect(second, 2);
  });

  test('confirmed scope cleanup survives rotation and fires once synchronously', () async {
    await session.restore();
    await session.signIn();
    final lease = await session.access();
    var first = 0, second = 0, removed = 0, blocked = false;
    var bearer = 0, notifications = 0;
    session.addListener(() => notifications++);
    session.registerAccessCleanup(lease, () => bearer++);
    late void Function() removeSecond;
    session.registerProtectedScopeCleanup(lease, () {
      first++;
      removeSecond();
      try {
        session.registerProtectedScopeCleanup(lease, () => removed++);
      } on NoWorkspaceSession {
        blocked = true;
      }
      throw StateError('synthetic cleanup failure');
    });
    removeSecond =
        session.registerProtectedScopeCleanup(lease, () => second++);
    final unregister = session.registerProtectedScopeCleanup(
      lease, () => removed++,
    );
    unregister();
    unregister();
    final rotated = await session.access(rejected: lease);
    expect(bearer, 1);
    expect(first, 0);
    expect(second, 0);
    expect(notifications, 0);
    expect(() => session.registerProtectedScopeCleanup(lease, () {}),
        throwsA(isA<NoWorkspaceSession>()));
    final epoch = session.suspendProtectedReads();
    expect(first, 1);
    expect(second, 1);
    expect(removed, 0);
    expect(blocked, isTrue);
    expect(notifications, 0);
    expect(() => session.registerProtectedScopeCleanup(rotated, () {}),
        throwsA(isA<NoWorkspaceSession>()));
    await session.resumeProtectedReads(epoch, revalidate: false);
    final current = await session.access();
    session.registerProtectedScopeCleanup(current, () => second++);
    final logout = session.signOut();
    expect(second, 2);
    await logout;
    session.dispose();
    expect(first, 1);
    expect(second, 2);
  });

  test('scope cleanup rejects foreign owners and expires on disposal', () async {
    await session.restore();
    await session.signIn();
    final foreign = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    try {
      await foreign.restore();
      await foreign.signIn();
      final lease = await session.access();
      expect(() => foreign.registerProtectedScopeCleanup(lease, () {}),
          throwsA(isA<NoWorkspaceSession>()));
      var calls = 0;
      foreign.registerProtectedScopeCleanup(await foreign.access(), () => calls++);
      foreign.dispose();
      expect(calls, 1);
      foreign.dispose();
      expect(calls, 1);
    } finally {
      foreign.dispose();
    }
  });

  test('foreign lease cannot own cleanup in another matching session', () async {
    await session.restore();
    await session.signIn();
    final foreign = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    try {
      await foreign.restore();
      await foreign.signIn();
      final otherLease = await foreign.access();
      expect(otherLease.token, (await session.access()).token);
      expect(() => session.registerAccessCleanup(otherLease, () {}),
          throwsA(isA<NoWorkspaceSession>()));
    } finally {
      foreign.dispose();
    }
  });

  test('exact bearer predicate denies foreign, expired and superseded leases even after token text reuse', () async {
    var clock = now;
    final scopedAuth = FakeAuth();
    final scoped = WorkspaceSession(scopedAuth, MemoryVault(), now: () => clock);
    final foreign = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => clock);
    try {
      await scoped.restore();
      await scoped.signIn();
      await foreign.restore();
      await foreign.signIn();
      final first = await scoped.access();
      final alien = await foreign.access();
      expect(alien.token, first.token);
      expect(alien.generation, first.generation);
      expect(scoped.isCurrentBearer(first), isTrue);
      expect(scoped.isCurrentBearer(alien), isFalse);
      var cleared = 0;
      scoped.registerAccessCleanup(first, () => cleared++);
      scopedAuth.onRefresh = (_) => issued('access-initial', expires: 600);
      final unchanged = await scoped.access(rejected: first);
      expect(scoped.isCurrentBearer(first), isTrue);
      expect(scoped.isCurrentBearer(unchanged), isTrue);
      expect(cleared, 0);

      scopedAuth.onRefresh = (_) => issued('access-rotated', expires: 600);
      final rotated = await scoped.access(rejected: unchanged);
      expect(scoped.isCurrent(first), isTrue); // Retry epoch semantics unchanged.
      expect(scoped.isCurrentBearer(first), isFalse);
      expect(scoped.isCurrentBearer(rotated), isTrue);
      expect(cleared, 1);
      scopedAuth.onRefresh = (_) => issued('access-initial', expires: 600);
      final reused = await scoped.access(rejected: rotated);
      expect(reused.token, first.token);
      expect(scoped.isCurrentBearer(first), isFalse);
      expect(scoped.isCurrentBearer(unchanged), isFalse);
      expect(scoped.isCurrentBearer(rotated), isFalse);
      expect(scoped.isCurrentBearer(reused), isTrue);
      expect(() => scoped.registerAccessCleanup(first, () {}),
          throwsA(isA<NoWorkspaceSession>()));

      clock = now.add(const Duration(seconds: 600));
      expect(scoped.isCurrent(reused), isTrue);
      expect(scoped.isCurrentBearer(reused), isFalse);
      expect(() => scoped.registerAccessCleanup(reused, () {}),
          throwsA(isA<NoWorkspaceSession>()));
    } finally {
      scoped.dispose();
      foreign.dispose();
    }
  });

}
