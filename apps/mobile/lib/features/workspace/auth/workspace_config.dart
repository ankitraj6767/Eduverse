import '../../../core/api_origin.dart';

class WorkspaceConfig {
  const WorkspaceConfig._(this.apiOrigin, this.issuer);
  static const clientId = 'eduverse-mobile';
  static const authorizationScopes = ['openid', 'email'];
  static const redirectUri = 'com.eduverse.mobile:/oauth2redirect';

  final Uri apiOrigin;
  final Uri issuer;

  static WorkspaceConfig? tryCreate({
    required String apiUrl,
    required String issuerUrl,
    required bool allowDebugCallback,
  }) {
    if (!allowDebugCallback) return null;
    try {
      final api = ApiOrigin.parse(apiUrl, allowDevelopmentHttp: false);
      final issuer = Uri.parse(issuerUrl);
      if (issuer.scheme != 'https' ||
          !issuer.hasAuthority ||
          issuer.host.isEmpty ||
          issuer.userInfo.isNotEmpty ||
          issuer.hasQuery ||
          issuer.hasFragment ||
          !RegExp(r'^/realms/[A-Za-z0-9_-]+$').hasMatch(issuer.path)) {
        return null;
      }
      return WorkspaceConfig._(api, issuer);
    } on FormatException {
      return null;
    }
  }
}
