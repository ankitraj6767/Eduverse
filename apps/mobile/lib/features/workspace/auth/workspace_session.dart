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
  const AccessLease._(this.token, this.generation);
  final String token;
  final int generation;
}

class WorkspaceSession extends ChangeNotifier {
  WorkspaceSession(this._gateway, this._vault, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final AuthorizationGateway _gateway;
  final RefreshVault _vault;
  final DateTime Function() _now;
  static final _bearer = RegExp(r'^[A-Za-z0-9._~+/-]+=*$');
  int _generation = 0;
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
    _accessToken = result.accessToken;
    _expiresAt = result.expiresAt;
  }

  bool isCurrent(AccessLease lease) =>
      _active(lease.generation) && _phase == SessionPhase.signedIn;

  Future<AccessLease> access({AccessLease? rejected}) async {
    final generation = _generation;
    final access = _accessToken;
    final refresh = _refreshToken;
    final expiry = _expiresAt;
    if (!_active(generation) ||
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
      final refreshTask = _refreshing ??= _refresh(refresh, generation);
      try {
        await refreshTask;
      } finally {
        if (identical(_refreshing, refreshTask)) _refreshing = null;
      }
    }
    final token = _accessToken;
    final expiresAt = _expiresAt;
    if (!_active(generation) ||
        _phase != SessionPhase.signedIn ||
        token == null ||
        expiresAt == null ||
        !expiresAt.isAfter(_now())) {
      throw const NoWorkspaceSession();
    }
    return AccessLease._(token, generation);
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
    if (id != null) {
      try {
        await _gateway.endSession(id);
      } catch (_) {
        _browserLogoutUnconfirmed = true;
      }
    }
    if (_active(generation)) _setPhase(SessionPhase.signedOut);
  }

  void _clearAccess() {
    _accessToken = null;
    _expiresAt = null;
    _refreshToken = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _clearAccess();
    _idToken = null;
    super.dispose();
  }
}
