import 'package:flutter/foundation.dart';

enum SessionPhase { loading, signedOut, signedIn, restoreFailed, eraseFailed }

class TokenSet {
  const TokenSet(
    this.accessToken,
    this.expiresAt, {
    this.refreshToken,
    this.idToken,
  });
  final String accessToken;
  final DateTime expiresAt;
  final String? refreshToken;
  final String? idToken;
}

abstract interface class AuthorizationGateway {
  Future<TokenSet?> signIn();
  Future<TokenSet> refresh(String refreshToken);
  Future<void> endSession(String idToken);
}

abstract interface class RefreshVault {
  Future<String?> read();
  Future<void> write(String refreshToken);
  Future<void> erase();
}

class NoWorkspaceSession implements Exception {
  const NoWorkspaceSession();
}

class AccessLease {
  const AccessLease._(this.token, this.generation, this._readEpoch, this._bearerRevision, this._owner);
  final WorkspaceSession _owner;
  final String token;
  final int generation;
  final int _readEpoch;
  final int _bearerRevision;
}

class WorkspaceSession extends ChangeNotifier {
  WorkspaceSession(this._gateway, this._vault, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final AuthorizationGateway _gateway;
  final RefreshVault _vault;
  final DateTime Function() _now;
  static final _bearer = RegExp(r'^[A-Za-z0-9._~+/-]+=*$');
  int _generation = 0;
  int _readEpoch = 0;
  int _bearerRevision = 0;
  bool _readsSuspended = false;
  bool _disposed = false;
  bool _restoring = false;
  SessionPhase _phase = SessionPhase.loading;
  Future<void>? _refreshing;
  String? _accessToken;
  DateTime? _expiresAt;
  String? _refreshToken;
  String? _idToken;
  bool _signInFailed = false;
  bool _browserLogoutUnconfirmed = false;
  final _accessCleanups = <Object, VoidCallback>{};
  bool _invalidatingAccess = false;
  final _protectedScopeCleanups = <Object, VoidCallback>{};
  bool _invalidatingProtectedScope = false;

  SessionPhase get phase => _phase;
  int get generation => _generation;
  bool get signInFailed => _signInFailed;
  bool get browserLogoutUnconfirmed => _browserLogoutUnconfirmed;

  bool _active(int generation) => !_disposed && generation == _generation;
  void _setPhase(SessionPhase phase) {
    if (_disposed) return;
    _phase = phase;
    notifyListeners();
  }

  Future<void> restore() async {
    if (_restoring ||
        _disposed ||
        (_phase != SessionPhase.restoreFailed &&
            !(_phase == SessionPhase.loading && _generation == 0))) {
      return;
    }
    _restoring = true;
    final generation = ++_generation;
    _setPhase(SessionPhase.loading);
    try {
      final refresh = await _vault.read();
      if (!_active(generation)) return;
      if (refresh == null) {
        _setPhase(SessionPhase.signedOut);
        return;
      }
      final result = await _gateway.refresh(refresh);
      await _accept(result, generation, previousRefresh: refresh);
      if (_active(generation)) _setPhase(SessionPhase.signedIn);
    } catch (_) {
      if (_active(generation)) _setPhase(SessionPhase.restoreFailed);
    } finally {
      _restoring = false;
    }
  }

  Future<void> signIn() async {
    if (_disposed || _phase != SessionPhase.signedOut) return;
    final generation = ++_generation;
    _signInFailed = false;
    _browserLogoutUnconfirmed = false;
    _setPhase(SessionPhase.loading);
    try {
      final result = await _gateway.signIn();
      if (!_active(generation)) return;
      if (result == null) {
        _setPhase(SessionPhase.signedOut);
        return;
      }
      await _accept(result, generation);
      if (_active(generation)) _setPhase(SessionPhase.signedIn);
    } catch (_) {
      if (!_active(generation)) return;
      _signInFailed = true;
      try {
        await _vault.erase();
        if (_active(generation)) _setPhase(SessionPhase.signedOut);
      } catch (_) {
        if (_active(generation)) _setPhase(SessionPhase.eraseFailed);
      }
    }
  }

  Future<void> _accept(
    TokenSet result,
    int generation, {
    String? previousRefresh,
  }) async {
    if (!_active(generation)) return;
    final refresh = result.refreshToken ?? previousRefresh;
    if (refresh == null ||
        refresh.isEmpty ||
        refresh.length > 16384 ||
        result.accessToken.length > 16384 ||
        !_bearer.hasMatch(result.accessToken) ||
        !result.expiresAt.isAfter(_now())) {
      throw const NoWorkspaceSession();
    }
    if (refresh != previousRefresh) await _vault.write(refresh);
    if (!_active(generation)) return;
    _refreshToken = refresh;
    _idToken = result.idToken ?? _idToken;
    final changed = _accessToken != result.accessToken;
    _accessToken = result.accessToken;
    _expiresAt = result.expiresAt;
    if (changed) {
      ++_bearerRevision;
      _invalidateAccessCleanups();
    }
  }

  bool get protectedReadsSuspended => _readsSuspended;
  int get protectedReadEpoch => _readEpoch;

  /// Invalidate protected read leases without cancelling browser auth or a
  /// secure-store refresh-token rotation already in progress.
  int suspendProtectedReads() {
    _readsSuspended = true;
    ++_readEpoch;
    _invalidateProtectedScopeCleanups();
    _invalidateAccessCleanups();
    return _readEpoch;
  }

  Future<void> resumeProtectedReads(
    int epoch, {
    required bool revalidate,
  }) async {
    if (_disposed || epoch != _readEpoch) throw const NoWorkspaceSession();
    final generation = _generation;
    if (revalidate && _phase == SessionPhase.signedIn) {
      final refresh = _refreshToken;
      if (refresh == null) throw const NoWorkspaceSession();
      await _coalescedRefresh(refresh, generation);
      final expiry = _expiresAt;
      if (expiry == null || !expiry.isAfter(_now())) {
        throw const NoWorkspaceSession();
      }
    }
    if (!_active(generation) || epoch != _readEpoch) {
      throw const NoWorkspaceSession();
    }
    _readsSuspended = false;
  }

  bool isCurrent(AccessLease lease) =>
      _active(lease.generation) &&
      _phase == SessionPhase.signedIn &&
      !_readsSuspended &&
      lease._readEpoch == _readEpoch;

  /// Unlike the epoch-only retry check, a response must still belong to the
  /// exact current, unexpired bearer. A superseded lease cannot revive even
  /// when a refresh later returns the same token text.
  bool isCurrentBearer(AccessLease lease) =>
      identical(lease._owner, this) &&
      isCurrent(lease) &&
      lease._bearerRevision == _bearerRevision &&
      lease.token == _accessToken &&
      (_expiresAt?.isAfter(_now()) ?? false);

  /// Register owned cleanup for this exact bearer and protected-read lease.
  /// Registration fails closed when a lease is stale or from another session.
  /// The returned unregister function is idempotent. Cleanup must be synchronous;
  /// it is called at most once on invalidation, without a UI notification.
  VoidCallback registerAccessCleanup(AccessLease lease, VoidCallback cleanup) {
    if (_invalidatingAccess || !isCurrentBearer(lease)) {
      throw const NoWorkspaceSession();
    }
    final key = Object();
    _accessCleanups[key] = cleanup;
    return () { _accessCleanups.remove(key); };
  }

  /// Own presentation cleanup for a confirmed operation's generation and
  /// protected-read epoch, rather than its rotating bearer. Registration
  /// requires a current exact bearer. This is not an authorization lease.
  VoidCallback registerProtectedScopeCleanup(
    AccessLease lease,
    VoidCallback cleanup,
  ) {
    if (_invalidatingProtectedScope ||
        _invalidatingAccess ||
        !isCurrentBearer(lease)) {
      throw const NoWorkspaceSession();
    }
    final key = Object();
    _protectedScopeCleanups[key] = cleanup;
    return () { _protectedScopeCleanups.remove(key); };
  }

  void _invalidateProtectedScopeCleanups() {
    if (_invalidatingProtectedScope || _protectedScopeCleanups.isEmpty) return;
    _invalidatingProtectedScope = true;
    final callbacks = _protectedScopeCleanups.values.toList(growable: false);
    _protectedScopeCleanups.clear();
    try {
      for (final cleanup in callbacks) {
        try {
          cleanup();
        } catch (_) {
          // One owner cannot suppress another, and callback data is private.
        }
      }
    } finally {
      _invalidatingProtectedScope = false;
    }
  }

  void _invalidateAccessCleanups() {
    if (_invalidatingAccess || _accessCleanups.isEmpty) return;
    // Detach the whole batch before calling arbitrary cleanup code. An
    // unregister during cleanup cannot suppress another already invalidated
    // owner, and reentrant registration cannot attach to a transitioning lease.
    _invalidatingAccess = true;
    final callbacks = _accessCleanups.values.toList(growable: false);
    _accessCleanups.clear();
    try {
      for (final cleanup in callbacks) {
        try {
          cleanup();
        } catch (_) {
          // One faulty cleanup must not prevent other owners from clearing
          // private data. Never log a callback's potentially private exception.
        }
      }
    } finally {
      _invalidatingAccess = false;
    }
  }

  Future<AccessLease> access({AccessLease? rejected}) async {
    final generation = _generation;
    final readEpoch = _readEpoch;
    final access = _accessToken;
    final refresh = _refreshToken;
    final expiry = _expiresAt;
    if (!_active(generation) ||
        _readsSuspended ||
        _phase != SessionPhase.signedIn ||
        (rejected != null && !isCurrent(rejected)) ||
        access == null ||
        refresh == null ||
        expiry == null) {
      throw const NoWorkspaceSession();
    }
    if (!expiry.isAfter(_now().add(const Duration(seconds: 30))) ||
        rejected?.token == access ||
        _refreshing != null) {
      await _coalescedRefresh(refresh, generation);
    }
    final token = _accessToken;
    final expiresAt = _expiresAt;
    if (!_active(generation) ||
        _readsSuspended ||
        readEpoch != _readEpoch ||
        _phase != SessionPhase.signedIn ||
        token == null ||
        expiresAt == null ||
        !expiresAt.isAfter(_now())) {
      throw const NoWorkspaceSession();
    }
    return AccessLease._(token, generation, readEpoch, _bearerRevision, this);
  }

  Future<void> _coalescedRefresh(String token, int generation) async {
    final task = _refreshing ??= _refresh(token, generation);
    try {
      await task;
    } finally {
      if (identical(_refreshing, task)) _refreshing = null;
    }
  }

  Future<void> _refresh(String token, int generation) async {
    final result = await _gateway.refresh(token);
    await _accept(result, generation, previousRefresh: token);
  }

  Future<void> signOut() async {
    if (_disposed ||
        (_phase != SessionPhase.signedIn &&
            _phase != SessionPhase.restoreFailed &&
            _phase != SessionPhase.eraseFailed)) {
      return;
    }
    final generation = ++_generation;
    final id = _idToken;
    final refreshing = _refreshing;
    _phase = SessionPhase.loading;
    _clearAccess();
    _signInFailed = false;
    _browserLogoutUnconfirmed = false;
    _setPhase(SessionPhase.loading);
    // Any refresh-token rotation in progress must finish before deletion.
    try {
      await refreshing;
    } catch (_) {
      // Logout must still erase locally.
    }
    try {
      await _vault.erase();
    } catch (_) {
      if (_active(generation)) _setPhase(SessionPhase.eraseFailed);
      return;
    }
    if (!_active(generation)) return;
    _idToken = null;
    // A restored session can have no ID token hint. That does not confirm
    // browser logout; the shared-device warning must still be available.
    var browserUnconfirmed = id == null;
    if (id != null) {
      try {
        await _gateway.endSession(id);
      } catch (_) {
        browserUnconfirmed = true;
      }
    }
    if (_active(generation)) {
      _browserLogoutUnconfirmed = browserUnconfirmed;
      _setPhase(SessionPhase.signedOut);
    }
  }

  void _clearAccess() {
    _accessToken = null;
    _expiresAt = null;
    _refreshToken = null;
    _invalidateProtectedScopeCleanups();
    _invalidateAccessCleanups();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _clearAccess();
    _idToken = null;
    super.dispose();
  }
}
