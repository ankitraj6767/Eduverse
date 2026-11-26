import 'dart:convert';

import 'package:flutter_appauth/flutter_appauth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'workspace_config.dart';
import 'workspace_session.dart';

class AppAuthGateway implements AuthorizationGateway {
  const AppAuthGateway(this.config);
  final WorkspaceConfig config;
  static const _appAuth = FlutterAppAuth();

  @override
  Future<TokenSet?> signIn() async {
    try {
      return _tokens(
        await _appAuth.authorizeAndExchangeCode(
          AuthorizationTokenRequest(
            WorkspaceConfig.clientId,
            WorkspaceConfig.redirectUri,
            issuer: config.issuer.toString(),
            scopes: WorkspaceConfig.authorizationScopes,
            promptValues: const ['login'],
          ),
        ),
      );
    } on FlutterAppAuthUserCancelledException {
      return null;
    }
  }

  @override
  Future<TokenSet> refresh(String refreshToken) async => _tokens(
    await _appAuth.token(
      TokenRequest(
        WorkspaceConfig.clientId,
        WorkspaceConfig.redirectUri,
        issuer: config.issuer.toString(),
        refreshToken: refreshToken,
      ),
    ),
  );

  @override
  Future<void> endSession(String idToken) async {
    await _appAuth.endSession(
      EndSessionRequest(
        issuer: config.issuer.toString(),
        idTokenHint: idToken,
        postLogoutRedirectUrl: WorkspaceConfig.redirectUri,
      ),
    );
  }

  TokenSet _tokens(TokenResponse result) {
    final access = result.accessToken;
    final expiry = result.accessTokenExpirationDateTime;
    if (access == null || expiry == null) throw const NoWorkspaceSession();
    return TokenSet(
      access,
      expiry,
      refreshToken: result.refreshToken,
      idToken: result.idToken,
    );
  }
}

class SecureRefreshVault implements RefreshVault {
  SecureRefreshVault(WorkspaceConfig config)
    : _binding = jsonEncode([
        config.apiOrigin.toString(),
        config.issuer.toString(),
        WorkspaceConfig.clientId,
      ]);

  static const _key = 'eduverse.mobile.development.session.v1';
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );
  final String _binding;

  @override
  Future<String?> read() async {
    final raw = await _storage.read(key: _key);
    if (raw == null) return null;
    final data = jsonDecode(raw);
    if (data is! List ||
        data.length != 2 ||
        data[0] != _binding ||
        data[1] is! String ||
        (data[1] as String).isEmpty) {
      throw const NoWorkspaceSession();
    }
    return data[1] as String;
  }

  @override
  Future<void> write(String refreshToken) =>
      _storage.write(key: _key, value: jsonEncode([_binding, refreshToken]));

  @override
  Future<void> erase() => _storage.delete(key: _key);
}
