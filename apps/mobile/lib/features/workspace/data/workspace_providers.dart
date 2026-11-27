import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/appauth_gateway.dart';
import '../auth/workspace_config.dart';
import '../auth/workspace_session.dart';
import 'school_directory.dart';

final workspaceProvider = Provider<WorkspaceRuntime?>((ref) {
  final supported =
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  final config = WorkspaceConfig.tryCreate(
    apiUrl: const String.fromEnvironment('EDU_API_ORIGIN'),
    issuerUrl: const String.fromEnvironment('EDU_OIDC_ISSUER'),
    allowDebugCallback: kDebugMode && supported,
  );
  if (config == null) return null;

  final dio = Dio(
    BaseOptions(
      baseUrl: config.apiOrigin.toString(),
      followRedirects: false,
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 12),
    ),
  );
  final session = WorkspaceSession(
    AppAuthGateway(config),
    SecureRefreshVault(config),
  );
  ref.onDispose(() {
    dio.close(force: true);
    session.dispose();
  });
  unawaited(session.restore());
  return WorkspaceRuntime.withSchoolAppearance(
    session,
    SchoolDirectory(dio, session),
  );
});

typedef WorkspaceAppearanceReader =
    Future<int?> Function(
      SchoolMembership school, {
      required CancelToken cancel,
    });

class WorkspaceRuntime {
  const WorkspaceRuntime(this.session, this.directory)
    : schoolAppearance = null;

  const WorkspaceRuntime._(this.session, this.directory, this.schoolAppearance);

  factory WorkspaceRuntime.withSchoolAppearance(
    WorkspaceSession session,
    SchoolDirectory directory,
  ) => WorkspaceRuntime._(session, directory, directory.workspaceSchoolAccent);

  final WorkspaceSession session;
  final SchoolDirectory directory;
  final WorkspaceAppearanceReader? schoolAppearance;
}
